// Checks what the Theater's cast do (Shared/CastMind.lua over Museum/WalkMap.lua), as cast.mjs runs them.
//     node check_cast.mjs                  four museums
//     node check_cast.mjs 35 10            one: its seed, and how many rooms
// In each museum:
//   - every room but the Elevator can be walked to from the stage;
//   - all of them patrolling at once go through no wall, prop, lamp, sign or shut door, stay on the floor, never go
//     faster than Run, and come to different rooms;
//   - somebody in front of the stage switches them on; nobody there, and they go off again;
//   - none sets off before Grace, and never more than Roaming at once;
//   - one that sets off finds and hits somebody who stands still, not somebody hidden, and somebody who runs away is not hit;
//   - fire stops one, and it goes on afterwards;
//   - it comes out the same at 30 and 144 frames a second.
import fs from 'node:fs'
import { G, museum } from './make_level.mjs'
import { things } from './things.mjs'
import { createRoblox } from './roblox.mjs'
import { CAST_FILES, createCast } from './cast.mjs'

const MUSEUMS = [[35, 10], [7, 30], [21, 30], [3, 12]]
const SIDE = 1.2, LOW = 1.2, HIGH = 7.5 // studs: of the body that may be in nothing (WalkMap's is wider)
const given = process.argv.slice(2).map(Number), sources = Object.fromEntries(CAST_FILES.map(f => [f, fs.readFileSync(new URL(`../../src/${f}`, import.meta.url), 'utf8')]))
const { load } = createRoblox({ sources }), shared = name => load(`ReplicatedStorage/Shared/${name}.lua`)
let bad = 0

