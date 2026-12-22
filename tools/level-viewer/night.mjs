// A whole night played as numbers, after Machinations: paintings go from webbed to clean to restored, fees add up,
// the monster hunts and lets up. Nothing is drawn here (night_view.mjs does), so hundreds of nights take seconds.
//
//   const place = placeOf(L, PROPS)            where everything is: L as walls.js leaves it, with .hung and .examples
//   const night = createNight(place, rules, measured, seed)   rules: see RULES; measured: night_monster.json
//   night.step(0.25)   night.state   night.result()
//   playNight(place, rules, measured, seed) -> its result
//
// Everybody walks on the floor, from doorway to doorway, round corners and holes, at the game's speeds. What the monster does by the clock (sweeps, hints, menace,
// time away) follows HuntConfig's numbers; what depends on walls and nerves (is someone seen, do they get away) is
// chance, with the odds measure_night.mjs counted in the real Hunt.

import { createRoblox } from './roblox.mjs'
import { R } from './luau.mjs'

export const PLANS = {
  greedy: { name: 'Greedy', about: 'Works until every painting is up. Only hides when chased.' },
  careful: { name: 'Careful', about: 'Hides whenever the lights flicker. With lives, the crew goes home once someone is down to their last.' },
  target: { name: 'Target', about: 'Heads home once the crew has restored a set number of paintings.' },
}
// from: 'game' (read from its settings), 'guess' (about people), 'pace' and 'new' (rules the game doesn't have: 0 is as it is now)
export const RULES = [
  { key: 'crew', name: 'Players', from: 'choice', value: 2, min: 1, max: 6, step: 1 },
  { key: 'lives', name: 'Lives each', zero: 'no limit', from: 'choice', value: 0, min: 0, max: 3, step: 1 }, // each catch costs one; out of them, no respawn. The game has none
  { key: 'target', name: 'Target: paintings', from: 'choice', value: 20, min: 1, max: 500, step: 1 },
  { key: 'wipe', name: 'Wiping one web', unit: 's', from: 'guess', value: 12, min: 1, max: 60, step: 1 },
  { key: 'fumble', name: 'Lifting, aiming, looking for the next', unit: 's', from: 'guess', value: 5, min: 0, max: 30, step: 1 },
  { key: 'patience', name: 'Players stop after', unit: 'min', from: 'guess', value: 45, min: 5, max: 180, step: 5 },
  { key: 'daily', name: 'Nights they play in a day', from: 'guess', value: 2, min: 1, max: 10, step: 1 }, // only matters to a museum that changes every day
  { key: 'quiet', name: 'Quiet start: the monster sleeps', unit: 'min', from: 'pace', value: 0, min: 0, max: 10, step: 0.5 },
  { key: 'build', name: 'Then builds up to full strength over', unit: 'min', from: 'pace', value: 0, min: 0, max: 20, step: 1 },
  { key: 'breather', name: 'Breather after a catch', unit: 's', from: 'pace', value: 0, min: 0, max: 180, step: 10 },
  { key: 'fine', name: 'Fees lost when caught', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 5 },
  { key: 'bold', name: 'Monster bolder for every 10 paintings', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 5 },
  { key: 'heavy', name: 'Slower with a large or grand painting', unit: '%', from: 'new', value: 0, min: 0, max: 80, step: 5 },
]
// Where caught players come back. The game has only its spawn, in the elevator.
export const RESPAWNS = { known: "A room they've been in", elevator: 'The elevator (as in the game)' }
// When the crew gets the same museum again (the same seed), with the paintings they restored still up. All restored: always a new one.
export const MUSEUMS = { night: 'New every night', all: 'Same while all escape', any: 'Same while anyone escapes', day: 'New every day' }
export const stays = (rules, { over, out }, nights) => // nights: how many they have played in it
  over !== 'done' && { night: false, all: over === 'left' && !out, any: over === 'left', day: nights < rules.daily }[rules.museum]
