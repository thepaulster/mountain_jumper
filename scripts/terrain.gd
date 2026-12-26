extends Node2D
class_name Terrain

# The flyer. We need it to know when to build more mountain.
@export var player: Player

# Distance between the points along the slope (pixels).
const STEP := 16.0

# Build this far ahead of the flyer, and throw away pieces this far behind.
const BUILD_AHEAD := 3500.0
const KEEP_BEHIND := 1500.0

# Colours for now. Later your Inkscape textures replace these.
const ROCK_COLOR := Color(0.16, 0.24, 0.21)
const EDGE_COLOR := Color(0.5, 0.66, 0.44)
const ROOF_COLOR := Color(0.12, 0.18, 0.16)        # underside of overhangs, a bit darker
const ROOF_EDGE_COLOR := Color(0.3, 0.4, 0.34)
const CAVE_BACK_COLOR := Color(0.06, 0.09, 0.08)   # the dark back wall inside caves
const ISLAND_COLOR := Color(0.3, 0.33, 0.42)        # bluish floating rock
const ISLAND_TOP_COLOR := Color(0.45, 0.75, 0.5)    # mossy green top
const SPIRE_COLOR := Color(0.33, 0.27, 0.3)         # dark needle rock
const VINE_COLOR := Color(0.3, 0.55, 0.35)          # hanging vines (just decoration)
# --- Pacing: calm stretches between hazards ---
const WARMUP := 2500.0       # the first 2500 px (~180 m) of a run are calm
const WARMUP_LESSON := 7000.0 # ...longer on the guided first flight
const CALM_EASY := 1300.0    # breather length at the start of a run
const CALM_HARD := 600.0     # breather length deep into a run
const HARD_AT := 45000.0     # distance (~3200 m) where the run is at its hardest
var need_breather := false   # true when the next chunk must be calm
var in_a_row := 0            # hazards since the last breather

# --- Tunnels (drops, winding caves, teeth) ---
const BEND := 300.0          # how gently a tunnel bends (bigger = gentler)
const MOUTH := 750.0         # how long the roof takes to close in at the start and open at the end
const TUNNELS := ["cave", "drop", "winding", "teeth", "split"]    # these get a dark back wall
var hazard_bag: Array[String] = ["split", "drop", "winding"]    # every run starts with these three, then random order

# What ceil_at returns where there is no roof: "very far up".
const NO_CEILING := -1.0e9

# Where the track currently ends. The next piece starts exactly here.
var end_x := 0.0      # the slope starts right at the foot of the cliff...
var end_y := 620.0    # ...620 pixels below the ledge

# What the last hazard was, so we never get the same one twice in a row.
var last_kind := "open"

# Every piece we have built, oldest first.
var chunks: Array = []


func _ready() -> void:
	# The summit ledge: flat on top at height 0, ending in a cliff at x = 0.
	var ledge := Polygon2D.new()
	ledge.polygon = PackedVector2Array([
		Vector2(-900, 0), Vector2(0, 0),       # the flat top
		Vector2(0, 3000), Vector2(-900, 3000), # straight down the cliff, deep underground
	])
	ledge.color = ROCK_COLOR
	add_child(ledge)

	var ledge_edge := Line2D.new()
	ledge_edge.points = PackedVector2Array([Vector2(-900, 0), Vector2(0, 0)])
	ledge_edge.width = 4.0
	ledge_edge.default_color = EDGE_COLOR
	ledge.add_child(ledge_edge)

	# A gentle first piece, so the start is calm.
	add_chunk("open", 1500.0, 0.6, 10.0)

	if player == null:
		push_error("Terrain: drag the Player into the Player box in the Inspector!")


func _physics_process(_delta: float) -> void:
	if player == null:
		return

	# Getting close to the end of the track? Lay more pieces.
	while end_x < player.position.x + BUILD_AHEAD:
		add_next_chunk()

	# Throw away pieces that are far behind the flyer.
	while chunks.size() > 2 and chunks[0].end_x < player.position.x - KEEP_BEHIND:
		chunks[0].node.queue_free()    # remove it from the game
		chunks.pop_front()             # and from our list


