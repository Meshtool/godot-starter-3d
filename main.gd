extends Node3D
## BLACKOUT CITY — the estate has gone dark; you are the last live current.
## Every tower is a live GitHub repo from the Meshtool estate. Boot them all
## on one charge to seal the district. Sealing prints a local run receipt and
## shows the company behind the city. Every run, proven.

const BlackoutModel := preload("res://blackout_model.gd")

const DATA_PATH := "res://data/repos.json"
const DESK_PATH := "res://data/desk.json"
const RECEIPT_PATH := "user://blackout-receipts.json"

const COL_BG := Color(0.027, 0.027, 0.035)
const COL_GOLD := Color(0.961, 0.757, 0.294)
const COL_CYAN := Color(0.22, 0.882, 0.831)
const COL_INK := Color(0.949, 0.937, 0.902)
const COL_DIM := Color(0.54, 0.56, 0.63)
const COL_ALARM := Color(1.0, 0.278, 0.341)

const TOWER_GAP := 7.0
const BOOT_RADIUS := 3.2
const MOVE_ACCEL := 46.0
const MOVE_MAX := 11.0
const DASH_BURST := 16.0
const FRICTION := 6.0

var model: RefCounted
var repos: Array = []
var desk: Dictionary = {}
var towers: Dictionary = {}      # id -> {node, body_mat, cap_mat, pos, repo}
var tower_order: Array = []

var player: Node3D
var player_light: OmniLight3D
var velocity := Vector3.ZERO
var cam: Camera3D

var active := false              # run started
var ended := false
var calm := true                 # reduced motion default on
var bound_x := 130.0             # derived from city extent in _build_city()

var font: FontFile

# HUD
var hud: CanvasLayer
var charge_fill: ColorRect
var charge_back: ColorRect
var voltage_label: Label
var lit_label: Label
var timer_label: Label
var chain_label: Label
var card_panel: PanelContainer
var card_label: Label
var overlay: Control
var near_id := ""


func _ready() -> void:
	font = load("res://assets/fonts/InterVariable.ttf")
	_build_environment()
	repos = _load_repos()
	desk = _load_desk()
	_build_city()
	_build_player()
	_build_hud()
	_setup_model()
	_show_start()


# ───────────────────────── data ─────────────────────────

func _load_repos() -> Array:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("repos.json missing")
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("repos"):
		return []
	return parsed["repos"]


func _load_desk() -> Dictionary:
	if not FileAccess.file_exists(DESK_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DESK_PATH))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _repo_id(r: Dictionary) -> String:
	return str(r.get("org", "")) + "/" + str(r.get("name", ""))


func _days_since_push(r: Dictionary) -> float:
	var pushed := str(r.get("pushed", ""))
	if pushed.length() < 10:
		return 365.0
	var t := Time.get_unix_time_from_datetime_string(pushed)
	var now := Time.get_unix_time_from_system()
	return maxf(0.0, (now - t) / 86400.0)


func _setup_model() -> void:
	model = BlackoutModel.new()
	var ids: Array = []
	var holds := {}
	for r in repos:
		var id := _repo_id(r)
		ids.append(id)
		# Recently pushed repos hold their light longer: live code is warm code.
		var d := _days_since_push(r)
		var bonus: float = BlackoutModel.HOLD_RECENCY_MAX_S * clampf(1.0 - d / 30.0, 0.0, 1.0)
		if bool(r.get("archived", false)):
			bonus = 0.0
		holds[id] = BlackoutModel.HOLD_BASE_S + bonus
	model.setup(ids, holds)


# ───────────────────────── world ─────────────────────────

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = COL_BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	cam = Camera3D.new()
	cam.position = Vector3(0, 11, 15)
	cam.rotation_degrees = Vector3(-34, 0, 0)
	cam.fov = 58
	add_child(cam)

	# ground
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 120)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.016, 0.016, 0.022)
	gm.roughness = 0.9
	ground.material_override = gm
	add_child(ground)

	# grid lines: faint gold power lines along the strip
	var grid := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(COL_GOLD, 0.16)
	im.surface_begin(Mesh.PRIMITIVE_LINES, lm)
	for i in range(-28, 29):
		im.surface_add_vertex(Vector3(i * 7.0, 0.012, -40))
		im.surface_add_vertex(Vector3(i * 7.0, 0.012, 40))
	for j in range(-5, 6):
		im.surface_add_vertex(Vector3(-200, 0.012, j * 7.0))
		im.surface_add_vertex(Vector3(200, 0.012, j * 7.0))
	im.surface_end()
	grid.mesh = im
	add_child(grid)


