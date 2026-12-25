-- Studio's side of the parity check, in one call instead of one a museum. Run it in Edit mode (the command bar,
-- or execute_luau with a timeout of 600 s), save what it returns in a file, and compare with the browser's:
--   node tools/level-viewer/check_all.mjs port studio=<that file>
-- It runs the museum code as it is now: Edit keeps a module as it was first required, so this requires a copy.
local MUSEUMS = { { 1, 15 }, { 2, 15 }, { 3, 15 }, { 7, 30 } } -- seed, rooms: the ones check_all compares

local Museum = game:GetService("ServerStorage").Source.Museum
local copy = Museum:Clone()
copy.Name = "MuseumFresh"
copy.Parent = Museum.Parent
local started = os.clock()
local ok, lines = pcall(function()
	local Fingerprint = require(copy.Fingerprint)
	local made = {}
	for _, museum in MUSEUMS do
		table.insert(made, Fingerprint.Line(museum[1], museum[2]))
	end
	return table.concat(made, "\n")
end)
copy:Destroy()
if not ok then
	error(lines)
end
return `{lines}\n-- {#MUSEUMS} museums in {math.round(os.clock() - started)} s`