# Build one hazard piece of the given kind, with its own random numbers.
func add_hazard(kind: String) -> void:
	match kind:
		"spires":
			add_spires()
		"overhang":
			#                             length                  grade                    hills                 gap                   wobble ramp_in ramp_out
			var chunk := add_chunk(kind, randf_range(750, 1100), randf_range(0.45, 0.62), randf_range(10, 22), randf_range(220, 265) + 35.0 * hardness(), 20.0, 0.28, 0.25)
			cowries_in_gap(chunk, 0.32, 0.7, 60.0)     # under the overhang
		"cave":
			var chunk := add_chunk(kind, randf_range(1400, 2200), randf_range(0.36, 0.55), randf_range(40, 72), randf_range(225, 275) + 35.0 * hardness(), 30.0, 0.18, 0.18)
			cowries_in_gap(chunk, 0.12, 0.88, 80.0)    # all the way through the tunnel
		"islands":
			# A calm slope underneath, then a row of floating mountains above it.
			var chunk := add_chunk(kind, randf_range(1200, 1700), randf_range(0.45, 0.6), randf_range(10, 20))
			add_islands(chunk)                         # (islands place their own cowries)

		"drop":
			add_drop()
		"winding":
			add_winding()
		"teeth":
			add_teeth()
		"gates":
			add_gates()
		"split":
			add_split()

	last_kind = kind


# How far into the run are we? 0 at the start, 1 at its hardest.
func hardness() -> float:
	return clampf(end_x / HARD_AT, 0.0, 1.0)


# A tunnel built around a flight path: first we choose the path, then we put the
# floor under it and the roof over it. So there is always a way through.
# legs = a list of [length, steepness]. Steepness: 0.5 = glide, 1.5 or more = dive!
# room = how wide the tunnel is.
func add_tunnel(kind: String, legs: Array, room: float) -> Dictionary:
	var heights := PackedFloat32Array()
	var ceilings := PackedFloat32Array()
	var grade := 0.5
	var path := end_y - room * sqrt(1.0 + grade * grade) / 2.0    # the middle of the tunnel

	var total := 0
	for leg in legs:
		total += int(leg[0] / STEP)

	var i := 0
	for leg in legs:
		for n in int(leg[0] / STEP):
			var half := room * sqrt(1.0 + grade * grade) / 2.0    # steep tunnels need more height
			var rough := 6.0 * sin(i * 0.9) + 4.0 * sin(i * 2.3)  # rocky edges
			if i == 0:
				rough = 0.0
			heights.append(path + half + rough)
			var from_end := minf(i, total - i) * STEP             # distance to the nearest mouth
			var open := 1.0 - smoothstep(0.0, MOUTH, from_end)    # 1 at the mouths, 0 inside
			ceilings.append(path - half + rough - 1500.0 * open)
			grade = move_toward(grade, leg[1], STEP / BEND)
			path += grade * STEP
			i += 1
	heights.append(path + room * sqrt(1.0 + grade * grade) / 2.0)
	ceilings.append(heights[i] - 1700.0)
	return build_chunk(kind, heights, ceilings)


# The mountain falls away under you and a roof closes in: dive or hit the rock!
func add_drop() -> void:
	var d := hardness()
	var steep := lerpf(1.3, 1.9, d) * randf_range(0.9, 1.1)
	var chunk := add_tunnel("drop", [
		[800.0, 0.45],                                # the edge
		[randf_range(450.0, 600.0) + 150.0 * d, steep],  # the fall
		[900.0, 0.35],                                # pull out!
	], lerpf(300.0, 330.0, d))    # a bit wider later, because you fly faster
	cowries_in_gap(chunk, 0.3, 0.75, 75.0)            # the shells show the line to fly


# A cave that keeps bending: dive, level out, dive again.
func add_winding() -> void:
	var d := hardness()
	var legs := [[800.0, 0.5]]
	for n in 2 + int(d * 2.0):                        # 2 bends early, up to 4 later
		legs.append([randf_range(330.0, 420.0), lerpf(1.0, 1.3, d)])    # down...
		legs.append([randf_range(380.0, 480.0), 0.2])                   # ...and level
	legs.append([600.0, 0.5])
	var chunk := add_tunnel("winding", legs, lerpf(300.0, 325.0, d))
	cowries_in_gap(chunk, 0.18, 0.85, 95.0)


