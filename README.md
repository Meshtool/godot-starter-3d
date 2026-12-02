# BLACKOUT CITY

The estate has gone dark. You are the last live current.

Every tower in the skyline is a live GitHub repo from the Meshtool estate — the
snapshot in `data/repos.json`, refreshed daily by CI. Touch a dark tower and it
boots, floor by floor. Boots chained inside the voltage window multiply the
charge you win back; lit towers decay, and repos pushed recently hold their
light longer. Light the whole skyline on one charge to **seal the district**.

Sealing prints a local run receipt and shows the company behind the city:
real repo counts, real desk activity, and where to reach us. The game is the
pitch. **Every run, proven.**

Controls: WASD/arrows move · SPACE surge · E open the nearby repo · M motion ·
R restart. Calm motion is on by default. Desktop keyboard recommended.
Collecting light does not update real repositories or complete estate work.

## Architecture

- `blackout_model.gd` — pure game rules (charge, boots, voltage chains, decay,
  win/lose, receipts). No rendering, deterministic, headless-testable.
- `main.gd` / `main.tscn` — the world: city built from `data/repos.json`,
  player orb, HUD, overlays. Feeds the model, draws its answers.
- `tools/fetch_repos.py`, `tools/fetch_desk.py` — CI refreshes the public repo
  snapshot and the aggregate DevDesk snapshot daily, so the city changes as the
  code does.

## Build and verify

Godot 4.3 stable with matching Web export templates.

- Import: `godot --headless --editor --path . --import`
- Rules tests: `godot --headless --script tests/blackout_model_test.gd`
- Flow tests: `godot --headless --script tests/blackout_flow_test.gd`
- Mesh Tag tests: `python -m unittest discover -s tests`
- Web export: `godot --headless --export-release "Web" build/web/index.html`

CI (`.github/workflows/build.yml`) runs all of the above on every push and
daily, then delivers the web build to itch.io with butler.

## Receipts, honestly

A sealed district writes a local receipt (`user://blackout-receipts.json`):
route, time, max voltage, a deterministic sha256 id. It is marked
`NOT ISSUED (local replay only)` because no Runtime signature is minted by this
build. Signed Runtime gameplay receipts remain DevDesk #160/#177 work. Nothing
is minted and no blockchain transaction is made.

`tools/delivery.mjs` is the local delivery ledger for releases (reserve →
publish → receipt). `release/deliveries.json` keeps the history, including the
retired SOLO-era entries.

## Source data and artwork

Only the committed public repo snapshot is included. Fonts: Inter (see
`assets/fonts/Inter-LICENSE.txt`). The SOLO character, proof course and their
assets were retired in the Blackout City rebuild (Dec 2026).
