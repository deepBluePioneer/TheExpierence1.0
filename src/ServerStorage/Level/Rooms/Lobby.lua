--!strict
--[[
	The Lobby: the landmark island in the middle, benches against the north and
	south walls, vases and a cat on plinths in the corners, paintings either side
	of every door. The lifts are in its south wall (section Elevator). Its three
	other doors are locked: the blue key is hidden behind one of its paintings
	(KeyService), and the note on the front desk shows which. The west and east
	doors also unbolt from the far side.

	A room module: what stands in this room, in the room's own studs: x from
	its west wall face, z from its north wall face, y up from its floor.
	LevelBuilder's Rooms pass places it in the room's grid shell (MuseumPlan,
	Shell), so the room can move or resize in the plan without this file
	changing. Fields, all optional:
	  kicker      the second line on its plaques
	  daisColor   its daises' colour
	  exhibits    Exhibit rows (kind dais | plinth | case, prop, x, z, h, facing, base?, max?)
	  hangings    craft hung from the ceiling on cables
	  paintings   { side, at }: a painting on that wall's face, `at` along it
	  cabinets    { x, z, dir }: a hiding cabinet backing onto wall `dir`
	  crawls      { x, z, dir }: a crawlspace table, its open side toward `dir`
	  doors       a door in one of the room's plan doorways ({ id, label, side,
	              style, slideSign?, buttonSide? }) or in a wall of its own
	              ({ id, label, x, z, along = "X" | "Z", width, ... })
	  cameras, docks, arena   security cameras (parked: SECURITY_ENABLED)
	  build(room) anything else (see the Rooms pass for what `room` offers)
]]

local Tags = require(game:GetService("ReplicatedStorage").Source.Tags)

return function(L: any)
	local N, S, E, W, toward = L.N, L.S, L.E, L.W, L.toward
	local _ = { N, S, E, W, toward }
	return {
		paintings = {
			{ "N", 18 },
			{ "N", 62 },
			{ "S", 18 },
			{ "S", 62 },
			{ "W", 18 },
			{ "W", 62 },
			{ "E", 18 },
			{ "E", 62 },
		},
		cabinets = { { 28, 10, "N" }, { 54, 70, "S" } }, -- 13 either side of the N and S doors, clear of the paintings
		crawls = { { 18, 24, "E" }, { 62, 56, "W" } },
		doors = {
			{ id = "FrontNorth", label = "Great Court", side = "N", style = "Lift", buttonSide = -1, key = "Blue" },
			{ id = "FrontWest", label = "West hall", side = "W", style = "Lift", buttonSide = 1, key = "Orange", bolt = true },
			{ id = "FrontEast", label = "East hall", side = "E", style = "Lift", buttonSide = 1, key = "Green", bolt = true },
		},
		build = function(room: any)
			room.template("LevelObjects", "LobbyIsland", 40, 40)
			for _, x in { 12, 68 } do
				room.template("LevelObjects", "LobbyBench", x, 2.5, toward(x, 2.5, x, 40))
				room.template("LevelObjects", "LobbyBench", x, 77.5, toward(x, 77.5, x, 40))
			end
			-- The note on the front desk, facing the elevator: where the blue key is.
			local at = CFrame.lookAt(Vector3.new(36.6, 5, 48.3), Vector3.new(36.6, 5, 60)) * CFrame.Angles(math.rad(8), 0, 0)
			local note = room.part("KeyNote", Vector3.new(2.3, 2.5, 0.1), at, Color3.fromRGB(236, 228, 208), Enum.Material.SmoothPlastic)
			note:SetAttribute("KeyId", "Blue")
			note.CanCollide = false
			local photo = room.part("Photo", Vector3.new(1.9, 1.9, 0.05), at * CFrame.new(0, 0.05, -0.06), Color3.fromRGB(40, 36, 30), Enum.Material.SmoothPlastic)
			photo.CanCollide = false
			photo.Parent = note
			local prompt = room.part("PromptLocation", Vector3.one * 0.5, at * CFrame.new(0, 0, -0.8), Color3.new(1, 1, 1))
			prompt.Transparency = 1
			prompt.CanCollide = false
			prompt.CanQuery = false
			prompt.Parent = note
			prompt:SetAttribute("ActionText", "Look closer")
			prompt:SetAttribute("ObjectText", "Note")
			note:AddTag((Tags :: any).KeyNote or "KeyNote")
			-- Corners, clear of the doors and the benches, facing the island.
			local pieces = room.group("LobbyPieces")
			pieces.plinth(5, 8, 3, "Vase_Tall", 3, toward(5, 8, 40, 40))
			pieces.plinth(75, 8, 3, "Vase_Chinese", 2.6, toward(75, 8, 40, 40))
			pieces.plinth(5, 72, 3, "Statue_Cat", 2.6, toward(5, 72, 40, 40))
			pieces.plinth(75, 72, 3, "Vase_Tall", 3, toward(75, 72, 40, 40))
		end,
	}
end
