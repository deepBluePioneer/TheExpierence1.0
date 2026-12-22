// What stands on the grid lines, and the painting grid on it: the browser's
// twin of GridMap (wall heights, posts) and GridSurfaces (faceGrid, fillFace).
// Two things the game doesn't do: stepped walls become flat angled ones, and
// floors have different heights with stairs between (levels.py).

// layout -> { owner: "i,j" -> space name, floorAt, edges, posts: "i,j" -> post, slants }
// floorAt(name, i, j): the height of a space's floor there, null on stairs.
// slants: { a, b, left, right, floors, space, base, top }, walls from grid point a to b that
// replace the stepped edges and posts there. flat = false keeps the steps.
function wallsOf(L, flat = true) {
  const spaces = new Map(L.spaces.map(s => [s.name, s]))
  // Boxes first, then the round room on top (as GridMap paints them).
  const owner = new Map()
  for (const s of L.spaces) {
    if (s.tiles) for (const [i, j] of s.tiles) owner.set(i + ',' + j, s.name)
    else for (let i = s.box[0]; i < s.box[1]; i++) for (let j = s.box[2]; j < s.box[3]; j++) {
      if (!owner.has(i + ',' + j)) owner.set(i + ',' + j, s.name)
    }
  }
  // A corridor with stairs has two levels.
  const levels = new Map()
  for (const { name, axis, a0, a1, b0, b1, beyond, past } of L.stairs || []) {
    const level = new Map(beyond.map(t => [t.join(), past]))
    for (let a = a0; a < a1; a++) for (let b = b0; b < b1; b++) level.set(axis === 'x' ? `${a},${b}` : `${b},${a}`, null)
    levels.set(name, level)
  }
  const floorAt = (name, i, j) => {
    const level = levels.get(name), key = `${i},${j}`, flat = spaces.get(name).floor || 0
    if (!level) return flat
    if (owner.get(key) === name) return level.has(key) ? level.get(key) : flat
    // Beside an angled wall, a tile it gained: as the corridor's own next to it.
    for (const [x, z] of [[i - 1, j], [i + 1, j], [i, j - 1], [i, j + 1], [i - 1, j - 1], [i + 1, j - 1], [i - 1, j + 1], [i + 1, j + 1]]) {
      if (owner.get(`${x},${z}`) === name) return floorAt(name, x, z)
    }
    return flat
  }
  const foot = new Map((L.stairs || []).map(s => [s.name, Math.min(s.y0, s.y1)]))
  const topOf = s => s.top ?? s.height // its ceiling
  const doorOf = new Map()
  L.openings.forEach((o, index) => {
    for (let t = o.s0; t < o.s1; t++) doorOf.set(o.axis === 'x' ? `x,${t},${o.line}` : `z,${o.line},${t}`, { index, height: o.height })
  })
  // A room inside another walls itself in; else the taller space's wall (GridMap's wallFor).
  const wallFor = (p, q) => {
    const a = spaces.get(p), b = spaces.get(q)
    if (!a || !b) return a || b
    if (a.inside === q) return a
    if (b.inside === p) return b
    return topOf(a) > topOf(b) || topOf(a) === topOf(b) && p < q ? a : b
  }
  const edges = new Map(), posts = new Map()
  for (const [axis, i, j] of L.edges) {
    const before = axis === 'x' ? [i, j - 1] : [i - 1, j], p = owner.get(before.join()), q = owner.get(`${i},${j}`)
    const space = wallFor(p, q)
    if (!space) continue
    // From the lower floor beside it up past the ceiling.
    const floors = [p && floorAt(p, ...before), q && floorAt(q, i, j)], top = topOf(space) + 1
    const base = Math.min(...[p, q].map((name, k) => name ? floors[k] ?? foot.get(name) : Infinity))
    const key = `${axis},${i},${j}`, opening = doorOf.get(key), door = opening && { ...opening, height: base + opening.height }
    const bottom = door ? door.height : base
    edges.set(key, { key, axis, i, j, p, q, floors, space, door, base, bottom, top })
    for (const at of [`${i},${j}`, axis === 'x' ? `${i + 1},${j}` : `${i},${j + 1}`]) {
      const post = posts.get(at) || { bottom: Infinity, top: -Infinity }
      post.bottom = Math.min(post.bottom, bottom)
      if (top > post.top) Object.assign(post, { top, space })
      posts.set(at, post)
    }
  }
  const walls = { owner, floorAt, edges, posts, slants: [] }
  if (flat) flatten(walls)
  return walls
}

// Follows each wall from door or junction to the next, and swaps its stepped
// stretches for straight ones. Doors, corners, lone jogs and walls beside
// stairs stay as they are.
function flatten({ edges, posts, slants }) {
  const NEAR = 0.99 // tiles: how far a flat wall may pass from the steps it replaces
  const at = new Map() // grid point -> its edges
  const ends = e => [`${e.i},${e.j}`, e.axis === 'x' ? `${e.i + 1},${e.j}` : `${e.i},${e.j + 1}`]
  for (const e of edges.values()) for (const point of ends(e)) at.set(point, [...at.get(point) || [], e])
  const pair = e => [e.p + ' ' + e.floors[0], e.q + ' ' + e.floors[1]].sort().join() // the same all along a flat wall
  const through = point => {
    const [e, f, more] = at.get(point)
    return f && !more && !e.door && !f.door && pair(e) === pair(f)
  }
  const seen = new Set()
  const follow = (start, first) => {
    const points = [start], path = []
    for (let e = first, point = start; e && !seen.has(e);) {
      seen.add(e)
      path.push(e)
      const [a, b] = ends(e)
      point = point === a ? b : a
      points.push(point)
      e = through(point) && at.get(point).find(f => f !== e)
    }
    if (!path[0].floors.includes(null)) straighten(points.map(p => p.split(',').map(Number)), path)
  }
  const straighten = (points, path) => {
    // The corners: where it turns, and which way.
    const last = points.length - 1, corners = [{ k: 0 }]
    for (let k = 1; k < last; k++) {
      const [a, b, c] = [points[k - 1], points[k], points[k + 1]]
      const turn = (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0])
      if (turn) corners.push({ k, turn })
    }
    corners.push({ k: last })
    // Steps turn left, right, left...; two turns the same way end a stretch.
    for (let n = 1; n < corners.length - 1;) {
      let m = n
      while (corners[m + 1].turn === -corners[m].turn) m++
      const stretch = corners.slice(n, m + 1).map(c => c.k)
      if (n === 1 && stretch[0] <= 2) stretch.unshift(0) // a short bit left at a door joins in
      if (m === corners.length - 2 && last - corners[m].k <= 2) stretch.push(last)
      const runs = stretch.slice(1).map((k, x) => k - stretch[x])
      if (runs.length > 2 || runs.length === 2 && Math.max(...runs) <= 3) split(points, path, stretch)
      n = m + 1
    }
  }
  // One straight wall if every corner is near enough to it, else two, split at the furthest.
  const split = (points, path, stretch) => {
    const from = stretch[0], to = stretch[stretch.length - 1], a = points[from], b = points[to]
    const dx = b[0] - a[0], dz = b[1] - a[1], long = Math.hypot(dx, dz)
    if (!dx || !dz) if (stretch.length === 2) return // already straight
    let far = 0, furthest
    for (let n = 1; n < stretch.length - 1; n++) {
      const [x, z] = points[stretch[n]]
      const off = long ? Math.abs((x - a[0]) * dz - (z - a[1]) * dx) / long : Math.hypot(x - a[0], z - a[1])
      if (off > far) { far = off; furthest = n }
    }
    if (far >= NEAR || !dx || !dz) {
      split(points, path, stretch.slice(0, furthest + 1))
      split(points, path, stretch.slice(furthest))
      return
    }
    const e = path[from], next = points[from + 1]
    // Going +x, p (north) is on the left; going +z, q (east) is.
    const pLeft = e.axis === 'x' ? next[0] > a[0] : next[1] < a[1]
    slants.push({ a, b, left: pLeft ? e.p : e.q, right: pLeft ? e.q : e.p, floors: pLeft ? e.floors : [e.floors[1], e.floors[0]],
      space: e.space, base: e.base, top: e.top })
    for (let k = from; k < to; k++) {
      edges.delete(path[k].key)
      if (k > from) posts.delete(points[k].join())
    }
    for (const point of [a, b]) posts.get(point.join()).round = true
  }
  for (const [point, here] of at) if (!through(point)) for (const e of here) if (!e.door && !seen.has(e)) follow(point, e)
  for (const e of [...edges.values()]) if (!e.door && !seen.has(e)) follow(ends(e)[0], e) // closed loops
}

// The floor of every space, cut along its walls -> name -> [{ i, j, y, shape }]:
// the part of tile i, j that is the space's, as points; no shape = all of it.
// y is its height, null on stairs.
function floorsOf({ edges, slants, floorAt }) {
  const rows = new Map() // name -> row j -> the walls crossing it, as x at its top and bottom
  const cross = (names, j, x0, x1) => {
    for (const name of names) {
      if (!name) continue
      if (!rows.has(name)) rows.set(name, new Map())
      const row = rows.get(name)
      row.set(j, [...row.get(j) || [], [x0, x1]])
    }
  }
  for (const e of edges.values()) if (e.axis === 'z') cross([e.p, e.q], e.j, e.i, e.i)
  for (const { a, b, left, right } of slants) {
    const [n, s] = a[1] < b[1] ? [a, b] : [b, a], by = (s[0] - n[0]) / (s[1] - n[1])
    for (let j = n[1]; j < s[1]; j++) cross([left, right], j, n[0] + (j - n[1]) * by, n[0] + (j + 1 - n[1]) * by)
  }
  const cut = (shape, x, keep) => shape.flatMap((p, k) => { // the part left (-1) or right (1) of x
    const q = shape[(k + 1) % shape.length], out = (p[0] - x) * keep >= 0 ? [p] : []
    if ((p[0] - x) * (q[0] - x) < 0) out.push([x, p[1] + (q[1] - p[1]) * (x - p[0]) / (q[0] - p[0])])
    return out
  })
  const floors = new Map()
  for (const [name, row] of rows) {
    const tiles = []
    for (const [j, walls] of row) {
      walls.sort((a, b) => a[0] + a[1] - b[0] - b[1])
      for (let k = 0; k + 1 < walls.length; k += 2) { // in through one wall, out through the next
        const [[a0, a1], [b0, b1]] = [walls[k], walls[k + 1]]
        for (let i = Math.floor(Math.min(a0, a1)); i < Math.max(b0, b1); i++) {
          if (i >= Math.max(a0, a1) && i + 1 <= Math.min(b0, b1)) { tiles.push({ i, j, y: floorAt(name, i, j) }); continue }
          const shape = cut(cut([[a0, j], [b0, j], [b1, j + 1], [a1, j + 1]], i, 1), i + 1, -1)
          if (shape.length > 2) tiles.push({ i, j, y: floorAt(name, i, j), shape })
        }
      }
    }
    floors.set(name, tiles)
  }
  return floors
}

// Roofs. Each is a height over every point of a room, from its ceiling height up.
// It may use how far the point is from the nearest wall, so it follows any shape.
//   cuts(R)          [value, levels]: lines the roof is cut along, where it folds, jumps or turns to glass
//   rise(R, v, mid)  studs above the ceiling height at v; mid is the middle of the piece it's in
//   glass(R, mid)    is that piece glass?
// v: [x, z, d] in studs, d from the wall. R: { deep (the biggest d), mid, half, across (0: x, 1: z),
// headroom (to the roof of the room it stands in) }.
// sides: 'glass' if the upright parts between two heights are. colors: [outside, inside].
const D = v => v[2], off = (R, v) => Math.abs(v[R.across] - R.mid[R.across])
const arc = t => Math.sqrt(Math.max(0, 1 - (1 - Math.min(1, t)) ** 2))
const every = (step, R, k) => { // lines a step apart, from the middle out
  const n = Math.ceil(R.half[k] / step)
  return [...Array(2 * n + 1).keys()].map(m => R.mid[k] + (m - n) * step)
}
const none = () => [], never = () => false, always = () => true
const COPPER = [0.43, 0.63, 0.55], SLATE = [0.4, 0.44, 0.5], LEAD = [0.6, 0.62, 0.64], CLAY = [0.7, 0.42, 0.32], SAND = [0.8, 0.7, 0.52]
const PLASTER = [0.9, 0.88, 0.83], STEEL = [0.55, 0.57, 0.6], OAK = [0.5, 0.36, 0.25], NIGHT = [0.13, 0.15, 0.3]
const domeHeight = R => Math.min(30, R.deep * 0.7, R.headroom), lantern = R => Math.max(6, R.deep * 0.45), COFFER = 12
const ROOFS = {
  court: { label: 'Glass court roof', colors: [LEAD, LEAD], cuts: none, glass: always, lattice: true,
    rise: (R, v) => 14 * (1 - (1 - v[2] / R.deep) ** 2) },
  dome: { label: 'Dome with a glass eye', colors: [COPPER, PLASTER], cuts: R => [[D, [R.deep * 0.72]]],
    rise: (R, v) => domeHeight(R) * arc(v[2] / R.deep), glass: (R, mid) => mid[2] > R.deep * 0.72 },
  planetarium: { label: 'Closed dome', colors: [LEAD, NIGHT], cuts: none, glass: never,
    rise: (R, v) => domeHeight(R) * arc(v[2] / R.deep) },
  vault: { label: 'Barrel vault with a glass crown', axis: 'cove', colors: [LEAD, PLASTER], cuts: R => [[v => off(R, v), [R.half[R.across] * 0.25]]],
    rise: (R, v) => Math.min(18, R.half[R.across] * 0.6) * arc(1 - off(R, v) / R.half[R.across]), glass: (R, mid) => off(R, mid) < R.half[R.across] * 0.25 },
  cove: { label: 'Coved vault with a glass crown', colors: [LEAD, PLASTER], cuts: R => [[D, [R.deep * 0.65]]],
    rise: (R, v) => Math.min(16, R.deep * 0.6) * arc(v[2] / R.deep), glass: (R, mid) => mid[2] > R.deep * 0.65 },
  glasshouse: { label: 'Glasshouse ridge', axis: 'glasship', colors: [LEAD, LEAD], cuts: none, glass: always,
    rise: (R, v) => Math.min(0.6, 22 / R.half[R.across]) * (R.half[R.across] - off(R, v)) },
  glasship: { label: 'Hipped glasshouse', colors: [LEAD, LEAD], cuts: none, glass: always, rise: (R, v) => Math.min(0.7, 22 / R.deep) * v[2] },
  gable: { label: 'Timber gable', axis: 'hip', colors: [CLAY, OAK], cuts: none, glass: never,
    rise: (R, v) => Math.min(0.55, 18 / R.half[R.across]) * (R.half[R.across] - off(R, v)) },
  hip: { label: 'Hipped roof with a flat top', colors: [CLAY, OAK], cuts: R => [[D, [Math.min(14, R.deep * 0.7)]]], glass: never,
    rise: (R, v) => 0.6 * Math.min(v[2], 14, R.deep * 0.7) },
  lantern: { label: 'Raised glass lantern', colors: [SLATE, PLASTER], sides: 'glass', cuts: R => [[D, [lantern(R)]]],
    rise: (R, v, mid) => mid[2] < lantern(R) ? 0 : 6 + 0.35 * (v[2] - lantern(R)), glass: (R, mid) => mid[2] > lantern(R) },
  steps: { label: 'Stepped stone', colors: [SAND, SAND], cuts: R => [[D, [1, 2, 3, 4, 5].map(n => n * R.deep / 6)]], sides: 'stone',
    rise: (R, v, mid) => Math.min(4, R.deep / 8) * Math.floor(mid[2] / (R.deep / 6)), glass: (R, mid) => mid[2] > R.deep * 5 / 6 },
  sawtooth: { label: 'Sawtooth with north light', colors: [STEEL, LEAD], sides: 'glass', cuts: R => [[v => v[1], every(16, R, 1)]], glass: never,
    // Highest at the north of each tooth, where the glass is.
    rise: (R, v, mid) => 8 * (1 - (v[1] - (R.mid[1] + Math.floor((mid[1] - R.mid[1]) / 16) * 16)) / 16) },
  coffers: { label: 'Coffers, glass in the middle', colors: [SLATE, OAK],
    cuts: R => [0, 1].map(k => [v => v[k], every(COFFER, R, k).flatMap(x => [x - 1, x + 1])]),
    rise: (R, v, mid) => [0, 1].every(k => inCoffer(R, mid, k)) ? 3 : 0,
    glass: (R, mid) => [0, 1].every(k => inCoffer(R, mid, k)) && [0, 1].every(k => Math.abs(mid[k] - R.mid[k]) < Math.max(COFFER, R.half[k] * 0.5)) },
  waves: { label: 'Acoustic waves', colors: [SLATE, OAK], cuts: none, glass: never, rise: (R, v) => 2.5 * (1 - Math.cos((v[1] - R.mid[1]) * Math.PI / 12)) },
  hall: { label: 'Low vault', colors: [LEAD, PLASTER], cuts: none, glass: never, rise: (R, v) => 3.5 * arc(v[2] / 8) },
  skylit: { label: 'Low vault with a skylight strip', colors: [LEAD, PLASTER], cuts: () => [[D, [6]]], rise: (R, v) => 3.5 * arc(v[2] / 8), glass: (R, mid) => mid[2] > 6 },
}
const inCoffer = (R, v, k) => { const at = v[k] - R.mid[k], n = at - Math.floor(at / COFFER) * COFFER; return n > 1 && n < COFFER - 1 }
// What each room may get; the seed picks.
const ROOF_OF = {
  Atrium: ['court'], HallOfLegends: ['dome'], Lobby: ['dome', 'lantern'], Elevator: ['flat'],
  EgyptianHall: ['steps'], AssyrianRooms: ['steps'], GreekRooms: ['coffers', 'lantern'], GreatHall: ['vault', 'coffers'],
  EastAsianGallery: ['hip', 'gable'], FlightHall: ['vault'], HallOfFossils: ['vault', 'lantern'], ArmsArmour: ['gable', 'coffers'],
  Greenhouse: ['glasshouse'], Theater: ['waves'], Planetarium: ['planetarium'], Library: ['dome', 'coffers'],
  DiscoveryRoom: ['lantern', 'sawtooth'], SculptureGarden: ['glasshouse', 'lantern'],
  Cafeteria: ['sawtooth', 'vault'], GiftShop: ['lantern', 'gable'],
  Warehouse: ['sawtooth'], LoadingDock: ['sawtooth'], RestorationLab: ['sawtooth'], Offices: ['lantern', 'sawtooth'],
}
ROOFS.flat = { label: 'Flat', colors: [LEAD, [0.42, 0.42, 0.45]], cuts: none, glass: never, rise: () => 0 }

