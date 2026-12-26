// The Hatchery's eggs in the 3D view, as the game has them: the same mechanical egg (EggModel.lua over
// Machines/EggFigure.lua, the game's copy of the teardown model), the same tapes played the same way (EggFeel.lua) and
// the same numbers (EggConfig.lua), run here. Each bursts once, near whoever walks inside or a player of a night that is
// being watched, and lets out its spiders (hatchlings.mjs), whose swarm steps every egg: here they are only drawn.
//
//   const eggs = await createEggs(scene)
//   eggs.frame(night, list) -> whether any moves    list: a layout's .eggs, or none
//   eggs.draw(renderer, eye)        over the museum, behind its walls
//   eggs.count, eggs.open           how many there are, and how many have burst
//   eggs.panel                      its sliders (EggConfig.Sliders), shown in a museum that has eggs; kept in this browser.
//                                   panel.add(title, file, config, defaults, kept) puts another file's sliders in it
//   eggs.ruled                      a Map: an egg's place in the list -> its state (EggFeel's), which hatchlings.mjs puts
//                                   there. One with none is shut
//   eggs.list() -> [{ phase, lit }] for checks
//
// In the game each open egg near you is a light. Here they light each other, and a pool of light lies on the floor.
import * as THREE from '/vendor/three/three.module.js'
import { Many, R, table } from '/luau.mjs'
import { createRoblox } from '/roblox.mjs'
import { createDress } from '/figure_view.mjs'

