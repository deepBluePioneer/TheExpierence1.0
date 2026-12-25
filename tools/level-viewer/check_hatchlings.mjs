// Checks the Hatchlings: which eggs the generator gives one (Museum/Eggs.lua, HatchlingMind.Pick), what they do
// (HatchlingMind.lua) and their legs (HatchlingBody.lua, HatchlingConfig.lua).
//     node check_hatchlings.mjs            6 museums of 31 rooms, which all have a Hatchery; about a minute
//     node check_hatchlings.mjs 3 9 31     seeds 3 to 9, of 31 rooms
// In each museum: the right number of eggs hold one, each an egg one may stand over. Then someone stands by such an
// egg, is followed, walks at the Hatchling, leaves the room, comes back, and wakes the others. All the while:
//   - one climbs out only once its egg is open and someone has stood by it, never more than Most at once;
//   - its middle keeps WallKeep from every tile that is not whole floor of its room, so it never leaves;
//   - its body is over every egg it is within reach of, by Clear, flaps open (but in its own egg, climbing out);
//   - a foot that stands is on the floor, on a whole floor tile, FootKeep clear of what stops a walker at every egg
//     (or on the rim of its own egg, while it climbs out), and its leg ends at it: no leg is stretched or cut short;
//   - no foot hangs in the air for long, and nothing is not a number.
// And it does what it should: it follows, it darts off when someone comes near, it stands still alone.
// Then, without a museum: it climbs out after the same time at any frame rate.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { R, table } from './luau.mjs'
import { createRoblox } from './roblox.mjs'

