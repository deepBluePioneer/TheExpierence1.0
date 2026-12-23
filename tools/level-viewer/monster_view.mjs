// Draws a running monster (monster.mjs) with Three.js: its body and limbs, the
// player, cracks in the glass and flying shards. Shapes are stand-ins for the
// game's own meshes, which are only in Studio; sizes and places are the game's.
//
//   const view = createMonsterView(scene)
//   view.draw(monster, { player })   what it looks like now
//   view.put(view.take(monster, bodies), next, share)   the same in two goes, for what was a moment ago; bodies: parts of people
import * as THREE from '/vendor/three/three.module.js'

const MEAT = [122, 38, 40], DREAD = [98, 48, 140], EYE = [24, 18, 18]

// A box with its edges well rounded, 1 stud each way, in one colour.
function rounded(edge, color = [255, 255, 255], [x, y, z] = [0, 0, 0], size = [1, 1, 1], detail = [18, 14]) {
  const shape = new THREE.SphereGeometry(1, ...detail), at = shape.attributes.position, tone = []
  for (let k = 0; k < at.count; k++) {
    const [a, b, c] = [at.getX(k), at.getY(k), at.getZ(k)], far = (Math.abs(a) ** edge + Math.abs(b) ** edge + Math.abs(c) ** edge) ** (1 / edge) * 2
    at.setXYZ(k, a / far * size[0] + x, b / far * size[1] + y, c / far * size[2] + z)
    tone.push(...color.map(v => v / 255))
  }
  shape.setAttribute('color', new THREE.Float32BufferAttribute(tone, 3))
  shape.computeVertexNormals()
  return shape
}
function joined(all) { // several shapes as one
  const made = new THREE.BufferGeometry(), index = []
  let from = 0
  for (const shape of all) { index.push(...[...shape.index.array].map(v => v + from)); from += shape.attributes.position.count }
  for (const name of ['position', 'normal', 'color']) made.setAttribute(name, new THREE.Float32BufferAttribute(all.flatMap(s => [...s.attributes[name].array]), 3))
  return made.setIndex(index)
}
const box = new THREE.BoxGeometry()
box.setAttribute('color', new THREE.Float32BufferAttribute(Array(box.attributes.position.count * 3).fill(1), 3))
const SHAPES = {
  ball: rounded(2), limb: rounded(3.4, undefined, undefined, undefined, [10, 8]), // (there are near a thousand)
  box,
  // A head looks along -z, with two eyes and an open mouth.
  head: joined([rounded(2.8), ...[-0.2, 0.2].map(x => rounded(2, EYE, [x, 0.1, -0.44], [0.17, 0.2, 0.14])), rounded(2.4, EYE, [0, -0.22, -0.43], [0.36, 0.16, 0.14])]),
}

export function createMonsterView(scene) {
  const meshes = {}, shards = new Map(), place = new THREE.Matrix4(), tone = new THREE.Color()
  const glass = new THREE.MeshLambertMaterial({ color: '#cfe6ee', transparent: true, opacity: 0.55, side: THREE.DoubleSide })
  function mesh(kind, room) {
    let made = meshes[kind]
    if (made && made.instanceMatrix.count >= room) return made
    if (made) { scene.remove(made); made.dispose() }
    made = meshes[kind] = new THREE.InstancedMesh(SHAPES[kind], new THREE.MeshLambertMaterial({ vertexColors: true }), Math.ceil(room * 1.5) + 64)
    made.setColorAt(0, tone) // so it has colours from the start
    made.castShadow = kind !== 'box'
    made.receiveShadow = true
    made.frustumCulled = false
    scene.add(made)
    return made
  }
  const set = ({ Position: p, x, y, z }, w = 1, h = 1, d = 1) => place.set(x.X * w, y.X * h, z.X * d, p.X, x.Y * w, y.Y * h, z.Y * d, p.Y, x.Z * w, y.Z * h, z.Z * d, p.Z, 0, 0, 0, 1)
  // How these parts look now, kept to be drawn (later): { kind: { parts, at: their matrices, tone: their colours } }
  const kindOf = part => part.props.Shape?.Name === 'Ball' ? 'ball' : part.props.Name === 'Head' || part.attributes?.PartName === 'Head' ? 'head' : 'limb'
  function take(monster, bodies) {
    const raw = monster?.ball.attributes.HuntTerror ? DREAD : MEAT // red while it hunts, purple while it is only out to scare
    const kinds = { ball: monster ? [monster.ball] : [], limb: [], head: [], box: monster ? monster.cracks() : [] }, kept = {}
    for (const part of [...monster ? monster.limbs() : [], ...bodies]) {
      if (part.props.Transparency >= 1 || part.props.CFrame.Position.Y < -900) continue // parked out of sight
      kinds[kindOf(part)].push(part)
    }
    for (const [kind, parts] of Object.entries(kinds)) {
      const at = new Float32Array(parts.length * 16), tones = new Float32Array(parts.length * 3)
      parts.forEach(({ props }, k) => {
        at.set(set(props.CFrame, props.Size.X, props.Size.Y, props.Size.Z).elements, k * 16)
        const meat = props.MaterialVariant === 'RawMeat', shade = meat ? 0.82 + (k * 37 % 19) / 50 : 1
        tones.set((meat ? raw : props.Color || raw).map(v => v * shade / 255), k * 3)
      })
      kept[kind] = { parts, at, tone: tones }
    }
    return kept
  }
  // Draws what was kept; or, with the next one and a share from 0 to 1, what is in between.
  function put(kept, next, share = 0) {
    for (const [kind, { parts, at, tone }] of Object.entries(kept)) {
      const drawn = mesh(kind, parts.length), to = next?.[kind], array = drawn.instanceMatrix.array
      drawn.count = parts.length
      if (share && to.parts.length === parts.length && parts.every((p, k) => p === to.parts[k])) for (let k = 0; k < at.length; k++) array[k] = at[k] + (to.at[k] - at[k]) * share
      else array.set(at)
      drawn.instanceColor.array.set(tone)
      drawn.instanceMatrix.needsUpdate = drawn.instanceColor.needsUpdate = true
    }
  }
  function draw(monster, { player }) {
    put(take(monster, player ? monster.body() : []))
    const flying = new Set(monster.shards())
    for (const [shard, piece] of shards) if (!flying.has(shard)) { scene.remove(piece); piece.geometry.dispose(); shards.delete(shard) }
    for (const shard of flying) {
      if (!shards.has(shard)) {
        const shape = new THREE.ExtrudeGeometry(new THREE.Shape(shard.outline.map(p => new THREE.Vector2(...p))), { depth: shard.thick, bevelEnabled: false }).translate(0, 0, -shard.thick / 2)
        const piece = new THREE.Mesh(shape, glass)
        piece.matrixAutoUpdate = false
        shards.set(shard, piece)
        scene.add(piece)
      }
      const piece = shards.get(shard)
      piece.matrix.copy(set(shard.props.CFrame))
      piece.matrixWorldNeedsUpdate = true
    }
  }
  return { draw, take, put }
}
