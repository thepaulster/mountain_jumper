extends Node2D
class_name Player


# Shouted whenever we do a trick. The HUD listens for it.
signal trick_done(trick_name: String, points: int)
signal died
signal jumped

# Which way the nose points (in radians).
# 0 = flat to the right. Bigger = nose further down.
# 0.42 is about 24 degrees down, the normal glide.
@export var angle := 0.42
# The ground. We plug it in from the Inspector in the Main scene.
@export var terrain:Terrain

# --- Steering: each control AIMS the nose at an angle ---
# Angles in radians: 0 = level, negative = nose up, positive = nose down.
const CLIMB_ANGLE := -0.35  # hold right: aim about 20° up
const DIVE := 0.42          # hands off: the normal glide, about 24° down
const FULL_CLIMB := 600.0   # this fast or faster: holding climbs fully
const SLOW_HOLD := 300.0    # this slow: holding just glides, until you have speed again
const HOLD_LOOK := -0.2     # while holding, the nose never looks lower than this (about 11° up)
var hold_look := 0.0        # how much we're showing that (0 = not at all, 1 = fully)
const DIVE_LIMIT := 1.3     # hold left: aim about 75° down
const AIM := 4.0            # how eagerly the nose swings toward its aim (bigger = snappier)
const MAX_TURN := 3.2       # the fastest the nose can ever swing (radians per second)
# --- Loops (steering) ---
# To loop: dive until you're fast, then hold right and KEEP holding once you've levelled out.
const LOOP_SPEED := 900.0   # your dive must get faster than this
const LOOP_KEEP := 780.0    # and you must still have this much once you've levelled out
const PULL := 2.8           # how fast the nose turns during a loop (radians per second)
var loop_ready := false     # did this speed come from your own dive?
var looping := false        # are we going round right now?

# Speed gained per second when pointing straight down.
const DIVE_PUSH := 650.0
# Speed lost per second when pointing straight up.
const CLIMB_COST := DIVE_PUSH    # must equal DIVE_PUSH, or tapping creates free energy
# Air pushing back. The faster you go, the harder it pushes.
const AIR_DRAG := 0.00051
# Extra speed lost while holding the pull. Stops endless loops.
const PULL_DRAG := 0.08
# Slowest and fastest you can ever go.
const MIN_SPEED := 60.0
const MAX_SPEED := 1250.0
# A wingsuit always sinks a little, even flying level.
const SINK := 40.0
# Not pulling up? Then you fall a bit more, so you always come down to the mountain.
const GLIDE_FALL := 60.0     # bigger = you come down sooner
# Wings need speed to hold you up. Slower than BEST_SPEED, you sink extra.
const BEST_SPEED := 600.0    # at this speed or faster, the wings work fully
const SLOW_SINK := 1300.0    # extra sinking (px/s) if you were almost stopped. Bigger = holding too long drops you sooner
# --- Pace: how fast the whole flight runs ---
# This speeds up everything together, so the controls keep the same feel.
const PACE_START := 1.2      # 1.0 = the old speed, 1.2 = 20% faster
const PACE_TOP := 1.6        # the fastest it ever gets
const PACE_TOP_AT := 90000.0 # how far (px) before it reaches PACE_TOP (~6400 m)
var pace := 1.0
# --- Lift: every new pull uses some up. Stops people floating along by tapping. ---
const PULL_COST := 0.12      # how much one tap uses (1.0 = a full tank)
const LIFT_BACK := 0.12      # how much comes back per second in a glide
const LIFT_DIVE := 1.5       # how much comes back per second in a dive
const EMPTY_FALL := 40.0     # extra sinking (px/s) when the tank is empty
const DIVE_ROOM := 220.0     # only suggest a dive when we're at least this high (px)
const TIRED_AT := 0.5        # below half a tank, pulling starts to get weaker
var lift := 1.0              # the tank: 1 = full, 0 = empty
var was_holding := false     # were we holding last beat? (to spot a new tap)

# Too high above the mountain? A downdraft pushes you back toward the action.
const DOWNDRAFT_START := 450.0   # height above the ground (px) where it begins
const DOWNDRAFT := 250.0         # how hard it pushes down at full strength (px/s)
# Stall: below STALL_SPEED you stall, above RECOVER_SPEED you fly again.
const STALL_SPEED := 230.0
const RECOVER_SPEED := 340.0
# While stalled, the nose drops toward this steep angle (about 70 degrees down)...
const STALL_NOSE := 1.2
# ...this quickly...
const STALL_DROP := 3.0
# ...and you fall this much extra.
const STALL_SINK := 260.0
# --- Proximity scoring ---
# Closer than this to the ground (pixels) counts as proximity flying.
const PROX_RANGE := 75.0
# Points per second at the edge of the range (double when almost touching).
const PROX_POINTS := 90.0