// The part of a shape where value is under a level, and the part over it. Points: [x, z, d], d along with them.
function divide(shape, value, level) {
  const parts = [[], []], over = shape.map(p => { const a = value(p) - level; return Math.abs(a) < 1e-6 ? 0 : a })
  const sides = over.filter(a => a)
  // Over and under by turns, round a pass between two hills: as two triangles.
  if (shape.length > 3 && sides.filter((a, k) => a * sides[(k + 1) % sides.length] < 0).length > 2) {
    return shape.slice(2).flatMap((q, k) => divide([shape[0], shape[k + 1], q], value, level))
  }
  shape.forEach((p, k) => {
    const q = shape[(k + 1) % shape.length], a = over[k], b = over[(k + 1) % shape.length]
    // A point on the line belongs with those beside it; a stretch of the line, over it.
    const near = a ? [a] : [over.at(k - 1) || 1, b || 1]
    if (near.some(v => v < 0)) parts[0].push(p)
    if (near.some(v => v > 0)) parts[1].push(p)
    if (a * b < 0) {
      // Worked out the same way from either side, so neighbours meet exactly.
      const [from, to, t] = p[0] < q[0] || p[0] === q[0] && p[1] < q[1] ? [p, q, a / (a - b)] : [q, p, b / (b - a)]
      const cut = from.map((v, n) => v + (to[n] - v) * t)
      for (const part of parts) part.push(cut)
    }
  })
  return parts.filter(part => part.length > 2 && Math.abs(part.reduce((sum, p, k) => {
    const q = part[(k + 1) % part.length]
    return sum + p[0] * q[1] - q[0] * p[1]
  }, 0)) > 1e-4)
}

// Every space's roof, for a layout with .walls and .floors -> [{ space, label, colors, peak, pieces, sides, bars }]
//   peak    studs from the ceiling height to the highest point
//   pieces  { points: [[x, y, z]], glass }, in order as seen from above
//   sides   { a, b, low: [at a, at b], high, glass, edge }: upright, between two heights or, edge, over a wall
//   bars    the glass's frame: [from, to]
// An upright glass side also has out: the way it faces, [x, z].
// The round room's roof is under the court's, which covers both.
function roofsOf(L) {
  const T = L.tile, out = []
  for (const space of L.spaces) {
    const names = new Set([space.name, ...L.spaces.filter(s => s.inside === space.name).map(s => s.name)])
    const tiles = [...names].flatMap(name => L.floors.get(name) || [])
    if (!tiles.length) continue
    // The walls round it.
    const walls = []
    for (const e of L.walls.edges.values()) if (names.has(e.p) !== names.has(e.q)) {
      walls.push([e.i * T, e.j * T, (e.i + (e.axis === 'x')) * T, (e.j + (e.axis === 'z')) * T])
    }
    for (const { a, b, left, right } of L.walls.slants) if (names.has(left) !== names.has(right)) walls.push([...a, ...b].map(v => v * T))
    const known = new Map()
    const point = (x, z) => {
      const key = Math.round(x * 1e3) * 1e7 + Math.round(z * 1e3)
      if (known.has(key)) return known.get(key)
      let least = Infinity
      for (const [ax, az, bx, bz] of walls) {
        const ux = bx - ax, uz = bz - az, t = Math.max(0, Math.min(1, ((x - ax) * ux + (z - az) * uz) / (ux * ux + uz * uz)))
        const dx = x - ax - ux * t, dz = z - az - uz * t
        least = Math.min(least, dx * dx + dz * dz)
      }
      const found = [x, z, Math.sqrt(least)]
      known.set(key, found)
      return found
    }
    // Pieces half a tile wide.
    let cells = tiles.flatMap(({ i, j, shape }) => {
      const whole = shape || [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]
      return divide(whole.map(p => p.map(v => Math.round(v * T * 1e4) / 1e4)), v => v[0], (i + 0.5) * T).flatMap(part => divide(part, v => v[1], (j + 0.5) * T))
    }).map(cell => cell.map(([x, z]) => point(x, z)))
    const [x0, x1, z0, z1] = space.box.map(v => v * T)
    const host = L.spaces.find(s => s.name === space.inside)
    const R = { headroom: host ? host.top - space.top - 2 : Infinity, deep: Math.max(...cells.flat().map(D)), mid: [(x0 + x1) / 2, (z0 + z1) / 2], half: [(x1 - x0) / 2, (z1 - z0) / 2], across: x1 - x0 <= z1 - z0 ? 0 : 1 }
    // The seed's pick. A ridge needs a room that nearly fills its box; others get a roof that follows the walls.
    let hash = L.seed || 1
    for (const ch of space.name) hash = Math.imul(hash ^ ch.charCodeAt(0), 16777619)
    hash = (hash ^ hash >>> 13) >>> 0
    const list = space.kind === 'Corridor' ? ['hall', 'hall', 'skylit'] : ROOF_OF[space.name] || ['hip', 'lantern']
    let kind = list[hash % list.length]
    if (ROOFS[kind].axis && tiles.length * T * T < 0.8 * (x1 - x0) * (z1 - z0)) kind = ROOFS[kind].axis
    const roof = ROOFS[kind]
    for (const [value, levels] of roof.cuts(R)) for (const level of levels) {
      cells = cells.flatMap(cell => {
        const at = cell.map(value)
        return Math.min(...at) < level - 1e-6 && Math.max(...at) > level + 1e-6 ? divide(cell, value, level) : [cell]
      })
    }
    const top = space.top ?? space.height, edges = new Map(), sides = [], bars = []
    let peak = 0
    const pieces = cells.map(cell => {
      const mid = [0, 1, 2].map(k => cell.reduce((sum, v) => sum + v[k], 0) / cell.length), glass = roof.glass(R, mid)
      const points = cell.map(v => [v[0], top + Math.max(0, roof.rise(R, v, mid)), v[1]])
      points.forEach((p, k) => {
        const q = points[(k + 1) % points.length], names = [p, q].map(v => Math.round(v[0] * 1e3) * 1e7 + Math.round(v[2] * 1e3))
        peak = Math.max(peak, p[1] - top)
        if (names[0] === names[1]) return
        const turned = names[0] > names[1], key = turned ? names[1] + ' ' + names[0] : names[0] + ' ' + names[1]
        edges.set(key, [...edges.get(key) || [], { a: turned ? q : p, b: turned ? p : q, glass, mid }])
      })
      // Bars along the tiles, and across them for a lattice.
      if (glass && roof.lattice && points.length === 4) {
        const byCorner = [...points].sort((p, q) => p[0] + p[2] - q[0] - q[2])
        bars.push([byCorner[0], byCorner[3]])
      }
      return { points, glass }
    })
    for (const [first, second] of edges.values()) {
      const { a, b } = first, at = [a[0], a[2]], to = [b[0], b[2]]
      const onTile = [0, 1].some(k => at[k] === to[k] && at[k] % T === 0)
      if ((first.glass || second?.glass) && (onTile || first.glass !== second?.glass)) bars.push([a, b])
      const other = second ? [second.a[1], second.b[1]] : [top, top], own = [a[1], b[1]]
      if (Math.abs(own[0] - other[0]) + Math.abs(own[1] - other[1]) < 0.02) continue
      const low = own.map((y, k) => Math.min(y, other[k])), high = own.map((y, k) => Math.max(y, other[k]))
      const side = { a: at, b: to, low, high, glass: !!second && roof.sides === 'glass', edge: !second }
      if (side.glass) { // faces out over the lower of the two
        const under = own[0] + own[1] < other[0] + other[1] ? first : second, n = [to[1] - at[1], at[0] - to[0]], long = Math.hypot(...n)
        const to0 = Math.sign((under.mid[0] - at[0]) * n[0] + (under.mid[1] - at[1]) * n[1])
        side.out = n.map(v => v * to0 / long)
      }
      sides.push(side)
    }
    out.push({ space, kind, label: roof.label, colors: roof.colors, peak, pieces, sides, bars })
  }
  return out
}

// Windows: the game's tall sash windows (LevelBuilder's Windows section), on the grid.
const WINDOW = { width: 6, sill: 4.5, top: 16, tall: 24, least: 8, view: 120 } // studs
// Rooms better off closed, or all glass already.
const NO_WINDOWS = new Set(['Elevator', 'HallOfLegends', 'Greenhouse', 'Planetarium', 'Theater', 'StorageVault', 'BoilerRoom', 'SecurityRoom', 'Restrooms', 'Archives'])
// The windows of a layout with .walls -> [{ room, x, z (its middle), u (along the wall), n (into the room), low, high }]
// In rooms' outside walls, 2 tiles wide with 2 or more between them and 1 at each end of the
// wall and beside doors, where nothing else of the museum is within 120 studs outside.
// Marks what they cut: .hole on edges and posts, .holes on angled walls.
function windowsOf(L) {
  const T = L.tile, { owner, edges, posts, slants } = L.walls, HALF = WINDOW.width / 2, windows = []
  const spaces = new Map(L.spaces.map(s => [s.name, s]))
  const suits = name => spaces.get(name)?.kind === 'Room' && !NO_WINDOWS.has(name)
  // The first tile of each window along a wall of this many: evenly, the same from both ends.
  const along = count => {
    let many = Math.floor(count / 4)
    if (many > 1 && many % 2 && count % 2) many-- // no middle to put one on
    const start = Math.floor((count - (many * 4 - 2)) / 2)
    return [...Array(many).keys()].map(k => k < many / 2 ? start + k * 4 : count - 2 - start - (many - 1 - k) * 4)
  }
  const add = (room, floor, x, z, u, n) => {
    const s = spaces.get(room), ceiling = s.top ?? s.height, low = floor + WINDOW.sill
    const high = Math.min(floor + (ceiling - floor >= 32 ? WINDOW.tall : WINDOW.top), ceiling - 4)
    if (high - low < WINDOW.least) return null
    for (const side of [-HALF, 0, HALF]) for (let d = 2; d < WINDOW.view; d += 2) {
      if (owner.has(`${Math.floor((x + u[0] * side - n[0] * d) / T)},${Math.floor((z + u[1] * side - n[1] * d) / T)}`)) return null
    }
    windows.push({ room, x, z, u, n, low, high })
    return { low, high }
  }
  // Straight walls: stretches of edges in a row, ended by doors and corners.
  const rows = new Map()
  for (const e of edges.values()) {
    const room = e.p || e.q, floor = e.floors[e.p ? 0 : 1]
    if (e.p && e.q || e.door || floor === null || !suits(room)) continue
    const x = e.axis === 'x', key = `${room},${e.axis},${x ? e.j : e.i},${!!e.p},${floor}`
    if (!rows.has(key)) rows.set(key, { room, floor, x, line: x ? e.j : e.i, side: e.p ? -1 : 1, at: new Map() })
    rows.get(key).at.set(x ? e.i : e.j, e)
  }
  for (const { room, floor, x, line, side, at } of rows.values()) for (const from of at.keys()) {
    if (at.has(from - 1)) continue
    let count = 1
    while (at.has(from + count)) count++
    for (const k of along(count)) {
      const mid = from + k + 1, hole = add(room, floor, (x ? mid : line) * T, (x ? line : mid) * T, x ? [1, 0] : [0, 1], x ? [0, side] : [side, 0])
      if (!hole) continue
      at.get(mid - 1).hole = { ...hole, from: T - HALF, to: T }
      at.get(mid).hole = { ...hole, from: 0, to: HALF }
      posts.get(x ? `${mid},${line}` : `${line},${mid}`).hole = hole
    }
  }
  // Angled ones, on the cells paintings use.
  for (const slant of slants) {
    const { a, b, left, right, floors } = slant, room = left || right, side = left ? 1 : -1, floor = floors[left ? 0 : 1]
    if (left && right || floor === null || !suits(room)) continue
    const long = Math.hypot(b[0] - a[0], b[1] - a[1]) * T, u = [(b[0] - a[0]) * T / long, (b[1] - a[1]) * T / long]
    const count = Math.floor((long - 1) / T), start = (long - count * T) / 2
    slant.holes = along(count).flatMap(k => {
      const mid = start + (k + 1) * T, hole = add(room, floor, a[0] * T + u[0] * mid, a[1] * T + u[1] * mid, u, [u[1] * side, -u[0] * side])
      return hole ? [{ ...hole, from: mid - HALF, to: mid + HALF }] : []
    })
  }
  return windows
}

// layout, wallsOf(layout) -> { cells, slots }: rectangles on wall faces, each
// { room, o, u, n, a0, a1, y0, y1 } in studs: from a0 to a1 along u from o, on
// the face that looks towards n. Slots also have w, h (cells) and hue.
// An angled wall has no grid lines, so its cells are centred along it.
function paintingGrid(L, walls) {
  const T = L.tile, HALF = 0.5, P = L.paint
  const covers = (piece, y0, y1) => piece && piece.bottom <= y0 && piece.top >= y1
  const touches = (piece, y0, y1) => piece && piece.bottom < y1 && piece.top > y0
  const spaces = new Map(L.spaces.map(s => [s.name, s])), cells = [], slots = []
  // Things standing by a wall that are taller than a painting hangs low: none go behind them.
  const tall = [...(L.examples || []).map(({ room, kind, x, z, turned }) => {
    const parts = PROPS[kind].parts.filter(p => p[3] > P.bottom), [across, deep] = [0, 1].map(k => Math.max(0, ...parts.map(p => p[k])) / 2)
    return parts.length && { room, x, z, w: turned ? deep : across, d: turned ? across : deep }
  }), ...(L.lights || []).map(({ room, x, z, tile }) => tile && { room, x, z, w: 1, d: 1 })].filter(Boolean)
  // Is one of them before this face, from a0 to a1 studs along it?
  const hidden = ({ room, o, u, n }, a0, a1) => tall.some(t => {
    if (t.room !== room) return false
    const by = [t.x - o[0], t.z - o[1]], reach = v => Math.abs(v[0]) * t.w + Math.abs(v[1]) * t.d
    const along = by[0] * u[0] + by[1] * u[1], out = by[0] * n[0] + by[1] * n[1]
    return out > 0 && out - reach(n) < 1.5 * T && along + reach(u) > a0 && along - reach(u) < a1
  })
  const hangs = room => {
    const s = spaces.get(room)
    if (!s || P.none.includes(room)) return false
    return s.kind !== 'Corridor' || Math.max(s.box[1] - s.box[0], s.box[3] - s.box[2]) * T >= P.minCorridor
  }

  // Shares one face's cells out into slots of random sizes.
  // cell(r, k): is it on the face? runs(r, k): does the face run on past the start of column k?
  const fill = ({ room, floor, o, u, n }, ks, cell, runs, seed) => {
    const place = { room, o, u, n }
    // Rows of cells inside the band and under the ceiling.
    const s = spaces.get(room), r0 = Math.ceil((floor + P.bottom) / T)
    const r1 = Math.floor(Math.min(floor + P.topEdge, s.top ?? s.height) / T) - 1
    const rect = (r, k, w, h, gap) => {
      let a0 = -Infinity, a1 = Infinity
      for (let rr = r; rr < r + h; rr++) {
        a0 = Math.max(a0, k * T + (runs(rr, k) ? 0 : HALF))
        a1 = Math.min(a1, (k + w) * T - (runs(rr, k + w) ? 0 : HALF))
      }
      return { ...place, a0: a0 + gap, a1: a1 - gap, y0: r * T + gap, y1: (r + h) * T - gap }
    }
    const used = new Set()
    const free = (r, k, w, h) => {
      if (r + h - 1 > r1) return false
      for (let rr = r; rr < r + h; rr++) for (let kk = k; kk < k + w; kk++) {
        if (!cell(rr, kk) || used.has(rr + ',' + kk) || kk < k + w - 1 && !runs(rr, kk + 1)) return false
      }
      return true
    }
    // The game's own seed for this face; its random numbers can't be repeated here, so sizes differ.
    for (const ch of room) seed = (((seed * 31 + ch.charCodeAt(0)) % 2147483647) + 2147483647) % 2147483647
    const random = () => {
      seed = (seed + 0x6D2B79F5) | 0
      let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
      t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
      return ((t ^ t >>> 14) >>> 0) / 4294967296
    }
    for (let r = r0; r <= r1; r++) for (const k of ks) {
      if (!cell(r, k)) continue
      cells.push(rect(r, k, 1, 1, 0))
      if (used.has(r + ',' + k)) continue
      // A random size, shrunk to the biggest that fits (1 x 1 always does).
      const wantW = 1 + Math.floor(random() * P.maxWide), wantH = 1 + Math.floor(random() * P.maxHigh)
      let [w, h] = [1, 1]
      for (let hh = wantH; hh >= 1; hh--) for (let ww = wantW; ww >= 1; ww--) {
        if (ww * hh > w * h && free(r, k, ww, hh)) [w, h] = [ww, hh]
      }
      for (let rr = r; rr < r + h; rr++) for (let kk = k; kk < k + w; kk++) used.add(rr + ',' + kk)
      slots.push({ ...rect(r, k, w, h, P.gap), w, h, hue: random() })
    }
  }

  // Each room's faces on the grid: the walls it stands beside, by grid line and side.
  const faces = new Map()
  for (const e of walls.edges.values()) {
    for (const [room, side, floor] of [[e.p, -1, e.floors[0]], [e.q, 1, e.floors[1]]]) {
      if (!hangs(room) || floor === null) continue // none on stairs
      const line = e.axis === 'x' ? e.j : e.i, k = e.axis === 'x' ? e.i : e.j, key = `${room},${e.axis},${line},${side},${floor}`
      if (!faces.has(key)) faces.set(key, { room, floor, axis: e.axis, line, side, columns: new Map() })
      faces.get(key).columns.set(k, e)
    }
  }
  for (const { room, floor, axis, line, side, columns } of faces.values()) {
    const c = line * T + side * HALF, x = axis === 'x'
    const face = x ? { room, floor, o: [0, c], u: [1, 0], n: [0, side] } : { room, floor, o: [c, 0], u: [0, 1], n: [side, 0] }
    // Clear of windows and of tall things.
    const open = new Set([...columns.keys()].filter(k => !columns.get(k).hole && !hidden(face, k * T, (k + 1) * T)))
    const cell = (r, k) => open.has(k) && covers(columns.get(k), r * T, (r + 1) * T)
    // Past grid point k: a post in the wall, and no wall coming out of it into the room?
    const runs = (r, k) => {
      const out = side > 0 ? line : line - 1, post = walls.posts.get(x ? `${k},${line}` : `${line},${k}`)
      return covers(post, r * T, (r + 1) * T) && !post.round
        && !touches(walls.edges.get(x ? `z,${k},${out}` : `x,${out},${k}`), r * T, (r + 1) * T)
    }
    fill(face, [...columns.keys()].sort((a, b) => a - b), cell, runs,
      P.seed * 7919 + (x ? 1 : 2) * 131 + side * 17 + Math.floor(c * 2) * 101)
  }
  // The angled ones: as many whole cells as fit clear of both ends.
  for (const { a, b, left, right, floors, holes = [] } of walls.slants) {
    const long = Math.hypot(b[0] - a[0], b[1] - a[1]) * T, u = [(b[0] - a[0]) * T / long, (b[1] - a[1]) * T / long]
    const count = Math.floor((long - 2 * HALF) / T), start = (long - count * T) / 2
    for (const [room, side, floor] of [[left, 1, floors[0]], [right, -1, floors[1]]]) {
      if (!hangs(room) || floor === null) continue
      const n = [u[1] * side, -u[0] * side], o = [0, 1].map(k => a[k] * T + u[k] * start + n[k] * HALF)
      const open = new Set([...Array(count).keys()].filter(k => !holes.some(h => h.from < start + (k + 1) * T && h.to > start + k * T)
        && !hidden({ room, o, u, n }, k * T, (k + 1) * T)))
      fill({ room, floor, o, u, n }, [...open], (r, k) => open.has(k), () => true,
        P.seed * 7919 + a[0] * 131 + a[1] * 17 + side)
    }
  }
  return { cells, slots }
}