# A tunnel with rock teeth from the floor and the roof, one after the other.
func add_teeth() -> void:
	var d := hardness()
	var count := 3 + int(d * 3.0)                     # 3 teeth early, up to 6 later
	var spacing := lerpf(580.0, 600.0, d)
	var chunk := add_tunnel("teeth", [[1500.0 + count * spacing, 0.5]], lerpf(350.0, 385.0, d))
	var from_roof := randf() < 0.5
	for i in count:
		var x: float = chunk.start_x + 850.0 + i * spacing
		var tall := lerpf(125.0, 155.0, d) * randf_range(0.9, 1.1)
		if from_roof:
			var tooth := make_hanging(x, 85.0, ceil_at(x) + tall, tall)
			tooth[0].y = ceil_at(tooth[0].x) - 6.0    # tuck the top corners into the sloping roof
			tooth[7].y = ceil_at(tooth[7].x) - 6.0
			tooth[1].y = maxf(tooth[1].y, tooth[0].y + 15.0)
			tooth[6].y = maxf(tooth[6].y, tooth[7].y + 15.0)
			add_rock(chunk, tooth)
			add_cowrie(chunk, Vector2(x, (ceil_at(x) + tall + floor_at(x)) / 2.0))
		else:
			add_rock(chunk, make_spire(x, 85.0, tall))
			add_cowrie(chunk, Vector2(x, (floor_at(x) - tall + ceil_at(x)) / 2.0))
		from_roof = not from_roof


# One cave that splits in two around a long rock. High road: easy, few shells.
# Low road: tighter, full of shells. The player chooses!
func add_split() -> void:
	var d := hardness()
	var rock_long := randf_range(900.0, 1300.0)
	var chunk := add_tunnel("split", [
		[1000.0, 0.45], [rock_long * 0.5, 0.75], [rock_long * 0.5, 0.35], [900.0, 0.5],
	], lerpf(620.0, 660.0, d))

	# The rock in the middle: thin at both ends, fat in the middle.
	var from: float = chunk.start_x + 900.0
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for k in 21:
		var t := k / 20.0                             # 0 = its nose, 1 = its tail
		var x := from + t * rock_long
		var room := floor_at(x) - ceil_at(x)
		var thick := 130.0 * pow(sin(t * PI), 0.6)
		var middle := ceil_at(x) + room * 0.53        # a bit low, so the low road is tighter
		top.append(Vector2(x, middle - thick / 2.0 - 1.0))
		bottom.append(Vector2(x, middle + thick / 2.0 + 1.0 + (8.0 * sin(k * 2.1) if k > 0 and k < 20 else 0.0)))
		if k > 1 and k < 19:
			add_cowrie(chunk, Vector2(x, (floor_at(x) + middle + thick / 2.0) / 2.0))        # low road
			if k % 5 == 0:
				add_cowrie(chunk, Vector2(x, (ceil_at(x) + middle - thick / 2.0) / 2.0))    # high road
	bottom.reverse()
	var shape := top.duplicate()
	shape.append_array(bottom)
	var rock := add_shape(chunk.node, shape, SPIRE_COLOR)
	add_edge(rock, top, EDGE_COLOR)
	chunk.islands.append(shape)


# Rock gates on an open slope: each has one hole, at a different height. Find it!
func add_gates() -> void:
	var d := hardness()
	var count := 3 + int(d * 2.0)
	var spacing := lerpf(740.0, 780.0, d)
	var hole := lerpf(245.0, 255.0, d)                # how big the hole is
	var chunk := add_chunk("gates", 900.0 + count * spacing, 0.55, 5.0)
	var low := randf() < 0.5
	for i in count:
		var x: float = chunk.start_x + 700.0 + i * spacing
		var middle := randf_range(150.0, 180.0) if low else randf_range(290.0, 340.0)    # height of the hole
		var ground := floor_at(x)
		if middle - hole / 2.0 > 40.0:
			add_rock(chunk, make_spire(x, 80.0, middle - hole / 2.0))
		add_rock(chunk, make_hanging(x, 110.0, ground - middle - hole / 2.0, 1500.0))
		for k in range(-1, 2):
			add_cowrie(chunk, Vector2(x + k * 45.0, ground - middle + k * 22.0))
		low = not low


