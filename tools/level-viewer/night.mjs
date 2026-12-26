// A whole night played as numbers, after Machinations: paintings go from webbed to clean to restored, fees add up,
// the monster hunts and lets up. Nothing is drawn here (night_view.mjs does), so a night takes seconds.
//
//   const place = placeOf(L, PROPS, lairOf(...))   where everything is: L as generator.mjs leaves it, with .hung and .examples
//   const night = createNight(place, rules, numbers, seed)   rules: see RULES; numbers: numbersOf(sources)
//   night.step(STEP)   night.state   night.result()
//   playNight(place, rules, numbers, seed) -> its result
//
// Everybody walks on the floor, from doorway to doorway, round corners, holes and props, at the game's speeds. The monster is the
// one of the 3D view (hunter.mjs): what it sees, hears and does here is what it does there. Only the crew is made up here.

import { createRoblox } from './roblox.mjs'
import { R } from './luau.mjs'
import { createHunter } from './hunter.mjs'

export const PLANS = {
  greedy: { name: 'Greedy', about: 'Works until every painting is up. Leaves when the lights flicker, and hides only when chased.' },
  careful: { name: 'Careful', about: 'Hides when the lights flicker, or leaves if there is no hiding place near. With lives, the crew goes home once someone is down to their last.' },
  target: { name: 'Target', about: 'Heads home once the crew has restored a set number of paintings.' },
}
// from: 'choice' (how it is played), 'guess' (about people), 'pace' (the game's HuntPacing), 'rule' (the game's, in its code) and 'new' (rules the
// game doesn't have). At 0 a rule does nothing; asGame gives what the game does now.
export const RULES = [
  { key: 'crew', name: 'Players', from: 'choice', value: 2, min: 1, max: 6, step: 1 },
  { key: 'lives', name: 'Lives each', zero: 'no limit', from: 'choice', value: 0, min: 0, max: 3, step: 1 }, // each catch costs one; out of them, no respawn
  { key: 'target', name: 'Target: paintings', from: 'choice', value: 20, min: 1, max: 500, step: 1 },
  { key: 'wipe', name: 'Wiping one web', unit: 's', from: 'guess', value: 12, min: 1, max: 60, step: 1 },
  { key: 'fumble', name: 'Lifting, aiming, looking for the next', unit: 's', from: 'guess', value: 5, min: 0, max: 30, step: 1 },
  { key: 'patience', name: 'Players stop after', unit: 'min', from: 'guess', value: 45, min: 5, max: 180, step: 5 },
  { key: 'odd', name: 'Not working: looking for the monster, teasing it, wandering off', unit: '% of their time', from: 'guess', value: 20, min: 0, max: 100, step: 5 }, // see ODD
  { key: 'daily', name: 'Nights they play in a day', from: 'guess', value: 2, min: 1, max: 10, step: 1 }, // only matters to a museum that changes every day
  { key: 'quiet', name: 'Quiet start: the monster sleeps', unit: 'min', from: 'pace', value: 0, min: 0, max: 10, step: 0.5 },
  { key: 'terror', name: 'Then only terror: it shows itself, but attacks nobody', unit: 'min', from: 'pace', value: 0, min: 0, max: 10, step: 0.5 },
  { key: 'build', name: 'Then builds up to full strength over', unit: 'min', from: 'pace', value: 0, min: 0, max: 20, step: 1 },
  { key: 'breather', name: 'Breather after a catch', unit: 's', from: 'pace', value: 0, min: 0, max: 180, step: 10 },
  { key: 'locks', name: 'Locked rooms', zero: 'none', from: 'rule', value: 0, min: 0, max: 6, step: 1 }, // at most: a small museum has fewer
  { key: 'fine', name: 'Fees lost when caught', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 5 },
  { key: 'stranded', name: 'Paid out if nobody makes it back', unit: '% of the fees', from: 'rule', value: 100, min: 0, max: 100, step: 10 },
  { key: 'faster', name: 'Monster faster at full strength by', unit: '%', from: 'pace', value: 0, min: 0, max: 40, step: 5 },
  { key: 'senses', name: 'Sees and hears further at full strength by', unit: '%', from: 'pace', value: 0, min: 0, max: 60, step: 5 },
  { key: 'round', name: 'Its sight widens at full strength, to all round at 100', unit: '%', from: 'pace', value: 0, min: 0, max: 100, step: 5 },
  { key: 'scares', name: 'Scares them more often at full strength by', unit: '%', from: 'pace', value: 0, min: 0, max: 200, step: 10 },
  { key: 'bold', name: 'Monster bolder for every 10 paintings', unit: '%', from: 'pace', value: 0, min: 0, max: 100, step: 5 },
  { key: 'explore', name: 'Monster bolder once they have discovered every room by', unit: '%', from: 'pace', value: 0, min: 0, max: 100, step: 5 }, // half of them: half of that
  { key: 'moods', name: 'Groups of rooms it is fierce or wild in: how much', zero: 'none', unit: '%', from: 'pace', value: 0, min: 0, max: 200, step: 10 }, // HuntTempers
  { key: 'own', name: 'Paid for what each restored, not in equal shares', unit: '%', from: 'new', value: 0, min: 0, max: 100, step: 10 },
  { key: 'grudge', name: 'Monster goes rather for who restored the most (below 0: the least)', unit: '%', from: 'pace', value: 0, min: -100, max: 100, step: 10 },
  { key: 'heavy', name: 'Slower with a large or grand painting', unit: '%', from: 'new', value: 0, min: 0, max: 80, step: 5 },
]
// The monster's own numbers (HuntConfig) worth trying out here. x: a number is that many of the unit.
export const TUNES = [
  ['What it notices', [
    { key: 'SightRange', name: 'How far it sees', unit: 'x', min: 0.3, max: 2, step: 0.05 },
    { key: 'WalkLoudness', name: 'Hears steps from', unit: 'studs', min: 0, max: 80, step: 1 },
    { key: 'HearOff', name: 'How far off it judges steps', unit: '% of the distance', x: 100, min: 0, max: 1, step: 0.05 },
  ]],
  ['How it finds people', [
    { key: 'HintAfter', name: 'A hint after this long without a trace', unit: 's', min: 5, max: 120, step: 1 },
    { key: 'HintMin', name: 'Hints are off by at least', unit: 'studs', min: 0, max: 60, step: 1 },
    { key: 'HintMax', name: 'Hints are off by at most', unit: 'studs', min: 10, max: 120, step: 1 },
    { key: 'HintArea', name: 'Searches round a hint within', unit: 'studs', x: 45, min: 0.5, max: 4, step: 0.05 },
    { key: 'RoundChance', name: 'Goes there by a roundabout way', unit: '% of the time', x: 100, min: 0, max: 1, step: 0.05 },
    { key: 'LookAgain', name: 'Looks at the same place again after', unit: 's', min: 0, max: 180, step: 5 },
    { key: 'SweepMax', name: 'Hunts for at most', unit: 's', min: 60, max: 300, step: 5 },
    { key: 'AwayMin', name: 'Then stays away for at least', unit: 's', min: 0, max: 120, step: 1 },
    { key: 'AwayMax', name: 'Then stays away for at most', unit: 's', min: 5, max: 180, step: 1 },
  ]],
  ['Terror: only to scare', [
    { key: 'TerrorChance', name: 'Does it while it is away', unit: '% of the times it could', x: 100, min: 0, max: 1, step: 0.05 },
    { key: 'TerrorApartMin', name: 'Then not again for at least', unit: 's', min: 5, max: 120, step: 1 },
    { key: 'TerrorApartMax', name: 'Then not again for at most', unit: 's', min: 10, max: 180, step: 1 },
    { key: 'LurkAttack', name: 'Goes for whoever comes in under it, and else scurries off', unit: '% of the times', x: 100, min: 0, max: 1, step: 0.05 },
    { key: 'LurkMax', name: 'Waits up there for at most', unit: 's', min: 25, max: 120, step: 1 },
    { key: 'TerrorGlimpse', name: 'Scurries off once looked at for', unit: 's', min: 0, max: 3, step: 0.1 },
  ]],
  ['How it walks', [
    { key: 'StrayOff', name: 'Drifts off the shortest way by', unit: 'studs', min: 0, max: 15, step: 0.5 },
    { key: 'StrayWobble', name: 'Wobbles on top of that by', unit: 'studs', min: 0, max: 12, step: 0.5 },
    { key: 'CornerOff', name: 'Swings wide round corners by', unit: 'studs', min: 0, max: 20, step: 0.5 },
    { key: 'RushStray', name: 'As much of both in a chase', unit: '%', x: 100, min: 0, max: 1, step: 0.05 },
  ]],
  ['How it comes at them', [
    { key: 'RushPace', name: 'Rushes at', unit: 'studs a second', x: 8, min: 1.5, max: 5, step: 0.125 },
    { key: 'EasePace', name: 'Slow spells at', unit: 'studs a second', x: 8, min: 0.5, max: 3, step: 0.125 },
    { key: 'DartWeave', name: 'Weaves behind a runner', unit: '% of a full dart', x: 100, min: 0, max: 1, step: 0.05 },
    { key: 'FreezeChance', name: 'Stops dead instead of slowing', unit: '% of the time', x: 100, min: 0, max: 1, step: 0.05 },
    { key: 'TrailMax', name: 'Right behind someone for at most', unit: 's', min: 1.5, max: 10, step: 0.5 },
  ]],
  ['How it grabs and climbs', [
    { key: 'GrabFrom', name: 'Grabs from', unit: 'studs', min: 8, max: 34, step: 1 },
    { key: 'FakeChance', name: 'Fakes a grab', unit: '% of the time', x: 100, min: 0, max: 0.45, step: 0.05 },
  ]],
]
// Where caught players come back. In the game: a room they know (LivesService).
export const RESPAWNS = { known: "A room they've been in", elevator: 'The elevator' }
// When the crew gets the same museum again (the same seed), with the paintings they restored still up. All restored: always a new one.
export const MUSEUMS = { night: 'New every night', all: 'Same while all escape', any: 'Same while anyone escapes', day: 'New every day' }
export const stays = (rules, { over, out }, nights) => // nights: how many they have played in it
  over !== 'done' && { night: false, all: over === 'left' && !out, any: over === 'left', day: nights < rules.daily }[rules.museum]
