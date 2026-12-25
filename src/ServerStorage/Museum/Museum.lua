--!strict
--[[
	Museum: a whole museum from a seed, as plain data: nothing here makes a part
	(Builder does). The level viewer (tools/level-viewer) runs these same files
	in the browser, so what is tried there is what the game gets.
	GENERATION_RULES.md there says what each step does.

	  Museum.Plan(seed, rooms) -> plan     its rooms, links and heights, in the shape of
	                                       Shared/GridLevel/GridLayout (a viewer's draft)
	  Museum.Choose(plan, seed) -> floors  new floor heights for a plan
	  Museum.Layout(plan) -> layout        the plan on the grid:
	    seed, rooms, tile (studs)
	    spaces    { name, kind ("Room" or "Corridor"), height, inside, box
	              { x0, x1, z0, z1 }, floor, top (its ceiling), tiles { { i, j } }
	              for a shaped one }. Sizes in tiles, heights in studs.
	    stairs, edges, openings, links   as Heights and Tiles give them
	    problems, warnings   what doesn't fit; none in a generated one
	  Museum.FitOut(layout, art) -> layout  and all that is in it, step by step:
	    walls, windows, floors, roofs, glass, props (the prop grid), way, signs,
	    lights, examples (the props), sight, art, hung, spots, crafts, eggs,
	    speakers, trim, locks. art: { { id, set, title, artist, aspect } }
	  Museum.Generate(seed, rooms, art) -> layout   all of it
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Art = require(script.Parent.Art)
local Crafts = require(script.Parent.Crafts)
local Cast = require(script.Parent.Cast)
local Eggs = require(script.Parent.Eggs)
local Glass = require(script.Parent.Glass)
local Heights = require(script.Parent.Heights)
local Lights = require(script.Parent.Lights)
local Lists = require(script.Parent.Lists)
local Locks = require(script.Parent.Locks)
local Pace = require(script.Parent.Pace)
local Plan = require(script.Parent.Plan)
local PropGrid = require(script.Parent.PropGrid)
local Props = require(script.Parent.Props)
local Rain = require(script.Parent.Rain)
local Roofs = require(script.Parent.Roofs)
local Signs = require(script.Parent.Signs)
local Speakers = require(script.Parent.Speakers)
local Spotlights = require(script.Parent.Spotlights)
local Tiles = require(script.Parent.Tiles)
local Trim = require(script.Parent.Trim)
local Walls = require(script.Parent.Walls)
local Windows = require(script.Parent.Windows)

local Museum = {}

function Museum.Choose(plan: Plan.Made, seed: number): { [string]: number }
	return Heights.Of(Tiles.Lay(plan)):Choose(seed)
end

function Museum.Plan(seed: number, rooms: number): Plan.Made
	local plan = Plan.Make(seed, rooms)
	Pace.Rest()
	plan.Floors = Museum.Choose(plan, seed)
	return plan
end

function Museum.Layout(plan: Plan.Made): any
	local laid = Tiles.Lay(plan)
	Pace.Rest()
	local floors, stairs, warnings = Heights.Of(laid):Build(plan.Floors or {})
	local top = table.clone(floors) -- corridors have one flat ceiling, over the higher end
	for _, s in stairs do
		top[s.name] = math.max(s.y0, s.y1)
	end
	local tiles: { [string]: { { number } } } = {}
	for _, t in laid.order do
		local name = laid.tiles[t]
		tiles[name] = tiles[name] or {}
		table.insert(tiles[name], { Lists.Of(t) })
	end
	return {
		seed = plan.Seed or 0,
		rooms = plan.Rooms,
		tile = GridConfig.Tile,
		spaces = Lists.Map(laid.spaces, function(s)
			return {
				name = s.name,
				kind = s.kind,
				height = s.height,
				inside = s.inside,
				box = s.box,
				floor = floors[s.name],
				top = top[s.name] + s.height,
				tiles = if s.shaped then tiles[s.name] or {} else nil,
			}
		end),
		stairs = stairs,
		edges = laid.edges,
		openings = laid.openings,
		links = laid.links,
		problems = laid.problems,
		warnings = Lists.Add(laid.warnings, warnings),
	}
end

function Museum.FitOut(L: any, art: { any }): any
	L.walls = Walls.Of(L)
	L.windows = Windows.Of(L)
	L.floors = Walls.Floors(L)
	L.roofs = Roofs.Of(L)
	L.glass = Glass.Of(L)
	Rain.Of(L)
	Pace.Rest()
	local grid = PropGrid.Of(L)
	L.props, L.way, L.middles = grid.spots, grid.way, grid.middles
	L.signs = Signs.Of(L)
	L.lights = Lights.Standing(L) -- first those that stand, which the props keep clear of
	local filled = Props.Of(L)
	L.examples, L.sight = filled.props, { bare = filled.bare, full = filled.full }
	L.cast = Cast.Of(L) -- the Theater's, on its stage
	Lists.Add(L.lights, Lights.Hanging(L))
	Pace.Rest()
	L.art = art
	L.hung = Art.Hang(L, art)
	L.spots = Spotlights.Of(L)
	L.crafts = Crafts.Of(L)
	Lists.Add(L.spots, Spotlights.Floods(L))
	L.eggs = Eggs.Of(L) -- last of what stands on the floor, round all the rest
	Pace.Rest()
	L.speakers = Speakers.Of(L)
	L.trim = Trim.Of(L)
	L.locks = Locks.Of(L)
	return L
end

function Museum.Generate(seed: number, rooms: number, art: { any }): any
	return Museum.FitOut(Museum.Layout(Museum.Plan(seed, rooms)), art)
end

return Museum
