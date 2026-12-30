<p align="right"><a href="README.md">← Back to docs</a></p>

# History: bugs worth recognising again

## Building it (2026-10-11)

- **A sound made on the same timestamp as a brain's last think was never heard.** `sounds_since(time)` compared `at > since`; the duel's opponent fired after the bot had thought on that tick, at the same time, and every one of its shots was missed. Seen as a bot with its back to a shooter dying without turning round, which made one preset lose 95 duels in 100. Sounds carry a sequence number, and a brain remembers the last one it heard.
- **A config value waiting for the cvars was wiped by the preset it came with.** `bind_cvars` applied a waiting `bot_difficulty` first, which wrote every setting's cvar, and then read `bot_reaction` back as the preset's value. All waiting values are read before any is applied.
- **A bot pre-aimed the body of the target it had just killed for four seconds.** A dead contact was skipped like any other, so the target looked lost and the bot searched for it. Found by looking at the first render, not by any check; a target killed in view is forgotten now, and a sound or a lost target the bot is not going after holds it only for a glance.
- **The duel first said the preset that mattered most was prediction.** A bot trailing a strafing target by 0.15 s of its motion missed a 0.3 m chest at 15 m every time, so medium lost every duel and hard won every one. Tracking lag is 0.08 s at no prediction now, and everybody carries at least half of a target's motion by eye.

## Tiled maps (2026-12-06)

- **Bots never started on a big tiled map: the ladder join's settle waited for a map update that never came.** On Fatal Contact's hill-classic (624 m, baked in 128 m tiles) `settled()` waited for the map's iteration id to move, and it stayed at 3 even after a forced sync. Turning the map's threaded iterations off while a threaded build is running strands that build: Godot collects it only while threads are on, and no new build starts while it counts as building. `settled()` now turns threads on before each sync, turns them off only after an update landed in its own sync (when nothing can be building), and after `settle_give_up_sec` goes on with a warning instead of waiting forever.
- **A bake of more than about 4M columns lost spans without an error.** Recast numbers a grid's spans in 24 bits, and a big converted map in one grid overflowed it long before Godot's 30M-cell check. Fatal Contact tiled hill-classic by hand for it (fc 52b243f6). `GSBotNavTiles` tiles past `SPAN_SAFE_CELLS` by itself at tile 0; `ONE_GRID` keeps one grid for a game that needs it.

## Platforms (2026-12-10)

- **Bots stood still under a control point on a platform.** `GSBotGoal.arrived` looked at x and z only, so a bot on the floor 13 m below the spot (Fatal Contact's cp-orange-x3 point 3) counted as there, held, and never took the stairs; the point was taken late or not at all, which showed as headless_control_point failing on some commits and passing on others. Arrival now needs the spot's height within `ARRIVED_HEIGHT` as well. The route walk had the same blind spot: `_toward_route` popped corners by flat distance, so a bot under the spot ended with an empty cached route and a zero move for the rest of the round; it now plans again when the route is empty and the bot is a level away.

## Settling (2026-12-11)

- **Bots sat in their spawn bubbles for a minute after tropic-wars loaded ("map update never landed").** A second background `release` while the first was still landing waited the first out, and that wait's last sync built the map synchronously, the second's links with it; only then did `_sync_map` take the iteration id to wait past, so it waited for a build nothing was left to start, until `settle_give_up_sec`. The id is now taken before the wait, and `clear_rides` with nothing linked no longer asks for an update of a clean map. `_test_nav_settle` waited the whole 4 s give-up on the old code.

## Long routes (2026-12-17)

- **25 bots a side on a map with flags 113 m apart never captured (cp-orange-x3, 0-0 in a real match).** The waves of both teams met mid-map and wiped each other out, and the few defenders left killed every survivor that reached the flag. The 4v4 and 32v32 checks stayed green because their flags are close. On a long route (`GSBotObjective.cap_scale() > 1`) support now goes to attack and half of defend with it, the attack cap grows every 15 m up to six times, and `GSBotMuster` holds attackers at a staging point until enough of the team is there to go together. A bot from the second wave then ran the whole route and captured at t=55 s.

## Captures after the rush (2026-12-18)

- **cp-orange-x3 25v25 captured only in the opening rush, at about 54 s, or not at all.** Four causes, found from deaths by role and route decile: the `GSBotMuster` waves (gathered 0.3 of the way out) met the other team's gathering mid-map and wiped each other out; every enemy attacker on the map turned back to intercept any carrier, from any distance; escorts stuck to a carrier already waiting at its capture point, so both flags stayed held in a standoff for minutes, and once they left it, both whole teams (defenders too) crossed the map to the other's waiting carrier and ground each other down mid-map for nine minutes (186 deaths in one route decile, 0 captures); and a bot lifted the flag under fire and died on the stand. The muster is off by default now (`GSBotMuster.enabled`), an attacker with nobody to escort intercepts only within `INTERCEPT_RANGE`, escorts leave a waiting carrier, in a standoff defenders guard the waiting carrier and attackers intercept urgently, and a threatened attacker clears the stand from `STANDOFF` m out before lifting. Seeds 2000/3000/4000/5000 x 600 s: 2 captures on main (both in the rush, two seeds none at all), 12 with the fix, the first on every seed by 79 s. headless_ctf_botsim had been passing on main by the luck of the rush.

## Baking in the first scene's _ready (2026-12-24)

- **Every bot on a dedicated server's cp-orange-x3 stood stranded and nobody fired a shot.** The server adds its bots in the main scene's `_ready`, where the tree refuses `add_child`, so the sliced parse's own body never entered the tree and the bake came out empty. The first slice now waits for the root to be ready.
