import fs from 'node:fs'
import { G as W } from './make_level.mjs'

// scene.js without a screen, for the checks -> a function: the corners it draws for a level (9 numbers each), and where each kind of thing ends.
// Its .view is the scene itself.
export const drawing = async () => {
  const dir = new URL('.', import.meta.url)
  const element = () => ({ replaceChildren() { }, appendChild() { }, addEventListener() { }, querySelector: element, style: {}, clientWidth: 9, clientHeight: 9 })
  Object.assign(globalThis, { document: { createElement: element }, addEventListener() { }, ResizeObserver: class { observe() { } }, requestAnimationFrame() { }, devicePixelRatio: 1 })
  let scene = fs.readFileSync(new URL('scene.js', dir), 'utf8')
  const swap = (from, to) => {
    if (!scene.includes(from)) throw Error(`drawing.mjs: scene.js no longer has "${from}"`)
    scene = scene.replaceAll(from, to)
  }
  swap("'/vendor/three/three.module.js'", `'${new URL('vendor/three/three.module.js', dir)}'`)
  for (const name of ['looks', 'hunt_words', 'avatar']) swap(`'/${name}.mjs'`, `'${new URL(`${name}.mjs`, dir)}'`)
  swap('new THREE.WebGLRenderer({ canvas, antialias: true })', '{ capabilities: { getMaxAnisotropy: () => 1 } }')
  swap('function dress() {', 'function dress() { return true') // no images: every texture's own colour is white
  swap('means.get(name)', '[1, 1, 1]')
  swap('function letter() {', 'function letter() { return')
  swap('function layerOf(id) {', 'function layerOf(id) { return 0')
  swap('const buffer = new THREE.InterleavedBuffer(', 'globalThis.drawn = { out, parts }\n    const buffer = new THREE.InterleavedBuffer(')
  const { createScene } = await import('data:text/javascript;base64,' + Buffer.from(scene).toString('base64'))
  const view = createScene(element(), () => { }, W)
  return Object.assign(L => { view.update(L, L.spaces.length + L.openings.length + 3, null); return globalThis.drawn }, { view })
}
