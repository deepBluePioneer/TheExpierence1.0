--!strict
--[[
	HuntMoves: every move the hunting ball picks at random, one line each. The
	server's MoveDeck picks from it; what a move needs (room, a ceiling, someone
	in sight) is up to the code that makes it. Distances, speeds and times are in
	HuntConfig.

	A new move: a line here, and where it is made: deck:Pick or deck:May. A new
	scare: a line here and a file in ServerStorage/Components/Scares.

	  Name    how the code calls it
	  Group   Scare | Approach | Surprise: one of them is picked, by its Share
	          against the others'. Search | Show: each by itself, made or not:
	          Share is the chance, 0 to 1
	  Title, About   in words
	  On      it may be made at all
	  From    the least strength of the monster (HuntConfig.Strength), 0 to 1
	  Rest    seconds before it may come again
	  After   it has to learn this one: Count times something players do
	          (MoveDeck.Count), or by itself after Minutes
	  Learn   its Share is so many Times as much once a habit of the players is at its
	          strongest (HuntHabits: Hide | Exit | Up)

	A group that Varies never makes the same move twice running if there is another, and
	rather one it hasn't made for a while.
]]

export type Move = {
	Name: string,
	Group: string,
	Title: string,
	About: string,
	On: boolean,
	Share: number,
	From: number,
	Rest: number,
	After: { Count: number, Minutes: number }?,
	Learn: { Habit: string, Times: number }?,
}

local HuntMoves = {}

HuntMoves.Groups = {
	{ Name = "Scare", Title = "Scares, while it is away", Varies = true },
	{ Name = "Approach", Title = "Once it sees someone from afar", Varies = false },
	{ Name = "Surprise", Title = "After a while right behind someone", Varies = true },
	{ Name = "Search", Title = "While it searches", Varies = false },
	{ Name = "Show", Title = "To show what it can do", Varies = false },
}

HuntMoves.List = {
	{ Name = "Show", Group = "Scare", Title = "Shows itself", About = "Stands in the next room where they can see it, until they look.", On = true, Share = 2, From = 0, Rest = 0 },
	{ Name = "Haunt", Group = "Scare", Title = "Flickers their lights", About = "Paces about in the next room, out of their sight.", On = true, Share = 4, From = 0, Rest = 0 },
	{ Name = "Lurk", Group = "Scare", Title = "Waits on the ceiling", About = "Hangs in the next room until someone comes in under it. Then it may attack.", On = true, Share = 4, From = 0, Rest = 0, Learn = { Habit = "Up", Times = 0.3 } },
	{ Name = "Dart", Group = "Scare", Title = "Darts across a doorway", About = "Waits beside one until they look, then shoots past it and is gone.", On = true, Share = 4, From = 0, Rest = 60 },
	{ Name = "Feel", Group = "Scare", Title = "A limb round the door frame", About = "It stays out of sight. The limb slips back once they look at it.", On = true, Share = 4, From = 0, Rest = 60 },
	{ Name = "Follow", Group = "Scare", Title = "Follows them along the ceiling", About = "From room to room behind their back, the lights steady. Stops dead if they turn.", On = true, Share = 4, From = 0.2, Rest = 90, Learn = { Habit = "Up", Times = 0.3 } },

	{ Name = "Straight", Group = "Approach", Title = "Straight at them", About = "The shortest way.", On = true, Share = 1, From = 0, Rest = 0 },
	{ Name = "Aside", Group = "Approach", Title = "A dart aside first", About = "Jumps to one side, then comes at them.", On = true, Share = 3, From = 0, Rest = 0 },
	{ Name = "Ahead", Group = "Approach", Title = "Off, to come from ahead", About = "Slips away and meets them from in front.", On = true, Share = 2, From = 0, Rest = 0 },

	{ Name = "Pass", Group = "Surprise", Title = "Runs past them", About = "Overtakes, and turns on them.", On = true, Share = 1, From = 0, Rest = 0 },
	{ Name = "OtherWay", Group = "Surprise", Title = "Takes another way", About = "Leaves them and waits further on.", On = true, Share = 2, From = 0, Rest = 0 },
	{ Name = "Pause", Group = "Surprise", Title = "Lets them run", About = "Stops dead, and watches.", On = true, Share = 0.5, From = 0, Rest = 0 },

	{ Name = "CheckHiding", Group = "Search", Title = "Checks a cabinet", About = "Opens one near where it searches. Learned from people who hide.", On = true, Share = 0.45, From = 0, Rest = 0, After = { Count = 3, Minutes = 4 }, Learn = { Habit = "Hide", Times = 3 } },
	{ Name = "DoubleBack", Group = "Search", Title = "Turns back", About = "Back to the spot it just left. Learned from searches that found no one.", On = true, Share = 0.35, From = 0, Rest = 0, After = { Count = 2, Minutes = 7 } },
	{ Name = "CutOff", Group = "Search", Title = "Cuts them off", About = "Round the side of where they went; the chance is for every second. Learned from chases it lost.", On = true, Share = 0.5, From = 0, Rest = 0, After = { Count = 3, Minutes = 10 } },
	{ Name = "Ambush", Group = "Search", Title = "Lies in ambush", About = "At a corner ahead of them, instead of resting. Learned from noises that led to nothing.", On = true, Share = 0.5, From = 0, Rest = 0, After = { Count = 3, Minutes = 13 } },

	{ Name = "Haul", Group = "Show", Title = "Hauls itself along walls", About = "Down a long straight, where someone sees it.", On = true, Share = 0.9, From = 0, Rest = 0 },
	{ Name = "Climb", Group = "Show", Title = "Goes up to the ceiling", About = "Where someone sees it.", On = true, Share = 0.7, From = 0, Rest = 0, Learn = { Habit = "Up", Times = 0.3 } },
	{ Name = "Dangle", Group = "Show", Title = "Dangles its limbs", About = "When it rests on a ceiling, for someone to walk into.", On = true, Share = 0.7, From = 0, Rest = 0 },
} :: { Move }

-- Copies of them all by name, to change (HuntConfig.For puts them in Moves).
function HuntMoves.New(): { [string]: Move }
	local all = {}
	for _, move in HuntMoves.List do
		all[move.Name] = table.clone(move)
	end
	return all
end

return HuntMoves