export const defaults = () => ({ plan: 'greedy', preset: 'Normal', tune: {}, game: {}, respawn: 'known', museum: 'night', ...Object.fromEntries(RULES.map(r => [r.key, r.value])) })
// Rules under which no plan nearly always wins (check_night.mjs): worth leaving after a while, not at once and not never.
// And paced: a quiet start, a slow build-up, a breather after each catch, so that a typical night takes 10 minutes or more.
// By crew size, from 1 to 6: a small one is caught more often each, and gets less done before it should leave.
const LEAVE_AT = [12, 28, 44, 60, 80, 100]
// What makes the monster stronger is the game's own (HuntPacing.lua): numbers.pacing.
export const balanced = (crew, { pacing }) => ({ ...pacing, fine: 25, locks: 6, lives: 3, stranded: 0, museum: 'any', target: LEAVE_AT[crew - 1] })
// The game as it is now, for a crew of this many: its pacing (HuntPacing), lives (LivesConfig), locked rooms, and nothing paid if nobody makes it back.
export const asGame = (crew, { pacing, lives }) => ({ ...defaults(), ...pacing, crew, lives, locks: 6, stranded: 0, target: LEAVE_AT[crew - 1] })
// Rules in words: 'crew=3 SightRange=1.2 Moves.Lurk.On=false Fee.Small=150' -> { crew: 3, tune: {...}, game: {...} }, to lay over others (withRules).
// A key is a rule's, plan, preset, respawn or museum; one of HuntConfig's numbers; or one of GAME's. Anything else is an error, with what it may have meant.
export const GAME = numbers => ({ Flicker: numbers.game.flicker, Weakest: numbers.weakest, ...Object.fromEntries(numbers.game.tiers.map(t => [`Fee.${t.name}`, t.fee])) })
const CHOICES = { plan: PLANS, preset: { Calm: 1, Normal: 1, Relentless: 1 }, respawn: RESPAWNS, museum: MUSEUMS }
export function readRules(words, numbers) {
  const found = { tune: {}, game: {} }, own = GAME(numbers), { hunt } = numbers.presets.Normal, rules = RULES.map(r => r.key)
  for (const word of words.split(/\s+/).filter(Boolean)) {
    const [, key, text] = /^([\w.]+)=(.+)$/.exec(word) || []
    if (!key) throw Error(`"${word}" is not key=value`)
    const value = text === 'true' || (text === 'false' ? false : +text)
    if (key in CHOICES) { if (!(text in CHOICES[key])) throw Error(`${key} is one of ${Object.keys(CHOICES[key]).join(', ')}`); found[key] = text; continue }
    const into = rules.includes(key) ? found : key in hunt ? found.tune : key in own ? found.game : undefined
    if (!into) { const low = key.toLowerCase(), like = [...rules, ...Object.keys(hunt), ...Object.keys(own)].filter(k => k.toLowerCase().includes(low) || low.includes(k.toLowerCase())); throw Error(`no number called ${key}${like.length ? `; perhaps ${like.slice(0, 8).join(', ')}` : ''}`) }
    if (typeof value === 'number' && !Number.isFinite(value) || into === found.tune && typeof value !== typeof hunt[key]) throw Error(`${key} can't be ${text}`)
    into[key] = value
  }
  if (found.crew !== undefined && !(Number.isInteger(found.crew) && found.crew >= 1 && found.crew <= 6)) throw Error('crew is 1 to 6')
  return found
}
export const withRules = (base, more) => ({ ...base, ...more, tune: { ...base.tune, ...more.tune }, game: { ...base.game, ...more.game } })
export const ENDS = { done: 'Everything restored', left: 'Went home', tired: 'Stopped playing', out: 'Everyone out of lives' }

// What people do besides the work: they are curious, or bored, or scared. for: seconds; late: seconds before they run from it when it
// comes after them; near: only when it is in sight, or the lights flicker. All of this is guesswork, and there to try the monster out.
export const ODD = {
  look: { name: 'looks for the monster', for: [20, 45] },
  wander: { name: 'wanders about', for: [15, 40] },
  together: { name: 'sticks to someone', for: [15, 45] },
  camp: { name: 'hides, just in case', for: [15, 40] },
  follow: { name: 'follows the monster', for: [15, 40], near: true, late: 1.2 },
  dare: { name: 'runs right at the monster', for: [6, 15], near: true, late: 2.5 },
  tease: { name: 'teases the monster', for: [10, 25], near: true, late: 0.2 },
  freeze: { name: 'stands frozen, staring at it', for: [3, 8], near: true, late: 4 },
}
const FOLLOW = 25, TEASE = 35 // studs from it: as near as they follow it; as near as they come before they run

