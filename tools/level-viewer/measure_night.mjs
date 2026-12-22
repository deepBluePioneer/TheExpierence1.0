// Counts in the real Hunt what night.mjs can't know from settings: how often it sees someone at work, and whether they
// get away. Writes night_monster.json. Run it again after changing the monster:
//     node measure_night.mjs          about a minute and a half, in museums of its own
//     node measure_night.mjs --fit    after changing night.mjs only: just the last step, a few seconds
// Last, it plays the same work in night.mjs and sets fit: how much more often it must be seen there for as many chases.
// Someone does the night's work alone: takes a painting down, walks it to the easel, stands wiping, hangs it back. When
// the monster comes for them they notice after 0.4 s and run for the nearest hiding place it isn't nearer to. In half
// of the runs they also hide whenever the lights flicker (careful).
import fs from 'node:fs'
import { createRequire } from 'node:module'
import { Worker, isMainThread, workerData, parentPort } from 'node:worker_threads'
import { makeLevel, fitOut, artList } from './make_level.mjs'
import { createMonster, FILES } from './monster.mjs'
import { museumLevel } from './museum.mjs'
import { FROM, defaults, numbersOf, placeOf, playNight } from './night.mjs'

const here = new URL('.', import.meta.url), W = createRequire(import.meta.url)('./walls.js')
const read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
const TICK = 1 / 60, MINUTES = 10, PRESETS = ['Calm', 'Normal', 'Relentless'], MUSEUMS = [[21, 8], [22, 15], [23, 15], [24, 30], [25, 8], [26, 30]]
const WIPE = 14, FUMBLE = 2.5, NOTICE = 0.4, STAY = 10, NEXT_DOOR = 70, FLICKER = 60
const flat = (a, b) => Math.hypot(a[0] - b[0], a[2] - b[2])

