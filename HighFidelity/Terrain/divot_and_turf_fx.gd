extends Node3D
class_name DivotAndTurfFX

## DivotAndTurfFX (Phase 5.3)
## Dynamic 3D divots, bunker sand-blast craters, soft green pitch marks,
## tumbling 3D divot pelt / grass / loam GPU bursts, silica sand splash & dust plume,
## morning dew mist puff, and vertical water splash plume + expanding ripple rings.
##
## Features:
##   - Procedural 512x512 Albedo + Normal + Height textures for 6-step POM scars.
##   - Slope-conforming subdivided scar meshes sampled directly from physics terrain
##     (NEVER float above sloped fairways or curved bunker basins!).
##   - Pre-warmed pooled GPUParticles3D bursts (ZERO first-impact shader compile stutter!).
##   - Automatically connects to GolfBall signals when present on the active course.

const NODE_NAME := "DivotAndTurfFX"
const SCAR_SHADER_PATH := "res://HighFidelity/Terrain/shaders/divot_scar_ultra.gdshader"
const RIPPLE_SHADER_PATH := "res://HighFidelity/Terrain/shaders/water_ripple_ring.gdshader"
const MAX_DIVOT_SCARS: int = 24
const MAX_RIPPLES: int = 6

var _scene_root: Node = null
var _connected_ball: Node = null
var _scar_shader: Shader = null
var _ripple_shader: Shader = null

var _turf_tex_set: Dictionary = {}
var _sand_tex_set: Dictionary = {}
var _pitch_tex_set: Dictionary = {}

var _scar_pool: Array[MeshInstance3D] = []
var _scar_cursor: int = 0
var _active_ripples: Array[Dictionary] = []

# Pre-warmed GPU particle bursts
var _divot_pelt_fx: GPUParticles3D = null
var _grass_dirt_fx: GPUParticles3D = null
var _sand_splash_fx: GPUParticles3D = null
var _sand_dust_fx: GPUParticles3D = null
var _dew_mist_fx: GPUParticles3D = null
var _turf_puff_fx: GPUParticles3D = null
var _water_plume_fx: GPUParticles3D = null
var _water_droplets_fx: GPUParticles3D = null
var _prewarmed: bool = false
var _prewarm_frames_left: int = 0


func setup(scene_root: Node) -> void:
	teardown()
	_scene_root = scene_root
	if _scene_root == null:
		return

	_scar_shader = load(SCAR_SHADER_PATH) as Shader
	_ripple_shader = load(RIPPLE_SHADER_PATH) as Shader
	_turf_tex_set = _generate_scar_textures(0)
	_sand_tex_set = _generate_scar_textures(1)
	_pitch_tex_set = _generate_scar_textures(2)

	_create_particle_systems()
	_prewarm_fx()
	_try_connect_ball()
	set_process(true)


func teardown() -> void:
	set_process(false)
	_disconnect_ball()
	for s in _scar_pool:
		if is_instance_valid(s):
			s.queue_free()
	_scar_pool.clear()
	for r in _active_ripples:
		var m = r.get("node")
		if m != null and is_instance_valid(m):
			(m as Node).queue_free()
	_active_ripples.clear()
	for p in [_divot_pelt_fx, _grass_dirt_fx, _sand_splash_fx, _sand_dust_fx, _dew_mist_fx, _turf_puff_fx, _water_plume_fx, _water_droplets_fx]:
		if p != null and is_instance_valid(p):
			p.queue_free()
	_divot_pelt_fx = null
	_grass_dirt_fx = null
	_sand_splash_fx = null
	_sand_dust_fx = null
	_dew_mist_fx = null
	_turf_puff_fx = null
	_water_plume_fx = null
	_water_droplets_fx = null
	_prewarmed = false


func _exit_tree() -> void:
	teardown()


func get_scar_count() -> int:
	return _scar_pool.size()


func get_active_ripple_count() -> int:
	return _active_ripples.size()


func is_prewarmed() -> bool:
	return _prewarmed


func _process(delta: float) -> void:
	if _connected_ball == null or not is_instance_valid(_connected_ball):
		_try_connect_ball()

	if _prewarm_frames_left > 0:
		_prewarm_frames_left -= 1
		if _prewarm_frames_left == 0:
			_finish_prewarm()

	# Advance expanding concentric water hazard ripple rings
	var keep: Array[Dictionary] = []
	for r in _active_ripples:
		var node := r["node"] as MeshInstance3D
		if node == null or not is_instance_valid(node):
			continue
		var age := float(r["age"]) + delta
		var dur := float(r["dur"])
		if age >= dur:
			node.queue_free()
			continue
		var t := clampf(age / dur, 0.0, 1.0)
		var sm := node.material_override as ShaderMaterial
		if sm != null:
			sm.set_shader_parameter("progress", t)
		var s := lerpf(0.35, float(r["max_radius"]) * 2.0, t)
		node.scale = Vector3(s, 1.0, s)
		r["age"] = age
		keep.append(r)
	_active_ripples = keep


