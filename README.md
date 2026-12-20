# Outbreak Squad

A zombie horde shooter for iPhone and Android, built with Godot 4.6.
Run your hazmat squad down the road, shoot gates to grow your crowd, and wipe out the horde.

**© 2026 Hunter. All rights reserved.** The source is public so people can look at how it's built.
It is not open source: please don't copy, re-publish, or ship this game or its code.

## Ship an iPhone build to TestFlight
1. Repo **Settings → Secrets and variables → Actions → New repository secret**, add:
   - `ASC_KEY_ID`: App Store Connect API key ID
   - `ASC_ISSUER_ID`: issuer ID (shown above the keys list)
   - `ASC_PRIVATE_KEY`: open the `AuthKey_XXXX.p8` file in Notepad and paste the whole thing
   (the key must have **Admin** access, or Apple's cloud signing refuses)
2. **Actions** tab → **iOS → TestFlight** → **Run workflow**.
3. About 15-30 min later the build is in TestFlight. Each run gets a new build number automatically.

## Open it
1. Unzip anywhere.
2. Godot 4.6 → Project Manager → **Import** → pick `project.godot`.
3. Press **F5** to play. Click-drag left/right to move.

## Where things live
| File | What it does |
|---|---|
| `scripts/game_data.gd` | **All content + tuning.** Guns, troops, enemies, upgrades, prices, speeds. Start here. |
| `scripts/level.gd` | Builds each level (gates, waves, boss), moves everything, bullets, win/lose |
| `scripts/squad.gd` | Your crowd: dragging, shooting, growing/shrinking |
| `scripts/models.gd` | Builds every character + prop out of colored boxes (troops, 4 zombie types, trees, graves, cars). Change colors/shapes here |
| `scripts/gate.gd` | The +/x/- gates |
| `scripts/enemy.gd` | One enemy |
| `scripts/ui.gd` | Every screen (menu, shops, win/lose, HUD) |
| `scripts/main.gd` | World (road, sky, camera) + game flow |
| `scripts/save.gd` | Saves progress on the phone |
| `scripts/ads.gd` | Every ad + purchase. **Fake for now**; swap in AdMob later |
| `tests/bot.gd` | A bot that plays the game to check balance (not part of the real game) |

## Quick tuning knobs (game_data.gd, bottom)
- `WORLD_SPEED`: how fast stuff comes at you
- `GATE_HIT_RANGE`: how close a gate has to be before bullets count on it (+1 per bullet)
- `SHOTS_LOG_BASE` / `MAX_SHOOTERS`: how many bullets fly per volley as your squad grows (1 + log of squad size)
- `DAMAGE_COUNT_EXP`: how much a bigger crowd boosts damage
- `BASE_START`: soldiers you start with
- `HORDE_*` / `WALL_*`: how many zombies. Hordes scale with your squad's firepower so there's always pressure
- `MAX_ZOMBIES_PER_SPAWN`: past this, zombies get tougher instead of more numerous (keeps phones fast)
- `CHAR_SCALE` (models.gd): size of every character on screen

Difficulty scaling per level is at the top of `setup()` in `level.gd`.

## Difficulty curve (game_data.gd, "DIFFICULTY CURVE")
- `EASE`: zombie crowd size for levels 1-5 (warm-up)
- `HP_LINEAR` / `HP_SQUARE`: how fast zombies get tougher per level
- `BOSS_LINEAR` / `BOSS_SQUARE`: same for bosses
- `FIREPOWER_CROWD`: how much your upgrades bring bigger hordes
- `BACKLOG_DISCOUNT`: shrinks a wave if zombies from the last one are still alive (stops avalanches)

## Balance simulator
Bots play 50 levels, buy random upgrades/guns/troops, watch ads some of the time:
```
godot --headless --path . --fixed-fps 30 -- --sim --skill=avg --seed=1 --ads=0.5 --out=result.json
```
`--skill` = pro / avg / casual, `--ads` = 0 to 1 (how often they watch rewarded ads).

## Reset your save
Delete `save.json` in Godot's user folder (Project → Open User Data Folder).
