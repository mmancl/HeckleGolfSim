extends SceneTree

func _simulate_putt_distance_ft(bp, params, initial_speed_mps: float) -> float:
	var vel := Vector3(initial_speed_mps, 0.0, 0.0)
	var omega := Vector3.ZERO
	var pos := Vector3.ZERO
	var dt := 1.0 / 120.0
	var mass: float = bp.BallMass
	var steps := 0
	while vel.length() >= 0.12 and steps < 3600:
		var force: Vector3 = bp.CalculateForces(vel, omega, true, params)
		vel += (force / mass) * dt
		if vel.x < 0.0:
			break
		pos += vel * dt
		steps += 1
	return pos.x * 3.28084


func _initialize() -> void:
	print("==================================================")
	print("Running Long Putt Rolling Resistance Tests")
	print("==================================================")

	var physics_class = load("res://addons/openfairway/physics/BallPhysics.cs")
	var params_class = load("res://addons/openfairway/physics/PhysicsParams.cs")
	assert(physics_class != null, "BallPhysics.cs must load")
	assert(params_class != null, "PhysicsParams.cs must load")

	var bp = physics_class.new()
	var p = params_class.new()
	p.IsPutt = true
	p.RollingFriction = 0.112
	p.GrassViscosity = 0.0009
	p.FloorNormal = Vector3.UP
	p.SlopeForceScale = 1.0

	# 1. Verify short-putt multiplier is exactly 1.0
	var m_slow: float = bp.GetPuttRollingFrictionMultiplier(2.0)
	var m_thresh: float = bp.GetPuttRollingFrictionMultiplier(2.7)
	assert(is_equal_approx(m_slow, 1.0), "Short putt multiplier must be 1.0 (got %.3f)" % m_slow)
	assert(is_equal_approx(m_thresh, 1.0), "Threshold putt multiplier must be 1.0 (got %.3f)" % m_thresh)

	# 2. Verify high-speed putt multiplier increases progressively and is capped
	var m_long: float = bp.GetPuttRollingFrictionMultiplier(4.5)
	var m_very_long: float = bp.GetPuttRollingFrictionMultiplier(15.0)
	assert(m_long > 1.5, "Long putt multiplier at 4.5 m/s must exceed 1.5 (got %.3f)" % m_long)
	assert(is_equal_approx(m_very_long, 4.5), "Extreme putt multiplier must cap at 4.5 (got %.3f)" % m_very_long)

	# 3. Verify simulated distances
	var short_ft := _simulate_putt_distance_ft(bp, p, 2.5)
	var long_ft := _simulate_putt_distance_ft(bp, p, 6.3)
	print("Short putt (2.5 m/s / 5.6 mph): %.2f ft" % short_ft)
	print("Long putt  (6.3 m/s / 14.1 mph): %.2f ft" % long_ft)

	assert(short_ft >= 8.5 and short_ft <= 10.0, "Short putt distance should remain ~9.2 ft (got %.2f ft)" % short_ft)
	assert(long_ft >= 27.0 and long_ft <= 36.0, "Long putt that previously rolled ~59 ft should now roll ~30-33 ft (got %.2f ft)" % long_ft)

	print("PASS: Short putts unchanged; long 20+ ft lag putts tamed realistically.")
	quit(0)
