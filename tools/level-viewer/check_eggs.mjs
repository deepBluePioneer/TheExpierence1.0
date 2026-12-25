// Checks the Hatchery's eggs: where the generator lays them (Museum/Eggs.lua), their shape (EggModel.lua over
// Machines/EggFigure.lua) and how they open (EggFeel.lua, EggConfig.lua).
//     node check_eggs.mjs            6 museums of 31 rooms, which all have a Hatchery; about a minute
//     node check_eggs.mjs 3 9 31     seeds 3 to 9, of 31 rooms
// In each museum: the Hatchery has eggs; each has a tile of open floor to itself, off the ways kept clear between the
// doors and off the tiles along the walls; no egg reaches out of its tile in any of its tapes, leaning or upright
// (measured here from the corners and rims of its parts, not taken from the generator: every egg at its widest and
// highest poses, and a few all through every tape); none stands within a tile of a prop, or on a tile with a standing
// lamp or a floor spotlight; from every doorway one can walk to every other and to every tile along the walls.
// Then the bursting itself: someone comes near and it bursts, once and for all, though they leave at once; the same
// at any frame rate; its petals are out and its lamp lit before its first spider comes, and it stays open.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { Many, table } from './luau.mjs'
import { createRoblox } from './roblox.mjs'

const here = new URL('.', import.meta.url), FILES = ['EggConfig', 'EggModel', 'EggFeel', 'HatchlingConfig', 'Machines/Machine', 'Machines/Figure', 'Machines/EggFigure'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const shared = () => { const { load } = createRoblox({ sources: Object.fromEntries(FILES.map(f => [f, fs.readFileSync(new URL(`../../src/${f}`, here), 'utf8')])) }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
const all = v => v instanceof Many ? v.all : [v]
const luaEgg = egg => table([], Object.entries(egg).filter(([, v]) => typeof v === 'number'))
const TAPES = ['burst', 'sealed', 'open', 'gapes', 'hatch', 'empty', 'close']

// The furthest any point of an egg's parts is from x, z sideways, and the highest over y: a ball's all round, a
// block's corners, a rod's two rims.
function measure(model, egg, input) {
  let reach = 0, high = 0
  for (const part of all(model.get('Parts')(luaEgg(egg), input))[0].arr) {
    const [size, at, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => part.get(k).arr), b = [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]], shape = part.get('Shape'), points = []
    if (shape === 'Block') for (const i of [-1, 1]) for (const j of [-1, 1]) for (const k of [-1, 1]) points.push([i, j, k])
    else if (shape === 'Wedge') for (const i of [-1, 1]) points.push([i, -1, -1], [i, -1, 1], [i, 1, 1])
    else if (shape === 'Rod') for (let n = 0; n < 24; n++) for (const j of [-1, 1]) points.push([Math.cos(n / 12 * Math.PI), j, Math.sin(n / 12 * Math.PI)])
    else for (let n = 0; n < 24; n++) for (let m = 0; m <= 12; m++) { const around = n / 12 * Math.PI, up = (m / 12 - 0.5) * Math.PI; points.push([Math.cos(up) * Math.cos(around), Math.sin(up), Math.cos(up) * Math.sin(around)]) }
    for (const q of points) {
      const p = q.map((v, k) => v * size[k] / 2), w = [0, 1, 2].map(k => at[k] + r[k] * p[0] + u[k] * p[1] + b[k] * p[2])
      reach = Math.max(reach, Math.hypot(w[0] - egg.x, w[2] - egg.z)); high = Math.max(high, w[1] - egg.y)
    }
  }
  return { reach, high }
}
// How many of the ways out through the top of a shut egg meet none of its plates: from its middle and halfway to its
// shell at the rim, every way over level; and from its lamp, every way that clears the rim.
function gaps(model, egg, shape = () => true) {
  const plates = all(model.get('Parts')(luaEgg(egg)))[0].arr.filter(p => ['Block', 'Wedge'].includes(p.get('Shape')) && shape(p.get('Shape'))).map(part => {
    const [size, at, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => part.get(k).arr)
    return { size, at, axes: [r, u, [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]]], wedge: part.get('Shape') === 'Wedge' }
  })
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
  const meets = ({ size, at, axes, wedge }, from, way) => {
    const o = axes.map(a => dot(a, from.map((v, k) => v - at[k]))), d = axes.map(a => dot(a, way)), sides = [0, 1, 2].flatMap(k => [1, -1].map(s => [s * d[k], size[k] / 2 - s * o[k]])) // d t <= room
    if (wedge) sides.push([d[1] / size[1] - d[2] / size[2], o[2] / size[2] - o[1] / size[1]]) // under its slope
    let t0 = 0, t1 = Infinity
    for (const [by, room] of sides) { if (Math.abs(by) < 1e-12) { if (room < 0) return false } else if (by > 0) t1 = Math.min(t1, room / by); else t0 = Math.max(t0, room / by) }
    return t0 <= t1
  }
  const rim = 2.1 * egg.size, spots = [[0, rim, 0, 0.5], ...[0, 1, 2, 3].map(k => [Math.cos(k * 1.6) * 0.45, rim, Math.sin(k * 1.6) * 0.45, 0.5]), [0, 1.2, 0, 46]]
  let open = 0, tried = 0
  for (const [x, y, z, least] of spots) for (let e = least; e < 90; e += 1.5) for (let a = 0.25; a < 360; a += 1.5) {
    const [up, round] = [e * Math.PI / 180, a * Math.PI / 180], way = [Math.cos(up) * Math.cos(round), Math.sin(up), Math.cos(up) * Math.sin(round)]
    tried++
    if (!plates.some(p => meets(p, [x, y, z], way))) open++
  }
  return { open, tried }
}
// Every pose of every tape, a thirtieth of a second apart: its inputs.
function poses(model) {
  const machine = all(model.get('Machine')())[0], list = []
  for (const id of TAPES) {
    const clip = all(machine.get('Clip')(id))[0]
    for (let t = 0; t <= clip.get('Len'); t += 1 / 30) { const input = table(Array(model.get('Inputs')).fill(0)); machine.get('Pose')(id, t, input); list.push(input) }
  }
  return list
}

async function check({ seed, rooms }) {
  const { museum } = await import('./make_level.mjs'), file = shared(), config = file('EggConfig'), model = file('EggModel')
  const L = museum(seed, rooms, []), T = L.tile, wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const hatcheries = L.spaces.filter(s => s.name === 'Hatchery')
  say(!hatcheries.length, 'no Hatchery here')
  // Its widest and highest poses, found on an egg that stands upright.
  const every = poses(model), plain = { x: 0, y: 0, z: 0, size: 1, turn: 0, lean: 0, leanTo: 0 }, sized = every.map(input => measure(model, plain, input))
  const widest = every[sized.reduce((best, m, k) => m.reach > sized[best].reach ? k : best, 0)], highest = every[sized.reduce((best, m, k) => m.high > sized[best].high ? k : best, 0)]
  let most = 0, least = Infinity
  for (const { name } of hatcheries) {
    const eggs = L.eggs.filter(e => e.room === name), kinds = new Map(L.props.filter(p => p.room === name).map(p => [`${p.i},${p.j}`, p.kind]))
    const ways = new Set(L.way.filter(t => t.room === name).map(t => `${t.i},${t.j}`)), taken = new Set(L.examples.filter(p => p.room === name).flatMap(p => p.tiles))
    say(eggs.length < 30, `only ${eggs.length} eggs`)
    say(eggs.length > config.get('Most'), `${eggs.length} eggs: more than Most`)
    const own = new Set()
    eggs.forEach((egg, n) => {
      const [i, j] = egg.tile.split(',').map(Number)
      say(own.has(egg.tile), `two eggs on tile ${egg.tile}`)
      own.add(egg.tile)
      say(kinds.get(egg.tile) !== 'open', `the egg on ${egg.tile} stands on ${kinds.get(egg.tile) || 'no'} floor`)
      say(ways.has(egg.tile), `the egg on ${egg.tile} stands in a way between doors`)
      for (let a = -1; a <= 1; a++) for (let b = -1; b <= 1; b++) say(taken.has(`${i + a},${j + b}`), `the egg on ${egg.tile} is beside a prop`)
      // At its widest and highest; the first few all through every tape.
      const through = n < 3 ? every : [widest, highest], sizes = through.map(input => measure(model, egg, input))
      const reach = Math.max(...sizes.map(m => m.reach)), high = Math.max(...sizes.map(m => m.high))
      say(reach > egg.reach + 0.01, `the egg on ${egg.tile} reaches ${reach.toFixed(2)} studs, not the ${egg.reach.toFixed(2)} the generator says`)
      say(high > egg.high + 0.01, `the egg on ${egg.tile} is ${high.toFixed(2)} studs high, not ${egg.high.toFixed(2)}`)
      const spare = Math.min(egg.x - reach - i * T, (i + 1) * T - egg.x - reach, egg.z - reach - j * T, (j + 1) * T - egg.z - reach)
      say(spare < config.get('Keep') - 0.02, `the egg on ${egg.tile} comes within ${spare.toFixed(2)} studs of the edge of its tile`)
      say(egg.size > config.get('SizeMost') + 1e-6 || egg.size < 0.5, `the egg on ${egg.tile} is of size ${egg.size.toFixed(2)}`)
      most = Math.max(most, reach); least = Math.min(least, spare)
    })
    for (const [what, list, half] of [['standing lamp', L.lights.filter(l => l.room === name && !l.roof), 0.8], ['floor spotlight', L.spots.filter(s => s.room === name && (s.up || s.flood)), 0.5]]) {
      for (const { x, z } of list) for (const i of [Math.floor((x - half) / T), Math.floor((x + half) / T)]) for (const j of [Math.floor((z - half) / T), Math.floor((z + half) / T)]) say(own.has(`${i},${j}`), `an egg shares tile ${i},${j} with a ${what}`)
    }
    // Walking: over the room's floor tiles, cut ones too, that hold neither an egg nor a prop, to the four sides.
    const floor = new Set((L.floors.get(name) || []).filter(t => t.y !== null).map(t => `${t.i},${t.j}`)), free = key => floor.has(key) && !own.has(key) && !taken.has(key)
    const doors = L.way.filter(t => t.room === name && t.door).map(t => `${t.i},${t.j}`), reached = new Set(doors.slice(0, 1))
    for (const at of reached) { const [i, j] = at.split(',').map(Number); for (const next of [`${i + 1},${j}`, `${i - 1},${j}`, `${i},${j + 1}`, `${i},${j - 1}`]) if (free(next)) reached.add(next) }
    say(!doors.length, 'the Hatchery has no doorway')
    say(doors.some(d => !reached.has(d)), `${doors.filter(d => !reached.has(d)).length} of its ${doors.length} doorway tiles cannot be walked to from the first`)
    const walls = [...kinds].filter(([key, kind]) => kind === 'wall' && free(key)).map(([key]) => key), cut = walls.filter(key => !reached.has(key))
    say(cut.length, `${cut.length} of the ${walls.length} tiles along its walls cannot be walked to: ${cut.slice(0, 4).join(' ')}`)
  }
  return { wrong, text: `${L.eggs.length} eggs; the widest reaches ${most.toFixed(2)} studs; the nearest to its tile's edge keeps ${least.toFixed(2)}` }
}

// The bursting, without a museum.
function feel() {
  const file = shared(), config = file('EggConfig'), feel = file('EggFeel'), model = file('EggModel'), num = k => config.get(k), wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const machine = all(model.get('Machine')())[0], len = id => all(machine.get('Clip')(id))[0].get('Len'), fresh = () => all(feel.get('New')())[0]
  const wakes = [1, 2, 3, 4, 5, 6].map(k => all(feel.get('Wakes')(k))[0])
  // Someone comes near at 1 s, and has gone again half a second later.
  const own = 0.5, burst = 1 + own * num('Wave')
  for (const fps of [30, 60, 144]) {
    const state = fresh(), dt = 1 / fps, events = []
    let empty
    for (let t = 0; t < 20; t += dt) {
      const event = all(feel.get('Step')(config, state, own, t >= 1 && t < 1.5 ? num('Range') - 0.1 : num('Range') + 0.1, dt))[0]
      if (event) events.push([event, t])
      if (state.get('Phase') === 'Empty') empty ??= t
    }
    say(events.length !== 1 || events[0][0] !== 'Burst', `at ${fps} fps it goes ${events.map(e => e[0])}, not Burst`)
    say(Math.abs(events[0]?.[1] - burst) > 0.1, `at ${fps} fps it bursts after ${events[0]?.[1].toFixed(2)} s, not ${burst.toFixed(2)}`)
    say(Math.abs(empty - burst - len('burst')) > 0.1, `at ${fps} fps it is empty after ${empty?.toFixed(2)} s, not ${(burst + len('burst')).toFixed(2)}`)
    say(state.get('Phase') !== 'Empty', `at ${fps} fps it ends ${state.get('Phase')}`)
  }
  const alone = fresh()
  for (let t = 0; t < 30; t += 1 / 30) feel.get('Step')(config, alone, 0, num('Range') + 0.1, 1 / 30)
  say(alone.get('Phase') !== 'Asleep' || !all(feel.get('Asleep')(alone))[0], `with nobody within Range it is ${alone.get('Phase')}`)
  // Its pose: asleep it is as at rest, and dark; as its first spider comes its petals are out and its lamp lit; after, open.
  const input = table(Array(model.get('Inputs')).fill(0)), rest = all(model.get('Rest')())[0].arr, plain = { x: 0, y: 0, z: 0, size: 1, turn: 0, lean: 0, leanTo: 0 }
  const dark = all(feel.get('Pose')(config, fresh(), input))[0], shut = measure(model, plain, input)
  say(dark !== 0 || input.arr.some((v, k) => Math.abs(v - rest[k]) > 1e-9), 'a sleeping egg is not at rest and dark')
  const through = gaps(model, plain)
  say(through.open, `shut, ${through.open} of ${through.tried} ways out through its top meet no petal: there are gaps`)
  say(!gaps(model, plain, s => s === 'Block').open, 'without the wedges of its petals no gap is found: the check for gaps is blind')
  const at = since => { const state = fresh(); feel.get('Hatched')(state, since); const lit = all(feel.get('Pose')(config, state, input))[0]; return { phase: state.get('Phase'), lit, ...measure(model, plain, input) } }
  const out = at(wakes[0])
  say(out.phase !== 'Bursting' || !(out.lit > 0.5), `as its first spider comes it is ${out.phase}, its lamp at ${out.lit}`)
  say(out.reach < shut.reach + 0.3, `as its first spider comes it reaches ${out.reach.toFixed(2)} studs, shut ${shut.reach.toFixed(2)}: its petals are not out`)
  const after = at(len('burst') + 30)
  say(after.phase !== 'Empty' || after.lit > 0.5 || after.reach < shut.reach + 0.3, `long after it is ${after.phase}, its lamp at ${after.lit}, reaching ${after.reach.toFixed(2)} studs`)
  say(wakes.some((w, k) => !(w > 0 && w < len('burst')) || (k && w <= wakes[k - 1])), `its spiders get their air at ${wakes} s into "burst"`)
  return { wrong, text: `bursts ${(burst - 1).toFixed(1)} s after someone comes; its spiders come ${wakes.map(w => w.toFixed(2)).join(', ')} s on; empty after ${len('burst').toFixed(1)} s` }
}

if (isMainThread) {
  const [from = 1, to = 6, rooms = 31] = process.argv.slice(2).map(Number), started = performance.now()
  const jobs = Array.from({ length: to - from + 1 }, (_, k) => ({ name: `seed ${from + k}, ${rooms} rooms`, seed: from + k, rooms }))
  let bad = 0
  const told = (name, { wrong, text }) => { if (wrong.length) bad++; console.log(`${wrong.length ? 'WRONG' : 'ok   '} ${name}: ${text}${[...new Set(wrong)].slice(0, 8).map(w => `\n        ${w}`).join('')}`) }
  told('how they open', feel())
  await Promise.all(Array.from({ length: +process.env.CHECK_WORKERS || 6 }, async () => {
    for (let job; job = jobs.shift();) try { told(job.name, await new Promise((done, fail) => new Worker(new URL(import.meta.url), { workerData: job }).on('message', done).on('error', fail))) } catch (e) { bad++; console.log(`WRONG ${job.name}: ${e.stack}`) }
  }))
  console.log(bad ? `${bad} wrong` : 'the eggs are laid and burst as they should', `(${Math.round((performance.now() - started) / 1000)} s)`)
  process.exitCode = bad ? 1 : 0
} else parentPort.postMessage(await check(workerData))