func _try_connect_ball() -> void:
	if _scene_root == null or not _scene_root.is_inside_tree():
		return
	var balls := _scene_root.get_tree().get_nodes_in_group("golf_ball")
	if balls.is_empty():
		return
	var b := balls[0]
	if b == _connected_ball:
		return
	_disconnect_ball()
	_connected_ball = b
	if b.has_signal("shot_struck") and not b.is_connected("shot_struck", _on_shot_struck):
		b.connect("shot_struck", _on_shot_struck)
	if b.has_signal("ground_impact") and not b.is_connected("ground_impact", _on_ground_impact):
		b.connect("ground_impact", _on_ground_impact)
	if b.has_signal("water_impact") and not b.is_connected("water_impact", _on_water_impact):
		b.connect("water_impact", _on_water_impact)


func _disconnect_ball() -> void:
	if _connected_ball == null or not is_instance_valid(_connected_ball):
		_connected_ball = null
		return
	if _connected_ball.has_signal("shot_struck") and _connected_ball.is_connected("shot_struck", _on_shot_struck):
		_connected_ball.disconnect("shot_struck", _on_shot_struck)
	if _connected_ball.has_signal("ground_impact") and _connected_ball.is_connected("ground_impact", _on_ground_impact):
		_connected_ball.disconnect("ground_impact", _on_ground_impact)
	if _connected_ball.has_signal("water_impact") and _connected_ball.is_connected("water_impact", _on_water_impact):
		_connected_ball.disconnect("water_impact", _on_water_impact)
	_connected_ball = null


static func estimate_attack_angle_for_club(club: String) -> float:
	var c := club.strip_edges().to_lower()
	if c in ["dr", "driver", "1w"]:
		return 1.5
	if c in ["pt", "putt", "putter"] or c.begins_with("putt"):
		return 0.0
	if c in ["pw", "gw", "aw", "sw", "lw", "50", "52", "54", "56", "58", "60"]:
		return -5.2
	if c.ends_with("w") or c.ends_with("h"):
		return -1.5
	return -3.6


