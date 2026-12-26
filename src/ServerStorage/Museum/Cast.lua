--!strict
--[[
	Cast: where the Theater's cast stands (Shared/MascotConfig.Cast): each figure
	on the top of every stage (the prop "stage", which a Theater has at its
	front: Furnish), at its own place across it, facing the way the stage does,
	out over the seats.

	  Cast.Of(L) -> { Member }    for a layout with .examples (the props)
	      each { figure, room, x, y, z (its feet: the stage's top), fx, fz (the way it faces), face (that as
	      radians: Shared/Machines/Figure.Place), edge (studs ahead of it to the front of the stage) }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MascotConfig = require(ReplicatedStorage.Source.Shared.MascotConfig)
local PropKinds = require(script.Parent.PropKinds)

local STAGE = "stage"

local Cast = {}

function Cast.Of(L: any): { any }
	local cast = {}
	local top, deep = 0, 0
	for _, p in PropKinds.Named[STAGE].parts do
		top, deep = math.max(top, p[4]), math.max(deep, p[2] / 2)
	end
	for _, prop in L.examples do
		if prop.kind == STAGE then
			local fx, fz = prop.face[1], prop.face[2]
			for _, member in MascotConfig.Cast do
				-- Its left is (fz, 0, -fx): the stage's front turned a quarter.
				table.insert(cast, {
					figure = member.Figure,
					room = prop.room,
					x = prop.x + fz * member.Left + fx * member.Ahead,
					y = prop.y + top,
					z = prop.z - fx * member.Left + fz * member.Ahead,
					fx = fx,
					fz = fz,
					face = math.atan2(fz, fx),
					edge = deep - member.Ahead,
				})
			end
		end
	end
	return cast
end

return Cast
