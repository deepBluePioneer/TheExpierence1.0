// What both levels' 3D views share of the hunting monster: what it has in its head, drawn round it, and the
// controls and gauges in the side panel; and how whoever walks inside is the player.
//
//   const hunt = createHunt(scene, host)
//     host: { monster(), walking(), cam(), redraw(), restart(), bring() (a player, if there is none), click ('Click', how a spot is chosen), ground (its height, if the level lies on any) }
//   hunt.begin(monster)   gives a new one the settings here      hunt.preset()
//   hunt.follow()         each frame, when walking inside: the player goes with the camera, or the camera with them
//   hunt.draw(parts, lift)   what it senses, remembers and searches; parts: all that stops its sight; lift: its middle over the floor
//   hunt.enter()   hunt.exit()   just before the camera goes inside, and just before it comes back out
//   hunt.minds(on)        shows or hides that         hunt.shows()   whether it does
//   hunt.now()            what it is doing, in words; undefined for another behavior. Sets the gauges too
//   hunt.rows()           the panel's rows        hunt.key(event)   E hides, F is the flashlight -> whether it was one of them
import * as THREE from '/vendor/three/three.module.js'
import * as rules from '/proving_rules.mjs'
import { FILES } from '/monster.mjs'

export const EYE = 5.5 // studs: eye height
export const RED = '#c9372c', GOLD = '#e0a11b', TEAL = '#0f8a80', BLUE = '#2868c8'
export const vec = p => new THREE.Vector3(p[0], p[1], p[2])
export const spaced = name => name.replace(/([a-z])([A-Z])/g, '$1 $2')

// ---------------------------------------------------------------- Lines and rings
// Materials are kept and shared: throwing them away has the graphics card build them anew, which is slow.
const paints = new Map()
export const paint = (Kind, look) => { const key = Kind.name + JSON.stringify(look); if (!paints.has(key)) paints.set(key, new Kind(look)); return paints.get(key) }
export const line = (points, color, closed) => new (closed ? THREE.LineLoop : THREE.LineSegments)(new THREE.BufferGeometry().setFromPoints(points), paint(THREE.LineBasicMaterial, { color }))
export const pairs = points => points.slice(1).flatMap((p, k) => [points[k], p])
export const tube = (points, color, thick = 0.22) => new THREE.Mesh(new THREE.TubeGeometry(new THREE.CatmullRomCurve3(points), points.length * 2, thick, 6), paint(THREE.MeshBasicMaterial, { color }))
export const ring = ([x, , z], radius, color, y = 0.35) => {
  const mesh = new THREE.Mesh(new THREE.RingGeometry(radius - 0.35, radius, 128).rotateX(-Math.PI / 2), paint(THREE.MeshBasicMaterial, { color, side: THREE.DoubleSide }))
  mesh.position.set(x, y, z)
  return mesh
}
export const clear = group => { for (const { geometry } of group.children) geometry.dispose(); group.clear() }

// ---------------------------------------------------------------- Pieces of the panel
export const add = (tagName, props, ...inside) => { const el = Object.assign(document.createElement(tagName), props); el.append(...inside); return el }
export const ask = (text, checked, change, { redraw }) => add('label', {}, add('input', { type: 'checkbox', checked, onchange: e => { change(e.target.checked); e.target.blur(); redraw() } }), ` ${text}`)

// The monster's code: the viewer's own copy of a file where there is one, or else the game's -> { sources, changed: the files that are copies }
export async function readCode() {
  const changed = []
  const sources = Object.fromEntries(await Promise.all(FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    if (res.headers.get('X-Changed')) changed.push(file)
    return [file, await res.text()]
  })))
  return { sources, changed }
}

const CHASES = { Rush: ', rushing', Ease: ', easing off', Freeze: ', stopped dead', Dart: ', darting aside', Climb: ', over the walls', Fake: ', faking a grab', Warn: ', rearing to grab', Coil: ', grabbing', Reach: ', grabbing', Volley: ', grabbing', Miss: ', missed' }
const CONES = { Edge: [GOLD, 0.1], Normal: [RED, 0.12] }, KINDS = { Walk: 'goes there', Look: 'looks', Feel: 'feels with an arm' }
const UNLOCKS = { CheckHiding: ['Checks cabinets', 'times hidden'], DoubleBack: ['Doubles back', 'times shaken off'], CutOff: ['Cuts you off', 'times out of sight'], Ambush: ['Lies in ambush', 'empty noises'] }
const gauge = (name, max) => { const bar = add('progress', { max, value: 0, ariaLabel: name }), out = add('output', {}); return { row: [add('span', { textContent: name }), bar, out], set(value, text) { bar.value = value; if (out.textContent !== text) out.textContent = text } } }

