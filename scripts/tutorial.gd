extends CanvasLayer

# The guided first flight. Time almost stops until the player does what the
# lesson asks. While they do it, time runs normally, so they feel the result.
# Shown once, then remembered in the SaveData notebook.

@export var player: Player
@export var terrain: Terrain

const SLOW := 0.08          # time crawls while we wait for the player
const SETTLE := 0.25        # seconds of normal flying before the first lesson
const LOW := 130.0          # this close to the ground (px), the dive lesson ends early
const SAFE := 90.0          # during the lessons you can't sink lower than this

# The lessons, in order.
# "do" is what the player must do, "time" is for how long (seconds).
const LESSONS := [
	{"do": "pull", "time": 0.8, "text": "HOLD HERE\nto climb", "good": "GOOD!\nkeep holding", "key": "SPACE"},
	{"do": "glide", "time": 0.7, "text": "LET GO\nto glide", "good": "GLIDING", "key": ""},
	{"do": "dive", "time": 0.5, "text": "HOLD HERE\nto dive", "good": "FASTER!\nkeep holding", "key": "DOWN ARROW"},
	{"do": "pull", "time": 0.6, "text": "HOLD HERE\nto pull up", "good": "GOOD!\nkeep holding", "key": "SPACE"},
]

@onready var left: ColorRect = $Sides/Left
@onready var right: ColorRect = $Sides/Right
@onready var left_label: Label = $Sides/Left/Text
@onready var right_label: Label = $Sides/Right/Text
@onready var middle_label: Label = $Middle

var step := -1              # which lesson we're on (-1 = not started)
var progress := 0.0         # how long they've done the right thing (seconds)
var running := false
var ending := 0.0           # counts down while "YOU'RE FLYING!" shows


func _ready() -> void:
	hide()
	if player == null or terrain == null:
		push_error("Tutorial: set the Player and Terrain boxes in main.tscn")
		set_process(false)
		set_physics_process(false)
		return
	running = not SaveData.tutorial_done    # already learned? then never show


func _exit_tree() -> void:
	Engine.time_scale = 1.0                 # never leave the game in slow motion


func _process(delta: float) -> void:
	if ending > 0.0:
		ending -= delta
		if ending <= 0.0:
			hide()
		return
	if not running or player.mode != Player.Mode.FLY:
		return
	if player.crashed:
		stop()                              # crashed mid-lesson: try again next run
		return

	if step == -1:                          # let the suit open first
		progress += delta
		if progress >= SETTLE:
			start_lesson(0)
		return

	var lesson: Dictionary = LESSONS[step]
	var doing: bool = is_doing(lesson["do"])
	if doing:
		progress += delta                   # short taps count too: they add up
	Engine.time_scale = 1.0 if doing else SLOW
	show_text(lesson, doing)

	var too_low: bool = lesson["do"] == "dive" and doing and height() < LOW
	if progress >= lesson["time"] or too_low:
		if step + 1 < LESSONS.size():
			start_lesson(step + 1)
		else:
			finish()


# Nobody should crash while they're still learning: hold them just above the ground.
func _physics_process(_delta: float) -> void:
	if not running or step < 0 or player.crashed:
		return
	player.lift = 1.0                       # and don't let lots of taps tire them out
	if height() < SAFE:
		player.position.y = terrain.floor_at(player.position.x) - SAFE


func start_lesson(number: int) -> void:
	step = number
	progress = 0.0
	show()


# Is the player doing what this lesson asks?
func is_doing(what: String) -> bool:
	match what:
		"pull":
			return player.holding
		"dive":
			return player.diving and not player.holding
	return not player.holding and not player.diving    # "glide": hands off


func height() -> float:
	return terrain.floor_at(player.position.x) - player.position.y


# Light up the side to press and put the words on it.
func show_text(lesson: Dictionary, doing: bool) -> void:
	var words: String = lesson["good"] if doing else lesson["text"]
	var key: String = lesson["key"]
	if key != "" and not doing and not DisplayServer.is_touchscreen_available():
		words += "\n(" + key + ")"          # on a computer, show the key too

	var what: String = lesson["do"]
	left.self_modulate.a = 1.0 if what == "dive" else 0.0
	right.self_modulate.a = 1.0 if what == "pull" else 0.0
	left_label.text = words if what == "dive" else ""
	right_label.text = words if what == "pull" else ""
	middle_label.text = words if what == "glide" else ""


func finish() -> void:
	SaveData.tutorial_done = true
	SaveData.save_game()
	stop()
	left.self_modulate.a = 0.0
	right.self_modulate.a = 0.0
	left_label.text = ""
	right_label.text = ""
	middle_label.text = "YOU'RE FLYING!"
	show()
	ending = 1.5


func stop() -> void:
	running = false
	Engine.time_scale = 1.0
	hide()
