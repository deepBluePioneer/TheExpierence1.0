// The museum generator: the game's own Luau (src/ServerStorage/Museum), run in the browser and in Node.
// What it makes there is what Roblox makes. Nothing about a level is decided here: this only turns
// Luau's data into what the pages draw.
//
//   const G = createGenerator(sources)     sources: { 'ServerStorage/Museum/Plan.lua': text, ... }: /generator.json, or make_level.mjs
//     G.plan(seed, rooms)                  a new museum's plan, plain data in the shape of a draft (GridLayout.lua)
//     G.choose(plan, seed)                 new floor heights for it: { room: studs }
//     G.read(text)                         the plan in a draft
//     G.layout(plan) -> L                  on the grid: .spaces, .stairs, .edges, .openings, .links, .problems, .warnings
//     G.fitOut(L, art) -> L                and everything in it. art: [{ id, set, title, artist, aspect }]
//     G.luaOf(L)                           the same museum as Luau has it, for the game's own files (map_view.mjs)
//     G.names(L, least, most) -> [{ name, lines, x, z, size }]     the rooms' names as the game's map writes them (MapPlan.lua), in tiles
//     G.crawlMap(L) -> map                 everywhere the swarm can crawl (CrawlMap.lua), as plain lists; G.luaMap(L): Luau's own,
//     for G.ways, the module itself; coarse: from the plainer roofs the game builds; G.shared(name): a file of Shared, as Luau
//     G.paintingGrid(L), G.frameFaces(hung), G.studs(L, props), G.coverDistance(L, view, name), G.wallRuns(L)   for drawing and checks
//     G.PROPS, FIXTURES, CRAFTS, ROLES, WINDOW, SIGN, SPEAKER, LEAF, ALCOVE, HANG   the generator's own measures
//
// In L: lists count from 0; false for a missing height is null; a tile or grid point is the text "i,j"; walls.owner and
// walls.posts are Maps by those, walls.edges by "axis,i,j", floors by the space's name.
import { createRoblox } from './roblox.mjs'
import { compile, Table, table, R } from './luau.mjs'
import { spaceColor } from './looks.mjs'

const FOLDER = 'ServerStorage/Museum'
const pointOf = key => `${Math.floor(key / 4096) - 2048},${key % 4096 - 2048}`, orNull = v => v === false ? null : v
const twins = new WeakMap() // what was given -> Luau's own table it was made from
const NULLS = new Set(['y', 'tag', 'liner', 'crest']) // where false means there is none