// Where props can stand (the game has no rule for this yet) -> { spots: [{ room, i, j, y, kind }], way }
//   wall:  against a wall          open: out on the floor
//   clear: keep free, so a way 3 tiles wide always joins every door of the room
// Tiles cut by an angled wall aren't listed, nor are stairs or spaces with no paintings (the lift).
// way: the tiles along the middle of those ways, { room, i, j, door }.
function propGrid(L, walls, floors) {
  const spots = [], ways = []
  for (const s of L.spaces) {
    if (L.paint.none.includes(s.name)) continue
    const own = floors.get(s.name) || []
    const whole = new Map(own.filter(t => !t.shape && t.y !== null).map(t => [`${t.i},${t.j}`, t.y]))
    const around = (i, j) => [-1, 0, 1].flatMap(x => [-1, 0, 1].map(y => `${i + x},${j + y}`))
    // The tiles just inside each doorway.
    const doors = new Map(), clear = new Set()
    for (const { axis, i, j, p, q, door } of walls.edges.values()) {
      if (!door || p !== s.name && q !== s.name) continue
      const tile = q === s.name ? [i, j] : axis === 'x' ? [i, j - 1] : [i - 1, j]
      doors.set(door.index, [...doors.get(door.index) || [], tile])
      clear.add(tile.join())
    }
    const starts = [...doors.values()].map(t => t.sort((a, b) => a[0] - b[0] || a[1] - b[1])[t.length >> 1].join())
    // The shortest ways between them, keeping off the walls and sharing where they can.
    const middle = new Set([...whole.keys()].filter(t => around(...t.split(',').map(Number)).every(n => whole.has(n))))
    const tiles = new Set(own.map(t => `${t.i},${t.j}`))
    for (const { i, j, y } of own) if (y === null) for (const n of around(i, j)) clear.add(n) // the foot and top of stairs
    const way = new Set(starts)
    starts.forEach((start, n) => {
      const cost = new Map([[start, 0]]), from = new Map(), queue = [[0, start]]
      while (queue.length) {
        const [c, tile] = queue.pop() // the nearest is last
        if (c > cost.get(tile)) continue
        const [i, j] = tile.split(',').map(Number)
        for (const next of around(i, j)) {
          if (next === tile || !tiles.has(next)) continue
          const [x, y] = next.split(',').map(Number)
          if (x !== i && y !== j && !(tiles.has(`${x},${j}`) && tiles.has(`${i},${y}`))) continue
          const to = c + Math.hypot(x - i, y - j) * (middle.has(next) ? 1 : 4) * (way.has(next) ? 0.7 : 1)
          if (to >= (cost.get(next) ?? Infinity)) continue
          cost.set(next, to)
          from.set(next, tile)
          let lo = 0, hi = queue.length
          while (lo < hi) { const mid = lo + hi >> 1; if (queue[mid][0] > to) lo = mid + 1; else hi = mid }
          queue.splice(lo, 0, [to, next])
        }
      }
      for (const end of starts.slice(n + 1)) for (let t = end; t; t = from.get(t)) way.add(t)
    })
    for (const t of way) ways.push({ room: s.name, i: +t.split(',')[0], j: +t.split(',')[1], door: starts.includes(t) })
    for (const t of way) for (const n of around(...t.split(',').map(Number))) clear.add(n)
    for (const [t, y] of whole) {
      const [i, j] = t.split(',').map(Number)
      const inside = [[i - 1, j], [i + 1, j], [i, j - 1], [i, j + 1]].every(n => whole.has(n.join()))
      spots.push({ room: s.name, i, j, y, kind: clear.has(t) ? 'clear' : inside ? 'open' : 'wall' })
    }
  }
  return { spots, way: ways }
}

// Every square stud of a layout with .walls and .floors, these props standing in it
//   -> { block, floor, roof: arrays by z * W + x, W, H, x0, z0: the first one's corner, wide, low, high: the same in tiles }
// block: how high it blocks the view (Infinity for walls), roof: the ceiling or door top.
function studs(L, props) {
  const T = L.tile
  const low = [0, 2].map(k => Math.min(...L.spaces.map(s => s.box[k])) - 2), high = [1, 3].map(k => Math.max(...L.spaces.map(s => s.box[k])) + 2)
  const wide = high[0] - low[0], W = wide * T, H = (high[1] - low[1]) * T, x0 = low[0] * T, z0 = low[1] * T
  const block = new Float32Array(W * H).fill(Infinity), floor = new Float32Array(W * H), roof = new Float32Array(W * H).fill(Infinity)
  const spaces = new Map(L.spaces.map(s => [s.name, s])), stairs = new Map(L.stairs.map(s => [s.name, s]))
  const each = (ax, bx, az, bz, set) => {
    for (let z = Math.floor(az); z < bz; z++) for (let x = Math.floor(ax); x < bx; x++) set((z - z0) * W + x - x0, x + 0.5, z + 0.5)
  }
  for (const [name, tiles] of L.floors) for (const { i, j, y, shape } of tiles) {
    const s = spaces.get(name), f = stairs.get(name)
    each(i * T, i * T + T, j * T, j * T + T, (at, x, z) => {
      if (shape && !within(shape, x / T, z / T)) return
      const up = y ?? f.y0 + (f.y1 - f.y0) * ((f.axis === 'x' ? x : z) / T - f.a0) / (f.a1 - f.a0)
      block[at] = floor[at] = up
      roof[at] = s.top ?? s.height
    })
  }
  const line = (ax, az, bx, bz, set) => each(Math.min(ax, bx) - 1, Math.max(ax, bx) + 1, Math.min(az, bz) - 1, Math.max(az, bz) + 1, (at, x, z) => {
    const ux = bx - ax, uz = bz - az, t = Math.max(0, Math.min(1, ((x - ax) * ux + (z - az) * uz) / (ux * ux + uz * uz)))
    if (Math.hypot(x - ax - ux * t, z - az - uz * t) <= 0.71) set(at) // no way through between two studs
  })
  for (const e of L.walls.edges.values()) if (e.door) {
    line(e.i * T, e.j * T, (e.i + (e.axis === 'x')) * T, (e.j + (e.axis === 'z')) * T, at => { roof[at] = Math.min(roof[at], e.door.height) })
  }
  for (const e of L.walls.edges.values()) if (!e.door) {
    line(e.i * T, e.j * T, (e.i + (e.axis === 'x')) * T, (e.j + (e.axis === 'z')) * T, at => { block[at] = Infinity })
  }
  for (const { a, b } of L.walls.slants) line(a[0] * T, a[1] * T, b[0] * T, b[1] * T, at => { block[at] = Infinity })
  for (const { kind, x, y, z, turned } of props) for (const [across, deep, , top] of PROPS[kind].parts) {
    const w = (turned ? deep : across) / 2, d = (turned ? across : deep) / 2
    each(Math.round(x - w), Math.round(x + w), Math.round(z - d), Math.round(z + d), at => { block[at] = Math.max(block[at], y + top) })
  }
  return { block, floor, roof, W, H, x0, z0, wide, low, high }
}

// What can be seen from the ways through the level, for a layout with .walls,
// .floors and .way, past these props -> { seen, doors, side, longest }:
//   seen(i, j)     studs of way that a body standing on the tile can be seen from
//   doors(i, j)    which of its room's own doorways see it, as bits (in the order of .way)
//   side(i, j)     over 0: it is seen mostly from the east or west, under 0: north or south
//   longest(name)  the longest open view from a space's ways, studs
// Looks all round from every tile of way at eye height, a stud at a time. Walls
// stop it; props, stairs and the tops of doorways hide what is behind them.
function sight(L, props) {
  const T = L.tile, EYE = 5.5, FAR = 160, RAYS = 256, { block, floor, roof, W, x0, z0, wide, low, high } = studs(L, props)

  const count = wide * (high[1] - low[1]), seen = new Uint16Array(count), doors = new Uint32Array(count), nth = new Map(), side = new Float32Array(count)
  const stamp = new Int32Array(count).fill(-1), roomAt = new Array(count), longest = new Map()
  const tileAt = (i, j) => (j - low[1]) * wide + i - low[0]
  for (const [key, name] of L.walls.owner) roomAt[tileAt(...key.split(',').map(Number))] = name
  L.way.forEach(({ room, i, j, door }, n) => {
    const x = (i + 0.5) * T - x0, z = (j + 0.5) * T - z0, eye = floor[Math.floor(z) * W + Math.floor(x)] + EYE
    let far = longest.get(room) || 0
    if (door) nth.set(room, (nth.get(room) ?? -1) + 1)
    for (let r = 0; r < RAYS; r++) {
      const dx = Math.cos(r / RAYS * 2 * Math.PI), dz = Math.sin(r / RAYS * 2 * Math.PI)
      let under = -Infinity, over = Infinity // the slopes still open between what's hidden below and above
      for (let d = 1; d <= FAR; d++) {
        const px = Math.floor(x + dx * d), pz = Math.floor(z + dz * d), at = pz * W + px
        if (block[at] === Infinity) break
        over = Math.min(over, (roof[at] - eye) / d)
        if ((floor[at] + 5 - eye) / d > under && (floor[at] + 1 - eye) / d < over) {
          const tile = Math.floor(pz / T) * wide + Math.floor(px / T)
          if (d > far) far = d
          if (stamp[tile] !== n) {
            stamp[tile] = n
            seen[tile]++
            side[tile] += Math.abs(dx) - Math.abs(dz)
            if (door && roomAt[tile] === room) doors[tile] |= 1 << nth.get(room)
          }
        }
        under = Math.max(under, (block[at] - eye) / d)
        if (under >= over) break
      }
    }
    longest.set(room, far)
  })
  return { seen: (i, j) => seen[tileAt(i, j)] * T, doors: (i, j) => doors[tileAt(i, j)], side: (i, j) => side[tileAt(i, j)], longest: name => longest.get(name) || 0 }
}
// How far a room's cover is, by sight() results: with someone in one of its doorways,
// the mean distance (studs) from where they can see you on a way to the nearest floor
// they can't see. FAR where there is none.
function coverDistance(L, view, name) {
  const FAR = 60, spots = L.props.filter(p => p.room === name), n = L.way.filter(t => t.room === name && t.door).length
  let sum = 0, count = 0
  for (let door = 0; door < n; door++) {
    const seen = t => view.doors(t.i, t.j) >> door & 1, hidden = spots.filter(t => !seen(t))
    for (const t of L.way) if (t.room === name && seen(t)) {
      let best = FAR
      for (const h of hidden) best = Math.min(best, Math.hypot(h.i - t.i, h.j - t.j) * L.tile)
      sum += best
      count++
    }
  }
  return count ? sum / count : 0
}
// Does the line between two points cross this box, [x0, x1, z0, z1]?
function crosses([ax, az], [bx, bz], [x0, x1, z0, z1]) {
  let from = 0, to = 1
  for (const [a, d, lo, hi] of [[ax, bx - ax, x0, x1], [az, bz - az, z0, z1]]) {
    if (!d) { if (a < lo || a > hi) return false; continue }
    const s = (lo - a) / d, t = (hi - a) / d
    from = Math.max(from, Math.min(s, t))
    to = Math.min(to, Math.max(s, t))
  }
  return from <= to
}
// Is x, z in this shape (its points in order, so always on the same side)?
function within(shape, x, z) {
  return shape.every((p, k) => {
    const q = shape[(k + 1) % shape.length]
    return (q[0] - p[0]) * (z - p[1]) - (q[1] - p[1]) * (x - p[0]) >= -1e-6
  })
}

// Props: placeholder blocks that mark where things go, to be swapped for models later.
// kind: [role, tiles across, tiles deep, studs wide, deep, high]. Across is along its front.
const ROLES = {
  star: [0.85, 0.66, 0.25], // what the room is about
  exhibit: [0.36, 0.55, 0.78], // things to look at
  cover: [0.88, 0.85, 0.78], // stands across the view
  hide: [0.6, 0.2, 0.2], // you can get inside
  furniture: [0.55, 0.37, 0.24],
  storage: [0.68, 0.52, 0.33],
  machine: [0.45, 0.49, 0.54],
  plant: [0.36, 0.58, 0.32],
}
const KINDS = {
  bench: ['furniture', 2, 1, 7, 2, 2], cabinet: ['hide', 1, 1, 3, 2.8, 8], screen: ['cover', 2, 1, 7.6, 1, 9],
  case: ['exhibit', 2, 1, 7, 3, 5.6], pedestal: ['exhibit', 1, 1, 2.6, 2.6, 5.5], statue: ['exhibit', 1, 1, 2.8, 2.8, 8],
  // Galleries
  'grand statue': ['star', 2, 2, 6, 6, 12], column: ['exhibit', 1, 1, 3, 3, 12], frieze: ['cover', 2, 1, 7.6, 1.2, 9],
  obelisk: ['star', 2, 2, 6, 6, 16], sarcophagus: ['exhibit', 2, 1, 7, 3, 4], 'upright coffin': ['exhibit', 1, 1, 3, 2, 8], 'hieroglyph wall': ['cover', 2, 1, 7.6, 1.2, 9], 'guardian statue': ['exhibit', 1, 1, 3, 3, 9],
  'winged bull': ['star', 3, 2, 10, 5, 11], 'relief slab': ['cover', 2, 1, 7.6, 1.2, 9],
  buddha: ['star', 2, 2, 7, 6, 10], 'folding screen': ['cover', 2, 1, 7.4, 1.4, 7], 'samurai armour': ['exhibit', 1, 1, 2.6, 2.6, 7], 'stone lion': ['exhibit', 1, 1, 2.8, 3, 6],
  'mounted knight': ['star', 3, 2, 11, 5, 11], 'suit of armour': ['exhibit', 1, 1, 2.6, 2.6, 8], 'weapon rack': ['exhibit', 2, 1, 7, 1.4, 8], 'banner wall': ['cover', 2, 1, 7.6, 1, 10],
  skeleton: ['star', 5, 2, 19, 7, 12], 'fossil slab': ['cover', 2, 1, 7.6, 1.6, 8], 'skull stand': ['exhibit', 1, 1, 3, 3, 5.5],
  aircraft: ['star', 5, 4, 18, 15, 8], 'space capsule': ['exhibit', 2, 2, 6, 6, 8], engine: ['exhibit', 2, 1, 6, 3, 5], 'info wall': ['cover', 2, 1, 7.6, 1, 9],
  globe: ['star', 2, 2, 6, 6, 9], 'hands-on table': ['exhibit', 2, 1, 7, 3, 3],
  creature: ['star', 2, 2, 5, 5, 11], 'legend figure': ['exhibit', 1, 1, 3, 3, 9],
  tree: ['star', 2, 2, 7, 7, 12], planter: ['plant', 2, 2, 7, 7, 7], hedge: ['cover', 2, 1, 7.6, 2.6, 7], 'planting bed': ['plant', 3, 1, 11, 3, 3.5], 'potting bench': ['furniture', 2, 1, 7, 2.4, 3.4],
  // Visitors
  'info desk': ['furniture', 2, 2, 7, 7, 3.4], counter: ['furniture', 2, 1, 7, 2.4, 3.4], 'coat rack': ['cover', 2, 1, 7, 2, 6.5],
  till: ['furniture', 2, 1, 7, 3, 3.6], 'display table': ['furniture', 1, 1, 3.2, 3.2, 3], 'gift shelf': ['cover', 2, 1, 7, 2, 7],
  'dining table': ['furniture', 2, 2, 7, 7, 3], 'serving counter': ['furniture', 2, 1, 7, 2.6, 3.8], 'vending machine': ['machine', 1, 1, 3.4, 2.8, 7],
  stage: ['star', 5, 2, 19, 7.5, 2.4], 'seat row': ['furniture', 3, 1, 11, 2.6, 3.4], projector: ['star', 2, 2, 5, 5, 8],
  bookcase: ['cover', 2, 1, 7, 2, 9], 'reading table': ['furniture', 2, 1, 7, 3, 3],
  'toilet stall': ['hide', 1, 1, 3, 3, 7], 'row of stalls': ['hide', 3, 1, 11, 3, 7], sinks: ['machine', 2, 1, 7, 2, 3.4],
  // Staff
  stove: ['machine', 2, 1, 7, 2.8, 3.6], fridge: ['machine', 1, 1, 3.4, 2.8, 8], 'prep table': ['furniture', 2, 1, 7, 3, 3.4], 'kitchen rack': ['cover', 2, 1, 7, 2, 7],
  desk: ['furniture', 2, 1, 6, 3, 3], partition: ['cover', 2, 1, 7.6, 0.8, 6.5], 'filing cabinet': ['storage', 1, 1, 3, 2.6, 4],
  workbench: ['furniture', 2, 1, 7, 3, 3.4], easel: ['exhibit', 1, 1, 3, 2.4, 7], 'tool shelf': ['cover', 2, 1, 7, 2, 7],
  'specimen shelf': ['cover', 2, 1, 7, 2, 8], 'specimen tank': ['exhibit', 1, 1, 3, 3, 7], 'exam table': ['furniture', 2, 1, 7, 3, 3.2],
  'archive shelf': ['cover', 2, 1, 7.6, 2.4, 9], 'monitor wall': ['machine', 2, 1, 7, 2, 7], locker: ['hide', 1, 1, 3, 2.6, 7], console: ['machine', 2, 1, 7, 3, 3.6],
  // Stores
  'pallet rack': ['cover', 3, 1, 11.4, 3, 12], crate: ['storage', 1, 1, 3, 3, 3], 'crate stack': ['cover', 2, 2, 7, 7, 8], forklift: ['machine', 2, 1, 7, 3, 7], pallet: ['storage', 1, 1, 3.4, 3.4, 1.5],
  boiler: ['star', 2, 2, 6.5, 6.5, 13], 'pipe rack': ['cover', 2, 1, 7.6, 2, 7], 'control panel': ['machine', 2, 1, 6, 1.4, 7], 'water tank': ['machine', 2, 2, 6, 6, 9],
  'art rack': ['cover', 2, 1, 7.6, 2.6, 10], safe: ['storage', 1, 1, 3.2, 2.8, 5],
}
// A stud less than its tiles at most, to clear a wall on either side.
const PROPS = Object.fromEntries(Object.entries(KINDS).map(([kind, [role, across, deep, w, d, high]]) => [kind, { role, tiles: [across, deep], parts: [[Math.min(w, across * 4 - 1), Math.min(d, deep * 4 - 1), 0, high, ROLES[role]]] }]))

