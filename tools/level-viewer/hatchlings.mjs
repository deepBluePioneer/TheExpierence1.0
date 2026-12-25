// The Hatchlings in the 3D view, as the game has them: what they do (HatchlingMind.lua, the game's server), their legs
// and parts (HatchlingBody.lua, each client) and their numbers (HatchlingConfig.lua), run here. One climbs out of its
// egg when whoever walks inside, or a player of a night that is being watched, has stood by it; then it follows them
// and darts off when they come near. They do nothing to anyone, neither here nor in the game.
//
//   const hatchlings = await createHatchlings(scene, eggs)    eggs: eggs.mjs, whose world and slider panel they share
//   hatchlings.frame(dt, L, people) -> whether any is out     L: a layout with .eggs (some .holds) and .floors, or none;
//                                                             people: [[x, y, z]], their feet
//   hatchlings.list() -> [{ egg, phase, at, face, feet }]     for checks: egg: its egg's place in L.eggs
//   hatchlings.config                                         its numbers, as the sliders have them
import * as THREE from '/vendor/three/three.module.js'
import { R, table } from '/luau.mjs'
import { createRoblox } from '/roblox.mjs'

const FILES = ['EggConfig', 'EggFeel', 'HatchlingConfig', 'HatchlingMind', 'HatchlingBody'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const EYES = 2, RODS = 12 // of each, with its one head
const SLOW = 0.1 // seconds a frame counts for, at most
const NONE = []

export async function createHatchlings(scene, eggs) {
  const sources = Object.fromEntries(await Promise.all(FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const file = shared(), config = file('HatchlingConfig'), mind = file('HatchlingMind'), body = file('HatchlingBody'), defaults = shared()('HatchlingConfig')
  eggs.panel.add('Hatchlings', 'HatchlingConfig', config, defaults, 'hatchlings', false)

  const ball = new THREE.SphereGeometry(0.5, 16, 12), bar = new THREE.CylinderGeometry(0.5, 0.5, 1, 8)
  const put = new THREE.Matrix4(), x = new THREE.Vector3(), y = new THREE.Vector3(), z = new THREE.Vector3(), tone = new THREE.Color(), hidden = new THREE.Matrix4().makeScale(0, 0, 0)
  let layout, dens = [], heads, eyes, rods

  function level(L) {
    for (const mesh of [heads, eyes, rods]) if (mesh) { eggs.world.remove(mesh); mesh.dispose() }
    layout = L
    dens = []
    heads = eyes = rods = undefined
    const list = L?.eggs || NONE
    let count = 0
    for (const room of new Set(list.filter(e => e.holds).map(e => e.room))) {
      const mine = list.map((egg, n) => ({ egg, n })).filter(({ egg }) => egg.room === room)
      const lua = mine.map(({ egg }) => table([], Object.entries(egg).filter(([, v]) => typeof v === 'number')))
      const floor = table((L.floors.get(room) || []).map(t => table([], [['i', t.i], ['j', t.j], ['y', t.y ?? undefined], ['shape', t.shape ? true : undefined]])))
      const den = mind.get('Den')(L.tile, floor, table(lua))
      const minds = mine.flatMap(({ egg, n }, k) => egg.holds ? [{ n, slot: count++, state: mind.get('New')(den, lua[k]), legs: body.get('New')() }] : [])
      dens.push({ den, about: den.get('Eggs'), minds })
    }
    if (!count) return
    heads = new THREE.InstancedMesh(ball, new THREE.MeshLambertMaterial(), count)
    eyes = new THREE.InstancedMesh(ball, new THREE.MeshBasicMaterial(), count * EYES)
    rods = new THREE.InstancedMesh(bar, new THREE.MeshLambertMaterial(), count * RODS)
    for (const mesh of [heads, eyes, rods]) {
      mesh.frustumCulled = false
      for (let n = 0; n < mesh.count; n++) { mesh.setMatrixAt(n, hidden); mesh.setColorAt(n, tone.setRGB(0, 0, 0)) }
      eggs.world.add(mesh)
    }
  }

  // Its parts where they are now, or none of them while it is in its egg.
  function shape(slot, parts) {
    let eye = 0, rod = 0
    for (const part of parts) {
      const size = part.get('Size').arr, at = part.get('At').arr, kind = part.get('Shape')
      x.fromArray(part.get('Right').arr); y.fromArray(part.get('Up').arr); z.crossVectors(x, y)
      put.makeBasis(x.multiplyScalar(size[0]), y.multiplyScalar(size[1]), z.multiplyScalar(size[2])).setPosition(at[0], at[1], at[2])
      const [mesh, n] = kind === 'Rod' ? [rods, slot * RODS + rod++] : part.get('Glow') !== undefined ? [eyes, slot * EYES + eye++] : [heads, slot]
      mesh.setMatrixAt(n, put)
      mesh.setColorAt(n, tone.fromArray(part.get('Color').arr))
    }
    if (!parts.length) {
      heads.setMatrixAt(slot, hidden)
      for (let n = 0; n < EYES; n++) eyes.setMatrixAt(slot * EYES + n, hidden)
      for (let n = 0; n < RODS; n++) rods.setMatrixAt(slot * RODS + n, hidden)
    }
  }

  return {
    config, defaults, mind, body,
    frame(dt, L, people = NONE) {
      if (L !== layout) level(L)
      if (!heads) return false
      const who = table(people.map(([px, py, pz]) => table([], [['x', px], ['y', py], ['z', pz]]))), step = Math.min(dt, SLOW)
      let out = false
      for (const { den, about, minds } of dens) for (const m of minds) {
        const was = m.state.get('Phase')
        if (was === 'Inside' && !people.length && m.state.get('Feel').get('Phase') === 'Asleep') continue // its egg shut, nobody about
        mind.get('Step')(config, eggs.config, den, m.state, who, step)
        if (m.state.get('Phase') === 'Inside') continue
        eggs.gone.add(m.n)
        body.get('Step')(config, m.legs, m.state, about, step)
        shape(m.slot, body.get('Parts')(config, m.legs, m.state).arr)
        out = true
      }
      if (out) for (const mesh of [heads, eyes, rods]) mesh.instanceMatrix.needsUpdate = mesh.instanceColor.needsUpdate = true
      return out
    },
    list() {
      return dens.flatMap(({ minds }) => minds.map(({ n, state, legs }) => ({
        egg: n, phase: state.get('Phase'), at: ['X', 'Y', 'Z'].map(k => state.get(k)), face: state.get('Face'),
        feet: legs.get('Feet').arr.map(f => ({ at: ['X', 'Y', 'Z'].map(k => f.get(k)), stands: f.get('T') < 0, on: f.get('On') })),
      })))
    },
  }
}
