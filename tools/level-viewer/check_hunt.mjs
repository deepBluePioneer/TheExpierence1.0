// Checks the hunting ball monster (src/ServerStorage/Components/NavHunt.lua and its parts):
//     node check_hunt.mjs            everything, about a minute
//     node check_hunt.mjs feeler     only the checks with that in their name
// Each check plays a scene with the stand-in player, or watches ten minutes with them walking about.
import fs from 'node:fs'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { createMonster, FILES } from './monster.mjs'
import * as rules from './proving_rules.mjs'
import { V, CF } from './roblox.mjs'

const here = new URL('.', import.meta.url), read = file => fs.readFileSync(new URL(`../../src/${file}`, here), 'utf8')
const TICK = 1 / 60, flat = (a, b) => Math.hypot(a[0] - b[0], a[2] - b[2])
let data, sources, solid
// How likely a move is (HuntMoves), or one of HuntConfig's numbers.
const adjust = (c, k, v) => { const move = c.get('Moves').get(k); move ? move.set('Share', v) : c.set(k, v) }, share = (m, k, v) => adjust(m.hunt().config, k, v)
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
function sense({ at = [0, 5, 0], look = [0, 0, -1], player, move = () => player, torch, wide = 0, most = 8, test = c => c.own('Certain') }) {
  const m = hunt({ player: move(0) }), config = m.load('ReplicatedStorage/Shared/HuntConfig.lua').get('For')(), made = m.load('ServerStorage/Components/HuntSenses.lua')
  m.ball.props.CFrame = m.ball.props.CFrame.plus(new V(...at).plus(m.ball.props.CFrame.Position.by(-1)))
  if (torch) m.torch(true)
  config.set('SightWide', wide)
  const senses = made.get('new')(m.ball, config)
  for (let t = 0; t < most; t += 0.1) {
    for (let k = 0; k < 6; k++) { const p = move(t + k * TICK); m.put(p); m.world.advance(TICK); m.live(TICK) }
    senses.get('Step')(senses, 0.1, new V(...at), new V(...look))
    const [contact] = senses.own('Contacts').entries()
    if (test === HEARD ? senses.own('_noise') : contact && test(contact[1])) return t + 0.1
  }
  return Infinity
}
const HEARD = () => false
const s = t => t === Infinity ? 'never' : `${t.toFixed(1)} s`

// It at `at`, looking at the player, who is certain to be seen. approach: how it sets off (HuntMoves' Approach), or 'any'.
function chase({ at, player, approach = 'Straight', ...more }) {
  const m = hunt({ player, ...more })
  for (const kind of ['Straight', 'Aside', 'Ahead']) if (approach !== 'any') share(m, kind, +(kind === approach)) // how it sets off
  m.teleport(at)
  need(m.until(h => { if (h.job !== 'Chase') m.face(player); return h.job === 'Chase' }, 10), 'it never went after them')
  return m
}
// It grabs someone higher or lower than it: no arm goes through what is between them. scenes: [where it is, where they stand]
function arms(...scenes) {
  let deepest = 0
  for (const [at, player] of scenes) {
    const m = hunt({ player, limbs: true, seed: 2 })
    m.teleport(at)
    m.hunt().config.set('FakeChance', 0)
    for (const kind of ['Aside', 'Ahead']) share(m, kind, 0) // straight at them: this is about its arms
    // It looks up or down at them too, and goes on until it has torn something off.
    const hurt = m.until(h => {
      if (h.job !== 'Chase' && h.job !== 'Grab') { const from = m.where(), way = m.at().map((v, k) => v + (k === 1 ? 3 : 0) - from[k]), far = Math.hypot(...way); m.brain().set('Look', new V(...way.map(v => v / far))) }
      const into = rules.armsInside(m.drawn(), solid)
      need(into < 0.3, `from ${at} to ${player}: an arm is ${into.toFixed(1)} studs inside something`)
      deepest = Math.max(deepest, into)
      return m.health() < 100
    }, 14)
    need(hurt, `from ${at} to ${player}: it never got them`)
  }
  return `grabbed them each time, at most ${deepest.toFixed(1)} into anything`
}
// A hall with a ceiling over that floor, 24 studs up: two rooms, a door between them with its head at 14, and a lamp in each.
const block = (name, at, size, more) => ({ name, at, size, color: [120, 120, 120], shape: 'Block', solid: true, ...more }), HANGS = { overhead: true, hanging: true }
const HALL = [
  block('Roof', [-60, 25, 10], [30, 2, 200], { overhead: true, material: 'Plaster' }), block('WallW', [-75, 13, 10], [2, 26, 200]), block('WallE', [-45, 13, 10], [2, 26, 200]),
  block('DoorW', [-69, 12, 10], [10, 24, 2]), block('DoorE', [-51, 12, 10], [10, 24, 2]), block('Head', [-60, 19, 10], [8, 10, 2]),
  ...[45, -30].flatMap(z => [block('Lamp', [-60, 20, z], [1.6, 1.6, 1.6], HANGS), block('Cord', [-60, 22.4, z], [0.2, 3.2, 0.2], HANGS)]),
]
// It in there, going up to the ceiling whenever it can.
function roofed(more, hall = HALL) {
  const m = hunt({ data: { ...data, parts: [...data.parts, ...hall] }, player: [150, 0, -80], ...more })
  m.teleport([-60, 3, 75])
  const c = m.hunt().config
  for (const [k, v] of [['ShowRange', 0], ['Climb', 1], ['CeilApartMin', 1], ['CeilApartMax', 2], ['CeilMin', 14], ['CeilMax', 16], ['Dangle', 0], ['Haul', 0], ['HintAfter', 999]]) adjust(c, k, v)
  m.brain().own('Ceiling').set('_readyAt', 0)
  return m
}
// Open floor west of the stations' parts: x -60, z from -90 to 110.
const OPEN = [-60, 3, 90]

