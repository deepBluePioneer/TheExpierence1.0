// Plays nights without the browser and compares variations, on the same museums with the same luck:
//     node sim.mjs crew=2                                      the game as it is now
//     node sim.mjs crew=3 vs SightRange=1.2 vs quiet=4 breather=90      ...against two variations of it
//     node sim.mjs crew=2 vs RushPace=2.75,3.25,3.75            a list makes a variation of each
//     node sim.mjs keys [part of a name]                       every number there is to change, and what it is now
// What comes before the first "vs" holds for all. Keys are those of night.mjs's readRules. plan=mixed, unless one is given: the three ways to play in turn.
//     --nights=120   at most, for each (it stops as soon as the differences are sure)      --least=48
//     --rooms=15 --museums=6 --seed=1      --watch   opens the first night live in the viewer      --json   all numbers, for a script
//     --goal='minutes>=10'   what the averages should come to, instead of GOALS (more than once)
// ± is what the average may be off by, 95 times in 100. A difference is marked * when it is hardly chance (about 1 in 100).
import { execFile, fork } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import v8 from 'node:v8'
import { FILES, lairOf } from './hunter.mjs'
import { FROM, GAME, PLANS, RULES, STEP, asGame, createNight, museumFor, numbersOf, placeOf, readRules, withRules } from './night.mjs'

const HERE = new URL('.', import.meta.url), KEEP = new URL('.museums/', HERE), PORT = 8766
const read = file => fs.readFileSync(new URL(`../../src/${file}`, HERE), 'utf8'), texts = files => Object.fromEntries(files.map(f => [f, read(f)]))
const mean = list => list.reduce((a, b) => a + b, 0) / list.length, share = list => 100 * mean(list.map(Number))
const crewOf = r => r.stays.length, lull = r => { let most = 0, run = 0; for (const n of r.hunts.slice(r.chase ?? 0)) most = Math.max(most, run = n ? 0 : run + 1); return most }

// [group, key, name, unit, of one night (undefined: doesn't count), worth: a smaller difference doesn't matter, so nights stop once it is known that well]
const METRICS = [
  ['Pacing', 'minutes', 'Length of a night', 'min', r => r.minutes, 1.5],
  ['Pacing', 'ten', 'Players who get to play 10 minutes', '%', r => share(r.stays.map(m => m >= 10))],
  ['Pacing', 'chase', 'First chase', 'min', r => r.chase],
  ['Pacing', 'first', 'First catch', 'min', r => r.first],
  ['Pacing', 'chases', 'Chases in 10 minutes', '', r => r.chases / r.minutes * 10],
  ['Pacing', 'scares', 'Scares in 10 minutes', '', r => r.scares / r.minutes * 10],
  ['Pacing', 'calm', 'Longest time without a chase, once they began', 'min', lull],
  ['Difficulty', 'caught', 'Catches, for each player', '', r => r.caught / crewOf(r), 0.3],
  ['Difficulty', 'lost', 'Nights nobody makes it back', '%', r => 100 * (r.over === 'out'), 12],
  ['Difficulty', 'all', 'Nights everyone makes it back', '%', r => 100 * (r.over !== 'out' && !r.out)],
  ['Difficulty', 'away', 'Chases they get away from', '%', r => r.chases ? 100 * r.escaped / r.chases : undefined],
  ['Difficulty', 'again', 'Caught within 30 s of coming back, for each player', '', r => r.again / crewOf(r)],
  ['Difficulty', 'hiding', 'Time spent running, hiding or out', '%', r => 100 * ((r.busy.hiding || 0) + (r.busy.out || 0)) / r.minutes],
  ...[['hunts', 'Hunting someone', ['Chase', 'Flank', 'Grab', 'Gather']], ['searches', 'Searching for them', ['Stalk', 'CheckHiding', 'Hint']], ['patrols', 'Patrolling', ['Sweep']], ['terrors', 'Scaring them', ['Terror']], ['gone', 'Going away, or gone', ['Leave', 'Away']]]
    .map(([key, name, jobs]) => ['Monster, of the time it is awake', key, name, '%', r => { const all = Object.values(r.jobs).reduce((a, b) => a + b, 0); return all ? 100 * jobs.reduce((sum, j) => sum + (r.jobs[j] || 0), 0) / all : undefined }]),
  ['Economy', 'paid', 'Each takes home', '$', r => r.paid, 250],
  ['Economy', 'rate', '...for every minute played', '$', r => r.paid / r.minutes],
  ['Economy', 'restored', 'Paintings restored', '', r => r.restored],
  ['Economy', 'opened', 'Locked rooms opened', '', r => r.opened],
]
// What a night should come to, as far as that is decided: Aaron, 2026-12-22.
const GOALS = ['minutes>=10', 'first>=5']
const STUCK = 45, IDLE = 90 // seconds a player may be on the way somewhere, and the monster awake, without getting anywhere

