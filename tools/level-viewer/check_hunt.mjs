// Checks the hunting ball monster (monster/ServerStorage/Components/NavHunt.lua and its parts):
//     node check_hunt.mjs            everything, about a minute
//     node check_hunt.mjs feeler     only the checks with that in their name
// Each check plays a scene with the stand-in player, or watches ten minutes with them walking about.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { createMonster, FILES } from './monster.mjs'
import * as rules from './proving_rules.mjs'
import { V } from './roblox.mjs'

const here = new URL('.', import.meta.url), read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
const TICK = 1 / 60, flat = (a, b) => Math.hypot(a[0] - b[0], a[2] - b[2])
let data, sources, solid
function hunt({ station = 'Start', ...more } = {}) {
  const m = createMonster({ data, sources, behavior: 'Hunt', at: data.stations.find(s => s.name === station).at, limbs: false, seed: 3, ...more })
  m.time = 0
  m.go = () => { m.step(TICK); m.time += TICK }
  m.face = at => { const [x, , z] = m.where(), far = Math.hypot(at[0] - x, at[2] - z); m.brain().set('Look', new V((at[0] - x) / far, 0, (at[2] - z) / far)) }
  m.where = () => m.ball.props.CFrame.Position.all
  // Steps until something is so: true, or false after `most` seconds.
  m.until = (test, most) => { for (const end = m.time + most; m.time < end;) { m.go(); if (test(m.hunt())) return true } return false }
  return m
}
const need = (so, text) => { if (!so) throw Error(text) }
// Senses alone: the ball stands at `at` looking along `look`, the player wherever `move(time)` puts them. Seconds until `test`, or Infinity.
function sense({ at = [0, 5, 0], look = [0, 0, -1], focused = false, player, move = () => player, torch, most = 8, test = c => c.own('Certain') }) {
  const m = hunt({ player: move(0) }), config = m.load('ReplicatedStorage/Shared/HuntConfig.lua').get('For')(), made = m.load('ServerStorage/Components/HuntSenses.lua')
  m.ball.props.CFrame = m.ball.props.CFrame.plus(new V(...at).plus(m.ball.props.CFrame.Position.by(-1)))
  if (torch) m.torch(true)
  const senses = made.get('new')(m.ball, config)
  for (let t = 0; t < most; t += 0.1) {
    for (let k = 0; k < 6; k++) { const p = move(t + k * TICK); m.put(p); m.world.advance(TICK); m.live(TICK) }
    senses.get('Step')(senses, 0.1, new V(...at), new V(...look), focused)
    const [contact] = senses.own('Contacts').entries()
    if (test === HEARD ? senses.own('_noise') : contact && test(contact[1])) return t + 0.1
  }
  return Infinity
}
const HEARD = () => false
const s = t => t === Infinity ? 'never' : `${t.toFixed(1)} s`