func _on_shot_struck(pos: Vector3, dir: Vector3, club: String, speed_mps: float, attack_angle_deg: float, club_path_deg: float, lie_type: String, is_sand: bool, is_putt: bool) -> void:
	if is_putt:
		return
	var aoa := attack_angle_deg if attack_angle_deg > -90.0 else estimate_attack_angle_for_club(club)
	var path_rad := deg_to_rad(clampf(club_path_deg, -18.0, 18.0))
	var fwd := Vector3(dir.x, 0.0, dir.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var swing_dir := fwd.rotated(Vector3.UP, path_rad).normalized()
	var intensity := clampf(speed_mps / 55.0, 0.35, 1.35)
	var steepness := clampf((-aoa - 0.5) / 5.5, 0.0, 1.0)

	var gy := _sample_terrain_y(pos.x, pos.z, pos.y - 0.021335)
	var strike_pos := Vector3(pos.x, gy, pos.z)

	if is_sand or lie_type.to_lower() == "sand":
		trigger_bunker_blast(strike_pos, swing_dir, intensity)
	elif steepness > 0.08 or lie_type.to_lower() in ["rough", "fairway", "fringe"]:
		var is_driver := club.strip_edges().to_lower() in ["dr", "driver", "1w"]
		if is_driver and lie_type.to_lower() == "teebox" and steepness < 0.25:
			# Teed driver sweeps cleanly: emit dew mist only if dewy morning!
			if UltraLightingGlobals.get_dew_amount() > 0.06:
				_fire_burst(_dew_mist_fx, strike_pos + Vector3(0.0, 0.03, 0.0), swing_dir, 0.85)
		else:
			trigger_divot_strike(strike_pos, swing_dir, intensity, maxf(steepness, 0.45))


func _on_ground_impact(pos: Vector3, normal: Vector3, impact_vel: Vector3, spin_rpm: float, surface_type: int, lie_type: String, is_sand: bool) -> void:
	var impact_spd := absf(impact_vel.dot(normal))
	if impact_spd < 2.2:
		return
	var horiz := Vector3(impact_vel.x, 0.0, impact_vel.z)
	var fwd := horiz.normalized() if horiz.length_squared() > 0.1 else Vector3(0.0, 0.0, -1.0)
	var scale := clampf(impact_spd / 18.0, 0.35, 1.35)

	if is_sand or surface_type == PhysicsEnums.SurfaceType.BUNKER:
		_place_conforming_scar(pos, fwd, 0.16 * scale, 0.18 * scale, 1, 0.028 * scale)
		_fire_burst(_sand_splash_fx, pos + Vector3(0.0, 0.02, 0.0), Vector3.UP, scale * 0.72)
		_fire_burst(_sand_dust_fx, pos + Vector3(0.0, 0.04, 0.0), Vector3.UP, scale * 0.55)
	elif lie_type.to_lower() == "green" or surface_type == PhysicsEnums.SurfaceType.GREEN:
		if impact_spd > 6.5 or spin_rpm > 3500.0:
			_place_conforming_scar(pos, fwd, 0.075, 0.09, 2, 0.016)
		_fire_burst(_turf_puff_fx, pos + Vector3(0.0, 0.015, 0.0), normal, scale * 0.45)
	elif surface_type != PhysicsEnums.SurfaceType.CART_PATH:
		_fire_burst(_turf_puff_fx, pos + Vector3(0.0, 0.02, 0.0), normal, scale * 0.65)
		if UltraLightingGlobals.get_dew_amount() > 0.06:
			_fire_burst(_dew_mist_fx, pos + Vector3(0.0, 0.02, 0.0), normal, scale * 0.60)


func _on_water_impact(pos: Vector3, impact_vel: Vector3) -> void:
	var spd := clampf(impact_vel.length() / 28.0, 0.45, 1.55)
	trigger_water_splash(pos, spd)


## Public API (also used directly by Phase 5 visual capture & verification suite!)
func trigger_divot_strike(world_pos: Vector3, swing_dir: Vector3, intensity: float = 1.0, steepness: float = 0.75) -> MeshInstance3D:
	var fwd := Vector3(swing_dir.x, 0.0, swing_dir.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, -1.0)
	var len_m := lerpf(0.15, 0.30, clampf(steepness * intensity, 0.0, 1.0))
	var wid_m := lerpf(0.068, 0.115, clampf(steepness, 0.0, 1.0))
	var scar := _place_conforming_scar(world_pos + fwd * (len_m * 0.45), fwd, wid_m, len_m, 0, 0.048 * lerpf(0.8, 1.25, steepness))
	if _scene_root != null:
		var turf := _scene_root.find_child("GPUComputeTurf", true, false)
		if turf != null and turf.has_method("register_divot_zone"):
			turf.call("register_divot_zone", world_pos + fwd * (len_m * 0.45), maxf(wid_m, len_m * 0.45))
	_fire_burst(_divot_pelt_fx, world_pos + fwd * 0.04 + Vector3(0.0, 0.025, 0.0), (fwd + Vector3.UP * 0.68).normalized(), intensity)
	_fire_burst(_grass_dirt_fx, world_pos + fwd * 0.03 + Vector3(0.0, 0.02, 0.0), (fwd + Vector3.UP * 0.58).normalized(), intensity)
	if UltraLightingGlobals.get_dew_amount() > 0.05:
		_fire_burst(_dew_mist_fx, world_pos + Vector3(0.0, 0.04, 0.0), (fwd + Vector3.UP * 0.45).normalized(), intensity)
	return scar


func trigger_bunker_blast(world_pos: Vector3, swing_dir: Vector3, intensity: float = 1.0) -> MeshInstance3D:
	var fwd := Vector3(swing_dir.x, 0.0, swing_dir.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, -1.0)
	var scar := _place_conforming_scar(world_pos + fwd * 0.08, fwd, 0.28 * clampf(intensity, 0.75, 1.3), 0.42 * clampf(intensity, 0.75, 1.3), 1, 0.062)
	_fire_burst(_sand_splash_fx, world_pos + Vector3(0.0, 0.03, 0.0), (fwd * 0.85 + Vector3.UP * 0.90).normalized(), intensity)
	_fire_burst(_sand_dust_fx, world_pos + Vector3(0.0, 0.06, 0.0), (fwd * 0.60 + Vector3.UP * 0.82).normalized(), intensity)
	return scar


func trigger_water_splash(world_pos: Vector3, intensity: float = 1.0) -> void:
	_fire_burst(_water_plume_fx, world_pos + Vector3(0.0, 0.04, 0.0), Vector3.UP, intensity)
	_fire_burst(_water_droplets_fx, world_pos + Vector3(0.0, 0.08, 0.0), Vector3.UP, intensity)
	_spawn_ripple_ring(world_pos, clampf(1.9 * intensity, 1.2, 3.8), 2.8)


func _spawn_ripple_ring(pos: Vector3, max_radius: float, dur: float) -> void:
	if _ripple_shader == null:
		return
	while _active_ripples.size() >= MAX_RIPPLES:
		var old: Dictionary = _active_ripples.pop_front()
		if old.get("node") != null and is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()
	var mi := MeshInstance3D.new()
	var qm := PlaneMesh.new()
	qm.size = Vector2(1.0, 1.0)
	mi.mesh = qm
	var sm := ShaderMaterial.new()
	sm.shader = _ripple_shader
	sm.set_shader_parameter("progress", 0.0)
	sm.set_shader_parameter("ring_intensity", 1.15)
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = Vector3(pos.x, pos.y + 0.025, pos.z)
	mi.scale = Vector3(0.35, 1.0, 0.35)
	_active_ripples.append({"node": mi, "age": 0.0, "dur": dur, "max_radius": max_radius})


func _sample_terrain_y(x: float, z: float, fallback_y: float) -> float:
	if _scene_root is Node3D and _scene_root.is_inside_tree():
		var w3d := (_scene_root as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, fallback_y + 12.0, z), Vector3(x, fallback_y - 12.0, z))
			var hit := w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				return float((hit["position"] as Vector3).y)
	return fallback_y


