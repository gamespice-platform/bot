class_name GSBotAimSolver
extends RefCounted

## Optional aim solver for simulated bullets (drop and flight time): returns the point to aim at so a
## bullet meets a moving target. Off unless a game assigns [member GSBotAim.aim_solver].

const GRAVITY := 9.8



## Reads muzzle_velocity, bullet_gravity and drag off [param tuning] by duck typing (a gs-weapon
## GSWeaponBallistics fits, so does any Object or Dictionary with those names). Null or
## muzzle_velocity <= 0 means hitscan: [param target] comes back unchanged, as it does when no solution exists.
static func solve(muzzle: Vector3, target: Vector3, velocity: Vector3, tuning: Variant) -> Vector3:
	var v0 := _read(tuning, "muzzle_velocity", 0.0)
	if v0 <= 0.0:
		return target
	var g := GRAVITY * _read(tuning, "bullet_gravity", 1.0)
	return ClassDB.class_call_static(GSBotAim.MIND_CLASS, &"solve_lead", muzzle, target, velocity, v0, g, _read(tuning, "drag", 0.0))


static func _read(tuning: Variant, key: String, fallback: float) -> float:
	if tuning is Dictionary:
		return float(tuning.get(key, fallback))
	if tuning is Object and key in tuning:
		return float(tuning.get(key))
	return fallback
