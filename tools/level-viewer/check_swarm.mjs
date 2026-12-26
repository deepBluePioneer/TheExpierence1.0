// Checks the Hatchlings' swarm: where they can crawl (Museum/CrawlMap.lua) and what they do (Shared/SwarmMind.lua).
//     node check_swarm.mjs                 six museums, half of them with the plainer roofs the game builds
//     node check_swarm.mjs 12 15           one: its seed, and how many rooms
// In each museum people walk through the Hatchery and on through the rooms, stand still, hide, shut a door behind
// them and use the flamethrower, and every spider is looked at twenty times a second:
//   - it is on the floor, a stair, a wall or a ceiling, or on its egg, or in the air in a leap or a drop;
//   - its middle and its feet are in no wall, prop, painting, window, lamp, sign, door, moulding or egg, measured
//     from the finished layout (things.mjs), not from the crawl map;
//   - none crosses an opening that is shut, and they come through the open ones;
//   - never more than Most are alive, and no two rest on the same spot;
//   - they reach whoever stands still, over the floor and over walls or ceilings; at most Grips are on a face;
//   - they keep up with one who only runs;
//   - they leave who has hidden alone; fire kills those in it and drives off those beside it;
//   - it comes out the same at 30, 60 and 144 frames a second.
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { G, artList, museum } from './make_level.mjs'
import { things } from './things.mjs'
import { R, table } from './luau.mjs'

const MUSEUMS = [[12, 15, 0], [7, 30, 1], [21, 30, 0], [38, 15, 1], [1, 31, 0], [3, 8, 1]]
const DEEP = 0.2 // studs into a thing that counts as in it: a seventh of the largest spider
const HEAD = 4.5
const DT = 1 / 20
const one = v => R.first(v)
const lua = o => table([], Object.entries(o))