func _place_conforming_scar(center_pos: Vector3, fwd_xz: Vector3, width_m: float, length_m: float, mode_type: int, depth_m: float) -> MeshInstance3D:
	if _scar_shader == null:
		return null
	var right := Vector3(-fwd_xz.z, 0.0, fwd_xz.x).normalized()
	var seg_x := 6
	var seg_z := 10
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tangs := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for iz in range(seg_z + 1):
		var v := float(iz) / float(seg_z)
		var lz := (v - 0.5) * length_m
		for ix in range(seg_x + 1):
			var u := float(ix) / float(seg_x)
			var lx := (u - 0.5) * width_m
			var wxz := center_pos + right * lx + fwd_xz * lz
			var wy := _sample_terrain_y(wxz.x, wxz.z, center_pos.y)
			# Conform cleanly above terrain & bunker sand mesh offsets (never sink below surface!)
			var y_lift := 0.010 if mode_type == 1 else (0.006 if mode_type == 2 else 0.008)
			verts.append(Vector3(wxz.x, wy + y_lift, wxz.z))
			norms.append(Vector3.UP)
			tangs.append_array([right.x, right.y, right.z, 1.0])
			uvs.append(Vector2(u, v))

	for iz in range(seg_z):
		for ix in range(seg_x):
			var a := iz * (seg_x + 1) + ix
			var b := a + 1
			var c := a + (seg_x + 1)
			var d := c + 1
			# CCW winding facing +Y (UP): (c - a) x (b - a) = fwd x right = +UP
			indices.append(a); indices.append(c); indices.append(b)
			indices.append(b); indices.append(c); indices.append(d)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tangs
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var tset: Dictionary = _turf_tex_set if mode_type == 0 else (_sand_tex_set if mode_type == 1 else _pitch_tex_set)
	var sm := ShaderMaterial.new()
	sm.shader = _scar_shader
	sm.set_shader_parameter("mode_type", mode_type)
	sm.set_shader_parameter("scar_depth", depth_m)
	sm.set_shader_parameter("opacity_fade", 1.0)
	sm.set_shader_parameter("scar_albedo", tset["albedo"])
	sm.set_shader_parameter("scar_normal", tset["normal"])
	sm.set_shader_parameter("scar_height", tset["height"])
	UltraLightingGlobals.bind_lighting_textures_to_material(sm)

	var mi: MeshInstance3D = null
	if _scar_pool.size() < MAX_DIVOT_SCARS:
		mi = MeshInstance3D.new()
		mi.name = "TurfScar_%02d" % _scar_pool.size()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_scar_pool.append(mi)
	else:
		mi = _scar_pool[_scar_cursor % MAX_DIVOT_SCARS]
		_scar_cursor += 1
	mi.mesh = mesh
	mi.material_override = sm
	mi.global_position = Vector3.ZERO
	mi.visible = true
	return mi


