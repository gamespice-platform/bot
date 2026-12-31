[![Bot - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/bot/main/docs/banner.png)](https://moddingcommunity.com/a/96-gs-bot)

Player bots for Godot 4.7+. A brain that plays like a person, difficulty presets, a pool of bot names and a roster that keeps the bot count right. Part of the [GameSpice](https://github.com/gamespice-platform) family and needs only [GameSpice Core](https://github.com/gamespice-platform/core).

GameSpice Bot is a GameSpice addon under the MIT licence, built with Claude Code. Its headless suite is `res://examples/bot_selftest.tscn`. The bots in the games of [Zee's Games](https://zeesgames.com) run on this addon, on live servers.

## In game

Bot teammates, named over their heads, in [Zombie Zone](https://github.com/zees-games/game-zombie-zone).

![Bot teammates in Zombie Zone](https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/coop-team.png)

## What it does
A bot here is a player. Each tick the brain decides what a person would press (where to look, how to move, whether to shoot, crouch, jump or throw) and your game turns that into the same movement and weapon commands a client sends. The bot walks through your movement code and shoots through your weapons, so it can never do something a player could not.

The brain sees only what is inside its view cone and in line of sight, and hears gunshots within its hearing range. It reacts after a delay, its first shots miss by a few degrees and get better as the fight goes on, and its view turns at a limited speed. It keeps a preferred range, strafes, fires in bursts at range, can stop or crouch for a long burst, backs out when badly hurt, pre-aims and re-peeks the corner a target went behind, throws a grenade at somebody who just took cover, and roams toward where it last knew of an enemy.

How well it does all that is a profile of about forty numbers. Four presets (`easy`, `medium`, `hard`, `nightmare`) fill them in, and every number is its own cvar, so a server owner can pick a preset and then change any single setting.

It also has a pool of bot names, so a scoreboard never shows "Bot 2", and a roster that adds or removes bots to reach a count (GameSpice Server's `GSBotQuota` says what the count is).

## Install / Getting started
You need [Godot 4.7+](https://godotengine.org/download). The easiest way to get this addon and the ones it needs is [GameSpice Bootstrap](https://github.com/gamespice-platform/bootstrap), which clones every project and links the addons into each one.

```bash
git clone https://github.com/gamespice-platform/bot
cp -r bot/addons/gs_bot your-project/addons/   # then enable the plugin (copy gs_core too)
```

To add it to your own project by hand, copy `addons/gs_bot/` and [GameSpice Core](https://github.com/gamespice-platform/core)'s `addons/gs_core/` into it and enable gs-bot in **Project → Project Settings → Plugins**. gs-core is the only dependency.

## Using it

```gdscript
# The world: what a bot may know. Set the callables, or extend GSBotWorld.
var world := GSBotWorld.new()
world.contacts_fn = func() -> Array: return my_players_as_contacts()   # Array of GSBotContact
world.line_of_sight_fn = func(a: Vector3, b: Vector3) -> bool: return trace.line_of_sight(a, b)
world.waypoints_fn = func() -> PackedVector3Array: return spawn_points
# Optional: a walkable way between two places (a navigation graph's corners), so a bot does not
# walk into the wall between it and a waypoint; and how fast the held weapon's shot flies, so a
# rocket is led. Without them a bot walks straight and aims every weapon as hitscan.
world.route_fn = func(from: Vector3, to: Vector3) -> PackedVector3Array: return nav.path(from, to)
world.projectile_speed_fn = func(shooter: GSBotContact) -> float: return held_weapon_speed(shooter)

# Every gunshot, so bots can hear it.
world.emit_sound(shooter_position, 1.0, shooter_id, now)

# One brain per bot, sharing the game's settings.
var brain := GSBotBrain.new(bot_id, GSBotSettings.of(game))

# Each tick: what it would press, written into your own commands.
var intent := brain.think(me_as_contact, world, now)
intent.write_move(move_command)     # yaw, pitch, move, crouch, jump
intent.write_fire(fire_command)     # yaw, pitch, attack

# When it is hit.
brain.hurt(attacker_eye_position, now)
```

`write_move` and `write_fire` read the button bits from your command's own constants (`BUTTON_ATTACK`, `BUTTON_CROUCH`, `BUTTON_JUMP`), so GameSpice Player Controller's `GSFpsCommand` and GameSpice Weapon's `GSWeaponCommand` work as they are.

A game that already decides what its bots do can use just the aiming part, so its bots still turn, miss and react like the presets say:

```gdscript
var aim := GSBotAim.new(bot_id, GSBotSettings.of(game))
aim.view_from(body_yaw, body_pitch)                 # each tick, the view going into it
aim.engage(target_id, eye, target_chest, now)        # each tick it can see its target
var view := aim.track(eye, target_chest, target_velocity, now, delta)
command.yaw = view.x
command.pitch = view.y
fire = aim.trigger(now, eye.distance_to(target_chest))
```

On a server, register the cvars on your module. In a solo game, add them to the player's console:

```gdscript
GSBotSettings.of(game).bind_cvars(add_cvar, GSConVar.FLAG_NOTIFY, add_command)   # gs-server module
GSBotSettings.of(game).bind_console(local_console)                                 # gs-console's GSConsoleLocal
```

Names and the bot count:

```gdscript
var roster := GSBotRoster.new()
roster.keep(quota.wanted(humans, max_players), bot_ids,
    func(name: String) -> int: return add_bot(name),
    func(id: int) -> void: remove_bot(id),
    names_in_use)
```

### Flashes, smoke and ladders

- `brain.blind_for(now, 3.0, flash_position)` blinds a bot: it sees nothing but still hears.
- `world.add_sight_blocker(center, radius, until)` makes line of sight through a sphere fail until `until`. It returns an id for `remove_sight_blocker`.
- Ladders: call `links.link_ladders(nav, boxes)` and assign `world.ladder_fn = links.ladder_of`. The brain faces the ladder, holds forward and hops off at the top. For a game that steers its own bots, `GSBotClimb.begin(...)` then `step(feet, now)` each tick returns `{yaw, move, jump, done}`.

A consumer that must run against older builds can guard with `GSAddonApi.build_level("gs_bot")`. These features need level 8 (blind and smoke) and level 9 to 11 (ladders). See [docs/design.md](docs/design.md).

### Hiding, searching and walking a map
For games where bots hide and seek rather than fight, three helpers sit beside the brain. `GSBotNav` bakes a navigation mesh from your map's colliders when the map is built (pass the bodies that never move, so a door baked shut is not a wall) and gives paths and seeded random points. `GSBotHiding` scores places by how many of the map's sight lines reach them, picks one apart from the other hiders, and finds somewhere out of a seeker's sight to run to. `GSBotSearch` is a seeker's memory: the likely places first, crossed off once looked at, and the places near a sound put back on the list.

```gdscript
var nav := GSBotNav.new()
nav.bake(map, {"radius": 0.35, "height": 0.95, "climb": 0.4}, 0, [walls_body, furniture_body])
var spots := GSBotHiding.survey(candidates, watchers, line_of_sight)    # once per map
var spot := GSBotHiding.choose(spots, me, seeker_starts, taken, stream, settings.profile.map_knowledge)
var search := GSBotSearch.new()
search.setup(spots, settings.profile.map_knowledge)
var next := search.next(my_feet, now, other_seekers_targets, stream)
```

game-hide-n-seek's `game/hs_bots.gd` is the worked example.

## Settings
`bot_difficulty` picks a preset (default `medium`). See [docs/presets.md](docs/presets.md). Every other setting below follows the preset unless you set it yourself; a setting you set stays when the preset changes, and `bot_settings_reset` puts the preset's values back. `bot_settings` lists every value and marks the ones you set.

| Cvar | Easy | Medium (default) | Hard | Nightmare | Allowed range | What it does |
| --- | --- | --- | --- | --- | --- | --- |
| `bot_reaction` | 0.5 | 0.3 | 0.21 | 0.12 | 0.05 to 3 | Seconds between first seeing somebody and pulling the trigger on them. |
| `bot_notice` | 0.35 | 0.15 | 0.12 | 0.06 | 0 to 2 | Extra seconds to react to somebody 90 degrees off the view, scaled by how far off they are. |
| `bot_fov` | 90 | 110 | 120 | 160 | 30 to 360 | View cone in degrees: nobody outside it is seen, only heard. |
| `bot_sight` | 35 | 55 | 75 | 100 | 5 to 500 | Farthest the bot sees anybody, metres. |
| `bot_hearing` | 12 | 22 | 32 | 45 | 0 to 200 | How far a gunshot is heard, metres; quieter sounds scale it down. |
| `bot_through_walls` | 0 | 0 | 0 | 0 | 0 to 1 | 1 lets the bot see through walls. Off in every preset; for testing only. |
| `bot_memory` | 2 | 4 | 6 | 10 | 0 to 60 | Seconds a target lost from sight is still hunted and pre-aimed. |
| `bot_aim_error` | 7 | 4 | 2.5 | 1.2 | 0 to 30 | Degrees off the target at the start of an engagement. |
| `bot_aim_settle` | 1 | 0.5 | 0.4 | 0.25 | 0.05 to 10 | Seconds for the aim error to halve while the fight goes on. |
| `bot_aim_floor` | 2 | 1 | 0.6 | 0.3 | 0 to 15 | Degrees the aim error settles to: it swings between about half and all of this. |
| `bot_flinch` | 4 | 3 | 1.5 | 0.6 | 0 to 30 | Degrees of aim error added each time the bot is hit. |
| `bot_turn_rate` | 180 | 360 | 480 | 800 | 30 to 3600 | Fastest the view turns, degrees per second. |
| `bot_turn_smooth` | 0.25 | 0.45 | 0.55 | 0.7 | 0.05 to 1 | How quickly the view closes on where it wants to look (1 is fastest). |
| `bot_prediction` | 0.25 | 0.6 | 0.75 | 0.95 | 0 to 1 | How much of a moving target's motion is tracked rather than trailed. |
| `bot_fire_cone` | 7 | 5 | 3 | 2 | 0.5 to 45 | Degrees the view may still be off its aim when the bot fires. |
| `bot_range` | 8 | 10 | 12 | 12 | 1 to 100 | Distance the bot likes to fight at, metres. |
| `bot_max_range` | 25 | 35 | 50 | 70 | 1 to 500 | Farthest the bot opens fire from, metres. |
| `bot_burst` | 0.6 | 0.35 | 0.3 | 0.25 | 0.05 to 5 | Seconds of trigger held per burst beyond burst_range. |
| `bot_burst_pause` | 0.6 | 0.3 | 0.22 | 0.12 | 0 to 5 | Seconds between bursts beyond burst_range. |
| `bot_burst_range` | 12 | 16 | 18 | 24 | 0 to 500 | Beyond this the bot fires in bursts; inside it, it holds the trigger. |
| `bot_aggression` | 0.3 | 0.5 | 0.6 | 0.8 | 0 to 1 | How readily it chases a lost target or a sound instead of holding. |
| `bot_cover` | 0.1 | 0.3 | 0.6 | 0.7 | 0 to 1 | Chance of backing out of a fight when badly hurt. |
| `bot_grenades` | 0 | 0.2 | 0.5 | 0.7 | 0 to 1 | Chance of throwing at a target that just went behind cover. |
| `bot_strafe` | 0.15 | 0.55 | 0.85 | 1 | 0 to 1 | Chance of strafing while fighting, per change of direction. |
| `bot_strafe_time` | 1.5 | 0.9 | 0.6 | 0.45 | 0.1 to 5 | Average seconds between changes of strafe direction. |
| `bot_stop_to_shoot` | 0 | 0.35 | 0.6 | 0.8 | 0 to 1 | Chance per engagement of standing still for long-range bursts. |
| `bot_slide` | 0.02 | 0.15 | 0.45 | 0.75 | 0 to 1 | Chance per chance of sliding at a run: closing on a fight, chasing, breaking away. |
| `bot_wall_run` | 0.03 | 0.12 | 0.4 | 0.7 | 0 to 1 | Chance of taking a wall it runs beside: a slide, a jump, and a run along it. |
| `bot_air_jump` | 0 | 0.1 | 0.35 | 0.6 | 0 to 1 | Chance of using the air-jump to flee when hurt, or to reach a target above (only where the game has it on). |
| `bot_trick_chain` | 0.05 | 0.25 | 0.55 | 0.85 | 0 to 1 | Chance one trick leads straight into the next (slide, jump, wall run, wall jump). |
| `bot_trick_delay` | 0.6 | 0.35 | 0.2 | 0.1 | 0 to 2 | Seconds between seeing the chance for a trick and starting it. |
| `bot_cover_crouch` | 0.05 | 0.3 | 0.5 | 0.6 | 0 to 1 | Chance of ducking in cover when pulling back or waiting out a lost target. |
| `bot_peek` | 0 | 0.3 | 0.7 | 0.9 | 0 to 1 | Chance of pre-aiming and re-peeking where a target was lost. |
| `bot_crouch` | 0 | 0.1 | 0.25 | 0.3 | 0 to 1 | Chance per engagement of crouching for long-range fire. |
| `bot_jump` | 0 | 0.05 | 0.15 | 0.2 | 0 to 2 | Jumps per second while fighting up close. |
| `bot_map_knowledge` | 0.1 | 0.4 | 0.7 | 1 | 0 to 1 | Chance a roaming bot heads where it last knew of an enemy instead of anywhere. |
| `bot_pickup_weapons` | 1 | 1 | 1 | 1 | 0 or 1 | 1 lets a quiet bot walk to a better weapon lying about and take it with the use key; 0 never. |
| `bot_stranded_sec` | 6 | 6 | 6 | 6 | 0 to 600 s | Stuck this long with every unstick step tried: `GSBotIntent.stranded` is set (and a warning logged) for the game to respawn the bot, again each interval; 0 never. |
| `bot_pickup_range` | 6 | 9 | 12 | 16 | 1 to 100 m | Farthest a bot notices a weapon lying about (it must also see it). |
| `bot_replan_every` | 0 | 0 | 0 | 0 | 0 or more s | Seconds between a quiet bot's looks over the weapons lying about, each a sight ray per one in range; 0 looks every think. |
| `bot_role_defend` | 0.3 | 0.3 | 0.3 | 0.3 | 0 to 1 | Share of a team's bots that guard their flag in a flag mode. |
| `bot_role_attack` | 0.4 | 0.4 | 0.4 | 0.4 | 0 to 1 | Share that go for the enemy flag. |
| `bot_role_support` | 0.3 | 0.3 | 0.3 | 0.3 | 0 to 1 | Share that escort a carrier or hold the middle. All three 0: every bot roams. |
| `bot_attack_cap` | 4 | 4 | 4 | 4 | 0 to 1000 | Most bots of one team that go for the enemy flag; the rest defend or support and recover their own flag. Flags more than 60 m apart stretch it by its own size per 25 m, up to 3x (long trips lose bots on the way). 0 is unlimited. |
| `bot_objective_focus` | 0.6 | 0.8 | 0.9 | 0.95 | 0 to 1 | How steadily a bot keeps to its team job; the rest of the time it roams a few seconds. |
| `bot_defend_radius` | 14 | 14 | 14 | 14 | 3 to 80 | Metres around its flag a defender patrols; it chases no further than twice this. |
| `bot_policy` | 0 | 0 | 0 | 0 | 0 to 1 | Share of bots driven by the cloned policy (`GSBotPolicy`); needs a net and a passing gate report for the map. |
| `bot_react_jitter` | 0.5 | 0.3 | 0.3 | 0.25 | 0 to 2 | How unevenly the reaction time varies between sightings (0 is the plain 15 percent either way). |
| `bot_overshoot` | 0.6 | 0.4 | 0.4 | 0.3 | 0 to 1 | How far a fast turn onto a target swings past it before coming back (0 is none). |
| `bot_track_lag` | 0.12 | 0.05 | 0.04 | 0.03 | 0 to 0.5 | Seconds the bot takes to notice a target changed direction (it aims with the old velocity meanwhile). |
| `bot_strafe_jitter` | 0.6 | 0.6 | 0.5 | 0.4 | 0 to 1 | How irregular strafing is: uneven lengths, pauses, easing into a change of direction (0 is a metronome). |
| `bot_glance` | 0.8 | 0.6 | 0.5 | 0.4 | 0 to 1 | How often a roaming bot turns its head to look aside and holds the look (0 never). |
| `bot_hesitate` | 0.35 | 0.2 | 0.12 | 0.06 | 0 to 2 | Seconds a bot may stand still when it first sights somebody before it starts moving. |
| `bot_hurt_delay` | 0.25 | 0.15 | 0.1 | 0.06 | 0 to 1 | Seconds before a bot that was hit turns toward the shooter (0 is instant). |

A value under the minimum, or over a chance's 1 or the view cone's 360, is refused with a message and changes nothing. The other maximums in "Allowed range" are guides: a larger value is used as given, with one warning per setting (there is no cap; defaults are the preset columns). Hard is meant to play like a good human player. Nightmare is better than a human, but its reaction never drops to zero and its aim is never exact.

## Privacy of the demonstration recorder

A server can record anonymous movement (where players move, how they ride ramps, how quickly they react in a fight) to teach its bots; see [docs/demonstration-recorder.md](docs/demonstration-recorder.md). What is kept: the map and its version, a schema id, the samples of one stretch of movement, its outcome, and the date. What is never kept: a name, an account id, a peer number, an address, a team roster, chat, voice, or a time finer than a day. Recording is server-side only. The default is in [docs/demonstration-recorder.md](docs/demonstration-recorder.md); the server owner turns it off for the whole server with `bot_record 0` (config key `record`, or `bot_record_store off`). Suggested text for a game's README and a server's rules:

> This server records anonymous movement (where players move and how they ride ramps, and how quickly they react in a fight) to teach its bots. No names, account ids, addresses or chat are recorded, and recordings are stored by map and date only. The server owner can turn this off with `bot_record 0`.

Stores: JSON files (the default, `bot_record_path`), SQLite, or PostgreSQL and MySQL through a GameSpice SQL gateway (`bot_record_url`; `bot_record_token` is read from the config file only, never the environment or the command line).

## Test
```bash
godot --headless --path . --import
timeout 180 godot --headless --path . res://examples/bot_selftest.tscn
```

The suite checks the presets and cvars, and measures each preset's reaction time, first-shot aim error, settled aim, turn speed and kill/death ratio against one scripted opponent. game-fatal-contact's `headless_bots` measures the same in a real match.

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

Every game in the collection vendors it:

- [Fatal Contact](https://zeesgames.com/fatal-contact)
- [Airdrift](https://zeesgames.com/airdrift)
- [Playlot](https://zeesgames.com/playlot)
- [Hungario](https://zeesgames.com/hungario)
- [Buses From Hell](https://zeesgames.com/buses-from-hell)
- [Smash Copter](https://zeesgames.com/smash-copter)
- [Zombie Zone](https://zeesgames.com/zombie-zone)
- [Hide n Seek](https://zeesgames.com/hide-n-seek)
- [Prop Hunt](https://zeesgames.com/prop-hunt)
- [Murder Mystery](https://zeesgames.com/murder-mystery)
- [Deathrun](https://zeesgames.com/deathrun)
- [Wipeout](https://zeesgames.com/wipeout)
- [Dangerous Delivery](https://zeesgames.com/dangerous-delivery)
- [Look At Me](https://zeesgames.com/look-at-me)

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Documentation

- [`docs/README.md`](docs/README.md): index of the docs.
- [`docs/design.md`](docs/design.md): design.
- [`docs/presets.md`](docs/presets.md): the four difficulty presets.
- [`docs/demonstration-recorder.md`](docs/demonstration-recorder.md): the demonstration recorder.
- [`docs/soak.md`](docs/soak.md): the bot soak harness.
- [`docs/native-bot-brain.md`](docs/native-bot-brain.md): the plan for a native brain.
- [`docs/history.md`](docs/history.md): bugs found building it, and how each looked.
- [`docs/surfing.md`](docs/surfing.md): bots that ride surf ramps: the search on the motor, the cache, the pilot and its veto, riding while fighting, ride edges in the mesh.

## Status

GameSpice is still a big work in progress and in active development. A lot of it works, but it is not ready yet.

GameSpice and the games built on it are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time. It is developed by one person right now, [gamemann](https://github.com/gamemann).

Expect rough edges and breaking changes. No dates are promised. Report problems on the [issue tracker](https://github.com/gamespice-platform/bot/issues).

## Licence

MIT. See [LICENSE](LICENSE).
