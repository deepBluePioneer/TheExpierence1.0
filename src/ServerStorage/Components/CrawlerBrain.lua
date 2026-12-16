--!strict
--[[
	CrawlerBrain (server)

	The tentacle ball's decision making: a behaviour tree over the blackboard
	that CrawlerSenses fills. Each tick it writes bb.Intent, which the crawler
	turns into movement:

	  Intent.Behavior    name (published to clients; limbs react to it)
	  Intent.Goal        point to head for (or nil)
	  Intent.Direction   explicit direction (overrides Goal)
	  Intent.SpeedScale  multiplier on CrawlSpeed
	  Intent.AllowClimb  may climb walls that block it
	  Intent.Stick       hug surfaces (false = let go and fall)
	  Intent.Center      0..1 how hard to keep to the middle of a corridor
	  Intent.Repath      ask for a new path now (optionally from a nudged start)

	Priority (first that applies wins, re-checked every tick):
	  Unstuck > Lunge > Drop > Stairs > Doorway > Corridor > Chase > Search > Idle
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BT = require(ReplicatedStorage.Source.AI.BehaviorTree)

local CrawlerBrain = {}

local UP = Vector3.yAxis

local function setIntent(bb: BT.Blackboard, fields: { [string]: any })
	local intent = bb.Intent
	for key, value in fields do
		intent[key] = value
	end
end

local function routeGoal(bb: BT.Blackboard): Vector3?
	return bb.PathGoal or bb.TargetPos or bb.LastSeen
end

local function build(): BT.Node
	local unstuck = BT.Action("Unstuck", {
		Enter = function(bb)
			bb.Unsticking = true
			bb.UnstuckPhase = 1
			bb.UnstuckTimer = 0
			bb.UnstuckSide = if bb.Random:NextNumber() < 0.5 then -1 else 1
		end,
		Tick = function(bb, dt)
			local t = bb.Tuning
			bb.UnstuckTimer += dt
			local heading, right = bb.Heading, bb.Right
			local side = bb.UnstuckSide
			if bb.UnstuckPhase == 1 then
				setIntent(bb, { Behavior = "Unstuck:Back", Direction = -heading, SpeedScale = 0.8, AllowClimb = false })
				if bb.UnstuckTimer > t.UnstuckBackTime then
					bb.UnstuckPhase, bb.UnstuckTimer = 2, 0
				end
			elseif bb.UnstuckPhase == 2 then
				setIntent(bb, { Behavior = "Unstuck:Side", Direction = (right * side + heading * 0.4).Unit, SpeedScale = 0.9 })
				if bb.UnstuckTimer > t.UnstuckSideTime then
					bb.UnstuckPhase, bb.UnstuckTimer = 3, 0
				end
			elseif bb.UnstuckPhase == 3 then
				setIntent(bb, { Behavior = "Unstuck:Climb", Direction = (heading + UP).Unit, SpeedScale = 1, AllowClimb = true })
				if bb.UnstuckTimer > t.UnstuckClimbTime then
					-- Last resort: new path from a nudged start.
					setIntent(bb, { Repath = true, RepathOffset = right * side * t.UnstuckRepathNudge })
					bb.Stuck = false
					bb.StuckSampleTime = nil
					return "Success"
				end
			end
			return "Running"
		end,
		Exit = function(bb)
			bb.Unsticking = false
		end,
	})

	local lunge = BT.Action("Lunge", {
		Tick = function(bb)
			setIntent(bb, {
				Behavior = "Lunge",
				Goal = bb.TargetPos,
				SpeedScale = bb.Tuning.LungeSpeedScale,
				AllowClimb = true,
			})
			return "Running"
		end,
	})

	local drop = BT.Action("Drop", {
		Tick = function(bb)
			-- Let go of the surface and go over the edge toward a player below.
			setIntent(bb, { Behavior = "Drop", Direction = bb.Heading, SpeedScale = 1, Stick = false })
			return "Running"
		end,
	})

	local stairs = BT.Action("Stairs", {
		Tick = function(bb)
			setIntent(bb, {
				Behavior = "Stairs",
				Goal = routeGoal(bb),
				SpeedScale = bb.Tuning.StairsSpeedScale,
				AllowClimb = false, -- the steps are the way, not the walls
				Center = 0.5,
			})
			return "Running"
		end,
	})

	local doorway = BT.Action("Doorway", {
		Tick = function(bb)
			-- Line up with the middle of the opening, then go through.
			local through = bb.DoorCenter + bb.Heading * (bb.Radius + 4)
			setIntent(bb, {
				Behavior = "Doorway",
				Goal = through,
				SpeedScale = bb.Tuning.DoorSpeedScale,
				AllowClimb = false,
			})
			return "Running"
		end,
	})

	local corridor = BT.Action("Corridor", {
		Tick = function(bb)
			setIntent(bb, {
				Behavior = "Corridor",
				Goal = routeGoal(bb),
				SpeedScale = 1,
				AllowClimb = true, -- run along a wall to get past things
				Center = bb.Tuning.CorridorCentering,
			})
			return "Running"
		end,
	})

	local chase = BT.Action("Chase", {
		Tick = function(bb)
			setIntent(bb, { Behavior = "Chase", Goal = routeGoal(bb), SpeedScale = 1, AllowClimb = true, Center = 0.15 })
			return "Running"
		end,
	})

	local search = BT.Action("Search", {
		Tick = function(bb)
			local lastSeen: Vector3 = bb.LastSeen
			if (lastSeen - bb.Position).Magnitude > bb.Radius + 3 then
				setIntent(bb, { Behavior = "Search", Goal = routeGoal(bb), SpeedScale = 0.8, AllowClimb = true })
			else
				-- Got there and they're gone: circle and feel around.
				local angle = bb.Now * 0.9
				local look = Vector3.new(math.cos(angle), 0, math.sin(angle))
				setIntent(bb, { Behavior = "Search:Look", Direction = look, SpeedScale = 0.35 })
			end
			return "Running"
		end,
	})

	local idle = BT.Action("Idle", {
		Tick = function(bb)
			setIntent(bb, { Behavior = "Idle", SpeedScale = 0 })
			return "Running"
		end,
	})

	local function has(field: string): (BT.Blackboard) -> boolean
		return function(bb)
			return bb[field] == true
		end
	end

	return BT.Selector("Root", {
		BT.Sequence("UnstuckBranch", {
			BT.Condition("IsStuck", function(bb)
				return bb.Stuck == true or bb.Unsticking == true
			end),
			unstuck,
		}),
		BT.Sequence("LungeBranch", {
			BT.Condition("CloseAndVisible", function(bb)
				return bb.CanSee == true and bb.TargetDist < bb.Tuning.LungeDistance
			end),
			lunge,
		}),
		BT.Sequence("DropBranch", {
			BT.Condition("LedgeWithPlayerBelow", function(bb)
				return bb.DropAhead == true
					and bb.TargetPos ~= nil
					and bb.TargetPos.Y < bb.Position.Y - bb.Tuning.DropHeight
			end),
			drop,
		}),
		BT.Sequence("StairsBranch", { BT.Condition("OnStairs", has("StairsAhead")), stairs }),
		BT.Sequence("DoorwayBranch", { BT.Condition("DoorAhead", has("DoorAhead")), doorway }),
		BT.Sequence("CorridorBranch", {
			BT.Condition("InCorridor", function(bb)
				return bb.Context == "Corridor" and bb.Target ~= nil
			end),
			corridor,
		}),
		BT.Sequence("ChaseBranch", {
			BT.Condition("HasTarget", function(bb)
				return bb.Target ~= nil
			end),
			chase,
		}),
		BT.Sequence("SearchBranch", {
			BT.Condition("RecentlySaw", function(bb)
				return bb.LastSeen ~= nil and bb.Now - (bb.LastSeenTime or -math.huge) < bb.Tuning.SearchTime
			end),
			search,
		}),
		idle,
	})
end

-- One tree definition, shared; each enemy gets its own running instance.
local ROOT = build()

export type Brain = {
	Tree: BT.Tree,
	Tick: (self: Brain, bb: BT.Blackboard, dt: number) -> (),
}

function CrawlerBrain.new(): Brain
	local brain = {
		Tree = BT.new(ROOT),
	}
	function brain.Tick(self: Brain, bb: BT.Blackboard, dt: number)
		-- Fresh intent each tick; actions fill it in.
		bb.Intent = {
			Behavior = "Idle",
			Goal = nil,
			Direction = nil,
			SpeedScale = 1,
			AllowClimb = true,
			Stick = true,
			Center = 0,
			Repath = false,
			RepathOffset = nil,
		}
		self.Tree:Tick(bb, dt)
	end
	return brain :: Brain
end

return CrawlerBrain
