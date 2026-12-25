// The Theater's cast, three pneumatic stage-show figures (a dodo, an owl usher and a maestro), standing on every
// stage and playing their show tapes, which are one length and keep time. The figures and their tapes are the
// teardown's own (tools/animatronic: cast.js lists them, each built from code and posed from time on a tape), so the
// viewer and that page show the same models. Their other tapes (roam, run, an attack from each behavior) and their
// damage are not used here. Test characters: they are only drawn. Nobody walks into them, the monster's map does not
// know them, and they do nothing to anyone. Where each stands is the generator's (Museum/Cast.lua), as in the game;
// the game draws its own plain copy of each figure (Shared/Machines), which check_machines.mjs holds to these models.
//
//   const mascots = createMascots(scene)                 scene: scene.js's
//   mascots.frame(dt, night, stages, cast) -> whether any moves    stages: [{ x, y, z, face }], the middle of each stage's top;
//                                        cast: a layout's .cast, where the generator stands each figure (Museum/Cast.lua)
//   mascots.draw(renderer, eye)
import * as THREE from '/vendor/three/three.module.js'
import { CAST } from '/animatronic/cast.js'
import { CAST_STUD as STUD } from '/animatronic/machine.js'

const NEAR = 140 // studs: they perform for a camera this near; further off they stand at rest
const WHOLE = { shell: { head: 1, body: 1, legs: 1 }, explode: 0 }

export function createMascots(scene) {
  const world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2)
  const fill = new THREE.DirectionalLight('#ffffff', 0.9) // from the other side, so that a figure with its back to the sun still shows its face
  sun.position.set(90, 260, 120)
  fill.position.set(-90, 120, -120)
  world.add(sun, sky, fill)
  const stagings = [] // one to a stage: { cast: [{ F, figure }], spot: the stage's spotlight, at }
  let shown, members = [], time = 0
  function place(stages) {
    while (stagings.length < stages.length) {
      const spot = new THREE.SpotLight('#ffe2b0', 0, 70, 0.52, 0.6, 0), cast = CAST.map(F => ({ F, figure: F.build(THREE, { flat: true }) }))
      for (const { figure } of cast) { figure.root.scale.setScalar(1 / STUD); world.add(figure.root) } // they are built in metres
      world.add(spot, spot.target)
      stagings.push({ cast, spot })
    }
    stagings.forEach((g, k) => {
      const s = stages[k]
      g.on = g.spot.visible = !!s
      for (const { F, figure } of g.cast) {
        figure.root.visible = !!s
        if (!s) continue
        // each stands where the generator has it: the member of the cast of its name that is on this stage
        const at = members.find(m => m.figure.toLowerCase() === F.id && Math.hypot(m.x - s.x, m.z - s.z) < 14 && Math.abs(m.y - s.y) < 1)
        figure.root.visible = !!at
        if (!at) continue
        figure.root.position.set(at.x, at.y, at.z)
        figure.root.rotation.y = Math.atan2(s.face[0], s.face[1]) // built looking along +z; its front is the stage's
        figure.update(F.kin.REST, WHOLE)
      }
      if (!s) return
      g.at = [s.x, s.y, s.z]
      g.spot.position.set(s.x + s.face[0] * 9, s.y + 28, s.z + s.face[1] * 9)
      g.spot.target.position.set(s.x, s.y + 6, s.z)
      g.spot.target.updateMatrixWorld()
      g.still = true
    })
  }
  return {
    frame(dt, night, stages = [], cast = []) {
      if (stages !== shown) { members = cast; place(shown = stages) }
      if (!stages.length) return false
      sun.intensity = night ? 0.12 : 2
      sky.intensity = night ? 0.3 : 2.2
      fill.intensity = night ? 0.05 : 0.9
      time += dt
      const { cam } = scene
      let moved = false
      for (const g of stagings) if (g.on) {
        g.spot.intensity = night ? 6 : 0 // the stage has its spotlight (Lights.lua)
        const near = Math.hypot(cam.x - g.at[0], cam.y - g.at[1], cam.z - g.at[2]) + (cam.dist || 0) < NEAR
        if (near || !g.still) for (const { F, figure } of g.cast) figure.update(near ? F.kin.poseAt('show', time) : F.kin.REST, WHOLE)
        g.still = !near
        moved ||= near
      }
      return moved
    },
    draw(renderer, eye) {
      if (shown?.length) renderer.render(world, eye)
    },
    /** every figure standing on a stage now: { F: its entry in the cast, figure: the model } */
    figures: () => stagings.filter(g => g.on).flatMap(g => g.cast).filter(({ figure }) => figure.root.visible),
  }
}
