--!strict
--[[
	Fingerprint: a short number for every part of a museum, to tell if two are the
	same. The browser's and Studio's must be (tools/level-viewer/check_port.mjs).

	  Fingerprint.Of(layout) -> { [part]: number }   for a layout with all in it
	                                                 (Museum.FitOut)
	  Fingerprint.Line(seed, rooms) -> string        makes one, and says it in a line
]]

local Artworks = require(script.Parent.Artworks)
local Museum = require(script.Parent.Museum)

local PARTS = {
	"spaces",
	"stairs",
	"edges",
	"openings",
	"links",
	"windows",
	"floors",
	"roofs",
	"glass",
	"props",
	"way",
	"signs",
	"lights",
	"examples",
	"cast",
	"eggs",
	"hung",
	"spots",
	"crafts",
	"speakers",
	"trim",
	"locks",
} -- stylua: ignore
local PRIME = 2147483647
local FINE = 1000 -- to a thousandth: the last digits of a sine may differ between two machines

local Fingerprint = {}

function Fingerprint.Of(layout: any): { [string]: number }
	local found: { [string]: number } = {}
	for _, part in PARTS do
		local sum = 7
		local function add(n: number)
			sum = (sum * 31 + n) % PRIME
		end
		local seen: { [any]: boolean } = {}
		local function walk(value: any)
			local kind = type(value)
			if kind == "number" and math.abs(value) > PRIME then -- an image's id: too long to go finer
				add(value % 1000003)
			elseif kind == "number" then
				add(math.floor(value * FINE + 0.5 + 1e-4) % PRIME)
			elseif kind == "string" then
				for n = 1, #value do
					local byte = string.byte(value, n)
					if byte < 128 then -- the browser counts an accented letter as one
						add(byte)
					end
				end
			elseif kind == "boolean" then
				add(if value then 2 else 1)
			elseif kind == "table" and not seen[value] then
				seen[value] = true
				local count = #value
				for n = 1, count do
					walk(value[n])
				end
				-- The rest by name, in order; numbers as keys (tiles) after them.
				local names: { string }, numbers: { number } = {}, {}
				for k in value do
					if type(k) == "string" then
						table.insert(names, k)
					elseif type(k) == "number" and (k < 1 or k > count or k % 1 ~= 0) then
						table.insert(numbers, k)
					end
				end
				table.sort(names)
				table.sort(numbers)
				for _, k in names do
					local held = value[k]
					if type(held) ~= "function" and type(held) ~= "buffer" then
						walk(k)
						walk(held)
					end
				end
				for _, k in numbers do
					walk(k)
					walk(value[k])
				end
			end
		end
		walk(layout[part])
		found[part] = sum
	end
	return found
end

function Fingerprint.Line(seed: number, rooms: number): string
	local found = Fingerprint.Of(Museum.Generate(seed, rooms, Artworks))
	local said = { `seed {seed}, {rooms} rooms` }
	for _, part in PARTS do
		table.insert(said, `{part} {found[part]}`)
	end
	return table.concat(said, " ")
end

return Fingerprint
