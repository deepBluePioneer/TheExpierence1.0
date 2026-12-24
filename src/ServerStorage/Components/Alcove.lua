--!strict
--[[
	Alcove: a lit recess in the wall behind a painting, hidden while it hangs there.

	  Alcove.Spot(canvas, settings) -> Spot?   where one fits behind this canvas, or nil
	  Alcove.new(spot, settings) -> Alcove     cuts it
	  Alcove.Built(place) -> Alcove            one the level was built with (Tags.KeyPlace, its lamp beside it)
	  alcove.Center                            its middle; looks out into the room
	  alcove:Light(brightness, range)
	  alcove:Destroy()                         puts the wall back as it was

	Only walls tagged Tags.Wall are cut. The wall part is made thinner (its far face stays as it is) and four pieces
	of it fill the front round the opening, so there are no unions and the pieces keep
	the wall's name, material and collision.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Tags = require(ReplicatedStorage.Source.Tags)

local MARGIN = 0.3 -- studs the canvas reaches past the opening on every side
local BACK = 0.3 -- studs of wall at least left behind it

export type Settings = { AlcoveSize: number, AlcoveDepth: number, AlcoveMaxHeight: number }
export type Spot = { Wall: Part, Face: CFrame } -- Face: on the wall's face, looking out

local Alcove = {}
Alcove.__index = Alcove

-- The wall's box seen from `face` (x along the wall, y up, z into it).
local function extents(wall: Part, face: CFrame): (Vector3, Vector3)
	local center = face:PointToObjectSpace(wall.Position)
	local rotation = face:ToObjectSpace(wall.CFrame)
	local x, y, z = rotation.RightVector * wall.Size.X, rotation.UpVector * wall.Size.Y, rotation.LookVector * wall.Size.Z
	local half = Vector3.new(
		math.abs(x.X) + math.abs(y.X) + math.abs(z.X),
		math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y),
		math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z)
	) / 2
	return center - half, center + half
end

function Alcove.Spot(canvas: BasePart, settings: Settings): Spot?
	local size = settings.AlcoveSize
	local out = canvas.CFrame.LookVector
	local bottom, top = canvas.Position.Y - canvas.Size.Y / 2, canvas.Position.Y + canvas.Size.Y / 2
	local y = math.max(bottom + size / 2 + MARGIN, math.min(canvas.Position.Y, settings.AlcoveMaxHeight))
	if
		math.abs(out.Y) > 0.01
		or canvas.Size.X < size + 2 * MARGIN
		or y + size / 2 + MARGIN > top
		or y > settings.AlcoveMaxHeight + 0.01
	then
		return nil
	end
	local painting = canvas:FindFirstAncestorWhichIsA("Model")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { painting or canvas }
	local from = Vector3.new(canvas.Position.X, y, canvas.Position.Z) + out * 0.5
	local hit = Workspace:Raycast(from, -out * 2.5, params)
	local wall = hit and hit.Instance
	if not (hit and wall and wall:IsA("Part") and wall:HasTag(Tags.Wall) and hit.Normal:Dot(out) > 0.99) then
		return nil
	end
	local face = CFrame.lookAt(hit.Position, hit.Position + out)
	local low, high = extents(wall, face)
	local half = size / 2 + 0.2
	if low.X > -half or high.X < half or low.Y > -half or high.Y < half or high.Z < settings.AlcoveDepth + BACK then
		return nil
	end
	-- Nothing else on that piece of wall (a switch, a rail).
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { painting or canvas, wall }
	if #Workspace:GetPartBoundsInBox(face * CFrame.new(0, 0, -0.15), Vector3.new(size, size, 0.2), overlap) > 0 then
		return nil
	end
	return { Wall = wall, Face = face }
end

function Alcove.new(spot: Spot, settings: Settings)
	local wall, face = spot.Wall, spot.Face
	local size, depth = settings.AlcoveSize, settings.AlcoveDepth
	local trove = Trove.new()
	local low, high = extents(wall, face)
	local wasSize, wasCFrame = wall.Size, wall.CFrame

	-- A box given in the face's space, with the wall's own rotation.
	local function shape(part: BasePart, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number)
		local s = wasCFrame:VectorToObjectSpace(face:VectorToWorldSpace(Vector3.new(x1 - x0, y1 - y0, z1 - z0)))
		part.Size = Vector3.new(math.abs(s.X), math.abs(s.Y), math.abs(s.Z))
		part.CFrame = wasCFrame.Rotation + face:PointToWorldSpace(Vector3.new(x0 + x1, y0 + y1, z0 + z1) / 2)
	end
	local half = size / 2
	for _, b in
		{
			{ low.X, -half, low.Y, high.Y },
			{ half, high.X, low.Y, high.Y },
			{ -half, half, low.Y, -half },
			{ -half, half, half, high.Y },
		}
	do
		local front = trove:Add(wall:Clone())
		shape(front, b[1], b[2], b[3], b[4], low.Z, depth)
		front.Parent = wall.Parent
	end
	shape(wall, low.X, high.X, low.Y, high.Y, depth, high.Z)
	trove:Add(function()
		wall.Size, wall.CFrame = wasSize, wasCFrame
	end)

	-- A velvet shelf and a small lamp in its roof.
	local function fitting(name: string, partSize: Vector3, at: CFrame, color: Color3, material: Enum.Material): Part
		local p = trove:Add(Instance.new("Part"))
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.Size = partSize
		p.CFrame = face * at
		p.Color = color
		p.Material = material
		p.Parent = wall.Parent
		return p
	end
	fitting("AlcoveShelf", Vector3.new(size, 0.1, depth), CFrame.new(0, 0.05 - half, depth / 2), Color3.fromRGB(70, 18, 26), Enum.Material.Fabric)
	local lamp = fitting("AlcoveLamp", Vector3.new(0.5, 0.06, 0.3), CFrame.new(0, half - 0.03, depth / 2), Color3.fromRGB(255, 226, 180), Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = lamp.Color
	light.Shadows = false
	light.Parent = lamp

	return setmetatable({
		Center = face * CFrame.new(0, 0, depth / 2),
		_light = light,
		_trove = trove,
	}, Alcove)
end

function Alcove.Built(place: BasePart)
	local model = place.Parent :: Instance
	return setmetatable({
		Center = place.CFrame,
		_light = model:FindFirstChildWhichIsA("PointLight", true) :: PointLight,
		_trove = Trove.new(), -- it stays: nothing to put back
	}, Alcove)
end

export type Alcove = typeof(Alcove.new(nil :: any, nil :: any))

function Alcove.Light(self: Alcove, brightness: number, range: number)
	self._light.Brightness = brightness
	self._light.Range = range
end

function Alcove.Destroy(self: Alcove)
	self._trove:Destroy()
end

return Alcove
