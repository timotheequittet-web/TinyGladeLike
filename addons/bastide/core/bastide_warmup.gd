@tool
class_name BastideWarmup
extends RefCounted
## Tout ce que les fils de calcul ne doivent jamais créer eux-mêmes, préparé une
## fois sur le fil principal : les modèles du kit (.glb) et les matériaux standards.
##
## Pourquoi : créer ou régler un StandardMaterial3D (et charger un .glb en crée)
## prend un verrou global de Godot, celui des shaders de ces matériaux. Si le fil
## principal est en train de compiler un de ces shaders, il tient ce verrou et
## attend une tâche de compilation ; cette tâche attend un fil de calcul libre ;
## et ce fil, c'est le nôtre, bloqué sur le verrou. Plus personne n'avance : le
## jeu se fige pour de bon. Vu une fois sur un rendu (processeur à 4 fils, donc
## une seule place pour les tâches de fond) ; rare, mais sans remède une fois pris.
##
## Avec prepare(), plus aucun fil de calcul ne touche à ce verrou : les modèles
## sont déjà en cache (≈ 0,1 s au lancement, une fois) et les matériaux existent.

static var _done := false


## À appeler sur le fil principal avant de lancer le moindre calcul en arrière-plan.
## Sans effet après la première fois.
static func prepare() -> void:
	if _done:
		return
	_done = true
	BastideKitNature.preload_models()
	BastideKitNature.plant_material()
	BastideKitNature.trunk_material()
	BastideHouseDressing.ivy_material()
	BastideInteriorLighting.materials()
	BastidePondBuilder.lily_material()
	BastideFarmBuilder.cloth_material()