// ---------------------------------------------------------------- A process that plays nights, one job at a time
if (process.send) {
  const places = new Map(), numbers = numbersOf(texts(FROM)), sources = texts(FILES), scares = numbers.moves.find(g => g.title.startsWith('Scares')).list.map(m => m.name)
  const placeFor = file => {
    if (!places.has(file)) { const { L, PROPS, lair } = v8.deserialize(fs.readFileSync(file)); places.set(file, placeOf(L, PROPS, { ...lair, sources })) }
    return places.get(file)
  }
  process.on('message', async ({ file, rules, seed, make, art }) => {
    const odd = []
    try {
      if (make) { // a museum, for the others too
        const { G, museum } = await import('./make_level.mjs'), L = museum(...make, art)
        fs.writeFileSync(`${file}.${process.pid}`, v8.serialize(museumFor(L, G.PROPS, { ...lairOf(L, G.PROPS, G.CRAFTS, sources), sources: undefined })))
        fs.renameSync(`${file}.${process.pid}`, file)
        return process.send({ odd })
      }
      const night = createNight(placeFor(file), rules, numbers, seed), { state } = night, still = [...state.crew, state.beast].map(() => ({ at: [0, 0], since: 0 }))
      let next = 0
      const watch = (who, k, busy, most, say) => {
        const s = still[k]
        if (!busy || Math.hypot(who.at[0] - s.at[0], who.at[1] - s.at[1]) > 3) { s.at = [...who.at]; s.since = state.time; s.told = false }
        else if (!s.told && state.time - s.since > most) { s.told = true; odd.push({ minute: s.since / 60, what: say }) }
      }
      while (!state.over) {
        night.step(STEP)
        if (state.time < next) continue
        next += 1
        state.crew.forEach((p, k) => watch(p, k, p.way?.length > 0 && !p.held && !['out', 'gone', 'hidden', 'aboard'].includes(p.doing), STUCK, `player ${k + 1} (${p.doing}) gets nowhere`))
        watch(state.beast, state.crew.length, state.beast.stage !== 'Asleep', IDLE, `the monster stays put (${state.beast.hunt?.job})`)
        if (![...state.crew, state.beast].every(o => o.at.every(Number.isFinite))) throw Error('someone is nowhere')
      }
      const r = night.result(), chase = r.hunts.findIndex(n => n > 0)
      process.send({ result: { ...r, history: undefined, chase: chase < 0 ? undefined : chase, scares: scares.reduce((sum, name) => sum + (r.moves[name] || 0), 0) }, odd })
    } catch (e) { process.send({ odd: [...odd, { minute: 0, what: `it broke: ${e.stack.split('\n').slice(0, 3).join(' ')}` }] }) }
  })
  process.send({})
} else await main().catch(e => { console.error(e.message); process.exitCode = 1 })

