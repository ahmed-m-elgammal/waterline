extends RefCounted
## How much water a room opens with, and how many channels it asks for, is one table and one reader.
##
## `inflow_rows` in the session rule is canonical: a list of rows keyed by how many repairs the town has
## already committed in this room, ascending, the last row clamping. The sim plays it and nothing else
## decides what a room opens with.
##
## This exists because the same curve was authored three times and they drifted: the sim read the table,
## the replay harness read `water.initial` and subtracted 0.35 a repair (0.30 where the table says 0.65),
## and WorldState defaulted an unset room to 1.0. A harness that opens a room drier than the game does
## measures a different game. Both now call this.

## The row for a town this many repairs behind: the greatest row at or below it, the last row clamping.
static func row_for(rules: Dictionary, repairs_behind: int) -> Dictionary:
	var rows: Array = rules.get("inflow_rows", [])
	if rows.is_empty():
		return {"start_water": 1.0, "channels_needed": 1}
	var chosen: Dictionary = rows[0]
	for r in rows:
		if int((r as Dictionary).get("repairs", 0)) <= repairs_behind:
			chosen = r
	return chosen

## What the room opens with, in the units the sim sets water in.
static func opening_water(rules: Dictionary, repairs_behind: int) -> float:
	return float(row_for(rules, repairs_behind).get("start_water", 1.0))

## What the town's history asks of the next pair, before the room's own geometry caps it.
static func channels_needed(rules: Dictionary, repairs_behind: int) -> int:
	return int(row_for(rules, repairs_behind).get("channels_needed", 1))
