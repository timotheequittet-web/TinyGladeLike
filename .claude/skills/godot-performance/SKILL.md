---
name: godot-performance
description: Procédure de profilage et d'optimisation de TinyGladeLike (Godot 4.7.2) — mesurer avant/après avec les sondes du projet (cpu_probe, fluidite_bench, perf_probe, release_probe), coût CPU des scripts par image, appels de dessin, triangles, MultiMesh, visibility ranges, LOD, threads WorkerThreadPool, allocations, mémoire, chargement. Utiliser pour toute question de fluidité, d'images/s, de saccades, de lenteur, ou avant d'optimiser quoi que ce soit.
---

# Performance mesurée

Règle d'or : **pas de chiffre, pas d'optimisation.** Chaque modification de performance suit le cycle mesurer → modifier → re-mesurer, avec le même outil, les mêmes paramètres, la même machine. Un résultat se présente toujours sous forme de tableau avant/après.

```bash
G="C:/Users/timot/Documents/Godot/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
P="C:/Users/timot/Documents/Tinygladelike/TinyGladeLike"
```

Le Profiler de l'éditeur Godot n'est pas accessible depuis Claude : on utilise les **sondes scriptées** du projet, qui donnent des chiffres reproductibles. Si une sonde manque pour le cas étudié, en écrire une nouvelle dans `tools/` sur le même modèle (un `extends SceneTree` qui charge `demos/04_runtime/runtime_demo.tscn`, attend que le hameau soit construit, mesure, puis `quit()`).

## 1. Choisir l'outil selon le symptôme

| Symptôme | Outil | Ce qu'il mesure | Fenêtre ? |
|---|---|---|---|
| Le jeu est lent même immobile | `tools/cpu_probe.gd` | ms de scripts par image, puis la même chose en coupant le `_process` de chaque nœud un par un | non (headless) |
| Saccade pendant un geste (poser, déplacer, retoucher) | `tools/fluidite_bench.gd -- <copies> <sortie.json>` | durée moyenne et pire image par geste, nombre de structures régénérées, temps avant le calme | non (headless) |
| Image figée au relâchement d'une maison | `tools/release_probe.gd` | les images les plus lentes et les régénérations déclenchées, dans l'ordre | non (headless) |
| Peu d'images/s à l'écran (carte graphique) | `tools/perf_probe.gd -- <sortie.csv> [frames]` | triangles, appels de dessin, objets et temps, couche par couche (herbe, forêts, décor, vie, effets…), à 3 distances de caméra | **oui** |
| Une génération est lente | test `_test_*performance` dans `tests/run_core_tests.gd` | ms de génération d'un mur, d'un bâtiment… en headless | non |

Rappels :
- **Headless = calculs seulement** (scripts, physique, génération). Le coût du GPU ne se mesure qu'avec fenêtre (`perf_probe.gd`).
- Les **triangles et appels de dessin** ne dépendent pas de la carte graphique : ce sont les chiffres les plus fiables. Les **temps** ne se comparent qu'entre deux mesures de la même machine.
- Toujours donner un chemin de sortie explicite (dossier scratchpad), jamais `/tmp` par défaut.
- `fluidite_bench.gd` avec 9 copies (172 structures) est la référence « grande ville ». Avec 1 copie, c'est plus rapide pour itérer, mais la mesure finale se fait avec 9.
- Lancer les mesures longues en arrière-plan et répéter une mesure de temps au moins 2 fois : un écart de moins de ~5 % est du bruit.

## 2. Mesure de référence (avant)

```bash
cd "$P"
"$G" --headless --path . -s tools/cpu_probe.gd > "<scratch>/cpu_avant.txt" 2>&1
"$G" --headless --path . -s tools/fluidite_bench.gd -- 9 "<scratch>/fluidite_avant.json" > "<scratch>/fluidite_avant.txt" 2>&1
"$G" --path . -s tools/perf_probe.gd -- "<scratch>/perf_avant.csv"     # ouvre une fenêtre
```

Noter le commit (`git rev-parse --short HEAD`) et les fichiers déjà modifiés.

## 3. Trouver la cause avant de corriger

Ne pas optimiser au hasard. À partir des chiffres :