# --- Crash tumble ---
const BOUNCE := 0.35     # how much of a hit bounces back up (0 = thud, 1 = superball)
const SKID := 0.7        # how much forward speed survives each bounce
const SPIN := 9.0        # how fast the body spins after a crash (radians per second)
var tumble_velocity := Vector2.ZERO
var spin := 0.0

# Are we stalled right now?
var stalled := false

# How fast the flyer moves, in pixels per second.
var speed := 400.0
# Have we crashed? Once true, the flyer stops moving.
var crashed := false

# The three things the flyer can be doing.
enum Mode { LEDGE, FALL, FLY }
var mode := Mode.LEDGE    # every run starts standing on the ledge

# How hard gravity pulls during the free fall.
const GRAVITY := 1900.0
# How long the free fall lasts before the suit opens (seconds).
const FALL_TIME := 0.75

# Free fall movement (we don't use speed and angle until the suit opens).
var fall_velocity := Vector2.ZERO
var fall_timer := 0.0
var trick_points := 0      # points that are safely banked
var prox_time := 0.0       # how long the current close pass has lasted (seconds)
var prox_pending := 0.0    # points from the current close pass, not banked yet
# --- Loops (scoring) ---
const LOOP_POINTS := 200      # points for each full loop
const LOOP_BOOST := 120.0     # speed added for each full loop
var loop_turn := 0.0          # how far round this loop we are (negative = up)
var loops := 0                # loops this run

# --- Combo ---
const COMBO_MAX := 8          # highest multiplier
const COMBO_WINDOW := 3.5     # seconds you have to land the next trick
var combo := 0                # current multiplier (0 = no combo)
var combo_timer := 0.0        # seconds since the last trick

# --- Cowries ---
var cowries := 0              # shells collected this run
const COWRIE_VALUE := 10      # points for each shell

# --- Distance and score (the HUD and the results screen both read these) ---
const PIXELS_PER_METRE := 14.0    # 14 pixels in the game = 1 metre in real life
var best_x := 0.0             # furthest right we've flown this run

# --- Controls ---
var holding := false     # is the pull control (right side / Space / Up) held down?
var diving := false      # is the dive control (left side / Down) held down?
var touches := {}        # which finger is on which side: finger number -> "pull" or "dive"

# --- Sounds (the players live under Sounds in player.tscn) ---
@onready var sfx_jump: AudioStreamPlayer = $Sounds/Jump
@onready var sfx_suit: AudioStreamPlayer = $Sounds/Suit
@onready var sfx_coin: AudioStreamPlayer = $Sounds/Coin
@onready var sfx_trick: AudioStreamPlayer = $Sounds/Trick
@onready var sfx_stall: AudioStreamPlayer = $Sounds/Stall
@onready var sfx_crash: AudioStreamPlayer = $Sounds/Crash
@onready var sfx_wind: AudioStreamPlayer = $Sounds/Wind
@onready var sfx_thud: AudioStreamPlayer = $Sounds/Thud


