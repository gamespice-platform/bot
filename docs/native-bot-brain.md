This is the plan for moving a game's whole bot think into gs-sim, so that the main thread hands over tables and gets tables back. It covers what is measured, the tables, the order of the port and its gates. The first slice is the contact table (API 37). The web build stays on script throughout, because no extension loads there.

## Where the time goes

Fatal Contact sim host on PH: `perf_bench.sh --box ph --headless -- --sim-host 1 --bots 31 --mode ffa --seconds 60 --sim_sections 2`, bot_threads 4, native brain and loop. Times are ms per tick.

| Section | ms | Thread |
| --- | --- | --- |
| `srv_bots` | 4.9 to 5.2 | the whole bot step |
| `bot_brain` | 1.6 to 1.8 | wall time of the brains on 4 workers |
| `bot_refresh` | 0.96 | main: contacts, tiers, near cells |
| `br_contacts` | 0.78 | main: the contact loop (`brc_loadout` 0.20, `brc_weapon` 0.13) |
| `bot_after` / `ba_tail` | 0.48 / 0.4 | main: commands from intents |
| `bt_coast`, `bt_setup`, `bt_gate` | 0.36 to 0.44, 0.14 to 0.26, 0.18 | main: think_begin / think_finish glue |

About two thirds of `srv_bots` is serial main-thread GDScript around the brain, not the brain itself. A brain piece ported on the workers saves about its cost divided by 4 in wall time. Measured at 63 bots on one thread with the script brain, the pieces cost:

| Piece | ms at 63 bots, threads 0 |
| --- | --- |
| `bb_perceive` | 1.6 (native since API 33) |
| `bb_act` | 1.4 to 1.9 (fight step native since API 30) |
| `bb_tricks` | 0.55 |
| `bb_hear` | 0.3 to 0.4 |
| `bb_setup` | 0.25 |
| `bb_unstick`, `bb_goal` | 0.08 each |

At 31 bots on 4 workers with `--brain-us` (API 40 times brains on workers too), in thread-ms per tick summed over the workers: `bb_act` 0.5 to 0.9, spread over the steering script around the native fight step with no single hot call; `bb_perceive` about 0.45; `bb_hear` about 0.3, of which the world's `bq_sounds` is 0.07 and the rest the loop over the sound dictionaries. `bb_hear` is native from API 41.

Noise on `srv_bots` between two runs on the same box is about 0.27 ms. A slice smaller than that is judged by its own section and by not being slower, never by `srv_bots` alone.

## The contact table (API 37)

The table is one row per body, in the order `GSBotWorld.contacts()` returns them. It has seven columns:

| # | Column | Type | Value |
| --- | --- | --- | --- |
| 0 | sensed | `Array` of `GSBotContact` | the bodies, so a scan index maps back to a contact |
| 1 | ids | `PackedInt64Array` | `id` |
| 2 | points | `PackedVector3Array` | `position + Vector3.UP * aim_height` (`aim_point()`) |
| 3 | teams | `PackedInt32Array` | `team` |
| 4 | alive | `PackedByteArray` | 1 or 0 |
| 5 | eyes | `PackedVector3Array` | `position + Vector3.UP * eye_height` (`eye()`) |
| 6 | positions | `PackedVector3Array` | `position` |

The calls:

- `GSBotWorld.set_rows(version, sensed, ids, points, teams, alive, eyes, positions)`. The game hands the table it filled in its own contact loop, for one `contacts_version`. `senses()` then loads the native scan from it and does not walk the bodies a second time on the main thread.
- `GSBotWorld.rows_of(all)` builds the same table from contacts. It is what `senses()` uses when no table was handed for this version, and what a check compares a game's table against.
- `GSBotWorld.rows_enabled` (static, on by default) can turn the handed table off. In a game the cvar `bot_native_think` (0 or 1) does this. Fatal Contact's cvar instead stops handing the table, so the game also works on a gs-bot older than 37.

A handed table must equal `rows_of` of the same bodies to the bit. Write the aim point and eye in the same expression form as `GSBotContact`. A table handed for an older version is ignored. Do not change the arrays after handing them: the scan keeps the last arrays it loaded.

