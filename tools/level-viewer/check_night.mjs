// Checks the simulated night (night.mjs): that its sums add up, that it comes out near the real Hunt, and that its rules
// do what they say. About half a minute:
//     node check_night.mjs
import fs from 'node:fs'
import { createRequire } from 'node:module'
import { makeLevel, fitOut, artList } from './make_level.mjs'
import { FROM, STEP, createNight, defaults, museumFor, numbersOf, placeOf, playNight } from './night.mjs'

const here = new URL('.', import.meta.url), W = createRequire(import.meta.url)('./walls.js'), from = performance.now()
const read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
const odds = JSON.parse(fs.readFileSync(new URL('night_monster.json', here))), numbers = numbersOf(Object.fromEntries(FROM.map(f => [f, read(f)])), odds)
const art = await artList(), levels = await Promise.all(odds.museums.map(async ([seed, rooms]) => fitOut(JSON.parse(await makeLevel(seed, rooms)), W, art))), [level] = levels, places = levels.map(L => placeOf(L, W.PROPS))
const need = (so, text) => { if (!so) throw Error(text) }
const nights = (rules, many = 8, on = places) => on.flatMap((place, p) => Array.from({ length: many }, (_, k) => playNight(place, { ...defaults(), ...rules }, numbers, p * 100 + k + 1)))
const mean = list => list.reduce((a, b) => a + b, 0) / list.length, ten = (list, of) => mean(list.map(of)) / mean(list.map(r => r.minutes)) * 10

