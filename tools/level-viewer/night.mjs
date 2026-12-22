// A whole night played as numbers, after Machinations: paintings go from webbed to clean to restored, fees add up,
// the monster hunts and lets up. Nothing is drawn here (night_view.mjs does), so hundreds of nights take seconds.
//
//   const place = placeOf(L, PROPS)            where everything is: L as walls.js leaves it, with .hung and .examples
//   const night = createNight(place, rules, measured, seed)   rules: see RULES; measured: night_monster.json
//   night.step(0.25)   night.state   night.result()
//   playNight(place, rules, measured, seed) -> its result
//
// Everybody walks from doorway to doorway in straight lines. What the monster does by the clock (sweeps, hints, menace,
// time away) follows HuntConfig's numbers; what depends on walls and nerves (is someone seen, do they get away) is
// chance, with the odds measure_night.mjs counted in the real Hunt.

import { createRoblox } from './roblox.mjs'
import { R } from './luau.mjs'

export const PLANS = {
  greedy: { name: 'Greedy', about: 'Works until every painting is up. Only hides when chased.' },
  careful: { name: 'Careful', about: 'Hides whenever the lights flicker. With lives, the crew goes home once someone is down to their last.' },
  target: { name: 'Target', about: 'Heads home once the crew has restored a set number of paintings.' },
}
// from: 'game' (read from its settings), 'guess' (about people), 'new' (a rule the game doesn't have: 0 is as it is now)
export const RULES = [
  { key: 'crew', name: 'Players', from: 'choice', value: 2, min: 1, max: 6, step: 1 },
  { key: 'lives', name: 'Lives each', zero: 'no limit', from: 'choice', value: 0, min: 0, max: 10, step: 1 }, // each catch costs one; out of them, no respawn. The game has none
  { key: 'target', name: 'Target: paintings', from: 'choice', value: 20, min: 1, max: 500, step: 1 },
  { key: 'wipe', name: 'Wiping one web', unit: 's', from: 'guess', value: 12, min: 1, max: 60, step: 1 },
  { key: 'fumble', name: 'Lifting, aiming, looking for the next', unit: 's', from: 'guess', value: 5, min: 0, max: 30, step: 1 },
  { key: 'patience', name: 'Players stop after', unit: 'min', from: 'guess', value: 45, min: 5, max: 180, step: 5 },
  { key: 'fine', name: 'Fees lost when caught', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 5 },
  { key: 'bold', name: 'Monster bolder for every 10 paintings', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 5 },
  { key: 'heavy', name: 'Slower with a large or grand painting', unit: '%', from: 'new', value: 0, min: 0, max: 80, step: 5 },
]
// Where caught players come back. The game has only its spawn, in the elevator.
export const RESPAWNS = { known: "A room they've been in", elevator: 'The elevator (as in the game)' }
export const defaults = () => ({ plan: 'greedy', preset: 'Normal', respawn: 'known', ...Object.fromEntries(RULES.map(r => [r.key, r.value])) })
export const ENDS = { done: 'Everything restored', left: 'Went home', tired: 'Stopped playing', out: 'Everyone out of lives' }

const WALK = 16, RESPAWN = 5 // studs a second, seconds: Roblox's own
const EASEL_PER = 25, EASEL_MOST = 3 // LevelBuilder's: one easel for every 25 paintings in a room, 1 to 3
const FLICKER_MOST = 60 // seconds a careful player stays hidden for flickering lights: a guess
const HIDE_NEAR = 60 // studs: no hiding place further off than this is run for
const AGAIN = 30 // seconds: caught this soon after coming back counts as caught again
const LOOK = 0.5 // seconds between the director's looks at them (HuntDirector's STEP)
const HIDE_FOR = 10 // seconds they stay in after it lost them: a guess
const SEARCH = 25, TRAVEL = 45, NEXT_DOOR = 70 // seconds a search takes; HuntDirector's longest way out; studs its sight reaches
const flat = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])

export function random(seed) {
  return () => {
    seed = (seed + 0x6D2B79F5) | 0
    let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
    return ((t ^ t >>> 14) >>> 0) / 4294967296
  }
}

