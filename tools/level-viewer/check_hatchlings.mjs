// Checks how the Hatchlings are shown: their poses (Shared/HatchlingPose.lua over Machines/SpiderFigure.lua) and the
// viewer's Hatchery (hatchery.mjs), which steps their swarm for the 3D view and the night simulator. What the swarm
// does, and that it goes through nothing, is check_swarm.mjs's.
//     node check_hatchlings.mjs
//   - whole, simple or plainest, on a floor, a wall or a ceiling, it stands on its surface: no part goes into it, its
//     lowest are at it, and it faces the way it goes;
//   - the plainer bodies are where the whole one is, and have as few parts as the settings say;
//   - in the air its legs are spread, on a face drawn in; a dead one ends on its back, its legs drawn in;
//   - the nearest are drawn whole, the next simply, the rest plainest;
//   - the Hatchery sleeps until somebody is about; an egg bursts near them; a spider that is killed is dead; the
//     locked doors reach the swarm; someone hidden is left alone;
//   - a night's Hatchery goes the same at every speed it is played at, unless it runs out of time, and then it keeps up.
import { G, museum } from './make_level.mjs'
import { R, table } from './luau.mjs'
import { createHatchery } from './hatchery.mjs'

const wrong = new Set(), say = (bad, text) => { if (bad) wrong.add(text) }
const pose = G.shared('HatchlingPose'), config = G.shared('HatchlingConfig'), inputs = R.first(pose.get('Inputs')()), num = k => config.get(k)
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]