export const defaults = () => ({ plan: 'greedy', preset: 'Normal', respawn: 'known', museum: 'night', ...Object.fromEntries(RULES.map(r => [r.key, r.value])) })
// Rules under which no plan nearly always wins (check_night.mjs): worth leaving after a while, not at once and not never.
// And paced: a quiet start, a slow build-up, a breather after each catch, so that a typical night takes 10 minutes or more.
// By crew size, from 1 to 6: a small one is caught more often each, and gets less done before it should leave.
const LEAVE_AT = [25, 50, 75, 100, 110, 140]
export const balanced = crew => ({ quiet: 2, build: 10, breather: 60, fine: 25, bold: 10, lives: 3, museum: 'any', target: LEAVE_AT[crew - 1] })
export const ENDS = { done: 'Everything restored', left: 'Went home', tired: 'Stopped playing', out: 'Everyone out of lives' }

const WALK = 16, RESPAWN = 5 // studs a second, seconds: Roblox's own
const EASEL_PER = 25, EASEL_MOST = 3 // LevelBuilder's: one easel for every 25 paintings in a room, 1 to 3
const FLICKER_MOST = 60 // seconds a careful player stays hidden for flickering lights: a guess
const HIDE_NEAR = 60 // studs: no hiding place further off than this is run for
const AGAIN = 30 // seconds: caught this soon after coming back counts as caught again
const HOLD_AT = 7, TEAR = 1.5, GIVES_UP = 12 // studs it holds them at; seconds to tear them apart; seconds late that it stops trying
const WEAK = 0.25 // of its strength when it wakes, if the night builds up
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
const HUNT = ['MenaceNearRange', 'MenaceNear', 'MenaceBehindWalls', 'MenaceView', 'ViewRange', 'MenaceChase', 'MenaceFall', 'PeakTime', 'Scares', 'RushPace', 'EasePace', 'GrabFrom', 'SnatchHold', 'AwayDistance', 'AwayMin', 'AwayMax', 'AwayCalm', 'AwayOver', 'LeaveGrace', 'Cooldown',
  'HintAfter', 'HintMin', 'HintMax', 'SweepRadius', 'SweepMin', 'SweepMax', 'SweepRestMin', 'SweepRestMax', 'SweepPace', 'StalkPace', 'WithdrawPace', 'WalkLoudness', 'HearFill', 'LookTime']
export function numbersOf(sources, odds) {
  const { load } = createRoblox({ sources }), file = name => load(`ReplicatedStorage/Shared/${name}.lua`), hunt = file('HuntConfig')
  return {
    game: {
      tiers: file('RestorationConfig').get('Tiers').arr.map(t => ({ name: t.get('Name'), below: t.get('Below'), fee: t.get('Fee'), heavy: ['Large', 'Grand'].includes(t.get('Name')) })),
      shine: file('RestorationConfig').get('CleanPause'), wake: file('GameFlowConfig').get('WakeAfterExit'), flicker: file('LightingConfig').get('BallRange'), monsterWalk: file('NavCrawlerConfig').get('SpiderFloorSpeed'),
    },
    presets: Object.fromEntries(Object.entries(odds.presets).map(([name, o]) => { const c = R.first(hunt.get('For')(name)); return [name, { ...o, hunt: Object.fromEntries(HUNT.map(key => [key, c.get(key)])) }] })),
  }
}

