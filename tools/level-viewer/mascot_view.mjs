// The Theater's cast in the 3D view, as the game has them: three pneumatic stage-show figures (a dodo, an owl usher and
// a maestro). What they do is CastMind.lua (cast.mjs): off until someone comes in, performing, patrolling the museum one
// at a time, attacking whoever they find. How they look doing it is the teardown's own (tools/animatronic: cast.js lists
// them, each built from code and posed from time on a tape), and how a pose becomes a figure that walks is the game's
// (Components/Mascot.lua): it glides between the places it is given, a tape that walks goes on as far as the figure
// does, one tape runs into the next, and the post it is docked to stays on its mark. Their shells are the
// game's smooth meshes, which fire eats holes into (Machines/Skin.lua), or, that switched off, the teardown's own, and scales that
// fire takes one by one; their eyes glow by what they do (Machines/Shell.lua). check_machines.mjs holds the game's plain copies of the figures to these models.
//
//   const mascots = await createMascots(scene, mapOf)    scene: scene.js's; mapOf: createCast's (cast.mjs)
//   mascots.frame(dt, night, stages, L, people, shut) -> whether any moves    stages: [{ x, y, z, face }], the middle of each
//                                        stage's top; L: the layout; people, shut: as hatchlings.frame's, people[0] whoever walks inside
//   mascots.draw(renderer, eye)
//   mascots.show(cast)                   shows this one (cast.mjs: the night simulator's), which someone else steps; undefined: its own again
//   mascots.cast                         the one that is shown
//   mascots.burn(n) -> 0 to 1            set by burning.mjs: how much of the nth has burnt
//   mascots.at(n) -> [x, y, z]           its feet as drawn, .yaw(n): the way it faces
import * as THREE from '/vendor/three/three.module.js'
import { CAST } from '/animatronic/cast.js'
import { CAST_STUD as STUD } from '/animatronic/machine.js'
import { createRoblox } from '/roblox.mjs'
import { CAST_FILES, createCast } from '/cast.mjs'
import { createPanel } from '/eggs.mjs'
import { createFlock, createSkin } from '/figure_view.mjs'
import { R, table } from '/luau.mjs'

const NEAR = 140 // studs: they move for a camera this near; further off they stay as they were drawn last (MascotConfig.Far)
const SLOW = 0.1 // seconds a frame counts for, at most
const JUMP = 12, WALKS = 0.1, STANDS = 0.3, TURNS = 1.6 // Mascot.lua's
const COOLS = 0.8 // seconds for the embers on one to go dark: Mascot.lua's
const BARE = { Dodo: 'DodoFigure', Owl: 'OwlFigure', Maestro: 'MaestroFigure' }
const SWELL = 1.04 // what glows is drawn over the model's own part, a little larger
const WHOLE = { head: 1, body: 1, legs: 1 }
const ORDERS = [['By themselves'], ['Off', 'Off'], ['Perform', 'Show'], ['Patrol', 'Patrol'], ['Attack', 'Hunt'], ['Back to the stage', 'Return']]
const NONE = []

export const blend = (a, b, share) => share >= 1 ? b : { ...b, x: b.x.map((v, k) => a.x[k] + (v - a.x[k]) * share), ang: Object.fromEntries(Object.entries(b.ang).map(([id, v]) => [id, a.ang[id] + (v - a.ang[id]) * share])), root: { ...b.root, y: (a.root.y || 0) + ((b.root.y || 0) - (a.root.y || 0)) * share } }

