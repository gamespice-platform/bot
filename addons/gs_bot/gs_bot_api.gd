extends RefCounted

## gs-bot's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises by one for anything a game could call that did not exist before. OLDEST is
## raised to LEVEL when something a game could have called is removed or changes meaning,
## because every pack built before that no longer compiles against this addon.

# 1: GSBotProfile (presets as bundles of settings), GSBotSettings (bot_difficulty and the
#    bot_* cvars, server and solo), GSBotBrain, GSBotAim, GSBotWorld, GSBotContact, GSBotIntent,
#    GSBotNames, GSBotRoster.
# 2: GSBotNav (a navigation mesh baked from colliders), GSBotHiding (spots scored by sight
#    lines, picked apart), GSBotSearch (a seeker's memory of the places).
# 3: GSBotNav.bake_in_background, is_baking (a mesh baked on a worker thread).
# 4: surfing. GSBotSurfCourse, GSBotSurfPlanner, GSBotSurfPilot, GSBotSurfRide; ride edges:
#    GSBotNav.add_ride, rides, clear_rides, route (points and rides), islands, island_at,
#    polygon_at, on_island; GSBotWorld.route_detail_fn and route_detail; GSBotIntent.ride;
#    GSBotBrain.ride_ended; GSBotSurfCourse.unsupported_fn, toward_goal; GSBotSurfPlanner.trace.
# 5: the demonstration recorder. GSBotDemoSchema, GSBotDemoEpisode, GSBotDemoRecorder,
#    GSBotDemoConfig (bind_cvars), GSBotDemoStore, GSBotDemoStoreMemory.
# 6: the recorder (the level-5 GSBotDemo* classes) moved to the addon gs-bot-record with the same
#    names. Level 5 was never delivered to a game, so OLDEST stays 1: nothing built at 1 to 4 names
#    a recorder class. A game that records links gs-bot-record (its own requires entry).
# 7: GSBotNav.joined (whether a walk between two points can exist, from the islands and rides,
#    without a path query that errors between islands).
# 8: GSBotBrain.blind_for, is_blind (a flashed bot sees nothing for its seconds); GSBotWorld.add_sight_blocker,
#    remove_sight_blocker, prune_sight_blockers (smoke: line of sight through a sphere is refused).
# 9: ladders: GSBotLinks.ladders / ladder_of, GSBotWorld.ladder_fn (a game assigns links.ladder_of).
# 10: GSBotLinks.link_ladders (boxes and a nav in, links out; assign its ladder_of to ladder_fn).
# 11: GSBotClimb (one ladder ride as a step function; the brain uses it, a game steering its own stand-ins can too).
# 12: GSBotUnstick (no-progress detection and escalation, in the brain for every state); GSBotWorld.walkable_fn and walkable_near.
# 13: GSBotNav.spread_points and GSBotWorld.extra_waypoints (waypoints from the mesh); roaming bots hunt toward the nearest enemy.
# 14: GSBotThinkTier (think-rate tiers: which bots think every tick and which every few, for a crowd).
# 15: GSBotWorld.contacts_version, native_enabled, native_available, senses (the sight scan in gs-sim when loaded).
# 16: GSBotThinkTier.engaged_far_every, engaged_range, load_scale (fighting bots out of sight thin out; the tiers stretch under load).
# 17: GSBotBrain.target_first (a bot that sees its target tests it before scanning every body; same choice, a switch for comparing).
# 18: GSBotWorld.contact_of (the contact for an id out of this tick's list; a world that indexes its contacts overrides it, the brain asks it instead of walking the list).
# 19: GSBotObjective, GSBotGoal, GSBotWorld.objective, GSBotBrain.goal, GSBotPersona.role_bias; profile rows role_defend, role_attack, role_support, objective_focus, defend_radius (team jobs in a flag mode); GSBotObjective.set_point (the same jobs around a hill).
# 20: GSBotPersona.scale, spread, derive_into, shapes_skill; GSBotSettings.derived, sync; GSBotPersonaPool.deal, given; GSBotProfile.set_number, copy_from (each bot its own persona).
# 21: GSBotThinkTier.idle_view_every and period(..., idle) (an idle bot a person only sees thins out; idle defaults false, so callers that do not pass it are unchanged).
# 22: GSBotThinkTier.body_near_every, body_far_every, body_period, body_counts (body tiers: the game may tick an unseen near or far bot's motor every few ticks; off by default).
# 23: GSBotNav.bake / bake_in_background agent keys `cell` and `cell_height` (per-bake cell size, in the cache digest and the map's cell size; defaults CELL, CELL_HEIGHT unchanged).
# 24: GSBotThinkTier.body_above; body tiers on by default (body_near_every 2, body_far_every 4) above 24 players.
# 25: GSBotWorld.sight_far, sight_far_reuse (sight LOD: a far body not seen keeps that answer longer; off by default).
# 26: GSBotLinks.join_step, GSBotNav.held, begin_edges, step_edges (a map's drop, hop and stitch search over several frames, the nav held unready until done; join unchanged).
# 27: GSBotThinkTier.schedule, native, is_native (one think's period, beat and body period from one classification; gs-sim's GSSimThinkTier answers when loaded).
# 28: GSBotProfile.is_hard_max; set_field refuses under the minimum and over a fact-maximum, allows over a guide maximum with a warning (was a silent clamp).
# 29: GSBotWorld.sounds_into; GSBotBrain.phase_timers, PHASES, phase_us (a think's time per phase); GSBotPickup.NONE; profile row replan_every (0, every think, unchanged).
# 30: GSBotThinkTier.max_period reaches gs-sim's native tier (any value, 0 unlimited; a negative one is an error); a native library older than this runs the script tier for a non-default value.
# 31: GSBotNav bakes a map over the engine's 30 million cell limit in tiles joined into one mesh (agent key `tile`, metres, 0 auto; a bad size fails loudly); GSBotNavTiles; describe() reports tiles and tile.
# 32: Weapon play styles: GSBotStyle, a weighted table of styles per weapon class (sniper, marksman, rifle, smg, shotgun, pistol, heavy, launcher, melee, throw); GSBotContact weapon_class and magazine; cvars bot_styles, bot_style_file, bot_style_weights (0 styles is the generic bot to the bit); describe() reports style and style_phase.
# 33: GSBotNav sets its map's edge-merge cell (agent key `merge_scale`, a share of the mesh cell from 0.01 to 0.1, 0 the engine's default 0.1 that the project setting does not reach; outside the range fails loudly); merge_scale_used; describe() reports merge_scale.
# 34: GSBotBrain.par_ready (a brain about to think on a worker keeps its native mind, which perceives over a scan handle taken on the main thread; replaces leave_native for threaded callers).
# 35: GSBotWorld.sight_callable (what a native mind asks sight through, line_of_sight unless a game hands one answering the same; GSBotBrain asks it every native perceive).
# 36: GSBotClimb rides a ladder down as well as up (a `to` more than a metre under the feet: push in to grab, back out down, done at the foot).
# 37: GSBotWorld.set_rows hands the native sight scan the contact table a game filled in its own contact loop (rows_of builds it, rows_enabled switches it off); see docs/native-bot-brain.md.
# 38: GSBotLinks.slice_usec (a join_step with no deadline searches that long, 0 unlimited); GSBotNav.native_join (the join's edge passes through gs-sim's GSSimNavJoin when loaded, false keeps the script); the join's islands and polygon grid are built a slice at a time.
# 39: GSBotTricks.native_enabled (apply runs in gs-sim's GSSimBotMind.tricks when the brain has a mind and the library has it; the same choices to the bit) and apply's optional mind argument.
# 40: GSBotBrain.phase_us times brains on worker threads too: each brain has a GSBotClock, the caller of threaded thinks calls GSBotBrain.merge_phases(brains) on the main thread after the join; PHASES adds the world queries (bq_*) and GSBotBrain.phase_calls counts laps and queries. (39 is taken by nightly/fc-bots-native-2.)
# 41: GSBotBrain.native_hear (_hear's loop runs in gs-sim's GSSimBotMind.hear when the brain has a mind and the library has it; the same sounds and draws to the bit) and GSBotWorld.sound_rows (the sounds packed, SOUND_STRIDE each).
# 42: GSBotBrain.native_act (the roaming steer of _walk, _hold and _drift, look, glance, turn and legs, runs in gs-sim's GSSimBotMind.steer when the aim has a mind and the library has it; the same to the bit) and the act phase's parts in GSBotBrain.PHASES (ba_*, inside bb_act, timed with --brain-us).
# 43: GSBotTricks' native state stays in the brain's GSSimBotMind between thinks (tricks_step: the inputs as arguments, the buttons packed in one int; tricks_state/tricks_load move it to and from the script) and GSBotTricks.sync_out (copies it into the script's vars for a test).
# 44: GSBotContactTable (one tick's bodies as packed columns, GSBotContact kept as a view written on first read); GSBotWorld.set_table, table, table_enabled, contact_table, sensed_at; the brain reads rows where it walks every body; see docs/native-bot-brain.md.
# 45: GSBotNav.parse_slice_usec (bake_in_background parses the colliders that long per frame, the engine's triangles to the bit; 0 parses them in one call as before); spread_points moved to gs_bot_nav.gd, unchanged.
# 46: GSBotWorld.drop_table / DropTable (drops packed per contacts_version); GSBotPickup.step(..., mind) chooses natively (GSSimBotMind.pickup_choose); GSBotBrain.native_pickup.
# 47: GSBotBrain._steer_native passes its inputs to GSSimBotMind.steer_step/steer_drift as arguments; the glance state stays in the mind (glance_state/glance_load handoff).
# 49: GSBotWorld.drop_table packs natively (GSSimBotDrops.pack through GSBotArms.pack_drops, the weapon read once per id; the same columns to the bit): GSBotWorld.drop_table_fn, GSBotWorld.native_drops, GSBotArms.pack_drops, set by GSBotArms.wire.
# 50: GSBotUnstick steps natively (GSSimBotMind.unstick_step, its state kept in the mind; the same answer to the bit, the nudge query stays in script): GSBotUnstick.native_enabled, the mind argument of GSBotUnstick.step, GSBotBrainState._unstick_mind.
# 52: GSBotIntentTable (one tick's intents as packed columns, docs/native-bot-brain.md step 3) and its finish (the stick limited to 1 and the command buttons through a game's bit maps; natively through GSSimBotFinish.write when the library has it, GSBotIntentTable.native_enabled; the same columns to the bit).
# 53: GSBotBrain.think_mt_row / think_mt_mind / think_mt_put / think_mt_available, mt_hits / mt_misses: the threaded native perceive pass (gs-sim GSSimBotThinkMt.perceive_all).
# 54: GSBotWorld.scan_every (the perception stride: a brain with no visible target scans for one every that many thinks; 1, the default, every think).
# 55: GSBotWorld.pair_sight (one eye-to-eye ray per pair of bodies per tick, shared by both bots, native and script) and GSBotWorld.sight_grid (the native scan's cell size).
# 56: GSBotArms.DropPacker (GSBotArms.wire's drop_table_fn hands back the same packed columns while the drops' revision(), the catalogue and the definitions read hold) and DropTable.native/packed (drop_table() keeps the last table for the same columns).
# 57: GSBotScheduleColumns (the bots' think schedules as packed columns, one row per bot: the ticks a think covers, its tick and the coast's views) and its gate (the bots that coast a tick and the view each holds; natively through GSSimBotSchedule.gate when the library has it, GSBotScheduleColumns.native_enabled; the same answer to the bit).
# 58: GSBotArms.DropPacker refreshes the positions alone (no snapshot, ids and rows kept) when the drops' revision() moved but their contents_revision() held (GameSpice Weapon API 68, positions_of), keeps each weapon's row across packs while its definition and revision stand, and counts full_packs and moves.
# 59: GSBotWorld.prepare_drops (the drop table built on the main thread before threaded thinks; drop_table() then reads it without the lock).
# 60: GSBotScheduleColumns.gate_split (the coasting rows and every other row, as the bots that think this tick, in one pass; rows in skip never coast; natively through GSSimBotSchedule.gate_split when the library has it, split_available) with split and coast_count.
# 61: GSBotNav.take_in_async (bake_in_background's mesh taken in on the navigation server's threads; is_ready turns true some frames after it lands; same map and paths).
# 62: GSBotNavTiles.SPAN_SAFE_CELLS (an auto bake tiles past 4 M columns, Recast's 24-bit span numbering, whatever the crash checks say) and GSBotNavTiles.ONE_GRID (agent key `tile` that keeps one grid); GSBotNav's ladder settle no longer waits forever on an iteration that never comes.
# 63: GSBotMuster and GSBotObjective.muster (feed it with muster.update(objective, contacts, now) once a tick; attackers of a long route wait at a staging point and go together), GSBotObjective.cap_scale and flag_teams. A game that does not feed it plays as before.
# 64: GSBotBrainState.roam_target() (where a free-roaming bot is walking to now, Vector3.INF when none).
# 65: GSBotMuster.enabled (false by default: attackers no longer wait at a staging point unless a game turns it on; muster.update stays safe to call), GSBotGoal.INTERCEPT_RANGE (an attacker with nobody to escort turns back for its carried flag only this close), GSBotGoal.threat_at, CLEAR_SEC and STANDOFF (an attacker clears the enemy stand before it lifts the flag); in a standoff (both flags carried, own carrier waiting at home) defenders stay home and attackers intercept urgently.
# 66: GSBotBrain.native_sense (true by default: pain, sight and hearing in one GSSimBotMind.sense call where gs_sim has it) and senses_native; GSBotStyle.rev (bumped when the style's values are set again).
# 67: GSBotBrain.native_recall (true by default: searching, listening and picking a waypoint in GSSimBotMind.recall and waypoint, where gs_sim has them and the brain senses natively), recalls_native and picks_native.
# 68: GSBotBrain.native_roam (true by default: holding a goal's post and walking the route in one GSSimBotMind.roam call, and a hunt's nearest enemy in GSSimBotMind.nearest_enemy, where gs_sim has them), roams_native and corners_native.
# 69: GSBotBrain.native_style (true by default: a style's cover, peek, vantage and rush in GSSimBotMind.style_lead and style_after_fight, where gs_sim has them and the brain senses natively) and styles_native.
# 70: GSBotBrain.native_calm (true by default: with nobody in sight, style, search, listen and roam chosen and done in one GSSimBotMind.act_calm call, where gs_sim has it and native_style, native_recall and native_roam are on), calms_native, calms_acted, GSBotPickup.idle and idled. GSBotPickup.idle and idled went when the native think took the question over.
# 71: GSBotBrain.native_fight (true by default: a fight, a carrier's and an attacker's included, in GSSimBotMind.fight_act with the profile and the standoff clock kept in the mind, where gs_sim has it), fights_native and fights_going.
# 72: GSBotBrain.native_goal (true by default: a goal planned in GSSimBotMind.goal_plan and a ladder climbed in climb_step, where gs_sim has them), goals_native and climbs_native.
# 73: GSBotBrain.native_body (true by default: a whole think's choice, intent, tricks and unstick in one GSSimBotMind.think_act call on state the mind keeps, where gs_sim has it and the brain's other native switches are on) and bodies_native; GSBotTricks.take and count, GSBotUnstick.take.
# 74: GSBotBrain.native_walk (true by default: routes and ladders asked for and walked by GSSimBotMind, inside think_act and in walk_to, where gs_sim has them), routes_native and rides_native.
# 75: GSBotBrain.native_fetch (true by default: a native think looks the weapons on the floor over and walks to one itself, where gs_sim has it), looks_native and fetches_native; GSBotPickup.plain.
# 76: GSBotAim.native_solver (true by default: an aim with an aim_solver stays in GSSimBotMind, which asks it for the lead, and GSBotAimSolver.solve runs there, where gs_sim has them) and solver_available.
# 77: GSBotMlp.native (true by default: a net's forward pass runs in gs-sim's GSSimBotMlp where gs_sim has it; the same bits).
# 78: GSBotThinkAll (every brain's think of a tick in one gs-sim call, GSSimBotThinkAll; the same intents), GSBotBrain.batch_row, batch_mind, batch_take, batched and batch_sensed. Needs gs-core 68 (GSNativeHooks).
# 79: GSBotNav.native_queries (true by default: polygon_at, snap and snap_within_metre answered by gs-sim's GSSimNavPoly where gs_sim has it; the same bits; a subclass overriding one keeps the script grid).
# 80: GSBotSurfPilot.native_cache (true by default: the nearest remembered ride state found by gs-sim's GSSimSurfCache where gs_sim has it; the same entry; a subclass overriding the lookup keeps the script's).
# 81: GSBotThinkAll.run_rows and rows_available (the same thinks with each bot's row kept by its mind between them, GSSimBotRows, where gs_sim has it), GSBotBrain.row_ready, row_take, row_plain, row_intent and rows_plain.
# 82: GSBotNav.native_routes (true by default: path and route search gs-sim's GSSimNavRoute where gs_sim has it, else the navigation server), searches_per_tick (0, the default, is no limit) and route_waits; a route_detail answer may say "later" and the brain asks again next think.
# 83: GSBotThinkAll.run_rows asks script only about the bots whose row changed (GSSimBotSeats, where gs_sim has it) and audit, GSBotBrain.row_sit and row_stale, GSBotProfile.moved, row_seat on a brain's parts and on GSBotContact.
# 84: the mind plans a seated bot's job when it falls due (GSBotThinkAll._jobs_due, GSBotBrain.row_jobbed, where gs_sim has it), GSBotObjective.roles_rev; a GSBotGoal subclass's own plan is asked again.
# 85: GSBotThinkAll.run_rows answers dead bots itself (GSBotBrain.row_dead) and hands the drops to the seats once a change (GSSimBotSeats.floor_due, where gs_sim has it).
# 86: a seated bot's mind marks its engagements, kills, first shots and walks to cover itself (GSSimBotMind.row_marks, where gs_sim has it); a subclass replacing one of those is told of each.
# 87: GSBotPickup holds its world weakly: a game need not unhook it for its bot world to be freed.
# 88: GSBotSpacing (runtime/gs_bot_spacing.gd): soft spacing between bots that do not collide.
# 89: GSBotSurfPilot runs its futures in gs-sim (GSSimAhead) where the simulator has `advance`.
# 90: GSBotBrain.native_picks (true by default: a batched think picks its next waypoint in GSSimBotMind, where gs_sim has set_places).
# 91: a drop or hop search at its limit (GSBotNav.find_drops, find_hops, begin_edges) still links two islands it has not joined, so a big map's last polygons are not left out. GSBotNav.path and route search past the engine's 4096 polygons (SEARCH_MAX) for a target joined() says can be reached.
# 92: GSBotNav.see_through: bodies (a map's closed doors, GSBotLinks.swing_bodies) that the drop, hop and stitch searches look through, so a spawn room left by a floor hatch is linked.
# 93: GSBotLinks.read leaves out a kill volume that rides a mover (skipped "carried"; its rest pose says nothing) and one with a filter ("filtered": it kills one side, and cut for all it walls that side in). GSBotLinks.jumped: a brain jumps as it starts a hop or stitch edge. An unstick side-step is taken only onto floor walkable_near knows.
# 94: GSBotSurfPilot rides in one gs-sim call a tick (GSSimSurfPilot) where the simulator has `native_pilot`. The script paths remain only for subclasses that override their hooks.
# 95: ground one side keeps off: GSBotLinks.guarded (options guard and body) lists the filtered hurt volumes, GSBotNav.keep_off, keeps_off and route_as route a side round them (GSSimNavRoute.avoid, where gs_sim has it), GSBotWorld.route_detail_as is what the brain asks, and "short" in its answer ends the road there.
# 96: GSBotThinkAll thinks through gs-sim's seats alone (GSSimBotSeats.think_due and GSSimBotMind.row_told); its think_all and think_rows tiers for older libraries are gone, and with them GSBotBrain.batch_mind; batch_row takes no offset or shots.
# 97: with a gs_sim of API 200 (GSSimBotMind.set_wall, row_settle_into) the mind frees a stuck bot and finds walls to run along by itself; only a stranded bot is told (GSBotUnstick.APPLIED), and the mind writes the brain's fields back itself. GSBotWorld.wall_ahead and walkable_near are called from the mind; a game that overrides the unstick or the wall look keeps script.
# 98: with a gs_sim of API 203 (GSSimNavRoute.way_from, joined) GSBotNav.route, route_as and joined are one call each, and the search goes past 4096 polygons by itself; an older library leaves them to the navigation server. A subclass that overrides closest, snap, joined, islands or island_at keeps the server too.
# 99: find_stitches gives a ride up a 48-unit crate (max_rise 0.95), and measures the floors themselves where the mesh rounded the rise over the limit.
# 100: GSBotLinks.lifts: slide movers that carry a body straight up, joined from the shaft's floor to the floor each side leads to (GSBotNav.begin_edges kind `lifts`; needs gs_sim >= 317). A game with links of its own can copy the list over.
# 101: GSBotWorld walks its smoke, sounds, drops and bodies in gs-sim (GSSimBotLists; needs gs_sim >= 338). GSBotWorld.sounds_into, segment_hits_sphere and DropTable.native are gone.
# 102: the end of a think, a death and a respawn are taken in gs-sim (GSSimBotMind.think_taken, think_end, life_dead; needs gs_sim >= 410). GSBotStyle.told and GSBotTricks.count are gone.
# 103: what a bot sensed, and its memory for the mind, go through gs-sim (GSSimBotMind.sense_taken, memory_take; needs gs_sim >= 411).
# 104: a think that stops for a vantage point goes on in gs-sim (GSSimBotMind.think_ask, vantage_taken; needs gs_sim >= 413).
# 105: roaming, walks, cover and the look with them go through gs-sim (GSSimBotMind.think_roam and the rest of rest.rs; needs gs_sim >= 414).
# 106: a whole think is one gs-sim call (GSSimBotMind.think_whole; needs gs_sim >= 420). A class over the brain overrides
#    think or _roam; the steps in between (_perceive, _hear, _act, _fight and so on) are gone, as is batch_sensed.
# 107: native contact table indexing and lazy view synchronization (gs_sim >= 429).
# 108: native world sight scan, sensed rows, smoke and sound access (gs_sim >= 430).
# 109: native ride ranking and weighted choice (gs_sim >= 431).
# 110: Gone with the move into GameSpice Sim (needs 1129): GSBotContactTable.size, GSBotAim.direction, GSBotArms.pack_drops,
#      GSBotClock.lap, GSBotObjective.flag_at, GSBotPickup.idle and idled, GSBotStyle.after_fight, lead, cover_near and
#      vantage, GSBotTricks.sync_out and take, GSBotUnstick.take, GSBotWorld.wall_ahead. New: GSBotSurfRide.fc_recording.
const LEVEL := 110
const OLDEST := 110
