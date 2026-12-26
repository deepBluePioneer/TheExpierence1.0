// Many copies of one machine figure in the 3D view, drawn from the part lists the game's Luau gives
// (src/ReplicatedStorage/Shared/Machines/Figure.lua: balls, blocks, wedges and rods), as the game's own parts are
// (Machines/Body.lua). One instanced mesh for each shape, and one more for each shape that lights.
//
//   const flock = createFlock(world, parts, count)   parts: a first list (a Luau table of parts), for what each part is
//   flock.put(n, parts, glow)     figure n as this list has it; glow: [r, g, b] its lit parts go to, from dark. A part with a
//                                 Shade (Machines/Shell.lua) has the colour it has now, and shines by itself while it is Neon
//   flock.hide(n)                 none of it
//   flock.only(count)             the first so many are all there are: no more are drawn (a flock that is all put anew each frame)
//   flock.done()                  after the puts of a frame
//   flock.dispose()
//
// And a figure's shell as smooth meshes that fire eats holes into (Machines/Skin.lua), as the game has it in MeshParts (SkinMesh.lua):
//   const skin = createSkin(world, Skin, made)       Skin: that module; made: its Of(...)
//   skin.put(list)                where they are: Figure.Parts of made's Boxes
//   skin.burn(settings, burn, hot)     as it is at that burn: whole again when that is less than before
//   skin.show(shown), .dispose(), .left() -> triangles
// Many of one figure that doesn't burn (the spiders, the eggs), one instanced mesh for each of its meshes:
//   const skins = createSkins(world, made, count)    skins.put(n, list), .hide(n), .only(count), .done(), .dispose(): as a flock's
//   const dress = createDress(world, files, def, detail)   a flock and its smooth shell together, made when it is first needed.
//                                 files: name -> that Luau module, in Machines
//   dress.fit(count, parts)       room for so many (parts: a first list); dress.count, .only, .done, .dispose
//   dress.put(n, partsAt, input, place, scale, smooth, damage, glow) -> parts     partsAt(damage): its list of parts at that damage
import * as THREE from '/vendor/three/three.module.js'
import { R } from '/luau.mjs'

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

const SHINES = 4 // added to a colour that shines by itself, for the shader to tell
const shaded = () => Object.assign(new THREE.MeshLambertMaterial(), { onBeforeCompile(s) { s.fragmentShader = s.fragmentShader.replace('#include <opaque_fragment>', `if (vColor.r >= ${SHINES}.) outgoingLight = vColor.rgb - ${SHINES}.;\n#include <opaque_fragment>`) } })