// The map it finds its ways on (nav.mjs), which stands in for Roblox's navmesh, and the climbs that join it, as navmesh links do.
//   const map = createNavMap(world, () => monster)   map.on(yes)   map.shown()   map.draw(): each frame   map.legend: what the colours are
const FITS = { ball: ['#2f9e5b', 'the monster can go'], person: ['#4a86d8', 'only the player fits'], cut: ['#d8453a', 'closed off from the rest'], link: [GOLD, 'climb links'] }
export function createNavMap(world, monster) {
  const group = new THREE.Group()
  let on = false, drawn
  group.visible = false
  world.add(group)
  const sheet = (strips, color, y) => {
    const at = new Float32Array(strips.length * 12), index = []
    strips.forEach(({ x0, x1, z0, z1, y: floor }, k) => { at.set([x0, floor + y, z0, x0, floor + y, z1, x1, floor + y, z1, x1, floor + y, z0], k * 12); index.push(...[0, 1, 2, 0, 2, 3].map(v => v + k * 4)) })
    const shape = new THREE.BufferGeometry().setAttribute('position', new THREE.BufferAttribute(at, 3)).setIndex(index)
    return new THREE.Mesh(shape, paint(THREE.MeshBasicMaterial, { color, transparent: true, opacity: 0.45, depthWrite: false, side: THREE.DoubleSide }))
  }
  return {
    shown: () => on, on(yes) { on = group.visible = yes },
    legend: add('p', { className: 'fits' }, ...Object.values(FITS).flatMap(([color, text]) => [Object.assign(document.createElement('i'), { style: `background: ${color}` }), `${text} `])),
    draw() {
      const nav = on && monster()?.nav()
      if (!nav || nav === drawn) return
      drawn = nav
      clear(group)
      const { agent, person, routes } = monster(), ball = nav.strips(...agent), key = (x, z, y) => `${x},${z},${Math.round(y * 10)}`, has = new Set()
      for (const { x0, z0, z1, y } of ball) for (let z = z0; z < z1; z++) has.add(key(x0, z, y))
      const alone = [] // where a person can go and the ball can't
      for (const s of nav.strips(...person)) for (let z = s.z0, from = z; z <= s.z1; z++) if (z === s.z1 || has.has(key(s.x0, z, s.y))) { if (z > from) alone.push({ ...s, z0: from, z1: z }); from = z + 1 }
      group.add(sheet(ball.filter(s => !s.cut), FITS.ball[0], 0.2), sheet(alone.filter(s => !s.cut), FITS.person[0], 0.2), sheet([...ball, ...alone].filter(s => s.cut), FITS.cut[0], 0.21))
      if (routes.length) group.add(line(routes.flatMap(r => pairs(r.points.map(p => new THREE.Vector3(p[0] + p[3] * 0.3, p[1] + p[4] * 0.3, p[2] + p[5] * 0.3)))), GOLD))
    },
  }
}

