extends Node
## The campaign: cities on the world map, contracts, difficulty and zombie mutations.
## Every city is a contract: clear all its districts (the last one has the boss) to liberate it.

# ---------------- DIFFICULTY ----------------
# reward = payout multiplier. hp / crowd = zombie toughness and numbers.
# adapt = how much zombies "evolve" to match YOUR upgrades (0 = not at all, 1 = fully).
# Upgrades always help, but on Hard the zombies keep up a lot more.
const DIFFS := [
	{"name": "EASY",   "reward": 1.0, "hp": 0.72, "crowd": 0.8,  "adapt": 0.1,  "extra_mutations": 0, "color": "51cf66"},
	{"name": "MEDIUM", "reward": 1.8, "hp": 0.95, "crowd": 0.95, "adapt": 0.3,  "extra_mutations": 0, "color": "fcc419"},
	{"name": "HARD",   "reward": 3.2, "hp": 1.2,  "crowd": 1.15, "adapt": 0.6,  "extra_mutations": 1, "color": "ff6b6b"},
]

# ---------------- MUTATIONS ----------------
# The zombies in each city have evolved differently.
const MUTATIONS := {
	"armored":   {"name": "ARMORED",   "desc": "Tougher hides",        "hp": 1.2},
	"sprinters": {"name": "SPRINTERS", "desc": "Fast runners everywhere", "speed": 1.2, "runners": 0.4},
	"swarm":     {"name": "SWARM",     "desc": "Huge hordes, weaker bodies", "crowd": 1.25, "hp": 0.88},
	"bloated":   {"name": "BLOATED",   "desc": "Brutes in every wave", "brutes": true},
	"alpha":     {"name": "ALPHA",     "desc": "The boss is enraged",  "boss": 1.4, "summon": 1.6},
}
const MUTATION_ORDER := ["armored", "sprinters", "swarm", "bloated", "alpha"]

# ---------------- CITIES ----------------
# x, y = position on the map (0..1, bottom of the map is where you start).
# base = difficulty of the first district. Neighbors unlock when a city is liberated.
const CITIES := [
	{"id": "port_haven",   "name": "PORT HAVEN",    "region": "THE COAST",  "x": 0.30, "y": 0.95, "base": 1,  "districts": 2, "mutation": "",          "next": ["saltmarsh", "bayview"]},
	{"id": "saltmarsh",    "name": "SALTMARSH",     "region": "THE COAST",  "x": 0.68, "y": 0.89, "base": 3,  "districts": 2, "mutation": "swarm",     "next": ["cedar_falls"]},
	{"id": "bayview",      "name": "BAYVIEW",       "region": "THE COAST",  "x": 0.18, "y": 0.82, "base": 4,  "districts": 3, "mutation": "sprinters", "next": ["cedar_falls", "gull_rock"]},
	{"id": "cedar_falls",  "name": "CEDAR FALLS",   "region": "THE COAST",  "x": 0.55, "y": 0.76, "base": 6,  "districts": 3, "mutation": "armored",   "next": ["ironwood"]},
	{"id": "gull_rock",    "name": "GULL ROCK",     "region": "THE COAST",  "x": 0.22, "y": 0.68, "base": 8,  "districts": 3, "mutation": "alpha",     "next": ["ironwood", "dustbowl"]},
	{"id": "ironwood",     "name": "IRONWOOD",      "region": "HEARTLAND",  "x": 0.62, "y": 0.60, "base": 11, "districts": 3, "mutation": "bloated",   "next": ["millbrook", "grainview"]},
	{"id": "dustbowl",     "name": "DUSTBOWL",      "region": "HEARTLAND",  "x": 0.25, "y": 0.54, "base": 13, "districts": 3, "mutation": "sprinters", "next": ["millbrook"]},
	{"id": "millbrook",    "name": "MILLBROOK",     "region": "HEARTLAND",  "x": 0.45, "y": 0.47, "base": 16, "districts": 3, "mutation": "swarm",     "next": ["redrock"]},
	{"id": "grainview",    "name": "GRAINVIEW",     "region": "HEARTLAND",  "x": 0.78, "y": 0.45, "base": 18, "districts": 3, "mutation": "armored",   "next": ["redrock"]},
	{"id": "redrock",      "name": "REDROCK",       "region": "HEARTLAND",  "x": 0.58, "y": 0.36, "base": 21, "districts": 4, "mutation": "alpha",     "next": ["frostgate", "hollow_ridge"]},
	{"id": "frostgate",    "name": "FROSTGATE",     "region": "THE NORTH",  "x": 0.28, "y": 0.29, "base": 25, "districts": 4, "mutation": "armored",   "next": ["black_pine"]},
	{"id": "hollow_ridge", "name": "HOLLOW RIDGE",  "region": "THE NORTH",  "x": 0.78, "y": 0.25, "base": 28, "districts": 4, "mutation": "bloated",   "next": ["black_pine", "glacier_city"]},
	{"id": "black_pine",   "name": "BLACK PINE",    "region": "THE NORTH",  "x": 0.45, "y": 0.18, "base": 32, "districts": 4, "mutation": "sprinters", "next": ["ground_zero"]},
	{"id": "glacier_city", "name": "GLACIER CITY",  "region": "THE NORTH",  "x": 0.72, "y": 0.11, "base": 36, "districts": 4, "mutation": "swarm",     "next": ["ground_zero"]},
	{"id": "ground_zero",  "name": "GROUND ZERO",   "region": "THE HIVE",   "x": 0.42, "y": 0.04, "base": 42, "districts": 5, "mutation": "alpha",     "next": []},
]


