extends Node
## Autoload "Game": money (lire), inventory, and the item catalogue every shop sells from.
## Combat is not built yet, so weapons are just owned items for now.

signal changed
signal toast(text: String)

var money := 0
var inventory: Dictionary = {"knife": 1}   # item id -> count (weapons, consumables)
var ammo := {"pistol": 0, "rifle": 0, "shell": 0}      # loose rounds
var kills := 0
var health := 100.0
var armor := 0.0
var flags: Dictionary = {}       # one-off things ("took_supplies", ...)

const ITEMS := {
	# weapons (not yet usable)
	"knife": {"name": "Combat knife", "price": 25, "kind": "weapon", "desc": "Quiet, close range."},
	"beretta": {"name": "Beretta M34 pistol", "price": 120, "kind": "weapon", "desc": "Reliable sidearm. Takes pistol ammo."},
	"carcano": {"name": "Carcano M91 rifle", "price": 260, "kind": "weapon", "desc": "Bolt-action. Slow, but it hits hard."},
	"sten": {"name": "Sten submachine gun", "price": 380, "kind": "weapon", "desc": "Partisan favourite. Loud and fast."},
	"luger": {"name": "Luger P08 pistol", "price": 150, "kind": "weapon", "desc": "German sidearm. Hits a little harder than the Beretta."},
	"lupara": {"name": "Lupara shotgun", "price": 210, "kind": "weapon", "desc": "Sawn-off double barrel. Brutal up close. Uses shells."},
	"thompson": {"name": "Thompson M1A1", "price": 540, "kind": "weapon", "desc": "American SMG: fast, accurate, heavy hitting. Pistol ammo."},
	"garand": {"name": "M1 Garand", "price": 470, "kind": "weapon", "desc": "Semi-automatic rifle. Rifle ammo."},
	"kar98": {"name": "Kar98k rifle", "price": 230, "kind": "weapon", "desc": "German bolt-action. Rifle ammo."},
	"mp40": {"name": "MP 40", "price": 320, "kind": "weapon", "desc": "German SMG. Pistol ammo."},
	"molotov": {"name": "Molotov cocktail", "price": 40, "kind": "throwable", "desc": "Fire. Good against tanks and crowds."},
	"ammo_pistol": {"name": "Pistol ammo (box)", "price": 20, "kind": "ammo", "desc": "24 rounds."},
	"ammo_rifle": {"name": "Rifle ammo (box)", "price": 35, "kind": "ammo", "desc": "15 rounds."},
	"ammo_shell": {"name": "Shotgun shells (box)", "price": 25, "kind": "ammo", "desc": "12 shells."},
	# tools
	"crowbar": {"name": "Crowbar", "price": 45, "kind": "tool", "desc": "F on a crate: better loot. F on a locked hatch: forces it (loud)."},
	"lockpick": {"name": "Lockpick set", "price": 60, "kind": "tool", "desc": "F on a locked hatch: silent entry."},
	"rope": {"name": "Rope (one throw)", "price": 30, "kind": "tool", "desc": "F at a wall: hooks a climbable rope up to a flat roof."},
	# supplies
	"bread": {"name": "Bread", "price": 6, "kind": "food", "desc": "Restores a little health."},
	"wine": {"name": "Chianti", "price": 12, "kind": "food", "desc": "Steadies the nerves."},
	"cheese": {"name": "Pecorino", "price": 9, "kind": "food", "desc": "Restores health."},
	"bandage": {"name": "Bandage", "price": 15, "kind": "medical", "desc": "Stops bleeding."},
	"elmetto": {"name": "Helmet + vest", "price": 70, "kind": "armor", "desc": "+50 armour. Absorbs damage before health."},
	"tonic": {"name": "Tonic", "price": 28, "kind": "medical", "desc": "Restores a lot of health."},
}

const SHOPS := {
	"armeria": {"title": "Armeria", "greeting": "Quiet voices. Cash only. What do you need?",
		"buys": true,
		"items": ["beretta", "luger", "ammo_pistol", "carcano", "garand", "kar98", "ammo_rifle", "sten", "thompson", "mp40", "lupara", "ammo_shell", "molotov", "elmetto"]},
	"ferramenta": {"title": "Ferramenta (hardware)", "greeting": "Tools for honest work. Mostly.",
		"items": ["crowbar", "lockpick", "rope", "knife", "molotov"]},
	"panetteria": {"title": "Panetteria (bakery)", "greeting": "Fresh this morning. Don't ask how.",
		"items": ["bread", "cheese", "wine"]},
	"farmacia": {"title": "Farmacia", "greeting": "Medicine is scarce. Prices are what they are.",
		"items": ["bandage", "tonic", "bread", "elmetto"]},
}


func add_money(n: int) -> void:
	money += n
	changed.emit()


## What the armeria pays for a weapon you hand over (40% of the list price; never the knife).
func sell_price(id: String) -> int:
	if id == "knife" or not ITEMS.has(id) or String(ITEMS[id]["kind"]) != "weapon":
		return 0
	return int(int(ITEMS[id]["price"]) * 0.4)


func sell(id: String) -> String:
	var p := sell_price(id)
	if p <= 0 or count(id) <= 0:
		return "Nothing to sell."
	take(id)
	add_money(p)
	return "Sold %s for %d lire." % [item_name(id), p]


## Heal amounts for consumables (used with Q).
const HEAL := {"bread": 15.0, "cheese": 20.0, "wine": 10.0, "bandage": 35.0, "tonic": 75.0}


func add_item(id: String, n: int = 1) -> void:
	if id.begins_with("ammo_"):
		var kind := id.trim_prefix("ammo_")
		ammo[kind] = int(ammo.get(kind, 0)) + n * int(Weapons.BOX_ROUNDS.get(kind, 20))
	elif id == "elmetto":
		armor = minf(100.0, armor + 50.0 * n)
	else:
		inventory[id] = int(inventory.get(id, 0)) + n
	changed.emit()


func take(id: String) -> bool:
	if count(id) <= 0:
		return false
	inventory[id] = count(id) - 1
	if inventory[id] <= 0:
		inventory.erase(id)
	changed.emit()
	return true


func count(id: String) -> int:
	return int(inventory.get(id, 0))


## Buy one of `id`. Returns a message for the toast.
func buy(id: String) -> String:
	if not ITEMS.has(id):
		return "Unknown item."
	var it: Dictionary = ITEMS[id]
	var price: int = it["price"]
	if money < price:
		return "Not enough lire (%d needed)." % price
	money -= price
	add_item(id)
	return "Bought %s." % String(it["name"])


func item_name(id: String) -> String:
	return String(ITEMS[id]["name"]) if ITEMS.has(id) else id


func say(text: String) -> void:
	toast.emit(text)


func summary() -> String:
	var parts: Array[String] = []
	for id in inventory:
		if Weapons.DATA.has(String(id)):
			continue
		var c: int = inventory[id]
		parts.append("%s%s" % [item_name(String(id)), (" x%d" % c) if c > 1 else ""])
	if parts.is_empty():
		return ""
	return "Q to use:  " + ", ".join(parts)
