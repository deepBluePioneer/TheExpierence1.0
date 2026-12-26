--!strict
--[[
	HelmetReadout: what the instruments in the helmet say, and in what colour.
	The game's (Components/HelmetHud) and the level viewer's (first_person.mjs) both ask
	here.

	  Beat(phase) -> number                 the heart's line at so much of a beat (0..1): -0.35 to 1
	  Rate(settings, near) -> number        beats a minute, with a hunter so near (0: none, 1: upon you)
	  Near(settings, studs?) -> number      0..1, that; nil: nothing hunts you
	  Trace(clock, count) -> { number }     the line across its panel: the pen goes from left to right and wipes the
	                                        old before it; clock: beats so far
	  Compass(heading) -> { { At, Text } }  heading: degrees, 0 north, 90 east. At: -1..1 across the strip; Text: "" or
	                                        a letter
	  Room(name) -> string                  the room, as RoomName has it, on the screen
	  Tone(lives, full) -> { r, g, b }      amber, orange, red
	  Alarm(clock, near) -> number          how bright the lamp is, 0..1; clock: beats so far. Dark while nothing hunts you
	  Spot(name, aspect) -> { X, Y, Wide, High }     where each of Places is on a screen of that shape, one stud ahead:
	                                        nearer the middle, and smaller, on a narrow one
	  Places, Out                           their names and where they are on a wide one; Out: studs from the eye
]]

export type Mark = { At: number, Text: string }
export type Spot = { X: number, Y: number, Wide: number, High: number }

local SPAN = 62 -- degrees to either side on the strip
local EVERY = 15
local LETTERS = table.freeze({ [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" })
local TONES = table.freeze({ { 255, 184, 96 }, { 255, 128, 52 }, { 255, 70, 48 } })
local SEEN = 2.4 -- beats across the panel
local GAP = 0.07 -- of the panel, wiped before the pen

local Readout = {}

-- Screens in metal cases on the neck ring; the lamp is on the frame. (Your right arm is before the ring's right side.)
Readout.Places = table.freeze({
	Suit = { X = -0.56, Y = -0.41, Wide = 0.36, High = 0.19 },
	Work = { X = -0.02, Y = -0.475, Wide = 0.46, High = 0.13 },
	Lamp = { X = -0.89, Y = 0.5, Wide = 0.05, High = 0.05 },
})
Readout.Out = 0.42 -- studs from the eye

local ROOM, LAMP_ROOM = 1.15, 1.5 -- screens so many times as wide as high, or wider, have them where Places says

function Readout.Spot(name: string, aspect: number): Spot
	local at = Readout.Places[name]
	if name == "Lamp" then
		return { X = at.X * math.min(1, aspect / LAMP_ROOM), Y = at.Y, Wide = at.Wide, High = at.High }
	end
	local k = math.min(1, aspect / ROOM)
	return { X = at.X * k, Y = at.Y, Wide = at.Wide * k, High = at.High * k }
end

local function bump(x: number, at: number, wide: number): number
	local d = (x - at) / wide
	return math.exp(-d * d)
end

function Readout.Beat(phase: number): number
	local x = phase % 1
	return 0.13 * bump(x, 0.2, 0.035) - 0.16 * bump(x, 0.335, 0.012) + bump(x, 0.37, 0.013) - 0.34 * bump(x, 0.405, 0.015) + 0.24 * bump(x, 0.62, 0.05)
end

function Readout.Near(settings: any, studs: number?): number
	if not studs or studs >= settings.HuntNear then
		return 0
	end
	return math.clamp(1.15 - studs / settings.HuntNear, 0.15, 1)
end

function Readout.Rate(settings: any, near: number): number
	return settings.Calm + (settings.Fright - settings.Calm) * near
end

-- A room's name as the screen has it: capitals, and no number behind a corridor.
function Readout.Room(name: string): string
	return string.upper((string.gsub(name, "%s*%d+$", "")))
end

function Readout.Alarm(clock: number, near: number): number
	return if near > 0 then (0.25 + 0.75 * near) * math.max(0, 1 - (clock % 1) * 1.7) else 0
end

function Readout.Trace(clock: number, count: number): { number }
	local pen = clock / SEEN % 1
	local list = table.create(count, 0)
	for k = 1, count do
		local at = (k - 1) / (count - 1)
		local ago = (pen - at) % 1
		list[k] = if ago > 1 - GAP then 0 else Readout.Beat(clock - ago * SEEN)
	end
	return list
end

function Readout.Compass(heading: number): { Mark }
	local list: { Mark } = {}
	for n = math.ceil((heading - SPAN) / EVERY), math.floor((heading + SPAN) / EVERY) do
		local degrees = n * EVERY
		table.insert(list, { At = (degrees - heading) / SPAN, Text = LETTERS[degrees % 360] or "" })
	end
	return list
end

function Readout.Tone(lives: number, full: number): { number }
	local lost = math.max(0, full - lives)
	return if lives <= 1 and full > 1 then TONES[3] elseif lost > 0 then TONES[2] else TONES[1]
end

return Readout
