class_name BastideTownStore
extends RefCounted
## Les villes du joueur : un fichier JSON par ville, dans un dossier (user://villes).
##
## Pensé pour qu'on ne perde jamais une ville :
##  - une sauvegarde s'écrit d'abord dans un fichier temporaire, relu et vérifié,
##    puis prend la place de l'ancienne, qui reste à côté en copie de secours
##    (« .bak ») ; load_town() se rabat sur elle si le fichier principal est abîmé ;
##  - « supprimer » déplace la ville dans le sous-dossier « corbeille » ;
##  - la dernière ville ouverte est retenue pour le prochain lancement.
## Le nom d'une ville est le nom de son fichier : le joueur retrouve ses villes
## telles quelles dans le dossier.
##
## Aucune dépendance au reste de l'addon : les données sont celles qu'on lui donne
## (BastideBuildSite.to_data(), objets de décor…). save_town() peut tourner sur un fil
## de calcul (les écritures sont mises à la file).

const EXT := ".json"
const TRASH := "corbeille"
const LAST_FILE := "derniere.txt"
const MAX_NAME := 40
## Caractères interdits dans un nom de fichier (Windows compris).
const FORBIDDEN := "\\/:*?\"<>|"
const RESERVED := ["con", "prn", "aux", "nul", "com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9",
	"lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9"]

var dir := "user://villes"
var _mutex := Mutex.new()


func _init(folder := "user://villes") -> void:
	dir = folder


## Nom utilisable comme nom de ville et de fichier ("" si rien n'en reste).
static func clean_name(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text[i]
		if c.unicode_at(0) < 32 or FORBIDDEN.contains(c):
			continue
		out += c
	out = out.strip_edges()
	while out.ends_with("."):
		out = out.substr(0, out.length() - 1).strip_edges()
	if out.length() > MAX_NAME:
		out = out.substr(0, MAX_NAME).strip_edges()
	if RESERVED.has(out.to_lower()):
		out = "Ville " + out
	return out


## Chemin du fichier d'une ville.
func path_of(town: String) -> String:
	return dir.path_join(town + EXT)


## Villes enregistrées, la plus récemment modifiée d'abord :
## [{"name", "path", "modified" (heure Unix)}].
func list() -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(EXT):
			var p := dir.path_join(f)
			out.append({"name": f.trim_suffix(EXT), "path": p, "modified": int(FileAccess.get_modified_time(p))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["modified"]) != int(b["modified"]):
			return int(a["modified"]) > int(b["modified"])
		return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0)
	return out


## Vrai si une ville porte ce nom (sans tenir compte de la casse, comme Windows).
func has(town: String) -> bool:
	return _existing(town) != ""


## Le nom tel qu'il est écrit sur le disque ("" si la ville n'existe pas).
func _existing(town: String) -> String:
	var want := town.to_lower()
	var d := DirAccess.open(dir)
	if d == null:
		return ""
	for f in d.get_files():
		if f.ends_with(EXT) and f.trim_suffix(EXT).to_lower() == want:
			return f.trim_suffix(EXT)
	return ""


## Un nom libre à partir de `base` : « Ma ville », « Ma ville 2 », « Ma ville 3 »…
func unique_name(base: String) -> String:
	var stem := clean_name(base)
	if stem == "":
		stem = "Ma ville"
	if not has(stem):
		return stem
	var n := 2
	while has("%s %d" % [stem, n]):
		n += 1
	return "%s %d" % [stem, n]


## Enregistre une ville (la crée ou la remplace). L'ancienne version reste en
## copie de secours. Renvoie OK, ou l'erreur (rien n'est alors perdu).
func save_town(town: String, data: Dictionary) -> Error:
	if clean_name(town) != town or town == "":
		return ERR_INVALID_PARAMETER
	var text := JSON.stringify(data)
	_mutex.lock()
	var err := _write(town, text)
	_mutex.unlock()
	return err


func _write(town: String, text: String) -> Error:
	var e := DirAccess.make_dir_recursive_absolute(dir)
	if e != OK and not DirAccess.dir_exists_absolute(dir):
		return e
	var path := path_of(town)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	var werr := f.get_error()
	f.close()
	# Le fichier temporaire est relu : s'il est tronqué (disque plein…), on s'arrête
	# là et l'ancienne sauvegarde reste intacte.
	if werr != OK or FileAccess.get_file_as_string(tmp).length() != text.length():
		DirAccess.remove_absolute(tmp)
		return werr if werr != OK else ERR_FILE_CORRUPT
	if FileAccess.file_exists(path):
		var bak := path + ".bak"
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		e = DirAccess.rename_absolute(path, bak)
		if e != OK:
			DirAccess.remove_absolute(tmp)
			return e
	e = DirAccess.rename_absolute(tmp, path)
	if e != OK and FileAccess.file_exists(path + ".bak"):
		# Rien ne doit manquer : l'ancienne version reprend sa place.
		DirAccess.rename_absolute(path + ".bak", path)
	return e


## Les données d'une ville (Dictionary ou Array), ou null si elle est introuvable
## ou illisible. Si le fichier est abîmé, la copie de secours est essayée.
func load_town(town: String) -> Variant:
	var real := _existing(town)
	if real == "":
		return null
	var path := path_of(real)
	for p: String in [path, path + ".bak"]:
		if not FileAccess.file_exists(p):
			continue
		# (JSON.new().parse : un fichier abîmé ne remplit pas le journal d'erreurs.)
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(p)) == OK and (json.data is Dictionary or json.data is Array):
			return json.data
	return null


