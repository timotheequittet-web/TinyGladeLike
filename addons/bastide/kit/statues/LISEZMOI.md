# Statues par civilisation (mode kit)

Une série de statues par civilisation : un dossier par civilisation, des `.glb` dedans.

```
addons/bastide/kit/statues/
  japon/        gardien_1.glb, gardien_2.glb, bouddha.glb …
  nordique/     ...
```

- Le nom du dossier est la « civilisation » : champ `civ` d'un record `statue`
  (BastideBuildSite) ou propriété `civilisation` du nœud BastideStatue.
- `variant` choisit le modèle (ordre alphabétique des fichiers, en boucle).
- Le modèle est mis à l'échelle pour faire exactement `height` mètres (socle non
  compris), posé sur le socle procédural, et tourné vers le second point.
  Convention : le personnage regarde vers +Z dans le .glb (export glTF de Meshy et
  de Blender par défaut). S'il regarde ailleurs, tourne-le dans Blender.
- Matériaux et textures du .glb sont gardés tels quels.
- Conseils Meshy : une figure entière, pieds à plat, sans socle (le socle est fait
  ici), 20 000 à 60 000 triangles au plus (ces statues se voient de loin), texture
  2K suffisante.
- Sans modèle (dossier vide ou absent) : un gardien de pierre procédural sert de
  remplaçant.