export function createFlock(world, parts, count) {
  const meshes = new Map(), where = [] // where: for each part, its mesh and its place among that mesh's parts of one figure
  for (const part of parts.arr) {
    const lit = part.get('Glow') !== undefined, key = part.get('Shape') + (lit ? ' lit' : '')
    if (!meshes.has(key)) meshes.set(key, { shape: SHAPES[part.get('Shape')], lit, per: 0 })
    const m = meshes.get(key)
    where.push({ m, k: m.per++, lit, color: part.get('Color').arr })
  }
  for (const m of meshes.values()) {
    m.mesh = new THREE.InstancedMesh(m.shape, m.lit ? new THREE.MeshBasicMaterial() : shaded(), m.per * count)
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
        } else if (part.get('Shade') !== undefined) {
          const shines = part.get('Mat') === 'Neon' ? SHINES : 0, [r, g, b] = part.get('Color').arr
          m.mesh.setColorAt(at, tone.setRGB(r + shines, g + shines, b + shines))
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

export function createSkins(world, made, count) {
  const all = made.get('Meshes').arr.map(mesh => {
    const g = new THREE.BufferGeometry(), c = mesh.get('C').arr, colors = new Float32Array(c.length)
    for (let k = 0; k < c.length; k += 3) tone.setRGB(c[k], c[k + 1], c[k + 2], THREE.SRGBColorSpace).toArray(colors, k)
    g.setAttribute('position', new THREE.Float32BufferAttribute(mesh.get('P').arr, 3))
    g.setAttribute('normal', new THREE.Float32BufferAttribute(mesh.get('N').arr, 3))
    g.setAttribute('color', new THREE.BufferAttribute(colors, 3))
    g.setIndex(mesh.get('F').arr.map(k => k - 1))
    const shown = new THREE.InstancedMesh(g, SKIN, count)
    shown.frustumCulled = false
    for (let n = 0; n < count; n++) shown.setMatrixAt(n, hidden)
    world.add(shown)
    return shown
  })
  return {
    put(n, list) {
      list.arr.forEach((part, m) => {
        const by = part.get('Scale'), mid = part.get('At').arr
        x.fromArray(part.get('Right').arr); y.fromArray(part.get('Up').arr); z.crossVectors(x, y)
        all[m].setMatrixAt(n, put.makeBasis(x.multiplyScalar(by), y.multiplyScalar(by), z.multiplyScalar(by)).setPosition(mid[0], mid[1], mid[2]))
      })
    },
    hide(n) { for (const m of all) m.setMatrixAt(n, hidden) },
    only(n) { for (const m of all) m.count = n },
    done() { for (const m of all) m.instanceMatrix.needsUpdate = true },
    dispose() { for (const m of all) { world.remove(m); m.geometry.dispose(); m.dispose() } },
  }
}

export function createDress(world, files, def, detail) {
  const Skin = files('Skin'), Figure = files('Figure'), HIDES = files('Shell').get('HIDES'), made = detail && R.first(Skin.get('Of')(def, detail, 0.05))
  let flock, skins, boxes
  return {
    get count() { return flock ? flock.count : 0 },
    fit(count, parts) {
      this.dispose()
      flock = createFlock(world, parts, count)
      skins = made && createSkins(world, made, count)
    },
    put(n, partsAt, input, place, scale, smooth, damage, glow) {
      const worn = made && smooth && damage === 0, parts = partsAt(worn ? HIDES : damage)
      if (worn) {
        Skin.get('Bare')(def, parts)
        boxes = R.first(Figure.get('Parts')(made.get('Boxes'), input, place, scale, 0, boxes))
        skins.put(n, boxes)
      } else skins?.hide(n)
      flock.put(n, parts, glow)
      return parts
    },
    only(n) { flock?.only(n); skins?.only(n) },
    done() { flock?.done(); skins?.done() },
    dispose() { flock?.dispose(); skins?.dispose(); flock = skins = undefined },
  }
}

const SKIN = new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.DoubleSide }) // you see into it through its holes
export function createSkin(world, Skin, made) {
  const whole = mesh => R.first(Skin.get('Whole')(mesh))
  const all = made.get('Meshes').arr.map(mesh => {
    const g = new THREE.BufferGeometry(), own = { mesh, g, worn: whole(mesh), points: new Float32Array(mesh.get('P').arr), colors: new Float32Array(mesh.get('C').arr.length) }
    g.setAttribute('position', new THREE.BufferAttribute(own.points, 3))
    g.setAttribute('normal', new THREE.Float32BufferAttribute(mesh.get('N').arr, 3))
    g.setAttribute('color', new THREE.BufferAttribute(own.colors, 3))
    g.setIndex(mesh.get('F').arr.map(k => k - 1)) // in the order they go: what is left is drawn from there on
    own.shown = new THREE.Mesh(g, SKIN)
    own.shown.matrixAutoUpdate = own.shown.frustumCulled = false
    world.add(own.shown)
    return own
  })
  const paint = (own, k) => { const c = own.worn.get('C').arr; tone.setRGB(c[k * 3 - 3], c[k * 3 - 2], c[k * 3 - 1], THREE.SRGBColorSpace).toArray(own.colors, k * 3 - 3) }
  const fresh = own => { own.worn = whole(own.mesh); own.points.set(own.mesh.get('P').arr); for (let k = 1; k <= own.colors.length / 3; k++) paint(own, k); send(own) }
  const send = ({ g, worn, mesh }) => { g.attributes.position.needsUpdate = g.attributes.color.needsUpdate = true; const from = worn.get('Dead') * 3; g.setDrawRange(from, mesh.get('F').arr.length - from) }
  all.forEach(fresh)
  let burnt = 0
  return {
    put(list) {
      list.arr.forEach((part, n) => {
        const by = part.get('Scale'), mid = part.get('At').arr
        x.fromArray(part.get('Right').arr); y.fromArray(part.get('Up').arr); z.crossVectors(x, y)
        all[n].shown.matrix.makeBasis(x.multiplyScalar(by), y.multiplyScalar(by), z.multiplyScalar(by)).setPosition(mid[0], mid[1], mid[2])
        all[n].shown.matrixWorldNeedsUpdate = true
      })
    },
    burn(settings, burn, hot) {
      if (burn < burnt - 1e-3) all.forEach(fresh)
      burnt = burn
      if (burn > 0) for (const own of all) {
        if (!R.first(Skin.get('Burn')(own.mesh, own.worn, settings, burn, hot))) continue
        const p = own.worn.get('P').arr
        for (const k of own.worn.get('Moved').arr) for (let c = k * 3 - 3; c < k * 3; c++) own.points[c] = p[c]
        for (const k of own.worn.get('Shaded').arr) paint(own, k)
        send(own)
      }
    },
    left: () => all.reduce((sum, { mesh, worn }) => sum + mesh.get('Falls').arr.length - worn.get('Dead'), 0),
    show(shown) { for (const own of all) own.shown.visible = shown },
    dispose() { for (const own of all) { world.remove(own.shown); own.g.dispose() } },
  }
}