func city(id: String) -> Dictionary:
	for c in CITIES:
		if c.id == id:
			return c
	return {}


func best(id: String) -> int:
	## -1 = never cleared, 0/1/2 = best difficulty cleared
	return int(Save.data.campaign.cleared.get(id, -1))


func is_liberated(id: String) -> bool:
	return best(id) >= 0


func is_unlocked(id: String) -> bool:
	if id == CITIES[0].id or is_liberated(id):
		return true
	for c in CITIES:
		if id in c.next and is_liberated(c.id):
			return true
	return false


func liberated_count() -> int:
	var n := 0
	for c in CITIES:
		if is_liberated(c.id):
			n += 1
	return n


## Mutations active in a city at a difficulty.
func mutations(c: Dictionary, diff: int) -> Array:
	var out := []
	if diff >= 1 and c.mutation != "":
		out.append(c.mutation)
	if DIFFS[diff].extra_mutations > 0:
		# hard adds a second, different mutation (picked from the city so it's always the same)
		var i := (CITIES.find(c) * 2 + 1) % MUTATION_ORDER.size()
		var m: String = MUTATION_ORDER[i]
		if m == c.mutation:
			m = MUTATION_ORDER[(i + 1) % MUTATION_ORDER.size()]
		if out.is_empty() and c.mutation != "":
			out.append(c.mutation)
		out.append(m)
	return out


## Coins paid for finishing the whole contract (on top of what you pick up while playing).
func payout(c: Dictionary, diff: int) -> int:
	var base: float = (60.0 + 28.0 * c.base) * c.districts
	var p: float = base * DIFFS[diff].reward
	if best(c.id) >= diff:
		p *= 0.5  # replaying something you've already beaten at this level pays half
	return int(round(p / 5.0) * 5)


## Everything a level needs to know about the district it's in.
func level_mods(c: Dictionary, diff: int, district: int) -> Dictionary:
	var d: Dictionary = DIFFS[diff]
	var m := {
		"level": int(c.base) + district,
		"hp": d.hp, "crowd": d.crowd, "adapt": d.adapt,
		"speed": 1.0, "runners": 0.2, "brutes_every": false, "boss": 1.0, "summon": 1.0,
		"final": district == int(c.districts) - 1,
		"seed": hash(c.id) + district * 31 + diff * 977,
	}
	for key in mutations(c, diff):
		var mu: Dictionary = MUTATIONS[key]
		m.hp *= mu.get("hp", 1.0)
		m.crowd *= mu.get("crowd", 1.0)
		m.speed *= mu.get("speed", 1.0)
		m.runners = max(m.runners, mu.get("runners", 0.0))
		m.brutes_every = m.brutes_every or mu.get("brutes", false)
		m.boss *= mu.get("boss", 1.0)
		m.summon *= mu.get("summon", 1.0)
	return m


# ---------------- contract in progress ----------------

func start_contract(id: String, diff: int) -> void:
	Save.data.campaign.current = {"city": id, "diff": diff, "district": 0, "earned": 0}
	Save.save_game()


func current() -> Dictionary:
	return Save.data.campaign.get("current", {})


func in_contract() -> bool:
	return not current().is_empty()


func current_city() -> Dictionary:
	return city(current().get("city", ""))


func current_mods() -> Dictionary:
	var cur := current()
	return level_mods(city(cur.city), int(cur.diff), int(cur.district))


## Called when a district is won. Returns true if that finished the whole contract.
func district_won(coins: int) -> bool:
	var cur := current()
	cur.earned = int(cur.earned) + coins
	cur.district = int(cur.district) + 1
	var c := city(cur.city)
	if int(cur.district) >= int(c.districts):
		return true
	Save.save_game()
	return false


func finish_contract() -> int:
	var cur := current()
	var c := city(cur.city)
	var pay := payout(c, int(cur.diff))
	if int(cur.diff) > best(c.id):
		Save.data.campaign.cleared[c.id] = int(cur.diff)
	Save.data.campaign.current = {}
	Save.save_game()
	return pay


func abandon() -> void:
	Save.data.campaign.current = {}
	Save.save_game()
