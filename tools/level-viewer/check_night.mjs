// Checks the simulated night (night.mjs), with the real monster in it (hunter.mjs): that its sums add up, that everyone stays where
// they can be, and that its rules do what they say. About two minutes, on 8 cores:
//     node check_night.mjs [words]     only the checks with one of these words in their names
import fs from 'node:fs'
import { createRequire } from 'node:module'
import { fork } from 'node:child_process' // not worker threads: those slow each other down
import { makeLevel, fitOut, artList } from './make_level.mjs'
import { FILES, lairOf } from './hunter.mjs'
import { FROM, STEP, TUNES, balanced, createNight, defaults, middleOf, museumFor, numbersOf, placeOf, playNight, playRow, stays } from './night.mjs'

const isMain = !process.send, given = isMain ? undefined : await new Promise(ok => process.once('message', ok)) // the museums, first of all
const here = new URL('.', import.meta.url), W = createRequire(import.meta.url)('./walls.js'), from = performance.now()
const read = file => { const changed = new URL(`monster/${file}`, here); return fs.readFileSync(fs.existsSync(changed) ? changed : new URL(`../../src/${file}`, here), 'utf8') }
const texts = files => Object.fromEntries(files.map(f => [f, read(f)])), numbers = numbersOf(texts(FROM)), sources = texts(FILES)
const MUSEUMS = [[21, 8], [22, 15], [23, 15], [24, 30], [25, 8], [26, 30]] // seed, rooms
// Each museum is put together when a check first looks at it.
const lazy = make => { const all = MUSEUMS.map(() => undefined); return new Proxy(all, { get: (t, k) => typeof k === 'string' && /^\d+$/.test(k) && k < t.length ? t[k] ??= make(+k) : Reflect.get(t, k) }) }
const levels = lazy(k => fitOut(JSON.parse(given.levels[k]), W, given.art)), lairs = lazy(k => lairOf(levels[k], W.PROPS, W.CRAFTS, sources)), places = lazy(k => placeOf(levels[k], W.PROPS, lairs[k]))
const need = (so, text) => { if (!so) throw Error(text) }
const nights = (rules, many = 1, on = places) => on.flatMap((place, p) => Array.from({ length: many }, (_, k) => playNight(place, { ...defaults(), ...rules }, numbers, p * 100 + k + 1)))
const mean = list => list.reduce((a, b) => a + b, 0) / list.length

