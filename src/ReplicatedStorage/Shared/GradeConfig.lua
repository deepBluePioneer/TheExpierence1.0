--!strict
--[[
	GradeConfig: the colour grade and lighting profile of each room
	(GradeController, client).

	Colour grade: a layer on top of the level grade (LevelBuilder GRADE,
	Lighting.LevelGrade), so 0 / 0 / 0 / white changes nothing:
	  Brightness  added to the picture (-0.3..0.3; small steps go a long way)
	  Contrast    more (+) or less (-) contrast
	  Saturation  more (+) or less (-) colour; -1 is black and white
	  Tint        multiplies the picture; white = no tint

	Lighting profile (Light, optional): the room's own values for these
	settings. Anything a room leaves out stays at the level's value (read
	from Lighting once the level is built), so Light = {} is the level as
	built. Values are the real settings, not offsets; the level's own value
	is in brackets.
	  Exposure       Lighting.ExposureCompensation (level -0.86)
	  Ambient        Lighting.Ambient, the fill in the shadows (level 12,12,16)
	  Diffuse        Lighting.EnvironmentDiffuseScale, sky light on surfaces (level 0.22)
	  Fog            Atmosphere.Density, how thick the air is (level 0.42)
	  Haze           Atmosphere.Haze (level 0.15)
	  FogColor       Atmosphere.Color (level 150,156,172)
	  Glow           Bloom.Intensity (level 0.75)
	  GlowThreshold  Bloom.Threshold, how bright before it glows (level 1.35)
	OutdoorAmbient is left alone: the storm's lightning uses it.

	Looks are found by the room's name (the AmbienceZone box's Room
	attribute). A box with a Grade attribute uses that look instead. Every
	other box (the corridors, loops and bridges) uses Default.

	Tune live in the F4 window, section "Room grade", then "Print config"
	and paste the printed Looks here.
]]

export type Light = {
	Exposure: number?,
	Ambient: Color3?,
	Diffuse: number?,
	Fog: number?,
	Haze: number?,
	FogColor: Color3?,
	Glow: number?,
	GlowThreshold: number?,
}

export type Look = {
	Brightness: number,
	Contrast: number,
	Saturation: number,
	Tint: Color3,
	Light: Light,
}

-- Every lighting key, in panel order: { key, kind ("number" | "color") }.
local LIGHT_KEYS = table.freeze({
	table.freeze({ "Exposure", "number" }),
	table.freeze({ "Ambient", "color" }),
	table.freeze({ "Diffuse", "number" }),
	table.freeze({ "Fog", "number" }),
	table.freeze({ "Haze", "number" }),
	table.freeze({ "FogColor", "color" }),
	table.freeze({ "Glow", "number" }),
	table.freeze({ "GlowThreshold", "number" }),
})

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function look(
	brightness: number,
	contrast: number,
	saturation: number,
	r: number,
	g: number,
	b: number,
	light: Light?
): Look
	return table.freeze({
		Brightness = brightness,
		Contrast = contrast,
		Saturation = saturation,
		Tint = Color3.fromRGB(r, g, b),
		Light = table.freeze(light or {}),
	})
end

return table.freeze({
	Enabled = true,
	BlendTime = 1.2, -- seconds to blend into a room's look
	Accuracy = "High", -- ZonePlus check rate: Low 1 s, Medium 0.5 s, High 0.1 s, Precise every frame
	Default = "Corridor", -- look for boxes with no look of their own
	Neutral = look(0, 0, 0, 255, 255, 255), -- outside every box: no grade, the level's lighting
	LightKeys = LIGHT_KEYS,

	Looks = table.freeze({
		ArmsArmour = look(-0.02, 0.14, -0.15, 225, 235, 250, {
			Exposure = -0.86,
			Fog = 0.42,
			Haze = 0.15,
		}),
		AssyrianRooms = look(0, 0.06, 0.04, 255, 222, 196),
		Atrium = look(0, 0.04, -0.08, 210, 225, 255, {
			Exposure = -0.86,
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
		}),
		Corridor = look(-0.04, 0.04, -0.15, 222, 230, 250, {
			Exposure = -0.86,
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
		}),
		EastAsianGallery = look(0, 0.05, 0.1, 255, 226, 220),
		EgyptianHall = look(0.02, 0.05, 0.05, 255, 228, 186, {
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
		}),
		Elevator = look(0, 0, 0, 255, 255, 255, {
			Glow = 0.75,
			GlowThreshold = 1.35,
		}),
		FlightHall = look(0.02, 0.04, 0, 215, 240, 250),
		GreatHall = look(0.02, 0.06, 0.06, 255, 236, 205),
		GreekRooms = look(0.04, -0.04, -0.12, 248, 248, 255),
		Greenhouse = look(0, 0.04, 0.15, 225, 255, 225, {
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
			Glow = 0.75,
			GlowThreshold = 1.35,
		}),
		HallOfFossils = look(-0.01, 0.04, -0.2, 245, 230, 205, {
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
		}),
		HallOfLegends = look(-0.03, 0.08, -0.05, 232, 218, 255, {
			Exposure = -0.86,
			Ambient = rgb(12, 12, 16),
			Glow = 0.75,
			GlowThreshold = 1.35,
		}),
		Lobby = look(0, 0, 0, 255, 255, 255, {
			Exposure = -0.86,
			Fog = 0.42,
			Glow = 0.75,
			GlowThreshold = 1.35,
		}),
		Offices = look(0, -0.04, -0.18, 225, 250, 240, {
			Exposure = -0.86,
			Haze = 0.15,
		}),
		Warehouse = look(-0.04, 0.06, -0.22, 228, 236, 225, {
			Exposure = -0.86,
			Ambient = rgb(12, 12, 16),
			Fog = 0.42,
			Haze = 0.15,
			FogColor = rgb(150, 156, 172),
		}),
	}),
})
