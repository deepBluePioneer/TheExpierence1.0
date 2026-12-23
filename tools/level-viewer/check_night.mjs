// Checks the simulated night (night.mjs), with the real monster in it (hunter.mjs): that its sums add up, that everyone stays where
// they can be, and that its rules do what they say. About two minutes, on 8 cores:
//     node check_night.mjs [words]     only the checks with one of these words in their names
import fs from 'node:fs'
import { createMonster } from './monster.mjs'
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
  'the monster keeps moving, and does not look at the same place over and over': () => {
    let steps = 0, still = 0, stops = 0, again = 0, turns = 0, longest = 0, idle = 0, away = 0
    for (const [k, place] of places.entries()) {
      const night = createNight(place, { ...defaults(), ...balanced(2), crew: 2, patience: 18 }, numbers, k + 1), { state } = night, { beast } = state
      let was, stand = 0, spots = [], yaw, side = 0
      while (!state.over) {
        night.step(STEP)
        const h = beast.hunt
        if (!h) continue
        const slow = was && Math.hypot(beast.at[0] - was[0], beast.at[1] - was[1]) / STEP < 1.5, busy = h.dangling || h.ambush || ['Lurk', 'Spring'].includes(h.terror.phase) || ['Chase', 'Grab', 'Gather', 'Flank', 'CheckHiding'].includes(h.job)
        was = [...beast.at]; steps++
        idle = slow && h.stage === 'Away' && !h.ambush && h.job === 'Away' ? idle + STEP : 0; away = Math.max(away, idle) // hanging from a ceiling too
        if (!slow || busy) { if (slow) still++; stand = side = 0; yaw = undefined; continue }
        still++; stand += STEP; longest = Math.max(longest, stand)
        const look = night.hunter.monster.ball.attributes.HuntLook, now = Math.atan2(look.X, look.Z), by = yaw === undefined ? 0 : Math.atan2(Math.sin(now - yaw), Math.cos(now - yaw))
        yaw = now
        if (Math.abs(by) > 0.02) { if (side === -Math.sign(by)) turns++; side = Math.sign(by) }
        if (stand >= 0.5 && stand < 0.5 + STEP) {
          stops++; spots = spots.filter(s => state.time - s.time < 60)
          if (spots.some(s => Math.hypot(s.at[0] - was[0], s.at[1] - was[1]) < 14)) again++
          spots.push({ at: was, time: state.time })
        }
      }
    }
    const ten = 600 / STEP / steps, told = `still ${Math.round(still / steps * 100)}% of the time, grabs and hanging from ceilings too, ${longest.toFixed(0)} s at most but for those, ${away.toFixed(0)} when it was sent away; ${Math.round(again / stops * 100)}% of its stops where it stood within a minute; ${(turns * ten).toFixed(0)} looks back and forth in ten minutes`
    need(still / steps < 0.33 && longest < 30 && away < 8 && again / stops < 0.35 && turns * ten < 20, told)
    return told
  },
  'the monster seldom walks a straight line, and still grapples its way down corridors': () => {
    const went = [{}, { StrayOff: 0, StrayWobble: 0, CornerOff: 0 }].map(ways => {
      const tune = { ...ways, ShowRange: 0 } // seen or not (see 'showing off'): whether its ways leave it room to
      let all = 0, straight = 0, hauls = 0
      for (const k of [0, 3, 5]) {
        const night = createNight(places[k], { ...defaults(), ...balanced(2), crew: 2, patience: 15, tune }, numbers, k + 1), { state } = night
        let run = [], haul
        while (!state.over) {
          night.step(STEP)
          const { hunt: h, at } = state.beast, was = run.at(-1)
          if (!h) continue
          if (h.haul === 'Pull' && haul !== 'Pull') hauls++
          haul = h.haul
          if (was && Math.hypot(at[0] - was[0], at[1] - was[1]) < 0.15 || ['Chase', 'Grab', 'Flank'].includes(h.job)) { run = []; continue }
          run.push([...at])
          if (run.reduce((sum, q, n) => n ? sum + Math.hypot(q[0] - run[n - 1][0], q[1] - run[n - 1][1]) : 0, 0) < 30) continue
          const [a, z] = [run[0], at], far = Math.hypot(z[0] - a[0], z[1] - a[1]) || 1
          all++; if (run.every(q => Math.abs((z[0] - a[0]) * (q[1] - a[1]) - (z[1] - a[1]) * (q[0] - a[0])) / far < 0.6)) straight++
          run = []
        }
      }
      return { straight: straight / all, hauls }
    })
    const told = `${Math.round(went[0].straight * 100)}% of 30 studs walked are straight, ${Math.round(went[1].straight * 100)}% if it kept to the shortest way; ${went[0].hauls} grapples down corridors, else ${went[1].hauls}`
    need(went[0].straight < 0.1 && went[1].straight > 0.25 && went[0].hauls > 45, told) // more than one a minute
    return told
  },
  'the crew leaves when the lights flicker': () => {
    let awake = 0, near = 0, lit = 0, left = 0, stays = []
    for (const [k, place] of places.entries()) {
      const crew = [1, 2, 4][k % 3], night = createNight(place, { ...defaults(), ...balanced(crew), crew, patience: 18 }, numbers, k + 1), { state } = night, since = state.crew.map(() => 0)
      while (!state.over) {
        night.step(STEP)
        if (state.beast.stage === 'Asleep') continue
        for (const p of state.crew) {
          if (['out', 'gone', 'aboard'].includes(p.doing)) { since[p.id] = 0; continue }
          const off = Math.hypot(p.at[0] - state.beast.at[0], p.at[1] - state.beast.at[1])
          awake++; if (off < 45) near++
          if (off < numbers.game.flicker) { lit++; since[p.id] += STEP } else if (since[p.id]) { stays.push(since[p.id]); since[p.id] = 0 }
          if (p.doing === 'dodge') left++
        }
      }
    }
    const told = `within 45 studs of it ${(near / awake * 100).toFixed(1)}% of the time, in flickering light ${Math.round(lit / awake * 100)}%, for ${middleOf(stays).toFixed(0)} s at a time`
    need(near / awake < 0.06 && lit / awake < 0.22 && left, told)
    return told
  },
  'locked rooms: nobody gets in before the key does': () => {
    let opened = 0, all = 0, found = 0, dropped = 0, handed = 0, kept = 0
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
            if (!n && before[i] === 'hidden' && l.stage !== 'hidden' && state.time < 17 * 60) found++ // in time to use it
            if (l.stage === 'hidden') need(state.art[l.art].stage === 'webbed', 'its painting is down and its key still hidden')
          }
        }
        if (!n) { opened += state.opened; all += state.locks.length }
        held = night.keep(); was = held.locks
      }
    }
    need(opened >= 4 && opened > found * 0.6, `${opened} of ${all} opened, ${found} keys found in time, ${dropped} keys dropped, ${handed} taken on by another`)
    return `${found} keys of ${all} found within 17 minutes and ${opened} used within 20, ${dropped} keys lost to the monster, ${handed} of them brought by someone else; ${kept} still open the next night`
  },
  'a key lies where its carrier was caught, for others to take on': () => {
    let lost = 0, again = 0, given = 0
    for (const [k, place] of places.slice(1, 4).entries()) {
      const night = createNight(place, { ...defaults(), ...balanced(3), crew: 3, preset: 'Relentless', lives: 0, quiet: 0, build: 0, breather: 0, patience: 20 }, numbers, k + 1), { state } = night
      while (!state.over) {
        // Whoever is chased is given one that isn't found yet.
        const who = state.beast.chase?.who, free = who && !state.locks.some(l => l.by === who) && state.locks.find(l => l.stage === 'hidden')
        if (free) { Object.assign(free, { stage: 'held', by: who }); given++ }
        const were = state.locks.map(l => l.stage === 'held' ? l.by : null)
        night.step(STEP)
        for (const [i, l] of state.locks.entries()) {
          if (were[i]?.doing === 'out') { need(l.stage === 'dropped' && !l.by && Math.hypot(l.spot.at[0] - were[i].at[0], l.spot.at[1] - were[i].at[1]) < 0.1, `the key of someone caught is ${l.stage}`); l.was = true; lost++ }
          else if (l.was && l.stage === 'held') { l.was = false; again++ }
        }
      }
    }
    need(lost > 1 && again, `${given} given, ${lost} lost, ${again} taken on`)
    return `${lost} of ${given} lost, ${again} of them taken on`
  },
  'terror: it scares people from the next room, first of all, and never attacks then': () => {
    let shown = 0, seen = 0, haunted = 0, lurked = 0, early = 0, stands = 0, near = 0, lit = 0, rooms = 0, aways = 0, first = Infinity
    for (const [k, place] of places.entries()) {
      const rules = { ...defaults(), ...balanced(2), crew: 2, patience: 16 }, night = createNight(place, rules, numbers, k + 1), { state } = night, { beast } = state, gentle = (rules.quiet + rules.terror) * 60
      let was = 'None', stage, visited, t
      while (!state.over) {
        night.step(STEP)
        const h = beast.hunt
        if (!h) continue
        t = h.terror
        const busy = t.phase !== 'None', who = state.crew[t.who]
        need(!(busy || state.time < gentle) || h.target < 0 && !h.held.some(Boolean) && !beast.chase, `it attacks after ${state.time.toFixed(0)} s, ${h.job} ${t.phase} (museum ${k + 1})`)
        need(h.quiet === (h.job === 'Terror' && ['Sneak', 'None', 'Rise', 'Crawl', 'Lurk'].includes(t.phase)), `the lights are ${h.quiet ? 'steady' : 'not steady'}: ${h.job} ${t.phase}`)
        if (state.chases) first = Math.min(first, state.time)
        if (who && ['Show', 'Haunt'].includes(t.phase) && t.phase !== was) {
          stands++
          if (who.space !== beast.space) near++
          if (Math.hypot(who.at[0] - beast.at[0], who.at[1] - beast.at[1]) < numbers.game.flicker) lit++
        }
        was = t.phase
        if (state.time < 300 && state.time >= 300 - STEP) early += t.shown + t.haunted + t.lurked
        if (h.stage === 'Away' && state.time > gentle) { if (stage !== 'Away') { aways++; visited = new Set() } visited.add(beast.space) } else if (stage === 'Away' && visited) { rooms += visited.size; visited = undefined }
        stage = state.time > gentle ? h.stage : undefined
      }
      shown += t.shown; seen += t.seen; haunted += t.haunted; lurked += t.lurked
    }
    const told = `${shown} times in their sight, looked at ${seen} times, ${haunted} times out of it, and ${lurked} times on a ceiling, in ${places.length} nights; ${early} of those in the first five minutes; ${Math.round(near / stands * 100)}% from another room, ${Math.round(lit / stands * 100)}% with their lights flickering; first chase after ${(first / 60).toFixed(1)} minutes; ${(rooms / aways).toFixed(1)} rooms each time it goes away`
    need(lurked > 1 && shown + haunted + lurked > places.length * 3 && haunted > 3 && seen > shown * 0.25 && early > places.length * 1.5 && near > stands * 0.7 && lit > stands * 0.9 && rooms > aways * 3, told)
    return told
  },
  'terror: whoever comes into its sight makes it scurry away': () => {
    let startled = 0, ends = [], longest = 0
    for (const [k, place] of places.entries()) {
      const rules = { ...defaults(), ...balanced(2), crew: 2, patience: 16 }, night = createNight(place, rules, numbers, k + 1), { state } = night, { beast } = state
      let was = 0, from, by, seen = 0
      while (!state.over && state.time < 900) {
        night.step(STEP)
        const h = beast.hunt
        if (!h) continue
        const t = h.terror, who = state.crew[t.who], shows = t.kind === 'Show' && ['Sneak', 'Show'].includes(t.phase) || ['Rise', 'Crawl', 'Lurk', 'Spring'].includes(t.phase)
        need(!h.scaring || h.target < 0 && !h.held.some(Boolean) && !h.dangling && !h.ambush && ['Terror', 'Away'].includes(h.job), `it hunts while it only scares, after ${state.time.toFixed(0)} s: ${h.job}`)
        seen = h.scaring && h.sees && !shows && t.phase !== 'Scurry' ? seen + STEP : 0; longest = Math.max(longest, seen)
        if (from !== undefined && (t.phase !== 'Scurry' || !by)) { if (by) ends.push(Math.hypot(by.at[0] - beast.at[0], by.at[1] - beast.at[1]) - from); from = undefined }
        if (t.startled > was) { was = t.startled; by = who; from = by ? Math.hypot(by.at[0] - beast.at[0], by.at[1] - beast.at[1]) : undefined }
      }
      startled += was
    }
    const off = ends.filter(d => d > 0).length / ends.length, told = `${startled} times in ${places.length} nights, further from them after it ${Math.round(off * 100)}% of the time, by ${(ends.reduce((a, b) => a + b, 0) / ends.length).toFixed(0)} studs; in its sight ${longest.toFixed(1)} s at most before it was off`
    need(startled > 3 && off > 0.75 && longest <= 0.5, told)
    return told
  },
  'terror: it waits on the ceiling next door, and attacks who comes in under it, or scurries off': () => {
    let waits = 0, sprung = 0, struck = 0, after = 0, looked = 0, off = 0, along = 0, high = Infinity, up = 0
    for (const [k, { data }] of lairs.entries()) for (const [seed, gentle] of [[1, true], [2, false], [3, false], [4, false]]) {
      const lobby = data.stations[0].at, rooms = data.stations.filter(s => Math.hypot(s.at[0] - lobby[0], s.at[2] - lobby[2]) > 60), at = rooms[seed * 3 % rooms.length].at
      const m = createMonster({ data, sources, behavior: 'Hunt', at, player: lobby, seed: k * 4 + seed, limbs: false }), c = m.brain().own('Config'), terror = m.brain().own('Director').own('Terror')
      for (const [key, value] of [['TerrorFirst', 60], ['LurkShare', 1], ['TerrorApartMin', 2], ['TerrorApartMax', 4]]) c.set(key, value)
      let was = 'None', again = 0, hit = 0, seen = 0
      for (let t = 0; t < 150; t += 1 / 30) {
        m.step(1 / 30)
        const h = m.hunt(), { phase } = h.terror, ball = m.ball.props.CFrame.Position.all
        if (phase === 'Lurk' && was !== 'Lurk') { waits++; if (!gentle) { c.set('TerrorFirst', 0); terror.set('_first', false) } }
        if (phase === 'Lurk') { high = Math.min(high, ball[1] - m.at()[1]); need(h.quiet && h.ceiling === 'Aloft', `it waits with ${h.quiet ? 'steady' : 'flickering'} lights, ${h.ceiling}`) }
        if (phase === 'Lurk' && t >= again) { again = t + 1; m.goTo(m.brain().own('_state').get('Feet').all) } // in they come
        if (phase === 'Spring' && was !== 'Spring') sprung++
        if (phase === 'Scurry' && was === 'Lurk') sprung++
        if (h.terror.seen > seen) { seen = h.terror.seen; if (['Lurk', 'Spring', 'Crawl'].includes(was)) looked++ }
        if (phase === 'Scurry' && ['Lurk', 'Spring', 'Crawl'].includes(was)) { off++; if (h.terror.aloft) along++ }
        if (phase === 'Scurry' && h.terror.aloft && h.ceiling === 'Aloft') up += 1 / 30
        if (h.terror.struck && !hit) { need(!gentle, 'it attacks in the first minutes'); hit = t }
        if (hit && (h.target >= 0 || h.job === 'Chase' || m.held())) { after++; break }
        if (hit && t > hit + 5) break
        was = phase
      }
      if (hit) struck++
    }
    const told = `${waits} times, at least ${high.toFixed(0)} studs up; ${sprung} times someone came in: attacked ${struck} of them (${after} times after them within 5 s), scurried off ${off} times, ${looked} of those as they looked its way, ${along} of them along the ceiling (${up.toFixed(0)} s in all)`
    need(waits > 20 && high > 8 && sprung > waits * 0.6 && struck > 2 && after >= struck - 1 && off > 4 && looked && along, told)
    return told
  },
  'terror: chased while it only scares, it keeps running until they lose sight of it': () => {
    let seen = 0, all = 0, longest = 0, close = 0, runs = 0, spells = []
    for (const [k, { data }] of lairs.entries()) for (const seed of [1, 2]) {
      const rooms = data.stations.filter(s => Math.hypot(s.at[0] - data.stations[0].at[0], s.at[2] - data.stations[0].at[2]) > 60), at = rooms[seed * 3 % rooms.length].at
      const m = createMonster({ data, sources, behavior: 'Hunt', at, player: data.stations[0].at, seed: k * 2 + seed, limbs: false })
      m.brain().own('Config').set('TerrorFirst', 60)
      let on = 0, t = 0, again = 0
      for (; t < 90; t += 1 / 30) { // someone who knows where it is, and goes after it all the time
        if (t >= again) { again = t + 0.5; m.goTo(m.ball.props.CFrame.Position.all) }
        m.step(1 / 30)
        const h = m.hunt(), a = m.at(), b = m.ball.props.CFrame.Position.all
        need(t < 1 || h.target < 0 && h.stage === 'Away' && !m.held(), `it turns on them after ${t.toFixed(0)} s: ${h.job}`)
        if (t < 10) continue
        all++
        if (h.watched) { seen++; on += 1 / 30; longest = Math.max(longest, on) } else { if (on) { spells.push(on); runs++ } on = 0 }
        if (Math.hypot(a[0] - b[0], a[2] - b[2]) < 10) close++
      }
    }
    const told = `in their sight ${Math.round(seen / all * 100)}% of the time, ${runs} times, for ${(spells.reduce((a, b) => a + b, 0) / spells.length).toFixed(1)} s on average and ${longest.toFixed(1)} s at most; within 10 studs ${(close / all * 100).toFixed(1)}% of the time`
    need(runs && seen < all * 0.85 && spells.reduce((a, b) => a + b, 0) / spells.length < 7 && close < all * 0.1, told) // (it is 97% and 62% if it only hides once)
    return told
  },
  'showing off: it hauls itself along and up to ceilings only where someone can see it': () => {
    let hauls = 0, ups = 0, hidden = 0
    for (const [k, place] of places.entries()) {
      const night = createNight(place, { ...defaults(), ...balanced(2), crew: 2, patience: 14 }, numbers, k + 1), { state } = night
      let before, seen = false
      while (!state.over) {
        night.step(STEP)
        const h = state.beast.hunt
        if (!h) continue
        const starts = (key, phase) => before && h[key] === phase && before[key] === 'None'
        if (starts('haul', 'Brace')) { hauls++; need(seen || h.watched, `a haul nobody sees after ${state.time.toFixed(0)} s (museum ${k + 1})`) }
        if (starts('ceiling', 'Brace')) { if (h.job === 'Terror') { hidden++; need(h.terror.kind === 'Lurk', 'up without lying in wait') } else { ups++; need(seen || h.watched, `up to a ceiling where nobody sees it after ${state.time.toFixed(0)} s (museum ${k + 1})`) } }
        before = h; seen = h.watched
      }
    }
    const told = `${hauls} hauls and ${ups} times up to a ceiling in ${places.length} nights, all in sight; ${hidden} more up in secret, to lie in wait`
    need(hauls >= places.length && ups >= places.length / 2, told)
    return told
  },
  '3D beside it: the night goes just the same with its monster drawn, at any speed': () => {
    for (const place of places.slice(0, 2)) {
      const trails = ['map only', 'every tick', 'now and then'].map((how, on) => {
        const night = createNight(place, { ...defaults(), ...balanced(2), crew: 2 }, numbers, 5), { state, hunter: { monster } } = night, trail = []
        for (let n = 0; state.time < 190 && !state.over; n++) {
          if (on && state.time >= 150 && !trail.drawn) { trail.drawn = true; monster.grow(); monster.lazy = on === 2 } // opened while it plays
          night.step(STEP)
          if (on === 2 && n % 5 === 0) monster.catchUp()
          trail.push([...state.beast.at, ...state.crew.flatMap(p => p.at)].join())
        }
        if (on) need(monster.limbs().length > 100, `no limbs to draw: ${how}`)
        return trail
      })
      for (const k of [1, 2]) { const off = trails[0].findIndex((v, i) => v !== trails[k][i]); need(off < 0 && trails[k].length === trails[0].length, `another night when drawn (${k === 1 ? 'every tick' : 'now and then'}), from ${off / 10} s`) }
    }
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
    need(fined.every(r => (r.lost > 0) === (r.fined > 0)) && fined.filter(r => r.lost).length > fined.length / 2 && of(fined, 'fees') < of(now, 'fees'), `${fined.filter(r => r.lost).length} of ${fined.length} fined; a fine leaves ${of(fined, 'fees')} of ${of(now, 'fees')}`)
    need(of(heavy, 'restored') < of(now, 'restored'), 'heavy paintings slow nobody down')
    need(of(slow, 'restored') < of(now, 'restored') * 0.8, 'slower wiping changes nothing')
    need(of(many, 'restored') > of(now, 'restored') * 1.4, 'more players get no more done')
    // Bolder, and stronger as the night builds up: it sees further.
    const night = createNight(places[0], { ...defaults(), bold: 50, build: 10, crew: 1 }, numbers, 1), sees = () => night.hunter.monster.hunt().config.get('SightRange'), { hunter } = night
    hunter.strength(0.25, 1); const weak = sees(); hunter.strength(1, 1); const whole = sees(); hunter.strength(1, 1.5)
    need(weak < whole * 0.6 && Math.abs(whole - numbers.presets.Normal.hunt.SightRange) < 1e-6 && sees() > whole * 1.2, `it sees ${weak}, ${whole}, ${sees()}`)
    // And it moves faster and faster, but for its slow spells: they are the way out.
    const pace = key => night.hunter.monster.hunt().config.get(key), rush = [[0.25, 1], [0.6, 1.1], [1, 1.2], [1, 1.5]].map(([part, bold]) => { hunter.strength(part, bold, 0.2); return ['RushPace', 'SweepPace', 'EasePace'].map(pace) }), most = numbers.presets.Normal.hunt.RushPace * 1.4
    need(rush.every((r, i) => !i || r[0] > rush[i - 1][0] && r[1] > rush[i - 1][1] && r[2] === rush[0][2]) && rush[3][0] <= most + 1e-6 && rush[0][2] * 8 < 16, `its paces: ${JSON.stringify(rush)}`)
    return `a fine of 25% leaves ${Math.round(of(fined, 'fees') / of(now, 'fees') * 100)}% of the fees, twice the crew restores ${(of(many, 'restored') / of(now, 'restored')).toFixed(1)} x as much; it rushes at ${rush.map(r => Math.round(r[0] * 8)).join(', ')} studs a second as it gets stronger`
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
const CREWS = [1, 2, 4, 6], PLANS = ['greedy', 'careful', 'target'], MANY = { 1: 18, 2: 18, 4: 12, 6: 12 } // nights of each, by the crew: short ones differ most
const balance = ([crew, plan, k]) => playNight(places[k % places.length], { ...defaults(), ...balanced(crew), crew, plan }, numbers, k + 1)
function judge(crew, found) {
  const wins = Object.fromEntries(PLANS.map(n => [n, 0])), pay = list => middleOf(list.map(r => r.paid))
  for (let k = 0; k < MANY[crew]; k++) wins[PLANS.reduce((a, b) => found[b][k].paid > found[a][k].paid ? b : a)]++
  const all = PLANS.flatMap(n => found[n]), long = PLANS.map(n => middleOf(found[n].map(r => r.minutes))), stay = all.flatMap(r => r.stays), ten = stay.filter(m => m >= 10).length / stay.length, most = Math.max(...all.map(r => r.longest))
  const told = `best for ${PLANS.map(n => `${n} ${wins[n]}`).join(', ')} of ${MANY[crew]}; pays ${PLANS.map(n => Math.round(pay(found[n]))).join('/')}; ${long.map(m => m.toFixed(0)).join('/')} minutes, 10 or more for ${Math.round(ten * 100)}% of players; behind someone ${most.toFixed(1)} s at most, ${Math.round(mean(all.map(r => r.trailing)) * 100)}% of a chase; caught ${mean(all.map(r => r.caught)).toFixed(1)} times in ${mean(all.map(r => r.chases)).toFixed(1)} chases`
  need(PLANS.every(n => wins[n] < MANY[crew]), `one plan always wins: ${told}`)
  need(pay(found.target) > pay(found.greedy), `never leaving pays most: ${told}`)
  need(long.every(m => m >= 10) && ten > 0.75, `too short: ${told}`)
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