export function createHunt(world, host) {
  const mind = new THREE.Group()
  world.add(mind)
  let preset = 'Normal', roams = false, torch = false, minds = true, wasIn = false

  // Its sight is drawn as solid cones, as far as walls and the ground let it.
  let thought = 0
  function draw(parts, offset) {
    const monster = host.monster(), h = monster?.hunt()
    mind.visible = !!h && minds
    if (!h || !minds || performance.now() - thought < 100) return
    thought = performance.now()
    clear(mind)
    const { X, Y, Z } = monster.ball.props.CFrame.Position, at = [X, Y, Z], low = Y - offset + 0.25, c = key => h.config.get(key), sees = Math.max(...c('Cones').arr.map(o => o.get('Range'))) * c('SightRange'), near = parts.filter(p => Math.hypot(p.at[0] - X, p.at[1] - Y, p.at[2] - Z) < sees + Math.hypot(...p.size) / 2 && rules.away(p, at) < sees)
    const look = vec(h.look), right = look.clone().cross(new THREE.Vector3(0, 1, 0)).normalize(), up = right.clone().cross(look)
    for (const cone of c('Cones').arr) {
      const name = cone.get('Name'), range = cone.get('Range') * (name === 'Close' ? 1 : c('SightRange'))
      if (name === 'Close') { mind.add(ring([X, 0, Z], range, RED, low)); continue }
      // Where a look ends: `across` and `high` are parts of the cone's half width and height. The ground stops it too.
      const wide = cone.get('Angle') * Math.PI / 360, tall = cone.get('Height') * Math.PI / 360
      const end = (across, high) => {
        const a = across * wide, b = high * tall, to = look.clone().multiplyScalar(Math.cos(a) * Math.cos(b)).addScaledVector(right, Math.sin(a) * Math.cos(b)).addScaledVector(up, Math.sin(b)).multiplyScalar(range).toArray()
        const far = Math.min(rules.cast(near, at, to)?.t ?? 1, host.ground !== undefined && to[1] < 0 ? (host.ground + 0.2 - Y) / to[1] : 1)
        return at.map((v, k) => v + to[k] * far)
      }
      const AROUND = 28, RINGS = 3, [color, opacity] = CONES[name]
      const rings = Array.from({ length: RINGS }, (_, n) => Array.from({ length: AROUND }, (_, k) => end(Math.cos(k / AROUND * 2 * Math.PI) * (n + 1) / RINGS, Math.sin(k / AROUND * 2 * Math.PI) * (n + 1) / RINGS)))
      const middle = end(0, 0), rim = rings.at(-1), faces = []
      for (let k = 0; k < AROUND; k++) {
        const l = (k + 1) % AROUND
        faces.push(...at, ...rim[k], ...rim[l], ...middle, ...rings[0][k], ...rings[0][l])
        for (let n = 1; n < RINGS; n++) faces.push(...rings[n - 1][k], ...rings[n][k], ...rings[n][l], ...rings[n - 1][k], ...rings[n][l], ...rings[n - 1][l])
      }
      const shape = new THREE.BufferGeometry()
      shape.setAttribute('position', new THREE.Float32BufferAttribute(faces, 3))
      mind.add(new THREE.Mesh(shape, paint(THREE.MeshBasicMaterial, { color, transparent: true, opacity, side: THREE.DoubleSide, depthWrite: false })), line(rim.map(vec), color, true))
    }
    mind.add(ring([X, 0, Z], c('WalkLoudness'), BLUE, low)) // hears walking this far
    const post = (p, color, tall = 7) => mind.add(tube([[p[0], p[1] + 0.2, p[2]], [p[0], p[1] + tall, p[2]]].map(vec), color, 0.3), ring(p, 1.6, color, p[1] + 0.35))
    if (h.lastSeen) post([h.lastSeen[0], h.lastSeen[1] - 3, h.lastSeen[2]], RED)
    if (h.stalk) {
      const { center, radius, inner, spot, spots } = h.stalk
      mind.add(ring(center, radius, TEAL, center[1] + 0.4))
      if (inner) mind.add(ring(center, inner, TEAL, center[1] + 0.4))
      for (const s of spots) mind.add(ring(s.at, 1.6, TEAL, s.at[1] + 0.4))
      if (spot) post(spot.at, TEAL, 5)
    }
    if (h.away && h.stage === 'Away') post(h.away, GOLD, 12)
  }

  // What it is doing and why.
  const HAULS = { Brace: 'stopping to grapple the walls', Shoot: 'grappling the walls ahead', Pull: 'hauling itself along the walls' }
  const CEILING = { Brace: 'stopping under the ceiling', Shoot: 'grappling the ceiling', Up: 'hauling itself up to the ceiling', Aloft: 'on the ceiling', Down: 'dropping', Land: 'landing' }
  function doing(h) { const more = h.dangling ? 'on the ceiling, its limbs hanging down for someone to walk into' : CEILING[h.ceiling] || HAULS[h.haul]; return job(h) + (more ? `, ${more}` : '') }
  function job(h) {
    const s = h.stalk, round = { Noise: 'a noise', Lost: 'where it lost them', Hint: "the director's hint" }
    if (h.job === 'Stalk' && s) return `Searching round ${round[s.cause]}${s.pass ? `, pass ${s.pass} within ${s.radius} studs` : ''}${s.spot ? ` (${h.tip ? 'feeling' : KINDS[s.spot.kind]})` : ''}`
    if (h.job === 'Away') return h.arrived ? h.ambush ? 'Lying in ambush' : 'Away, waiting' : h.ambush ? 'Going to lie in ambush' : 'Going away'
    return { Chase: `${h.lost ? 'Chasing, to where it last saw them' : 'Chasing: it sees them'}${CHASES[h.snatch === 'None' ? h.doing : h.faking ? 'Fake' : h.snatch] || ''}`, Grab: h.snatch === 'Rip' ? 'Tearing' : 'Holding them, closing in', Gather: 'Pulling its arm in', CheckHiding: 'Checking a cabinet', Sweep: 'Patrolling' }[h.job] || spaced(h.job)
  }
  const gauges = { sight: gauge('Sight', 1), hearing: gauge('Hearing', 1), menace: gauge('Menace', 100) }, director = add('p', {}), learned = add('div', {})
  const buttons = Object.fromEntries(Object.entries(UNLOCKS).map(([name, [text]]) => [name, add('button', { className: 'station', onclick: () => { host.monster()?.hunt()?.unlock(name); host.redraw() } }, add('span', { textContent: text }), add('small', {}))]))
  learned.append(...Object.values(buttons))
  function sensed(h) {
    gauges.sight.set(h.sight, h.certain ? 'certain' : h.visible ? h.cone.toLowerCase() : h.sight ? 'fading' : 'nothing')
    gauges.hearing.set(h.hearing, h.hearing > 0.02 ? 'steps' : 'nothing')
    gauges.menace.set(h.menace, Math.round(h.menace))
    const peak = h.config.get('Scares'), text = h.stage === 'Away' ? 'The director keeps it away to give them a break.' : h.wants ? 'The director wants it gone, once it is done here.' : `The director lets it hunt. Scares this visit: ${h.scares} of ${peak}.`
    if (director.textContent !== text) director.textContent = text
    for (const [name, button] of Object.entries(buttons)) {
      const { Count, Minutes } = Object.fromEntries(['Count', 'Minutes'].map(k => [k, h.config.get('Unlocks').get(name).get(k)])), on = !!h.unlocked[name], text = on ? 'Learned' : `Learn now. By itself after ${Minutes} minutes, or ${h.counts[name] || 0} of ${Count} ${UNLOCKS[name][1]}`
      if (button.lastChild.textContent !== text) button.lastChild.textContent = text
      button.disabled = on
    }
  }
  const rows = () => [
    add('div', { className: 'mind' }, ...Object.values(gauges).flatMap(g => g.row)), director,
    add('div', { className: 'doing' },
      ask('Walks about', roams, on => { roams = on; if (on) host.bring?.(); host.monster()?.roam(on && !host.walking()) }, host),
      ask('Flashlight', torch, light, host),
      add('button', { textContent: 'Make a noise', title: 'Loud, where the player is', onclick: () => { host.bring?.(); const monster = host.monster(), at = monster?.at(); if (at) monster.noise(at, 80); host.redraw() } })),
    add('p', { textContent: `${host.click} a cabinet to hide the player. Walking inside, E hides you and lets you out, F is the flashlight, and you walk at the speed of the game: 16 studs a second.` }),
    add('label', {}, 'How hard it hunts ', add('select', { onchange: e => { preset = e.target.value; host.restart(); e.target.blur() } }, ...['Calm', 'Normal', 'Relentless'].map(name => add('option', { value: name, textContent: name, selected: name === preset })))),
    add('h2', { textContent: 'What it learns' }), learned,
  ]
  function light(on) { torch = on; host.monster()?.torch(on) }
  function follow() {
    const monster = host.monster()
    if (host.walking()) {
      const inside = monster.hidden()
      if (inside) Object.assign(host.cam(), { x: inside.at[0] + inside.out[0] * (inside.size[0] / 2 + 0.3), y: inside.at[1] - inside.size[1] / 2 + EYE, z: inside.at[2] + inside.out[2] * (inside.size[2] / 2 + 0.3) }) // looks out through its doors
      else if (wasIn) { const [x, y, z] = monster.at(); Object.assign(host.cam(), { x, y: y + EYE, z }) } // where it let them out
      else { const { x, y, z, yaw } = host.cam(); monster.put([x, y - EYE, z], -yaw) }
      wasIn = !!inside
    }
  }
  function key(e) {
    const key = e.key.toLowerCase(), monster = host.monster(), cam = host.cam()
    if (!host.walking() || !monster || !'ef'.includes(key) || e.repeat || e.metaKey || e.ctrlKey || e.target.closest?.('input, select, textarea')) return false
    if (key === 'f') { light(!torch); return true }
    if (monster.hidden()) { monster.unhide(); return true }
    const near = monster.cabinets.find(c => Math.hypot(c.exit[0] - cam.x, c.exit[2] - cam.z) < 6 && Math.abs(c.exit[1] - cam.y + EYE) < 6) // HidingConfig.Reach
    if (near) { monster.hide(near); if (monster.hidden()) cam.yaw = Math.atan2(near.out[0], -near.out[2]) }
    return true
  }
  return {
    draw, rows, key, follow, preset: () => preset,
    now() { const h = host.monster()?.hunt(); if (h) sensed(h); return h && doing(h) },
    begin(monster) { monster.torch(torch); monster.roam(roams && !host.walking()) },
    enter() { host.monster()?.unhide(); host.monster()?.roam(false); wasIn = false }, // going to walk inside
    exit() { host.monster()?.roam(roams) }, // and back out
    minds(on) { minds = on; mind.visible = on; host.redraw() }, shows: () => minds, clear: () => clear(mind),
  }
}