// The game's own numbers: FROM's files, as text, by name. odds: night_monster.json.
export const FROM = ['RestorationConfig', 'GameFlowConfig', 'NavCrawlerConfig', 'LightingConfig', 'HuntConfig'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const HUNT = ['MenaceNearRange', 'MenaceNear', 'MenaceBehindWalls', 'MenaceView', 'ViewRange', 'MenaceChase', 'MenaceFall', 'PeakTime', 'Scares', 'AwayDistance', 'AwayMin', 'AwayMax', 'AwayCalm', 'AwayOver', 'LeaveGrace', 'Cooldown',
  'HintAfter', 'HintMin', 'HintMax', 'SweepRadius', 'SweepMin', 'SweepMax', 'SweepRestMin', 'SweepRestMax', 'SweepPace', 'StalkPace', 'WithdrawPace', 'WalkLoudness', 'HearFill', 'LookTime']
export function numbersOf(sources, odds) {
  const { load } = createRoblox({ sources }), file = name => load(`ReplicatedStorage/Shared/${name}.lua`), hunt = file('HuntConfig')
  return {
    game: {
      tiers: file('RestorationConfig').get('Tiers').arr.map(t => ({ name: t.get('Name'), below: t.get('Below'), fee: t.get('Fee'), heavy: ['Large', 'Grand'].includes(t.get('Name')) })),
      shine: file('RestorationConfig').get('CleanPause'), wake: file('GameFlowConfig').get('WakeAfterExit'), flicker: file('LightingConfig').get('BallRange'), monsterWalk: file('NavCrawlerConfig').get('SpiderFloorSpeed'),
    },
    detour: odds.detour,
    presets: Object.fromEntries(Object.entries(odds.presets).map(([name, o]) => { const c = R.first(hunt.get('For')(name)); return [name, { ...o, hunt: Object.fromEntries(HUNT.map(key => [key, c.get(key)])) }] })),
  }
}

// ---------------------------------------------------------------- The museum: rooms, doorways, and what is in them
export function placeOf(L, PROPS) {
  const T = L.tile, names = L.spaces.map(s => s.name), index = new Map(names.map((name, k) => [name, k]))
  const doors = L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ spaces: [index.get(a), index.get(b)], at: (axis === 'x' ? [(s0 + s1) / 2, line] : [line, (s0 + s1) / 2]).map(v => v * T) }))
  const doorsOf = names.map((_, k) => doors.flatMap((d, n) => d.spaces.includes(k) ? [n] : []))
  // From every doorway to every other, and the next one on the way.
  const far = doors.map(() => new Float64Array(doors.length).fill(Infinity)), next = doors.map(() => new Int32Array(doors.length).fill(-1))
  for (const list of doorsOf) for (const a of list) for (const b of list) { const d = flat(doors[a].at, doors[b].at); if (d < far[a][b]) { far[a][b] = d; next[a][b] = b } }
  for (let k = 0; k < doors.length; k++) for (let a = 0; a < doors.length; a++) for (let b = 0; b < doors.length; b++) if (far[a][k] + far[k][b] < far[a][b] - 1e-9) { far[a][b] = far[a][k] + far[k][b]; next[a][b] = next[a][k] }

  // A spot: { space, at: [x, z] }
  const between = (p, q) => { // -> [studs, first doorway, last doorway]
    if (p.space === q.space) return [flat(p.at, q.at), -1, -1]
    let best = [Infinity, -1, -1]
    for (const a of doorsOf[p.space]) { const to = flat(p.at, doors[a].at); if (to < best[0]) for (const b of doorsOf[q.space]) { const d = to + far[a][b] + flat(doors[b].at, q.at); if (d < best[0]) best = [d, a, b] } }
    return best
  }
  const across = (a, b) => doors[a].spaces.find(s => doors[b].spaces.includes(s)) // the space two doorways share
  const route = (p, q) => { // -> [{ space: the one walked through, at: its end }]
    const [long, a, b] = between(p, q)
    if (long === Infinity) return null
    if (a < 0) return [{ space: p.space, at: q.at }]
    const way = [{ space: p.space, at: doors[a].at }]
    for (let k = a; k !== b;) { const n = next[k][b]; way.push({ space: across(k, n), at: doors[n].at }); k = n }
    way.push({ space: q.space, at: q.at })
    return way
  }
  const middle = L.spaces.map(s => { // the tile nearest the middle of its own
    const tiles = (L.floors.get(s.name) || []).map(t => t.shape ? [0, 1].map(k => t.shape.reduce((sum, p) => sum + p[k], 0) / t.shape.length * T) : [(t.i + 0.5) * T, (t.j + 0.5) * T])
    const mid = [0, 1].map(k => tiles.reduce((sum, p) => sum + p[k], 0) / tiles.length)
    return { mid: tiles.reduce((a, b) => flat(b, mid) < flat(a, mid) ? b : a, tiles[0]), tiles }
  })
  const first = index.get('Elevator') ?? index.get('Lobby') ?? 0, start = { space: first, at: middle[first].mid } // where the game's spawn is, and the way home
  const art = L.hung.map(p => {
    const mid = (p.a0 + p.a1) / 2
    return { space: index.get(p.room), at: [0, 1].map(c => p.o[c] + p.u[c] * mid + p.n[c] * 3), size: Math.max(p.a1 - p.a0, p.y1 - p.y0) }
  }).filter(p => between(start, p)[0] < Infinity)
  // Easels, as many as the game would stand there: spread along the longer side of the room.
  const easels = names.flatMap((_, k) => {
    const many = art.filter(p => p.space === k).length
    if (!many) return []
    const n = Math.min(EASEL_MOST, Math.ceil(many / EASEL_PER)), [x0, x1, z0, z1] = L.spaces[k].box.map(v => v * T), wide = x1 - x0 > z1 - z0
    return Array.from({ length: n }, (_, m) => {
      const want = n === 1 ? middle[k].mid : wide ? [x0 + (x1 - x0) * (m + 0.5) / n, (z0 + z1) / 2] : [(x0 + x1) / 2, z0 + (z1 - z0) * (m + 0.5) / n]
      return { space: k, at: middle[k].tiles.reduce((a, b) => flat(b, want) < flat(a, want) ? b : a) }
    })
  })
  const hides = L.examples.filter(p => PROPS[p.kind].role === 'hide').map(({ room, kind, x, z, face }) => ({ space: index.get(room), at: [x + face[0] * 3, z + face[1] * 3], kind })).filter(p => between(start, p)[0] < Infinity)
  const reach = names.map((_, k) => middle[k].tiles.length > 0 && between(start, { space: k, at: middle[k].mid })[0] < Infinity)
  const rooms = L.spaces.flatMap((s, k) => s.kind === 'Room' && reach[k] ? [k] : [])
  return { names, rooms, doors, art, easels, hides, start, middle, reach, between, route, spaceAt: ([x, z]) => index.get(L.walls.owner.get(`${Math.floor(x / T)},${Math.floor(z / T)}`)) }
}