// What each room gets. centre: the one thing it is about. front: the same against a wall, that the rest faces.
// around: on two sides of the centre, facing it. flank: a pair beside up to two doorways.
// cover: tall, on the open floor. floor: the rest there. wall: along the walls. hide: up to 3 to get into.
// must: what it isn't that room without, placed first. most: the share of the floor's places that get cover.
// lay: how the floor is laid out: 'mirror', the same on both sides of the room's middle; 'rows', parallel, with aisles.
const gallery = (centre, cover, floor, wall, flank, must) => ({ centre, must, around: 'bench', flank, cover, floor, wall: ['bench', ...wall], hide: 'cabinet', lay: 'mirror' })
const rows = (cover, floor, wall, more) => ({ cover, floor, wall, hide: 'cabinet', lay: 'rows', ...more })
const FURNISH = {
  GreatHall: gallery('grand statue', 'screen', ['case', 'statue'], ['pedestal'], 'statue'),
  Atrium: gallery('info desk', 'planter', ['statue', 'case'], [], 'statue'),
  GreekRooms: gallery('grand statue', 'frieze', ['pedestal', 'statue', 'case'], ['pedestal'], 'column', ['statue']),
  EgyptianHall: gallery('obelisk', 'hieroglyph wall', ['sarcophagus', 'sarcophagus', 'case'], ['upright coffin'], 'guardian statue', ['sarcophagus']),
  AssyrianRooms: gallery('winged bull', 'relief slab', ['case', 'pedestal'], ['pedestal'], 'guardian statue'),
  EastAsianGallery: gallery('buddha', 'folding screen', ['samurai armour', 'case', 'pedestal'], ['samurai armour'], 'stone lion'),
  ArmsArmour: gallery('mounted knight', 'banner wall', ['case', 'suit of armour'], ['weapon rack'], 'suit of armour'),
  HallOfFossils: gallery('skeleton', 'fossil slab', ['case', 'skull stand'], ['skull stand']),
  FlightHall: gallery('aircraft', 'info wall', ['engine', 'space capsule', 'case'], ['pedestal'], null, ['engine']),
  DiscoveryRoom: gallery('globe', 'info wall', ['hands-on table', 'hands-on table', 'case'], [], null, ['hands-on table']),
  HallOfLegends: gallery('creature', 'screen', ['legend figure', 'case'], [], 'legend figure', ['legend figure']),
  SculptureGarden: gallery('grand statue', 'hedge', ['statue', 'statue', 'planter'], [], 'statue'),
  Greenhouse: { centre: 'tree', around: 'bench', cover: 'planter', floor: ['planting bed'], wall: ['potting bench', 'bench'], hide: 'cabinet', lay: 'rows' },
  Lobby: { centre: 'info desk', cover: 'planter', floor: ['bench'], wall: ['bench', 'counter'], lay: 'mirror' },
  CoatCheck: rows('coat rack', ['counter'], ['counter', 'bench'], { must: ['counter', 'coat rack'] }),
  GiftShop: rows('gift shelf', ['display table', 'till'], ['gift shelf', 'counter'], { must: ['till', 'display table'] }),
  Cafeteria: { cover: 'planter', floor: ['dining table'], most: 0.2, wall: ['serving counter', 'vending machine', 'bench'], hide: 'cabinet', lay: 'mirror', must: ['serving counter', 'serving counter', 'dining table', 'dining table'] },
  Restrooms: { cover: 'partition', floor: [], wall: ['sinks'], hide: 'toilet stall', lay: 'rows', must: ['row of stalls', 'sinks'] },
  Theater: { front: 'stage', cover: 'screen', most: 0, floor: ['seat row'], wall: ['bench'], hide: 'cabinet', lay: 'rows' },
  Planetarium: { centre: 'projector', cover: 'screen', most: 0.2, floor: ['seat row'], wall: ['bench'], hide: 'cabinet', lay: 'mirror', facing: 'centre' },
  Library: rows('bookcase', ['reading table'], ['bookcase', 'bench'], { most: 0.6, must: ['reading table'] }),
  Kitchen: rows('kitchen rack', ['prep table'], ['stove', 'fridge', 'sinks'], { most: 0.3, must: ['stove', 'fridge', 'sinks', 'prep table'] }),
  Offices: rows('partition', ['desk'], ['filing cabinet', 'desk'], { most: 0.35, must: ['desk', 'desk'] }),
  RestorationLab: rows('tool shelf', ['workbench', 'easel'], ['workbench', 'tool shelf'], { most: 0.3, must: ['workbench', 'easel'] }),
  SpecimenRoom: rows('specimen shelf', ['exam table', 'specimen tank'], ['specimen shelf', 'specimen tank'], { must: ['exam table', 'specimen tank'] }),
  Archives: rows('archive shelf', ['reading table'], ['archive shelf', 'filing cabinet'], { most: 0.7, must: ['reading table'] }),
  SecurityRoom: rows('partition', ['console'], ['monitor wall', 'filing cabinet'], { hide: 'locker', most: 0.2, must: ['monitor wall', 'console'] }),
  Warehouse: rows('pallet rack', ['crate stack', 'forklift', 'pallet'], ['pallet rack', 'crate'], { most: 0.6, must: ['forklift'] }),
  LoadingDock: rows('crate stack', ['forklift', 'pallet', 'crate'], ['crate', 'pallet'], { must: ['forklift', 'pallet'] }),
  BoilerRoom: { centre: 'boiler', cover: 'pipe rack', floor: ['water tank', 'crate'], wall: ['control panel', 'pipe rack'], hide: 'cabinet', lay: 'rows', must: ['control panel', 'water tank'] },
  StorageVault: rows('art rack', ['crate', 'crate stack'], ['art rack', 'safe', 'crate'], { most: 0.6, must: ['safe'] }),
}
const ANY_ROOM = gallery('grand statue', 'screen', ['case', 'case', 'statue'], ['pedestal']), CORRIDOR = { wall: ['bench'] }

// Example props for a layout with .walls, .floors, .props and .way
//   -> { props: [{ room, kind, x, y, z, turned, tiles }], bare, full }
// x, z: the middle in studs. face: the way its front looks. bare, full: sight() without and with them. Two tiles
// stay free round every one, so you can always get past; those against a wall
// stand flush with it. Placed by what can be seen from the ways:
//   centrepieces where the most doorways see them,
//   cabinets to hide in near a way, with tall cover between them and the doorways,
//   more tall cover on the most exposed floor, across the view; nothing on the least.
function exampleProps(L) {
  const T = L.tile, HALF = 0.5, GAP = 2, props = []
  const rooms = new Map(L.spaces.map(s => [s.name, { s, spots: new Map(), taken: new Set(), way: [] }]))
  for (const spot of L.props) rooms.get(spot.room).spots.set(`${spot.i},${spot.j}`, spot)
  for (const t of L.way) rooms.get(t.room).way.push(t)
  for (const { room, tile } of L.lights || []) if (tile) rooms.get(room).taken.add(tile) // standing lamps
  const sizeOf = (kind, turned) => turned ? [...PROPS[kind].tiles].reverse() : PROPS[kind].tiles
  // Its tiles from i, j on if they are all of this kind, and no prop is within GAP;
  // on open floor, no wall within the room's margin either.
  const fits = ({ spots, taken, margin }, kind, i, j, turned, where = 'open') => {
    const [w, d] = sizeOf(kind, turned), tiles = [], round = where === 'open' ? margin : GAP
    for (let x = i - round; x < i + w + round; x++) for (let z = j - round; z < j + d + round; z++) {
      const key = `${x},${z}`, own = x >= i && x < i + w && z >= j && z < j + d
      const near = x >= i - GAP && x < i + w + GAP && z >= j - GAP && z < j + d + GAP
      if (near && taken.has(key) || (own ? !spots.has(key) || spots.get(key).kind === 'clear' || where && spots.get(key).kind !== where : where === 'open' && !spots.has(key))) return null
      if (own) tiles.push(key)
    }
    return tiles
  }
  // face: the way its front looks, [x, z]; else out of the side nearest a way.
  const place = (room, kind, i, j, turned, where = 'open', dx = 0, dz = 0, face) => {
    const tiles = fits(room, kind, i, j, turned, where), [w, d] = sizeOf(kind, turned)
    if (!tiles) return false
    for (const key of tiles) room.taken.add(key)
    const mid = [i + w / 2, j + d / 2], sides = turned ? [[1, 0], [-1, 0]] : [[0, 1], [0, -1]]
    const far = ([x, z]) => Math.min(...room.way.map(t => Math.hypot(t.i + 0.5 - mid[0] - x * w / 2, t.j + 0.5 - mid[1] - z * d / 2)))
    if (!face) face = !room.way.length || far(sides[0]) <= far(sides[1]) ? sides[0] : sides[1]
    props.push({ room: room.s.name, kind, x: mid[0] * T + dx, y: room.spots.get(`${i},${j}`).y, z: mid[1] * T + dz, turned, face, tiles })
    return true
  }
  // GAP between two pieces not placed yet: { i, j, w, d } each.
  const apart = (a, b) => a.i + a.w + GAP <= b.i || b.i + b.w + GAP <= a.i || a.j + a.d + GAP <= b.j || b.j + b.d + GAP <= a.j
  const walled = key => L.walls.edges.has(key) && !L.walls.edges.get(key).door
  // The same against the wall beside tile i, j.
  const stand = (room, kind, i, j) => {
    // Nothing tall before a window.
    const free = key => walled(key) && !(L.walls.edges.get(key).hole && Math.max(...PROPS[kind].parts.map(p => p[3])) > WINDOW.sill)
    const { tiles: [w], parts } = PROPS[kind], back = T / 2 - HALF - parts[0][1] / 2
    const along = (axis, at) => [...Array(w).keys()].every(n => free(axis === 'x' ? `x,${i + n},${at}` : `z,${at},${j + n}`))
    if (along('x', j)) return place(room, kind, i, j, false, 'wall', 0, -back, [0, 1])
    if (along('x', j + 1)) return place(room, kind, i, j, false, 'wall', 0, back, [0, -1])
    if (along('z', i)) return place(room, kind, i, j, true, 'wall', -back, 0, [1, 0])
    return along('z', i + 1) && place(room, kind, i, j, true, 'wall', back, 0, [-1, 0])
  }

  // How many tiles of bare wall lie between tile i, j and the nearer end of its wall: a corner,
  // door or window. Tall things go near the ends, which leaves the middle to paintings.
  const toEnd = (i, j) => {
    let least = 9
    for (const [axis, at] of [['x', j], ['x', j + 1], ['z', i], ['z', i + 1]]) {
      const bare = n => {
        const key = axis === 'x' ? `x,${i + n},${at}` : `z,${at},${j + n}`
        return walled(key) && !L.walls.edges.get(key).hole
      }
      if (bare(0)) for (const way of [-1, 1]) for (let n = 1; n < least; n++) if (!bare(n * way)) least = n - 1
    }
    return least
  }

  const bare = sight(L, [])
  // Cabinets, each where the fewest doorways can see you step in, once up to three
  // pieces of tall cover stand in the way of the ones that do.
  const hide = (room, cover, inside) => {
    const { spots, way, taken } = room, doors = way.filter(t => t.door)
    const wall = [...spots.values()].filter(t => t.kind === 'wall'), open = [...spots.values()].filter(t => t.kind === 'open')
    const boxOf = (kind, i, j, turned) => { // its tallest part, in tiles
      const [w, d] = PROPS[kind].tiles, [across, deep] = PROPS[kind].parts.at(-1), [hw, hd] = turned ? [deep, across] : [across, deep]
      const [x, z] = turned ? [i + d / 2, j + w / 2] : [i + w / 2, j + d / 2]
      return [x - hw / 2 / T, x + hw / 2 / T, z - hd / 2 / T, z + hd / 2 / T]
    }
    let left = Math.max(1, Math.min(3, Math.round(wall.length / 40)))
    const ranked = []
    for (const t of wall) {
      if (Math.min(...way.map(w => Math.hypot(w.i - t.i, w.j - t.j))) > 10) continue
      // You step in from the tile in front of it.
      const front = [[1, 0], [-1, 0], [0, 1], [0, -1]].map(([x, z]) => [t.i + x, t.j + z])
        .find(([x, z]) => spots.has(`${x},${z}`) && walled(x !== t.i ? `z,${Math.min(x, t.i) === t.i ? t.i : t.i + 1},${t.j}` : `x,${t.i},${Math.min(z, t.j) === t.j ? t.j : t.j + 1}`))
      if (front) ranked.push({ ...t, front, seen: bare.seen(...front) })
    }
    const tried = ranked.sort((a, b) => a.seen - b.seen).filter((t, n) => n % Math.ceil(ranked.length / 24) === 0)
    const plans = tried.map(t => {
      const [fx, fz] = t.front, corners = [[fx, fz], [fx + 1, fz], [fx, fz + 1], [fx + 1, fz + 1]]
      const blocks = (door, box) => corners.every(c => crosses([door.i + 0.5, door.j + 0.5], c, box))
      let watching = doors.filter((d, n) => bare.doors(fx, fz) >> n & 1)
      const covers = []
      const near = open.filter(o => Math.hypot(o.i - fx, o.j - fz) < 8)
      while (watching.length && covers.length < 3) {
        let best, most = 0
        for (const { i, j } of near) for (const turned of [false, true]) {
          const box = boxOf(cover, i, j, turned), count = watching.filter(d => blocks(d, box)).length
          if (count <= most || !fits(room, cover, i, j, turned)) continue
          const [w, d] = sizeOf(cover, turned), piece = { i, j, w, d, turned, box }
          if ([{ i: t.i, j: t.j, w: 1, d: 1 }, ...covers].every(other => apart(other, piece))) { best = piece; most = count }
        }
        if (!best) break
        covers.push(best)
        watching = watching.filter(d => !blocks(d, best.box))
      }
      return { t, covers, watching: watching.length, end: toEnd(t.i, t.j) }
    })
    plans.sort((a, b) => a.watching - b.watching || Math.min(3, a.end) - Math.min(3, b.end) || a.covers.length - b.covers.length || a.t.seen - b.t.seen)
    for (const { t, covers } of plans) {
      if (!left) break
      if (taken.has(`${t.i},${t.j}`) || !covers.every(c => fits(room, cover, c.i, c.j, c.turned))) continue
      if (!stand(room, inside, t.i, t.j)) continue
      for (const c of covers) place(room, cover, c.i, c.j, c.turned)
      left--
    }
  }
  for (const room of rooms.values()) {
    const { s, spots } = room, [x0, x1, z0, z1] = s.box, midX = (x0 + x1) / 2, midZ = (z0 + z1) / 2
    let seed = L.seed || 1
    for (const ch of s.name) seed = Math.imul(seed ^ ch.charCodeAt(0), 16777619)
    room.random = () => {
      seed = (seed + 0x6D2B79F5) | 0
      let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
      t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
      return ((t ^ t >>> 14) >>> 0) / 4294967296
    }
    room.pick = list => list[Math.floor(room.random() * list.length)]
    const gets = room.gets = s.kind === 'Corridor' ? CORRIDOR : FURNISH[s.name] || ANY_ROOM
    room.margin = Math.min(x1 - x0, z1 - z0) < 16 ? GAP : GAP + 1 // leaves room for things along the walls, too
    const { centre, front, around, flank, cover, floor, most = 0.5 } = gets
    const mirrored = (i, j, w, d) => [[i, j], [2 * midX - i - w, j], [i, 2 * midZ - j - d], [2 * midX - i - w, 2 * midZ - j - d]]
    let focus // the middle of what the rest faces
    if (centre) {
      const [w, d] = PROPS[centre].tiles, turned = z1 - z0 > x1 - x0, [across, deep] = turned ? [d, w] : [w, d]
      const size = Math.max(x1 - x0, z1 - z0), far = ({ i, j }) => Math.hypot(i + across / 2 - midX, j + deep / 2 - midZ) / size
      const bits = n => n ? (n & 1) + bits(n >>> 1) : 0
      const score = t => bits(bare.doors(t.i + (across >> 1), t.j + (deep >> 1))) - far(t) * 3
      const near = [...spots.values()].filter(t => t.kind === 'open' && far(t) < 0.35)
      const at = near.sort((a, b) => score(b) - score(a)).find(({ i, j }) => place(room, centre, i, j, turned))
      if (at) {
        focus = [at.i + across / 2, at.j + deep / 2]
        if (around) for (const side of [-1, 1]) { // along its long sides, as near as things may stand
          const [bw, bd] = sizeOf(around, turned)
          if (turned) place(room, around, side < 0 ? at.i - GAP - bw : at.i + across + GAP, Math.round(focus[1] - bd / 2), true, 'open', 0, 0, [-side, 0])
          else place(room, around, Math.round(focus[0] - bw / 2), side < 0 ? at.j - GAP - bd : at.j + deep + GAP, false, 'open', 0, 0, [0, -side])
        }
      }
    }
    let ahead // the way the audience looks
    if (front) {
      // Against the wall it fits best: near its middle, away from the doors.
      const doors = room.way.filter(t => t.door), options = []
      for (const { i, j } of spots.values()) for (const [turned, face] of [[false, [0, 1]], [false, [0, -1]], [true, [1, 0]], [true, [-1, 0]]]) {
        const [w, d] = sizeOf(front, turned)
        const behind = [...Array(turned ? d : w).keys()].every(n => walled(turned ? `z,${face[0] > 0 ? i : i + w},${j + n}` : `x,${i + n},${face[1] > 0 ? j : j + d}`))
        if (!behind) continue
        const mid = [i + w / 2, j + d / 2], off = turned ? Math.abs(mid[1] - midZ) : Math.abs(mid[0] - midX)
        options.push({ i, j, turned, face, mid, score: Math.min(12, ...doors.map(t => Math.hypot(t.i - mid[0], t.j - mid[1]))) - off })
      }
      const at = options.sort((a, b) => b.score - a.score).find(o => place(room, front, o.i, o.j, o.turned, null, 0, 0, o.face))
      if (at) { focus = at.mid; ahead = at.face.map(v => -v || 0) }
    }
    if (flank) { // a pair beside a doorway, as near to it as the way in leaves free
      const doors = new Map()
      for (const e of L.walls.edges.values()) if (e.door && (e.p === s.name || e.q === s.name)) doors.set(e.door.index, [...doors.get(e.door.index) || [], e])
      let pairs = 2
      for (const wall of doors.values()) {
        if (!pairs) break
        const x = wall[0].axis === 'x', at = wall.map(e => x ? e.i : e.j), low = Math.min(...at), high = Math.max(...at) + 1
        const row = x ? wall[0].j - (wall[0].p === s.name ? 1 : 0) : wall[0].i - (wall[0].p === s.name ? 1 : 0)
        const beside = n => [low - 1 - n, high + n].map(t => x ? [t, row] : [row, t])
        const n = [0, 1, 2].find(n => beside(n).every(([i, j]) => fits(room, flank, i, j, !x, 'wall') && walled(x ? `x,${i},${wall[0].j}` : `z,${wall[0].i},${j}`)
          && !L.walls.edges.get(x ? `x,${i},${wall[0].j}` : `z,${wall[0].i},${j}`).hole))
        if (n === undefined) continue
        for (const [i, j] of beside(n)) stand(room, flank, i, j)
        pairs--
      }
    }
    for (const kind of gets.must || []) {
      // Along a wall if that is where it goes, else on the floor; the least like the way in first.
      const against = gets.wall.includes(kind) || kind === 'row of stalls', order = [...spots.values()].filter(t => t.kind === 'wall' === against)
        .map(t => ({ ...t, n: Math.min(9, ...room.way.map(w => Math.hypot(w.i - t.i, w.j - t.j))) + room.random() * 3 })).sort((a, b) => b.n - a.n)
      const put = ({ i, j }) => against ? stand(room, kind, i, j) : [false, true].some(turned => place(room, kind, i, j, turned))
      order.some(put) || spots.size && !against && [...spots.values()].some(({ i, j, kind: k }) => k === 'wall' && stand(room, kind, i, j)) // no floor to spare
    }
    if (!cover) continue
    if (gets.hide) hide(room, cover, gets.hide)
    // Sites in lines, lined up on the room's middle; the most exposed first.
    const inRows = gets.lay === 'rows', tilesOf = [cover, ...floor].map(k => PROPS[k].tiles)
    const long = Math.max(...tilesOf.map(t => t[0])), deep = Math.max(...tilesOf.map(t => t[1])), big = Math.max(long, deep)
    // Rows run the way that blocks the most view, or across the view of the stage.
    const turnedRows = ahead ? !!ahead[0] : [...spots.values()].filter(t => t.kind === 'open').reduce((sum, t) => sum + (bare.side(t.i, t.j) > 0 ? 1 : -1), 0) > 0
    const [w, d] = inRows ? turnedRows ? [deep, long] : [long, deep] : [big, big]
    const first = (from, mid, step) => Math.round(mid - step / 2) - Math.ceil((mid - from) / step) * step, sites = []
    const [lineX, lineZ] = ahead ? focus : [midX, midZ] // an audience lines up on the stage
    for (let j = first(z0, lineZ, d + GAP); j < z1; j += d + GAP) for (let i = first(x0, lineX, w + GAP); i < x1; i += w + GAP) {
      if (spots.get(`${i},${j}`)?.kind === 'open') sites.push({ i, j, seen: bare.seen(i, j) })
    }
    const lookAt = (i, j, turned) => { // towards the stage or the centre, for seats
      if (ahead) return ahead
      if (!gets.facing || !focus) return
      return turned ? [Math.sign(focus[0] - i) || 1, 0] : [0, Math.sign(focus[1] - j) || 1]
    }
    // Cover for its share of what stands there, counting what hides the cabinets; exhibits and furniture for the rest.
    let tall = props.filter(p => p.room === s.name && p.kind === cover).length, all = tall
    sites.sort((a, b) => b.seen - a.seen).slice(0, Math.ceil(sites.length * 0.85)).forEach(({ i, j }) => {
      const other = floor.length ? room.pick(floor) : cover, order = tall < most * (all + 1) ? [cover, other] : [other, cover]
      for (const kind of most ? order : [other]) {
        const turned = inRows ? turnedRows : gets.facing && focus ? Math.abs(focus[0] - i) > Math.abs(focus[1] - j) : kind === cover && bare.side(i, j) > 0
        for (const way of inRows ? [turned] : [turned, !turned]) {
          const [kw, kd] = sizeOf(kind, way), before = props.length
          for (const [x, z] of gets.lay === 'mirror' ? mirrored(i, j, kw, kd) : [[i, j]]) place(room, kind, x, z, way, 'open', 0, 0, lookAt(x + kw / 2, z + kd / 2, way))
          const count = props.length - before
          all += count
          if (kind === cover) tall += count
          if (count) return
        }
      }
    })
  }

  for (const room of rooms.values()) {
    for (const { i, j, kind: spot } of room.spots.values()) {
      const kind = spot === 'wall' && room.pick(room.gets.wall)
      if (!kind) continue
      const high = PROPS[kind].parts[0][3] > L.paint.bottom
      if (room.random() < (!high ? 0.4 : toEnd(i, j) < 3 ? 0.5 : 0.1)) stand(room, kind, i, j)
    }
  }
  return { props, bare, full: sight(L, props) }
}