// ---------------------------------------------------------------- Museums, kept in files until the code that makes them changes
async function museums(list, build) { // build(jobs): has them made
  const dir = new URL('../../src/ServerStorage/Museum/', HERE), hash = createHash('sha1')
  for (const f of [...fs.readdirSync(dir).filter(f => f.endsWith('.lua')).sort().map(f => new URL(f, dir)), ...['generator', 'luau', 'roblox', 'museum', 'hunter', 'night', 'looks'].map(n => new URL(`${n}.mjs`, HERE)), ...['GridConfig', 'EggConfig', 'EggModel', 'EggFeel', 'HatchlingConfig', 'HatchlingMind'].map(n => new URL(`../../src/ReplicatedStorage/Shared/${n}.lua`, HERE))]) hash.update(fs.readFileSync(f))
  const { artList } = await import('./make_level.mjs'), art = await artList(), stamp = hash.update(JSON.stringify(art)).digest('hex').slice(0, 12)
  fs.mkdirSync(KEEP, { recursive: true })
  for (const f of fs.readdirSync(KEEP)) if (/^[\da-f]{12}-\d+-\d+\.bin$/.test(f) && !f.startsWith(stamp)) fs.rmSync(new URL(f, KEEP)) // of an older generator
  const all = list.map(([seed, rooms]) => ({ seed, rooms, file: new URL(`${stamp}-${seed}-${rooms}.bin`, KEEP).pathname }))
  await build(all.filter(({ file }) => !fs.existsSync(file)).map(({ seed, rooms, file }) => ({ make: [seed, rooms], file, art })))
  return all
}