function watch({ layout, art, preset, seed, careful }) {
  const L = fitOut(JSON.parse(layout), W, art), place = placeOf(L, W.PROPS), data = museumLevel(L, W.PROPS, W.CRAFTS), sources = Object.fromEntries(FILES.map(f => [f, read(f)]))
  const start = data.stations[0], far = data.stations.reduce((a, b) => Math.abs(flat(a.at, start.at) - 120) <= Math.abs(flat(b.at, start.at) - 120) ? a : b)
  const m = createMonster({ data, sources, behavior: 'Hunt', at: far.at, player: start.at, limbs: false, seed, preset })
  const spot = ({ at, space }) => [at[0], L.walls.floorAt(place.names[space], Math.floor(at[0] / L.tile), Math.floor(at[1] / L.tile)) ?? m.at()[1], at[1]]
  const time = {}, seen = {}, chases = [], ways = []
  let t = 0, job = 'pick', piece, wait = 0, chase, noticed = 0, fled, hid = 0, away = 0, was = 'Sweep', caught = 0, dead = false, done = 0, warned = 0, hidden = 0, inside = false, pulled = -9
  const todo = [...place.art]
  const nearest = list => { const p = m.at(), at = { space: place.spaceAt([p[0], p[2]]), at: [p[0], p[2]] }; return at.space === undefined ? undefined : list.reduce((best, q) => { const d = place.between(at, q)[0]; return d < best[0] ? [d, q] : best }, [Infinity])[1] }
  const walk = to => { if (m.goTo(spot(to))) { const p = m.at(); ways.push([place.between({ space: place.spaceAt([p[0], p[2]]) ?? to.space, at: [p[0], p[2]] }, to)[0], t]); return true } }
  for (let n = 0; n < MINUTES * 3600; n++) {
    m.step(TICK); t += TICK
    const h = m.hunt(), p = m.at(), ball = m.ball.props.CFrame.Position.all, after = h.job === 'Chase' || h.job === 'Grab' || h.job === 'Hunt'
    if (h.stage === 'Away') away += TICK
    if (m.health() <= 0) {
      if (!dead) { dead = true; inside = false; caught++; if (chase) { chases.push({ ...chase, caught: true, long: t - chase.t }); chase = undefined } }
      job = 'pick'; fled = undefined; wait = 1; was = h.job
      continue
    }
    dead = false
    const mine = place.spaceAt([p[0], p[2]]), its = place.spaceAt([ball[0], ball[2]]), how = m.hidden() ? 'hidden' : m.moving() ? 'moving' : 'still', d = flat(p, ball)
    const where = mine === its ? 'same' : d < NEXT_DOOR ? 'next' : 'far', key = `${where} ${how}`
    if (inside && !m.hidden()) { inside = false; pulled = t; fled = undefined; noticed = t + 1.5; warned = t + 5 } // pulled out: up, and off again
    if (!chase) time[key] = (time[key] || 0) + TICK
    if (after && !chase) {
      const found = t - pulled < 2 ? `${where} hidden` : key
      chase = { t, d, where, how }; seen[found] = (seen[found] || 0) + 1; noticed = Math.max(noticed, t + NOTICE)
    }
    if (!after && chase && !m.held()) { chases.push({ ...chase, caught: false, long: t - chase.t }); chase = undefined; hid = t + STAY }
    was = h.job
    if (m.hidden()) hidden += TICK
    const flickers = careful && d < FLICKER && t > warned
    if ((chase && t > noticed || !chase && flickers) && !fled && !m.hidden() && !m.held()) {
      const at = { space: mine, at: [p[0], p[2]] }, it = { space: its, at: [ball[0], ball[2]] }
      const best = mine === undefined ? undefined : m.cabinets.map(c => ({ c, to: { space: place.spaceAt([c.exit[0], c.exit[2]]), at: [c.exit[0], c.exit[2]] } })).filter(o => o.to.space !== undefined)
        .map(o => ({ ...o, d: place.between(at, o.to)[0], its: its === undefined ? 1e9 : place.between(it, o.to)[0] })).filter(o => o.d < 60 && o.its > o.d).sort((a, b) => a.d - b.d)[0]
      if (best && m.goTo(best.c.exit)) fled = best.c
      else if (!chase) { warned = t + 5; continue }
      else { const to = data.stations.filter(s => flat(s.at, p) < flat(s.at, ball)).sort((a, b) => flat(a.at, p) - flat(b.at, p)).find(s => flat(s.at, p) > 25); fled = to && m.goTo(to.at) ? 'run' : 'stuck' }
      if (piece) { todo.push(piece); piece = undefined }
      if (!chase) hid = t + 60
    }
    if (fled) {
      if (typeof fled === 'object' && !m.hidden() && flat(p, fled.exit) < 3) { m.hide(fled); inside = !!m.hidden() }
      if (!chase && (t > hid || careful && m.hidden() && d > FLICKER)) { if (careful) warned = t + 10; if (m.hidden()) m.unhide(); inside = false; fled = undefined; job = 'pick'; wait = 0 }
      else if (chase && fled === 'run' && !m.moving()) fled = undefined
      continue
    }
    if (chase || m.moving() || (wait -= TICK) > 0) continue
    if (job === 'pick') { piece = nearest(todo); if (!piece) break; todo.splice(todo.indexOf(piece), 1); if (walk(piece)) job = 'lift'; else wait = 0.1 }
    else if (job === 'lift') { wait = FUMBLE; job = 'carry' }
    else if (job === 'carry') { const e = nearest(place.easels); if (e && walk(e)) job = 'wipe'; else job = 'pick' }
    else if (job === 'wipe') { wait = WIPE; job = 'hang' }
    else if (job === 'hang') { job = walk(piece) ? 'next' : 'pick' }
    else { wait = FUMBLE; done++; job = 'pick' }
  }
  // How much further it is to walk than in straight lines from doorway to doorway.
  const nav = [...data.navs.values()].at(-1), person = { radius: 1.5, height: 5, spacing: 12, cost: 1e9 }, off = []
  for (let k = 0; k + 7 < place.art.length && off.length < 40; k += 7) { const a = place.art[k], b = place.art[k + 7], way = nav(person, spot(a), spot(b)), straight = place.between(a, b)[0]; if (way && straight > 20) off.push(way.reduce((sum, w, i) => i ? sum + flat(w.p, way[i - 1].p) : 0, 0) / straight) }
  return { preset, careful, hidden: hidden / t, minutes: t / 60, time, seen, chases, away: away / t, caught, done, off }
}