The world's own members for this are named `_handed_rows`, `_handed_version` and `_load_rows`. A game's `GSBotWorld` subclass cannot declare a member its parent has (Fatal Contact's world had a `_rows`, and the first try did not parse), so new private members of `GSBotWorld` take names a game is unlikely to use.

## Packed contacts (API 44)

At 31 bots a game's contact build wrote about 13 fields into every `GSBotContact` every tick, from native code at about 0.25 µs a property write. `GSBotContactTable` keeps the bodies of one tick as packed columns instead, so a native fill writes arrays and no objects.

| Column | Type | Holds |
|---|---|---|
| `ids` | PackedInt64Array | contact id |
| `positions`, `velocities` | PackedVector3Array | feet position, velocity |
| `floats` | PackedFloat64Array, `FLOATS` (5) a row | eye height, aim height, view yaw, view pitch, health |
| `teams` | PackedInt32Array | team, 0 for none |
| `flags` | PackedInt32Array | `ALIVE`, `GROUNDED`, `SLIDING`, `WALL_RUNNING`, `AIR_JUMP` |
| `points`, `eyes`, `alive` | as `set_rows` | the sight scan's rows |

- `GSBotWorld.set_table(table)` hands it for `table.version`; `table()` returns it only for the current `contacts_version` and with `GSBotWorld.table_enabled` on (static, default on).
- `GSBotContact` stays the API the brain and a game read: `table.contact(i)` and `contact_by_id(id)` write a row into its view object on first read in that tick (under a mutex, so worker threads may read). `contacts()` writes every view.
- With a table, the brain's own walks (`_nearest_enemy`, the sense scan's load, held-target and sound lookups) read the columns or one view; the native scan loads from the columns.
- `GSBotContactTable.from_contacts(version, contacts)` packs objects (a game's script loop, or a check), and `digest()` hashes every column: a native fill must digest as `from_contacts` of the same bodies.
- gs-sim fills it with `GSSimBotContacts.fill_table(records, eye, aim, launch)` and the column getters. Fatal Contact's cvar `bot_contact_table` turns it off.

## The intent table (API 52)

The brain's answer is one row per bot, in the order of the bots handed in. It holds the `GSBotIntent` fields as packed columns:

| Column | Type |
| --- | --- |
| yaw, pitch | `PackedFloat32Array` (f64 in GDScript today; the native side must round exactly as the script does, so they stay `PackedFloat64Array` until parity says otherwise) |
| move | `PackedVector2Array` |
| buttons | `PackedInt32Array` bit set: fire 1, crouch 2, jump 4, walk 8, air_jump 16, throw 32, use 64, stranded 128 |
| ride, target_id | `PackedInt64Array` |
| state | `PackedInt32Array` index into a state name table handed once |

`GSSimBotMind.fight` already returns a flat row (r[0..14]), which is the precedent.

`GSBotIntentTable` holds these columns: `pack(intents)` or `set_row(i, intent)` fill it, and `state_names` is the state name table. `finish(move_map, fire_map)` makes the command columns `cmd_move` (`move.limit_length(1.0)`), `move_buttons` and `fire_buttons`. The maps hold, per intent bit, the bit the game's command sets for it, so gs-bot names no command class. It runs in one native call (`GSSimBotFinish.write`) when the library has it and `GSBotIntentTable.native_enabled` is on, otherwise in script; `digest()` hashes every column and must agree. `examples/native_parity_finish.gd` holds the two to the bit. Fatal Contact's `think_finish` copies a row's columns into its commands instead of reading the `GSBotIntent`; recoil compensation and coast still read the mind and stay in script there.

## The threaded perceive pass (API 53)

Perceiving is the candidate scan plus the choice of target. The pass runs it for every threaded brain at once, in Rust, before the workers start. The game calls three things on the main thread, after `par_ready` and before `par_begin`:

1. `brain.think_mt_row(me, world, now)` for each bot. It returns the 13 numbers (`GSSimBotThinkMt.ROW`) that `think` would hand `GSSimBotMind.perceive_held`. The row is empty when this tick's perceive is not a held one. `brain.think_mt_mind()` is the mind that goes with it.
2. `GSSimBotThinkMt.perceive_all(minds, rows, world.sight_callable(), threads)`. Each step runs on gs-sim's own rayon pool and is cache-only: a bot whose choice needs a ray it has no cached answer for stops at that row (`gs_sim_bots::choose`, `Pick::Need`). The main thread then casts those rays through each mind's own sight query and caches them. The steps rerun until every bot has chosen. Results go back by index, so the thread count changes nothing.
3. `brain.think_mt_put(answer)`.

When `think` reaches `perceive_held` with exactly the row it was handed, it takes the pass's answer (`mt_hits`). Any other call goes to the mind as before. A row that was answered and then asked differently counts in `mt_misses`. That is always 0: a miss would mean the pass grew the sight cache on its own. Fatal Contact's `headless_botthreads` holds the pass to the bit against the script path, with `mt_misses` 0.

Routing and roaming (about 4 to 5 ms of `srv_bots` at 32 bots) stay in script on the workers: they need a native nav mirror and the trace mirror.

## The schedule columns (API 57)

`GSBotScheduleColumns` keeps each bot's think schedule as packed columns, one row per bot in the order the game hands its bots in: `every` (the ticks a think covers when the bot may coast through them, 0 when it may not), `last_think` (the tick of that think) and `view` (the coast's from and to views, four floats a row). The game writes a row when a bot thinks (`set_row`) and blanks it when the bot takes any other path (`clear_row`). `gate(tick)` answers which rows coast this tick and the view each holds, as `row, yaw, pitch` triples in `coasting`, in one native call (`GSSimBotSchedule.gate`) when the library has it and `GSBotScheduleColumns.native_enabled` is on, else in script, the same to the bit. It replaces a game's per-bot gate (a call and about ten mind fields per bot per tick) with one call. Fatal Contact keeps its per-bot gate behind the `bot_schedule_columns` cvar and checks both paths give the same commands in `headless_botthreads`.

