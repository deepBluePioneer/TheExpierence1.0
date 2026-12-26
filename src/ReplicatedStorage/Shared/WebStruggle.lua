--!strict
--[[
	WebStruggle: spiders on somebody's face, the web they spin over it, and the
	shaking that throws them off, as plain maths over HatchlingConfig's numbers.
	SwarmMind keeps one for each person (the game's server and the level viewer);
	the client and the viewer turn the way a head moves into shakes with Turn.

	  Free      nobody on the face. What web there is comes off in WebClear seconds
	  On        up to Grips spiders on it. Each spins: the web is whole after WebFor seconds of one of them
	  Wrapped   it was whole: stuck for WrapFor seconds, then Free. The spiders have let go

	To throw one off you do as you are asked: shake your head from side to side, or up and down, ShakeHits times from
	one end of a bar to the other. Then the next is asked for the other way. One thrown off tears WebTear of the web
	away. No more than Grips take hold in one struggle, and after it nobody leaps at you for WebRest seconds.

	  New(first) -> State              first: any whole number; whether the first shake is sideways goes by it
	  Room(state, settings, grips) -> boolean     whether one more may leap; grips: those on the face and on their way
	  Land(state)                      one has taken hold
	  Leave(state, settings)           one is off, whatever took it off
	  Hit(state, settings, ask) -> "Hit" | "Off" | nil     a shake from one end to the other, for that ask. Off: throw
	                                   one off now (and call Leave for it). nil: it does not count
	  Step(state, settings, dt) -> "Wrapped" | "Loose" | nil     what has just happened
	  Sideways(ask) -> boolean         which way an ask is to be shaken

	  Head() -> Head                   the mark on the bar: Mark -1..1 (left or down to right or up), End -1 or 1, where to next
	  Turn(head, settings, ask, right, up) -> boolean     the head turned so many degrees; true: that was a shake
]]

local QUICK = 9 -- shakes a second that count, at most: more is no head
local SAVED = 5 -- of those that may come at once, after a slow network

export type State = {
	Phase: string,
	Since: number, -- seconds in it
	On: number, -- spiders on the face
	Joined: number, -- how many took hold since it began
	Web: number, -- 0..1
	Ask: number, -- goes up by one with each spider thrown off
	Hits: number, -- shakes for this ask
	Rest: number, -- seconds nobody leaps
	Budget: number,
}
export type Head = { Mark: number, End: number, Ask: number }

local Struggle = {}

function Struggle.New(first: number): State
	return { Phase = "Free", Since = 0, On = 0, Joined = 0, Web = 0, Ask = first, Hits = 0, Rest = 0, Budget = SAVED }
end

function Struggle.Room(state: State, settings: any, grips: number): boolean
	return state.Phase ~= "Wrapped" and state.Rest <= 0 and grips < settings.Grips and state.Joined + grips - state.On < settings.Grips
end

function Struggle.Land(state: State)
	if state.Phase ~= "On" then
		state.Phase, state.Since, state.Joined, state.Hits = "On", 0, 0, 0
		state.Ask += 1
	end
	state.On += 1
	state.Joined += 1
end

function Struggle.Leave(state: State, settings: any)
	state.On = math.max(0, state.On - 1)
	if state.On == 0 and state.Phase == "On" then
		state.Phase, state.Since, state.Joined = "Free", 0, 0
		state.Rest = settings.WebRest
	end
end

function Struggle.Sideways(ask: number): boolean
	return ask % 2 == 0
end

function Struggle.Hit(state: State, settings: any, ask: number): string?
	if state.Phase ~= "On" or ask ~= state.Ask or state.Budget < 1 then
		return nil
	end
	state.Budget -= 1
	state.Hits += 1
	if state.Hits < settings.ShakeHits then
		return "Hit"
	end
	state.Hits = 0
	state.Ask += 1
	state.Web = math.max(0, state.Web - settings.WebTear)
	return "Off"
end

function Struggle.Step(state: State, settings: any, dt: number): string?
	state.Since += dt
	state.Rest = math.max(0, state.Rest - dt)
	state.Budget = math.min(SAVED, state.Budget + dt * QUICK)
	if state.Phase == "On" then
		state.Web = math.min(1, state.Web + dt * state.On / settings.WebFor)
		if state.Web >= 1 then
			state.Phase, state.Since, state.On, state.Joined, state.Hits = "Wrapped", 0, 0, 0, 0
			state.Rest = settings.WrapFor + settings.WebRest
			return "Wrapped"
		end
	elseif state.Phase == "Wrapped" then
		if state.Since >= settings.WrapFor then
			state.Phase, state.Since = "Free", 0
			return "Loose"
		end
	else
		state.Web = math.max(0, state.Web - dt / settings.WebClear)
	end
	return nil
end

-- ---------------------------------------------------------------- A head
function Struggle.Head(): Head
	return { Mark = 0, End = 1, Ask = -1 }
end

function Struggle.Turn(head: Head, settings: any, ask: number, right: number, up: number): boolean
	if head.Ask ~= ask then
		head.Ask, head.Mark, head.End = ask, 0, 1
	end
	local along, across = right, up
	if not Struggle.Sideways(ask) then
		along, across = up, right
	end
	if math.abs(along) <= math.abs(across) then -- not the way it was asked
		return false
	end
	head.Mark = math.clamp(head.Mark + along / settings.ShakeWide, -1, 1)
	if head.Mark * head.End < 1 then
		return false
	end
	head.End = -head.End
	return true
end

return Struggle
