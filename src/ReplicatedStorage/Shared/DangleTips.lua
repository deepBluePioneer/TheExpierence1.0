--!strict
--[[
	DangleTips (shared): where the tips are of the limbs the ball lets hang from a
	ceiling, like a jellyfish (NavCeiling). The server asks who touches one, clients
	draw them, and both get the same answer from the same few numbers.
]]

local Workspace = game:GetService("Workspace")

local TAU = math.pi * 2
local SPREAD_MIN, SPREAD_MAX = 2.5, 6.5 -- studs out from under its middle
local LOW, HIGH = 1.2, 2.4 -- studs over the floor
local SWAY, BOB = 1.1, 0.5 -- studs it drifts to the sides, and up and down

local DangleTips = {}

-- Tip `index` of `count`, `since` seconds after they shot down from `center` to the floor at `floorY`.
-- What is in between stops it.
function DangleTips.At(
	center: Vector3,
	floorY: number,
	index: number,
	count: number,
	since: number,
	params: RaycastParams
): Vector3
	local own = (index * 0.618) % 1 -- each its own, spread evenly
	local angle = index / count * TAU + since * 0.12
	local out = SPREAD_MIN + (SPREAD_MAX - SPREAD_MIN) * own
	local pace = 0.8 + own * 0.5
	local tip = Vector3.new(
		center.X + math.cos(angle) * out + math.sin(since * pace + index * 2.1) * SWAY,
		floorY + LOW + (HIGH - LOW) * own + math.sin(since * pace * 1.3 + index) * BOB,
		center.Z + math.sin(angle) * out + math.cos(since * pace * 0.8 + index * 1.7) * SWAY
	)
	local way = tip - center
	local hit = Workspace:Raycast(center, way, params)
	return if hit then hit.Position - way.Unit * 0.6 else tip
end

return DangleTips
