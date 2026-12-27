extends MeshInstance3D

const MIN_ANCHOR_DISTANCE : float = 1.25
const MIN_ANCHOR_DISTANCE_SQ : float = 1.5625  # 1.25 * 1.25
const MAX_POINTS : int = 600

var points : Array = []
var color : Color = Color(0.6, 0.0, 0.0, 1.0)  # Darker red
var dark_red : Color = Color(0.6, 0.0, 0.0, 1.0)
var orange : Color = Color(1.0, 0.4, 0.0, 1.0)
var yellow : Color = Color(1.0, 0.9, 0.0, 1.0)
var line_width : float = 0.22
var material : StandardMaterial3D = StandardMaterial3D.new()

var _mesh_dirty: bool = false
var peak_index : int = 0
var max_peak_y : float = -999999.0
var is_active : bool = false


func _ready():
	mesh = ArrayMesh.new()
	material_override = material

	# Setup material with subtle glow using vertex colors
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	material.no_depth_test = false


func _process(_delta: float) -> void:
	if _mesh_dirty:
		draw()
		_mesh_dirty = false


func setColor(a):
	color = a
	dark_red = a
	_mesh_dirty = true


func draw():
	var arr_mesh := mesh as ArrayMesh
	if arr_mesh == null:
		return
	arr_mesh.clear_surfaces()
	if points.size() >= 2:
		create_ribbon_mesh()


func _get_point_color(i: int, total_points: int, peak_idx: int) -> Color:
	var point_color : Color
	if i <= peak_idx:
		var factor := 0.0
		if peak_idx > 0:
			factor = float(i) / float(peak_idx)
		if factor <= 0.5:
			point_color = dark_red
		else:
			var sub_factor := (factor - 0.5) / 0.5
			point_color = dark_red.lerp(orange, sub_factor)
	else:
		var factor := 0.0
		var denom := float(total_points - 1 - peak_idx)
		if denom > 0.0:
			factor = float(i - peak_idx) / denom
		if factor <= 0.5:
			var sub_factor := factor / 0.5
			point_color = orange.lerp(yellow, sub_factor)
		else:
			point_color = yellow

	var alpha : float = 1.0
	# Softly fade the first few points at the tee box, keeping the leading tip at the ball 100% solid
	if i < 3 and total_points > 6:
		alpha = float(i + 1) / 4.0

	return Color(point_color.r * 1.5, point_color.g * 1.5, point_color.b * 1.5, alpha)


var _landing_ring: MeshInstance3D = null


func _hide_landing_ring() -> void:
	if _landing_ring != null and is_instance_valid(_landing_ring):
		_landing_ring.visible = false


func _update_landing_ring(pos: Vector3) -> void:
	if _landing_ring == null or not is_instance_valid(_landing_ring):
		_landing_ring = MeshInstance3D.new()
		_landing_ring.name = "ShotTracerLandingRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 0.55
		torus.outer_radius = 0.82
		torus.rings = 24
		torus.ring_segments = 8
		_landing_ring.mesh = torus
		_landing_ring.scale = Vector3(1.0, 0.16, 1.0)
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.albedo_color = Color(0.98, 0.88, 0.35, 0.82)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.no_depth_test = false
		_landing_ring.material_override = ring_mat
		add_child(_landing_ring)
	_landing_ring.top_level = true
	_landing_ring.global_position = pos + Vector3(0.0, 0.03, 0.0)
	_landing_ring.visible = true


static func _resample_catmull_rom(raw_pts: Array, subdiv: int = 3) -> Array:
	var n := raw_pts.size()
	if n < 3 or subdiv <= 1:
		return raw_pts
	var smoothed: Array = []
	for i in range(n - 1):
		var p0: Vector3 = raw_pts[maxi(0, i - 1)]
		var p1: Vector3 = raw_pts[i]
		var p2: Vector3 = raw_pts[mini(n - 1, i + 1)]
		var p3: Vector3 = raw_pts[mini(n - 1, i + 2)]
		for s in range(subdiv):
			var t := float(s) / float(subdiv)
			var t2 := t * t
			var t3 := t2 * t
			var pt := 0.5 * (
				(2.0 * p1)
				+ (-p0 + p2) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
			)
			smoothed.append(pt)
	smoothed.append(raw_pts[n - 1])
	return smoothed