for (const [seed, rooms] of given.length ? [given] : MUSEUMS) {
  const L = museum(seed, rooms), T = L.tile, wrong = new Map(), say = (so, what, eg) => { if (so) return; const w = wrong.get(what); if (w) w.n++; else wrong.set(what, { n: 1, eg }) }
  if (!L.cast?.length) { console.log(`seed ${seed}, ${rooms} rooms: no Theater, so nobody to check`); if (given.length) bad++; continue }
  const from = performance.now(), map = G.luaMap(L), walk = G.walkMap(L, map), took = performance.now() - from, ways = { ways: G.ways, map, walks: G.walks, walk }
  const make = () => { const cast = createCast(shared, () => ways); cast.level(L); return cast }
  const get = m => ({ x: m.get('X'), y: m.get('Y'), z: m.get('Z'), state: m.get('State'), name: m.get('Name') })
  const X = walk.get('X').arr, Y = walk.get('Y').arr, Z = walk.get('Z').arr, Piece = walk.get('Piece').arr, Walks = walk.get('Walks').arr

  // ---- every room, on one piece of floor with the Theater
  const goals = walk.get('Rooms').arr.map(r => ({ name: r.get('Name'), piece: Piece[r.get('Node') - 1] })), home = goals.find(g => g.name === 'Theater')?.piece
  const cut = L.spaces.filter(s => s.kind === 'Room' && s.name !== 'Elevator' && goals.find(g => g.name === s.name)?.piece !== home).map(s => s.name)
  say(!cut.length, 'a room they can\'t walk to', cut.join())

  // ---- what they may not be in: walls and all that stands or hangs
  const cells = new Map(), put = o => { const r = Math.hypot(o.hu, o.hv) + SIDE; for (let i = Math.floor((o.x - r) / 8); i <= (o.x + r) / 8; i++) for (let j = Math.floor((o.z - r) / 8); j <= (o.z + r) / 8; j++) { const k = `${i},${j}`; (cells.get(k) || cells.set(k, []).get(k)).push(o) } }
  for (const e of L.walls.edges.values()) if (!e.door) put({ kind: 'wall', id: e.key, x: (e.i + (e.axis === 'x' ? 0.5 : 0)) * T, z: (e.j + (e.axis === 'x' ? 0 : 0.5)) * T, u: e.axis === 'x' ? [1, 0] : [0, 1], hu: T / 2, hv: 0.5, y0: -Infinity, y1: Infinity })
  for (const o of things(L)) if (!/^(doorway|door|sheet|alcove|window|cast|figure)$/.test(o.kind) && !o.kind.startsWith('trim:') && o.id !== 'stage' && o.id !== 'wall') put(o)
  const inside = (x, y, z) => (cells.get(`${Math.floor(x / 8)},${Math.floor(z / 8)}`) || []).find(o => { const dx = x - o.x, dz = z - o.z; return y + LOW < o.y1 && y + HIGH > o.y0 && Math.max(0, Math.abs(dx * o.u[0] + dz * o.u[1]) - o.hu) ** 2 + Math.max(0, Math.abs(dz * o.u[0] - dx * o.u[1]) - o.hv) ** 2 < SIDE ** 2 - 1e-6 })
  const crossed = (a, b) => L.openings.findIndex(({ axis, line, s0, s1 }) => { const [n, s] = axis === 'x' ? ['z', 'x'] : ['x', 'z'], l = line * T; return (a[n] - l) * (b[n] - l) < 0 && a[s] >= s0 * T && a[s] <= s1 * T })

  // ---- all three about at once, half of the doors shut halfway through
  {
    const cast = make(), run = cast.mind.get('Run'), seen = new Set()
    cast.order('Patrol')
    let was = cast.members.map(get), shut = []
    const MINUTES = given.length ? 4 : 3
    for (let k = 0; k < MINUTES * 60 * 20; k++) {
      if (k === MINUTES * 600) shut = L.openings.map((_, n) => n).filter(n => n % 2)
      cast.step(0.05, [], shut)
      const now = cast.members.map(get)
      now.forEach((m, n) => {
        const w = was[n], far = Math.hypot(m.x - w.x, m.z - w.z), c = L.cast[n], off = Math.hypot(m.x - c.x, m.z - c.z), eg = `${m.name} at ${m.x.toFixed(1)}, ${m.y.toFixed(1)}, ${m.z.toFixed(1)}`
        say(far <= run * 0.05 * 1.02 + 1e-6, 'faster than Run', eg)
        const through = far > 0 ? crossed(w, m) : -1
        if (k > MINUTES * 600 + 1) say(!shut.includes(through), 'through a shut door', eg)
        const s = L.spaces.find(s => m.x >= s.box[0] * T && m.x < s.box[1] * T && m.z >= s.box[2] * T && m.z < s.box[3] * T)
        if (s) seen.add(s.name)
        if (off < c.edge + 6) return // on the stage, or stepping off it
        const o = inside(m.x, m.y, m.z)
        say(!o, `in a ${o?.kind}`, `${eg}: ${o?.id}`)
        let floor = Infinity
        for (let p = 0; p < X.length; p++) if (Walks[p] && Math.abs(X[p] - m.x) < 4 && Math.abs(Z[p] - m.z) < 4) floor = Math.min(floor, Math.abs(Y[p] - m.y))
        if (k % 10 === 0) say(floor < 2.5, 'off the floor', `${eg}: ${floor.toFixed(1)} studs`)
      })
      was = now
    }
    say(seen.size >= 4, 'they hardly get anywhere', [...seen].join())
  }

  // ---- with somebody about
  const c = L.cast[0], spot = { at: [c.x + c.fx * 22, c.y - 2, c.z + c.fz * 22] }, away = { at: [c.x + 900, 0, c.z] }
  const go = (cast, seconds, people, each) => { for (let k = 0; k < seconds * 20; k++) { cast.step(0.05, typeof people === 'function' ? people(k / 20) : people); each?.(cast.members.map(get), k / 20) } }
  {
    const cast = make(), grace = cast.mind.get('Grace'), most = cast.mind.get('Roaming')
    let first
    go(cast, 5, [spot])
    say(cast.members.every(m => m.get('State') === 'Show'), 'not performing for somebody in front of the stage', cast.members.map(m => m.get('State')).join())
    go(cast, cast.mind.get('OffAfter') + 3, [away])
    say(cast.members.every(m => m.get('State') === 'Off'), 'not off with nobody there', cast.members.map(m => m.get('State')).join())
    go(cast, grace + 60, [spot], (now, t) => { const out = now.filter(m => !['Off', 'Show', 'Stunned'].includes(m.state)); if (out.length) first ??= cast.clock; say(out.length <= most, 'more of them about than Roaming', out.map(m => m.name).join()) })
    say(first >= grace, 'one sets off before Grace, or none ever', String(first))
    say(cast.hits > 0, 'somebody who stands in front of them is never hit')
  }
  {
    const cast = make()
    go(cast, 3, [spot]); cast.one()
    go(cast, 40, [{ ...spot, hidden: true }])
    say(!cast.hits, 'somebody hidden is hit')
  }
  {
    // fire: it stops for Stagger, and then goes on
    const cast = make()
    go(cast, 3, [spot]); cast.order('Patrol', 0); go(cast, 4, [away]); cast.alight.add(0); go(cast, 0.5, [away])
    const a = get(cast.members[0]); go(cast, 1, [away]); const b = get(cast.members[0])
    say(b.state === 'Stunned' && Math.hypot(a.x - b.x, a.z - b.z) < 0.5, 'fire doesn\'t stop it', `${b.state}, ${Math.hypot(a.x - b.x, a.z - b.z).toFixed(1)} studs on`)
    cast.alight.delete(0); go(cast, cast.mind.get('Stagger') + 2, [away])
    say(cast.members[0].get('State') !== 'Stunned', 'stunned for good')
  }
  {
    // somebody who runs along the patches of floor away from it, at a player's 16 studs a second
    const cast = make(), First = walk.get('First').arr, To = walk.get('To').arr
    go(cast, 3, [spot]); cast.order('Hunt', 0)
    let at = 0, near = Infinity
    X.forEach((x, k) => { const d = (x - spot.at[0]) ** 2 + (Z[k] - spot.at[2]) ** 2; if (Walks[k] && d < near) { near = d; at = k } })
    const dist = new Array(X.length).fill(Infinity), line = [at]; dist[at] = 0
    for (const k of line) for (let s = First[k] - 1; s < First[k + 1] - 1; s++) { const to = To[s] - 1; if (dist[to] === Infinity) { dist[to] = dist[k] + 1; line.push(to) } }
    const goal = line.at(-1), back = new Array(X.length).fill(Infinity), q = [goal]; back[goal] = 0
    for (const k of q) for (let s = First[k] - 1; s < First[k + 1] - 1; s++) { const to = To[s] - 1; if (back[to] === Infinity) { back[to] = back[k] + 1; q.push(to) } }
    let k = at, pos = [X[at], Y[at], Z[at]]
    go(cast, 20, () => {
      for (let left = 16 * 0.05; left > 0 && back[k] > 0;) {
        let best = k
        for (let s = First[k] - 1; s < First[k + 1] - 1; s++) if (back[To[s] - 1] < back[best]) best = To[s] - 1
        const d = Math.hypot(X[best] - pos[0], Z[best] - pos[2])
        if (d > left) { pos = [pos[0] + (X[best] - pos[0]) * left / d, Y[best], pos[2] + (Z[best] - pos[2]) * left / d]; break }
        left -= d; k = best; pos = [X[best], Y[best], Z[best]]
      }
      return [{ at: pos }]
    })
    say(!cast.hits, 'somebody who runs away is hit', `${cast.hits} times, ${dist[goal]} patches to run`)
  }
  {
    const told = [30, 144].map(fps => { const cast = make(); for (let k = 0; k < 60 * fps; k++) { if (k === 5 * fps) cast.one(); cast.step(1 / fps, [spot]) } return cast.members.map(get).map(m => `${m.state} ${m.x.toFixed(0)},${m.z.toFixed(0)}`).join(' | ') })
    say(told[0] === told[1], 'not the same at 30 and 144 frames a second', told.join(' against '))
  }
  for (const [what, { n, eg }] of wrong) { bad++; console.log(`WRONG seed ${seed}, ${rooms} rooms: ${what}, ${n} times, e.g. ${eg}`) }
  console.log(`${wrong.size ? 'WRONG' : 'ok'}: the stage's cast in seed ${seed}, ${rooms} rooms: ${goals.length} rooms to walk to, worked out in ${(took / 1000).toFixed(1)} s`)
}
process.exitCode = bad ? 1 : 0
