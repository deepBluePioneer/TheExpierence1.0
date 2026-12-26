// Draws the flamethrower's fire (flame.mjs) and the sliders to tune it with.
//
//   const view = await createFlameView(fire)
//   view.draw(renderer, eye, light)     over what is drawn already, behind what stands before it; light: what falls on its smoke, [r, g, b]
//   createFlamePanel(root, hold, { changed })     .el     .trying(): keep firing     hold: from createHold (avatar.mjs)
//
// The pictures are those every Roblox client has. They are Roblox's own, so they aren't kept here: the server hands them
// out from the Roblox Studio on this computer. Without it, a soft blob is drawn.
import * as THREE from '/vendor/three/three.module.js'
import { at, MOST, tintAt } from '/flame.mjs'
import { R } from '/luau.mjs'

// Roblox's pictures are .dds files: 128 bytes that say what is in it, then the picture in smaller and smaller sizes, each
// as the graphics card takes it (DXT5).
function dds(bytes) {
  const head = new DataView(bytes, 0, 128)
  if (head.getUint32(0, true) !== 0x20534444 || head.getUint32(84, true) !== 0x35545844) return
  const h = head.getUint32(12, true), w = head.getUint32(16, true), many = Math.max(1, head.getUint32(28, true)), all = []
  for (let k = 0, from = 128; k < many; k++) {
    const width = Math.max(1, w >> k), height = Math.max(1, h >> k), long = Math.ceil(width / 4) * Math.ceil(height / 4) * 16
    if (from + long > bytes.byteLength) break
    all.push({ data: new Uint8Array(bytes, from, long), width, height })
    from += long
  }
  const made = new THREE.CompressedTexture(all, w, h, THREE.RGBA_S3TC_DXT5_Format)
  made.minFilter = all.length > 1 ? THREE.LinearMipmapLinearFilter : THREE.LinearFilter
  made.magFilter = THREE.LinearFilter
  made.needsUpdate = true
  return made
}
function blob() {
  const size = 64, data = new Uint8Array(size * size * 4)
  for (let k = 0; k < size * size; k++) {
    const x = (k % size + 0.5) / size * 2 - 1, y = (Math.floor(k / size) + 0.5) / size * 2 - 1
    data.set([255, 255, 255, 200 * Math.max(0, 1 - Math.hypot(x, y)) ** 1.5], k * 4)
  }
  const made = new THREE.DataTexture(data, size, size)
  made.minFilter = made.magFilter = THREE.LinearFilter
  made.needsUpdate = true
  return made
}
// How much longer and narrower Roblox's Squash makes a particle that lies along its way.
export const stretch = long => [1 + long, 1 / (1 + long)]
const pictures = new Map()
export function picture(name) {
  if (!pictures.has(name)) pictures.set(name, fetch(`/particles/${name}`).then(async res => res.ok && dds(await res.arrayBuffer()) || blob()).catch(blob))
  return pictures.get(name)
}

