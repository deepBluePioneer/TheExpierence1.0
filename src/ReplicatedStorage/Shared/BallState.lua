--!strict
--[[
	BallState: where the ball monster's published state is kept.

	The server tells clients what the monster's limbs do through attributes.
	In a Server Authority place an instance holds about 1024 bytes of them (the
	level viewer's has no such limit), and the ball carried more than that:
	writing what a grab's shot had caught failed, and stopped the monster's
	step. So the limbs' state sits on children of the ball, a Configuration
	for each family, by the start of the attribute's name:

	  GrabShots    GrabHit<n>, GrabRip<n>             what each shot of a grab caught, and when it tore off
	  StrikeState  Strike..., GrabCaught, CapturedId  a grab, shot by shot (NavSnatch, NavGrapple, the cage)
	  ArmState     Arm..., Probe...                   the probing arm and the feeler (NavArm, NavFeeler)
	  HaulState    Grapple..., Dangle...              up to a ceiling, and limbs hanging from it (NavHaul, NavCeiling)

	Everything else (Hunt..., Behavior, Room, how it walks) stays on the ball.
	Both sides go through this, so neither has to know which is where:

	  BallState.Set(ball, name, value)                  the server
	  BallState.Get(ball, name) -> any                  nil while its holder hasn't arrived, as when never set
	  BallState.Observe(ball, name, changed) -> stop    changed() each time it changes, also as its holder arrives
	  BallState.Holder(name) -> string?                 the child that holds it, nil: the ball itself

	Routes (many points) go through RouteHolder, for the same reason.

	A new attribute of the ball's: mind the room. A new family: a line in
	FAMILIES, most particular first.
]]

local FAMILIES: { { string } } = {
	{ "GrabHit", "GrabShots" },
	{ "GrabRip", "GrabShots" },
	{ "Strike", "StrikeState" },
	{ "Grab", "StrikeState" },
	{ "CapturedId", "StrikeState" },
	{ "Arm", "ArmState" },
	{ "Probe", "ArmState" },
	{ "Grapple", "HaulState" },
	{ "Dangle", "HaulState" },
}

local BallState = {}

local found: { [string]: string | boolean } = {} -- name -> its holder's name, false: the ball itself

function BallState.Holder(name: string): string?
	local holder = found[name]
	if holder == nil then
		holder = false
		for _, family in FAMILIES do
			if string.sub(name, 1, #family[1]) == family[1] then
				holder = family[2]
				break
			end
		end
		found[name] = holder
	end
	return if holder then holder :: string else nil
end

function BallState.Set(ball: Instance, name: string, value: any)
	local holderName = BallState.Holder(name)
	if not holderName then
		ball:SetAttribute(name, value)
		return
	end
	local holder = ball:FindFirstChild(holderName)
	if not holder then
		if value == nil then
			return
		end
		local made = Instance.new("Configuration")
		made.Name = holderName
		made.Parent = ball
		holder = made
	end
	(holder :: Instance):SetAttribute(name, value)
end

function BallState.Get(ball: Instance, name: string): any
	local holderName = BallState.Holder(name)
	if not holderName then
		return ball:GetAttribute(name)
	end
	local holder = ball:FindFirstChild(holderName)
	return if holder then holder:GetAttribute(name) else nil
end

function BallState.Observe(ball: Instance, name: string, changed: () -> ()): () -> ()
	local holderName = BallState.Holder(name)
	if not holderName then
		local connection = ball:GetAttributeChangedSignal(name):Connect(changed)
		return function()
			connection:Disconnect()
		end
	end
	local onHolder: RBXScriptConnection? = nil
	local function watch(holder: Instance)
		if onHolder then
			onHolder:Disconnect()
		end
		onHolder = holder:GetAttributeChangedSignal(name):Connect(changed)
	end
	local added = ball.ChildAdded:Connect(function(child: Instance)
		if child.Name == holderName then
			watch(child)
			if child:GetAttribute(name) ~= nil then
				changed()
			end
		end
	end)
	local holder = ball:FindFirstChild(holderName)
	if holder then
		watch(holder)
	end
	return function()
		added:Disconnect()
		if onHolder then
			onHolder:Disconnect()
		end
	end
end

return BallState
