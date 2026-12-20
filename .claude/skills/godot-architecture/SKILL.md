---
name: godot-architecture
description: Architecture et gameplay de TinyGladeLike (addon Bastide, Godot 4.7.2, GDScript) — couches core / nodes / runtime, BastideStructure et sa génération sur thread, records du chantier (BastideBuildSite), outil de construction et annuler/rétablir (BastideBuildTool, UndoRedo), voisinage et régénération, signaux, Resources de style, sauvegarde des villes (BastideTownStore). Utiliser pour ajouter une fonctionnalité, un type de structure, un outil de construction, un signal, une Resource, ou pour comprendre où placer du code.
---

# Architecture de l'addon Bastide

Avant de coder : lire les fichiers concernés **et leurs appelants**, et choisir la bonne couche. Le README (sections « Construire en jeu », « Intégrer l'addon », « Organisation ») est la référence fonctionnelle.

## Les couches et leurs règles

| Couche | Dossier | Contient | Règle |
|---|---|---|---|
| Logique pure | `addons/bastide/core/` | ~63 classes `RefCounted` : géométrie, règles, générateurs (Spec → Layout), backends (Layout → maillages), kit nature, eau, cultures, intérieurs, relief | **Aucun nœud, aucun arbre de scène, aucun `get_tree()`, aucun singleton du moteur qui touche la scène.** Doit tourner sur un thread et dans les tests headless. Déterministe : le hasard vient de `core/random/` (seed + position). |
| Nœuds | `addons/bastide/nodes/` | Nœuds `@tool` : `BastideStructure` (extends `Path3D`) et ses sous-classes (`BastideWall`, `BastideBuilding`, `BastidePath`, `BastideTorii`, `BastideFence`, `BastidePlanting`, `BastideTerrace`, `BastideForest`, `BastidePond`, `BastideFarm`, `BastideGarden`, `BastideHill`, `BastidePlateau`, `BastideStatue`, `BastideKeep`), plus `BastideTerrain`, `BastideInteriorHost`, `BastideResultApplier` | Font le lien entre le core et la scène. Marchent dans l'éditeur **et** en jeu (`@tool`). |
| Jeu | `addons/bastide/runtime/` | Chantier, outils (construction, décor), caméra, herbe, vie, lisière, LOD de ville, jour/nuit, graphismes, sauvegarde | Peut tout utiliser. Le gameplay vit ici. |
| Styles | `addons/bastide/styles/` | Resources `BastideStyle`, `BastideWallStyle`, `BastideBuildingStyle`, `BastideRoofStyle`, `BastideGardenStyle` + presets `.tres` | Les valeurs de réglage vont dans un style, pas en dur dans un générateur. Un `.tres` ajouté dans `styles/presets/` apparaît tout seul dans la liste de l'inspecteur. |
| Démo | `demos/04_runtime/runtime_demo.gd` | Assemble le jeu : interface, sons, ambiance | Code propre à la démo, pas réutilisable par un autre jeu. |

Il n'y a **aucun autoload** : l'addon doit pouvoir se copier dans un autre projet tel quel. Ne pas en ajouter ; passer les références par `@export` (comme `site`, `camera`) ou par le chantier.

## Le pipeline d'une structure

1. Un changement (point déplacé, style, seed…) appelle `queue_rebuild()`.
2. `_queue_build()` regroupe les demandes (`_queued`, `_dirty_while_running`) et lance `_start_build()` au moment différé.
3. `_start_build()` attend si une structure dont elle dépend se calcule encore (`_lower_busy()`), puis prépare un job **pur** (`_prepare_job()` → `_make_job()` de la sous-classe) et l'envoie à `WorkerThreadPool.add_task()`. Sur le thread : génération, pose sur le relief (`BastideDrape`), niveaux de détail (`BastideMeshLod`).
4. Retour sur le thread principal par `call_deferred("_finish_build")` → `_apply()` → `BastideResultApplier.apply()` (maillages, collisions, MultiMesh), signal `rebuilt(stats)`.
5. `_tell_neighbours()` → `_notify_dependents()` : seules les voisines concernées (niveau de contexte supérieur, emprise qui touche) se régénèrent.

Une sous-classe surcharge : `_make_job()` (obligatoire, renvoie un `Callable` pur qui produit un `BastideBuildResult`), `get_points()`, `describe()` (ce que voient les voisines : `kind`, `points`/`footprint`, `doors`…), et si elle lit le voisinage `uses_context()`, `context_level()`, `describes_result()`.

**Piège principal** : capturer un nœud, `self` ou une Resource modifiable dans le job envoyé au thread. Le job ne reçoit que des copies de données (tableaux, dictionnaires, un `BastideGardenContext` copié). Voir `gather_context()` et les tests « Voisinage : une copie indépendante ».

## Le chantier et les records (gameplay de construction)

- `BastideBuildSite` possède les structures et les décrit par des **records** : de simples dictionnaires (`kind`, `points`, `closed`, `seed`, `floors`, `shape`, `door`, `height`, `variant`, `entry`, `pond_kind`, `farm_kind`…). Le format complet est en tête de `runtime/bastide_build_site.gd`.
- `apply_record(id, record)` crée, modifie ou supprime (record `null`), avec animation. `make_node(rec)` choisit la classe selon `kind`.
- **Annuler / rétablir** : `BastideBuildTool._commit(label, changes, execute, extra, merge)` range dans un `UndoRedo` des paires `[id, avant, après]` ; annuler = réappliquer l'ancien record. Toute nouvelle action du joueur doit passer par `_commit`, sinon elle ne s'annule pas.
- **Sauvegarde** : `to_data()` / `from_data()` ne manipulent que des records, et `BastideTownStore` les écrit en JSON (`user://villes`, fichier temporaire vérifié puis remplacement, copie `.bak`, corbeille).

### Checklist : ajouter un nouveau type de structure

1. Logique pure dans `core/` (générateur, layout, backend), avec ses tests dans `tests/run_core_tests.gd` (cas normal, entrées dégénérées, déterminisme, budget de triangles si pertinent).
2. Sous-classe de `BastideStructure` dans `nodes/` avec `class_name`, `@tool`, `_make_job()`, `describe()`, et le niveau de contexte si elle lit ou influence ses voisines.
3. Nouveau `kind` : commentaire du format en tête de `bastide_build_site.gd`, branche dans `make_node()`, et listes de kinds concernées (structures fermées, maisons/terrasses…). Chercher toutes les occurrences de `"kind"` avant de conclure.
4. Outil en jeu dans `bastide_build_tool.gd` (mode, raccourci, signal `mode_changed` / `hint_changed`), avec `_commit` pour l'annulation.
5. Vérifier que la sauvegarde et le rechargement gardent la structure (`to_data` → `from_data`), et qu'une ancienne sauvegarde sans ce kind se charge toujours.
6. Une partie scriptée `tools/<zone>_play.gd` sur le modèle des autres (vrais événements d'entrée, `quit(_fail)`), et une ligne dans le README (section Tests).

## Signaux

- 31 signaux, ~106 `connect()`. Nommer les signaux au passé ou en `_changed` (`placed`, `removed`, `edited`, `selection_changed`, `history_changed`).
- Un signal dont la cible peut disparaître (Resource partagée, structure supprimée) se **déconnecte** : voir le setter de `style` dans `BastideStructure` (`is_connected` → `disconnect` avant de changer).
- Le chantier et l'outil émettent ; l'interface et les sons de la démo écoutent. L'addon ne connaît pas l'interface de la démo.
- Préférer un signal à une vérification répétée dans `_process()`.

## Dépendances et taille des fichiers

- Sens à privilégier : `runtime` → `nodes` → `core`. Il existe déjà des exceptions (environ 16 fichiers de `core/` nomment une classe de `nodes/` ou `runtime/`, souvent dans un commentaire ou un appel statique comme `BastideTerrain.set_carve` ; quelques nœuds appellent `BastideTreeBody`, `BastideCityLod` ou `BastideBuildSite`). Ne pas en ajouter de nouvelles : toute référence ajoutée de `core/` vers un nœud doit être justifiée, et jamais exécutée sur le thread de génération.
- Pas de dépendance circulaire entre classes `class_name` : si deux classes s'appellent mutuellement, extraire la partie commune dans une troisième (souvent dans `core/`).
- Plusieurs fichiers dépassent 1 000 lignes (`bastide_build_tool.gd` ~2 000, `bastide_burrow_builder.gd` ~1 700, `runtime_demo.gd` ~1 600). Ne pas les faire grossir encore : une nouvelle fonctionnalité qui a sa propre logique va dans un nouveau fichier. Ne pas les découper sans demande (risque de régression élevé).
- Les scènes `.tscn` des démos sont **générées** par `tools/build_*_demo.gd` : modifier le script générateur plutôt que la scène à la main quand c'est possible.

## Style du code

- Commentaires et docstrings (`##`) en français, qui expliquent le **pourquoi** et le comportement vu en jeu.
- Variables et fonctions typées (`: int`, `-> void`, `:=`).
- Noms de nœuds en français dans les scènes (`Chantier`, `Graphismes`, `Soleil`, `Maison`, `Chemin`).
