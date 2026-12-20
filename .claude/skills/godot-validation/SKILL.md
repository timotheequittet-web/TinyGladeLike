---
name: godot-validation
description: Procédure de validation d'une modification dans TinyGladeLike (Godot 4.7.2, GDScript) — contrôle de syntaxe, tests headless du core (run_core_tests.gd), parties scriptées *_play.gd par zone, captures, détection des régressions. Utiliser après toute modification de .gd, .gdshader, .tscn ou .tres, avant d'annoncer qu'une tâche est terminée, ou quand on demande de tester, vérifier, valider ou chercher une régression.
---

# Validation d'une modification (QA)

Objectif : prouver qu'une modification marche **et** qu'elle n'a rien cassé, avec des sorties de commandes réelles. Ne jamais écrire « testé » ou « ça marche » sans avoir lancé les commandes ci-dessous et lu leur résultat.

```bash
G="C:/Users/timot/Documents/Godot/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
P="C:/Users/timot/Documents/Tinygladelike/TinyGladeLike"
```

Le projet n'utilise **pas GUT** : il a son propre framework (`tests/run_core_tests.gd`, fonction `check(cond, label)`). Ne pas installer GUT.

## Étape 0 — Référence avant de toucher au code

Pour une tâche non triviale, lancer les tests du core **avant** de modifier, pour savoir si un échec vient de toi ou existait déjà :

```bash
"$G" --headless --path "$P" -s tests/run_core_tests.gd > "<scratch>/avant.log" 2>&1; echo "exit=$?"
tail -1 "<scratch>/avant.log"   # attendu : « N vérifications, 0 échec(s) »
```

Noter aussi `git -C "$P" status --short` : des fichiers sont souvent déjà modifiés en dehors de ta tâche : ne pas y toucher.

## Étape 1 — Syntaxe (automatique)

Le hook `.claude/hooks/check_gd.py` vérifie chaque `.gd` modifié avec `--check-only`. S'il signale une erreur, la corriger **immédiatement**, avant toute autre modification. Pour vérifier à la main :

```bash
"$G" --headless --path "$P" --check-only -s res://addons/bastide/runtime/bastide_grass.gd; echo "exit=$?"
```

`--check-only` ne vérifie pas les shaders ni les scènes : ce sont les étapes 2 et 3 qui les chargent.

## Étape 2 — Tests du core (toujours)

```bash
"$G" --headless --path "$P" -s tests/run_core_tests.gd > "<scratch>/apres.log" 2>&1; echo "exit=$?"
grep -n "ÉCHEC\|SCRIPT ERROR\|ERROR:" "<scratch>/apres.log"
tail -1 "<scratch>/apres.log"
```

- `exit=0` et `0 échec(s)` sont obligatoires.
- Le nombre de vérifications ne doit **pas baisser** (sinon un test a été sauté ou supprimé).
- Toute ligne `SCRIPT ERROR` ou `ERROR:` est à expliquer, même si l'exit vaut 0.

**Nouvelle règle dans `core/` → nouveau test.** Ajouter une fonction `_test_xxx()` dans `tests/run_core_tests.gd`, l'appeler dans `_init()` à côté des tests de la même famille, et utiliser `check(condition, "phrase en français qui décrit le comportement attendu")`. Tester aussi les entrées dégénérées (tracé vide, un seul point, points confondus) et le déterminisme (même seed = même résultat).

## Étape 3 — Parties scriptées de la zone touchée

Elles simulent la vraie souris et renvoient un code de sortie égal au nombre d'échecs (`0` = tout passe). Lancer celles de la zone modifiée :

| Zone modifiée | Script | Headless ? |
|---|---|---|
| Construction en jeu (tracé, poignées, annuler) — `runtime/bastide_build_tool.gd`, `bastide_build_site.gd` | `runtime_play.gd` | non (fenêtre) |
| Déplacer une maison sans régénérer | `move_play.gd` | oui |
| Rotation d'une maison | `rotation_play.gd` | oui |
| Accrochage entre bâtiments, portes de liaison | `attach_play.gd` | oui |
| Annexe contre une maison | `annex_play.gd` | oui |
| Portes, engawa | `door_play.gd` | oui |
| Jardin japonais (chemins, torii, clôtures) | `garden_play.gd` | non |
| Terrasses, portails | `terrace_play.gd` | non |
| Forêts, arbres | `forest_play.gd` | non |
| Collisions des troncs | `tree_collision_test.gd` | oui |
| Étangs, sources chaudes, ponts | `pond_play.gd` | oui |
| Cultures (potager, rizière, thé) | `farm_play.gd` | oui |
| Intérieurs (entrer, monter) | `interior_play.gd` (ajouter `--fixed-fps 60`) | oui |
| Escaliers (hauteur de pas) | `stairs_play.gd` | oui |
| Mode Décor | `decor_play.gd` | oui |
| « Mes villes » (sauvegarde) | `towns_play.gd` | oui |
| Monde qui s'étend (frontière) | `frontier_play.gd` | oui |
| Voisinage (qui se régénère) — `nodes/bastide_structure.gd` | `voisinage_check.gd` | oui |
| Lisière sauvage | `lisiere_check.gd` | oui |

```bash
"$G" --headless --path "$P" -s tools/move_play.gd -- "<scratch>/captures"; echo "exit=$?"
# sans --headless pour les scripts marqués « non » : une fenêtre Godot s'ouvre sur l'écran
```

Une modification de `nodes/bastide_structure.gd`, de `core/geometry/` ou de `core/rules/` touche presque tout : lancer au minimum `voisinage_check.gd`, `move_play.gd` et `runtime_play.gd`.

## Étape 4 — Rendu visuel (si shader, style, matériau ou maillage)

Les tests ne voient pas une erreur de rendu. Prendre des captures avant/après avec le script de la zone (les `*_shots.gd` ou `tools/screenshot.gd`) dans deux dossiers séparés, puis les **regarder** (outil Read sur les PNG) et les comparer. Décrire concrètement ce qui a changé.

## Étape 5 — Performance (si la modification touche une boucle par image, une génération ou le rendu)

Suivre la skill `godot-performance` : mesure avant, mesure après, mêmes paramètres.

## Rapport de validation

Terminer par un tableau court et honnête (exemple de format) :

| Vérification | Commande | Résultat |
|---|---|---|
| Syntaxe | hook / `--check-only` | ok |
| Tests du core | `run_core_tests.gd` | 672 vérifications, 0 échec (avant : 670) |
| Partie scriptée | `move_play.gd` | exit 0 |
| Non vérifié | rendu en Compatibility | à vérifier à la main dans l'éditeur |

Écrire clairement ce qui **n'a pas** été vérifié. Un échec qui existait avant ta modification se signale, mais ne se « corrige » pas sans demande.
