extends RefCounted
## BLACKOUT CITY — pure game rules, no rendering.
## The estate has gone dark. You are the last live current.
## Boot every tower before your charge runs out; chained boots raise voltage.
## Deterministic and headless-testable: the scene feeds it input, it answers state.

const CHARGE_MAX := 100.0
const CHARGE_START := 100.0
const DRAIN_PER_S := 1.2          # idle drain: the clock you are always losing against
const DASH_COST := 10.0
const BOOT_REFUND_BASE := 12.0    # charge returned per boot, times voltage
const CHAIN_WINDOW_S := 8.0       # boots inside this window raise voltage
const VOLTAGE_MAX := 9
const HOLD_BASE_S := 50.0         # how long a booted tower stays lit
const HOLD_RECENCY_MAX_S := 40.0  # bonus for recently pushed repos

var tower_ids: Array = []         # ordered "org/name" ids
var hold_s: Dictionary = {}       # id -> seconds a boot lasts for that tower

var charge := CHARGE_START
var voltage := 1
var max_voltage := 1
var lit: Dictionary = {}          # id -> seconds of light remaining
var route: Array = []             # ordered boot events {id, t, voltage}
var elapsed := 0.0
var last_boot_t := -1000.0
var boots := 0
var decays := 0
var won := false
var dark := false                 # charge ran out


func setup(ids: Array, holds: Dictionary = {}) -> void:
	tower_ids = ids.duplicate()
	hold_s = {}
	for id in tower_ids:
		var h: float = HOLD_BASE_S
		if holds.has(id):
			h = clampf(float(holds[id]), 10.0, HOLD_BASE_S + HOLD_RECENCY_MAX_S)
		hold_s[id] = h
	charge = CHARGE_START
	voltage = 1
	max_voltage = 1
	lit = {}
	route = []
	elapsed = 0.0
	last_boot_t = -1000.0
	boots = 0
	decays = 0
	won = false
	dark = false


func over() -> bool:
	return won or dark


## Advance time. Call at a fixed rate for deterministic runs.
func tick(dt: float) -> void:
	if over():
		return
	elapsed += dt
	charge = maxf(0.0, charge - DRAIN_PER_S * dt)
	var expired: Array = []
	for id in lit.keys():
		lit[id] -= dt
		if lit[id] <= 0.0:
			expired.append(id)
	for id in expired:
		lit.erase(id)
		decays += 1
	if charge <= 0.0:
		dark = true


## Attempt to boot a tower. Returns true when the boot counts.
func boot(id: String) -> bool:
	if over():
		return false
	if not tower_ids.has(id):
		return false
	if lit.has(id):
		return false  # already live: no double boot, no free voltage
	if elapsed - last_boot_t <= CHAIN_WINDOW_S and boots > 0:
		voltage = mini(voltage + 1, VOLTAGE_MAX)
	else:
		voltage = 1
	max_voltage = maxi(max_voltage, voltage)
	last_boot_t = elapsed
	boots += 1
	lit[id] = hold_s[id]
	charge = minf(CHARGE_MAX, charge + BOOT_REFUND_BASE * voltage)
	route.append({"id": id, "t": snappedf(elapsed, 0.01), "voltage": voltage})
	if lit.size() == tower_ids.size():
		won = true
	return true


func dash() -> bool:
	if over() or charge <= DASH_COST:
		return false
	charge -= DASH_COST
	return true


func lit_count() -> int:
	return lit.size()


## The run's receipt: honest local evidence of the run.
## LOCAL RECEIPT ONLY — no Runtime signature is issued by this build.
func receipt() -> Dictionary:
	var ids: Array = []
	for e in route:
		ids.append(e["id"])
	var body := {
		"schema": "blackout-city.run.v1",
		"result": "sealed" if won else ("dark" if dark else "incomplete"),
		"towers": tower_ids.size(),
		"boots": boots,
		"decays": decays,
		"max_voltage": max_voltage,
		"elapsed_s": snappedf(elapsed, 0.01),
		"route": ids,
		"signature": "NOT ISSUED (local replay only)",
	}
	body["id"] = "sha256:" + hash_hex(JSON.stringify(body))
	return body


static func hash_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()