// fire.most: how many particles of one layer there can be, if not flame.mjs's
export async function createFlameView(fire) {
  const MANY = fire.most || MOST, world = new THREE.Scene(), square = new Float32Array([-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0]) // (Roblox draws a particle of Size 4 as 8 studs wide)
  const meshes = await Promise.all(fire.layers.map(async ({ layer }, order) => {
    const shape = new THREE.InstancedBufferGeometry(), place = new THREE.InstancedBufferAttribute(new Float32Array(MANY * 4), 4), tone = new THREE.InstancedBufferAttribute(new Float32Array(MANY * 4), 4), turn = new THREE.InstancedBufferAttribute(new Float32Array(MANY), 1), way = new THREE.InstancedBufferAttribute(new Float32Array(MANY * 3), 3)
    shape.setAttribute('position', new THREE.BufferAttribute(square, 3))
    shape.setIndex([0, 1, 2, 0, 2, 3])
    for (const [name, all] of Object.entries({ place, tone, turn, way })) shape.setAttribute(name, all.setUsage(THREE.DynamicDrawUsage))
    // Glow: 0 covers what is behind it, 1 only adds to it (LightEmission).
    const material = new THREE.ShaderMaterial({
      uniforms: { image: { value: await picture(layer.get('Texture').split('/').pop()) }, glow: { value: 0 }, drawn: { value: new THREE.Vector2() } }, transparent: true, depthWrite: false, side: THREE.DoubleSide,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
      vertexShader: `
        attribute vec4 place, tone;
        attribute float turn;
        attribute vec3 way;
        uniform vec2 drawn; // times as long and as wide; 0: it faces the eye
        varying vec2 on; varying vec4 color;
        void main() {
          on = position.xy * .5 + .5;
          color = tone;
          vec4 mid = modelViewMatrix * vec4(place.xyz, 1.);
          if (drawn.x > 0.) { // along its way, turned round that as far to the eye as it goes
            vec3 along = normalize((modelViewMatrix * vec4(way, 0.)).xyz), across = cross(along, normalize(mid.xyz));
            mid.xyz += (along * position.y * drawn.x + across / max(length(across), .001) * position.x * drawn.y) * place.w;
          } else mid.xy += mat2(cos(turn), sin(turn), -sin(turn), cos(turn)) * position.xy * place.w;
          gl_Position = projectionMatrix * mid;
        }`,
      fragmentShader: `
        uniform sampler2D image; uniform float glow;
        varying vec2 on; varying vec4 color;
        void main() {
          vec4 look = texture2D(image, on);
          float solid = look.a * color.a;
          gl_FragColor = vec4(look.rgb * color.rgb * solid, solid * (1. - glow));
        }`,
    })
    const mesh = new THREE.Mesh(shape, material)
    mesh.frustumCulled = false
    mesh.renderOrder = order
    world.add(mesh)
    return { mesh, place, tone, turn, way, material }
  }))
  return {
    draw(renderer, eye, light) {
      fire.layers.forEach(({ layer, all }, n) => {
        const { mesh, place, tone, turn, way, material } = meshes[n], num = name => layer.get(name), [sizes, fades, tints, size, strong, bright, lit] = ['Sizes', 'Fades', 'Colors', 'Size', 'Strength', 'Bright', 'Lit'].map(num)
        mesh.visible = all.length > 0
        mesh.geometry.instanceCount = all.length
        material.uniforms.glow.value = num('Glow')
        material.uniforms.drawn.value.set(...num('Long') > 0 ? stretch(num('Long')) : [0, 0])
        all.forEach((p, k) => {
          const share = p.age / p.life, [r, g, b] = tintAt(tints, share).map((v, c) => v / 255 * bright * (1 + (light[c] - 1) * lit))
          place.array.set([p.x, p.y, p.z, at(sizes, share) * size * (p.size || 1)], k * 4)
          tone.array.set([r, g, b, Math.max(0, Math.min(1, at(fades, share) * strong))], k * 4)
          turn.array[k] = p.turn
          way.array.set([p.vx, p.vy, p.vz], k * 3)
        })
        place.needsUpdate = tone.needsUpdate = turn.needsUpdate = way.needsUpdate = true
      })
      renderer.render(world, eye)
    },
  }
}

const KEPT = 'flame' // what was tuned here, kept in this browser
const said = name => name.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().replace(/^./, c => c.toUpperCase())
export function createFlamePanel(root, { config, defaults, feel }, changed) {
  const el = document.createElement('details'), rows = [], group = (parent, name, open) => { const made = document.createElement('details'), top = document.createElement('summary'); made.open = open; top.textContent = name; made.append(top); parent.append(made); return made }
  el.className = 'flame'
  el.hidden = true
  const title = document.createElement('summary')
  title.textContent = 'Flamethrower'
  el.append(title)
  let kept = {}
  try { kept = JSON.parse(localStorage.getItem(KEPT)) || {} } catch { }
  function keep() {
    const all = {}
    for (const { id, now, was } of rows) if (now() !== was) all[id] = now()
    localStorage.setItem(KEPT, JSON.stringify(all))
    changed()
  }
  const button = (name, act) => { const made = document.createElement('button'); made.textContent = name; made.onclick = () => act(made); return made }
  const trying = document.createElement('input'), label = document.createElement('label'), tools = document.createElement('p')
  trying.type = 'checkbox'
  trying.onchange = () => changed()
  label.append(trying, ' Keep firing')
  tools.append(label, button('Copy changes', async made => {
    let done = 'Copied'
    try { await navigator.clipboard.writeText(R.first(feel.get('Changes')(defaults, config))) } catch { done = 'Not copied' }
    made.textContent = done
    setTimeout(() => { made.textContent = 'Copy changes' }, 1500)
  }), button('Reset', () => { for (const row of rows) row.put(row.was); keep() }))
  el.append(tools)
  function sliders(parent, list, target, before, name) {
    for (const slider of list.list()) {
      const [key, least, most, step] = slider.list(), id = name + key, was = before.get(key), row = document.createElement('label'), bar = document.createElement('input'), value = document.createElement('output')
      const put = v => { target().set(key, v); bar.value = v; value.textContent = +v.toFixed(3); row.classList.toggle('changed', v !== was) }
      Object.assign(bar, { type: 'range', min: least, max: most, step })
      bar.oninput = () => { put(+bar.value); keep() }
      row.append(said(key), value, bar)
      parent.append(row)
      rows.push({ id, was, put, now: () => target().get(key) })
      put(typeof kept[id] === 'number' ? Math.max(least, Math.min(most, kept[id])) : was)
    }
  }
  sliders(group(el, 'Feel and light', true), config.get('Sliders'), () => config, defaults, '')
  for (const name of config.get('Order').list()) sliders(group(el, name, false), config.get('LayerSliders'), () => config.get('Layers').get(name), defaults.get('Layers').get(name), `${name}.`)
  root.append(el)
  return { el, trying: () => trying.checked }
}
