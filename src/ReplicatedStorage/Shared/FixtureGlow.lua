--!strict
--[[
	FixtureGlow: the parts that show a light fixture is on.

	LevelBuilder (Fixtures.glow) marks them with attribute Glow = true and
	stores GlowColor (lit), OffColor and OffMaterial (unlit): a fixture's
	bulb, glass globe, shade or flame, or a Lens it adds on a spotlight's beam
	face. They're built lit (Neon in the light's colour).

	A holder's glows are its own children marked Glow, plus the marked parts
	of the fixture model it sits in (not of a room). The holder itself is
	included when it is marked (a neon bulb). LightSwitchController turns them
	on and off with the room; LightingController flickers their colour.
]]

local FixtureGlow = {}

export type Glow = {
	Part: BasePart,
	IsHolder: boolean,
	OnColor: Color3,
	OffColor: Color3,
	OffMaterial: Enum.Material,
}

local function record(part: BasePart, holder: BasePart): Glow?
	if part:GetAttribute("Glow") ~= true then
		return nil
	end
	local on = part:GetAttribute("GlowColor")
	local off = part:GetAttribute("OffColor")
	local material = part:GetAttribute("OffMaterial")
	return {
		Part = part,
		IsHolder = part == holder,
		OnColor = if typeof(on) == "Color3" then on else part.Color,
		OffColor = if typeof(off) == "Color3" then off else part.Color,
		OffMaterial = if typeof(material) == "string" and (Enum.Material :: any)[material] then (Enum.Material :: any)[material] else Enum.Material.SmoothPlastic,
	}
end

function FixtureGlow.Of(holder: BasePart): { Glow }
	local list: { Glow } = {}
	local seen: { [BasePart]: boolean } = {}
	local function add(part: Instance)
		if part:IsA("BasePart") and not seen[part] then
			local glow = record(part, holder)
			if glow then
				seen[part] = true
				table.insert(list, glow)
			end
		end
	end
	add(holder)
	for _, child in holder:GetChildren() do
		add(child)
	end
	local model = holder.Parent
	if model and model:IsA("Model") and model:GetAttribute("RoomMin") == nil then
		for _, d in model:GetDescendants() do
			add(d)
		end
	end
	return list
end

-- Lit or unlit. The holder keeps its colour (LightingController flickers it).
function FixtureGlow.Set(glow: Glow, on: boolean)
	glow.Part.Material = if on then Enum.Material.Neon else glow.OffMaterial
	if not glow.IsHolder then
		glow.Part.Color = if on then glow.OnColor else glow.OffColor
	end
end

return FixtureGlow
