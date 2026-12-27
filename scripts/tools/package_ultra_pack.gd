extends SceneTree

## Packages res://UltraAssets/ (manifest + 24-surface 4K PBR ground material sets +
## 36-asset pre-baked botanical 3D glTF/LOD tree library + 2048^2 hemi-octahedral impostor atlases
## + CC0 photo-scanned Poly Haven understory models) into user://dlc/ultra_photoreal_pack.pck
## and prints its SHA-256 digest for UltraPhotorealPackManager verification.
##
## Run via:
##   godot --headless --script res://scripts/tools/package_ultra_pack.gd

const SRC_ROOT := "res://UltraAssets"
const OUT_PCK := "user://dlc/ultra_photoreal_pack.pck"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var abs_src := ProjectSettings.globalize_path(SRC_ROOT)
	if not DirAccess.dir_exists_absolute(abs_src):
		push_error("[PackageUltraPack] Missing source directory: " + abs_src)
		quit(1)
		return

	var out_dir := ProjectSettings.globalize_path("user://dlc")
	if not DirAccess.dir_exists_absolute(out_dir):
		DirAccess.make_dir_recursive_absolute(out_dir)

	var abs_out := ProjectSettings.globalize_path(OUT_PCK)
	var packer := PCKPacker.new()
	var err := packer.pck_start(abs_out)
	if err != OK:
		push_error("[PackageUltraPack] pck_start failed: %d" % err)
		quit(1)
		return

	var files_packed := 0
	var imported_dir := ProjectSettings.globalize_path("res://.godot/imported")
	var stack: Array[String] = [abs_src]
	while not stack.is_empty():
		var cur: String = stack.pop_back()
		var da := DirAccess.open(cur)
		if da == null:
			continue
		da.list_dir_begin()
		var name := da.get_next()
		while name != "":
			if not name.begins_with("."):
				var full := cur.path_join(name)
				if da.current_is_dir():
					if name != "_raw_cache":
						stack.append(full)
				else:
					var rel := full.substr(abs_src.length()).trim_prefix("/").replace("\\", "/")
					var res_path := SRC_ROOT + "/" + rel
					# Pack desktop GPU-ready .s3tc.ctex + .import + manifest.json (skip raw PNGs when .s3tc.ctex exists!)
					if name.ends_with(".import"):
						var txt := FileAccess.get_file_as_string(full)
						if packer.add_file(res_path, full) == OK:
							files_packed += 1
						for line in txt.split("\n"):
							var trimmed := line.strip_edges()
							if (trimmed.begins_with("path.s3tc=\"res://.godot/imported/") or trimmed.begins_with("path.bptc=\"res://.godot/imported/") or trimmed.begins_with("path=\"res://.godot/imported/")):
								var eq := trimmed.find("=")
								if eq >= 0:
									var ctex_res := trimmed.substr(eq + 1).trim_prefix("\"").trim_suffix("\"").strip_edges()
									var ctex_abs := ProjectSettings.globalize_path(ctex_res)
									if FileAccess.file_exists(ctex_abs):
										if packer.add_file(ctex_res, ctex_abs) == OK:
											files_packed += 1
					elif name.ends_with(".png") or name.ends_with(".jpg") or name.ends_with(".hdr"):
						var imp_abs := full + ".import"
						var has_gpu_ctex := false
						if FileAccess.file_exists(imp_abs):
							var imp_txt := FileAccess.get_file_as_string(imp_abs)
							has_gpu_ctex = imp_txt.contains("path.s3tc=") or imp_txt.contains("path.bptc=")
						if not has_gpu_ctex:
							if packer.add_file(res_path, full) == OK:
								files_packed += 1
					else:
						if packer.add_file(res_path, full) == OK:
							files_packed += 1
			name = da.get_next()
		da.list_dir_end()

	# Explicitly flush
	err = packer.flush(true)
	if err != OK:
		push_error("[PackageUltraPack] flush failed: %d" % err)
		quit(1)
		return

	var sha := FileAccess.get_sha256(abs_out)
	var fa := FileAccess.open(abs_out, FileAccess.READ)
	var size_mb := float(fa.get_length()) / (1024.0 * 1024.0) if fa != null else 0.0
	if fa != null:
		fa.close()
	print("[PackageUltraPack] Packed %d files into %s (%.1f MB)" % [files_packed, abs_out, size_mb])
	print("[PackageUltraPack] SHA-256: " + sha)
	quit(0)
