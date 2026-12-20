--!strict
-- RoomName (pure): a room's model name as players read it ("HallOfFossils" -> "Hall of Fossils").
return function(name: string): string
	local spaced = name:gsub("(%l)(%u)", "%1 %2"):gsub(" Of ", " of "):gsub("^Arms Armour$", "Arms & Armour")
	return spaced
end
