// Walking inside as the game plays: out of your own head, the mouse locked to the middle, a reticle, and your arm holding
// the flashlight or a key. The body is an R15 (avatar.mjs), it walks as a Humanoid does (walker.mjs), and the arm goes where
// the game's own HoldPose.lua puts it.
//
//   scene.player = await createFirstPerson(scene)     scene: from createScene (scene.js), which then calls
//     .step(dt, wish) -> whether it still moves     .draw(renderer, eye, night)     .level(L)
//   player.enter()        whoever walks in: takes the mouse (from a click)
//   player.lit()          whether their flashlight is on, and in their hand     player.light(on)
//   player.beam()         { at, to, on }: from where it shines, and which way
//
// Your own arm isn't in the museum. It is drawn over it by a camera of its own, as the game's HeldView does it in a
// ViewportFrame: no wall cuts into it, and its light is one colour from all round and one from a side (ViewLight).
import * as THREE from '/vendor/three/three.module.js'
import { createHold, EYE, HOLD_FILES, PARTS, pose } from '/avatar.mjs'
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
function keyShape(parts) {
  const group = new THREE.Group()
  for (const { size: [w, h, d], at, color, kind } of parts) {
    // Roblox's cylinder lies along x, and its wedge is high at the back.
    const shape = kind === 'round' ? new THREE.CylinderGeometry(d / 2, d / 2, w, 28).rotateZ(Math.PI / 2) : kind === 'wedge' ? new THREE.ExtrudeGeometry(new THREE.Shape([[-d / 2, -h / 2], [d / 2, -h / 2], [d / 2, h / 2]].map(p => new THREE.Vector2(...p))), { depth: w, bevelEnabled: false }).translate(0, 0, -w / 2).rotateY(-Math.PI / 2) : new THREE.BoxGeometry(w, h, d)
    const part = thing(shape, paint(color))
    put(part, at)
    group.add(part)
  }
  return { group, glow() { } }
}

export async function createFirstPerson(scene) {
  const hold = createHold(Object.fromEntries(await Promise.all(HOLD_FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  }))))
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
  let tools = [TORCH], held = TORCH, on = flash('StartOn'), raised = 0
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
    tools = [TORCH, ...(L?.locks || []).map(({ name, color }) => { const id = name[0].toUpperCase() + name.slice(1), key = hold.key(id); return { name: `${id} key`, color, ...key, ...keyShape(key.parts) } })]
    held = was && (tools.find(t => t.name === was) || TORCH)
    list()
  }
  const lit = () => on && held === TORCH
  function light(yes) { on = yes; scene.redraw() }

  // ---------------------------------------------------------------- The mouse and the keys
  const locked = () => document.pointerLockElement === canvas
  const take_mouse = () => { if (!locked()) Promise.resolve(canvas.requestPointerLock()).catch(() => { }) } // refused for a second after Esc: the next click does it
  document.addEventListener('pointerlockchange', () => { root.classList.toggle('locked', locked()); scene.redraw() })
  canvas.addEventListener('pointerdown', e => {
    if (!walking() || e.button) return
    if (!locked()) return take_mouse()
    if (held === TORCH && !tucked()) light(!on) // a click switches it, as in the game
  })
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
    lit, light, level, beam: () => beam,
    enter() { raised = 0; look = Infinity; take_mouse(); scene.redraw() },
    step(dt, wish) {
      const here = walking()
      for (const el of [bar, prompt, reticle]) el.hidden = !here
      prompt.hidden ||= locked()
      reticle.hidden ||= !locked() || tucked()
      root.classList.toggle('inside', here)
      if (!here) {
        if (locked()) document.exitPointerLock()
        inside = false
        beam.on = scene.torch.on.value = false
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
        moved = walker.step(me, wish, dt)
        animate(dt, me.on ? Math.hypot(me.x - from[0], me.z - from[1]) : 0, me.on, me.vy)
        const y = me.y + EYE
        Object.assign(cam, { x: me.x, z: me.z, y: me.on && Math.abs(y - cam.y) < 3 ? cam.y + (y - cam.y) * (1 - Math.exp(-30 * dt)) : y }) // smooth over a step
        if (Math.abs(cam.y - y) < 0.005) cam.y = y; else moved = true
      }
      Object.assign(was, { x: cam.x, y: cam.y, z: cam.z })
      raised = Math.min(1, raised + dt / num('BlendTime'))
      const eye = [cam.x, cam.y, cam.z], way = ahead()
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
      // The light on the arm.
      look += dt
      const night = scene.night()
      if (night && look >= LOOK) { look = 0; seen = lamps(eye) }
      const share = 1 - Math.exp(-SMOOTH * dt), next = shining.map((all, i) => all.map((v, k) => v + (seen[i][k] - v) * share)), settling = night && next[0].some((v, k) => Math.abs(v - seen[0][k]) > 0.004)
      shining = next
      return moved || away || settling || raised < 1 || Math.abs(far - reach) > 0.05 || !!(wish.x || wish.z || wish.jump)
    },
    draw(renderer, eye, night) {
      const here = walking(), third = here && away && !tucked(), at = person || third && { at: [me.x, me.y, me.z], yaw: cam.yaw }
      TORCH.glow(on)
      if (at) {
        const parts = pose(how), item = held && hold.reach(parts, held)
        for (const name in body.parts) put(body.parts[name], parts[name])
        for (const tool of tools) if (tool !== held) body.group.remove(tool.group)
        if (held) { body.group.add(held.group); held.group.matrixAutoUpdate = false; put(held.group, item) }
        body.group.position.set(...at.at)
        body.group.rotation.y = -at.yaw
        sun.intensity = night ? 0.5 : 2
        sky.intensity = night ? 0.7 : 2.2
        renderer.render(world, eye)
      }
      if (!here || third || tucked() || !held) return
      const halfWidth = Math.tan(eye.fov * Math.PI / 360) * eye.aspect, all = hold.arm(held, halfWidth, LIFT * (1 - raised) ** 2)
      put(hand, all.hand)
      put(fore, all.fore)
      for (const tool of tools) if (tool !== held) arm.remove(tool.group)
      arm.add(held.group)
      held.group.matrixAutoUpdate = false
      put(held.group, all.item)
      // HoldController._light: what reaches the eye, turned into brightness as a ViewportFrame needs it.
      const full = [0, 1, 2].map(k => night ? (AMBIENT[k] + shining[0][k] * num('LampGain') + (lit() ? num('TorchGlow') : 0)) * EXPOSURE + num('Darkest') : 1)
      const shade = share => full.map(v => Math.min(1, Math.min(v, 1) ** (1 / GAMMA) * share))
      ambient.color.setRGB(...shade(num('Fill')))
      side.color.setRGB(...shade(num('Shine')))
      ambient.intensity = side.intensity = Math.PI
      side.position.set(...(night ? shining[1] : [-0.3, -0.85, -0.4])).negate().applyQuaternion(eye.quaternion.clone().invert())
      Object.assign(lens, { fov: eye.fov, aspect: eye.aspect })
      lens.updateProjectionMatrix()
      renderer.clearDepth()
      renderer.render(layer, lens)
    },
  }
}
