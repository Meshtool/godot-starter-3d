extends SceneTree
## Headless rules test for BLACKOUT CITY. No rendering, pure determinism.
const Model = preload("res://blackout_model.gd")

var count := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	count += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + message)
	else:
		print("PASS: " + message)


func fresh(n: int = 3) -> RefCounted:
	var m = Model.new()
	var ids: Array = []
	for i in n:
		ids.append("Meshtool/repo-%d" % i)
	m.setup(ids)
	return m


func _initialize() -> void:
	var m = fresh()
	check(m.charge == Model.CHARGE_START, "starts at full charge")
	check(m.voltage == 1 and not m.over(), "starts at voltage 1, game live")

	check(not m.boot("Meshtool/nope"), "unknown tower refused")
	check(m.boot("Meshtool/repo-0"), "known tower boots")
	check(not m.boot("Meshtool/repo-0"), "double boot refused — no free voltage")
	check(m.charge == Model.CHARGE_MAX, "refund never exceeds the cap")
	check(m.route.size() == 1, "route records the boot")

	# chain raises voltage inside the window; outside it resets
	m.tick(2.0)
	m.boot("Meshtool/repo-1")
	check(m.voltage == 2, "boot inside chain window raises voltage")
	m.tick(Model.CHAIN_WINDOW_S + 1.0)
	m.boot("Meshtool/repo-2")
	check(m.voltage == 1, "boot after the window resets voltage")
	check(m.won, "all towers lit seals the district")
	check(not m.boot("Meshtool/repo-1"), "boots refused after the run ends")

	# voltage cap
	var big = fresh(Model.VOLTAGE_MAX + 4)
	for i in Model.VOLTAGE_MAX + 4:
		big.boot("Meshtool/repo-%d" % i)
		big.tick(0.5)
	check(big.max_voltage == Model.VOLTAGE_MAX, "voltage is capped at ×%d" % Model.VOLTAGE_MAX)

	# decay: a lit tower goes dark again after its hold time
	var d = fresh(2)
	d.boot("Meshtool/repo-0")
	d.tick(Model.HOLD_BASE_S + 1.0)
	check(d.lit_count() == 0 and d.decays == 1, "lit tower decays after its hold time")
	check(not d.won, "decayed tower does not count toward the seal")

	# recency bonus is clamped
	var h = Model.new()
	h.setup(["a", "b"], {"a": 9999.0, "b": -5.0})
	check(h.hold_s["a"] <= Model.HOLD_BASE_S + Model.HOLD_RECENCY_MAX_S, "hold bonus clamped high")
	check(h.hold_s["b"] >= 10.0, "hold clamped low")

	# dash costs charge and refuses at the floor
	var s = fresh(2)
	check(s.dash(), "dash spends charge")
	check(s.charge == Model.CHARGE_START - Model.DASH_COST, "dash cost is exact")
	while s.charge > Model.DASH_COST:
		s.tick(1.0)
		if s.dark:
			break
	check(not s.dash(), "dash refused at the charge floor or after dark")

	# blackout: idle drain ends the run
	var b = fresh(2)
	b.tick(Model.CHARGE_START / Model.DRAIN_PER_S + 1.0)
	check(b.dark and b.over(), "charge at zero means blackout")

	# receipt is honest and stable
	var w = fresh(1)
	w.boot("Meshtool/repo-0")
	var r1: Dictionary = w.receipt()
	var r2: Dictionary = w.receipt()
	check(r1["result"] == "sealed", "receipt reports the seal")
	check(str(r1["signature"]).begins_with("NOT ISSUED"), "receipt never claims a Runtime signature")
	check(r1["id"] == r2["id"], "receipt id is deterministic for the same run")
	check(str(r1["id"]).begins_with("sha256:"), "receipt id is a sha256")

	print("blackout_model_test: %d checks, %d failures" % [count, failures])
	quit(1 if failures > 0 else 0)