export function createGenerator(sources) {
  const world = createRoblox({ sources }), load = name => world.load(`${FOLDER}/${name}.lua`)
  const Museum = load('Museum'), ROOMS = load('Rooms').get('Named'), call = (module, name, ...all) => R.first(R.get(module, name)(...all))

  // Luau's data as plain JavaScript. What is one thing in two places stays one thing.
  function plain(v, known) {
    if (!(v instanceof Table)) return v
    if (known.has(v)) return known.get(v)
    const keys = v.names()
    if (!keys.length && !v.map && !v.numbers) {
      const made = []
      known.set(v, made)
      for (const w of v.arr) made.push(plain(w, known))
      twins.set(made, v)
      return made
    }
    const made = {}
    known.set(v, made)
    twins.set(made, v)
    for (const k of keys) {
      const name = k.slice(1), w = v[k]
      made[name] = name === 'floors' && w instanceof Table ? [orNull(w.get(1)), orNull(w.get(2))] // beside an edge
        : name === 'tile' && typeof w === 'number' ? pointOf(w)
        : name === 'tiles' && w instanceof Table && typeof w.get(1) === 'number' && keys.includes('$kind') ? w.arr.map(pointOf) // a prop's
        : name === 'edge' && w instanceof Table ? edgeOf(w, known)
        : NULLS.has(name) ? orNull(plain(w, known)) : plain(w, known)
    }
    for (const [k, w] of v.numbers || v.arr.length ? v.entries() : []) if (typeof k === 'number') made[k - 1] = plain(w, known)
    return made
  }
  const edgeOf = (e, known) => { const made = plain(e, known); made.key ??= `${e.$axis},${e.$i},${e.$j}`; return made }
  const byPoint = (t, known) => new Map(t.entries().map(([k, w]) => [pointOf(k), plain(w, known)]))
  function wallsOf(w, known) {
    const { $floorAt: floorAt } = w
    return {
      owner: byPoint(w.$owner, known), floorAt: (name, i, j) => orNull(R.first(floorAt(name, i, j))), slants: w.$slants.arr.map(s => plain(s, known)),
      edges: new Map(w.$edges.arr.map(e => { const made = edgeOf(e, known); return [made.key, made] })), posts: byPoint(w.$postAt, known),
    }
  }
  const viewOf = v => { const made = Object.fromEntries(['seen', 'doors', 'side', 'longest'].map(k => [k, (...all) => R.first(v.get(k)(...all))])); twins.set(made, v); return made }
  const intoLuau = v => {
    if (Array.isArray(v)) return table(v.map(intoLuau))
    return v && typeof v === 'object' ? table([], Object.entries(v).map(([k, w]) => [k, intoLuau(w ?? undefined)])) : v ?? undefined
  }
  const whole = (Lua, known = new Map()) => {
    const L = {}, own = { walls: wallsOf, floors: (t, known) => new Map(L.spaces.filter(s => t.get(s.name)).map(s => [s.name, plain(t.get(s.name), known)])), sight: t => ({ bare: viewOf(t.$bare), full: viewOf(t.$full) }) }
    twins.set(L, Lua)
    L.spaces = plain(Lua.$spaces, known)
    for (const s of L.spaces) s.color = spaceColor(s, ROOMS.get(s.name)?.get('Zone')) // on the map
    for (const k of Lua.names()) if (k !== '$art' && k !== '$spaces') L[k.slice(1)] = (own[k.slice(1)] || plain)(Lua[k], known)
    return L
  }

  const named = (module, change = v => v) => Object.fromEntries(Object.entries(plain(module, new Map())).map(([k, v]) => [k, change(v)]))
  const Sizes = load('Sizes'), Frames = load('Frames'), Sight = load('Sight'), PropKinds = load('PropKinds'), Finishes = load('Finishes')
  return {
    plan: (seed, rooms) => plain(call(Museum, 'Plan', seed, rooms), new Map()),
    choose: (plan, seed) => plain(call(Museum, 'Choose', intoLuau(plan), seed), new Map()),
    read(text) {
      const plan = plain(R.first(compile(text, 'draft')(R, world.globals)), new Map())
      for (const s of plan.Spaces) delete s.color // the game's own, unused here
      return plan
    },
    layout: plan => { const L = whole(call(Museum, 'Layout', intoLuau(plan))); L.seed = plan.Seed ?? null; L.rooms ??= null; return L },
    fitOut(L, art = []) {
      const done = whole(call(Museum, 'FitOut', twins.get(L), intoLuau(art)))
      twins.set(L, twins.get(done))
      return Object.assign(L, done, { art, seed: L.seed })
    },
    paintingGrid: L => { const { cells, slots } = plain(call(load('PaintGrid'), 'Of', twins.get(L), true), new Map()); return { cells, slots } },
    frameFaces: hung => plain(call(Frames, 'Faces', twins.get(hung)), new Map()),
    studs(L, props) {
      const { block, floor, roof, ...rest } = plain(call(Sight, 'Studs', twins.get(L), twins.get(props)), new Map()), floats = b => new Float32Array(b.buffer)
      return { ...rest, block: floats(block), floor: floats(floor), roof: floats(roof) }
    },
    coverDistance: (L, view, name) => call(Sight, 'Cover', twins.get(L), twins.get(view), name),
    luaOf: L => twins.get(L),
    names(L, least, most) {
      const Plan = world.load('ReplicatedStorage/Shared/MapPlan.lua'), plan = Plan.get('Of')(twins.get(L))
      return Plan.get('Labels')(plan, 1, least, most).arr.map(l => ({ name: l.get('Name'), lines: l.get('Lines').arr, x: l.get('X') + plan.get('I'), z: l.get('Z') + plan.get('J'), size: l.get('Size') }))
    },
    ways: load('CrawlMap'), walks: load('WalkMap'), walkMap: (L, map) => call(load('WalkMap'), 'Of', twins.get(L), load('CrawlMap'), map), shared: name => world.load(`ReplicatedStorage/Shared/${name}.lua`),
    roofs: (L, grain) => plain(call(load('Roofs'), 'Of', twins.get(L), grain), new Map()),
    luaMap: (L, coarse) => coarse ? call(load('CrawlMap'), 'Of', twins.get(L), call(load('Roofs'), 'Of', twins.get(L), 1)) : call(load('CrawlMap'), 'Of', twins.get(L)),
    crawlMap(L) {
      const map = call(load('CrawlMap'), 'Of', twins.get(L)), byTile = t => new Map(t.entries().map(([k, v]) => [pointOf(k), v.arr]))
      const lists = Object.fromEntries(['Kind', 'Room', 'X', 'Y', 'Z', 'A0', 'A1', 'B0', 'B1', 'Face', 'First', 'To', 'Long', 'Turn', 'Door'].map(k => [k, map.get(k).arr]))
      return { Count: map.get('Count'), ...lists, ...Object.fromEntries(['N', 'A', 'B'].map(k => [k, map.get(k).arr.map(v => v.arr)])), Corners: byTile(map.get('Corners')) }
    },
    wallRuns: L => plain(call(load('Trim'), 'Runs', twins.get(L)), new Map()),
    finishOf(space) { const { floor, wall } = plain(call(Finishes, 'Of', twins.get(space)), new Map()); return [floor, wall] },
    OUTSIDE: plain(Finishes.get('Outside'), new Map()), roofSkin: (color, below) => call(Finishes, 'Roof', twins.get(color), below === 1),
    PROPS: named(PropKinds.get('Named')), ROLES: named(PropKinds.get('Roles')), CRAFTS: named(load('Crafts').get('Kinds')),
    FIXTURES: named(load('Fixtures').get('Kinds'), kind => ({ ...kind, parts: kind.parts.map(([size, low, high, color, own]) => [size, low, high, orNull(color), own]) })),
    ...Object.fromEntries(['Window', 'Sign', 'Speaker', 'Leaf', 'Alcove'].map(k => [k.toUpperCase(), named(Sizes.get(k))])), HANG: { deep: Frames.get('Off') },
  }
}
