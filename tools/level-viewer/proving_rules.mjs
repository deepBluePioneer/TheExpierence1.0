// How the ball monster fits its test level (proving_grounds.json): what a ray
// hits, the way it rides a climb route, what it sees, and which numbers in the
// game's NavCrawlerConfig each behavior goes by. Studs, y up, north = -z.
// Used by the 3D view (proving.mjs), the builder and the check.

export const RADIUS = 3 // the ball's, in studs
const minus = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]], along = (a, b, t) => [a[0] + b[0] * t, a[1] + b[1] * t, a[2] + b[2] * t]
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], unit = a => a.map(v => v / Math.hypot(...a))
const mix = (a, b, t) => a.map((v, k) => v + (b[k] - v) * t), apart = (a, b) => Math.hypot(...minus(a, b))
const LEVEL = [1, 0, 0, 0, 1, 0, 0, 0, 1]

// A point or a direction as a part has it. part: { at, size, shape, turn: the ways its x, y and z point, if not the world's }
const within = ({ turn: m = LEVEL }, v) => [0, 3, 6].map(k => v[0] * m[k] + v[1] * m[k + 1] + v[2] * m[k + 2])
const without = ({ turn: m = LEVEL }, v) => [0, 1, 2].map(k => v[0] * m[k] + v[1] * m[k + 3] + v[2] * m[k + 6])

// How far along d from o a part is hit (0 to 1), and which way it faces there; nothing from inside it.
export function hit(part, o, d) {
  const p = within(part, minus(o, part.at)), v = within(part, d), h = part.size.map(s => s / 2), round = part.shape === 'Cylinder'
  let into = -Infinity, out = Infinity, n
  const plane = (way, far) => { // false: it passes outside
    const off = dot(p, way) - far, speed = dot(v, way)
    if (Math.abs(speed) < 1e-12) return off <= 0
    const t = -off / speed
    if (speed > 0) out = Math.min(out, t)
    else if (t > into) { into = t; n = way }
    return true
  }
  // A curved side: round x for a cylinder, all round for a ball.
  const curve = axes => {
    const sum = (a, b) => axes.reduce((s, k) => s + a[k] * b[k], 0), a = sum(v, v), b = sum(p, v), c = sum(p, p) - h[1] ** 2
    if (a < 1e-12) return c <= 0
    const root = b * b - a * c
    if (root < 0) return false
    const t = (-b - Math.sqrt(root)) / a
    if (t > into) { into = t; n = unit([0, 1, 2].map(k => axes.includes(k) ? p[k] + v[k] * t : 0)) }
    out = Math.min(out, (-b + Math.sqrt(root)) / a)
    return true
  }
  if (part.shape === 'Ball') { if (!curve([0, 1, 2])) return } else {
    for (let k = 0; k < (round ? 1 : 3); k++) for (const way of [1, -1]) if (!plane([0, 1, 2].map(c => c === k ? way : 0), h[k])) return
    if (part.shape === 'Wedge' && !plane(unit([0, h[2], -h[1]]), 0)) return // its slope, low at -z
    if (round && !curve([1, 2])) return
  }
  return into >= 0 && into <= 1 && into < out ? { t: into, n: without(part, n) } : undefined
}
// The first of these parts a ray meets.
export function cast(parts, o, d) {
  let best
  const [mx, my, mz] = o.map((v, k) => v + d[k] / 2), [lx, ly, lz] = d.map(v => Math.abs(v) / 2)
  for (const part of parts) {
    // Most are nowhere near: their box and the ray's don't touch.
    const { at, size, turn } = part, round = turn && Math.hypot(size[0], size[1], size[2]) / 2
    if (Math.abs(at[0] - mx) > lx + (round || size[0] / 2) || Math.abs(at[1] - my) > ly + (round || size[1] / 2) || Math.abs(at[2] - mz) > lz + (round || size[2] / 2)) continue
    const found = hit(part, o, d)
    if (found && !(best?.t <= found.t)) best = { ...found, part }
  }
  return best
}
// How far a point is from a part, 0 inside it. (A wedge's is a little short beyond its edges.)
export function away(part, point) {
  const p = within(part, minus(point, part.at)), h = part.size.map(s => s / 2)
  if (part.shape === 'Ball') return Math.max(0, Math.hypot(...p) - h[0])
  if (part.shape === 'Cylinder') return Math.hypot(Math.max(0, Math.abs(p[0]) - h[0]), Math.max(0, Math.hypot(p[1], p[2]) - h[1]))
  const box = Math.hypot(...p.map((v, k) => Math.max(0, Math.abs(v) - h[k])))
  return part.shape === 'Wedge' ? Math.max(box, dot(p, unit([0, h[2], -h[1]]))) : box
}

