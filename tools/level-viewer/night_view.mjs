// The night simulator in the page: the map with everyone on it, the night as a Machinations diagram, its rules, and
// what hundreds of nights come to. The night itself is night.mjs.
// The monster's own page (monster_page.mjs) shows the same night: its tree goes into box too, its numbers into monster.
//   const view = await createNightView({ mapOf, map, box, panel, monster, legend, renew, beside, toMonster }, PROPS, CRAFTS)   view.on(true)   view.level(L)
import { createMonsterPage } from './monster_page.mjs'
import { ENDS, FROM, MUSEUMS, ODD, PLANS, RESPAWNS, RULES, STEP, asGame, balanced, createNight, defaults, middleOf, museumFor, numbersOf, placeOf, readRules, spread, stays, withRules } from './night.mjs'
import { FILES, lairOf } from './hunter.mjs'
import { doing } from './hunt_words.mjs'
import { createRoblox } from './roblox.mjs'
import { CAST_FILES, createCast } from './cast.mjs'
import { HATCHERY_FILES, createHatchery } from './hatchery.mjs'

const NS = 'http://www.w3.org/2000/svg'
const svg = (parent, tag, attrs = {}, text) => { const el = document.createElementNS(NS, tag); for (const k in attrs) el.setAttribute(k, attrs[k]); if (text !== undefined) el.textContent = text; return parent.appendChild(el) }
const html = (parent, tag, props = {}) => parent.appendChild(Object.assign(document.createElement(tag), props))
const money = v => `$${Math.round(v).toLocaleString('en-US')}`, whole = v => Math.round(v).toLocaleString('en-US')
const times = v => Math.round(v) === 1 ? 'once' : `${whole(v)} times`
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`
const COLOR = { greedy: '#257de0', careful: '#f47230', target: '#00b894' } // the plans', always
const DREAD = '#7b3fa0' // the terror behavior
const HATCH = { Fierce: 'M-.5 .5L.5 -.5M0 2L2 0M1.5 2.5L2.5 1.5', Wild: 'M0 1Q.5 0 1 1T2 1' } // stripes, waves
const VIEW = { wide: 90, far: 40 } // degrees, studs: a player's cone on the map
const GOLD = '#e0a11b', TEAL = '#0f8a80', BLUE = '#2868c8' // as in 3D: seen from the corner of its eye, where it searches, what it hears
const STAGE = { webbed: '#8d877b', wiping: '#f2a600', clean: '#257de0', restored: '#008a17' }, INK = '#2b2a28', SOFT = '#55524c', RED = '#c9372c'
const EGG = { Shut: '#3f3a34', Hatching: '#e8e23a', Empty: '#cfc8bb' } // an egg on the map, by what it is doing
const CAST_COLOR = '#c98a14'
const SPEEDS = [1, 5, 20, 60, 200], NIGHTS = 40, ROWS = 4, ROW = 12 // of nights in a row: how many, and how long
const BUDGET = 14 // milliseconds of every frame the night may take: faster than that it can't go
const WATCH = 15 // seconds someone who is out watches one of the others, before the next

// The small symbols on the map, drawn the same in its legend.
const MARKS = {
  hide: (g, x, y) => svg(g, 'rect', { x: x - 0.45, y: y - 0.45, width: 0.9, height: 0.9, fill: '#6a4ce2', stroke: '#fff', 'stroke-width': 0.15 }),
  // A lock's shape, and a key with that shape for a head.
  badge: (g, x, y, { sides, color }, r) => sides ? svg(g, 'path', { d: `M${Array.from({ length: sides }, (_, k) => { const t = (sides === 4 ? Math.PI / 4 : 0) + k * 2 * Math.PI / sides; return `${x + Math.sin(t) * r} ${y - Math.cos(t) * r}` }).join('L')}z`, fill: color, stroke: INK, 'stroke-width': r * 0.16 }) : svg(g, 'circle', { cx: x, cy: y, r, fill: color, stroke: INK, 'stroke-width': r * 0.16 }),
  key: (g, x, y, lock, r) => { const d = `M${x} ${y}v${r * 2}m0 ${-r * 0.75}h${r * 0.6}M${x} ${y + r * 1.9}h${r * 0.7}`; svg(g, 'path', { d, fill: 'none', stroke: INK, 'stroke-width': r * 0.6 }); svg(g, 'path', { d, fill: 'none', stroke: lock.color, 'stroke-width': r * 0.32 }); return MARKS.badge(g, x, y, lock, r) },
  // An egg from above. A spider; and one of the Theater's cast, by its first letter.
  egg: (g, x, y, r = 0.32) => svg(g, 'circle', { cx: x, cy: y, r, fill: EGG.Shut, stroke: '#fff', 'stroke-width': r * 0.2 }),
  spider: g => { svg(g, 'path', { d: 'M-1.1 -.9L-.3 -.2L.3 .2L1.1 .9M-1.1 .9L-.3 .2L.3 -.2L1.1 -.9M-1.3 0H1.3M-.5 -1.2L0 0L.5 1.2M.5 -1.2L0 0L-.5 1.2', fill: 'none', stroke: INK, 'stroke-width': 0.22, 'stroke-linejoin': 'round' }); return svg(g, 'circle', { r: 0.5, fill: INK, stroke: '#fff', 'stroke-width': 0.12 }) },
  cast: (g, letter) => { svg(g, 'rect', { x: -1, y: -1, width: 2, height: 2, rx: 0.45, fill: CAST_COLOR, stroke: '#fff', 'stroke-width': 0.2 }); svg(g, 'text', { y: 0.5, 'text-anchor': 'middle' }, letter).style.cssText = 'font-size:1.45px;fill:#fff;font-weight:700' },
  easel: (g, x, y) => svg(g, 'path', { d: `M${x - 0.6} ${y + 0.5}h1.2l-.6 -1.2z`, fill: STAGE.wiping, stroke: '#fff', 'stroke-width': 0.15 }),
}

// mapOf: createHatchery's (hatchery.mjs)
// renew(): makes a new museum, which then comes in through level(L)
// toMonster(): goes to the monster's page
export async function createNightView({ mapOf, map, box, panel, monster, legend, renew, beside, toMonster }, PROPS, CRAFTS) {
  const get = async url => { const res = await fetch(url); if (!res.ok) throw Error(`${url}: ${res.status}`); return res }
  const sources = Object.fromEntries(await Promise.all([...new Set([...FROM, ...FILES, ...HATCHERY_FILES, ...CAST_FILES])].map(async f => [f, await (await get(`/game/${f}`)).text()])))
  const numbers = numbersOf(sources)
  // The Hatchery's eggs and spiders, on the night's own clock: they hunt the crew, but hurt nobody, so the night's numbers are the same
  // without them, and the hundreds of nights go without.
  const { load } = createRoblox({ sources }), shared = name => load(`ReplicatedStorage/Shared/${name}.lua`), hatchery = createHatchery(shared, mapOf), cast = createCast(shared, mapOf)
  // Of the crew nobody is worse for a hit; whoever walks inside with them is.
  cast.onHit = (k, _m, way) => { if (k >= night.state.crew.length) mirror?.struck(way, cast, k); else if (cast.health(k) <= 0) cast.heal(k) }
  const SHAKES = 2.5 // how often a second somebody of the night shakes their head with a spider on it
  const hunted = () => { const at = night.state.crew.map(p => ['out', 'gone', 'aboard'].includes(p.doing) ? undefined : { at: [p.at[0], night.hunter.eyes(p) - 4.5, p.at[1]], hidden: p.doing === 'hidden', shakes: SHAKES }), you = mirror?.walker(); return you ? [...at, you] : at }
  const shut = () => night.state.locks.flatMap((l, k) => l.stage === 'used' ? [] : level.locks[k].doors.map(d => d.opening)) // the locked doors nobody has opened yet
  const rules = { ...defaults(), ...balanced(2, numbers) }, still = matchMedia('(prefers-reduced-motion: reduce)').matches
  let place, night, shown = false, playing = false, speed = 20, seed = 1, last = 0, owed = 0, results, before, level, T = 4
  let lair, minds = true // the museum as the monster meets it; whether what it senses is drawn
  let kept, nights = 1 // what earlier nights left in this museum, and which night in it this is

  // ---------------------------------------------------------------- The rules
  html(panel, 'h2', { textContent: 'The crew' })
  const choose = (label, options, key, parent = panel) => {
    const select = html(html(parent, 'label', { textContent: label }), 'select')
    for (const [value, text] of options) html(select, 'option', { value, textContent: text })
    select.value = rules[key]
    select.onchange = () => { rules[key] = select.value; about.textContent = PLANS[rules.plan].about; if (key === 'preset') { for (const hard of hards) hard.value = rules.preset; page.say() } restart(); stale() }
    return select
  }
  const plan = choose('How they play', Object.entries(PLANS).map(([k, p]) => [k, p.name]), 'plan')
  const about = html(panel, 'p', { textContent: PLANS[rules.plan].about })
  const inputs = {}
  function slider(r) {
    const label = html(panel, 'label', { className: 'rule' }), said = html(label, 'span', { textContent: r.name }), out = html(label, 'output')
    const input = html(label, 'input', { type: 'range', min: r.min, max: r.max, step: r.step, value: rules[r.key] })
    const say = () => { out.textContent = !rules[r.key] && r.zero || `${rules[r.key]}${r.unit ? (r.unit === '%' ? '%' : ` ${r.unit}`) : ''}` }
    input.oninput = () => {
      const even = Object.entries(balanced(rules.crew, numbers)).every(([key, value]) => rules[key] === value)
      rules[r.key] = +input.value
      say()
      if (r.key === 'crew' && even) set(balanced(rules.crew, numbers)) // balanced rules follow the crew
      if (r.key === 'crew' || r.key === 'locks') restart()
      stale()
      draw()
    }
    inputs[r.key] = { input, say }
    say()
    said.title = { guess: 'A guess about people, not from the game', new: 'Not in the game yet', rule: 'In the game, in its code', pace: 'In the game: HuntPacing' }[r.from] || ''
  }
  const set = values => { Object.assign(rules, values); for (const [key, { input, say }] of Object.entries(inputs)) { input.value = rules[key]; say() } }
  for (const r of RULES.filter(r => r.from === 'choice')) slider(r)
  const comeBack = choose('Caught players come back in', Object.entries(RESPAWNS), 'respawn')
  html(panel, 'p', { textContent: 'A room that player has been in, never the one with the monster in it.' })
  html(panel, 'h2', { textContent: 'Between nights' })
  const museum = choose('The museum', Object.entries(MUSEUMS), 'museum')
  html(panel, 'p', { textContent: 'The same museum keeps its restored paintings. Once all are restored, there is a new one.' })
  html(panel, 'h2', { textContent: 'Monster' })
  const HARD = ['How hard it hunts', Object.keys(numbers.presets).map(k => [k, k]), 'preset'], hards = [choose(...HARD)]
  html(panel, 'p', { textContent: 'The same monster as in 3D, with the same eyes, ears and moves. What it does and all its numbers are on its own page.' })
  const wanted = html(html(panel, 'p'), 'output')
  html(panel, 'button', { textContent: 'Its behaviors and numbers', onclick: toMonster })
  const treeBox = document.createElement('div')
  treeBox.className = 'monster'
  const page = createMonsterPage({ box: treeBox, panel: monster, rules, numbers, night: () => night, changed: () => { sayChanged(); stale(); draw() } })
  hards.push(choose(...HARD, page.top))
  const sayChanged = () => { const text = page.changes(); wanted.textContent = text && `Changed: ${text}` }
  html(panel, 'h2', { textContent: 'Pacing' })
  html(panel, 'p', { textContent: "The game's own, from HuntPacing." })
  for (const r of RULES.filter(r => r.from === 'pace')) slider(r)
  html(panel, 'h2', { textContent: 'Rules of the night' })
  html(panel, 'p', { textContent: 'In the game, there are six locked rooms at most, and nothing is paid if nobody makes it back.' })
  for (const r of RULES.filter(r => r.from === 'rule')) slider(r)
  html(panel, 'h2', { textContent: 'Rules to try' })
  html(panel, 'p', { textContent: 'Not in the game yet. At 0 they do nothing.' })
  for (const r of RULES.filter(r => r.from === 'new')) slider(r)
  html(panel, 'h2', { textContent: 'Guesses about players' })
  for (const r of RULES.filter(r => r.from === 'guess')) slider(r)
  html(panel, 'button', { textContent: 'Balanced rules', title: 'The rules it starts with: 3 lives, a quiet start, and a reason to leave in time', onclick: () => {
    set({ ...defaults(), plan: rules.plan, preset: rules.preset, crew: rules.crew, ...balanced(rules.crew, numbers) })
    comeBack.value = rules.respawn
    museum.value = rules.museum
    if (night && night.state.locks.length !== Math.min(rules.locks, place.locks.length)) restart() // other doors: another night
    stale(); draw()
  } })
  html(panel, 'button', { textContent: 'Back to the game as it is', onclick: () => {
    set({ ...asGame(rules.crew, numbers), plan: rules.plan, preset: rules.preset, tune: rules.tune })
    comeBack.value = rules.respawn
    museum.value = rules.museum
    if (night && night.state.locks.length !== Math.min(rules.locks, place.locks.length)) restart() // other doors: another night
    stale(); draw()
  } })
  const sources_ = html(panel, 'p')

  // ---------------------------------------------------------------- The controls and the diagram
  // A comparison made with sim.mjs, to look at: the same night by each of its variations.
  let live
  const chosen = html(box, 'div', { className: 'nightbar', hidden: true }), pick = html(html(chosen, 'label', { textContent: 'Variation ' }), 'select'), told_ = html(chosen, 'span')
  function vary() {
    const more = readRules(live.variations[pick.selectedIndex].text, numbers)
    set(withRules(asGame(more.crew || 2, numbers), more))
    for (const [select, key] of [[plan, 'plan'], [comeBack, 'respawn'], [museum, 'museum'], ...hards.map(hard => [hard, 'preset'])]) select.value = rules[key]
    about.textContent = PLANS[rules.plan].about
    told_.textContent = `${live.variations[pick.selectedIndex].text}. Night ${live.seed} in museum ${level.seed}: each variation has the same luck.`
    seed = live.seed; kept = undefined; nights = 1
    page.say(); sayChanged()
    restart(); setPlaying(true); stale()
  }
  pick.onchange = vary
  const bar = html(box, 'div', { className: 'nightbar' })
  const play = html(bar, 'button', { textContent: 'Play the night', onclick: () => {
    if (!night.state.over) return setPlaying(!playing)
    if (live) return vary()
    if (!stays(rules, night.result(), nights)) return renew()
    kept = night.keep(); nights++; seed++
    restart(); setPlaying(true)
  } })
  html(bar, 'button', { textContent: 'Start over', title: 'This museum with nothing restored yet, and another night', onclick: () => { seed++; kept = undefined; nights = 1; restart(); setPlaying(playing); draw() } })
  const fast = html(html(bar, 'label', { textContent: 'Speed ' }), 'select')
  for (const s of SPEEDS) html(fast, 'option', { value: s, textContent: `${s} x` })
  fast.value = speed
  fast.onchange = () => { speed = +fast.value }
  const twin = html(bar, 'button', { textContent: '3D beside it', title: 'The same night in the 3D level, as it happens. It starts in real time: 1 x', onclick: () => setMirror(!mirror) })
  twin.setAttribute('aria-pressed', 'false')
  const status = html(bar, 'span', { role: 'status' })
  // Watching: the map follows a player who is still in, or the monster, as someone who is out would.
  const eyes = html(box, 'div', { className: 'nightbar' })
  let watched = 'all', home, view
  const prev = html(eyes, 'button', { textContent: '‹', title: 'Watch the one before', onclick: () => turn(-1) })
  prev.setAttribute('aria-label', 'Watch the one before')
  const who = html(eyes, 'select')
  who.setAttribute('aria-label', 'Who to watch')
  const next = html(eyes, 'button', { textContent: '›', title: 'Watch the next one', onclick: () => turn(1) })
  next.setAttribute('aria-label', 'Watch the next one')
  const see = html(html(eyes, 'label', { textContent: 'What it senses ' }), 'input', { type: 'checkbox', checked: true, onchange: () => { minds = see.checked; draw() } })
  const outs = html(eyes, 'span')
  const hatch = html(eyes, 'button', { textContent: 'Hatch an egg', hidden: true, title: 'Bursts one now, the nearest if you walk inside, as the debug window does in the game. Otherwise an egg bursts when someone comes near it', onclick: () => { const you = mirror?.walker(), far = ({ egg }) => you ? Math.hypot(egg.x - you[0], egg.z - you[2]) : 0, [next] = hatchery.eggs.filter(({ state }) => hatchery.phase(state) === 'Shut').sort((a, b) => far(a) - far(b)); if (next) { hatchery.hatch(next.n); spots.hatchery = { ...den, at: [next.egg.x, next.egg.y, next.egg.z], wide: 28, face: [den.at[0] - next.egg.x, den.at[2] - next.egg.z], far: 14, pitch: 0.5 }; watch('hatchery') } if (!playing && !night.state.over) setPlaying(true); draw() } })
  who.onchange = () => { if (den) spots.hatchery = den; watch(who.value); draw() } // the whole Hatchery again, after one of its eggs
  const stillIn = () => night.state.crew.filter(p => p.doing !== 'gone' && p.doing !== 'aboard')
  const watchable = () => [...stillIn().map(p => String(p.id)), 'monster']
  let den // the Hatchery as one of them, all of it
  let spots = {} // places to watch: { key: { name, at: [x, y, z], wide: studs, and how it is seen in 3D (museum_view.mjs) } }
  const nameOf = key => spots[key] ? spots[key].name : key === 'all' ? 'The whole museum' : key === 'monster' ? 'The monster' : `Player ${+key + 1}`
  const subject = key => key === 'monster' ? night.state.beast : night.state.crew[key]
  const turn = by => { const list = ['all', ...watchable(), ...Object.keys(spots)]; watch(list[(list.indexOf(watched) + by + list.length) % list.length]); draw() }
  function watch(key) {
    if (key !== 'all' && watched === 'all') { home = map.getAttribute('viewBox'); view = home.split(' ').map(Number) }
    if (key === 'all' && home) { map.setAttribute('viewBox', home); home = undefined }
    watched = key
    hatch.hidden = key !== 'hatchery'
    mirror?.watch(key, spots[key])
  }
  // Whom someone who is out watches now: the others one by one, then the monster.
  const watches = p => { const list = watchable(); return list[Math.floor((night.state.time - p.left) / WATCH) % list.length] }
  function follow() {
    const S = night.state, gone = S.crew.filter(p => p.doing === 'gone')
    if (S.over && watched !== 'all' && !spots[watched]) watch('all')
    if (watched !== 'all' && !spots[watched] && !watchable().includes(watched)) watch(watchable().find(k => k > watched) || watchable()[0]) // they are out, or home: on to the next
    const options = ['all', ...watchable(), ...Object.keys(spots)]
    if (who.dataset.has !== options.join()) { who.dataset.has = options.join(); who.replaceChildren(); for (const value of options) html(who, 'option', { value, textContent: nameOf(value) }) }
    who.value = watched
    let text = S.over || !gone.length ? '' : gone.map(p => `Player ${p.id + 1} is out, watching ${nameOf(watches(p)).replace('The', 'the')}`).join('. ') + '.'
    const odd = S.over ? '' : S.crew.filter(p => p.odd).map(p => `Player ${p.id + 1} ${ODD[p.odd.kind].name}.`).join(' ')
    text = [text, odd].filter(Boolean).join(' ')
    if (outs.textContent !== text) outs.textContent = text
    let zoom = 1
    if (watched !== 'all') {
      const [, , w, h] = home.split(' ').map(Number), spot = spots[watched], at = spot ? [spot.at[0], spot.at[2]] : subject(watched).at, wide = Math.min(w, spot ? spot.wide / T : 48), high = wide * h / w, to = [at[0] / T - wide / 2, at[1] / T - high / 2, wide, high]
      view = playing && !still && speed <= 60 ? view.map((v, k) => v + (to[k] - v) * 0.15) : to // glides to them
      map.setAttribute('viewBox', view.join(' '))
      zoom = view[2] / w
    }
    return Math.max(spots[watched] ? 0.2 : 0.45, zoom)
  }
  box.append(treeBox)
  // The flow diagram, only if wanted: this browser remembers.
  const flowBar = html(box, 'div', { className: 'nightbar crewonly' }), flow = html(html(flowBar, 'label', { textContent: 'Flow diagram ' }), 'input', { type: 'checkbox', onchange: () => { try { localStorage.flowDiagram = flow.checked ? 'on' : '' } catch {} showFlow() } })
  try { flow.checked = localStorage.flowDiagram === 'on' } catch {}
  html(flowBar, 'span', { textContent: 'Paintings, money and the crew, as a Machinations diagram' })
  const flows = html(box, 'div', { className: 'crewonly' }), showFlow = () => { flows.hidden = !flow.checked }
  showFlow()
  const drawn = html(flows, 'div', { className: 'explained' })
  const D = svg(drawn, 'svg', { viewBox: '0 0 740 420', class: 'diagram', role: 'img', 'aria-label': 'The night as a Machinations diagram: paintings, fees, the crew and the monster' })
  const defs = svg(D, 'defs')
  for (const [id, color] of [['tip', INK], ['tipState', RED]]) svg(svg(defs, 'marker', { id: `night-${id}`, viewBox: '0 0 8 8', refX: 7, refY: 4, markerWidth: 7, markerHeight: 7, orient: 'auto-start-reverse' }), 'path', { d: 'M0 0L8 4L0 8z', fill: color })
  const lines = svg(D, 'g', { fill: 'none' }), nodes = svg(D, 'g'), tokens = svg(D, 'g')
  const paths = {}, counts = {}, notes = {}
  // A resource connection is solid, a state connection (it changes or switches on something) dotted.
  function link(name, d, label, at, state) {
    paths[name] = svg(lines, 'path', { d, stroke: state ? RED : INK, 'stroke-width': 1.6, 'stroke-dasharray': state ? '3 4' : 'none', 'marker-end': `url(#night-${state ? 'tipState' : 'tip'})` })
    if (label !== undefined) notes[name] = svg(nodes, 'text', { x: at[0], y: at[1], 'font-size': 13, fill: state ? RED : SOFT, 'text-anchor': at[2] || 'middle' }, label)
  }
  function pool(name, x, y, title, color = INK, under = true) {
    svg(nodes, 'circle', { cx: x, cy: y, r: 25, fill: '#fff', stroke: color, 'stroke-width': 2.5 })
    counts[name] = svg(nodes, 'text', { x, y: y + 5, 'font-size': 14, 'font-weight': 700, fill: INK, 'text-anchor': 'middle' }, '0')
    svg(nodes, 'text', { x, y: under ? y + 40 : y - 32, 'font-size': 14, fill: INK, 'text-anchor': 'middle' }, title)
  }
  pool('webbed', 60, 56, 'Webbed', STAGE.webbed)
  pool('carried', 200, 56, 'Being carried', STAGE.webbed)
  // Easels: a converter, webbed into clean.
  svg(nodes, 'path', { d: 'M322 30L372 56L322 82z', fill: '#fff', stroke: STAGE.wiping, 'stroke-width': 2.5, 'stroke-linejoin': 'round' })
  svg(nodes, 'path', { d: 'M366 32V80', stroke: STAGE.wiping, 'stroke-width': 2.5 })
  counts.wiping = svg(nodes, 'text', { x: 336, y: 61, 'font-size': 14, 'font-weight': 700, fill: INK, 'text-anchor': 'middle' }, '0')
  svg(nodes, 'text', { x: 345, y: 96, 'font-size': 14, fill: INK, 'text-anchor': 'middle' }, 'On an easel')
  pool('clean', 500, 56, 'Clean', STAGE.clean)
  pool('restored', 650, 56, 'Restored', STAGE.restored)
  link('lift', 'M88 56H172', 'take down', [130, 48])
  link('easel', 'M228 56H319', 'walk to easel', [272, 48])
  link('clean', 'M372 56H472', `wipe`, [420, 48])
  link('restored', 'M528 56H622', 'hang back', [575, 48])
  // Fees: a source that every restored painting sets off.
  svg(nodes, 'path', { d: 'M650 152L670 186H630z', fill: '#fff', stroke: STAGE.restored, 'stroke-width': 2.5, 'stroke-linejoin': 'round' })
  svg(nodes, 'text', { x: 650, y: 201, 'font-size': 14, fill: INK, 'text-anchor': 'middle' }, 'Museum pays')
  link('pays', 'M650 103V146', undefined, undefined, true)
  pool('fees', 500, 174, 'Fees')
  link('fee', 'M630 174H529', '$100 to $500', [580, 166])
  pool('paid', 200, 174, 'Each takes home')
  link('share', 'M472 174H229', 'shared out', [350, 166])
  pool('aboard', 60, 174, 'In the elevator')
  link('leave', 'M87 174H171', 'all aboard', [129, 166], true)
  svg(nodes, 'path', { d: 'M330 226H370L350 258z', fill: '#fff', stroke: RED, 'stroke-width': 2.5, 'stroke-linejoin': 'round' })
  counts.lost = svg(nodes, 'text', { x: 378, y: 246, 'font-size': 14, 'font-weight': 700, fill: INK }, '$0')
  svg(nodes, 'text', { x: 322, y: 246, 'font-size': 14, fill: INK, 'text-anchor': 'end' }, 'Lost')
  link('lose', 'M478 191L374 230')
  // The crew.
  pool('working', 60, 320, 'Working')
  pool('hiding', 200, 320, 'Leaving, hiding')
  pool('caught', 350, 320, 'Caught')
  link('aboard', 'M60 292V220', 'leave', [66, 262, 'start'])
  link('seen', 'M87 312H172', undefined)
  link('calm', 'M173 328H89')
  link('grab', 'M228 320H321', 'caught', [275, 312])
  // Out of lives: a drain, they don't come back.
  svg(nodes, 'path', { d: 'M405 306H445L425 338z', fill: '#fff', stroke: RED, 'stroke-width': 2.5, 'stroke-linejoin': 'round' })
  counts.gone = svg(nodes, 'text', { x: 425, y: 320, 'font-size': 14, 'font-weight': 700, fill: INK, 'text-anchor': 'middle' }, '0')
  svg(nodes, 'text', { x: 425, y: 360, 'font-size': 14, fill: INK, 'text-anchor': 'middle' }, 'Out')
  link('die', 'M377 320H405', 'no lives', [398, 298])
  link('back', 'M331 341C290 392 130 392 76 346', 'back to work after 5 s', [205, 392])
  link('fine', 'M350 293V265', '', [342, 284, 'end'], true)
  // The monster: one token, in one of two pools.
  pool('away', 500, 320, 'Monster away', RED)
  pool('front', 650, 320, 'Hunting', RED)
  link('out', 'M622 312H529')
  link('in', 'M528 328H621')
  link('sees', 'M650 366C640 412 270 412 214 364', 'sees someone', [430, 412], true)
  link('bold', 'M676 60C726 80 730 250 670 300', '', [724, 236, 'end'], true)
  svg(nodes, 'text', { x: 575, y: 252, 'font-size': 14, fill: INK, 'text-anchor': 'middle' }, 'Menace')
  svg(nodes, 'rect', { x: 535, y: 258, width: 80, height: 9, rx: 4, fill: '#e4ded2' })
  const menace = svg(nodes, 'rect', { x: 535, y: 258, width: 0, height: 9, rx: 4, fill: RED })
  link('full', 'M560 270L520 296', 'full: it lets up', [545, 292, 'start'], true)

  // ---------------------------------------------------------------- What it all means
  // Each symbol: its name, how it is drawn, and what it stands for (as the rules are now).
  function legends() {
    const c = () => numbers.presets[rules.preset].hunt, { game } = numbers, all = []
    const disc = (color, r = 0.75, more = {}) => g => svg(g, 'circle', { r, fill: color, stroke: '#fff', 'stroke-width': 0.15, ...more })
    const pool = color => g => svg(g, 'circle', { r: 1, fill: '#fff', stroke: color, 'stroke-width': 0.25 })
    const shape = (d, color) => g => svg(g, 'path', { d, fill: '#fff', stroke: color, 'stroke-width': 0.25, 'stroke-linejoin': 'round' })
    const MAKES = 'M0 -1L1 .8H-1z', DRAINS = 'M0 1L1 -.8H-1z', TURNS = 'M-.9 -1L1 0L-.9 1zM.8 -1V1'
    const arrow = (color, dash) => g => { svg(g, 'path', { d: 'M-1.2 0H.6', stroke: color, 'stroke-width': 0.22, 'stroke-dasharray': dash }); svg(g, 'path', { d: 'M.4 -.5L1.2 0L.4 .5z', fill: color }) }
    const person = (fade = 1) => g => { svg(g, 'circle', { r: 1, fill: INK, 'fill-opacity': fade }); svg(g, 'text', { y: 0.45, 'text-anchor': 'middle' }, '1').style.cssText = 'font-size:1.3px;fill:#fff;font-weight:700' }
    function list(parent, title, rows) {
      if (title) html(parent, 'h3', { textContent: title })
      const dl = html(parent, 'dl')
      for (const [name, draw, say] of rows) {
        const row = html(dl, 'div')
        draw(svg(row, 'svg', { viewBox: '-1.4 -1.4 2.8 2.8', 'aria-hidden': true }))
        html(row, 'dt', { textContent: name })
        all.push([html(row, 'dd'), say])
      }
    }
    const fees = game.tiers.map(t => `${t.name.toLowerCase()} ${money(t.fee)}`).join(', ')

    legend.className = 'legendbox museum night'
    html(legend, 'h2', { textContent: 'On the map' })
    list(legend, '', [
      ['Player', person(), () => 'One of the crew, by number. Goes a bit pale while in a hiding place, and very pale after being caught. Out of lives, they go along small and pale with whoever they are watching.'],
      ['Where a player looks', g => svg(g, 'path', { d: 'M-1.2 0L.8 -1.1L1.2 0L.8 1.1z', fill: BLUE, 'fill-opacity': 0.35, stroke: BLUE, 'stroke-width': 0.12 }), () => `The way they face, ${VIEW.wide}° wide and ${VIEW.far} studs far, up to walls and props. It is the way they last walked. The monster only grabs from in front of them. They notice it by the lights, not by this cone.`],
      ['Hearts', g => { svg(g, 'text', { y: 0.7, 'text-anchor': 'middle' }, '♥').style.cssText = `font-size:2.2px;fill:${RED}` }, () => rules.lives ? 'Lives that player has left: a number, or a heart each for the last three. Each catch costs one; with none left, they don\'t come back.' : 'Lives a player has left. Hidden now, as there is no limit: set "Lives each" to use them.'],
      ['Monster, hunting', disc(RED, 1), () => 'The ball monster while it hunts: it goes for whomever it sees. Pale red while it sleeps, or keeps away in between.'],
      ['Monster, terrorizing', disc(DREAD, 1), () => 'It is only out to scare: it chases and grabs nobody, and scurries away from whoever comes into its sight. The one it shows itself to has to look at it first, or come close. Someone who runs after it only makes it run on, until they lose sight of it. The one time it may attack is after lying in wait on a ceiling, and never in the first minutes. Its sight and its way are purple then too.'],
      ['What it sees', g => { svg(g, 'path', { d: 'M-1.2 0L.4 -1.2L.4 1.2z', fill: GOLD, 'fill-opacity': 0.4 }); svg(g, 'path', { d: 'M-1.2 0L1.2 -.7L1.2 .7z', fill: RED, 'fill-opacity': 0.45 }) }, () => `Its eyes, as in 3D: red ahead, up to ${Math.round(60 * (rules.tune.SightRange ?? c().SightRange))} studs, and yellow for the corner of its eye. Walls, props and shut doors stop them. It goes for whoever is in there at once.`],
      ['What it hears', g => svg(g, 'circle', { r: 1.1, fill: 'none', stroke: BLUE, 'stroke-width': 0.2, 'stroke-dasharray': '.5 .35' }), () => `Steps inside this ring reach it, ${Math.round(rules.tune.WalkLoudness ?? c().WalkLoudness)} studs, or half that through a wall. It then goes to look about there.`],
      ['Where it is going', g => svg(g, 'path', { d: 'M-1.3 .6L0 .6L1.2 -.8', fill: 'none', stroke: RED, 'stroke-width': 0.3, 'stroke-dasharray': '.5 .3' }), () => 'The way it means to walk now.'],
      ['Last seen', g => svg(g, 'circle', { r: 0.9, fill: 'none', stroke: RED, 'stroke-width': 0.35 }), () => 'Where it last saw the one it is after. Out of its sight, that is all it knows.'],
      ['Search', g => svg(g, 'circle', { r: 1.1, fill: 'none', stroke: TEAL, 'stroke-width': 0.25 }), () => 'The part it is searching, and the places in it that it still wants to look at.'],
      ['Terror', g => { svg(g, 'circle', { cx: -0.6, cy: 0.4, r: 0.7, fill: 'none', stroke: DREAD, 'stroke-width': 0.3 }); svg(g, 'path', { d: 'M0 0L1.3 -1', stroke: DREAD, 'stroke-width': 0.25, 'stroke-dasharray': '.3 .2' }) }, () => `Whom it is out to scare, and where it goes for that: the next room. It stands there in their sight, paces about out of it so that their lights flicker, waits on the ceiling for them to come in, darts across a doorway, feels round the door frame with a limb, or follows them along the ceiling. It scurries off once they look; only waiting on the ceiling it may drop on someone who doesn't. All its moves are listed under "Its moves". ${rules.terror ? `For ${rules.terror} minutes after the quiet start it does nothing else; later` : 'It does this'} only while it keeps away.`],
      ['Flickering lights', g => svg(g, 'circle', { r: 1.1, fill: RED, 'fill-opacity': 0.12, stroke: RED, 'stroke-width': 0.15, 'stroke-dasharray': '.4 .3' }), () => `Lights flicker inside this ring, ${game.flicker} studs around the monster. They stay steady while it sneaks up to scare someone. Players it reaches leave for where the lights are steady; careful ones hide if they can.`],
      ['Egg', g => MARKS.egg(g, 0, 0, 0.5), () => "The Hatchery's eggs. Each bursts soon after a player comes near, and spiders pour out."],
      ['Bursting, empty egg', g => ['Hatching', 'Empty'].forEach((is, k) => MARKS.egg(g, k - 0.5, 0, 0.4).setAttribute('fill', EGG[is])), () => 'Yellow: its spiders are coming out. Pale: they have left it.'],
      ['Spider', g => MARKS.spider(g), () => 'Hunts the nearest player through the whole museum, over floors, walls and ceilings (paler: up there), leaps at their face and holds on for a second: its body is red then. A door that is still locked stops it, and only fire kills it: walk inside with the flamethrower. It hurts nobody, so it does not change the night. Played fast, the swarm skips some of its steps.'],
      ['Stage cast', g => MARKS.cast(g, 'D'), () => "The Theater's figures, by their first letters: the dodo, the owl usher and the maestro. Grey: switched off. They perform when someone comes in; later one at a time leaves the stage and attacks whoever it finds (red). The players of this simulation don't run from them, and lose nothing to them: the line above counts the hits. Pick \"The stage\" beside the map's arrows, with the 3D view on, to watch them."],
      ['Webbed painting', disc(STAGE.webbed), () => 'Still covered in web: on its wall, being carried to an easel, or dropped where someone was chased.'],
      ['Painting on an easel', disc(STAGE.wiping), () => 'Its web is being wiped off now. If the player runs, it has to be started again.'],
      ['Clean painting', disc(STAGE.clean), () => 'Wiped, and on its way back to its own spot on the wall. It pays nothing until it hangs there.'],
      ['Restored painting', disc(STAGE.restored), () => 'Clean and back on its wall. Its fee is earned, and it stays that way for the night.'],
      ['Easel', g => MARKS.easel(g, 0, 0).setAttribute('transform', 'scale(1.6)'), () => 'Where webs are wiped off, one painting at a time. Rooms get 1 for every 25 paintings, up to 3. The exact spots are my guess.'],
      ['Hiding place', g => MARKS.hide(g, 0, 0).setAttribute('transform', 'scale(1.7)'), () => 'Holds one player. People run for the nearest one they can reach before the monster. It can still find them inside.'],
      ['Grey room', g => svg(g, 'rect', { x: -1, y: -1, width: 2, height: 2, fill: '#a5a19a', stroke: '#2f2d2a', 'stroke-width': 0.2 }), () => `Nobody has been here yet tonight. It gets its colour when the first player walks in.${rules.respawn === 'known' ? ' Each player only comes back in rooms they have been in themselves.' : ''}`],
      ...Object.entries(numbers.tempers).map(([name, { title, about }]) => [`${title} rooms`, g => { svg(g, 'rect', { x: -1.2, y: -1, width: 2.4, height: 2, fill: '#fff', stroke: '#2f2d2a', 'stroke-width': 0.15 }); svg(g, 'path', { d: name === 'Wild' ? 'M-1 -.3Q-.5 -.9 0 -.3T1 -.3M-1 .5Q-.5 -.1 0 .5T1 .5' : 'M-1 .2L.2 -1M-1 1L1 -1M-.2 1L1 -.2', fill: 'none', stroke: RED, 'stroke-width': 0.25 }) }, () => `${about}${rules.moods ? '' : ' None now: set "Groups of rooms it is fierce or wild in".'}`]),
      ['Locked doorway', g => { svg(g, 'path', { d: 'M-1.3 0H1.3', stroke: '#2f6fd0', 'stroke-width': 0.5 }); MARKS.badge(g, 0, 0, { sides: 4, color: '#2f6fd0' }, 0.8) }, () => rules.locks ? 'Nobody gets through, the monster neither, until someone brings the key with this colour and shape. It opens every door of that room for the rest of the night, and the monster can use them too.' : 'None now: set "Locked rooms" to use them.'],
      ['Key', g => MARKS.key(g, -0.1, -0.6, { sides: 4, color: '#2f6fd0' }, 0.7), () => 'Pale while hidden behind its painting, in a room next to the locked one: whoever takes that painting down finds it. They bring it to the door after that painting. If they are caught it lies there for someone else.'],
      ['Doorway', g => svg(g, 'path', { d: 'M-1.2 0H1.2', stroke: '#2e8b57', 'stroke-width': 0.5, 'stroke-dasharray': '.6 .2' }), () => 'An opening between two spaces. Everyone, the monster too, goes from doorway to doorway.'],
      ['Stairs', g => svg(g, 'path', { d: 'M-1.2 0H1.1M.4 -.7L1.1 0L.4 .7', fill: 'none', stroke: '#b3402a', 'stroke-width': 0.25 }), () => 'The arrow points up. Stairs don\'t slow anyone down here.'],
    ])

    const box_ = html(flows, 'div', { className: 'legendbox' })
    html(box_, 'h2', { textContent: 'In the diagram' })
    html(box_, 'p', { textContent: 'Point at any part of the diagram, or tap it, to read its description there.' })
    list(box_, 'Shapes and arrows', [
      ['Circle', pool(INK), () => 'A pool: it holds things, and the number is how many are in it now.'],
      ['Triangle with a bar', shape(TURNS, STAGE.wiping), () => 'A converter: it turns one thing into another.'],
      ['Triangle pointing up', shape(MAKES, STAGE.restored), () => 'A source: it makes something new, here money.'],
      ['Triangle pointing down', shape(DRAINS, RED), () => 'A drain: what goes in is gone for the night.'],
      ['Solid arrow', arrow(INK, 'none'), () => 'Something moves this way: a painting, money, a player or the monster.'],
      ['Dotted red arrow', arrow(RED, '.3 .2'), () => 'Nothing moves. One part changes or sets off another.'],
      ['Pale arrow', g => { arrow(SOFT, 'none')(g); g.style.opacity = 0.4 }, () => 'A rule that is switched off now. Its slider turns it on.'],
      ['Moving dot', disc(STAGE.restored, 0.5), () => 'One thing on its way at this moment. Not shown at speeds over 60 x.'],
    ])
    // The parts, with where each is in the diagram: x, y, width, height.
    const PARTS = {
      'Paintings': [
        ['Webbed', pool(STAGE.webbed), () => 'Paintings still to do. The night starts with all of them here.', 25, 25, 70, 76],
        ['Being carried', pool(STAGE.webbed), () => 'Taken off the wall, on the way to a free easel. A chased player drops it, and it counts as webbed again.', 165, 25, 70, 76],
        ['On an easel', shape(TURNS, STAGE.wiping), () => `Being wiped: about ${rules.wipe} seconds, then ${game.shine} more to shine. Turns a webbed painting into a clean one.`, 312, 25, 66, 76],
        ['Clean', pool(STAGE.clean), () => 'Wiped, but not back on its wall yet, so not paid for yet.', 465, 25, 70, 76],
        ['Restored', pool(STAGE.restored), () => 'Clean and back in place. Each one makes the museum pay once.', 615, 25, 70, 76],
      ],
      'Money': [
        ['Museum pays', shape(MAKES, STAGE.restored), () => `Pays for each restored painting by its size: ${fees}.`, 595, 146, 110, 60],
        ['Fees', pool(INK), () => 'What the whole crew has earned so far tonight. Nobody has it in their pocket until the night ends.', 465, 143, 70, 76],
        ['Each takes home', pool(INK), () => 'The fees shared out evenly when the night ends. For now, players who are out get the same share.', 145, 143, 110, 76],
        ['Lost', shape(DRAINS, RED), () => rules.fine ? `Money lost to being caught: ${rules.fine}% of the fees each time.` : 'Money lost to being caught. Nothing now: set "Fees lost when caught" to try it.', 286, 222, 135, 38],
      ],
      'The crew': [
        ['Working', pool(INK), () => 'Players fetching, carrying, wiping or hanging paintings, or walking to the elevator.', 25, 292, 70, 76],
        ['Leaving, hiding', pool(INK), () => `Players the monster is after, who are leaving because the lights flicker, or who are lying low. They come out about 10 seconds after it loses them.`, 150, 292, 100, 76],
        ['Caught', pool(INK), () => `Players who were just caught. They come back after 5 seconds, if they have a life left, ${rules.respawn === 'known' ? "in a room they have been in before and the monster isn't in. If there is none, they wait until it leaves" : 'in the elevator'}.`, 322, 292, 56, 76],
        ['Out', shape(DRAINS, RED), () => rules.lives ? `Players who have used all ${rules.lives} of their lives. They don't come back tonight, but watch the others, one after the other, and the monster. The night ends if everyone is here.` : 'Players with no lives left. Nobody ends up here now, as there is no limit: set "Lives each" to use it.', 402, 300, 46, 66],
        ['In the elevator', pool(INK), () => 'Players ready to go home. The night ends when everyone who is still in has come aboard.', 10, 143, 104, 76],
      ],
      'The monster': [
        ['Hunting', pool(RED), () => `It walks the museum, listens for steps, and chases whoever it sees. After ${c().HintAfter} seconds without a trace it gets a vague hint where to look.`, 615, 292, 70, 76],
        ['Monster away', pool(RED), () => `${rules.terror ? `For the first ${rules.terror} minutes after the quiet start it is here, and only scares people. ` : ''}It keeps its distance, always on its way to somewhere else and now and then out to scare someone, for ${c().AwayMin} to ${c().AwayMax} seconds: after a catch, after ${c().Scares} chases, when menace is full, or once it has hunted for ${c().SweepMin} to ${c().SweepMax} seconds. It also sleeps here until ${clock(Math.max(game.wake, rules.quiet * 60))} into the night.${rules.build ? ` Then it takes ${rules.build} minutes to reach full strength: at first it notices people less and stays away longer.` : ''}${rules.breather ? ` After a catch it leaves everyone alone for at least ${rules.breather} seconds.` : ''}`, 455, 292, 90, 76],
        ['Menace', g => { svg(g, 'rect', { x: -1.2, y: -0.25, width: 2.4, height: 0.5, rx: 0.2, fill: '#ddd6c9' }); svg(g, 'rect', { x: -1.2, y: -0.25, width: 1.4, height: 0.5, rx: 0.2, fill: RED }) }, () => `How much the most hunted player has had to bear. It fills while the monster is close, sees them or chases them, and drains when it isn't. If it stays full for ${c().PeakTime} seconds, the monster lets up.`, 530, 238, 90, 34],
      ],
    }
    const tip = html(drawn, 'div', { className: 'tip', hidden: true }), hits = svg(D, 'g')
    for (const [title, rows] of Object.entries(PARTS)) {
      list(box_, title, rows)
      for (const [name, , say, x, y, width, height] of rows) {
        const hit = svg(hits, 'rect', { x, y, width, height, rx: 6, fill: 'transparent', class: 'part', tabindex: 0, 'aria-label': `${name}. ${say()}` })
        const open = () => {
          tip.replaceChildren()
          html(tip, 'strong', { textContent: name }); html(tip, 'div', { textContent: say() })
          tip.hidden = false
          const at = hit.getBoundingClientRect(), all = drawn.getBoundingClientRect()
          tip.style.left = `${Math.max(0, Math.min(at.left - all.left + at.width / 2 - tip.offsetWidth / 2, all.width - tip.offsetWidth))}px`
          tip.style.top = `${at.bottom - all.top + 4}px`
        }
        hit.onpointerenter = hit.onclick = hit.onfocus = open
        hit.onpointerleave = hit.onblur = () => { tip.hidden = true }
      }
    }
    const explain = () => { for (const [dd, say] of all) dd.textContent = say() }
    explain()
    return explain
  }

  const flying = []
  function send(name, color = INK) {
    if (still || speed > 60 || flying.length > 30 || !drawn.offsetParent) return // nobody sees it
    flying.push({ path: paths[name], long: paths[name].getTotalLength(), at: performance.now(), dot: svg(tokens, 'circle', { cx: -20, r: 4.5, fill: color, stroke: '#fff', 'stroke-width': 1.5 }) })
  }

  // ---------------------------------------------------------------- The map
  let mirror // the same night in 3D, beside the map (museum_view.mjs)
  let layer, moods = [], floors = [], dots = [], people = [], bolts = [], keys = [], shells = [], crawlers = [], crowd, actors = [], looks, mind, beast, flicker, big = 1
  function drawMap() {
    layer?.remove()
    layer = svg(map, 'g', { class: 'nightmap' })
    floors = [...map.querySelectorAll('.space')].map(el => ({ el, space: place.names.indexOf(el.dataset.name) }))
    // The groups of rooms it is fierce or wild in: hatched.
    const tints = svg(layer, 'defs')
    for (const [name, d] of Object.entries(HATCH)) svg(svg(tints, 'pattern', { id: `mood-${name}`, width: 2, height: 2, patternUnits: 'userSpaceOnUse' }), 'path', { d, stroke: RED, 'stroke-width': 0.28, fill: 'none', opacity: 0.55 })
    moods = floors.map(({ el, space }) => { const mood = place.tempers[space], own = el.cloneNode(false); own.removeAttribute('class'); own.removeAttribute('style'); own.removeAttribute('data-name'); own.setAttribute('fill', `url(#mood-${mood})`); own.setAttribute('stroke', 'none'); if (mood) layer.append(own); return { el: own, mood } })
    big = Math.max(1, +(home || map.getAttribute('viewBox')).split(' ')[2] / 110)
    const S = night.state, at = p => ({ cx: p[0] / T, cy: p[1] / T })
    for (const h of place.hides) MARKS.hide(layer, h.at[0] / T, h.at[1] / T)
    for (const e of place.easels) MARKS.easel(layer, e.at[0] / T, e.at[1] / T)
    // Locked rooms: a bar and a badge across each doorway, until it is opened; their keys, wherever they are.
    bolts = S.locks.map((l, k) => { const g = svg(layer, 'g'); for (const d of level.locks[k].doors) { svg(g, 'path', { d: `M${(d.x - d.u[0] * d.half) / T} ${(d.z - d.u[1] * d.half) / T}L${(d.x + d.u[0] * d.half) / T} ${(d.z + d.u[1] * d.half) / T}`, stroke: l.color, 'stroke-width': 0.8 }); MARKS.badge(g, d.x / T, d.z / T, l, 1.3) } return g })
    dots = S.art.map(a => ({ stage: '', el: svg(layer, 'circle', { ...at(a.home.at), r: 0.45, stroke: '#fff', 'stroke-width': 0.12 }) }))
    keys = S.locks.map(l => { const g = svg(svg(layer, 'g'), 'g'); MARKS.key(g, 0, 0, l, 1); return g.parentNode })
    flicker = svg(layer, 'circle', { r: numbers.game.flicker / T, fill: RED, 'fill-opacity': 0.07, stroke: RED, 'stroke-width': 0.15, 'stroke-dasharray': '.6 .6' })
    shells = hatchery.eggs.map(({ egg }, n) => ({ n, is: 'Shut', el: MARKS.egg(layer, egg.x / T, egg.z / T) }))
    crowd = svg(layer, 'g'); crawlers = [] // a mark for each spider that is out, as many as there have been at once
    actors = (level.cast || []).map(c => { const g = svg(layer, 'g'); MARKS.cast(g, c.figure[0]); svg(g, 'title', {}, c.figure); return { el: g, name: c.figure, x: c.x, z: c.z } })
    looks = svg(layer, 'g', { 'pointer-events': 'none' })
    mind = svg(layer, 'g', { 'pointer-events': 'none' })
    beast = svg(layer, 'circle', { r: 1.7 * big, fill: RED, stroke: '#fff', 'stroke-width': 0.3 })
    people = S.crew.map((_, k) => { const g = svg(svg(layer, 'g'), 'g', { transform: `scale(${big})` }); svg(g, 'circle', { r: 1.3, fill: INK, stroke: '#fff', 'stroke-width': 0.3 }); svg(g, 'text', { y: 0.55, 'text-anchor': 'middle' }, k + 1).style.cssText = 'font-size:1.6px;fill:#fff;font-weight:700'; svg(g, 'text', { y: 3.2, 'text-anchor': 'middle', class: 'lives' }).style.cssText = `font-size:1.8px;fill:${RED};font-weight:700`; return g.parentNode })
  }

  // The way each player looks: a cone, up to the first wall. Only to see by; they don't act on it.
  function drawLooks() {
    looks.replaceChildren()
    if (night.state.over) return
    for (const p of night.state.crew) {
      if (!p.face || ['out', 'gone', 'aboard', 'hidden'].includes(p.doing)) continue
      const points = night.hunter.monster.fan([p.at[0], night.hunter.eyes(p), p.at[1]], Math.atan2(p.face[1], p.face[0]), VIEW.wide * Math.PI / 180, VIEW.far, 16)
      svg(looks, 'path', { d: `M${points.map(([x, z]) => `${(x / T).toFixed(2)} ${(z / T).toFixed(2)}`).join('L')}z`, fill: BLUE, 'fill-opacity': 0.3, stroke: BLUE, 'stroke-opacity': 0.6, 'stroke-width': 0.1 * big })
    }
  }

  // What it sees and hears, where it is going and what it looks for: as it is drawn in 3D, from above.
  function drawMind() {
    const { beast: b, over } = night.state, h = b.hunt
    mind.replaceChildren()
    if (!minds || !h || over) return
    const { monster } = night.hunter, p = ([x, z]) => `${(x / T).toFixed(2)} ${(z / T).toFixed(2)}`, c = key => h.config.get(key), wide = 0.18 * big
    const tone = h.scaring ? DREAD : RED, ring = ([x, z], r, color, more) => svg(mind, 'circle', { cx: x / T, cy: z / T, r: r / T, fill: 'none', stroke: color, 'stroke-width': wide, ...more })
    for (const { name, points } of monster.sight()) svg(mind, 'path', { d: `M${points.map(p).join('L')}z`, fill: name === 'Edge' ? GOLD : tone, 'fill-opacity': name === 'Edge' ? 0.22 : 0.3 })
    ring(b.at, c('WalkLoudness'), BLUE, { 'stroke-dasharray': `${wide * 4} ${wide * 3}` })
    if (h.stalk) { ring([h.stalk.center[0], h.stalk.center[2]], h.stalk.radius, TEAL); for (const s of h.stalk.spots) ring([s.at[0], s.at[2]], 4, TEAL) }
    if (h.terror.phase !== 'None') { // where it goes to scare someone, and whom
      const who = night.state.crew[h.terror.who]
      if (h.terror.goal) ring([h.terror.goal[0], h.terror.goal[2]], 4, DREAD, { 'stroke-width': wide * 2 })
      if (who) svg(mind, 'path', { d: `M${p(b.at)}L${p(who.at)}`, stroke: DREAD, 'stroke-width': wide * 1.6, 'stroke-dasharray': `${wide * 1.5} ${wide * 2}` })
    }
    const track = h.going ? monster.track() : undefined, left = track?.slice(track.reduce((best, q, k) => Math.hypot(q[0] - b.at[0], q[2] - b.at[1]) < Math.hypot(track[best][0] - b.at[0], track[best][2] - b.at[1]) ? k : best, 0))
    if (left?.length > 1) svg(mind, 'path', { d: `M${left.map(q => p([q[0], q[2]])).join('L')}`, fill: 'none', stroke: tone, 'stroke-width': wide * 1.6, 'stroke-dasharray': `${wide * 3} ${wide * 2}` })
    if (h.lastSeen && b.chase) ring([h.lastSeen[0], h.lastSeen[2]], 3, RED, { 'stroke-width': wide * 2 })
  }

  // ---------------------------------------------------------------- Now
  const DOING = { working: ['odd', 'key', 'unlock', 'turn', 'fetch', 'lift', 'carry', 'wipe', 'hang', 'pick', 'idle', 'leave'], hiding: ['flee', 'dodge', 'hidden'], caught: ['out'], gone: ['gone'], aboard: ['aboard'] }
  const lifeOf = p => { const left = Math.max(0, rules.lives - p.caught); return !rules.lives ? '' : left > 3 ? `♥ ${left}` : '♥'.repeat(left) }
  function draw() {
    if (!shown || !night) return
    const S = night.state, n = night.counts(), who = kind => S.crew.filter(p => DOING[kind].includes(p.doing)).length
    for (const key of ['webbed', 'carried', 'wiping', 'clean', 'restored']) counts[key].textContent = n[key]
    for (const key of Object.keys(DOING)) counts[key].textContent = who(key)
    const short = v => v >= 1e4 ? `$${Math.round(v / 1000)}K` : v >= 1000 ? `$${(v / 1000).toFixed(1)}K` : `$${Math.round(v)}`
    counts.fees.textContent = short(S.over ? 0 : S.fees)
    counts.paid.textContent = short(S.paid)
    counts.lost.textContent = short(S.lost)
    counts.away.textContent = S.beast.stage === 'Front' ? '' : '1'
    counts.front.textContent = S.beast.stage === 'Front' ? '1' : ''
    menace.setAttribute('width', 0.8 * Math.max(...S.crew.map(p => p.menace)))
    notes.fine.textContent = `takes ${rules.fine}%`
    notes.bold.textContent = `+${rules.bold}% per 10`
    notes.back.textContent = rules.lives ? 'a life left: back after 5 s' : 'back to work after 5 s'
    for (const [key, on] of [['fine', rules.fine], ['lose', rules.fine], ['bold', rules.bold], ['die', rules.lives]]) { paths[key].style.opacity = on ? 1 : 0.3; if (notes[key]) notes[key].style.opacity = on ? 1 : 0.6 }
    S.art.forEach((a, k) => {
      const d = dots[k], where = a.by && a.by.piece === a && a.by.doing !== 'fetch' && a.by.doing !== 'lift' ? a.by : a.spot
      if (d.stage !== a.stage) d.el.setAttribute('fill', STAGE[d.stage = a.stage])
      if (d.x !== where.at[0] || d.z !== where.at[1]) { [d.x, d.z] = where.at; d.el.setAttribute('cx', d.x / T); d.el.setAttribute('cy', d.z / T) }
    })
    for (const { el, space } of floors) el.classList.toggle('unseen', !S.crew.some(p => p.found.has(space))) // nobody has been there tonight
    for (const el of [beast, flicker]) { el.setAttribute('cx', S.beast.at[0] / T); el.setAttribute('cy', S.beast.at[1] / T) }
    const zoom = follow()
    beast.setAttribute('r', 1.7 * big * zoom)
    S.locks.forEach((l, k) => { // a key that is held goes along with whoever has it; one still hidden is pale
      const [x, y] = l.stage === 'held' ? l.by.at : l.spot.at, on = l.stage === 'held'
      bolts[k].style.display = keys[k].style.display = l.stage === 'used' ? 'none' : ''
      keys[k].setAttribute('transform', `translate(${x / T - (on ? 2 * big * zoom : 0)} ${y / T - (on ? 1.5 * big * zoom : 0)})`)
      keys[k].firstChild.setAttribute('transform', `scale(${big * zoom * 0.8})`)
      keys[k].style.opacity = l.stage === 'hidden' ? 0.55 : 1
    })
    for (const shell of shells) { const is = hatchery.phase(hatchery.eggs[shell.n].state); if (is !== shell.is) shell.el.setAttribute('fill', EGG[shell.is = is]) }
    const out = hatchery.spiders
    while (crawlers.length < out.length) { const g = svg(crowd, 'g'); crawlers.push({ el: g, body: MARKS.spider(g) }) }
    crawlers.forEach(({ el, body }, k) => {
      const spider = out[k]
      el.style.display = spider ? '' : 'none'
      if (!spider) return
      const phase = spider.get('Phase'), [x, , z, , up, , fx, , fz] = hatchery.look(spider)
      el.setAttribute('transform', `translate(${x / T} ${z / T}) rotate(${Math.atan2(fz, fx) * 180 / Math.PI}) scale(${Math.max(0.12, 0.3 * big * zoom)})`)
      body.setAttribute('fill', phase === 'Leap' || phase === 'Hold' ? RED : INK)
      el.style.opacity = phase === 'Dead' ? 0.25 : up > 0.5 ? 1 : 0.55
    })
    actors.forEach((a, n) => {
      const m = cast.members[n], state = m ? m.get('State') : 'Off'
      a.el.setAttribute('transform', `translate(${(m ? m.get('X') : a.x) / T} ${(m ? m.get('Z') : a.z) / T}) scale(${Math.max(0.35, 0.8 * big * zoom)})`)
      if (state === a.state) return
      a.state = state
      a.el.querySelector('rect').setAttribute('fill', state === 'Hunt' || state === 'Attack' ? RED : state === 'Off' ? INK : CAST_COLOR)
      a.el.querySelector('title').textContent = `${a.name}: ${state.toLowerCase()}`
    })
    hatch.disabled = !hatchery.eggs.some(({ state }) => hatchery.phase(state) === 'Shut')
    const scaring = !S.over && S.beast.hunt?.scaring // purple while it is only out to scare, red while it hunts
    beast.setAttribute('fill', scaring ? DREAD : RED)
    beast.setAttribute('fill-opacity', scaring || S.beast.stage === 'Front' ? 1 : 0.45)
    for (const el of [beast, flicker]) el.style.display = rules.quiet && S.beast.stage === 'Asleep' ? 'none' : '' // not in the museum yet
    if (S.beast.hunt?.quiet) flicker.style.display = 'none' // it sneaks up on someone: the lights stay steady
    S.crew.forEach((p, k) => {
      const by = p.doing === 'gone' && !S.over && subject(watches(p)), [x, y] = (by || p).at // who is out goes along with whom they watch
      people[k].querySelector('.lives').textContent = lifeOf(p)
      people[k].setAttribute('transform', `translate(${x / T + (by ? (2.4 + k * 0.6) * big * zoom : 0)} ${y / T - (by ? 1.6 * big * zoom : 0)})`)
      people[k].firstChild.setAttribute('transform', `scale(${big * zoom * (by ? 0.7 : 1)})`)
      people[k].style.opacity = p.doing === 'gone' || p.doing === 'out' ? 0.3 : p.doing === 'hidden' ? 0.6 : 1
    })
    drawLooks()
    drawMind()
    page.draw()
    for (const { el, mood } of moods) el.style.display = rules.moods && mood ? '' : 'none'
    const it = S.beast.hunt ? doing(S.beast.hunt).replace(/\byou\b/g, 'them').replace(/^./, a => a.toLowerCase()) : 'asleep'
    const same = S.over && stays(rules, night.result(), nights), up = `${S.before + S.restored} of ${S.art.length}`
    status.textContent = S.over ? `${ENDS[S.over]} after ${clock(S.time)}: ${S.restored} restored, ${rules.own ? `paid ${S.pays.map(money).join(', ')}` : `${money(S.paid)} each`}, caught ${times(S.caught)}. ${same ? `They get this museum again, with ${up} done.` : S.over === 'done' ? 'The museum is finished: next comes a new one.' : `This museum is gone, with ${up} done.`}` : `${rules.museum === 'night' ? '' : `Night ${nights} here · `}${clock(S.time)} · monster ${it}${rules.build && S.beast.stage !== 'Asleep' && night.built() < 1 ? ` (${Math.round(night.built() * 100)}% strength)` : ''} · scared them ${times(numbers.moves[0].list.reduce((sum, m) => sum + (S.beast.hunt?.times[m.name] || 0), 0))} · caught ${times(S.caught)}${S.locks.length ? ` · locked rooms opened ${S.locks.filter(l => l.stage === 'used').length} of ${S.locks.length}` : ''}${hatchery.eggs.length ? ` · eggs hatched ${hatchery.seen.hatched} of ${hatchery.eggs.length}, spiders out ${hatchery.spiders.length}, took hold ${times(hatchery.seen.held)}` : ''}${cast.hits ? ` · hit by the stage's cast ${times(cast.hits)}` : ''}${S.burnt ? ` · burnt ${S.burnt}` : ''}${rules.lives ? ` · lives left ${S.crew.map(p => Math.max(0, rules.lives - p.caught)).join(', ')}` : ''}${S.leaving ? ' · heading home' : ''}`
  }
  function restart() {
    if (!place) return
    night = createNight(place, rules, numbers, seed, kept)
    seen = 0
    owed = 0
    hatchery.level(level)
    cast.level(level)
    for (const one of [hatchery, cast]) one.follow(night.state.time, hunted(), shut())
    mirror?.night(night, level, lair, hatchery, cast)
    if (shown) { drawMap(); draw(); setPlaying(playing) }
  }
  async function setMirror(on) {
    twin.disabled = true
    const made = await beside(on)
    twin.disabled = false
    if (on && (!made || !shown || !place)) return on && made && beside(false)
    mirror = on ? made : undefined
    twin.textContent = on ? 'Map only' : '3D beside it'
    twin.setAttribute('aria-pressed', on)
    if (!on) return
    fast.value = speed = 1
    mirror.night(night, level, lair, hatchery, cast)
    mirror.watch(watched, spots[watched])
  }
  function setPlaying(on) {
    playing = on
    play.textContent = on ? 'Pause' : night.state.over ? live ? 'Play it again' : stays(rules, night.result(), nights) ? 'Next night' : 'Make a new museum' : night.state.time ? 'Go on' : 'Play the night'
    play.title = play.textContent === 'Make a new museum' ? 'Like "New level": it takes the place of this one. Undo, back in the level, brings this one back' : ''
    if (on && !running) { last = performance.now(); running = requestAnimationFrame(frame) }
  }
  let seen = 0, running = 0 // the last event a token was sent for; the frame that is asked for
  function frame(now) {
    running = 0
    for (const f of [...flying]) {
      const share = (now - f.at) / 600
      if (share >= 1 || !drawn.offsetParent) { f.dot.remove(); flying.splice(flying.indexOf(f), 1); continue }
      const p = f.path.getPointAtLength(f.long * Math.max(0, share))
      f.dot.setAttribute('cx', p.x); f.dot.setAttribute('cy', p.y)
    }
    if (playing && shown) {
      owed += Math.min(0.1, (now - last) / 1000) * speed
      const lazy = speed > 1
      let went = false
      for (const from = performance.now(); owed >= STEP && !night.state.over; went = true) { mirror?.before(STEP, lazy); night.step(STEP); for (const one of [hatchery, cast]) one.follow(night.state.time, hunted(), shut()); if (!lazy) mirror?.after(lazy); owed -= STEP; if (performance.now() - from > BUDGET) owed %= STEP }
      if (lazy && went) mirror?.after(lazy)
      const moment = night.state.over ? night.state.time : night.state.time - STEP + owed
      hatchery.until(moment, BUDGET)
      cast.until(moment, BUDGET)
      mirror?.time(moment)
      const S = night.state
      for (const e of S.log) if (e.time > seen) {
        if (e.kind === 'easel') send('easel', STAGE.webbed)
        else if (e.kind === 'clean') send('clean', STAGE.clean)
        else if (e.kind === 'restored') { send('restored', STAGE.restored); send('fee', STAGE.restored) }
        else if (e.kind === 'seen') { send('sees', RED); send('seen') }
        else if (e.kind === 'caught') { send('grab', RED); if (e.out) send('die', RED); if (e.fine) send('lose', RED) }
        else if (e.kind === 'escaped') send('calm')
        else if (e.kind === 'away') send('out', RED)
        else if (e.kind === 'back') send('in', RED)
        else if (e.kind === 'over' && S.paid) send('share', STAGE.restored)
      }
      seen = S.time
      draw()
      if (S.over) setPlaying(false)
    }
    last = now
    if ((playing && shown || flying.length) && !running) running = requestAnimationFrame(frame)
  }

  // ---------------------------------------------------------------- Hundreds of nights
  const many = html(box, 'div', { className: 'nightbar' })
  const run = html(many, 'button', { textContent: `Play ${NIGHTS} nights with each plan`, onclick: () => hands.length ? stop('Stopped.') : runAll() })
  const row_ = html(many, 'button', { textContent: 'Compare ways to keep the museum', title: `${ROW} nights in a row, ${ROWS} times, with each way`, onclick: () => hands.length ? stop('Stopped.') : runRows() })
  const told = html(many, 'span', { role: 'status' })
  const rows = html(box, 'div', { className: 'report' }), report = html(box, 'div', { className: 'report' })
  const explain = legends()
  const stale = () => { explain(); if (results && !hands.length) told.textContent = 'The rules have changed since: play them again to compare.' }
  const HANDS = Math.max(1, Math.min(6, (navigator.hardwareConcurrency || 4) - 3))
  let hands = []
  function stop(text = '') {
    for (const w of hands) w.terminate()
    hands = []
    run.textContent = `Play ${NIGHTS} nights with each plan`
    row_.hidden = false
    told.textContent = text
  }
  // Shares jobs out over the workers: each [name, rules, seed, nights in a row] -> then({ name: [results by seed, from 1000] })
  function farm(names, jobs, then) {
    const found = Object.fromEntries(names.map(p => [p, []])), museum = museumFor(level, PROPS, lair), left = [...jobs], all = jobs.length
    let done = 0
    run.textContent = 'Stop'
    row_.hidden = true
    told.textContent = '0%'
    hands = Array.from({ length: Math.min(HANDS, all) }, () => {
      const w = new Worker('/night.mjs', { type: 'module' })
      w.onerror = e => { e.preventDefault(); console.error(e.message); stop("Couldn't play them. Reload the page and try again.") }
      w.onmessage = ({ data: { name, seed, result } }) => {
        found[name][seed - 1000] = result
        told.textContent = `${Math.round(++done / all * 100)}%`
        if (left.length) w.postMessage({ job: left.shift() })
        if (done < all) return
        stop()
        then(found)
      }
      w.postMessage({ museum, numbers, job: left.shift() })
      return w
    })
  }
  const upTo = n => Array.from({ length: n }, (_, k) => 1000 + k)
  function runAll() {
    const these = { ...rules }, plans = Object.keys(PLANS)
    farm(plans, upTo(NIGHTS).flatMap(seed => plans.map(plan => [plan, { ...these, plan }, seed])), found => { before = results; results = { rules: these, found }; show() })
  }
  function runRows() {
    const these = { ...rules }, ways = Object.keys(MUSEUMS)
    farm(ways, upTo(ROWS).flatMap(seed => ways.map(museum => [museum, { ...these, museum }, seed, ROW])), found => showRows(these, found))
  }
  // What each way to keep the museum comes to.
  function showRows(r, found) {
    rows.replaceChildren()
    const ways = Object.keys(MUSEUMS), mean = list => list.length ? list.reduce((a, b) => a + b, 0) / list.length : 0, percent = v => `${Math.round(v * 100)}%`
    html(rows, 'p', { className: 'verdict', textContent: `${ROW} nights in a row for ${r.crew === 1 ? 'one player' : `${r.crew} players`}, playing ${PLANS[r.plan].name.toLowerCase()}` })
    const table = html(html(rows, 'div', { className: 'wide' }), 'table'), head = html(html(table, 'thead'), 'tr'), body = html(table, 'tbody')
    html(head, 'th', { textContent: 'The museum', scope: 'col' })
    for (const w of ways) html(head, 'th', { textContent: MUSEUMS[w], scope: 'col' })
    const row = (name, of) => { const tr = html(body, 'tr'); html(tr, 'th', { textContent: name, scope: 'row' }); for (const w of ways) html(tr, 'td', { textContent: of(found[w].flatMap(x => x.museums.filter(m => m.over)), found[w].flatMap(x => x.nights)) }) }
    row('Nights in one museum', all => all.length ? mean(all.map(m => m.nights)).toFixed(1) : `over ${ROW}`)
    row('Museums they finish', all => percent(mean(all.map(m => m.done === 1))))
    row('How much is restored by the end', all => percent(middleOf(all.map(m => m.done))))
    row('Nights everyone escapes', (_, nights) => percent(mean(nights.map(n => (n.over === 'left' || n.over === 'done') && !n.out))))
    row('Nights anyone escapes', (_, nights) => percent(mean(nights.map(n => n.over === 'left' || n.over === 'done'))))
    row('Each takes home, a night', (_, nights) => money(middleOf(nights.map(n => n.paid))))
    row('Length of a night', (_, nights) => `${whole(middleOf(nights.map(n => n.minutes)))} min`)
  }
  const CHANGED = r => [...RULES.filter(({ from }) => from !== 'choice'), { key: 'crew', name: 'Players' }, { key: 'lives', name: 'Lives' }, { key: 'target', name: 'Target' }, { key: 'preset', name: 'Monster' }, { key: 'respawn', name: 'Caught players come back in' }].filter(({ key }) => before.rules[key] !== r[key])
  function show() {
    report.replaceChildren()
    const { found, rules: r } = results, plans = Object.keys(PLANS), take = (list, of) => middleOf(list.map(of))
    // Which plan pays best, night by night with the same seeds.
    const wins = Object.fromEntries(plans.map(p => [p, 0]))
    for (let k = 0; k < NIGHTS; k++) wins[plans.reduce((a, b) => found[b][k].paid > found[a][k].paid ? b : a)]++
    const [best] = [...plans].sort((a, b) => wins[b] - wins[a]), share = wins[best] / NIGHTS
    html(report, 'p', { className: 'verdict', textContent: `${PLANS[best].name} pays best in ${Math.round(share * 100)}% of nights. ${share > 0.8 ? 'One plan nearly always wins, so there is little to decide.' : share > 0.55 ? 'It is ahead, but not always.' : 'No plan clearly wins: there is a real choice.'}` })
    if (before) { const what = CHANGED(r).map(({ key, name, unit }) => `${name}: ${RESPAWNS[before.rules[key]] || before.rules[key]} to ${RESPAWNS[r[key]] || r[key]}${unit === '%' ? '%' : ''}`); html(report, 'p', { textContent: what.length ? `Changed since the last run: ${what.join('; ')}. The last run is in brackets.` : 'The same rules as the last run.' }) }
    const table = html(html(report, 'div', { className: 'wide' }), 'table'), head = html(html(table, 'thead'), 'tr')
    html(head, 'th', { textContent: 'A typical night', scope: 'col' })
    for (const p of plans) { const th = html(head, 'th', { scope: 'col' }); html(th, 'i', { style: `background:${COLOR[p]}` }); th.append(PLANS[p].name) }
    const body = html(table, 'tbody')
    const row = (name, of, say) => { const tr = html(body, 'tr'); html(tr, 'th', { textContent: name, scope: 'row' }); for (const p of plans) { const td = html(tr, 'td', { textContent: say(of(found[p])) }); if (before) html(td, 'small', { textContent: ` (${say(of(before.found[p]))})` }) } }
    row('Length', l => take(l, r => r.minutes), v => `${whole(v)} min`)
    row('Players who get to play 10 minutes', l => { const all = l.flatMap(r => r.stays); return all.filter(m => m >= 10).length / all.length }, v => `${Math.round(v * 100)}%`)
    row('First catch, of nights with one', l => { const all = l.filter(r => r.first !== undefined); return all.length ? take(all, r => r.first) : NaN }, v => Number.isNaN(v) ? 'none' : `${v.toFixed(1)} min`)
    row(`Restored, of ${found.greedy[0].total}`, l => take(l, r => r.restored), whole)
    row('Each takes home', l => take(l, r => r.paid), money)
    row('...for every minute', l => take(l, r => r.paid / r.minutes), money)
    row('Caught, the whole crew', l => take(l, r => r.caught), times)
    row('...within 30 s of coming back', l => take(l, r => r.again), times)
    if (r.locks || before?.rules.locks) row(`Locked rooms opened, of ${found.greedy[0].locks}`, l => l.reduce((a, r) => a + r.opened, 0) / l.length, v => v.toFixed(1))
    row('Longest the monster was right behind someone', l => take(l, r => r.longest), v => `${v.toFixed(1)} s`)
    if (r.lives || before?.rules.lives) row('Out, then watching the others for', l => take(l.flatMap(r => r.stays.filter(m => m < r.minutes - 0.01).map(m => r.minutes - m)), m => m), v => v ? `${v.toFixed(1)} min` : 'nobody')
    if (r.lives || before?.rules.lives) row('Out of lives, of the crew', l => l.reduce((a, r) => a + r.out, 0) / l.length, v => v.toFixed(1))
    row('Seen, then got away', l => l.reduce((a, r) => a + r.escaped, 0) / Math.max(1, l.reduce((a, r) => a + r.chases, 0)), v => `${Math.round(v * 100)}%`)
    row('Time running, hiding or out', l => take(l, r => ((r.busy.hiding || 0) + (r.busy.out || 0)) / r.minutes), v => `${Math.round(v * 100)}%`)
    row('How it ends', l => Object.entries(l.reduce((o, r) => ({ ...o, [r.over]: (o[r.over] || 0) + 1 }), {})).sort((a, b) => b[1] - a[1]).map(([k, n]) => `${ENDS[k]} ${Math.round(n / l.length * 100)}%`).join(', '), v => v)
    // The middle night at every minute; a night that is over keeps what it had.
    const long = Math.max(...plans.flatMap(p => found[p].map(r => r.history.length)))
    linesChart(plans, 'Paintings restored, minute by minute', p => Array.from({ length: long }, (_, m) => middleOf(found[p].map(r => r.history[m] ?? r.restored))), whole)
    // Chases in each minute, over the nights still going (1 in 5 at least), evened out over three minutes.
    linesChart(plans, 'How the night builds: chases a minute', p => {
      const each = []
      for (let m = 0; m < long; m++) { const on = found[p].filter(r => r.minutes >= m + 1); if (on.length < found[p].length / 5) break; each.push(on.reduce((a, r) => a + (r.hunts[m] || 0), 0) / on.length) }
      return each.map((_, m) => { const near = each.slice(Math.max(0, m - 1), m + 2); return near.reduce((a, b) => a + b, 0) / near.length })
    }, v => v.toFixed(1))
    rangeChart(plans, found)
  }
  // Round steps for an axis.
  const ticks = most => { const rough = most / 4, unit = 10 ** Math.floor(Math.log10(rough || 1)), step = [1, 2, 5, 10].find(k => k * unit >= rough) * unit; return Array.from({ length: Math.floor(most / step + 1e-9) + 1 }, (_, k) => k * step) }
  function chart(title, high, keys) {
    const figure = html(report, 'figure')
    html(figure, 'figcaption', { textContent: title })
    if (keys) { const legend = html(figure, 'div', { className: 'keys' }); for (const p of keys) { const span = html(legend, 'span'); html(span, 'i', { style: `background:${COLOR[p]}` }); span.append(PLANS[p].name) } }
    const g = svg(figure, 'svg', { viewBox: `0 0 640 ${high}`, role: 'img', 'aria-label': title }), tip = html(figure, 'div', { className: 'tip', hidden: true })
    return { figure, g, tip, move: (e, rows, name) => {
      tip.replaceChildren(html(document.createElement('b'), 'span', { textContent: name }).parentNode)
      for (const [color, value, label] of rows) { const line = html(tip, 'div'); html(line, 'i', { style: `background:${color}` }); html(line, 'strong', { textContent: value }); line.append(` ${label}`) }
      tip.hidden = false
      const at = figure.getBoundingClientRect(), x = e.clientX - at.left
      tip.style.left = `${Math.min(x + 14, at.width - tip.offsetWidth)}px`; tip.style.top = `${e.clientY - at.top - tip.offsetHeight - 10}px`
    } }
  }
  const words = (g, x, y, text, attrs = {}) => svg(g, 'text', { x, y, 'font-size': 12, fill: SOFT, ...attrs }, text)
  function linesChart(plans, title, of, say) {
    const rows = Object.fromEntries(plans.map(p => [p, of(p)])), long = Math.max(2, ...plans.map(p => rows[p].length))
    const most = Math.max(0.5, ...Object.values(rows).flat()), { g, tip, move } = chart(title, 230, plans), X = m => 44 + m / Math.max(1, long - 1) * 500, Y = v => 196 - v / most * 170
    for (const v of ticks(most)) { svg(g, 'path', { d: `M44 ${Y(v)}H544`, stroke: '#ddd6c9' }); words(g, 38, Y(v) + 4, most < 4 ? +v.toFixed(2) : whole(v), { 'text-anchor': 'end' }) }
    for (const m of ticks(long - 1)) if (Number.isInteger(m)) words(g, X(m), 214, `${m} min`, { 'text-anchor': 'middle' })
    const ends = plans.map(p => ({ p, v: rows[p].at(-1) ?? 0 })).sort((a, b) => b.v - a.v)
    let low = -Infinity
    for (const { p, v } of ends) { const y = low = Math.max(Y(v) + 4, low + 14); words(g, 556, y, `${PLANS[p].name} ${say(v)}`, { fill: INK }) }
    for (const p of plans) { svg(g, 'path', { d: rows[p].map((v, m) => `${m ? 'L' : 'M'}${X(m)} ${Y(v)}`).join(''), fill: 'none', stroke: COLOR[p], 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' }); svg(g, 'circle', { cx: X(rows[p].length - 1), cy: Y(rows[p].at(-1)), r: 4, fill: COLOR[p], stroke: '#f7f4ee', 'stroke-width': 2 }) }
    const hair = svg(g, 'path', { stroke: SOFT, visibility: 'hidden' })
    g.onpointermove = e => { const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(g.getScreenCTM().inverse()), m = Math.max(0, Math.min(long - 1, Math.round((p.x - 44) / 500 * (long - 1)))); hair.setAttribute('d', `M${X(m)} 20V196`); hair.setAttribute('visibility', 'visible'); move(e, plans.filter(q => rows[q][m] !== undefined).map(q => [COLOR[q], say(rows[q][m]), PLANS[q].name]), `Minute ${m}`) }
    g.onpointerleave = () => { tip.hidden = true; hair.setAttribute('visibility', 'hidden') }
  }
  function rangeChart(plans, found) {
    const rows = plans.map(p => { const pay = found[p].map(r => r.paid); return { p, low: spread(pay, 0.1), mid: middleOf(pay), high: spread(pay, 0.9) } }), most = Math.max(1, ...rows.map(r => r.high))
    const { g, tip, move } = chart('What each takes home: the middle night, and 8 nights in 10', 150), X = v => 84 + v / most * 470
    for (const v of ticks(most)) { svg(g, 'path', { d: `M${X(v)} 10V112`, stroke: '#ddd6c9' }); words(g, X(v), 130, money(v), { 'text-anchor': 'middle' }) }
    rows.forEach(({ p, low, mid, high }, k) => {
      const y = 28 + k * 34
      words(g, 74, y + 4, PLANS[p].name, { 'text-anchor': 'end', fill: INK })
      svg(g, 'path', { d: `M${X(low)} ${y}H${X(high)}`, stroke: COLOR[p], 'stroke-width': 8, 'stroke-opacity': 0.3, 'stroke-linecap': 'round' })
      svg(g, 'circle', { cx: X(mid), cy: y, r: 6, fill: COLOR[p], stroke: '#f7f4ee', 'stroke-width': 2 })
      words(g, X(high) + 10, y + 4, money(mid), { fill: INK })
      const hit = svg(g, 'rect', { x: 0, y: y - 16, width: 640, height: 32, fill: 'transparent' })
      hit.onpointermove = e => move(e, [[COLOR[p], money(mid), 'in the middle night'], [COLOR[p], `${money(low)} to ${money(high)}`, '8 nights in 10']], PLANS[p].name)
      hit.onpointerleave = () => { tip.hidden = true }
    })
  }

  // Everything about the open museum, made when it is first needed.
  function build() {
    stop()
    T = level.tile
    lair = lairOf(level, PROPS, CRAFTS, sources)
    place = placeOf(level, PROPS, lair)
    results = before = undefined
    report.replaceChildren(); rows.replaceChildren()
    kept = undefined; nights = 1
    spots = {}
    const home_ = level.spaces.find(s => level.eggs?.some(e => e.room === s.name))
    den = undefined
    if (home_) { const [x0, x1, z0, z1] = home_.box.map(v => v * T); den = spots.hatchery = { name: 'The Hatchery', room: home_.name, at: [(x0 + x1) / 2, level.eggs.find(e => e.room === home_.name).y, (z0 + z1) / 2], wide: Math.max(x1 - x0, z1 - z0) * 1.6 } }
    if (level.cast?.length) { const c = level.cast, mid = k => c.reduce((sum, m) => sum + m[k], 0) / c.length; spots.stage = { name: 'The stage', room: c[0].room, at: [mid('x'), mid('y') + 4, mid('z')], wide: 90, face: [c[0].fx, c[0].fz], far: 32, pitch: 0.25 } }
    hatch.hidden = true
    watched = 'all'; home = undefined // the map was drawn anew, whole
    sources_.textContent = `${place.art.length} paintings, ${place.easels.length} easels and ${place.hides.length} hiding places in this museum. Easels stand as many to a room as the game would put there. Fees and speeds are read from the game's settings, and the monster is the one of the 3D view.`
    inputs.target.input.max = Math.max(1, place.art.length)
    restart()
    if (playing) setPlaying(false)
  }

  return {
    // seed: the night's; variations: [{ name, text: rules in words }]. undefined: back to the open museum's own
    live(what) {
      live = what
      chosen.hidden = !live
      if (!live) return
      pick.replaceChildren()
      for (const { name } of live.variations) html(pick, 'option', { textContent: name })
      vary()
    },
    level(L) { level = L; if (shown) build(); else { stop(); place = undefined } },
    on(yes) { shown = yes; if (!yes) { if (mirror) setMirror(false); if (playing) setPlaying(false); watch('all'); layer?.remove() } else if (!level) return; else if (!place) build(); else { drawMap(); draw() } },
    get night() { return night }, rules, runAll, results: () => results,
  }
}