// Room lights. The game's own fixtures, colors, brightness and range (LevelBuilder's
// ROOM_LIGHTING) where it has the room. hang: studs from the floor to the bulb.
const WARM = [1, 0.81, 0.59], AMBER = [1, 0.67, 0.36], FLAME = [1, 0.55, 0.24], PAPERRED = [1, 0.41, 0.22], COOL = [0.8, 0.87, 1]
const SODIUM = [1, 0.69, 0.33], TUBE = [0.89, 0.94, 1], COLD = [0.73, 0.78, 0.91]
const GREEN = [0.1, 0.36, 0.24], BRASS = [0.69, 0.55, 0.28], IRON = [0.16, 0.15, 0.14], BRONZE = [0.55, 0.38, 0.19], ENAMEL = [0.67, 0.67, 0.66]
// parts: [radius, bottom, top, color], studs from the bulb, or [[width, depth], ...] for a box;
// color null: it glows. ring: [how many, how far out] of the glowing part.
const FIXTURES = {
  chandelier: { label: 'brass chandelier', ring: [8, 2.7], parts: [[3, -0.6, -0.3, BRASS], [0.45, -1, 1.6, BRASS], [0.28, -0.3, 0.7, null]] },
  dome: { label: 'ceiling dome', parts: [[1.4, 0, 0.3, BRASS], [1.15, -0.7, 0, null]] },
  oil: { label: 'oil lamp', parts: [[1.3, -0.8, -0.2, BRONZE], [0.35, -0.2, 0.7, null]] },
  lantern: { label: 'paper lantern', parts: [[0.75, 1.2, 1.5, IRON], [1.2, -1.2, 1.2, null], [0.75, -1.5, -1.2, IRON]] },
  candles: { label: 'candle ring', ring: [6, 1.7], parts: [[2.1, -0.5, -0.25, IRON], [0.2, -0.25, 0.6, null]] },
  track: { label: 'track light', parts: [[[0.5, 8], 0, 0.35, IRON], [0.45, -0.7, 0, null]] },
  caged: { label: 'caged pendant', parts: [[1, 0.5, 1, IRON], [0.75, -0.9, 0.5, null]] },
  tube: { label: 'fluorescent tube', parts: [[[1.4, 5.2], 0.1, 0.5, ENAMEL], [[0.5, 4.8], -0.2, 0.1, null]] },
  grand: { label: 'grand chandelier', parts: [[5, -0.7, -0.3, BRASS], [2.8, 1.6, 1.9, BRASS], [0.5, -1.3, 3.4, BRASS], [0.32, -0.3, 0.9, null, [14, 4.6]], [0.3, 1.9, 2.9, null, [8, 2.4]]] },
  shade: { label: 'green reading pendant', parts: [[1.6, -0.1, 0.25, GREEN], [0.9, 0.25, 0.7, GREEN], [1.2, -0.35, -0.1, null]] },
  enamel: { label: 'enamel pendant', parts: [[1.6, 0, 0.25, ENAMEL], [0.8, 0.25, 0.9, ENAMEL], [1.2, -0.25, 0, null]] },
  globe: { label: 'glass globe', parts: [[0.5, 1, 1.3, BRASS], [0.75, 0.6, 1, null], [1.1, -0.6, 0.6, null], [0.75, -1, -0.6, null]] },
  bowl: { label: 'alabaster bowl', parts: [[1.7, -0.1, 0.15, BRONZE], [1.5, -0.5, -0.1, null], [0.9, -0.9, -0.5, null]] },
  standing: { label: 'standing lamp', parts: [[1, -10, -9.6, BRASS], [0.18, -9.6, -0.8, BRASS], [0.85, -0.8, 0.8, null]] },
}
const CORRIDOR_LAMP = { kind: 'dome', color: COLD, brightness: 0.4, range: 30 }
const STANDING = { kind: 'standing', color: WARM, brightness: 0.6, range: 40, hang: 10 } // over the planters
const CHANDELIER = { lay: 'grand', kind: 'chandelier', color: WARM, brightness: 0.6, range: 30, hang: 16, main: { kind: 'grand', brightness: 0.75, range: 42, hang: 18 } }
const GALLERY_DOME = { lay: 'rows', kind: 'dome', color: WARM, brightness: 0.5, range: 25 }
const OIL = { lay: 'pairs', kind: 'oil', color: FLAME, brightness: 0.85, range: 25 }, GLOBE = { kind: 'globe', color: WARM, brightness: 0.55, range: 24 }
const STORE_LAMP = { lay: 'rows', kind: 'caged', color: SODIUM, brightness: 0.8, range: 26, hang: 17 }
const WORK_LAMP = { lay: 'rows', kind: 'tube', color: TUBE, brightness: 0.65, range: 24 }, COOL_TRACK = { lay: 'pairs', kind: 'track', color: COOL, brightness: 0.6, range: 30, hang: 17 }
// lay: how a room's lights are arranged, from LAYS; main: what the one in the middle has instead.
const LIGHT_OF = {
  Lobby: CHANDELIER, GreatHall: CHANDELIER, EgyptianHall: OIL, AssyrianRooms: OIL,
  GreekRooms: { lay: 'pairs', kind: 'bowl', color: WARM, brightness: 0.55, range: 25 },
  EastAsianGallery: { lay: 'scatter', kind: 'lantern', color: PAPERRED, brightness: 0.8, range: 24 }, ArmsArmour: { lay: 'pairs', kind: 'candles', color: AMBER, brightness: 0.8, range: 25 },
  HallOfFossils: COOL_TRACK, FlightHall: { ...COOL_TRACK, range: 38, hang: 22 }, DiscoveryRoom: { ...GLOBE, lay: 'ring', color: COOL, range: 26 },
  HallOfLegends: { lay: 'ring', kind: 'caged', color: [1, 0.27, 0.24], brightness: 0.5, range: 22 }, SculptureGarden: { ...GLOBE, lay: 'pairs', range: 26 },
  Library: { lay: 'rows', kind: 'shade', color: WARM, brightness: 0.65, range: 22, hang: 12 }, Theater: { lay: 'sides', kind: 'bowl', color: AMBER, brightness: 0.45, range: 25 },
  Cafeteria: { lay: 'rows', kind: 'enamel', color: WARM, brightness: 0.65, range: 22, hang: 12 }, GiftShop: { ...GLOBE, lay: 'scatter' }, CoatCheck: { ...GLOBE, lay: 'line' },
  Warehouse: STORE_LAMP, LoadingDock: STORE_LAMP, BoilerRoom: { ...STORE_LAMP, lay: 'pairs', hang: 15 }, StorageVault: { ...STORE_LAMP, hang: 14 },
  Offices: WORK_LAMP, RestorationLab: WORK_LAMP, SpecimenRoom: WORK_LAMP, Kitchen: WORK_LAMP, Archives: WORK_LAMP,
  Restrooms: { ...WORK_LAMP, lay: 'line' }, SecurityRoom: { ...WORK_LAMP, lay: 'line' }, Elevator: { ...GALLERY_DOME, lay: 'line' },
}
// The ways to arrange a room's lights, for its length and width in tiles: each a list of
// [along, across, up], from its middle; up: studs higher than the others.
const spread = (long, many) => [...Array(many).keys()].map(k => ((k + 0.5) / many - 0.5) * long)
const counts = (long, ...steps) => [...new Set(steps.map(step => Math.max(1, Math.round(long / step))))]
const lines = (many, sides) => many.flatMap(a => sides.map(b => [a, b]))
const oval = (long, wide, many) => [...Array(many).keys()].map(k => (k + 0.5) / many * 2 * Math.PI).map(t => [Math.cos(t) * long * 0.3, Math.sin(t) * wide * 0.3])
const LAYS = {
  grand: (long, wide) => { // a great one in the middle, small ones at its ends or corners
    const ends = [-0.34, 0.34].map(k => [k * long, 0]), corners = lines([-0.32 * long, 0.32 * long], [-0.3 * wide, 0.3 * wide])
    return [...(long < 20 ? [[[0, 0]]] : []), [[0, 0], ...ends], [[0, 0], ...corners], ...(long < 28 ? [] : [[[0, 0], ...ends, ...corners]])]
  },
  ring: (long, wide) => [4, 6, 8].flatMap(many => [oval(long, wide, many), [[0, 0], ...oval(long, wide, many)]]),
  pairs: (long, wide) => counts(long, 5, 6.5, 8, 10).flatMap(many => [0.18, 0.25, 0.32].map(out => lines(spread(long, many), [-out * wide, out * wide]))),
  rows: (long, wide) => counts(long, 5.5, 7, 9).flatMap(many => counts(wide, 5.5, 7, 9).map(rows => lines(spread(long, many), spread(wide, rows)))),
  line: long => counts(long, 4, 5.5, 7).map(many => lines(spread(long, many), [0])),
  sides: (long, wide) => counts(long, 5, 6.5, 8).flatMap(many => [[], [0]].map(aisle => lines(spread(long, many), [2.5 - wide / 2, ...aisle, wide / 2 - 2.5]))),
  scatter: (long, wide) => counts(long, 4.5, 6, 7.5).flatMap(many => counts(wide, 4, 5.5, 7).map(rows => // every other one, high and low
    spread(long, many).flatMap((a, k) => spread(wide, rows).map((b, n) => [a, b, [-2, 2, 0][(k + 2 * n) % 3], (k + n) % 2]).filter(p => rows === 1 || many === 1 || !p[3])))),
}
const LAY_NAMES = { grand: 'round a great one in the middle', ring: 'in a ring', pairs: 'in pairs down its length', rows: 'in rows', line: 'in a line', sides: 'down the sides', scatter: 'scattered, high and low' }
// Nothing hangs from an all-glass roof, or the planetarium's dome: lamps stand by the walls there.
const STANDS = new Set(['court', 'glasshouse', 'glasship', 'planetarium'])
const LIT = 0.1 // the least light a way needs, of a lamp's most: about 83% of its range away
const AROUND = [...Array(600).keys()].map(r => [Math.cos(r / 300 * Math.PI), Math.sin(r / 300 * Math.PI)])