// The point of a part nearest to this one; inside it, the point itself.
export function closest(part, point) {
  const p = within(part, minus(point, part.at)), h = part.size.map(s => s / 2), clamp = (v, k) => Math.max(-h[k], Math.min(h[k], v))
  let q = p.map(clamp)
  if (part.shape === 'Ball') { const far = Math.hypot(...p); q = far > h[0] ? p.map(v => v * h[0] / far) : p }
  if (part.shape === 'Cylinder') { const far = Math.hypot(p[1], p[2]), k = far > h[1] ? h[1] / far : 1; q = [clamp(p[0], 0), p[1] * k, p[2] * k] }
  if (part.shape === 'Wedge') { const way = unit([0, h[2], -h[1]]), over = dot(q, way); if (over > 0) q = q.map((v, k) => clamp(v - way[k] * over, k)) }
  const back = without(part, q)
  return back.map((v, k) => v + part.at[k])
}

// How deep a point is inside a part, 0 outside it.
export function depth(part, point) {
  if (away(part, point)) return 0
  const p = within(part, minus(point, part.at)), h = part.size.map(s => s / 2), sides = p.map((v, k) => h[k] - Math.abs(v))
  if (part.shape === 'Ball') return h[0] - Math.hypot(...p)
  if (part.shape === 'Cylinder') return Math.min(sides[0], h[1] - Math.hypot(p[1], p[2]))
  return Math.min(...sides, ...part.shape === 'Wedge' ? [-dot(p, unit([0, h[2], -h[1]]))] : [])
}
// How deep the ball's arms that shoot, hold or fall are inside these parts now. drawn: the client's TentacleBall
export function armsInside(drawn, parts) {
  let deepest = 0
  for (const [, limb] of drawn.own('Limbs').entries()) {
    const arm = limb.own('Grapple')
    if (!arm?.own('Aim')) continue
    const line = limb.own('Chain').own('Positions').arr.map(p => p.all)
    for (let n = 1; n < line.length - 1; n++) for (const t of [0, 0.25, 0.5, 0.75]) for (const part of parts) deepest = Math.max(deepest, depth(part, mix(line[n], line[n + 1], t)))
  }
  return deepest
}

export const solids = data => data.parts.filter(p => p.solid)
export const stands = config => RADIUS + (config.Gait === 'Spider' ? config.SpiderLift : config.SurfaceGap) // its middle, over what it stands on
export const floorAt = (parts, [x, y, z]) => { const found = cast(parts, [x, y, z], [0, -y, 0]); return found ? y * (1 - found.t) : 0 }

// The way its middle goes along surface points [x, y, z, and the way out], as NavCrawler smooths it: { p, n, s: studs along }.
export function trackOf(points, { SampleSpacing }, offset) {
  const all = []
  for (const point of points) {
    const n = point.slice(3), p = along(point, n, offset)
    if (!all.length || apart(p, all.at(-1).p) > 0.1) all.push({ p, n })
  }
  const track = [], add = (p, n) => track.push({ p, n, s: track.length ? track.at(-1).s + apart(p, track.at(-1).p) : 0 })
  const lean = (a, b, long) => apart(a, b) < 1e-4 ? [0, 0, 0] : unit(minus(b, a)).map(v => v * long / 2)
  for (let i = 0; i < all.length - 1; i++) {
    const [p0, p1, p2, p3] = [-1, 0, 1, 2].map(k => all[Math.max(0, Math.min(all.length - 1, i + k))].p), long = apart(p1, p2)
    const m1 = lean(p0, p2, long), m2 = lean(p1, p3, long), steps = Math.max(1, Math.ceil(long / SampleSpacing))
    for (let k = 0; k < steps; k++) {
      const t = k / steps, t2 = t * t, t3 = t2 * t, n = mix(all[i].n, all[i + 1].n, t)
      add(p1.map((v, c) => v * (2 * t3 - 3 * t2 + 1) + m1[c] * (t3 - 2 * t2 + t) + p2[c] * (3 * t2 - 2 * t3) + m2[c] * (t3 - t2)), Math.hypot(...n) > 1e-3 ? unit(n) : all[i + 1].n)
    }
  }
  add(all.at(-1).p, all.at(-1).n)
  return track
}