// ---------------------------------------------------------------- Ways over the floor of one space
// floor: its tiles as walls.js has them, whole or cut by an angled wall. way(from, to) -> the corners to walk by, the end
// included; straight if nothing is in between, else along a grid of half tiles, pulled tight. WIDE studs clear of walls.
const WIDE = 1.2, STEP_OF = 2
function floorWays(floor, T) {
  const id = (x, z, size) => (Math.floor(x / size) + 1e5) * 1e6 + Math.floor(z / size) + 1e5 // one number for a square: quicker to look up than text
  const at = new Map()
  for (const { i, j, shape } of floor) { const key = id(i, j, 1); if (!shape) at.set(key, true); else if (at.get(key) !== true) at.set(key, [...at.get(key) || [], shape.map(p => p.map(v => v * T))]) }
  const within = (shape, x, z) => { // in a convex piece, whichever way round it goes
    let side = 0
    for (let k = 0; k < shape.length; k++) { const [ax, az] = shape[k], [bx, bz] = shape[(k + 1) % shape.length], turn = (bx - ax) * (z - az) - (bz - az) * (x - ax); if (Math.abs(turn) < 1e-6) continue; if (side && Math.sign(turn) !== side) return false; side = Math.sign(turn) }
    return true
  }
  const has = (x, z) => { const tile = at.get(id(x, z, T)); return tile === true || !!tile && tile.some(shape => within(shape, x, z)) }
  const roomy = (x, z) => has(x - WIDE, z) && has(x + WIDE, z) && has(x, z - WIDE) && has(x, z + WIDE)
  function clear(a, b) { // its ends may stand in a doorway or by a wall
    const long = flat(a, b), ux = (b[0] - a[0]) / (long || 1), uz = (b[1] - a[1]) / (long || 1)
    for (let d = 0.2; d < long - 0.1; d += 0.8) {
      const x = a[0] + ux * d, z = a[1] + uz * d
      if (!has(x, z)) return false
      if (d > 3 && d < long - 3 && !(has(x - uz * WIDE, z + ux * WIDE) && has(x + uz * WIDE, z - ux * WIDE))) return false
    }
    return true
  }
  let grid // made when a way first isn't straight
  const nodes = () => grid ||= new Map([...at.keys()].flatMap(key => { const j = key % 1e6 - 1e5, i = Math.floor(key / 1e6) - 1e5; return [1, 3].flatMap(a => [1, 3].map(b => [i * T + a * T / 4, j * T + b * T / 4])) }).filter(([x, z]) => roomy(x, z)).map(p => [id(p[0], p[1], STEP_OF), p]))
  const near = p => { // the nearest place on the grid with nothing in between
    let best, least = Infinity
    for (const q of nodes().values()) { const d = flat(p, q); if (d < least && d < 24 && clear(p, q)) { least = d; best = q } }
    return best
  }
  const known = new Map()
  function way(a, b) {
    if (clear(a, b)) return [b]
    const key = `${a}|${b}`
    if (known.has(key)) return known.get(key)
    const from = near(a), to = near(b), all = nodes(), back = new Map(), cost = new Map(), rows = []
    let out
    if (from && to) { // spreads by distance walked and still to go, in steps of a stud
      const put = (p, c, by) => { const k = id(p[0], p[1], STEP_OF); if (c >= (cost.get(k) ?? Infinity) - 1e-9) return; cost.set(k, c); back.set(k, by); (rows[Math.floor(c + flat(p, to))] ||= []).push([p, c]) }
      put(from, 0, null)
      search: for (let r = 0; r < rows.length; r++) for (let n = 0; n < (rows[r]?.length || 0); n++) {
        const [p, c] = rows[r][n]
        if (c > cost.get(id(p[0], p[1], STEP_OF))) continue
        if (p === to) break search
        for (let x = -1; x <= 1; x++) for (let z = -1; z <= 1; z++) if (x || z) { const q = all.get(id(p[0] + x * STEP_OF, p[1] + z * STEP_OF, STEP_OF)); if (q) put(q, c + STEP_OF * Math.hypot(x, z), p) }
      }
      if (cost.has(id(to[0], to[1], STEP_OF))) { // pulled tight: from each corner to the furthest it can see
        const line = [b]
        for (let p = to; p; p = back.get(id(p[0], p[1], STEP_OF))) line.unshift(p)
        out = []
        for (let k = -1, p = a; k < line.length - 1;) { let n = line.length - 1; while (n > k + 1 && !clear(p, line[n])) n--; out.push(p = line[n]); k = n }
      }
    }
    if (known.size > 5e4) known.clear()
    known.set(key, out ||= [b])
    return out
  }
  return { has, way }
}

