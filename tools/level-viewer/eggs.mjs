// The Hatchery's eggs in the 3D view, as the game has them: the same model (EggModel.lua), the same opening
// (EggFeel.lua) and the same numbers (EggConfig.lua), run here. They open near whoever walks inside, and near the
// players of a night that is being watched. They only open: they do nothing to anyone, neither here nor in the game.
//
//   const eggs = await createEggs(scene)
//   eggs.frame(dt, night, list, people) -> whether any moves    list: a layout's .eggs, or none; people: [[x, y, z]], their feet
//   eggs.draw(renderer, eye)        over the museum, behind its walls
//   eggs.count, eggs.open           how many there are, and how many are not shut
//   eggs.panel                      its sliders (EggConfig.Sliders), shown in a museum that has eggs; kept in this browser.
//                                   panel.add(title, file, config, defaults, kept) puts another file's sliders in it
//   eggs.gone                       a Set of the eggs, by their place in the list, a Hatchling has left: they stay open, dark
//
// In the game each open egg near you is a light. Here they light each other, and a pool of light lies on the floor.
import * as THREE from '/vendor/three/three.module.js'
import { Many, R, table } from '/luau.mjs'
import { createRoblox } from '/roblox.mjs'

const FILES = ['EggConfig', 'EggModel', 'EggFeel'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const KEPT = 'eggs' // the sliders, kept in this browser
const SKIN = 6 // parts of an egg besides its glow
const LIGHTS = 16 // the most the sliders allow
const NONE = []

// The numbers to try, as the flamethrower's are shown: a list of sliders for each file of numbers (panel.add).
function createPanel(root, feel, changed) {
  const el = document.createElement('details'), rows = [], groups = [], make = (tag, more) => Object.assign(document.createElement(tag), more)
  el.className = 'flame eggs'
  el.hidden = true
  el.append(make('summary', { textContent: 'Hatchery eggs' }))
  function keep() {
    for (const group of groups) localStorage.setItem(group.kept, JSON.stringify(Object.fromEntries(rows.filter(row => row.group === group && row.now() !== row.was).map(row => [row.key, row.now()]))))
    changed()
  }
  const tools = make('p'), copy = make('button', { textContent: 'Copy changes' }), reset = make('button', { textContent: 'Reset' })
  copy.onclick = async () => {
    let done = 'Copied'
    try { await navigator.clipboard.writeText(groups.map(g => `[${g.file}]\n${R.first(feel.get('Changes')(g.defaults, g.config))}`).join('\n')) } catch { done = 'Not copied' }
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
  root.append(el)
  return el
}

export async function createEggs(scene) {
  const sources = Object.fromEntries(await Promise.all(FILES.map(async file => {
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
  const ball = new THREE.SphereGeometry(0.5, 14, 10), flat = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2)
  const spread = document.createElement('canvas')
  spread.width = spread.height = 64
  const pen = spread.getContext('2d'), fade = pen.createRadialGradient(32, 32, 0, 32, 32, 32)
  fade.addColorStop(0, '#fff'); fade.addColorStop(0.35, '#777'); fade.addColorStop(1, '#000')
  pen.fillStyle = fade
  pen.fillRect(0, 0, 64, 64)
  let skin, glow, pool, list = NONE, kept = [], time = 0, open = 0
  const panel = createPanel(scene.root, feel, () => scene.redraw()), gone = new Set() // gone: the eggs (by their place in the list) a Hatchling has left: open and dark
  panel.add('When and how they open', 'EggConfig', config, defaults, KEPT)
  const put = new THREE.Matrix4(), x = new THREE.Vector3(), y = new THREE.Vector3(), z = new THREE.Vector3(), tone = new THREE.Color()

  // Its parts where they are now.
  function shape(egg, n, flaps, swayX, swayZ, lit, first) {
    const parts = all(model.get('Parts')(config, egg.lua, flaps, swayX, swayZ, lit))[0].arr
    let k = 0
    for (const part of parts) {
      const size = part.get('Size').arr, at = part.get('At').arr
      x.fromArray(part.get('Right').arr); y.fromArray(part.get('Up').arr); z.crossVectors(x, y)
      put.makeBasis(x.multiplyScalar(size[0]), y.multiplyScalar(size[1]), z.multiplyScalar(size[2])).setPosition(at[0], at[1], at[2])
      const inside = part.get('Glow') !== undefined
      if (inside) {
        glow.setMatrixAt(n, put)
        glow.setColorAt(n, tone.fromArray(part.get('Color').arr).multiplyScalar(1 + 0.6 * Math.max(0, lit)))
        egg.top = at
      } else {
        skin.setMatrixAt(n * SKIN + k, put)
        if (first) skin.setColorAt(n * SKIN + k, tone.fromArray(part.get('Color').arr))
        k++
      }
    }
    const wide = lit > 0.01 ? num('LightRange') * 1.5 * egg.lua.get('size') : 0
    put.makeScale(wide, 1, wide).setPosition(egg.at[0], egg.at[1] + 0.07, egg.at[2])
    pool.setMatrixAt(n, put)
    pool.setColorAt(n, tone.fromArray(num('GlowColor').arr).multiplyScalar(Math.min(1, 0.22 * lit * num('LightBrightness'))))
    egg.lit = lit
  }
  function level(next) {
    for (const mesh of [skin, glow, pool]) if (mesh) { world.remove(mesh); mesh.dispose() }
    list = next
    gone.clear()
    kept = list.map(e => ({ at: [e.x, e.y, e.z], own: e.own, state: all(feel.get('New')())[0], lit: 0, top: [e.x, e.y, e.z], lua: table([], Object.entries(e).filter(([, v]) => typeof v === 'number').map(([k, v]) => [k, v])) }))
    open = 0
    skin = glow = pool = undefined
    panel.hidden = !kept.length
    if (!kept.length) return
    skin = new THREE.InstancedMesh(ball, new THREE.MeshLambertMaterial(), kept.length * SKIN)
    glow = new THREE.InstancedMesh(ball, new THREE.MeshBasicMaterial(), kept.length)
    pool = new THREE.InstancedMesh(flat, new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(spread), transparent: true, blending: THREE.AdditiveBlending, depthWrite: false }), kept.length)
    for (const mesh of [skin, glow, pool]) { mesh.frustumCulled = false; world.add(mesh) }
    kept.forEach((egg, n) => shape(egg, n, undefined, 0, 0, 0, true))
    for (const mesh of [skin, glow, pool]) { mesh.instanceMatrix.needsUpdate = true; mesh.instanceColor.needsUpdate = true }
  }

  const eggs = {
    world, config, defaults, feel, panel, gone,
    get count() { return kept.length }, get open() { return open },
    frame(dt, night, next = NONE, people = NONE) {
      if (next !== list) level(next)
      if (!kept.length) return false
      time += dt
      sun.intensity = night ? 0.12 : 2
      sky.intensity = night ? 0.3 : 2.2
      const reach = num('Range') + num('Leave'), step = feel.get('Step'), pose = feel.get('Pose')
      let moved = false
      open = 0
      kept.forEach((egg, n) => {
        let far = Infinity
        for (const p of people) far = Math.min(far, Math.hypot(p[0] - egg.at[0], p[1] - egg.at[1], p[2] - egg.at[2]))
        const { state } = egg
        const left = gone.has(n)
        if (left) far = 0
        if (far > reach && state.get('Phase') === 'Asleep') return
        step(config, state, egg.own, far, dt)
        if (state.get('Open') > 0) open++
        const [flaps, swayX, swayZ, lit] = all(pose(config, state, egg.own, time))
        shape(egg, n, flaps, swayX, swayZ, left ? 0 : lit)
        moved = true
      })
      if (moved) for (const mesh of [skin, glow, pool]) mesh.instanceMatrix.needsUpdate = mesh.instanceColor.needsUpdate = true
      // The brightest light the others.
      const lit = kept.filter(e => e.lit > 0.02).sort((a, b) => b.lit - a.lit).slice(0, Math.min(LIGHTS, num('Lights')))
      lights.forEach((light, k) => {
        const egg = lit[k]
        light.intensity = egg ? egg.lit * num('LightBrightness') * 2.2 : 0
        if (!egg) return
        light.color.fromArray(num('GlowColor').arr)
        light.distance = num('LightRange')
        light.position.set(egg.top[0], egg.top[1] + 0.9, egg.top[2])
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