func _tower_height(r: Dictionary) -> float:
	var size := float(r.get("size", 10))
	return clampf(2.5 + log(maxf(size, 2.0)) * 1.35, 2.5, 14.0)


func _build_city() -> void:
	var n := repos.size()
	var start_x := -((n - 1) * TOWER_GAP) / 2.0
	# Movement bounds follow the generated strip, so every tower in any
	# daily snapshot stays reachable (Codex P2, PR #10).
	bound_x = absf(start_x) + TOWER_GAP
	for i in n:
		var r: Dictionary = repos[i]
		var id := _repo_id(r)
		var h := _tower_height(r)
		var pos := Vector3(start_x + i * TOWER_GAP, 0, -4.0 if i % 2 == 0 else 2.0)

		var root := Node3D.new()
		root.position = pos
		add_child(root)

		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.6, h, 2.6)
		body.mesh = bm
		body.position = Vector3(0, h / 2.0, 0)
		var body_mat := StandardMaterial3D.new()
		body_mat.albedo_color = Color(0.045, 0.048, 0.062)
		body_mat.roughness = 0.65
		body_mat.emission_enabled = true
		body_mat.emission = COL_GOLD
		body_mat.emission_energy_multiplier = 0.0
		body.material_override = body_mat
		root.add_child(body)

		var cap := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(2.75, 0.22, 2.75)
		cap.mesh = cm
		cap.position = Vector3(0, h + 0.11, 0)
		var cap_mat := StandardMaterial3D.new()
		cap_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cap_mat.albedo_color = Color(COL_CYAN, 0.18)
		cap.material_override = cap_mat
		root.add_child(cap)

		towers[id] = {"node": root, "body_mat": body_mat, "cap_mat": cap_mat,
				"pos": pos, "repo": r, "height": h}
		tower_order.append(id)


func _build_player() -> void:
	player = Node3D.new()
	player.position = Vector3(0, 0.7, 7)
	add_child(player)

	var orb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.84
	orb.mesh = sm
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.albedo_color = COL_GOLD
	om.emission_enabled = true
	om.emission = COL_GOLD
	om.emission_energy_multiplier = 2.2
	orb.material_override = om
	player.add_child(orb)

	player_light = OmniLight3D.new()
	player_light.light_color = COL_GOLD
	player_light.light_energy = 2.4
	player_light.omni_range = 9.0
	player.add_child(player_light)


# ───────────────────────── hud ─────────────────────────

func _mk_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)

	var top := VBoxContainer.new()
	top.position = Vector2(18, 14)
	hud.add_child(top)

	var charge_row := HBoxContainer.new()
	top.add_child(charge_row)
	var ct := _mk_label(15, COL_GOLD)
	ct.text = "CHARGE"
	charge_row.add_child(ct)

	charge_back = ColorRect.new()
	charge_back.color = Color(1, 1, 1, 0.08)
	charge_back.custom_minimum_size = Vector2(220, 10)
	charge_back.position = Vector2(18, 44)
	hud.add_child(charge_back)
	charge_fill = ColorRect.new()
	charge_fill.color = COL_GOLD
	charge_fill.custom_minimum_size = Vector2(220, 10)
	charge_fill.position = Vector2(18, 44)
	hud.add_child(charge_fill)

	voltage_label = _mk_label(16, COL_CYAN)
	voltage_label.position = Vector2(18, 62)
	hud.add_child(voltage_label)

	lit_label = _mk_label(16, COL_INK)
	lit_label.position = Vector2(18, 86)
	hud.add_child(lit_label)

	timer_label = _mk_label(16, COL_DIM)
	timer_label.position = Vector2(18, 110)
	hud.add_child(timer_label)

	chain_label = _mk_label(14, COL_DIM)
	chain_label.position = Vector2(18, 134)
	hud.add_child(chain_label)

	var controls := _mk_label(13, COL_DIM)
	controls.text = "WASD/arrows move  ·  SPACE surge  ·  E open repo  ·  M motion  ·  R restart"
	controls.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	controls.position = Vector2(18, -30)
	hud.add_child(controls)

	card_panel = PanelContainer.new()
	card_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	card_panel.position = Vector2(-340, -130)
	card_panel.custom_minimum_size = Vector2(320, 0)
	card_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.059, 0.075, 0.94)
	sb.border_color = Color(COL_GOLD, 0.5)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(12)
	card_panel.add_theme_stylebox_override("panel", sb)
	card_label = _mk_label(13, COL_INK)
	card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_panel.add_child(card_label)
	hud.add_child(card_panel)

	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(overlay)