export async function createMascots(scene, mapOf) {
  const sources = Object.fromEntries(await Promise.all([...CAST_FILES, ...['Machines/Figure', 'Machines/Shell', 'Machines/Skin', ...Object.values(BARE).map(f => `Machines/${f}`)].map(f => `ReplicatedStorage/Shared/${f}.lua`)].map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const own = createCast(shared(), mapOf), { config, mind } = own, defaults = shared()('MascotConfig').get('Mind')
  const panel = createPanel(scene.root, undefined, () => scene.redraw(), 'Stage cast')
  const machines = shared(), Shell = machines('Machines/Shell'), Skin = machines('Machines/Skin'), Figure = machines('Machines/Figure'), burnt = config.get('Burn'), glow = config.get('Glow')
  const orders = document.createElement('p'), now = document.createElement('p')
  orders.append(...ORDERS.map(([textContent, state]) => Object.assign(document.createElement('button'), { textContent, onclick: () => { cast.order(state); scene.redraw() } })), Object.assign(document.createElement('button'), { textContent: 'One sets off', title: 'As if the night were well on: one leaves the stage now', onclick: () => { cast.one(); scene.redraw() } }))
  const smooth = Object.assign(document.createElement('input'), { type: 'checkbox', checked: config.get('Skin').get('Smooth'), onchange: () => { config.get('Skin').set('Smooth', smooth.checked); for (const a of actors) a.pose = undefined; scene.redraw() } }), tick = document.createElement('label')
  tick.append(smooth, ' Smooth skins')
  panel.append(now, orders, tick)
  panel.add('What they do', 'MascotConfig', mind, defaults, 'cast', false)
  for (const [title, name] of [['How they burn', 'Burn'], ['How they glow', 'Glow']]) { config.get(name).set('Sliders', config.get(`${name}Sliders`)); panel.add(title, `MascotConfig.${name}`, config.get(name), shared()('MascotConfig').get(name), `cast${name}`, false) }

  const world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2)
  const fill = new THREE.DirectionalLight('#ffffff', 0.9) // from the other side, so that a figure with its back to the sun still shows its face
  const lamp = new THREE.SpotLight('#fff0d7', 0, 100, 0.5, 0.6, 0) // the flashlight of whoever walks inside
  const blaze = new THREE.PointLight('#ff8e38', 0, 26, 1) // of one that burns
  sun.position.set(90, 260, 120)
  fill.position.set(-90, 120, -120)
  world.add(sun, sky, fill, lamp, lamp.target, blaze)
  const spots = []
  let cast = own, layout, shown, members = NONE, actors = NONE, time = 0

  function build(L, stages) {
    for (const a of actors) { world.remove(a.figure.root, a.post); a.scaled?.dispose(); a.skin.dispose(); a.lamps.dispose() }
    actors = (stages.length ? L?.cast || NONE : NONE).map(c => {
      const F = CAST.find(F => F.id === c.figure.toLowerCase()), figure = F.build(THREE, { flat: true }), post = new THREE.Group(), yaw = Math.atan2(c.fx, c.fz) // built looking along +z
      post.add(...figure.root.children.filter(o => o !== figure.walk)) // its dock
      for (const o of [figure.root, post]) { o.scale.setScalar(1 / STUD); o.position.set(c.x, c.y, c.z); o.rotation.y = yaw; world.add(o) } // they are built in metres
      const def = machines(`Machines/${BARE[c.figure]}`), shell = R.first(Shell.get('Of')(def, burnt)), input = table(Array(R.first(Figure.get('Inputs')(def))).fill(0)), spot = table(Array(12).fill(0))
      const parts = (of, list, scale = 1 / STUD) => R.first(Figure.get('Parts')(of, input, spot, scale, 0, list))
      const lit = parts(shell.get('Lamps')), lamps = createFlock(world, lit, 1)
      const made = R.first(Skin.get('Of')(def, config.get('Skin'), burnt.get('First'))), skin = createSkin(world, Skin, made), costume = []
      figure.root.traverse(o => { if (o.userData.region) costume.push(o) })
      return { made, skin, costume, shell, input, spot, parts, lit, lamps, shine: R.first(Shell.get('Shine')()), hot: 0, alight: false, state: 'Off', F, figure, post, at: [c.x, c.y, c.z], face: yaw, home: c, tape: undefined, walked: 0, idle: 0, stood: 0, from: undefined, pose: undefined, share: 1, burnt: 0, burn: 0 }
    })
    while (spots.length < stages.length) { const spot = new THREE.SpotLight('#ffe2b0', 0, 70, 0.52, 0.6, 0); world.add(spot, spot.target); spots.push(spot) }
    spots.forEach((spot, k) => {
      const s = stages[k]
      if (!(spot.visible = !!s)) return
      spot.position.set(s.x + s.face[0] * 9, s.y + 28, s.z + s.face[1] * 9)
      spot.target.position.set(s.x, s.y + 6, s.z)
      spot.target.updateMatrixWorld()
    })
  }

  // One of them, a frame on: Mascot.Step. m: CastMind's member, if anybody has been about yet.
  function step(a, m, dt) {
    const { kin } = a.F, to = m ? [m.get('X'), m.get('Y'), m.get('Z')] : a.at, face = m ? Math.PI / 2 - m.get('Face') : a.face
    const was = a.at
    let off = ((face - a.face + Math.PI) % (2 * Math.PI) + 2 * Math.PI) % (2 * Math.PI) - Math.PI
    if (Math.hypot(...to.map((v, k) => v - was[k])) > JUMP) { a.at = to; a.face = face; off = 0; a.idle = 0 } else {
      const share = 1 - Math.exp(-config.get('Follow') * dt)
      a.at = was.map((v, k) => v + (to[k] - v) * share)
      off *= share
      a.face += off
    }
    const jumped = Math.hypot(a.at[0] - was[0], a.at[2] - was[2]) > JUMP, stepped = jumped ? 0 : Math.hypot(a.at[0] - was[0], a.at[2] - was[2]) + Math.abs(off) * TURNS
    a.idle = stepped > 0.6 * dt ? 0 : a.idle + dt
    let tape = m ? m.get('Tape') : '', t = m && m.get('State') !== 'Show' ? m.get('Since') : time
    const goes = C => C && C.loop && C.pace > WALKS
    let walks = goes(kin.CLIPS[tape])
    if (walks && a.idle > STANDS) { tape = config.get('Stands'); walks = false; t = a.stood += dt } else a.stood = 0
    if (tape !== a.tape) { a.share = a.pose ? 0 : 1; a.from = a.pose; a.tape = tape; a.walked = 0 }
    a.walked += stepped
    const C = kin.CLIPS[tape], far = a.burn - a.burnt, was0 = a.hot
    let changed = R.first(Shell.get('Ease')(glow, a.shine, m ? m.get('State') : 'Off', dt)) || far !== 0
    a.burnt = a.burn <= 0 || far < 0.002 ? a.burn : a.burnt + far * (1 - Math.exp(-burnt.get('Follow') * dt))
    a.hot = Math.max(0, Math.min(1, a.hot + (a.alight ? dt : -dt) / COOLS))
    changed ||= a.hot > 0 || was0 > 0
    if (!C && a.share >= 1 && a.pose && !changed && stepped < 1e-4) return false
    let pose, ahead = 0
    if (!C) { const { Tape, At } = Object.fromEntries(config.get('Off').entries()); pose = kin.poseAt(Tape, At); pose = { ...pose, bits: pose.bits.map(() => 0) } } else {
      if (walks) t = a.walked * STUD / C.pace
      pose = kin.poseAt(tape, t)
      if (walks) ahead = (pose.root.z - C.pace * t) / STUD
    }
    a.share = Math.min(1, a.share + dt / Math.max(config.get('Blend'), 0.01))
    const share = a.share ** 2 * (3 - 2 * a.share)
    a.pose = a.from ? blend(a.from, pose, share) : pose
    ahead *= share
    a.figure.update(a.pose, { shell: WHOLE, damage: a.burnt > 0 ? a.F.DAMAGE.length - 1 : 0 })
    if (config.get('Skin').get('Smooth')) for (const o of a.costume) o.visible = false
    a.figure.root.position.set(a.at[0] + Math.sin(a.face) * ahead, a.at[1], a.at[2] + Math.cos(a.face) * ahead)
    a.figure.root.rotation.y = a.face
    dress(a)
    return true
  }

  // Its skin, or its scales while it has burnt, and what glows: Mascot.lua's.
  function dress(a) {
    const { kin } = a.F, joints = kin.JOINTS.length, at = a.figure.root.position
    kin.JOINTS.forEach((j, k) => { a.input.arr[k] = a.pose.ang[j.id] })
    a.pose.x.forEach((v, k) => { a.input.arr[joints + k] = v })
    a.input.arr[joints + a.pose.x.length] = a.pose.root.y || 0
    Figure.get('Place')(at.x, at.y, at.z, Math.PI / 2 - a.face, a.spot)
    a.lit = a.parts(a.shell.get('Lamps'), a.lit)
    const much = a.shine.get('Much'), rows = a.shell.get('Lamps').get('Parts').arr
    if (much > 0) {
      a.lit.arr.forEach((part, k) => {
        Shell.get('Light')(a.shine, part, rows[k], glow.get('Eyes'))
        if (!part.swollen) { part.swollen = true; const size = part.get('Size').arr; for (let c = 0; c < 3; c++) size[c] *= SWELL }
      })
      a.lamps.put(0, a.lit)
    } else a.lamps.hide(0)
    a.lamps.done()
    const smooth = config.get('Skin').get('Smooth')
    a.skin.show(smooth)
    if (smooth) {
      a.boxes = a.parts(a.made.get('Boxes'), a.boxes)
      a.skin.put(a.boxes)
      a.skin.burn(burnt, a.burnt, a.hot)
    }
    if (a.burnt > 0 && !smooth) {
      a.scales = a.parts(a.shell.get('Skin'), a.scales)
      Shell.get('Wear')(a.shell, burnt, a.scales, a.burnt, a.hot)
      a.scaled ??= createFlock(world, a.scales, 1)
      a.scaled.put(0, a.scales)
      a.scaled.done()
    } else if (a.scaled?.hide(0)) a.scaled.done()
  }

  own.onHit = (k, _m, way) => { if (!k) scene.player?.struck(way, mind.get('Knock'), own) }
  return {
    get cast() { return cast }, config, mind,
    show(other) {
      cast = other || own
      if (other) other.mind = mind // the sliders'
      layout = shown = null
    },
    count: () => actors.length,
    at: n => actors[n].at, yaw: n => actors[n].face,
    burn: (n, much) => { actors[n].burn = much },
    frame(dt, night, stages = NONE, L, people = NONE, shut = NONE) {
      if (stages !== shown || L !== layout) {
        if (cast === own && L !== layout) own.level(L)
        layout = L
        build(L, shown = stages)
        panel.hidden = !actors.length
      }
      if (!actors.length) return false
      const slow = Math.min(dt, SLOW)
      if (cast === own) own.step(slow, people, shut)
      members = cast.members
      time += dt
      sun.intensity = night ? 0.12 : 2
      sky.intensity = night ? 0.3 : 2.2
      fill.intensity = night ? 0.05 : 0.9
      for (const spot of spots) spot.intensity = night ? 6 : 0 // the stage has its spotlight (Lights.lua)
      const beam = scene.walking() && scene.player?.beam()
      lamp.intensity = beam?.on ? 5 : 0
      if (beam?.on) { lamp.position.set(...beam.at); lamp.target.position.set(...beam.at.map((v, k) => v + beam.to[k])); lamp.target.updateMatrixWorld() }
      actors.forEach((a, n) => { a.alight = cast.alight.has(n) })
      const lit = actors.findIndex(a => a.alight)
      blaze.intensity = lit < 0 ? 0 : 6 + 1.5 * Math.sin(time * 17.3) + Math.sin(time * 29.1)
      if (lit >= 0) blaze.position.set(actors[lit].at[0] + 2.5 * Math.sin(actors[lit].face), actors[lit].at[1] + 7, actors[lit].at[2] + 2.5 * Math.cos(actors[lit].face))
      const { cam } = scene
      let moved = members.length > 0 && people.some(Boolean)
      actors.forEach((a, n) => {
        const near = Math.hypot(cam.x - a.at[0], cam.y - a.at[1], cam.z - a.at[2]) + (cam.dist || 0) < NEAR
        if (near || !a.pose) moved = step(a, members[n], a.pose ? slow : 0) || moved
        else if (members[n]) { a.at = [members[n].get('X'), members[n].get('Y'), members[n].get('Z')]; a.face = Math.PI / 2 - members[n].get('Face'); a.figure.root.position.set(...a.at); a.figure.root.rotation.y = a.face }
      })
      if (panel.open) { const text = members.length ? members.map(m => `${m.get('Name')}: ${m.get('State').toLowerCase()}`).join(', ') : 'Off, until somebody walks inside'; if (now.textContent !== text) now.textContent = text }
      return moved
    },
    draw(renderer, eye) { if (actors.length) renderer.render(world, eye) },
    /** every figure standing on a stage now: { F: its entry in the cast, figure: the model } */
    figures: () => actors,
  }
}
