--!strict
--[[
	DebugPanelController (client, dev only)

	Hosts the single shared Iris "Debug" window. Features register a section
	with Register(name, draw) and get back an unregister function for their
	Trove. Toggle the window with DebugConfig.ToggleKey (F4).

	Available in Studio, or in live games for DebugConfig.AllowedUserIds.
	Includes a master "Gizmos (all)" checkbox that switches imgizmo on/off.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Input = require(ReplicatedStorage.Packages.Input)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

type Section = { Name: string, Draw: () -> () }
type ToolWindow = { Name: string, Draw: () -> (), Open: any? }

local DebugPanelController = Knit.CreateController({ Name = "DebugPanelController" })

local function isAllowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	local player = Players.LocalPlayer
	return player ~= nil and table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function DebugPanelController:KnitInit()
	self._trove = Trove.new()
	self._sections = {} :: { Section }
	self._windows = {} :: { ToolWindow } -- separate tool windows (e.g. "Audio")
	self.Enabled = isAllowed()
end

-- Adds a separate tool window, opened from a checkbox at the top of the Debug
-- window (and hidden with it on F4). `draw` fills the window's body. Returns an
-- unregister function.
function DebugPanelController:RegisterWindow(name: string, draw: () -> ()): () -> ()
	local tool: ToolWindow = { Name = name, Draw = draw, Open = nil }
	table.insert(self._windows, tool)
	return function()
		local index = table.find(self._windows, tool)
		if index then
			table.remove(self._windows, index)
		end
	end
end

-- Adds a collapsible section to the debug window. Returns an unregister function.
function DebugPanelController:Register(name: string, draw: () -> ()): () -> ()
	local section: Section = { Name = name, Draw = draw }
	table.insert(self._sections, section)
	return function()
		local index = table.find(self._sections, section)
		if index then
			table.remove(self._sections, index)
		end
	end
end

function DebugPanelController:KnitStart()
	if not self.Enabled then
		return
	end
	-- Start Iris once the first character has spawned: a spawn that lands
	-- just after Iris.Init (Chapter places load characters only when the
	-- level is built) resets PlayerGui under it and breaks its root widget.
	local player = Players.LocalPlayer
	if player.Character then
		self:_start()
	else
		self._trove:AddPromise(Promise.fromEvent(player.CharacterAdded):andThen(function()
			self:_start()
		end))
	end
end

-- True while the Debug window is showing (other controllers free the mouse for it).
function DebugPanelController:IsOpen(): boolean
	return self._visible ~= nil and self._visible:get() == true
end

function DebugPanelController:_start()
	Iris.Init()
	self._trove:Add(function()
		Iris.Shutdown()
	end)

	local visible = Iris.State(DebugConfig.StartOpen)
	self._visible = visible
	Ceive.Enabled = DebugConfig.StartGizmos
	local gizmosOn = Iris.State(DebugConfig.StartGizmos)

	local keyboard = self._trove:Construct(Input.Keyboard)
	self._trove:Connect(keyboard.KeyDown, function(key: Enum.KeyCode)
		if key == DebugConfig.ToggleKey then
			visible:set(not visible:get())
		end
	end)

	Iris:Connect(function()
		if not visible:get() then
			return
		end
		local window = Iris.Window({ "Debug  (" .. DebugConfig.ToggleKey.Name .. " to hide)" }, { isOpened = visible })
		do
			local master = Iris.Checkbox({ "Gizmos (all)" }, { isChecked = gizmosOn })
			if master.checked() or master.unchecked() then
				Ceive.Enabled = gizmosOn:get()
			end
			for _, tool in self._windows do
				Iris.PushId("window_" .. tool.Name)
				tool.Open = tool.Open or Iris.State(false)
				Iris.Checkbox({ tool.Name .. " window" }, { isChecked = tool.Open })
				Iris.PopId()
			end
			Iris.Separator()
			for _, section in self._sections do
				Iris.PushId(section.Name)
				Iris.CollapsingHeader({ section.Name })
				section.Draw()
				Iris.End()
				Iris.PopId()
			end
		end
		Iris.End()
		if window.closed() then
			visible:set(false)
		end
		for _, tool in self._windows do
			if tool.Open and tool.Open:get() then
				Iris.PushId("toolwindow_" .. tool.Name)
				local toolWindow = Iris.Window({ tool.Name }, { isOpened = tool.Open })
				tool.Draw()
				Iris.End()
				if toolWindow.closed() then
					tool.Open:set(false)
				end
				Iris.PopId()
			end
		end
	end)
end

function DebugPanelController:Destroy()
	self._trove:Destroy()
end

return DebugPanelController
