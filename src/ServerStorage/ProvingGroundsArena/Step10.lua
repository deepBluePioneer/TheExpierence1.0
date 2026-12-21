-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u146).
return function()
local cage = workspace.TestArena["9_Cage"]
local front = cage.WallS
local console = cage.Lab.ConsoleBody
front:SetAttribute("Front", true)
return string.format("WallS at z=%.1f marked Front; console at z=%.1f (same side: %s)", front.Position.Z, console.Position.Z, tostring((front.Position.Z > -45) == (console.Position.Z > -45)))
end
