--!strict
--[[
	WaitingKey (client component): a key waiting to be taken. While its Revealed
	attribute is true it bobs up and down, easing in from rest.

	  WaitingKey.new(model, settings) -> WaitingKey   one per tagged Key (KeyController)
	  key:Step(dt)                                    every frame
	  key:Destroy()

	settings (live): BobHeight, BobTime, BobEase (KeyConfig).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

export type Settings = { BobHeight: number, BobTime: number, BobEase: number }

local WaitingKey = {}
WaitingKey.__index = WaitingKey

function WaitingKey.new(model: Model, settings: Settings)
	local rest: { [BasePart]: CFrame } = {}
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part.Name ~= PromptLocation.Name then -- the prompt stays still
			rest[part] = part.CFrame
		end
	end
	return setmetatable({
		_model = model,
		_settings = settings,
		_rest = rest,
		_amount = 0, -- 0 = still, 1 = full bob
		_phase = 0,
	}, WaitingKey)
end

export type WaitingKey = typeof(WaitingKey.new(nil :: any, nil :: any))

function WaitingKey.Step(self: WaitingKey, dt: number)
	local goal = if self._model:GetAttribute("Revealed") == true then 1 else 0
	if goal == 0 and self._amount < 0.01 then
		self._phase = 0 -- it starts from rest
		return
	end
	local settings = self._settings
	self._amount += (goal - self._amount) * (1 - math.exp(-settings.BobEase * dt))
	self._phase += dt * 2 * math.pi / math.max(settings.BobTime, 0.1)
	local up = Vector3.yAxis * (math.sin(self._phase) * settings.BobHeight * self._amount)
	for part, rest in self._rest do
		part.CFrame = rest + up
	end
end

function WaitingKey.Destroy(self: WaitingKey)
	table.clear(self._rest)
end

return WaitingKey
