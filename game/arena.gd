class_name Arena
extends Node2D
## The run's map: a graveyard. Its obstacles are placed by hand in map.json
## (tools/map_editor.py; in ground.png's pixels, scaled by SCALE): polygons
## (buildings, walls, fences, out of bounds) and circles (tombs, trunks,
## statues, lanterns). Movers slide around them. The monsters come out of its
## open graves (spawns). It is seen in 3D (Map3D, its child), on that layout.

const ART := "res://assets/maps/graveyard/"
const SCALE := 1.5  # the pictures' pixels on the octopus' scale: a path about twice its width
const RECT := Rect2(0, 0, 1536 * SCALE, 1024 * SCALE)  # ground.png's size, scaled

static var clock := 0.0  # s of game time, scaled by Engine.time_scale: animations run on it
static var _map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ART + "map.json"))
## Solid polygons, circles [x, y, r], spawns [x, y] and the mages' start,
## scaled. Static: movers slide without a reference.
static var polygons: Array = _map.polygons.map(func(poly): return PackedVector2Array(poly.map(func(v): return Vector2(v[0], v[1]) * SCALE))):
	set(v):
		polygons = v
		boxes = _boxes(v)
		buckets = _buckets(boxes)
		_every = _all()
## Each polygon's bounding box: slide skips the polygons far from the mover
## (it runs for every mover, every frame).
static var boxes: Array = _boxes(polygons)
## Bucket cell -> [polygon, its edges] for the polygons whose box, grown by
## BUCKET, touches it, with their edges as near: slide only looks at the few
## edges around the mover, not the whole map's.
static var buckets: Dictionary = _buckets(boxes)
static var _every: Array = _all()  # every polygon, buckets' way: for a mover too big for them
const BUCKET := 128.0  # px: more than a mover's radius plus its push out of a wall
static var solids: Array = _map.circles.map(func(s): return [s[0] * SCALE, s[1] * SCALE, s[2] * SCALE])
static var spawns: Array = _map.spawns.map(func(s): return [s[0] * SCALE, s[1] * SCALE])
static var START := Vector2(_map.start[0], _map.start[1]) * SCALE
static var lamps: Array = _map.get("lamps", []).map(func(l): return Vector2(l[0], l[1]) * SCALE)  # lit in the night


func _ready() -> void:
	add_child(Map3D.new())
	add_child(Ambience.new())
	walk_all()  # walked now rather than at the first wave's spawn


func _process(delta: float) -> void:
	clock += delta


## A burst of light at `at` (an explosion, a level-up): growing to radius,
## fading out over time s; color is its light.
static func flash(at: Vector2, radius: float, time: float, color := Color(1.0, 0.7, 0.3)) -> void:
	View.flash(at, radius, time, color)


## What a mage at each of mages sees (the camera follows it, stopped at the
## arena's edges), view: the screen's size in the world.
static func views(mages: Array, view: Vector2) -> Array:
	return mages.map(func(m): return Rect2((m - view / 2.0).clamp(RECT.position, RECT.end - view), view))


## Where a monster of radius r comes out: never in a mage's view (views,
## grown by a monster's size), and only where it fits a way to the mages (its
## size's walkable grid). A random open grave off every view, else a random
## spot of that ground off every view, else the spot of it farthest from them.
static func spawn_point(seen: Array, r := 16.0) -> Vector2:
	var hidden := func(v: Vector2): return not seen.any(func(rect): return rect.grow(48.0).has_point(v))
	var grid: Dictionary = _grid(r)
	var snap := func(v: Vector2):  # a grave on its grid, or the grid's nearest cell to it (a boss beside a narrow grave)
		var c: Variant = _on_grid(v, r)
		return null if c == null else v if grid.links.has(Vector2i((v / CELL).floor())) else (Vector2(c) + Vector2(0.5, 0.5)) * CELL
	if not grid.has("graves"):  # snapped once per grid
		grid.graves = spawns.map(func(s): return snap.call(Vector2(s[0], s[1]))).filter(func(v): return v != null)
	var graves: Array = grid.graves
	var shown: Array = graves.filter(hidden)
	if shown:
		return shown.pick_random() + Vector2(randf_range(-8, 8), randf_range(-8, 8))
	for i in 32:  # a random spot of the ground off every view: drawn at random rather than all of them sifted (thousands)
		var v: Vector2 = grid.ground.pick_random() if grid.ground else START
		if hidden.call(v):
			return v
	var free: Array = grid.ground.filter(hidden)
	if free:
		return free.pick_random()
	var away := func(v: Vector2): return seen.map(func(rect): return rect.get_center().distance_to(v)).min() if seen else 0.0
	var all: Array = graves + grid.ground
	all.sort_custom(func(a, b): return away.call(a) > away.call(b))
	return all[0] if all else START


