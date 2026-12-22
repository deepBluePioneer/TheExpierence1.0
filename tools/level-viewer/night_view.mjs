// The night simulator in the page: the map with everyone on it, the night as a Machinations diagram, its rules, and
// what hundreds of nights come to. The night itself is night.mjs.
//   const view = await createNightView({ map, box, panel, legend }, PROPS)   view.on(true)   view.level(L)
import { ENDS, FROM, PLANS, RESPAWNS, RULES, STEP, createNight, defaults, middleOf, museumFor, numbersOf, placeOf, spread } from './night.mjs'

const NS = 'http://www.w3.org/2000/svg'
const svg = (parent, tag, attrs = {}, text) => { const el = document.createElementNS(NS, tag); for (const k in attrs) el.setAttribute(k, attrs[k]); if (text !== undefined) el.textContent = text; return parent.appendChild(el) }
const html = (parent, tag, props = {}) => parent.appendChild(Object.assign(document.createElement(tag), props))
const money = v => `$${Math.round(v).toLocaleString('en-US')}`, whole = v => Math.round(v).toLocaleString('en-US')
const times = v => Math.round(v) === 1 ? 'once' : `${whole(v)} times`
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`
const COLOR = { greedy: '#257de0', careful: '#f47230', target: '#00b894' } // the plans', always
const STAGE = { webbed: '#8d877b', wiping: '#f2a600', clean: '#257de0', restored: '#008a17' }, INK = '#2b2a28', SOFT = '#55524c', RED = '#c9372c'
const SPEEDS = [1, 5, 20, 60, 200], NIGHTS = 200

// The small symbols on the map, drawn the same in its legend.
const MARKS = {
  hide: (g, x, y) => svg(g, 'rect', { x: x - 0.45, y: y - 0.45, width: 0.9, height: 0.9, fill: '#6a4ce2', stroke: '#fff', 'stroke-width': 0.15 }),
  easel: (g, x, y) => svg(g, 'path', { d: `M${x - 0.6} ${y + 0.5}h1.2l-.6 -1.2z`, fill: STAGE.wiping, stroke: '#fff', 'stroke-width': 0.15 }),
}

export async function createNightView({ map, box, panel, legend }, PROPS) {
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
    const say = () => { out.textContent = !rules[r.key] && r.zero || `${rules[r.key]}${r.unit ? (r.unit === '%' ? '%' : ` ${r.unit}`) : ''}` }
    input.oninput = () => { rules[r.key] = +input.value; say(); if (r.key === 'crew') restart(); stale(); draw() }
    inputs[r.key] = { input, say }
    say()
    said.title = { guess: 'A guess about people, not from the game', new: 'Not in the game yet' }[r.from] || ''
  }
  for (const r of RULES.filter(r => r.from === 'choice')) slider(r)
  const comeBack = choose('Caught players come back in', Object.entries(RESPAWNS), 'respawn')
  html(panel, 'p', { textContent: 'A room that player has been in, never the one with the monster in it.' })
  html(panel, 'h2', { textContent: 'Monster' })
  choose('How hard it hunts', Object.keys(numbers.presets).map(k => [k, k]), 'preset')
  html(panel, 'h2', { textContent: 'Rules to try' })
  html(panel, 'p', { textContent: "Not in the game yet. At 0 it's the game as it is now." })
  for (const r of RULES.filter(r => r.from === 'new')) slider(r)
  html(panel, 'h2', { textContent: 'Guesses about players' })
  for (const r of RULES.filter(r => r.from === 'guess')) slider(r)
  html(panel, 'button', { textContent: 'Back to the game as it is', onclick: () => {
    Object.assign(rules, defaults(), { plan: rules.plan, preset: rules.preset, crew: rules.crew, respawn: 'elevator' })
    comeBack.value = rules.respawn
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
  const drawn = html(box, 'div', { className: 'explained' })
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
  pool('hiding', 200, 320, 'Running, hiding')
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
      ['Player', person(), () => 'One of the crew, by number. Goes a bit pale while in a hiding place, and very pale after being caught.'],
      ['Hearts', g => { svg(g, 'text', { y: 0.7, 'text-anchor': 'middle' }, '♥').style.cssText = `font-size:2.2px;fill:${RED}` }, () => rules.lives ? 'Lives that player has left. Each catch costs one; with none left, they don\'t come back.' : 'Lives a player has left. Hidden now, as there is no limit: set "Lives each" to use them.'],
      ['Monster', disc(RED, 1), () => 'The ball monster. Solid while it hunts, pale while it sleeps or keeps away.'],
      ['Flickering lights', g => svg(g, 'circle', { r: 1.1, fill: RED, 'fill-opacity': 0.12, stroke: RED, 'stroke-width': 0.15, 'stroke-dasharray': '.4 .3' }), () => `Lights flicker inside this ring, ${game.flicker} studs around the monster. A careful player hides when it reaches them.`],
      ['Webbed painting', disc(STAGE.webbed), () => 'Still covered in web: on its wall, being carried to an easel, or dropped where someone was chased.'],
      ['Painting on an easel', disc(STAGE.wiping), () => 'Its web is being wiped off now. If the player runs, it has to be started again.'],
      ['Clean painting', disc(STAGE.clean), () => 'Wiped, and on its way back to its own spot on the wall. It pays nothing until it hangs there.'],
      ['Restored painting', disc(STAGE.restored), () => 'Clean and back on its wall. Its fee is earned, and it stays that way for the night.'],
      ['Easel', g => MARKS.easel(g, 0, 0).setAttribute('transform', 'scale(1.6)'), () => 'Where webs are wiped off, one painting at a time. Rooms get 1 for every 25 paintings, up to 3. The exact spots are my guess.'],
      ['Hiding place', g => MARKS.hide(g, 0, 0).setAttribute('transform', 'scale(1.7)'), () => 'Holds one player. People run for the nearest one they can reach before the monster. It can still find them inside.'],
      ['Grey room', g => svg(g, 'rect', { x: -1, y: -1, width: 2, height: 2, fill: '#a5a19a', stroke: '#2f2d2a', 'stroke-width': 0.2 }), () => `Nobody has been here yet tonight. It gets its colour when the first player walks in.${rules.respawn === 'known' ? ' Each player only comes back in rooms they have been in themselves.' : ''}`],
      ['Doorway', g => svg(g, 'path', { d: 'M-1.2 0H1.2', stroke: '#2e8b57', 'stroke-width': 0.5, 'stroke-dasharray': '.6 .2' }), () => 'An opening between two spaces. Everyone, the monster too, goes from doorway to doorway.'],
      ['Stairs', g => svg(g, 'path', { d: 'M-1.2 0H1.1M.4 -.7L1.1 0L.4 .7', fill: 'none', stroke: '#b3402a', 'stroke-width': 0.25 }), () => 'The arrow points up. Stairs don\'t slow anyone down here.'],
    ])

    const box_ = html(box, 'div', { className: 'legendbox' })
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
        ['Running, hiding', pool(INK), () => `Players the monster is after, or who are lying low. They come out about 10 seconds after it loses them.`, 150, 292, 100, 76],
        ['Caught', pool(INK), () => `Players who were just caught. They come back after 5 seconds, if they have a life left, ${rules.respawn === 'known' ? "in a room they have been in before and the monster isn't in. If there is none, they wait until it leaves" : 'in the elevator'}.`, 322, 292, 56, 76],
        ['Out', shape(DRAINS, RED), () => rules.lives ? `Players who have used all ${rules.lives} of their lives. They don't come back tonight, and the night ends if everyone is here.` : 'Players with no lives left. Nobody ends up here now, as there is no limit: set "Lives each" to use it.', 402, 300, 46, 66],
        ['In the elevator', pool(INK), () => 'Players ready to go home. The night ends when everyone who is still in has come aboard.', 10, 143, 104, 76],
      ],
      'The monster': [
        ['Hunting', pool(RED), () => `It walks the museum, listens for steps, and chases whoever it sees. After ${c().HintAfter} seconds without a trace it gets a vague hint where to look.`, 615, 292, 70, 76],
        ['Monster away', pool(RED), () => `It keeps its distance for ${c().AwayMin} to ${c().AwayMax} seconds: after a catch, after ${c().Scares} chases, when menace is full, or once it has hunted for ${c().SweepMin} to ${c().SweepMax} seconds. It also sleeps here until ${game.wake} seconds into the night.`, 455, 292, 90, 76],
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

  const flying = [], still = matchMedia('(prefers-reduced-motion: reduce)').matches
  function send(name, color = INK) {
    if (still || speed > 60 || flying.length > 30) return
    flying.push({ path: paths[name], long: paths[name].getTotalLength(), at: performance.now(), dot: svg(tokens, 'circle', { cx: -20, r: 4.5, fill: color, stroke: '#fff', 'stroke-width': 1.5 }) })
  }

  // ---------------------------------------------------------------- The map
  let layer, floors = [], dots = [], people = [], beast, flicker
  function drawMap() {
    layer?.remove()
    layer = svg(map, 'g', { class: 'nightmap' })
    floors = [...map.querySelectorAll('.space')].map(el => ({ el, space: place.names.indexOf(el.dataset.name) }))
    const S = night.state, big = Math.max(1, map.viewBox.baseVal.width / 110), at = p => ({ cx: p[0] / T, cy: p[1] / T })
    for (const h of place.hides) MARKS.hide(layer, h.at[0] / T, h.at[1] / T)
    for (const e of place.easels) MARKS.easel(layer, e.at[0] / T, e.at[1] / T)
    dots = S.art.map(a => ({ stage: '', el: svg(layer, 'circle', { ...at(a.home.at), r: 0.45, stroke: '#fff', 'stroke-width': 0.12 }) }))
    flicker = svg(layer, 'circle', { r: numbers.game.flicker / T, fill: RED, 'fill-opacity': 0.07, stroke: RED, 'stroke-width': 0.15, 'stroke-dasharray': '.6 .6' })
    beast = svg(layer, 'circle', { r: 1.7 * big, fill: RED, stroke: '#fff', 'stroke-width': 0.3 })
    people = S.crew.map((_, k) => { const g = svg(svg(layer, 'g'), 'g', { transform: `scale(${big})` }); svg(g, 'circle', { r: 1.3, fill: INK, stroke: '#fff', 'stroke-width': 0.3 }); svg(g, 'text', { y: 0.55, 'text-anchor': 'middle' }, k + 1).style.cssText = 'font-size:1.6px;fill:#fff;font-weight:700'; svg(g, 'text', { y: 3.2, 'text-anchor': 'middle', class: 'lives' }).style.cssText = `font-size:1.8px;fill:${RED};font-weight:700`; return g.parentNode })
  }

  // ---------------------------------------------------------------- Now
  const DOING = { working: ['fetch', 'lift', 'carry', 'wipe', 'hang', 'pick', 'idle', 'leave'], hiding: ['flee', 'hidden'], caught: ['out'], gone: ['gone'], aboard: ['aboard'] }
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
    beast.setAttribute('fill-opacity', S.beast.stage === 'Front' ? 1 : 0.45)
    S.crew.forEach((p, k) => { people[k].querySelector('.lives').textContent = rules.lives ? '♥'.repeat(Math.max(0, rules.lives - p.caught)) : ''; people[k].setAttribute('transform', `translate(${p.at[0] / T} ${p.at[1] / T})`); people[k].style.opacity = p.doing === 'gone' || p.doing === 'out' ? 0.3 : p.doing === 'hidden' ? 0.6 : 1 })
    const it = S.beast.chase ? 'chasing someone' : { Asleep: 'asleep', Front: 'hunting', Away: 'keeping away' }[S.beast.stage]
    status.textContent = S.over ? `${ENDS[S.over]} after ${clock(S.time)}: ${S.restored} of ${S.art.length} restored, ${money(S.paid)} each, caught ${times(S.caught)}.` : `${clock(S.time)} · monster ${it} · caught ${times(S.caught)}${rules.lives ? ` · lives left ${S.crew.map(p => Math.max(0, rules.lives - p.caught)).join(', ')}` : ''}${S.leaving ? ' · heading home' : ''}`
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
    if (playing && shown || flying.length) requestAnimationFrame(frame)
  }

  // ---------------------------------------------------------------- Hundreds of nights
  const many = html(box, 'div', { className: 'nightbar' })
  const run = html(many, 'button', { textContent: `Play ${NIGHTS} nights with each plan`, onclick: () => hands.length ? stop('Stopped.') : runAll() })
  const told = html(many, 'span', { role: 'status' })
  const report = html(box, 'div', { className: 'report' })
  const explain = legends()
  const stale = () => { explain(); if (results && !hands.length) told.textContent = 'The rules have changed since: play them again to compare.' }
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
    row(`Restored, of ${found.greedy[0].total}`, l => take(l, r => r.restored), whole)
    row('Each takes home', l => take(l, r => r.paid), money)
    row('...for every minute', l => take(l, r => r.paid / r.minutes), money)
    row('Caught, the whole crew', l => take(l, r => r.caught), times)
    row('...within 30 s of coming back', l => take(l, r => r.again), times)
    if (r.lives || before?.rules.lives) row('Out of lives, of the crew', l => l.reduce((a, r) => a + r.out, 0) / l.length, v => v.toFixed(1))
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
