extends Node2D

# Thin streaks of air that whip past, so you can FEEL how fast you are.
# They hang still in the world. It's the flyer (and camera) that rushes past them.

@export var player: Player

const COUNT := 34
const SHOW_FROM := 550.0     # slower than this: no streaks
const FULL_AT := 1100.0      # this fast: brightest and longest

var spots: Array[Vector2] = []
var last_spot := Vector2.ZERO
var strength := 0.0
var direction := Vector2.RIGHT


func _process(delta: float) -> void:
	if player == null:
		return
	var goal := 0.0
	if player.mode == Player.Mode.FLY and not player.crashed:
		goal = clampf(inverse_lerp(SHOW_FROM, FULL_AT, player.speed * player.pace), 0.0, 1.0)
	strength = move_toward(strength, goal, 2.5 * delta)

	var moved := player.position - last_spot
	last_spot = player.position
	if moved.length() > 0.5:
		direction = moved.normalized()

	# Where the camera is looking right now, a bit bigger than the screen.
	var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
	view = view.grow(150.0)
	if spots.is_empty():
		for i in COUNT:
			spots.append(random_spot(view))
	for i in COUNT:
		if not view.has_point(spots[i]):
			spots[i] = random_spot(view)          # left the screen: use it again somewhere ahead
			if direction.x > 0.3:
				spots[i].x = view.end.x - randf() * 140.0
	queue_redraw()


func random_spot(view: Rect2) -> Vector2:
	return view.position + Vector2(randf() * view.size.x, randf() * view.size.y)


func _draw() -> void:
	if strength <= 0.01 or player.terrain == null:
		return
	for i in spots.size():
		var ground := player.terrain
		if spots[i].y > ground.floor_at(spots[i].x) or spots[i].y < ground.ceil_at(spots[i].x):
			continue                                         # inside the rock: no wind here
		var size := 0.5 + 0.5 * float(i % 5) / 4.0           # some streaks bigger than others
		var tail := direction * (40.0 + 110.0 * strength) * size
		draw_line(spots[i], spots[i] - tail, Color(1, 1, 1, 0.28 * strength * size), 2.0)
