extends Node
class_name UltraPhotorealPackManager

## UltraPhotorealPackManager
## Manages the optional desktop-only `ultra_photoreal_pack.pck` (~3.5-5.5 GB) so mobile
## builds carry +0 MB of Ultra 2K/4K textures, scanned glTF trees, HDRIs, and LiDAR tiles.
## Exposes `res://UltraAssets/...` dynamically via ProjectSettings.load_resource_pack(..., false).

signal download_progress(bytes_downloaded: int, total_bytes: int, ratio: float)
signal download_completed(success: bool, message: String)
signal pack_mounted(success: bool)

const PACK_DIR := "user://dlc"
const PACK_FILENAME := "ultra_photoreal_pack.pck"
const PACK_USER_PATH := "user://dlc/ultra_photoreal_pack.pck"
const PACK_TEMP_PATH := "user://dlc/ultra_photoreal_pack.pck.part"
const PACK_MOUNT_PREFIX := "res://UltraAssets/"
const MANIFEST_PATH := "res://UltraAssets/manifest.json"
const TREE_MANIFEST_PATH := "res://UltraAssets/trees/tree_manifest.json"
const TREE_MANIFEST_V4_PATH := "res://UltraAssets/trees_v4/tree_manifest_v4.json"
const PHASE6_MANIFEST_PATH := "res://UltraAssets/phase6_manifest.json"
const DEFAULT_PACK_SIZE_LABEL := "1.5-2.5 GB"

enum PackState {
	NOT_INSTALLED,
	INSTALLED_UNMOUNTED,
	DOWNLOADING,
	VERIFYING,
	MOUNTED,
	FAILED,
}

static var _is_mounted: bool = false
static var _mounted_manifest: Dictionary = {}
static var _override_pack_path: String = ""
static var _material_tex_cache: Dictionary = {}
static var _tree_manifest: Dictionary = {}
static var _tree_manifest_v4: Dictionary = {}
static var _tree_mesh_cache: Dictionary = {}
static var _tree_mesh_cache_v4: Dictionary = {}
static var _tree_impostor_cache: Dictionary = {}
static var _tree_impostor_cache_v4: Dictionary = {}
static var _phase6_manifest: Dictionary = {}
static var _glb_mesh_cache: Dictionary = {}
static var _glb_scene_cache: Dictionary = {}

var _http: HTTPRequest = null
var _state: PackState = PackState.NOT_INSTALLED
var _expected_sha256: String = ""
var _last_error: String = ""
var _bytes_downloaded: int = 0
var _total_bytes: int = 0
var _poll_timer: float = 0.0


static func get_pack_path() -> String:
	return _override_pack_path if not _override_pack_path.is_empty() else PACK_USER_PATH


static func set_override_pack_path_for_tests(path: String) -> void:
	_override_pack_path = path


static func reset_runtime_state_for_tests() -> void:
	_is_mounted = false
	_mounted_manifest.clear()
	_override_pack_path = ""
	_material_tex_cache.clear()
	_tree_manifest.clear()
	_tree_manifest_v4.clear()
	_tree_mesh_cache.clear()
	_tree_mesh_cache_v4.clear()
	_tree_impostor_cache.clear()
	_tree_impostor_cache_v4.clear()
	_phase6_manifest.clear()
	_glb_mesh_cache.clear()
	_glb_scene_cache.clear()


static func is_pack_installed(path: String = "") -> bool:
	var target := path if not path.is_empty() else get_pack_path()
	if FileAccess.file_exists(target):
		return true
	var abs_path := ProjectSettings.globalize_path(target)
	return FileAccess.file_exists(abs_path)


static func is_pack_mounted() -> bool:
	if _is_mounted:
		return true
	if not _override_pack_path.is_empty():
		return false
	if ResourceLoader.exists(MANIFEST_PATH) or FileAccess.file_exists(MANIFEST_PATH):
		_is_mounted = true
		return true
	return false


static func get_static_status_label() -> String:
	if is_pack_mounted():
		var ver := str(_mounted_manifest.get("version", ""))
		if ver.is_empty():
			return "Installed & Mounted"
		return "Mounted (v%s)" % ver
	if is_pack_installed():
		return "Downloaded (Ready to Mount)"
	return "Not Installed (~%s desktop pack; High fallback for v2 assets)" % DEFAULT_PACK_SIZE_LABEL