// ---------------------------------------------------------------- The comparison
async function main() {
  const words = process.argv.slice(2), flags = {}, goals = []
  for (const w of words.filter(w => w.startsWith('--'))) { const [, key, value] = /^--(\w+)(?:=(.*))?$/.exec(w) || []; if (key === 'goal') goals.push(value); else if (['nights', 'least', 'rooms', 'museums', 'seed', 'watch', 'json'].includes(key)) flags[key] = value ?? true; else throw Error(`no ${w}`) }
  const numbers = numbersOf(texts(FROM)), rest = words.filter(w => !w.startsWith('--')).flatMap(w => w.split(/\s+/)).filter(Boolean)
  if (rest[0] === 'keys') {
    const all = { ...Object.fromEntries(RULES.map(r => [r.key, asGame(2, numbers)[r.key]])), ...GAME(numbers), ...numbers.presets.Normal.hunt }, about = Object.fromEntries(RULES.map(r => [r.key, `${r.name}${r.unit ? ` (${r.unit})` : ''}`])), said = k => about[k] || numbers.notes[k.split('.')[0]] || ''
    for (const [k, v] of Object.entries(all)) if (!rest[1] || `${k} ${said(k)}`.toLowerCase().includes(rest[1].toLowerCase())) console.log(`${k}=${v}${said(k) ? `   ${said(k)}` : ''}`)
    return
  }
  // The groups between "vs", with a variation for each value in a list.
  const groups = [[]]
  for (const w of rest) if (w === 'vs') groups.push([]); else groups.at(-1).push(w)
  const spreadOut = list => list.reduce((all, w) => { const [key, values] = w.split('='); return values?.includes(',') ? values.split(',').flatMap(v => all.map(one => [...one, `${key}=${v}`])) : all.map(one => [...one, w]) }, [[]])
  const always = groups[0].filter(w => w !== 'plan=mixed')
  if (always.some(w => w.includes(','))) throw Error('put lists after "vs"')
  const variations = [[], ...groups.slice(1).flatMap(spreadOut)].map((own, k) => {
    const text = [...always, ...own].join(' '), more = readRules(text, numbers)
    return { name: k ? own.join(' ') : 'as it is', text, plan: more.plan, rules: withRules(asGame(more.crew || 2, numbers), more) }
  })
  if (variations.length > 1 && variations.slice(1).some(v => !v.name)) throw Error('nothing after "vs"')
  const wanted = (goals.length ? goals : GOALS).map(text => { const [, key, sign, value] = /^(\w+)(>=|<=)(-?[\d.]+)$/.exec(text) || []; if (!METRICS.some(m => m[1] === key)) throw Error(`a goal is one of ${METRICS.map(m => m[1]).join(', ')}, then >= or <=, then a number`); return { text, key, sign, value: +value } })

  const from = performance.now(), ways = Object.keys(PLANS), first = +(flags.seed || 1), many = +(flags.museums || 6), most = +(flags.nights || 120), least = Math.min(most, +(flags.least || 48)), ROUND = 24
  if (![first, many, most, least].every(n => Number.isInteger(n) && n > 0)) throw Error('nights, least, museums and seed are whole numbers from 1')
  let levels
  // Night k is the same for every variation: its museum, its luck, and how the crew plays.
  const nightOf = (v, k) => { const level = levels[k % many]; return { level, seed: first * 1000 + k, rules: { ...v.rules, plan: v.plan || ways[Math.floor(k / many) % ways.length] } } }
  const linkTo = (v, k) => { const { level, seed, rules } = nightOf(v, k), all = [v, ...variations.filter(o => o !== v)]; return `http://localhost:${PORT}/#${new URLSearchParams([['night', `${level.seed}.${level.rooms}.${seed}`], ...all.map(o => ['v', `${o.name}|${o.plan ? o.text : `${o.text} plan=${rules.plan}`.trim()}`])])}` }
  const found = variations.map(() => []), odd = [], hands = []
  let jobs = [], waiting, left = 0
  const give = hand => { const job = hand.job = jobs.shift(); if (job?.make) hand.send(job); else if (job) { const { level, seed, rules } = nightOf(variations[job[0]], job[1]); hand.send({ file: level.file, rules, seed }) } }
  const work = list => new Promise((done, fail) => {
    if (!list.length) return done()
    jobs = list
    left = jobs.length; waiting = { done, fail }
    for (const hand of hands) if (hand.ready && !hand.job) give(hand)
  })
  for (let n = Math.max(1, Math.min(8, os.availableParallelism() - 2)); n; n--) {
    const hand = fork(new URL(import.meta.url), { serialization: 'advanced', execArgv: ['--no-warnings', '--max-semi-space-size=64'] })
    hands.push(hand)
    hand.on('message', ({ result, odd: strange }) => {
      if (!hand.ready) { hand.ready = true; return give(hand) }
      if (hand.job.make) { if (strange.length) return waiting.fail(Error(`museum ${hand.job.make.join(', ')} rooms: ${strange[0].what}`)) } else {
        const [v, k] = hand.job
        found[v][k] = result
        for (const o of strange) odd.push({ v, k, ...o })
      }
      give(hand)
      if (!--left) waiting.done()
    }).on('exit', code => { if (code && waiting) waiting.fail(Error(`a process that plays nights stopped (${code})`)) })
  }
  // An average with how far it may be off; or the average difference from the first variation, night by night.
  const about = list => { const n = list.length, m = mean(list), sd = Math.sqrt(list.reduce((a, b) => a + (b - m) ** 2, 0) / Math.max(1, n - 1)); return { n, mean: m, error: n > 1 ? sd / Math.sqrt(n) : Infinity } }
  const values = (v, of) => found[v].filter(Boolean).map(of).filter(x => x !== undefined)
  const apart = (v, of) => about(found[v].flatMap((r, k) => { const s = found[0][k], [x, y] = [r && of(r), s && of(s)]; return x === undefined || y === undefined ? [] : [x - y] }))
  const known = () => METRICS.filter(m => m[5]).every(([, , , , of, worth]) => variations.every((_, v) => { const { mean, error } = v ? apart(v, of) : variations.length > 1 ? { error: 0 } : about(values(0, of)); return 1.96 * error <= worth || Math.abs(mean) > 3.3 * error && v }))
  let played = 0
  try {
    levels = await museums(Array.from({ length: many }, (_, k) => [first * 100 + k, +(flags.rooms || 15)]), work)
    if (flags.watch) execFile('open', [linkTo(variations[0], 0)])
    while (played < most) {
      const upTo = Math.min(most, Math.max(least, played + ROUND))
      await work(Array.from({ length: upTo - played }, (_, k) => variations.map((_, v) => [v, played + k])).flat()) // the same nights of every variation
      played = upTo
      if (known()) break
    }
  } finally { waiting = undefined; for (const hand of hands) hand.disconnect() }

  // ---------------------------------------------------------------- What came of it
  const all = variations.map((v, n) => ({ name: v.name, rules: v.text, metrics: Object.fromEntries(METRICS.map(([, key, , , of]) => [key, { ...about(values(n, of)), apart: n ? apart(n, of) : undefined }])), goals: wanted.map(({ text, key, sign, value }) => { const m = about(values(n, METRICS.find(m => m[1] === key)[4])).mean; return { text, ok: sign === '>=' ? m >= value : m <= value } }), watch: linkTo(v, 0) }))
  const strange = odd.map(({ v, k, minute, what }) => ({ variation: variations[v].name, minute, what, watch: linkTo(variations[v], k) }))
  if (flags.json) return console.log(JSON.stringify({ nights: played, seconds: (performance.now() - from) / 1000, variations: all, odd: strange }))
  const say = (v, unit) => { const text = Math.abs(v) >= 100 ? Math.round(v).toLocaleString('en-US') : unit === '%' ? v.toFixed(0) : v.toFixed(1); return unit === '$' ? `$${text}`.replace('$-', '-$') : `${text}${unit === '%' ? '%' : unit && ` ${unit}`}` }
  const line = cells => console.log(cells.map((c, k) => k ? c.padStart(wide[k]) : c.padEnd(wide[k])).join('  ').trimEnd())
  const rows = METRICS.map(([group, key, name, unit]) => [group, [name, ...all.map(({ metrics }, n) => { const { n: some, mean: m, error, apart: d } = metrics[key]; if (!some) return 'never'; const sure = d && d.n > 1 && Math.abs(d.mean) > 2.58 * d.error && Math.abs(d.mean) > 1e-9; return n ? `${say(m, unit)} (${d.mean >= 0 ? '+' : ''}${say(d.mean, unit)}${sure ? '*' : ''})` : `${say(m, unit)} ±${say(1.96 * error, unit === '$' ? '' : unit === 'min' ? '' : unit)}` })]])
  const head = ['', ...all.map(v => v.name)], wide = head.map((h, k) => Math.max(h.length, ...rows.map(([, cells]) => cells[k].length)))
  console.log(`${played} nights each, ${always.join(' ') || 'crew=2'}, in ${many} museums of ${flags.rooms || 15} rooms (${Math.round((performance.now() - from) / 1000)} s). In brackets: against "as it is"; * hardly chance.`)
  line(head)
  let last
  for (const [group, cells] of rows) { if (group !== last) console.log((last = group).toUpperCase()); line(cells) }
  console.log('GOALS')
  wanted.forEach(({ text }, g) => line([text, ...all.map(v => v.goals[g].ok ? 'yes' : 'NO')]))
  console.log('PLAYED AS (each takes home)')
  if (!always.some(w => w.startsWith('plan='))) for (const [p, plan] of ways.entries()) line([PLANS[plan].name, ...variations.map((v, n) => v.plan ? '' : say(mean(found[n].filter((r, k) => r && Math.floor(k / many) % ways.length === p).map(r => r.paid)), '$'))])
  console.log(strange.length ? `ODD NIGHTS: ${strange.length}` : 'No odd nights: nobody got stuck, nothing broke.')
  const kinds = new Map()
  for (const o of strange) { const key = `${o.variation}|${o.what.replace(/\d+/g, 'n')}`; kinds.set(key, [...kinds.get(key) || [], o]) }
  for (const list of [...kinds.values()].slice(0, 8)) console.log(`  ${list.length} x ${list[0].what}, "${list[0].variation}", first in minute ${Math.floor(list[0].minute)}: ${list[0].watch}`)
  console.log(`Watch it live: ${linkTo(variations[0], 0)}`)
}
