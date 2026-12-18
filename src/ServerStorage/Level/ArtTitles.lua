--!strict
--[[
	ArtTitles: every painting in the level gets a plaque with a title no other
	painting has. The catalog has fewer works than the walls have frames, so a
	work that is already hanging somewhere is shown as a made-up companion piece
	("Workshop of <artist>") with an invented title. Deterministic: the same build
	always gives the same titles. LevelBuilder calls Reset at the start of the
	Paintings section, then Unique for every frame it hangs.
]]

export type Shown = { Title: string, Artist: string, Date: string }

local ArtTitles = {}

local used: { [string]: boolean } = {}
local counter = 0

local OPENERS = {
	"Study of", "Evening with", "Portrait of", "Memory of", "Sketch for", "Light on",
	"Afternoon at", "Return to", "Winter by", "The Road to", "Rain over", "Silence at",
	"View from", "Dusk upon", "Nocturne with", "Morning at", "Letter from", "Dream of",
}
local SUBJECTS = {
	"a Stranger", "the Old Mill", "the Harbour", "a Widow", "the Orchard", "the Abbey",
	"a Lantern", "the Marsh", "the Northern Gate", "a Sleeping Child", "the Lighthouse",
	"the Empty Chair", "Two Sisters", "the Quiet House", "the Bell Tower", "a Locked Door",
	"the River Bend", "the Last Guest", "the Garden Wall", "a Pale Rider", "the Market",
	"the Ferryman", "the Long Corridor", "a Blue Vase", "the Night Watch", "the Hollow Oak",
	"the Curator", "a Drowned Bell", "the Glass House", "the Vanished Bride",
}

-- Readable keys: titles differ by more than case or spacing.
local function key(title: string): string
	return string.lower((string.gsub(title, "%s+", " ")))
end

function ArtTitles.Reset()
	table.clear(used)
	counter = 0
end

-- Marks a title as taken without changing it (a frame that already hangs).
function ArtTitles.Claim(title: string)
	used[key(title)] = true
end

-- The title, artist and date to show for one more frame of `title`.
function ArtTitles.Unique(title: string, artist: string, date: string): Shown
	if title ~= "" and not used[key(title)] then
		used[key(title)] = true
		return { Title = title, Artist = artist, Date = date }
	end
	local credit = if artist ~= "" then "Workshop of " .. artist else "Unknown artist"
	while true do
		counter += 1
		-- Walk every cell of the opener x subject grid once, skewed so neighbours differ.
		local i = counter - 1
		local o = i % #OPENERS
		local opener = OPENERS[o + 1]
		local subject = SUBJECTS[(i // #OPENERS + o * 7) % #SUBJECTS + 1]
		local made = opener .. " " .. subject
		if counter > #OPENERS * #SUBJECTS then
			made ..= " No. " .. tostring(counter)
		end
		if not used[key(made)] then
			used[key(made)] = true
			return { Title = made, Artist = credit, Date = "" }
		end
	end
end

return ArtTitles