## One think call (API 78)

`GSBotThinkAll.run(brains, mes, world, now, threads)` (`runtime/gs_bot_think_all.gd`) thinks for every brain of a tick in gs-sim's seats (`GSSimBotSeats.think_due`, the only native tier since API 96; an older library leaves every brain to `think`): the scans run on gs-sim's thread pool, then each bot's senses, target and decision run on its own mind, in the order the bots were handed in. It answers one intent per brain, or null for each brain the caller must ask `think` for itself. Call it on the main thread, once the world's contact table is built and before any other brain thinks.

`GSBotBrain.batch_row` packs a brain's inputs into its row (`GSSimBotThinkAll.ROW` numbers) and refuses a brain that needs script first: dead or just respawned, a goal to plan, a policy, or a script that overrides one of the hooks in `GSBotBrainBatch.HOOKS` (`GSNativeHooks.overridden`, gs-core 68, which logs the override once). `row_take` (through `batch_take`) writes the answer back as `think` would have left the brain. When the native decision hands a bot back to script (an engaged or downed bot, a vantage), only its senses are taken and the script finishes the think. Without the library, a contact table or a native scan, every brain is left to `think`, and the reason is logged once on `gs.bot.think`.

### A stuck bot (API 97)

With gs_sim API 200 a row carries `O_FREES`: the mind asks `GSBotWorld.wall_ahead` for a wall run's wall and does the unstick by itself (keys, side-step, nudge toward `walkable_near`, giving up the road), so such a think stays plain. Script is told only of a stranded bot, whose `unstick_step` answer then has `GSBotUnstick.APPLIED`. `row_settle_into` writes everything the mind did (counts, memory, marks, the unstick, a given-up road) back to the brain's fields when script next joins; an older library runs the whole brain in script. A script that overrides `_free_if_stuck`, `_stuck_act`, `_side_floor`, a `GSBotUnstick` or a `GSBotTricks` method keeps the script half.

## Port order

Cheapest win first. Each step lands alone with its parity gate and a PH bench.