export const EGG_FILES = ['EggConfig', 'EggModel', 'EggFeel', 'Machines/Machine', 'Machines/Figure', 'Machines/EggFigure', 'Machines/Shell', 'Machines/Skin'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const KEPT = 'eggs' // the sliders, kept in this browser
const LIGHTS = 16 // the most the sliders allow
const NONE = []

// The numbers to try, as the flamethrower's are shown: a list of sliders for each file of numbers (panel.add).
// feel: EggFeel, for the changes as Luau; without it they are copied as plain lines. They stand below each other.
export function createPanel(root, feel, changed, title = 'Hatchery eggs') {
  const el = document.createElement('details'), rows = [], groups = [], make = (tag, more) => Object.assign(document.createElement(tag), more)
  el.className = 'flame eggs'
  el.hidden = true
  el.append(make('summary', { textContent: title }))
  function keep() {
    for (const group of groups) localStorage.setItem(group.kept, JSON.stringify(Object.fromEntries(rows.filter(row => row.group === group && row.now() !== row.was).map(row => [row.key, row.now()]))))
    changed()
  }
  const tools = make('p'), copy = make('button', { textContent: 'Copy changes' }), reset = make('button', { textContent: 'Reset' })
  copy.onclick = async () => {
    let done = 'Copied'
    try { await navigator.clipboard.writeText(groups.map(g => `[${g.file}]\n${feel ? R.first(feel.get('Changes')(g.defaults, g.config)) : rows.filter(row => row.group === g && row.now() !== row.was).map(row => `${row.key} = ${+row.now().toFixed(3)}`).join('\n')}`).join('\n')) } catch { done = 'Not copied' }
    copy.textContent = done
    setTimeout(() => { copy.textContent = 'Copy changes' }, 1500)
  }
  reset.onclick = () => { for (const row of rows) row.put(row.was); keep() }
  tools.append(copy, reset)
  el.append(tools)
  // title: over its sliders; file: the Luau file they are copied into; kept: where this browser keeps them.
  el.add = (title, file, config, defaults, kept, open = true) => {
    const group = { file, config, defaults, kept }, list = make('details', { open })
    let was = {}
    try { was = JSON.parse(localStorage.getItem(kept)) || {} } catch { }
    list.append(make('summary', { textContent: title }))
    for (const slider of config.get('Sliders').list()) {
      const [key, least, most, step] = slider.list(), first = defaults.get(key), row = make('label'), bar = make('input', { type: 'range', min: least, max: most, step }), value = make('output')
      const put = v => { config.set(key, v); bar.value = v; value.textContent = +v.toFixed(3); row.classList.toggle('changed', v !== first) }
      bar.oninput = () => { put(+bar.value); keep() }
      row.append(make('span', { textContent: key.replace(/([a-z])([A-Z])/g, (_, a, b) => `${a} ${b.toLowerCase()}`) }), value, bar)
      list.append(row)
      rows.push({ group, key, was: first, put, now: () => config.get(key) })
      put(typeof was[key] === 'number' ? Math.max(least, Math.min(most, was[key])) : first)
    }
    groups.push(group)
    el.append(list)
  }
  // A switch: of[key], true or false.
  el.tick = (label, of, key) => {
    const row = make('label'), box = make('input', { type: 'checkbox', checked: of.get(key), onchange: () => { of.set(key, box.checked); changed() } })
    row.append(box, ` ${label}`)
    el.append(row)
  }
  let side = root.querySelector('.tuning')
  if (!side) { side = make('div', { className: 'tuning' }); root.append(side) }
  side.append(el)
  return el
}

export async function createEggs(scene) {
  const sources = Object.fromEntries(await Promise.all(EGG_FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const file = shared(), config = file('EggConfig'), model = file('EggModel'), feel = file('EggFeel'), defaults = shared()('EggConfig')
  const num = name => config.get(name), all = v => v instanceof Many ? v.all : [v]

  const world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2)
  const lamp = new THREE.SpotLight('#fff0d7', 0, 100, 0.5, 0.6, 0) // the flashlight of whoever walks inside
  sun.position.set(90, 260, 120)
  const lights = Array.from({ length: LIGHTS }, () => new THREE.PointLight('#ffffff', 0, 10, 1))
  world.add(sun, sky, lamp, lamp.target, ...lights)
  const flat = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2)
  const spread = document.createElement('canvas')
  spread.width = spread.height = 64
  const pen = spread.getContext('2d'), fade = pen.createRadialGradient(32, 32, 0, 32, 32, 32)
  fade.addColorStop(0, '#fff'); fade.addColorStop(0.35, '#777'); fade.addColorStop(1, '#000')
  pen.fillStyle = fade
  pen.fillRect(0, 0, 64, 64)
  const dress = createDress(world, name => file(`Machines/${name}`), model.get('Def'), config.get('Skin'))
  let pool, list = NONE, kept = [], open = 0
  const panel = createPanel(scene.root, feel, () => scene.redraw()), ruled = new Map()
  panel.add('When and how they open', 'EggConfig', config, defaults, KEPT)
  panel.tick('Smooth shells', config.get('Skin'), 'Smooth')
  const put = new THREE.Matrix4(), tone = new THREE.Color()
  const rest = all(model.get('Rest')())[0]

  // Its parts where its inputs have them now.
  function shape(egg, n, lit) {
    const smooth = config.get('Skin').get('Smooth')
    egg.parts = dress.put(n, damage => all(model.get('Parts')(egg.lua, egg.input, damage, egg.parts))[0], egg.input, all(model.get('Place')(egg.lua))[0], all(model.get('Scale')(egg.lua))[0], smooth, Math.floor(num('Damage')), num('GlowColor').arr)
    egg.smooth = smooth
    const wide = lit > 0.01 ? num('LightRange') * 1.5 * egg.lua.get('size') : 0
    put.makeScale(wide, 1, wide).setPosition(egg.at[0], egg.at[1] + 0.07, egg.at[2])
    pool.setMatrixAt(n, put)
    pool.setColorAt(n, tone.fromArray(num('LightColor').arr).multiplyScalar(Math.min(1, 0.22 * lit * num('LightBrightness'))))
    egg.lit = lit
    egg.damage = Math.floor(num('Damage'))
  }
  function level(next) {
    dress.dispose()
    if (pool) { world.remove(pool); pool.dispose() }
    list = next
    ruled.clear()
    kept = list.map(e => {
      const lua = table([], Object.entries(e).filter(([, v]) => typeof v === 'number').map(([k, v]) => [k, v]))
      return { at: [e.x, e.y, e.z], high: e.high, state: all(feel.get('New')())[0], lit: 0, shut: true, lua, input: table([...rest.arr]) }
    })
    open = 0
    pool = undefined
    panel.hidden = !kept.length
    if (!kept.length) return
    kept[0].parts = all(model.get('Parts')(kept[0].lua))[0]
    dress.fit(kept.length, kept[0].parts)
    pool = new THREE.InstancedMesh(flat, new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(spread), transparent: true, blending: THREE.AdditiveBlending, depthWrite: false }), kept.length)
    pool.frustumCulled = false
    world.add(pool)
    kept.forEach((egg, n) => shape(egg, n, 0))
    dress.done()
    pool.instanceMatrix.needsUpdate = pool.instanceColor.needsUpdate = true
  }

  const eggs = {
    world, config, defaults, feel, model, panel, ruled,
    get count() { return kept.length }, get open() { return open },
    list: () => kept.map((egg, n) => ({ phase: (ruled.get(n) || egg.state).get('Phase'), lit: egg.lit })),
    frame(night, next = NONE) {
      if (next !== list) level(next)
      if (!kept.length) return false
      sun.intensity = night ? 0.12 : 2
      sky.intensity = night ? 0.3 : 2.2
      const pose = feel.get('Pose'), asleep = feel.get('Asleep'), damage = Math.floor(num('Damage'))
      let moved = false
      open = 0
      kept.forEach((egg, n) => {
        const state = ruled.get(n) || egg.state, shut = !!R.first(asleep(state))
        if (shut && egg.shut && egg.damage === damage && egg.smooth === config.get('Skin').get('Smooth')) return
        if (!shut) open++
        shape(egg, n, R.first(pose(config, state, egg.input)))
        egg.shut = shut
        moved = true
      })
      if (moved) { dress.done(); pool.instanceMatrix.needsUpdate = pool.instanceColor.needsUpdate = true }
      // The brightest light the others.
      const lit = kept.filter(e => e.lit > 0.02).sort((a, b) => b.lit - a.lit).slice(0, Math.min(LIGHTS, num('Lights')))
      lights.forEach((light, k) => {
        const egg = lit[k]
        light.intensity = egg ? egg.lit * num('LightBrightness') * 2.2 : 0
        if (!egg) return
        light.color.fromArray(num('LightColor').arr)
        light.distance = num('LightRange')
        light.position.set(egg.at[0], egg.at[1] + egg.high + 0.9, egg.at[2])
      })
      return moved
    },
    draw(renderer, eye) {
      if (!kept.length) return
      const beam = scene.walking() && scene.player?.beam()
      lamp.intensity = beam?.on ? 5 : 0
      if (beam?.on) { lamp.position.set(...beam.at); lamp.target.position.set(...beam.at.map((v, k) => v + beam.to[k])); lamp.target.updateMatrixWorld() }
      renderer.render(world, eye)
    },
  }
  return eggs
}