// ---------------------------------------------------------------- One night
// measured: { game: {what the night takes from the game's settings}, presets: { Normal: { hunt: {HuntConfig's numbers}, seen, caught, ... } } }
export function createNight(place, rules, measured, seed = 1) {
  const luck = random(seed), some = ([a, b]) => a + luck() * (b - a), any = list => list[Math.floor(luck() * list.length)]
  const { game, presets } = measured, odds = presets[rules.preset], c = odds.hunt, detour = measured.detour
  const feeOf = size => game.tiers.find(t => size < t.below) || game.tiers.at(-1)
  const art = place.art.map(p => ({ ...p, home: p, stage: 'webbed', by: null, spot: p, tier: feeOf(p.size) })), easels = place.easels.map(e => ({ ...e, by: null }))
  const crew = Array.from({ length: rules.crew }, (_, k) => ({ id: k, space: place.start.space, at: [...place.start.at], doing: 'pick', wait: k * 1.5, way: null, piece: null, easel: null, hide: null, caught: 0, menace: 0, moving: false, busy: {}, warned: 0, found: new Set([place.start.space]), back: -99 }))
  const den = place.names.map((_, k) => k).filter(k => place.reach[k]).map(k => ({ space: k, at: place.middle[k].mid }))
  const far = den.reduce((a, b) => Math.abs(place.between(a, place.start)[0] - 120) <= Math.abs(place.between(b, place.start)[0] - 120) ? a : b)
  const beast = { space: far.space, at: [...far.at], way: null, stage: 'Asleep', wait: 0, until: game.wake, pace: 1, scares: 0, trace: 0, peak: 0, after: null, chase: null, home: far, hintAt: 0, look: 0 }
  const S = { time: 0, art, easels, crew, beast, fees: 0, lost: 0, paid: 0, restored: 0, caught: 0, again: 0, chases: 0, escaped: 0, leaving: false, over: null, log: [], history: [0] }
  const note = (kind, more) => { S.log.push({ time: S.time, kind, ...more }); if (S.log.length > 200) S.log.splice(0, 100) }

  // Along a way: true once it is walked.
  function walk(who, speed, dt) {
    let left = speed * dt / detour
    while (who.way?.length) {
      const leg = who.way[0], d = flat(who.at, leg.at)
      who.space = leg.space
      if (d > left) { who.at = who.at.map((v, k) => v + (leg.at[k] - v) * left / d); return false }
      left -= d
      who.at = [...leg.at]
      who.way.shift()
    }
    return true
  }
  const go = (who, spot) => { who.way = place.route(who, spot) || []; if (who.way.length) return true }
  const boldness = () => 1 + rules.bold / 100 * S.restored / 10

  // ---------------------------------------------------------------- The crew
  function letGo(p) {
    if (p.piece) { const { piece } = p; piece.by = null; if (piece.stage !== 'restored') piece.spot = { space: p.space, at: [...p.at] }; if (piece.stage === 'wiping') piece.stage = 'webbed' }
    if (p.easel) p.easel.by = null
    p.piece = p.easel = null
  }
  function pick(p) {
    // What it dropped comes first if it is near: paintings off their walls are done before others.
    let best, least = Infinity
    for (const a of art) if (!a.by && a.stage !== 'restored') { const d = place.between(p, a.spot)[0] - (a.spot !== a.home ? 40 : 0); if (d < least) { least = d; best = a } }
    if (!best) { p.doing = S.leaving || S.restored === art.length ? 'leave' : 'idle'; p.wait = 1; return }
    p.piece = best; best.by = p; p.doing = 'fetch'; go(p, best.spot)
  }
  const speedWith = p => WALK * (p.piece && p.piece.stage !== 'webbed' || p.doing === 'carry' ? (p.piece.tier.heavy ? 1 - rules.heavy / 100 : 1) : 1)
  function toEasel(p) {
    let best, least = Infinity
    for (const e of easels) if (!e.by) { const d = place.between(p, e)[0]; if (d < least) { least = d; best = e } }
    if (!best) { p.wait = 1; return } // all taken: it waits
    p.easel = best; best.by = p; p.doing = 'carry'; go(p, best)
  }
  function hideFrom(p) { // the nearest hiding place, unless the monster is nearer to it
    let best, least = HIDE_NEAR
    for (const h of place.hides) { const d = place.between(p, h)[0]; if (d < least && !crew.some(o => o !== p && o.hide === h) && place.between(beast, h)[0] > d) { least = d; best = h } }
    return best
  }
  function getAway(p, chased) { // drops everything and hides
    const spot = hideFrom(p)
    if (!spot && !chased) return false
    if (p.doing !== 'flee' && p.doing !== 'hidden') letGo(p)
    p.hide = spot || null
    p.doing = 'flee'
    if (spot) go(p, spot)
    else { const away = any(den.filter(d => place.between(beast, d)[0] > place.between(p, d)[0])) || place.start; go(p, away) }
    return true
  }
  const near = p => S.beast.stage !== 'Asleep' && flat(p.at, beast.at) < game.flicker // the lights flicker
  // A room they have been in themselves (never a corridor), any but the one the monster is in.
  function comesBack(p) {
    if (rules.respawn === 'elevator') return place.start
    const space = any(place.rooms.filter(k => p.found.has(k) && k !== beast.space))
    return space === undefined ? null : { space, at: place.middle[space].mid }
  }
  function person(p, dt) {
    if (p.doing !== 'out') p.found.add(p.space)
    const bucket = { fetch: 'walking', carry: 'walking', hang: 'walking', leave: 'walking', pick: 'walking', wipe: 'wiping', lift: 'walking', flee: 'hiding', hidden: 'hiding', out: 'out', gone: 'out', idle: 'waiting', aboard: 'waiting' }[p.doing]
    p.busy[bucket] = (p.busy[bucket] || 0) + dt
    p.moving = false
    if (p.doing === 'gone' || p.doing === 'aboard') return
    if (p.doing === 'out') {
      if ((p.wait -= dt) > 0) return
      const spot = comesBack(p)
      if (!spot) return // the monster is in the only room they know: they wait until it leaves
      Object.assign(p, { space: spot.space, at: [...spot.at], doing: 'pick', way: null, wait: 0, back: S.time })
      note('respawn', { who: p.id, space: spot.space, beast: beast.space })
    }
    const hunted = beast.chase?.who === p
    if (!hunted && rules.plan === 'careful' && p.doing !== 'flee' && p.doing !== 'hidden' && near(p) && S.time > p.warned) { if (!getAway(p, false)) p.warned = S.time + 5 }
    if (p.doing === 'flee') {
      p.moving = true
      if (walk(p, WALK, dt) && !hunted) { p.doing = p.hide ? 'hidden' : 'pick'; p.wait = p.hide ? HIDE_FOR : 0 }
      return
    }
    if (p.doing === 'hidden') {
      if ((p.wait -= dt) > 0 || hunted || rules.plan === 'careful' && near(p) && p.wait > -FLICKER_MOST) return
      p.hide = null; p.warned = S.time + 10; p.doing = 'pick'; p.wait = 0
    }
    if ((p.wait -= dt) > 0) return
    if (S.leaving && !p.piece && p.doing !== 'leave') { p.doing = 'leave'; go(p, place.start) }
    if (p.doing === 'pick' || p.doing === 'idle') { pick(p); if (p.doing === 'leave') go(p, place.start); return }
    p.moving = p.doing !== 'wipe'
    if (p.doing !== 'wipe' && !walk(p, speedWith(p), dt)) return
    p.moving = false
    const { piece } = p
    if (p.doing === 'fetch') { p.wait = rules.fumble / 2; p.doing = 'lift' }
    else if (p.doing === 'lift') { if (piece.stage === 'clean') { p.doing = 'hang'; go(p, piece.home) } else toEasel(p) }
    else if (p.doing === 'carry') { p.doing = 'wipe'; piece.stage = 'wiping'; p.wait = rules.wipe * (0.7 + luck() * 0.6) + game.shine; note('easel') }
    else if (p.doing === 'wipe') { piece.stage = 'clean'; p.easel.by = null; p.easel = null; p.doing = 'hang'; go(p, piece.home); note('clean') }
    else if (p.doing === 'hang') {
      piece.stage = 'restored'; piece.by = null; piece.spot = piece.home; p.piece = null
      S.restored++; S.fees += piece.tier.fee
      p.doing = 'pick'; p.wait = rules.fumble / 2
      note('restored', { fee: piece.tier.fee })
    } else if (p.doing === 'leave') p.doing = 'aboard'
  }

  // ---------------------------------------------------------------- The monster
  const alive = () => crew.filter(p => p.doing !== 'out' && p.doing !== 'gone' && p.doing !== 'aboard')
  function goAway() {
    Object.assign(beast, { stage: 'Away', pace: c.WithdrawPace, until: S.time + (TRAVEL + some([c.AwayMin, c.AwayMax])) / boldness(), left: S.time, arrived: false, scares: 0, peak: 0, after: null, wait: 0 })
    const from = d => Math.min(...alive().map(p => flat(p.at, d.at)), 1e9), spots = den.filter(d => from(d) >= c.AwayDistance)
    go(beast, spots.length ? spots.reduce((a, b) => place.between(beast, a)[0] <= place.between(beast, b)[0] ? a : b) : den.reduce((a, b) => from(a) >= from(b) ? a : b))
    note('away')
  }
  function comeBack() {
    Object.assign(beast, { stage: 'Front', until: S.time + some([c.SweepMin, c.SweepMax]), trace: S.time, hintAt: S.time + c.Cooldown, home: { space: beast.space, at: [...beast.at] }, way: null, wait: 0, pace: c.SweepPace })
    note('back')
  }
  const within = (spot, radius, least = 0) => { // a tile round a spot
    for (let k = 0; k < 12; k++) { const space = k < 6 ? any(den).space : spot.space, at = any(place.middle[space].tiles), d = flat(at, spot.at); if (d <= radius && d >= least) return { space, at } }
    const near = den.filter(d => flat(d.at, spot.at) <= radius)
    return near.length ? any(near) : spot
  }
  // Chance that it sees someone in a second, by where and how they are (seen: per second).
  function seesIn(p) {
    const how = p.doing === 'hidden' ? 'hidden' : p.moving ? 'moving' : 'still', d = flat(p.at, beast.at)
    const where = p.space === beast.space ? 'same' : d < NEXT_DOOR ? 'next' : null
    return where ? odds.seen[where][how] : 0
  }
  function monster(dt) {
    const awake = beast.stage !== 'Asleep', bold = boldness()
    if (!awake) { if (S.time >= beast.until) comeBack(); return }
    // How much each has to bear (HuntDirector).
    if (S.time >= beast.look) for (const p of crew) {
      const d = place.between(p, beast)[0], gone = p.doing === 'out' || p.doing === 'gone' || p.doing === 'aboard'
      let up = 0
      if (!gone) {
        if (d < c.MenaceNearRange) up += c.MenaceNear * (p.space === beast.space ? 1 : c.MenaceBehindWalls)
        if (p.space === beast.space && d < c.ViewRange && p.doing !== 'hidden') up += c.MenaceView
        if (beast.chase?.who === p) up += c.MenaceChase
      }
      p.menace = Math.max(0, Math.min(100, p.menace + (up || -c.MenaceFall) * LOOK))
    }
    if (S.time >= beast.look) beast.look = S.time + LOOK
    const { chase } = beast
    if (chase) { // the outcome was drawn as it began: on the map it closes in, or falls behind
      const { who } = chase, long = place.between(beast, who)[0]
      if (S.time - chase.from > 0.3) { go(beast, who); walk(beast, chase.caught ? Math.max(12, long / Math.max(dt, chase.end - S.time)) : 14, dt) }
      if (S.time < chase.end) return
      beast.chase = null
      if (chase.caught) {
        beast.space = who.space; beast.at = [...who.at]
        letGo(who)
        S.caught++; who.caught++
        if (S.time - who.back < AGAIN) S.again++
        const fine = S.fees * rules.fine / 100
        S.fees -= fine; S.lost += fine
        who.hide = null
        who.doing = rules.lives && who.caught >= rules.lives ? 'gone' : 'out'
        who.wait = RESPAWN
        note('caught', { fine, out: who.doing === 'gone' })
      } else { S.escaped++; note('escaped') }
      beast.scares++
      if (chase.caught || beast.scares >= c.Scares) goAway()
      else { beast.after = { space: who.space, at: [...who.at] }; beast.trace = S.time; beast.way = null; beast.wait = 0; beast.pace = c.StalkPace; beast.searching = S.time + SEARCH }
      return
    }
    const grace = beast.stage === 'Away' && S.time < beast.left + c.LeaveGrace
    if (!grace) for (const p of alive()) {
      const rate = seesIn(p) * bold
      if (!rate || luck() >= 1 - Math.exp(-rate * dt)) continue
      const caught = luck() < odds.caught
      beast.chase = { who: p, from: S.time, caught, end: S.time + any(caught ? odds.catchTimes : odds.escapeTimes) }
      if (beast.stage === 'Away') { beast.stage = 'Front'; beast.until = S.time + some([c.SweepMin, c.SweepMax]) }
      beast.trace = S.time
      S.chases++
      note('seen')
      getAway(p, true)
      return
    }
    const there = walk(beast, game.monsterWalk * beast.pace, dt)
    if (beast.stage === 'Away') {
      if (there && !beast.arrived) { beast.arrived = true; beast.until = S.time + some([c.AwayMin, c.AwayMax]) / bold }
      if (S.time >= beast.until && (Math.max(...crew.map(p => p.menace)) < c.AwayCalm || S.time >= beast.until + c.AwayOver)) comeBack()
      return
    }
    beast.peak = Math.max(...crew.map(p => p.menace)) >= 100 ? beast.peak + dt : 0
    if (beast.peak >= c.PeakTime || S.time >= beast.until && !(S.time < beast.searching)) return goAway()
    // It hears steps, and goes to look.
    for (const p of alive()) if (p.moving && flat(p.at, beast.at) < c.WalkLoudness * (p.space === beast.space ? 1 : 0.5) && S.time - (beast.heard || -99) > 8 && luck() < 1 - Math.exp(-dt / c.HearFill)) {
      beast.heard = beast.trace = S.time; beast.pace = c.StalkPace; beast.wait = 0; beast.searching = S.time + SEARCH; beast.after = { space: p.space, at: [...p.at] }; go(beast, beast.after)
      return
    }
    if (!there || (beast.wait -= dt) > 0) return
    if (S.time - beast.trace > c.HintAfter && S.time > beast.hintAt && alive().length) { // a vague hint
      const who = any(alive()), to = within(who, c.HintMax, c.HintMin)
      Object.assign(beast, { home: to, hintAt: S.time + c.HintAfter, after: null, pace: c.SweepPace })
      go(beast, to)
      note('hint')
      return
    }
    const round = S.time < beast.searching && beast.after
    beast.pace = round ? c.StalkPace : c.SweepPace
    beast.wait = round ? c.LookTime : some([c.SweepRestMin, c.SweepRestMax])
    go(beast, round ? within(round, 24) : within(beast.home, c.SweepRadius))
  }

  function step(dt) {
    if (S.over) return
    S.time += dt
    for (const p of crew) person(p, dt)
    monster(dt)
    const last = p => rules.lives > 1 && p.caught >= rules.lives - 1
    const wants = rules.plan === 'careful' && crew.some(last) || rules.plan === 'target' && S.restored >= rules.target || S.restored === art.length
    if (wants && !S.leaving) { S.leaving = true; note('leaving') }
    const in_ = crew.filter(p => p.doing !== 'gone')
    if (S.time >= S.history.length * 60) S.history.push(S.restored)
    if (!in_.length) S.over = 'out'
    else if (S.leaving && in_.every(p => p.doing === 'aboard')) S.over = S.restored === art.length ? 'done' : 'left'
    else if (S.time >= rules.patience * 60) S.over = 'tired'
    if (S.over) { S.paid = Math.floor(S.fees / rules.crew); note('over', { how: S.over }) }
  }
  function counts() { // where the paintings are
    const n = { webbed: 0, carried: 0, wiping: 0, clean: 0, restored: S.restored }
    for (const a of art) if (a.stage !== 'restored') n[a.stage]++
    for (const p of crew) if (p.piece?.stage === 'webbed' && p.doing !== 'fetch') { n.carried++; n.webbed-- }
    return n
  }
  function result() {
    const busy = {}
    for (const p of crew) for (const [k, v] of Object.entries(p.busy)) busy[k] = (busy[k] || 0) + v / crew.length / 60
    return { over: S.over, minutes: S.time / 60, restored: S.restored, total: art.length, fees: S.fees, lost: S.lost, paid: S.paid, caught: S.caught, again: S.again, out: crew.filter(p => p.doing === 'gone').length, chases: S.chases, escaped: S.escaped, busy, history: S.history }
  }
  return { state: S, rules, place, step, counts, result }
}

