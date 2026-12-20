---
name: godot-rendering
description: Shaders et rendu de TinyGladeLike (Godot 4.7.2, Forward+ avec compatibilité Compatibility) — Godot Shading Language, shaders spatial, ShaderMaterial, INSTANCE_CUSTOM et MultiMesh, herbe, eau, feuillage, transparence, lumières, ombres, environnement (SSAO, SSIL, brouillard volumétrique, glow), particules, réglages graphiques BastideGraphics. Utiliser pour créer ou modifier un .gdshader, un matériau, l'éclairage, l'ambiance ou un effet visuel.
---

# Rendu et shaders

```bash
G="C:/Users/timot/Documents/Godot/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"
P="C:/Users/timot/Documents/Tinygladelike/TinyGladeLike"
```

## Contraintes du projet

- **Forward+** est le renderer du projet, mais le README promet que tout **fonctionne aussi en Compatibility** (OpenGL, et export web). Donc :
  - **pas de compute shaders, pas de `RenderingDevice`** dans le jeu ;
  - toute fonctionnalité réservée à Forward+ (SDFGI, SSIL, SSR, brouillard volumétrique…) doit rester **optionnelle** et passer par `BastideGraphics`, jamais être indispensable à l'image ;
  - `bastide_water.gdshader` lit `hint_screen_texture` et `hint_depth_texture` : c'est le shader le plus fragile en Compatibility. Toute modification de l'eau se vérifie dans les deux renderers.
- **Ambiance entièrement procédurale** : aucune texture importée, aucun fichier son. Couleurs, bruit et motifs sont calculés dans les shaders. Ne pas ajouter de textures sans demande.
- Pas de paramètres globaux de shader (`shader_globals`) dans le projet : les valeurs partagées passent par les uniforms des matériaux.

## Inventaire (20 shaders, tous `spatial`)

| Famille | Fichiers (`addons/bastide/shaders/` sauf mention) | Particularités |
|---|---|---|
| Matériaux de construction | `stone`, `wood`, `tile`, `gravel`, `soil`, `turf` | opaques, `diffuse_burley`, `cull_back` |
| Végétation | `grass`, `grass_painted`, `foliage`, `bark`, `crown` | herbe en `cull_disabled` + vent ; `crown` en `skip_vertex_transform` (sommets en espace vue) et `ALPHA_SCISSOR` ; include partagé `bastide_meadow.gdshaderinc` |
| Eau et vie | `water`, `koi`, `firefly`, `flyer` | animation entièrement GPU par `INSTANCE_CUSTOM` (phase, vitesse, rayon…) : le CPU ne fait rien image après image |
| Décor posé à la main | `decor` | teinte et phase par instance dans `INSTANCE_CUSTOM` (rgb = teinte, a = phase) |
| Outils de construction | `runtime/bastide_ground_ink`, `handle`, `highlight` | `unshaded`, sans ombre, transparents |
| Sol de la démo | `demos/04_runtime/ground.gdshader` | |

Avant de créer un shader, vérifier si une famille existante peut le couvrir avec un uniform de plus.

## Conventions de code

- En-tête : un commentaire en français qui explique **ce que fait le shader et ce que contiennent les attributs** (UV, UV2, COLOR, INSTANCE_CUSTOM). Les shaders existants le font tous : garder ce niveau d'explication.
- Uniforms de couleur avec `: source_color`. Valeurs par défaut toujours renseignées, pour que le matériau soit beau sans réglage.
- Les shaders se chargent avec `preload("res://addons/bastide/shaders/xxx.gdshader")` dans une constante, et les `ShaderMaterial` sont **mis en cache** dans une variable statique (`static var _mat`, `static var _materials := {}`), protégée par un `Mutex` statique quand elle peut être remplie depuis un thread. Ne pas créer un nouveau matériau par objet : ça casse le regroupement des appels de dessin.
- Variation par objet dans un MultiMesh → `INSTANCE_CUSTOM` (activer `use_custom_data` sur le MultiMesh), pas un matériau par instance.
- Animation (vent, nage, battement d'ailes, scintillement) → dans le `vertex()` avec `TIME`, pas dans un `_process()` GDScript.

## Coût du rendu : à surveiller

- **Transparence** (`ALPHA`, `blend_*`, `depth_draw_never`) : pas de tri efficace, overdraw, pas d'ombre reçue correcte. Préférer `ALPHA_SCISSOR` (découpe) pour le feuillage, comme `crown`.
- **`cull_disabled`** double le travail des fragments : seulement pour les éléments vraiment fins (brins, feuilles, ailes).
- **Ombres** : un petit objet nombreux (fleurs, cailloux, brins) ne doit pas projeter d'ombre (`cast_shadow = SHADOW_CASTING_SETTING_OFF`). Les ombres des grandes villes sont déjà allégées (rues sans ombre, relief ombré par une grille 16 fois plus légère).
- **Lumières** : des `OmniLight3D` sont créées par code (lanternes, intérieurs, voir `core/light/` et `bastide_interior_lighting.gd`). En Forward+ le coût dépend du nombre de lumières qui touchent chaque objet ; donner une portée (`omni_range`) courte et couper les ombres des lumières secondaires.
- **Distances d'affichage** : tout objet de décor a un `visibility_range_end` multiplié par `BastideGraphics.detail`. Un nouvel objet doit suivre la même règle.
- **Particules** : le projet utilise des `CPUParticles3D` (fumées des maisons dans `BastideLife`, vapeur des sources chaudes dans `BastidePond`, poussière du chantier). Passer en `GPUParticles3D` est possible et fonctionne aussi en Compatibility, mais seulement si une mesure montre un gain.
- **Environnement** : SSAO, SSIL, brouillard volumétrique, glow et FSR sont pilotés par `BastideGraphics` (niveaux Bas / Moyen / Haut / Ultra, touche F4, compteur F3). Toute nouvelle option coûteuse s'ajoute **là**, avec une valeur par niveau, et pas en dur dans l'environnement.

## Vérifier un changement de rendu

1. Le shader compile : charger la scène qui l'utilise. Une erreur de shader apparaît dans la sortie comme `SHADER ERROR` :
   ```bash
   "$G" --headless --path "$P" -s tests/run_core_tests.gd 2>&1 | grep -n "SHADER ERROR\|ERROR:"
   ```
   En headless, certains shaders ne sont compilés qu'au premier rendu : pour être sûr, utiliser un script de captures **avec fenêtre**.
2. Captures **avant/après** avec le script de la zone (`tools/*_shots.gd`, `tools/screenshot.gd`, `tools/lod_shots.gd`, `tools/grass_shots.gd`, `tools/ambiance_shots.gd`…), dans deux dossiers séparés, puis les regarder et décrire la différence.
3. Coût : `tools/perf_probe.gd` avant/après (skill `godot-performance`), surtout pour l'herbe, le feuillage et l'eau qui couvrent beaucoup de pixels.
4. Compatibility : pour un changement dans `water`, la transparence ou l'environnement, signaler qu'il faut vérifier le rendu en Compatibility (Projet > Paramètres > Rendu > Méthode de rendu), ou le lancer avec `--rendering-method gl_compatibility`.
