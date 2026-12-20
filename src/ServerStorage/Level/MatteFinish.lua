--!strict
--[[
	MatteFinish (server): takes the shine off metal, so lamps don't glare on
	the art and exhibits.

	Every part with a shiny material (Metal, Foil, DiamondPlate,
	CorrodedMetal) becomes Plastic (rough, matte) and keeps its colour.
	Reflectance goes to 0 on everything but Glass. Painting canvases (parts
	named Canvas, the picture is a Decal on them) go from SmoothPlastic, which
	throws a bright highlight under the flashlight, to Fabric (MatteFinish.Canvas). Parts with a
	MaterialVariant keep their material: the variant draws them (the level's
	SB_SteelPlate has no metalness map, so it is matte too).

	Not covered: SurfaceAppearance textures with a metalness map (armour,
	swords, statues). Scripts can't change those at runtime; they are fixed in
	the Assets place.

	  MatteFinish.Apply(root) -> (materials changed, reflectance cleared)
	      LevelBuilder "Finish" on the whole level; models built later
	      (keys, the flashlight, security drones) on themselves.
	  MatteFinish.Part(part) -> (material changed?, reflectance cleared?)

	KeepShiny: part names left as they are.
]]

local MatteFinish = {}

MatteFinish.Matte = Enum.Material.Plastic
MatteFinish.Shiny = table.freeze({
	[Enum.Material.Metal] = true,
	[Enum.Material.Foil] = true,
	[Enum.Material.DiamondPlate] = true,
	[Enum.Material.CorrodedMetal] = true,
})
MatteFinish.KeepShiny = table.freeze({} :: { [string]: boolean })
MatteFinish.Canvas = Enum.Material.Fabric -- painting canvases (Plastic if the weave shows through)
MatteFinish.ShinyCanvas = table.freeze({
	[Enum.Material.SmoothPlastic] = true,
	[Enum.Material.Glass] = true,
	[Enum.Material.Marble] = true,
})

function MatteFinish.Part(part: BasePart): (boolean, boolean)
	if MatteFinish.KeepShiny[part.Name] then
		return false, false
	end
	local material, reflectance = false, false
	if MatteFinish.Shiny[part.Material] and part.MaterialVariant == "" then
		part.Material = MatteFinish.Matte
		material = true
	elseif part.Name == "Canvas" and MatteFinish.ShinyCanvas[part.Material] and part.MaterialVariant == "" then
		part.Material = MatteFinish.Canvas
		material = true
	end
	if part.Reflectance > 0 and part.Material ~= Enum.Material.Glass then
		part.Reflectance = 0
		reflectance = true
	end
	return material, reflectance
end

function MatteFinish.Apply(root: Instance): (number, number)
	local materials, reflectances = 0, 0
	local function one(instance: Instance)
		if instance:IsA("BasePart") then
			local m, r = MatteFinish.Part(instance)
			materials += if m then 1 else 0
			reflectances += if r then 1 else 0
		end
	end
	one(root)
	for _, descendant in root:GetDescendants() do
		one(descendant)
	end
	return materials, reflectances
end

return MatteFinish
