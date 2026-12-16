--!strict
--[[
	BehaviorTree: a small, reactive behaviour tree.

	Every Tick re-evaluates the tree from the root, so higher-priority branches
	interrupt lower ones as soon as their conditions hold (like an "active
	priority" selector). Each tree instance has its own state, and all data
	lives in a blackboard table you pass in, so many enemies can share one
	tree definition safely.

	Nodes:
	  Selector(name, children)   first child that doesn't fail wins
	  Sequence(name, children)   children in order; stops at the first that doesn't succeed
	  Condition(name, test)      Success if test(bb) is true, else Failure
	  Action(name, handlers)     { Enter?, Tick, Exit? } — Tick returns a Status
	  Inverter(name, child)      swaps Success and Failure

	Actions get Enter when they start running and Exit when another branch
	takes over (or they finish), so they can reset their own timers.

	After each Tick, tree.Trace lists the names on the path to the running
	leaf (for debug display), and tree.Active is the running action's name.
]]

local BehaviorTree = {}

export type Status = "Success" | "Failure" | "Running"
export type Blackboard = { [string]: any }

export type Node = {
	Name: string,
	Kind: string,
	Children: { Node }?,
	Test: ((bb: Blackboard) -> boolean)?,
	Enter: ((bb: Blackboard) -> ())?,
	TickAction: ((bb: Blackboard, dt: number) -> Status)?,
	Exit: ((bb: Blackboard) -> ())?,
}

function BehaviorTree.Selector(name: string, children: { Node }): Node
	return { Name = name, Kind = "Selector", Children = children }
end

function BehaviorTree.Sequence(name: string, children: { Node }): Node
	return { Name = name, Kind = "Sequence", Children = children }
end

function BehaviorTree.Condition(name: string, test: (bb: Blackboard) -> boolean): Node
	return { Name = name, Kind = "Condition", Test = test }
end

function BehaviorTree.Inverter(name: string, child: Node): Node
	return { Name = name, Kind = "Inverter", Children = { child } }
end

type ActionHandlers = {
	Enter: ((bb: Blackboard) -> ())?,
	Tick: (bb: Blackboard, dt: number) -> Status,
	Exit: ((bb: Blackboard) -> ())?,
}

function BehaviorTree.Action(name: string, handlers: ActionHandlers): Node
	return {
		Name = name,
		Kind = "Action",
		Enter = handlers.Enter,
		TickAction = handlers.Tick,
		Exit = handlers.Exit,
	}
end

-- A running tree (one per enemy).
local Tree = {}
Tree.__index = Tree

type TreeData = {
	Root: Node,
	Trace: { string },
	Active: string?,
	_running: { [Node]: boolean }, -- actions that ran (Running) last tick
	_now: { [Node]: boolean },
}

export type Tree = typeof(setmetatable({} :: TreeData, Tree))

function BehaviorTree.new(root: Node): Tree
	local self: TreeData = {
		Root = root,
		Trace = {},
		Active = nil,
		_running = {},
		_now = {},
	}
	return setmetatable(self, Tree)
end

function Tree._tick(self: Tree, node: Node, bb: Blackboard, dt: number, depth: number): Status
	local kind = node.Kind
	if kind == "Condition" then
		return if (node.Test :: any)(bb) then "Success" else "Failure"
	elseif kind == "Action" then
		if not self._running[node] and node.Enter then
			node.Enter(bb)
		end
		local status = (node.TickAction :: any)(bb, dt)
		if status == "Running" then
			self._now[node] = true
			self.Active = node.Name
		elseif self._running[node] and node.Exit then
			node.Exit(bb) -- finished on its own
			self._running[node] = nil
		end
		return status
	elseif kind == "Inverter" then
		local status = self:_tick((node.Children :: any)[1], bb, dt, depth + 1)
		if status == "Success" then
			return "Failure"
		elseif status == "Failure" then
			return "Success"
		end
		return status
	end

	local children = node.Children :: { Node }
	local isSelector = kind == "Selector"
	for _, child in children do
		local mark = #self.Trace + 1
		self.Trace[mark] = child.Name
		local status = self:_tick(child, bb, dt, depth + 1)
		if isSelector then
			if status ~= "Failure" then
				return status
			end
		elseif status ~= "Success" then
			if status == "Failure" then
				for i = #self.Trace, mark, -1 do
					self.Trace[i] = nil
				end
			end
			return status
		end
		-- this child didn't decide the outcome: drop it from the trace
		for i = #self.Trace, mark, -1 do
			self.Trace[i] = nil
		end
	end
	return if isSelector then "Failure" else "Success"
end

-- Evaluate the whole tree once.
function Tree.Tick(self: Tree, bb: Blackboard, dt: number): Status
	table.clear(self.Trace)
	table.clear(self._now)
	self.Active = nil
	local status = self:_tick(self.Root, bb, dt, 0)

	-- Actions that were running last tick but weren't reached now: interrupted.
	for node in self._running do
		if not self._now[node] and node.Exit then
			node.Exit(bb)
		end
	end
	self._running, self._now = self._now, self._running
	return status
end

return BehaviorTree
