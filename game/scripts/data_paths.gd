class_name DataPaths
extends RefCounted
## Resolves converted external asset paths (`game/data/`) across editor runs and exported `.pck` release runtimes.

static var _resolved_dir := ""


static func data_dir() -> String:
	if not _resolved_dir.is_empty():
		return _resolved_dir
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--data-dir="):
			var raw := arg.trim_prefix("--data-dir=").strip_edges()
			if not raw.is_empty():
				_resolved_dir = raw.trim_suffix("/").trim_suffix("\\")
				return _resolved_dir
	var env_dir := OS.get_environment("EOR_DATA").strip_edges()
	if not env_dir.is_empty():
		_resolved_dir = env_dir.trim_suffix("/").trim_suffix("\\")
		return _resolved_dir
	if not OS.has_feature("template") or OS.has_feature("editor"):
		_resolved_dir = "res://data"
		return _resolved_dir
	var exe_dir := OS.get_executable_path().get_base_dir()
	var candidates := [
		exe_dir.get_base_dir().path_join("game/data"),
		exe_dir.path_join("game/data"),
		exe_dir.path_join("data"),
	]
	for cand in candidates:
		if DirAccess.dir_exists_absolute(cand):
			_resolved_dir = cand
			return _resolved_dir
	_resolved_dir = candidates[0]
	return _resolved_dir


static func path(rel: String) -> String:
	var clean := rel
	if clean.begins_with("res://data/"):
		clean = clean.substr(11)
	elif clean == "res://data":
		clean = ""
	elif clean.begins_with("/"):
		clean = clean.substr(1)
	var base := data_dir()
	return base if clean.is_empty() else base.path_join(clean)


static func is_hd_path(p: String) -> bool:
	var norm := p.replace("\\", "/")
	var hd_base := path("hd/").replace("\\", "/")
	return norm.begins_with(hd_base) or norm.contains("/data/hd/")