const CHECKS = {
  'nothing is lost: every painting is somewhere, every dollar is paid or lost': () => {
    for (const plan of ['greedy', 'careful', 'target']) for (const [k, place] of places.slice(0, 3).entries()) {
      const night = createNight(place, { ...defaults(), plan, crew: 3, fine: 20, lives: 3, bold: 20, heavy: 40 }, numbers, k + 1), { state } = night
      let before = 0
      while (!state.over) {
        night.step(STEP)
        const counts = night.counts(), up = state.art.filter(a => a.stage === 'restored')
        need(Object.values(counts).every(n => n >= 0) && Object.values(counts).reduce((a, b) => a + b, 0) === place.art.length, `${JSON.stringify(counts)} of ${place.art.length}`)
        need(Math.abs(up.reduce((sum, a) => sum + a.tier.fee, 0) - state.fees - state.lost) < 0.01, `fees ${state.fees} and ${state.lost} lost of ${up.length} paintings`)
        need(state.restored >= before && state.restored === up.length, 'a painting came undone'); before = state.restored
        for (const p of state.crew) if (p.piece) need(p.piece.by === p, 'two hold one painting')
        for (const e of state.easels) if (e.by) need(e.by.easel === e, 'an easel is held by nobody')
        need(state.crew.every(p => p.at.every(Number.isFinite)), 'someone is nowhere')
      }
    }
    return 'three museums, three plans, every quarter second'
  },
  'the same seed is the same night, another is not': () => {
    const [a, b, c] = [5, 5, 6].map(seed => JSON.stringify(playNight(places[1], defaults(), numbers, seed)))
    need(a === b && a !== c, 'it is not')
  },
  'the page\'s workers are sent all a night needs': () => {
    const { L, PROPS } = structuredClone(museumFor(level, W.PROPS)), night = place => JSON.stringify(playNight(place, { ...defaults(), crew: 3 }, structuredClone(numbers), 9))
    need(night(placeOf(L, PROPS)) === night(places[0]), 'their nights are others')
  },
  'near the real Hunt, alone for ten minutes': () => {
    const said = []
    for (const [preset, { real }] of Object.entries(odds.presets)) for (const plan of ['greedy', 'careful']) {
      const all = nights({ preset, plan, crew: 1, patience: 10, respawn: 'elevator' }, 20), got = { chases: ten(all, r => r.chases), caught: ten(all, r => r.caught), done: ten(all, r => r.restored) }, want = real[plan]
      said.push(`${preset} ${plan}: seen ${got.chases.toFixed(1)} (${want.chases}), caught ${got.caught.toFixed(1)} (${want.caught}), restored ${got.done.toFixed(0)} (${want.done.toFixed(0)})`)
      if (!process.argv.includes('-l')) for (const key of ['chases', 'caught', 'done']) need(got[key] > want[key] * 0.6 && got[key] < want[key] * 1.6, `${preset} ${plan}: ${key} ${got[key].toFixed(1)} in ten minutes, ${want[key]} in Hunt`)
    }
    return said.join('\n      ')
  },
  'each rule does what it says': () => {
    const base = { crew: 2, patience: 20 }, some = places.slice(0, 3), all = more => nights({ ...base, ...more }, 12, some), now = all({}), of = (list, key) => mean(list.map(r => r[key]))
    need(now.every(r => r.lost === 0 && r.over !== 'out'), 'being caught costs something as the game is now')
    const fined = all({ fine: 25 }), out = all({ lives: 2 }), bold = all({ bold: 50 }), heavy = all({ heavy: 60 }), many = all({ crew: 4 }), target = all({ plan: 'target', target: 15 }), slow = all({ wipe: 40 })
    need(fined.every(r => r.lost > 0 || !r.caught) && of(fined, 'fees') < of(now, 'fees') * 0.7, `a fine leaves ${of(fined, 'fees')} of ${of(now, 'fees')}`)
    need(out.every(r => r.caught <= 4 && (r.over !== 'out' || r.caught === 4)) && out.some(r => r.over === 'out'), 'nobody is out after being caught twice')
    need(of(bold, 'chases') > of(now, 'chases') * 1.15, `bolder: ${of(bold, 'chases')} chases, ${of(now, 'chases')} without`)
    need(of(heavy, 'restored') < of(now, 'restored'), 'heavy paintings slow nobody down')
    need(of(slow, 'restored') < of(now, 'restored') * 0.8, 'slower wiping changes nothing')
    need(of(many, 'restored') > of(now, 'restored') * 1.4, 'more players get no more done')
    need(target.every(r => r.over !== 'left' || r.restored >= 15 && r.restored < 15 + base.crew + 1) && target.filter(r => r.over === 'left').length > target.length * 0.9, 'nobody goes home at the target')
    const lives = 3, night = createNight(places[1], { ...defaults(), crew: 3, lives }, numbers, 4), { state } = night
    while (!state.over) { night.step(STEP); for (const p of state.crew) need((p.caught < lives) === (p.doing !== 'gone'), `caught ${p.caught} times with ${lives} lives, and ${p.doing}`) }
    need(state.over === 'out' && state.crew.every(p => p.caught === lives && !p.piece && !p.easel), 'a crew that never leaves should run out of lives')
    need(all({ lives: 1 }).every(r => r.caught === r.out), 'with one life the first catch is the last')
    const shy = all({ plan: 'careful', lives: 4 }), brave = all({ lives: 4 })
    need(of(shy, 'out') < of(brave, 'out') * 0.5 && shy.some(r => r.over === 'left'), 'a careful crew does not go home on its last life')
    return `a fine of 25% leaves ${Math.round(of(fined, 'fees') / of(now, 'fees') * 100)}% of the fees; bolder, ${(of(bold, 'chases') / of(now, 'chases')).toFixed(1)} x the chases`
  },
  'caught players come back in a room they know, without the monster': () => {
    let back = 0, others = 0
    for (const [k, place] of places.entries()) for (const preset of ['Normal', 'Relentless']) {
      const night = createNight(place, { ...defaults(), crew: 3, preset }, numbers, k + 7), { state } = night, been = state.crew.map(() => new Set([place.start.space]))
      while (!state.over) {
        const was = state.crew.map(p => p.doing)
        night.step(STEP)
        for (const p of state.crew) if (was[p.id] === 'out' && p.doing !== 'out') { // just back; the monster moves after them
          const e = state.log.findLast(e => e.kind === 'respawn' && e.who === p.id)
          need(e.space !== e.beast && place.rooms.includes(e.space) && been[p.id].has(e.space), `player ${p.id + 1} came back in ${place.names[e.space]}, the monster in ${place.names[e.beast]}`)
          back++; if (e.space !== place.start.space) others++
        }
        for (const p of state.crew) if (p.doing !== 'out') been[p.id].add(p.space)
      }
    }
    need(back > 100 && others > back / 2, `only ${back} came back, ${others} outside the elevator`)
    const home = createNight(places[0], { ...defaults(), respawn: 'elevator' }, numbers, 3)
    while (!home.state.over) { home.step(STEP); for (const e of home.state.log) if (e.kind === 'respawn') need(places[0].names[e.space] === 'Elevator', 'not in the elevator') }
    return `${back} times in ${places.length * 2} nights`
  },
  'a small museum can be finished, and they all go home': () => {
    const all = nights({ crew: 6, patience: 180 }, 4, [places[0]])
    need(all.every(r => r.over === 'done' && r.restored === r.total), all.map(r => `${r.over} ${r.restored} of ${r.total}`).join(', '))
    return `${all[0].total} paintings by six in ${all.map(r => r.minutes.toFixed(0)).join(', ')} minutes`
  },
  'fast enough for hundreds of nights': () => {
    const start = performance.now(), all = nights({ crew: 4 }, 4), each = (performance.now() - start) / all.length
    need(each < 120, `${each.toFixed(0)} ms a night`)
    return `${each.toFixed(0)} ms for ${mean(all.map(r => r.minutes)).toFixed(0)} minutes of four players`
  },
}
let bad = 0
for (const [name, check] of Object.entries(CHECKS)) try { const text = check(); console.log(`ok    ${name}${text ? `: ${text}` : ''}`) } catch (e) { bad++; console.log(`WRONG ${name}: ${e.message}`) }
console.log(bad ? `${bad} wrong` : 'the night adds up', `(${Math.round((performance.now() - from) / 1000)} s)`)
process.exitCode = bad ? 1 : 0
