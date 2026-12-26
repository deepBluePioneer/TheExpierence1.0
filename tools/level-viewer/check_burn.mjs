// Checks the flamethrower's fire (Shared/BurnFeel.lua, Shared/Scorch.lua), as burning.mjs runs them, and what a burnt
// painting does to the night's sums (night.mjs).
//     node check_burn.mjs
import fs from 'node:fs'
import { G, artList, museum } from './make_level.mjs'
import { FILES, lairOf } from './hunter.mjs'
import { FROM, STEP, createNight, defaults, numbersOf, placeOf } from './night.mjs'
import { createBurning } from './burning.mjs'

const read = file => fs.readFileSync(new URL(`../../src/${file}`, import.meta.url), 'utf8'), texts = files => Object.fromEntries(files.map(f => [f, read(f)]))
const need = (so, text) => { if (!so) throw Error(text) }
const dice = seed => () => (seed = seed * 48271 % 2147483647) / 2147483647
// A floor at 0, a wall at z = -10 with a painting, and maybe something in between.
const room = (shield, keeps = true) => (f, w, far) => {
  let best
  const plane = (t, n) => { if (t > 1e-4 && t < (best?.far ?? far)) best = { far: t, n, keeps, at: f.map((v, k) => v + w[k] * t) } }
  if (w[2] < 0) plane((-10 - f[2]) / w[2], [0, 0, 1])
  if (w[1] < 0) plane(-f[1] / w[1], [0, 1, 0])
  if (shield !== undefined && w[2] < 0) plane((shield - f[2]) / w[2], [0, 0, 1])
  return best
}
const L = { hung: [{ o: [0, -10], u: [1, 0], n: [0, 1], a0: -2, a1: 2, y0: 3, y1: 7, bar: 0.2 }] }, FLAME = [0, 5, 4, 0, 0, -1, 28]
const start = (hit = room(), seed = 5) => { const b = createBurning(G.shared, hit, dice(seed)); b.level(L); return b }
const run = (b, seconds, flame, others = {}, fps = 60, each) => { for (let k = 0; k < Math.round(seconds * fps); k++) { b.step(1 / fps, [flame], others); each?.() } }

