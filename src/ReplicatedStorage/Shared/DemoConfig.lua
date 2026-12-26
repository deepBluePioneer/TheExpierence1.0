--!strict
--[[
	DemoConfig: the demos, short scenes that show one feature of the game, to be
	filmed in Studio (tools/studio-checks/demo.md) or tried from the debug window
	(F4, "Demos"). DemoService places you and runs them; DemoController is your
	eyes. Studio only: players never see any of it. A new feature adds its own
	line to List.

	  DemoConfig.Of(text) -> Demo?     "Eggs" (a name in List), or any place:
	                                   "Room", "Room, Tag" or "Room, Tag, seconds"
	                                   ("Library, Carryable, 6": a painting there)

	A demo:
	  Room     where it is
	  Stand    where you start: { Door = 6 } so many studs into the room from its
	           way in (less than 0: outside it), or { Front = 16 } before what
	           Look names; nil: somewhere free in the room
	  Look     what you look at: { Tag = "Egg" } the middle of all of those in the
	           room (Nearest: the one nearest you), or { Door = 10 } a point as in
	           Stand; Up: studs higher. nil: where you walk. Follow: your eyes
	           go with the nearest thing of that tag, once there is one (Over:
	           so many studs over it; Figure: the one of that name).
	           Sweep: they go so many studs to either side of it, back and forth
	  Walk     where you go once it starts: { Door = 12 }, or { Room = "Atrium" }
	           by the way a walker takes ({ Room = "" }: the room furthest off).
	           After: seconds you wait first
	  View     "Eyes" (yours), or "Back" (a camera ahead of you, looking back)
	  Setup    steps before it starts, and Steps, at so many seconds into it:
	           { at, step, value, caption }. A step is what a service or a
	           controller gave that name (DemoService:On, DemoController:On).
	  Seconds  how long it lasts; MaxSeconds at most
]]

export type Spot = { Door: number?, Front: number?, Room: string?, Tag: string?, Nearest: boolean?, Up: number?, After: number?, Follow: string?, Over: number?, Figure: string?, Sweep: number? }
export type Step = { any } -- { at, step, value, caption }
export type Demo = {
	Name: string,
	Title: string,
	Room: string,
	Stand: Spot?,
	Look: Spot?,
	Walk: Spot?,
	View: string,
	Seconds: number,
	Setup: { Step },
	Steps: { Step },
}

local MOVES = { "show", "search", "roam", "run", "stunned" }
local ATTACKS = { { "show", 3.6 }, { "after", 4.1 }, { "search", 4.5 }, { "roam", 3.1 }, { "run", 4.5 }, { "stunned", 3.1 } }

local moves, attacks, attacksLast = {}, {}, 0
for n, tape in MOVES do
	table.insert(moves, { (n - 1) * 3.5, "Cast", tape, tape })
end
for _, e in ATTACKS do
	table.insert(attacks, { attacksLast, "CastAttack", e[1], "attack from " .. e[1] })
	attacksLast += e[2]
end

local WHOLE: Step = { 0, "EggsWhole" }
local FLAME: Step = { 0, "Hold", "Flamethrower" }
local EMPTY: Step = { 0, "Hold", "" } -- your hands

