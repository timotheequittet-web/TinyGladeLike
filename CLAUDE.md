# TinyGladeLike : addon Bastide (Godot 4.7.2)

Construction procédurale « toujours belle » inspirée de Tiny Glade : on trace grossièrement, des règles corrigent et décorent. Tout le code est en **GDScript** (aucun C#), le rendu est en **Forward+** et le projet doit **rester compatible avec le renderer Compatibility** (promis dans le README).

Le README décrit les fonctionnalités et les commandes de jeu. Ce fichier décrit comment travailler sur le code.

## Godot sur cette machine

Godot n'est pas dans le PATH. Utiliser toujours la version **console** pour les commandes (sa sortie s'affiche dans le terminal) :

```bash
G="C:/Users/timot/Documents/Godot/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
```

L'éditeur (fenêtre) est `Godot_v4.7.2-stable_win64.exe`, dans le même dossier.

## Commandes essentielles

Depuis la racine du projet (ou avec `--path <racine>`) :

| But | Commande | Durée |
|---|---|---|
| Vérifier la syntaxe d'un script | `"$G" --headless --path . --check-only -s res://chemin/fichier.gd` | ~2 s |
| Tests du cœur (référence : 670 vérifications, 0 échec) | `"$G" --headless --path . -s tests/run_core_tests.gd` | ~30 s |
| Coût des scripts par image | `"$G" --headless --path . -s tools/cpu_probe.gd` | 1-3 min |
| Fluidité (grande ville + gestes chronométrés) | `"$G" --headless --path . -s tools/fluidite_bench.gd -- 9 <sortie.json>` | plusieurs min |
| Coût du rendu couche par couche (**fenêtre requise**) | `"$G" --path . -s tools/perf_probe.gd -- <sortie.csv>` | plusieurs min |
| Parties scriptées (souris simulée) | `"$G" --path . -s tools/<zone>_play.gd -- <dossier_captures>` | variable |

Les codes de sortie comptent : `0` = réussite, autre = échec. Ne jamais passer `/tmp/...` par défaut aux outils : donner un chemin explicite (par exemple le dossier scratchpad de la session).

La procédure complète de validation est dans la skill `godot-validation`, celle de mesure des performances dans `godot-performance`.

## Architecture (résumé)

```
addons/bastide/
  core/      logique PURE (RefCounted, sans nœuds, sans arbre de scène) : exécutable sur un thread et dans les tests
  nodes/     nœuds @tool (BastideStructure et ses 15 sous-classes : mur, maison, chemin, forêt, étang…)
  runtime/   construction en jeu (chantier, outils, caméra, herbe, vie, LOD, graphismes)
  styles/    Resources de style (.tres) et presets
  shaders/   20 shaders spatial (pierre, bois, eau, herbe, couronnes peintes…)
demos/       une scène par étape ; la scène principale est demos/04_runtime/runtime_demo.tscn
tests/       tests headless du core (framework maison, fonction check())
tools/       scripts de dev : sondes de perf, bancs, captures, parties scriptées
procedural/  Records typés + WorldBuilder (dioramas)
docs/        captures et sources d'Onsen gardées pour référence (ne pas modifier)
```

Détails, conventions et checklists : skill `godot-architecture`. Shaders et rendu : skill `godot-rendering`.

## Règles obligatoires

1. **Analyser avant de modifier.** Lire le code concerné et ses appelants avant toute modification.
2. **Ne jamais modifier le gameplay existant** sans demande explicite.
3. **`core/` reste pur** : aucun accès à l'arbre de scène, aux nœuds ou au `RenderingServer` depuis `core/`. C'est ce qui permet le calcul sur thread et les tests headless.
4. **Déterminisme** : même seed + mêmes entrées = même résultat. Le hasard passe par `core/random/`, jamais par `randf()` global.
5. **Pas de travail coûteux dans `_process()` / `_physics_process()`.** Préférer les signaux, les minuteries et `set_process(false)` quand un nœud est au repos.
6. **Pas d'allocations répétées par image** (tableaux, dictionnaires, `PackedArray` recréés à chaque frame).
7. **Objets répétitifs → MultiMesh** (voir `BastideInstanceBatch`). Ne pas multiplier les nœuds.
8. **Mesurer avant et après chaque optimisation**, sur la même machine, avec le même outil et les mêmes paramètres. **Ne jamais affirmer qu'une optimisation fonctionne sans chiffres.**
9. **Compatibilité** : pas de compute shaders, pas de `RenderingDevice` dans le jeu, pas de fonctionnalité réservée à Forward+ sans repli.
10. **Les tests du cœur doivent rester à 0 échec.** Toute nouvelle règle du core reçoit son test dans `tests/run_core_tests.gd`.

## Git

- Messages de commit en français, au format `Thème : ce qui change, vu depuis le jeu` (exemples : `Fluidité : …`, `Interface : …`, `Engawa haut : …`).
- Ne pas commiter sans demande explicite.
- Ne pas toucher aux fichiers non suivis ou modifiés qui ne font pas partie de la tâche (par exemple `Maw J Laygo.*` à la racine, les `voir_*.bat`).

## Rappels

- Le dossier `TinyGladeLike-claude-etape-1-mur` (à côté de ce projet) est une ancienne copie : ne pas le modifier.
- Les sorties de `perf_probe.gd` n'ont de sens que **relativement**, entre deux lignes mesurées sur la même machine.
- Le README annonce « 484 vérifications » : c'est périmé (670 au 20/12/2026).