// ---------------------------------------------------------------- The museum: rooms, doorways, and what is in them
export function placeOf(L, PROPS) {
  const T = L.tile, names = L.spaces.map(s => s.name), index = new Map(names.map((name, k) => [name, k]))
  const doors = L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ spaces: [index.get(a), index.get(b)], at: (axis === 'x' ? [(s0 + s1) / 2, line] : [line, (s0 + s1) / 2]).map(v => v * T) }))
  const doorsOf = names.map((_, k) => doors.flatMap((d, n) => d.spaces.includes(k) ? [n] : []))
  const ground = names.map(name => floorWays(L.floors.get(name) || [], T)), long = (a, way) => way.reduce(([sum, p], q) => [sum + flat(p, q), q], [0, a])[0]
  // From every doorway to every other, and the next one on the way.
  const far = doors.map(() => new Float64Array(doors.length).fill(Infinity)), next = doors.map(() => new Int32Array(doors.length).fill(-1))
  for (const [k, list] of doorsOf.entries()) for (const a of list) for (const b of list) { const d = a === b ? 0 : long(doors[a].at, ground[k].way(doors[a].at, doors[b].at)); if (d < far[a][b]) { far[a][b] = d; next[a][b] = b } }
  for (let k = 0; k < doors.length; k++) for (let a = 0; a < doors.length; a++) for (let b = 0; b < doors.length; b++) if (far[a][k] + far[k][b] < far[a][b] - 1e-9) { far[a][b] = far[a][k] + far[k][b]; next[a][b] = next[a][k] }

  // A spot: { space, at: [x, z] }
  const between = (p, q) => { // -> [studs, first doorway, last doorway]
    if (p.space === q.space) return [flat(p.at, q.at), -1, -1]
    let best = [Infinity, -1, -1]
    for (const a of doorsOf[p.space]) { const to = flat(p.at, doors[a].at); if (to < best[0]) for (const b of doorsOf[q.space]) { const d = to + far[a][b] + flat(doors[b].at, q.at); if (d < best[0]) best = [d, a, b] } }
    return best
  }
  const across = (a, b) => doors[a].spaces.find(s => doors[b].spaces.includes(s)) // the space two doorways share
  const route = (p, q) => { // -> [{ space: the one walked through, at: the next corner }]
    const [studs, a, b] = between(p, q), way = []
    if (studs === Infinity) return null
    let from = p.at
    const leg = (space, to) => { for (const at of ground[space].way(from, to)) way.push({ space, at }); from = to }
    if (a >= 0) { leg(p.space, doors[a].at); for (let k = a; k !== b;) { const n = next[k][b]; leg(across(k, n), doors[n].at); k = n } }
    leg(q.space, q.at)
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
    if (!many || L.spaces[k].kind !== 'Room') return [] // none in corridors: their paintings go to the nearest room's
    const n = Math.min(EASEL_MOST, Math.ceil(many / EASEL_PER)), [x0, x1, z0, z1] = L.spaces[k].box.map(v => v * T), wide = x1 - x0 > z1 - z0
    return Array.from({ length: n }, (_, m) => {
      const want = n === 1 ? middle[k].mid : wide ? [x0 + (x1 - x0) * (m + 0.5) / n, (z0 + z1) / 2] : [(x0 + x1) / 2, z0 + (z1 - z0) * (m + 0.5) / n]
      return { space: k, at: middle[k].tiles.reduce((a, b) => flat(b, want) < flat(a, want) ? b : a) }
    })
  })
  const hides = L.examples.filter(p => PROPS[p.kind].role === 'hide').map(({ room, kind, x, z, face }) => ({ space: index.get(room), at: [x + face[0] * 3, z + face[1] * 3], kind })).filter(p => between(start, p)[0] < Infinity)
  const reach = names.map((_, k) => middle[k].tiles.length > 0 && between(start, { space: k, at: middle[k].mid })[0] < Infinity)
  const rooms = L.spaces.flatMap((s, k) => s.kind === 'Room' && reach[k] ? [k] : [])
  return { names, rooms, doors, art, easels, hides, start, middle, reach, between, route, onFloor: ({ space, at: [x, z] }) => [0, 0.05, -0.05].some(d => ground[space].has(x + d, z + d) || ground[space].has(x + d, z - d)), spaceAt: ([x, z]) => index.get(L.walls.owner.get(`${Math.floor(x / T)},${Math.floor(z / T)}`)) }
}

