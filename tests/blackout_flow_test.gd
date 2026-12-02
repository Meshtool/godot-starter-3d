extends SceneTree
## Headless flow test: the real scene, booted and sealed through its public API.

var count := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	count += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + message)
	else:
		print("PASS: " + message)


func _initialize() -> void:
	call_deferred("exercise")


func exercise() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame

	check(not game.active, "game waits for a deliberate start")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/repos.json"))
	var expected: int = parsed["repos"].size()
	check(game.tower_order.size() == expected, "one tower per live repo (%d)" % expected)
	check(game.calm, "calm motion is the default")

	var widest := 0.0
	for id in game.tower_order:
		widest = maxf(widest, absf(game.towers[id]["pos"].x))
	check(game.bound_x >= widest, "movement bounds cover every tower in the snapshot")

	game.start_run()
	check(game.active and not game.ended, "start_run arms the grid")

	var first: String = game.tower_order[0]
	check(game.boot_tower(first), "a dark tower boots")
	check(not game.boot_tower(first), "a lit tower refuses a second boot")
	await physics_frame
	await physics_frame
	check(game.lit_label.text.begins_with("LIT"), "hud reports lit towers")

	for id in game.tower_order:
		game.boot_tower(id)
	check(game.model.won, "booting every tower seals the district")
	await physics_frame
	await physics_frame
	check(game.ended and not game.active, "sealed run ends cleanly")
	check(game.overlay.visible, "seal screen is shown")

	var receipts = JSON.parse_string(FileAccess.get_file_as_string("user://blackout-receipts.json"))
	check(typeof(receipts) == TYPE_ARRAY and receipts.size() >= 1, "run receipt is written locally")
	if typeof(receipts) == TYPE_ARRAY and receipts.size() >= 1:
		var last: Dictionary = receipts[receipts.size() - 1]
		check(last["result"] == "sealed", "receipt records the seal")
		check(str(last["signature"]).begins_with("NOT ISSUED"), "receipt stays honest about signatures")

	game.start_run()
	check(game.active and game.model.lit_count() == 0, "restart resets the grid")

	print("blackout_flow_test: %d checks, %d failures" % [count, failures])
	quit(1 if failures > 0 else 0)