func _overlay_panel(lines: Array) -> void:
	for c in overlay.get_children():
		c.queue_free()
	var shade := ColorRect.new()
	shade.color = Color(0.016, 0.016, 0.022, 0.86)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(shade)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-330, -170)
	box.custom_minimum_size = Vector2(660, 0)
	box.add_theme_constant_override("separation", 7)
	overlay.add_child(box)
	for line in lines:
		var l := _mk_label(line[1], line[2])
		l.text = line[0]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	overlay.visible = true


func _show_start() -> void:
	active = false
	ended = false
	_overlay_panel([
		["BLACKOUT CITY", 40, COL_GOLD],
		["The estate has gone dark. You are the last live current.", 17, COL_INK],
		["Every tower is a live GitHub repo from the Meshtool estate. Touch a tower to boot it. Chain boots to raise voltage and win back charge. Lit towers decay — recently pushed repos hold their light longer.", 15, COL_DIM],
		["Light the whole skyline on one charge to SEAL THE DISTRICT.", 15, COL_CYAN],
		["", 10, COL_DIM],
		["Click the game, then press any key to start.", 15, COL_INK],
	])


func _show_sealed() -> void:
	var rc: Dictionary = model.receipt()
	_save_receipt(rc)
	var latest := _latest_push_label()
	var open_items := int(desk.get("open", 0)) if not desk.is_empty() else 0
	_overlay_panel([
		["DISTRICT SEALED", 40, COL_GOLD],
		["%d towers · %.1fs · max voltage ×%d · %d decays fought off" %
				[rc["towers"], rc["elapsed_s"], rc["max_voltage"], rc["decays"]], 17, COL_INK],
		["RUN RECEIPT  " + str(rc["id"]).substr(0, 26) + "…   (local replay only — Runtime signature NOT ISSUED)", 13, COL_CYAN],
		["", 10, COL_DIM],
		["THE COMPANY BEHIND THIS CITY", 15, COL_GOLD],
		["This skyline is real: %d public repos, latest push %s, %d work items open on the desk right now. Built by one human and a crew of AI agents — and every run of this game leaves a receipt. That is the product: provable work, playable." %
				[repos.size(), latest, open_items], 15, COL_INK],
		["Meshtool · Every run, proven.   meshtool.ai  ·  github.com/Meshtool  ·  founder@meshtool.ai", 15, COL_CYAN],
		["[1] open meshtool.ai   [2] open GitHub   [R] run it again", 14, COL_DIM],
	])


func _show_dark() -> void:
	_overlay_panel([
		["THE GRID WENT DARK", 38, COL_ALARM],
		["Your charge ran out with %d of %d towers lit." %
				[model.lit_count(), tower_order.size()], 17, COL_INK],
		["Chain boots faster — voltage multiplies the charge you win back.", 15, COL_DIM],
		["[R] try again", 15, COL_INK],
	])


func _latest_push_label() -> String:
	var best := 36500.0
	for r in repos:
		best = minf(best, _days_since_push(r))
	if best < 1.0:
		return "today"
	if best < 2.0:
		return "yesterday"
	return "%d days ago" % int(best)


func _save_receipt(rc: Dictionary) -> void:
	var all: Array = []
	if FileAccess.file_exists(RECEIPT_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(RECEIPT_PATH))
		if typeof(parsed) == TYPE_ARRAY:
			all = parsed
	all.append(rc)
	var f := FileAccess.open(RECEIPT_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(all))


# ───────────────────────── run control ─────────────────────────

func start_run() -> void:
	_setup_model()
	for id in tower_order:
		towers[id]["body_mat"].emission_energy_multiplier = 0.0
		towers[id]["cap_mat"].albedo_color = Color(COL_CYAN, 0.18)
	player.position = Vector3(0, 0.7, 7)
	velocity = Vector3.ZERO
	active = true
	ended = false
	overlay.visible = false
	for c in overlay.get_children():
		c.queue_free()