const CELL := 24.0  # the walkable grid's step
## Steps: a mage this close (on the grid) to a cell a flow field was walked to
## is reached down that field (Arena.way): a mage walking does not walk a field
## (a BFS of the whole grid, a frame's worth on the web) at every cell.
const REUSE := 2
## The movers' sizes a grid is walked for: a mover uses the first at least its
## radius (pickups and mages 16, monsters 24, bosses 60).
const SIZES := [16.0, 24.0, 60.0]
static var _grids := {}  # size -> {ground: [Vector2], links: {cell: [Vector2i]}, fields: {target cell: {cell: steps}}, near: {cell: its nearest grid cell}}
static var _grids_of: Array = []  # the polygons they were walked on


## The ground a mover of radius r reaches from the start, one point every
## CELL: a monster put anywhere else (out of bounds, a closed pen, a gap
## narrower than it) would be stuck there.
static func walkable(r := 16.0) -> Array:
	return _grid(r).ground


## Every size's grid, walked now (about a second each).
static func walk_all() -> void:
	for r in SIZES:
		_grid(r)


## The size class of radius r.
static func _size(r: float) -> float:
	for s in SIZES:
		if r <= s:
			return s
	return SIZES[-1]


## The walkable grid for a mover of radius r: walked once per map and size (a
## flood fill from the start, a step free only when its middle and the way
## to it fit the mover).
static func _grid(r: float) -> Dictionary:
	var R := _size(r)
	if _grids_of != polygons:
		_grids_of = polygons
		_grids = {}
	if _grids.has(R):
		return _grids[R]
	var size := Vector2i((RECT.size / CELL).ceil())
	var center := func(c: Vector2i): return (Vector2(c) + Vector2(0.5, 0.5)) * CELL
	var memo := {}
	var free := func(v: Vector2): return RECT.grow(-R).has_point(v) and slide(v, Vector2.ZERO, R) == v
	var free_cell := func(c: Vector2i):
		if not memo.has(c):
			memo[c] = c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y and free.call(center.call(c))
		return memo[c]
	var first := Vector2i((START / CELL).floor())
	var ring := 0
	while not free_cell.call(first) and ring < 8:  # a big mover may not fit right at the start: the nearest cell it does
		ring += 1
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if not free_cell.call(first) and free_cell.call(first + Vector2i(dx, dy)):
					first += Vector2i(dx, dy)
	var links := {first: []}
	var ground := []
	var todo := [first]
	while todo:
		var c: Vector2i = todo.pop_back()
		if free_cell.call(c):
			ground.append(center.call(c))
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = c + d
			if n in links.get(c, []) or not free_cell.call(n) or not free.call((center.call(c) + center.call(n)) / 2.0):
				continue
			if not links.has(n):
				links[n] = []
				todo.append(n)
			links[c].append(n)
			links[n].append(c)
	var bits := PackedByteArray()  # Arena.flow's grid: a cell's links as bits, flat (FLOW_DIRS' first four)
	bits.resize(size.x * size.y)
	for c: Vector2i in links:
		for n: Vector2i in links[c]:
			bits[c.y * size.x + c.x] |= 1 << FLOW_DIRS.find(n - c)
	_grids[R] = {"ground": ground, "links": links, "fields": {}, "near": {}, "bits": bits, "cols": size.x}
	return _grids[R]


## The ways a flow field steps: 4 straight (a link bit each), then 4 diagonal
## (both straight steps around it linked: no corner cut).
const FLOW_DIRS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]
const STRAIGHT := 5  # a flow field's step costs: 7/5 for a diagonal's sqrt(2)
const DIAGONAL := 7
const FAR := 1 << 30  # a flow field's cell no target is reached from


