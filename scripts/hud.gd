extends CanvasLayer

# The flyer whose numbers we show. Plug it in from the Inspector.
@export var player: Player
# The eagle, so we can warn about it. Plug it in from the Inspector.
@export var eagle: Eagle

# How long a trick message stays on screen (seconds).
const TRICK_SHOW_TIME := 1.5

# Counts down while a trick message is showing.
var trick_timer := 0.0

# Grab the labels when the scene starts.
# $Distance means "my child node called Distance".
@onready var distance_label: Label = $Distance
@onready var speed_label: Label = $Speed
@onready var score_label: Label = $Score
@onready var prox_label: Label = $Prox
@onready var trick_label: Label = $Trick
@onready var combo_label: Label = $Combo
@onready var cowrie_label: Label = $Cowries
@onready var eagle_label: Label = $EagleWarning
@onready var zones: Control = $Zones

func _ready() -> void:
	# Start listening: whenever the flyer shouts trick_done, run show_trick.
	if player != null:
		player.trick_done.connect(show_trick)

	hide()                       # no numbers on the title screen
	player.jumped.connect(show)  # they appear the moment you leap
	zones.hide()
	player.jumped.connect(show_zones)	

func _process(delta: float) -> void:
	if player == null:
		return

	# Distance: how far right of the ledge we've got, in metres.
	distance_label.text = "%d m" % player.metres()

	# Speed: only while actually flying. Standing, falling or crashed shows 0.
	var kmh := 0
	if player.mode == Player.Mode.FLY and not player.crashed:
		kmh = int(player.speed * player.pace / Player.PIXELS_PER_METRE * 3.6)
	speed_label.text = "%d km/h" % kmh

	# Score: the same number the results screen shows.
	score_label.text = "%d pts" % player.score()

	cowrie_label.text = "%d cowries" % player.cowries


	# Warn while the eagle is hunting, with how far away it is.
	if eagle != null and eagle.state == Eagle.State.HUNT:
		var eagle_m := int(eagle.global_position.distance_to(player.global_position) / Player.PIXELS_PER_METRE)
		eagle_label.text = "CROWNED EAGLE  %d m  ·  hug the rock, or lose it in a cave" % eagle_m
	elif player.needs_dive() and SaveData.tutorial_done:
		eagle_label.text = "DIVE TO GET YOUR SPEED BACK"
	else:
		eagle_label.text = ""

	# While skimming the rock, show how long and how much.
	if player.prox_time > 0.2:
		prox_label.text = "PROXIMITY %.1f s   +%d" % [player.prox_time, int(player.prox_pending)]
	else:
		prox_label.text = ""
	

	# Show the combo while it's alive.
	if player.combo > 1:
		combo_label.text = "×%d COMBO" % player.combo
	else:
		combo_label.text = ""

	# Hide the trick message once its time is up.
	if trick_timer > 0.0:
		trick_timer -= delta
		if trick_timer <= 0.0:
			trick_label.text = ""


# Runs whenever the flyer shouts trick_done.
func show_trick(trick_name: String, points: int) -> void:
	if player.combo > 1:
		trick_label.text = "%s\n+%d  ×%d" % [trick_name, points, player.combo]
	else:
		trick_label.text = "%s\n+%d" % [trick_name, points]    # \n = new line

	trick_timer = TRICK_SHOW_TIME

func show_zones() -> void:
	if not SaveData.tutorial_done:
		return    # the guided first flight shows the sides instead
	zones.show()
	zones.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_interval(3.5)                           # stay for 3.5 seconds
	tween.tween_property(zones, "modulate:a", 0.0, 1.0) # then fade out over 1 second
	tween.tween_callback(zones.hide)
