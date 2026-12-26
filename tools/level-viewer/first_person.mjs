// Walking inside as the game plays: out of your own head, the mouse locked to the middle, a reticle, and your arm holding
// the flashlight, a key, the map or the flamethrower. The body is an R15 (avatar.mjs), it walks as a Humanoid does (walker.mjs), and the arm goes where
// the game's own HoldPose.lua puts it.
//
//   scene.player = await createFirstPerson(scene, luaOf)     scene: from createScene (scene.js), which then calls these; luaOf: G.luaOf
//     .step(dt, wish) -> whether it still moves     .draw(renderer, eye, night)     .level(L)
//   player.enter()        whoever walks in: takes the mouse (from a click)
//   player.lit()          whether their flashlight is on, and in their hand     player.light(on)
//   player.beam()         { at, to, on }: from where it shines, and which way
//   player.fire           the flamethrower's fire (flame.mjs)
//   player.helmet         the space suit's helmet they look out of (createHelmet, below)
//   player.flame()        while it burns: [x, y, z, dx, dy, dz, reach], where it leaves the nozzle, which way and how many
//                         studs it kills Hatchlings (hatchery.mjs); it touches nothing else yet, neither here nor in the game
//
// Your own arm isn't in the museum. It is drawn over it by a camera of its own, as the game's HeldView does it in a
// ViewportFrame: no wall cuts into it, and its light is one colour from all round and one from a side (ViewLight).
import * as THREE from '/vendor/three/three.module.js'
import { createHold, EYE, HOLD_FILES, PARTS, pose } from '/avatar.mjs'
import { createFlame, tintAt } from '/flame.mjs'
import { createPanel } from '/eggs.mjs'
import { createFlamePanel, createFlameView } from '/flame_view.mjs'
import { LIBRARIES, R } from '/luau.mjs'
import { createMap, MAP_FILES } from '/map_view.mjs'
import { CF, V, createRoblox } from '/roblox.mjs'
import { createWalker } from '/walker.mjs'
import { toneOf } from '/monster.mjs'

const BEHIND = 0.5, LIFT = 1.2 // studs: the first-person camera is this far behind the eye; a tool comes up from this far below (HeldView)
const TURN = [0.5 * Math.PI / 180, 0.385 * Math.PI / 180], STEEP = 80 * Math.PI / 180 // Roblox's mouse: radians a pixel, and how far up and down
const BACK = 12.5 // studs: how far behind you the camera is when you look at yourself
const AMBIENT = [12, 12, 16].map(v => v / 255), EXPOSURE = 2 ** -0.86 // the museum's at night (GradeConfig, "level")
const LOOK = 0.1, SMOOTH = 14, GAMMA = 2.2, STRONGEST = 4 // HoldController's and ViewLight's
const DARK = [40, 40, 44], METAL = [150, 128, 86], GLASS = [255, 240, 200]

// A box with its edges rounded off, as R15 parts are.
function rounded([w, h, d], edge = 0.12) {
  const shape = new THREE.BoxGeometry(w, h, d, 6, 6, 6), at = shape.attributes.position, normal = shape.attributes.normal, r = Math.min(edge, w / 3, h / 3, d / 3)
  const inner = new THREE.Vector3(w / 2 - r, h / 2 - r, d / 2 - r), p = new THREE.Vector3(), q = new THREE.Vector3()
  for (let k = 0; k < at.count; k++) {
    p.fromBufferAttribute(at, k)
    // The outer rows of corners go onto the round edge.
    for (const [c, half] of [['x', w / 2], ['y', h / 2], ['z', d / 2]]) { const row = Math.round((p[c] / half + 1) * 3); p[c] = row === 0 ? -half : row === 6 ? half : row === 1 ? -inner[c] : row === 5 ? inner[c] : p[c] / half * 1.5 * inner[c] }
    q.copy(p).clamp(inner.clone().negate(), inner)
    p.sub(q).normalize()
    normal.setXYZ(k, p.x, p.y, p.z)
    p.multiplyScalar(r).add(q)
    at.setXYZ(k, p.x, p.y, p.z)
  }
  return shape
}
const paint = (color, glows) => { const tone = new THREE.Color(...color.map(v => v / 255)); return glows ? new THREE.MeshBasicMaterial({ color: tone }) : new THREE.MeshLambertMaterial({ color: tone }) }
const matrix = ({ Position: p, x, y, z }) => new THREE.Matrix4().set(x.X, y.X, z.X, p.X, x.Y, y.Y, z.Y, p.Y, x.Z, y.Z, z.Z, p.Z, 0, 0, 0, 1)
const thing = (shape, material, place) => { const made = new THREE.Mesh(shape, material); if (place) place(made); made.updateMatrix(); made.matrixAutoUpdate = false; return made }
const put = (made, frame) => { made.matrix.copy(matrix(frame)); made.matrixWorldNeedsUpdate = true }