const CHECKS = {
  'sight: its cones': () => {
    // Open floor, well clear of the stations' parts, round (-60, 60).
    const at = [-60, 5, 60], see = (x, z, more) => sense({ at, player: [at[0] + x, 0, at[2] + z], ...more })
    const close = see(0, 7.5), ahead = see(0, -30), focused = see(0, -30, { focused: true }), far = see(0, -58), edge = see(18, -10), behind = see(0, 15), out = see(0, -70), lit = see(0, -58, { torch: true })
    need(close < 1, `close behind: ${s(close)}`)
    need(ahead < 2.5 && focused < ahead && far > ahead && far < 4, `ahead ${s(ahead)}, focused ${s(focused)}, far ${s(far)}`)
    need(edge > ahead && edge < 6, `at the edge: ${s(edge)}`)
    need(behind === Infinity && out === Infinity, `15 studs behind: ${s(behind)}, 70 ahead: ${s(out)}`)
    need(lit < far / 2, `with a flashlight: ${s(lit)}, without ${s(far)}`)
    return `30 ahead ${s(ahead)}, looking at it ${s(focused)}, 58 ahead ${s(far)}, with a flashlight ${s(lit)}, at the edge ${s(edge)}, close behind ${s(close)}, 15 behind never`
  },
  'sight: above and below': () => {
    // Someone 30 studs ahead, at different heights, seen from open floor.
    const at = [-60, 5, 60], tilt = a => [0, Math.sin(a), -Math.cos(a)]
    const see = (y, look, z = -30) => sense({ at, look, player: [at[0], y, at[2] + z] })
    const level = see(0, tilt(0)), high = see(22, tilt(0)), up = see(22, tilt(0.6)), over = see(14, tilt(0), -1), under = see(0, tilt(0.9))
    need(level < 2.5 && high === Infinity && up < 3, `level ${s(level)}, 20 above ${s(high)}, looking up ${s(up)}`)
    need(over === Infinity && under === Infinity, `right overhead ${s(over)}, on the floor while it looks up ${s(under)}`)
    // By itself: it looks up and down as it stands and walks, and down while it climbs.
    const m = hunt({ player: undefined, seed: 5, station: 'Corridor' }), offset = rules.stands(data.config)
    let lowest = 1, climbing = 0, least = 1, most = -1, sum = 0
    m.until(h => { const y = m.where()[1]; if (y > offset + 6 && !h.stalk) { climbing++; lowest = Math.min(lowest, h.look[1]) } else { least = Math.min(least, h.look[1]); most = Math.max(most, h.look[1]) } need(Math.abs(Math.hypot(...h.look) - 1) < 1e-6 && Math.abs(h.look[1]) < 0.98, `its look is ${h.look}`); return climbing > 60 && most > 0.1 }, 240)
    need(least < -0.1 && most > 0.1, `it only looks between ${least.toFixed(2)} and ${most.toFixed(2)}`)
    need(climbing && lowest < -0.4, `it climbed for ${(climbing / 60).toFixed(1)} s and looked down ${lowest.toFixed(2)}`)
    return `level ${s(level)}, 20 studs higher only when it looks up (${s(up)}), overhead never; looks down as it climbs`
  },
  'sight: walls, and fading': () => {
    // The back wall of the dead end is at x 124.
    const wall = sense({ at: [112, 5, 0], look: [1, 0, 0], player: [130, 0, 0] })
    need(wall === Infinity, `through a wall: ${s(wall)}`)
    let gone
    const at = [-60, 5, 60], fades = sense({ at, move: t => [-60, 0, t < 3 ? 40 : 90], test: (c, _) => { if (c.own('Certain')) gone = false; else if (gone === false) gone = true; return gone } })
    need(fades > 4 && fades < 6.5, `gone behind it at 3 s, let go at ${s(fades)}`)
    return `not through a wall; certain for ${(fades - 3).toFixed(1)} s after they are gone`
  },
  'touch: certain at once': () => { const t = sense({ at: [-60, 5, 60], player: [-60, 0, 63] }); need(t < 0.2, s(t)); return s(t) },
  'hearing: steps': () => {
    const at = [-60, 5, 60], round = (far, speed) => sense({ at, test: HEARD, move: t => [at[0] + Math.sin(t * speed / far) * 1 + 0, 0, at[2] + far + (Math.floor(t * speed / 3) % 2 ? 3 - t * speed % 3 : t * speed % 3)] })
    const walk = round(15, 16), slow = round(15, 5), still = round(15, 0), far = round(38, 16)
    const wall = sense({ at: [112, 5, 0], test: HEARD, move: t => [131, 0, Math.floor(t * 4) % 2 ? 4 - t * 16 % 4 : t * 16 % 4] }) // 19 off: over half its reach
    need(walk < 4, `walking 15 behind it: ${s(walk)}`)
    need(slow === Infinity && still === Infinity && far === Infinity, `slowly ${s(slow)}, still ${s(still)}, 38 off ${s(far)}`)
    need(wall === Infinity, `19 off behind a wall: ${s(wall)}`)
    return `walking 15 studs behind it ${s(walk)}; slowly, standing still, 38 studs off or behind a wall never`
  },
  'it only knows what it senses': () => {
    for (const file of ['NavHunt', 'HuntSearch', 'NavFeeler']) need(!/GetService\("Players"\)|\.Character/.test(read(`ServerStorage/Components/${file}.lua`)), `${file} looks up players itself`)
    let hints = 0, nearest = Infinity, starts = 0
    for (const seed of [11, 12]) {
      const m = hunt({ player: [0, 0, 110], seed }) // in the corridor, standing still
      let job, cause, through = 0
      m.until(h => {
        if (h.stalk?.cause === 'Hint' && cause !== 'Hint') { hints++; nearest = Math.min(nearest, flat(h.stalk.center, m.at())) }
        cause = h.stalk?.cause
        if (h.job === 'Chase' && job !== 'Chase') { starts++; need(h.certain, 'it went after someone it was not certain of') }
const open = up => !rules.cast(solid, m.where(), m.at().map((v, k) => v + (k === 1 ? 3 + up : 0) - m.where()[k]))
        through = h.visible && h.cone !== 'Feeler' && !open(0) && !open(1.5) ? through + 1 : 0
        need(through < 12, `it saw someone through a wall from ${m.where()}`)
        job = h.job
      }, 70)
    }
    need(hints > 0 && nearest >= 11.9, `${hints} hints, the nearest ${nearest.toFixed(1)} studs off`)
    return `hints no nearer than ${nearest.toFixed(0)} studs, never through a wall`
  },
  'chase, lose, search, give up': () => {
    const m = hunt({ player: [0, 0, 32], station: 'Corridor' })
    m.face(m.at())
    need(m.until(h => h.job === 'Chase' || h.job === 'Grab', 12), 'it never went after them')
    // Off behind the pillars and away: put out of its sight, silent.
    m.put([140, 0, -40])
    need(m.until(h => h.stalk?.cause === 'Lost', 15), 'it never searched')
    const passes = new Map(), kinds = new Set()
    const over = m.until(h => { if (h.stalk?.pass) passes.set(h.stalk.pass, h.stalk.radius); if (h.stalk?.spot) kinds.add(h.stalk.spot.kind); return !h.stalk }, 120)
    need(over, 'its search never ended')
    const radii = [...passes.values()]
    need(radii.length >= 2 && radii.every((r, k) => !k || r < radii[k - 1]), `passes of ${radii.join(', ')} studs`)
    need(['Sweep', 'Hint', 'Away'].includes(m.hunt().job) || m.until(h => ['Sweep', 'Hint', 'Away'].includes(h.job), 1), `then ${m.hunt().job}`)
    return `searched ${radii.join(', then ')} studs round where it lost them (${[...kinds].join(', ')}), then ${m.hunt().job.toLowerCase()}`
  },
  'grabs whom it catches': () => {
    const m = hunt({ player: [14, 0, 14] })
    need(m.until(() => m.held(), 20), 'it never had hold of them')
    need(m.until(() => m.health() === 0, 20), 'it let them go')
    need(m.until(h => h.stage === 'Away', 8), 'it stayed over the body')
    need(!Object.keys(m.hunt().unlocked).length, 'it learned from a death')
    return 'holds, tears, and goes away'
  },
  'a noise brings it, but it does not attack': () => {
    const m = hunt({}), at = [40, 1, 20]
    m.until(() => false, 2)
    m.noise(at, 80)
    need(m.until(h => h.stalk?.cause === 'Noise', 1), 'it paid no attention')
    let grabbed = false
    need(m.until(h => { grabbed ||= h.job === 'Chase' || h.job === 'Grab'; return flat(m.where(), at) < 9 }, 15), 'it never got there')
    need(m.until(h => { grabbed ||= h.job === 'Chase' || h.job === 'Grab'; return !h.stalk }, 90), 'it never gave up')
    need(!grabbed, 'it attacked')
    return `there after ${m.time.toFixed(0)} s and a search`
  },
  'the feeler finds': () => {
    // Someone still and silent beside the room's door, outside; it is sent round the corner with an arm.
    const m = hunt({ station: 'Room', player: undefined })
    m.until(() => false, 1)
    const at = [60, 0, -54], self = m.brain()
    m.put(at)
    self.set('_grabReadyAt', 1e9)
    self.get('_stalk')(self, new V(...at), 'Lost', 1)
    self.own('Stalk').own('Spot').set('Kind', 'Feel')
    let felt = false
    const ok = m.until(h => { felt ||= !!h.tip; return h.certain && h.cone === 'Feeler' }, 12)
    need(felt, 'it sent no feeler')
    need(ok, 'it felt nothing')
    const from = m.where()
    need(m.until(h => h.job === 'Chase', 3), `then ${m.hunt().job}`)
    need(flat(from, m.where()) < 1.5, 'it moved with its arm out')
    return 'finds them, pulls in, goes after them'
  },
  'hiding: seen, and not seen': () => {
    const m = hunt({ player: undefined, station: 'Room' }), [cabinet] = m.cabinets.filter(c => c.wall === '7_Room'), stand = cabinet.exit
    // Seen: it is certain of them when they go in.
    m.teleport([stand[0] + cabinet.out[0] * 18, 0, stand[2] + cabinet.out[2] * 18])
    m.put([stand[0], 0, stand[2]])
    m.face(m.at())
    need(m.until(h => h.certain, 8), 'it never saw them')
    m.hide(cabinet)
    need(m.until(h => h.suspect, 1), 'it did not notice where they went')
    need(m.until(() => !m.hidden(), 25), 'it never opened the cabinet')
    // Not seen: it passes by.
    const n = hunt({ player: [stand[0], 0, stand[2]], station: 'Room', seed: 8 })
    n.hide(n.cabinets.find(c => c.wall === '7_Room'))
    n.until(() => false, 1)
    n.noise([stand[0], 1, stand[2]], 80)
    let near = Infinity
    const opened = n.until(h => { near = Math.min(near, flat(n.where(), stand)); return h.suspect || h.certain || !n.hidden() }, 60)
    need(!opened, 'it found someone it had not seen hide')
    need(near < 14, `it only came within ${near.toFixed(0)} studs`)
    return `seen: pried open; not seen: it came within ${near.toFixed(0)} studs and went on`
  },
  'a loud noise brings it back': () => {
    const m = hunt({ player: [-60, 0, 60] })
    m.until(() => false, 1)
    m.brain().own('Director').set('Force', true)
    need(m.until(h => h.stage === 'Away' && h.arrived, 60), 'it never got away')
    const far = flat(m.where(), m.at())
    need(far >= 78, `only ${far.toFixed(0)} studs away`)
    const spot = m.where()
    m.noise([spot[0] + 20, 1, spot[2]], 30)
    need(!m.until(h => h.stage === 'Front', 1), 'a small noise brought it back')
    m.noise([spot[0] + 20, 1, spot[2]], 90)
    need(m.until(h => h.stage === 'Front' && h.stalk, 1), 'it stayed away')
    return `${far.toFixed(0)} studs away; back at once`
  },
  'what it learns': () => {
    const m = hunt({ player: [-60, 0, 60] }), when = {}, learned = () => { for (const k of Object.keys(m.hunt().unlocked)) when[k] ??= m.time }
    for (let k = 0; k < 3; k++) { need(!m.hunt().unlocked.CheckHiding, `it checks cabinets after ${k} times`); m.hide(m.cabinets[0]); m.until(() => false, 1.2); m.unhide(); m.until(() => false, 1.2) }
    need(m.hunt().unlocked.CheckHiding, 'hiding three times taught it nothing')
    const n = hunt({}), minutes = n.hunt().config.get('Unlocks')
    n.until(() => { for (const k of Object.keys(n.hunt().unlocked)) when[k] ??= n.time }, 250)
    need(Math.abs(when.CheckHiding - 240) < 2 && !when.DoubleBack, `by itself: ${JSON.stringify(when)}`)
    for (const [name, minute] of [['DoubleBack', 7], ['CutOff', 10], ['Ambush', 13]]) need(minutes.own(name).own('Minutes') === minute, name)
    return 'to check cabinets, after hiding three times or after 4 minutes'
  },
  'it learns to wait in ambush': () => {
    let count = 0, sprung = 0
    for (const seed of [1, 2, 3, 4, 5, 6]) {
      const m = hunt({ player: [0, 0, 30], seed }), director = m.brain().own('Director')
      m.roam(true)
      m.hunt().unlock('Ambush')
      m.until(() => m.moving(), 12)
      director.own('_config').set('AmbushChance', 1)
      director.set('Force', true)
      if (!m.until(h => h.ambush && h.arrived, 40)) continue
      count++
      const from = m.time
      need(m.until(h => !h.ambush, 40), 'it never left its corner')
      if (m.hunt().stage === 'Front') sprung++
      else need(m.time - from >= 14.5 && m.time - from <= 31, `it waited ${(m.time - from).toFixed(0)} s`)
    }
    need(count >= 2, `it did ${count} of 6 times`)
    return `${count} of 6 times it left, and sprang ${sprung}`
  },
}
// Ten minutes with a player walking about, on each preset.
for (const preset of ['Calm', 'Normal', 'Relentless']) for (const half of [1, 2]) CHECKS[`ten minutes, ${preset} ${half}`] = () => {
  const m = hunt({ player: [60, 0, 20], preset, seed: 20 + half })
  m.roam(true)
  const jobs = {}, body = { deep: 0 }, offset = rules.stands(data.config)
  let full = 0, longest = 0, none = 0, alone = 0, away = 0, visits = 0, chases = 0, deaths = 0, still = 0, stuck = 0, jump = 0, last = m.where(), before = {}, health = 100, stood = last
  while (m.time < 600) {
    m.go()
    const h = m.hunt(), at = m.where(), p = m.at(), alive = m.health() > 0
    jobs[h.job] = (jobs[h.job] || 0) + TICK
    full = h.menace >= 100 && h.stage === 'Front' && alive ? full + TICK : 0; longest = Math.max(longest, full)
    none = p && flat(at, p) > 60 ? none + TICK : 0; alone = Math.max(alone, none)
    if (h.stage === 'Away') { away += TICK; if (before.stage === 'Front') visits++ }
    if (h.job === 'Chase' && before.job !== 'Chase' && before.job !== 'Grab') chases++
    if (!alive && health > 0) deaths++
    if (h.going && flat(at, stood) < 1 && Math.abs(at[1] - stood[1]) < 1) still += TICK; else { still = 0; stood = at }
    if (still > stuck) { stuck = still; body.stuck = `${h.job} at ${at.map(v => v.toFixed(0))} to ${h.goal?.map(v => v.toFixed(0))}, ${m.time.toFixed(0)} s` }
    jump = Math.max(jump, Math.hypot(...at.map((v, k) => v - last[k])) / TICK)
    // On the floor, away from the foot of a climb (those reach into the walls in the game's own routes: check_proving_grounds.mjs).
    if (Math.abs(at[1] - offset) < 0.3 && h.job !== 'Grab' && Math.round(m.time * 60) % 10 === 0 && !m.track()?.some(p => p[1] > offset + 0.5 && flat(p, at) < 7)) for (const part of solid) { const deep = rules.RADIUS - rules.away(part, at); if (deep > body.deep) { body.deep = deep; body.at = `${at.map(v => v.toFixed(0))} in ${part.group} ${part.name}` } }
    health = m.health(); before = h; last = at
  }
  const told = `${chases} chases, ${deaths} caught, away ${visits} times for ${away.toFixed(0)} s; longest full menace ${longest.toFixed(0)} s, longest far off ${alone.toFixed(0)} s; stuck ${stuck.toFixed(1)} s; fastest ${jump.toFixed(0)}; ${body.deep.toFixed(1)} into ${body.at || 'nothing'}; ${Object.entries(jobs).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${k} ${Math.round(v / 6)}%`).join(' ')}`
  need(visits >= 2, `it hardly ever let up: ${told}`)
  need(longest <= m.hunt().config.get('PeakTime') + 46, `no break in time: ${told}`)
  // At most: the walk away, the longest rest, the wait for a hint, and a minute to walk there.
  const c = k => m.hunt().config.get(k), most = 45 + c('AwayMax') + Math.max(c('Cooldown'), c('HintAfter')) + 60
  need(alone < most, `it lost them for good: ${told}`)
  need(body.deep < 1, `it cut ${body.deep.toFixed(1)} studs into ${body.at}: ${told}`)
  need(jump < 25, `it jumped: ${told}`)
  need(stuck < 4, `stuck, ${body.stuck}: ${told}`)
  return told
}

if (isMainThread) {
  const names = Object.keys(CHECKS).filter(n => n.includes(process.argv[2] || '')).sort((a, b) => b.startsWith('ten') - a.startsWith('ten')), started = performance.now()
  let wrong = 0
  await Promise.all(Array.from({ length: 8 }, async () => {
    for (let name; name = names.shift();) await new Promise(done => new Worker(new URL(import.meta.url), { workerData: name })
      .on('message', ({ bad, text }) => { if (bad) wrong++; console.log(`${bad ? 'WRONG' : 'ok   '} ${name}: ${text}`) })
      .on('error', e => { wrong++; console.log(`WRONG ${name}: ${e.stack}`) }).on('exit', done))
  }))
  console.log(wrong ? `${wrong} wrong` : 'it hunts as it should', `(${Math.round((performance.now() - started) / 1000)} s)`)
  process.exitCode = wrong ? 1 : 0
} else {
  data = JSON.parse(fs.readFileSync(new URL('proving_grounds.json', here)))
  sources = Object.fromEntries(FILES.map(f => [f, read(f)]))
  solid = rules.solids(data)
  try { parentPort.postMessage({ text: CHECKS[workerData]() }) } catch (e) { parentPort.postMessage({ bad: true, text: e.message + (e instanceof TypeError || e instanceof ReferenceError ? e.stack : '') }) }
}