function check([seed, rooms, coarse, art]) {
  const L = museum(seed, rooms, art), T = L.tile, ways = G.ways, mind = G.shared('SwarmMind'), feel = G.shared('EggFeel'), config = G.shared('HatchlingConfig'), eggConfig = G.shared('EggConfig')
  const start = performance.now(), map = G.luaMap(L, !!coarse), took = performance.now() - start
  const wrong = new Map(), say = (bad, what, eg) => { if (!bad) return; const w = wrong.get(what); if (w) { w.n++; if (process.env.MORE && w.n % 7 === 0 && w.more.length < +process.env.MORE) w.more.push(eg) } else wrong.set(what, { n: 1, eg, more: [] }) }
  const M = k => map.get(k).arr
  const Kind = M('Kind'), Room = M('Room'), X = M('X'), Y = M('Y'), Z = M('Z'), First = M('First'), To = M('To'), Door = M('Door'), A0 = M('A0'), A1 = M('A1')
  const hatchery = L.spaces.find(s => s.name === 'Hatchery')

  // ---- what must not be crawled into, by squares of 8 studs
  const cells = new Map(), at = (x, z) => cells.get(`${Math.floor(x / 8)},${Math.floor(z / 8)}`) || []
  const walls = [...L.walls.edges.values()].map(e => ({ kind: 'wall', id: e.key, x: (e.i + (e.axis === 'x' ? 0.5 : 0)) * T, z: (e.j + (e.axis === 'x' ? 0 : 0.5)) * T, u: e.axis === 'x' ? [1, 0] : [0, 1], hu: T / 2 + (e.door ? 0 : 0.45), hv: 0.5, y0: e.door ? e.door.height : e.base, y1: e.top }))
  for (const s of L.walls.slants) { const [a, b] = [s.a, s.b].map(p => p.map(v => v * T)), long = Math.hypot(b[0] - a[0], b[1] - a[1]); walls.push({ kind: 'wall', id: 'angled', x: (a[0] + b[0]) / 2, z: (a[1] + b[1]) / 2, u: [(b[0] - a[0]) / long, (b[1] - a[1]) / long], hu: long / 2, hv: 0.5, y0: s.base, y1: s.top }) }
  // the upright sides of a roof, between the walls and where it begins
  for (const { sides } of L.roofs) for (const { a, b, low, high } of sides) { const long = Math.hypot(b[0] - a[0], b[1] - a[1]); if (long > 0.01) walls.push({ kind: 'wall', id: 'under a roof', x: (a[0] + b[0]) / 2, z: (a[1] + b[1]) / 2, u: [(b[0] - a[0]) / long, (b[1] - a[1]) / long], hu: long / 2, hv: 0.1, y0: Math.min(...low), y1: Math.max(...high) }) }
  for (const o of [...walls, ...things(L)]) {
    // eggs: their own shape, below; locked doors: as shut ones; walls: each stretch of its own, above
    if (o.kind === 'trim:skirting' && o.y1 - o.y0 > 3) continue // up some stairs: its box is far more than it is
    if (/^(egg|doorway|door|sheet|alcove)$/.test(o.kind) || o.id === 'wall') continue
    o.r = Math.hypot(o.hu, o.hv)
    for (let i = Math.floor((o.x - o.r - 1) / 8); i <= (o.x + o.r + 1) / 8; i++) for (let j = Math.floor((o.z - o.r - 1) / 8); j <= (o.z + o.r + 1) / 8; j++) { const k = `${i},${j}`; (cells.get(k) || cells.set(k, []).get(k)).push(o) }
  }
  const inside = (x, y, z, r = 0) => { // how deep, and in what
    let worst = 0, what
    for (const o of at(x, z)) {
      const v = Math.min(y - o.y0, o.y1 - y) + r
      if (v <= DEEP) continue
      const dx = x - o.x, dz = z - o.z, d = Math.min(v, o.hu + r - Math.abs(dx * o.u[0] + dz * o.u[1]), o.hv + r - Math.abs(dz * o.u[0] - dx * o.u[1]))
      if (d > DEEP && d > worst) { worst = d; what = o }
    }
    return what && { d: worst, what }
  }
  // An egg open, as rings: how far it reaches at each height, from its parts.
  const model = G.shared('EggModel'), RING = 0.1, rings = []
  {
    const input = table(Array(model.get('Inputs')).fill(0))
    one(model.get('Machine')()).get('Pose')('empty', 1, input)
    for (const p of one(model.get('Parts')(lua({ x: 0, y: 0, z: 0, size: 1, turn: 0, lean: 0, leanTo: 0 }), input)).arr) {
      const [s, c, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => p.get(k).arr), b = [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]]
      for (let i = -3; i <= 3; i++) for (let j = -6; j <= 6; j++) for (let k = -3; k <= 3; k++) {
        const q = [i / 3 * s[0] / 2, j / 6 * s[1] / 2, k / 3 * s[2] / 2], w = [0, 1, 2].map(n => c[n] + r[n] * q[0] + u[n] * q[1] + b[n] * q[2]), h = Math.floor(w[1] / RING)
        if (h >= 0) rings[h] = Math.max(rings[h] || 0, Math.hypot(w[0], w[2]) * (p.get('Shape') === 'Block' ? 1 : 0.8))
      }
    }
  }
  const eggs = new Map(L.eggs.map(e => [e.tile, e]))
  const inEgg = (x, y, z) => {
    const i = Math.floor(x / T), j = Math.floor(z / T)
    const e = eggs.get(`${i},${j}`)
    if (!e) return 0
    const h = (y - e.y) / e.size
    return h < 0 ? 0 : (rings[Math.floor(h / RING)] || 0) * e.size - Math.hypot(x - e.x - e.lean * Math.cos(e.leanTo) * (y - e.y), z - e.z - e.lean * Math.sin(e.leanTo) * (y - e.y))
  }
  // ---- the bare surfaces
  const floors = new Map(), stairs = new Map(L.stairs.map(s => [s.name, s]))
  for (const [name, list] of L.floors) for (const t of list) { const k = `${t.i},${t.j}`; (floors.get(k) || floors.set(k, []).get(k)).push({ name, y: t.y }) }
  // Where the roof over a point is (its underside; the plainer ones, where the map is made from them), by squares of 8.
  const pieces = new Map()
  for (const { pieces: list } of coarse ? G.roofs(L, 1) : L.roofs) for (const { points } of list) {
    const xs = points.map(p => p[0]), zs = points.map(p => p[2])
    for (let i = Math.floor(Math.min(...xs) / 8); i <= Math.max(...xs) / 8; i++) for (let j = Math.floor(Math.min(...zs) / 8); j <= Math.max(...zs) / 8; j++) { const k = `${i},${j}`; (pieces.get(k) || pieces.set(k, []).get(k)).push(points) }
  }
  const roofAt = (x, z) => {
    const found = []
    for (const p of pieces.get(`${Math.floor(x / 8)},${Math.floor(z / 8)}`) || []) {
      let up = 0, down = 0
      p.forEach((a, n) => { const b = p[(n + 1) % p.length], long = Math.hypot(b[0] - a[0], b[2] - a[2]), c = long < 1e-4 ? 0 : ((b[0] - a[0]) * (z - a[2]) - (b[2] - a[2]) * (x - a[0])) / long; if (c > 0.02) up++; if (c < -0.02) down++ })
      if (up && down) continue
      const a = p[0], n = [0, 0, 0]
      for (let m = 1; m < p.length - 1; m++) { const u = p[m].map((v, k) => v - a[k]), v = p[m + 1].map((w, k) => w - a[k]); n[0] += u[1] * v[2] - u[2] * v[1]; n[1] += u[2] * v[0] - u[0] * v[2]; n[2] += u[0] * v[1] - u[1] * v[0] }
      if (Math.abs(n[1]) > 1e-6) found.push(a[1] - (n[0] * (x - a[0]) + n[2] * (z - a[2])) / n[1])
    }
    return found
  }
  const onRoof = (x, y, z) => { // on it, or where it is steep between where it is just beside
    const all = []
    for (const [a, b] of [[0, 0], [.6, 0], [-.6, 0], [0, .6], [0, -.6], [.45, .45], [-.45, .45], [.45, -.45], [-.45, -.45]]) all.push(...roofAt(x + a, z + b))
    return all.length > 0 && y > Math.min(...all) - 0.6 && y < Math.max(...all) + 0.35
  }
  const onFloor = (x, y, z) => { // a floor, or a stair, within a third of a stud under it (a stair's steps: a stud and a bit)
    for (const [a, b] of [[0, 0], [.3, 0], [-.3, 0], [0, .3], [0, -.3]]) for (const f of floors.get(`${Math.floor((x + a) / T)},${Math.floor((z + b) / T)}`) || []) {
      if (f.y !== null && Math.abs(y - f.y) < 0.35) return true
      const s = f.y === null && stairs.get(f.name)
      if (s) { const p = s.axis === 'x' ? x : z, low = Math.min(s.y0, s.y1), high = Math.max(s.y0, s.y1), way = (p - s.a0 * T) / ((s.a1 - s.a0) * T), on = low + (high - low) * (s.y1 > s.y0 ? way : 1 - way); if (y > on - 0.4 && y < on + 1.9) return true }
    }
    return false
  }
  const nearWall = (x, y, z, nx, nz) => { // a wall behind it, no further than its mouldings and frames stand out
    for (let d = 0; d <= 1.7; d += 0.15) if (at(x - nx * d, z - nz * d).some(o => (o.kind === 'wall' || o.kind === 'trim:door') && y > o.y0 - 0.6 && y < o.y1 + 0.6 && Math.abs((x - nx * d - o.x) * o.u[0] + (z - nz * d - o.z) * o.u[1]) < o.hu + 0.65 && Math.abs((z - nz * d - o.z) * o.u[0] - (x - nx * d - o.x) * o.u[1]) < o.hv + 0.15)) return true
    return false
  }

  // ---- the map: every room, and both sides of every doorway, joined over the floor and over the walls
  const joined = use => {
    const seen = new Uint8Array(Kind.length + 1), first = Kind.findIndex((k, n) => use(n + 1) && k === (use(1) ? Kind[0] : k)) + 1, list = [first]
    seen[first] = 1
    for (const k of list) for (let s = First[k - 1]; s < First[k]; s++) { const t = To[s - 1]; if (!seen[t] && use(t)) { seen[t] = 1; list.push(t) } }
    return seen
  }
  const everywhere = joined(() => true), byWall = joined(k => Kind[k - 1] !== 1)
  let walled = 0
  for (const s of L.spaces) walled += Kind.some((k, n) => k === 2 && Room[n] === s.name && byWall[n + 1]) ? 1 : 0
  say(walled < L.spaces.length * 0.7, 'few rooms are joined by their walls and ceilings alone', `${walled} of ${L.spaces.length}`)
  for (const s of L.spaces) for (const [name, seen, kinds] of [['', everywhere, [1, 2]]]) for (const kind of kinds) {
    let all = 0, got = 0
    for (let k = 1; k <= Kind.length; k++) if (Room[k - 1] === s.name && Kind[k - 1] === kind) { all++; got += seen[k] }
    say(all && got < all * 0.6, `the ${kind === 1 ? 'floor' : 'walls'} of a room cannot be got to${name}`, `${s.name}: ${got} of ${all}`)
  }

  // ---- people, who walk from floor patch to floor patch
  const closed = new Set()
  const route = (from, to) => {
    const back = new Map([[from, 0]]), list = [from]
    for (const k of list) { if (k === to) break; for (let s = First[k - 1]; s < First[k]; s++) { const t = To[s - 1]; if (Kind[t - 1] === 1 && !back.has(t) && !closed.has(Door[s - 1])) { back.set(t, k); list.push(t) } } }
    const way = []
    for (let k = to; k && back.has(k); k = back.get(k)) way.unshift(k)
    return way
  }
  const middle = name => { const s = L.spaces.find(s => s.name === name), [x0, x1, z0, z1] = s.box.map(v => v * T); let best = 0, far = Infinity; for (let k = 1; k <= Kind.length; k++) if (Room[k - 1] === name && Kind[k - 1] === 1 && everywhere[k]) { const d = Math.hypot(X[k - 1] - (x0 + x1) / 2, Z[k - 1] - (z0 + z1) / 2); if (d < far) { far = d; best = k } } return best }
  const walker = (id, from) => {
    const p = { id, x: X[from - 1], y: Y[from - 1], z: Z[from - 1], node: from, way: [], hidden: false, fire: null }
    return Object.assign(p, {
      to(k) { p.way = route(p.node, k).slice(1); return p.way.length },
      move(dt) {
        let left = 16 * dt
        while (left > 0 && p.way.length) {
          const k = p.way[0] - 1, dx = X[k] - p.x, dz = Z[k] - p.z, d = Math.hypot(dx, dz)
          if (d <= left) { p.x = X[k]; p.y = Y[k]; p.z = Z[k]; p.node = p.way.shift(); left -= d } else { p.x += dx / d * left; p.z += dz / d * left; p.y += (Y[k] - p.y) * left / d; left = 0 }
        }
      },
      lua: () => lua({ id, x: p.x, y: p.y, z: p.z, hx: p.x, hy: p.y + HEAD, hz: p.z, hidden: p.hidden, fire: p.fire ? table(p.fire) : undefined }),
    })
  }

  // ---- looking at every spider
  const aloft = new Set(), still = new Map(), events = {}, told = { most: 0, seen: 0, grips: 0, through: 0, walls: 0, near: { 1: 0, 2: 0, 3: 0 }, room: { 1: 0, 2: 0, 3: 0 }, ms: 0, steps: 0, slowest: 0 }
  const openings = L.openings.map((o, n) => ({ ...o, n: n + 1 }))
  const where = k => k ? `${['', 'floor', 'wall', 'ceiling'][Kind[k - 1]]} ${X[k - 1].toFixed(1)} ${Y[k - 1].toFixed(1)} ${Z[k - 1].toFixed(1)} [${A0[k - 1].toFixed(1)} ${A1[k - 1].toFixed(1)}]` : 'nowhere'
  const look = (swarm, people) => {
    const spiders = swarm.get('Spiders').arr, alive = spiders.filter(s => s.get('Phase') !== 'Dead')
    say(alive.length !== swarm.get('Alive'), 'it miscounts who is alive', `${swarm.get('Alive')}, not ${alive.length}`)
    say(alive.length > config.get('Most'), 'more are alive than Most', alive.length)
    told.most = Math.max(told.most, alive.length)
    const holding = alive.filter(s => s.get('Phase') === 'Hold').length
    told.grips = Math.max(told.grips, holding)
    say(holding > config.get('Grips') * people.length, 'more hold on than Grips', holding)
    const now = new Set()
    for (const s of spiders) {
      told.seen++
      const g = k => s.get(k), [x, y, z, nx, ny, nz, fx, fy, fz] = ['X', 'Y', 'Z', 'NX', 'NY', 'NZ', 'FX', 'FY', 'FZ'].map(g), phase = g('Phase'), size = g('Size'), fly = g('Fly'), at = `${phase} ${g('Since').toFixed(2)} s at ${x.toFixed(1)} ${y.toFixed(1)} ${z.toFixed(1)} facing ${nx.toFixed(1)} ${ny.toFixed(1)} ${nz.toFixed(1)} in ${Room[g('At') - 1]}, ${where(g('At'))} to ${where(g('To'))}`
      say(![x, y, z, nx, ny, nz, fx, fy, fz].every(Number.isFinite), 'a spider is nowhere', at)
      say(Math.abs(Math.hypot(nx, ny, nz) - 1) > 0.01 || Math.abs(Math.hypot(fx, fy, fz) - 1) > 0.01 || Math.abs(nx * fx + ny * fy + nz * fz) > 0.02, 'a spider is bent', at)
      // through a wall, or a shut door, since the last look
      const w = g('Was').arr, moved = Math.hypot(x - w[0], y - w[1], z - w[2])
      say(!fly && !aloft.has(g('Id')) && phase !== 'Hold' && phase !== 'Leap' && moved > (ny < -0.3 ? 3.5 : 2.5), // under a steep dome it climbs faster than it goes along
        'a spider jumps', `${moved.toFixed(1)} studs, ${at}`)
      for (const o of openings) {
        const [a, b, c, d] = o.axis === 'x' ? [w[2], z, w[0], x] : [w[0], x, w[2], z], line = o.line * T
        if ((a - line) * (b - line) > 0 || a === b) continue
        const by = (line - a) / (b - a), along = c + (d - c) * by, high = w[1] + (y - w[1]) * by, low = L.levels ? null : null
        void low
        if (along < o.s0 * T || along > o.s1 * T || !phase) continue
        const e = o.edge ??= [...L.walls.edges.values()].find(e => e.door && e.door.index === o.n - 1)
        if (!e || high > e.door.height || high < e.base) continue
        told.through++
        say(closed.has(o.n), 'a spider goes through a shut door', at)
      }
      if (fly) aloft.add(g('Id')); else aloft.delete(g('Id'))
      if (phase === 'Hold') continue
      // what its middle and its feet are in
      const sx = fy * nz - fz * ny, sy = fz * nx - fx * nz, sz = fx * ny - fy * nx, up = 0.2 * size, foot = 0.42 * size
      const mid = [x + nx * up, y + ny * up, z + nz * up]
      const points = [[...mid, 0.12 * size]]
      if (!fly && phase !== 'Dead') for (const [a, b] of [[1, .55], [.55, 1], [-.55, 1], [-1, .55], [-1, -.55], [-.55, -1], [.55, -1], [1, -.55]]) { const [c, d] = [a * foot * .87, b * foot * .87]; points.push([x + sx * c + fx * d + nx * 0.08, y + sy * c + fy * d + ny * 0.08, z + sz * c + fz * d + nz * 0.08, 0]) }
      if (phase !== 'Burst') for (const [k, p] of points.entries()) {
        const hit = inside(...p)
        if (fly && hit?.d < 0.25 && hit.what.kind.startsWith('trim:')) continue // brushes a moulding as it falls
        say(hit, `${k ? 'a foot' : 'the middle'} of a spider${fly ? ' in the air' : ''} is in a ${hit?.what.kind}`, hit && `${hit.d.toFixed(2)} deep in ${hit.what.id}, ${at}`)
        const egg = inEgg(...p.slice(0, 3))
        say(egg > DEEP + 0.1, `${k ? 'a foot' : 'the middle'} of a spider${fly ? ' in the air' : ''} is in an egg`, `${egg.toFixed(2)} deep, ${at}`)
      }
      if (fly || phase === 'Burst') continue
      // what it is on
      const on = ny > 0.8 ? onFloor(x, y, z) : ny < -0.6 ? onRoof(x, y, z) || nearWall(x, y, z, 0, 0) : ny < 0.75 && ny > -0.75 && Math.hypot(nx, nz) > 0.6 ? nearWall(x, y, z, nx / Math.hypot(nx, nz), nz / Math.hypot(nx, nz)) || onRoof(x, y, z) || onFloor(x, y, z) || Math.abs(ny) > 0.3 : true
      say(!on, `a spider is on nothing, ${ny > 0.8 ? 'over a floor' : ny < -0.6 ? 'under a roof' : 'beside a wall'}`, at)
      if (ny < 0.5) told.walls++
      for (const p of people) if (!p.hidden && Room[g('At') - 1] === Room[p.node - 1]) { const by = ny > 0.6 ? 1 : ny < -0.6 ? 3 : 2; told.room[by]++; if (Math.hypot(p.x - x, p.z - z) < 14) told.near[by]++ }
      if (moved < 0.01 && phase !== 'Dead') { const k = `${x.toFixed(1)} ${y.toFixed(1)} ${z.toFixed(1)}`; if (now.has(k)) { const n = (still.get(k) || 0) + 1; still.set(k, n); say(n === 10, 'two spiders stay on one spot for half a second', at) } now.add(k) }
    }
    for (const e of swarm.get('Events').arr) events[e.arr[0]] = (events[e.arr[0]] || 0) + 1
  }

  const make = salt => one(mind.get('New')(ways, map, L.eggs.length ? table(L.eggs.map(e => { const [i, j] = e.tile.split(',').map(Number); return lua({ ...e, tile: (i + 2048) * 4096 + j + 2048 }) })) : table([]), seed + salt))
  const step = (swarm, people, dt = DT) => {
    const t = performance.now()
    mind.get('Step')(swarm, config, eggConfig, table(people.map(p => p.lua())), dt)
    const ms = performance.now() - t
    told.ms += ms; told.steps++; told.slowest = Math.max(told.slowest, ms)
  }
  const go = (swarm, people, seconds, each) => { for (let t = 0; t < seconds; t += DT) { for (const p of people) p.move(DT); each?.(t); step(swarm, people); look(swarm, people) } }

  let text = ''
  if (!hatchery || !L.eggs.length) text = 'no Hatchery'
  else {
    const swarm = make(1), mine = openings.filter(o => o.a === 'Hatchery' || o.b === 'Hatchery'), beyond = o => o.a === 'Hatchery' ? o.b : o.a
    const next = mine.map(beyond).filter(n => L.spaces.some(s => s.name === n) && n !== 'Elevator'), out = middle(next[0]), home = middle('Hatchery')
    const a = walker(1, middle(next.at(-1))), b = walker(2, out)
    // One walks in and stops in the middle of the eggs; the other stands in a room beside it.
    say(!a.to(home), 'nobody can walk into the Hatchery', '')
    go(swarm, [a, b], 18)
    const inIt = told.most
    say(inIt < 20, 'hardly any come out of the eggs', `${inIt} from ${L.eggs.length} eggs`)
    for (const s of swarm.get('Spiders').arr) say(s.get('Phase') === 'Burst' && s.get('Since') > 4, 'one never gets off its egg', s.get('Since'))
    say(!events.Leap || !events.Hold, 'nobody is leapt at in 18 s among them', JSON.stringify(events))
    say(!told.near[1] || told.room[2] + told.room[3] < told.room[1] * 0.08, 'they do not come by the floor and by walls or ceilings', JSON.stringify([told.near, told.room]))
    const first = { ...told.room }
    // Then on through the museum, room after room, and back.
    const tour = [...new Set([...next, ...L.openings.filter(o => next.includes(o.a) || next.includes(o.b)).flatMap(o => [o.a, o.b])])].filter(n => n !== 'Hatchery' && L.spaces.some(s => s.name === n) && middle(n)).slice(0, 6)
    let leg = 0
    go(swarm, [a, b], 35, () => { if (!a.way.length && leg < tour.length) a.to(middle(tour[leg++])) })
    const chased = swarm.get('Spiders').arr.filter(s => Math.hypot(s.get('X') - a.x, s.get('Z') - a.z) < 40).length
    say(chased < 5, 'they do not follow through the museum', `${chased} within 40 studs after ${leg} rooms`)
    // One who only runs, the longest way there is from the Hatchery, does not lose them.
    const chase = make(3), r = walker(1, home), behind = []
    for (let t = 0; t < 8; t += DT) mind.get('Step')(chase, config, eggConfig, table([r.lua()]), DT)
    const ways1 = new Map([[home, 0]]), list1 = [home]
    for (const k of list1) for (let s = First[k - 1]; s < First[k]; s++) if (Kind[To[s - 1] - 1] === 1 && !ways1.has(To[s - 1])) { ways1.set(To[s - 1], k); list1.push(To[s - 1]) }
    r.to(list1.at(-1))
    for (let t = 0; t < 40 && r.way.length; t += DT) {
      r.move(DT); mind.get('Step')(chase, config, eggConfig, table([r.lua()]), DT)
      if (t > 6) { const far = chase.get('Spiders').arr.map(s => Math.hypot(s.get('X') - r.x, s.get('Y') - r.y, s.get('Z') - r.z)).sort((a, b) => a - b); behind.push([far[far.length >> 1], far.filter(d => d < 20).length]) }
    }
    const worst = Math.max(...behind.map(b => b[0])), about = behind.reduce((s, b) => s + b[1], 0) / Math.max(1, behind.length)
    say(behind.length && (worst > 70 || about < 10), 'one who only runs leaves them behind', `half of them up to ${worst.toFixed(0)} studs behind, ${about.toFixed(0)} within 20 studs`)
    say(!told.through, 'none comes through a doorway', '')
    say(!told.near[2] || !told.near[3], 'none is ever on a wall beside somebody, or overhead', JSON.stringify(told.near))
    // Hidden: they mill about, then drift off; nobody is leapt at.
    const leaps = events.Leap
    a.way = []; b.way = []
    a.hidden = b.hidden = true
    go(swarm, [a, b], 0.6)
    const before = events.Leap
    go(swarm, [a, b], config.get('MillFor') + 2)
    say(events.Leap !== before, 'one leaps at somebody who has hidden', `${leaps} ${before} ${events.Leap}`)
    say(swarm.get('Spiders').arr.some(s => ['Hunt', 'Circle', 'Hold'].includes(s.get('Phase'))), 'they still hunt somebody who has hidden', '')
    a.hidden = b.hidden = false
    // Fire: all round, for a while.
    const burnt = events.Burn || 0
    go(swarm, [a, b], 6, t => { a.fire = [a.x, a.y + 3, a.z, Math.cos(t * 2.5), -0.12, Math.sin(t * 2.5), 14] })
    a.fire = null
    const killed = (events.Burn || 0) - burnt
    say(killed < 3, 'fire hardly kills any', `${killed} in 6 s`)
    // Every door of the room somebody is in, shut: none comes in. Whoever was in there is burnt first.
    const room = Room[a.node - 1]
    for (const o of openings) if (o.a === room || o.b === room) { closed.add(o.n); swarm.get('Closed').set(o.n, true) }
    for (const s of [...swarm.get('Spiders').arr]) if (Room[s.get('At') - 1] === room || s.get('Fly') || Room[s.get('To') - 1] === room) mind.get('Kill')(swarm, config, s)
    go(swarm, [a], 8)
    const at = swarm.get('Spiders').arr.filter(s => s.get('Phase') !== 'Dead' && Room[s.get('At') - 1] === room && Kind[s.get('At') - 1] === 1).length
    say(at > 0, 'some get into a room whose doors are shut', `${at} in ${room}`)
    const milling = swarm.get('Spiders').arr.filter(s => s.get('Phase') === 'Mill').length
    for (const k of closed) swarm.get('Closed').set(k, false)
    closed.clear()
    // The limit: every egg at once.
    for (const nest of swarm.get('Nests').arr) mind.get('Burst')(swarm, nest)
    go(swarm, [a, b], 6)
    say(swarm.get('Alive') < Math.min(config.get('Most'), 5 * L.eggs.length) * 0.5, 'few are alive once every egg has burst', swarm.get('Alive'))
    // The same at any frame rate.
    const ends = [30, 60, 144].map(fps => {
      const other = make(2), p = walker(1, home)
      for (let n = 0; n < 6 * fps; n++) mind.get('Step')(other, config, eggConfig, table([p.lua()]), 1 / fps)
      for (let n = 0; other.get('Clock') < 5.899 && n < 40; n++) mind.get('Step')(other, config, eggConfig, table([p.lua()]), 0.01)
      while (other.get('Clock') < 6.0499) mind.get('Step')(other, config, eggConfig, table([p.lua()]), 0.05)
      return other.get('Spiders').arr.map(s => `${s.get('X').toFixed(3)} ${s.get('Y').toFixed(3)} ${s.get('Z').toFixed(3)}`).join()
    })
    say(ends.some(e => e !== ends[0]), 'it comes out differently at 30, 60 and 144 frames a second', '')
    text = `${L.eggs.length} eggs, ${told.most} alive at most, ${events.Leap} leaps, ${events.Hold} took hold (${told.grips} at once), ${told.through} times through a doorway, ${killed} burnt, ${milling} at shut doors; near people ${told.near[1]} on floors, ${told.near[2]} on walls, ${told.near[3]} overhead (at first, in the room: ${Object.values(first).join('/')}); at a runner's heels ${about.toFixed(0)} within 20 studs, half within ${worst.toFixed(0)}; a step takes ${(told.ms / told.steps).toFixed(1)} ms, ${told.slowest.toFixed(0)} at most`
  }
  return { wrong: [...wrong].map(([what, { n, eg, more }]) => [`${what}: ${n} times, first ${eg}`, ...more].join('\n        ')), text: `seed ${seed}, ${rooms} rooms: ${Kind.length} patches in ${took.toFixed(0)} ms; ${text}`, seen: told.seen }
}

if (!isMainThread) parentPort.postMessage(check(workerData))
else {
  const args = process.argv.slice(2).map(Number), list = args.length ? [[args[0], args[1] || 15, args[2] || 0]] : MUSEUMS
  const art = await artList() // paintings on the walls: they are most of what is in the way there
  const done = await Promise.all(list.map(m => new Promise((ok, no) => { const w = new Worker(new URL(import.meta.url), { workerData: [m[0], m[1], m[2], art], execArgv: ['--no-warnings'] }); w.once('message', ok); w.once('error', no) })))
  const wrong = done.flatMap((d, n) => d.wrong.map(w => `${list[n].slice(0, 2).join('/')}: ${w}`))
  console.log(done.map(d => `  ${d.text}`).join('\n'))
  if (wrong.length) { console.log(`WRONG: the swarm\n  ${wrong.join('\n  ')}`); process.exit(1) }
  console.log(`ok: the swarm in ${done.length} museums, ${done.reduce((s, d) => s + d.seen, 0)} looks at a spider`)
}
