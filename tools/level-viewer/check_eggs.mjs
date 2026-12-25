// Checks the Hatchery's eggs: where the generator lays them (Museum/Eggs.lua), their shape (EggModel.lua) and how
// they open (EggFeel.lua, EggConfig.lua).
//     node check_eggs.mjs            6 museums of 31 rooms, which all have a Hatchery; about a minute
//     node check_eggs.mjs 3 9 31     seeds 3 to 9, of 31 rooms
// In each museum: the Hatchery has eggs; each has a tile of open floor to itself, off the ways kept clear between the
// doors and off the tiles along the walls; no egg reaches out of its tile fully open, leaning or shivering (measured
// here from its parts, not taken from the generator); none stands within a tile of a prop, or on a tile with a standing
// lamp or a floor spotlight; and from every doorway one can walk to every other and to every tile along the walls.
// Then the opening itself: it wakes, shivers, opens, stays, closes and opens again, the same at any frame rate.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { Many, table } from './luau.mjs'
import { createRoblox } from './roblox.mjs'

const here = new URL('.', import.meta.url), FILES = ['EggConfig', 'EggModel', 'EggFeel'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const shared = () => { const { load } = createRoblox({ sources: Object.fromEntries(FILES.map(f => [f, fs.readFileSync(new URL(`../../src/${f}`, here), 'utf8')])) }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
const all = v => v instanceof Many ? v.all : [v]

// The furthest any point of an egg's parts is from x, z sideways, and the highest over y: from points all over each part.
function measure(model, config, egg, flaps, swayX = 0, swayZ = 0) {
  let reach = 0, high = 0
  for (const part of all(model.get('Parts')(config, table([], Object.entries(egg).filter(([, v]) => typeof v === 'number')), flaps && table(flaps), swayX, swayZ))[0].arr) {
    const [size, at, r, u] = ['Size', 'At', 'Right', 'Up'].map(k => part.get(k).arr), b = [r[1] * u[2] - r[2] * u[1], r[2] * u[0] - r[0] * u[2], r[0] * u[1] - r[1] * u[0]]
    for (let n = 0; n < 24; n++) for (let m = 0; m <= 12; m++) {
      const around = n / 24 * 2 * Math.PI, up = (m / 12 - 0.5) * Math.PI, p = [Math.cos(up) * Math.cos(around), Math.sin(up), Math.cos(up) * Math.sin(around)].map((v, k) => v * size[k] / 2)
      const w = [0, 1, 2].map(k => at[k] + r[k] * p[0] + u[k] * p[1] + b[k] * p[2])
      reach = Math.max(reach, Math.hypot(w[0] - egg.x, w[2] - egg.z)); high = Math.max(high, w[1] - egg.y)
    }
  }
  return { reach, high }
}

async function check({ seed, rooms }) {
  const { museum } = await import('./make_level.mjs'), file = shared(), config = file('EggConfig'), model = file('EggModel')
  const L = museum(seed, rooms, []), T = L.tile, wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const hatcheries = L.spaces.filter(s => s.name === 'Hatchery')
  say(!hatcheries.length, 'no Hatchery here')
  let most = 0, least = Infinity
  for (const { name } of hatcheries) {
    const eggs = L.eggs.filter(e => e.room === name), kinds = new Map(L.props.filter(p => p.room === name).map(p => [`${p.i},${p.j}`, p.kind]))
    const ways = new Set(L.way.filter(t => t.room === name).map(t => `${t.i},${t.j}`)), taken = new Set(L.examples.filter(p => p.room === name).flatMap(p => p.tiles))
    say(eggs.length < 30, `only ${eggs.length} eggs`)
    say(eggs.length > config.get('Most'), `${eggs.length} eggs: more than Most`)
    const own = new Set()
    for (const egg of eggs) {
      const [i, j] = egg.tile.split(',').map(Number)
      say(own.has(egg.tile), `two eggs on tile ${egg.tile}`)
      own.add(egg.tile)
      say(kinds.get(egg.tile) !== 'open', `the egg on ${egg.tile} stands on ${kinds.get(egg.tile) || 'no'} floor`)
      say(ways.has(egg.tile), `the egg on ${egg.tile} stands in a way between doors`)
      for (let a = -1; a <= 1; a++) for (let b = -1; b <= 1; b++) say(taken.has(`${i + a},${j + b}`), `the egg on ${egg.tile} is beside a prop`)
      // Fully open, and shut but rocked over as far as it shivers, towards where it leans.
      const rock = config.get('Shiver') * Math.PI / 180, open = measure(model, config, egg, [1, 1, 1, 1]), shut = measure(model, config, egg, undefined, rock * Math.cos(egg.leanTo), rock * Math.sin(egg.leanTo))
      const reach = Math.max(open.reach, shut.reach), high = Math.max(open.high, shut.high)
      say(reach > egg.reach + 0.01, `the egg on ${egg.tile} reaches ${reach.toFixed(2)} studs, not the ${egg.reach.toFixed(2)} the generator says`)
      say(high > egg.high + 0.01, `the egg on ${egg.tile} is ${high.toFixed(2)} studs high, not ${egg.high.toFixed(2)}`)
      const spare = Math.min(egg.x - reach - i * T, (i + 1) * T - egg.x - reach, egg.z - reach - j * T, (j + 1) * T - egg.z - reach)
      say(spare < config.get('Keep') - 0.02, `the egg on ${egg.tile} comes within ${spare.toFixed(2)} studs of the edge of its tile`)
      most = Math.max(most, reach); least = Math.min(least, spare)
    }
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

// The opening, without a museum.
function feel() {
  const file = shared(), config = file('EggConfig'), feel = file('EggFeel'), num = k => config.get(k), wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const run = fps => { // someone comes near at 1 s, and goes at 12 s
    const state = all(feel.get('New')())[0], dt = 1 / fps, events = []
    let opened, closed
    for (let t = 0; t < 40; t += dt) {
      const event = all(feel.get('Step')(config, state, 0.5, t >= 1 && t < 12 ? 5 : 100, dt))[0]
      if (event) events.push([event, t])
      if (opened === undefined && state.get('Open') >= 1) opened = t
      if (opened !== undefined && closed === undefined && state.get('Open') <= 0) closed = t
    }
    return { events, opened, closed, phase: state.get('Phase') }
  }
  const want = { opened: 1 + 0.5 * num('Wave') + num('ShiverTime') + num('OpenTime'), closed: 12 + num('Linger') + num('CloseTime') }
  for (const fps of [30, 60, 144]) {
    const { events, opened, closed, phase } = run(fps)
    say(events.map(e => e[0]).join() !== 'Wake,Open,Close', `at ${fps} fps it goes ${events.map(e => e[0])}, not Wake, Open, Close`)
    say(Math.abs(opened - want.opened) > 0.1, `at ${fps} fps it is open after ${opened?.toFixed(2)} s, not ${want.opened.toFixed(2)}`)
    say(Math.abs(closed - want.closed) > 0.1, `at ${fps} fps it is shut after ${closed?.toFixed(2)} s, not ${want.closed.toFixed(2)}`)
    say(phase !== 'Asleep', `at ${fps} fps it ends ${phase}`)
  }
  // Come back while it closes: it opens again from where it is, without shivering.
  const state = all(feel.get('New')())[0], dt = 1 / 60, seen = []
  let low = 1
  for (let t = 0; t < 30; t += dt) {
    const away = t > 8 && t < 8 + num('Linger') + num('CloseTime') / 2, event = all(feel.get('Step')(config, state, 0, away ? 100 : 5, dt))[0]
    if (event) seen.push(event)
    if (t > 8) low = Math.min(low, state.get('Open'))
  }
  say(seen.join() !== 'Wake,Open,Close,Open', `coming back while it closes goes ${seen}`)
  say(Math.abs(low - 0.5) > 0.05 || state.get('Open') < 1, `coming back half way, it had closed to ${low.toFixed(2)} and ends at ${state.get('Open').toFixed(2)}`)
  // Its pose: shut flaps at 0, open at 1, in turn; no glow while shut.
  const [shut, , , dark] = all(feel.get('Pose')(config, all(feel.get('New')())[0], 0.3, 2)), [flaps, , , lit] = all(feel.get('Pose')(config, state, 0.3, 2))
  say(shut.arr.some(v => v !== 0) || dark !== 0, 'a sleeping egg is not shut and dark')
  say(flaps.arr.some(v => Math.abs(v - 1) > 1e-6) || !(lit > 0), 'an open egg is not open and lit')
  return { wrong, text: `open ${want.opened.toFixed(1)} s after someone comes, shut ${(want.closed - 12).toFixed(1)} s after they go` }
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
  console.log(bad ? `${bad} wrong` : 'the eggs are laid and open as they should', `(${Math.round((performance.now() - started) / 1000)} s)`)
  process.exitCode = bad ? 1 : 0
} else parentPort.postMessage(await check(workerData))