static func get_effective_asset_tier(requested_quality: String) -> String:
	if requested_quality != "Ultra":
		return requested_quality
	if is_pack_mounted():
		return "Ultra"
	return "High"


static func verify_sha256(path: String, expected_hex: String) -> bool:
	var clean_expected := expected_hex.strip_edges().to_lower()
	if clean_expected.is_empty():
		return false
	var actual := FileAccess.get_sha256(path)
	if actual.is_empty():
		actual = FileAccess.get_sha256(ProjectSettings.globalize_path(path))
	return not actual.is_empty() and actual.to_lower() == clean_expected


static func mount_pack(path: String = "") -> bool:
	var target := path if not path.is_empty() else get_pack_path()
	var resolved := target
	if not FileAccess.file_exists(resolved):
		resolved = ProjectSettings.globalize_path(target)
	if not FileAccess.file_exists(resolved):
		push_warning("[UltraPack] Pack file not found: %s" % target)
		return false

	# replace_files=false ensures base app resources can never be shadowed by DLC
	var ok := ProjectSettings.load_resource_pack(resolved, false)
	if not ok:
		push_warning("[UltraPack] ProjectSettings.load_resource_pack failed for: %s" % resolved)
		return false

	_is_mounted = true
	_mounted_manifest = _read_manifest()
	_tree_manifest = _read_tree_manifest()
	print("[UltraPack] Mounted %s (manifest keys: %d, tree assets: %d)" % [resolved, _mounted_manifest.size(), get_tree_assets().size()])
	return true


static func ensure_mounted_if_present() -> bool:
	if is_pack_mounted():
		return true
	if is_pack_installed():
		return mount_pack()
	return false


static func _read_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	if raw.is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


static func get_mounted_manifest() -> Dictionary:
	return _mounted_manifest.duplicate(true)


static func get_material_manifest() -> Dictionary:
	if not is_pack_mounted():
		return {}
	if _mounted_manifest.is_empty():
		_mounted_manifest = _read_manifest()
	var surfaces = _mounted_manifest.get("surfaces", {})
	return surfaces if surfaces is Dictionary else {}


static func has_material_set(surface_id: String) -> bool:
	var surfaces := get_material_manifest()
	return surfaces.has(surface_id)


static func load_pbr_material_set(surface_id: String) -> Dictionary:
	if not is_pack_mounted():
		return {}
	if _material_tex_cache.has(surface_id):
		return _material_tex_cache[surface_id] as Dictionary
	var surfaces := get_material_manifest()
	if not surfaces.has(surface_id):
		return {}
	var spec = surfaces[surface_id]
	if not (spec is Dictionary):
		return {}

	var alb_tex := _load_pack_texture(str(spec.get("albedo", "")), true)
	var nrm_tex := _load_pack_texture(str(spec.get("normal", "")), true)
	var orm_tex := _load_pack_texture(str(spec.get("orm", "")), true)
	if alb_tex == null or nrm_tex == null or orm_tex == null:
		return {}

	var entry := {
		"id": surface_id,
		"name": str(spec.get("name", surface_id)),
		"albedo": alb_tex,
		"normal": nrm_tex,
		"orm": orm_tex,
		"tile_size_m": float(spec.get("tile_size_m", 2.0)),
		"roughness_floor": float(spec.get("roughness_floor", 0.80)),
		"pom_depth": float(spec.get("pom_depth", 0.025)),
		"provenance": str(spec.get("provenance", "unknown")),
	}
	_material_tex_cache[surface_id] = entry
	return entry


