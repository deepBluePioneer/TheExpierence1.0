--!strict
--[[
	LevelFeatures: parts of the level that can be switched off without
	deleting their code (LevelBuilder reads these on every build, in Studio
	and on each server start).

	  HidingSpots  the cabinets and crawlspaces (SECTIONS.HidingSpots). Off: none
	               are built; HidingService / HidingController find no spots.

	Off for now (saved for later).
]]
return table.freeze({
	HidingSpots = false,
})
