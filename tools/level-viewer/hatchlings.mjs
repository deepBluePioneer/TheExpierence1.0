// The Hatchlings in the 3D view, as the game has them: the swarm of small mechanical spiders that pours out of the
// Hatchery's eggs. What they do is SwarmMind.lua (the game's server), how they look doing it HatchlingPose.lua and
// Machines/SpiderFigure.lua, and their numbers HatchlingConfig.lua, all run here. They hunt whoever walks inside, or
// the players of a night that is being watched, over floors, walls and ceilings through the whole museum. The
// flamethrower kills them and a locked door stops them. On a face they crawl about and spin a web over it, until they are
// shaken off (the mouse, as the bar asks) or whoever it is is wrapped in it and stuck for a while (WebStruggle.lua).
//
//   const hatchlings = await createHatchlings(scene, eggs, mapOf)    eggs: eggs.mjs, whose world and slider panel they
//                                                             share; mapOf: createHatchery's (hatchery.mjs)
//   hatchlings.frame(dt, L, people, shut, eye, through) -> whether any moves      L: a layout with .eggs, or none; people, shut:
//                                                             hatchery.step's; eye: [x, y, z], from where it is seen;
//                                                             through: { at, look, up } if that is through somebody's eyes
//   hatchlings.show(hatchery)                                 shows this one (hatchery.mjs: the night simulator's), which
//                                                             someone else steps, eggs and all; undefined: its own again
//   hatchlings.hatchery                                       the one that is shown
//   hatchlings.counts                                         [whole, simple, plainest]: how many were last drawn so
//   hatchlings.config                                         its numbers, as the sliders have them
//   hatchlings.stuck                                          whether whoever walks inside is wrapped in web
import * as THREE from '/vendor/three/three.module.js'
import { R, table } from '/luau.mjs'
import { createRoblox } from '/roblox.mjs'
import { HATCHERY_FILES, HEAD, createHatchery } from '/hatchery.mjs'
import { createDress } from '/figure_view.mjs'

const SLOW = 0.1 // seconds a frame counts for, at most
const NONE = []
const EASE = 8, WRAPS = 0.45, FAR = 60, SWING = 0.02, BALL = 2.1 // as FaceWebController has them
const FACE_STYLE = `
  .faceweb, .facebar { position: absolute; inset: 0; pointer-events: none; }
  .faceweb { width: 100%; height: 100%; }
  .faceweb[hidden], .facebar[hidden], .facebar [hidden] { display: none; }
  .facebar { transform-origin: 0 0; color: #ece4d2; font: 18px 'EB Garamond', Garamond, Georgia, serif; }
  .facebar .bar { position: absolute; left: 50%; top: 44%; width: 400px; height: 20px; transform: translate(-50%, -50%); background: #0e0c0abf; outline: 1.5px solid #d6b262; }
  .facebar .bar.up { transform: translate(-50%, -50%) rotate(-90deg); width: 280px; }
  .facebar .bar i { position: absolute; top: 50%; width: 16px; height: 16px; transform: translate(-50%, -50%) rotate(45deg); background: #0e0c0a; border: 1.5px solid #d6b262; box-sizing: border-box; }
  .facebar .bar i.lit { width: 30px; height: 30px; background: #d6b262; }
  .facebar .bar b { position: absolute; top: 50%; font: 46px 'Bodoni 72', 'Bodoni MT', Didot, serif; color: #a89e8a; transform: translate(-50%, -56%); }
  .facebar .bar b.lit { color: #d6b262; }
  .facebar .bar u { position: absolute; top: 50%; width: 10px; height: 38px; transform: translate(-50%, -50%); background: #ece4d2; outline: 1px solid #0e0c0a; }
  .facebar .panel { position: absolute; left: 50%; bottom: 96px; width: min(440px, 100% - 24px); height: 124px; box-sizing: border-box; padding: 8px 20px; transform: translateX(-50%); background: #0e0c0abf; outline: 1px solid #d6b262b3; text-align: center; }
  .facebar.glass .panel { bottom: auto; top: 44px; } /* the helmet has its instruments below */
  .facebar strong { display: block; font: 28px/30px 'Bodoni 72', 'Bodoni MT', Didot, serif; color: #d6b262; }
  .facebar .pips { display: flex; gap: 12px; justify-content: center; align-items: center; height: 24px; margin-top: 4px; }
  .facebar .pips s { width: 11px; height: 11px; transform: rotate(45deg); outline: 1px solid #d6b262; }
  .facebar .pips s.done { background: #d6b262; }
  .facebar .says { display: flex; justify-content: space-between; font-style: italic; margin: 2px 0 6px; }
  .facebar .meter { height: 10px; background: #0e0c0a; outline: 1px solid #a89e8a; }
  .facebar .meter div { height: 100%; }`