const CHECKS = {
  'nothing is lost: every painting is somewhere, every dollar is paid or lost': () => {
    for (const plan of ['greedy', 'careful', 'target']) for (const [k, place] of places.slice(0, 2).entries()) {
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
    return 'two museums, three plans, ten times a second'
  },
  'everyone stays on the floor, at the game\'s speeds': () => {
    let steps = 0, fast = 0, quick = 0
    for (const [k, place] of places.entries()) {
      need(place.easels.every(e => place.rooms.includes(e.space)), 'an easel stands in a corridor')
      for (const spots of [place.art, place.easels, place.hides, [place.start]]) need(spots.every(place.onFloor), `museum ${k + 1}: a spot is off the floor`)
      const preset = Object.keys(numbers.presets)[k % 3], night = createNight(place, { ...defaults(), ...balanced(3), lives: 0, crew: 3, preset, plan: k % 2 ? 'greedy' : 'careful', patience: 15 }, numbers, k + 1), { state } = night, { beast } = state
      while (!state.over) {
        const was = state.crew.map(o => ({ at: [...o.at], doing: o.doing, held: o.held })), it = [...beast.at], up = beast.hunt?.ceiling
        night.step(STEP)
        for (const [n, o] of state.crew.entries()) {
          steps++
          need(place.onFloor(o), `player ${n + 1}, ${o.doing}, is off the floor of ${place.names[o.space]} at ${o.at.map(v => v.toFixed(1))} (museum ${k + 1}, ${preset})`)
          if (was[n].doing === 'out' || was[n].doing === 'hidden') continue // coming back, or pulled out
          const speed = Math.hypot(o.at[0] - was[n].at[0], o.at[1] - was[n].at[1]) / STEP
          need(speed < 16.01, `player ${n + 1} at ${speed.toFixed(1)} studs a second (${preset})`)
          fast = Math.max(fast, speed)
        }
        if (!beast.hunt || !up && up !== undefined) continue
        const speed = Math.hypot(beast.at[0] - it[0], beast.at[1] - it[1]) / STEP
        if (up !== undefined) { quick = Math.max(quick, speed); need(speed < 45, `the monster at ${speed.toFixed(0)} studs a second, ${beast.hunt.job} (museum ${k + 1}, ${preset})`) }
        need(place.spaceAt(beast.at) !== undefined, `the monster is outside, at ${beast.at.map(v => v.toFixed(1))} (museum ${k + 1}, ${preset})`)
      }
    }
    return `${steps.toLocaleString('en-US')} places looked at; players up to ${fast.toFixed(0)} studs a second, the monster up to ${quick.toFixed(0)}`
  },
  'the crew the monster meets is where the night has it': () => {
    let far = 0, held = 0, pulled = 0
    for (const [k, place] of places.slice(0, 4).entries()) {
      const night = createNight(place, { ...defaults(), crew: 4, quiet: 0, build: 0, preset: 'Relentless', patience: 12 }, numbers, k + 1), { state } = night
      while (!state.over) {
        night.step(STEP)
        for (const [n, p] of state.crew.entries()) {
          const one = night.hunter.monster.crew[n]
          if (p.doing === 'out' || p.doing === 'gone' || !one.here() || p.doing === 'hidden' || p.stun > state.time) continue
          const at = one.at(), off = Math.hypot(at[0] - p.at[0], at[2] - p.at[1])
          if (!p.held) far = Math.max(far, off); else held++
          need(p.held || off < 6, `player ${n + 1}, ${p.doing}, is ${off.toFixed(1)} studs from where the monster has them`)
        }
        if (state.beast.hunt?.thrown.some(Boolean)) pulled++
      }
    }
    need(held, 'nobody was ever held')
    return `at most ${far.toFixed(1)} studs apart; pulled out of a cabinet ${pulled} times`
  },
  'its numbers can be tuned while the night plays, and it comes at them as they say': () => {
    const { hunt } = numbers.presets.Normal
    for (const [, list] of TUNES) for (const { key, min, max } of list) need(hunt[key] >= min && hunt[key] <= max, `${key} is ${hunt[key]}, its slider goes from ${min} to ${max}`)
    const went = {}
    for (const kind of ['Straight', 'Around']) { // of those it sees from afar: how many it goes round, within a second
      let all = 0, round = 0
      for (let seed = 1; seed <= 3; seed++) {
        const night = createNight(places[3], { ...defaults(), crew: 3, quiet: 0, build: 0, patience: 15, tune: { 'Approaches.Straight': 0, 'Approaches.Aside': 0, 'Approaches.Around': 0, [`Approaches.${kind}`]: 1 } }, numbers, seed), { state } = night
        let was, until = 0
        while (!state.over) {
          night.step(STEP)
          const { chase, hunt: h, at } = state.beast
          if (chase !== was) { was = chase; until = chase && Math.hypot(chase.who.at[0] - at[0], chase.who.at[1] - at[1]) > 24 ? state.time + 1.2 : 0; if (until) all++ }
          if (until && h.doing === 'Around') { round++; until = 0 } else if (state.time > until) until = 0
        }
      }
      went[kind] = round / all
    }
    need(went.Around > 0.25 && went.Straight < 0.1, `goes round ${JSON.stringify(went)}`)
    const blind = createNight(places[0], { ...defaults(), crew: 3, quiet: 0, build: 0, patience: 10 }, numbers, 2)
    for (const key of ['SightRange', 'WalkLoudness']) blind.hunter.tune(key, 0.01)
    while (!blind.state.over) blind.step(STEP)
    const open = playNight(places[0], { ...defaults(), crew: 3, quiet: 0, build: 0, patience: 10 }, numbers, 2)
    need(blind.state.chases < open.chases, `nearly blind and deaf: ${blind.state.chases} chases, ${open.chases} as it is`)
    return `sent round, it goes round ${Math.round(went.Around * 100)}% of those it sees from afar, else ${Math.round(went.Straight * 100)}%; nearly blind and deaf ${blind.state.chases} chases, else ${open.chases}`
  },
  'locked rooms: nobody gets in before the key does': () => {
    let opened = 0, all = 0, dropped = 0, handed = 0, kept = 0
    for (const [k, place] of places.slice(1, 5).entries()) for (const [crew, preset] of [[2, 'Relentless'], [6, 'Normal']]) {
      let held, was
      for (let n = 0; n < 2; n++) { // the second night goes on in the same museum
        const night = createNight(place, { ...defaults(), ...balanced(crew), crew, preset, lives: 0, quiet: 0, build: 0, breather: 0, patience: 20 }, numbers, k * 10 + crew + n, held), { state } = night, shut = () => new Set(state.locks.filter(l => l.stage !== 'used').map(l => l.room))
        if (n) { need(state.locks.every((l, i) => l.stage === was[i]), 'what was opened is shut again, or a found key is hidden again'); kept += was.filter(s => s === 'used').length }
        const finder = new Map()
        while (!state.over) {
          const before = state.locks.map(l => l.stage)
          night.step(STEP)
          const closed = shut()
          if (state.beast.hunt) need(!closed.has(place.spaceAt(state.beast.at)), `the monster is in the locked ${place.names[place.spaceAt(state.beast.at)]}`)
          for (const who of state.crew) need(!closed.has(who.space), `player ${who.id + 1} is in the locked ${place.names[who.space]}`)
          for (const [i, l] of state.locks.entries()) {
            need((l.stage === 'held') === !!(l.by && l.stage !== 'dropped'), `a key ${l.stage}, by ${l.by?.id}`)
            if (l.stage === 'held') { need(!['out', 'gone'].includes(l.by.doing), 'someone who is out has a key'); if (finder.has(i) && finder.get(i) !== l.by) handed++; finder.set(i, l.by) }
            if (l.stage === 'dropped' && before[i] === 'held') dropped++
            if (l.stage === 'hidden') need(state.art[l.art].stage === 'webbed', 'its painting is down and its key still hidden')
          }
        }
        if (!n) { opened += state.opened; all += state.locks.length }
        held = night.keep(); was = held.locks
      }
    }
    need(opened > all * 0.3 && dropped > 0, `${opened} of ${all} opened, ${dropped} keys dropped, ${handed} taken on by another`)
    return `${opened} of ${all} opened in 20 minutes, ${dropped} keys lost to the monster, ${handed} of them brought by someone else; ${kept} still open the next night`
  },
  'pacing: quiet first, then building up, with a breather after a catch': () => {
    let early = 0, late = 0, soonest = Infinity
    for (const [k, place] of places.entries()) for (const crew of [[1, 3, 6][k % 3]]) for (const preset of [Object.keys(numbers.presets)[(k >> 1) % 3]]) {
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
    for (const r of nights({ ...balanced(4), crew: 4, breather: 0, lives: 0, patience: 20 }, 2, places.slice(0, 5))) { early += r.hunts.slice(4, 8).reduce((a, b) => a + b, 0); late += r.hunts.slice(14, 18).reduce((a, b) => a + b, 0) }
    need(late > early * 1.3, `${early} chases early, ${late} late`)
    return `no chase in the quiet start, none sooner than ${soonest.toFixed(0)} s after a catch, ${(late / early).toFixed(1)} x as many chases once built up`
  },
  'the museum is kept, or not, as its rule says': () => {
    const left = { over: 'left', out: 0 }, some = { over: 'left', out: 1 }, none = { over: 'out', out: 3 }, done = { over: 'done', out: 0 }, said = (museum, nights = 1) => [left, some, none, done].map(r => +!!stays({ museum, daily: 2 }, r, nights)).join('')
    for (const [museum, nights, want] of [['night', 1, '0000'], ['all', 1, '1000'], ['any', 1, '1100'], ['day', 1, '1110'], ['day', 2, '0000']]) need(said(museum, nights) === want, `${museum}, night ${nights}: ${said(museum, nights)}, not ${want}`)
    // The next night goes on where the last one stopped: the same paintings up, not paid again, and rooms still known.
    const rules = { ...defaults(), ...balanced(3), crew: 3, plan: 'target', target: 25 }, [place] = places, one = createNight(place, rules, numbers, 1)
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
    const row = playRow(place, { ...rules, museum: 'day', fine: 0, target: 10 }, numbers, 3, 4)
    need(row.nights.length === 4 && row.museums.reduce((a, m) => a + m.nights, 0) === 4 && row.museums.every(m => m.nights <= rules.daily), JSON.stringify(row.museums))
    return `a night after ${kept.restored.length} restored paintings goes on from there`
  },
  'the same seed is the same night, another is not': () => {
    const [a, b, c] = [5, 5, 6].map(seed => JSON.stringify(playNight(places[1], defaults(), numbers, seed)))
    need(a === b && a !== c, 'it is not')
  },
  'the page\'s workers are sent all a night needs': () => {
    const { L, PROPS, lair } = structuredClone(museumFor(levels[0], W.PROPS, lairs[0])), night = place => JSON.stringify(playNight(place, { ...defaults(), crew: 3 }, structuredClone(numbers), 9))
    need(night(placeOf(L, PROPS, lair)) === night(places[0]), 'their nights are others')
  },
  'each rule does what it says: fines, heavy paintings, wiping, more players': () => {
    const base = { crew: 2, patience: 15 }, some = places.slice(0, 3), all = more => nights({ ...base, ...more }, 2, some), now = all({}), of = (list, key) => mean(list.map(r => r[key]))
    need(now.every(r => r.lost === 0 && r.over !== 'out'), 'being caught costs something as the game is now')
    const fined = all({ fine: 25 }), heavy = all({ heavy: 60 }), many = all({ crew: 4 }), slow = all({ wipe: 40 })
    need(fined.every(r => r.lost > 0 || !r.caught) && of(fined, 'fees') < of(now, 'fees'), `a fine leaves ${of(fined, 'fees')} of ${of(now, 'fees')}`)
    need(of(heavy, 'restored') < of(now, 'restored'), 'heavy paintings slow nobody down')
    need(of(slow, 'restored') < of(now, 'restored') * 0.8, 'slower wiping changes nothing')
    need(of(many, 'restored') > of(now, 'restored') * 1.4, 'more players get no more done')
    // Bolder, and stronger as the night builds up: it sees further.
    const night = createNight(places[0], { ...defaults(), bold: 50, build: 10, crew: 1 }, numbers, 1), sees = () => night.hunter.monster.hunt().config.get('SightRange'), { hunter } = night
    hunter.strength(0.25, 1); const weak = sees(); hunter.strength(1, 1); const whole = sees(); hunter.strength(1, 1.5)
    need(weak < whole * 0.6 && Math.abs(whole - numbers.presets.Normal.hunt.SightRange) < 1e-6 && sees() > whole * 1.2, `it sees ${weak}, ${whole}, ${sees()}`)
    return `a fine of 25% leaves ${Math.round(of(fined, 'fees') / of(now, 'fees') * 100)}% of the fees, twice the crew restores ${(of(many, 'restored') / of(now, 'restored')).toFixed(1)} x as much`
  },
  'each rule does what it says: lives and going home': () => {
    const base = { crew: 2, patience: 20 }, some = places.slice(0, 3), all = more => nights({ ...base, ...more }, 2, some), of = (list, key) => mean(list.map(r => r[key]))
    const out = all({ lives: 2, preset: 'Relentless' }), target = all({ plan: 'target', target: 15 })
    need(out.every(r => r.caught <= 4 && (r.over !== 'out' || r.caught === 4)) && out.some(r => r.over === 'out'), 'nobody is out after being caught twice')
    need(target.every(r => r.over !== 'left' || r.restored >= 15 && r.restored < 15 + base.crew + 1) && target.filter(r => r.over === 'left').length >= target.length * 0.8, 'nobody goes home at the target')
    const lives = 3, night = createNight(places[1], { ...defaults(), crew: 3, lives, preset: 'Relentless' }, numbers, 4), { state } = night
    while (!state.over) { night.step(STEP); for (const p of state.crew) need((p.caught < lives) === (p.doing !== 'gone'), `caught ${p.caught} times with ${lives} lives, and ${p.doing}`) }
    need(state.crew.every(p => p.doing !== 'gone' || p.caught === lives && !p.piece && !p.easel), 'someone who is out still has something')
    need(all({ lives: 1 }).every(r => r.caught === r.out), 'with one life the first catch is the last')
    const shy = all({ plan: 'careful', lives: 3, preset: 'Relentless' }), brave = all({ lives: 3, preset: 'Relentless' })
    need(of(shy, 'out') < of(brave, 'out') && shy.some(r => r.over === 'left'), 'a careful crew does not go home on its last life')
    return `players out: careful ${of(shy, 'out').toFixed(1)}, greedy ${of(brave, 'out').toFixed(1)} of ${base.crew}`
  },
  'caught players come back in a room they know, without the monster': () => {
    let back = 0, others = 0
    for (const [k, place] of places.slice(0, 4).entries()) for (const preset of ['Normal', 'Relentless']) {
      const night = createNight(place, { ...defaults(), crew: 3, preset, patience: 15 }, numbers, k + 7), { state } = night, been = state.crew.map(() => new Set([place.start.space]))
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
    need(back > 15 && others > back / 2, `only ${back} came back, ${others} outside the elevator`)
    const home = createNight(places[0], { ...defaults(), respawn: 'elevator', patience: 12 }, numbers, 3)
    while (!home.state.over) { home.step(STEP); for (const e of home.state.log) if (e.kind === 'respawn') need(places[0].names[e.space] === 'Elevator', 'not in the elevator') }
    return `${back} times in 8 nights`
  },
  'a small museum can be finished, and they all go home': () => {
    const all = nights({ crew: 6, patience: 120, locks: 6 }, 1, [places[0], places[4]])
    need(all.every(r => r.over === 'done' && r.restored === r.total && r.opened === r.locks), all.map(r => `${r.over} ${r.restored} of ${r.total}`).join(', '))
    return `${all[0].total} paintings by six in ${all.map(r => r.minutes.toFixed(0)).join(', ')} minutes`
  },
}
// The balanced rules: nights shared out one by one, and looked at together.
const CREWS = [1, 2, 4, 6], PLANS = ['greedy', 'careful', 'target'], MANY = { 1: 18, 2: 12, 4: 6, 6: 6 } // nights of each, by the crew: short ones differ most
const balance = ([crew, plan, k]) => playNight(places[k % places.length], { ...defaults(), ...balanced(crew), crew, plan }, numbers, k + 1)
function judge(crew, found) {
  const wins = Object.fromEntries(PLANS.map(n => [n, 0])), pay = list => middleOf(list.map(r => r.paid))
  for (let k = 0; k < MANY[crew]; k++) wins[PLANS.reduce((a, b) => found[b][k].paid > found[a][k].paid ? b : a)]++
  const all = PLANS.flatMap(n => found[n]), long = PLANS.map(n => middleOf(found[n].map(r => r.minutes))), stay = all.flatMap(r => r.stays), ten = stay.filter(m => m >= 10).length / stay.length, most = Math.max(...all.map(r => r.longest))
  const told = `best for ${PLANS.map(n => `${n} ${wins[n]}`).join(', ')} of ${MANY[crew]}; pays ${PLANS.map(n => Math.round(pay(found[n]))).join('/')}; ${long.map(m => m.toFixed(0)).join('/')} minutes, 10 or more for ${Math.round(ten * 100)}% of players; behind someone ${most.toFixed(1)} s at most, ${Math.round(mean(all.map(r => r.trailing)) * 100)}% of a chase; caught ${mean(all.map(r => r.caught)).toFixed(1)} times in ${mean(all.map(r => r.chases)).toFixed(1)} chases`
  need(PLANS.every(n => wins[n] < MANY[crew]), `one plan always wins: ${told}`)
  // Alone it is close, and 18 nights can't tell: over 72, leaving in time paid 8% more than never leaving, and 8 in 10 got ten minutes.
  need(pay(found.target) > pay(found.greedy) * (crew > 1 ? 1 : 0.9), `never leaving pays most: ${told}`)
  need(long.every(m => m >= 10) && ten > (crew > 1 ? 0.75 : 0.65), `too short: ${told}`)
  need(most <= numbers.presets.Normal.hunt.TrailMax + 3, `long behind someone: ${told}`)
  return told
}
if (isMain) {
  const words = process.argv.slice(2), wanted = n => !words.length || words.some(w => n.includes(w)), title = 'the balanced rules: a choice, ten minutes, seldom long on their heels', nights_ = {}
  const jobs = Object.keys(CHECKS).filter(wanted).sort((a, b) => b.startsWith('each') - a.startsWith('each')).map(name => ({ name }))
  if (wanted(title)) jobs.push(...[...CREWS].reverse().flatMap(crew => PLANS.flatMap(plan => Array.from({ length: MANY[crew] }, (_, k) => ({ night: [crew, plan, k] })))))
  const art = await artList(), texts = await Promise.all(MUSEUMS.map(([seed, rooms]) => makeLevel(seed, rooms)))
  let bad = 0
  const say = (wrong, name, text) => { if (wrong) bad++; console.log(`${wrong ? 'WRONG' : 'ok   '} ${name}${text ? `: ${text}` : ''}`) }
  await Promise.all(Array.from({ length: Math.min(7, jobs.length) }, () => new Promise(done => {
    const worker = fork(new URL(import.meta.url), { execArgv: ['--no-warnings', '--max-semi-space-size=64'] })
    worker.send({ art, levels: texts })
    let job, start
    const next = () => { job = jobs.shift(); start = performance.now(); if (job) worker.send(job); else { worker.disconnect(); done() } }
    worker.on('message', ({ wrong, text, result }) => {
      if (job.name) say(wrong, job.name, `${text || ''} (${Math.round((performance.now() - start) / 1000)} s)`)
      else if (wrong) say(true, `a night, ${job.night}`, text)
      else { const [crew, plan, k] = job.night; (nights_[crew] ??= { greedy: [], careful: [], target: [] })[plan][k] = result }
      next()
    }).on('exit', code => { if (job) say(true, job.name || `a night, ${job.night}`, `it stopped, ${code}`); done() })
    next()
  })))
  if (wanted(title)) for (const crew of CREWS) try { say(false, `${title}, ${crew} player${crew > 1 ? 's' : ''}`, judge(crew, nights_[crew])) } catch (e) { say(true, `${title}, ${crew}`, e.message) }
  console.log(bad ? `${bad} wrong` : 'the night adds up', `(${Math.round((performance.now() - from) / 1000)} s)`)
  process.exitCode = bad ? 1 : 0
} else process.on('message', ({ name, night }) => {
  try { process.send(night ? { result: balance(night) } : { text: CHECKS[name]() }) } catch (e) { process.send({ wrong: true, text: e.message + (e instanceof TypeError || e instanceof ReferenceError ? e.stack : '') }) }
})
