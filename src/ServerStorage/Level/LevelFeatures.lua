--!strict
--[[
	LevelFeatures: parts of the level that can be switched off without
	deleting their code (LevelBuilder reads these on every build, in Studio
	and on each server start).

	  HidingSpots  the cabinets and crawlspaces (SECTIONS.HidingSpots). Off: none
	               are built; HidingService / HidingController find no spots.
	  GoldNooks    gold bars in nooks behind some paintings (SECTIONS.Paintings
	               and SECTIONS.Art). Off: no nooks are cut and every painting
	               just hangs on the wall. The random layout is the same either
	               way, so switching back on puts them where they were.

	Both are off for now (saved for later).
]]
return table.freeze({
	HidingSpots = false,
	GoldNooks = false,
})
