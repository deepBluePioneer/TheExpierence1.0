// Draws what burns (burning.mjs) in the 3D view: the fires, their light, charred paintings and the marks on the museum,
// as BurnController, BurnFire and ScorchController do it in the game.
//
//   const burns = await createBurns(scene)
//   burns.frame(dt, L, people) -> whether any burns     L: a layout whose paintings are shown; people: hatchlings.frame's
//   burns.stain(renderer, eye)      the marks: right after the museum, before all that stands in it
//   burns.draw(renderer, eye, night)    the fires, after that
//   burns.burning                   burning.mjs's
import * as THREE from '/vendor/three/three.module.js'
import { createRoblox } from '/roblox.mjs'
import { BURN_FILES, createBurning } from '/burning.mjs'
import { createFlameView, picture } from '/flame_view.mjs'
import { createPanel } from '/eggs.mjs'

const MOST = 1200 // particles of one layer, in all the fires
const SLOW = 0.1 // seconds a frame counts for, at most
const ASH = 0.004 // how much more must have burnt before a painting is drawn anew
const LIFT = 0.012, LAYERS = 9, APART = 0.004 // ScorchController's: studs off the surface
const NONE = []

export async function createBurns(scene) {
  const sources = Object.fromEntries(await Promise.all(BURN_FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const burning = createBurning(shared(), scene.hit), { config } = burning, defaults = shared()('BurnConfig'), soot = config.get('Scorch'), kinds = config.get('Fires')
  soot.set('Sliders', config.get('ScorchSliders'))
  const panel = createPanel(scene.root, undefined, () => { drawn = undefined; scene.redraw() }, 'Fire'), tools = document.createElement('p')
  tools.append(...[['Douse', () => burning.douse()], ['Clean the marks', () => burning.clean()]].map(([textContent, act]) => Object.assign(document.createElement('button'), { textContent, onclick: () => { act(); scene.redraw() } })))
  panel.append(tools)
  panel.add('Fires', 'BurnConfig', config, defaults, 'burn')
  panel.add('The marks they leave', 'BurnConfig.Scorch', soot, defaults.get('Scorch'), 'scorch', false)

  // ---------------------------------------------------------------- The fires
  const layers = config.get('Order').list().map(name => ({ name, layer: config.get('Layers').get(name), all: [] })), view = await createFlameView({ layers, most: MOST })
  const fires = new Map() // what burns -> { kind, much, owed, clock }
  const between = (a, b) => a + (b - a) * Math.random()
  // box: { at: its middle, u, n (the ways it goes across and deep, flat), size: [across, up, deep] }
  function burnOn(id, kind, box, alight, dt) {
    const fire = fires.get(id) || { kind, much: 0, owed: layers.map(() => 0), clock: 0 }, [a, h, d] = box.size, of = kinds.get(kind)
    fires.set(id, fire)
    Object.assign(fire, { box, seen: true, much: burning.feel('Strength', config, fire.much, alight, dt) })
    fire.clock += dt
    layers.forEach(({ layer, all }, n) => {
      const num = name => layer.get(name), wide = num('Spread') * Math.PI / 180
      fire.owed[n] += alight ? burning.feel('Rate', config, kind, layer, fire.much, Math.max(a, d) * h) * dt : 0
      for (; fire.owed[n] >= 1; fire.owed[n]--) if (all.length < MOST) {
        const [p, q, r] = [a, h, d].map(v => (Math.random() - 0.5) * v), s = between(-wide, wide), t = between(-wide, wide), speed = between(num('SpeedMin'), num('SpeedMax'))
        all.push({
          x: box.at[0] + box.u[0] * p + box.n[0] * r, y: box.at[1] + q, z: box.at[2] + box.u[1] * p + box.n[1] * r, vx: Math.sin(s) * Math.cos(t) * speed, vy: Math.cos(s) * Math.cos(t) * speed, vz: Math.sin(t) * speed,
          age: 0, life: Math.max(0.01, between(num('LifeMin'), num('LifeMax'))), turn: Math.random() * 2 * Math.PI, spin: between(-1, 1) * num('Turn') * Math.PI / 180, size: of.get('Size'),
        })
      }
    })
    if (!alight && fire.much <= 0) fires.delete(id)
  }
  function drift(dt) {
    for (const l of layers) {
      const drag = 2 ** (-l.layer.get('Drag') * dt), rise = l.layer.get('Rise') * dt
      l.all = l.all.filter(p => (p.age += dt) < p.life)
      for (const p of l.all) { p.vx *= drag; p.vy = p.vy * drag + rise; p.vz *= drag; p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt; p.turn += p.spin * dt }
    }
  }
  const turned = yaw => ({ u: [Math.cos(yaw), -Math.sin(yaw)], n: [Math.sin(yaw), Math.cos(yaw)] }), boxed = kind => { const b = kinds.get(kind).get('Box'); return [b.X, b.Y, b.Z] }

  // ---------------------------------------------------------------- The marks
  const world = new THREE.Scene(), shape = new THREE.InstancedBufferGeometry(), room = config.get('Scorch').get('Room')
  shape.setAttribute('position', new THREE.BufferAttribute(new Float32Array([-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0]), 3))
  shape.setIndex([0, 1, 2, 0, 2, 3])
  const [place, facing, state] = ['place', 'facing', 'state'].map((name, k) => { const all = new THREE.InstancedBufferAttribute(new Float32Array(room * [4, 3, 3][k]), [4, 3, 3][k]); shape.setAttribute(name, all.setUsage(THREE.DynamicDrawUsage)); return all })
  shape.instanceCount = 0
  const [blot, veins] = await Promise.all(['Blot', 'Veins'].map(name => picture(soot.get(name).split('/').pop())))
  const material = new THREE.ShaderMaterial({
    uniforms: { blot: { value: blot }, veins: { value: veins }, char: { value: new THREE.Vector3(...soot.get('Char').arr) }, ember: { value: new THREE.Vector3(...soot.get('Ember').arr) }, dark: { value: 1 } },
    transparent: true, depthWrite: false, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: -1, polygonOffsetUnits: -2,
    blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    vertexShader: `
      attribute vec4 place; attribute vec3 facing, state; // state: how it is turned, how dark it is, how hot
      varying vec2 on, how;
      void main() {
        on = position.xy * .5 + .5;
        how = state.yz;
        vec3 across = normalize(cross(facing, abs(facing.y) > .9 ? vec3(1., 0., 0.) : vec3(0., 1., 0.))), along = cross(facing, across);
        vec2 p = mat2(cos(state.x), sin(state.x), -sin(state.x), cos(state.x)) * position.xy * place.w;
        gl_Position = projectionMatrix * viewMatrix * vec4(place.xyz + across * p.x + along * p.y, 1.);
      }`,
    fragmentShader: `
      uniform sampler2D blot, veins; uniform vec3 char, ember; uniform float dark;
      varying vec2 on, how;
      void main() {
        vec4 a = texture2D(blot, on), b = texture2D(veins, on);
        a.a *= min(1., how.x * 1.3) * dark;
        b.a *= clamp(how.x * 1.6 - .25, 0., 1.) * dark;
        vec3 low = a.rgb * char * a.a, top = b.rgb * mix(char, ember, how.y * how.y) * b.a;
        gl_FragColor = vec4(top + low * (1. - b.a), b.a + a.a * (1. - b.a));
      }`,
  })
  const sheets = new THREE.Mesh(shape, material)
  sheets.frustumCulled = false
  world.add(sheets)
  const hot = new Map() // a mark -> 1 as it is made, 0 once it is cold
  let cleaned = -1
  function mark(m) {
    const id = m.get('Id'), n = ['NX', 'NY', 'NZ'].map(k => m.get(k)), off = LIFT + id % LAYERS * APART
    place.array.set([...['X', 'Y', 'Z'].map((k, c) => m.get(k) + n[c] * off), m.get('Size')], (id - 1) * 4)
    facing.array.set(n, (id - 1) * 3)
    state.array.set([m.get('Turn') * 2 * Math.PI, m.get('Burn'), hot.get(m) || 0], (id - 1) * 3)
    shape.instanceCount = Math.max(shape.instanceCount, id)
  }
  function stains(dt) {
    if (cleaned !== burning.cleaned) { cleaned = burning.cleaned; shape.instanceCount = 0; hot.clear() }
    material.uniforms.dark.value = soot.get('Dark')
    if (!burning.fresh.size && !hot.size) return false
    for (const [m, was] of hot) { const now = Math.max(0, was - dt / Math.max(soot.get('Cools'), 0.05)); if (now) hot.set(m, now); else { hot.delete(m); mark(m) } }
    for (const m of burning.fresh) hot.set(m, 1)
    burning.fresh.clear()
    for (const m of hot.keys()) if (burning.marks.get('List').get(m.get('Id')) === m) mark(m); else hot.delete(m)
    place.needsUpdate = facing.needsUpdate = state.needsUpdate = true
    return true
  }

  // ---------------------------------------------------------------- Each frame
  let layout, drawn = new Map() // drawn: a painting's place in L.hung -> the burn it is drawn with
  burning.onBall = who => scene.guests?.ball?.()?.scorch(config.get('Flee'), who)
  return {
    burning, config,
    again() { layout = undefined; for (const n of drawn?.keys() || []) scene.char(n, 0, 0) }, // another night in this museum: all is whole
    get count() { return layers.reduce((sum, l) => sum + l.all.length, 0) },
    frame(dt, L, people = NONE) {
      if (L !== layout) { layout = L; burning.level(L); drawn = new Map(); fires.clear(); for (const l of layers) l.all = [] }
      drawn ??= new Map()
      const slow = Math.min(dt, SLOW), { mascots } = scene, eye = scene.cam, ball = scene.guests?.ball?.(), many = mascots?.count() || 0, cast = Array.from({ length: many }, (_, n) => mascots.at(n))
      burning.step(slow, people.map(p => p?.fire), { cast, ball: ball?.at, hangs: scene.guests?.hangs })
      if (mascots) for (let n = 0; n < many; n++) {
        mascots.burn(n, burning.burn('Mascot', n))
        if (burning.alight('Mascot', n)) mascots.cast.alight.add(n); else mascots.cast.alight.delete(n)
      }
      for (const fire of fires.values()) fire.seen = false
      for (const [name, { kind, n, state }] of burning.things) {
        const alight = state.get('Alight')
        if (kind === 'Painting') {
          const burn = state.get('Burn'), was = drawn.get(n) || 0
          if (burn !== was && (Math.abs(burn - was) > ASH || burn >= 1)) { scene.char(n, ...burning.look(burn)); drawn.set(n, burn); scene.guests?.scorch?.(n, burn, fee => burning.worth(fee, n)) }
        }
        if (!alight && !fires.has(name)) continue
        let box
        if (kind === 'Painting') { const c = burning.canvases()[n], [, , deep] = boxed(kind); box = { at: c.at, u: c.u, n: c.n, size: [c.across * 0.9, c.high * 0.8, deep] } } else {
          const at = kind === 'Ball' ? ball?.at : cast[n]
          if (!at) continue
          box = { at: [at[0], at[1] + kinds.get(kind).get('High'), at[2]], ...turned(kind === 'Ball' ? 0 : mascots.yaw(n)), size: boxed(kind) }
        }
        if (Math.hypot(box.at[0] - eye.x, box.at[1] - eye.y, box.at[2] - eye.z) < config.get('Far') + (eye.dist || 0)) burnOn(name, kind, box, alight, slow)
      }
      // The nearest spiders that the fire has got.
      const hatchery = scene.hatchlings?.hatchery, dead = (hatchery?.spiders || NONE).filter(s => s.get('Phase') === 'Dead' && s.get('Since') < config.get('SpiderFor')).map(s => { const at = hatchery.look(s).slice(0, 3); return { s, at, far: Math.hypot(at[0] - eye.x, at[1] - eye.y, at[2] - eye.z) } }).sort((a, b) => a.far - b.far).slice(0, config.get('Spiders'))
      for (const { s, at } of dead) burnOn(`Spider ${s.get('Id')}`, 'Spider', { at: [at[0], at[1] + kinds.get('Spider').get('High'), at[2]], ...turned(0), size: boxed('Spider') }, true, slow)
      for (const [name, fire] of fires) if (!fire.seen) fires.delete(name) // what flies already goes on by itself
      drift(slow)
      // The light of the two nearest, on the museum.
      const bright = [...fires.values()].filter(f => kinds.get(f.kind).get('Light') > 0).sort((a, b) => Math.hypot(a.box.at[0] - eye.x, a.box.at[2] - eye.z) - Math.hypot(b.box.at[0] - eye.x, b.box.at[2] - eye.z)), tone = config.get('LightColor')
      for (const k of [0, 1]) {
        const f = bright[k], much = f ? kinds.get(f.kind).get('Light') * f.much * burning.feel('Flicker', f.clock) : 0
        scene.fire.at.value[2 + k].set(...f ? f.box.at : [0, 0, 0], f ? kinds.get(f.kind).get('Range') : 0)
        scene.fire.glow.value[2 + k].set(...tone.map(v => (v / 255) ** 2.2 * much))
      }
      const stained = stains(slow)
      panel.hidden = !burning.things.size && !burning.marks.get('Count')
      return stained || fires.size > 0 || burning.things.size > 0 && people.some(p => p?.fire) || this.count > 0
    },
    stain(renderer, eye) { if (shape.instanceCount) renderer.render(world, eye) },
    draw(renderer, eye, night) { if (this.count) view.draw(renderer, eye, night ? [0.35, 0.3, 0.27] : [1, 1, 1]) },
  }
}
