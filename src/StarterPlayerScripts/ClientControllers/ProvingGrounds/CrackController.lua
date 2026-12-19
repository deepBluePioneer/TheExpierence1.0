--!strict
--[[
	CrackController (client, proving grounds only)

	Draws the cracks the caged ball (NavCageCrack, Behavior "CageCrack") puts
	in its glass. Each pane tagged CageWall carries its cracks as attributes
	(CrackCount; Crack<i> point and CrackFace<i> normal in the pane's object
	space; CrackSize<i> in studs). Each crack is drawn on the pane's outside
	face as thin jagged lines (TentacleBallConfig CrackLines + more as it
	grows) and, once it's big (CrackRingFrom), a ring of splinters joining
	them. The shape comes from the crack's number and its pane's name, so
	every client draws the same crack. A crack that appears or grows plays
	Cage.GlassCrack there (silent until SoundConfig gives it an Asset).

	No image assets: the lines are plain, solid parts in a client-only
	folder, drawn on the outside face of the pane (away from the ball).
	Tag pattern on Tags.CageWall, so panes streaming in and out are handled.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)

local SOUND = "Cage.GlassCrack"
local LIFT = 0.03 -- studs off the glass, so the lines don't flicker in it

type Pane = {
	Trove: any,
	Cracks: { [number]: { BasePart } }, -- crack number -> its line parts
	Sizes: { [number]: number }, -- size each crack was last drawn at
}

local CrackController = Knit.CreateController({ Name = "CrackController" })

function CrackController:KnitInit()
	self._trove = Trove.new()
	self._panes = {} :: { [Instance]: Pane }
	self._folder = nil :: Folder?
end

-- A stable number from a pane's name, so every client seeds the same shapes.
local function nameSeed(name: string): number
	local seed = 0
	for i = 1, #name do
		seed = (seed * 31 + string.byte(name, i)) % 1000003
	end
	return seed
end

-- One straight line of a crack, from a to b (world), lying on the glass (normal up).
local function line(folder: Instance, a: Vector3, b: Vector3, normal: Vector3, width: number): BasePart
	local part = Instance.new("Part")
	part.Name = "Crack"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Config.CrackColor
	part.Transparency = Config.CrackTransparency
	part.Size = Vector3.new(width, 0.02, math.max((b - a).Magnitude, 0.05))
	local mid = (a + b) / 2
	part.CFrame = CFrame.lookAt(mid, b, normal)
	part.Parent = folder
	return part
end

-- Draws crack `index` of `pane` (replacing what was drawn), from its attributes.
function CrackController:_draw(pane: BasePart, state: Pane, index: number): Vector3?
	for _, part in state.Cracks[index] or {} do
		part:Destroy()
	end
	state.Cracks[index] = nil
	local at = pane:GetAttribute("Crack" .. index)
	local face = pane:GetAttribute("CrackFace" .. index)
	local size = tonumber(pane:GetAttribute("CrackSize" .. index))
	if typeof(at) ~= "Vector3" or typeof(face) ~= "Vector3" or size == nil or face.Magnitude < 1e-3 then
		return nil
	end
	local folder = self._folder :: Folder
	local normal = pane.CFrame:VectorToWorldSpace(face.Unit)
	local hit = pane.CFrame:PointToWorldSpace(at) -- on the face it was hit from
	local side = normal:Cross(if math.abs(normal.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis).Unit
	local up = normal:Cross(side).Unit
	local function onGlass(angle: number, radius: number): Vector3
		return (side * math.cos(angle) + up * math.sin(angle)) * radius -- an offset across the glass
	end

	-- The shape, as offsets across the glass from the crack's centre.
	local rng = Random.new(nameSeed(pane.Name) * 7919 + index * 104729)
	local segments: { { From: Vector3, To: Vector3, Width: number } } = {}
	local lines = math.min(Config.CrackLines + math.floor(size * Config.CrackLinesPerStud), Config.CrackLinesMax)
	local ringAt = {} -- where each line crosses the ring (for the splinters)
	local spin = rng:NextNumber(0, math.pi * 2)
	for l = 1, lines do
		local angle = spin + (l - 1) / lines * math.pi * 2 + rng:NextNumber(-0.25, 0.25)
		local length = size * rng:NextNumber(0.55, 1.15)
		local steps = 3
		local from = Vector3.zero
		for step = 1, steps do
			angle += rng:NextNumber(-0.3, 0.3) -- jagged
			local to = onGlass(angle, length * step / steps)
			table.insert(segments, { From = from, To = to, Width = Config.CrackWidth * (1 - (step - 1) / steps * 0.6) })
			from = to
			if step == 2 then
				table.insert(ringAt, to)
			end
		end
	end
	if size >= Config.CrackRingFrom and #ringAt > 2 then
		for r = 1, #ringAt do
			local a, b = ringAt[r], ringAt[r % #ringAt + 1]
			local mid = (a + b) / 2
			local bend = mid + (if mid.Magnitude > 1e-3 then mid.Unit else side) * rng:NextNumber(-0.2, 0.3)
			table.insert(segments, { From = a, To = bend, Width = Config.CrackWidth * 0.6 })
			table.insert(segments, { From = bend, To = b, Width = Config.CrackWidth * 0.6 })
		end
	end

	-- Drawn on the outside face of the pane only (the side away from the ball).
	local thickness = math.abs(face.Unit.X) * pane.Size.X
		+ math.abs(face.Unit.Y) * pane.Size.Y
		+ math.abs(face.Unit.Z) * pane.Size.Z
	local faces = {
		{ Center = hit - normal * (thickness + LIFT), Normal = -normal },
	}
	local parts = {}
	for _, f in faces do
		for _, segment in segments do
			table.insert(parts, line(folder, f.Center + segment.From, f.Center + segment.To, f.Normal, segment.Width))
		end
	end
	local center = hit
	state.Cracks[index] = parts
	state.Sizes[index] = size
	return center
end

function CrackController:_onAdded(pane: Instance)
	if not pane:IsA("BasePart") or self._panes[pane] then
		return
	end
	local state: Pane = { Trove = self._trove:Extend(), Cracks = {}, Sizes = {} }
	self._panes[pane] = state
	-- What it has already (joined late, or streamed back in): drawn quietly.
	for i = 1, tonumber(pane:GetAttribute("CrackCount")) or 0 do
		self:_draw(pane, state, i)
	end
	state.Trove:Connect(pane.AttributeChanged, function(name: string)
		local index = tonumber(string.match(name, "^CrackSize(%d+)$"))
		if index == nil then
			return
		end
		local grew = (tonumber(pane:GetAttribute(name)) or 0) ~= state.Sizes[index]
		local where = self:_draw(pane, state, index)
		if where and grew then
			self._audio:Play(SOUND, where)
		end
	end)
	state.Trove:Add(function()
		for _, parts in state.Cracks do
			for _, part in parts do
				part:Destroy()
			end
		end
	end)
end

function CrackController:_onRemoved(pane: Instance)
	local state = self._panes[pane]
	if state then
		self._panes[pane] = nil
		state.Trove:Destroy()
	end
end

function CrackController:KnitStart()
	self._audio = Knit.GetController("AudioController")
	local folder = self._trove:Add(Instance.new("Folder"))
	folder.Name = "GlassCracks"
	folder.Parent = Workspace
	self._folder = folder
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.CageWall), function(pane)
		self:_onAdded(pane)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.CageWall), function(pane)
		self:_onRemoved(pane)
	end)
	for _, pane in CollectionService:GetTagged(Tags.CageWall) do
		self:_onAdded(pane)
	end
end

return CrackController
