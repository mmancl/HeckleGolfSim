class_name BroadcastCameraController
extends RefCounted

## Phase 6 Change 6.5: Broadcast Cinema Camera Polish & Strict DoF Guardrail
##   - Telephoto framing curves (~45-120mm effective focal length) during ball follow & replay
##   - Smooth horizon-locked exponential gimbal damping
##   - Ultra-subtle optical bokeh DoF STRICTLY limited to:
##       * Hole Flyovers (MODE_FLYOVER)
##       * Close-up Ball-Lie Inspection (MODE_LIE_INSPECT)
##       * Celebrations / Shot Replays (MODE_REPLAY)
##     100% OFF during Address (MODE_ADDRESS), Aiming HUD, and Active Ball Tracking (MODE_TRACKING)
##     so the aiming grid, tee markers, and TV shot tracer stay tack-sharp.

enum CameraMode {
	MODE_ADDRESS = 0,
	MODE_TRACKING = 1,
	MODE_FLYOVER = 2,
	MODE_LIE_INSPECT = 3,
	MODE_REPLAY = 4,
}


static func is_dof_permitted_for_mode(mode: int) -> bool:
	return mode == CameraMode.MODE_FLYOVER \
		or mode == CameraMode.MODE_LIE_INSPECT \
		or mode == CameraMode.MODE_REPLAY


static func compute_telephoto_fov(
	base_fov_deg: float,
	cam_to_ball_dist_m: float,
	ball_speed_mps: float,
	mode: int
) -> float:
	# Convert base FOV down smoothly toward a telephoto broadcast lens (~55-120mm -> 25..38 deg)
	# only as the ball flies deep downrange or during replays/flyovers.
	if mode == CameraMode.MODE_ADDRESS or mode == CameraMode.MODE_LIE_INSPECT:
		return base_fov_deg
	if mode == CameraMode.MODE_FLYOVER:
		return clampf(base_fov_deg * 0.86, 36.0, 52.0)

	# Distance curve: 0..35m keep natural wide tee/impact view; 35..220m tighten cleanly to telephoto
	var dist_t := clampf((cam_to_ball_dist_m - 28.0) / 175.0, 0.0, 1.0)
	dist_t = dist_t * dist_t * (3.0 - 2.0 * dist_t)
	var min_fov := 27.0 if mode == CameraMode.MODE_REPLAY else 30.0
	var max_fov := clampf(base_fov_deg, 40.0, 68.0)
	var speed_boost := clampf((ball_speed_mps - 20.0) / 55.0, 0.0, 0.15)
	return lerpf(max_fov, min_fov, clampf(dist_t + speed_boost * 0.25, 0.0, 1.0))


static func smooth_gimbal_basis(current: Basis, target: Basis, delta: float, stiffness: float = 8.5) -> Basis:
	var alpha := 1.0 - exp(-stiffness * maxf(delta, 0.0001))
	var q0 := current.get_rotation_quaternion().normalized()
	var q1 := target.get_rotation_quaternion().normalized()
	return Basis(q0.slerp(q1, clampf(alpha, 0.0, 1.0))).orthonormalized()


static func apply_optical_dof(
	cam_attrs: CameraAttributes,
	mode: int,
	focus_distance_m: float = 85.0,
	is_ultra: bool = true
) -> void:
	if cam_attrs == null:
		return
	if not (cam_attrs is CameraAttributesPhysical):
		if cam_attrs is CameraAttributesPractical:
			var p := cam_attrs as CameraAttributesPractical
			var permit_p := is_ultra and is_dof_permitted_for_mode(mode)
			p.dof_blur_far_enabled = permit_p
			p.dof_blur_near_enabled = false
			if permit_p:
				if mode == CameraMode.MODE_FLYOVER:
					p.dof_blur_far_distance = maxf(320.0, focus_distance_m)
					p.dof_blur_far_transition = maxf(240.0, p.dof_blur_far_distance * 0.75)
					p.dof_blur_amount = 0.015
				else:
					p.dof_blur_far_distance = maxf(18.0, focus_distance_m)
					p.dof_blur_far_transition = maxf(45.0, focus_distance_m * 0.85)
					p.dof_blur_amount = 0.055 if mode == CameraMode.MODE_LIE_INSPECT else 0.048
		return

	var phys := cam_attrs as CameraAttributesPhysical
	# CameraAttributesPhysical keeps focus clean by default (0.0 bokeh on address/tracking)
	if not is_ultra or not is_dof_permitted_for_mode(mode):
		phys.frustum_focus_distance = 100.0
		phys.frustum_focal_length = 35.0
		return

	phys.frustum_focus_distance = clampf(focus_distance_m, 4.0, 300.0)
	match mode:
		CameraMode.MODE_LIE_INSPECT:
			phys.frustum_focal_length = 68.0
		CameraMode.MODE_REPLAY:
			phys.frustum_focal_length = 72.0
		_:
			phys.frustum_focal_length = 46.0
