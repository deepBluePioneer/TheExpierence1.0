--!strict
--[[
	BurnFeel: how a thing catches fire, burns and goes out, as plain maths over
	BurnConfig's numbers. The game's server and clients and the level viewer
	(tools/level-viewer/burning.mjs) all run it.

	  New() -> State                                   whole and cold
	  Step(settings, kind, state, hot, dt) -> string?  hot: a flame is on it. "Caught" as it catches, "Out" as it
	                                                   goes out, "Gone" as the last of it has burnt
	  InFlame(settings, fire, x, y, z, radius) -> boolean   fire: { x, y, z, dx, dy, dz, reach }, as SwarmMind's. (Walls
	                                                   are for whoever asks.)
	  Strength(settings, much, alight, dt) -> number   a fire coming up and dying down, 0 to 1
	  Rate(settings, kind, layer, much, area) -> number   particles a second of a layer, off so many square studs
	  Flicker(t) -> number                             times the light of a fire, round 1
	  Worth(fee, burn) -> number                       what is left of a painting's fee
	  Look(settings, burn) -> number, number           a painting: how far its colours have turned to Char, and
	                                                   how much of the canvas has burnt through, 0 to 1 each
]]

export type State = {
	Heat: number, -- 0 to 1: at 1 it catches
	Burn: number, -- 0 to 1: how much of it has burnt
	Left: number, -- seconds it goes on by itself
	Alight: boolean,
	Gone: boolean,
}

local BurnFeel = {}

function BurnFeel.New(): State
	return { Heat = 0, Burn = 0, Left = 0, Alight = false, Gone = false }
end

function BurnFeel.Step(settings: any, kind: string, state: State, hot: boolean, dt: number): string?
	if state.Gone then
		return nil
	end
	local rules = settings.Kinds[kind]
	local turned: string? = nil
	if hot then
		state.Heat = math.min(1, state.Heat + dt / math.max(rules.Catch, 0.001))
	elseif not state.Alight then
		state.Heat = math.max(0, state.Heat - dt / math.max(rules.Catch, 0.001))
	end
	if hot and state.Heat >= 1 then
		state.Left = rules.Lasts
		if not state.Alight then
			state.Alight = true
			turned = "Caught"
		end
	end
	if not state.Alight then
		return nil
	end
	if rules.Burn > 0 then
		state.Burn = math.min(1, state.Burn + dt / rules.Burn)
	end
	if not hot then
		state.Left -= dt
	end
	if kind == "Painting" and state.Burn >= 1 then
		state.Gone, state.Alight, state.Heat = true, false, 0
		return "Gone"
	elseif state.Left <= 0 then
		state.Alight, state.Heat = false, 0
		return "Out"
	end
	return turned
end

function BurnFeel.InFlame(settings: any, fire: { number }, x: number, y: number, z: number, radius: number): boolean
	local px, py, pz = x - fire[1], y - fire[2], z - fire[3]
	local along = math.clamp(px * fire[4] + py * fire[5] + pz * fire[6], 0, fire[7])
	local ox, oy, oz = px - fire[4] * along, py - fire[5] * along, pz - fire[6] * along
	return math.sqrt(ox * ox + oy * oy + oz * oz) <= settings.Wide + settings.Widens * along + radius
end

function BurnFeel.Strength(settings: any, much: number, alight: boolean, dt: number): number
	if alight then
		return math.min(1, much + dt / math.max(settings.Up, 0.001))
	end
	return math.max(0, much - dt / math.max(settings.Down, 0.001))
end

function BurnFeel.Rate(settings: any, kind: string, layer: any, much: number, area: number): number
	return layer.Rate * settings.Fires[kind].Rate * much * math.clamp(area / settings.Area, 0.5, 3)
end

function BurnFeel.Flicker(t: number): number
	return 1 + 0.16 * math.sin(t * 17.3) + 0.1 * math.sin(t * 29.1 + 1.7) + 0.08 * math.sin(t * 7.7 + 0.4)
end

function BurnFeel.Worth(fee: number, burn: number): number
	return if burn >= 1 then 0 else math.floor(fee * (1 - burn) / 10 + 0.5) * 10
end

function BurnFeel.Look(settings: any, burn: number): (number, number)
	local char = 1 - (1 - math.clamp(burn / math.max(settings.Through, 0.01), 0, 1)) ^ 1.6
	return char, math.clamp((burn - settings.Through) / (1 - settings.Through), 0, 1)
end

return BurnFeel