func _physics_process(delta: float) -> void:
	if crashed:
		tumble(delta)    # crashed: bounce and roll down the slope
		return

	if mode == Mode.LEDGE:
		rotation = 0.0                              # stand upright
		return    # standing still (jumping happens in _unhandled_input)

	var old_angle := angle    # so we can see how much we turned this beat

	# Speed the flight up. (Real seconds are kept for the combo and close-pass timers.)
	var real_delta := delta
	var pace_goal := 1.0      # the guided first flight stays at the calm speed
	if SaveData.tutorial_done:
		pace_goal = lerpf(PACE_START, PACE_TOP, clampf(position.x / PACE_TOP_AT, 0.0, 1.0))
	pace = move_toward(pace, pace_goal, 0.3 * delta)
	delta *= pace

	if mode == Mode.FALL:
		free_fall(delta)
		return    # falling: skip the flying code too

	# --- Lift ---
	if holding and not was_holding:
		lift -= PULL_COST                    # a new tap uses some up
	was_holding = holding
	if not holding:
		lift += (LIFT_DIVE if diving else LIFT_BACK) * delta
	lift = clampf(lift, 0.0, 1.0)
	var strength := smoothstep(0.0, TIRED_AT, lift)    # 1 = pulls fully, 0 = no pull left

	if stalled:
		# Stalled: you can't steer. The nose falls toward STALL_NOSE by itself.
		var fall := angle_difference(angle, STALL_NOSE)
		angle += clamp(fall, -STALL_DROP * delta, STALL_DROP * delta)
		# Fast enough again? Then the suit flies again.
		if speed > RECOVER_SPEED:
			stalled = false
	elif looping:
		# Going round: keep turning, all the way.
		angle -= PULL * delta
	else:
		# Aim the nose: up while pulling, down while diving, glide hands-off.
		var target := DIVE
		if holding:
			# Getting slow? Ease the nose back down by itself, so holding never stalls.
			target = lerpf(DIVE, CLIMB_ANGLE, smoothstep(SLOW_HOLD, FULL_CLIMB, speed) * strength)
		elif diving:
			target = DIVE_LIMIT
		var diff := angle_difference(angle, target)
		var turn := diff * (1.0 - exp(-AIM * delta))        # a spring: big gap = fast, small gap = gentle
		angle += clampf(turn, -MAX_TURN * delta, MAX_TURN * delta)

	# --- Loops ---
	# Only a dive gets you ready to loop. Slow down again and you're not ready any more.
	if diving and speed > LOOP_SPEED:
		loop_ready = true
	elif speed < LOOP_KEEP:
		loop_ready = false

	if stalled or not holding:
		looping = false              # let go (or stalled): stop going round
	elif not looping and loop_ready and angle < 0.0:
		looping = true               # fast, levelled out and still holding: round we go!
		loop_turn = 0.0              # start counting from here

	if looping:
		loop_turn += angle - old_angle
	if looping and loop_turn <= -TAU:    # turned a full circle upward!
		looping = false
		loop_ready = false           # dive again for the next one
		loops += 1
		speed = minf(MAX_SPEED, speed + LOOP_BOOST)
		award("LOOP", LOOP_POINTS)    # multiply, bank and shout

	# --- Combo timer ---
	# Too long without a trick? The combo is lost.
	combo_timer += real_delta
	if combo_timer > COMBO_WINDOW:
		combo = 0

	# Keep the angle between -180° and 180°, so it never winds up after a loop.
	angle = wrapf(angle, -PI, PI)

	# How much the nose points down: +1 straight down, -1 straight up, 0 level.
	var down := sin(angle)

	if down > 0:
		speed += DIVE_PUSH * down * delta    # diving: gain speed
	else:
		speed += CLIMB_COST * down * delta   # climbing: down is negative, so we lose speed

	# Air pushes back. speed * speed means it gets much stronger when fast.
	speed -= AIR_DRAG * speed * speed * delta

	# Holding the pull costs a little extra speed.
	if holding and not stalled:
		speed *= exp(-PULL_DRAG * delta)

	# Keep speed between the slowest and fastest allowed.
	speed = clamp(speed, MIN_SPEED, MAX_SPEED)
	# Too slow? Stall.
	if not stalled and not looping and speed < STALL_SPEED:
		stalled = true
		sfx_stall.play()

	# Turn the angle into a direction arrow, then make it as long as our speed.
	var velocity := Vector2(cos(angle), sin(angle)) * speed
	velocity.y += SINK    # always drift down a little
	if not holding:
		velocity.y += GLIDE_FALL    # hands off: come down toward the slope

	# The slower we go, the less the wings hold us up.
	var slow := maxf(0.0, 1.0 - speed / BEST_SPEED)    # 0 at BEST_SPEED or faster, 1 when stopped
	velocity.y += SLOW_SINK * slow * slow
	velocity.y += EMPTY_FALL * (1.0 - strength)        # out of lift: sink until you dive

	# Downdraft: the higher above the mountain, the harder it pushes us back down.
	if terrain != null:
		var height := terrain.floor_at(position.x) - position.y         # how far above the ground
		var push := clampf((height - DOWNDRAFT_START) / 300.0, 0.0, 1.0) # 0 below 450, full by 750
		velocity.y += DOWNDRAFT * push

	if stalled:
		velocity.y += STALL_SINK    # stalled: drop like a stone

	# Move a little bit along that arrow this frame.
	position += velocity * delta
	# Did any part of us touch the ground, the roof or a floating mountain?
	var forward := Vector2(cos(angle), sin(angle))    # an arrow pointing where the nose points
	var nose := position + forward * 20.0
	var tail := position - forward * 20.0
	if terrain != null:
		for point in [nose, position, tail]:
			if point.y > terrain.floor_at(point.x) or point.y < terrain.ceil_at(point.x) or terrain.hits_island(point):
				crash(point.y < terrain.ceil_at(point.x))    # true if we hit a roof
				return

	best_x = maxf(best_x, position.x)    # only ever goes up, so loops don't shrink it

	# Score points for flying close to the ground.
	if terrain != null:
		update_proximity(real_delta)
	# Point the icon the way we are flying. While you hold, the nose keeps LOOKING up,
	# even when you're too slow to climb: you mush down until you dive for speed.
	var look_up := holding and not looping and not stalled and angle > HOLD_LOOK
	hold_look = move_toward(hold_look, 1.0 if look_up else 0.0, 5.0 * delta)
	rotation = lerp_angle(angle, minf(angle, HOLD_LOOK), hold_look)

	# Turn red while stalled so we can see it (just for testing).
	modulate = Color(1, 0.4, 0.4) if stalled else Color.WHITE

	update_wind()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		# Phone: left half of the screen dives, right half pulls up.
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var half := get_viewport().get_visible_rect().size.x / 2.0
			touches[touch.index] = "dive" if touch.position.x < half else "pull"
		else:
			touches.erase(touch.index)                 # that finger lifted off
		holding = touches.values().has("pull")
		diving = touches.values().has("dive")
	elif event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		return                                         # a pretend click made from a touch: already handled above
	elif event is InputEventMouseButton:
		# Computer: the left mouse button works like a finger, so the side matters too.
		var click := event as InputEventMouseButton
		if click.button_index != MOUSE_BUTTON_LEFT:
			return
		if click.pressed:
			var half := get_viewport().get_visible_rect().size.x / 2.0
			touches["mouse"] = "dive" if click.position.x < half else "pull"
		else:
			touches.erase("mouse")
		holding = touches.values().has("pull")
		diving = touches.values().has("dive")
	elif event.is_action_pressed("pull"):
		holding = true
	elif event.is_action_released("pull"):
		holding = false
	elif event.is_action_pressed("dive"):
		diving = true
	elif event.is_action_released("dive"):
		diving = false
	else:
		return                                         # some other key: ignore it

	# On the ledge, any control jumps
	if mode == Mode.LEDGE and not crashed and (holding or diving):
		jump()