## A flow field for the whole crowd (Emerson, "Crowd Pathfinding and Steering
## Using Flow Field Tiles", Game AI Pro): the cost (STRAIGHT a step) from every
## cell of radius r's grid to the nearest of the points `to`, over 8 ways.
## One Dijkstra on Dial's buckets (the costs are small integers): its price is
## the map's, not the crowd's. Read by Arena.down.
static func flow(to: Array, r := 16.0) -> PackedInt32Array:
	var grid: Dictionary = _grid(r)
	var bits: PackedByteArray = grid.bits
	var cols: int = grid.cols
	var cost := PackedInt32Array()
	cost.resize(bits.size())
	cost.fill(FAR)
	var steps := PackedInt32Array()
	for d in FLOW_DIRS:
		steps.append(d.y * cols + d.x)
	var q := [[], [], [], [], [], [], [], []]  # cells by cost, modulo 8 (more than DIAGONAL)
	var left := 0
	for v: Vector2 in to:
		var g: Variant = _nearest(v, r)
		if g != null and cost[g.y * cols + g.x] != 0:
			cost[g.y * cols + g.x] = 0
			q[0].append(g.y * cols + g.x)
			left += 1
	var d := 0
	while left > 0:
		var b: Array = q[d & 7]
		q[d & 7] = []
		left -= b.size()
		for c: int in b:
			if cost[c] != d:  # reached cheaper since
				continue
			var m := _ways(bits, c, cols)
			for k in 8:
				if not m & (1 << k):
					continue
				var n := c + steps[k]
				var nd := d + (STRAIGHT if k < 4 else DIAGONAL)
				if nd < cost[n]:
					cost[n] = nd
					q[nd & 7].append(n)
					left += 1
		d += 1
	return cost


## The FLOW_DIRS a flow field steps from cell c (index), as bits: its links,
## and the diagonals with both straight steps around them linked.
static func _ways(bits: PackedByteArray, c: int, cols: int) -> int:
	var m := bits[c]
	if m & 5 == 5 and bits[c - 1] & 4 and bits[c - cols] & 1:
		m |= 16
	if m & 6 == 6 and bits[c + 1] & 4 and bits[c - cols] & 2:
		m |= 32
	if m & 9 == 9 and bits[c - 1] & 8 and bits[c + cols] & 1:
		m |= 64
	if m & 10 == 10 and bits[c + 1] & 8 and bits[c + cols] & 2:
		m |= 128
	return m


## Which way a mover of radius r at `from` walks down a flow field (Arena.flow)
## to its target `to` (one of the field's): straight at it when the field's
## way from its cell is about as long as the straight line (nothing in
## between) and that line steps into a cell nearer by the field (no wall
## right there), else to the centre of its cheapest neighbouring cell. A few
## reads, whatever the crowd.
static func down(field: PackedInt32Array, from: Vector2, to: Vector2, r := 16.0) -> Vector2:
	var grid: Dictionary = _grid(r)
	var bits: PackedByteArray = grid.bits
	var cols: int = grid.cols
	var rows := bits.size() / cols
	var at := Vector2i((from / CELL).floor()).clamp(Vector2i.ZERO, Vector2i(cols - 1, rows - 1))
	var c := at.y * cols + at.x
	var best := field[c]
	var m := _ways(bits, c, cols) if bits[c] else 255  # off the grid (against a wall): any neighbour back onto it
	var straight := (to - from).normalized()
	if best == 0:
		return straight
	if best < FAR and best * CELL / STRAIGHT <= from.distance_to(to) * 1.08 + CELL:  # octile <= 1.08 x straight in the open
		var k := FLOW_DIRS.find(Vector2i(Vector2.from_angle(snappedf(straight.angle(), PI / 4.0)).round()))
		var n := at + FLOW_DIRS[k]
		if m & (1 << k) and n.x >= 0 and n.y >= 0 and n.x < cols and n.y < rows and field[n.y * cols + n.x] < best:
			return straight
	var aim := at
	for k in 8:
		var n := at + FLOW_DIRS[k]
		if not m & (1 << k) or n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows:
			continue
		if field[n.y * cols + n.x] < best:
			best = field[n.y * cols + n.x]
			aim = n
	if aim == at:
		return straight
	return ((Vector2(aim) + Vector2(0.5, 0.5)) * CELL - from).normalized()