func _generate_scar_textures(mode_type: int) -> Dictionary:
	var n := 256
	var h_arr := PackedFloat32Array()
	h_arr.resize(n * n)
	var alb_bytes := PackedByteArray(); alb_bytes.resize(n * n * 4)
	var nrm_bytes := PackedByteArray(); nrm_bytes.resize(n * n * 4)
	var hgt_bytes := PackedByteArray(); hgt_bytes.resize(n * n * 4)

	for y in range(n):
		var v := (float(y) + 0.5) / float(n)
		var dv := (v - 0.5) * 2.0
		for x in range(n):
			var u := (float(x) + 0.5) / float(n)
			var du := (u - 0.5) * 2.0

			# Smooth low-frequency organic torn edge (eliminates jagged high-frequency sine teeth!)
			var noise_a := sin(u * 14.0 + v * 9.0 + 0.8) * 0.5 + 0.5
			var noise_b := cos(u * 23.0 - v * 17.0 + 1.7) * 0.5 + 0.5
			var ragged := (noise_a * 0.65 + noise_b * 0.35 - 0.5) * 0.14

			# Elongated organic scoop shape
			var rad := sqrt(du * du * 1.15 + dv * dv * 0.96) + ragged
			if mode_type == 0:
				# Tapered torn divot (wider front, ragged heel)
				rad += (0.14 * maxf(0.0, -dv))

			var mask := 1.0 - smoothstep(0.68, 0.98, rad)
			var deep := 1.0 - smoothstep(0.18, 0.72, rad)
			var rim := exp(-pow((rad - 0.74) / 0.14, 2.0)) * (0.65 if mode_type == 1 else 0.42)

			var h := clampf(1.0 - deep * (0.85 if mode_type == 1 else 0.90) + rim * 0.35 + (noise_b - 0.5) * 0.08 * deep, 0.0, 1.0)
			h_arr[y * n + x] = h

			var idx := (y * n + x) * 4
			var cr := 0.12; var cg := 0.085; var cb := 0.055
			if mode_type == 0:
				# Dark damp loam interior + fibrous olive-brown torn root fringe
				var loam := Color(0.11, 0.075, 0.048)
				var root := Color(0.24, 0.19, 0.11)
				var turf := Color(0.12, 0.20, 0.07)
				var c := loam.lerp(root, smoothstep(0.45, 0.78, rad)).lerp(turf, smoothstep(0.75, 0.95, rad))
				c = c * (0.85 + 0.30 * noise_a)
				cr = c.r; cg = c.g; cb = c.b
			elif mode_type == 1:
				# Silica sand-blast crater (darker damp subsurface bottom + natural warm sand ridge)
				var sub_sand := Color(0.54, 0.49, 0.40)
				var crest_sand := Color(0.75, 0.70, 0.60)
				var c1 := sub_sand.lerp(crest_sand, clampf(rim * 1.15 + smoothstep(0.55, 0.92, rad), 0.0, 1.0))
				c1 = c1 * (0.94 + 0.12 * noise_b)
				cr = c1.r; cg = c1.g; cb = c1.b
			else:
				# Soft green ball pitch mark
				var bruised := Color(0.08, 0.075, 0.045)
				var fringe_g := Color(0.14, 0.24, 0.08)
				var c2 := bruised.lerp(fringe_g, smoothstep(0.52, 0.90, rad))
				cr = c2.r; cg = c2.g; cb = c2.b

			alb_bytes[idx + 0] = clampi(int(round(cr * 255.0)), 0, 255)
			alb_bytes[idx + 1] = clampi(int(round(cg * 255.0)), 0, 255)
			alb_bytes[idx + 2] = clampi(int(round(cb * 255.0)), 0, 255)
			alb_bytes[idx + 3] = clampi(int(round(mask * 255.0)), 0, 255)
			var hb := clampi(int(round(h * 255.0)), 0, 255)
			hgt_bytes[idx + 0] = hb; hgt_bytes[idx + 1] = hb; hgt_bytes[idx + 2] = hb; hgt_bytes[idx + 3] = 255

	# Compute tangent-space normal map from height field
	for y in range(n):
		var y0 := maxi(y - 1, 0)
		var y1 := mini(y + 1, n - 1)
		for x in range(n):
			var x0 := maxi(x - 1, 0)
			var x1 := mini(x + 1, n - 1)
			var dx := (h_arr[y * n + x1] - h_arr[y * n + x0]) * 3.8
			var dy := (h_arr[y1 * n + x] - h_arr[y0 * n + x]) * 3.8
			var nv := Vector3(-dx, -dy, 1.0).normalized()
			var idx := (y * n + x) * 4
			nrm_bytes[idx + 0] = clampi(int(round((nv.x * 0.5 + 0.5) * 255.0)), 0, 255)
			nrm_bytes[idx + 1] = clampi(int(round((nv.y * 0.5 + 0.5) * 255.0)), 0, 255)
			nrm_bytes[idx + 2] = clampi(int(round((nv.z * 0.5 + 0.5) * 255.0)), 0, 255)
			nrm_bytes[idx + 3] = 255

	var ia := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, alb_bytes); ia.generate_mipmaps()
	var inm := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, nrm_bytes); inm.generate_mipmaps()
	var ih := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, hgt_bytes); ih.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(ia),
		"normal": ImageTexture.create_from_image(inm),
		"height": ImageTexture.create_from_image(ih),
	}