const here = new URL('.', import.meta.url), FILES = ['EggConfig', 'EggFeel', 'HatchlingConfig', 'HatchlingMind', 'HatchlingBody'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const shared = () => { const { load } = createRoblox({ sources: Object.fromEntries(FILES.map(f => [f, fs.readFileSync(new URL(`../../src/${f}`, here), 'utf8')])) }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
const luaEgg = egg => table([], Object.entries(egg).filter(([, v]) => typeof v === 'number'))

// A Hatchery as HatchlingMind wants it, and its Hatchlings in their eggs.
function denOf(mind, body, L, room) {
  const eggs = L.eggs.filter(e => e.room === room), lua = eggs.map(luaEgg)
  const floor = table((L.floors.get(room) || []).map(t => table([], [['i', t.i], ['j', t.j], ['y', t.y ?? undefined], ['shape', t.shape ? true : undefined]])))
  const den = mind.get('Den')(L.tile, floor, table(lua))
  return { den, eggs, lua, minds: eggs.flatMap((egg, k) => egg.holds ? [{ egg, state: mind.get('New')(den, lua[k]), legs: body.get('New')(), events: [], air: Array(6).fill(0) }] : []) }
}

async function check({ seed, rooms }) {
  const { museum } = await import('./make_level.mjs'), file = shared(), config = file('HatchlingConfig'), eggConfig = file('EggConfig'), mind = file('HatchlingMind'), body = file('HatchlingBody')
  const num = k => config.get(k), L = museum(seed, rooms, []), T = L.tile, wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const hatcheries = L.spaces.filter(s => s.name === 'Hatchery')
  say(!hatcheries.length, 'no Hatchery here')
  const told = []
  for (const { name } of hatcheries) {
    const { den, eggs, minds } = denOf(mind, body, L, name), about = den.get('Eggs')
    const whole = new Set((L.floors.get(name) || []).filter(t => t.y !== null && !t.shape).map(t => `${t.i},${t.j}`)), level = eggs[0]?.y
    say((L.floors.get(name) || []).some(t => t.y !== null && !t.shape && t.y !== level), 'its floor is not level')
    // Its middle may be at x, z: no tile within `keep` of it but whole floor.
    const inside = (x, z, keep) => {
      for (let i = Math.floor((x - keep) / T); i <= Math.floor((x + keep) / T); i++) for (let j = Math.floor((z - keep) / T); j <= Math.floor((z + keep) / T); j++) {
        if (!whole.has(`${i},${j}`) && Math.hypot(Math.max(i * T, Math.min(x, (i + 1) * T)) - x, Math.max(j * T, Math.min(z, (j + 1) * T)) - z) < keep) return false
      }
      return true
    }
    const can = eggs.filter(e => inside(e.x, e.z, num('WallKeep'))), want = Math.min(can.length, Math.max(num('Least'), Math.floor(num('Share') * eggs.length + 0.5)))
    say(minds.length !== want, `${minds.length} of its ${eggs.length} eggs hold one, not ${want}`)
    say(minds.some(m => !can.includes(m.egg)), 'one waits in an egg it may not stand over')
    say(minds.some(m => !R.is(mind.get('Inside')(config, den, m.egg.x, m.egg.z))), 'HatchlingMind.Inside says one may not stand over its own egg')
    if (!minds.length) continue

    // Everyone's feet, moved by the script below.
    const dt = 1 / 60, people = [], clock = { t: 0 }
    let most = 0, clipped = 0, sampled = 0, near = Infinity, tight = Infinity
    const frame = () => {
      clock.t += dt
      const who = table(people.map(([x, y, z]) => table([], [['x', x], ['y', y], ['z', z]])))
      for (const m of minds) {
        const was = m.state.get('Phase'), event = R.first(mind.get('Step')(config, eggConfig, den, m.state, who, dt)), phase = m.state.get('Phase')
        if (event) m.events.push([event, clock.t])
        if (was === 'Inside' && phase !== 'Inside') {
          say(m.state.get('Feel').get('Open') < 1, `one climbs out of an egg that is not open (seed ${seed})`)
          say(!people.some(p => Math.hypot(p[0] - m.egg.x, p[1] - m.egg.y, p[2] - m.egg.z) <= num('HatchRange') + 1e-6), 'one climbs out with nobody by its egg')
        }
        if (phase === 'Inside') continue
        body.get('Step')(config, m.legs, m.state, about, dt)
        const parts = body.get('Parts')(config, m.legs, m.state).arr, [x, y, z] = ['X', 'Y', 'Z'].map(k => m.state.get(k)), half = num('Head') / 2, hatching = phase === 'Hatching'
        say(![x, y, z, m.state.get('Face')].every(Number.isFinite), 'where it is is not a number')
        say(!inside(x, z, num('WallKeep') - 0.01), `its middle is within ${num('WallKeep')} studs of a wall at ${x.toFixed(1)}, ${z.toFixed(1)}`)
        for (const egg of eggs) {
          if (hatching && egg === m.egg) continue
          const far = Math.hypot(x - egg.x, z - egg.z)
          if (far < egg.reach + half) { const over = y - half - (egg.y + egg.high); tight = Math.min(tight, over); say(over < num('Clear') - 0.02, `its body is ${over.toFixed(2)} studs over the egg on ${egg.tile}, not ${num('Clear')}`) }
        }
        say(parts.length !== 15, `it has ${parts.length} parts`)
        const feet = m.legs.get('Feet').arr
        feet.forEach((foot, k) => {
          const at = ['X', 'Y', 'Z'].map(n => foot.get(n)), stands = foot.get('T') < 0, on = foot.get('On')
          say(!at.every(Number.isFinite), 'a foot is not at a number')
          m.air[k] = stands ? 0 : m.air[k] + dt
          say(m.air[k] > 1, 'a foot hangs in the air for over a second')
          if (!stands || on === 'tuck') return
          const lower = parts.find(p => p.get('Name') === `Lower${k + 1}`), tip = lower && [0, 1, 2].map(n => lower.get('At').arr[n] + lower.get('Up').arr[n] * lower.get('Size').arr[1] / 2)
          const gap = tip ? Math.hypot(...tip.map((v, n) => v - at[n])) : Infinity
          say(gap > 0.02, `leg ${k + 1} ends ${gap.toFixed(2)} studs from its foot (${phase}, seed ${seed})`)
          if (on === 'rim') { say(!hatching, 'a foot stands on the rim of an egg after it has climbed out'); return }
          say(Math.abs(at[1] - level) > 1e-6, `a foot stands ${(at[1] - level).toFixed(2)} studs over the floor`)
          say(!whole.has(`${Math.floor(at[0] / T)},${Math.floor(at[2] / T)}`), `a foot stands off the room's floor at ${at[0].toFixed(1)}, ${at[2].toFixed(1)}`)
          for (const egg of eggs) { const clear = Math.hypot(at[0] - egg.x, at[2] - egg.z) - egg.solid; near = Math.min(near, clear); say(clear < num('FootKeep') - 0.01, `a foot stands ${clear.toFixed(2)} studs from the egg on ${egg.tile}`) }
        })
        // How much of its legs is inside what stops a walker at an egg: measured, not a rule.
        for (const part of parts) if (part.get('Shape') === 'Rod' && !hatching) for (let n = 0; n <= 4; n++) {
          const p = [0, 1, 2].map(k => part.get('At').arr[k] + part.get('Up').arr[k] * part.get('Size').arr[1] * (n / 4 - 0.5))
          sampled++
          if (eggs.some(egg => Math.hypot(p[0] - egg.x, p[2] - egg.z) < egg.solid * 0.85 && p[1] < egg.y + egg.high * 0.75)) clipped++
        }
      }
      const out = minds.filter(m => m.state.get('Phase') !== 'Inside')
      most = Math.max(most, out.length)
      say(out.length > num('Most'), `${out.length} are out at once`)
      say(R.first(mind.get('Out')(den)) !== out.length, 'HatchlingMind.Out miscounts')
    }
    const run = (seconds, move) => { for (let t = 0; t < seconds; t += dt) { move?.(t); frame() } }
    const at = m => ['X', 'Y', 'Z'].map(k => m.state.get(k)), far = m => Math.hypot(people[0][0] - m.state.get('X'), people[0][2] - m.state.get('Z'))

    // Someone stands 4 studs from the first one's egg, towards the middle of the room.
    const [first] = minds, mid = [eggs.reduce((a, e) => a + e.x, 0) / eggs.length, eggs.reduce((a, e) => a + e.z, 0) / eggs.length]
    const beside = (egg, by) => { const d = Math.hypot(mid[0] - egg.x, mid[1] - egg.z) || 1; return [egg.x + (mid[0] - egg.x) / d * by, level, egg.z + (mid[1] - egg.z) / d * by] }
    const opens = egg => egg.own * eggConfig.get('Wave') + eggConfig.get('ShiverTime') + eggConfig.get('OpenTime')
    run(1) // nobody: nothing
    say(minds.some(m => m.state.get('Phase') !== 'Inside'), 'one is out before anyone came')
    people.push(beside(first.egg, 4))
    const came = clock.t
    run(opens(first.egg) + num('HatchWait') + num('HatchTime') + 1)
    const [hatch, out] = first.events
    say(hatch?.[0] !== 'Hatch' || out?.[0] !== 'Out', `it goes ${first.events.map(e => e[0]).slice(0, 3)}, not Hatch, Out`)
    say(Math.abs(hatch?.[1] - came - opens(first.egg) - num('HatchWait')) > 0.1, `it starts out ${(hatch?.[1] - came).toFixed(2)} s after someone comes, not ${(opens(first.egg) + num('HatchWait')).toFixed(2)}`)
    say(Math.abs(out?.[1] - hatch?.[1] - num('HatchTime')) > 0.1, `it takes ${(out?.[1] - hatch?.[1]).toFixed(2)} s to climb out, not ${num('HatchTime')}`)
    // They stand there: it gets away from them, then keeps its distance.
    run(8)
    const stood = far(first)
    say(stood < num('Scare') - 0.01, `with someone standing still it stays ${stood.toFixed(1)} studs from them, nearer than Scare`)
    say(stood > num('Follow') + num('Slack') + 0.5, `with someone standing still it stays ${stood.toFixed(1)} studs from them, further than it follows at`)
    // They walk at it, 10 studs a second, for 6 seconds: it darts off.
    const darts = first.events.filter(e => e[0] === 'Dart').length
    let touched = Infinity
    run(6, () => { const [x, , z] = at(first), d = far(first) || 1; people[0][0] += (x - people[0][0]) / d * 10 * dt; people[0][2] += (z - people[0][2]) / d * 10 * dt; touched = Math.min(touched, far(first)) })
    say(first.events.filter(e => e[0] === 'Dart').length === darts, 'walked at, it never darts off')
    // They leave the room: it stands where it is.
    people.length = 0
    run(1.5)
    const left = at(first)
    run(3)
    say(Math.hypot(...at(first).map((v, k) => v - left[k])) > 0.05, 'alone, it does not stand still')
    // They come back, 13 studs from it: it comes to them, and stops at its distance.
    const back = at(first), home = Math.hypot(mid[0] - back[0], mid[1] - back[2]) || 1
    people.push([back[0] + (mid[0] - back[0]) / home * 13, level, back[2] + (mid[1] - back[2]) / home * 13])
    run(8)
    const followed = far(first)
    say(followed > num('Follow') + num('Slack') + 0.5 || followed < num('Scare'), `it follows at ${followed.toFixed(1)} studs, not about ${num('Follow')}`)
    // They stand by each of the others in turn: no more than Most come out.
    for (const m of minds.slice(1)) {
      people[0] = beside(m.egg, 3)
      run(opens(m.egg) + num('HatchWait') + num('HatchTime') + 2)
      const others = minds.filter(o => o !== m && o.state.get('Phase') !== 'Inside').length
      say(others < num('Most') && m.state.get('Phase') === 'Inside', 'one stays in its egg though fewer than Most are out')
    }
    say(most !== Math.min(minds.length, num('Most')), `${most} came out, not ${Math.min(minds.length, num('Most'))}`)
    // Two that are out keep apart, once they have had time to.
    people[0] = [mid[0], level, mid[1]]
    run(6)
    const outs = minds.filter(m => m.state.get('Phase') !== 'Inside')
    for (const a of outs) for (const b of outs) if (a !== b) { const gap = Math.hypot(a.state.get('X') - b.state.get('X'), a.state.get('Z') - b.state.get('Z')); say(gap < num('Apart') - 0.05, `two stand ${gap.toFixed(1)} studs from each other`) }
    told.push(`${minds.length} of ${eggs.length} eggs hold one, ${most} came out; nearest someone walking at it got: ${touched.toFixed(1)} studs; a foot's least gap to an egg ${near.toFixed(2)}, the body's least over one ${tight.toFixed(2)}; ${(100 * clipped / Math.max(1, sampled)).toFixed(1)}% of its legs inside an egg`)
  }
  return { wrong, text: told.join('; ') }
}

// Climbing out, without a museum: one egg in a wide room, someone beside it.
function timing() {
  const file = shared(), config = file('HatchlingConfig'), eggConfig = file('EggConfig'), mind = file('HatchlingMind'), body = file('HatchlingBody'), num = k => config.get(k), wrong = [], say = (bad, text) => { if (bad) wrong.push(text) }
  const egg = { x: 42, y: 0, z: 42, size: 1, own: 0.5, reach: 1.8, high: 3.1, solid: 1.15 }
  const run = fps => {
    const floor = table(Array.from({ length: 400 }, (_, n) => table([], [['i', n % 20], ['j', Math.floor(n / 20)], ['y', 0]]))), den = mind.get('Den')(4, floor, table([luaEgg(egg)]))
    const state = mind.get('New')(den, den.get('Eggs').arr[0]), legs = body.get('New')(), who = table([table([], [['x', 46], ['y', 0], ['z', 42]])]), dt = 1 / fps, events = []
    let top = 0
    for (let t = 0; t < 20; t += dt) {
      const event = R.first(mind.get('Step')(config, eggConfig, den, state, who, dt))
      if (event) events.push([event, t])
      body.get('Step')(config, legs, state, den.get('Eggs'), dt)
      if (state.get('Phase') === 'Hatching') top = Math.max(top, ...legs.get('Feet').arr.map(f => f.get('Y')))
    }
    return { events, top }
  }
  const want = 0.5 * eggConfig.get('Wave') + eggConfig.get('ShiverTime') + eggConfig.get('OpenTime') + num('HatchWait')
  for (const fps of [30, 60, 144]) {
    const { events, top } = run(fps), [hatch, out] = events
    say(hatch?.[0] !== 'Hatch' || out?.[0] !== 'Out', `at ${fps} fps it goes ${events.map(e => e[0]).slice(0, 3)}`)
    say(Math.abs(hatch?.[1] - want) > 0.1, `at ${fps} fps it starts out after ${hatch?.[1].toFixed(2)} s, not ${want.toFixed(2)}`)
    say(Math.abs(out?.[1] - hatch?.[1] - num('HatchTime')) > 0.1, `at ${fps} fps it takes ${(out?.[1] - hatch?.[1]).toFixed(2)} s to climb out, not ${num('HatchTime')}`)
    say(top < egg.high * 0.6, `at ${fps} fps no foot hooks the rim of its egg as it climbs out`)
  }
  return { wrong, text: `out of its egg ${want.toFixed(1)} s after someone comes to stand by it, free ${num('HatchTime')} s later` }
}

if (isMainThread) {
  const [from = 1, to = 6, rooms = 31] = process.argv.slice(2).map(Number), started = performance.now()
  const jobs = Array.from({ length: to - from + 1 }, (_, k) => ({ name: `seed ${from + k}, ${rooms} rooms`, seed: from + k, rooms }))
  let bad = 0
  const told = (name, { wrong, text }) => { if (wrong.length) bad++; console.log(`${wrong.length ? 'WRONG' : 'ok   '} ${name}: ${text}${[...new Set(wrong)].slice(0, 8).map(w => `\n        ${w}`).join('')}`) }
  told('climbing out', timing())
  await Promise.all(Array.from({ length: +process.env.CHECK_WORKERS || 6 }, async () => {
    for (let job; job = jobs.shift();) try { told(job.name, await new Promise((done, fail) => new Worker(new URL(import.meta.url), { workerData: job }).on('message', done).on('error', fail))) } catch (e) { bad++; console.log(`WRONG ${job.name}: ${e.stack}`) }
  }))
  console.log(bad ? `${bad} wrong` : 'the Hatchlings hatch, walk and keep their rules', `(${Math.round((performance.now() - started) / 1000)} s)`)
  process.exitCode = bad ? 1 : 0
} else parentPort.postMessage(await check(workerData))
