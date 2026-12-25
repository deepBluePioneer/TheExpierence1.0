--!strict
--[[
	MapConfig: the Map tool and its minimap (MapService, MapController).

	The plan it shows is Shared/MapPlan, made from the museum's layout. Sliders:
	the numbers the debug window's "Map" section can change live, each
	{ name, least, most, step }.
]]

return table.freeze({
	ToolName = "Map",
	Rate = 5, -- times a second the server says where everyone is, while someone holds a map

	-- The sheet in the hand (a stand-in: plain paper with a darker fold)
	Sheet = table.freeze({ 1.3, 0.03, 0.9 }), -- studs wide, thick, long
	Grip = CFrame.new(0, 0, 0.3), -- where the hand holds it: its near edge

	-- On screen
	Width = 0.45, -- share of the screen's width it may take...
	High = 0.5, -- ...and of its height: it is as big as fits both
	Margin = 16, -- pixels from the screen's right and bottom edges
	TouchLift = 170, -- pixels higher on a touch screen, over the jump button
	Pad = 6, -- pixels of paper round the plan
	Paper = 0.15, -- how see-through the paper behind the plan is (0 solid, 1 gone)
	You = 18, -- pixels: your arrow
	NameLeast = 7, -- pixels: the smallest a room's name is written...
	NameMost = 14, -- ...and the largest
	Other = 10, -- pixels: another player's dot
	Ease = 12, -- how quickly a dot comes to where its player is (times a second)
	Pixels = 4, -- most pixels a floor tile gets in the picture (it is drawn once per museum)

	-- Colours, 0 to 255
	PaperColor = table.freeze({ 226, 214, 184 }),
	Room = table.freeze({ 196, 178, 138 }),
	Corridor = table.freeze({ 170, 156, 126 }),
	Stairs = table.freeze({ 140, 126, 98 }),
	Wall = table.freeze({ 58, 46, 34 }),
	YouColor = table.freeze({ 190, 40, 30 }),

	Sliders = table.freeze({
		table.freeze({ "Width", 0.1, 0.8, 0.01 }),
		table.freeze({ "High", 0.1, 0.8, 0.01 }),
		table.freeze({ "Margin", 0, 120, 1 }),
		table.freeze({ "TouchLift", 0, 400, 5 }),
		table.freeze({ "Pad", 0, 30, 1 }),
		table.freeze({ "Paper", 0, 1, 0.05 }),
		table.freeze({ "You", 6, 48, 1 }),
		table.freeze({ "Other", 4, 32, 1 }),
		table.freeze({ "NameLeast", 5, 20, 1 }),
		table.freeze({ "NameMost", 5, 30, 1 }),
		table.freeze({ "Ease", 1, 40, 1 }),
		table.freeze({ "Pixels", 1, 8, 1 }),
		table.freeze({ "Rate", 1, 20, 1 }),
	}),
})