func create_ribbon_mesh():
	var arr_mesh := mesh as ArrayMesh
	if arr_mesh == null:
		return
	var smoothed_pts := _resample_catmull_rom(points, 3)
	var total_points := smoothed_pts.size()
	if total_points < 2:
		return
	var half_width : float = line_width * 0.5
	var orig_total := points.size()
	var smooth_peak := int(round(float(peak_index) / float(maxi(1, orig_total - 1)) * float(total_points - 1)))

	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var cam_dir := Vector3.UP
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		cam_dir = (vp.get_camera_3d().global_position - smoothed_pts[total_points / 2]).normalized()

	for i in range(total_points):
		var p: Vector3 = smoothed_pts[i]
		var tangent: Vector3
		if i == 0:
			tangent = (smoothed_pts[1] - p).normalized()
		elif i == total_points - 1:
			tangent = (p - smoothed_pts[i - 1]).normalized()
		else:
			tangent = (smoothed_pts[i + 1] - smoothed_pts[i - 1]).normalized()

		var side := tangent.cross(cam_dir)
		if side.length_squared() < 0.0001:
			side = tangent.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized()

		# Graceful broadcast taper: slim at clubface launch, confident mid-arc, feather-taper at drop
		var t_arc := float(i) / float(maxi(1, total_points - 1))
		var taper := clampf(smoothstep(0.0, 0.10, t_arc) * (1.0 - smoothstep(0.86, 1.0, t_arc) * 0.65), 0.25, 1.15)
		var hw := half_width * taper
		vertices.append(p - side * hw)
		vertices.append(p + side * hw)
		var c := _get_point_color(i, total_points, smooth_peak)
		colors.append(c)
		colors.append(c)

	for i in range(total_points - 1):
		var b := i * 2
		indices.append(b); indices.append(b + 1); indices.append(b + 2)
		indices.append(b + 1); indices.append(b + 3); indices.append(b + 2)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	arr_mesh.clear_surfaces()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null:
		material_override = material


func start_trail(start_pos: Vector3) -> void:
	clear_points()
	_hide_landing_ring()
	points.append(start_pos)
	is_active = true
	max_peak_y = start_pos.y
	peak_index = 0
	_mesh_dirty = false


func update_trail(current_pos: Vector3) -> void:
	if points.is_empty():
		points.append(current_pos)
		max_peak_y = current_pos.y
		peak_index = 0
		return

	if points.size() == 1:
		if points[0].distance_squared_to(current_pos) > 0.0001:
			points.append(current_pos)
			if current_pos.y > max_peak_y:
				max_peak_y = current_pos.y
				peak_index = 1
			_mesh_dirty = true
		return

	# If the ball hasn't moved significantly, avoid unnecessary redraws
	if points[-1].distance_squared_to(current_pos) < 0.00001:
		return

	var last_anchor : Vector3 = points[points.size() - 2]
	if last_anchor.distance_squared_to(current_pos) >= MIN_ANCHOR_DISTANCE_SQ and points.size() < MAX_POINTS:
		points.append(current_pos)
	else:
		points[points.size() - 1] = current_pos

	if current_pos.y > max_peak_y:
		max_peak_y = current_pos.y
		peak_index = points.size() - 1

	_mesh_dirty = true


func finalize_trail() -> void:
	is_active = false
	if _mesh_dirty:
		draw()
		_mesh_dirty = false
	if points.size() >= 2:
		_update_landing_ring(points[points.size() - 1])


func add_point(point: Vector3) -> void:
	update_trail(point)


func clear_points() -> void:
	points.clear()
	peak_index = 0
	max_peak_y = -999999.0
	_hide_landing_ring()
	is_active = false
	if mesh != null:
		var arr_mesh := mesh as ArrayMesh
		if arr_mesh != null:
			arr_mesh.clear_surfaces()
	_mesh_dirty = false



