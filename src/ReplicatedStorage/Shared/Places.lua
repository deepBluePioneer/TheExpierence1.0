--!strict
--[[
	Places: every place in the experience.

	The root place is always the "Hub Place"; story places are "Chapter: 1",
	"Chapter: 2", ... Keys double as folder names: the Knit runtimes load the
	top level of ServerServices / ClientControllers in every place, plus only
	the folder named after the current place's key (ServerServices/Hub,
	ServerServices/Chapter1, ...).

	Folders: extra folders a place also loads, shared with other places
	(ServerServices/Monster runs in Chapter 1 and the proving grounds). Any
	name listed here is a place folder too: it loads only where it's listed.

	Add a place: create it in Studio (Asset Manager -> Places In Experience ->
	right-click -> Add New Place), name it "Chapter: N", then add a row here.
]]

export type Place = { Key: string, Id: number, Name: string, Folders: { string }? }

local LIST: { Place } = {
	{ Key = "Hub", Id = 112004885713885, Name = "Hub" },
	{ Key = "Chapter1", Id = 84647884556204, Name = "Chapter: 1", Folders = { "Monster" } },
	-- Test place for the ball monster's navigation (no museum, just an obstacle arena).
	{ Key = "ProvingGrounds", Id = 75526417335888, Name = "BallMonsterProovingGrounds", Folders = { "Monster" } },
	-- Workshop place: every sound on a stand, to balance, replace and fine tune (SoundMixService).
	{ Key = "SoundMix", Id = 85022183765230, Name = "SoundMix" },
	-- Staging place: every model on the baseplate, normalised and published as group packages.
	{ Key = "Assets", Id = 97202989901264, Name = "Assets" },
}

local byKey: { [string]: Place } = {}
local byId: { [number]: Place } = {}
local sharedFolders: { [string]: boolean } = {}
for _, place in LIST do
	if place.Folders then
		table.freeze(place.Folders)
		for _, folder in place.Folders do
			sharedFolders[folder] = true
		end
	end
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

-- True if this folder name is reserved for some places' services/controllers
-- (a place key, or a shared folder some place lists in Folders).
function Places.IsPlaceFolder(name: string): boolean
	return byKey[name] ~= nil or sharedFolders[name] == true
end

-- True if the place this is running in loads this place folder: its own key,
-- or one of its Folders.
function Places.LoadsFolder(name: string): boolean
	local current = Places.Current()
	if current == nil then
		return false
	end
	if name == current then
		return true
	end
	local folders = byKey[current].Folders
	return folders ~= nil and table.find(folders, name) ~= nil
end

return table.freeze(Places)