// ---------------------------------------------------------------- One night
// measured: { game: {what the night takes from the game's settings}, presets: { Normal: { hunt: {HuntConfig's numbers}, seen, caught, ... } } }
// kept: what an earlier night left in this museum (its keep())
export function createNight(place, rules, measured, seed = 1, kept = undefined) {
  const luck = random(seed), some = ([a, b]) => a + luck() * (b - a), any = list => list[Math.floor(luck() * list.length)]
  const { game, presets } = measured, odds = presets[rules.preset], c = odds.hunt
  const feeOf = size => game.tiers.find(t => size < t.below) || game.tiers.at(-1)
  const art = place.art.map(p => ({ ...p, home: p, stage: 'webbed', by: null, spot: p, tier: feeOf(p.size) })), easels = place.easels.map(e => ({ ...e, by: null }))
  const crew = Array.from({ length: rules.crew }, (_, k) => ({ id: k, space: place.start.space, at: [...place.start.at], doing: 'pick', wait: k * 1.5, way: null, piece: null, easel: null, hide: null, caught: 0, menace: 0, moving: false, busy: {}, warned: 0, found: new Set([place.start.space]), back: -99 }))
  const den = place.names.map((_, k) => k).filter(k => place.reach[k]).map(k => ({ space: k, at: place.middle[k].mid }))
  const far = den.reduce((a, b) => Math.abs(place.between(a, place.start)[0] - 120) <= Math.abs(place.between(b, place.start)[0] - 120) ? a : b)
  const beast = { space: far.space, at: [...far.at], way: null, stage: 'Asleep', wait: 0, until: Math.max(game.wake, rules.quiet * 60), pace: 1, calm: 0, scares: 0, trace: 0, peak: 0, after: null, chase: null, home: far, hintAt: 0, look: 0 }
  const S = { time: 0, art, easels, crew, beast, fees: 0, lost: 0, paid: 0, restored: 0, caught: 0, again: 0, chases: 0, escaped: 0, leaving: false, over: null, log: [], history: [0], hunts: [], before: 0 } // before: restored on earlier nights; restored: tonight
  for (const k of kept?.restored || []) { art[k].stage = 'restored'; S.before++ }
  for (const p of crew) for (const k of kept?.found[p.id] || []) p.found.add(k)
  const finished = () => S.before + S.restored === art.length
  const note = (kind, more) => { S.log.push({ time: S.time, kind, ...more }); if (S.log.length > 200) S.log.splice(0, 100) }

  // Along a way: true once it is walked.
  function walk(who, speed, dt) {
    let left = speed * dt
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
  // How strong it is. At first only a part (WEAK), while the night builds up: it sees and hears less, lets more people get
  // away, hunts for a shorter time and stays away longer. Every painting makes it bolder: it sees more, and stays away less.
  const built = () => rules.build ? Math.max(WEAK, Math.min(1, WEAK + (1 - WEAK) * (S.time - Math.max(game.wake, rules.quiet * 60)) / 60 / rules.build)) : 1
  const boldness = () => (1 + rules.bold / 100 * S.restored / 10) * built()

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
    if (!best) { p.doing = S.leaving || finished() ? 'leave' : 'idle'; p.wait = 1; return }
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
    if (p.doing === 'gone' || p.doing === 'aboard' || beast.chase?.held && beast.chase.who === p) return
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
  function goAway(rest = 0) { // rest: seconds more, in which it leaves everyone alone
    Object.assign(beast, { stage: 'Away', pace: c.WithdrawPace, until: S.time + (TRAVEL + some([c.AwayMin, c.AwayMax])) / boldness(), left: S.time, arrived: false, scares: 0, peak: 0, after: null, wait: 0 })
    const from = d => Math.min(...alive().map(p => flat(p.at, d.at)), 1e9), spots = den.filter(d => from(d) >= c.AwayDistance)
    go(beast, spots.length ? spots.reduce((a, b) => place.between(beast, a)[0] <= place.between(beast, b)[0] ? a : b) : den.reduce((a, b) => from(a) >= from(b) ? a : b))
    beast.calm = rest && S.time + rest
    note('away')
  }
  function comeBack() {
    Object.assign(beast, { stage: 'Front', until: S.time + some([c.SweepMin, c.SweepMax]) * built(), trace: S.time, hintAt: S.time + c.Cooldown, home: { space: beast.space, at: [...beast.at] }, way: null, wait: 0, pace: c.SweepPace })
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
    return where ? odds.seen[where][how] * (odds.fit ?? 1) : 0
  }
  function monster(dt) {
    const awake = beast.stage !== 'Asleep', bold = boldness()
    if (!awake) {
      if (S.time < beast.until) return
      if (rules.quiet) { // after a quiet start it comes in where it is furthest from everyone
        const off = d => Math.min(...alive().map(p => flat(p.at, d.at)), 1e9), from = den.reduce((a, b) => off(a) >= off(b) ? a : b)
        beast.space = from.space; beast.at = [...from.at]
      }
      return comeBack()
    }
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
    if (chase) { // the outcome was drawn as it began: it rushes in and grabs them, or eases off and loses them
      const { who } = chase, off = place.between(beast, who)[0], near = chase.held ? HOLD_AT : c.GrabFrom
      if (off > near && S.time - chase.from > 0.3) {
        if (!beast.way?.length || !chase.to || flat(chase.to, who.at) > 3) { go(beast, who); chase.to = [...who.at] } // a new way only once they have moved on
        walk(beast, Math.min(game.monsterWalk * (chase.caught ? c.RushPace : c.EasePace), (off - near) / dt), dt) }
      if (chase.caught && !chase.held && off <= c.GrabFrom + 0.5) { chase.held = S.time; who.way = null }
      if (chase.caught && !chase.held && S.time > chase.end + GIVES_UP) chase.caught = false // it never got near
      if (S.time < (chase.held ? Math.max(chase.end, chase.held + c.SnatchHold + TEAR) : chase.end) || chase.caught && !chase.held) return
      beast.chase = null
      if (chase.caught) {
        letGo(who)
        S.caught++; who.caught++
        S.first ??= S.time / 60
        if (S.time - who.back < AGAIN) S.again++
        const fine = S.fees * rules.fine / 100
        S.fees -= fine; S.lost += fine
        who.hide = null
        who.doing = rules.lives && who.caught >= rules.lives ? 'gone' : 'out'
        who.wait = RESPAWN
        if (who.doing === 'gone') who.left = S.time
        note('caught', { fine, out: who.doing === 'gone' })
      } else { S.escaped++; note('escaped') }
      beast.scares++
      if (chase.caught || beast.scares >= c.Scares) goAway(chase.caught ? rules.breather : 0)
      else { beast.after = { space: who.space, at: [...who.at] }; beast.trace = S.time; beast.way = null; beast.wait = 0; beast.pace = c.StalkPace; beast.searching = S.time + SEARCH }
      return
    }
    const grace = beast.stage === 'Away' && S.time < Math.max(beast.left + c.LeaveGrace, beast.calm)
    if (!grace) for (const p of alive()) {
      const rate = seesIn(p) * bold
      if (!rate || luck() >= 1 - Math.exp(-rate * dt)) continue
      const caught = luck() < odds.caught * built()
      beast.chase = { who: p, from: S.time, caught, end: S.time + any(caught ? odds.catchTimes : odds.escapeTimes) }
      if (beast.stage === 'Away') { beast.stage = 'Front'; beast.until = S.time + some([c.SweepMin, c.SweepMax]) }
      beast.trace = S.time
      S.chases++
      const minute = Math.floor(S.time / 60)
      S.hunts[minute] = (S.hunts[minute] || 0) + 1
      note('seen')
      getAway(p, true)
      return
    }
    const there = walk(beast, game.monsterWalk * beast.pace, dt)
    if (beast.stage === 'Away') {
      if (there && !beast.arrived) { beast.arrived = true; beast.until = S.time + some([c.AwayMin, c.AwayMax]) / bold }
      if (S.time >= beast.until && (Math.max(...crew.map(p => p.menace)) < c.AwayCalm || S.time >= beast.until + c.AwayOver) && S.time >= beast.calm) comeBack()
      return
    }
    beast.peak = Math.max(...crew.map(p => p.menace)) >= 100 ? beast.peak + dt : 0
    if (beast.peak >= c.PeakTime || S.time >= beast.until && !(S.time < beast.searching)) return goAway()
    // It hears steps, and goes to look.
    for (const p of alive()) if (p.moving && flat(p.at, beast.at) < c.WalkLoudness * (p.space === beast.space ? 1 : 0.5) && S.time - (beast.heard || -99) > 8 && luck() < 1 - Math.exp(-dt / c.HearFill * built())) {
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
    const wants = rules.plan === 'careful' && crew.some(last) || rules.plan === 'target' && S.restored >= rules.target || finished()
    if (wants && !S.leaving) { S.leaving = true; note('leaving') }
    const in_ = crew.filter(p => p.doing !== 'gone')
    if (S.time >= S.history.length * 60) S.history.push(S.restored)
    if (!in_.length) S.over = 'out'
    else if (S.leaving && in_.every(p => p.doing === 'aboard')) S.over = finished() ? 'done' : 'left'
    else if (S.time >= rules.patience * 60) S.over = 'tired'
    if (S.over) { S.paid = Math.floor(S.fees / rules.crew); note('over', { how: S.over }) }
  }
  function counts() { // where the paintings are
    const n = { webbed: 0, carried: 0, wiping: 0, clean: 0, restored: S.before + S.restored }
    for (const a of art) if (a.stage !== 'restored') n[a.stage]++
    for (const p of crew) if (p.piece?.stage === 'webbed' && p.doing !== 'fetch') { n.carried++; n.webbed-- }
    return n
  }
  function result() {
    const busy = {}
    for (const p of crew) for (const [k, v] of Object.entries(p.busy)) busy[k] = (busy[k] || 0) + v / crew.length / 60
    return { over: S.over, minutes: S.time / 60, restored: S.restored, total: art.length, fees: S.fees, lost: S.lost, paid: S.paid, caught: S.caught, again: S.again, out: crew.filter(p => p.doing === 'gone').length, chases: S.chases, escaped: S.escaped, busy, history: S.history, stays: crew.map(p => (p.left ?? S.time) / 60), hunts: Array.from(S.hunts, n => n || 0), first: S.first }
  }
  const keep = () => ({ restored: art.flatMap((a, k) => a.stage === 'restored' ? [k] : []), found: crew.map(p => [...p.found]) })
  return { state: S, rules, place, step, counts, built, result, keep }
}

export const STEP = 0.25 // seconds
export function playNight(place, rules, measured, seed) {
  const night = createNight(place, rules, measured, seed)
  while (!night.state.over) night.step(STEP)
  return night.result()
}
// Many nights in a row, by the rule for keeping the museum. A new museum is this one again, all webbed: only its layout would differ.
export function playRow(place, rules, measured, seed, many) {
  const nights = [], museums = [{ nights: 0 }]
  let kept
  for (let k = 0; k < many; k++) {
    const night = createNight(place, rules, measured, seed * 1000 + k, kept), here = museums.at(-1)
    while (!night.state.over) night.step(STEP)
    const { over, out, paid, minutes, total } = night.result()
    nights.push({ over, out, paid, minutes })
    here.nights++
    here.done = (night.state.before + night.state.restored) / total
    if (stays(rules, { over, out }, here.nights)) kept = night.keep()
    else { kept = undefined; here.over = true; museums.push({ nights: 0 }) }
  }
  return { nights, museums: museums.filter(m => m.nights) }
}
export const middleOf = list => { const all = [...list].sort((a, b) => a - b), n = all.length; return n ? (all[(n - 1) >> 1] + all[n >> 1]) / 2 : 0 }
export const spread = (list, share) => { const all = [...list].sort((a, b) => a - b); return all[Math.min(all.length - 1, Math.floor(all.length * share))] ?? 0 }

// ---------------------------------------------------------------- Many nights, in a web worker of the page
// { museum: museumFor(L, PROPS), numbers, jobs: [[name, rules, seed, nights in a row, if more than one]] } -> each { name, seed, result }
export const museumFor = (L, PROPS) => ({ // only what placeOf reads, and no functions: it is sent to the workers
  L: { tile: L.tile, spaces: L.spaces.map(({ name, box, kind }) => ({ name, box, kind })), openings: L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ a, b, axis, line, s0, s1 })), floors: new Map([...L.floors].map(([name, tiles]) => [name, tiles.map(({ i, j, shape }) => ({ i, j, shape }))])),
    hung: L.hung.map(({ room, o, u, n, a0, a1, y0, y1 }) => ({ room, o, u, n, a0, a1, y0, y1 })), examples: L.examples.map(({ room, kind, x, z, face }) => ({ room, kind, x, z, face })), walls: { owner: new Map() } },
  PROPS: Object.fromEntries(Object.entries(PROPS).map(([kind, { role }]) => [kind, { role }])),
})
if (typeof WorkerGlobalScope !== 'undefined') onmessage = ({ data: { museum, numbers, jobs } }) => {
  const place = placeOf(museum.L, museum.PROPS)
  for (const [name, rules, seed, row] of jobs) postMessage({ name, seed, result: row ? playRow(place, rules, numbers, seed, row) : playNight(place, rules, numbers, seed) })
}