// How far each corner or side of its parts gets out of the surface, ahead and from its middle.
function measure(detail, phase, since, moving, clock, id, look, size) {
  const input = table(Array(inputs).fill(0)), place = table(Array(12).fill(0)), [x, y, z, ...ways] = look, n = ways.slice(0, 3), f = ways.slice(3)
  pose.get('Fill')(phase, since, moving, clock, id, input)
  pose.get('Place')(...look, place)
  const list = R.first(pose.get('Parts')(detail, input, place, size)).arr, m = { low: Infinity, wide: 0, high: 0, count: list.length, place: place.arr, mid: [0, 0, 0], feet: 0 }, shin = Math.max(...list.map(p => p.get('Shape') === 'Block' ? p.get('Size').arr[1] : 0))
  let sum = 0
  for (const p of list) {
    const [s, at, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => p.get(k).arr), b = cross(r, u), off = at.map((v, k) => v - [x, y, z][k]), up = dot(off, n), axes = [r, u, b]
    // A ball and a rod are as wide every way round; the rest have corners.
    const reach = way => p.get('Shape') === 'Ball' ? Math.hypot(...axes.map((a, k) => dot(a, way) * s[k] / 2)) : p.get('Shape') === 'Rod' ? Math.abs(dot(u, way)) * s[1] / 2 + Math.hypot(dot(r, way) * s[0], dot(b, way) * s[2]) / 2 : axes.reduce((t, a, k) => t + Math.abs(dot(a, way)) * s[k] / 2, 0)
    const flat = off.map((v, k) => v - n[k] * up), bulk = s[0] * s[1] * s[2]
    m.low = Math.min(m.low, up - reach(n)); m.high = Math.max(m.high, up + reach(n)); m.wide = Math.max(m.wide, Math.hypot(...flat))
    m.mid = m.mid.map((v, k) => v + off[k] * bulk); sum += bulk
    if (detail === 1 && s[1] > shin * 0.99 && p.get('Shape') === 'Block') { const foot = off.map((v, k) => v + u[k] * s[1] / 2), h = dot(foot, n); m.feet = Math.max(m.feet, Math.hypot(...foot.map((v, k) => v - n[k] * h))) } // a shin points down at its foot
    say([...at, ...r, ...u, ...s].some(v => !Number.isFinite(v)), `a part of a ${phase} one is nowhere`)
  }
  m.mid = m.mid.map(v => v / sum)
  m.ahead = dot(place.arr.slice(9), f)
  return m
}
const r = Math.SQRT1_2, SURFACES = { floor: [0, 1, 0, 1, 0, 0], wall: [1, 0, 0, 0, 1, 0], 'wall, sideways': [0, 0, -1, 1, 0, 0], ceiling: [0, -1, 0, 0, 0, 1], corner: [r, r, 0, r, -r, 0] }
let low = Infinity, high = -Infinity
for (const [name, ways] of Object.entries(SURFACES)) {
  const look = [30, 9, -12, ...ways]
  for (const size of [num('SizeLeast'), num('SizeMost')]) for (const [phase, moving] of [['Hunt', true], ['Hunt', false], ['Wander', true], ['Circle', true], ['Mill', false], ['Flee', true], ['Burst', true]]) for (let t = 0; t < 2; t += 0.09) {
    const whole = measure(1, phase, t, moving, t, 7, look, size)
    low = Math.min(low, whole.low); high = Math.max(high, whole.low)
    say(whole.low < -0.05, `on a ${name} a ${phase} one goes ${(-whole.low).toFixed(2)} studs into it`)
    say(whole.low > 0.08, `on a ${name} a ${phase} one floats ${whole.low.toFixed(2)} studs off it`)
    say(whole.ahead < 0.999, `on a ${name} it does not face the way it goes`)
    say(dot(cross(whole.place.slice(6, 9), whole.place.slice(9)), whole.place.slice(3, 6)) < 0.999, `on a ${name} it is drawn as in a mirror`)
    for (const detail of [2, 3]) {
      const less = measure(detail, phase, t, moving, t, 7, look, size), off = Math.hypot(...less.mid.map((v, k) => v - whole.mid[k]))
      say(off > 0.12 * size, `body ${detail} is ${off.toFixed(2)} studs from the whole one`)
      say(less.count >= [0, 0, 25, 8][detail], `body ${detail} has ${less.count} parts`)
      say(less.low < -0.05, `on a ${name} body ${detail} goes ${(-less.low).toFixed(2)} studs into it`)
    }
  }
}
const floor = [0, 0, 0, ...SURFACES.floor], stands = measure(1, 'Hunt', 0, false, 0, 1, floor, 1), air = measure(1, 'Leap', 0.3, false, 0, 1, floor, 1), held = measure(1, 'Hold', 0.8, false, 0, 1, floor, 1), dead = measure(1, 'Dead', 4, false, 0, 1, floor, 1)
say(air.feet < 0.8 * stands.feet, `in the air its feet reach ${air.feet.toFixed(2)} studs, standing ${stands.feet.toFixed(2)}`)
say(held.feet > air.feet - 0.1, `on a face its feet reach ${held.feet.toFixed(2)} studs, in the air ${air.feet.toFixed(2)}: not drawn in`)
say(dead.low < -0.06 || dead.low > 0.12, `a dead one lies ${dead.low.toFixed(2)} studs off the floor`)
const [upright, over] = ['Hunt', 'Dead'].map(phase => { const input = table(Array(inputs).fill(0)); pose.get('Fill')(phase, 4, false, 0, 1, input); return input.arr[inputs - 1] })
say(upright !== 0 || Math.abs(over - Math.PI) > 0.02, `it stands turned ${upright}, and lies dead turned ${over}`)
const details = Array.from({ length: 200 }, (_, k) => R.first(pose.get('Detail')(k + 1, k * 0.5, config))), many = d => details.filter(v => v === d).length
say(many(1) !== num('Near') || many(2) !== num('Middle') || details.some((d, k) => k && d < details[k - 1]), `of 200 it draws ${[1, 2, 3].map(many)}`)
say(R.first(pose.get('Detail')(1, num('NearRange') + 1, config)) !== 2, 'one further than NearRange is drawn whole')

