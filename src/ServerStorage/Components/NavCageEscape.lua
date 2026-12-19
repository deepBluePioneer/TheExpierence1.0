--!strict
--[[
	NavCageEscape (server): the caged ball breaks out and walks free
	(NavCrawlerConfig Behavior = "CageEscape"). A sequence, as a behavior
	tree would run it:

	  1. Break   it runs CageBreak (NavCageBreak, unchanged: CageCrack's
	             barrages, then the smash that shatters the front pane)
	  2. Beat    once the glass is gone and the arms are back, it waits
	             CageEscapeDelay seconds
	  3. Out     NavCrawler walks it (its Wander walking, WalkTo) through the
	             hole: to the gap where the pane was, up over the plinth, then
	             on along a nav-mesh path to a spot CageEscapeDistance in
	             front of the hole (straight there if there is no path)
	  4. Pause   it stays where it stopped; nothing more to do

	The way out comes from CageShatterAt (where the smash hit, set by
	CageBreak): out = from the ball's centre toward it, flattened.

	Attributes (ball): CageBreak's, then CageEscape = "Wait" | "Out" |
	"Free" (cleared in Destroy). While walking NavCrawler publishes
	Behavior "Wander" (the walking gait).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local NavCageBreak = require(script.Parent.NavCageBreak)

export type Phase = "Break" | "Wait" | "Out" | "Free"

type NavCageEscapeData = {
	Ball: BasePart,
	Phase: Phase,
	_break: NavCageBreak.NavCageBreak,
	_center: Vector3?,
	_leaveAt: number,
}

local NavCageEscape = {}
NavCageEscape.__index = NavCageEscape

export type NavCageEscape = typeof(setmetatable({} :: NavCageEscapeData, NavCageEscape))

function NavCageEscape.new(ball: BasePart): NavCageEscape
	local self: NavCageEscapeData = {
		Ball = ball,
		Phase = "Break",
		_break = NavCageBreak.new(ball),
		_center = nil,
		_leaveAt = 0,
	}
	return setmetatable(self, NavCageEscape)
end

function NavCageEscape._setPhase(self: NavCageEscape, phase: Phase)
	self.Phase = phase
	self.Ball:SetAttribute("CageEscape", phase)
end

function NavCageEscape.Step(self: NavCageEscape, feet: Vector3, center: Vector3)
	self._center = center
	if self.Phase == "Break" then
		self._break:Step(feet, center)
		if self._break.Phase == "Broken" then
			self._leaveAt = Workspace:GetServerTimeNow() + Config.CageEscapeDelay
			self:_setPhase("Wait")
		end
	end
end

-- NavCrawler asks each step whether to walk it somewhere: once the beat is over, out through the hole.
function NavCageEscape.WalkTo(self: NavCageEscape): ({ Vector3 }?, Vector3?)
	if self.Phase ~= "Wait" or Workspace:GetServerTimeNow() < self._leaveAt then
		return nil, nil
	end
	local hole = self.Ball:GetAttribute("CageShatterAt")
	local center = self._center
	if typeof(hole) ~= "Vector3" or center == nil then
		self:_setPhase("Free") -- nowhere known to go: just stay
		return nil, nil
	end
	local flat = Vector3.new(hole.X - center.X, 0, hole.Z - center.Z)
	if flat.Magnitude < 1e-3 then
		self:_setPhase("Free")
		return nil, nil
	end
	local out = flat.Unit
	local gap = Vector3.new(hole.X, center.Y, hole.Z) -- where the pane stood
	local through = {
		gap - out * Config.CageEscapeRunUp, -- lined up with the hole, inside
		gap, -- in the hole
		gap + out * Config.CageEscapeSill, -- up on the plinth's lip in front of it
		gap + out * Config.CageEscapeClear, -- just outside
	}
	self:_setPhase("Out")
	return through, gap + out * Config.CageEscapeDistance
end

-- It scrambles out faster than it wanders.
function NavCageEscape.WalkSpeed(_self: NavCageEscape): number
	return Config.CageEscapeSpeed
end

function NavCageEscape.Arrived(self: NavCageEscape)
	self:_setPhase("Free")
end

function NavCageEscape.IsEmerging(_self: NavCageEscape): boolean
	return false
end

function NavCageEscape.Destroy(self: NavCageEscape)
	self._break:Destroy()
	self.Ball:SetAttribute("CageEscape", nil)
end

return NavCageEscape
