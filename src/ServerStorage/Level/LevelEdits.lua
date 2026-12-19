--!strict
--[[
	LevelEdits: hand edits made to the level in Studio, kept across rebuilds and
	applied in the game too.

	The level is built from code (LevelBuilder). Changes you make to it by hand
	in Studio would be lost on the next build, so they are saved as an edit
	layer in the place, ServerStorage.LevelEdits (one StringValue per edited
	object, JSON), and applied on top of every build: Studio's Build("All") (the
	Rebuild level plugin) and every server's BuildRuntime at start.

	What is kept, per object:
	  - its place: Models and BaseParts moved or rotated (stored relative to the
	    nearest Model above it, so moving a model doesn't count its parts)
	  - its properties: parts (Size, Color, Material, MaterialVariant,
	    Transparency, Reflectance, CastShadow, CanCollide) and lights
	    (Brightness, Range, Color, Enabled, Shadows, and Angle / Face)
	An edited object keeps all of these as you left them, so later code changes
	to that object's tracked properties don't show until you clear its edit.
	Deleting or adding objects is not kept.

	How an object is found again: its id, a 16-character hash of its path of
	names from Level with the built position added where siblings share a name
	(e.g. "Rooms/Lobby/Lights/Sconce_Brass@12.0,8.0,-40.0"); a hash because a
	running game strips attribute strings over 50 characters. A Studio build stamps each
	tracked object with LevelKey, LevelSig (a hash of its built properties) and
	LevelCFrame (its built place); Capture() compares the live level against
	those stamps (places with a small tolerance, so float noise isn't an edit).
]]

local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

local LevelEdits = {}

LevelEdits.StoreName = "LevelEdits"

local PART_PROPS = { "Size", "Color", "Material", "MaterialVariant", "Transparency", "Reflectance", "CastShadow", "CanCollide" }
local LIGHT_PROPS = { "Brightness", "Range", "Color", "Enabled", "Shadows" }

type Props = { [string]: any }
export type Edits = { [string]: Props }

local function tracked(instance: Instance): boolean
	return instance:IsA("BasePart") or instance:IsA("Model") or instance:IsA("Light")
end

local function round(n: number, step: number): number
	return math.floor(n / step + 0.5) * step
end

-- Values -> JSON-safe tables and back.
local function encode(value: any): any
	local kind = typeof(value)
	if kind == "number" then
		return round(value, 1e-4)
	elseif kind == "boolean" or kind == "string" then
		return value
	elseif kind == "Vector3" then
		return { "V3", round(value.X, 1e-4), round(value.Y, 1e-4), round(value.Z, 1e-4) }
	elseif kind == "Color3" then
		return { "C3", math.floor(value.R * 255 + 0.5), math.floor(value.G * 255 + 0.5), math.floor(value.B * 255 + 0.5) }
	elseif kind == "CFrame" then
		local c = { value:GetComponents() }
		for i, n in c do
			c[i] = round(n, 1e-4)
		end
		return { "CF", table.unpack(c) }
	elseif kind == "EnumItem" then
		return { "E", tostring(value.EnumType), value.Name }
	end
	return nil
end

local function decode(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local tag = value[1]
	if tag == "V3" then
		return Vector3.new(value[2], value[3], value[4])
	elseif tag == "C3" then
		return Color3.fromRGB(value[2], value[3], value[4])
	elseif tag == "CF" then
		return CFrame.new(table.unpack(value, 2, 13))
	elseif tag == "E" then
		local enum = (Enum :: any)[value[2]]
		return enum and enum[value[3]]
	end
	return nil
end

-- The nearest Model above `instance`, inside the level.
local function anchorModel(instance: Instance, level: Instance): Model?
	local parent = instance.Parent
	while parent and parent ~= level do
		if parent:IsA("Model") then
			return parent
		end
		parent = parent.Parent
	end
	return nil
end

local function worldCFrame(instance: Instance): CFrame?
	if instance:IsA("Model") then
		return instance:GetPivot()
	elseif instance:IsA("BasePart") then
		return instance.CFrame
	end
	return nil
end

-- The tracked state of one object, encoded.
local function propsOf(instance: Instance, level: Instance): Props
	local props: Props = {}
	local cf = worldCFrame(instance)
	if cf then
		local anchor = anchorModel(instance, level)
		props.CFrame = encode(if anchor then anchor:GetPivot():ToObjectSpace(cf) else cf)
	end
	local names = if instance:IsA("BasePart") then PART_PROPS elseif instance:IsA("Light") then LIGHT_PROPS else {}
	for _, name in names do
		local ok, value = pcall(function()
			return (instance :: any)[name]
		end)
		if ok then
			props[name] = encode(value)
		end
	end
	if instance:IsA("SpotLight") or instance:IsA("SurfaceLight") then
		props.Angle = encode((instance :: any).Angle)
		props.Face = encode((instance :: any).Face)
	end
	return props
end

-- FNV-1a, 32 bit, from `basis`.
local function fnv(text: string, basis: number): number
	local hash = basis
	for i = 1, #text do
		hash = bit32.bxor(hash, string.byte(text, i))
		hash = (hash * 16777619) % 4294967296
	end
	return hash
end

-- An object's id: its path hashed two ways (16 characters). Attribute strings
-- over 50 characters are stripped in a running game, and paths are longer.
local function idOf(path: string): string
	return string.format("%08x%08x", fnv(path, 2166136261), fnv(string.reverse(path), 84696351))
end

-- Older stamps and saved edits used the path itself as the key.
local function asId(key: string): string
	return if #key == 16 and string.match(key, "^%x+$") then key else idOf(key)
end

-- A short hash of the encoded state.
local function signature(props: Props): string
	local names = {}
	for name in props do
		if name ~= "CFrame" and string.sub(name, 1, 1) ~= "_" then -- the place is compared with a tolerance (LevelCFrame), not hashed; _ fields are notes
			table.insert(names, name)
		end
	end
	table.sort(names)
	local parts = {}
	for _, name in names do
		table.insert(parts, name .. "=" .. HttpService:JSONEncode(props[name]))
	end
	return string.format("%08x", fnv(table.concat(parts, ";"), 2166136261))
end

local function positionTag(instance: Instance): string?
	local cf = worldCFrame(instance)
	if not cf then
		return nil
	end
	local p = cf.Position
	return string.format("%.1f,%.1f,%.1f", round(p.X, 0.1), round(p.Y, 0.1), round(p.Z, 0.1))
end

-- Every tracked object's id (see idOf), computed from the level as built
-- (before edits): the path of names with the built position where siblings
-- share a name.
function LevelEdits.Keys(level: Instance): { [Instance]: string }
	local keys: { [Instance]: string } = {}
	local function walk(parent: Instance, prefix: string)
		local children = parent:GetChildren()
		local named: { [string]: number } = {}
		for _, child in children do
			named[child.Name] = (named[child.Name] or 0) + 1
		end
		local used: { [string]: number } = {}
		for _, child in children do
			local segment = child.Name
			if named[child.Name] > 1 then
				local at = positionTag(child)
				segment ..= if at then "@" .. at else ""
			end
			used[segment] = (used[segment] or 0) + 1
			if used[segment] > 1 then
				segment ..= "#" .. used[segment]
			end
			local key = if prefix == "" then segment else prefix .. "/" .. segment
			if tracked(child) then
				keys[child] = idOf(key)
			end
			walk(child, key)
		end
	end
	walk(level, "")
	return keys
end

-- The saved edits (empty if none).
function LevelEdits.Load(): Edits
	local edits: Edits = {}
	local store = ServerStorage:FindFirstChild(LevelEdits.StoreName)
	for _, value in if store then store:GetChildren() else {} do
		if value:IsA("StringValue") then
			local ok, record = pcall(HttpService.JSONDecode, HttpService, value.Value)
			if ok and type(record) == "table" and type(record.Key) == "string" and type(record.Props) == "table" then
				local props = record.Props
				if props._Where == nil then
					props._Where = record.Key -- an old path key: still readable
				end
				edits[asId(record.Key)] = props
			end
		end
	end
	return edits
end

-- Replace the saved edits (Studio: inside a ChangeHistoryService recording).
function LevelEdits.Save(edits: Edits): number
	local old = ServerStorage:FindFirstChild(LevelEdits.StoreName)
	if old then
		old:Destroy()
	end
	local store = Instance.new("Folder")
	store.Name = LevelEdits.StoreName
	local keys = {}
	for key in edits do
		table.insert(keys, key)
	end
	table.sort(keys)
	for i, key in keys do
		local value = Instance.new("StringValue")
		value.Name = string.format("Edit%04d", i)
		value.Value = HttpService:JSONEncode({ Key = key, Props = edits[key] })
		value.Parent = store
	end
	store.Parent = ServerStorage
	return #keys
end

-- Its place, relative to the nearest Model above it (or the world).
local function relativeCFrame(instance: Instance, level: Instance): CFrame?
	local cf = worldCFrame(instance)
	if not cf then
		return nil
	end
	local anchor = anchorModel(instance, level)
	return if anchor then anchor:GetPivot():ToObjectSpace(cf) else cf
end

local MOVE_TOLERANCE = 0.01 -- studs
local TURN_TOLERANCE = math.cos(math.rad(0.1))

local function moved(now: CFrame, built: CFrame): boolean
	if (now.Position - built.Position).Magnitude > MOVE_TOLERANCE then
		return true
	end
	-- Unit: imported meshes can carry slightly scaled rotations (length 0.999999).
	return now.LookVector.Unit:Dot(built.LookVector.Unit) < TURN_TOLERANCE or now.UpVector.Unit:Dot(built.UpVector.Unit) < TURN_TOLERANCE
end

-- The hand edits in the live level: every stamped object whose state differs
-- from how it was built. Also returns how many objects carry stamps (0: the
-- level was built before stamping, so nothing can be told apart).
function LevelEdits.Capture(level: Instance): (Edits, number, number)
	local edits: Edits = {}
	local count, stamped = 0, 0
	for _, instance in level:GetDescendants() do
		local key = instance:GetAttribute("LevelKey")
		local built = instance:GetAttribute("LevelSig")
		if type(key) == "string" and type(built) == "string" and tracked(instance) then
			stamped += 1
			local props = propsOf(instance, level)
			props._Where = string.sub(instance:GetFullName(), 1, 200) -- for people reading the store and warnings
			local builtAt = instance:GetAttribute("LevelCFrame")
			local now = relativeCFrame(instance, level)
			local wasMoved = typeof(builtAt) == "CFrame" and now ~= nil and moved(now, builtAt)
			if wasMoved or signature(props) ~= built then
				edits[asId(key)] = props
				count += 1
			end
		end
	end
	return edits, count, stamped
end

-- After a build: stamp (Studio) and apply the edits. Returns applied, missing.
function LevelEdits.Apply(level: Instance, edits: Edits, stamp: boolean): (number, { string })
	local keys = LevelEdits.Keys(level)
	if stamp then
		for instance, key in keys do
			instance:SetAttribute("LevelKey", key)
			instance:SetAttribute("LevelSig", signature(propsOf(instance, level)))
			instance:SetAttribute("LevelCFrame", relativeCFrame(instance, level))
		end
	end
	local byKey: { [string]: Instance } = {}
	for instance, key in keys do
		byKey[key] = instance
	end
	-- Outer objects first, so a moved model carries its parts before their own edits.
	local order = {}
	local missing = {}
	for key in edits do
		if byKey[key] then
			table.insert(order, key)
		else
			local where = edits[key]._Where
			table.insert(missing, if type(where) == "string" then where else key)
		end
	end
	local function depth(instance: Instance): number
		local n = 0
		local parent = instance.Parent
		while parent and parent ~= level do
			n += 1
			parent = parent.Parent
		end
		return n
	end
	table.sort(order, function(a, b)
		local da, db = depth(byKey[a]), depth(byKey[b])
		return if da == db then a < b else da < db
	end)
	for _, key in order do
		local instance = byKey[key]
		for name, value in edits[key] do
			local decoded = decode(value)
			if decoded == nil or string.sub(name, 1, 1) == "_" then
				continue
			end
			if name == "CFrame" then
				local anchor = anchorModel(instance, level)
				local world = if anchor then anchor:GetPivot() * decoded else decoded
				if instance:IsA("Model") then
					instance:PivotTo(world)
				elseif instance:IsA("BasePart") then
					instance.CFrame = world
				end
			else
				pcall(function()
					(instance :: any)[name] = decoded
				end)
			end
		end
	end
	table.sort(missing)
	return #order, missing
end

return LevelEdits