# Draw a rock and remember it, so the flyer can hit it (and skim it for points).
func add_rock(chunk: Dictionary, shape: PackedVector2Array) -> void:
	var rock := add_shape(chunk.node, shape, SPIRE_COLOR)
	add_edge(rock, shape.slice(0, 5), EDGE_COLOR)
	chunk.islands.append(shape)


# A rock hanging down, with its tip at height "tip" (y). "tall" = how far up it goes.
func make_hanging(x: float, width: float, tip: float, tall: float) -> PackedVector2Array:
	var half := width / 2.0
	return PackedVector2Array([
		Vector2(x - half, tip - tall),
		Vector2(x - half * 0.9, tip - minf(tall * 0.6, 130.0)),
		Vector2(x - half * 0.5, tip - 45.0),
		Vector2(x - 5.0, tip),
		Vector2(x + 6.0, tip - 6.0),
		Vector2(x + half * 0.55, tip - 55.0),
		Vector2(x + half * 0.9, tip - minf(tall * 0.6, 140.0)),
		Vector2(x + half, tip - tall),
	])


# Build one piece of mountain.
# gap = 0 means no roof. ramp_in / ramp_out = how much of the piece (0 to 1)
# the roof takes to close in at the start and open up at the end.
func add_chunk(kind: String, length: float, grade: float, hills: float,
		gap := 0.0, wobble := 0.0, ramp_in := 0.0, ramp_out := 0.0) -> Dictionary:
	var count := int(length / STEP)

	# ---------- floor heights (same as before) ----------
	var big_wave := randf_range(420.0, 720.0)
	var big_shift := randf() * TAU
	var small_wave := randf_range(160.0, 260.0)
	var small_shift := randf() * TAU
	var lumps := randf_range(3.0, 8.0)

	var heights := PackedFloat32Array()
	for i in count + 1:
		var dx := i * STEP
		var fade := minf(1.0, dx / 260.0)
		var y := end_y + grade * dx
		y += fade * hills * (sin(dx / big_wave * TAU + big_shift) - sin(big_shift))
		y += fade * lumps * (sin(dx / small_wave * TAU + small_shift) - sin(small_shift))
		heights.append(y)

	# ---------- ceiling heights (only if this piece has a roof) ----------
	var ceilings := PackedFloat32Array()
	if gap > 0.0:
		var roof_wave := randf_range(260.0, 420.0)
		var roof_shift := randf() * TAU
		for i in count + 1:
			var t := float(i) / count    # how far along the piece: 0 at start, 1 at end
			var g: float
			if t < ramp_in:
				# Closing in: from a huge gap down to the narrow gap.
				g = lerpf(1700.0, gap, smoothstep(0.0, 1.0, t / ramp_in))
			elif t > 1.0 - ramp_out:
				# Opening up again at the end.
				g = lerpf(1700.0, gap, smoothstep(0.0, 1.0, (1.0 - t) / ramp_out))
			else:
				# The narrow part, wobbling a little so it isn't too regular.
				g = gap + wobble * (0.5 + 0.5 * sin(i * STEP / roof_wave * TAU + roof_shift))
			ceilings.append(heights[i] - g)    # the roof is "gap" pixels above the floor

	return build_chunk(kind, heights, ceilings)