// Everything a lamp shines on, over a grid from studs(): visit(stud, level, x, z), level 0 to 1.
// It lights the floor and the tops of props; walls stop it, tall props and door tops cast shadows.
// quick: every fourth ray, enough to tell which tiles it reaches.
function shine({ block, roof, W, x0, z0 }, { x, y, z, range }, visit, quick) {
  const at = (px, pz, d) => {
    const far = d * d + (y - block[pz * W + px]) ** 2
    if (far < range * range) visit(pz * W + px, (1 - far / range ** 2) ** 2, px, pz)
  }
  if (block[Math.floor(z - z0) * W + Math.floor(x - x0)] < Infinity) at(Math.floor(x - x0), Math.floor(z - z0), 0)
  for (let k = 0; k < AROUND.length; k += quick ? 4 : 1) {
    const [dx, dz] = AROUND[k]
    let under = -Infinity, over = Infinity
    for (let d = 1; d < range; d++) {
      const px = Math.floor(x - x0 + dx * d), pz = Math.floor(z - z0 + dz * d), n = pz * W + px
      if (block[n] === Infinity) break
      over = Math.min(over, (roof[n] - y) / d)
      const slope = (block[n] - y) / d
      if (slope >= under && slope < over) at(px, pz, d)
      under = Math.max(under, slope)
      if (under >= over) break
    }
  }
}

// The lights of a layout with .walls, .floors, .roofs, .props and .way
//   -> [{ room, kind, x, y, z, color, brightness, range, roof (where it hangs from) or tile (where it stands) }]
// Just enough of them to light the ways between doors; floor off the ways may stay dark.
// Each is put where it lights the most of a way still in the dark, in line with the
// middle of the room, until all of it is lit or the room has its share for its size.
// Twice: standing = true before the props, which then keep clear of them, then false
// with .examples, for those that hang: corridors last, as they borrow light from rooms.
function roomLights(L, standing) {
  const T = L.tile, lights = [], grid = studs(L, standing ? [] : L.examples), { wide, low } = grid
  const tileAt = (i, j) => (j - low[1]) * wide + i - low[0], lit = new Set()
  const reach = lamp => {
    const tiles = new Set()
    shine(grid, lamp, (stud, level, px, pz) => {
      if (level >= LIT && (px & 3) % 3 && (pz & 3) % 3) tiles.add(Math.floor(pz / T) * wide + Math.floor(px / T)) // the middle of a tile
    }, true)
    return tiles
  }
  const ways = new Map(L.spaces.map(s => [s.name, []])), cabinets = standing ? [] : L.examples.filter(p => PROPS[p.kind].role === 'hide')
  for (const t of L.way) ways.get(t.room).push(t)
  if (!standing) for (const lamp of L.lights || []) for (const t of reach(lamp)) lit.add(t)
  const roofs = new Map(L.roofs.map(r => [r.space.name, r])), inOrder = [...L.spaces].sort((a, b) => (a.kind === 'Corridor') - (b.kind === 'Corridor'))
  for (const s of inOrder) {
    const roof = roofs.get(s.name), corridor = s.kind === 'Corridor'
    if (!roof || STANDS.has(roof.kind) !== standing) continue
    const recipe = standing ? STANDING : corridor ? CORRIDOR_LAMP : LIGHT_OF[s.name] || GALLERY_DOME
    const whole = new Map(L.floors.get(s.name).filter(t => !t.shape && t.y !== null).map(t => [`${t.i},${t.j}`, t]))
    const [x0, x1, z0, z1] = s.box, midX = (x0 + x1) / 2, midZ = (z0 + z1) / 2
    // Where one could go, in tiles: { i, j, y (the floor) }.
    let spots = []
    if (standing) { // by the walls, or out on the floor where those don't reach
      spots = L.props.filter(p => p.room === s.name && (p.kind === 'wall' || p.kind === 'open' && !(p.i % 2 || p.j % 2)))
        .map(p => ({ i: p.i + 0.5, j: p.j + 0.5, y: p.y, tile: `${p.i},${p.j}`, open: p.kind === 'open' }))
    }
    else if (corridor) {
      // On the corner of a way tile with the most of the corridor round it: its middle.
      const seen = new Set()
      for (const t of ways.get(s.name)) {
        if (!whole.has(`${t.i},${t.j}`)) continue
        let best, most = -1
        for (const [i, j] of [[t.i, t.j], [t.i + 1, t.j], [t.i, t.j + 1], [t.i + 1, t.j + 1]]) {
          const room = [-2, -1, 0, 1].reduce((sum, u) => sum + [-2, -1, 0, 1].filter(v => whole.has(`${i + u},${j + v}`)).length, 0)
          if (room > most) { most = room; best = { i, j, y: whole.get(`${t.i},${t.j}`).y } }
        }
        const key = `${best.i},${best.j}`
        if (!seen.has(key)) spots.push(best)
        seen.add(key)
      }
    } else {
      for (let i = midX - Math.floor((midX - x0) / 2) * 2; i < x1; i += 2) for (let j = midZ - Math.floor((midZ - z0) / 2) * 2; j < z1; j += 2) {
        const round = [[-1, -1], [0, -1], [-1, 0], [0, 0]].map(([u, v]) => whole.get(`${Math.floor(i) + u},${Math.floor(j) + v}`))
        if (round.every(Boolean)) spots.push({ i, j, y: round[0].y })
      }
    }
    if (!spots.length && !standing) spots = [...whole.values()].map(t => ({ i: t.i + 0.5, j: t.j + 0.5, y: t.y }))
    if (!spots.length) continue
    const way = ways.get(s.name), goal = new Set((way.length ? way : [...whole.values()]).map(t => tileAt(t.i, t.j)))
    const dark = new Set([...goal].filter(t => !(corridor && lit.has(t)))), lone = corridor ? Math.max(goal.size > 1 ? 1 : 0, Math.floor(goal.size * 0.08)) : goal.size * 0.08
    const ceiling = s.top ?? s.height, off = p => Math.hypot(p.i - midX, p.j - midZ) / Math.max(x1 - x0, z1 - z0)
    const tries = spots.map(p => {
      const { main, lay, ...small } = recipe, lamp = { room: s.name, ...small, x: p.i * T, y: Math.min(p.y + (recipe.hang || 14), ceiling - 1), z: p.j * T, tile: p.tile }
      const shy = cabinets.some(c => c.room === s.name && Math.hypot(c.x - lamp.x, c.z - lamp.z) < 10) ? 0.6 : 1 // hiding places stay dark
      return { p, lamp, tiles: reach(lamp), worth: shy * (standing ? p.open ? 0.5 : 1 : 1 - 0.3 * off(p)) }
    })
    const mine = corridor || standing ? [] : arranged()
    const most = corridor ? Math.ceil(way.length / 6) : standing ? Math.ceil(whole.size * T * T / 900) : mine.length + 2
    // Those that hang in a room, laid out to suit it: the way that lights the most of the ways, with the fewest.
    function arranged() {
      const stage = L.examples.find(p => p.room === s.name && p.kind === 'stage'), along = stage ? stage.face[0] !== 0 : x1 - x0 >= z1 - z0
      const [long, wide] = along ? [x1 - x0, z1 - z0] : [z1 - z0, x1 - x0], half = v => Math.sign(v) * Math.round(Math.abs(v) * 2) / 2
      const bar = FIXTURES[recipe.kind].parts.some(([size]) => size.length)
      let best = [], top = -Infinity
      for (const option of LAYS[recipe.lay](long, wide)) for (const wider of [1, 1.2]) {
        const found = []
        for (const [a, b, up = 0] of option) {
          const { main, lay, ...small } = recipe, [i, j] = along ? [midX + half(a), midZ + half(b)] : [midX + half(b), midZ + half(a)]
          const out = bar ? 1 : 0.01, round = [-1, 1].flatMap(u => [-1, 1].map(v => whole.get(`${Math.floor(i + u * (along ? out : 0.01))},${Math.floor(j + v * (along ? 0.01 : out))}`)))
          if (!round.every(Boolean) || found.some(m => Math.hypot(m.p.i - i, m.p.j - j) < 2.5)) continue
          if (stage && Math.hypot(i * T - stage.x, j * T - stage.z) < 14) continue // the stage has its spotlight
          const lamp = { room: s.name, ...small, ...(main && !a && !b ? main : {}), x: i * T, z: j * T, turned: !along, lay: recipe.lay }
          lamp.range = Math.round(lamp.range * wider)
          let over = 0 // the tallest thing under it
          for (let u = -2; u <= 2; u++) for (let v = -2; v <= 2; v++) {
            const high = grid.block[Math.floor(lamp.z + v - grid.z0) * grid.W + Math.floor(lamp.x + u - grid.x0)]
            if (high < Infinity) over = Math.max(over, high - round[0].y)
          }
          lamp.y = Math.min(round[0].y + Math.max((lamp.hang || 14) + up, over + 3), ceiling - 1)
          if (lamp.y - round[0].y < over + 1.5) continue
          found.push({ p: { i, j }, lamp, tiles: reach(lamp) })
        }
        if (!found.length) continue
        const all = new Set(found.flatMap(m => [...m.tiles])), lit = [...goal].filter(t => all.has(t)).length / goal.size
        const near = found.filter(m => cabinets.some(c => c.room === s.name && Math.hypot(c.x - m.lamp.x, c.z - m.lamp.z) < 10)).length
        const bright = [...whole.values()].filter(t => all.has(tileAt(t.i, t.j))).length / whole.size // no more than it needs, so the dark gaps stay
        const score = Math.min(lit, 0.92) + 0.4 * found.length / option.length - 0.015 * found.length - 0.03 * near - 0.6 * Math.max(0, bright - 0.65)
        if (score > top) { top = score; best = found }
      }
      for (const { tiles } of best) for (const t of tiles) dark.delete(t)
      return best
    }
    const must = corridor ? goal.size >= 8 : true
    while (mine.length < most && (dark.size > (corridor || standing ? lone : goal.size * 0.2) || must && !mine.length)) {
      let best, top = 0
      for (const t of tries) {
        if (mine.some(m => Math.max(Math.abs(m.p.i - t.p.i), Math.abs(m.p.j - t.p.j)) < 3)) continue
        let gain = 0
        for (const tile of t.tiles) if (dark.has(tile)) gain++
        if (mine.length && gain < 2) continue
        const across = ({ p }) => [[2 * midX - p.i, p.j], [p.i, 2 * midZ - p.j], [2 * midX - p.i, 2 * midZ - p.j]]
        const paired = !corridor && mine.some(m => across(m).some(([i, j]) => i === t.p.i && j === t.p.j)) // opposite another
        const score = (gain + 0.1) * t.worth * (paired ? 1.25 : 1)
        if (score > top) { top = score; best = t }
      }
      if (!best) break
      mine.push(best)
      for (const tile of best.tiles) dark.delete(tile)
    }
    for (const { lamp, tiles } of mine) {
      if (!standing) lamp.roof = undersideAt(roof, lamp.x, lamp.z) ?? ceiling
      lights.push(lamp)
      for (const t of tiles) lit.add(t)
    }
  }
  return lights
}
// The underside of a roof over a point, studs; undefined where it has none.
function undersideAt({ pieces }, x, z) {
  for (const { points } of pieces) {
    if (!within(points.map(p => [p[0], p[2]]), x, z)) continue
    // On the plane through its first three corners.
    const [a, b, c] = points, u = b.map((v, k) => v - a[k]), v = c.map((w, k) => w - a[k])
    const n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
    if (Math.abs(n[1]) > 1e-6) return a[1] - (n[0] * (x - a[0]) + n[2] * (z - a[2])) / n[1]
  }
}
// How well a space is lit -> { way, dark }: the share of its way that is, and of its floor that isn't.
function litShare(L, map, name) {
  const T = L.tile, level = (i, j) => map.level[(j * T + 2 - map.z0) * map.W + i * T + 2 - map.x0]
  const share = tiles => tiles.length ? tiles.filter(t => level(t.i, t.j) >= LIT).length / tiles.length : 1
  return { way: share(L.way.filter(t => t.room === name)), dark: 1 - share(L.props.filter(p => p.room === name)) }
}
// How brightly every square stud is lit by the light it gets most from, with these props in the way.
function lightMap(L, props) {
  const grid = studs(L, props), { W, H, x0, z0 } = grid, level = new Float32Array(W * H)
  for (const lamp of L.lights) shine(grid, lamp, (at, much) => { level[at] = Math.max(level[at], much) })
  return { W, x0, z0, level }
}

// ---------------------------------------------------------------- Frames
// Every painting has a frame of its own: a family (color), 2 to 5 mouldings from the outside in, corners,
// and sometimes a liner, a row of beads, a crest or a name plate. Its artwork's id decides, so it keeps
// its frame wherever it hangs. From the "Frame concepts" plan for the game.
const FAMILIES = [ // name, hue, saturation, lightness, how common
  ['gilt', 43, 62, 50, 3], ['carved walnut', 24, 38, 26, 2], ['black lacquer', 220, 6, 12, 2],
  ['painted green', 152, 24, 30, 0.7], ['painted oxblood', 356, 46, 30, 0.7], ['painted cream', 42, 34, 80, 0.6],
  ['aged silver', 210, 7, 62, 1], ['raw oak', 34, 36, 54, 2],
]
const MOULDINGS = { lip: 10, flat: 0, cove: -9, bead: 14, groove: -4, sight: -18 } // how much lighter than the family
const LINERS = { linen: [42, 33, 78], 'red velvet': [356, 55, 23], 'green velvet': [150, 33, 18], 'navy velvet': [225, 40, 18], 'cream mat': [42, 41, 88] }

function frameDesign(seed) {
  const random = () => {
    seed = (seed + 0x6D2B79F5) | 0
    let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
    return ((t ^ t >>> 14) >>> 0) / 4294967296
  }
  const pick = list => list[Math.floor(random() * list.length)]
  let roll = random() * FAMILIES.reduce((sum, f) => sum + f[4], 0)
  const [family, h, s, l] = FAMILIES.find(f => (roll -= f[4]) < 0) || FAMILIES[0]
  const count = 2 + Math.floor(random() * 4), layers = [pick(['lip', 'lip', 'flat', 'cove'])]
  while (layers.length < count - 1) layers.push(pick(['cove', 'flat', 'bead', 'groove', 'lip']))
  layers.push(pick(['sight', 'sight', 'bead']))
  const d = {
    family, base: [h + random() * 8 - 4, s, l + random() * 6 - 3], layers, shares: layers.map(kind => kind === 'sight' ? 0.35 : 0.5 + random()),
    wide: 0.6 + random() * 1.1, deep: 0.4 + random() * 0.35, wear: 0.4 + random() * 0.6,
    corner: pick(['mitred', 'mitred', 'blocks', 'rosettes', 'notched']),
    liner: pick([null, null, null, ...Object.keys(LINERS)]), lining: 0.3 + random() * 0.3,
    beads: random() < 0.35 ? 1 + Math.floor(random() * Math.max(1, count - 2)) : 0, // on which layer; 0: none
    crest: random() < 0.25 ? pick(['keystone', 'cartouche']) : null, plate: random() < 0.5,
  }
  // What tells it apart, in steps coarse enough to see.
  d.signature = [family, layers.join('-'), d.corner, d.liner, d.beads && 'beads' + d.beads, d.crest, 'wide' + d.wide.toFixed(1), 'wear' + d.wear.toFixed(1)].filter(Boolean).join('|')
  return d
}

// A design for each artwork, no two alike -> Map by id.
function framesFor(art) {
  const used = new Set(), frames = new Map()
  for (const id of art.map(a => a.id).sort()) {
    let seed = 7, d
    for (const ch of id) seed = Math.imul(seed, 31) + ch.charCodeAt(0) | 0
    do { d = frameDesign(seed); seed = seed + 7919 | 0 } while (used.has(d.signature))
    used.add(d.signature)
    frames.set(id, d)
  }
  return frames
}