local List: { Demo } = {
	{
		Name = "Eggs", Title = "The eggs burst", Room = "Hatchery", View = "Eyes", Seconds = 14,
		Stand = { Door = -8 }, Walk = { Door = 13 }, Look = { Door = 26, Up = 1 },
		Setup = { WHOLE, EMPTY }, Steps = {},
	},
	{
		Name = "Swarm", Title = "The swarm follows", Room = "Hatchery", View = "Back", Seconds = 18,
		Stand = { Door = 4 }, Walk = { Room = "", After = 4 },
		Setup = { WHOLE, EMPTY }, Steps = { { 0, "EggsBurst", true } },
	},
	{
		Name = "FaceWeb", Title = "Shake them off", Room = "Hatchery", View = "Eyes", Seconds = 20,
		Stand = { Door = 8 }, Look = { Door = 26, Up = 2 },
		Setup = { WHOLE, EMPTY, { 0, "Shake" } },
		Steps = { { 0, "EggsBurst", true }, { 8, "Shake", 2.6, "left and right, up and down" }, { 19.8, "Shake" } },
	},
	{
		Name = "FaceWrap", Title = "Wrapped in web", Room = "Hatchery", View = "Eyes", Seconds = 24,
		Stand = { Door = 8 }, Look = { Door = 26, Up = 2 },
		Setup = { WHOLE, EMPTY, { 0, "Shake" } },
		Steps = { { 0, "EggsBurst", true } },
	},
	{
		Name = "Flame", Title = "Flamethrower on the spiders", Room = "Hatchery", View = "Eyes", Seconds = 12,
		Stand = { Door = -14 }, Look = { Door = 4, Up = 1 },
		Setup = { WHOLE, { 0, "Hold", "Flamethrower" } },
		Steps = { { 0, "EggsBurst", true }, { 2.5, "Fire", true }, { 11.5, "Fire", false } },
	},
	{
		Name = "FlameRun", Title = "Firing on the run", Room = "Atrium", View = "Eyes", Seconds = 12,
		Stand = { Door = 6 }, Walk = { Room = "", After = 3 },
		Setup = { { 0, "Hold", "Flamethrower" } },
		Steps = { { 0.5, "Fire", true, "standing" }, { 3, "Fire", true, "running" }, { 11, "Fire", false } },
	},
	{
		Name = "Scorch", Title = "Fire chars the walls and floor", Room = "HallOfFossils", View = "Eyes", Seconds = 16,
		Stand = { Front = 13 }, Look = { Tag = "Carryable", Nearest = true },
		Setup = { { 0, "Clean" }, FLAME },
		Steps = {
			{ 0.2, "Keys", "look -35 -6 0.6; look 70 0 2.4; look 0 -34 0.5; look -70 0 2.4; look 35 30 0.8; wait 1.5; S 1.4; look 0 0 0.1" },
			{ 0.8, "Fire", true }, { 6.8, "Fire", false, "and the marks stay" },
		},
	},
	{
		Name = "BurnSpiders", Title = "Spiders on fire", Room = "Hatchery", View = "Eyes", Seconds = 14,
		Stand = { Door = -14 }, Look = { Door = -4, Up = 0, Sweep = 4 },
		Setup = { WHOLE, FLAME },
		Steps = { { 0, "EggsBurst", true }, { 3, "Fire", true }, { 5.5, "Fire", false }, { 7.5, "Fire", true }, { 9.5, "Fire", false } },
	},
	{
		Name = "BurnBall", Title = "The monster runs from fire", Room = "Atrium", View = "Eyes", Seconds = 9,
		Stand = { Door = 4 }, Look = { Door = 30, Up = 3, Follow = "TentacleBall" },
		Setup = { FLAME },
		Steps = { { 0, "Ball", 26 }, { 1.4, "BallHunt", nil, "it comes for you" }, { 2, "Fire", true, "it burns, and runs" }, { 4.5, "Fire", false } },
	},
	{
		Name = "BurnPainting", Title = "A painting burns", Room = "HallOfFossils", View = "Eyes", Seconds = 16,
		Stand = { Front = 11 }, Look = { Tag = "Carryable", Nearest = true },
		Setup = { FLAME },
		Steps = { { 0.5, "Fire", true }, { 2, "Fire", false }, { 6.5, "Fire", true }, { 8, "Fire", false } },
	},
	{
		Name = "BurnCast", Title = "The cast burns, and plays on", Room = "Theater", View = "Eyes", Seconds = 21,
		Stand = { Front = 18 }, Look = { Tag = "Mascot", Up = 5, Sweep = 8 },
		Setup = { { 0, "Douse" }, FLAME, { 0, "Cast", "show" } },
		Steps = { { 0.5, "Fire", true }, { 5, "Fire", false }, { 9, "Fire", true }, { 12.5, "Fire", false } },
	},
	{
		Name = "CastWake", Title = "The cast: off, then on", Room = "Theater", View = "Eyes", Seconds = 12,
		Stand = { Front = 16 }, Look = { Tag = "Mascot", Up = 5 },
		Setup = { EMPTY, { 0, "Cast" }, { 0, "CastHome" } },
		Steps = { { 0, "CastOrder", "Off", "switched off" }, { 4, "CastOrder", "Show", "on, and performing" } },
	},
	{
		Name = "CastPatrol", Title = "The cast patrols", Room = "Theater", View = "Eyes", Seconds = 15,
		Stand = { Front = 22 }, Look = { Tag = "Mascot", Up = 5, Follow = "Mascot", Over = 5, Figure = "Dodo" },
		Setup = { EMPTY, { 0, "Cast" }, { 0, "CastHome" } },
		Steps = { { 0.5, "CastOrder", "Dodo Patrol" }, { 3, "CastOrder", "Maestro Patrol" } },
	},
	{
		Name = "CastHunt", Title = "The cast attacks", Room = "Theater", View = "Eyes", Seconds = 16,
		Stand = { Front = 26 }, Look = { Tag = "Mascot", Up = 5, Follow = "Mascot", Over = 8 },
		Setup = { EMPTY, { 0, "Cast" }, { 0, "CastHome" } },
		Steps = { { 0.5, "CastOrder", "Dodo Hunt" } },
	},
	{
		Name = "CastStates", Title = "Animatronics", Room = "Theater", View = "Eyes", Seconds = 25,
		Stand = { Front = 22 }, Look = { Tag = "Mascot", Up = 5, Follow = "Mascot", Over = 6 },
		Setup = { EMPTY, { 0, "Douse" }, { 0, "Cast" }, { 0, "CastHome" }, { 0, "CastOrder", "Off" } },
		Steps = {
			{ 0, "CastOrder", "Off", "off" }, { 3, "CastOrder", "Show", "on, and performing" }, { 7.5, "CastOrder", "Dodo Patrol", "patrolling" },
			{ 14, "CastOrder", "Maestro Hunt", "attacking" },
		},
	},
	{
		Name = "CastFlamed", Title = "Animatronic on fire", Room = "Theater", View = "Eyes", Seconds = 23,
		Stand = { Front = 26 }, Look = { Tag = "Mascot", Up = 5, Follow = "Mascot", Over = 6, Figure = "Dodo" },
		Setup = { FLAME, { 0, "Douse" }, { 0, "Cast" }, { 0, "CastHome" } },
		Steps = {
			{ 0.3, "CastOrder", "Dodo Hunt", "it comes for you" }, { 1.3, "Fire", true, "fire stops it for a moment" }, { 5.5, "Fire", false },
			{ 6, "CastOrder", "Dodo Hunt", "and it comes on" }, { 8, "Fire", true }, { 12.5, "Fire", false },
			{ 14.5, "CastOrder", "Dodo Return", "down to the machine" },
		},
	},
	{
		Name = "Show", Title = "The cast's show", Room = "Theater", View = "Eyes", Seconds = 12,
		Stand = { Front = 18 }, Look = { Tag = "Mascot", Up = 5 },
		Setup = { EMPTY, { 0, "Cast", "show" } }, Steps = {},
	},
	{
		Name = "CastMoves", Title = "The cast's behaviors", Room = "Theater", View = "Eyes", Seconds = #MOVES * 3.5,
		Stand = { Front = 18 }, Look = { Tag = "Mascot", Up = 5 },
		Setup = { EMPTY }, Steps = moves,
	},
	{
		Name = "CastAttacks", Title = "The cast's attacks", Room = "Theater", View = "Eyes", Seconds = attacksLast,
		Stand = { Front = 18 }, Look = { Tag = "Mascot", Up = 5 },
		Setup = { EMPTY }, Steps = attacks,
	},
	{
		Name = "Helmet", Title = "Inside the helmet", Room = "Atrium", View = "Eyes", Seconds = 25,
		Walk = { Room = "", After = 0.5 },
		Setup = { { 0, "Hold", "Flashlight" }, { 0, "Helmet", { Lives = 3 } } },
		Steps = {
			{ 9, "Helmet", { Lives = 2 }, "a life lost" }, { 13.5, "Helmet", { Lives = 2, Near = 0.5 }, "something is after you" },
			{ 18, "Helmet", { Lives = 1, Near = 1 }, "the last life" }, { 24.9, "Helmet" },
		},
	},
	{
		Name = "Map", Title = "The map", Room = "Atrium", View = "Eyes", Seconds = 8,
		Walk = { Room = "" },
		Setup = { { 0, "Hold", "Map" } }, Steps = {},
	},
} -- stylua: ignore

