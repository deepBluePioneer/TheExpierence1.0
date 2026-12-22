// The ball monster's proving grounds in 3D: the test level, with the monster
// running at one of its stations. The level, the numbers and the monster's code
// are all the game's own (proving_grounds.json, monster.mjs).
//
//   const ground = await createGround(element, panel)
//   ground.show()   ground.fit()   ground.walk()   ground.cam
//   ground.roofs(on)    the lab's ceiling, which is always there when walking
//   ground.routes(on)   every climb route
//   ground.minds(on)    what the hunting monster sees, remembers and searches
//   ground.choose({ behavior, station })
//   ground.monster()    the one running now
import * as THREE from '/vendor/three/three.module.js'
import { steer } from '/scene.js'
import * as rules from '/proving_rules.mjs'
import { createMonster, FILES } from '/monster.mjs'
import { createMonsterView } from '/monster_view.mjs'

const EYE = 5.5, REACH = 1.2, STEP = 2.5 // studs: eye height, how close to things you can walk, how high you step up
const RED = '#c9372c', GOLD = '#e0a11b', TEAL = '#0f8a80', BLUE = '#2868c8'
const vec = p => new THREE.Vector3(p[0], p[1], p[2])
const spaced = name => name.replace(/([a-z])([A-Z])/g, '$1 $2')