static func _read_tree_manifest() -> Dictionary:
	if not FileAccess.file_exists(TREE_MANIFEST_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(TREE_MANIFEST_PATH)
	if raw.is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


static func get_tree_manifest() -> Dictionary:
	if not is_pack_mounted():
		return {}
	if _tree_manifest.is_empty():
		_tree_manifest = _read_tree_manifest()
	return _tree_manifest.duplicate(true)


static func get_tree_assets() -> Dictionary:
	if not is_pack_mounted():
		return {}
	if _tree_manifest.is_empty():
		_tree_manifest = _read_tree_manifest()
	var assets = _tree_manifest.get("assets", {})
	return assets if assets is Dictionary else {}


static func has_tree_asset(asset_id: String) -> bool:
	return get_tree_assets().has(asset_id)


static func is_hyperreal_trees_requested() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("ultra_tree_tier"):
				return str(rs.settings["ultra_tree_tier"].value).to_lower().contains("v4")
	return false


static func _read_tree_manifest_v4() -> Dictionary:
	if not FileAccess.file_exists(TREE_MANIFEST_V4_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(TREE_MANIFEST_V4_PATH)
	if raw.is_empty():
		return {}
	var parsed = JSON.parse_string(raw)
	return parsed if parsed is Dictionary else {}


static func get_tree_manifest_v4() -> Dictionary:
	if _tree_manifest_v4.is_empty():
		_tree_manifest_v4 = _read_tree_manifest_v4()
	return _tree_manifest_v4.duplicate(true)


static func get_tree_assets_v4() -> Dictionary:
	if _tree_manifest_v4.is_empty():
		_tree_manifest_v4 = _read_tree_manifest_v4()
	var assets = _tree_manifest_v4.get("assets", {})
	return assets if assets is Dictionary else {}


static func has_tree_v4_for_species(species_name: String) -> bool:
	if species_name.is_empty():
		return false
	var assets := get_tree_assets_v4()
	for aid in assets.keys():
		var spec = assets[aid]
		if spec is Dictionary and str(spec.get("species", "")) == species_name:
			return true
	return false


static func get_tree_v4_variants_for_species(species_name: String) -> Array[String]:
	var out: Array[String] = []
	var assets := get_tree_assets_v4()
	for aid in assets.keys():
		var spec = assets[aid]
		if spec is Dictionary and str(spec.get("species", "")) == species_name:
			out.append(str(aid))
	out.sort()
	return out


static func load_tree_v4_lod_mesh(asset_id: String, lod: int = 0) -> ArrayMesh:
	var clamped_lod := clampi(lod, 0, 2)
	var key := "v4_%s_lod%d" % [asset_id, clamped_lod]
	if _tree_mesh_cache_v4.has(key):
		return _tree_mesh_cache_v4[key] as ArrayMesh
	var assets := get_tree_assets_v4()
	if not assets.has(asset_id):
		return null
	var spec: Dictionary = assets[asset_id]
	var lods: Dictionary = spec.get("lods", {})
	var path := str(lods.get("lod%d" % clamped_lod, ""))
	if path.is_empty():
		return null
	var mesh: ArrayMesh = null
	if FileAccess.file_exists(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var abs_p := ProjectSettings.globalize_path(path)
		if doc.append_from_file(abs_p, state) == OK:
			var gen := doc.generate_scene(state)
			if gen != null:
				mesh = _extract_first_array_mesh(gen)
				if mesh != null:
					mesh = mesh.duplicate() as ArrayMesh
				gen.free()
	if mesh == null and ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is PackedScene:
			var inst := (loaded as PackedScene).instantiate()
			if inst != null:
				mesh = _extract_first_array_mesh(inst)
				if mesh != null:
					mesh = mesh.duplicate() as ArrayMesh
				inst.free()
		elif loaded is ArrayMesh:
			mesh = (loaded as ArrayMesh).duplicate() as ArrayMesh
	if mesh != null:
		_tree_mesh_cache_v4[key] = mesh
	return mesh


static func load_tree_v4_impostor_data(asset_id: String) -> Dictionary:
	if _tree_impostor_cache_v4.has(asset_id):
		return _tree_impostor_cache_v4[asset_id] as Dictionary
	var assets := get_tree_assets_v4()
	if not assets.has(asset_id):
		return {}
	var spec: Dictionary = assets[asset_id]
	var imp = spec.get("impostor", {})
	if not (imp is Dictionary) or imp.is_empty():
		return {}
	var alb := _load_pack_texture(str(imp.get("albedo", "")), true)
	var nrm := _load_pack_texture(str(imp.get("normal", "")), true)
	var rt := _load_pack_texture(str(imp.get("rough_trans", "")), true)
	if alb == null or nrm == null:
		return {}
	var off_arr: Array = imp.get("offset", [0.0, 5.5, 0.0])
	var entry := {
		"asset_id": asset_id,
		"albedo": alb,
		"normal": nrm,
		"rough_trans": rt,
		"frames": int(imp.get("frames", 16)),
		"scale": float(imp.get("scale", 6.0)),
		"offset": Vector3(
			float(off_arr[0]) if off_arr.size() > 0 else 0.0,
			float(off_arr[1]) if off_arr.size() > 1 else 5.5,
			float(off_arr[2]) if off_arr.size() > 2 else 0.0
		),
		"is_conifer": float(spec.get("is_conifer", 0.0)),
	}
	_tree_impostor_cache_v4[asset_id] = entry
	return entry


static func get_tree_assets_for_biome(biome_id: String) -> Array:
	var out: Array = []
	var assets := get_tree_assets()
	for aid in assets.keys():
		var spec = assets[aid]
		if spec is Dictionary:
			var biomes: Array = spec.get("biomes", [])
			if biomes.has(biome_id):
				out.append(str(aid))
	out.sort()
	return out


static func _extract_first_array_mesh(node: Node) -> ArrayMesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var m := (node as MeshInstance3D).mesh
		if m is ArrayMesh:
			return m as ArrayMesh
	for child in node.get_children():
		var found := _extract_first_array_mesh(child)
		if found != null:
			return found
	return null


static func load_tree_lod_mesh(asset_id: String, lod: int = 0) -> ArrayMesh:
	if not is_pack_mounted():
		return null
	var clamped_lod := clampi(lod, 0, 2)
	var key := "%s_lod%d" % [asset_id, clamped_lod]
	if _tree_mesh_cache.has(key):
		return _tree_mesh_cache[key] as ArrayMesh
	var assets := get_tree_assets()
	if not assets.has(asset_id):
		return null
	var spec: Dictionary = assets[asset_id]
	var lods: Dictionary = spec.get("lods", {})
	var path := str(lods.get("lod%d" % clamped_lod, ""))
	if path.is_empty():
		path = str(lods.get("lod0", ""))
	if path.is_empty():
		return null

	var mesh: ArrayMesh = null
	if path.ends_with(".res") or path.ends_with(".tres"):
		if ResourceLoader.exists(path):
			mesh = load(path) as ArrayMesh
	elif path.ends_with(".glb") or path.ends_with(".gltf"):
		if ResourceLoader.exists(path):
			var loaded = load(path)
			if loaded is PackedScene:
				var inst := (loaded as PackedScene).instantiate()
				if inst != null:
					mesh = _extract_first_array_mesh(inst)
					if mesh != null:
						mesh = mesh.duplicate() as ArrayMesh
					inst.free()
		if mesh == null and FileAccess.file_exists(path):
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			var abs_p := ProjectSettings.globalize_path(path)
			if doc.append_from_file(abs_p, state) == OK:
				var gen := doc.generate_scene(state)
				if gen != null:
					mesh = _extract_first_array_mesh(gen)
					if mesh != null:
						mesh = mesh.duplicate() as ArrayMesh
					gen.free()
	if mesh != null:
		_tree_mesh_cache[key] = mesh
	return mesh


static func get_phase6_manifest() -> Dictionary:
	if not _phase6_manifest.is_empty():
		return _phase6_manifest.duplicate(true)
	if not is_pack_mounted() and not FileAccess.file_exists(PHASE6_MANIFEST_PATH):
		return {}
	if FileAccess.file_exists(PHASE6_MANIFEST_PATH):
		var raw := FileAccess.get_file_as_string(PHASE6_MANIFEST_PATH)
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_phase6_manifest = parsed as Dictionary
			return _phase6_manifest.duplicate(true)
	return {}


static func load_glb_mesh(res_path: String) -> ArrayMesh:
	if res_path.is_empty():
		return null
	if _glb_mesh_cache.has(res_path):
		return _glb_mesh_cache[res_path] as ArrayMesh
	if not is_pack_mounted() and not ResourceLoader.exists(res_path) and not FileAccess.file_exists(res_path):
		return null

	var mesh: ArrayMesh = null
	if ResourceLoader.exists(res_path):
		var loaded = load(res_path)
		if loaded is PackedScene:
			var inst := (loaded as PackedScene).instantiate()
			if inst != null:
				mesh = _extract_first_array_mesh(inst)
				if mesh != null:
					mesh = mesh.duplicate() as ArrayMesh
				inst.free()
		elif loaded is ArrayMesh:
			mesh = (loaded as ArrayMesh).duplicate() as ArrayMesh

	if mesh == null and FileAccess.file_exists(res_path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var bytes := FileAccess.get_file_as_bytes(res_path)
		var ok := false
		if not bytes.is_empty():
			ok = (doc.append_from_buffer(bytes, "", state) == OK)
		else:
			ok = (doc.append_from_file(ProjectSettings.globalize_path(res_path), state) == OK)
		if ok:
			var gen := doc.generate_scene(state)
			if gen != null:
				mesh = _extract_first_array_mesh(gen)
				if mesh != null:
					mesh = mesh.duplicate() as ArrayMesh
				gen.free()

	if mesh != null:
		_glb_mesh_cache[res_path] = mesh
	return mesh


static func load_glb_scene(res_path: String) -> Node3D:
	if res_path.is_empty():
		return null
	if not is_pack_mounted() and not ResourceLoader.exists(res_path) and not FileAccess.file_exists(res_path):
		return null

	if _glb_scene_cache.has(res_path):
		var ps := _glb_scene_cache[res_path] as PackedScene
		if ps != null:
			return ps.instantiate() as Node3D

	if ResourceLoader.exists(res_path):
		var loaded = load(res_path)
		if loaded is PackedScene:
			_glb_scene_cache[res_path] = loaded
			return (loaded as PackedScene).instantiate() as Node3D

	if FileAccess.file_exists(res_path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var bytes := FileAccess.get_file_as_bytes(res_path)
		var ok := false
		if not bytes.is_empty():
			ok = (doc.append_from_buffer(bytes, "", state) == OK)
		else:
			ok = (doc.append_from_file(ProjectSettings.globalize_path(res_path), state) == OK)
		if ok:
			var gen := doc.generate_scene(state)
			if gen is Node3D:
				var packed := PackedScene.new()
				if packed.pack(gen) == OK:
					_glb_scene_cache[res_path] = packed
				return gen as Node3D
			elif gen != null:
				gen.free()
	return null


static func load_tree_impostor_data(asset_id: String) -> Dictionary:
	if not is_pack_mounted():
		return {}
	if _tree_impostor_cache.has(asset_id):
		return _tree_impostor_cache[asset_id] as Dictionary
	var assets := get_tree_assets()
	if not assets.has(asset_id):
		return {}
	var spec: Dictionary = assets[asset_id]
	var imp = spec.get("impostor", {})
	if not (imp is Dictionary) or imp.is_empty():
		return {}
	var alb := _load_pack_texture(str(imp.get("albedo", "")), true)
	var nrm := _load_pack_texture(str(imp.get("normal", "")), true)
	var rt := _load_pack_texture(str(imp.get("rough_trans", "")), true)
	if alb == null or nrm == null:
		return {}
	var off_arr: Array = imp.get("offset", [0.0, 5.5, 0.0])
	var entry := {
		"asset_id": asset_id,
		"albedo": alb,
		"normal": nrm,
		"rough_trans": rt,
		"frames": int(imp.get("frames", 12)),
		"scale": float(imp.get("scale", 6.0)),
		"offset": Vector3(
			float(off_arr[0]) if off_arr.size() > 0 else 0.0,
			float(off_arr[1]) if off_arr.size() > 1 else 5.5,
			float(off_arr[2]) if off_arr.size() > 2 else 0.0
		),
		"is_conifer": float(spec.get("is_conifer", 0.0)),
	}
	_tree_impostor_cache[asset_id] = entry
	return entry


static func _load_pack_texture(res_path: String, generate_mips: bool = true) -> Texture2D:
	if res_path.is_empty():
		return null
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path) as Texture2D
		if loaded != null:
			return loaded
	if FileAccess.file_exists(res_path):
		var img := Image.load_from_file(res_path)
		if img != null and not img.is_empty():
			if generate_mips:
				img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


func get_state() -> PackState:
	if is_pack_mounted():
		return PackState.MOUNTED
	if _state == PackState.DOWNLOADING or _state == PackState.VERIFYING or _state == PackState.FAILED:
		return _state
	if is_pack_installed():
		return PackState.INSTALLED_UNMOUNTED
	return PackState.NOT_INSTALLED


func get_last_error() -> String:
	return _last_error


func get_download_progress() -> Dictionary:
	var ratio := 0.0
	if _total_bytes > 0:
		ratio = clampf(float(_bytes_downloaded) / float(_total_bytes), 0.0, 1.0)
	return {
		"bytes_downloaded": _bytes_downloaded,
		"total_bytes": _total_bytes,
		"ratio": ratio,
		"state": get_state(),
		"error": _last_error,
	}


func start_download(download_url: String, expected_sha256: String = "") -> Error:
	var clean_url := download_url.strip_edges()
	if clean_url.is_empty():
		_state = PackState.FAILED
		_last_error = "Download URL is not configured yet."
		download_completed.emit(false, _last_error)
		return ERR_INVALID_PARAMETER

	var abs_dir := ProjectSettings.globalize_path(PACK_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
		if mk_err != OK:
			_state = PackState.FAILED
			_last_error = "Failed to create DLC directory (err %d)." % mk_err
			download_completed.emit(false, _last_error)
			return mk_err

	cancel_download()

	_expected_sha256 = expected_sha256.strip_edges().to_lower()
	_last_error = ""
	_bytes_downloaded = 0
	_total_bytes = 0
	_state = PackState.DOWNLOADING

	_http = HTTPRequest.new()
	_http.name = "UltraPackHTTPRequest"
	_http.download_file = PACK_TEMP_PATH
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)

	var req_err := _http.request(clean_url)
	if req_err != OK:
		_cleanup_http()
		_state = PackState.FAILED
		_last_error = "Failed to start pack download (err %d)." % req_err
		download_completed.emit(false, _last_error)
		return req_err
	return OK


func cancel_download() -> void:
	if _http != null and is_instance_valid(_http):
		_http.cancel_request()
	_cleanup_http()
	if _state == PackState.DOWNLOADING:
		_state = PackState.NOT_INSTALLED
	var abs_part := ProjectSettings.globalize_path(PACK_TEMP_PATH)
	if FileAccess.file_exists(abs_part):
		DirAccess.remove_absolute(abs_part)


func _process(delta: float) -> void:
	if _state != PackState.DOWNLOADING or _http == null or not is_instance_valid(_http):
		return
	_poll_timer += delta
	if _poll_timer < 0.15:
		return
	_poll_timer = 0.0
	_bytes_downloaded = _http.get_downloaded_bytes()
	_total_bytes = _http.get_body_size()
	var ratio := clampf(float(_bytes_downloaded) / float(_total_bytes), 0.0, 1.0) if _total_bytes > 0 else 0.0
	download_progress.emit(_bytes_downloaded, _total_bytes, ratio)


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_cleanup_http()
	var abs_part := ProjectSettings.globalize_path(PACK_TEMP_PATH)
	var abs_dest := ProjectSettings.globalize_path(get_pack_path())

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		if FileAccess.file_exists(abs_part):
			DirAccess.remove_absolute(abs_part)
		_state = PackState.FAILED
		_last_error = "Download failed (result=%d, HTTP %d)." % [result, response_code]
		download_completed.emit(false, _last_error)
		return

	_state = PackState.VERIFYING
	if not _expected_sha256.is_empty() and not verify_sha256(abs_part, _expected_sha256):
		if FileAccess.file_exists(abs_part):
			DirAccess.remove_absolute(abs_part)
		_state = PackState.FAILED
		_last_error = "Checksum mismatch — downloaded pack failed SHA-256 verification."
		download_completed.emit(false, _last_error)
		return

	if FileAccess.file_exists(abs_dest):
		DirAccess.remove_absolute(abs_dest)
	var rename_err := DirAccess.rename_absolute(abs_part, abs_dest)
	if rename_err != OK:
		_state = PackState.FAILED
		_last_error = "Failed to finalize pack file (err %d)." % rename_err
		download_completed.emit(false, _last_error)
		return

	var mounted := mount_pack(abs_dest)
	if mounted:
		_state = PackState.MOUNTED
		pack_mounted.emit(true)
		download_completed.emit(true, "Ultra Photoreal Asset Pack installed and mounted.")
	else:
		_state = PackState.FAILED
		_last_error = "Pack downloaded, but Godot failed to mount the archive."
		pack_mounted.emit(false)
		download_completed.emit(false, _last_error)


func _cleanup_http() -> void:
	if _http != null and is_instance_valid(_http):
		_http.queue_free()
	_http = null
