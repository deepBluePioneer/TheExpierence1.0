--!strict
--[[
	Places: every place in the experience.

	The root place is always the "Hub Place"; story places are "Chapter: 1",
	"Chapter: 2", ... Keys double as folder names: the Knit runtimes load the
	top level of ServerServices / ClientControllers in every place, plus only
	the folder named after the current place's key (ServerServices/Hub,
	ServerServices/Chapter1, ...).

	Add a place: create it in Studio (Asset Manager -> Places In Experience ->
	right-click -> Add New Place), name it "Chapter: N", then add a row here.
]]

export type Place = { Key: string, Id: number, Name: string }

local LIST: { Place } = {
	{ Key = "Hub", Id = 121763571227638, Name = "Hub Place" },
	{ Key = "Chapter1", Id = 75348458597654, Name = "Chapter: 1" },
}

local byKey: { [string]: Place } = {}
local byId: { [number]: Place } = {}
for _, place in LIST do
	table.freeze(place)
	byKey[place.Key] = place
	byId[place.Id] = place
end

local Places = {}

Places.List = table.freeze(LIST)
Places.Hub = "Hub"

-- The place with this key, or nil.
function Places.Get(key: string): Place?
	return byKey[key]
end

-- The key of a place id ("Hub", "Chapter1", ...), or nil if it isn't one of ours.
function Places.KeyOf(placeId: number): string?
	local place = byId[placeId]
	return if place then place.Key else nil
end

-- The key of the place this server/client is running in, or nil (e.g. a local .rbxl file).
function Places.Current(): string?
	return Places.KeyOf(game.PlaceId)
end

-- True if this folder name is reserved for one place's services/controllers.
function Places.IsPlaceFolder(name: string): boolean
	return byKey[name] ~= nil
end

return table.freeze(Places)