const CHECKS = {
  'chase: rushes, slow spells, and catches a runner': () => {
    const took = [], fast = [], slow = []
    let ran = 0, away = 0 // caught while still running; and those it tried to head off, who got away
    for (let seed = 1; seed <= 16; seed++) {
      const m = chase({ at: OPEN, player: [-60, 0, 60], seed }), from = m.time
      m.walkTo([-60, -90])
      let same = 0, was
      const caught = m.until(h => {
        same = h.doing === was && h.haul === 'None' ? same + TICK : 0; was = h.doing
        if (same > 0.6 && h.job === 'Chase' && h.snatch === 'None') (h.doing === 'Rush' ? fast : h.doing === 'Ease' ? slow : []).push(m.speed())
        return h.job === 'Grab'
      }, 18)
      if (!caught) { away++; continue }
      if (m.at()[2] > -88) ran++
      took.push(m.time - from)
    }
    const top = Math.max(...fast), low = Math.min(...slow)
    need(top > 25 && top < 28, `it rushes at ${top.toFixed(1)}`)
    need(away <= 3, `${away} of 16 who ran straight got away`)
    need(ran >= 1, 'nobody was caught before the end of the floor')
    need(low > 10 && low < 14, `its slow spells are ${low.toFixed(1)}`)
    return `${top.toFixed(0)} and ${low.toFixed(0)} studs a second; caught them after ${took.map(t => t.toFixed(0)).join(', ')} s, ${ran} of 16 while they still ran; ${away} got away`
  },
  'momentum: fast, it runs on; walking, it does not': () => {
    // They are suddenly off to one side of it, or behind it. How far it goes on the way it went, and that it then comes.
    const on = { aside: [], behind: [] }, walked = []
    let top = 0
    for (const seed of [1, 2, 3]) for (const way of ['aside', 'behind']) {
      const m = chase({ at: OPEN, player: [-60, 0, 35], seed }), c = m.hunt().config
      m.brain().set('_spellUntil', 1e9) // one long rush
      c.set('DartFrom', 999); c.set('FreezeChance', 0); c.set('ClimbChance', 0); c.set('RushMin', 5); c.set('RushMax', 6); m.brain().set('_grabReadyAt', 1e9)
      need(m.until(() => m.where()[2] < 74 && m.speed() > 25, 4), 'it never got up to speed')
      const from = m.where(), to = way === 'aside' ? [-30, 0, from[2]] : [-60, 0, from[2] + 30]
      let far = 0
      m.put(to); m.face(to)
      const came = m.until(() => { far = Math.max(far, from[2] - m.where()[2]); top = Math.max(top, m.speed()); return flat(m.where(), to) < 12 }, 5)
      need(came, `${way}: it never came round`)
      on[way].push(far)
    }
    for (const seed of [1, 2, 3]) {
      const m = hunt({ player: [0, 0, -100], seed })
      m.leave()
      let far = 0
      m.until(() => { const t = m.track(); if (t && m.speed() > 6) { const at = m.where(); far = Math.max(far, Math.min(...t.slice(1).map((p, k) => { const q = t[k], dx = p[0] - q[0], dz = p[2] - q[2], u = Math.max(0, Math.min(1, ((at[0] - q[0]) * dx + (at[2] - q[2]) * dz) / (dx * dx + dz * dz || 1))); return Math.hypot(q[0] + dx * u - at[0], q[2] + dz * u - at[2]) }))) } return false }, 25)
      walked.push(far)
    }
    const all = [...on.aside, ...on.behind]
    need(Math.min(...all) > 8 && Math.max(...all) < 20, `it runs on ${all.map(v => v.toFixed(1)).join(', ')} studs`)
    need(Math.max(...walked) < 1.5, `walking, it is ${Math.max(...walked).toFixed(1)} studs off its way`)
    need(top < 28, `it reaches ${top.toFixed(0)}`)
    const span = list => `${Math.min(...list).toFixed(0)} to ${Math.max(...list).toFixed(0)}`
    return `at a rush it runs on ${span(on.aside)} studs before it has turned aside, ${span(on.behind)} before it turns back; walking, at most ${Math.max(...walked).toFixed(1)} off its way`
  },
  'chase: darts and dead stops, never the same twice': () => {
    const gaps = [], runs = new Set()
    let darts = 0, stops = 0, chasing = 0
    for (const seed of [1, 2, 3, 4, 5, 6]) {
      const m = chase({ at: OPEN, player: [-60, 0, 40], seed }), starts = []
      m.brain().set('_grabReadyAt', 1e9)
      m.hunt().config.set('DartFrom', 9)
      let dart, stop = -9, doing
      m.until(h => {
        // Keeps out of reach: they are put somewhere else on the open floor when it comes near.
        if (h.job === 'Chase') chasing += TICK
        if (flat(m.where(), m.at()) < 12) { const z = m.where()[2]; m.put([-60, 0, z > 10 ? z - 35 : z + 35]); m.face(m.at()) }
        if (h.dart && h.dart.join() !== dart?.join()) { darts++; starts.push(m.time); for (const part of solid) need(rules.away(part, [h.dart[0], rules.stands(data.config), h.dart[2]]) > rules.RADIUS - 0.01, `it darts into ${part.name}`) }
        dart = h.dart
        if (h.doing === 'Freeze' && doing !== 'Freeze') { need(m.time - stop > 2.9, `stopped dead twice in ${(m.time - stop).toFixed(1)} s`); stops++; stop = m.time }
        doing = h.doing
        return false
      }, 25)
      const mine = starts.slice(1).map((t, k) => t - starts[k])
      gaps.push(...mine); runs.add(mine.slice(0, 4).map(g => g.toFixed(1)).join())
    }
    need(darts > 20 && stops > 5, `${darts} darts, ${stops} dead stops in ${chasing.toFixed(0)} s of chasing`)
    need(runs.size === 6 && Math.max(...gaps) > Math.min(...gaps) * 1.5, 'it always does the same')
    return `${darts} darts ${Math.min(...gaps).toFixed(1)} to ${Math.max(...gaps).toFixed(1)} s apart, ${stops} dead stops`
  },
  'seen coming: it grabs only from where they look': () => {
    // They run about, stand with their back to it, or face a wall. From where every warning comes.
    let anyway = 0 // facing a wall, with it on top of them or after too long: then it no longer matters from where
    const from = { runs: [], stands: [], wall: [] }, off = m => { const [x, , z] = m.at(), [bx, , bz] = m.where(), look = m.facing(); return Math.acos(Math.max(-1, Math.min(1, (look[0] * (bx - x) + look[2] * (bz - z)) / Math.hypot(bx - x, bz - z)))) * 180 / Math.PI }
    for (const kind of Object.keys(from)) for (const seed of [1, 2, 3, 4, 5]) {
      const m = kind === 'wall' ? chase({ at: [100, 3, 20], player: [100, 0, 0], seed }) : chase({ at: OPEN, player: [-60, 0, 65], seed })
      if (kind === 'wall') { const wall = [[0, -1], [1, 0], [-1, 0], [0, 1]].map(([x, z]) => ({ x, z, hit: rules.cast(solid, [100, 3, 0], [x * 60, 0, z * 60]) })).filter(w => w.hit).sort((a, b) => a.hit.t - b.hit.t)[0], far = wall.hit.t * 60 - 2; m.put([100 + wall.x * far, 0, wall.z * far], Math.atan2(-wall.x, -wall.z)) }
      let was = 'None', out = true, t = 0
      m.until(h => {
        t += TICK
        if (kind === 'runs' && !m.moving() && !m.held()) { m.walkTo([-60, out ? -85 : 100]); out = !out }
        if (h.snatch === 'Warn' && was === 'None') { const [bx, , bz] = m.where(), [x, , z] = m.at(); if (kind === 'wall' && (t > h.config.get('GrabAnyway') || Math.hypot(bx - x, bz - z) <= h.config.get('GrabTouch'))) anyway++; else { from[kind].push(off(m)); } }
        was = h.snatch
        return h.job === 'Grab' && kind !== 'runs' || m.health() === 0
      }, 25)
    }
    const c = hunt().hunt().config, front = c.get('GrabFront') / 2 + 8, beside = c.get('GrabBeside') / 2 + 8 // (they may turn a little in the tenth of a second between two thoughts)
    for (const [kind, list] of Object.entries(from)) { need(list.length + (kind === 'wall' ? anyway : 0) >= 4, `${kind}: it only tried ${list.length} times`); need(Math.max(0, ...list) <= (kind === 'runs' ? front : beside), `${kind}: it grabbed from ${Math.max(...list).toFixed(0)} degrees off`) }
    need(from.stands.filter(a => a <= front).length >= from.stands.length * 0.7, 'it does not go round to in front of who stands still')
    return Object.entries(from).map(([k, l]) => `${k}: ${l.length} warnings, ${Math.max(0, ...l).toFixed(0)} degrees off at most`).join('; ') + `; ${anyway} with it right on top of them, or late`
  },
  'seen coming: a corner or a cabinet saves nobody': () => {
    // Someone with their face in a corner, where it can't get in front of them; and someone who hides again each time it pulls them out.
    const took = { corner: [], cabinet: [] }
    for (const seed of [1, 2, 3, 4, 5]) {
      const m = chase({ at: [100, 3, 10], player: [100, 0, 0], seed }), far = [100, 3, 0]
      for (const [x, z] of [[1, 0], [0, -1]]) { const hit = rules.cast(solid, far, [x * 60, 0, z * 60]); if (hit) { far[0] += x * (hit.t * 60 - 2); far[2] += z * (hit.t * 60 - 2) } }
      let t = 0
      m.put([far[0], 0, far[2]], Math.atan2(-1, 1))
      need(m.until(() => { t += TICK; return m.held() || m.health() === 0 }, 40), `seed ${seed}: it never grabbed someone in a corner`)
      took.corner.push(t)
    }
    for (const seed of [1, 2, 3, 4, 5]) {
      const m = hunt({ player: undefined, station: 'Room', seed }), c = m.cabinets.find(c => c.wall === '7_Room')
      m.teleport([c.exit[0] + c.out[0] * 18, 0, c.exit[2] + c.out[2] * 18])
      m.put([c.exit[0], 0, c.exit[2]])
      m.face(m.at())
      m.until(h => h.certain, 8)
      let pulls = 0, inside = false, t = 0
      need(m.until(() => { if (pulls) t += TICK; if (inside && !m.hidden()) pulls++; inside = !!m.hidden(); if (!inside && !m.held()) m.hide(c); return pulls && (m.held() || m.health() === 0) || pulls > 2 }, 60), `seed ${seed}: it never pulled them out`)
      need(pulls <= 2, `seed ${seed}: pulled out ${pulls} times and not grabbed`)
      took.cabinet.push(t)
    }
    return `in a corner after ${Math.max(...took.corner).toFixed(1)} s at most, out of a cabinet after ${Math.max(...took.cabinet).toFixed(1)} s at most`
  },
  'seen coming: it does not stay behind them': () => {
    // Someone keeps running up and down a long floor, and is never caught. How long it stays right behind, and what it does about it.
    const spells = [], kinds = {}
    let twice = 0
    for (const seed of [1, 2, 3, 4, 5, 6, 7, 8]) {
      const m = chase({ at: OPEN, player: [-60, 0, 60], seed })
      m.brain().set('_grabReadyAt', 1e9)
      let behind = 0, was, last, out = true
      m.until(h => {
        if (!m.moving()) { m.walkTo([-60, out ? -85 : 100]); out = !out }
        const [x, , z] = m.at(), [bx, , bz] = m.where(), look = m.facing()
        if (h.job === 'Chase' && look[0] * (bx - x) + look[2] * (bz - z) < 0) behind += TICK; else if (behind) { spells.push(behind); behind = 0 }
        const now = h.job === 'Flank' && h.doing !== 'Wait' ? h.doing : ''
        if (now && now !== was) { kinds[now] = (kinds[now] || 0) + 1; if (now === last && now !== 'Pause') twice++; last = now }
        was = now
        return false
      }, 40)
    }
    const most = Math.max(...spells)
    need(most < 6, `it stayed right behind them for ${most.toFixed(1)} s`)
    need(kinds.Pass >= 4 && kinds.Pause >= 4, JSON.stringify(kinds))
    need(!twice, 'the same twice running')
    return `at most ${most.toFixed(1)} s at a time; then ${Object.entries(kinds).map(([k, n]) => `${k} ${n}`).join(', ')}`
  },
  'never straight: from afar it comes from aside': () => {
    // (That it also comes from ahead of them: check_night.mjs, as this open floor has nothing to come from behind.)
    // Someone stands and looks the other way, 50 studs off. How far off the straight line it is on its way, by how it sets off.
    const wide = { Straight: [], Aside: [] }
    for (const approach of Object.keys(wide)) for (const seed of [1, 2, 3, 4, 5]) {
      const m = chase({ at: OPEN, player: [-60, 0, 38], seed, approach })
      let off = 0
      m.until(h => { off = Math.max(off, Math.abs(m.where()[0] + 60)); return h.snatch !== 'None' || h.job === 'Grab' }, 12)
      wide[approach].push(off)
    }
    const middle = list => [...list].sort((a, b) => a - b)[2]
    need(middle(wide.Aside) > middle(wide.Straight) + 3, JSON.stringify(wide)) // (it darts on its way in too)
    return Object.entries(wide).map(([k, l]) => `${k} ${middle(l).toFixed(0)} studs off the line`).join(', ')
  },
  'never straight: to a hint by another way': () => {
    // How far it walks to a hint, x the shortest way, and how near the hints are to someone.
    const more = []
    let round = 0, all = 0
    for (const seed of [1, 2, 3, 4, 5, 6]) {
      const m = hunt({ player: [0, 0, 110], seed }), c = m.hunt().config
      for (const [k, v] of [['HintAfter', 5], ['RoundChance', 1], ['Climb', 0]]) adjust(c, k, v)
      let was
      m.until(h => { const s = m.brain().own('Stalk'); if (s && s !== was && h.stalk.cause === 'Hint') { all++; if (s.own('Via')?.all) round++ } was = s; return false }, 40)
    }
    need(all >= 6 && round >= all * 0.3, `${round} of ${all} by another way`)
    return `${round} of ${all} hints by a roundabout way`
  },
  'chase: a corner can save them': () => {
    let lost = 0, all = 0
    for (const [from, to] of [[[60, 0, 20], [136, 0, 0]], [[100, 0, 0], [70, 0, -75]], [[100, 0, -10], [136, 0, 0]], [[60, 0, -50], [70, 0, -75]]]) for (const seed of [1, 2, 3, 4, 5]) {
      const m = chase({ at: [from[0] - 30, 3, from[2]], player: from, seed })
      m.goTo(to)
      all++
      m.until(h => h.job === 'Grab' || h.stalk, 25)
      if (m.hunt().stalk) lost++
    }
    need(lost >= all * 0.2 && lost <= all * 0.8, `${lost} of ${all} got away`)
    return `${lost} of ${all} who ran for one got away`
  },
  'grab: on the run, after a warning': () => {
    const took = [], speeds = []
    let missed = 0
    for (const seed of [1, 2, 3, 4, 5, 6, 7, 8]) for (const dodge of [false, true]) {
      const m = chase({ at: OPEN, player: [-60, 0, 50], seed })
      m.hunt().config.set('FakeChance', 0)
      need(m.until(h => h.snatch === 'Warn', 15), 'it never tried')
      const from = m.time, z = m.at()[2]
      m.walkTo([dodge ? -60 : -90, z - (dodge ? 60 : 0)])
      need(m.until(h => h.snatch === 'Coil', 1), 'no arm after the warning')
      need(m.time - from >= 0.24, `a warning of only ${(m.time - from).toFixed(2)} s`)
      if (!dodge) {
        need(m.until(() => m.held(), 2), `seed ${seed}: it missed someone walking straight on`)
        took.push(m.time - from); speeds.push(m.speed())
        need(m.until(() => m.health() === 0, 9), 'it let them go')
        need(m.until(h => h.stage === 'Away', 4), 'it stayed over the body')
      } else { // turns right round as the arm flies
        need(m.until(h => h.snatch === 'Reach', 1), 'no arm')
        m.walkTo([-60, z + 60])
        m.until(h => h.snatch !== 'Reach', 1)
        if (!m.held()) { missed++; const t = m.time; m.until(h => h.snatch === 'Warn', 5); need(m.time - t >= 1.1, `it tried again after ${(m.time - t).toFixed(1)} s`) }
      }
    }
    need(Math.max(...took) <= 0.7, `${Math.max(...took).toFixed(2)} s from the warning to holding them`)
    need(speeds.some(v => v > 8), 'it stands still to grab')
    need(missed > 0, 'turning round never saves them')
    return `${Math.min(...took).toFixed(2)} to ${Math.max(...took).toFixed(2)} s from the warning to holding them, at up to ${Math.max(...speeds).toFixed(0)} studs a second; turning right round saves them ${missed} of 8 times`
  },
  'grab: fakes, and walls': () => {
    let warnings = 0, fakes = 0
    for (const seed of [1, 2, 3, 4]) {
      const m = chase({ at: OPEN, player: [-60, 0, 60], seed })
      let was = 'None', last = false
      // Always out of the arm's reach by the time it would fly.
      m.until(h => {
        if (h.snatch === 'Warn' && was !== 'Warn') { warnings++; if (h.faking) { fakes++; need(!last, 'two fakes running') } last = h.faking }
        if (h.faking) need(h.snatch === 'Warn' && !m.held(), 'a fake with an arm behind it')
        if (h.snatch === 'Coil') { const z = m.where()[2]; const far = h.config.get('SnatchReach') + 4; m.put([-60, 0, z > 10 ? z - far : z + far]) }
        was = h.snatch
        return false
      }, 60)
    }
    need(warnings > 20 && fakes / warnings > 0.12 && fakes / warnings < 0.4, `${fakes} of ${warnings} were fakes`)
    // Behind a wall by the time it flies: it hits the wall. (The dead end's back wall is at x 124.)
    const m = hunt({ station: 'DeadEnd', player: [112, 0, 0] }), snatch = m.brain().own('Snatch'), end = m.where()
    m.until(() => false, 1.2)
    m.teleport([112, 3, 0]); m.put([130, 0, 0])
    const player = m.world.players[0]
    snatch.get('Begin')(snatch, player, false)
    let held = false
    for (let t = 0; t < 2; t += TICK) { m.world.advance(TICK); m.live(TICK); snatch.get('Step')(snatch, new V(112, 0, 0), new V(112, 5, 0)); held ||= m.held() }
    need(!held, `it grabbed through a wall from ${end}`)
    return `${fakes} of ${warnings} warnings were fakes, never two running; not through a wall`
  },
  'chase: over a wall or a ceiling': () => {
    let climbs = 0, high = 0, above = 0, tries = 0
    for (const seed of [1, 2, 3, 4, 5, 6]) {
      tries++
      const m = chase({ at: [70, 3, -60], player: [70, 0, -30], seed }), c = m.hunt().config
      c.set('DartFrom', 999); c.set('ClimbChance', 1); c.set('FakeChance', 0)
      m.brain().set('_grabReadyAt', 1e9)
      if (!m.until(h => h.climbing, 6)) continue
      climbs++
      m.until(() => { high = Math.max(high, m.where()[1]); return m.where()[1] > 14 }, 6)
      m.put([61, 0, -3], Math.atan2(-9, 18)) // looking at it as it comes over
      m.brain().set('_grabReadyAt', 0)
      if (m.until(() => m.held(), 6)) { const y = m.where()[1]; if (y > 9) { above++; m.until(() => false, 1); need(Math.abs(m.where()[1] - y) < 4, 'it falls while it holds them') } }
      need(m.until(() => m.where()[1] < 6, 25), 'it stayed up there')
    }
    need(climbs >= 3 && above > 0, `${climbs} climbs, ${above} grabs from above`)
    return `${climbs} of ${tries} times, up to ${high.toFixed(0)} studs; ${above} grabs from above, then down again`
  },
  'hauls: down a long straight, by its walls': () => {
    // A corridor 24 studs wide over the open floor, with someone running away down it.
    const wall = x => ({ name: 'Wall', at: [x, 9, 10], size: [2, 18, 200], color: [120, 120, 120], shape: 'Block', solid: true }), walls = [wall(-73), wall(-47)], sides = new Set()
    let hauls = 0, shots = 0, top = 0, both = 0, deepest = 0, off = 0, drawn = 0, longest = 0
    for (const seed of [1, 2, 3, 4]) {
      const m = chase({ data: { ...data, parts: [...data.parts, ...walls] }, at: OPEN, player: [-60, 0, 34], seed, limbs: true })
      m.brain().own('Haul').set('_readyAt', 0)
      m.walkTo([-60, -88])
      let was = 'None', ended = -99, from, stood = false
      m.until(h => {
        const at = m.where()
        if (h.haul === 'Brace' && was === 'None') { hauls++; need(m.time - ended >= 5.9, `again after ${(m.time - ended).toFixed(1)} s`); from = at; stood = false }
        if (h.haul === 'Brace') stood ||= m.speed() < 1.5
        if (h.haul === 'Shoot' && was !== 'Shoot') {
          shots++
          need(stood, 'it shot before it had stopped')
          const anchors = ['GrappleAnchor', 'GrappleAnchor2'].map(k => m.ball.FindFirstChild('HaulState')?.attributes[k]?.all).filter(Boolean)
          if (anchors.length === 2) both++
          for (const [x, y, z] of anchors) { need(Math.abs(Math.abs(x + 60) - 12) < 0.3 && y > 2 && y < 18 && z < at[2] - 10, `it grapples ${[x, y, z].map(Math.round)} from ${at.map(Math.round)}`); sides.add(Math.sign(x + 60)) }
        }
        if (h.haul === 'Pull') {
          top = Math.max(top, m.speed())
          const held = m.drawn().own('Limbs').entries().map(([, l]) => l).filter(l => l.own('Grapple')?.own('State') === 'Pull')
          if (was === 'Pull') need(held.length >= 2, `it pulls with ${held.length} arms`)
          drawn = Math.max(drawn, held.length)
          for (const l of held) { const g = l.own('Grapple'); if (m.world.time > g.own('Start') + g.own('Delay') + g.own('ShootTime') + 0.1) off = Math.max(off, l.own('Chain').own('Positions').arr.at(-1).plus(g.own('Anchor').by(-1)).Magnitude) }
          deepest = Math.max(deepest, rules.armsInside(m.drawn(), [...walls, ...solid]))
        }
        if (h.haul === 'None' && was !== 'None') { ended = m.time; longest = Math.max(longest, flat(at, from)) }
        was = h.haul
        return m.health() < 100
      }, 14)
    }
    need(hauls >= 4 && shots > hauls, `${hauls} hauls, ${shots} shots`)
    need(both >= shots / 2 && sides.size === 2, `both walls only ${both} of ${shots} times`)
    need(top > 32 && top < 40, `${top.toFixed(0)} studs a second`)
    need(off < 1.5, `an arm's tip is ${off.toFixed(1)} studs off the wall`)
    need(deepest < 0.3, `an arm is ${deepest.toFixed(1)} studs inside something`)
    // With no walls to hold on to, never.
    const m = chase({ at: OPEN, player: [-60, 0, 34], seed: 1 })
    m.brain().own('Haul').set('_readyAt', 0)
    m.walkTo([-60, -88])
    need(!m.until(h => h.haul === 'Shoot', 6), 'it grapples walls that are not there')
    return `stops, then up to ${top.toFixed(0)} studs a second for as far as ${longest.toFixed(0)} studs, ${(shots / hauls).toFixed(1)} grapples each, on both walls ${both} of ${shots} times with up to ${drawn} arms; at most ${deepest.toFixed(1)} into anything`
  },
  'ceilings: up to one, along it, and down again': () => {
    let ups = 0, longest = 0, under = 0, deepest = 0, off = 0, tall = 0, lags = 0
    for (const seed of [1, 2, 3, 4]) {
      const m = roofed({ seed, limbs: true }), radius = m.ball.props.Size.X / 2, walls = HALL.filter(p => !p.hanging)
      let was = 'None', from, stood, resumed
      const over = m.until(h => {
        const at = m.where(), alongside = h.ceiling === 'Aloft'
        m.brain().set('_sweepGoal', new V(-60, 0, at[2] > 0 ? -70 : 70))
        if (h.ceiling === 'Brace') stood = m.speed() < 1.5
        if (h.ceiling === 'Shoot' && was !== 'Shoot') need(stood, 'it shot before it had stopped')
        if (h.ceiling === 'Up' || h.ceiling === 'Shoot') tall = Math.max(tall, m.drawn().own('Limbs').entries().filter(([, l]) => l.own('Grapple')).length)
        if (h.ceiling === 'Up' && was !== 'Up') { ups++; from = m.time }
        if (alongside && was === 'Up') { need(24 - at[1] > 4 && 24 - at[1] < 6, `it hangs at ${at[1].toFixed(1)}`); lags = Math.max(lags, m.time - from); from = at }
        if (alongside) longest = Math.max(longest, flat(at, from))
        if (alongside && Math.abs(at[2] - 10) < 0.6) under = Math.max(under, at[1] < 14 ? 1 : 0)
        for (const part of walls) deepest = Math.max(deepest, radius - Math.hypot(...rules.closest(part, at).map((v, k) => v - at[k])))
        if (h.ceiling === 'Land' && was === 'Down') { off = Math.max(off, at[1]); resumed = m.time }
        was = h.ceiling
        return resumed && m.time > resumed + 1.5 && m.speed() > 4
      }, 40)
      need(over, 'it did not come down and walk on')
    }
    need(under, 'it never went under the head of the door')
    need(longest > 60, `only ${longest.toFixed(0)} studs along it`)
    need(deepest < 0.6, `it is ${deepest.toFixed(1)} studs inside a wall`)
    // A glass roof holds nothing.
    const m = roofed({ seed: 1 }, HALL.map(p => p.name === 'Roof' ? { ...p, material: 'Glass' } : p))
    need(!m.until(h => h.ceiling === 'Shoot', 12), 'it hangs on to glass')
    return `${ups} times, up in ${lags.toFixed(1)} s with ${tall} arms, as far as ${longest.toFixed(0)} studs, under the door between two rooms; at most ${Math.max(0, deepest).toFixed(1)} into a wall; never on glass`
  },
  'ceilings: limbs hang down, and wait for a touch': () => {
    const took = []
    let lowest = 99, highest = 0, most = 0, stray = 0, least = 99
    for (const seed of [1, 2, 3, 4]) {
      const m = roofed({ seed, limbs: true, player: [-60, 0, 40] }), c = m.hunt().config
      for (const [k, v] of [['Dangle', 1], ['DangleMin', 30], ['DangleMax', 30], ['CeilMin', 40], ['CeilMax', 40], ['SightRange', 0.01]]) adjust(c, k, v)
      need(m.until(h => { if (h.ceiling !== 'Aloft') m.brain().set('_sweepGoal', new V(-60, 0, 50)); else if (!h.dangling) m.brain().set('_sweepGoal', new V(-60, 0, 78)); return h.dangling }, 40), 'it never let its limbs down')
      c.set('SightRange', 1)
      const start = m.time, health = m.health()
      need(!m.until(h => {
        if (m.time < start + 1) return !h.dangling
        const held = m.drawn().own('Limbs').entries().map(([, l]) => l).filter(l => l.own('Grapple')?.own('Dangle'))
        most = Math.max(most, held.length); least = Math.min(least, held.length)
        for (const l of held) { const tip = l.own('Chain').own('Positions').arr.at(-1); lowest = Math.min(lowest, tip.Y); highest = Math.max(highest, tip.Y); stray = Math.max(stray, flat(tip.all, m.where())) }
        return !h.dangling
      }, 5), 'it went for someone it only saw')
      const [x, , z] = m.where()
      m.walkTo([x, z])
      const from = m.time
      need(m.until(h => !h.dangling, 6), 'someone walked in under it, and it felt nothing')
      const near = flat(m.at(), m.where()), felt = m.time
      need(near < 10, `it felt them ${near.toFixed(0)} studs off`)
      if (m.until(h => h.job === 'Grab', 2)) took.push(m.time - felt)
    }
    need(lowest > 0.3 && highest < 4.5, `tips ${lowest.toFixed(1)} to ${highest.toFixed(1)} studs over the floor`)
    need(least >= 3, `only ${least} limbs`)
    need(took.length >= 3, `it caught them ${took.length} of 4 times`)
    return `${least} to ${most} limbs, tips ${lowest.toFixed(1)} to ${highest.toFixed(1)} studs over the floor, up to ${stray.toFixed(0)} out; leaves be whom it sees; who walks in is held after ${took.map(t => t.toFixed(1)).join(', ')} s`
  },
  'ceilings: a loud noise calls it off': () => {
    const m = roofed({ seed: 2 }), c = m.hunt().config
    for (const [k, v] of [['Dangle', 1], ['DangleMin', 30], ['DangleMax', 30], ['CeilMin', 40], ['CeilMax', 40]]) adjust(c, k, v)
    need(m.until(h => { if (!h.dangling) m.brain().set('_sweepGoal', new V(-60, 0, h.ceiling === 'Aloft' ? 78 : 50)); return h.dangling }, 40), 'it never let its limbs down')
    m.load('ServerStorage/Components/HuntSenses.lua').get('Make')(new V(-60, 3, 40), 60)
    need(m.until(h => !h.dangling && h.job === 'Stalk', 2), 'it stayed')
    return 'pulls them in and goes to look'
  },
  'arms: over the steps, going up': () => arms([[62, 3, 50], [62, 12, 90]], [[62, 3, 46], [62, 6, 73]]),
  'arms: over the steps, going down and from beside them': () => arms([[62, 16, 94], [62, 0, 56]], [[45, 3, 75], [62, 7, 75]]),
  'arms: over the ramp and a ledge': () => arms([[78, 3, 40], [78, 6, 67]], [[45, 3, 100], [57, 12, 100]]),
  'limbs: the legs keep up, the arms stay on': () => {
    const m = chase({ at: OPEN, player: [-60, 0, 40], limbs: true, seed: 2 }), ball = m.drawn
    m.brain().set('_grabReadyAt', m.time + 1e9)
    m.walkTo([-60, -90])
    let stretched = 0, steps = 0, legs = 0, frames = 0, far = 0, hauls = 0
    const rows = new Map(), swung = []
    m.until(h => {
      if (m.speed() < 20) return false
      frames++
      for (const [, limb] of ball().own('Limbs').entries()) {
        const p = limb.own('Chain').own('Positions').arr, root = m.ball.props.CFrame.times(new CF(limb.own('LocalRoot'))).Position
        far = Math.max(far, p[0].plus(root.by(-1)).Magnitude)
        const leg = limb.own('Leg'), grip = limb.own('GripState')
        if (grip === 'Reach' || grip === 'Hold') hauls++
        // The others: how far their tips swing forward and back in half a second, against their length.
        if (grip !== 'None') rows.delete(limb)
        else {
          const row = rows.get(limb) || [], v = m.ball.props.AssemblyLinearVelocity.Unit
          row.push(p.at(-1).plus(p[0].by(-1)).Dot(v) / limb.own('TotalLength'))
          if (row.length === 30) { swung.push(Math.max(...row) - Math.min(...row)); rows.delete(limb) } else rows.set(limb, row)
        }
        if (!leg) continue
        legs++
        if (!leg.own('Stepping')) steps++
        if (leg.own('Foot').plus(root.by(-1)).Magnitude > limb.own('TotalLength') * 1.35) stretched++
      }
      return frames > 150
    }, 9)
    need(frames > 60, `only ${frames} frames of rushing`)
    const wide = swung.reduce((a, b) => a + b, 0) / swung.length
    need(hauls / frames >= 4, `only ${(hauls / frames).toFixed(1)} limbs haul it along`)
    need(wide > 0.8, `the others swing only ${wide.toFixed(2)} of their length`)
    need(legs / frames >= 12, `${(legs / frames).toFixed(1)} legs`)
    need(steps / legs > 0.15, `feet are down ${(steps / legs * 100).toFixed(0)}% of the time`)
    need(stretched / legs < 0.05, `${(stretched / legs * 100).toFixed(1)}% overstretched`)
    // Now it grabs: every arm that caught something is out there, on it.
    m.hunt().config.set('FakeChance', 0)
    m.brain().set('_grabReadyAt', 0)
    need(m.until(h => h.snatch === 'Hold', 14), 'it never held them')
    m.until(() => false, 0.3)
    const caught = m.ball.FindFirstChild('StrikeState')?.attributes.GrabCaught, arms = ball().own('Limbs').entries().map(([, l]) => l).filter(l => l.own('Grapple')?.own('FollowPart'))
    const off = Math.max(...arms.map(l => l.own('Chain').own('Positions').arr.at(-1).plus(l.own('Grapple').own('FollowPart').props.CFrame.Position.by(-1)).Magnitude))
    need(arms.length === caught, `it holds ${caught} parts, but ${arms.length} arms are drawn`)
    need(off < 2.5, `an arm's tip is ${off.toFixed(1)} studs off`)
    return `at a rush ${(legs / frames).toFixed(1)} legs, ${(hauls / frames).toFixed(1)} limbs hauling, the others swing ${wide.toFixed(1)} x their length; legs down ${(steps / legs * 100).toFixed(0)}% of the time, ${(stretched / legs * 100).toFixed(1)}% overstretched, roots within ${far.toFixed(2)}; ${caught} parts held by ${arms.length} arms, within ${off.toFixed(1)} studs`
  },
  'lights: they flicker near it, then burn as before': () => {
    // A lamp over the open floor: it stands by it, and then is taken away.
    const m = hunt({ player: [0, 0, -100] }), told = [], lamp = [-60, 20, 60], reach = m.lampRange
    const watch = () => { const list = []; m.until(() => { list.push(m.lampAt(lamp)); return false }, 3); return list }
    for (const [name, off] of [['right under it', 0], ['half way', reach / 2]]) {
      m.teleport([-60, 3, 60 - off])
      m.brain().set('Steer', () => {}) // it stays there
      const list = watch(), dark = list.filter(f => f < 0.2).length / list.length, turns = list.filter((f, k) => k && f < 0.2 !== list[k - 1] < 0.2).length / 3
      need(dark > 0.05 && dark < 0.75 && turns > 2, `${name}: dark ${(dark * 100).toFixed(0)}% of the time, ${turns.toFixed(0)} changes a second`)
      told.push(`${name} dark ${(dark * 100).toFixed(0)}% of the time`)
    }
    m.teleport([-60, 3, 60 - reach - 1])
    need(watch().slice(1).every(f => f === 1), 'it does not go back to normal')
    return `${told.join(', ')}; past ${reach} studs as before at once`
  },
  'sight: its cones': () => {
    // Open floor, well clear of the stations' parts, round (-60, 60).
    const at = [-60, 5, 60], see = (x, z, more) => sense({ at, player: [at[0] + x, 0, at[2] + z], ...more })
    // [aside, ahead]: seen at once wherever a cone reaches, not at all elsewhere. A flashlight shows from half as far again.
    const seen = [[0, 7.5], [0, -30], [0, -58], [18, -10], [30, -45]], unseen = [[0, 15], [0, -70], [40, -30], [0, -95, { torch: true }]]
    for (const [x, z, more] of seen) { const t = see(x, z, more); need(t <= 0.11, `${x}, ${z}: ${s(t)}`) }
    for (const [x, z, more] of unseen) { const t = see(x, z, more); need(t === Infinity, `${x}, ${z}: ${s(t)}`) }
    const lit = see(0, -70, { torch: true })
    need(lit <= 0.11, `with a flashlight, 70 ahead: ${s(lit)}`)
    // Grown strong, its sight widens, until it sees all round.
    for (const [x, z, wide, so] of [[0, 40, 0, false], [0, 40, 0.5, false], [0, 40, 1, true], [40, -10, 0, false], [40, -10, 0.5, true], [40, 10, 1, true], [0, 70, 1, false]]) need((see(x, z, { wide }) <= 0.11) === so, `${x}, ${z}, widened by ${wide}: ${so ? 'not ' : ''}seen`)
    return 'at once anywhere in its view, 60 studs ahead; all round once it has widened; else 15 behind or 70 ahead never; 70 ahead with a flashlight, at once'
  },
  'sight: it goes for them at once, whatever it is doing': () => {
    // Someone appears 28 studs ahead of it in the open, once it is doing each thing. Until it is after them, and until it comes at them.
    const took = {}
    const appear = (m, name) => {
      const from = m.where(), look = m.hunt().look
      const spot = [0, 0.3, -0.3, 0.5, -0.5].flatMap(a => [28, 22, 16, 11].map(far => { const turn = Math.atan2(look[2], look[0]) + a; return [from[0] + Math.cos(turn) * far, 0, from[2] + Math.sin(turn) * far] }))
        .find(p => !rules.cast(solid, from, [p[0] - from[0], 3 - from[1], p[2] - from[2]]) && !solid.some(o => !o.floor && rules.away(o, [p[0], 3, p[2]]) < 1.5))
      if (!spot || Math.abs(from[1] - rules.stands(data.config)) > 0.5) return false
      m.put(spot)
      const at = m.time
      need(m.until(h => ['Chase', 'Grab'].includes(h.job), 3), `${name}: it did nothing for 3 s`)
      const after = m.time - at
      need(m.until(h => flat(m.where(), spot) < flat(from, spot) - 2 || h.snatch !== 'None', 3), `${name}: it did not come`)
      took[name] = [after, m.time - at]
      need(after <= 0.2, `${name}: after them only after ${s(after)}`)
      return true
    }
    const try_ = (name, ready, most = 60) => {
      for (const seed of [1, 2, 3, 4, 5, 6]) { const m = hunt({ player: [0, 0, -100], seed, station: 'Start' }); m.go(); m.leave(); if (ready(m, most) && appear(m, name)) return }
      need(false, `${name}: no chance to try it`)
    }
    try_('standing', (m, most) => m.until(h => m.time > 2 && h.job === 'Sweep' && !h.going && m.speed() < 1, most))
    try_('patrolling', (m, most) => m.until(h => m.time > 2 && h.job === 'Sweep' && h.going && m.speed() > 5, most))
    try_('after a noise', m => { const [x, , z] = m.where(); m.noise([x + 30, 0, z + 10], 45); return m.until(h => h.job === 'Stalk' && m.speed() > 5, 8) })
    try_('resting', m => { m.brain().own('Director').set('Wants', true); return m.until(h => h.stage === 'Away' && h.arrived && m.time > 10, 60) })
    return Object.entries(took).map(([k, [a, b]]) => `${k} ${a.toFixed(2)} s, coming by ${b.toFixed(2)}`).join('; ')
  },
  'sight: above and below': () => {
    // Someone 30 studs ahead, at different heights, seen from open floor.
    const at = [-60, 5, 60], tilt = a => [0, Math.sin(a), -Math.cos(a)]
    const see = (y, look, z = -30) => sense({ at, look, player: [at[0], y, at[2] + z] })
    const level = see(0, tilt(0)), high = see(22, tilt(0)), up = see(22, tilt(0.6)), over = see(14, tilt(0), -1), under = see(0, tilt(0.9))
    need(level <= 0.11 && high === Infinity && up <= 0.11, `level ${s(level)}, 20 above ${s(high)}, looking up ${s(up)}`)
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
    m.hunt().config.set('LeaveGrace', 999) // here it lets be whom it sees on its way
    m.brain().own('Director').set('Force', true)
    need(m.until(h => h.stage === 'Away' && h.arrived, 90), 'it never got away') // it hunts on for up to 45 s first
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
    const n = hunt({}), minutes = new Map(['CheckHiding', 'DoubleBack', 'CutOff', 'Ambush'].map(k => [k, n.hunt().config.get('Moves').get(k).get('After')]))
    n.until(() => { for (const k of Object.keys(n.hunt().unlocked)) when[k] ??= n.time }, 250)
    need(Math.abs(when.CheckHiding - 240) < 2 && !when.DoubleBack, `by itself: ${JSON.stringify(when)}`)
    for (const [name, minute] of [['DoubleBack', 7], ['CutOff', 10], ['Ambush', 13]]) need(minutes.get(name).get('Minutes') === minute, name)
    return 'to check cabinets, after hiding three times or after 4 minutes'
  },
  'it learns to wait in ambush': () => {
    let count = 0, sprung = 0
    for (let seed = 1; seed <= 12; seed++) {
      const m = hunt({ player: [0, 0, 30], seed }), director = m.brain().own('Director')
      m.roam(true)
      m.hunt().unlock('Ambush')
      m.until(() => m.moving(), 12)
      director.own('_config').get('Moves').get('Ambush').set('Share', 1)
      director.set('Force', true)
      m.hunt().config.set('LeaveGrace', 999) // until it is there, it lets be whom it sees
      if (!m.until(h => h.ambush && h.arrived, 40)) continue
      count++
      m.hunt().config.set('LeaveGrace', 8)
      const from = m.time
      need(m.until(h => !h.ambush, 40), 'it never left its corner')
      if (m.hunt().stage === 'Front') sprung++
      else need(m.time - from >= m.hunt().config.get('AmbushMin') - 0.5 && m.time - from <= m.hunt().config.get('AmbushMax') + 1, `it waited ${(m.time - from).toFixed(0)} s`)
    }
    need(count >= 3, `it did ${count} of 12 times`)
    return `${count} of 12 times it left, and sprang ${sprung}`
  },
}
// While it is away it must never stand there for good because someone stays near it.
const sendAway = m => { m.go(); m.brain().own('Director').set('Wants', true); need(m.until(h => h.stage === 'Away', 5), 'it never went away') }
for (const preset of ['Calm', 'Normal', 'Relentless']) CHECKS[`away: someone who keeps following it, ${preset}`] = () => {
  const m = hunt({ player: [0, 0, 60], preset, seed: 4 })
  sendAway(m)
  let stood = m.where(), still = 0, longest = 0, next = 0
  // They walk up to 23 studs from it, and stop there looking at it.
  const turned = m.until(h => {
    const at = m.where(), p = m.at()
    if (m.time >= next) { next = m.time + 0.5; const far = flat(at, p); if (far > 23) m.goTo([at[0] + (p[0] - at[0]) / far * 20, 0, at[2] + (p[2] - at[2]) / far * 20]); else m.put(p) }
    if (flat(at, stood) < 1) still += TICK; else { still = 0; stood = at }
    longest = Math.max(longest, still)
    return h.job === 'Chase' || h.job === 'Grab'
  }, 240)
  need(turned && m.time < 40, `turned on them after ${m.time.toFixed(0)} s; stood still for ${longest.toFixed(0)} s`)
  need(longest < 20, `it stood still for ${longest.toFixed(0)} s`)
  return `turned on them after ${m.time.toFixed(0)} s, stood still for ${longest.toFixed(0)} s at most`
}
CHECKS['away: comes back though someone stays near, unseen'] = () => {
  const took = []
  for (const seed of [1, 2, 3]) {
    const m = hunt({ player: [0, 0, 60], seed }), c = k => m.hunt().config.get(k)
    sendAway(m)
    need(m.until(h => h.stage === 'Away' && !h.going && m.time > 3, 60), 'it never got there')
    // Behind a wall, near enough to keep their menace full.
    const at = m.where(), spot = Array.from({ length: 72 }, (_, k) => [at[0] + Math.cos(k * 5 * Math.PI / 180) * (20 + k % 3 * 8), 0, at[2] + Math.sin(k * 5 * Math.PI / 180) * (20 + k % 3 * 8)])
      .find(p => rules.cast(solid, [p[0], 3, p[2]], at.map((v, k) => v - (k === 1 ? 3 : p[k]))) && !solid.some(o => rules.away(o, [p[0], 3, p[2]]) < 2))
    m.put(spot || [at[0] + 20, 0, at[2]])
    const from = m.time
    need(m.until(h => { m.brain().own('Director').own('Menace').entries().forEach(([k]) => m.brain().own('Director').own('Menace').set(k, 100)); return h.stage === 'Front' }, c('AwayMax') + c('AwayOver') + 50), `seed ${seed}: it never came back`)
    took.push(m.time - from)
  }
  return `back after ${took.map(t => t.toFixed(0)).join(', ')} s`
}