const CHECKS = {
  'a painting burns until nothing of it, or its worth, is left': () => {
    const b = start(), fee = 300
    let was = 0, worth = fee, half
    run(b, 40, FLAME, {}, 60, () => { const now = b.burn('Painting', 0), left = b.worth(fee, 0); need(now >= was && left <= worth && left >= 0, `it mends: ${was} to ${now}, worth ${worth} to ${left}`); was = now; worth = left; if (now >= 0.5) half ??= left })
    need(was === 1 && worth === 0, `after 40 s of fire ${was} of it is burnt, and it is worth ${worth}`)
    need(half > 0 && half < fee, `half burnt it is worth ${half} of ${fee}`)
    need(!b.alight('Painting', 0), 'it burns on with nothing left')
  },
  'a short touch leaves it burning for a while, and then it goes out': () => {
    const b = start()
    run(b, 2, FLAME); need(b.alight('Painting', 0), 'two seconds of fire don\'t light it')
    run(b, 40); const now = b.burn('Painting', 0)
    need(!b.alight('Painting', 0) && now > 0 && now < 1, `alight: ${b.alight('Painting', 0)}, burnt ${now}`)
  },
  'fire goes through nothing solid, and lights nothing out of reach or not on its wall': () => {
    for (const [name, b, flame, others] of [['a wall between', start(room(-4)), FLAME], ['away from it', start(), [0, 5, 4, 0, 0, 1, 28]], ['too far', start(), [0, 5, 40, 0, 0, -1, 28]], ['taken down', start(), FLAME, { hangs: () => false }]]) {
      run(b, 5, flame, others); need(!b.alight('Painting', 0) && !b.burn('Painting', 0), `${name}: it burns all the same`)
    }
  },
  'the cast burn down to their frames and never further, and keep it': () => {
    const b = start(), cast = [[0, 0, -4]]
    run(b, 60, FLAME, { cast }); const burnt = b.burn('Mascot', 0)
    need(burnt > 0.9 && burnt <= 1, `burnt ${burnt}`)
    run(b, 60, undefined, { cast }); need(b.burn('Mascot', 0) === burnt && !b.alight('Mascot', 0), 'it mends, or burns for ever')
  },
  'the ball monster runs as soon as it burns, and from whose flame it is': () => {
    const b = start(), told = []
    b.onBall = who => told.push(who)
    for (let k = 0; k < 120; k++) b.step(1 / 60, [undefined, FLAME], { ball: [0, 5, -4] })
    need(told.length && told.every(who => who === 1), `told ${told}`)
  },
  'marks stay on what keeps them, and no two pile up on one place': () => {
    const b = start(), s = b.config.get('Scorch')
    run(b, 6, [0, 5, -4, 0, -0.3, -0.954, 28]); const n = b.marks.get('Count'), list = b.marks.get('List').arr
    need(n > 0, 'no mark')
    for (const m of list) need(Math.abs(m.get('NZ') ? m.get('Z') + 10 : m.get('Y')) < 1e-6, 'a mark hangs in the air')
    run(b, 300); need(b.marks.get('Count') === n, 'they fade')
    for (let x = -300; x <= 300; x += 2) run(b, 0.3, [x, 5, -4, 0, -0.3, -0.954, 28])
    const all = b.marks.get('List').arr, close = all.filter((m, i) => all.some((o, j) => j < i && Math.hypot(...['X', 'Y', 'Z'].map(k => m.get(k) - o.get(k))) < s.get('Apart') - 1e-6)).length
    need(all.length > 50, `only ${all.length} marks along 600 studs of wall`)
    need(!close, `${close} of ${all.length} marks lie closer than Apart to another`)
    need(b.marks.get('List').arr.every(m => m.get('Burn') <= 1), `${b.marks.get('Count')} marks`)
    const smooth = start(room(undefined, false)); run(smooth, 5, FLAME); need(!smooth.marks.get('Count'), 'glass and frames keep marks')
    b.clean(); need(!b.marks.get('Count'), 'they can\'t be cleaned')
    return `${all.length} along 600 studs of wall`
  },
  'the same at 30 and 144 frames a second': () => {
    const all = [30, 144].map(fps => { const b = start(); run(b, 4, FLAME, {}, fps); run(b, 3, undefined, {}, fps); return b.burn('Painting', 0) })
    need(Math.abs(all[0] - all[1]) < 0.03, all.join(' against '))
  },
  'a burnt painting is worth nothing in the night, and the sums still add up': async () => {
    const M = museum(21, 8, await artList()), lair = lairOf(M, G.PROPS, G.CRAFTS, texts(FILES)), place = placeOf(M, G.PROPS, lair), night = createNight(place, { ...defaults(), crew: 2, lives: 0, patience: 25 }, numbersOf(texts(FROM)), 3), { state } = night
    let burnt = 0
    for (let k = 0; !state.over; k++) {
      night.step(STEP)
      if (k % 600 === 300 && burnt < 8) { // every minute one of them: whichever, wherever it is by then
        const a = state.art.filter(a => a.stage !== 'burnt' && night.hangs(a.hung))[burnt * 3 % 7]
        if (a) { burnt++; for (const much of [0.3, 0.7, 1]) night.scorch(a.hung, much, fee => Math.floor(fee * (1 - much))) }
      }
      const counts = night.counts()
      need(Object.values(counts).every(n => n >= 0) && Object.values(counts).reduce((a, b) => a + b, 0) + state.burnt === place.art.length, `${JSON.stringify(counts)} and ${state.burnt} burnt of ${place.art.length}`)
      const worth = state.art.filter(a => a.stage === 'restored').reduce((sum, a) => sum + a.tier.fee - a.lost, 0)
      need(Math.abs(worth - state.fees - state.lost) < 0.01, `fees ${state.fees} and ${state.lost} lost, but they are worth ${worth}`)
      need(state.crew.every(p => p.piece?.stage !== 'burnt'), 'somebody carries a burnt one')
      need(state.locks.every((l, n) => l.stage !== 'hidden' || state.art[l.art]?.stage !== 'burnt'), 'a key is lost behind a burnt one')
    }
    need(state.burnt === burnt && burnt > 3, `${state.burnt} burnt of ${burnt}`)
    return `${burnt} burnt in ${Math.round(state.time / 60)} minutes`
  },
}
let bad = 0
for (const [name, check] of Object.entries(CHECKS)) try { const more = await check(); console.log(`ok    ${name}${more ? `: ${more}` : ''}`) } catch (e) { bad++; console.log(`WRONG ${name}: ${e.message}`); if (!(e.message)) console.log(e.stack) }
console.log(bad ? `${bad} WRONG` : 'ok: fire burns, marks and spares what it should')
process.exitCode = bad ? 1 : 0
