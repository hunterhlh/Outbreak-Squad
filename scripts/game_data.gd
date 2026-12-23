extends Node
## ALL the game's content lives here.
## Want a new gun, troop or enemy? Copy a line, change the numbers. No other code needed.

# ---------------- GUNS ----------------
# fire_rate = shots per second, damage = per bullet, pellets = bullets per shot,
# spread = how wide pellets fan out, splash = explosion radius (0 = none)
const GUNS := {
	"rifle":   {"name": "Rifle",   "cost": 0,    "fire_rate": 0.75, "damage": 3.4, "pellets": 1, "spread": 0.0,  "speed": 34.0, "splash": 0.0, "color": "ffe066"},
	"smg":     {"name": "SMG",     "cost": 750,  "fire_rate": 1.5, "damage": 2.0, "pellets": 1, "spread": 0.05, "speed": 36.0, "splash": 0.0, "color": "8ef0ff"},
	"shotgun": {"name": "Shotgun", "cost": 2200, "fire_rate": 0.5, "damage": 2.4, "pellets": 4, "spread": 0.18, "speed": 30.0, "splash": 0.0, "color": "ffa94d"},
	"minigun": {"name": "Minigun", "cost": 6500, "fire_rate": 2.7, "damage": 1.7, "pellets": 1, "spread": 0.08, "speed": 40.0, "splash": 0.0, "color": "ff6b6b"},
	"rocket":  {"name": "Rockets", "cost": 15000, "fire_rate": 0.4, "damage": 9, "pellets": 1, "spread": 0.0,  "speed": 24.0, "splash": 2.2, "color": "b197fc"},
}
const GUN_ORDER := ["rifle", "smg", "shotgun", "minigun", "rocket"]

# ---------------- TROOPS ----------------
# damage / fire_rate are multipliers. bonus_start = extra soldiers at level start.
const TROOPS := {
	"recruit":  {"name": "Recruits",  "cost": 0,     "damage": 1.0, "fire_rate": 1.0,  "bonus_start": 0},
	"ranger":   {"name": "Rangers",   "cost": 1500,  "damage": 1.0, "fire_rate": 1.25, "bonus_start": 0},
	"heavy":    {"name": "Heavies",   "cost": 4000,  "damage": 1.5, "fire_rate": 0.9,  "bonus_start": 1},
	"commando": {"name": "Commandos", "cost": 10000, "damage": 1.4, "fire_rate": 1.3,  "bonus_start": 2},
	"cyborg":   {"name": "Cyborgs",   "cost": 22000, "damage": 2.0, "fire_rate": 1.4,  "bonus_start": 3},
}
const TROOP_ORDER := ["recruit", "ranger", "heavy", "commando", "cyborg"]

# ---------------- ZOMBIES ----------------
# speed = how fast it walks at you, power = soldiers it takes out when it reaches you,
# coins = coins per kill (decimals add up)
const ENEMIES := {
	"grunt":  {"hp": 1.2,   "speed": 1.4, "power": 1,  "scale": 1.0, "coins": 0.25, "from_level": 1},
	"runner": {"hp": 0.8,   "speed": 4.0, "power": 1,  "scale": 0.9, "coins": 0.3,  "from_level": 3},
	"brute":  {"hp": 20.0,  "speed": 0.5, "power": 3,  "scale": 1.6, "coins": 3.0,  "from_level": 2},
	"boss":   {"hp": 420.0, "speed": 0.0, "power": 7,  "scale": 3.6, "coins": 30.0, "from_level": 1},
}

# ---------------- UPGRADES ----------------
# per_level = how much each level adds (start_troops adds soldiers, others add %)
const UPGRADES := {
	"start_troops": {"name": "Starting Squad", "base_cost": 60, "growth": 1.55, "per_level": 1.0,  "max": 20},
	"damage":       {"name": "Damage",         "base_cost": 90, "growth": 1.4, "per_level": 0.10, "max": 60},
	"fire_rate":    {"name": "Fire Rate",      "base_cost": 90, "growth": 1.4, "per_level": 0.04, "max": 40},
	"accuracy":     {"name": "Accuracy",       "base_cost": 80, "growth": 1.45, "per_level": 0.07, "max": 12},
	"coin_bonus":   {"name": "Coin Bonus",     "base_cost": 120, "growth": 1.4, "per_level": 0.10, "max": 40},
}
const UPGRADE_ORDER := ["start_troops", "damage", "fire_rate", "accuracy", "coin_bonus"]