func crash(hit_roof := false) -> void:
	if crashed:
		return                       # already crashing: don't crash twice
	crashed = true
	looping = false
	prox_time = 0.0                  # a close pass that ends in a crash is lost
	prox_pending = 0.0
	sfx_crash.play()
	update_wind()                    # the wind goes quiet

	# Keep part of our flying speed, in the direction we were going.
	tumble_velocity = Vector2(cos(angle), sin(angle)) * speed * 0.6
	if hit_roof:
		tumble_velocity.y = absf(tumble_velocity.y) + 150.0    # knocked down off the roof
	spin = SPIN if tumble_velocity.x >= 0.0 else -SPIN
	launch_helmet()
	speed = 0.0                      # the camera zooms back in, the HUD shows 0 km/h

	await get_tree().create_timer(1.2).timeout    # watch the tumble, then results
	died.emit()


func launch_helmet() -> void:
	var helmet := Helmet.new()
	helmet.terrain = terrain
	helmet.position = position + Vector2(0, -14)
	helmet.velocity = tumble_velocity * 1.2 + Vector2(60, -320)    # pops up and forward
	get_parent().add_child.call_deferred(helmet)    # add to Main, not to the player


func jump() -> void:
	mode = Mode.FALL
	fall_velocity = Vector2(330, -300)    # leap forward (right) and a little up
	jumped.emit()
	fall_timer = 0.0
	sfx_jump.play()


func free_fall(delta: float) -> void:
	fall_timer += delta
	fall_velocity.y += GRAVITY * delta    # gravity pulls us down faster and faster
	position += fall_velocity * delta

	# Tumble to face the way we're falling, but only partly.
	rotation = fall_velocity.angle() * 0.6

	# Time's up: the suit opens and we start flying.
	if fall_timer >= FALL_TIME:
		mode = Mode.FLY
		speed = maxf(420.0, fall_velocity.length())                  # keep the speed we built up
		angle = clampf(fall_velocity.angle(), 0.3, 1.2)              # start flying the way we were falling
		sfx_suit.play()