const WALK = 16, RESPAWN = 5 // studs a second, seconds: Roblox's own
const EASEL_PER = 25, EASEL_MOST = 3 // LevelBuilder's: one easel for every 25 paintings in a room, 1 to 3
const FLICKER_MOST = 60 // seconds a careful player stays hidden for flickering lights: a guess
const STAY = 40 // studs: in hiding, they wait for it to get further off than this
const GLANCE = 4 // radians a second they turn to look round then: a guess
const ALERT = [0.5, 1.5] // seconds before they act on flickering lights: a guess
const RECALL = 25 // seconds they keep clear of where they last knew it to be: a guess
const HOLD_OUT = 45 // seconds they wait for a safe way to what they were doing, before they risk it: a guess
const KEY_WORTH = 150 // studs they go out of their way for a key that someone lost: a guess
const HIDE_NEAR = 60 // studs: no hiding place further off than this is run for
const AGAIN = 30 // seconds: caught this soon after coming back counts as caught again
const TURN = 1.5 // seconds to turn a key: a guess
const HEELS = 40 // studs: a monster behind them within this is on their heels
const RUN = 20 // studs: with nowhere to hide they run at least this far
const NOTICE = 0.4, STUNNED = 1.5 // seconds before someone it is after runs; before they are up again when it has pulled them out of hiding
const HIDE_FOR = 10 // seconds they stay in after it lost them: a guess
const flat = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])

export function random(seed) {
  return () => {
    seed = (seed + 0x6D2B79F5) | 0
    let t = Math.imul(seed ^ seed >>> 15, 1 | seed)
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t
    return ((t ^ t >>> 14) >>> 0) / 4294967296
  }
}

// The game's own numbers: FROM's files, as text, by name. presets: all of HuntConfig's numbers, for each.
export const FROM = ['RestorationConfig', 'GameFlowConfig', 'NavCrawlerConfig', 'LightingConfig', 'HuntConfig', 'HuntMoves', 'HuntTempers', 'HuntPacing', 'LivesConfig', 'Places'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
export const PRESETS = ['Calm', 'Normal', 'Relentless']
const inside = (table, before = '') => table.entries().flatMap(([k, v]) => ['number', 'boolean'].includes(typeof v) ? [[before + k, v]] : v?.entries ? inside(v, `${before}${k}.`) : [])
// What the code says about each number in HuntConfig: the comment behind it, and what goes on in the lines under it.
export function notesOf(text) {
  const notes = {}
  let last
  for (const line of text.slice(text.indexOf('local Base'), text.indexOf('local Presets')).split('\n')) {
    const [, key, , note] = /^\t([A-Z]\w*) = (.*?)(?:,\s*--\s*(.*))?,?$/.exec(line) || [], [, more] = /^\t+-- (.*)$/.exec(line) || []
    if (key) { if (note) notes[key] = note; last = note && key } else if (more && last) { if (/^\.\.\./.test(more)) last = undefined; else notes[last] += ` ${more}` } else last = undefined
  }
  return Object.fromEntries(Object.entries(notes).map(([k, v]) => [k, v.replace(/^\.\.\.|\.\.\.$/g, '').replace(/:$/, '').trim()]))
}
export function numbersOf(sources) {
  const { load } = createRoblox({ sources }), file = name => load(`ReplicatedStorage/Shared/${name}.lua`), hunt = file('HuntConfig')
  return {
    game: {
      tiers: file('RestorationConfig').get('Tiers').arr.map(t => ({ name: t.get('Name'), below: t.get('Below'), fee: t.get('Fee'), heavy: ['Large', 'Grand'].includes(t.get('Name')) })),
      shine: file('RestorationConfig').get('CleanPause'), wake: file('GameFlowConfig').get('WakeAfterExit'), flicker: file('LightingConfig').get('BallRange'), monsterWalk: file('NavCrawlerConfig').get('SpiderFloorSpeed'),
    },
    pacing: Object.fromEntries(['Quiet', 'Terror', 'Build', 'Breather', 'Faster', 'Senses', 'Round', 'Scares', 'Bold', 'Explore', 'Moods', 'Grudge'].map(name => [name.toLowerCase(), file('HuntPacing').get(name)])), weakest: file('HuntPacing').get('Weakest'), lives: file('LivesConfig').get('Lives'),
    notes: notesOf(sources['ReplicatedStorage/Shared/HuntConfig.lua']),
    // Every number and switch, also those in tables in it, as 'Moves.Lurk.Share', and in lists: 'Cones.2.Range'.
    presets: Object.fromEntries(PRESETS.map(name => [name, { hunt: Object.fromEntries(inside(R.first(hunt.get('For')(name)))) }])),
    tempers: Object.fromEntries(file('HuntTempers').entries().map(([name, t]) => [name, { title: t.get('Title'), about: t.get('About'), times: Object.fromEntries(t.get('Times').entries()) }])),
    // The moves it can make, by group (HuntMoves): what they are, in words.
    moves: file('HuntMoves').get('Groups').arr.map(g => ({ title: g.get('Title'), one: ['Scare', 'Approach', 'Surprise'].includes(g.get('Name')), list: file('HuntMoves').get('List').arr.filter(m => m.get('Group') === g.get('Name')).map(m => ({ name: m.get('Name'), title: m.get('Title'), about: m.get('About') })) })),
  }
}

// ---------------------------------------------------------------- Ways over the floor of one space
// floor: its tiles as the generator has them, whole or cut by an angled wall. way(from, to) -> the corners to walk by, the end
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
// lair: the museum as the monster meets it (hunter.mjs); without it nothing can be played in here.
const paces = new WeakMap() // the game's HuntPace, by the sources it is from
function paceOf(sources) {
  if (!paces.has(sources)) paces.set(sources, createRoblox({ sources }).load('ServerStorage/Components/HuntPace.lua'))
  return paces.get(sources)
}
export function placeOf(L, PROPS, lair) {
  const T = L.tile, names = L.spaces.map(s => s.name), index = new Map(names.map((name, k) => [name, k]))
  const doors = L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ spaces: [index.get(a), index.get(b)], at: (axis === 'x' ? [(s0 + s1) / 2, line] : [line, (s0 + s1) / 2]).map(v => v * T) }))
  const doorsOf = names.map((_, k) => doors.flatMap((d, n) => d.spaces.includes(k) ? [n] : []))
  const ground = names.map(name => floorWays(L.floors.get(name) || [], T)), long = (a, way) => way.reduce(([sum, p], q) => [sum + flat(p, q), q], [0, a])[0]
  // From every doorway to the others of its spaces.
  const legs = doorsOf.flatMap((list, k) => list.flatMap(a => list.map(b => [a, b, a === b ? 0 : long(doors[a].at, ground[k].way(doors[a].at, doors[b].at))])))
  // Locked rooms, in the order they can be opened in: { name, color, sides, doors, room }, their keys' paintings below.
  const locks = (L.locks || []).map(({ name, color, sides, room, doors, key }) => ({ name, color, sides, room: index.get(room), doors: doors.map(d => d.opening), hung: key.hung }))

  // The ways there are while these locks (a bit for each) are shut: { between, route, reaches }.
  function waysWith(shut) {
    const closed = new Set(locks.flatMap((l, k) => shut >> k & 1 ? l.doors : [])), openOf = doorsOf.map(list => list.filter(d => !closed.has(d)))
    // From every doorway to every other, and the next one on the way.
    const far = doors.map(() => new Float64Array(doors.length).fill(Infinity)), next = doors.map(() => new Int32Array(doors.length).fill(-1))
    for (const [a, b, d] of legs) if (!closed.has(a) && !closed.has(b) && d < far[a][b]) { far[a][b] = d; next[a][b] = b }
    for (let k = 0; k < doors.length; k++) for (let a = 0; a < doors.length; a++) for (let b = 0; b < doors.length; b++) if (far[a][k] + far[k][b] < far[a][b] - 1e-9) { far[a][b] = far[a][k] + far[k][b]; next[a][b] = next[a][k] }

    // A spot: { space, at: [x, z] }
    const between = (p, q) => { // -> [studs, first doorway, last doorway]
      if (p.space === q.space) return [flat(p.at, q.at), -1, -1]
      let best = [Infinity, -1, -1]
      for (const a of openOf[p.space]) { const to = flat(p.at, doors[a].at); if (to < best[0]) for (const b of openOf[q.space]) { const d = to + far[a][b] + flat(doors[b].at, q.at); if (d < best[0]) best = [d, a, b] } }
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
    return { between, route }
  }
  const known = new Map(), ways = shut => { if (!known.has(shut)) known.set(shut, waysWith(shut)); return known.get(shut) }, { between, route } = ways(0)
  const middle = L.spaces.map(s => { // the tile nearest the middle of its own
    const tiles = (L.floors.get(s.name) || []).map(t => t.shape ? [0, 1].map(k => t.shape.reduce((sum, p) => sum + p[k], 0) / t.shape.length * T) : [(t.i + 0.5) * T, (t.j + 0.5) * T])
    const mid = [0, 1].map(k => tiles.reduce((sum, p) => sum + p[k], 0) / tiles.length)
    return { mid: tiles.reduce((a, b) => flat(b, mid) < flat(a, mid) ? b : a, tiles[0]), tiles }
  })
  const first = index.get('Elevator') ?? index.get('Lobby') ?? 0, start = { space: first, at: middle[first].mid } // where the game's spawn is, and the way home
  const art = L.hung.map((p, hung) => {
    const mid = (p.a0 + p.a1) / 2
    return { space: index.get(p.room), at: [0, 1].map(c => p.o[c] + p.u[c] * mid + p.n[c] * 3), size: Math.max(p.a1 - p.a0, p.y1 - p.y0), hung }
  }).filter(p => between(start, p)[0] < Infinity)
  for (const l of locks) {
    l.art = art.findIndex(p => p.hung === l.hung) // the painting its key is behind
    // Where one stands to open each of its doors: 2 studs in front of it, on the side away from the room.
    l.fronts = l.doors.flatMap(d => { const { a, b, axis } = L.openings[d], space = index.get(a) === l.room ? index.get(b) : index.get(a); return [2, -2].map(v => axis === 'x' ? [doors[d].at[0], doors[d].at[1] + v] : [doors[d].at[0] + v, doors[d].at[1]]).filter(([x, z]) => ground[space].has(x, z)).slice(0, 1).map(at => ({ space, at })) })
  }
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
  // Groups of rooms that make it fierce or wild: the game's own (HuntPace.lua). Spaces are numbers from 1 there.
  const far = (a, b) => reach[b - 1] ? between(a === start.space + 1 ? start : { space: a - 1, at: middle[a - 1].mid }, { space: b - 1, at: middle[b - 1].mid })[0] : Infinity
  const groups = lair && paceOf(lair.sources).get('Groups')(names.length, start.space + 1, L.spaces.filter(s => s.kind === 'Room').length, far)
  const tempers = names.map((_, k) => groups && R.first(groups).get(k + 1))
  const rooms = L.spaces.flatMap((s, k) => s.kind === 'Room' && reach[k] ? [k] : [])
  return { tile: T, lair, names, tempers, rooms, doors, locks, ways, art, easels, hides, start, middle, reach, between, route, onFloor: ({ space, at: [x, z] }) => [0, 0.05, -0.05].some(d => ground[space].has(x + d, z + d) || ground[space].has(x + d, z - d)), spaceAt: ([x, z]) => index.get(L.walls.owner.get(`${Math.floor(x / T)},${Math.floor(z / T)}`)) }
}