## Which way a mover of radius r at `from` walks to reach `to` around the
## walls: straight at it when its size's grid between them is open, else down
## a flow field (steps to to's cell over that grid, walked once per cell the
## target stands in). A target where its size never goes (a mage in streets
## too narrow for a boss): to the grid's cell nearest it, not straight into a wall.
static func way(from: Vector2, to: Vector2, r := 16.0) -> Vector2:
	var grid: Dictionary = _grid(r)
	var links: Dictionary = grid.links
	var fields: Dictionary = grid.fields
	var goal: Variant = _nearest(to, r)
	var at: Variant = _nearest(from, r)
	if goal == null or at == null or _open(from, to, links):
		return (to - from).normalized()
	if not fields.has(goal):
		for f: Dictionary in fields.values():  # one walked from a cell a step or two from it leads there too: a BFS is costly
			if f.get(goal, REUSE + 1) <= REUSE:
				fields[goal] = f
				break
	if not fields.has(goal):
		if fields.size() > 16:  # ponytail: drops every field at once, an LRU if mages hop cells faster than that
			fields.clear()
		var dist := {goal: 0}
		var todo := [goal]
		var i := 0
		while i < todo.size():  # a BFS: every link is one step
			var c: Vector2i = todo[i]
			i += 1
			for n in links[c]:
				if not dist.has(n):
					dist[n] = dist[c] + 1
					todo.append(n)
		fields[goal] = dist
	var field: Dictionary = fields[goal]
	if not field.has(at):
		return (to - from).normalized()
	# Down the field: toward the farthest cell of its path still in the open, so it cuts diagonals.
	var aim: Vector2i = at
	var c: Vector2i = at
	for k in 6:
		var next := c
		for n in links[c]:
			if field.get(n, 1 << 30) < field.get(next, 1 << 30):
				next = n
		if next == c:
			break
		c = next
		if not _open(from, (Vector2(c) + Vector2(0.5, 0.5)) * CELL, links):
			break
		aim = c
	if aim == at:  # its next cell is round a corner: to it
		aim = c
	var dir := (Vector2(aim) + Vector2(0.5, 0.5)) * CELL - from
	return dir.normalized() if dir.length() > 1.0 else (to - from).normalized()


## The cell of radius r's grid at pos, or the nearest one around it (a mover
## against a wall, a mage in a gap too narrow for a boss, stands where the
## grid is not), or null.
static func _on_grid(pos: Vector2, r := 16.0) -> Variant:
	var links: Dictionary = _grid(r).links
	var c := Vector2i((pos / CELL).floor())
	if links.has(c):
		return c
	var reach := ceili(_size(r) / CELL)  # a bigger mover's grid stops farther from the walls
	var best: Variant = null
	for dx in range(-reach, reach + 1):
		for dy in range(-reach, reach + 1):
			var n := c + Vector2i(dx, dy)
			if links.has(n) and (best == null or pos.distance_to((Vector2(n) + Vector2(0.5, 0.5)) * CELL) < pos.distance_to((Vector2(best) + Vector2(0.5, 0.5)) * CELL)):
				best = n
	return best


## Whether pos is on the ground a mover of radius r walks (not out of bounds).
static func on_ground(pos: Vector2, r := 16.0) -> bool:
	return _on_grid(pos, r) != null


## _on_grid, else the grid's cell nearest pos anywhere (cached per cell), or null (no grid).
static func _nearest(pos: Vector2, r := 16.0) -> Variant:
	var c: Variant = _on_grid(pos, r)
	if c != null:
		return c
	var grid: Dictionary = _grid(r)
	var cell := Vector2i((pos / CELL).floor())
	if not grid.near.has(cell):
		var best: Variant = null
		for n in grid.links:
			if best == null or (n - cell).length_squared() < (best - cell).length_squared():
				best = n
		grid.near[cell] = best
	return grid.near[cell]


## Whether the straight line from a to b crosses only cells of the grid (links).
static func _open(a: Vector2, b: Vector2, links: Dictionary) -> bool:
	var n := ceili(a.distance_to(b) / (CELL / 3.0))
	for k in range(1, n):
		if not links.has(Vector2i((a.lerp(b, float(k) / n) / CELL).floor())):
			return false
	return true