# Draw a piece from its floor heights and roof heights (empty = no roof), and remember it.
func build_chunk(kind: String, heights: PackedFloat32Array, ceilings: PackedFloat32Array) -> Dictionary:
	var count := heights.size() - 1
	var has_roof := not ceilings.is_empty()

	# One container node per piece, so everything in it can be deleted together.
	var node := Node2D.new()
	add_child(node)

	var last_x := end_x + count * STEP
	var floor_line := PackedVector2Array()
	var roof_line := PackedVector2Array()
	for i in count + 1:
		floor_line.append(Vector2(end_x + i * STEP, heights[i]))
		if has_roof:
			roof_line.append(Vector2(end_x + i * STEP, ceilings[i]))

	# Caves get a dark back wall between roof and floor. Drawn first, so it sits behind.
	if kind in TUNNELS:
		var back_shape := roof_line.duplicate()
		var floor_backwards := floor_line.duplicate()
		floor_backwards.reverse()
		back_shape.append_array(floor_backwards)
		add_shape(node, back_shape, CAVE_BACK_COLOR)

	# The floor: top line, then down deep underground and back.
	var floor_shape := floor_line.duplicate()
	floor_shape.append(Vector2(last_x, heights[count] + 3000.0))
	floor_shape.append(Vector2(end_x, heights[0] + 3000.0))
	var floor_poly := add_shape(node, floor_shape, ROCK_COLOR)
	add_edge(floor_poly, floor_line, EDGE_COLOR)

	# The roof: roof line, then up high and back.
	if has_roof:
		var highest := ceilings[0]
		for c in ceilings:
			highest = minf(highest, c)    # smallest y = highest point
		var roof_shape := roof_line.duplicate()
		roof_shape.append(Vector2(last_x, highest - 3000.0))
		roof_shape.append(Vector2(end_x, highest - 3000.0))
		var roof_poly := add_shape(node, roof_shape, ROOF_COLOR)
		add_edge(roof_poly, roof_line, ROOF_EDGE_COLOR)

	# Remember this piece, then move the end of the track.
	var chunk := {
		"kind": kind, "start_x": end_x, "end_x": last_x,
		"heights": heights, "ceilings": ceilings, "node": node,
		"islands": [],    # floating mountains (and spires) over this piece
	}
	chunks.append(chunk)
	end_x = last_x
	end_y = heights[count]
	return chunk    # hand the piece back, so add_islands can use it


# Decides what comes next: calm, or the next hazard from the bag.
func add_next_chunk() -> void:
	var warmup := WARMUP if SaveData.tutorial_done else WARMUP_LESSON
	if end_x < warmup or need_breather:
		add_breather()
		need_breather = false
		in_a_row = 0
		return

	if hazard_bag.is_empty():
		hazard_bag = ["drop", "winding", "split", "teeth", "gates", "drop", "spires", "overhang", "cave", "islands"]    # refill (drops twice!)
		hazard_bag.shuffle()                                      # shake the bag

	if hazard_bag[0] == last_kind and hazard_bag.size() > 1:    # never the same one twice in a row
		hazard_bag.push_back(hazard_bag.pop_front())            # move it to the back
	var kind: String = hazard_bag.pop_front()    # take the next one out
	add_hazard(kind)

	# Early on: calm after every hazard. Later: two, then three hazards back to back.
	in_a_row += 1
	need_breather = in_a_row >= 1 + int(hardness() * 2.99)


# A gentle open slope with a lazy arc of cowries: a reward for surviving.
func add_breather() -> void:
	var d := clampf(end_x / HARD_AT, 0.0, 1.0)     # 0 at the start, 1 deep in the run
	var length := lerpf(CALM_EASY, CALM_HARD, d)   # long breathers early, short ones later
	var chunk := add_chunk("open", length, 0.5, 6.0)   # gentle slope, small hills

	var start: float = chunk.start_x
	var finish: float = chunk.end_x
	for i in 7:                                    # 7 cowries in a rainbow arc
		var t := i / 6.0                           # 0.0, 0.17, 0.33 ... 1.0
		var x := lerpf(start, finish, 0.2 + 0.6 * t)       # across the middle of the slope
		var lift := 110.0 + sin(t * PI) * 90.0              # higher in the middle of the arc
		add_cowrie(chunk, Vector2(x, floor_at(x) - lift))


# A stretch of gentle slope with 2-4 rock needles to hop over.
func add_spires() -> void:
	var d := clampf(end_x / HARD_AT, 0.0, 1.0)          # 0 early in a run, 1 deep in
	var count := 2 + int(d * 1.5)                       # 2 spires early, 3 later
	var spacing := lerpf(700.0, 860.0, d)               # you fly faster later, so you need MORE room to dive between them
	var length := 600.0 + count * spacing
	var chunk := add_chunk("spires", length, 0.58, 5.0) # as steep as your glide, so you never sink into them

	var start: float = chunk.start_x
	for i in count:
		var x := start + 450.0 + i * spacing + randf_range(-60.0, 60.0)
		var height := lerpf(115.0, 150.0, d) * randf_range(0.85, 1.1)   # a bit taller later on, but always hoppable
		var poly := make_spire(x, randf_range(50.0, 75.0), height)

		var rock := add_shape(chunk.node, poly, SPIRE_COLOR)
		add_edge(rock, poly.slice(0, 5), EDGE_COLOR)    # mossy rim up the left side to the tip
		chunk.islands.append(poly)                      # stored like an island: crash + proximity for free

		add_cowrie(chunk, Vector2(x, floor_at(x) - height - 55.0))     # reward for hopping close