func boot_tower(id: String) -> bool:
	var ok: bool = model.boot(id)
	if ok:
		towers[id]["cap_mat"].albedo_color = Color(COL_GOLD, 0.95)
	return ok


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.keycode
		if key == KEY_R:
			start_run()
			return
		if key == KEY_M:
			calm = not calm
			return
		if not active and not ended:
			start_run()
			return
		if ended:
			if key == KEY_1:
				OS.shell_open("https://meshtool.ai")
			elif key == KEY_2:
				OS.shell_open("https://github.com/Meshtool")
			return
		if key == KEY_E and near_id != "":
			var url := str(towers[near_id]["repo"].get("url", ""))
			if url.begins_with("https://"):
				OS.shell_open(url)


func _physics_process(dt: float) -> void:
	if not active or ended:
		return

	# movement
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.z -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.z += 1
	if dir.length() > 0:
		velocity += dir.normalized() * MOVE_ACCEL * dt
	velocity -= velocity * FRICTION * dt
	if velocity.length() > MOVE_MAX * (1.6 if Input.is_key_pressed(KEY_SPACE) else 1.0):
		velocity = velocity.normalized() * MOVE_MAX
	player.position += velocity * dt
	player.position.x = clampf(player.position.x, -bound_x, bound_x)
	player.position.z = clampf(player.position.z, -14.0, 14.0)

	# camera chase
	var target := player.position + Vector3(0, 11, 15)
	cam.position = cam.position.lerp(target, 1.0 - exp(-4.0 * dt))

	# rules
	model.tick(dt)

	# proximity: boot + card
	near_id = ""
	for id in tower_order:
		var pos: Vector3 = towers[id]["pos"]
		var d2 := Vector2(player.position.x - pos.x, player.position.z - pos.z).length()
		if d2 < BOOT_RADIUS:
			near_id = id
			if not model.lit.has(id):
				boot_tower(id)
			break

	_update_visuals(dt)

	if model.won:
		ended = true
		active = false
		_show_sealed()
	elif model.dark:
		ended = true
		active = false
		_show_dark()


func _dash_input(event: InputEventKey) -> void:
	if event.keycode == KEY_SPACE and event.pressed and not event.echo and active:
		if model.dash():
			if velocity.length() > 0.5:
				velocity = velocity.normalized() * DASH_BURST
			player_light.light_energy = 4.5


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		_dash_input(event)


func _update_visuals(dt: float) -> void:
	# towers glow by remaining light
	for id in tower_order:
		var mat: StandardMaterial3D = towers[id]["body_mat"]
		var target := 0.0
		if model.lit.has(id):
			var frac: float = clampf(model.lit[id] / model.hold_s[id], 0.0, 1.0)
			target = 0.25 + 1.4 * frac
			if frac < 0.2 and not calm:
				target *= 0.6 + 0.4 * absf(sin(model.elapsed * 9.0))  # dying flicker
		else:
			towers[id]["cap_mat"].albedo_color = Color(COL_CYAN, 0.18)
		mat.emission_energy_multiplier = lerpf(mat.emission_energy_multiplier, target, 1.0 - exp(-6.0 * dt))

	player_light.light_energy = lerpf(player_light.light_energy, 2.4, 1.0 - exp(-3.0 * dt))

	# hud
	var cfrac: float = model.charge / BlackoutModel.CHARGE_MAX
	charge_fill.custom_minimum_size.x = 220.0 * cfrac
	charge_fill.size.x = 220.0 * cfrac
	charge_fill.color = COL_GOLD if cfrac > 0.25 else COL_ALARM
	voltage_label.text = "VOLTAGE ×%d" % model.voltage
	lit_label.text = "LIT %d / %d" % [model.lit_count(), tower_order.size()]
	timer_label.text = "%.1fs" % model.elapsed
	var window: float = BlackoutModel.CHAIN_WINDOW_S - (model.elapsed - model.last_boot_t)
	chain_label.text = ("chain window %.1fs" % window) if (window > 0.0 and model.boots > 0) else ""

	# tower card
	if near_id != "":
		var r: Dictionary = towers[near_id]["repo"]
		card_label.text = "%s\n%s\n%s · pushed %s\n[E] open on GitHub" % [
			_repo_id(r), str(r.get("desc", "")),
			str(r.get("lang", "?")), str(r.get("pushed", "?")).substr(0, 10)]
		card_panel.visible = true
	else:
		card_panel.visible = false
