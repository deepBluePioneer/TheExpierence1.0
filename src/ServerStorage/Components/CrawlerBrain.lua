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
	  Intent.NavTarget   route somewhere other than the player (flank / search)
	  Intent.Erratic     0..1+ how unpredictable the pace and line are
	  Intent.Roll        roll like a ball instead of crawling

	  Intent.Lane        a Door: keep to its centre line (lateral correction)
	  Intent.FloorOnly   hold only the floor (don't cling to door frames)

	Priority (first that applies wins, re-checked every tick):
	  Unstuck > Strike > Lunge > Drop > Doorway > DoorWait > Prowl > CheckHide > Roll > Stairs > Corridor > Chase > Search > Idle

	CheckHide: CrawlerHide set bb.HideSuspect (it saw someone hide, its probe
	touched an occupied cabinet, or it's searching near one). It goes to the
	spot's front, faces it and pries for HidePryTime, then sets bb.HideFlushNow
	(CrawlerHide pulls whoever is inside out).

	DoorWait: the only route to the player is through a closed door, so it
	waits at the door (and repaths the moment any door changes). Prowl: no
	route at all, so it creeps around nearby instead of ramming a wall.
	Unstuck counts its failures in bb.UnstuckFailures; CrawlerRecovery takes
	over after RecoverAfterUnstucks of them.

	Strike: a player in sight between StrikeMinRange and StrikeMaxRange,
	facing it (StrikeNeedsLook / StrikeLookDot), and the cooldown over: it stops, faces them and CrawlerStrike fires a volley
	of limbs at them (bb.StrikeRequest -> bb.Striking until it's done).

	Chase sometimes flanks (routes around to the player's side) when it can't
	see them. Search guesses where they went, then sweeps random spots nearby.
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

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- A random reachable-looking spot around `center` (pathfinding decides if it is).
local function randomSpotNear(bb: BT.Blackboard, center: Vector3, radius: number): Vector3
	local angle = bb.Random:NextNumber() * math.pi * 2
	local distance = radius * bb.Random:NextNumber(0.35, 1)
	return center + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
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
				setIntent(bb, { Behavior = "Unstuck:Back", Direction = -heading, SpeedScale = 0.8, AllowClimb = false, Erratic = 0 })
				if bb.UnstuckTimer > t.UnstuckBackTime then
					bb.UnstuckPhase, bb.UnstuckTimer = 2, 0
				end
			elseif bb.UnstuckPhase == 2 then
				setIntent(bb, { Behavior = "Unstuck:Side", Direction = (right * side + heading * 0.4).Unit, SpeedScale = 0.9, Erratic = 0 })
				if bb.UnstuckTimer > t.UnstuckSideTime then
					bb.UnstuckPhase, bb.UnstuckTimer = 3, 0
				end
			elseif bb.UnstuckPhase == 3 then
				setIntent(bb, { Behavior = "Unstuck:Climb", Direction = (heading + UP).Unit, SpeedScale = 1, AllowClimb = true, Erratic = 0 })
				if bb.UnstuckTimer > t.UnstuckClimbTime then
					-- Last resort: new path from a nudged start.
					setIntent(bb, { Repath = true, RepathOffset = right * side * t.UnstuckRepathNudge })
					bb.UnstuckFailures = (bb.UnstuckFailures or 0) + 1
					bb.Stuck = false
					bb.StuckSampleTime = nil
					return "Failure" -- done: carry on with the next behaviour this tick (Repath stays set)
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
				Erratic = bb.Tuning.LungeErratic,
			})
			return "Running"
		end,
	})

	local drop = BT.Action("Drop", {
		Tick = function(bb)
			-- Let go of the surface and go over the edge toward a player below.
			setIntent(bb, { Behavior = "Drop", Direction = bb.Heading, SpeedScale = 1, Stick = false, Erratic = 0 })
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
				Erratic = 0.3,
			})
			return "Running"
		end,
	})

	-- Doorways: commit to one door, get to a point straight in front of it, then
	-- go through in a straight lane (floor only, centred, no swerving or
	-- climbing), and remember it once through so it isn't re-detected.
	local doorway = BT.Action("Doorway", {
		Enter = function(bb)
			bb.ActiveDoor = bb.DoorFound
			bb.DoorPhase = "Approach"
			bb.DoorTimer = 0
		end,
		Tick = function(bb, dt)
			local t = bb.Tuning
			local door = bb.ActiveDoor
			if door == nil then
				return "Failure"
			end
			bb.DoorTimer += dt
			local radius: number = bb.Radius
			local relative = flat(bb.Position - door.Center)
			local along = relative:Dot(door.Normal) -- < 0 before the door, > 0 past it
			local lateral = relative:Dot(door.Across)
			local slack = math.max((door.Width - radius * 2) / 2, 0.3) -- room to spare each side
			local finished = function()
				bb.LastDoorCenter = door.Center
				bb.DoorCooldownUntil = bb.Now + t.DoorCooldown
				bb.ActiveDoor = nil
			end

			if along > door.Depth / 2 + radius + 1 then
				finished()
				return "Failure" -- through: fall through to the next behaviour this same tick
			end
			if bb.DoorTimer > t.DoorCommitTime then
				finished() -- couldn't make it; let unstuck/pathing deal with it
				return "Failure"
			end

			-- Lined up (well inside the opening's lane) and close: go through.
			local lined = math.abs(lateral) < slack * 0.6
			if bb.DoorPhase == "Approach" and lined and along > -(door.Depth / 2 + radius + t.DoorApproachDistance + 1) then
				bb.DoorPhase = "Pass"
			elseif bb.DoorPhase == "Pass" and math.abs(lateral) > slack + 0.5 and along < -door.Depth / 2 then
				bb.DoorPhase = "Approach" -- drifted off before entering: line up again
			end

			if bb.DoorPhase == "Approach" then
				local approach = door.Center - door.Normal * (door.Depth / 2 + radius + t.DoorApproachDistance)
				approach = Vector3.new(approach.X, bb.Position.Y, approach.Z)
				setIntent(bb, {
					Behavior = "Doorway:Approach",
					Goal = approach,
					SpeedScale = t.DoorSpeedScale,
					AllowClimb = false,
					Erratic = 0,
				})
			else
				setIntent(bb, {
					Behavior = "Doorway:Pass",
					Direction = door.Normal,
					Lane = door,
					FloorOnly = true,
					SpeedScale = t.DoorPassSpeedScale,
					AllowClimb = false,
					Erratic = 0,
				})
			end
			return "Running"
		end,
		Exit = function(bb)
			bb.ActiveDoor = nil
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
				Erratic = 0.7,
			})
			return "Running"
		end,
	})

	local roll = BT.Action("Roll", {
		Tick = function(bb)
			setIntent(bb, {
				Behavior = "Roll",
				Goal = routeGoal(bb),
				SpeedScale = bb.Tuning.RollSpeedScale,
				Roll = true,
				Erratic = 0.4,
			})
			return "Running"
		end,
	})

	local chase = BT.Action("Chase", {
		Tick = function(bb)
			local t = bb.Tuning
			local now: number = bb.Now
			-- Can't see them: sometimes go around and come at them from the side.
			if bb.CanSee then
				bb.FlankUntil = nil
			elseif bb.FlankUntil == nil and bb.Random:NextNumber() < t.FlankChance * (bb.ThinkDt or 0.1) then
				local toTarget = flat(bb.TargetPos - bb.Position)
				if toTarget.Magnitude > t.FlankDistance then
					local side = if bb.Random:NextNumber() < 0.5 then -1 else 1
					local across = UP:Cross(toTarget.Unit)
					bb.FlankPoint = bb.Position + toTarget * 0.6 + across * (side * t.FlankDistance)
					bb.FlankUntil = now + t.FlankTime
				end
			end
			local flankPoint: Vector3? = bb.FlankPoint
			if bb.FlankUntil and now < bb.FlankUntil and flankPoint and (flankPoint - bb.Position).Magnitude > bb.Radius + 3 then
				setIntent(bb, {
					Behavior = "Chase:Flank",
					NavTarget = flankPoint,
					Goal = bb.PathGoal or flankPoint,
					SpeedScale = 1.1,
					AllowClimb = true,
					Erratic = 1,
				})
				return "Running"
			end
			bb.FlankUntil = nil

			setIntent(bb, { Behavior = "Chase", Goal = routeGoal(bb), SpeedScale = 1, AllowClimb = true, Center = 0.15, Erratic = 1 })
			return "Running"
		end,
	})

	-- Lost them: first guess where they were heading, then sweep random spots
	-- around the last sighting (each found by pathfinding, so it takes other routes).
	local search = BT.Action("Search", {
		Enter = function(bb)
			if bb.SearchFor == bb.LastSeenTime then
				return -- same sighting: keep searching where we were
			end
			local t = bb.Tuning
			bb.SearchFor = bb.LastSeenTime
			bb.SearchPhase = "Predict"
			bb.SearchPoint = bb.LastSeen + (bb.LastSeenVelocity or Vector3.zero) * t.SearchPredictTime
			bb.SearchPointUntil = bb.Now + t.SearchPointTime
		end,
		Tick = function(bb)
			local t = bb.Tuning
			local point: Vector3 = bb.SearchPoint
			local reached = flat(point - bb.Position).Magnitude < bb.Radius + 3
			if reached or bb.Now > bb.SearchPointUntil then
				bb.SearchPhase = "Sweep"
				point = randomSpotNear(bb, bb.LastSeen, t.SearchSweepRadius)
				bb.SearchPoint = point
				bb.SearchPointUntil = bb.Now + t.SearchPointTime
			end
			setIntent(bb, {
				Behavior = "Search:" .. bb.SearchPhase,
				NavTarget = point,
				Goal = bb.PathGoal or point,
				SpeedScale = bb.Random:NextNumber(0.6, 1.1),
				AllowClimb = true,
				Erratic = 0.9,
			})
			return "Running"
		end,
	})

	local function wantsToRoll(bb: BT.Blackboard): boolean
		local t = bb.Tuning
		local now: number = bb.Now
		local open = t.RollEnabled
			and bb.Target ~= nil
			and bb.TargetDist > t.RollMinDistance
			and not bb.StairsAhead
			and not bb.DoorAhead
			and not bb.DropAhead
		if bb.RollUntil then
			if open and now < bb.RollUntil then
				return true
			end
			bb.RollUntil = nil
			bb.RollCooldownUntil = now + t.RollCooldown
			return false
		end
		if open and now >= (bb.RollCooldownUntil or 0) and bb.Random:NextNumber() < t.RollChance * (bb.ThinkDt or 0.1) then
			bb.RollUntil = now + bb.Random:NextNumber(t.RollMinTime, t.RollMaxTime)
			return true
		end
		return false
	end

	-- The way is shut: go to the closed door's front and lurk there.
	local doorWait = BT.Action("DoorWait", {
		Tick = function(bb)
			local door = bb.DoorWait
			local toFront = flat(door.Front - bb.Position)
			if toFront.Magnitude > bb.Radius * 0.5 + 1.5 then
				setIntent(bb, { Behavior = "DoorWait:Go", Goal = bb.PathGoal or door.Front, SpeedScale = 0.8, AllowClimb = false, Erratic = 0.4 })
			else
				setIntent(bb, { Behavior = "DoorWait", Direction = door.Facing, SpeedScale = 0, AllowClimb = false, Erratic = 0 })
			end
			return "Running"
		end,
	})

	-- No route at all: creep between spots close by (not into the wall it can't get through).
	local prowl = BT.Action("Prowl", {
		Tick = function(bb)
			local t = bb.Tuning
			local now: number = bb.Now
			local spot: Vector3? = bb.ProwlSpot
			if spot == nil or now >= (bb.ProwlUntil or 0) or flat(spot - bb.Position).Magnitude < bb.Radius + 1 then
				spot = randomSpotNear(bb, bb.Position, t.ProwlRadius)
				bb.ProwlSpot = spot
				bb.ProwlUntil = now + t.ProwlSpotTime
			end
			setIntent(bb, { Behavior = "Prowl", Goal = spot, SpeedScale = t.ProwlSpeedScale, AllowClimb = true, Center = 0.4, Erratic = 0.6 })
			return "Running"
		end,
	})

	local idle = BT.Action("Idle", {
		Tick = function(bb)
			setIntent(bb, { Behavior = "Idle", SpeedScale = 0, Erratic = 0 })
			return "Running"
		end,
	})

	-- Go to a suspected hiding spot and pry it open.
	local checkHide = BT.Action("CheckHide", {
		Tick = function(bb)
			local t = bb.Tuning
			local suspect = bb.HideSuspect
			local toFront = flat(suspect.Front - bb.Position)
			if toFront.Magnitude > bb.Radius * 0.5 + t.HidePryReach then
				bb.HidePryStart = nil
				setIntent(bb, {
					Behavior = "CheckHide:Go",
					NavTarget = suspect.Front,
					Goal = bb.PathGoal or suspect.Front,
					SpeedScale = t.HideCheckSpeedScale,
					AllowClimb = true,
					Erratic = 0.4,
				})
				return "Running"
			end
			bb.HidePryStart = bb.HidePryStart or bb.Now
			local toSpot = flat(suspect.Center - bb.Position)
			setIntent(bb, {
				Behavior = "CheckHide:Pry",
				Direction = if toSpot.Magnitude > 1e-3 then toSpot.Unit else nil,
				SpeedScale = 0,
				Erratic = 0,
			})
			if bb.Now - bb.HidePryStart >= t.HidePryTime then
				bb.HideFlushNow = true
				return "Success"
			end
			return "Running"
		end,
	})

	-- Stand still facing the player while CrawlerStrike runs the volley.
	local strike = BT.Action("Strike", {
		Enter = function(bb)
			bb.StrikeRequest = true
		end,
		Tick = function(bb)
			if bb.Striking ~= true and bb.StrikeRequest ~= true then
				return "Success"
			end
			local look: Vector3? = bb.TargetPos or bb.LastSeen
			local toward = if look then flat(look - bb.Position) else Vector3.zero
			setIntent(bb, {
				Behavior = "Strike",
				Direction = if toward.Magnitude > 1e-3 then toward.Unit else nil,
				SpeedScale = 0,
				AllowClimb = false,
				Center = 0,
				Erratic = 0,
			})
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
		BT.Sequence("StrikeBranch", {
			BT.Condition("CanStrike", function(bb)
				if bb.Striking == true then
					return true
				end
				local t = bb.Tuning
				return t.StrikeEnabled == true
					and bb.CanSee == true
					and bb.TargetDist >= t.StrikeMinRange
					and bb.TargetDist <= t.StrikeMaxRange
					and bb.Now >= (bb.StrikeReadyAt or 0)
					and (t.StrikeNeedsLook ~= true or (bb.TargetFacing or -1) >= t.StrikeLookDot)
					and bb.Context ~= "Doorway"
					and bb.Context ~= "Stairs"
					and bb.Random:NextNumber() < t.StrikeChance
			end),
			strike,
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
		BT.Sequence("DoorwayBranch", {
			BT.Condition("DoorAheadOrCommitted", function(bb)
				return bb.ActiveDoor ~= nil or bb.DoorAhead == true
			end),
			doorway,
		}),
		BT.Sequence("DoorWaitBranch", {
			BT.Condition("BehindClosedDoor", function(bb)
				return bb.DoorWait ~= nil and bb.CanSee ~= true
			end),
			doorWait,
		}),
		BT.Sequence("ProwlBranch", {
			BT.Condition("NoRoute", function(bb)
				return bb.RouteBlocked == true and bb.CanSee ~= true
			end),
			prowl,
		}),
		BT.Sequence("CheckHideBranch", {
			BT.Condition("SuspectsHidingSpot", function(bb)
				return bb.HideSuspect ~= nil and bb.CanSee ~= true and bb.HideFlushNow ~= true
			end),
			checkHide,
		}),
		BT.Sequence("RollBranch", { BT.Condition("WantsToRoll", wantsToRoll), roll }),
		BT.Sequence("StairsBranch", { BT.Condition("OnStairs", has("StairsAhead")), stairs }),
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
			NavTarget = nil,
			Erratic = 1,
			Roll = false,
			Lane = nil,
			FloorOnly = false,
		}
		self.Tree:Tick(bb, dt)
	end
	return brain :: Brain
end

return CrawlerBrain