- **Scripts par image élevés** : quel nœud fait baisser le total quand on coupe son `_process` (sortie de `cpu_probe`) ? Les 18 `_process` du projet sont dans `runtime/` et `demos/04_runtime/`. Pistes : travail refait chaque image alors que rien n'a changé (→ signal ou drapeau « sale »), `get_nodes_in_group()` / `find_children()` dans une boucle, tableaux ou dictionnaires recréés chaque image, nœud qui tourne alors qu'il est au repos (→ `set_process(false)`, seulement 2 usages aujourd'hui).
- **Geste saccadé** : combien de structures sont régénérées (colonne « régén. ») ? La règle de voisinage (`BastideStructure._notify_dependents`, `_lower_busy`) doit limiter la régénération aux voisines. Ce qui reste sur le thread principal après le calcul (`_finish_build` → `_apply` → `BastideResultApplier`) est le suspect habituel.
- **GPU** : quelle couche coûte le plus dans `perf_probe` ? Pistes : trop d'appels de dessin (→ regrouper en MultiMesh comme `BastideInstanceBatch`, ou fusion de loin comme `BastideCityLod`), distances d'affichage trop longues (`visibility_range_end` × `BastideGraphics.detail`), ombres projetées par de petits objets (`cast_shadow = OFF`), overdraw de l'herbe ou du feuillage transparent.

## 4. Outils d'optimisation déjà en place (à réutiliser, pas à réinventer)

| Besoin | Ce qui existe |
|---|---|
| Calcul lourd sans figer | `WorkerThreadPool.add_task()` dans `BastideStructure._start_build()` : le calcul se fait dans `core/` (pur), le résultat est posé par `call_deferred`. Les caches statiques partagés sont protégés par un `Mutex` statique. |
| Beaucoup d'objets identiques | `MultiMeshInstance3D` (11 fichiers), regroupés par case du monde dans `BastideInstanceBatch` |
| Maisons lointaines | `BastideCityLod` : fusion par quartier + `visibility_parent` |
| Niveaux de détail de maillage | `BastideMeshLod` (préparé sur le thread de génération) |
| Herbe lointaine | LOD intégré à `BastideGrass` (moins de brins avec la distance, rien au-delà de 150 m) |
| Réglages par niveau | `BastideGraphics` (Bas / Moyen / Haut / Ultra) : ombres, SSAO, SSIL, brouillard volumétrique, FSR, MSAA, distances |
| Éviter les régénérations en cascade | voisinage limité (`_notify_dependents`), régénération groupée (`_queued`, `_dirty_while_running`) |

Ce qui **n'existe pas encore** et peut se proposer (avec mesure) : occlusion culling (`OccluderInstance3D`), `GPUParticles3D` à la place des `CPUParticles3D` (fumées, vapeur), pooling d'objets temporaires. Le pooling n'a d'intérêt que si la mesure montre un coût d'instanciation.

## 5. Règles GDScript pour Godot 4.7

- Typer les variables (`var x: float`, `:=`) : GDScript typé est nettement plus rapide.
- Sortir des boucles par image : allocations de `Array`, `Dictionary`, `PackedVector3Array`, concaténations de chaînes, appels à `get_node()` (mettre en cache avec `@onready`).
- Préférer les `PackedArray` aux `Array` génériques pour les grandes listes de nombres et de vecteurs.
- Ne jamais toucher à l'arbre de scène depuis un thread : préparer les données sur le thread, poser avec `call_deferred`.
- `_physics_process` seulement pour la physique ; le reste dans `_process` ou, mieux, sur événement.

## 6. Re-mesurer (après) et rapporter

Relancer **exactement** les mêmes commandes avec des fichiers `_apres`, puis rapporter sous cette forme (chiffres ci-dessous fictifs, pour le format) :

| Mesure | Avant | Après | Écart |
|---|---|---|---|
| Scripts par image (cpu_probe, « tout ») | 3,40 ms | 2,10 ms | −38 % |
| Pire image « déplacer une maison » (fluidité, 9 copies) | 61 ms | 24 ms | −61 % |
| Appels de dessin à 60 m (perf_probe) | 1 240 | 1 240 | = |

Ensuite, **valider** (skill `godot-validation`) : une optimisation qui casse un test ou change le rendu n'est pas une optimisation. Si le rendu peut avoir changé, comparer des captures avant/après.

Si la mesure ne montre pas de gain net, le dire franchement et proposer d'annuler la modification.