// The frame round one hung picture, as flat faces -> [{ points: [[across, up, out], ...], color }], from the
// frame's bottom left as seen from the room, counterclockwise from its front.
function frameFaces({ frame: d, a0, a1, y0, y1, rail, bar }) {
  const W = a1 - a0, H = y1 - y0, faces = []
  const tone = (more, [h, s, l] = d.base) => { // hsl to rgb
    const light = Math.max(4, Math.min(94, l + more * d.wear)) / 100, c = s / 100 * Math.min(light, 1 - light)
    return [0, 8, 4].map(n => { const k = (n + h / 30 + 12) % 12; return light - c * Math.max(-1, Math.min(k - 3, 9 - k, 1)) })
  }
  // The outline this far in: a notch at each corner fades out towards the picture.
  const outline = inset => {
    const n = d.corner === 'notched' ? rail * 0.55 * (1 - inset / bar) : 0, [l, r, b, t] = [inset, W - inset, inset, H - inset]
    if (d.corner !== 'notched') return [[l, b], [r, b], [r, t], [l, t]]
    return [[l + n, b], [r - n, b], [r - n, b + n], [r, b + n], [r, t - n], [r - n, t - n], [r - n, t], [l + n, t], [l + n, t - n], [l, t - n], [l, b + n], [l + n, b + n]]
  }
  // The moulding, cut across: points [inset, out], each line up to one with its color.
  const cut = [[0, 0]], out = share => Math.max(HANG.deep + 0.06, d.deep * share), tops = []
  const line = (points, color) => { for (const [x, y] of points) cut.push([x, y, color]) }
  const total = d.shares.reduce((a, b) => a + b, 0)
  let x = 0
  d.layers.forEach((kind, n) => {
    const w = rail * d.shares[n] / total, color = tone(MOULDINGS[kind]), before = n ? cut.at(-1)[1] : out(0.95), on = (t, y) => [x + w * t, y]
    if (kind === 'lip') line([on(0, out(0.85)), on(0.25, out(1)), on(0.75, out(1)), on(1, out(0.85))], color)
    if (kind === 'flat') line([on(0, out(0.62)), on(1, out(0.62))], color)
    if (kind === 'groove') line([on(0, out(0.65)), on(0.3, out(0.45)), on(0.7, out(0.45)), on(1, out(0.65))], color)
    if (kind === 'sight') line([on(0, out(0.52)), on(1, out(0.45))], color)
    if (kind === 'bead') line([0, 1, 2, 3, 4].map(k => on(k / 4, out(0.5) + Math.sin(k * Math.PI / 4) * Math.min(w / 2, d.deep * 0.4))), color)
    if (kind === 'cove') {
      const low = out(0.45), high = Math.max(before, low + d.deep * 0.3)
      line([0, 1, 2, 3, 4].map(k => on(k / 4, low + (high - low) * (1 - Math.sin(k * Math.PI / 8)))), color)
    }
    tops.push([x + w / 2, { lip: out(1), flat: out(0.62), groove: out(0.45), sight: out(0.5), bead: out(0.5) + Math.min(w / 2, d.deep * 0.4), cove: out(0.6) }[kind], w])
    x += w
  })
  if (d.liner) line([[rail, out(0.42)], [bar, out(0.36)]], tone(0, LINERS[d.liner]))
  cut.push([bar, HANG.deep, cut.at(-1)[2]])
  for (let k = 1; k < cut.length; k++) {
    const [p, q] = [cut[k - 1], cut[k]], [from, to] = [outline(p[0]), outline(q[0])]
    from.forEach((a, n) => {
      const m = (n + 1) % from.length
      faces.push({ points: [[...a, p[1]], [...from[m], p[1]], [...to[m], q[1]], [...to[n], q[1]]], color: q[2] })
    })
  }
  // A raised piece: its outline counterclockwise, up to out; then in to a smaller, higher top.
  const raised = (shape, base, high, color, shrink = 1, top = high) => {
    const mid = [0, 1].map(c => shape.reduce((sum, p) => sum + p[c], 0) / shape.length), small = shape.map(p => p.map((v, c) => mid[c] + (v - mid[c]) * shrink))
    shape.forEach((a, n) => {
      const m = (n + 1) % shape.length
      faces.push({ points: [[...a, base], [...shape[m], base], [...shape[m], high], [...a, high]], color })
      if (shrink < 1) faces.push({ points: [[...a, high], [...shape[m], high], [...small[m], top], [...small[n], top]], color })
    })
    faces.push({ points: small.map(p => [...p, top]), color })
  }
  const box = (l, r, b, t) => [[l, b], [r, b], [r, t], [l, t]]
  const oval = (cx, cy, rx, ry, n) => [...Array(n).keys()].map(k => [cx + rx * Math.cos(k * 2 * Math.PI / n), cy + ry * Math.sin(k * 2 * Math.PI / n)])
  const face = d.deep * 1.04 // just over the highest moulding
  const blocks = d.corner === 'blocks' || d.corner === 'rosettes'
  if (blocks) for (const [l, b] of [[0, 0], [W - rail, 0], [0, H - rail], [W - rail, H - rail]]) {
    raised(box(l, l + rail, b, b + rail), 0, face, tone(4), 0.86, face + 0.03)
    if (d.corner === 'rosettes') raised(oval(l + rail / 2, b + rail / 2, rail * 0.3, rail * 0.3, 10), face + 0.03, face + 0.05, tone(16), 0.5, face + 0.1)
  }
  if (d.beads) {
    const [inset, on, w] = tops[Math.min(d.beads, tops.length - 1)], r = Math.min(0.11, w * 0.4), color = tone(22)
    const clear = blocks ? rail + r : d.corner === 'notched' ? inset + rail * 0.55 + r : inset + r
    for (const [long, at] of [[W, k => [k, inset]], [W, k => [k, H - inset]], [H, k => [inset, k]], [H, k => [W - inset, k]]]) {
      const run = long - 2 * clear, many = Math.min(24, Math.floor(run / (r * 2.6)))
      for (let k = 0; k <= many && many > 0; k++) {
        const [cx, cy] = at(clear + run * k / many), ring = oval(cx, cy, r, r, 4)
        ring.forEach((p, n) => faces.push({ points: [[...p, on], [...ring[(n + 1) % 4], on], [cx, cy, on + r]], color }))
      }
    }
  }
  if (d.crest === 'keystone') raised([[W / 2 - rail * 0.55, H - rail * 0.95], [W / 2 + rail * 0.55, H - rail * 0.95], [W / 2 + rail * 0.9, H + rail * CREST], [W / 2 - rail * 0.9, H + rail * CREST]], 0, face + 0.04, tone(8), 0.8, face + 0.09)
  if (d.crest === 'cartouche') raised(oval(W / 2, H - rail * 0.3, rail * 1.3, rail * (0.3 + CREST), 14), 0, face + 0.03, tone(8), 0.6, face + 0.13)
  if (d.plate) {
    const half = Math.min(0.8, W * 0.15)
    raised(box(W / 2 - half, W / 2 + half, rail * 0.22, rail * 0.78), 0, face + 0.03, [0.72, 0.59, 0.31])
  }
  return faces
}

// Where each set of art hangs: in the first of these rooms the level has, and what doesn't fit there
// in the next. Without any of them, or room in them, in the corridors.
const HOMES = {
  OldMasters: ['GreatHall', 'Library'], Portraits: ['Lobby', 'GreatHall', 'Offices'], Landscapes: ['Atrium', 'Lobby'],
  Nature: ['HallOfFossils', 'SpecimenRoom', 'DiscoveryRoom'], Medieval: ['ArmsArmour'], EastAsian: ['EastAsianGallery'], Hiroshige: ['EastAsianGallery'],
  Greek: ['GreekRooms'], Egyptian: ['EgyptianHall'], Assyrian: ['AssyrianRooms'], Flight: ['FlightHall'],
  Waterfront: ['Warehouse', 'LoadingDock'], StillLife: ['Offices', 'Cafeteria'],
  Monet: ['SculptureGarden', 'Cafeteria'], VanGogh: ['Cafeteria', 'Theater'], Cezanne: ['Library', 'RestorationLab'],
  Homer: ['Theater', 'StorageVault'], Cats: ['DiscoveryRoom', 'GiftShop'], Turner: ['StorageVault'],
}
const HANG = { fill: 0.6, most: 12, least: 4.5, eye: 7, deep: 0.2 } // the share of a room's painting slots used at most; studs: a frame's longest and shortest long side, the middle's best height, how far off the wall the picture is
const CREST = 0.4 // how far a crest stands above its frame, by the frame's width

// Hangs each artwork once, whole and in proportion, in a slot of the painting grid.
//   art: [{ id, set, title, artist, aspect }]
//   -> [{ art, frame, room, o, u, n, a0, a1, y0, y1, rail, bar }]: the frame, as the grid's slots; rail: how wide it is; bar: with its liner
function hangArt(L, art) {
  const spaces = new Map(L.spaces.map(s => [s.name, s])), free = new Map(), hung = []
  for (const slot of paintingGrid(L, L.walls).slots) free.set(slot.room, [...free.get(slot.room) || [], slot])
  const left = new Map([...free].map(([room, slots]) => [room, Math.floor(slots.length * HANG.fill)]))
  let seed = (L.seed || 0) + 1
  const random = () => {
    seed = (seed + 0x6D2B79F5) | 0
    let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
    return ((t ^ t >>> 14) >>> 0) / 4294967296
  }
  // The biggest frame round a picture of this shape in a slot.
  const frames = framesFor(art)
  const fit = ({ a0, a1, y0, y1 }, { id, aspect }) => {
    const d = frames.get(id), lined = d.liner ? 1 + d.lining : 1
    let rail = 0.3, w = 0
    for (let k = 0; k < 5; k++) {
      const bar = rail * lined
      w = Math.min(a1 - a0 - 2 * bar, (y1 - y0 - 2 * bar - (d.crest ? CREST * rail : 0)) * aspect, HANG.most * Math.min(1, aspect) - 2 * bar)
      if (k < 4) rail = Math.max(0.22, Math.min(0.9, Math.min(w, w / aspect) * 0.08 * d.wide))
    }
    const bar = rail * lined
    return { w: w + 2 * bar, h: w / aspect + 2 * bar, rail, bar, crest: d.crest ? CREST * rail : 0 }
  }
  const point = ({ o, u, a0, a1, y0, y1 }) => [o[0] + u[0] * (a0 + a1) / 2, (y0 + y1) / 2, o[1] + u[1] * (a0 + a1) / 2]
  const inRoom = new Map() // room -> the middles of what hangs there
  const hang = (piece, rooms) => {
    let best = null
    for (const room of rooms) {
      if (!(left.get(room) > 0)) continue
      const others = inRoom.get(room) || []
      for (const slot of free.get(room)) {
        const size = fit(slot, piece), long = Math.max(size.w, size.h)
        if (long < HANG.least) continue
        // Big, filling its slot, near eye height and away from the rest, with some chance.
        const at = point(slot), near = Math.min(16, ...others.map(p => Math.hypot(p[0] - at[0], p[1] - at[1], p[2] - at[2])))
        const score = Math.sqrt(size.w * size.h) * Math.sqrt(size.w * size.h / ((slot.a1 - slot.a0) * (slot.y1 - slot.y0)))
          * (0.4 + 0.6 * near / 16) * (1 - 0.05 * Math.abs(at[1] - spaces.get(room).floor - HANG.eye)) * (0.8 + 0.4 * random())
        if (!best || score > best.score) best = { room, slot, size, at, score }
      }
    }
    if (!best) return false
    const { room, slot, size: { w, h, rail, bar, crest }, at } = best, mid = (slot.a0 + slot.a1) / 2
    free.get(room).splice(free.get(room).indexOf(slot), 1)
    left.set(room, left.get(room) - 1)
    inRoom.set(room, [...inRoom.get(room) || [], at])
    hung.push({ art: piece, frame: frames.get(piece.id), room, o: slot.o, u: slot.u, n: slot.n, a0: mid - w / 2, a1: mid + w / 2, y0: at[1] - (h + crest) / 2, y1: at[1] + (h - crest) / 2, rail, bar })
    return true
  }
  const corridors = L.spaces.filter(s => s.kind === 'Corridor').map(s => s.name)
  // The hardest shapes choose first.
  for (const piece of [...art].sort((a, b) => Math.abs(Math.log(b.aspect)) - Math.abs(Math.log(a.aspect)))) {
    if (!(HOMES[piece.set] || []).some(room => hang(piece, [room]))) hang(piece, corridors)
  }
  return hung
}

// ---------------------------------------------------------------- Spotlights
const SPOT = { color: [1, 0.88, 0.7], brightness: 1.5, most: 3, apart: 16, lean: 0.55, shy: 10 } // most: in a room; apart: studs between the things they light; lean: how far to the side it hangs, by its height over what it lights; shy: studs from a hiding place
const UNLIT = new Set(['boiler', 'projector']) // centrepieces that need none

// The spotlights of a layout with .walls, .floors, .roofs, .lights, .examples, .sight and .hung
//   -> [{ room, on (what it lights), x, y, z, at, aim, cone, soft, color, brightness, range, and roof, wall or up }]
// at: the point it is aimed at; aim: the way, 1 long; cone, soft: the cosines where its light ends and is full.
// It hangs from the roof (roof: its height there), or where nothing hangs, from an arm on the wall (wall: [x, z]) or lights up from the floor.
function spotlights(L) {
  const T = L.tile, grid = studs(L, L.examples), { block, floor, W, x0, z0 } = grid, spots = []
  const roofs = new Map(L.roofs.map(r => [r.space.name, r])), clear = new Set(L.way.map(t => `${t.i},${t.j}`))
  const stud = (x, z) => Math.floor(z - z0) * W + Math.floor(x - x0), tile = (x, z) => `${Math.floor(x / T)},${Math.floor(z / T)}`
  // Does nothing stand between a lamp and what it lights, up to near it?
  const open = (from, to, near) => {
    const long = Math.hypot(...to.map((v, k) => v - from[k]))
    for (let d = 0.5; d < long - near; d += 0.5) {
      const [x, y, z] = from.map((v, k) => v + (to[k] - v) * d / long)
      if (block[stud(x, z)] > y) return false
    }
    return true
  }
  // One at from, for something this many studs round at the point to.
  const lamp = (room, on, from, to, size, more) => {
    const way = to.map((v, k) => v - from[k]), long = Math.hypot(...way), half = Math.max(0.2, Math.min(0.75, Math.atan((size + 0.8) / long)))
    return { room, on, x: from[0], y: from[1], z: from[2], at: to, aim: way.map(v => v / long), cone: Math.cos(half * 1.2), soft: Math.cos(half * 0.8),
      color: SPOT.color, brightness: SPOT.brightness, range: (long + size) * 1.8, ...more }
  }
  for (const s of L.spaces) {
    const roof = roofs.get(s.name)
    if (s.kind !== 'Room' || !roof) continue
    const ceiling = s.top ?? s.height, hangs = !STANDS.has(roof.kind), mine = []
    const things = L.examples.filter(p => p.room === s.name), hides = things.filter(p => PROPS[p.kind].role === 'hide')
    const shy = (x, z) => hides.some(p => Math.hypot(p.x - x, p.z - z) < SPOT.shy)
    const inside = (x, z) => L.walls.owner.get(tile(x, z)) === s.name && block[stud(x, z)] < Infinity
    // Hung over a point, to the side given.
    const over = (on, to, size, [dx, dz], near) => {
      const y = Math.min(ceiling - 1, Math.max(to[1] + size + 5, s.floor + 14)), out = (y - to[1]) * SPOT.lean + (near ? 0 : size * 0.5)
      const from = [to[0] + dx * out, y, to[2] + dz * out]
      if (L.lights.some(l => Math.hypot(l.x - from[0], l.z - from[2]) < ({ grand: 7, chandelier: 5, track: 5 }[l.kind] || 3))) return
      if (y - to[1] < 3 || !inside(from[0], from[2]) || !open(from, to, near || size + 0.5)) return
      return lamp(s.name, on, from, to, size, { roof: undersideAt(roof, from[0], from[2]) ?? ceiling })
    }
    const thing = p => {
      const [w, d, , high] = PROPS[p.kind].parts[0], size = Math.hypot(w, d, high) / 2, [fx, fz] = p.face
      for (const side of [p.face, [-fx, -fz], [fz, fx], [-fz, -fx]]) {
        if (hangs) {
          const found = over(p.kind, [p.x, p.y + high * 0.55, p.z], size, side)
          if (found) return found
          continue
        }
        // From the floor, a stud and a half off it, clear of the ways.
        const out = 1.5 + ((side[0] !== 0) === p.turned ? d : w) / 2, x = p.x + side[0] * out, z = p.z + side[1] * out
        if (inside(x, z) && !clear.has(tile(x, z))) return lamp(s.name, p.kind, [x, p.y + 0.8, z], [p.x, p.y + high * 0.75, p.z], high * 0.6, { up: true })
      }
    }
    const painting = p => {
      const mid = (p.a0 + p.a1) / 2, x = p.o[0] + p.u[0] * mid, z = p.o[1] + p.u[1] * mid, to = [x, (p.y0 + p.y1) / 2, z], size = Math.hypot(p.a1 - p.a0, p.y1 - p.y0) / 2
      if (hangs) return over(p.art.title, to, size, p.n, 1.3)
      const out = Math.max(3, (p.y1 - p.y0) * 0.45), y = Math.min(ceiling - 1, p.y1 + 2.5), from = [x + p.n[0] * out, y, z + p.n[1] * out]
      if (y > p.y1 + 0.5 && inside(from[0], from[2]) && open(from, to, 1.3)) return lamp(s.name, p.art.title, from, to, size, { wall: [x, z] })
    }
    // The best of a list that a spotlight can light.
    const best = (list, worth, light) => {
      for (const [item] of list.map(item => [item, worth(item)]).filter(([, w]) => w > 0).sort((a, b) => b[1] - a[1])) {
        const found = light(item)
        if (found && mine.every(l => Math.hypot(...l.at.map((v, k) => v - found.at[k])) >= SPOT.apart)) return mine.push(found)
      }
    }
    const seen = (x, z) => 1 + Math.min(1, L.sight.full.seen(Math.floor(x / T), Math.floor(z / T)) / 200)
    best(things.filter(p => PROPS[p.kind].role === 'star' && !UNLIT.has(p.kind)), () => 1, thing)
    // The star painting: the biggest, the more so where much of the ways sees it, not over a hiding place.
    const star = () => best(L.hung.filter(p => p.room === s.name), p => {
      const mid = (p.a0 + p.a1) / 2, [x, z] = [0, 1].map(k => p.o[k] + p.u[k] * mid + p.n[k] * 6)
      return shy(x, z) ? 0 : (p.a1 - p.a0) * (p.y1 - p.y0) * seen(x, z)
    }, painting)
    star()
    // Then an exhibit, and paintings or exhibits again while there is something left to light.
    const exhibit = () => best(things.filter(p => PROPS[p.kind].role === 'exhibit'), p => shy(p.x, p.z) ? 0 : seen(p.x + p.face[0] * T, p.z + p.face[1] * T), thing)
    for (const next of [exhibit, star, exhibit, star]) if (mine.length < SPOT.most) next()
    spots.push(...mine)
  }
  return spots
}

