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
| `tools/sculpt.py` | **Our own character/prop sculptor.** Builds every model from blended shapes and writes `models/*.mesh`. Run `python3 tools/sculpt.py` after changing a model (needs numpy, scikit-image, fast-simplification). `python3 tools/sculpt.py hi_` makes the high-detail icon versions |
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
- `SHOTS_PER_SQRT` / `MAX_SHOOTERS`: how many soldiers shoot as your squad grows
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

## Gates and bosses
- `boss_seconds()`: how long a boss takes to kill with perfect aim (sized to your squad)
- `boss_drain_pct()`: share of your squad a boss eats per second while it's on you
- `BOSS_SUMMON_*`: zombie packs the boss calls in during the fight

## Balance simulator
Bots play 50 levels, buy random upgrades/guns/troops, watch ads some of the time:
```
godot --headless --path . --fixed-fps 30 -- --sim --skill=avg --seed=1 --ads=0.5 --out=result.json
```
`--skill` = pro / avg / casual, `--ads` = 0 to 1 (how often they watch rewarded ads).

## Reset your save
Delete `save.json` in Godot's user folder (Project → Open User Data Folder).

## Daily systems (scripts/meta.gd)
- **Daily Supply Drop**: 7-day login calendar. Missing a day resets the streak, and day 7 is a big cache. Watch an ad to get x2.
- **Daily Orders**: 3 missions picked by date (kills, districts, gates, boss, upgrades, hard, squad size), plus a bonus cache for finishing all 3.
- **Supply Crate**: free every 4 hours with a random roll (5% chance of a x4 jackpot). Can be opened early with an ad, up to 3 times a day.
- **Free coins in the shop**: watch an ad for coins, up to 5 times a day.
- **Lose screen**: shows how far you got ("SO CLOSE!" at 70% or more) and has an UPGRADE SQUAD button that comes back to the retry.
- **First-play hint**: "drag to move" during the very first district.
All rewards scale with how many cities you've liberated. Screenshots: `-- --shots3`.

## Push notifications (scripts/notify.gd)
These are local notifications sent by the phone itself, with no server. They use the Notification Scheduler plugin (MIT) in `addons/NotificationSchedulerPlugin` and `ios/plugins/`.
Every time the player leaves the app, the old reminders are cancelled and new ones are scheduled:
- Supply crate landed (when the 4-hour timer finishes)
- Day N supply drop ready (tomorrow at 6pm, to protect the streak)
- "<City> needs you!" at 2 days, "infection spreading" at 3 days, "squad waiting" at 7 days, and a last nudge at 14 days
Rules: nothing between 9pm and 10am, at most one alert every 6 hours, and the badge clears when the app opens.
The game asks with its own friendly popup after the first city is liberated, and only then shows Apple's permission box. Players can turn alerts off in Settings.

## Gates (Dec 22 rework)
Gates have no cap anymore, which matches how the ad games do it. They stay balanced because the squad fires fewer bullets that each hit harder: killing power is the same, but gates climb slower. The bullets-per-second cap is 12, with at most 10 shooters (0.7 x sqrt(squad)). Typical gates finish around +15 to +25 early and +30 to +60 mid-campaign. Starting squad upgrades max out at +20.

## Dec 23 update
- **Accuracy**: every bullet wobbles up to about 4.5° off-target (`BASE_INACCURACY`). The new **Accuracy** upgrade removes 7% of that wobble per level, up to 84% at max.
- **Boss attacks**: once the boss reaches your squad, it chases you and slams the ground every 3.2 seconds. A red circle appears first, giving you 0.9 seconds to get out. A hit costs 10% to 22% of your squad, depending on the level.
- **Next city**: the map dock has a big "DEPLOY TO <CITY>" button, and the next contract opens automatically after you liberate a city.
- **Safe area**: the top bar, HUD, boss bar, shop and dock stay clear of the notch, status bar and home bar. Run with `-- --notch` to preview this on PC.