# The shape of one needle: wide at the bottom, sharp at the top, a bit jagged.
func make_spire(x: float, width: float, height: float) -> PackedVector2Array:
	var base := floor_at(x)
	var top := base - height
	var half := width / 2.0
	return PackedVector2Array([
		Vector2(x - half, floor_at(x - half) + 25.0),      # sunk into the ground: no gap underneath
		Vector2(x - half * 0.8, base - height * 0.4),
		Vector2(x - half * 0.45, base - height * 0.75),
		Vector2(x - 4.0, top),                              # the tip
		Vector2(x + 5.0, top + 8.0),
		Vector2(x + half * 0.5, base - height * 0.7),
		Vector2(x + half * 0.85, base - height * 0.35),
		Vector2(x + half, floor_at(x + half) + 25.0),
	])


# Small helpers so we don't repeat the same 4 lines everywhere.
func add_shape(parent: Node, points: PackedVector2Array, color: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.polygon = points
	poly.color = color
	parent.add_child(poly)
	return poly


func add_edge(parent: Node, points: PackedVector2Array, color: Color) -> void:
	var edge := Line2D.new()
	edge.points = points
	edge.width = 4.0
	edge.default_color = color
	parent.add_child(edge)


# ---------- questions the flyer asks ----------

# How high is the ground at this x? (Bigger y = lower down.)
func floor_at(x: float) -> float:
	var chunk = chunk_at(x)
	if chunk == null:
		return 1.0e9    # no ground built here: "very far down"
	return sample(chunk.heights, chunk.start_x, x)


# How high is the roof at this x? NO_CEILING if there is none.
func ceil_at(x: float) -> float:
	var chunk = chunk_at(x)
	if chunk == null:
		return NO_CEILING
	var ceilings: PackedFloat32Array = chunk.ceilings
	if ceilings.is_empty():
		return NO_CEILING
	return sample(ceilings, chunk.start_x, x)


# Is this x deep inside a cave? (Not the open mouth at each end.)
func is_in_cave(x: float) -> bool:
	var chunk = chunk_at(x)
	if chunk == null or not chunk.kind in TUNNELS:
		return false
	var length: float = chunk.end_x - chunk.start_x
	return x > chunk.start_x + length * 0.1 and x < chunk.end_x - length * 0.1


# Which piece is at this x? (null if none.)
func chunk_at(x: float) -> Variant:
	for chunk in chunks:
		if x >= chunk.start_x and x <= chunk.end_x:
			return chunk
	return null


# Read a height between two stored points by blending them.
func sample(values: PackedFloat32Array, start_x: float, x: float) -> float:
	var f := (x - start_x) / STEP
	var i := int(f)
	if i >= values.size() - 1:
		return values[values.size() - 1]
	return lerpf(values[i], values[i + 1], f - i)


# Place a row of floating mountains over this piece.
func add_islands(chunk: Dictionary) -> void:
	var x: float = chunk.start_x + 350.0      # leave room at the start
	var high := randf() < 0.5                 # first island high or low?

	while x < chunk.end_x - 450.0:            # leave room at the end
		var width := randf_range(170.0, 280.0)
		var center := x + width / 2.0

		# How far above the ground the island floats, and how deep its spike hangs.
		var lift: float
		var depth: float
		if high:
			lift = randf_range(320.0, 380.0)
			depth = randf_range(90.0, 130.0)
		else:
			lift = randf_range(240.0, 280.0)
			depth = randf_range(60.0, 90.0)

		var base := Vector2(center, floor_at(center) - lift)
		var shape := make_island(base, width, depth)

		# Draw it: the rock, a mossy line along the top, and a few vines.
		var rock := add_shape(chunk.node, shape, ISLAND_COLOR)
		add_edge(rock, shape.slice(0, 11), ISLAND_TOP_COLOR)    # the first 11 points are the top
		for k in 3:
			var p := shape[12 + k * 2]                          # a point on the jagged bottom
			var vine := Line2D.new()
			vine.points = PackedVector2Array([p, p + Vector2(randf_range(-4, 4), randf_range(25, 55))])
			vine.width = 2.0
			vine.default_color = VINE_COLOR
			rock.add_child(vine)

		chunk.islands.append(shape)    # remember it, so the flyer can hit it
		# Cowries: over the top of low islands, under the spike of high ones.
		for k in range(-2, 3):                 # 5 shells: -2, -1, 0, 1, 2
			var cx := center + k * 36.0
			if high:
				var tip_y := base.y + depth    # lowest point of the spike
				add_cowrie(chunk, Vector2(cx, (tip_y + floor_at(cx)) / 2.0))    # halfway between spike and ground
			else:
				add_cowrie(chunk, Vector2(cx, shape[5].y - 45.0 + k * k * 5.0)) # a little arch over the top
		high = not high                          # next one at the other height
		x += width + randf_range(220.0, 340.0)   # gap before the next island


# The outline of one floating mountain, around its "base" point.
func make_island(base: Vector2, width: float, depth: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var half := width / 2.0
	var dome := randf_range(35.0, 60.0)    # how tall the rounded top is

	# The top: a gentle hump from the left edge to the right edge (11 points).
	for k in 11:
		var t := k / 10.0                  # 0 at the left, 1 at the right
		var x := lerpf(-half, half, t)
		var y := -dome * sin(t * PI)       # highest in the middle
		points.append(base + Vector2(x, y))

	# The bottom: jagged rock, from right back to left, coming to a point in the middle.
	for k in range(1, 10):
		var t := k / 10.0                  # 0 at the right, 1 at the left
		var x := lerpf(half, -half, t)
		var taper := 1.0 - absf(t * 2.0 - 1.0)    # 0 at the edges, 1 in the middle
		var jag := randf_range(-12.0, 12.0)       # rough rock
		points.append(base + Vector2(x, (depth + jag) * taper))

	return points


# Is this point inside a floating mountain (or a spire)?
func hits_island(point: Vector2) -> bool:
	var chunk = chunk_at(point.x)
	if chunk == null:
		return false
	for shape in chunk.islands:
		var outline: PackedVector2Array = shape
		if Geometry2D.is_point_in_polygon(point, outline):
			return true
	return false


# How far is this point from the nearest floating mountain's (or spire's) edge? (Huge if none.)
func island_gap(point: Vector2) -> float:
	var best := 1.0e9
	var chunk = chunk_at(point.x)
	if chunk == null:
		return best
	for shape in chunk.islands:
		var outline: PackedVector2Array = shape
		# Check every edge of the outline, keep the closest one.
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]    # % wraps the last edge back to the first point
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			best = minf(best, point.distance_to(closest))
	return best


# Is there a floating or standing rock between here and "reach" pixels ahead?
func rock_ahead(x: float, reach: float) -> bool:
	for chunk in chunks:
		if chunk.end_x < x or chunk.start_x > x + reach:
			continue    # this piece is not in front of us
		for shape in chunk.islands:
			for point in shape:
				if point.x > x and point.x < x + reach:
					return true
	return false


# Put one cowrie into a piece of mountain.
func add_cowrie(chunk: Dictionary, pos: Vector2) -> void:
	var cowrie := Cowrie.new()
	cowrie.position = pos
	cowrie.player = player
	chunk.node.add_child(cowrie)    # lives in the piece, so it's deleted with it


# A line of cowries following the ground, "above" pixels over it.
func cowries_along_floor(chunk: Dictionary, above: float) -> void:
	var count := randi_range(6, 9)
	var spacing := 48.0
	var length: float = chunk.end_x - chunk.start_x
	var room := maxf(200.0, length - 200.0 - count * spacing)    # don't run off the end
	var start: float = chunk.start_x + randf_range(200.0, room)
	for k in count:
		var x := start + k * spacing
		add_cowrie(chunk, Vector2(x, floor_at(x) - above))


# Cowries down the middle of a tunnel, from "from" to "to" (0 = start, 1 = end).
func cowries_in_gap(chunk: Dictionary, from: float, to: float, spacing: float) -> void:
	var length: float = chunk.end_x - chunk.start_x
	var x: float = chunk.start_x + length * from
	while x < chunk.start_x + length * to:
		var roof := ceil_at(x)
		if roof > NO_CEILING:    # only where there is a roof
			add_cowrie(chunk, Vector2(x, (floor_at(x) + roof) / 2.0))    # halfway between floor and roof
		x += spacing