| # | Slice | Expected gain at 31 bots | Measured by |
| --- | --- | --- | --- |
| 1 | Contact table (API 37, done): the game fills the columns in its loop | 0.02 to 0.05 ms main (one walk of 32 contacts and 3 method calls each) | `br_contacts` plus `bot_brain`, `srv_bots` not slower |
| 2 | Finish glue: cache `GSWeaponRecoilRules.seed_for` per definition (it loops over the id's bytes every shot), reuse the coast command instead of two `duplicate_command` calls and a new array | 0.2 to 0.3 ms main (`bt_coast` 0.4, part of `ba_tail`) | `bt_coast`, `ba_tail` |
| 3 | One native finish over the intent table (API 52, the write done: `GSBotIntentTable.finish`; recoil and coast still script) | a further 0.2 to 0.4 ms main | `bot_after`, `srv_bots` |
| 4 | Contacts from state columns once fc-server-packed-1 gives `GSFpsMotorBatch` columns: refresh copies columns, with no per-player GDScript | 0.4 to 0.6 ms main (`br_contacts` without loadout/weapon) | `bot_refresh` |
| 5 | Brain pieces into GSSimBotMind: tricks (API 39, done: `GSSimBotMind.tricks`; API 43: the state stays in the mind, `tricks_step` returns the buttons packed), hear (API 41, done: `GSSimBotMind.hear` over `GSBotWorld.sound_rows`, switch `GSBotBrain.native_hear`), steer (API 42, done: `GSSimBotMind.steer` for walk, hold and drift, switch `GSBotBrain.native_act`; API 47: `steer_step`/`steer_drift` take the inputs as arguments and the glance state stays in the mind), pickup drop table (API 49, done: `GSSimBotDrops.pack` through `GSBotArms.pack_drops`, each weapon read once per pack, switch `GSBotWorld.native_drops`; API 58: while drops only move (GameSpice Weapon `contents_revision` holds) `GSBotArms.DropPacker` re-reads the positions alone through `positions_of`, no snapshot, and keeps each weapon's row across packs; API 59: `GSBotWorld.prepare_drops` builds the table on the main thread before threaded thinks, which then read it without the lock), unstick (API 50, done: `GSSimBotMind.unstick_step`, the state kept in the mind, the nudge's `walkable_near` query stays in script, switch `GSBotUnstick.native_enabled`), style (API 69, done: `GSSimBotMind.style_*`, the state kept in the mind until the script asks for it, switch `GSBotBrain.native_style`; `route_detail`, `walkable_near`, `waypoints` and a sight line that is not a `GSSimSightRay` stay script calls), action choice with nobody in sight (API 70, done: `GSSimBotMind.act_calm`, switch `GSBotBrain.native_calm`; a waypoint pick, a route request, a ride and a look over the drops go back to script), left: goal | 1.0 ms at threads 0, about 0.25 wall on 4 workers | `bb_*` with `bot_threads 0`, then `bot_brain` |
| 6 | Whole native think: one call per tick (begin, think and finish for every bot) over contact and intent tables, on gs-sim's own threads | the rest of `srv_bots` glue, target under 2 ms | `srv_bots` |

Measurement: PH, `--headless`, the command above. Run before and after on the same box, at least two runs each, and read `srv_bots` and the slice's own sections. Pieces in step 5 are timed with `--bot_threads 0`, where the workers do not hide their cost.

## Parity

`examples/native_parity.tscn` is the whole-intent harness. Each round gives the same seed and world to a native brain on the main thread, a script brain, and a native brain on a worker. It runs 12 rounds of 14 s at 30 Hz with 6 bystanders. Every tick it compares the intent and the aim's private state to the bit, per bot. From API 37, odd rounds hand one native side a contact table filled field by field, as a game does, and check it against `rows_of`. From API 55, rounds 2 and 3 of every four sight by pairs (`pair_sight`, round 3 with the bot holding the higher id) and even rounds use the native sight grid; the ok line counts the pair rounds, 0 on a library without them. With no gs_sim linked the suite skips, so link `addons/gs_sim` from a gs-sim checkout with an installed library (gitignored). Every slice above adds its side to this harness before it lands. A slice that cannot match to the bit does not ship.

In a game, the suite with bots (Fatal Contact's `headless_bots`) runs with the cvar both ways.

## The cvar

`bot_native_think` is 1 by default. It turns on what has been ported of the native think, which today is the contact table. At 0, or on a gs-bot or gs-sim without the slice, the script path runs as before. The web build never loads gs-sim, so it always takes the script path. Steps 3 and 6 put their native calls behind the same cvar.

## Coordination

| Work | What it means here |
| --- | --- |
| gs-player-controller packed `GSFpsState` `_f` (API 36, landed) | the source of the positions, velocities and views that step 4 copies |
| fc-server-packed-1 (`GSFpsMotorBatch` columns, `GSSimControllerBatch.tick`, cvar `sv_native_controller`) | step 4 waits for it. The contact table then becomes a view of its columns plus aim and eye heights |
| `GSSimMotorBatch.run_cols` | the same column layout: positions as `PackedVector3Array`, ids as `PackedInt64Array`, so tables pass through without copies |
| gs-sim figure work | no overlap; it shares the rule that the pure crates hold the logic and gdext only binds |
| fc-bots-hard-turnrate-1 | changes the aim's turn rate inside GSSimBotMind and its script twin. Steps 5 and 6 rebase on it, and parity covers both |