## Renomme une ville. Renvoie son nouveau nom, ou "" si c'est impossible (nom vide
## ou déjà pris).
func rename(town: String, new_name: String) -> String:
	var real := _existing(town)
	var target := clean_name(new_name)
	if real == "" or target == "":
		return ""
	if target == real:
		return real
	# Changer seulement la casse (« ma ville » → « Ma ville ») est permis.
	if target.to_lower() != real.to_lower() and has(target):
		return ""
	var was_last := _last_written().to_lower() == real.to_lower()
	_mutex.lock()
	var e := DirAccess.rename_absolute(path_of(real), path_of(target))
	if e == OK and FileAccess.file_exists(path_of(real) + ".bak"):
		DirAccess.rename_absolute(path_of(real) + ".bak", path_of(target) + ".bak")
	_mutex.unlock()
	if e != OK:
		return ""
	if was_last:
		set_last(target)
	return target


## Copie une ville sous un nom libre (« Ma ville (copie) »). Renvoie ce nom, ou "".
func duplicate_town(town: String) -> String:
	var real := _existing(town)
	if real == "":
		return ""
	var target := unique_name(clean_name(real.substr(0, MAX_NAME - 8) + " (copie)"))
	_mutex.lock()
	var e := DirAccess.copy_absolute(path_of(real), path_of(target))
	_mutex.unlock()
	return target if e == OK else ""


## Retire une ville de la liste : son fichier part dans le sous-dossier « corbeille »
## (on peut l'en ressortir à la main). Vrai si c'est fait.
func remove(town: String) -> bool:
	var real := _existing(town)
	if real == "":
		return false
	var trash := dir.path_join(TRASH)
	DirAccess.make_dir_recursive_absolute(trash)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", " ")
	_mutex.lock()
	var e := DirAccess.rename_absolute(path_of(real), trash.path_join("%s (%s)%s" % [real, stamp, EXT]))
	if e == OK and FileAccess.file_exists(path_of(real) + ".bak"):
		DirAccess.remove_absolute(path_of(real) + ".bak")
	_mutex.unlock()
	if e == OK and _last_written().to_lower() == real.to_lower():
		set_last("")
	return e == OK


## Dernière ville ouverte ("" si aucune, ou si elle n'existe plus).
func last() -> String:
	var town := _last_written()
	return _existing(town) if town != "" else ""


func _last_written() -> String:
	var p := dir.path_join(LAST_FILE)
	return FileAccess.get_file_as_string(p).strip_edges() if FileAccess.file_exists(p) else ""


func set_last(town: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join(LAST_FILE), FileAccess.WRITE)
	if f:
		f.store_string(town)
		f.close()


## « à l'instant », « il y a 5 min », « hier », « le 3 décembre »… pour la liste.
static func ago(modified: int, now := -1) -> String:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var s := maxi(now - modified, 0)
	if s < 90:
		return "à l'instant"
	if s < 3600:
		return "il y a %d min" % int(round(s / 60.0))
	if s < 86400:
		return "il y a %d h" % int(round(s / 3600.0))
	if s < 2 * 86400:
		return "hier"
	if s < 7 * 86400:
		return "il y a %d jours" % int(s / 86400)
	var months := ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
	var d := Time.get_datetime_dict_from_unix_time(modified)
	return "le %d %s" % [int(d["day"]), months[int(d["month"]) - 1]]