local DemoConfig = {
	-- The museum they run in, while Workspace's DemoMuseum is set before Play: small, with a Theater and a Hatchery.
	Seed = 35,
	Rooms = 10,
	MaxSeconds = 25, -- Studio's recorder stops by itself at 30
	Seconds = 6, -- how long one of any place lasts, unless it says
	Settle = 0.8, -- seconds you stand there before it starts, for the room to stream in and be drawn
	Front = 12, -- studs before what "Room, Tag" looks at
	List = List,
}

function DemoConfig.Of(text: string): Demo?
	for _, demo in List do
		if string.lower(demo.Name) == string.lower(text) then
			return demo
		end
	end
	local words = string.split(text, ",")
	for n, word in words do
		words[n] = string.match(word, "^%s*(.-)%s*$") or ""
	end
	local room, tag = words[1], words[2]
	if room == "" then
		return nil
	end
	local looks = tag ~= nil and tag ~= ""
	return {
		Name = text,
		Title = if looks then `{room}: {tag}` else room,
		Room = room,
		Stand = if looks then { Front = DemoConfig.Front } else nil,
		Look = if looks then { Tag = tag, Nearest = true } else nil,
		View = "Eyes",
		Seconds = math.clamp(tonumber(words[3]) or DemoConfig.Seconds, 1, DemoConfig.MaxSeconds),
		Setup = { EMPTY },
		Steps = {},
	}
end

return table.freeze(DemoConfig)