// The body's parts, each with its mesh; the head has a face.
function figure() {
  const group = new THREE.Group(), parts = {}
  for (const [name, size] of Object.entries(PARTS)) if (name !== 'HumanoidRootPart') {
    const part = parts[name] = thing(rounded(size, name === 'Head' ? 0.35 : 0.12), paint(toneOf(name)))
    if (name === 'Head') {
      for (const x of [-0.22, 0.22]) part.add(thing(new THREE.SphereGeometry(0.09, 12, 8), paint([24, 20, 20]), m => { m.position.set(x, 0.1, -0.585); m.scale.set(0.8, 1.4, 0.3) }))
      part.add(thing(new THREE.TorusGeometry(0.24, 0.03, 6, 16, Math.PI * 0.7), paint([24, 20, 20]), m => { m.position.set(0, -0.06, -0.59); m.rotation.z = -Math.PI * 0.85 }))
    }
    group.add(part)
  }
  return { group, parts }
}
// The flashlight, a stand-in for the game's model, which is only in Studio: as long, with its lens at -z.
function flashlight() {
  const group = new THREE.Group(), along = z => m => { m.rotation.x = -Math.PI / 2; m.position.z = z }, lens = paint(GLASS, true)
  group.add(thing(new THREE.CylinderGeometry(0.155, 0.155, 0.76, 20), paint(DARK), along(0.06)), thing(new THREE.CylinderGeometry(0.17, 0.17, 0.07, 20), paint(METAL), along(0.435)),
    thing(new THREE.CylinderGeometry(0.23, 0.155, 0.24, 20), paint(METAL), along(-0.44)), thing(new THREE.CylinderGeometry(0.24, 0.24, 0.07, 20), paint(METAL), along(-0.585)),
    thing(new THREE.CylinderGeometry(0.2, 0.2, 0.02, 20), lens, along(-0.62)), thing(new THREE.BoxGeometry(0.08, 0.05, 0.16), paint(METAL), m => m.position.set(0, 0.16, -0.12)))
  return { group, glow: on => lens.color.setRGB(...(on ? GLASS : [70, 66, 58]).map(v => v / 255)) }
}
function partShape(parts) {
  const group = new THREE.Group()
  const named = {}
  for (const { name, size: [w, h, d], at, color, kind } of parts) {
    // Roblox's cylinder lies along x, and its wedge is high at the back.
    const shape = kind === 'round' ? new THREE.CylinderGeometry(d / 2, d / 2, w, 28).rotateZ(Math.PI / 2) : kind === 'wedge' ? new THREE.ExtrudeGeometry(new THREE.Shape([[-d / 2, -h / 2], [d / 2, -h / 2], [d / 2, h / 2]].map(p => new THREE.Vector2(...p))), { depth: w, bevelEnabled: false }).translate(0, 0, -w / 2).rotateY(-Math.PI / 2) : new THREE.BoxGeometry(w, h, d)
    const part = named[name] = thing(shape, paint(color))
    put(part, at)
    group.add(part)
  }
  return { group, named, glow() { } }
}

