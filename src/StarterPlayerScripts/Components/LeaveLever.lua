--!strict
--[[
	LeaveLever (client component): the elevator lever that ends the night
	(ServerStorage LeverModel builds it, GameFlowService runs it). Shows what the
	server decided; it decides nothing.

	  Workspace FlowState, FlowAboard, FlowCrew   the sign and the lamp: amber
	      "2 / 4 aboard" until everyone is in, then green "PULL TO LEAVE"
	  its Pulled attribute                        the arm swings down, or back up

	  LeaveLever.new(housing, settings, onPulled) -> LeaveLever
	  lever:Step(dt)      every frame
	  lever:Destroy()

	settings (live): LeverSwing, LeverTime (GameFlowConfig).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)

local New, Children, Value = Fusion.New, Fusion.Children, Fusion.Value

local IDLE = Color3.fromRGB(60, 20, 16) -- the round isn't running
local WAITING = Color3.fromRGB(255, 150, 40)
local READY = Color3.fromRGB(70, 220, 110)

export type Settings = { LeverSwing: number, LeverTime: number }
type Piece = { Part: BasePart, Offset: CFrame }

local LeaveLever = {}
LeaveLever.__index = LeaveLever

function LeaveLever.new(housing: BasePart, settings: Settings, onPulled: (BasePart) -> ())
	local trove = Trove.new()
	local model = housing.Parent :: Instance
	local hinge = housing:GetAttribute("Hinge")
	local self = setmetatable({
		_settings = settings,
		_trove = trove,
		_housing = housing,
		_hinge = housing.CFrame * (if typeof(hinge) == "CFrame" then hinge else CFrame.identity),
		_pieces = {} :: { Piece },
		_lamp = model:FindFirstChild("Lamp") :: BasePart?,
		_swung = if housing:GetAttribute("Pulled") == true then 1 else 0, -- 0 up .. 1 pulled
		_posed = -1,
		_title = Value(""),
		_detail = Value(""),
		_color = Value(IDLE),
	}, LeaveLever)
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part:GetAttribute("Piece") == "Arm" then
			table.insert(self._pieces, { Part = part, Offset = self._hinge:ToObjectSpace(part.CFrame) })
		end
	end

	trove:Connect(housing:GetAttributeChangedSignal("Pulled"), function()
		if housing:GetAttribute("Pulled") == true then
			onPulled(housing)
		end
	end)
	for _, name in { "FlowState", "FlowAboard", "FlowCrew" } do
		trove:Connect(Workspace:GetAttributeChangedSignal(name), function()
			self:_show()
		end)
	end
	self:_show()

	trove:Add(New("SurfaceGui")({
		Name = "LeaveLever",
		Adornee = model:FindFirstChild("Sign"),
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 120,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			GiltStyle.Label({
				Name = "Title",
				Position = UDim2.fromScale(0.04, 0.08),
				Size = UDim2.fromScale(0.92, 0.52),
				FontFace = Font.new(GiltStyle.Fonts.Title.Family, Enum.FontWeight.Bold), -- readable from the doors
				TextScaled = true,
				TextColor3 = self._color,
				Text = self._title,
			}),
			GiltStyle.Label({
				Name = "Detail",
				Position = UDim2.fromScale(0.05, 0.62),
				Size = UDim2.fromScale(0.9, 0.26),
				TextScaled = true,
				Text = self._detail,
			}),
		},
	}))
	return self
end

export type LeaveLever = typeof(LeaveLever.new(nil :: any, nil :: any, nil :: any))

function LeaveLever._show(self: LeaveLever)
	local aboard, crew = Workspace:GetAttribute("FlowAboard") or 0, Workspace:GetAttribute("FlowCrew") or 0
	local title, detail, color = "", "", IDLE
	if Workspace:GetAttribute("FlowState") == "Play" and crew > 0 then
		if aboard >= crew then
			title, detail, color = "PULL TO LEAVE", "Everyone is aboard", READY
		else
			title, detail, color = string.format("%d / %d", aboard, crew), "aboard, waiting for everyone", WAITING
		end
	end
	self._title:set(title)
	self._detail:set(detail)
	self._color:set(color)
	if self._lamp then
		self._lamp.Color = color
	end
end

function LeaveLever.Step(self: LeaveLever, dt: number)
	local goal = if self._housing:GetAttribute("Pulled") == true then 1 else 0
	local step = dt / math.max(self._settings.LeverTime, 1e-3)
	self._swung += math.clamp(goal - self._swung, -step, step)
	local eased = self._swung * self._swung * (3 - 2 * self._swung)
	local angle = -math.rad(self._settings.LeverSwing) * eased -- toward you
	if angle == self._posed then
		return
	end
	self._posed = angle
	for _, piece in self._pieces do
		piece.Part.CFrame = self._hinge * CFrame.Angles(angle, 0, 0) * piece.Offset
	end
end

function LeaveLever.Destroy(self: LeaveLever)
	self._trove:Destroy()
end

return LeaveLever
