--!strict
--[[
	CursorController: in Chapter places the mouse is locked to the centre of
	the screen and hidden while you play. The Hub keeps a free cursor.

	While locked it sets UserInputService.MouseBehavior every frame right after
	the camera (which also sets MouseBehavior each frame), so nothing else can
	leave the cursor loose by accident. While free in third person it leaves
	MouseBehavior to the camera, whose right-drag orbit locks the mouse while
	you drag; while free in first person (where the camera pins the mouse to
	the centre every frame) it keeps setting Default.

	The cursor is freed only while something needs clicking:
	  - the debug window is open (DebugPanelController:IsOpen());
	  - a feature asks for it: local release = CursorController:Free("Restoring")
	    and calls release() when its buttons go away.

	Iris section "Cursor": a switch to turn the lock off, and who is freeing it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Places = require(ReplicatedStorage.Source.Shared.Places)

local STEP_NAME = "CursorLock"

local place = Places.Current()
local Tuning = { Lock = place ~= nil and string.sub(place, 1, 7) == "Chapter" }

local CursorController = Knit.CreateController({ Name = "CursorController" })

-- True when the camera is in first person (Chapter 1 locks players into it,
-- CarryService), where the camera itself pins the mouse to the centre.
local function firstPerson(): boolean
	local player = Players.LocalPlayer
	if player and player.CameraMode == Enum.CameraMode.LockFirstPerson then
		return true
	end
	local camera = Workspace.CurrentCamera
	return camera ~= nil and (camera.Focus.Position - camera.CFrame.Position).Magnitude < 1
end

function CursorController:KnitInit()
	self._free = {} :: { [string]: number } -- reason -> how many holders
end

-- Frees the cursor until the returned function is called.
function CursorController:Free(reason: string): () -> ()
	self._free[reason] = (self._free[reason] or 0) + 1
	local released = false
	return function()
		if released then
			return
		end
		released = true
		local count = (self._free[reason] or 1) - 1
		self._free[reason] = if count > 0 then count else nil
	end
end

function CursorController:IsFree(): boolean
	return not Tuning.Lock or next(self._free) ~= nil or (self._debug ~= nil and self._debug:IsOpen())
end

function CursorController:KnitStart()
	self._debug = Knit.GetController("DebugPanelController")
	local wasLocked = false
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function()
		local free = self:IsFree()
		if not free then
			if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
				UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			end
		elseif wasLocked or (firstPerson() and UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default) then
			-- Third person: unlock once, then leave the mouse to the camera (forcing
			-- Default every frame fights its right-drag orbit). First person: the
			-- camera locks the mouse to the centre every frame, so keep undoing it.
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
		wasLocked = not free
		if UserInputService.MouseIconEnabled ~= free then
			UserInputService.MouseIconEnabled = free
		end
	end)
	self._debug:Register("Cursor", function()
		IrisBind.Checkbox(Tuning, "Lock", "Lock and hide the cursor in play")
		local reasons = {}
		for reason in self._free do
			table.insert(reasons, reason)
		end
		Iris.Text({ "Freed by: " .. (if #reasons > 0 then table.concat(reasons, ", ") else "nothing") })
	end)
end

return CursorController
