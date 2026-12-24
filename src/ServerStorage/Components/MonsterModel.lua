--!strict
--[[
	MonsterModel (server): what the ball monster is made of, for a place that has no
	model of it saved: its body and the limbs of twelve people it borrows (public
	meshes). The raw meat they are covered in is in default.project.json: a running
	game can't make materials.

	  MonsterModel.Load() -> Promise   once: puts the limbs where every client reads
	                                   them (ReplicatedStorage.LiveMonster.LimbDonors,
	                                   tagged LimbDonor)
	  MonsterModel.Ball(cframe) -> BasePart   a new ball, in Workspace and tagged
	The proving grounds have their own (MonsterSpawnService).
]]

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)

local BALL = { Size = 6, Color = Color3.fromHex("46282d") }
local HEAD_TEXTURE = "rbxassetid://111092388570647"

-- Name, mesh, size. All but the head are a person's Wide and High times that.
local PARTS: { { any } } = {
	{ "Head", 123480233606534, Vector3.new(1.159, 1.182, 1.161) },
	{ "LeftUpperArm", 7430071044, Vector3.new(1.031, 1.266, 1.002) },
	{ "LeftLowerArm", 7430071005, Vector3.new(1.031, 1.14, 1.002) },
	{ "LeftHand", 7430070991, Vector3.new(1.014, 0.322, 1.028) },
	{ "RightUpperArm", 7430071041, Vector3.new(1.031, 1.266, 1.002) },
	{ "RightLowerArm", 7430071013, Vector3.new(1.031, 1.14, 1.002) },
	{ "RightHand", 7430070997, Vector3.new(1.014, 0.322, 1.028) },
	{ "LeftUpperLeg", 7430071065, Vector3.new(1.023, 1.39, 0.973) },
	{ "LeftLowerLeg", 7430071049, Vector3.new(1.023, 1.327, 0.973) },
	{ "LeftFoot", 7430071039, Vector3.new(1.039, 0.318, 1.001) },
	{ "RightUpperLeg", 7430071119, Vector3.new(1.023, 1.39, 0.973) },
	{ "RightLowerLeg", 7430071105, Vector3.new(1.023, 1.327, 0.973) },
	{ "RightFoot", 7430071082, Vector3.new(1.039, 0.318, 1.001) },
}
local PEOPLE: { { Name: string, Wide: number, High: number, Skin: string, Legs: string? } } = {
	{ Name = "IdleRig", Wide = 1, High = 1, Skin = "eab892" },
	{ Name = "OldMeshDummy", Wide = 0.932, High = 1.1176, Skin = "cc8e69" },
	{ Name = "Mom", Wide = 1.0583, High = 0.9902, Skin = "ffcc99" },
	{ Name = "Teacher", Wide = 0.9903, High = 1.1078, Skin = "a06e50" },
	{ Name = "FootballCoach", Wide = 0.9223, High = 0.9804, Skin = "78503c" },
	{ Name = "Villager", Wide = 1.0485, High = 1.098, Skin = "f5cd30" },
	{ Name = "Noob", Wide = 0.9806, High = 0.9706, Skin = "f5cd30", Legs = "a4bd47" },
	{ Name = "Girl", Wide = 0.9126, High = 1.0882, Skin = "fdea8d" },
	{ Name = "TanTeacher", Wide = 1.0388, High = 0.9608, Skin = "af825f" },
	{ Name = "Bacon", Wide = 0.9709, High = 1.0784, Skin = "eab892" },
	{ Name = "DroolingZombie", Wide = 0.9029, High = 0.951, Skin = "6e9664" },
	{ Name = "StabberZombie", Wide = 1.0291, High = 1.0686, Skin = "5f875a" },
}

local MonsterModel = {}

local function donors(meshes: { [string]: MeshPart }): Folder
	local all = Instance.new("Folder")
	all.Name = "LimbDonors"
	for _, person in PEOPLE do
		local folder = Instance.new("Folder")
		folder.Name = person.Name
		for _, piece in PARTS do
			local name, size = piece[1], piece[3]
			local part = meshes[name]:Clone()
			part.Name = name
			part.Size = if name == "Head" then size else size * Vector3.new(person.Wide, person.High, 1)
			local legs = name:find("Leg") or name:find("Foot")
			part.Color = Color3.fromHex(if legs and person.Legs then person.Legs else person.Skin)
			if name == "Head" then
				part.TextureID = HEAD_TEXTURE
			end
			part.Anchored = true
			part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
			part.Parent = folder
		end
		CollectionService:AddTag(folder, Tags.LimbDonor)
		folder.Parent = all
	end
	return all
end

local loaded: any = nil
function MonsterModel.Load(): any
	if loaded then
		return loaded
	end
	local meshes: { [string]: MeshPart } = {}
	local jobs = {}
	for _, piece in PARTS do
		table.insert(
			jobs,
			Promise.new(function(resolve)
				local content = Content.fromUri(`rbxassetid://{piece[2]}`)
				meshes[piece[1]] =
					AssetService:CreateMeshPartAsync(content, { CollisionFidelity = Enum.CollisionFidelity.Box })
				resolve()
			end)
		)
	end
	loaded = Promise.all(jobs):andThen(function()
		local live = ReplicatedStorage:FindFirstChild("LiveMonster") or Instance.new("Folder")
		live.Name = "LiveMonster"
		donors(meshes).Parent = live
		live.Parent = ReplicatedStorage
	end)
	return loaded
end

function MonsterModel.Ball(cframe: CFrame): BasePart
	local ball = Instance.new("Part")
	ball.Name = "TentacleBall"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * BALL.Size
	ball.Color = BALL.Color
	ball.Material = Enum.Material.SmoothPlastic
	ball.TopSurface, ball.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	ball.CFrame = cframe
	-- No heads on its surface: the limbs grow straight out of the meat (TentacleBallConfig, read per ball).
	ball:SetAttribute("HeadRoots", false)
	ball.Parent = Workspace
	CollectionService:AddTag(ball, Tags.TentacleBall)
	return ball
end

return MonsterModel
