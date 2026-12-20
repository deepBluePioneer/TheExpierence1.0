--!strict
--[[
	SoundMixConfig: settings of the sound mixing tools (SoundMixService,
	AudioController's live values, and the SoundMix place's stands and Mixer).
	The sounds themselves are in SoundConfig.
]]

return table.freeze({
	-- Saving (SoundMixService)
	Store = "SoundMix_v1", -- data store name
	SaveDelay = 3, -- seconds after the last edit before the draft is saved
	RetryDelay = 15, -- seconds before trying a failed save again

	-- Live values (AudioController)
	SendStep = 0.25, -- seconds between sending slider changes to the draft
	Settle = 6, -- seconds after changing a value before the server's copy may replace it

	-- The walk-through (SoundStageService)
	Stage = table.freeze({
		FirstRow = -40, -- Z of the nearest row (the spawn is at the origin)
		RowStep = 26, -- studs between rows
		StandStep = 13, -- studs between stands
		PadAt = Vector3.new(0, 0, 60), -- the pad scenes play around
		ViewDistance = 7, -- how far in front of a stand "Go to its stand" puts you
	}),

	-- The Mixer (SoundMixController): defaults of its live settings
	Mixer = table.freeze({
		Step = 0.1, -- seconds between repeats, scene one-shots and sign updates
		PromptRange = 10, -- studs
		RepeatGap = 1.5, -- seconds between plays of a repeated one-shot
		StopFade = 0.2, -- seconds a stopped loop takes to fade
		SceneFade = 0.4, -- seconds a stopped scene takes to fade
	}),
})