# ---------------- TUNING ----------------
const WORLD_SPEED := 6.0          # how fast the road (and gates) scroll at you
# every bullet that hits a "+" or "-" gate adds 1 to it
# shooting soldiers = SHOTS_PER_SQRT x sqrt(squad size): 1 = 1, 9 = 2, 25 = 4, 50 = 5, 100 = 7 (max 10)
# no cap on gates: they stay sane because bullets are few and heavy (same killing power, slower gate climb)
const SHOTS_PER_SQRT := 0.7
const MAX_SHOOTERS := 10          # cap per volley (total damage still scales with squad size)
const MAX_BULLETS_PER_SEC := 12.0 # keeps fast guns from melting phones
const BULLET_RANGE := 36.0
# every bullet wobbles up to this many radians off-target (~4.5 degrees); each Accuracy level removes 7% of it (max 84%)
const BASE_INACCURACY := 0.08  # far enough to hit gates as soon as they appear
const DAMAGE_COUNT_EXP := 0.7     # squad damage = count^this (so huge crowds are tanky, not instant-win)
const BASE_START := 1             # soldiers you start each level with (before upgrades)

# how many zombies per horde/wall: BASE + level * PER_LEVEL + PER_POWER * (your squad's firepower)
# (firepower = squad count ^ DAMAGE_COUNT_EXP)
const HORDE_BASE := 3.0
const HORDE_PER_LEVEL := 0.8
const HORDE_PER_POWER := 3.9
const WALL_BASE := 2.0
const WALL_PER_LEVEL := 0.5
const WALL_PER_POWER := 2.8
const MAX_ZOMBIES_PER_SPAWN := 90.0
const BOSS_SIDE_SPEED := 2.6      # how fast the boss strafes side to side
const BOSS_SUMMON_EVERY := 3.5    # seconds between zombie packs the boss calls in
const BOSS_SUMMON_BASE := 5
const BOSS_SUMMON_PER_LEVEL := 0.5
const BACKLOG_DISCOUNT := 0.8     # each zombie still alive shrinks the next wave by this much
const FIREPOWER_CROWD := 0.4      # 0 = upgrades never bring bigger hordes, 1 = hordes fully keep up with you


# ---------------- DIFFICULTY CURVE ----------------
# Levels 1-3 are a warm-up. After that zombies get tougher every level, faster than
# you get stronger for free, so upgrades / guns / troops are what keep you winning.
const EASE := [0.32, 0.4, 0.5, 0.6, 0.77, 0.81, 0.85, 0.88, 0.91, 0.94, 0.97]   # zombie crowd size for levels 1-11
const HP_LINEAR := 0.16
const HP_SQUARE := 0.0025
const BOSS_LINEAR := 0.25
const BOSS_SQUARE := 0.003


# inside a level, zombie toughness ramps from START to END (x the level's normal toughness)
const LEVEL_START_HP := 0.5
const LEVEL_END_HP := 1.4

const LOSE_BONUS_BASE := 25
const LOSE_BONUS_PER_LEVEL := 6


func lose_bonus(n: int) -> int:
	return LOSE_BONUS_BASE + LOSE_BONUS_PER_LEVEL * n


# every bullet adds +1 to a gate, up to this ceiling, so one gate can't hand you 200 soldiers
const GATE_MAX_BASE := 12.0
const GATE_MAX_PER_LEVEL := 0.6


func gate_max(n: int, start_value: float) -> float:
	return max(start_value, 0.0) + GATE_MAX_BASE + GATE_MAX_PER_LEVEL * n


# BOSSES: sized to your squad when they show up.
# boss_seconds = how long it takes to kill with perfect aim; boss_drain_pct = share of your
# squad it eats per second while it's on top of you.
func boss_seconds(n: int) -> float:
	if n <= 3:
		return 3.0 + n
	return min(5.0 + 0.15 * n, 13.0)


func boss_drain_pct(n: int) -> float:
	return min(0.045 + 0.0012 * n, 0.1)


func crowd_mult(n: int) -> float:
	return EASE[n - 1] if n <= EASE.size() else 1.0


func zombie_hp_mult(n: int) -> float:
	if n <= 3:
		return 1.0
	var k := float(n - 1)
	return 1.0 + HP_LINEAR * k + HP_SQUARE * k * k


func boss_hp_mult(n: int) -> float:
	var k := float(n - 1)
	var m := 1.0 + BOSS_LINEAR * k + BOSS_SQUARE * k * k
	return m * (0.5 if n <= 3 else 1.0)


func color(hex: String) -> Color:
	return Color.html(hex)


func upgrade_cost(id: String, lvl: int) -> int:
	var u: Dictionary = UPGRADES[id]
	return int(round(u.base_cost * pow(u.growth, lvl)))


func upgrade_value(id: String) -> float:
	return UPGRADES[id].per_level * Save.upgrade_level(id)