// The climb routes of each group of parts: those of the first thing they climb. -> Map(group, routes)
export function routesOf(data) {
  const parts = solids(data), found = new Map()
  for (const route of data.routes) {
    const climbs = route.points.find(p => Math.abs(p[4]) < 0.3) || route.points[0]
    const near = parts.reduce((best, part) => { const far = away(part, climbs); return best && best.far <= far ? best : { part, far } }, null)
    if (!found.has(near.part.group)) found.set(near.part.group, [])
    found.get(near.part.group).push(route)
  }
  return found
}
export const crossesCeiling = route => route.points.some(p => p[4] < -0.7)

// The cell: its glass, the front window, the middle of its hole and the way out through it.
export function cageOf(data) {
  const panes = data.parts.filter(p => p.pane), front = panes.find(p => p.front), spawn = data.stations.find(s => s.name === 'Cage').at
  const flat = minus(front.at, spawn), out = unit([flat[0], 0, flat[2]])
  return { panes, front, hole: front.at, out, spawn }
}
// The walk out (NavCageEscape), as surface points: through the hole, over the plinth and on to where it stops.
export function escapeOf(data) {
  const { front, hole, out, spawn } = cageOf(data), c = data.config, parts = solids(data).filter(p => p !== front)
  const over = far => { const [x, , z] = along(hole, out, far); return [x, floorAt(parts, [x, 6, z]), z, 0, 1, 0] }
  return [[spawn[0], floorAt(parts, [spawn[0], 6, spawn[2]]), spawn[2], 0, 1, 0], ...[-c.CageEscapeRunUp, 0, c.CageEscapeSill, c.CageEscapeClear, c.CageEscapeDistance].map(over)]
}

// What it sees of the floor round it out to range: the far end of each look, to a player's chest.
export function sightOf(parts, eye, range, looks = 240) {
  return Array.from({ length: looks }, (_, k) => {
    const turn = k / looks * 2 * Math.PI, to = [Math.cos(turn) * range, 3 - eye[1], Math.sin(turn) * range]
    return along(eye, to, cast(parts, eye, to)?.t ?? 1)
  })
}

// The lowest thing over a station's floor that it could walk under, by looks up from every 2 studs; nothing under 4 studs counts.
export function headroom(parts, group) {
  const own = parts.filter(p => p.group === group && !p.room), low = [Infinity, Infinity], high = [-Infinity, -Infinity]
  for (const p of own) [0, 2].forEach((k, n) => { low[n] = Math.min(low[n], p.at[k] - p.size[k] / 2); high[n] = Math.max(high[n], p.at[k] + p.size[k] / 2) })
  let least = Infinity
  for (let x = low[0] + 1; x < high[0]; x += 2) for (let z = low[1] + 1; z < high[1]; z += 2) {
    if (own.some(p => away(p, [x, 0.5, z]) === 0)) continue
    const up = cast(own, [x, 0.5, z], [0, 30, 0])
    if (up && up.t * 30 + 0.5 >= 4) least = Math.min(least, up.t * 30 + 0.5)
  }
  return least
}

// Three cabinets to hide in, which the game's level doesn't have: { at, size, out, exit, closes }. at: its middle.
// Each stands against a wall of a station of its own, facing open floor with room for the ball, clear of every pad and
// other part. Climb routes cover every wall, so it closes those the ball couldn't take past it (closes); never a hand-made one.
export const CABINET = [4, 8, 3.5]
export function cabinetsOf(data) {
  const parts = solids(data), best = new Map(), [wide, high, deep] = CABINET, offset = stands(data.config)
  for (const wall of parts) {
    const [w, h, d] = wall.size
    if (wall.turn || wall.room || wall.shape !== 'Block' || h < 10 || h > 16 || Math.min(w, d) > 4 || Math.max(w, d) < 24 || wall.at[1] - h / 2 > 0.6) continue
    const long = w > d ? 0 : 2, thick = 2 - long, half = wall.size[long] / 2
    for (const way of [1, -1]) for (let s = 4 - half; s <= half - 4; s += 1) {
      const out = [0, 0, 0], at = [...wall.at]
      out[thick] = way
      at[long] += s
      at[thick] += way * (wall.size[thick] / 2 + deep / 2 + 0.05)
      at[1] = high / 2 + 0.02
      const box = { at, size: long ? [deep, high, wide] : [wide, high, deep], shape: 'Block' }, front = along(at, out, deep / 2 + 6)
      if (floorAt(parts, [at[0], 6, at[2]]) > 0.1 || floorAt(parts, [front[0], 6, front[2]]) > 0.1) continue
      if (parts.some(p => p !== wall && away(p, at) < 6) || parts.some(p => away(p, [front[0], offset, front[2]]) < RADIUS + 0.6)) continue
      if (data.stations.some(p => Math.hypot(p.at[0] - at[0], p.at[2] - at[2]) < 12)) continue
      const closes = data.routes.filter(r => r.points.some(p => away(box, along(p, p.slice(3), offset)) < RADIUS + 0.2))
      if (closes.some(r => r.made === 'hand') || closes.length >= (best.get(wall.group)?.closes.length ?? Infinity)) continue
      best.set(wall.group, { ...box, wall: wall.group, out, exit: along(at, out, deep / 2 + 2.5), closes })
    }
  }
  return [...best.values()].slice(0, 3)
}