const OWN_EYES = 2.5 // studs from your eyes within which one that holds on to a face has yours

export async function createHatchlings(scene, eggs, mapOf) {
  const sources = Object.fromEntries(await Promise.all(HATCHERY_FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const file = shared(), own = createHatchery(file, mapOf), { config } = own, defaults = shared()('HatchlingConfig'), pose = file('HatchlingPose')
  const fill = pose.get('Fill'), placed = pose.get('Place'), partsOf = pose.get('Parts'), cover = pose.get('Cover'), round = pose.get('Round'), detailOf = pose.get('Detail')
  eggs.panel.add('Hatchlings', 'HatchlingConfig', config, defaults, 'hatchlings2', false)
  eggs.panel.tick('Smooth spiders', config.get('Skin'), 'Smooth')

  const struggle = file('WebStruggle'), veil = file('WebVeil'), face = createFace(scene, eggs.world, struggle, veil, config)
  const input = table(Array(R.first(pose.get('Inputs')())).fill(0)), place = table(Array(12).fill(0))
  const scale = pose.get('Scale'), defs = pose.get('Defs').arr
  const bodies = [1, 2, 3].map(detail => ({ dress: undefined, fine: R.first(pose.get('Skin')(detail, config)), def: defs[detail - 1], parts: undefined, count: 0 })) // one for each detail, made as it is needed, and again as it must hold more
  let layout, hatchery = own, dressed, still = false
  own.eggConfig = eggs.config // the sliders'

  function level(L) {
    layout = L
    if (hatchery === own) own.level(L)
  }
  function put(detail, spider, slot, damage, eye, through) {
    const body = bodies[detail - 1], count = hatchery.spiders.length
    fill(spider.get('Phase'), spider.get('Since'), spider.get('Moving'), hatchery.clock, spider.get('Id'), input)
    const at = hatchery.look(spider), mine = through && spider.get('Phase') === 'Hold' && Math.hypot(...through.at.map((v, k) => v - at[k])) < OWN_EYES
    const since = spider.get('Since'), id = spider.get('Id')
    let grown = 1, stands = at
    if (mine) { stands = R.all(cover(...through.at, ...through.look, ...through.up, since, config, hatchery.clock, id)); grown = stands.pop(); face.spiders.push(stands.slice(0, 3)) }
    else if (spider.get('Phase') === 'Hold') { const cling = config.get('Cling'); stands = R.all(round(...[0, 1, 2].map(k => at[k] - at[k + 3] * cling), ...at.slice(3, 6), since, config, hatchery.clock, id)) }
    placed(...stands, place)
    const size = spider.get('Size') * grown, parts = damage => (body.parts = R.first(partsOf(detail, input, place, size, damage, body.parts)))
    body.dress ??= createDress(eggs.world, name => file(`Machines/${name}`), body.def, body.fine)
    if (slot >= body.dress.count) body.dress.fit(Math.max(24, Math.ceil(count * 1.25)), parts(0)) // the ones drawn already this frame are drawn once more, next frame
    body.dress.put(slot, parts, input, place, R.first(scale(size)), config.get('Skin').get('Smooth'), damage, eye)
  }

  return {
    config, defaults, pose,
    get hatchery() { return hatchery },
    get stuck() { return hatchery.web?.get('Phase') === 'Wrapped' },
    get counts() { return bodies.map(b => b.count) },
    show(other) {
      hatchery = other || own
      if (other) Object.assign(other, { config, eggConfig: eggs.config }) // the sliders'
      layout = null
    },
    frame(dt, L, people = NONE, shut = NONE, eye = [0, 0, 0], through) {
      if (L !== layout) level(L)
      if (hatchery === own) own.step(Math.min(dt, SLOW), people, shut)
      if (dressed !== hatchery.eggs) { dressed = hatchery.eggs; eggs.ruled.clear(); for (const { n, state } of dressed) eggs.ruled.set(n, state) } // drawn as it has them (eggs.mjs)
      const all = hatchery.spiders, damage = Math.floor(config.get('Damage')), glow = config.get('Eye').arr
      face.spiders = []
      if (!all.length && still) return face.frame(dt, hatchery, through)
      const far = all.map(s => ({ s, far: Math.hypot(s.get('X') - eye[0], s.get('Y') - eye[1], s.get('Z') - eye[2]) })).sort((a, b) => a.far - b.far)
      for (const body of bodies) body.count = 0
      far.forEach(({ s, far }, k) => { const detail = R.first(detailOf(k + 1, far, config)); put(detail, s, bodies[detail - 1].count++, damage, glow, through) })
      for (const { dress, count } of bodies) if (dress) { dress.only(count); dress.done() }
      still = !all.length
      face.frame(dt, hatchery, through)
      return true
    },
  }
}

// The web over your eyes, the bar to shake it off with, and the silk round others' heads: FaceWebController and FaceWeb.
function createFace(scene, world, struggle, veil, config) {
  const { root, cam } = scene, view = root.querySelector('canvas'), el = (tag, props = {}, ...kids) => { const e = Object.assign(document.createElement(tag), props); e.append(...kids); return e }
  const sheet = el('canvas', { className: 'faceweb', hidden: true }), pen = sheet.getContext('2d')
  const ends = [1, -1].map(end => ({ end, at: el('i'), arrow: el('b', { textContent: end > 0 ? '\u203a' : '\u2039' }) })), mark = el('u'), bar = el('div', { className: 'bar' }, ...ends.flatMap(e => [e.at, e.arrow]), mark)
  const title = el('strong'), pips = el('div', { className: 'pips' }), left = el('span'), much = el('span'), fill = el('div')
  const hud = el('div', { className: 'facebar', hidden: true }, bar, el('div', { className: 'panel' }, title, pips, el('div', { className: 'says' }, left, much), el('div', { className: 'meter' }, fill)))
  for (const { end, at, arrow } of ends) { at.style.left = `${50 + end * 50}%`; arrow.style.left = `calc(${50 + end * 50}% + ${end * 40}px)` }
  document.head.append(el('style', { textContent: FACE_STYLE }))
  view.after(sheet)
  root.append(hud)
  const strandList = R.first(veil.get('Make')(7)), strands = strandList.arr.map(s => Object.fromEntries(['X0', 'Y0', 'X1', 'Y1', 'Thick', 'Alpha', 'From', 'To', 'Band'].map(k => [k, s.get(k)])))
  const tone = name => veil.get('Colors').get(name).arr, silk = tone('Silk'), thread = tone('Thread'), head = R.first(struggle.get('Head')()), balls = []
  let share = 0, wrap = 0, was, swung = [0, 0]
  const paint = (color, alpha) => `rgb(${color.join(' ')} / ${alpha})`
  function draw(on, web) {
    sheet.hidden = !on
    if (!on) { scene.player?.helmet?.web([], 0, 0); return }
    const w = view.clientWidth, h = view.clientHeight, ratio = devicePixelRatio || 1
    if (sheet.width !== Math.round(w * ratio) || sheet.height !== Math.round(h * ratio)) { sheet.width = Math.round(w * ratio); sheet.height = Math.round(h * ratio) }
    pen.setTransform(1, 0, 0, 1, 0, 0)
    pen.clearRect(0, 0, sheet.width, sheet.height)
    const line = (x0, y0, x1, y1, thick, color) => { pen.lineWidth = thick; pen.strokeStyle = color; pen.beginPath(); pen.moveTo(x0, y0); pen.lineTo(x1, y1); pen.stroke() }
    const film = R.first(veil.get('Film')(share, wrap)), glass = scene.player?.helmet, onGlass = !!glass?.on
    if (onGlass) glass.web(strandList.arr, share, film)
    else { pen.fillStyle = paint(silk, film); pen.fillRect(0, 0, sheet.width, sheet.height) }
    hud.classList.toggle('glass', onGlass)
    const nudge = onGlass ? glass.hang : swung
    pen.setTransform(sheet.height, 0, 0, sheet.height, sheet.width / 2 + nudge[0] * sheet.height, sheet.height / 2 + nudge[1] * sheet.height)
    if (!onGlass) for (const s of strands) {
      if (s.From >= share) break
      const part = Math.min(1, (share - s.From) / (s.To - s.From)) // WebVeil.Part
      line(s.X0, s.Y0, s.X0 + (s.X1 - s.X0) * part, s.Y0 + (s.Y1 - s.Y0) * part, s.Thick, paint(s.Band ? silk : thread, s.Alpha))
    }
    const tips = made.spiders.length && web !== 'Wrapped' ? R.first(veil.get('Tips')(strandList, share)).arr : []
    if (tips.length) made.spiders.forEach(([x, y], k) => { const n = k % (tips.length / 2) * 2; line(x - nudge[0], y - nudge[1], tips[n], tips[n + 1], 0.003, paint(thread, onGlass ? 0.28 : 0.9)) })
  }
  const made = {
    spiders: [],
    // -> whether there is anything to go on drawing
    frame(dt, hatchery, own) {
      const web = own ? hatchery.web : undefined, phase = web?.get('Phase'), stuck = phase === 'Wrapped', on = phase === 'On'
      const now = [cam.yaw, cam.pitch], turn = was ? [(now[0] - was[0]), was[1] - now[1]].map(v => v * 180 / Math.PI) : [0, 0]
      was = now
      if (turn.some(v => Math.abs(v) > FAR)) turn.fill(0)
      if (on && R.first(struggle.get('Turn')(head, config, web.get('Ask'), ...turn))) hatchery.shake(web.get('Ask'))
      const want = web?.get('Web') || 0
      share += (want - share) * (1 - Math.exp(-EASE * dt))
      if (Math.abs(want - share) < 0.002) share = want
      wrap = Math.max(0, Math.min(1, wrap + (stuck ? dt : -dt) / WRAPS))
      const ease = 1 - Math.exp(-18 * dt), hang = v => Math.max(-8, Math.min(8, v)) / 8 * SWING
      swung = [swung[0] + (hang(-turn[0]) - swung[0]) * ease, swung[1] + (hang(turn[1]) - swung[1]) * ease]
      made.spiders = own ? made.spiders.map(at => { const p = scene.onScreen(at); return p && [p[0], p[1]] }).filter(Boolean) : []
      draw(!!own && (share > 0 || wrap > 0 || on), phase)
      const still_on = on && web.get('Phase') === 'On' // the last shake may have freed them
      hud.hidden = !(still_on || stuck)
      if (!hud.hidden) {
        const fit = Math.max(0.4, Math.min(1.8, view.clientHeight / 760)) // it is laid out for a view this high (FaceWeb)
        Object.assign(hud.style, { width: `${100 / fit}%`, height: `${100 / fit}%`, transform: `scale(${fit})` })
        const ask = web.get('Ask'), sideways = R.first(struggle.get('Sideways')(ask)), need = config.get('ShakeHits'), many = web.get('On')
        bar.hidden = stuck
        bar.classList.toggle('up', !sideways)
        const same = head.get('Ask') === ask, end = same ? head.get('End') : 1
        mark.style.left = `${50 + (same ? head.get('Mark') : 0) * 50}%`
        for (const e of ends) for (const part of [e.at, e.arrow]) part.classList.toggle('lit', e.end === end)
        title.textContent = stuck ? 'Wrapped in web' : sideways ? 'Shake left and right' : 'Shake up and down'
        pips.style.visibility = stuck ? 'hidden' : ''
        if (pips.childElementCount !== need) pips.replaceChildren(...Array.from({ length: need }, () => el('s')))
        ;[...pips.children].forEach((pip, k) => pip.classList.toggle('done', k < web.get('Hits')))
        left.textContent = stuck ? 'You are stuck until it tears' : many === 1 ? '1 spider on your face' : `${many} spiders on your face`
        much.textContent = stuck ? '' : `web ${Math.round(want * 100)}%`
        fill.style.width = `${100 * (stuck ? Math.max(0, 1 - web.get('Since') / config.get('WrapFor')) : want)}%`
        fill.style.background = stuck || want > 0.65 ? '#c43e2c' : '#ece4d2'
      }
      const others = hatchery.webs().filter(w => !w.me || !own)
      others.forEach(({ at, web }, k) => {
        const ball = balls[k] ??= (() => { const b = new THREE.Mesh(new THREE.SphereGeometry(BALL / 2, 20, 14), new THREE.MeshLambertMaterial({ color: new THREE.Color(...silk.map(v => (v / 255) ** 2.2)), transparent: true })); world.add(b); return b })()
        ball.visible = true
        ball.position.set(at[0], at[1] + HEAD, at[2])
        ball.material.opacity = 0.95 * web
      })
      for (const ball of balls.slice(others.length)) ball.visible = false
      return on || stuck || share > 0 || wrap > 0 || others.length > 0
    },
  }
  return made
}
