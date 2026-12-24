--!strict
--[[
	HuntTempers: some groups of rooms make the ball monster another beast. Data
	only: while it is in one, these of HuntConfig's numbers are so many times as
	much. Whoever knows which room it is in (now: the simulator) lays them over.

	  Fierce   it wants them: sees and hears further, is faster, stays on them
	           longer, and drops on whoever comes in under it
	  Wild     nobody can tell what it does next: it darts, stops dead, fakes, strays,
	           goes along walls and up to ceilings all the time
]]

return {
	Fierce = {
		Title = "Fierce",
		About = "It sees and hears further, runs faster and stays on people for longer.",
		Times = {
			SightRange = 1.25,
			WalkLoudness = 1.25,
			SweepPace = 1.15,
			StalkPace = 1.15,
			HurryPace = 1.15,
			RushPace = 1.08,
			TrailMin = 1.3,
			TrailMax = 1.3,
			ChaseMemory = 1.4,
			FakeChance = 0.5,
			LurkAttack = 1.3,
		},
	},
	Wild = {
		Title = "Wild",
		About = "It darts, stops dead, fakes and strays, and goes along walls and up to ceilings far more often.",
		Times = {
			FreezeChance = 1.8,
			FakeChance = 1.8,
			DartWeave = 1.5,
			StrayOff = 1.6,
			StrayWobble = 1.8,
			RushStray = 1.8,
			RoundChance = 1.4,
			ClimbChance = 1.6,
			HaulApartMin = 0.4,
			HaulApartMax = 0.4,
			CeilApartMin = 0.4,
			CeilApartMax = 0.4,
			GlanceMin = 0.5,
			GlanceMax = 0.5,
		},
	},
}