func update_proximity(delta: float) -> void:
	# How far is the ground below us? (Ground y minus our y.)
	var gap_below := terrain.floor_at(position.x) - position.y    # ground below us
	var gap_above := position.y - terrain.ceil_at(position.x)     # roof above us (huge if none)
	var gap_island := terrain.island_gap(position)                # nearest floating mountain
	var gap := minf(minf(gap_below, gap_above), gap_island)       # whichever is closest

	if gap < PROX_RANGE:
		# Close to the rock: the timer runs and points pile up.
		prox_time += delta
		# closeness goes from 1.0 (edge of the range) to 2.0 (touching).
		var closeness := 1.0 + (PROX_RANGE - gap) / PROX_RANGE
		prox_pending += PROX_POINTS * closeness * delta
		combo_timer = 0.0    # skimming the rock keeps your combo alive
	elif prox_time > 0.0:
		# We just pulled away: bank the points.
		if prox_time >= 1.2:
			# A proper pass counts as a trick: it gets multiplied.
			award("PROXIMITY %.1f s" % prox_time, int(prox_pending))
		else:
			# A tiny touch-and-go: keep the points, but no trick.
			trick_points += int(prox_pending)
		prox_time = 0.0
		prox_pending = 0.0


# Every trick goes through here: grow the combo, multiply, bank, shout.
func award(trick_name: String, points: int) -> void:
	combo = mini(COMBO_MAX, combo + 1)
	combo_timer = 0.0
	var total := points * combo
	trick_points += total
	trick_done.emit(trick_name, total)
	sfx_trick.play()


# How far we've flown, in metres.
func metres() -> int:
	return int(best_x / PIXELS_PER_METRE)


# The run's score: one point per metre, plus tricks, plus shells.
func score() -> int:
	return metres() + trick_points + cowries * COWRIE_VALUE


# Should the HUD tell the player to dive? (Out of lift, or holding while too slow.)
func needs_dive() -> bool:
	if mode != Mode.FLY or crashed or diving:
		return false
	if terrain == null or terrain.floor_at(position.x) - position.y < DIVE_ROOM:
		return false    # too close to the ground: a dive would crash us
	if terrain.rock_ahead(position.x - 30.0, 650.0):
		return false    # rocks in front: a dive would hit them
	return lift < TIRED_AT or (holding and speed < 440.0)


# A cowrie calls this when we fly into it.
func collect_cowrie() -> void:
	cowries += 1
	sfx_coin.pitch_scale = randf_range(0.95, 1.1)    # tiny variety so it never sounds robotic
	sfx_coin.play()


# The wind gets louder the faster we fly, and goes silent when we're not flying.
func update_wind() -> void:
	var loud := 0.0
	if mode == Mode.FLY and not crashed:
		loud = clampf((speed - 250.0) / 900.0, 0.0, 1.0)    # 0 when slow, 1 near top speed
	# Sound volume is measured in decibels, so we convert from 0..1.
	sfx_wind.volume_db = linear_to_db(maxf(loud, 0.001))


func tumble(delta: float) -> void:
	tumble_velocity.y += GRAVITY * delta     # gravity pulls the body down
	position += tumble_velocity * delta
	rotation += spin * delta

	# Hit the ground? Bounce.
	var ground := terrain.floor_at(position.x) - 12.0    # 12 = about half the body's height
	if position.y > ground:
		position.y = ground
		if tumble_velocity.y > 120.0:                    # a real hit: bounce
			tumble_velocity.y = -tumble_velocity.y * BOUNCE
			tumble_velocity.x *= SKID
			spin *= SKID
			sfx_thud.pitch_scale = randf_range(0.85, 1.1)   # each thud sounds a bit different
			sfx_thud.play()
		else:                                            # barely moving: slide to a stop
			tumble_velocity.y = 0.0
			tumble_velocity.x *= exp(-3.0 * delta)
			spin *= exp(-4.0 * delta)

	# Hit a roof while tumbling (inside a cave)? Get knocked back down.
	var roof := terrain.ceil_at(position.x) + 12.0
	if position.y < roof:
		position.y = roof
		tumble_velocity.y = absf(tumble_velocity.y)