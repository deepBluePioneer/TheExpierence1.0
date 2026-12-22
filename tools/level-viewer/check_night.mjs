// Checks the simulated night (night.mjs): that its sums add up, that it comes out near the real Hunt, and that its rules
// do what they say. About half a minute:
//     node check_night.mjs [words]     only the checks with one of these words in their names
import fs from 'node:fs'
import { createRequire } from 'node:module'
import { makeLevel, fitOut, artList } from './make_level.mjs'
import { FROM, STEP, balanced, createNight, defaults, middleOf, museumFor, numbersOf, placeOf, playNight, playRow, stays } from './night.mjs'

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
  'everyone stays on the floor, at the game\'s speeds': () => {
    let steps = 0, fast = 0, rush = 0
    for (const place of places) need(place.easels.every(e => place.rooms.includes(e.space)), 'an easel stands in a corridor')
    for (const [k, place] of places.entries()) for (const spots of [place.art, place.easels, place.hides, [place.start]]) need(spots.every(place.onFloor), `museum ${k + 1}: a spot is off the floor`)
    for (const [k, place] of places.entries()) for (const [preset, { hunt }] of Object.entries(numbers.presets)) {
      const night = createNight(place, { ...defaults(), ...balanced(3), lives: 0, crew: 3, preset, plan: k % 2 ? 'greedy' : 'careful', patience: 20 }, numbers, k + 1), { state } = night
      const most = numbers.game.monsterWalk * hunt.RushPace, all = [state.beast, ...state.crew]
      while (!state.over) {
        const was = all.map(o => ({ at: [...o.at], doing: o.doing, stage: o.stage }))
        night.step(STEP)
        for (const [n, o] of all.entries()) {
          steps++
          need(place.onFloor(o), `${n ? `player ${n}, ${o.doing}` : 'the monster'}, is off the floor of ${place.names[o.space]} at ${o.at.map(v => v.toFixed(1))} (museum ${k + 1}, ${preset})`)
          if (was[n].doing === 'out' || was[n].stage === 'Asleep') continue // coming back, or into the museum
          const speed = Math.hypot(o.at[0] - was[n].at[0], o.at[1] - was[n].at[1]) / STEP
          need(speed < (n ? 16 : most) + 0.01, `${n ? `player ${n}` : 'the monster'} at ${speed.toFixed(1)} studs a second (${preset})`)
          if (n) fast = Math.max(fast, speed); else rush = Math.max(rush, speed)
        }
      }
    }
    return `${steps.toLocaleString('en-US')} places looked at; players up to ${fast.toFixed(0)} studs a second, the monster up to ${rush.toFixed(0)}`
  },
  'the balanced rules leave a choice': () => {
    const said = []
    for (const crew of [1, 2, 4, 6]) {
      const play = more => nights({ crew, ...balanced(crew), ...more }, 10), plans = { greedy: play({}), careful: play({ plan: 'careful' }), target: play({ plan: 'target' }) }, names = Object.keys(plans), wins = Object.fromEntries(names.map(n => [n, 0]))
      plans.greedy.forEach((_, k) => wins[names.reduce((a, b) => plans[b][k].paid > plans[a][k].paid ? b : a)]++)
      const pay = list => middleOf(list.map(r => r.paid)), share = n => wins[n] / plans.greedy.length
      need(names.every(n => share(n) <= 0.8), `one plan nearly always wins with ${crew}: ${JSON.stringify(wins)}`)
      need(pay(plans.target) > pay(plans.greedy) * 1.05, `never leaving pays ${pay(plans.greedy)} with ${crew}, leaving in time ${pay(plans.target)}`)
      said.push(`${crew} players: best for ${names.map(n => `${n} ${Math.round(share(n) * 100)}%`).join(', ')}`)
    }
    return said.join('; ')
  },
  'pacing: quiet first, then building up, with a breather after a catch': () => {
    let early = 0, late = 0, soonest = Infinity
    for (const [k, place] of places.entries()) for (const crew of [1, 3, 6]) for (const preset of Object.keys(numbers.presets)) {
      const rules = { ...defaults(), ...balanced(crew), crew, preset, fine: 0, bold: 0 }, night = createNight(place, rules, numbers, k + 1), { state } = night
      let caught = 0, at = -Infinity, chases = 0
      while (!state.over) {
        night.step(STEP)
        if (state.time < rules.quiet * 60) need(state.beast.stage === 'Asleep' && !state.chases, `awake after ${state.time} s`)
        if (state.chases > chases) { need(state.time - at >= rules.breather - STEP, `a chase ${state.time - at} s after a catch`); soonest = Math.min(soonest, state.time - at); chases = state.chases }
        if (state.caught > caught) { caught = state.caught; at = state.time }
        need(state.crew.every(p => p.caught <= 3), 'caught more than 3 times')
      }
    }
    for (const r of nights({ ...balanced(4), crew: 4, breather: 0, lives: 0, patience: 20 }, 6)) { early += r.hunts.slice(4, 8).reduce((a, b) => a + b, 0); late += r.hunts.slice(14, 18).reduce((a, b) => a + b, 0) }
    need(late > early * 1.3, `${early} chases early, ${late} late`)
    return `no chase in the quiet start, none sooner than ${soonest.toFixed(0)} s after a catch, ${(late / early).toFixed(1)} x as many chases once built up`
  },
  'length: a typical night takes 10 minutes or more': () => {
    const said = []
    for (let crew = 1; crew <= 6; crew++) said.push(`${crew}: ` + ['greedy', 'careful', 'target'].map(plan => {
      const all = nights({ ...balanced(crew), crew, plan }, 8), long = middleOf(all.map(r => r.minutes)), stays = all.flatMap(r => r.stays), ten = stays.filter(m => m >= 10).length / stays.length
      if (process.argv.includes('-l')) return `${long.toFixed(1)} (${Math.round(ten * 100)}%)`
      need(long >= 10, `${crew} players, ${plan}: ${long.toFixed(1)} minutes`)
      need(ten > 0.75, `${crew} players, ${plan}: only ${Math.round(ten * 100)}% of players get 10 minutes`)
      return `${long.toFixed(0)} (${Math.round(ten * 100)}%)`
    }).join('/'))
    return `minutes by crew, greedy/careful/target (players who get 10 minutes)\n      ${said.join('\n      ')}`
  },
  'the museum is kept, or not, as its rule says': () => {
    const left = { over: 'left', out: 0 }, some = { over: 'left', out: 1 }, none = { over: 'out', out: 3 }, done = { over: 'done', out: 0 }, said = (museum, nights = 1) => [left, some, none, done].map(r => +!!stays({ museum, daily: 2 }, r, nights)).join('')
    for (const [museum, nights, want] of [['night', 1, '0000'], ['all', 1, '1000'], ['any', 1, '1100'], ['day', 1, '1110'], ['day', 2, '0000']]) need(said(museum, nights) === want, `${museum}, night ${nights}: ${said(museum, nights)}, not ${want}`)
    // The next night goes on where the last one stopped: the same paintings up, not paid again, and rooms still known.
    const rules = { ...defaults(), ...balanced(3), crew: 3, plan: 'target', target: 40 }, [place] = places, one = createNight(place, rules, numbers, 1)
    while (!one.state.over) one.step(STEP)
    const kept = one.keep(), two = createNight(place, rules, numbers, 2, structuredClone(kept)), { state } = two
    need(kept.restored.length === one.state.restored && two.counts().restored === kept.restored.length && !state.fees && !state.restored, 'what was restored is not kept')
    need(state.crew.every((p, k) => kept.found[k].every(room => p.found.has(room))), 'a room is forgotten')
    while (!state.over) {
      two.step(STEP)
      need(kept.restored.every(k => state.art[k].stage === 'restored'), 'a painting came undone')
      need(Object.values(two.counts()).reduce((a, b) => a + b) === place.art.length, 'paintings are missing')
      need(Math.abs(state.art.filter((a, k) => a.stage === 'restored' && !kept.restored.includes(k)).reduce((sum, a) => sum + a.tier.fee, 0) - state.fees - state.lost) < 0.01, 'an old painting was paid again')
    }
    const row = playRow(place, { ...rules, museum: 'day', fine: 0 }, numbers, 3, 10)
    need(row.nights.length === 10 && row.museums.reduce((a, m) => a + m.nights, 0) === 10 && row.museums.every(m => m.nights <= rules.daily), JSON.stringify(row.museums))
    need(playRow(place, { ...rules, crew: 6, target: 140, museum: 'day', daily: 10, quiet: 10 }, numbers, 4, 6).museums.some(m => m.done === 1), 'a small museum is never finished')
    return `a night after ${kept.restored.length} restored paintings goes on from there`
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
const words = process.argv.slice(2).filter(w => !w.startsWith('-'))
for (const [name, check] of Object.entries(CHECKS)) if (!words.length || words.some(w => name.includes(w))) try { const text = check(); console.log(`ok    ${name}${text ? `: ${text}` : ''}`) } catch (e) { bad++; console.log(`WRONG ${name}: ${e.message}`) }
console.log(bad ? `${bad} wrong` : 'the night adds up', `(${Math.round((performance.now() - from) / 1000)} s)`)
process.exitCode = bad ? 1 : 0
