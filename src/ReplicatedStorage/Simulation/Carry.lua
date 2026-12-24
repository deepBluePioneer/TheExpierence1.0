--!strict
--[[
	Carry (Server Authority simulation group)

	Click (CarryAction: left mouse, R2, or the touch button's Scriptable
	binding) while looking at framed art within reach: it comes off the wall
	and floats in front of the camera, pulled there by velocity each step so it
	bumps into walls instead of passing through them. Click again to throw it:
	it lets go with a push along the camera's look, some lift and a tumble;
	smaller pieces fly faster (ThrowSpeed x ThrowSizeRef / size, at least
	ThrowMinScale of it). Drop (DropAction: right mouse, L2, or the touch Drop
	button's Scriptable binding), hiding or dying just lets go, and it falls
	with normal physics.

	Art pieces are built by LevelBuilder: every part of one piece carries the
	same CarryId attribute and the parts are welded; the part tagged
	Tags.Carryable is the piece's root. CarrySize (studs) sizes the hold;
	CarryCenter is the middle of its canvas, in the root's space.

	RestorationService (server) reads and changes the same state from outside the
	simulation when a piece goes on an easel, comes off it, or is hung back. While
	a player cleans at an easel (Restoring on their HumanoidRootPart) they can't
	pick anything up, and nobody can take a piece that is being cleaned (Cleaning)
	or that stands webbed on an easel (OnEasel).

	With the flamethrower in your hand the button fires it instead (Simulation/Flame).

	State (attributes):
	  HumanoidRootPart  CarryId string ("" = empty hands), CarryWasHeld bool, DropWasHeld bool
	  art root          CarriedBy number (UserId, 0 = nobody), Lifted bool (off the wall)

	Hung art is anchored, so it isn't predicted on the client by itself:
	CarryController forces prediction on for the piece under the reticle and the
	one being carried. Pieces that aren't predicted are skipped on the client
	(the server still runs them).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)
local CarryConfig = require(ReplicatedStorage.Source.Shared.CarryConfig)
local Flame = require(script.Parent.Flame)

local group = {}
group.Actions = {
	{
		Name = "CarryAction",
		Type = Enum.InputActionType.Bool,
		Keys = { Enum.KeyCode.MouseLeftButton, Enum.KeyCode.ButtonR2 },
		Scriptable = true, -- CarryController's touch button
	},
	{
		Name = "DropAction",
		Type = Enum.InputActionType.Bool,
		Keys = { Enum.KeyCode.MouseRightButton, Enum.KeyCode.ButtonL2 },
		Scriptable = true, -- CarryController's touch Drop button
	},
}

-- Membership only (which pieces exist and their parts), not gameplay state.
local pieces: { [string]: { Root: BasePart } } = {}

-- Live-tunable constant: Workspace attribute "Carry<Key>", else the default.
function group.Setting(key: string): number
	local value = Workspace:GetAttribute("Carry" .. key)
	if typeof(value) == "number" and value == value then
		return value
	end
	return (CarryConfig :: any)[key]
end

function group.Piece(id: string)
	return pieces[id]
end

-- The piece a part belongs to (any part of it), or nil.
function group.PieceOf(part: Instance?): (string?, BasePart?)
	if part == nil then
		return nil, nil
	end
	local id = part:GetAttribute("CarryId")
	if typeof(id) ~= "string" or id == "" then
		return nil, nil
	end
	local piece = pieces[id]
	return if piece then id else nil, if piece then piece.Root else nil
end

function group.Size(root: BasePart): number
	local size = root:GetAttribute("CarrySize")
	return if typeof(size) == "number" then size else 4
end

-- The middle of a piece: its canvas. (The root is only one bar of the frame,
-- so holding a piece by its root would leave the picture hanging below.)
function group.Center(root: BasePart): Vector3
	local offset = root:GetAttribute("CarryCenter")
	return if typeof(offset) == "Vector3" then root.CFrame * offset else root.Position
end

-- Where the middle of a carried piece wants to be: in front of the camera, canvas towards the player.
function group.HoldCFrame(camera: CFrame, root: BasePart): CFrame
	local flat = Vector3.new(camera.LookVector.X, 0, camera.LookVector.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	local distance = group.Setting("HoldDistance") + group.Size(root) * group.Setting("HoldSizeFactor")
	local position = camera.Position + camera.LookVector * distance + Vector3.yAxis * group.Setting("HoldHeight")
	return CFrame.lookAt(position, position - flat.Unit)
end

-- Aim from the camera along its look direction (camera state comes from the client;
-- it must sit near the character, or it's ignored).
function group.Aim(player: Player, root: BasePart): (string?, BasePart?)
	local ok, state = pcall(function()
		return player:GetCameraState()
	end)
	if not ok or state == nil then
		return nil, nil
	end
	local camera: CFrame = (state :: any).CFrame
	if typeof(camera) ~= "CFrame" or (camera.Position - root.Position).Magnitude > 8 then
		return nil, nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = Workspace:Raycast(camera.Position, camera.LookVector * group.Setting("Reach"), params)
	return group.PieceOf(if hit then hit.Instance else nil)
end

-- Someone else really has it: their CarriedBy is set AND they're still here holding it
-- (a player who left mid-carry can't lock a painting forever).
function group.HeldByOther(art: BasePart, id: string): boolean
	local carrier = art:GetAttribute("CarriedBy")
	if typeof(carrier) ~= "number" or carrier == 0 then
		return false
	end
	local other = Players:GetPlayerByUserId(carrier)
	local character = other and other.Character
	local otherRoot = character and character:FindFirstChild("HumanoidRootPart")
	return otherRoot ~= nil and otherRoot:GetAttribute("CarryId") == id
end

-- Standing on an easel with web still on it: a click cleans it, never lifts it.
function group.OnEasel(art: BasePart): boolean
	return (art:GetAttribute("EaselId") or "") ~= "" and art:GetAttribute("Web") == "Webbed"
end

local function predicted(part: BasePart): boolean
	return RunService:GetPredictionStatus(part) ~= Enum.PredictionStatus.None
end

local function release(root: BasePart, id: string)
	root:SetAttribute("CarryId", "")
	local piece = pieces[id]
	if piece == nil or not predicted(piece.Root) then
		return
	end
	local art = piece.Root
	art:SetAttribute("CarriedBy", 0)
	art.AssemblyLinearVelocity *= group.Setting("DropKeep")
	art.AssemblyAngularVelocity *= group.Setting("DropKeep")
end

-- Let go with a push along the camera's look (deterministic: no random spin).
local function throw(player: Player, root: BasePart, id: string)
	local piece = pieces[id]
	release(root, id)
	if piece == nil or not predicted(piece.Root) then
		return
	end
	local ok, state = pcall(function()
		return player:GetCameraState()
	end)
	local camera = if ok and state then (state :: any).CFrame else nil
	if typeof(camera) ~= "CFrame" then
		return
	end
	local art = piece.Root
	local scale = math.clamp(group.Setting("ThrowSizeRef") / math.max(group.Size(art), 0.1), group.Setting("ThrowMinScale"), 1)
	art.AssemblyLinearVelocity = camera.LookVector * group.Setting("ThrowSpeed") * scale + Vector3.yAxis * group.Setting("ThrowLift")
	art.AssemblyAngularVelocity = camera.RightVector * group.Setting("ThrowSpin")
end

local function take(player: Player, root: BasePart, id: string)
	local art = pieces[id].Root
	-- Every part of the piece (they may stream in after the root on a client).
	for _, part in (if art.Parent then art.Parent:GetDescendants() else {}) do
		if part:IsA("BasePart") and part.Anchored and part:GetAttribute("CarryId") == id then
			part.Anchored = false
		end
	end
	art:SetAttribute("Lifted", true)
	art:SetAttribute("CarriedBy", player.UserId)
	root:SetAttribute("CarryId", id)
end

local function hold(player: Player, root: BasePart, art: BasePart)
	local ok, state = pcall(function()
		return player:GetCameraState()
	end)
	if not ok or state == nil or typeof((state :: any).CFrame) ~= "CFrame" then
		return
	end
	local target = group.HoldCFrame((state :: any).CFrame, art)
	local current = art.CFrame
	local pull = (target.Position - group.Center(art)) * group.Setting("FollowGain")
	local maxSpeed = group.Setting("MaxSpeed")
	if pull.Magnitude > maxSpeed then
		pull = pull.Unit * maxSpeed
	end
	-- Moves along with the player, so walking or falling doesn't leave it behind.
	art.AssemblyLinearVelocity = root.AssemblyLinearVelocity + pull
	local axis, angle = (target.Rotation * current.Rotation:Inverse()):ToAxisAngle()
	if angle > math.pi then
		angle -= 2 * math.pi
	end
	local spin = axis * angle * group.Setting("TurnGain")
	local maxTurn = group.Setting("MaxTurn")
	if spin.Magnitude > maxTurn then
		spin = spin.Unit * maxTurn
	end
	art.AssemblyAngularVelocity = if spin == spin then spin else Vector3.zero
end

function group.SimulatePlayer(player: Player, humanoid: Humanoid, root: BasePart, context: Instance, _dt: number)
	local action = context:FindFirstChild("CarryAction")
	local pressed = action ~= nil
		and action:IsA("InputAction")
		and action:GetState() == true
		and not Flame.Held(root.Parent) -- that fires instead
	local pressedNow = pressed and root:GetAttribute("CarryWasHeld") ~= true
	if root:GetAttribute("CarryWasHeld") ~= pressed then
		root:SetAttribute("CarryWasHeld", pressed)
	end

	local dropAction = context:FindFirstChild("DropAction")
	local dropHeld = dropAction ~= nil and dropAction:IsA("InputAction") and dropAction:GetState() == true
	local dropNow = dropHeld and root:GetAttribute("DropWasHeld") ~= true
	if root:GetAttribute("DropWasHeld") ~= dropHeld then
		root:SetAttribute("DropWasHeld", dropHeld)
	end

	local current = root:GetAttribute("CarryId")
	local id = if typeof(current) == "string" then current else ""
	local hiding = root:GetAttribute("HideSpotId")
	local hidden = typeof(hiding) == "string" and hiding ~= ""

	if id ~= "" then
		local piece = pieces[id]
		if piece ~= nil and piece.Root.Parent ~= nil and pressedNow and not hidden and humanoid.Health > 0 then
			throw(player, root, id)
		elseif piece == nil or piece.Root.Parent == nil or dropNow or hidden or humanoid.Health <= 0 then
			release(root, id)
		elseif predicted(piece.Root) then
			hold(player, root, piece.Root)
		end
		return
	end

	local restoring = root:GetAttribute("Restoring")
	if not pressedNow or hidden or humanoid.Health <= 0 or (typeof(restoring) == "string" and restoring ~= "") then
		return -- (while cleaning at an easel, clicks are wipes)
	end
	local aimed, art = group.Aim(player, root)
	if aimed == nil or art == nil or not predicted(art) then
		return
	end
	if group.HeldByOther(art, aimed) then
		return
	end
	if group.Size(art) > group.Setting("MaxCarrySize") or art:GetAttribute("Cleaning") == true then
		return -- too big, or someone is wiping it on an easel
	end
	if group.OnEasel(art) then
		return -- a click cleans it (RestorationController)
	end
	take(player, root, aimed)
end

-- One-time setup, OUTSIDE the simulation: index every piece root by its CarryId.
function group.Start()
	local function add(instance: Instance)
		if not instance:IsA("BasePart") then
			return
		end
		local id = instance:GetAttribute("CarryId")
		if typeof(id) ~= "string" or id == "" then
			return
		end
		pieces[id] = { Root = instance }
	end
	CollectionService:GetInstanceAddedSignal(Tags.Carryable):Connect(add)
	CollectionService:GetInstanceRemovedSignal(Tags.Carryable):Connect(function(instance)
		local id = instance:GetAttribute("CarryId")
		if typeof(id) == "string" and pieces[id] and pieces[id].Root == instance then
			pieces[id] = nil
		end
	end)
	for _, instance in CollectionService:GetTagged(Tags.Carryable) do
		add(instance)
	end
end

return group
