--!strict
--[[
	Tunables for the tentacle ball enemy's Verlet limbs (visual only).
	Any number/boolean/Color3 here can be overridden per ball with an attribute of
	the same name on the tagged ball part (e.g. ball:SetAttribute("LimbCount", 50)).

	Debug gizmos: set the attribute TentacleBallDebug = true on Workspace (or on one
	ball) to draw velocity, forward direction, ground contact and limb chains.
]]

return table.freeze({
	-- Limb layout
	LimbCount = 36,
	Segments = 4, -- segments per limb (points = Segments + 1)
	MinLength = 3, -- total limb length range, studs
	MaxLength = 9,
	LengthJitter = 0.25, -- per-segment length variation (0..1)
	Seed = 1337, -- same seed = same limbs on every client

	-- Look
	Thickness = 0.35, -- at the root
	TipThickness = 0.12,
	JointScale = 1.5, -- joint sphere size relative to segment thickness
	LimbColor = Color3.fromRGB(38, 30, 34),
	JointColor = Color3.fromRGB(92, 58, 60),

	-- Physics
	Gravity = 120, -- studs/s^2 (lighter than workspace gravity so limbs float a bit)
	Damping = 0.965, -- velocity kept per step
	Iterations = 4, -- constraint relaxation passes per step
	Stiffness = 0.06, -- pull toward sticking straight out (0 = fully limp)
	BendRatio = 0.55, -- how far a joint can fold (0 = fully, 1 = never)
	GroundFriction = 0.6, -- 0..1 horizontal velocity removed on ground contact
	BodyMargin = 0.15, -- keep points this far outside the ball surface

	-- Creepy twitching
	TwitchChance = 0.004, -- per limb per step
	TwitchStrength = 0.6, -- studs of instant offset at the tip

	-- Stepping and level of detail
	StepRate = 60, -- fixed physics steps per second
	MaxStepsPerFrame = 4,
	HalfRateDistance = 120, -- beyond this (camera distance) step at half rate
	FreezeDistance = 300, -- beyond this, stop simulating and rendering updates

	-- Debug
	Debug = false,
	DebugVelocityScale = 0.4, -- arrow length per stud/s
	DebugLookAhead = 8, -- studs ahead of the ball for the "forward location" marker
})