if (isMainThread) {
  const file = new URL('night_monster.json', here), sources = Object.fromEntries(FROM.map(f => [f, read(f)]))
  const fit = (odds, places) => {
    for (const [preset, o] of Object.entries(odds.presets)) {
      const want = o.real.greedy.chases + o.real.careful.chases
      o.fit = 1
      for (let turn = 0; turn < 5; turn++) {
        const numbers = numbersOf(sources, odds)
        let got = 0
        for (const plan of ['greedy', 'careful']) { let chases = 0, minutes = 0; for (const place of places) for (let k = 0; k < 12; k++) { const r = playNight(place, { ...defaults(), preset, plan, crew: 1, patience: 10, respawn: 'elevator' }, numbers, 500 + k); chases += r.chases; minutes += r.minutes } got += chases / minutes * 10 }
        console.log(preset, `fit ${o.fit.toFixed(2)}: ${(got / 2).toFixed(1)} chases in ten minutes, ${(want / 2).toFixed(1)} in Hunt`)
        if (Math.abs(got / want - 1) < 0.03) break
        o.fit = +(o.fit * (want / got) ** 1.5).toFixed(3)
      }
    }
    fs.writeFileSync(file, JSON.stringify(odds, null, 1) + '\n')
  }
  const from = performance.now(), art = await artList(), layouts = await Promise.all(MUSEUMS.map(([seed, rooms]) => makeLevel(seed, rooms)))
  const places = layouts.map(layout => placeOf(fitOut(JSON.parse(layout), W, art), W.PROPS))
  if (process.argv.includes('--fit')) { fit(JSON.parse(fs.readFileSync(file)), places); process.exit() }
  const jobs = PRESETS.flatMap(preset => [false, true].flatMap(careful => layouts.map((layout, k) => ({ layout, art, preset, careful, seed: k + 1 })))), runs = []
  await Promise.all(Array.from({ length: 7 }, async () => { for (let job; job = jobs.shift();) runs.push(await new Promise((done, fail) => new Worker(new URL(import.meta.url), { workerData: job }).on('message', done).on('error', fail))) }))
  const sum = list => list.reduce((a, b) => a + b, 0), round = (v, n = 3) => +v.toFixed(n), presets = {}
  for (const preset of PRESETS) {
    const mine = runs.filter(r => r.preset === preset), chases = mine.flatMap(r => r.chases), minutes = sum(mine.map(r => r.minutes))
    const rate = key => { const time = sum(mine.map(r => r.time[key] || 0)); return round(time ? sum(mine.map(r => r.seen[key] || 0)) / time : 0, 4) }, took = caught => chases.filter(c => c.caught === caught).map(c => round(c.long, 1)).sort((a, b) => a - b)
    presets[preset] = {
      seen: Object.fromEntries(['same', 'next'].map(where => [where, Object.fromEntries(['moving', 'still', 'hidden'].map(how => [how, rate(`${where} ${how}`)]))])),
      caught: round(chases.filter(c => c.caught).length / Math.max(1, chases.length)), catchTimes: took(true), escapeTimes: took(false),
      // What the simulated night should come out near (check_night.mjs), for ten minutes alone.
      real: Object.fromEntries([['greedy', false], ['careful', true]].map(([plan, careful]) => {
        const some = mine.filter(r => r.careful === careful), all = sum(some.map(r => r.minutes)), ten = of => round(sum(some.map(of)) / all * 10, 1), share = of => round(sum(some.map(r => of(r) * r.minutes)) / all, 2)
        return [plan, { chases: ten(r => r.chases.length), caught: ten(r => r.caught), done: ten(r => r.done), away: share(r => r.away), hidden: share(r => r.hidden) }]
      })),
    }
    console.log(preset, JSON.stringify(presets[preset]).slice(0, 700))
    if (process.argv.includes('-v')) for (const c of chases) console.log('  ', c.where, c.how, c.d.toFixed(0), c.caught, c.long.toFixed(1))
  }
  const off = runs.flatMap(r => r.off).sort((a, b) => a - b)
  fit({ about: 'Counted in Hunt by measure_night.mjs: seen is how often a second, by where someone is and what they do', detour: round(off[off.length >> 1]), museums: MUSEUMS, presets }, places)
  console.log(`detour ${off[off.length >> 1]?.toFixed(2)}; ${Math.round((performance.now() - from) / 1000)} s`)
} else parentPort.postMessage(watch(workerData))
