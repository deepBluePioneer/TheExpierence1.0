// A museum as the ball monster and the player meet it: solid parts, the way monster.mjs takes them.
//
//   const data = museumLevel(L, PROPS)   L: a layout with .walls, .floors, .examples and .lights (generator.mjs); PROPS, CRAFTS: its own
//
// Floors, walls with their doorways left open, stairs, standing lamps and props. The ones to get into (cabinets,
// lockers, stalls) are .cabinets instead. Left out: trim, which nobody walks into; windows are wall.
// Overhead (.overhead: nobody walks on those): the ceilings, in level steps of a stud under what is drawn, glass where
// that is; and the lamps that hang from them with their cords, and the planes and spacecraft.
// There is no ground beyond the building, and there are no climb routes: the monster keeps to the floors.
import { away, RADIUS } from './proving_rules.mjs'

const FINE = 2 // studs: the squares ceilings are made of
const HALF = 0.5, THICK = 1 // studs: half a wall; a floor
const BODY = 5, ROOM = RADIUS + 0.8 // the monster's middle over the floor, and what it needs clear round it to be put there

export function museumLevel(L, PROPS, CRAFTS = {}) {
  const T = L.tile, parts = [], { edges, slants } = L.walls
  const add = (name, [x0, x1], [y0, y1], [z0, z1], more) => { const part = { name, shape: 'Block', at: [(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2], size: [x1 - x0, y1 - y0, z1 - z0], solid: true, ...more }; parts.push(part); return part }

  // Floors: whole tiles in the biggest rectangles going, cut ones as triangles.
  for (const [name, tiles] of L.floors) {
    const heights = new Map()
    for (const { i, j, y, shape } of tiles) {
      if (y === null) continue // stairs
      if (shape) { for (const wedge of wedges(shape.map(([x, z]) => [x * T, z * T]), y)) parts.push({ name: 'Floor', ...wedge, solid: true, floor: true }); continue }
      if (!heights.has(y)) heights.set(y, new Set())
      heights.get(y).add(`${i},${j}`)
    }
    for (const [y, left] of heights) for (const key of [...left].sort((a, b) => { const [i, j] = a.split(',').map(Number), [k, l] = b.split(',').map(Number); return j - l || i - k })) {
      if (!left.has(key)) continue
      const [i, j] = key.split(',').map(Number)
      let wide = 1, deep = 1
      while (left.has(`${i + wide},${j}`)) wide++
      while ([...Array(wide).keys()].every(k => left.has(`${i + k},${j + deep}`))) deep++
      for (let a = 0; a < wide; a++) for (let b = 0; b < deep; b++) left.delete(`${i + a},${j + b}`)
      add('Floor', [i * T, (i + wide) * T], [y - THICK, y], [j * T, (j + deep) * T], { floor: true })
    }
  }
  // Stairs: a stud up at a time, as they are drawn.
  for (const { axis, a0, a1, b0, b1, y0, y1 } of L.stairs) {
    const low = Math.min(y0, y1), steps = Math.abs(y1 - y0), deep = (a1 - a0) * T / steps, across = [b0 * T, b1 * T]
    for (let n = 0; n < steps; n++) {
      const along = [a0 * T + n * deep, a0 * T + (n + 1) * deep], high = [low - THICK, low + (y1 > y0 ? n + 1 : steps - n)]
      axis === 'x' ? add('Stairs', along, high, across, { floor: true }) : add('Stairs', across, high, along, { floor: true })
    }
  }

  // Walls: edges in a line that are alike, as one, half a stud longer at each end for the posts there.
  const used = new Set(), alike = (e, f) => f && !used.has(f) && !!e.door === !!f.door && e.bottom === f.bottom && e.top === f.top
  for (const first of [...edges.values()].sort((a, b) => a.i - b.i || a.j - b.j)) {
    if (used.has(first)) continue
    const x = first.axis === 'x', { i, j, bottom, top } = first
    let long = 0
    for (let e = first; long === 0 || alike(first, e); e = edges.get(x ? `x,${i + long},${j}` : `z,${i},${j + long}`)) { used.add(e); long++ }
    const along = [(x ? i : j) * T - HALF, ((x ? i : j) + long) * T + HALF], across = [(x ? j : i) * T - HALF, (x ? j : i) * T + HALF]
    if (top > bottom) add(first.door ? 'Lintel' : 'Wall', x ? along : across, [bottom, top], x ? across : along)
  }
  for (const { a, b, base, top } of slants) {
    const [p, q] = [a, b].map(v => v.map(n => n * T)), long = Math.hypot(q[0] - p[0], q[1] - p[1]), u = [(q[0] - p[0]) / long, (q[1] - p[1]) / long]
    parts.push({ name: 'Wall', shape: 'Block', at: [(p[0] + q[0]) / 2, (base + top) / 2, (p[1] + q[1]) / 2], size: [long, top - base, 2 * HALF], turn: [u[0], 0, u[1], 0, 1, 0, -u[1], 0, u[0]], solid: true })
  }

  // Props, and the lamps that stand among them.
  const cabinets = []
  for (const { room, kind, x, y, z, turned, face } of L.examples) {
    const { role, parts: blocks } = PROPS[kind], made = blocks.map(([across, deep, low, high]) => { const [w, d] = turned ? [deep, across] : [across, deep]; return { name: kind, shape: 'Block', at: [x, y + (low + high) / 2, z], size: [w, high - low, d], solid: true, prop: true } })
    if (role !== 'hide') { parts.push(...made); continue }
    const [box] = made, out = [face[0], 0, face[1]], far = box.size[face[0] ? 0 : 2] / 2 + 2.5
    cabinets.push({ at: box.at, size: box.size, shape: 'Block', kind, wall: room, out, exit: [x + face[0] * far, y, z + face[1] * far], closes: [] })
  }
  for (const { x, y, z, solid, high } of L.eggs || []) add('Egg', [x - solid, x + solid], [y, y + high], [z - solid, z + solid], { prop: true }) // their bodies, as the game's stand-ins are
  for (const { x, y, z, hang, roof } of L.lights) if (!roof) add('Lamp', [x - 0.8, x + 0.8], [y - hang, y + 0.8], [z - 0.8, z + 0.8], { prop: true })

  // Ceilings: the lowest point of the roof over each square of 2 studs, alike ones as one slab. Only the one in sight from below.
  const over = new Map()
  for (const { space, pieces } of L.roofs || []) for (const { points, glass } of pieces) {
    const mid = [0, 2].map(k => points.reduce((sum, p) => sum + p[k], 0) / points.length), at = mid.map(v => Math.floor(v / FINE)), key = `${space.inside ? 'in' : 'out'} ${at}`
    const low = Math.min(...points.map(p => p[1])), was = over.get(key)
    if (!was || low < was.low) over.set(key, { at, low, glass: !!glass, inside: !!space.inside })
  }
  const slabs = new Map()
  for (const { at, low, glass, inside } of over.values()) { const key = `${Math.floor(low + 1e-6)} ${glass} ${inside}`; if (!slabs.has(key)) slabs.set(key, new Set()); slabs.get(key).add(`${at}`) }
  for (const [key, left] of slabs) {
    const [y, glass] = key.split(' ')
    for (const cell of [...left].map(c => c.split(',').map(Number)).sort((a, b) => a[1] - b[1] || a[0] - b[0])) {
      if (!left.has(`${cell}`)) continue
      const [i, j] = cell, row = (b, w) => [...Array(w).keys()].every(k => left.has(`${i + k},${j + b}`))
      let wide = 1, deep = 1
      while (left.has(`${i + wide},${j}`)) wide++
      while (row(deep, wide)) deep++
      for (let a = 0; a < wide; a++) for (let b = 0; b < deep; b++) left.delete(`${i + a},${j + b}`)
      add('Ceiling', [i * FINE, (i + wide) * FINE], [+y, +y + THICK], [j * FINE, (j + deep) * FINE], { overhead: true, material: glass === 'true' ? 'Glass' : 'Plaster' })
    }
  }
  for (const { x, y, z, roof } of [...L.lights, ...L.spots || []]) if (roof) {
    add('Lamp', [x - 0.8, x + 0.8], [y - 0.8, y + 0.8], [z - 0.8, z + 0.8], { overhead: true, hanging: true })
    if (roof > y + 0.8) add('Cord', [x - 0.1, x + 0.1], [y + 0.8, roof], [z - 0.1, z + 0.1], { overhead: true, hanging: true })
  }

  for (const { kind, x, y, z, yaw } of L.crafts || []) for (const [a, b, across, deep, low, high] of CRAFTS[kind] || []) {
    const u = [Math.cos(yaw), Math.sin(yaw)]
    parts.push({ name: kind, shape: 'Block', at: [x + a * u[0] - b * u[1], y + (low + high) / 2, z + a * u[1] + b * u[0]], size: [across, high - low, deep], turn: [u[0], 0, u[1], 0, 1, 0, -u[1], 0, u[0]], solid: true, overhead: true, hanging: true })
  }

  // A place in each room where the monster has space to stand, nearest its middle. The Lobby first.
  const stations = [], all = [...parts, ...cabinets]
  for (const s of L.spaces) {
    if (s.kind !== 'Room') continue
    // In a room of eggs only the ways between its doors are sure to be reached: a gap among the eggs may be shut in.
    const ways = (L.eggs || []).some(e => e.room === s.name) && new Set(L.way.filter(t => t.room === s.name).map(t => `${t.i},${t.j}`))
    const tiles = (L.floors.get(s.name) || []).filter(t => !t.shape && t.y !== null && (!ways || ways.has(`${t.i},${t.j}`))).map(t => [(t.i + 0.5) * T, t.y, (t.j + 0.5) * T])
    if (!tiles.length) continue
    const mid = [0, 2].map(k => tiles.reduce((sum, p) => sum + p[k], 0) / tiles.length), far = ([x, , z]) => Math.hypot(x - mid[0], z - mid[1])
    const [x0, x1, z0, z1] = s.box.map(v => v * T), near = all.filter(p => { const r = Math.hypot(p.size[0], p.size[2]) / 2 + ROOM; return p.at[0] + r > x0 && p.at[0] - r < x1 && p.at[2] + r > z0 && p.at[2] - r < z1 })
    const at = tiles.sort((a, b) => far(a) - far(b)).find(([x, y, z]) => near.every(p => away(p, [x, y + BODY, z]) > ROOM))
    if (at) stations.push({ name: s.name, order: stations.length, group: s.name, at, tiles: tiles.length })
  }
  stations.sort((a, b) => (b.name === 'Lobby') - (a.name === 'Lobby'))
  return { parts, cabinets, stations, routes: [], zones: [], ground: false }
}

// A flat shape (points in order) of a floor at height y, as wedges standing on their sides: each triangle is cut from its widest corner into two with a square corner.
function* wedges(shape, y) {
  for (let k = 2; k < shape.length; k++) {
    const corners = [shape[0], shape[k - 1], shape[k]], long = (n) => { const [p, q] = [corners[(n + 1) % 3], corners[(n + 2) % 3]]; return Math.hypot(q[0] - p[0], q[1] - p[1]) }
    const top = [0, 1, 2].sort((a, b) => long(b) - long(a))[0], c = corners[top], a = corners[(top + 1) % 3], b = corners[(top + 2) % 3]
    const u = [(b[0] - a[0]) / long(top), (b[1] - a[1]) / long(top)], along = (c[0] - a[0]) * u[0] + (c[1] - a[1]) * u[1], foot = [a[0] + u[0] * along, a[1] + u[1] * along], up = [c[0] - foot[0], c[1] - foot[1]], high = Math.hypot(...up)
    if (high < 0.01) continue
    for (const end of [a, b]) {
      const way = [foot[0] - end[0], foot[1] - end[1]], deep = Math.hypot(...way)
      if (deep < 0.01) continue
      // A wedge is full height at its +z end and slopes to nothing at -z; here its height lies flat, towards the corner.
      const Z = [way[0] / deep, 0, way[1] / deep], Y = [up[0] / high, 0, up[1] / high], X = [0, Y[2] * Z[0] - Y[0] * Z[2], 0]
      yield { shape: 'Wedge', at: [(end[0] + foot[0] + up[0]) / 2, y - THICK / 2, (end[1] + foot[1] + up[1]) / 2], size: [THICK, high, deep], turn: [...X, ...Y, ...Z] }
    }
  }
}