// ---------------------------------------------------------------- One night
// kept: what an earlier night left in this museum (its keep())
export function createNight(place, rules, numbers, seed = 1, kept = undefined) {
  const luck = random(seed), some = ([a, b]) => a + luck() * (b - a), any = list => list[Math.floor(luck() * list.length)]
  const whim = random(seed + 4242) // apart from luck: without odd things a night goes as it would
  const other = rules.game || {}, weakest = other.Weakest ?? numbers.weakest // numbers of the game's that are tried out (GAME)
  const { presets } = numbers, game = { ...numbers.game, flicker: other.Flicker ?? numbers.game.flicker, tiers: numbers.game.tiers.map(t => ({ ...t, fee: other[`Fee.${t.name}`] ?? t.fee })) }, c = { ...presets[rules.preset].hunt, ...rules.tune }
  const feeOf = size => game.tiers.find(t => size < t.below) || game.tiers.at(-1)
  const art = place.art.map(p => ({ ...p, home: p, stage: 'webbed', by: null, spot: p, tier: feeOf(p.size), lost: 0 })), easels = place.easels.map(e => ({ ...e, by: null }))
  const crew = Array.from({ length: rules.crew }, (_, k) => ({ id: k, space: place.start.space, at: [...place.start.at], doing: 'pick', wait: k * 1.5, way: null, piece: null, easel: null, hide: null, caught: 0, menace: 0, moving: false, busy: {}, warned: 0, found: new Set([place.start.space]), back: -99, done: 0, earned: 0, worth: 0, odd: null, tastes: Object.fromEntries(Object.keys(ODD).map(kind => [kind, 0.1 + whim() ** 2])) })) // tastes: some dare more than others
  // Locked rooms. A key: hidden behind its painting, dropped where someone was caught, held by someone, or used: then every door of its room is open.
  const locks = place.locks.slice(0, rules.locks).map((l, k) => ({ ...l, stage: kept?.locks[k] || 'hidden', by: null, spot: place.art[l.art] }))
  let ways, den // as the doors are now: the ways, and the middles of the spaces one can get to
  function opened() {
    ways = place.ways(locks.reduce((sum, l, k) => sum + (l.stage === 'used' ? 0 : 1 << k), 0))
    den = place.names.map((_, k) => k).filter(k => place.reach[k]).map(k => ({ space: k, at: place.middle[k].mid })).filter(d => ways.between(place.start, d)[0] < Infinity)
  }
  opened()
  const pace = (name, ...args) => R.first(paceOf(place.lair.sources).get(name)(...args))
  const hunter = createHunter(place, { preset: rules.preset, seed: Math.floor(luck() * 1e6) + 1, crew: rules.crew, tune: { TerrorFirst: rules.terror, ...rules.tune }, shut: locks.flatMap((l, k) => l.stage === 'used' ? [] : [k]) })
  const far = den.reduce((a, b) => Math.abs(ways.between(a, place.start)[0] - 120) <= Math.abs(ways.between(b, place.start)[0] - 120) ? a : b)
  const beast = { space: far.space, at: [...far.at], stage: 'Asleep', until: Math.max(game.wake, rules.quiet * 60), chase: null, hunt: null, tried: 0 }
  const S = { jobs: {}, turns: [], time: 0, fined: 0, art, easels, crew, beast, fees: 0, lost: 0, paid: 0, restored: 0, burnt: 0, locks, opened: 0, trailing: 0, chasing: 0, longest: 0, caught: 0, again: 0, chases: 0, escaped: 0, leaving: false, over: null, odd: {}, pays: [], log: [], history: [0], hunts: [], before: 0 } // before: restored on earlier nights; restored: tonight
  for (const k of kept?.restored || []) { art[k].stage = 'restored'; S.before++ }
  for (const p of crew) for (const k of kept?.found[p.id] || []) p.found.add(k)
  const finished = () => S.before + S.restored + S.burnt === art.length
  const note = (kind, more) => { S.log.push({ time: S.time, kind, ...more }); if (S.log.length > 200) S.log.splice(0, 100) }

  // Along a way: true once it is walked.
  function walk(who, speed, dt) {
    let left = speed * dt
    while (who.way?.length) {
      const leg = who.way[0], d = flat(who.at, leg.at)
      if (d > 0.01) who.face = [(leg.at[0] - who.at[0]) / d, (leg.at[1] - who.at[1]) / d]
      who.space = leg.space
      if (d > left) { who.at = who.at.map((v, k) => v + (leg.at[k] - v) * left / d); return false }
      left -= d
      who.at = [...leg.at]
      who.way.shift()
    }
    return true
  }
  // From corner to corner, and round the props between them.
  const go = (who, spot) => {
    let from = { space: who.space, at: who.at }
    who.way = (ways.route(who, spot) || []).flatMap(leg => { const round = hunter.around(from, leg) || [leg.at]; from = leg; return round.map(at => ({ space: leg.space, at })) })
  }
  // How strong it is (hunter.strength). At first only a part (HuntPacing's Weakest), while the night builds up. Every painting makes it bolder: it sees
  // and hears further, and stays away less.
  const built = () => pace('Built', (S.time - Math.max(game.wake, rules.quiet * 60)) / 60, rules.build, weakest)
  const discovered = () => place.rooms.filter(k => crew.some(p => p.found.has(k))).length / place.rooms.length
  const boldness = () => pace('Boldness', rules.bold / 100, rules.explore / 100, S.restored, discovered())

  // ---------------------------------------------------------------- The crew
  function letGo(p) {
    p.odd = null
    if (p.piece) { const { piece } = p; piece.by = null; if (piece.stage !== 'restored' && p.doing !== 'fetch' && p.doing !== 'lift') piece.spot = { space: p.space, at: [...p.at] }; if (piece.stage === 'wiping') piece.stage = 'webbed' }
    if (p.easel) p.easel.by = null
    p.piece = p.easel = null
    for (const l of locks) if (l.by === p && l.stage === 'dropped') l.by = null // it was only on its way to it
  }
  // Where it is, they know while the lights flicker round them (hardest nearest to it), and for a while after (saw).
  const near = p => S.beast.stage !== 'Asleep' && !beast.hunt?.quiet && flat(p.at, beast.at) < game.flicker // the lights flicker
  const wary = p => p.saw && S.time - p.saw.time < RECALL
  // How near the way to a spot comes to where they know it is, in studs.
  function comesTo(p, spot) {
    let from = p.at, least = Infinity
    for (const { at } of ways.route(p, spot) || []) {
      const [x, z] = [at[0] - from[0], at[1] - from[1]], t = Math.max(0, Math.min(1, ((p.saw.at[0] - from[0]) * x + (p.saw.at[1] - from[1]) * z) / (x * x + z * z || 1)))
      least = Math.min(least, flat([from[0] + x * t, from[1] + z * t], p.saw.at)); from = at
    }
    return least
  }
  // Can they go there without going nearer to it, to where the lights are steady?
  const safe = (p, spot) => !wary(p) || flat(spot.at, p.saw.at) > game.flicker && comesTo(p, spot) > Math.min(game.flicker * 0.7, flat(p.at, p.saw.at) - 5)
  // The nearest of these it is safe to go to: [it, studs], or [].
  function nearest(p, list, at = o => o, less = () => 0) {
    const all = list.map(o => [o, ways.between(p, at(o))[0] - less(o)]).filter(([, d]) => d < Infinity).sort((a, b) => a[1] - b[1])
    if (!wary(p)) return all[0] || []
    return all.filter(([o]) => flat(at(o).at, p.saw.at) > game.flicker).slice(0, 6).find(([o]) => safe(p, at(o))) || []
  }
  // Out of the flickering lights, with what they have in hand. then: what they do after.
  function leaveArea(p) {
    if (p.doing !== 'dodge') {
      p.then = p.doing === 'hang' ? 'hang' : p.doing === 'carry' || p.doing === 'wipe' ? 'carry' : p.doing === 'leave' ? 'leave' : 'pick'
      if (p.then === 'pick') letGo(p)
      if (p.then === 'carry') { p.piece.stage = 'webbed'; if (p.easel) p.easel.by = null; p.easel = null }
      p.since = S.time
    }
    p.doing = 'dodge'; p.look = S.time + 1
    const [spot] = nearest(p, den)
    if (spot) return go(p, spot)
    // Nowhere steady that way: to where it is furthest off, but not past it.
    const off = flat(p.at, p.saw.at), ok = den.filter(d => flat(d.at, p.saw.at) > off + 10).sort((a, b) => ways.between(p, a)[0] - ways.between(p, b)[0]).slice(0, 8).filter(d => comesTo(p, d) > off - 5)
    if (ok.length) go(p, ok.reduce((a, b) => flat(a.at, p.saw.at) >= flat(b.at, p.saw.at) ? a : b))
  }
  // On with what they were doing, if that is safe by now.
  function goOn(p) {
    if (S.time - p.since > HOLD_OUT) { p.saw = null; p.calm = S.time + 15 }
    if (p.then === 'carry') { if (nearest(p, easels.filter(e => !e.by))[0]) toEasel(p) }
    else if (p.then === 'hang') { if (safe(p, p.piece.home)) { p.doing = 'hang'; go(p, p.piece.home) } }
    else if (p.then === 'leave' || S.leaving) { if (safe(p, place.start)) { p.doing = 'leave'; go(p, place.start) } }
    else pick(p)
    return p.doing !== 'dodge'
  }
  function pick(p) {
    const held = !S.leaving && locks.find(l => l.by === p && l.stage === 'held' && nearest(p, l.fronts)[0])
    if (held) { // to the nearest of its doors
      p.doing = 'unlock'
      go(p, nearest(p, held.fronts)[0])
      return
    }
    // What it dropped comes first if it is near: paintings off their walls are done before others.
    const [best, least = Infinity] = nearest(p, art.filter(a => !a.by && a.stage !== 'restored' && a.stage !== 'burnt'), a => a.spot, a => a.spot !== a.home ? 40 : 0)
    const lying = !S.leaving && locks.find(l => l.stage === 'dropped' && !l.by && ways.between(p, l.spot)[0] - KEY_WORTH < least && safe(p, l.spot)) // a key that someone lost
    if (lying) { lying.by = p; p.doing = 'key'; go(p, lying.spot); return }
    if (!best) { if (p.doing !== 'dodge' || !wary(p)) p.doing = S.leaving || finished() ? 'leave' : 'idle'; p.wait = 1; return }
    p.piece = best; best.by = p; p.doing = 'fetch'; go(p, best.spot)
  }
  const speedWith = p => WALK * (p.piece && (p.piece.stage !== 'webbed' || p.doing === 'carry' || p.doing === 'dodge') ? (p.piece.tier.heavy ? 1 - rules.heavy / 100 : 1) : 1)
  function toEasel(p) {
    const [best] = nearest(p, easels.filter(e => !e.by))
    if (!best && wary(p) && easels.some(e => !e.by)) { p.doing = 'carry'; return leaveArea(p) } // the free ones are all near it
    if (!best) { p.wait = 1; return } // all taken: it waits
    p.easel = best; best.by = p; p.doing = 'carry'; go(p, best)
  }
  function hideFrom(p) { // the nearest hiding place, unless the monster is nearer to it
    let best, least = HIDE_NEAR
    for (const h of place.hides) { const d = ways.between(p, h)[0]; if (d < least && !crew.some(o => o !== p && o.hide === h) && ways.between(beast, h)[0] > d) { least = d; best = h } }
    return best
  }
  function getAway(p, chased) { // drops everything and hides
    const spot = hideFrom(p)
    if (!spot && !chased) return false
    if (p.doing !== 'flee' && p.doing !== 'hidden') letGo(p)
    p.hide = spot || null
    p.doing = 'flee'
    if (spot) go(p, spot)
    else { // to somewhere else, that it isn't nearer to; or else to where it is furthest from
      p.saw = { at: [...beast.at], time: S.time }
      const off = flat(p.at, beast.at), far = d => ways.between(beast, d)[0], others = den.filter(d => ways.between(p, d)[0] > RUN && far(d) < Infinity)
      const good = others.filter(d => far(d) > ways.between(p, d)[0])
      go(p, any(good.filter(d => comesTo(p, d) > off - 5)) || any(good) || others.reduce((a, b) => far(b) > far(a) ? b : a, others[0] || place.start))
    }
    return true
  }
  // ---- Something else than the work
  const sees = p => beast.stage !== 'Asleep' && flat(p.at, beast.at) <= 90 && besides(p, beast.at) < 60 && hunter.inView(p)
  const face = (p, at) => { const d = flat(p.at, at); if (d > 0.1) p.face = [(at[0] - p.at[0]) / d, (at[1] - p.at[1]) / d] }
  function begin(p, kind) {
    letGo(p) // drops what it was at
    p.doing = 'odd'; p.way = null; p.wait = 0
    p.odd = { kind, until: S.time + ODD[kind].for[0] + whim() * (ODD[kind].for[1] - ODD[kind].for[0]), plan: 0, seen: S.time }
    S.odd[kind] = (S.odd[kind] || 0) + 1
    note('odd', { who: p.id, what: kind })
    if (kind !== 'camp') return
    const spot = hideFrom(p)
    if (spot) { p.camp = p.odd.until - S.time; p.odd = null; p.hide = spot; p.doing = 'flee'; go(p, spot) } else p.odd.kind = 'wander'
  }
  // Every half second: does it get the better of them? So that it takes up that much of their time.
  function tempted(p) {
    if (!rules.odd || S.leaving || S.time < p.back + 3) return
    const now = Math.floor(S.time * 2)
    if (p.asked === now) return
    p.asked = now
    const seen = sees(p), close = seen || near(p), part = Math.min(rules.odd / 100, 0.98), first = seen && !p.watching
    p.watching = seen
    const can = Object.keys(ODD).filter(k => !ODD[k].near === !close && (k !== 'together' || crew.some(o => o !== p && present(o))) && (k !== 'look' || beast.stage !== 'Asleep')), weigh = p.tastes
    // Mostly just as it comes into sight: that is when people do something about it.
    if (whim() >= (first ? Math.min(1, part * 1.5) : part / (1 - part) / 25 / 2)) return
    let pick = whim() * can.reduce((sum, k) => sum + weigh[k], 0)
    begin(p, can.find(k => (pick -= weigh[k]) <= 0) || can.at(-1))
  }
  const present = o => !['out', 'gone', 'aboard', 'hidden'].includes(o.doing)
  function oddly(p, dt) {
    const { odd } = p, { kind } = odd, seen = sees(p), stop = () => { p.odd = null; p.doing = 'pick'; p.way = null }
    if (seen) odd.seen = S.time
    if (S.time > odd.until) return stop()
    if (seen && kind === 'look') { const can = Object.keys(ODD).filter(k => ODD[k].near); return begin(p, can.reduce((a, b) => p.tastes[b] * whim() > p.tastes[a] * whim() ? b : a)) } // there it is
    if (kind === 'freeze') return face(p, beast.at)
    const off = flat(p.at, beast.at)
    if (kind === 'tease' && seen && off < TEASE) return void getAway(p, true) // and off they run
    if (S.time >= odd.plan) {
      odd.plan = S.time + 1
      if (ODD[kind].near) {
        if (S.time - odd.seen > 6 && !near(p)) return stop() // lost it
        if (kind === 'follow' && seen && off < FOLLOW || kind === 'dare' && off < 4) p.way = null
        else if (seen || near(p)) go(p, beast) // else on to where it last was
      } else if (kind === 'together') {
        const other = crew.filter(o => o !== p && present(o)).sort((a, b) => flat(a.at, p.at) - flat(b.at, p.at))[0]
        if (!other) return stop()
        if (flat(other.at, p.at) > 8 || other.space !== p.space) go(p, other); else p.way = null
      } else if (!p.way?.length) { // to where the lights flicker or it was last; else anywhere, best where they haven't been
        const last = kind === 'look' && (near(p) ? beast : p.saw && den.reduce((a, b) => flat(b.at, p.saw.at) < flat(a.at, p.saw.at) ? b : a)), fresh = den.filter(d => !p.found.has(d.space))
        const from = fresh.length && kind === 'wander' ? fresh : den, to = last && flat(last.at, p.at) > 15 ? last : from[Math.floor(whim() * from.length)]
        if (last && to === last) p.saw = null // looked there
        go(p, to)
      }
    }
    p.moving = !!p.way?.length && !walk(p, WALK, dt)
    if (!p.moving && ODD[kind].near) face(p, beast.at)
  }
  // A room they have been in themselves (never a corridor), any but the one the monster is in.
  function comesBack(p) {
    if (rules.respawn === 'elevator') return place.start
    const space = any(place.rooms.filter(k => p.found.has(k) && k !== beast.space))
    return space === undefined ? null : { space, at: place.middle[space].mid }
  }
  function person(p, dt) {
    if (p.doing !== 'out') p.found.add(p.space)
    const bucket = { fetch: 'walking', carry: 'walking', hang: 'walking', leave: 'walking', pick: 'walking', wipe: 'wiping', lift: 'walking', key: 'walking', unlock: 'walking', turn: 'walking', flee: 'hiding', dodge: 'hiding', hidden: 'hiding', odd: 'odd', out: 'out', gone: 'out', idle: 'waiting', aboard: 'waiting' }[p.doing]
    p.busy[bucket] = (p.busy[bucket] || 0) + dt
    p.moving = false
    if (p.doing === 'gone' || p.doing === 'aboard' || p.held || p.stun > S.time) return
    if (p.doing === 'out') {
      if ((p.wait -= dt) > 0) return
      const spot = comesBack(p)
      if (!spot) return // the monster is in the only room they know: they wait until it leaves
      Object.assign(p, { space: spot.space, at: [...spot.at], doing: 'pick', way: null, wait: 0, back: S.time })
      note('respawn', { who: p.id, space: spot.space, beast: beast.space })
    }
    const hunted = beast.chase?.who === p, flickers = near(p)
    if (flickers) p.saw = { at: [...beast.at], time: S.time }
    if (hunted && S.time - beast.chase.from > (p.odd ? ODD[p.odd.kind].late ?? NOTICE : NOTICE) && p.doing !== 'flee' && p.doing !== 'hidden') getAway(p, true)
    if (!hunted && rules.plan === 'careful' && p.doing !== 'odd' && p.doing !== 'flee' && p.doing !== 'hidden' && near(p) && S.time > p.warned) { if (!getAway(p, false)) p.warned = S.time + 5 }
    // The lights flicker: out of here, unless the way they are on leads out by itself, or they are all but done.
    if (!flickers) p.alert = 0
    else if (!['flee', 'hidden', 'dodge', 'odd'].includes(p.doing) && !(S.time < p.calm)) {
      p.alert ||= S.time + some(ALERT)
      if (S.time < p.alert && !p.moving && !hunted && p.face) { const a = Math.atan2(p.face[1], p.face[0]) + dt * GLANCE; p.face = [Math.cos(a), Math.sin(a)] } // what was that? They look round
      if (S.time >= p.alert) {
        p.alert = S.time + 1 // they look again
        if (!(p.doing === 'wipe' && p.wait < 3) && !(p.way?.length && safe(p, p.way.at(-1)))) leaveArea(p)
      }
    }
    if (!hunted && !['flee', 'hidden', 'odd'].includes(p.doing)) tempted(p)
    if (p.doing === 'odd') return oddly(p, dt)
    if (p.doing === 'dodge') {
      p.moving = !walk(p, speedWith(p), dt)
      if (S.time < p.look) return
      p.look = S.time + 1
      if (!goOn(p) && !p.moving && flickers) leaveArea(p) // it comes after them
      return
    }
    if (p.doing === 'flee') {
      p.moving = true
      if (walk(p, WALK, dt)) {
        if (p.hide) { p.doing = 'hidden'; p.wait = p.camp || HIDE_FOR; p.camp = 0 }
        else if (hunted) getAway(p, true) // still after them: on to somewhere else
        else p.doing = 'pick'
      }
      return
    }
    if (p.doing === 'hidden') {
      if ((p.wait -= dt) > 0 || hunted || p.wait > -FLICKER_MOST && flickers && (rules.plan === 'careful' || flat(p.at, beast.at) < STAY)) return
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
    else if (p.doing === 'key') { p.doing = 'pick'; for (const l of locks) if (l.by === p && l.stage === 'dropped') { l.stage = 'held'; note('key', { who: p.id, name: l.name }) } }
    else if (p.doing === 'unlock') { p.doing = 'turn'; p.wait = TURN }
    else if (p.doing === 'turn') {
      p.doing = 'pick'
      for (const l of locks) if (l.by === p && l.stage === 'held') { l.stage = 'used'; l.by = null; S.opened++; note('unlocked', { who: p.id, name: l.name, room: l.room }); break }
      locks.forEach((l, k) => { if (l.stage === 'used') hunter.unlock(k) })
      opened()
    }
    else if (p.doing === 'lift') {
      const behind = locks.find(l => l.stage === 'hidden' && art[l.art] === piece)
      if (behind) { behind.stage = 'held'; behind.by = p; note('key', { who: p.id, name: behind.name }) }
       if (piece.stage === 'clean') { p.doing = 'hang'; go(p, piece.home) } else toEasel(p) }
    else if (p.doing === 'carry') { p.doing = 'wipe'; piece.stage = 'wiping'; p.wait = rules.wipe * (0.7 + luck() * 0.6) + game.shine; note('easel') }
    else if (p.doing === 'wipe') { piece.stage = 'clean'; p.easel.by = null; p.easel = null; p.doing = 'hang'; go(p, piece.home); note('clean') }
    else if (p.doing === 'hang') {
      piece.stage = 'restored'; piece.by = null; piece.spot = piece.home; p.piece = null
      S.restored++; S.fees += piece.tier.fee - piece.lost
      p.done++; p.earned += piece.tier.fee - piece.lost; piece.who = p
      { const most = Math.max(...crew.map(o => o.done)); for (const o of crew) o.worth = o.done / most }
      p.doing = 'pick'; p.wait = rules.fumble / 2
      note('restored', { fee: piece.tier.fee - piece.lost })
    } else if (p.doing === 'leave') p.doing = 'aboard'
  }

  // ---------------------------------------------------------------- The monster
  const alive = () => crew.filter(p => p.doing !== 'out' && p.doing !== 'gone' && p.doing !== 'aboard')
  // How far off to the side of where they look it is: 0 is straight ahead, 180 behind them.
  const besides = (p, at) => { const d = flat(p.at, at); return !p.face || d < 0.1 ? 0 : Math.acos(Math.max(-1, Math.min(1, ((at[0] - p.at[0]) * p.face[0] + (at[1] - p.at[1]) * p.face[1]) / d))) * 180 / Math.PI }
  function caught(who) {
    letGo(who)
    for (const l of locks) if (l.by === who) Object.assign(l, { stage: 'dropped', by: null, spot: { space: who.space, at: [...who.at] } }) // its keys lie where it was caught
    S.caught++; who.caught++
    S.first ??= S.time / 60
    if (S.time - who.back < AGAIN) S.again++
    const fine = S.fees * rules.fine / 100
    if (S.fees) S.fined++
    S.fees -= fine; S.lost += fine
    who.hide = null; who.held = false
    who.doing = rules.lives && who.caught >= rules.lives ? 'gone' : 'out'
    who.wait = RESPAWN
    if (who.doing === 'gone') who.left = S.time
    note('caught', { fine, out: who.doing === 'gone' })
    if (rules.breather) hunter.calm(rules.breather)
  }
  let grudge = 0
  function monster(dt) {
    if (beast.stage === 'Asleep') {
      if (S.time < beast.until) return
      if (rules.quiet) { // after a quiet start it comes in where it is furthest from everyone
        const off = d => Math.min(...alive().map(p => flat(p.at, d.at)), 1e9), all = den.filter(d => hunter.free(d, place.start)), close = rules.terror ? all.filter(d => off(d) > 80 && off(d) < 200) : []
        const from = (close.length ? close : all).reduce((a, b) => off(a) >= off(b) ? a : b, place.start) // to scare them first it needn't come from the far end
        beast.space = from.space; beast.at = [...from.at]
      }
      hunter.wake(beast)
      beast.stage = 'Front'
      note('back')
    }
    hunter.strength(built(), boldness(), { faster: rules.faster / 100, senses: rules.senses / 100, round: rules.round / 100, scares: rules.scares / 100 })
    const mood = rules.moods ? place.tempers[beast.space] : undefined
    if (mood !== beast.mood || beast.moods !== rules.moods) {
      beast.mood = mood; beast.moods = rules.moods
      hunter.temper(mood, rules.moods / 100)
    }
    if (grudge !== rules.grudge) hunter.tune('Grudge', (grudge = rules.grudge) / 100)
    const h = beast.hunt = hunter.step(crew, dt)
    // How long it was at each job of its behavior tree, how often it took it up, and the last few changes.
    const what = h.job === 'Terror' ? h.terror.kind : '', job = S.jobs[h.job] ||= { time: 0, times: 0 }, was = S.turns.at(-1)
    job.time += dt
    if (was?.job !== h.job || what && was.what !== what) { if (was?.job !== h.job) job.times++; S.turns.push({ time: S.time, job: h.job, what }); if (S.turns.length > 8) S.turns.shift() }
    beast.at = h.at; beast.space = h.space
    if (h.stage !== beast.stage) { beast.stage = h.stage; note(h.stage === 'Away' ? 'away' : 'back') }
    crew.forEach((p, k) => {
      p.menace = h.menaces[k]
      if (p.doing === 'out' || p.doing === 'gone' || p.doing === 'aboard') return
      if (h.held[k] && !p.held) p.way = null
      p.held = h.held[k]
      if (h.thrown[k] && p.hide) { p.at = [monster3(k)[0], monster3(k)[2]]; p.hide = null; p.doing = 'pick'; p.stun = S.time + STUNNED } // pulled out: up, and off again
    })
    const { chase } = beast, after = ['Chase', 'Flank', 'Grab', 'Gather', 'CheckHiding'].includes(h.job) && (h.target >= 0 || ['Flank', 'CheckHiding'].includes(h.job) && chase), who = after && (crew[h.target] || chase.who)
    for (const [k, p] of crew.entries()) if (h.dead[k] && p.doing !== 'out' && p.doing !== 'gone') { if (chase?.who === p) beast.chase = null; caught(p) }
    if (!after || who.doing === 'out' || who.doing === 'gone') { if (beast.chase) { beast.chase = null; S.escaped++; note('escaped') } return }
    if (!beast.chase) {
      beast.chase = { who, from: S.time }
      S.chases++
      const minute = Math.floor(S.time / 60)
      S.hunts[minute] = (S.hunts[minute] || 0) + 1
      note('seen')
    } else if (beast.chase.who !== who) Object.assign(beast.chase, { who, from: S.time, trail: 0 })
    // How long it is right behind someone who can't see it.
    const on = beast.chase, behind = h.job === 'Chase' && who.moving && besides(who, beast.at) > c.GrabFront && flat(who.at, beast.at) < HEELS
    S.chasing += dt
    if (behind) S.trailing += dt
    on.trail = behind ? (on.trail || 0) + dt : 0
    S.longest = Math.max(S.longest, on.trail)
  }
  const monster3 = k => hunter.monster.crew[k].at()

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
    if (S.over) { if (S.over === 'out' && rules.stranded < 100) { const less = S.fees * (1 - rules.stranded / 100); S.fees -= less; S.lost += less } S.paid = Math.floor(S.fees / rules.crew); S.pays = pays(); note('over', { how: S.over }) }
  }
  // What each takes home: an equal share, or (rules.own) more or less of it by what they earned themselves.
  function pays() {
    const own = rules.own / 100, all = crew.reduce((sum, p) => sum + p.earned, 0)
    return crew.map(p => Math.floor(S.fees * (all ? (1 - own) / crew.length + own * p.earned / all : 1 / crew.length)))
  }
  function counts() { // where the paintings are
    const n = { webbed: 0, carried: 0, wiping: 0, clean: 0, restored: S.before + S.restored }
    for (const a of art) if (a.stage !== 'restored' && a.stage !== 'burnt') n[a.stage]++
    for (const p of crew) if (p.piece?.stage === 'webbed' && p.doing !== 'fetch') { n.carried++; n.webbed-- }
    return n
  }
  function result() {
    const busy = {}, jobs = Object.fromEntries(Object.entries(S.jobs).map(([k, j]) => [k, j.time / 60])) // minutes at each of the monster's jobs
    for (const p of crew) for (const [k, v] of Object.entries(p.busy)) busy[k] = (busy[k] || 0) + v / crew.length / 60
    return { over: S.over, jobs, minutes: S.time / 60, restored: S.restored, total: art.length, fees: S.fees, lost: S.lost, fined: S.fined, paid: S.paid, pays: S.pays, odd: S.odd, caught: S.caught, again: S.again, out: crew.filter(p => p.doing === 'gone').length, locks: locks.length, opened: S.opened, trailing: S.chasing ? S.trailing / S.chasing : 0, longest: S.longest, chases: S.chases, escaped: S.escaped, busy, history: S.history, stays: crew.map(p => (p.left ?? S.time) / 60), hunts: Array.from(S.hunts, n => n || 0), first: S.first, moves: { ...beast.hunt?.times } }
  }
  const keep = () => ({ restored: art.flatMap((a, k) => a.stage === 'restored' ? [k] : []), found: crew.map(p => [...p.found]), locks: locks.map(l => l.stage === 'hidden' || l.stage === 'used' ? l.stage : 'dropped') }) // a key nobody used lies under its painting the next night
  // Someone who walks inside with the flamethrower (museum_view.mjs) has burnt the painting at a place in L.hung so far: it is worth
  // less, and at 1 it is gone, with what it was worth (RestorationService). worth: its fee -> what is left of it.
  const at = hung => art.find(a => a.hung === hung), hangs = hung => { const a = at(hung); return !a || a.stage === 'restored' || a.stage === 'webbed' && a.spot === a.home && !(a.by?.piece === a && !['fetch', 'lift'].includes(a.by.doing)) }
  function scorch(hung, burn, worth) {
    const a = at(hung)
    if (!a || a.stage === 'burnt') return
    const lost = a.tier.fee - worth(a.tier.fee), more = lost - a.lost
    a.lost = lost
    if (a.who) { S.fees -= more; a.who.earned -= more }
    if (burn < 1) return
    if (a.who) S.restored--
    else if (a.stage === 'restored') S.before--
    else {
      if (a.by) { const p = a.by; letGo(p); p.doing = 'pick'; p.wait = 0 }
      for (const l of locks) if (l.stage === 'hidden' && art[l.art] === a) l.stage = 'dropped' // the key behind it falls
    }
    a.stage = 'burnt'; a.who = undefined; S.burnt++
    note('burnt')
  }
  return { state: S, rules, place, step, counts, built, result, keep, hunter, hangs, scorch }
}

