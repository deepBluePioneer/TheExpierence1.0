// Many copies of one machine figure in the 3D view, drawn from the part lists the game's Luau gives
// (src/ReplicatedStorage/Shared/Machines/Figure.lua: balls, blocks, wedges and rods), as the game's own parts are
// (Machines/Body.lua). One instanced mesh for each shape, and one more for each shape that lights.
//
//   const flock = createFlock(world, parts, count)   parts: a first list (a Luau table of parts), for what each part is
//   flock.put(n, parts, glow)     figure n as this list has it; glow: [r, g, b] its lit parts go to, from dark
//   flock.hide(n)                 none of it
//   flock.only(count)             the first so many are all there are: no more are drawn (a flock that is all put anew each frame)
//   flock.done()                  after the puts of a frame
//   flock.dispose()
import * as THREE from '/vendor/three/three.module.js'

const BALL = new THREE.SphereGeometry(0.5, 12, 8), BLOCK = new THREE.BoxGeometry(1, 1, 1), ROD = new THREE.CylinderGeometry(0.5, 0.5, 1, 10) // a rod runs along its up, as the game's
// A wedge is a block cut from its low front edge (-z) to its high back one, as Roblox's.
const WEDGE = (() => {
  const [a, b, c] = [-0.5, 0.5].map(x => [[x, -0.5, -0.5], [x, -0.5, 0.5], [x, 0.5, 0.5]]).reduce((l, r) => l.map((p, k) => [p, r[k]])), g = new THREE.BufferGeometry()
  const quad = (p, q, r, s) => [p, q, r, p, r, s]
  g.setAttribute('position', new THREE.Float32BufferAttribute([a[0], b[0], c[0], a[1], c[1], b[1], ...quad(a[0], a[1], b[1], b[0]), ...quad(b[0], b[1], c[1], c[0]), ...quad(a[0], c[0], c[1], a[1])].flat(), 3))
  g.computeVertexNormals()
  return g
})()
const SHAPES = { Ball: BALL, Block: BLOCK, Rod: ROD, Wedge: WEDGE }
const DARK = [0.08, 0.1, 0.07] // a part that lights, unlit (Body.lua)
const put = new THREE.Matrix4(), x = new THREE.Vector3(), y = new THREE.Vector3(), z = new THREE.Vector3(), tone = new THREE.Color(), hidden = new THREE.Matrix4().makeScale(0, 0, 0)

export function createFlock(world, parts, count) {
  const meshes = new Map(), where = [] // where: for each part, its mesh and its place among that mesh's parts of one figure
  for (const part of parts.arr) {
    const lit = part.get('Glow') !== undefined, key = part.get('Shape') + (lit ? ' lit' : '')
    if (!meshes.has(key)) meshes.set(key, { shape: SHAPES[part.get('Shape')], lit, per: 0 })
    const m = meshes.get(key)
    where.push({ m, k: m.per++, lit, color: part.get('Color').arr })
  }
  for (const m of meshes.values()) {
    m.mesh = new THREE.InstancedMesh(m.shape, m.lit ? new THREE.MeshBasicMaterial() : new THREE.MeshLambertMaterial(), m.per * count)
    m.mesh.frustumCulled = false
    for (let n = 0; n < m.mesh.count; n++) { m.mesh.setMatrixAt(n, hidden); m.mesh.setColorAt(n, tone.setRGB(0, 0, 0)) }
    world.add(m.mesh)
  }
  const shown = new Uint8Array(count)
  return {
    count, per: where.length,
    put(n, list, glow) {
      const all = list.arr
      for (let p = 0; p < where.length; p++) {
        const part = all[p], { m, k, lit, color } = where[p], at = n * m.per + k
        if (part.get('Gone')) { m.mesh.setMatrixAt(at, hidden); continue }
        const size = part.get('Size').arr, mid = part.get('At').arr
        x.fromArray(part.get('Right').arr); y.fromArray(part.get('Up').arr); z.crossVectors(x, y)
        put.makeBasis(x.multiplyScalar(size[0]), y.multiplyScalar(size[1]), z.multiplyScalar(size[2])).setPosition(mid[0], mid[1], mid[2])
        m.mesh.setMatrixAt(at, put)
        if (lit) {
          const by = Math.max(0, Math.min(1, part.get('Glow') || 0)), to = glow || color
          m.mesh.setColorAt(at, tone.setRGB(DARK[0] + (to[0] - DARK[0]) * by, DARK[1] + (to[1] - DARK[1]) * by, DARK[2] + (to[2] - DARK[2]) * by).multiplyScalar(1 + 0.6 * by))
        } else if (!shown[n]) m.mesh.setColorAt(at, tone.fromArray(color))
      }
      shown[n] = 1
    },
    hide(n) {
      if (!shown[n]) return false
      for (const { m, k } of where) m.mesh.setMatrixAt(n * m.per + k, hidden)
      shown[n] = 0
      return true
    },
    only(n) { for (const m of meshes.values()) m.mesh.count = n * m.per },
    done() { for (const { mesh } of meshes.values()) mesh.instanceMatrix.needsUpdate = mesh.instanceColor.needsUpdate = true },
    dispose() { for (const { mesh } of meshes.values()) { world.remove(mesh); mesh.dispose() } },
  }
}
