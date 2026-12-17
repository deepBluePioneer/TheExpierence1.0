--!strict
--[[
	CrawlerHide (server)

	How the tentacle ball deals with hiding players (Simulation/Hiding):

	  Visible(root)  Cabinet hiders can't be seen at all. Crawlspace hiders
	                 only within HideRevealDistance ("revealed": it sees them
	                 through the gap under the table).
	  Suspicion      bb.HideSuspect = { Id, Spot, Front, Center, Until } is a spot
	                 it wants to check. It suspects a spot when:
	                   - it saw a player moments (HideSawWindow) before they hid,
	                     near where it last saw them (HideSawRadius)
	                   - while searching, a cabinet is nearby (HideSearchCheckChance
	                     per second, each spot at most once per HideCheckCooldown)
	                   - its probe tentacle touched an occupied cabinet (CrawlerProbe)
	  Prying         the brain's CheckHide goes to the spot's front and pries for
	                 HidePryTime (bb.HidePryStart); then bb.HideFlushNow, and this
	                 pulls whoever is inside out (HidingSpots.Flush).
	  Crawlspace     a revealed crawlspace hider within HideGrabDistance is
	                 dragged out at once.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)

local CrawlerHide = {}
CrawlerHide.__index = CrawlerHide

export type Suspect = { Id: string, Spot: BasePart, Front: Vector3, Center: Vector3, Until: number }

type HideData = {
	Radius: number,
	_tuning: { [string]: any },
	_rng: Random,
	_noticed: { [Instance]: number }, -- root -> HideSince already handled
	_pried: string?, -- the suspect id Pry() was sent for
	_grabbedAt: { [string]: number },
}

export type CrawlerHide = typeof(setmetatable({} :: HideData, CrawlerHide))

function CrawlerHide.new(radius: number, tuning: { [string]: any }): CrawlerHide
	HidingSpots.Watch()
	local self: HideData = {
		Radius = radius,
		_tuning = tuning,
		_rng = Random.new(),
		_noticed = {},
		_pried = nil,
		_grabbedAt = {},
	}
	return setmetatable(self, CrawlerHide)
end

-- Can a ball at `position` see this player's root at all, and is that because it
-- got close enough to see under their crawlspace?
function CrawlerHide.Visible(root: BasePart, position: Vector3, tuning: { [string]: any }): (boolean, boolean)
	local id, kind = HidingSpots.StateOf(root)
	if id == "" then
		return true, false
	end
	if kind == "Crawlspace" and (root.Position - position).Magnitude <= tuning.HideRevealDistance then
		return true, true
	end
	return false, false
end

function CrawlerHide.Suspect(spot: BasePart, radius: number, now: number, time: number): Suspect
	return {
		Id = HidingSpots.Id(spot),
		Spot = spot,
		Front = HidingSpots.Front(spot, radius),
		Center = spot.Position,
		Until = now + time,
	}
end

function CrawlerHide._suspect(self: CrawlerHide, bb: { [string]: any }, spot: BasePart, now: number)
	bb.HideSuspect = CrawlerHide.Suspect(spot, self.Radius, now, self._tuning.HideSuspectTime)
	bb.HidePryStart = nil
	self._pried = nil
end

-- Saw someone just before they hid: that's the spot to check.
function CrawlerHide._noticeHiding(self: CrawlerHide, bb: { [string]: any }, now: number)
	local t = self._tuning
	local lastSeen: Vector3? = bb.LastSeen
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root == nil or not root:IsA("BasePart") then
			continue
		end
		local id, _, since = HidingSpots.StateOf(root)
		if id == "" or self._noticed[root] == since then
			continue
		end
		self._noticed[root] = since
		local spot = HidingSpots.ById(id)
		if spot and lastSeen and bb.LastSeenRoot == root
			and since - (bb.LastSeenTime or -math.huge) <= t.HideSawWindow
			and (spot.Position - lastSeen).Magnitude <= t.HideSawRadius
		then
			self:_suspect(bb, spot, now)
		end
	end
end

-- Searching: sometimes check a cabinet on the way.
function CrawlerHide._searchCheck(self: CrawlerHide, bb: { [string]: any }, now: number, dt: number, position: Vector3)
	local t = self._tuning
	local behavior = bb.Intent and bb.Intent.Behavior
	if typeof(behavior) ~= "string" or string.sub(behavior, 1, 6) ~= "Search" then
		return
	end
	if self._rng:NextNumber() >= t.HideSearchCheckChance * dt then
		return
	end
	local checked: { [string]: number } = bb.HideChecked
	local best, bestDistance = nil, t.HideSearchCheckRadius
	for spot in HidingSpots.All() do
		if spot.Parent == nil or HidingSpots.Type(spot) ~= "Cabinet" then
			continue
		end
		local id = HidingSpots.Id(spot)
		if now - (checked[id] or -math.huge) < t.HideCheckCooldown then
			continue
		end
		local distance = (spot.Position - position).Magnitude
		if distance < bestDistance then
			best, bestDistance = spot, distance
		end
	end
	if best then
		self:_suspect(bb, best, now)
	end
end

-- A revealed crawlspace hider within reach gets dragged out.
function CrawlerHide._grabCrawlspace(self: CrawlerHide, target: BasePart?, revealed: boolean, position: Vector3, now: number)
	if target == nil or not revealed then
		return
	end
	if (target.Position - position).Magnitude > self._tuning.HideGrabDistance then
		return
	end
	local id = HidingSpots.StateOf(target)
	local spot = HidingSpots.ById(id)
	if spot and now - (self._grabbedAt[id] or -math.huge) > 1 then
		self._grabbedAt[id] = now
		HidingSpots.Flush(spot)
	end
end

-- After the brain's think: notice, search-check, pry and flush.
function CrawlerHide.Step(self: CrawlerHide, bb: { [string]: any }, now: number, dt: number, position: Vector3, target: BasePart?, revealed: boolean)
	if bb.HideChecked == nil then
		bb.HideChecked = {}
	end
	self:_noticeHiding(bb, now)
	self:_grabCrawlspace(target, revealed, position, now)

	local suspect: Suspect? = bb.HideSuspect
	if suspect and (now > suspect.Until or suspect.Spot.Parent == nil) then
		bb.HideSuspect = nil
		bb.HidePryStart = nil
		suspect = nil
	end
	if suspect == nil then
		self:_searchCheck(bb, now, dt, position)
		return
	end
	if bb.HidePryStart and self._pried ~= suspect.Id then
		self._pried = suspect.Id
		HidingSpots.Pry(suspect.Spot)
	end
	if bb.HideFlushNow then
		bb.HideFlushNow = nil
		HidingSpots.Flush(suspect.Spot)
		bb.HideChecked[suspect.Id] = now
		bb.HideSuspect = nil
		bb.HidePryStart = nil
		self._pried = nil
	end
end

return CrawlerHide