// ---------------------------------------------------------------- Things that hang from the ceiling
// Placeholders too, a few blocks each: [x, z, across, long, low, high] in studs from the middle, nose to -z.
const CRAFTS = {
  'propeller plane': [[0, 0, 3, 18, 1, 4], [0, -9.5, 2, 1, 1.6, 3.4], [0, -10.2, 8, 0.4, 2.2, 2.8], [0, -2, 26, 5, 3.2, 3.8], [0, 8, 9, 3, 3, 3.5], [0, 8, 0.6, 3, 4, 7]],
  'space shuttle': [[0, 0, 5, 22, 1, 6], [0, -12.5, 3.4, 3, 1, 4.4], [0, 6, 18, 9, 0.6, 1.2], [0, -2, 9, 8, 0.6, 1.2], [0, 8.5, 0.8, 5, 6, 10.5], [-1.4, 11.7, 1.6, 1.4, 1.6, 3.2], [1.4, 11.7, 1.6, 1.4, 1.6, 3.2], [0, 11.7, 1.6, 1.4, 3.8, 5.4]],
  biplane: [[0, 0, 2.6, 15, 1, 3.8], [0, -8, 7, 0.4, 2, 2.6], [0, -3, 20, 4, 1, 1.4], [0, -3, 22, 4, 5.8, 6.2], ...[-7, -1, 1, 7].map(x => [x, -3, 0.4, 2.5, 1.4, 5.8]), [0, 6.5, 8, 2.6, 2.8, 3.2], [0, 6.5, 0.5, 2.6, 3.8, 6]],
  satellite: [[0, 0, 4, 5, 0, 5.5], [-9, 0, 12, 4.5, 2.4, 2.8], [9, 0, 12, 4.5, 2.4, 2.8], [0, 0, 6, 0.5, 2.3, 2.9], [0, -3, 5, 1, 0.5, 5], [0, -4.4, 0.6, 2, 2.4, 3]],
  jet: [[0, 0, 3.4, 22, 1, 4.2], [0, -12.5, 1.8, 3, 1.7, 3.4], [0, -5, 2, 5, 4.2, 5.2], [0, 3, 20, 7, 2, 2.5], [0, 10, 11, 3.5, 2, 2.4], [-1.6, 9.5, 0.5, 4, 4.2, 7.5], [1.6, 9.5, 0.5, 4, 4.2, 7.5]],
  'lunar lander': [[0, 0, 8, 8, 2.4, 5], [0, 0, 5.6, 5.6, 5, 9], [0, -3.1, 2, 0.6, 5.4, 7.6], [0, 0, 2.4, 2.4, 1.2, 2.4], ...[[-5, -5], [5, -5], [-5, 5], [5, 5]].flatMap(([x, z]) => [[x, z, 0.5, 0.5, 0.3, 4.6], [x, z, 2, 2, 0, 0.3], [x * 0.85, z * 0.85, 2, 2, 4.2, 4.6]])],
}
const HANGS = { FlightHall: Object.keys(CRAFTS) } // a plane, then a spacecraft, in turn
const HANG_CRAFT = { floor: 1500, most: 6, over: 3, under: 16, lamp: 5, wall: 8, gap: 4, tilt: 20 } // floor: studs of it for each; under: above the floor, at least; lamp: from one, unless over it by this much (over); wall: from any wall; gap: between two; tilt: degrees off the room's length, at most

// What hangs from the ceilings of a layout with .floors, .roofs, .lights and .spots
//   -> [{ room, kind, x, y (its lowest), z, yaw, wires: [[x, z, low, high]] }]
// Staggered down the room, level with the lamps or over them, clear of them, their cords and the spotlights' beams, with nothing sticking through a wall or the roof.
function hangCrafts(L) {
  const T = L.tile, all = []
  for (const s of L.spaces) {
    const roof = L.roofs.find(r => r.space === s)
    if (!HANGS[s.name] || !roof || STANDS.has(roof.kind)) continue
    const whole = new Map(L.floors.get(s.name).filter(t => !t.shape && t.y !== null).map(t => [`${t.i},${t.j}`, t.y]))
    const [x0, x1, z0, z1] = s.box, along = x1 - x0 >= z1 - z0, long = along ? x1 - x0 : z1 - z0, wide = along ? z1 - z0 : x1 - x0
    const cords = [...L.lights, ...L.spots].filter(l => l.room === s.name && l.roof), ground = Math.max(...whole.values())
    const lowest = ground + HANG_CRAFT.under, over = Math.max(lowest, ...cords.map(l => l.y + HANG_CRAFT.over))
    const beams = L.spots.filter(l => l.room === s.name).flatMap(({ x, y, z, at }) => [...Array(20).keys()].map(k => [x, y, z].map((v, c) => v + (at[c] - v) * k / 20)))
    const seed = Math.abs(L.seed || 0), many = Math.min(HANG_CRAFT.most, Math.max(1, Math.round(whole.size * T * T / HANG_CRAFT.floor))), mine = []
    const tops = new Map(), ceiling = (x, z) => { // the roof over a stud
      const key = Math.floor(x) * 4096 + Math.floor(z)
      if (!tops.has(key)) tops.set(key, undersideAt(roof, Math.floor(x) + 0.5, Math.floor(z) + 0.5) ?? s.top ?? s.height)
      return tops.get(key)
    }
    // Is a stud of the room far enough from its walls, angled ones and those over doorways too?
    const lines = [...L.walls.edges.values()].map(e => [e.i, e.j, e.i + (e.axis === 'x'), e.j + (e.axis === 'z')]).concat(L.walls.slants.map(({ a, b }) => [...a, ...b]))
      .filter(([a, b, c, d]) => Math.max(a, c) > x0 - 3 && Math.min(a, c) < x1 + 3 && Math.max(b, d) > z0 - 3 && Math.min(b, d) < z1 + 3).map(line => line.map(v => v * T))
    const known = new Map(), away = (x, z) => {
      const key = Math.floor(x) * 4096 + Math.floor(z), px = Math.floor(x) + 0.5, pz = Math.floor(z) + 0.5
      if (!known.has(key)) known.set(key, whole.has(`${Math.floor(x / T)},${Math.floor(z / T)}`) && lines.every(([ax, az, bx, bz]) => {
        const ux = bx - ax, uz = bz - az, t = Math.max(0, Math.min(1, ((px - ax) * ux + (pz - az) * uz) / (ux * ux + uz * uz)))
        return Math.hypot(px - ax - ux * t, pz - az - uz * t) >= HANG_CRAFT.wall + 1.2 // half the wall, and half a stud's diagonal
      }))
      return known.get(key)
    }
    const near = [] // from a place in line, how far to look for room
    for (let u = -5; u <= 5; u++) for (let v = -5; v <= 5; v++) near.push([u, v])
    near.sort((a, b) => Math.hypot(...a) - Math.hypot(...b))
    const kinds = HANGS[s.name]
    // Its own kind in each place in line, or the next one that fits there.
    place: for (let n = 0; n < many; n++) for (let k = 0; k < kinds.length; k++) {
      const kind = kinds[(n + (seed % 3) * 2 + k) % kinds.length], parts = CRAFTS[kind], high = Math.max(...parts.map(p => p[5]))
      const a = ((n + 0.5) / many - 0.5) * long, b = (n % 2 ? 0.2 : -0.2) * (many > 1 ? wide : 0), lift = [0, 5, 2.5][n % 3]
      const tilt = ((seed + n * 7) % 9 / 4 - 1) * HANG_CRAFT.tilt * Math.PI / 180, yaw = (along ? Math.PI / 2 : 0) + ((seed >> 3) % 2 ? Math.PI : 0) + tilt
      const turn = (x, z) => [x * Math.cos(yaw) - z * Math.sin(yaw), x * Math.sin(yaw) + z * Math.cos(yaw)]
      // Points a stud and a half apart over all its parts, and how high it is there.
      const points = parts.flatMap(([x, z, w, d, , top]) => {
        const steps = size => { const n = Math.max(1, Math.ceil(size / 1.5)); return [...Array(n + 1).keys()].map(k => (k / n - 0.5) * size) }
        return steps(w).flatMap(p => steps(d).map(q => [...turn(x + p, z + q), top]))
      })
      const fits = (x, y, z) => points.every(([px, pz, top]) => away(x + px, z + pz)
        && !cords.some(l => Math.hypot(l.x - x - px, l.z - z - pz) < (y < l.y + HANG_CRAFT.over ? HANG_CRAFT.lamp : 1.2))
        && !beams.some(b => b[1] > y - 1 && Math.hypot(b[0] - x - px, b[2] - z - pz) < 2) && y + top + 2 < ceiling(x + px, z + pz))
        && !mine.some(m => m.points.some(([mx, mz]) => points.some(([px, pz]) => Math.hypot(m.x + mx - x - px, m.z + mz - z - pz) < HANG_CRAFT.gap)))
      for (const y of [lowest + lift, lowest, over]) for (const [u, v] of near) { // low, where people see it, if it can
        const [i, j] = along ? [a + u, b + v] : [b + v, a + u], x = ((x0 + x1) / 2 + i) * T, z = ((z0 + z1) / 2 + j) * T
        if (!fits(x, y, z)) continue
        const [body] = parts, wing = parts.reduce((best, p) => p[2] > best[2] ? p : best)
        const wires = [[0, body[1] - body[3] * 0.35], [0, body[1] + body[3] * 0.3], [-wing[2] * 0.35, wing[1]], [wing[2] * 0.35, wing[1]]].map(([wx, wz]) => {
          const [px, pz] = turn(wx, wz), top = Math.max(...parts.filter(p => Math.abs(p[0] - wx) <= p[2] / 2 && Math.abs(p[1] - wz) <= p[3] / 2).map(p => p[5]))
          return [x + px, z + pz, y + top, undersideAt(roof, x + px, z + pz) ?? s.top ?? s.height]
        }).filter(w => w[2] > -Infinity)
        mine.push({ room: s.name, kind, x, y, z, yaw, wires, points, high })
        continue place
      }
    }
    all.push(...mine.map(({ points, ...craft }) => craft))
  }
  return all
}

const FLOOD = { color: [0.86, 0.92, 1], brightness: 2.4, out: 9, apart: 6, shy: 10 } // out: studs to the side of what it lights, at best; apart: from another; shy: from a hiding place

// A floodlight on the floor for each thing that hangs, for a layout with .crafts too -> as spotlights(), with up and flood.
// It stands off the ways and clear of the props, best by a wall or a prop, where nothing blocks its beam.
function floodlights(L) {
  const T = L.tile, { block, floor, W, x0, z0 } = studs(L, L.examples), clear = new Set(L.way.map(t => `${t.i},${t.j}`)), all = []
  const stud = (x, z) => Math.floor(z - z0) * W + Math.floor(x - x0)
  const inCraft = (c, [x, y, z]) => { // is a point in one of its parts?
    const dx = x - c.x, dz = z - c.z, a = dx * Math.cos(c.yaw) + dz * Math.sin(c.yaw), b = dz * Math.cos(c.yaw) - dx * Math.sin(c.yaw)
    return CRAFTS[c.kind].some(([px, pz, w, d, low, high]) => Math.abs(a - px) < w / 2 && Math.abs(b - pz) < d / 2 && y > c.y + low && y < c.y + high)
  }
  for (const c of L.crafts) {
    const parts = CRAFTS[c.kind], size = Math.max(...parts.map(p => Math.hypot(Math.abs(p[0]) + p[2] / 2, Math.abs(p[1]) + p[3] / 2)))
    const to = [c.x, c.y + Math.max(...parts.map(p => p[5])) / 2, c.z], hides = L.examples.filter(p => p.room === c.room && PROPS[p.kind].role === 'hide')
    let best, top = -Infinity
    for (const { i, j, y } of L.floors.get(c.room)) {
      const x = (i + 0.5) * T, z = (j + 0.5) * T, off = Math.hypot(x - c.x, z - c.z)
      if (y === null || off > 24 || clear.has(`${i},${j}`)) continue
      let near = 0, free = true // things beside it, and none on it
      for (let u = -4; u <= 4; u++) for (let v = -4; v <= 4; v++) {
        const up = block[stud(x + u, z + v)] > floor[stud(x, z)] + 0.5
        if (up && Math.abs(u) < 2 && Math.abs(v) < 2) free = false
        if (up) near++
      }
      if (!free || all.some(l => Math.hypot(l.x - x, l.z - z) < FLOOD.apart)) continue
      const from = [x, y + 1.1, z], way = to.map((v, k) => v - from[k]), long = Math.hypot(...way)
      let open = true
      for (let d = 1; d < long && open; d += 0.5) {
        const at = from.map((v, k) => v + way[k] * d / long)
        if (block[stud(at[0], at[2])] > at[1] || L.crafts.some(o => o !== c && inCraft(o, at))) open = false
      }
      const score = -Math.abs(off - FLOOD.out) + (near ? 3 : 0) - (hides.some(p => Math.hypot(p.x - x, p.z - z) < FLOOD.shy) ? 6 : 0)
      if (!open || score <= top) continue
      const half = Math.max(0.25, Math.min(0.75, Math.atan(size / long)))
      top = score
      best = { room: c.room, on: c.kind, x, y: from[1], z, at: to, aim: way.map(v => v / long), cone: Math.cos(half * 1.2), soft: Math.cos(half * 0.8),
        color: FLOOD.color, brightness: FLOOD.brightness, range: (long + size) * 1.7, up: true, flood: true }
    }
    if (best) all.push(best)
  }
  return all
}

// ---------------------------------------------------------------- Glass
// The kinds of glass, with the game's own tag and Kind (Tags.StormWindow, StormController):
// rain and lightning go on what has the tag. kind: 'Window', rain falls past it; 'Roof', on it.
const GLASS = {
  WindowGlass: { label: 'window', tag: 'StormWindow', kind: 'Window', color: [0.2, 0.7, 1] },
  RoofGlass: { label: 'roof glass', tag: 'StormWindow', kind: 'Roof', color: [0.95, 0.3, 0.8] },
  RoofSideGlass: { label: 'upright roof glass', tag: 'StormWindow', kind: 'Window', color: [1, 0.62, 0.15] },
  IndoorGlass: { label: 'indoor glass', tag: null, kind: 'Roof', color: [0.6, 0.6, 0.6] }, // under another roof: no rain
}

// All the glass of a layout with .windows and .roofs, a label for each window and each stretch of roof glass
//   -> [{ name, type (from GLASS), tag, kind, room, at (its middle), out (the way it faces, 1 long), area, size, panes }]
// size: [across, up] of upright glass, [x, z] of a roof's. panes: each one's corners, [[x, y, z]].
// Marks the windows, pieces and sides it is made of with .label.
function glassOf(L) {
  const all = [], counts = new Map()
  const add = (type, room, parts) => { // parts: { from (what it is), points, out }
    let area = 0
    const middle = [0, 0, 0], out = [0, 0, 0], sized = parts.map(({ from, points }) => {
      const n = [0, 0, 0] // twice its area, square to it
      for (let k = 2; k < points.length; k++) {
        const u = points[k - 1].map((v, c) => v - points[0][c]), v = points[k].map((w, c) => w - points[0][c])
        for (let c = 0; c < 3; c++) n[c] += u[(c + 1) % 3] * v[(c + 2) % 3] - u[(c + 2) % 3] * v[(c + 1) % 3]
      }
      return { from, size: Math.hypot(...n) / 2, n, mid: [0, 1, 2].map(c => points.reduce((sum, p) => sum + p[c], 0) / points.length) }
    })
    sized.forEach(({ size, n, mid }, k) => {
      const facing = parts[k].out || n.map(v => v * Math.sign(n[1]) / (2 * size)) // up, unless it is told
      area += size
      for (let c = 0; c < 3; c++) { middle[c] += mid[c] * size; out[c] += facing[c] * size }
    })
    const near = p => Math.hypot(...p.mid.map((v, c) => v - middle[c] / area)), at = sized.reduce((a, b) => near(b) < near(a) - 1e-6 ? b : a).mid // on the glass, whatever its shape
    const long = Math.hypot(...out) || 1, corners = parts.flatMap(p => p.points), span = c => Math.max(...corners.map(p => p[c])) - Math.min(...corners.map(p => p[c]))
    const key = `${room}_${type}`, { tag, kind } = GLASS[type]
    counts.set(key, (counts.get(key) || 0) + 1)
    const label = { name: `${key}_${counts.get(key)}`, type, tag, kind, room, at, out: out.map(v => v / long), area,
      size: type === 'WindowGlass' || type === 'RoofSideGlass' ? [Math.hypot(span(0), span(2)), span(1)] : [span(0), span(2)], panes: parts.map(p => p.points) }
    for (const { from } of parts) from.label = label
    all.push(label)
  }
  // Those that share a corner line, together.
  const joined = (list, keys) => {
    const at = new Map(), groups = [], seen = new Set()
    for (const item of list) for (const key of keys(item)) at.set(key, [...at.get(key) || [], item])
    for (const first of list) {
      if (seen.has(first)) continue
      const group = [first]
      seen.add(first)
      for (let k = 0; k < group.length; k++) for (const key of keys(group[k])) for (const next of at.get(key)) if (!seen.has(next)) { seen.add(next); group.push(next) }
      groups.push(group)
    }
    return groups
  }
  const spot = (x, z) => `${Math.round(x * 1e3)},${Math.round(z * 1e3)}`
  for (const w of L.windows) {
    const { x, z, u, n, low, high, room } = w, end = (side, y) => [x + u[0] * side * WINDOW.width / 2, y, z + u[1] * side * WINDOW.width / 2]
    add('WindowGlass', room, [{ from: w, points: [end(-1, low), end(1, low), end(1, high), end(-1, high)], out: [-n[0], 0, -n[1]] }])
  }
  for (const { space, pieces, sides } of L.roofs) {
    const indoor = !!space.inside
    for (const group of joined(pieces.filter(p => p.glass), ({ points }) => points.map((p, k) => [p, points[(k + 1) % points.length]].map(q => spot(q[0], q[2])).sort().join(' ')))) {
      add(indoor ? 'IndoorGlass' : 'RoofGlass', space.name, group.map(p => ({ from: p, points: p.points })))
    }
    const ways = ({ out }) => Math.round(Math.atan2(out[1], out[0]) / Math.PI * 4 + 8) % 8 // the eight ways it can face
    for (const group of joined(sides.filter(s => s.glass), s => [s.a, s.b].map(p => `${spot(...p)} ${ways(s)}`))) {
      add(indoor ? 'IndoorGlass' : 'RoofSideGlass', space.name, group.map(s => ({ from: s, out: [s.out[0], 0, s.out[1]],
        points: [[s.a[0], s.low[0], s.a[1]], [s.b[0], s.low[1], s.b[1]], [s.b[0], s.high[1], s.b[1]], [s.a[0], s.high[0], s.a[1]]] })))
    }
  }
  return all
}

if (typeof module !== 'undefined') module.exports = { wallsOf, floorsOf, roofsOf, ROOFS, windowsOf, WINDOW, paintingGrid, propGrid, sight, studs, coverDistance, roomLights, lightMap, litShare, FIXTURES, LIT, PROPS, ROLES, exampleProps, LAY_NAMES, HANG, CREST, hangArt, framesFor, frameFaces, spotlights, CRAFTS, hangCrafts, floodlights, GLASS, glassOf } // for checks in Node
