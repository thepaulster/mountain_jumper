extends Camera2D

# Who the camera follows. We pick it in the Inspector.
# (Typed as Player now, so we can read its speed.)
@export var target: Player

# Look a bit ahead of the flyer (right) and a bit below it (down),
# so you can see what is coming.
const LOOK_AHEAD := Vector2(400, 110)
const LOOK_DIVE := Vector2(330, 230)    # nose down: look further down, so you see the bottom of a drop
const FOLLOW := 9.0                     # how tightly the camera follows (bigger = tighter)
var look := LOOK_AHEAD

# --- Speed zoom ---
const ZOOM_START_SPEED := 700.0   # below this speed: normal view
const ZOOM_FULL_SPEED := 1250.0   # at this speed: zoomed out the most
const ZOOM_FLY := 0.85            # normal flying: see a bit more than on the ledge
const ZOOM_OUT := 0.7             # diving fast: see more
const ZOOM_LATE := 0.86           # deep into a run everything is faster, so zoom out another 14%
const ZOOM_SMOOTH := 1.5          # how quickly the zoom changes (bigger = quicker)


func _ready() -> void:
	position_smoothing_speed = FOLLOW


func _physics_process(delta: float) -> void:
	if target == null:
		return    # nothing to follow yet

	# How zoomed should we be? Normal (1.0) unless we're flying fast.
	var goal := 1.0
	if target.mode == Player.Mode.FLY and not target.crashed:
		# 0 at ZOOM_START_SPEED, 1 at ZOOM_FULL_SPEED, kept between 0 and 1.
		var t := clampf(inverse_lerp(ZOOM_START_SPEED, ZOOM_FULL_SPEED, target.speed), 0.0, 1.0)
		goal = lerpf(ZOOM_FLY, ZOOM_OUT, t)
		# 0 at the starting pace, 1 at the top pace.
		var late := clampf(inverse_lerp(Player.PACE_START, Player.PACE_TOP, target.pace), 0.0, 1.0)
		goal *= lerpf(1.0, ZOOM_LATE, late)

	# Move a little toward the goal each beat, so the zoom glides instead of jumping.
	var z := lerpf(zoom.x, goal, ZOOM_SMOOTH * delta)
	zoom = Vector2(z, z)

	# Dividing by the zoom pushes the look-ahead further when zoomed out,
	# so at high speed you see further ahead.
	# When the nose points down, look down too.
	var steep := clampf(inverse_lerp(0.5, 1.2, target.angle), 0.0, 1.0)
	look = look.lerp(LOOK_AHEAD.lerp(LOOK_DIVE, steep), 5.0 * delta)
	position = target.position + look / z