export async function createFirstPerson(scene, luaOf) {
  const read = async files => Object.fromEntries(await Promise.all(files.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const [hold, plans, helmet] = await Promise.all([read(HOLD_FILES).then(createHold), read(MAP_FILES), read(HELMET_FILES).then(sources => createHelmet(scene, sources))])
  const num = name => hold.config.get(name), flash = name => hold.flash.get(name)
  const { cam, walking, root } = scene, canvas = root.querySelector('canvas'), walker = createWalker(scene.ground)
  scene.torch.set({ glow: flash('Color').map(v => v / 255), beam: [flash('Brightness'), flash('Angle'), flash('Reach')], halo: [flash('HaloBrightness'), flash('HaloAngle'), flash('HaloRange')], dim: [flash('DimClose'), flash('DimNear'), flash('DimFull'), flash('ArtDim')] })

  // ---------------------------------------------------------------- What is drawn
  const world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2), body = figure()
  sun.position.set(90, 260, 120)
  world.add(sun, sky, body.group)
  // The arm's own layer: HeldView's ViewportFrame.
  const layer = new THREE.Scene(), lens = new THREE.PerspectiveCamera(70, 1, 0.05, 20), ambient = new THREE.AmbientLight(), side = new THREE.DirectionalLight(), arm = new THREE.Group()
  const hand = thing(rounded(PARTS.RightHand), paint(toneOf('RightHand'))), fore = thing(rounded(PARTS.RightLowerArm), paint(toneOf('RightLowerArm')))
  lens.position.z = BEHIND
  arm.add(hand, fore)
  layer.add(ambient, side, side.target, arm)

  // ---------------------------------------------------------------- What they carry
  const TORCH = { name: 'Flashlight', grip: hold.fit(flash('Grip')), hold: undefined, ...flashlight() }
  const gun = hold.gun(), FLAME = { name: 'Flamethrower', color: '#ff8a30', ...gun, ...partShape(gun.parts) }
  const sheet = hold.sheet(), MAP = { name: 'Map', color: '#e2d6b8', ...sheet, ...partShape(sheet.parts) }, map = createMap(root, plans)
  let tools = [TORCH, FLAME, MAP], held = TORCH, on = flash('StartOn'), raised = 0
  const bar = document.createElement('div'), reticle = document.createElement('div'), prompt = document.createElement('div')
  bar.className = 'hotbar'; reticle.className = 'reticle'; prompt.className = 'prompt'
  prompt.textContent = 'Click to look around. Esc frees the mouse.'
  for (const el of [bar, reticle, prompt]) el.hidden = true
  root.append(reticle, prompt, bar)
  function take(tool) { held = tool === held ? undefined : tool; raised = 0; list(); scene.redraw() } // the same one again puts it away, as in Roblox
  function list() {
    bar.replaceChildren(...tools.map((tool, k) => {
      const slot = document.createElement('button'), n = document.createElement('b'), mark = document.createElement('i')
      n.textContent = k + 1
      mark.style.background = tool.color || '#ffe9b0'
      slot.append(n, mark, tool.name)
      slot.ariaPressed = tool === held
      slot.onclick = () => { slot.blur(); take(tool) }
      return slot
    }))
  }
  function level(L) {
    const was = held?.name
    tools = [TORCH, FLAME, MAP, ...(L?.locks || []).map(({ name, color }) => { const id = name[0].toUpperCase() + name.slice(1), key = hold.key(id); return { name: `${id} key`, color, ...key, ...partShape(key.parts) } })]
    held = was && (tools.find(t => t.name === was) || TORCH)
    map.level(L && luaOf?.(L))
    helmet.level(L)
    list()
  }
  const lit = () => on && held === TORCH
  function light(yes) { on = yes; scene.redraw() }

  // ---------------------------------------------------------------- Its fire
  const fire = createFlame(hold.flame), flames = await createFlameView(fire), panel = createFlamePanel(root, hold.flame, () => scene.redraw()), hot = name => hold.flame.config.get(name)
  let pressed = false, jet = new CF(new V()), glow = [0, 0, 0], carried // carried: how the body has the tool, seen from its feet
  // Its hot nozzle, as FlamethrowerController colours it. Neon isn't dimmed by the dark round it.
  const nozzle = hot('HotParts').list().map(name => { const part = FLAME.named[name]; return { part, cold: part.material, hot: paint([0, 0, 0], true) } })
  function heat() {
    const now = fire.heat, tone = tintAt(hot('HotColors'), now).map(v => v / 255)
    for (const { part, cold, hot } of nozzle) { part.material = now ? hot : cold; hot.color.setRGB(...tone) }
  }
  const edge = document.createElement('div') // the edges of the view glow
  edge.className = 'edge'
  edge.hidden = true
  edge.style.setProperty('--tone', `rgb(${hot('LightColor').join(' ')})`)
  canvas.after(edge)
  const ouch = Object.assign(document.createElement('div'), { className: 'edge', hidden: true })
  ouch.style.setProperty('--tone', '#b3120c')
  canvas.after(ouch)
  const WALL = 1.5 // studs: the light in the stream stays this far off a wall (FlameEmitters)
  // Where the tool is in the museum: in the hand you see, or in the hand of the body you look at.
  function gunAt(eye, from) {
    const [c, s] = [Math.cos(cam.yaw), Math.sin(cam.yaw)], side = new V(c, 0, s)
    if (from) return new CF(new V(me.x, me.y, me.z), side, new V(0, 1, 0), new V(-s, 0, c)).times(from)
    const back = new V(...ahead()).by(-1), half = Math.tan(35 * Math.PI / 180) * canvas.clientWidth / Math.max(1, canvas.clientHeight)
    return new CF(new V(...eye), side, back.Cross(side), back).times(hold.arm(FLAME, half, LIFT * (1 - raised) ** 2, fire.nudge()).item)
  }
  // How fast whoever walks goes. Being put somewhere else is not going.
  let before
  function pace(dt, eye) {
    const gone = before && dt ? eye.map((v, k) => (v - before[k]) / dt) : [0, 0, 0]
    before = [...eye]
    return new V(...Math.hypot(...gone) < 80 ? gone : [0, 0, 0])
  }
  function burn(dt, eye, way, third) {
    const out = held === FLAME && !tucked(), firing = out && (pressed || panel.trying()) && !scene.hatchlings?.stuck
    let pilot = jet
    panel.el.hidden = !out
    if (out) {
      const gun = gunAt(eye, third && carried), at = name => gun.times(new CF(hot(name)))
      jet = at('Nozzle')
      pilot = at('PilotAt')
      if (!third) { // it crosses the middle of the screen AimAt studs ahead
        const back = jet.Position.plus(new V(...eye.map((v, k) => v + way[k] * hot('AimAt'))).by(-1)).Unit, side = new V(0, 1, 0).Cross(back).Unit
        jet = new CF(jet.Position, side, back.Cross(side), back)
      }
    }
    const seen = fire.step(dt, { held: out, firing, nozzle: jet, pilot, velocity: pace(dt, eye) }), { at, glow: strong } = scene.fire, from = jet.Position.all
    // Straight from the nozzle to where the light has wandered, so that it never gets behind a wall. (It weaves with the stream in the game: too little to see.)
    const to = jet.z.by(-hot('FarAhead')).plus(fire.stray()), ahead = to.Magnitude, along = to.Unit.all
    const much = fire.light(), tone = hot('LightColor').map(v => v / 255), clear = much ? Math.max(0, Math.min(ahead, walker.clear(from, along, ahead + WALL) - WALL)) : 0
    ;[['Near', Math.min(hot('NearAhead'), clear)], ['Far', clear]].forEach(([name, far], k) => {
      at.value[k].set(...from.map((v, c) => v + along[c] * far), hot(`${name}Range`))
      strong.value[k].set(...tone.map(v => v ** 2.2 * hot(`${name}Brightness`) * much))
    })
    glow = tone.map(v => v * hot('ArmGlow') * much)
    // As the Shake package does it: its noise, at half its size and the turn round z half again.
    const { noise } = LIBRARIES.math, t = fire.time * hot('ShakeSpeed') + 77.7, turn = fire.shake() * Math.PI / 180 * fire.power
    cam.shake = fire.power ? [noise(t, 0) * turn, noise(0, t) * turn, noise(t, t) * turn * 0.5] : undefined
    cam.widen = out && !third ? hot('BangWiden') * fire.bang : 0
    edge.hidden = !(out && !third && much)
    edge.style.opacity = Math.min(1, hot('Edge') * much)
    heat()
    return seen
  }

  // ---------------------------------------------------------------- The mouse and the keys
  const locked = () => document.pointerLockElement === canvas
  const take_mouse = () => { if (!locked()) Promise.resolve(canvas.requestPointerLock()).catch(() => { }) } // refused for a second after Esc: the next click does it
  document.addEventListener('pointerlockchange', () => { root.classList.toggle('locked', locked()); if (!locked()) pressed = false; scene.redraw() })
  canvas.addEventListener('pointerdown', e => {
    if (!walking() || e.button) return
    if (!locked()) return take_mouse()
    if (held === FLAME) { pressed = true; scene.redraw() }
    else if (held === TORCH && !tucked()) light(!on) // a click switches it, as in the game
  })
  for (const over of ['pointerup', 'pointercancel', 'blur']) addEventListener(over, () => { pressed = false })
  document.addEventListener('mousemove', e => {
    if (!locked() || !walking()) return
    cam.yaw += e.movementX * TURN[0]
    cam.pitch = Math.max(-STEEP, Math.min(STEEP, cam.pitch + e.movementY * TURN[1]))
    scene.redraw()
  })
  let away = false // looking at yourself from behind
  addEventListener('keydown', e => {
    if (root.hidden || !walking() || e.repeat || e.metaKey || e.ctrlKey || e.altKey || e.target.closest?.('input, select, textarea')) return
    const key = e.key.toLowerCase()
    if (tools[+key - 1]) take(tools[+key - 1])
    else if (key === 'f' && held === TORCH) light(!on)
    else if (key === 'v') { away = !away; scene.redraw() }
  })

  // ---------------------------------------------------------------- Each frame
  const me = { x: 0, y: 0, z: 0, vx: 0, vy: 0, vz: 0, on: true }, was = {}, how = { time: 0, stride: 0, speed: 0, air: 0, rise: 0 }
  let person, inside = false, look = Infinity, seen = [[0, 0, 0], [0, -1, 0]], shining = [[0, 0, 0], [0, -1, 0]], reach = 30, beam = { at: [0, 0, 0], to: [0, 0, -1], on: false }
  const tucked = () => !!scene.guests?.tucked?.() // in a cabinet: the camera isn't in your head
  const ahead = () => [Math.sin(cam.yaw) * Math.cos(cam.pitch), -Math.sin(cam.pitch), -Math.cos(cam.yaw) * Math.cos(cam.pitch)]
  // How it goes on moving its legs: far studs walked in dt seconds.
  function animate(dt, far, stands, rise) {
    if (!dt) return
    const share = 1 - Math.exp(-12 * dt)
    how.time += dt
    how.stride += far
    how.speed += (far / dt - how.speed) * share
    how.air += ((stands ? 0 : 1) - how.air) * share
    how.rise = rise
  }
  // What ViewLight.At finds: the strongest few lamps with no wall in between, as they burn now.
  function lamps(at) {
    const found = []
    for (const { x, y, z, range, color, brightness, aim, cone } of scene.lamps()) {
      const off = [at[0] - x, at[1] - y, at[2] - z], far = Math.hypot(...off)
      if (far >= range || !brightness) continue
      const edge = aim && far > 0.1 ? Math.max(0, Math.min(1, (off.reduce((sum, v, k) => sum + v * aim[k], 0) / far - cone) / Math.max(1 - cone, 1e-3))) : 1
      const much = brightness * edge * (1 - far / range) ** 2
      if (much > 0.005) found.push({ much, color, far, way: off.map(v => -v / far) })
    }
    const sum = [0, 0, 0], falls = [0, 0, 0]
    for (const { much, color, far, way } of found.sort((a, b) => b.much - a.much).slice(0, STRONGEST)) {
      if (far > 1.5 && walker.clear(at, way, far - 1.5) < far - 1.6) continue
      for (let k = 0; k < 3; k++) { sum[k] += color[k] * much; falls[k] -= way[k] * much }
    }
    const long = Math.hypot(...falls)
    return [sum, long > 1e-3 ? falls.map(v => v / long) : [0, -1, 0]]
  }

  return {
    lit, light, level, fire, helmet, beam: () => beam,
    flame() {
      if (!inside || held !== FLAME || tucked() || fire.power < 0.3) return
      return [...jet.Position.all, ...jet.z.by(-1).Unit.all, (scene.hatchlings?.config.get('Flame') ?? 28) * fire.power]
    },
    // One of the Theater's cast has hit them: thrown that way, the view flushes red, and at no health they come to at the start (LivesService).
    struck([x, z], much, cast) {
      me.vx += x * much; me.vz += z * much; me.vy = much * 0.3; me.on = false
      ouch.hidden = false
      ouch.getAnimations().forEach(a => a.cancel())
      ouch.animate([{ opacity: 0.75 }, { opacity: 0 }], { duration: 900, easing: 'ease-out' }).onfinish = () => { ouch.hidden = true }
      if (cast.health(0) > 0) return
      helmet.lose()
      cast.heal(0)
      scene.walk('Elevator')
    },
    enter() { raised = 0; look = Infinity; take_mouse(); scene.redraw() },
    step(dt, wish) {
      const here = walking()
      for (const el of [bar, prompt, reticle]) el.hidden = !here
      prompt.hidden ||= locked() || panel.trying()
      reticle.hidden ||= !locked() || tucked()
      root.classList.toggle('inside', here)
      const worn = helmet.step(dt, here && !away && !tucked())
      if (!here) {
        if (locked()) document.exitPointerLock()
        inside = false
        beam.on = scene.torch.on.value = false
        if (fire.alive || fire.power || fire.heat) { pressed = false; fire.clear(); burn(0, [0, 0, 0], [0, 0, -1], true) }
        panel.el.hidden = true
        map.draw({})
        const now = scene.guests?.person?.()
        if (now) animate(dt, person ? Math.min(2, Math.hypot(now.at[0] - person.at[0], now.at[2] - person.at[2])) : 0, true, 0)
        person = now
        return !!now
      }
      person = undefined
      // Something else moved the camera (a door they came in by, a cabinet, the monster): go on from there.
      if (!inside || cam.x !== was.x || cam.y !== was.y || cam.z !== was.z) Object.assign(me, { x: cam.x, y: cam.y - EYE, z: cam.z, vx: 0, vy: 0, vz: 0, on: true })
      inside = true
      let moved = false
      if (!scene.guests?.holds()) {
        const from = [me.x, me.z]
        moved = walker.step(me, scene.hatchlings?.stuck ? { x: 0, z: 0 } : wish, dt) // stuck: wrapped in web
        animate(dt, me.on ? Math.hypot(me.x - from[0], me.z - from[1]) : 0, me.on, me.vy)
        const y = me.y + EYE
        Object.assign(cam, { x: me.x, z: me.z, y: me.on && Math.abs(y - cam.y) < 3 ? cam.y + (y - cam.y) * (1 - Math.exp(-30 * dt)) : y }) // smooth over a step
        if (Math.abs(cam.y - y) < 0.005) cam.y = y; else moved = true
      }
      Object.assign(was, { x: cam.x, y: cam.y, z: cam.z })
      raised = Math.min(1, raised + dt / num('BlendTime'))
      const eye = [cam.x, cam.y, cam.z], way = ahead(), others = scene.guests?.players?.() || []
      map.draw({ held: held === MAP && !tucked(), at: eye, yaw: cam.yaw, others: others.map(p => p.at || p), dt })
      cam.back = tucked() ? 0 : away ? Math.max(BEHIND, walker.clear(eye, way.map(v => -v), BACK) - 0.6) : BEHIND
      // The beam goes from the lens to what is under the reticle.
      const far = Math.max(flash('AimMinDistance'), Math.min(flash('Range'), walker.clear(eye, way, flash('Range'))))
      reach += (far - reach) * (dt ? 1 - Math.exp(-flash('AimSpeed') * dt) : 0)
      beam.on = lit() && !tucked()
      if (beam.on) {
        const [x, y, z] = [0.68, -0.44, -2.1], [c, s] = [Math.cos(cam.pitch), Math.sin(cam.pitch)], [u, w] = [c * y + s * z, c * z - s * y] // the lens, seen from the eye
        beam.at = [eye[0] + Math.cos(cam.yaw) * x - Math.sin(cam.yaw) * w, eye[1] + u, eye[2] + Math.sin(cam.yaw) * x + Math.cos(cam.yaw) * w]
        const to = eye.map((v, k) => v + way[k] * reach - beam.at[k]), long = Math.hypot(...to)
        beam.to = to.map(v => v / long)
        scene.torch.at.value.set(...beam.at)
        scene.torch.to.value.set(...beam.to)
      }
      scene.torch.on.value = beam.on
      const burning = burn(dt, eye, way, away && !tucked())
      // The light on the arm.
      look += dt
      const night = scene.night()
      if (night && look >= LOOK) { look = 0; seen = lamps(eye) }
      const share = 1 - Math.exp(-SMOOTH * dt), next = shining.map((all, i) => all.map((v, k) => v + (seen[i][k] - v) * share)), settling = night && next[0].some((v, k) => Math.abs(v - seen[0][k]) > 0.004)
      shining = next
      return worn || moved || away || settling || burning || raised < 1 || Math.abs(far - reach) > 0.05 || !!(wish.x || wish.z || wish.jump)
    },
    draw(renderer, eye, night) {
      const here = walking(), third = here && away && !tucked(), at = person || third && { at: [me.x, me.y, me.z], yaw: cam.yaw }
      TORCH.glow(on)
      if (at) {
        const parts = pose(how), item = carried = held && hold.reach(parts, held)
        for (const name in body.parts) put(body.parts[name], parts[name])
        for (const tool of tools) if (tool !== held) body.group.remove(tool.group)
        if (held) { body.group.add(held.group); held.group.matrixAutoUpdate = false; put(held.group, item) }
        body.group.position.set(...at.at)
        body.group.rotation.y = -at.yaw
        sun.intensity = night ? 0.5 : 2
        sky.intensity = night ? 0.7 : 2.2
        renderer.render(world, eye)
      }
      if (here && fire.alive) flames.draw(renderer, eye, night ? AMBIENT.map((v, k) => Math.min(1, v + shining[0][k] * 0.5 + glow[k])) : [1, 1, 1])
      if (!here || third || tucked()) return
      const full = [0, 1, 2].map(k => night ? (AMBIENT[k] + shining[0][k] * num('LampGain') + (lit() ? num('TorchGlow') : 0) + glow[k]) * EXPOSURE + num('Darkest') : 1)
      const falls = new THREE.Vector3(...(night ? shining[1] : [-0.3, -0.85, -0.4])).negate().applyQuaternion(eye.quaternion.clone().invert())
      helmet.bend(renderer, eye)
      if (held) drawArm(renderer, eye, full, falls)
      helmet.draw(renderer, full, falls)
    },
  }
  function drawArm(renderer, eye, full, falls) {
    const halfWidth = Math.tan(eye.fov * Math.PI / 360) * eye.aspect, all = hold.arm(held, halfWidth, LIFT * (1 - raised) ** 2, held === FLAME ? fire.nudge() : undefined)
    put(hand, all.hand)
    put(fore, all.fore)
    for (const tool of tools) if (tool !== held) arm.remove(tool.group)
    arm.add(held.group)
    held.group.matrixAutoUpdate = false
    put(held.group, all.item)
    // HoldController._light: what reaches the eye, turned into brightness as a ViewportFrame needs it.
    const shade = share => full.map(v => Math.min(1, Math.min(v, 1) ** (1 / GAMMA) * share))
    ambient.color.setRGB(...shade(num('Fill')))
    side.color.setRGB(...shade(num('Shine')))
    ambient.intensity = side.intensity = Math.PI
    side.position.copy(falls)
    Object.assign(lens, { fov: eye.fov, aspect: eye.aspect })
    lens.updateProjectionMatrix()
    renderer.clearDepth()
    renderer.render(layer, lens)
  }
}

// ---------------------------------------------------------------- The helmet
// The space suit's helmet round your eyes: Components/Helmet, HelmetHud and HelmetController. Its shape, its wear, its
// sway and what its instruments say are the game's own Luau. Its thick glass bends a copy of what is drawn so far, and
// what you hold is outside, behind the frame.
//
//   helmet.on                       you are wearing it, and it is drawn        helmet.hang     how far its middle is from the screen's
//   helmet.web(strands, share, film)     the web on its glass (hatchlings.mjs)        helmet.lose()   a life lost: a crack
//   helmet.step(dt, own) -> whether it is worn       own: you look out of your own head
//   helmet.bend(renderer, eye), then what you hold, then helmet.draw(renderer, light, falls)
//   helmet.show({ lives, near } or nothing)     instead of what is true
const HELMET_FILES = ['HelmetConfig', 'HelmetPaint', 'HelmetReadout', 'HelmetShape', 'HelmetSway', 'LivesConfig', 'RoomName', 'WebVeil'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const SIZES = { Metal: 256, Rubber: 128, Cloth: 256, Glass: 1024, Fog: 256 }, PANE = 1024, FIELD = Math.tan(35 * Math.PI / 180)
const LENS = [74, 88, 94].map(v => v / 255), CRACK = '226 236 240', LAMP = [[58, 12, 8], [255, 62, 34]].map(c => c.map(v => v / 255)), GROUND = '#100b06', FINE = 1100
const REACH = 0.19 // screen heights the thick glass moves what is behind it, at most: as Roblox's Glass does it, by eye
const SWARMS = new Set(['Hunt', 'Circle', 'Leap', 'Hold'])

export function createHelmet(scene, sources) {
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const file = shared(), config = file('HelmetConfig'), Paint = file('HelmetPaint'), Shape = file('HelmetShape'), Readout = file('HelmetReadout'), Sway = file('HelmetSway'), WebVeil = file('WebVeil'), roomName = file('RoomName')
  const { cam, root } = scene, num = name => config.get(name), one = (module, name) => (...all) => R.first(module.get(name)(...all)), deg = 180 / Math.PI, FULL = file('LivesConfig').get('Lives')
  const rgb = name => WebVeil.get('Colors').get(name).arr, sway = one(Sway, 'New')(), OUT = Readout.get('Out')

  // Its pictures, a few rows at a time.
  const looks = {}, jobs = Object.entries(SIZES).map(([look, size]) => ({ look, size, paint: one(Paint, 'New')(look, size, 7) }))
  function work() {
    const till = performance.now() + 8, [job] = jobs
    while (performance.now() < till) if (R.is(one(Paint, 'Rows')(job.paint, 1))) {
      const pixels = job.paint.get('Color'), data = new Uint8Array(job.size * job.size * 4)
      for (let k = 0; k < data.length; k++) data[k] = pixels.getUint8(k)
      const all = looks[job.look] = new THREE.DataTexture(data, job.size, job.size)
      Object.assign(all, { wrapS: THREE.RepeatWrapping, wrapT: THREE.RepeatWrapping, magFilter: THREE.LinearFilter, minFilter: THREE.LinearMipmapLinearFilter, generateMipmaps: true, anisotropy: 4, needsUpdate: true })
      jobs.shift()
      break
    }
    if (jobs.length) setTimeout(work, 4); else scene.redraw()
  }

  // Seen from the eye: everything hangs in a group that sways.
  const front = new THREE.Scene(), back = new THREE.Scene(), sight = new THREE.PerspectiveCamera(70, 1, 0.02, 5), hat = new THREE.Group(), glass = new THREE.Group()
  const ambient = new THREE.AmbientLight(), side = new THREE.DirectionalLight(), lamp = new THREE.PointLight(new THREE.Color(...LAMP[1]), 0, 1.6, 1)
  hat.rotation.order = glass.rotation.order = 'YXZ'
  front.add(ambient, side, side.target, hat)
  back.add(glass)
  const pane = document.createElement('canvas'), pen = pane.getContext('2d'), spun = new THREE.CanvasTexture(pane)
  pane.width = pane.height = PANE
  spun.flipY = false
  let behind = new THREE.FramebufferTexture(1, 1)
  const bends = new THREE.ShaderMaterial({
    depthTest: false, depthWrite: false, side: THREE.DoubleSide,
    uniforms: { behind: { value: behind }, size: { value: new THREE.Vector2() }, reach: { value: REACH }, thick: { value: 0 }, tint: { value: new THREE.Color(...LENS) } },
    vertexShader: 'attribute float strength; varying vec2 lean; varying float much; void main() { lean = normal.xy; much = strength; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: 'uniform sampler2D behind; uniform vec2 size; uniform float reach, thick; uniform vec3 tint; varying vec2 lean; varying float much; void main() { vec2 at = gl_FragCoord.xy / size + lean * reach * vec2(size.y / size.x, 1.0); gl_FragColor = vec4(texture2D(behind, at).rgb * mix(vec3(1.0), tint * 1.9, much * thick), 1.0); }',
  })
  const clear = (map, more) => new THREE.MeshLambertMaterial({ map, transparent: true, depthWrite: false, side: THREE.DoubleSide, ...more })
  const parts = {}
  let shaped = '', cracks = -1, drawn = 0
  function shape(aspect) {
    const key = [...config.get('Shape').list().map(num), num('Radius'), aspect.toFixed(2)].join()
    if (key === shaped) return
    shaped = key
    for (const part of Object.values(parts)) { part.geometry.dispose(); part.removeFromParent() }
    for (const piece of one(Shape, 'Make')(config, FIELD, aspect).arr) {
      const name = piece.get('Name'), look = piece.get('Look'), all = new THREE.BufferGeometry(), put = (as, from, n) => all.setAttribute(as, new THREE.Float32BufferAttribute(piece.get(from).arr, n))
      put('position', 'P', 3); put('normal', 'N', 3); put('uv', 'UV', 2)
      if (piece.get('A')) put('strength', 'A', 1)
      all.setIndex(piece.get('F').arr.map(v => v - 1))
      const make = (as, material, order = 0) => { const part = parts[as] = Object.assign(new THREE.Mesh(all, material), { renderOrder: order, frustumCulled: false }); (as === 'Lens' ? glass : hat).add(part) }
      if (name === 'Lens') make(name, bends)
      else if (name === 'Web') { make('Film', parts.Film?.material || clear(null, { color: new THREE.Color(...rgb('Silk').map(v => v / 255)), opacity: 0 }), 3); make(name, parts.Web?.material || clear(spun), 4) }
      else if (name === 'Glass') { make(name, parts.Glass?.material || clear(looks.Glass), 1); make('Fog', parts.Fog?.material || clear(looks.Fog, { opacity: 0 }), 2) }
      else make(name, parts[name]?.material || new THREE.MeshLambertMaterial({ map: looks[look], side: THREE.DoubleSide }))
    }
    cracks = -1
    fit(aspect)
  }

  // The web and the cracks, line by line, in screen heights from its middle.
  function line(s, part, color) {
    pen.lineWidth = Math.max(s.get('Thick'), 1 / PANE)
    pen.strokeStyle = `rgb(${color} / ${s.get('Alpha')})`
    pen.beginPath()
    pen.moveTo(s.get('X0'), s.get('Y0'))
    pen.lineTo(s.get('X0') + (s.get('X1') - s.get('X0')) * part, s.get('Y0') + (s.get('Y1') - s.get('Y0')) * part)
    pen.stroke()
  }
  let strands, share = 0
  function glaze(aspect, many) {
    if (cracks === many && drawn === share) return
    const [wide, high] = R.all(Shape.get('Pane')(config, FIELD, aspect))
    pen.setTransform(1, 0, 0, 1, 0, 0)
    pen.clearRect(0, 0, PANE, PANE)
    pen.setTransform(FIELD * PANE / wide, 0, 0, FIELD * PANE / high, PANE / 2, PANE / 2)
    for (let n = 1; n <= many; n++) for (const c of one(Shape, 'Cracks')(1, n).arr) line(c, 1, CRACK)
    const silk = rgb('Silk').join(' '), thread = rgb('Thread').join(' ')
    if (share > 0) for (const s of strands) { const part = one(WebVeil, 'Part')(s, share); if (part > 0) line(s, part, s.get('Band') ? silk : thread) }
    cracks = many
    drawn = share
    spun.needsUpdate = true
  }

  // The instruments, and the lamp: HelmetHud.
  function screen(name) {
    const at = Readout.get('Places').get(name), el = document.createElement('canvas'), all = new THREE.CanvasTexture(el), glows = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: all }))
    el.width = Math.round(at.get('Wide') * FINE)
    el.height = Math.round(at.get('High') * FINE)
    hat.add(glows)
    return { pen: el.getContext('2d'), w: el.width, h: el.height, all, glows }
  }
  const suit = screen('Suit'), deeds = screen('Work'), bulb = new THREE.Mesh(new THREE.SphereGeometry(0.5, 20, 14), new THREE.MeshLambertMaterial())
  hat.add(bulb, lamp)
  function fit(aspect) {
    for (const [name, part] of [['Suit', suit.glows], ['Work', deeds.glows], ['Lamp', bulb]]) {
      const at = one(Readout, 'Spot')(name, aspect), p = R.all(Shape.get('Place')(at.get('X'), at.get('Y'), OUT)), [w, h] = [at.get('Wide') * -p[2], at.get('High') * -p[2]]
      part.position.set(...p)
      if (part === bulb) { part.scale.setScalar(w); lamp.position.copy(part.position); continue }
      part.scale.set(w, h, 1)
      part.quaternion.setFromRotationMatrix(new THREE.Matrix4().lookAt(new THREE.Vector3(), part.position, part.up)) // it faces the eye
      part.position.multiplyScalar(1 - 0.002 / OUT)
    }
  }
  const write = (pen, text, x, y, size, align, most) => { pen.font = `${size}px 'Roboto Mono', ui-monospace, Menlo, monospace`; pen.textAlign = align; pen.textBaseline = 'middle'; pen.fillText(text, x, y, most) }
  function read(lives, near, room) {
    const tone = `rgb(${one(Readout, 'Tone')(lives, FULL).arr.join(' ')})`
    for (const { pen, w, h, glows } of [suit, deeds]) { pen.fillStyle = GROUND; pen.fillRect(0, 0, w, h); pen.fillStyle = pen.strokeStyle = tone; glows.material.color.setScalar(num('Glow')) }
    {
      const { pen, w, h } = suit, trace = one(Readout, 'Trace')(beats, 45).arr
      pen.lineWidth = 5
      pen.lineJoin = 'round'
      pen.beginPath()
      trace.forEach((v, k) => pen.lineTo((0.03 + 0.94 * k / 44) * w, (0.08 + 0.56 * (0.72 - v * 0.62)) * h))
      pen.stroke()
      pen.lineWidth = 2
      for (let k = 0; k < FULL; k++) {
        const box = [k / FULL * 0.62 * w + 14, 0.74 * h, 0.62 / FULL * w - 10, 0.16 * h]
        if (k < lives) pen.fillRect(...box); else { pen.globalAlpha = 0.5; pen.strokeRect(...box); pen.globalAlpha = 1 }
      }
      write(pen, Math.floor(one(Readout, 'Rate')(config, near)), 0.97 * w, 0.82 * h, 52, 'right')
    }
    {
      const { pen, w, h } = deeds
      for (const mark of one(Readout, 'Compass')((cam.yaw * deg % 360 + 360) % 360).arr) {
        const x = (0.5 + mark.get('At') / 2) * w, text = mark.get('Text')
        pen.fillRect(x - 1.5, 0.12 * 0.46 * h, 3, (text ? 0.26 : 0.16) * 0.46 * h)
        if (text) write(pen, text, x, 0.44 * 0.46 * h + 17, 32, 'center')
      }
      pen.fillRect(w / 2 - 2.5, 0, 5, 0.1 * h)
      pen.globalAlpha = 0.4
      pen.fillRect(0.03 * w, 0.5 * h, 0.94 * w, 2)
      pen.globalAlpha = 1
      write(pen, room && one(Readout, 'Room')(R.first(roomName(room))), 0.03 * w, 0.75 * h, 34, 'left', 0.6 * w) // (what is restored is only counted in a night)
    }
    suit.all.needsUpdate = deeds.all.needsUpdate = true
    const alarm = one(Readout, 'Alarm')(beats, near > 0 ? Math.max(pulse, 0.1) : 0)
    bulb.material.color.setRGB(0, 0, 0)
    bulb.material.emissive.setRGB(...LAMP[0].map((v, k) => v + (LAMP[1][k] - v) * alarm))
    lamp.intensity = alarm * 0.9
  }

  // How near what hunts already is: HelmetController._hunter.
  function hunter() {
    let least = Infinity
    const from = (x, y, z) => { least = Math.min(least, Math.hypot(x - cam.x, y - cam.y, z - cam.z)) }, ball = scene.guests?.ball?.()
    if (ball?.hunts) from(...ball.at)
    for (const m of scene.mascots?.cast.members || []) if (m.get('State') === 'Hunt') from(m.get('X'), m.get('Y'), m.get('Z'))
    for (const s of scene.hatchlings?.hatchery.spiders || []) if (SWARMS.has(s.get('Phase'))) from(s.get('X'), s.get('Y'), s.get('Z'))
    return one(Readout, 'Near')(config, least < Infinity ? least : undefined)
  }

  const panel = createPanel(root, undefined, () => scene.redraw(), 'Helmet')
  panel.add('Its shape, its sway, its glass', 'HelmetConfig', config, shared()('HelmetConfig'), 'helmet')
  panel.tick('Wear it', config, 'On')
  let was, pulse = 0, beats = 0, breath = 0, look = 0, near = 0, lost = 0, alive = true, shown
  const wide = () => canvasOf.clientWidth / Math.max(1, canvasOf.clientHeight), canvasOf = root.querySelector('canvas')
  const helmet = {
    on: false, hang: [0, 0], config,
    show(what) { shown = what; scene.redraw() },
    lose() { lost = (lost + 1) % FULL }, // (nobody only watches here: after the last life they start over)
    level() { lost = 0 },
    web(all, much, film) { strands = all; share = much; if (parts.Film) parts.Film.material.opacity = film },
    step(dt, own) {
      panel.hidden = !scene.walking()
      if (own && jobs.length && !helmet.begun) { helmet.begun = true; work() }
      helmet.on = own && !jobs.length && num('On')
      if (!helmet.on) { was = undefined; return false }
      shape(wide())
      const now = [cam.yaw * deg, -cam.pitch * deg, cam.x, cam.z], from = was || now
      was = now
      let right = ((now[0] - from[0] + 180) % 360 + 360) % 360 - 180, up = now[1] - from[1], walked = Math.hypot(now[2] - from[2], now[3] - from[3])
      if (Math.abs(right) > 60 || Math.abs(up) > 60 || walked > 60) right = up = walked = 0
      Sway.get('Step')(sway, config, right, up, walked, dt)
      for (const group of [hat, glass]) { group.position.set(sway.get('X'), sway.get('Y'), 0); group.rotation.set(sway.get('Pitch') / deg, sway.get('Yaw') / deg, sway.get('Roll') / deg) }
      helmet.hang = ['Yaw', 'Pitch'].map(k => -Math.tan(sway.get(k) / deg) / (2 * FIELD))
      const health = scene.guests?.health?.() ?? 1
      if (health <= 0 && alive) helmet.lose()
      alive = health > 0
      look += dt
      if (look > LOOK) { look = 0; near = hunter() }
      const close = shown ? shown.near : near, lives = shown ? shown.lives : FULL - lost
      pulse += (close - pulse) * (1 - Math.exp(-1.5 * dt))
      beats += one(Readout, 'Rate')(config, pulse) / 60 * dt
      breath += dt / num('BreathTime') * (1 + 1.4 * pulse)
      read(lives, close > 0 ? Math.max(pulse, 0.1) : 0, scene.room?.() || '')
      glaze(wide(), Math.max(0, FULL - lives))
      parts.Glass.material.opacity = num('Wear')
      parts.Fog.material.opacity = Math.max(0, num('Fog') * (0.55 + 0.45 * Math.sin(breath * 2 * Math.PI) + 0.35 * pulse))
      return true
    },
    bend(renderer, eye) {
      if (!helmet.on) return
      Object.assign(sight, { fov: eye.fov, aspect: eye.aspect })
      sight.updateProjectionMatrix()
      const size = renderer.getDrawingBufferSize(bends.uniforms.size.value)
      if (behind.image.width !== size.x || behind.image.height !== size.y) { behind.dispose(); behind = bends.uniforms.behind.value = new THREE.FramebufferTexture(size.x, size.y); behind.minFilter = behind.magFilter = THREE.LinearFilter }
      bends.uniforms.thick.value = num('Thick')
      renderer.copyFramebufferToTexture(behind)
      renderer.render(back, sight)
    },
    draw(renderer, light, falls) {
      if (!helmet.on) return
      ambient.color.setRGB(...light.map(v => Math.min(1.2, v) * 0.55))
      side.color.setRGB(...light.map(v => Math.min(1.2, v) * 0.6))
      ambient.intensity = side.intensity = Math.PI
      side.position.copy(falls)
      renderer.clearDepth()
      renderer.render(front, sight)
    },
  }
  return helmet
}