// Every behavior there is (NavCrawlerConfig.Behavior). cage: it needs glass to go for. player: and someone to go for. c: the config's numbers.
export const BEHAVIORS = {
  Hunt: { player: true, about: () => 'Hunts by sight, sound and touch. It never knows where you are unless it sensed you; a director only paces it and gives vague hints.',
    watch: () => 'It attacks the moment it sees you: it rushes and eases off by turns, darts aside, skids to a stop and goes over walls. Rushing, it is too heavy to turn sharply and runs on past you. It grabs without stopping: its limbs rear at you first, though now and then that is a fake. A noise makes it come and look. Lost, it searches in tightening passes, and after a while it goes off to give you a break.' },
  Wander: { about: c => `Walks about, over walls and ceilings. ${c.ClimbChance * 100}% of its walks take a climb route; the rest go up to ${c.WanderRadius} studs over the floor.`,
    watch: c => `It rests ${c.IdleMin} to ${c.IdleMax} seconds between walks, and on ${c.HangChance * 100}% of climbs it stops partway and hangs for ${c.HangMin} to ${c.HangMax}. Walks at ${c.SpiderFloorSpeed} studs a second, climbs at ${c.SpiderClimbSpeed}.` },
  Reach: { player: true, about: c => `Stays where it is and sends one long arm out, ${c.ArmMinLength} to ${c.ArmMaxLength} studs along the way it takes. Any player in the game turns it into a hunt, with no limit.`,
    watch: c => `The arm winds round corners and over walls without cutting through them, stops ${c.ArmStopShort} studs short of you and rears up within ${c.ArmRearRange}.` },
  Grapple: { player: true, about: c => `Stays where it is and grabs a player it can see within ${c.GrabRange} studs, one arm for each hand, foot, chest and head.`,
    watch: c => `Red is where it could grab a player; walls and pillars cast the gaps. It rears back for ${c.GrabTelegraphTime} seconds first, and rests ${c.GrabCooldown} after.` },
  Caged: { cage: true, player: true, about: c => `Shut in the glass cell, it grapples the glass all round with up to ${c.CageArmsMax} arms.`,
    watch: c => `Stand inside the outlined zone: every ${c.CageLungeMin} to ${c.CageLungeMax} seconds an arm slams the glass in front of your face.` },
  CageCrack: { cage: true, about: c => `Hammers ${c.CageCrackFrontOnly ? 'the front window' : 'one pane at a time'} with ${c.CageCrackArmsMin} to ${c.CageCrackArmsMax} arms, and the glass cracks where they hit.`,
    watch: c => `Spots stay ${c.CageCrackEdge} studs in from the edges (outlined). Each barrage hits harder, up to ${c.CageCrackForceMax} times.` },
  CageBreak: { cage: true, about: c => `Cracks the window until ${c.CageBreakCoverage * 100}% of it is covered, then smashes its middle with ${c.CageBreakArms} arms.`,
    watch: c => `The shards fly outward, hardest within ${c.CageBreakBurstRadius} studs of the middle (outlined).` },
  CageEscape: { cage: true, about: c => `Breaks the window, waits ${c.CageEscapeDelay} seconds, then walks out and stops ${c.CageEscapeDistance} studs in front of the hole.`,
    watch: c => `It goes through the hole and over the plinth without touching the console, ${c.CageEscapeSpeed} times faster than it wanders.` },
}