// ---------------------------------------------------------------- The viewer's Hatchery
const L = museum(12, 15, []), T = L.tile, made = () => { const h = createHatchery(G.shared, L => ({ ways: G.ways, map: G.luaMap(L) })); h.level(L); return h }
const eggs = L.eggs, door = L.way.find(t => t.room === eggs[0].room && t.door), near = eggs.reduce((a, b) => Math.hypot(a.x - (door.i + 0.5) * T, a.z - (door.j + 0.5) * T) < Math.hypot(b.x - (door.i + 0.5) * T, b.z - (door.j + 0.5) * T) ? a : b)
const start = [(door.i + 0.5) * T, near.y, (door.j + 0.5) * T], person = { at: start }
{
  const h = made()
  h.step(0.05, [undefined, undefined])
  say(h.clock !== 0 || h.eggs.length !== eggs.length || h.eggs.some(e => h.phase(e.state) !== 'Shut'), 'with nobody about it does not sleep')
  for (let t = 0; t < 8; t += 0.05) h.step(0.05, [undefined, person], [])
  say(!h.seen.hatched || h.spiders.length < 5, `near an egg for 8 s: ${h.seen.hatched} burst, ${h.spiders.length} spiders`)
  say(h.eggs.filter(e => h.phase(e.state) !== 'Shut').length !== h.seen.hatched, 'it miscounts the eggs that burst')
  say(h.spiders.some(s => h.look(s).length !== 9 || h.look(s).some(v => !Number.isFinite(v))), 'a spider is nowhere')
  say(!h.spiders.some(s => ['Hunt', 'Circle', 'Leap', 'Hold', 'Drop'].includes(s.get('Phase')) && s.get('Who') === 2), 'none hunts the second in the list, who is there')
  const next = h.eggs.findIndex(e => h.phase(e.state) === 'Shut'), before = h.seen.hatched
  say(!h.hatch(next) || h.hatch(next) || h.phase(h.eggs[next].state) !== 'Hatching' || h.seen.hatched !== before + 1, 'an egg that is told to burst does not, or bursts twice')
  const one = h.spiders.findIndex(s => s.get('Phase') !== 'Dead')
  const victim = h.spiders[one]
  h.kill(one)
  say(victim.get('Phase') !== 'Dead' || h.seen.burnt !== 1, 'one that is killed is not dead')
  h.clear()
  say(h.spiders.length, 'some are left after clear()')
}
{
  // From behind a shut door they get to nobody: all of the Hatchery's openings shut, someone outside.
  const h = made(), room = eggs[0].room, shut = L.openings.flatMap((o, k) => o.a === room || o.b === room ? [k] : []), other = L.openings[shut[0]], out = other.a === room ? other.b : other.a, tile = L.floors.get(out).find(t => t.y !== null && !t.shape), away = { at: [(tile.i + 0.5) * T, tile.y, (tile.j + 0.5) * T] }
  for (let n = 0; n < 6; n++) h.step(0.05, [away], shut), h.hatch(n)
  for (let t = 0; t < 12; t += 0.05) h.step(0.05, [away], shut)
  say(!h.spiders.some(s => s.get('Phase') === 'Mill') || h.spiders.some(s => s.get('Phase') === 'Circle'), `with every door of the Hatchery shut they are ${[...new Set(h.spiders.map(s => s.get('Phase')))]}`)
  for (let t = 0; t < 1; t += 0.05) h.step(0.05, [{ ...away, hidden: true }], [])
  const held = h.seen.held
  for (let t = 0; t < 8; t += 0.05) h.step(0.05, [{ ...away, hidden: true }], [])
  say(h.seen.held !== held || h.spiders.some(s => s.get('Phase') === 'Hunt'), 'they hunt somebody who has hidden')
}
// A night: someone walks in and out again, told every quarter second, drawn at 60 frames a second, 1 to 60 times as fast.
const nights = [1, 4, 20, 60].map(speed => {
  const h = made(), at = t => [undefined, { at: [start[0] + Math.sin(t * 0.7) * 3, start[1], start[2] + Math.cos(t * 0.7) * 3] }]
  let told = 0
  h.follow(0, at(0), [])
  for (let now = 0; now < 15 - 1e-9;) { now = Math.min(15, now + speed / 60); while (told < now) { told += 0.25; h.follow(told, at(told), []) } h.until(now) }
  return { speed, hatched: h.seen.hatched, out: h.spiders.length, clock: h.clock }
})
for (const n of nights) say(n.hatched !== nights[0].hatched || Math.abs(n.out - nights[0].out) > 0.15 * nights[0].out || Math.abs(n.clock - 15) > 0.1, `played ${n.speed} times as fast: ${n.hatched} eggs, ${n.out} spiders after ${n.clock.toFixed(1)} s; at 1: ${nights[0].hatched}, ${nights[0].out}`)
{
  const h = made(), from = performance.now()
  h.follow(0, [person], []); h.until(0.05); h.follow(600, [person], [])
  const start = performance.now()
  h.until(600, 20)
  const took = performance.now() - start
  say(took > 250, `given 20 ms for ten minutes it took ${took.toFixed(0)}`)
  h.follow(600.1, [person], []); const clock = h.clock; h.until(600.1, 20)
  say(!(h.clock > clock), 'after it ran out of time it stands still')
}
if (wrong.size) { console.log(`WRONG: how the Hatchlings are shown\n  ${[...wrong].slice(0, 20).join('\n  ')}`); process.exitCode = 1 } else console.log(`ok: the Hatchlings' poses (${[1, 2, 3].map(d => measure(d, 'Hunt', 0, true, 0, 1, floor, 1).count).join(', ')} parts; feet ${low.toFixed(2)} to ${high.toFixed(2)} studs off their surface) and the viewer's Hatchery (${nights[0].hatched} eggs, ${nights[0].out} spiders after 15 s, the same at ${nights.map(n => n.speed).join(', ')} times the speed)`)
