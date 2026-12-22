// The night simulator in the page: the map with everyone on it, the night as a Machinations diagram, its rules, and
// what hundreds of nights come to. The night itself is night.mjs.
//   const view = await createNightView({ map, box, panel }, PROPS)   view.on(true)   view.level(L)
import { ENDS, FROM, PLANS, RULES, STEP, createNight, defaults, middleOf, museumFor, numbersOf, placeOf, spread } from './night.mjs'

const NS = 'http://www.w3.org/2000/svg'
const svg = (parent, tag, attrs = {}, text) => { const el = document.createElementNS(NS, tag); for (const k in attrs) el.setAttribute(k, attrs[k]); if (text !== undefined) el.textContent = text; return parent.appendChild(el) }
const html = (parent, tag, props = {}) => parent.appendChild(Object.assign(document.createElement(tag), props))
const money = v => `$${Math.round(v).toLocaleString('en-US')}`, whole = v => Math.round(v).toLocaleString('en-US')
const times = v => Math.round(v) === 1 ? 'once' : `${whole(v)} times`
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`
const COLOR = { greedy: '#257de0', careful: '#f47230', target: '#00b894' } // the plans', always
const STAGE = { webbed: '#8d877b', wiping: '#f2a600', clean: '#257de0', restored: '#008a17' }, INK = '#2b2a28', SOFT = '#55524c', RED = '#c9372c'
const SPEEDS = [1, 5, 20, 60, 200], NIGHTS = 200

export async function createNightView({ map, box, panel }, PROPS) {
  const get = async url => { const res = await fetch(url); if (!res.ok) throw Error(`${url}: ${res.status}`); return res }
  const sources = Object.fromEntries(await Promise.all(FROM.map(async f => [f, await (await get(`/game/${f}`)).text()])))
  const numbers = numbersOf(sources, await (await get('/night_monster.json')).json())
  const rules = defaults()
  let place, night, shown = false, playing = false, speed = 20, seed = 1, last = 0, owed = 0, results, before, level, T = 4

  // ---------------------------------------------------------------- The rules
  html(panel, 'h2', { textContent: 'The crew' })
  const choose = (label, options, key) => {
    const select = html(html(panel, 'label', { textContent: label }), 'select')
    for (const [value, text] of options) html(select, 'option', { value, textContent: text })
    select.value = rules[key]
    select.onchange = () => { rules[key] = select.value; about.textContent = PLANS[rules.plan].about; restart(); stale() }
    return select
  }
  const plan = choose('How they play', Object.entries(PLANS).map(([k, p]) => [k, p.name]), 'plan')
  const about = html(panel, 'p', { textContent: PLANS[rules.plan].about })
  const inputs = {}
  function slider(r) {
    const label = html(panel, 'label', { className: 'rule' }), said = html(label, 'span', { textContent: r.name }), out = html(label, 'output')
    const input = html(label, 'input', { type: 'range', min: r.min, max: r.max, step: r.step, value: r.value })
    const say = () => { out.textContent = `${rules[r.key]}${r.unit ? (r.unit === '%' ? '%' : ` ${r.unit}`) : ''}` }
    input.oninput = () => { rules[r.key] = +input.value; say(); if (r.key === 'crew') restart(); stale(); draw() }
    inputs[r.key] = { input, say }
    say()
    said.title = { guess: 'A guess about people, not from the game', new: 'Not in the game yet' }[r.from] || ''
  }
  for (const r of RULES.filter(r => r.from === 'choice')) slider(r)
  html(panel, 'h2', { textContent: 'Monster' })
  choose('How hard it hunts', Object.keys(numbers.presets).map(k => [k, k]), 'preset')
  html(panel, 'h2', { textContent: 'Rules to try' })
  html(panel, 'p', { textContent: "Not in the game yet. At 0 it's the game as it is now." })
  for (const r of RULES.filter(r => r.from === 'new')) slider(r)
  html(panel, 'h2', { textContent: 'Guesses about players' })
  for (const r of RULES.filter(r => r.from === 'guess')) slider(r)
  html(panel, 'button', { textContent: 'Back to the game as it is', onclick: () => {
    Object.assign(rules, defaults(), { plan: rules.plan, preset: rules.preset, crew: rules.crew })
    for (const [key, { input, say }] of Object.entries(inputs)) { input.value = rules[key]; say() }
    stale(); draw()
  } })
  const sources_ = html(panel, 'p')

  // ---------------------------------------------------------------- The controls and the diagram
  const bar = html(box, 'div', { className: 'nightbar' })
  const play = html(bar, 'button', { textContent: 'Play the night', onclick: () => { if (night.state.over) restart(); setPlaying(!playing) } })
  html(bar, 'button', { textContent: 'New night', onclick: () => { seed++; restart(); draw() } })
  const fast = html(html(bar, 'label', { textContent: 'Speed ' }), 'select')
  for (const s of SPEEDS) html(fast, 'option', { value: s, textContent: `${s} x` })
  fast.value = speed
  fast.onchange = () => { speed = +fast.value }
  const status = html(bar, 'span', { role: 'status' })
  const D = svg(box, 'svg', { viewBox: '0 0 740 420', class: 'diagram', role: 'img', 'aria-label': 'The night as a Machinations diagram: paintings, fees, the crew and the monster' })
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
  pool('hiding', 200, 320, 'Running, hiding')
  pool('caught', 350, 320, 'Caught')
  link('aboard', 'M60 292V220', 'leave', [66, 262, 'start'])
  link('seen', 'M87 312H172', undefined)
  link('calm', 'M173 328H89')
  link('grab', 'M228 320H321', 'caught', [275, 312])
  link('back', 'M331 341C290 392 130 392 76 346', 'back to work after 5 s', [205, 392])
  link('fine', 'M350 293V265', '', [357, 283, 'start'], true)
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
  html(box, 'p', { className: 'legend', textContent: 'Circles hold things, the triangle with a bar turns one into another, up makes and down destroys. Solid arrows move things; dotted red ones only change or trigger something.' })

  const flying = [], still = matchMedia('(prefers-reduced-motion: reduce)').matches
  function send(name, color = INK) {
    if (still || speed > 60 || flying.length > 30) return
    flying.push({ path: paths[name], long: paths[name].getTotalLength(), at: performance.now(), dot: svg(tokens, 'circle', { r: 4.5, fill: color, stroke: '#fff', 'stroke-width': 1.5 }) })
  }

  // ---------------------------------------------------------------- The map
  let layer, dots = [], people = [], beast, flicker
  function drawMap() {
    layer?.remove()
    layer = svg(map, 'g', { class: 'nightmap' })
    const S = night.state, big = Math.max(1, map.viewBox.baseVal.width / 110), at = p => ({ cx: p[0] / T, cy: p[1] / T })
    for (const h of place.hides) svg(layer, 'rect', { x: h.at[0] / T - 0.45, y: h.at[1] / T - 0.45, width: 0.9, height: 0.9, fill: '#6a4ce2', stroke: '#fff', 'stroke-width': 0.15 })
    for (const e of place.easels) svg(layer, 'path', { d: `M${e.at[0] / T - 0.6} ${e.at[1] / T + 0.5}h1.2l-.6 -1.2z`, fill: STAGE.wiping, stroke: '#fff', 'stroke-width': 0.15 })
    dots = S.art.map(a => ({ stage: '', el: svg(layer, 'circle', { ...at(a.home.at), r: 0.45, stroke: '#fff', 'stroke-width': 0.12 }) }))
    flicker = svg(layer, 'circle', { r: numbers.game.flicker / T, fill: RED, 'fill-opacity': 0.07, stroke: RED, 'stroke-width': 0.15, 'stroke-dasharray': '.6 .6' })
    beast = svg(layer, 'circle', { r: 1.7 * big, fill: RED, stroke: '#fff', 'stroke-width': 0.3 })
    people = S.crew.map((_, k) => { const g = svg(svg(layer, 'g'), 'g', { transform: `scale(${big})` }); svg(g, 'circle', { r: 1.3, fill: INK, stroke: '#fff', 'stroke-width': 0.3 }); svg(g, 'text', { y: 0.55, 'text-anchor': 'middle' }, k + 1).style.cssText = 'font-size:1.6px;fill:#fff;font-weight:700'; return g.parentNode })
  }

  // ---------------------------------------------------------------- Now
  const DOING = { working: ['fetch', 'lift', 'carry', 'wipe', 'hang', 'pick', 'idle', 'leave'], hiding: ['flee', 'hidden'], caught: ['out', 'gone'], aboard: ['aboard'] }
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
    notes.back.textContent = rules.lives ? `back to work after 5 s, out after ${rules.lives}` : 'back to work after 5 s'
    for (const [key, on] of [['fine', rules.fine], ['lose', rules.fine], ['bold', rules.bold]]) { paths[key].style.opacity = on ? 1 : 0.3; if (notes[key]) notes[key].style.opacity = on ? 1 : 0.6 }
    S.art.forEach((a, k) => {
      const d = dots[k], where = a.by && a.by.piece === a && a.by.doing !== 'fetch' && a.by.doing !== 'lift' ? a.by : a.spot
      if (d.stage !== a.stage) d.el.setAttribute('fill', STAGE[d.stage = a.stage])
      if (d.x !== where.at[0] || d.z !== where.at[1]) { [d.x, d.z] = where.at; d.el.setAttribute('cx', d.x / T); d.el.setAttribute('cy', d.z / T) }
    })
    for (const el of [beast, flicker]) { el.setAttribute('cx', S.beast.at[0] / T); el.setAttribute('cy', S.beast.at[1] / T) }
    beast.setAttribute('fill-opacity', S.beast.stage === 'Front' ? 1 : 0.45)
    S.crew.forEach((p, k) => { people[k].setAttribute('transform', `translate(${p.at[0] / T} ${p.at[1] / T})`); people[k].style.opacity = p.doing === 'gone' || p.doing === 'out' ? 0.3 : p.doing === 'hidden' ? 0.6 : 1 })
    const it = S.beast.chase ? 'chasing someone' : { Asleep: 'asleep', Front: 'hunting', Away: 'keeping away' }[S.beast.stage]
    status.textContent = S.over ? `${ENDS[S.over]} after ${clock(S.time)}: ${S.restored} of ${S.art.length} restored, ${money(S.paid)} each, caught ${times(S.caught)}.` : `${clock(S.time)} · monster ${it} · caught ${times(S.caught)}${S.leaving ? ' · heading home' : ''}`
  }
  function restart() {
    if (!place) return
    night = createNight(place, rules, numbers, seed)
    seen = 0
    owed = 0
    if (shown) { drawMap(); draw() }
  }
  function setPlaying(on) {
    playing = on
    play.textContent = on ? 'Pause' : night.state.time && !night.state.over ? 'Go on' : 'Play the night'
    if (on) { last = performance.now(); requestAnimationFrame(frame) }
  }
  let seen = 0 // the last event a token was sent for
  function frame(now) {
    for (const f of [...flying]) {
      const share = (now - f.at) / 600
      if (share >= 1) { f.dot.remove(); flying.splice(flying.indexOf(f), 1); continue }
      const p = f.path.getPointAtLength(f.long * Math.max(0, share))
      f.dot.setAttribute('cx', p.x); f.dot.setAttribute('cy', p.y)
    }
    if (playing && shown) {
      owed += Math.min(0.1, (now - last) / 1000) * speed
      while (owed >= STEP && !night.state.over) { night.step(STEP); owed -= STEP }
      const S = night.state
      for (const e of S.log) if (e.time > seen) {
        if (e.kind === 'easel') send('easel', STAGE.webbed)
        else if (e.kind === 'clean') send('clean', STAGE.clean)
        else if (e.kind === 'restored') { send('restored', STAGE.restored); send('fee', STAGE.restored) }
        else if (e.kind === 'seen') { send('sees', RED); send('seen') }
        else if (e.kind === 'caught') { send('grab', RED); if (e.fine) send('lose', RED) }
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
    if (playing && shown || flying.length) requestAnimationFrame(frame)
  }

  // ---------------------------------------------------------------- Hundreds of nights
  const many = html(box, 'div', { className: 'nightbar' })
  const run = html(many, 'button', { textContent: `Play ${NIGHTS} nights with each plan`, onclick: () => hands.length ? stop('Stopped.') : runAll() })
  const told = html(many, 'span', { role: 'status' })
  const report = html(box, 'div', { className: 'report' })
  const stale = () => { if (results && !hands.length) told.textContent = 'The rules have changed since: play them again to compare.' }
  const HANDS = Math.max(1, Math.min(4, (navigator.hardwareConcurrency || 4) - 2))
  let hands = []
  function stop(text = '') {
    for (const w of hands) w.terminate()
    hands = []
    run.textContent = `Play ${NIGHTS} nights with each plan`
    told.textContent = text
  }
  function runAll() {
    const these = { ...rules }, found = Object.fromEntries(Object.keys(PLANS).map(p => [p, []])), museum = museumFor(level, PROPS), all = NIGHTS * Object.keys(PLANS).length
    let done = 0
    run.textContent = 'Stop'
    told.textContent = '0%'
    hands = Array.from({ length: HANDS }, (_, h) => {
      const w = new Worker('/night.mjs', { type: 'module' })
      w.onerror = e => { e.preventDefault(); console.error(e.message); stop("Couldn't play them. Reload the page and try again.") }
      w.onmessage = ({ data: { plan, seed, result } }) => {
        found[plan][seed - 1000] = result
        told.textContent = `${Math.round(++done / all * 100)}%`
        if (done < all) return
        stop()
        before = results
        results = { rules: these, found }
        show()
      }
      w.postMessage({ museum, numbers, jobs: Array.from({ length: NIGHTS }, (_, k) => k).filter(k => k % HANDS === h).flatMap(k => Object.keys(PLANS).map(plan => [plan, these, 1000 + k])) })
      return w
    })
  }
  const CHANGED = r => [...RULES.filter(({ from }) => from !== 'choice'), { key: 'crew', name: 'Players' }, { key: 'target', name: 'Target' }, { key: 'preset', name: 'Monster' }].filter(({ key }) => before.rules[key] !== r[key])
  function show() {
    report.replaceChildren()
    const { found, rules: r } = results, plans = Object.keys(PLANS), take = (list, of) => middleOf(list.map(of))
    // Which plan pays best, night by night with the same seeds.
    const wins = Object.fromEntries(plans.map(p => [p, 0]))
    for (let k = 0; k < NIGHTS; k++) wins[plans.reduce((a, b) => found[b][k].paid > found[a][k].paid ? b : a)]++
    const [best] = [...plans].sort((a, b) => wins[b] - wins[a]), share = wins[best] / NIGHTS
    html(report, 'p', { className: 'verdict', textContent: `${PLANS[best].name} pays best in ${Math.round(share * 100)}% of nights. ${share > 0.8 ? 'One plan nearly always wins, so there is little to decide.' : share > 0.55 ? 'It is ahead, but not always.' : 'No plan clearly wins: there is a real choice.'}` })
    if (before) { const what = CHANGED(r).map(({ key, name, unit }) => `${name}: ${before.rules[key]} to ${r[key]}${unit === '%' ? '%' : ''}`); html(report, 'p', { textContent: what.length ? `Changed since the last run: ${what.join('; ')}. The last run is in brackets.` : 'The same rules as the last run.' }) }
    const table = html(html(report, 'div', { className: 'wide' }), 'table'), head = html(html(table, 'thead'), 'tr')
    html(head, 'th', { textContent: 'A typical night', scope: 'col' })
    for (const p of plans) { const th = html(head, 'th', { scope: 'col' }); html(th, 'i', { style: `background:${COLOR[p]}` }); th.append(PLANS[p].name) }
    const body = html(table, 'tbody')
    const row = (name, of, say) => { const tr = html(body, 'tr'); html(tr, 'th', { textContent: name, scope: 'row' }); for (const p of plans) { const td = html(tr, 'td', { textContent: say(of(found[p])) }); if (before) html(td, 'small', { textContent: ` (${say(of(before.found[p]))})` }) } }
    row('Length', l => take(l, r => r.minutes), v => `${whole(v)} min`)
    row(`Restored, of ${found.greedy[0].total}`, l => take(l, r => r.restored), whole)
    row('Each takes home', l => take(l, r => r.paid), money)
    row('...for every minute', l => take(l, r => r.paid / r.minutes), money)
    row('Caught, the whole crew', l => take(l, r => r.caught), times)
    row('Seen, then got away', l => l.reduce((a, r) => a + r.escaped, 0) / Math.max(1, l.reduce((a, r) => a + r.chases, 0)), v => `${Math.round(v * 100)}%`)
    row('Time running, hiding or out', l => take(l, r => ((r.busy.hiding || 0) + (r.busy.out || 0)) / r.minutes), v => `${Math.round(v * 100)}%`)
    row('How it ends', l => Object.entries(l.reduce((o, r) => ({ ...o, [r.over]: (o[r.over] || 0) + 1 }), {})).sort((a, b) => b[1] - a[1]).map(([k, n]) => `${ENDS[k]} ${Math.round(n / l.length * 100)}%`).join(', '), v => v)
    linesChart(plans, found)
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
  function linesChart(plans, found) {
    // The middle night at every minute; a night that is over keeps what it had.
    const long = Math.max(...plans.flatMap(p => found[p].map(r => r.history.length))), rows = Object.fromEntries(plans.map(p => [p, Array.from({ length: long }, (_, m) => middleOf(found[p].map(r => r.history[m] ?? r.restored)))]))
    const most = Math.max(1, ...Object.values(rows).flat()), { g, tip, move } = chart('Paintings restored, minute by minute', 230, plans), X = m => 44 + m / Math.max(1, long - 1) * 500, Y = v => 196 - v / most * 170
    for (const v of ticks(most)) { svg(g, 'path', { d: `M44 ${Y(v)}H544`, stroke: '#ddd6c9' }); words(g, 38, Y(v) + 4, whole(v), { 'text-anchor': 'end' }) }
    for (const m of ticks(long - 1)) if (Number.isInteger(m)) words(g, X(m), 214, `${m} min`, { 'text-anchor': 'middle' })
    const ends = plans.map(p => ({ p, v: rows[p].at(-1) })).sort((a, b) => b.v - a.v)
    let low = -Infinity
    for (const { p, v } of ends) { const y = low = Math.max(Y(v) + 4, low + 14); words(g, 556, y, `${PLANS[p].name} ${whole(v)}`, { fill: INK }) }
    for (const p of plans) { svg(g, 'path', { d: rows[p].map((v, m) => `${m ? 'L' : 'M'}${X(m)} ${Y(v)}`).join(''), fill: 'none', stroke: COLOR[p], 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' }); svg(g, 'circle', { cx: X(long - 1), cy: Y(rows[p].at(-1)), r: 4, fill: COLOR[p], stroke: '#f7f4ee', 'stroke-width': 2 }) }
    const hair = svg(g, 'path', { stroke: SOFT, visibility: 'hidden' })
    g.onpointermove = e => { const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(g.getScreenCTM().inverse()), m = Math.max(0, Math.min(long - 1, Math.round((p.x - 44) / 500 * (long - 1)))); hair.setAttribute('d', `M${X(m)} 20V196`); hair.setAttribute('visibility', 'visible'); move(e, plans.map(q => [COLOR[q], whole(rows[q][m]), PLANS[q].name]), `Minute ${m}`) }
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

  return {
    level(L) {
      stop()
      level = L
      T = L.tile
      place = placeOf(L, PROPS)
      results = before = undefined
      report.replaceChildren()
      sources_.textContent = `${place.art.length} paintings, ${place.easels.length} easels and ${place.hides.length} hiding places in this museum. Easels stand as many to a room as the game would put there. Fees, speeds and the monster's timing are read from the game's settings; how often it sees and catches people was counted in Hunt.`
      inputs.target.input.max = Math.max(1, place.art.length)
      restart()
      if (playing) setPlaying(false)
    },
    on(yes) { shown = yes; if (!yes) { if (playing) setPlaying(false); layer?.remove() } else if (place) { drawMap(); draw() } },
    get night() { return night }, rules, runAll, results: () => results,
  }
}