export const STEP = 0.1 // seconds: Hunt thinks as often
export function playNight(place, rules, numbers, seed) {
  const night = createNight(place, rules, numbers, seed)
  while (!night.state.over) night.step(STEP)
  return night.result()
}
// Many nights in a row, by the rule for keeping the museum. A new museum is this one again, all webbed: only its layout would differ.
export function playRow(place, rules, numbers, seed, many) {
  const nights = [], museums = [{ nights: 0 }]
  let kept
  for (let k = 0; k < many; k++) {
    const night = createNight(place, rules, numbers, seed * 1000 + k, kept), here = museums.at(-1)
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
// { museum: museumFor(L, PROPS, lair), numbers }, then { job: [name, rules, seed, nights in a row, if more than one] } one at a time -> each { name, seed, result }
export const museumFor = (L, PROPS, lair) => ({ // only what placeOf reads, and no functions: it is sent to the workers
  L: { tile: L.tile, spaces: L.spaces.map(({ name, box, kind }) => ({ name, box, kind })), openings: L.openings.map(({ a, b, axis, line, s0, s1 }) => ({ a, b, axis, line, s0, s1 })), floors: new Map([...L.floors].map(([name, tiles]) => [name, tiles.map(({ i, j, shape }) => ({ i, j, shape }))])),
    hung: L.hung.map(({ room, o, u, n, a0, a1, y0, y1 }) => ({ room, o, u, n, a0, a1, y0, y1 })), locks: (L.locks || []).map(({ name, color, sides, room, doors, key }) => ({ name, color, sides, room, doors: doors.map(({ opening }) => ({ opening })), key: { hung: key.hung } })), examples: L.examples.map(({ room, kind, x, z, face }) => ({ room, kind, x, z, face })), walls: { owner: L.walls.owner } },
  lair: { ...lair, data: { ...lair.data, navs: undefined } },
  PROPS: Object.fromEntries(Object.entries(PROPS).map(([kind, { role }]) => [kind, { role }])),
})
if (typeof WorkerGlobalScope !== 'undefined') {
  let place, numbers
  onmessage = ({ data }) => {
    if (data.museum) { place = placeOf(data.museum.L, data.museum.PROPS, data.museum.lair); numbers = data.numbers }
    if (!data.job) return
    const [name, rules, seed, row] = data.job
    postMessage({ name, seed, result: row ? playRow(place, rules, numbers, seed, row) : playNight(place, rules, numbers, seed) })
  }
}
