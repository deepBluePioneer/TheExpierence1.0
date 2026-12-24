--!strict
--[[
	Sizes: the measures several of the museum's steps go by, in studs unless said
	otherwise.
]]

return table.freeze({
	Window = {
		width = 6,
		sill = 4.5, -- over the floor
		top = 16, -- over the floor, in a low room
		tall = 24, -- and in a high one
		least = 8, -- the lowest a window may be
		view = 120, -- nothing else of the museum may be this near outside it
	},
	Sign = {
		seen = 40, -- how far off it is read
		line = 1.5, -- a line's height
		drop = 0.5, -- the gap over the board
		thick = 0.16,
		edge = 0.12, -- its rim
		most = 2, -- names on a side
	},
	Speaker = {
		tag = "Speaker",
		floor = 5000, -- square studs of floor for each
		most = 4, -- in a room
		wide = 1.3, -- its radius
		thick = 0.54,
		drop = 1, -- from its middle down to where the sound comes from
		near = 16, -- heard in full up to here
	},
	-- A locked door's leaves.
	Leaf = {
		thick = 0.5,
		lock = 0.42, -- how far its lock stands out from the middle (inside the wall when it slides away)
		sheet = 0.035, -- half the sheet over it, inside the sign's board
		sign = 0.25, -- under the sign
	},
	-- The hole behind a painting that a key is in.
	Alcove = {
		half = 1.1, -- half its opening
		deep = 1.6, -- behind the wall
		shell = 0.2, -- its lining
		low = 4.55, -- its foot is no lower than this over the floor
		high = 7.2, -- and its middle no higher than this
		edge = 0.3, -- how far the painting reaches past it
	},
	Casing = 0.8, -- how wide a door's frame is
	DoorRoom = 1, -- from a doorway: what paintings leave to its frame
	DoorSide = 2, -- and from the middle of a doorway's wall, for a painting on a wall that meets it there
	CorniceRoom = 1.7, -- under the ceiling: what paintings leave to it
})
