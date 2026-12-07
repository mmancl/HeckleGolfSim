class_name CareerRNG
extends RefCounted

## Stateless, cross-platform deterministic 64-bit SplitMix64 PRNG.
## Never uses global stateful RNGs and stores seeds as decimal strings (Holes CH1, CH2).

var _state: int = 0


## Creates a deterministic CareerRNG from a decimal seed string and an arbitrary list of context tokens.
## Example: CareerRNG.from_context(meta["universe_seed_str"], ["hole_sim", 1, "S01_PRO_E03", 2, "AI_001", 14])
static func from_context(universe_seed_str: String, tokens: Array) -> RefCounted:
	var script_res := load("res://Utils/Career/career_rng.gd")
	var rng = script_res.new()
	var base_seed: int = parse_seed_str(universe_seed_str)
	var token_strs: PackedStringArray = PackedStringArray()
	for t in tokens:
		token_strs.append(str(t))
	var payload: String = "%d|%s" % [base_seed, "|".join(token_strs)]
	var sha_bytes: PackedByteArray = payload.sha256_buffer()
	var s: int = sha_bytes.decode_s64(0)
	if s == 0:
		s = -7046029254386353131 # 0x9E3779B97F4A7C15
	rng._state = s
	return rng


static func generate_new_seed_str() -> String:
	var r := RandomNumberGenerator.new()
	r.randomize()
	var hi: int = int(r.randi()) & 0x7FFFFFFF # positive 63-bit for clean string formatting
	var lo: int = int(r.randi()) & 0xFFFFFFFF
	var combined: int = (hi << 32) | lo
	if combined == 0:
		combined = 12345678901234567
	return str(combined)


static func parse_seed_str(seed_str: String) -> int:
	var clean := seed_str.strip_edges()
	if clean.is_valid_int():
		return int(clean)
	var b := clean.sha256_buffer()
	return b.decode_s64(0)


## Logical unsigned right shift for 64-bit signed GDScript ints.
static func _shr_u64(val: int, shift: int) -> int:
	if shift <= 0:
		return val
	if shift >= 64:
		return 0
	var mask: int = (1 << (64 - shift)) - 1
	return (val >> shift) & mask


## SplitMix64 step — pure 64-bit integer arithmetic (identical on x64 and ARM64 in Godot 4).
func next_u64() -> int:
	_state += -7046029254386353131 # 0x9E3779B97F4A7C15
	var z: int = _state
	z = (z ^ _shr_u64(z, 30)) * -4658895280553007687 # 0xBF58476D1CE4E5B9
	z = (z ^ _shr_u64(z, 27)) * -7723592293110705685 # 0x94D049BB133111EB
	z = z ^ _shr_u64(z, 31)
	return z & 0x7FFFFFFFFFFFFFFF # non-negative 63-bit


## Uniform float in [0.0, 1.0)
func next_float() -> float:
	return float(next_u64() & 0x1FFFFFFFFFFFFF) / 9007199254740992.0 # 2^53


## Inclusive integer range [min_val, max_val]
func next_int_range(min_val: int, max_val: int) -> int:
	if max_val <= min_val:
		return min_val
	var span: int = (max_val - min_val) + 1
	return min_val + int(next_u64() % span)


## Deterministic Box-Muller Gaussian N(mean, stddev) clamped to [mean - clamp_sigmas*sd, mean + clamp_sigmas*sd]
func next_gaussian(mean: float = 0.0, stddev: float = 1.0, clamp_sigmas: float = 3.5) -> float:
	var u1: float = maxf(1e-7, next_float())
	var u2: float = next_float()
	var z0: float = sqrt(-2.0 * log(u1)) * cos(TAU * u2)
	z0 = clampf(z0, -clamp_sigmas, clamp_sigmas)
	return mean + z0 * stddev


## Deterministic Fisher-Yates shuffle returning a new Array.
func shuffled(items: Array) -> Array:
	var copy := items.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j := next_int_range(0, i)
		var tmp = copy[i]
		copy[i] = copy[j]
		copy[j] = tmp
	return copy
