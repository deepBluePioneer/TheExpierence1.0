--!strict
--[[
	KeyShape: a key's flat shape (KeyConfig's Shape) as parts.

	  KeyShape.Pieces(shape, radius, thick) -> { Piece }
	    Upright in the XY plane round the origin, `thick` along Z. Pieces may overlap:
	    they are all of one color.
	  Piece = { Class = "Part" | "WedgePart", Round, Size, CFrame }
]]

export type Piece = { Class: string, Round: boolean, Size: Vector3, CFrame: CFrame }

local SIDES: { [string]: number } = { Triangle = 3, Square = 4, Diamond = 4, Pentagon = 5, Hexagon = 6, Octagon = 8 }

local KeyShape = {}

function KeyShape.Pieces(shape: string, radius: number, thick: number): { Piece }
	local sides = SIDES[shape]
	if not sides then
		return {
			{
				Class = "Part",
				Round = true,
				Size = Vector3.new(thick, radius * 2, radius * 2),
				CFrame = CFrame.Angles(0, math.pi / 2, 0),
			},
		}
	end
	local pieces: { Piece } = {}
	local first = if shape == "Square" then math.pi / 4 else 0 -- a corner on top, but for a square
	local step = math.pi / sides
	local deep, half = radius * math.cos(step), radius * math.sin(step) -- to the middle of a side; half a side
	if sides % 2 == 0 then
		for k = 0, sides / 2 - 1 do -- a bar from each side to the one across from it
			table.insert(pieces, {
				Class = "Part",
				Round = false,
				Size = Vector3.new(half * 2, deep * 2, thick),
				CFrame = CFrame.Angles(0, 0, -(first + step * (2 * k + 1))),
			})
		end
		return pieces
	end
	for k = 0, sides - 1 do -- two wedges on each side, their tips in the middle
		local turn = first + step * (2 * k + 1)
		local out = Vector3.new(math.sin(turn), math.cos(turn), 0)
		for _, way in { -1, 1 } do
			local along = Vector3.new(out.Y, -out.X, 0) * way
			table.insert(pieces, {
				Class = "WedgePart",
				Round = false,
				Size = Vector3.new(thick, deep, half),
				CFrame = CFrame.fromMatrix(out * (deep / 2) + along * (half / 2), (-out):Cross(-along), -out, -along),
			})
		end
	end
	return pieces
end

return KeyShape
