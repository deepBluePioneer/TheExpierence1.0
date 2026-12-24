--!strict
--[[
	Builder: a generated museum (Museum.Generate) as parts, one Model per space,
	tagged so that the game's own systems pick it up. GENERATION_RULES.md in
	tools/level-viewer says what is where; "In Roblox" there, what differs.

	  Builder.Build(layout, parent) -> number   its parts; long: run it in Pace.Run
	Each space's Model has the space's name, the tag GridRoom and the attributes
	Kind ("Room" or "Corridor"), RoomMin and RoomMax (its box, floor to ceiling).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Doors = require(script.Doors)
local Dressing = require(script.Dressing)
local Fittings = require(script.Fittings)
local Pace = require(script.Parent.Pace)
local Shell = require(script.Shell)
local Tags = require(ReplicatedStorage.Source.Tags)

local Builder = {}

function Builder.Build(L: any, parent: Instance): number
	local T = L.tile
	local rooms: { [string]: Model } = {}
	for _, space in L.spaces do
		local model = Instance.new("Model")
		model.Name = space.name
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		model:SetAttribute("Kind", space.kind)
		model:SetAttribute("RoomMin", Vector3.new(space.box[1] * T, space.floor, space.box[3] * T))
		model:SetAttribute("RoomMax", Vector3.new(space.box[2] * T, space.top, space.box[4] * T))
		rooms[space.name] = model
	end
	local function room(name: string): Instance
		return rooms[name]
	end
	Shell.Build(L, room)
	Fittings.Build(L, room)
	Dressing.Build(L, room)
	Doors.Build(L, room)
	local count = 0
	for _, space in L.spaces do
		local model = rooms[space.name]
		for _, d in model:GetDescendants() do
			count += if d:IsA("BasePart") then 1 else 0
		end
		CollectionService:AddTag(model, Tags.GridRoom)
		model.Parent = parent
		Pace.Rest()
	end
	return count
end

return Builder