export const STEP = 0.25 // seconds
export function playNight(place, rules, measured, seed) {
  const night = createNight(place, rules, measured, seed)
  while (!night.state.over) night.step(STEP)
  return night.result()
}
export const middleOf = list => { const all = [...list].sort((a, b) => a - b), n = all.length; return n ? (all[(n - 1) >> 1] + all[n >> 1]) / 2 : 0 }
export const spread = (list, share) => { const all = [...list].sort((a, b) => a - b); return all[Math.min(all.length - 1, Math.floor(all.length * share))] ?? 0 }

// ---------------------------------------------------------------- Many nights, in a web worker of the page
// { museum: museumFor(L, PROPS), numbers, jobs: [[plan, rules, seed]] } -> each { plan, seed, result }
export const museumFor = (L, PROPS) => ({ // only what placeOf reads, and no functions: it is sent to the workers
  L: { tile: L.tile, spaces: L.spaces.map(({ name, box, kind }) => ({ name, box, kind })), openings: L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ a, b, axis, line, s0, s1 })), floors: new Map([...L.floors].map(([name, tiles]) => [name, tiles.map(({ i, j, shape }) => ({ i, j, shape }))])),
    hung: L.hung.map(({ room, o, u, n, a0, a1, y0, y1 }) => ({ room, o, u, n, a0, a1, y0, y1 })), examples: L.examples.map(({ room, kind, x, z, face }) => ({ room, kind, x, z, face })), walls: { owner: new Map() } },
  PROPS: Object.fromEntries(Object.entries(PROPS).map(([kind, { role }]) => [kind, { role }])),
})
if (typeof WorkerGlobalScope !== 'undefined') onmessage = ({ data: { museum, numbers, jobs } }) => {
  const place = placeOf(museum.L, museum.PROPS)
  for (const [plan, rules, seed] of jobs) postMessage({ plan, seed, result: playNight(place, { ...rules, plan }, numbers, seed) })
}
