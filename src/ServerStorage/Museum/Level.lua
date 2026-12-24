--!strict
--[[
	Level: a generated museum as the place's level (LevelConfig.Builder =
	"Generated"; LevelService calls it when the server starts).

	  Level.Build(seed, rooms, backup?) -> Promise<report>
	    Makes the museum and puts it in Workspace.Level, in place of what is there
	    (GridLevel.Replace: backup keeps a hand-made one). seed 0: a new one. Spread
	    over frames, so the server stays awake. The folder has Seed and Rooms.
	  Level.Made   the last one's layout (Museum.Generate)

	Studio's preview, from the command bar:
	  require(game.ServerStorage.Source.Museum.Level).Build(0, 15, true):andThen(print)
]]

local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Artworks = require(script.Parent.Artworks)
local Builder = require(script.Parent.Builder)
local GridLevel = require(ServerStorage.Source.GridLevel.GridLevel)
local Museum = require(script.Parent.Museum)
local Pace = require(script.Parent.Pace)

local BUSY = 0.05 -- seconds of work a frame
local MARGIN = 40 -- studs of baseplate round it
local SEEDS = 999999

local Level = { Made = nil :: any }

-- The baseplate under the lowest floor, and as wide as the museum.
local function fitBaseplate(L: any)
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if not (baseplate and baseplate:IsA("BasePart")) then
		return
	end
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, s in L.spaces do
		local a = Vector3.new(s.box[1] * L.tile, s.floor, s.box[3] * L.tile)
		low, high = low:Min(a), high:Max(Vector3.new(s.box[2] * L.tile, s.floor, s.box[4] * L.tile))
	end
	baseplate.Size = Vector3.new(high.X - low.X + 2 * MARGIN, baseplate.Size.Y, high.Z - low.Z + 2 * MARGIN)
	baseplate.CFrame = CFrame.new((low.X + high.X) / 2, low.Y - 1.05 - baseplate.Size.Y / 2, (low.Z + high.Z) / 2)
end

function Level.Build(seed: number, rooms: number, backup: boolean?): any
	local number = if seed == 0 then Random.new():NextInteger(1, SEEDS) else seed
	local started = os.clock()
	return Pace.Run(function()
		local L = Museum.Generate(number, rooms, Artworks)
		local made = os.clock() - started
		local folder = GridLevel.Replace(backup == true)
		folder:SetAttribute("Seed", number)
		folder:SetAttribute("Rooms", rooms)
		local parts = Builder.Build(L, folder)
		Level.Made = L
		folder.Parent = Workspace
		fitBaseplate(L)
		if RunService:IsRunning() then
			local ground = Workspace:FindFirstChild("Baseplate")
			if ground and ground:IsA("BasePart") then
				ground.CanCollide, ground.CanQuery = false, false -- only to look at: nobody walks or searches out there
			end
			for _, spawn in Workspace:GetChildren() do -- the empty place's own: everyone starts in the lift
				if spawn:IsA("SpawnLocation") then
					spawn.Enabled = false
				end
			end
		end
		local report = {
			string.format(
				"Museum %d, %d rooms: %d spaces, %d paintings, %d locked rooms, %d parts",
				number,
				rooms,
				#L.spaces,
				#L.hung,
				#L.locks,
				parts
			),
			string.format("made in %.1f s, built in %.1f s", made, os.clock() - started - made),
		}
		for _, list in { L.problems, L.warnings } do
			for _, line in list do
				table.insert(report, tostring(line))
			end
		end
		return table.concat(report, "\n")
	end, BUSY)
end

return Level