static func _boxes(polys: Array) -> Array:
	return polys.map(func(poly):
		var b := Rect2(poly[0], Vector2.ZERO)
		for v in poly:
			b = b.expand(v)
		return b)


## Every polygon with all its edges, buckets' way (a mover too big for them).
static func _all() -> Array:
	return range(polygons.size()).map(func(j): return [j, range(polygons[j].size())])


static func _buckets(bs: Array) -> Dictionary:
	var out := {}
	for j in bs.size():
		var poly: PackedVector2Array = polygons[j]
		var b: Rect2 = bs[j].grow(BUCKET)
		for x in range(floori(b.position.x / BUCKET), floori(b.end.x / BUCKET) + 1):
			for y in range(floori(b.position.y / BUCKET), floori(b.end.y / BUCKET) + 1):
				var cell := Rect2(Vector2(x, y) * BUCKET, Vector2.ONE * BUCKET).grow(BUCKET)
				var edges := PackedInt32Array()
				for i in poly.size():
					if cell.intersects(Rect2(poly[i], Vector2.ZERO).expand(poly[(i + 1) % poly.size()]), true):
						edges.append(i)
				if not out.has(Vector2i(x, y)):
					out[Vector2i(x, y)] = []
				out[Vector2i(x, y)].append([j, edges])
	return out


## How far `me` moves to get out of the living `others` (nodes with position,
## radius and hp) it overlaps: half of each overlap, the other one moving the
## other half on its own turn. Feed it to slide, to stay off the walls.
## (The enemies push apart in the Horde, bucketed: not the whole crowd, O(n²) a frame.)
static func apart(me: Node2D, others: Array) -> Vector2:
	var out := Vector2.ZERO
	for o in others:
		if o == me or o.hp <= 0.0:
			continue
		var d: Vector2 = me.position - o.position
		var min_d: float = me.radius + o.radius
		if d.length_squared() < min_d * min_d:
			out += (d.normalized() if d else Vector2.from_angle(me.get_instance_id())) * (min_d - d.length()) * 0.5
	return out


## pos moved by motion, sliding around the solids (a mover of radius r).
static func slide(pos: Vector2, motion: Vector2, r: float) -> Vector2:
	var p := pos + motion
	for s in solids:
		var c := Vector2(s[0], s[1])
		var min_d: float = s[2] + r
		var d := p - c
		if d.length() < min_d:
			var n := d.normalized() if d else Vector2.UP
			var tangent := n.orthogonal()
			if tangent.dot(motion) < 0.0:
				tangent = -tangent
			p = c + (n * min_d + tangent * motion.length()).normalized() * min_d
	var near: Array = buckets.get(Vector2i((p / BUCKET).floor()), []) if r < BUCKET / 2.0 else _every
	# The zones within its reach, and a push's (out of one, into a neighbour): the few it may touch. One
	# without an edge near its cell (the out of bounds round the whole map) only if it is deep inside it.
	var close := []
	for e: Array in near:
		if boxes[e[0]].grow(r * 3.0 + 1.0).has_point(p) and (not e[1].is_empty() or Geometry2D.is_point_in_polygon(p, polygons[e[0]])):
			close.append(e)
	near = close
	for _sweep in 3:  # pushed out to r from its nearest edge, sliding along it; thrice: out of one may push into a neighbour
		var moved := false
		for e: Array in near:
			var j: int = e[0]
			if not boxes[j].grow(r + 1.0).has_point(p):
				continue  # outside it and farther than r from its edges
			var poly: PackedVector2Array = polygons[j]
			var inside := Geometry2D.is_point_in_polygon(p, poly)
			var best := Vector2.INF
			for i in (range(poly.size()) if inside else e[1]):  # outside: only its edges near enough to touch
				var q := Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])
				if q.distance_squared_to(p) < best.distance_squared_to(p):
					best = q
			if inside or p.distance_to(best) < r:
				var out := (best - p if inside else p - best).normalized()
				p = best + (out if out else Vector2.UP) * r
				moved = true
		if not moved:
			break  # nothing touched: another pass would not either
	for e in near:
		if boxes[e[0]].has_point(p) and Geometry2D.is_point_in_polygon(p, polygons[e[0]]):
			return pos  # squeezed between zones closer than the mover's width: it stays put
	return p