func _create_soft_dot_tex(rgb: Color) -> ImageTexture:
	var n := 64
	var bytes := PackedByteArray(); bytes.resize(n * n * 4)
	for y in range(n):
		var dy := (float(y) + 0.5) / float(n) * 2.0 - 1.0
		for x in range(n):
			var dx := (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var a := clampf(pow(1.0 - clampf(r, 0.0, 1.0), 1.8), 0.0, 1.0)
			var i := (y * n + x) * 4
			bytes[i + 0] = clampi(int(round(rgb.r * 255.0)), 0, 255)
			bytes[i + 1] = clampi(int(round(rgb.g * 255.0)), 0, 255)
			bytes[i + 2] = clampi(int(round(rgb.b * 255.0)), 0, 255)
			bytes[i + 3] = clampi(int(round(a * 255.0)), 0, 255)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _build_particle(name_str: String, amount: int, lifetime: float, mesh: Mesh, mat: Material, proc: ParticleProcessMaterial) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = name_str
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.92
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.draw_pass_1 = mesh
	p.material_override = mat
	p.process_material = proc
	p.visibility_aabb = AABB(Vector3(-25.0, -10.0, -25.0), Vector3(50.0, 35.0, 50.0))
	add_child(p)
	return p


func _make_billboard_mat(color: Color, roughness_v: float = 0.88, alpha_mul: float = 0.65) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _create_soft_dot_tex(color)
	m.albedo_color = Color(1.0, 1.0, 1.0, alpha_mul)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.roughness = roughness_v
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.vertex_color_use_as_albedo = true
	return m


func _create_wispy_cloud_tex(rgb: Color) -> ImageTexture:
	var n := 64
	var bytes := PackedByteArray(); bytes.resize(n * n * 4)
	for y in range(n):
		var dy := (float(y) + 0.5) / float(n) * 2.0 - 1.0
		for x in range(n):
			var dx := (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var wisp := 0.58 + 0.25 * sin(dx * 5.2 + dy * 3.7) + 0.17 * cos(dx * 9.1 - dy * 7.4)
			var a := clampf(pow(1.0 - clampf(r, 0.0, 1.0), 2.15) * wisp, 0.0, 1.0)
			var i := (y * n + x) * 4
			bytes[i + 0] = clampi(int(round(rgb.r * 255.0)), 0, 255)
			bytes[i + 1] = clampi(int(round(rgb.g * 255.0)), 0, 255)
			bytes[i + 2] = clampi(int(round(rgb.b * 255.0)), 0, 255)
			bytes[i + 3] = clampi(int(round(a * 255.0)), 0, 255)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _create_tapered_blade_tex(rgb: Color) -> ImageTexture:
	var w := 16; var h := 48
	var bytes := PackedByteArray(); bytes.resize(w * h * 4)
	for y in range(h):
		var v := float(y) / float(h - 1)
		var half_w := lerpf(0.85, 0.08, v * v)
		for x in range(w):
			var dx := absf((float(x) + 0.5) / float(w) * 2.0 - 1.0)
			var a := 1.0 - clampf((dx - half_w) / 0.18, 0.0, 1.0)
			var shade := lerpf(0.65, 1.12, v)
			var i := (y * w + x) * 4
			bytes[i + 0] = clampi(int(round(rgb.r * shade * 255.0)), 0, 255)
			bytes[i + 1] = clampi(int(round(rgb.g * shade * 255.0)), 0, 255)
			bytes[i + 2] = clampi(int(round(rgb.b * shade * 255.0)), 0, 255)
			bytes[i + 3] = clampi(int(round(a * 255.0)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _make_wispy_billboard_mat(color: Color, roughness_v: float = 0.90, alpha_mul: float = 0.34) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _create_wispy_cloud_tex(color)
	m.albedo_color = Color(1.0, 1.0, 1.0, alpha_mul)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.roughness = roughness_v
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.vertex_color_use_as_albedo = true
	return m


func _create_particle_systems() -> void:
	# 1. Tumbling thin torn-turf divot pelts (slender organic sod strips, NOT thick bricks!)
	var pelt_mesh := ArrayMesh.new()
	var pv := PackedVector3Array([
		Vector3(-0.022, 0.0, -0.052), Vector3(0.020, 0.004, -0.048),
		Vector3(-0.028, 0.008, 0.0),  Vector3(0.026, 0.006, 0.004),
		Vector3(-0.015, -0.002, 0.050), Vector3(0.018, 0.001, 0.046),
	])
	var pn := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var pi := PackedInt32Array([0,1,2, 2,1,3, 2,3,4, 4,3,5])
	var pa := []; pa.resize(Mesh.ARRAY_MAX)
	pa[Mesh.ARRAY_VERTEX] = pv; pa[Mesh.ARRAY_NORMAL] = pn; pa[Mesh.ARRAY_INDEX] = pi
	pelt_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pa)
	var pelt_mat := StandardMaterial3D.new()
	pelt_mat.albedo_color = Color(0.14, 0.16, 0.06)
	pelt_mat.roughness = 0.94
	pelt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pelt_proc := ParticleProcessMaterial.new()
	pelt_proc.direction = Vector3(0.0, 0.68, -0.72)
	pelt_proc.spread = 22.0
	pelt_proc.initial_velocity_min = 2.6
	pelt_proc.initial_velocity_max = 5.4
	pelt_proc.gravity = Vector3(0.0, -9.8, 0.0)
	pelt_proc.angular_velocity_min = -320.0
	pelt_proc.angular_velocity_max = 320.0
	pelt_proc.scale_min = 0.55
	pelt_proc.scale_max = 1.10
	_divot_pelt_fx = _build_particle("DivotPeltFX", 7, 1.05, pelt_mesh, pelt_mat, pelt_proc)

	# 2. Slender tapered grass clippings & fine dark soil flecks
	var clip_mesh := QuadMesh.new(); clip_mesh.size = Vector2(0.012, 0.056)
	var clip_mat := StandardMaterial3D.new()
	clip_mat.albedo_texture = _create_tapered_blade_tex(Color(0.20, 0.30, 0.10))
	clip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	clip_mat.alpha_scissor_threshold = 0.35
	clip_mat.roughness = 0.88
	clip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var clip_proc := ParticleProcessMaterial.new()
	clip_proc.direction = Vector3(0.0, 0.62, -0.78)
	clip_proc.spread = 36.0
	clip_proc.initial_velocity_min = 2.2
	clip_proc.initial_velocity_max = 6.8
	clip_proc.gravity = Vector3(0.0, -9.8, 0.0)
	clip_proc.damping_min = 1.1
	clip_proc.damping_max = 2.4
	clip_proc.angular_velocity_min = -420.0
	clip_proc.angular_velocity_max = 420.0
	clip_proc.scale_min = 0.55
	clip_proc.scale_max = 1.25
	_grass_dirt_fx = _build_particle("GrassClippingsFX", 96, 0.90, clip_mesh, clip_mat, clip_proc)

	# 3. Fine realistic silica sand granules (NO big white snowballs!)
	var sand_mesh := QuadMesh.new(); sand_mesh.size = Vector2(0.016, 0.016)
	var sand_mat := _make_billboard_mat(Color(0.86, 0.81, 0.70), 0.96, 0.88)
	var sand_proc := ParticleProcessMaterial.new()
	sand_proc.direction = Vector3(0.0, 0.84, -0.54)
	sand_proc.spread = 30.0
	sand_proc.initial_velocity_min = 2.4
	sand_proc.initial_velocity_max = 7.2
	sand_proc.gravity = Vector3(0.0, -9.8, 0.0)
	sand_proc.scale_min = 0.45
	sand_proc.scale_max = 1.35
	_sand_splash_fx = _build_particle("SandSplashFX", 240, 1.05, sand_mesh, sand_mat, sand_proc)

	# 4. Wispy translucent settling silica sand plume
	var dust_mesh := QuadMesh.new(); dust_mesh.size = Vector2(0.38, 0.38)
	var dust_mat := _make_wispy_billboard_mat(Color(0.86, 0.82, 0.73), 0.98, 0.22)
	var dust_proc := ParticleProcessMaterial.new()
	dust_proc.direction = Vector3(0.0, 0.86, -0.45)
	dust_proc.spread = 34.0
	dust_proc.initial_velocity_min = 0.9
	dust_proc.initial_velocity_max = 3.2
	dust_proc.gravity = Vector3(0.0, -1.6, 0.0)
	dust_proc.damping_min = 1.6
	dust_proc.damping_max = 2.6
	dust_proc.scale_min = 0.55
	dust_proc.scale_max = 1.85
	_sand_dust_fx = _build_particle("SandDustPlumeFX", 40, 1.35, dust_mesh, dust_mat, dust_proc)

	# 5. Morning dew mist puff
	var dew_mesh := QuadMesh.new(); dew_mesh.size = Vector2(0.16, 0.16)
	var dew_mat := _make_wispy_billboard_mat(Color(0.92, 0.96, 1.0), 0.70, 0.20)
	var dew_proc := ParticleProcessMaterial.new()
	dew_proc.direction = Vector3(0.0, 0.55, -0.82)
	dew_proc.spread = 36.0
	dew_proc.initial_velocity_min = 1.2
	dew_proc.initial_velocity_max = 3.6
	dew_proc.gravity = Vector3(0.0, -1.4, 0.0)
	dew_proc.damping_min = 1.6
	dew_proc.damping_max = 2.8
	_dew_mist_fx = _build_particle("DewMistFX", 36, 0.85, dew_mesh, dew_mat, dew_proc)

	# 6. Firm turf bounce puff
	var puff_mesh := QuadMesh.new(); puff_mesh.size = Vector2(0.14, 0.14)
	var puff_mat := _make_wispy_billboard_mat(Color(0.45, 0.42, 0.30), 0.95, 0.24)
	var puff_proc := ParticleProcessMaterial.new()
	puff_proc.direction = Vector3(0.0, 1.0, 0.0)
	puff_proc.spread = 48.0
	puff_proc.initial_velocity_min = 0.9
	puff_proc.initial_velocity_max = 2.4
	puff_proc.gravity = Vector3(0.0, -4.5, 0.0)
	_turf_puff_fx = _build_particle("TurfBouncePuffFX", 24, 0.70, puff_mesh, puff_mat, puff_proc)

	# 7. Crisp tapered vertical water splash plume
	var plume_mesh := QuadMesh.new(); plume_mesh.size = Vector2(0.24, 0.52)
	var plume_mat := _make_wispy_billboard_mat(Color(0.93, 0.97, 1.0), 0.22, 0.36)
	var plume_proc := ParticleProcessMaterial.new()
	plume_proc.direction = Vector3(0.0, 1.0, 0.0)
	plume_proc.spread = 14.0
	plume_proc.initial_velocity_min = 2.6
	plume_proc.initial_velocity_max = 6.8
	plume_proc.gravity = Vector3(0.0, -9.8, 0.0)
	plume_proc.scale_min = 0.45
	plume_proc.scale_max = 1.45
	_water_plume_fx = _build_particle("WaterPlumeFX", 48, 1.00, plume_mesh, plume_mat, plume_proc)

	# 8. Sparkling water splash crown droplets
	var drop_mesh := SphereMesh.new(); drop_mesh.radius = 0.014; drop_mesh.height = 0.032; drop_mesh.radial_segments = 6; drop_mesh.rings = 3
	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.90, 0.96, 1.0, 0.85)
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.roughness = 0.06
	drop_mat.metallic = 0.08
	var drop_proc := ParticleProcessMaterial.new()
	drop_proc.direction = Vector3(0.0, 1.0, 0.0)
	drop_proc.spread = 32.0
	drop_proc.initial_velocity_min = 2.8
	drop_proc.initial_velocity_max = 7.8
	drop_proc.gravity = Vector3(0.0, -9.8, 0.0)
	_water_droplets_fx = _build_particle("WaterDropletsFX", 96, 1.15, drop_mesh, drop_mat, drop_proc)


func _fire_burst(p: GPUParticles3D, world_pos: Vector3, dir: Vector3, intensity: float) -> void:
	if p == null or not is_instance_valid(p):
		return
	p.global_position = world_pos
	var proc := p.process_material as ParticleProcessMaterial
	if proc != null:
		proc.direction = dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
		var mult := clampf(intensity, 0.45, 1.6)
		proc.scale_min = maxf(0.35, 0.65 * mult)
		proc.scale_max = maxf(0.65, 1.45 * mult)
	p.restart()
	p.emitting = true


func _prewarm_fx() -> void:
	# Invisible 1-frame offscreen burst compiles all particle PSOs on course load (zero launch hitch!)
	for p in [_divot_pelt_fx, _grass_dirt_fx, _sand_splash_fx, _sand_dust_fx, _dew_mist_fx, _turf_puff_fx, _water_plume_fx, _water_droplets_fx]:
		if p != null:
			p.global_position = Vector3(0.0, -450.0, 0.0)
			p.restart()
			p.emitting = true
	_prewarm_frames_left = 2
	_prewarmed = true


func _finish_prewarm() -> void:
	for p in [_divot_pelt_fx, _grass_dirt_fx, _sand_splash_fx, _sand_dust_fx, _dew_mist_fx, _turf_puff_fx, _water_plume_fx, _water_droplets_fx]:
		if p != null and is_instance_valid(p):
			p.emitting = false