// Ten minutes with a player walking about, on each preset.
for (const preset of ['Calm', 'Normal', 'Relentless']) for (const half of [1, 2]) CHECKS[`ten minutes, ${preset} ${half}`] = () => {
  const m = hunt({ player: [60, 0, 20], preset, seed: 20 + half })
  m.roam(true)
  const jobs = {}, body = { deep: 0 }, offset = rules.stands(data.config)
  let full = 0, longest = 0, none = 0, alone = 0, away = 0, visits = 0, chases = 0, deaths = 0, still = 0, stuck = 0, jump = 0, foot = -9, last = m.where(), before = {}, health = 100, stood = last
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
    if (h.ceiling !== 'Down' && before.ceiling !== 'Down') jump = Math.max(jump, Math.hypot(...at.map((v, k) => v - last[k])) / TICK) // (it falls faster than it runs)
    // On the floor, away from the foot of a climb (those reach into the walls in the game's own routes: check_proving_grounds.mjs).
    // Or just turned back from one.
    if (m.track()?.some(p => p[1] > offset + 0.5 && flat(p, at) < 7)) foot = m.time
    if (Math.abs(at[1] - offset) < 0.3 && h.job !== 'Grab' && Math.round(m.time * 60) % 10 === 0 && m.time - foot > 1) for (const part of solid) { const deep = rules.RADIUS - rules.away(part, at); if (deep > body.deep) { body.deep = deep; body.at = `${at.map(v => v.toFixed(0))} in ${part.group} ${part.name}` } }
    health = m.health(); before = h; last = at
  }
  const told = `${chases} chases, ${deaths} caught, away ${visits} times for ${away.toFixed(0)} s; longest full menace ${longest.toFixed(0)} s, longest far off ${alone.toFixed(0)} s; stuck ${stuck.toFixed(1)} s; fastest ${jump.toFixed(0)}; ${body.deep.toFixed(1)} into ${body.at || 'nothing'}; ${Object.entries(jobs).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${k} ${Math.round(v / 6)}%`).join(' ')}`
  need(visits >= 2, `it hardly ever let up: ${told}`)
  need(longest <= m.hunt().config.get('PeakTime') + 46, `no break in time: ${told}`)
  // At most: the walk away, the longest rest, the wait for a hint, and a minute to walk there.
  const c = k => m.hunt().config.get(k), most = 45 + c('AwayMax') + Math.max(c('Cooldown'), c('HintAfter')) + 60
  need(alone < most, `it lost them for good: ${told}`)
  need(body.deep < 1, `it cut ${body.deep.toFixed(1)} studs into ${body.at}: ${told}`)
  need(jump < 45, `it jumped: ${told}`)
  need(stuck < 4, `stuck, ${body.stuck}: ${told}`)
  return told
}

if (isMainThread) {
  const words = process.argv.slice(2), names = Object.keys(CHECKS).filter(n => !words.length || words.some(w => n.includes(w))).sort((a, b) => b.startsWith('ten') - a.startsWith('ten')), started = performance.now()
  let wrong = 0
  await Promise.all(Array.from({ length: +process.env.CHECK_WORKERS || 8 }, async () => {
    for (let name, from; name = names.shift();) await new Promise(done => new Worker(new URL(import.meta.url), { workerData: (from = performance.now(), name) })
      .on('message', ({ bad, text }) => { if (bad) wrong++; console.log(`${bad ? 'WRONG' : 'ok   '} ${name}: ${text} (${Math.round((performance.now() - from) / 1000)} s)`) })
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