export async function createGround(root, panel) {
  const res = await fetch('/proving_grounds.json')
  if (!res.ok) throw Error(`proving_grounds.json: ${res.status}`)
  const data = await res.json(), config = data.config
  const canvas = root.querySelector('canvas'), labels = root.querySelector('.labels')
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, logarithmicDepthBuffer: true })
  renderer.outputColorSpace = THREE.LinearSRGBColorSpace // colours are mixed as they are, as in the museum
  renderer.shadowMap.enabled = true
  const solid = rules.solids(data), routes = rules.routesOf(data), cage = rules.cageOf(data)
  const cabinets = rules.cabinetsOf(data) // only there for Hunt, which looks into them
  let offset = rules.stands(config)
  const world = new THREE.Scene(), eye = new THREE.PerspectiveCamera()
  world.background = new THREE.Color('#dfe6ea')
  const sun = new THREE.DirectionalLight('#fff4e0', 2)
  sun.position.set(90, 260, 120)
  sun.castShadow = true
  sun.shadow.mapSize.set(4096, 4096)
  sun.shadow.normalBias = 0.3
  Object.assign(sun.shadow.camera, { left: -230, right: 200, top: 190, bottom: -190, near: 1, far: 600 })
  world.add(sun, new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2))

  // ---------------------------------------------------------------- The level: one mesh for all parts alike
  const wedge = new THREE.BufferGeometry()
  const [a, b, c, d, e, f] = [[-.5, -.5, -.5], [.5, -.5, -.5], [-.5, -.5, .5], [.5, -.5, .5], [-.5, .5, .5], [.5, .5, .5]]
  wedge.setAttribute('position', new THREE.Float32BufferAttribute([a, b, d, a, d, c, c, d, f, c, f, e, a, e, f, a, f, b, a, c, e, b, f, d].flat(), 3))
  wedge.computeVertexNormals()
  const SHAPES = { Block: new THREE.BoxGeometry(), Wedge: wedge, Ball: new THREE.SphereGeometry(0.5, 20, 14), Cylinder: new THREE.CylinderGeometry(0.5, 0.5, 1, 28).rotateZ(-Math.PI / 2) }
  const placed = part => {
    const m = new THREE.Matrix4()
    if (part.turn) m.makeBasis(...[0, 3, 6].map(k => vec(part.turn.slice(k))))
    return m.setPosition(...part.at)
  }
  const overhead = part => part.room && part.at[1] - part.size[1] / 2 > 25 // the lab's ceiling, with its lamps and pipes
  const alike = new Map(), ceiling = [], front = [], lamps = []
  for (const part of data.parts) {
    const key = [part.shape, part.material === 'Neon', part.clear || 0, !!overhead(part), !!part.front, !!part.light].join()
    if (!alike.has(key)) alike.set(key, [])
    alike.get(key).push(part)
  }
  const tone = new THREE.Color(), size = new THREE.Vector3()
  for (const parts of alike.values()) {
    const [first] = parts, look = first.clear ? { transparent: true, opacity: 1 - first.clear, depthWrite: false } : {}
    const mesh = new THREE.InstancedMesh(SHAPES[first.shape], first.material === 'Neon' ? new THREE.MeshBasicMaterial(look) : new THREE.MeshLambertMaterial(look), parts.length)
    parts.forEach((part, k) => {
      mesh.setMatrixAt(k, placed(part).scale(size.set(...part.size)))
      mesh.setColorAt(k, tone.setRGB(...part.color.map(v => v / 255)))
    })
    mesh.castShadow = !first.clear && first.material !== 'Neon'
    mesh.receiveShadow = true
    mesh.frustumCulled = false
    world.add(mesh)
    if (overhead(first)) ceiling.push(mesh)
    if (first.front) front.push(mesh)
    if (first.light) lamps.push({ mesh, parts })
  }
  const floor = new THREE.Mesh(new THREE.PlaneGeometry(1200, 1200).rotateX(-Math.PI / 2), new THREE.MeshLambertMaterial({ color: '#a9aba6' }))
  floor.position.set(-10, -0.03, 0)
  floor.receiveShadow = true
  const grid = new THREE.GridHelper(480, 120, '#6d706c', '#8f928d') // a square is a tile, 4 x 4 studs
  grid.position.set(-8, -0.01, 0)
  world.add(floor, grid)

  // What is written on signs and screens. Each face: which way it looks, and which way its text runs.
  const FACES = { Right: [[1, 0, 0], [0, 0, -1]], Left: [[-1, 0, 0], [0, 0, 1]], Top: [[0, 1, 0], [1, 0, 0]], Bottom: [[0, -1, 0], [1, 0, 0]], Back: [[0, 0, 1], [1, 0, 0]], Front: [[0, 0, -1], [-1, 0, 0]] }
  for (const part of data.parts) for (const { face, back, texts } of part.labels || []) {
    const [n, x] = FACES[face].map(vec), y = n.clone().cross(x), on = way => Math.abs(way.dot(vec(part.size)))
    const wide = on(x), high = on(y), g = document.createElement('canvas').getContext('2d'), fine = Math.min(80, 1024 / wide)
    Object.assign(g.canvas, { width: wide * fine, height: high * fine })
    if (back) { g.fillStyle = `rgb(${back})`; g.fillRect(0, 0, g.canvas.width, g.canvas.height) }
    for (const { text, color, at, size: [w, h], left } of texts) {
      const lines = text.split('\n'), W = w * g.canvas.width, H = h * g.canvas.height
      g.font = '700 100px Helvetica, Arial, sans-serif'
      const tall = Math.min(H / lines.length / 1.15, W / Math.max(...lines.map(l => g.measureText(l).width)) * 100)
      Object.assign(g, { font: `700 ${tall}px Helvetica, Arial, sans-serif`, fillStyle: `rgb(${color})`, textAlign: left ? 'left' : 'center', textBaseline: 'middle' })
      lines.forEach((line, k) => g.fillText(line, at[0] * g.canvas.width + (left ? 0 : W / 2), at[1] * g.canvas.height + H / 2 + (k - (lines.length - 1) / 2) * tall * 1.15))
    }
    const map = new THREE.CanvasTexture(g.canvas)
    map.anisotropy = 8
    const sign = new THREE.Mesh(new THREE.PlaneGeometry(wide, high), new THREE.MeshBasicMaterial({ map, transparent: true }))
    sign.applyMatrix4(placed(part).multiply(new THREE.Matrix4().makeBasis(x, y, n).setPosition(n.clone().multiplyScalar(on(n) / 2 + 0.02))))
    world.add(sign)
  }

  // ---------------------------------------------------------------- The monster, running
  const lockers = new THREE.Group(), WOOD = new THREE.MeshLambertMaterial({ color: '#5b4636' }), SLAT = new THREE.MeshLambertMaterial({ color: '#3f2f24' })
  for (const { at, size, out } of cabinets) {
    const box = new THREE.Mesh(SHAPES.Block, WOOD), front = [0, 2].map(k => at[k] + out[k] * (size[k] / 2 + 0.03)), across = out[0] ? 2 : 0
    box.position.set(...at)
    box.scale.set(...size)
    box.castShadow = box.receiveShadow = true
    lockers.add(box)
    for (const side of [-1, 1]) { // its two doors
      const door = new THREE.Mesh(SHAPES.Block, SLAT), place = [front[0], at[1], front[1]], thin = [0.08, size[1] - 0.8, 0.08]
      place[across] += side * size[across] / 4
      thin[across] = size[across] / 2 - 0.3
      door.position.set(...place)
      door.scale.set(...thin)
      lockers.add(door)
    }
  }
  lockers.visible = false
  world.add(lockers)
  const view = createMonsterView(world)
  let sources, changed = [], monster = null, paused = false, wrong = '', due = 0, way = null, alarm = false, preset = 'Normal', roams = false, torch = false, minds = true, wasIn = false
  // Its code: the viewer's own copy of a file where there is one, or else the game's.
  async function read() {
    changed = []
    sources = Object.fromEntries(await Promise.all(FILES.map(async file => {
      const res = await fetch(`/game/${file}`)
      if (!res.ok) throw Error(`${file}: ${res.status}`)
      if (res.headers.get('X-Changed')) changed.push(file)
      return [file, await res.text()]
    })))
  }
  await read()
  const alone = () => !joins && !walking()
  function start() {
    wrong = ''
    way = null
    for (const mesh of trail.children) mesh.geometry.dispose()
    trail.clear()
    try {
      const { x, y, z } = beside()
      monster = createMonster({ data, sources, behavior, at: station.at, player: alone() ? undefined : [x, y - EYE, z], preset })
      monster.torch(torch)
      monster.roam(roams && !walking())
      // The numbers shown are the ones it runs on.
      for (const [key, value] of monster.config.entries()) if (key !== 'Behavior' && typeof value !== 'object') config[key] = value
      offset = rules.stands(config)
    } catch (e) { fail(e) }
  }
  function fail(e) {
    console.error(e)
    monster = null
    wrong = e.message
    say()
  }
  // One frame of it. It steps 60 times a second, as in the game, however fast this draws.
  function run(dt) {
    if (walking()) {
      const inside = monster.hidden()
      if (inside) Object.assign(cam, { x: inside.at[0] + inside.out[0] * (inside.size[0] / 2 + 0.3), y: EYE, z: inside.at[2] + inside.out[2] * (inside.size[2] / 2 + 0.3) }) // looks out through its doors
      else if (wasIn) { const [x, y, z] = monster.at(); Object.assign(cam, { x, y: y + EYE, z }) } // where it let them out
      else monster.put([cam.x, cam.y - EYE, cam.z], -cam.yaw)
      wasIn = !!inside
    }
    due = Math.min(due + dt, 0.05)
    const from = monster.ball.props.CFrame.Position
    try { for (; due >= 1 / 60; due -= 1 / 60) monster.step(1 / 60) } catch (e) { return fail(e) }
    if (follow && !walking()) { const to = monster.ball.props.CFrame.Position; cam.x += to.X - from.X; cam.y += to.Y - from.Y; cam.z += to.Z - from.Z }
    view.draw(monster, { player: !walking() })
    think()
    const whole = monster.glass().some(p => p.front), track = monster.track()
    for (const mesh of front) mesh.visible = whole
    if (track !== way) { // the way it is going, in red where its body goes into something
      way = track
      for (const { geometry } of trail.children) geometry.dispose()
      trail.clear()
      const points = track || [], deep = points.map(p => inside(p) > 0.5)
      for (let k = 0; k < points.length - 1;) {
        let to = k + 1
        while (to < points.length - 1 && deep[to] === deep[k]) to++
        trail.add(tube(points.slice(k, to + 1).map(vec), deep[k] ? RED : BLUE, 0.12))
        k = to
      }
    }
    const alert = !!monster.ball.attributes.CageAlert
    if (alert !== alarm) {
      alarm = alert
      for (const { mesh, parts } of lamps) { parts.forEach((part, k) => mesh.setColorAt(k, tone.setRGB(...(alert ? monster.alert : part.color).map(v => v / 255)))); mesh.instanceColor.needsUpdate = true }
    }
    say()
  }

  // ---------------------------------------------------------------- What the behavior does here
  const mind = new THREE.Group(), marks = new THREE.Group(), all = new THREE.Group(), trail = new THREE.Group()
  all.visible = false
  world.add(marks, all, trail, mind)
  // Materials are kept and shared: throwing them away has the graphics card build them anew, which is slow.
  const paints = new Map()
  const paint = (Kind, look) => { const key = Kind.name + JSON.stringify(look); if (!paints.has(key)) paints.set(key, new Kind(look)); return paints.get(key) }
  const line = (points, color, closed) => new (closed ? THREE.LineLoop : THREE.LineSegments)(new THREE.BufferGeometry().setFromPoints(points), paint(THREE.LineBasicMaterial, { color }))
  const pairs = points => points.slice(1).flatMap((p, k) => [points[k], p])
  const tube = (points, color, thick = 0.22) => new THREE.Mesh(new THREE.TubeGeometry(new THREE.CatmullRomCurve3(points), points.length * 2, thick, 6), paint(THREE.MeshBasicMaterial, { color }))
  const ring = ([x, , z], radius, color, y = 0.35) => {
    const mesh = new THREE.Mesh(new THREE.RingGeometry(radius - 0.35, radius, 128).rotateX(-Math.PI / 2), paint(THREE.MeshBasicMaterial, { color, side: THREE.DoubleSide }))
    mesh.position.set(x, y, z)
    return mesh
  }
  const frame = ({ at, size, turn }, color) => { // a box's edges
    const mesh = new THREE.LineSegments(new THREE.EdgesGeometry(new THREE.BoxGeometry(...size)), paint(THREE.LineBasicMaterial, { color }))
    mesh.applyMatrix4(placed({ at, turn }))
    return mesh
  }
  // What the hunting monster has in its head. Its sight is drawn as solid cones, as far as walls and the ground let it.
  const CONES = { Edge: [GOLD, 0.1], Normal: [RED, 0.12], Focused: [RED, 0.2] }, KINDS = { Walk: 'goes there', Look: 'looks', Feel: 'feels with an arm' }
  let thought = 0
  function think() {
    const h = monster?.hunt()
    mind.visible = !!h && minds
    if (!h || !minds || performance.now() - thought < 100) return
    thought = performance.now()
    clear(mind)
    const { X, Y, Z } = monster.ball.props.CFrame.Position, at = [X, Y, Z], low = Y - offset + 0.25, c = key => h.config.get(key), sees = Math.max(...c('Cones').arr.map(o => o.get('Range'))) * c('SightRange'), parts = [...solid, ...cabinets].filter(p => rules.away(p, at) < sees)
    const look = vec(h.look), right = look.clone().cross(new THREE.Vector3(0, 1, 0)).normalize(), up = right.clone().cross(look)
    for (const cone of c('Cones').arr) {
      const name = cone.get('Name'), range = cone.get('Range') * (name === 'Close' ? 1 : c('SightRange'))
      if (name === 'Close') { mind.add(ring([X, 0, Z], range, RED, low)); continue }
      if (cone.get('Focus') && !h.focused) continue
      // Where a look ends: `across` and `high` are parts of the cone's half width and height. The ground stops it too.
      const wide = cone.get('Angle') * Math.PI / 360, tall = cone.get('Height') * Math.PI / 360
      const end = (across, high) => {
        const a = across * wide, b = high * tall, to = look.clone().multiplyScalar(Math.cos(a) * Math.cos(b)).addScaledVector(right, Math.sin(a) * Math.cos(b)).addScaledVector(up, Math.sin(b)).multiplyScalar(range).toArray()
        const far = Math.min(rules.cast(parts, at, to)?.t ?? 1, to[1] < 0 ? (0.2 - Y) / to[1] : 1)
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
  const clear = group => { for (const { geometry } of group.children) geometry.dispose(); group.clear() }
  const lifted = route => route.points.map(p => new THREE.Vector3(p[0] + p[3] * 0.3, p[1] + p[4] * 0.3, p[2] + p[5] * 0.3))
  for (const made of ['builder', 'hand']) all.add(line(data.routes.filter(r => r.made === made).flatMap(r => pairs(lifted(r))), made === 'hand' ? GOLD : TEAL))

  let behavior = 'Wander', station = data.stations.find(s => s.name === 'Pillars'), joins = false, follow = false, tags = [], shown = false, roofed = false
  const cam = { x: 0, y: 0, z: 0, yaw: 0, pitch: 1, dist: 300 }
  const { walking, redraw, look } = steer(root, canvas, cam, stride, draw)
  const tag = (el, x, y, z, near) => { labels.append(el); tags.push({ el, x, y, z, near }); return el }
  const note = (text, x, y, z) => tag(Object.assign(document.createElement('span'), { textContent: text }), x, y, z, true)

  // How far into something solid the ball's body is at a point of its way.
  const inside = point => rules.RADIUS - Math.min(rules.RADIUS, ...solid.map(p => p.front && !monster?.glass().includes(p) ? Infinity : rules.away(p, point)))

  function show() {
    shown = true
    clear(marks)
    clear(mind)
    lockers.visible = behavior === 'Hunt'
    document.getElementById('groundMind').hidden = behavior !== 'Hunt'
    cam.pace = behavior === 'Hunt' ? 16 : undefined // as fast as in the game: it is a chase
    labels.replaceChildren()
    tags = []
    const [x, , z] = station.at, y = rules.floorAt(solid, [x, 6, z]), middle = [x, y + offset, z], here = routes.get(station.group) || []
    const caged = station.name === 'Cage', facts = []
    for (const s of data.stations) {
      const el = Object.assign(document.createElement('button'), { textContent: `${s.order} ${spaced(s.name)}`, onclick: () => choose({ station: s.name }) })
      if (s === station) el.style.cssText += 'background:#2b2a28;color:#fff'
      tag(el, s.at[0], 21, s.at[2])
    }
    const deep = inside(middle)
    if (deep > 0.05) facts.push(`On its pad, the ball's body is ${deep.toFixed(1)} studs into something solid.`)
    const low = rules.headroom(solid, station.group), tall = offset + rules.RADIUS
    if (low < 30) facts.push(`Lowest ceiling: ${+low.toFixed(1)} studs. On its legs the ball is ${+tall.toFixed(1)} tall${low < tall ? `, so its top goes ${(tall - low).toFixed(1)} into it` : ''}.`)

    const go = rules.BEHAVIORS[behavior]
    if (go.cage && !caged) facts.push(`There is no glass within ${config.CageRange} studs here, so ${spaced(behavior)} does nothing. It needs station 0, Cage.`)
    else if (behavior === 'Hunt') {
      cabinets.forEach(({ at }, k) => note(`Cabinet ${k + 1}`, at[0], at[1] + 6, at[2]))
      facts.push('Drawn round it: its sight (yellow at the edge, red ahead, darker where it looks closely), and in blue how far it hears you walk, or half that through a wall. Red post: where it last saw you. Green: its search. Yellow post: where it goes to be away.', '3 cabinets to hide in are only here, not in the game\'s level.')
    } else if (behavior === 'Wander') {
      if (caged) facts.push('The cell shuts it in, so it finds no way out to any route. It can only walk about inside.')
      else facts.push(here.length ? `${here.length} climb routes start here, ${here.filter(rules.crossesCeiling).length} across a ceiling.` : `Nothing to climb here. It may walk to one of the ${data.routes.length} routes elsewhere.`, 'The line is the way it is going, in red where its body goes over half a stud into a wall.')
      marks.add(ring(middle, config.WanderRadius, BLUE))
      note(`Floor walks: up to ${config.WanderRadius} studs`, x + config.WanderRadius, 1, z)
    } else if (behavior === 'Reach') {
      for (const [far, text] of [[config.ArmMinLength, 'Shortest arm'], [config.ArmMaxLength, 'Longest arm']]) {
        marks.add(ring(middle, far, GOLD))
        note(`${text}: ${far} studs`, x + far, 1, z)
      }
      if (here.length) marks.add(line(here.flatMap(r => pairs(lifted(r))), GOLD))
      facts.push(`${config.ArmClimbChance * 100}% of its arms head for a climb route${here.length ? `: the ${here.length} here are drawn in gold` : '; none start here'}.`)
    } else if (behavior === 'Grapple') {
      const seen = rules.sightOf(solid, middle, config.GrabRange), fan = new THREE.BufferGeometry()
      const at = p => [p[0], y + 0.3, p[2]]
      fan.setAttribute('position', new THREE.Float32BufferAttribute(seen.flatMap((p, k) => [...at(middle), ...at(seen[(k + 1) % seen.length]), ...at(p)]), 3))
      marks.add(new THREE.Mesh(fan, paint(THREE.MeshBasicMaterial, { color: RED, transparent: true, opacity: 0.35, side: THREE.DoubleSide, depthWrite: false })), ring(middle, config.GrabRange, RED))
      note(`Grabs within ${config.GrabRange} studs`, x + config.GrabRange, 1, z)
      const open = seen.reduce((sum, p) => sum + Math.hypot(p[0] - x, p[2] - z) ** 2, 0) / seen.length / config.GrabRange ** 2
      facts.push(`It can see ${Math.round(open * 100)}% of the floor within its reach.${caged ? ' The glass stops its arms: this is only the inside of the cell.' : ''}`)
    } else {
      const { hole, out } = cage, pane = cage.front, over = part => ({ ...part, size: part.size.map(v => v + 0.15) })
      const [hx, hy, hz] = hole
      if (behavior === 'Caged') {
        const zone = data.zones.find(s => s.name === 'LungeZone')
        for (const p of cage.panes) marks.add(frame(over(p), RED))
        marks.add(frame(zone, GOLD))
        note('Lunge zone', zone.at[0] + zone.size[0] / 2, 1, zone.at[2] + zone.size[2] / 2)
        facts.push(`${cage.panes.length} panes of glass, all within its ${config.CageRange} stud reach.`)
      } else if (behavior === 'CageEscape') {
        const [ex, , ez] = rules.escapeOf(data).at(-1)
        marks.add(ring([ex, 0, ez], rules.RADIUS, GOLD), frame(over(pane), RED))
        note('Stops here', ex, 0.5, ez + 5)
      } else {
        const edge = config.CageCrackEdge * 2
        marks.add(frame(over(pane), RED), frame({ ...pane, size: [pane.size[0] - edge, pane.size[1] - edge, pane.size[2] + 0.2] }, GOLD))
        note('Front window', hx, hy + pane.size[1] / 2 + 1, hz)
        if (behavior === 'CageBreak') {
          marks.add(ring([hx, 0, hz], config.CageBreakBurstRadius, GOLD))
          note('Hardest shards', hx + out[0] * config.CageBreakBurstRadius, 1, hz + out[2] * config.CageBreakBurstRadius)
        }
      }
    }
    side(facts)
    redraw()
  }

  // ---------------------------------------------------------------- The side panel
  const now = document.createElement('p'), ON = { Floor: 'on the floor', Wall: 'on a wall', Ceiling: 'on the ceiling' }
  now.setAttribute('role', 'status')
  function say() {
    let text = wrong && `Its code stopped: ${wrong}`
    if (monster) {
      const { Context } = monster.ball.attributes, health = monster.health(), limbs = monster.ball.attributes.GrabCaught
      const hunting = monster.hunt()
      if (hunting) sensed(hunting)
      text = `${paused ? 'Paused' : 'Now'}: ${hunting ? doing(hunting) : monster.phase() === 'None' ? 'Waiting' : spaced(monster.phase())}, ${ON[Context]}.${health === 0 ? ' The player is dead, and comes back in a moment.' : limbs ? ` It holds ${limbs} of the player's limbs.` : ''}`
    }
    if (now.textContent !== text) now.textContent = text
  }
  const add = (tagName, props, ...inside) => { const el = Object.assign(document.createElement(tagName), props); el.append(...inside); return el }
  // What it is doing and why.
  function doing(h) {
    const s = h.stalk, round = { Noise: 'a noise', Lost: 'where it lost them', Hint: "the director's hint" }
    if (h.job === 'Stalk' && s) return `Searching round ${round[s.cause]}${s.pass ? `, pass ${s.pass} within ${s.radius} studs` : ''}${s.spot ? ` (${h.tip ? 'feeling' : KINDS[s.spot.kind]})` : ''}`
    if (h.job === 'Away') return h.arrived ? h.ambush ? 'Lying in ambush' : 'Away, waiting' : h.ambush ? 'Going to lie in ambush' : 'Going away'
    return { Chase: h.lost ? 'Chasing, to where it last saw them' : 'Chasing: it sees them', Grab: 'Grabbing', Gather: 'Pulling its arm in', CheckHiding: 'Checking a cabinet', Sweep: 'Patrolling' }[h.job] || spaced(h.job)
  }
  const UNLOCKS = { CheckHiding: ['Checks cabinets', 'times hidden'], DoubleBack: ['Doubles back', 'times shaken off'], CutOff: ['Cuts you off', 'times out of sight'], Ambush: ['Lies in ambush', 'empty noises'] }
  const gauge = (name, max) => { const bar = add('progress', { max, value: 0, ariaLabel: name }), out = add('output', {}); return { row: [add('span', { textContent: name }), bar, out], set(value, text) { bar.value = value; if (out.textContent !== text) out.textContent = text } } }
  const gauges = { sight: gauge('Sight', 1), hearing: gauge('Hearing', 1), menace: gauge('Menace', 100) }, director = add('p', {}), learned = add('div', {})
  const buttons = Object.fromEntries(Object.entries(UNLOCKS).map(([name, [text]]) => [name, add('button', { className: 'station', onclick: () => { monster?.hunt()?.unlock(name); say(); redraw() } }, add('span', { textContent: text }), add('small', {}))]))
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
  const ask = (text, checked, change) => add('label', {}, add('input', { type: 'checkbox', checked, onchange: e => { change(e.target.checked); e.target.blur(); redraw() } }), ` ${text}`)
  function bring() { // the player, if there is none yet
    if (joins || walking() || !monster) return
    joins = true
    const b = beside()
    monster.put([b.x, b.y - EYE, b.z])
    show()
  }
  const head = () => behavior !== 'Hunt' ? [] : [
    add('div', { className: 'mind' }, ...Object.values(gauges).flatMap(g => g.row)), director,
    add('div', { className: 'doing' },
      ask('Walks about', roams, on => { roams = on; if (on) bring(); monster?.roam(on && !walking()) }),
      ask('Flashlight', torch, light),
      add('button', { textContent: 'Make a noise', title: 'Loud, where the player is', onclick: () => { bring(); const at = monster?.at(); if (at) monster.noise(at, 80); redraw() } })),
    add('p', { textContent: 'Double-click a cabinet to hide the player. Walking inside, E hides you and lets you out, F is the flashlight, and you walk at the speed of the game: 16 studs a second.' }),
    add('label', {}, 'How hard it hunts ', add('select', { onchange: e => { preset = e.target.value; start(); redraw() } }, ...['Calm', 'Normal', 'Relentless'].map(name => add('option', { value: name, textContent: name, selected: name === preset })))),
    add('h2', { textContent: 'What it learns' }), learned,
  ]
  function light(on) { torch = on; monster?.torch(on) }
  function side(facts) {
    const go = rules.BEHAVIORS[behavior]
    panel.replaceChildren(
      add('h2', { textContent: 'Behavior' }),
      add('select', { ariaLabel: 'Behavior', onchange: e => choose({ behavior: e.target.value }) }, ...Object.keys(rules.BEHAVIORS).map(name => add('option', { value: name, textContent: spaced(name) + (name === config.Behavior ? ' (in game)' : ''), selected: name === behavior }))),
      now,
      add('div', { className: 'doing' },
        add('button', { textContent: 'Restart', onclick: () => { start(); redraw() } }),
        add('button', { textContent: paused ? 'Go on' : 'Pause', onclick: e => { paused = !paused; e.target.textContent = paused ? 'Go on' : 'Pause'; say(); redraw() } }),
        add('label', {}, add('input', { type: 'checkbox', checked: joins || walking(), onchange: e => { joins = e.target.checked; if (monster && !walking()) { if (joins) { const { x, y, z } = beside(); monster.put([x, y - EYE, z]) } else monster.leave() } redraw() } }), ' Player'),
        add('label', {}, add('input', { type: 'checkbox', checked: follow, onchange: e => { follow = e.target.checked; if (follow && monster) { const { X, Y, Z } = monster.ball.props.CFrame.Position; Object.assign(cam, walking() ? {} : { x: X, y: Y, z: Z, dist: Math.min(cam.dist, 60) }) } redraw() } }), ' Follow it')),
      add('p', { textContent: 'Double-click the floor to send the player there. Walking inside, the player is you.' }),
      ...head(),
      add('p', { textContent: go.about(config) }), add('p', { textContent: go.watch(config) }),
      add('h2', { textContent: `Station ${station.order}: ${spaced(station.name)}` }),
      ...facts.map(textContent => add('p', { textContent })),
      add('h2', { textContent: 'Its code' }),
      add('p', { textContent: changed.length ? `Running the game's own, but for ${changed.length} changed here: ${changed.map(f => f.split('/').at(-1)).join(', ')}.` : "Running the game's own files, unchanged." }),
      add('button', { textContent: 'Load it again', title: 'After changing a file', onclick: async () => { try { await read(); start(); show() } catch (e) { fail(e) } } }),
      add('h2', { textContent: 'Stations' }),
      ...data.stations.map(s => add('button', { textContent: `${s.order} ${spaced(s.name)}`, title: s.about || 'glass cell in the lab', className: 'station', ariaPressed: String(s === station), onclick: () => choose({ station: s.name }) }, add('small', { textContent: s.about || 'glass cell in the lab' }))),
    )
    say()
  }
  function choose({ behavior: name = behavior, station: to }) {
    // The cage behaviors only work in the cage, so choosing one goes there.
    if (!to && rules.BEHAVIORS[name].cage) to = 'Cage'
    if (name !== behavior) joins = !!rules.BEHAVIORS[name].player
    behavior = name
    if (to && to !== station.name) {
      station = data.stations.find(s => s.name === to)
      if (!walking()) near()
      else walk()
    }
    start()
    show()
  }

  // ---------------------------------------------------------------- Camera
  function fit() {
    if (walking()) { if (joins) monster?.roam(roams); else monster?.leave() }
    const tall = canvas.clientHeight / Math.max(1, canvas.clientWidth)
    Object.assign(cam, { x: -10, y: 0, z: 10, yaw: 0.25, pitch: 0.9, dist: Math.max(390 * Math.max(tall, 0.62), 230) * 1.15 })
    redraw()
  }
  function near() {
    Object.assign(cam, { x: station.at[0], y: 5, z: station.at[2] + (station.name === 'Corridor' || station.name === 'StairsLedge' || station.name === 'Tunnel' ? 22 : 0), yaw: 0.35, pitch: 0.85, dist: 125 })
    redraw()
  }
  // A place to stand near the station's ball, where nothing is in the way, looking at it.
  function beside() {
    const [x, , z] = station.at
    for (const far of station.name === 'Cage' ? [22, 26] : [14, 18, 11, 24]) for (let k = 0; k < 16; k++) {
      const turn = k * Math.PI / 8, at = [x + Math.sin(turn) * far, z + Math.cos(turn) * far], y = rules.floorAt(solid, [at[0], 6, at[1]]) + EYE
      const clear = solid.every(p => rules.away(p, [at[0], y, at[1]]) > REACH && rules.away(p, [at[0], y - 2, at[1]]) > REACH)
      if (clear && !rules.cast(solid.filter(p => !p.pane), [at[0], y, at[1]], [x - at[0], 0, z - at[1]])) return { x: at[0], y, z: at[1], yaw: -turn }
    }
    return { x, y: EYE, z: z + 14, yaw: 0 }
  }
  function walk() {
    monster?.unhide()
    monster?.roam(false)
    wasIn = false
    Object.assign(cam, beside(), { pitch: 0, dist: 0 })
    redraw()
  }
  // A double click sends the player to that spot.
  canvas.ondblclick = e => {
    if (walking() || !monster) return
    const ray = new THREE.Raycaster()
    ray.setFromCamera(new THREE.Vector2(e.offsetX / canvas.clientWidth * 2 - 1, 1 - e.offsetY / canvas.clientHeight * 2), eye)
    const from = ray.ray.origin.toArray(), far = ray.ray.direction.toArray().map(v => v * 2000)
    const lockersHere = behavior === 'Hunt' ? cabinets : [], under = [...roofed ? solid : solid.filter(p => !overhead(p)), ...lockersHere], found = rules.cast(under, from, far), t = Math.min(found?.t ?? 1, -from[1] / far[1])
    const [x, , z] = from.map((v, k) => v + far[k] * t)
    if (!joins) { joins = true; const b = beside(); monster.put([b.x, b.y - EYE, b.z]); show() }
    const inside = lockersHere.indexOf(found?.part)
    if (inside >= 0) monster.hide(monster.cabinets[inside])
    else monster.walkTo([x, z])
    redraw()
  }
  // Walk by dx, dz: up steps and slopes, kept REACH from everything higher.
  const bounds = [...solid, ...cabinets].map(p => {
    const m = p.turn || [1, 0, 0, 0, 1, 0, 0, 0, 1], h = [0, 1, 2].map(k => (Math.abs(m[k]) * p.size[0] + Math.abs(m[k + 3]) * p.size[1] + Math.abs(m[k + 6]) * p.size[2]) / 2)
    return { x0: p.at[0] - h[0], x1: p.at[0] + h[0], y0: p.at[1] - h[1], y1: p.at[1] + h[1], z0: p.at[2] - h[2], z1: p.at[2] + h[2], slope: p.shape === 'Wedge', cabinet: !!p.closes }
  })
  function stride(dx, dz) {
    if (monster?.held() || monster?.hidden() || monster?.stunned()) return // it has you, or you are in a cabinet
    const steps = Math.ceil(Math.hypot(dx, dz) / 0.5)
    for (let n = 0; n < steps; n++) {
      cam.x += dx / steps
      cam.z += dz / steps
      const feet = cam.y - EYE
      for (const b of bounds) {
        if (b.slope || b.cabinet && behavior !== 'Hunt' || b.y1 <= feet + STEP || b.y0 >= cam.y + 0.5) continue
        const x = Math.max(b.x0, Math.min(b.x1, cam.x)), z = Math.max(b.z0, Math.min(b.z1, cam.z)), ox = cam.x - x, oz = cam.z - z, off = Math.hypot(ox, oz)
        if (off >= REACH) continue
        if (off) { cam.x += ox / off * (REACH - off); cam.z += oz / off * (REACH - off) } else { cam.x -= dx / steps; cam.z -= dz / steps }
      }
      cam.y = EYE + rules.floorAt(solid, [cam.x, feet + STEP, cam.z])
    }
  }

  // Walking inside: E into the nearest cabinet and out of it, F the flashlight.
  addEventListener('keydown', e => {
    const key = e.key.toLowerCase()
    if (root.hidden || behavior !== 'Hunt' || !walking() || !monster || e.repeat || e.metaKey || e.ctrlKey || e.target.closest?.('input, select, textarea')) return
    if (key === 'f') { light(!torch); show() }
    if (key !== 'e') return
    if (monster.hidden()) return monster.unhide()
    const near = monster.cabinets.find(c => Math.hypot(c.exit[0] - cam.x, c.exit[2] - cam.z) < 6) // HidingConfig.Reach
    if (near) { monster.hide(near); if (monster.hidden()) cam.yaw = Math.atan2(near.out[0], -near.out[2]) }
  })
  const spot = new THREE.Vector3()
  function draw(dt) {
    if (!shown) return
    const w = canvas.clientWidth, h = canvas.clientHeight, ratio = devicePixelRatio || 1
    if (renderer.getPixelRatio() !== ratio) renderer.setPixelRatio(ratio)
    if (canvas.width !== Math.floor(w * ratio) || canvas.height !== Math.floor(h * ratio)) renderer.setSize(w, h, false)
    if (monster && !paused) run(dt)
    for (const mesh of ceiling) mesh.visible = roofed || walking()
    look(eye, w / h)
    renderer.render(world, eye)
    for (const { el, x, y, z, near } of tags) {
      const at = spot.set(x, y, z).applyMatrix4(eye.matrixWorldInverse), deep = -at.z
      el.hidden = deep <= 0 || !near && walking()
      if (el.hidden) continue
      at.applyMatrix4(eye.projectionMatrix)
      el.style.transform = `translate(${(at.x + 1) / 2 * w}px, ${(1 - at.y) / 2 * h}px) translate(-50%, -50%)`
    }
    return !!monster && !paused
  }

  start()
  return { show, fit, walk, cam, choose, redraw, minds: on => { minds = on; mind.visible = on; redraw() }, monster: () => monster, roofs: on => { roofed = on; redraw() }, routes: on => { all.visible = on; redraw() } }
}
