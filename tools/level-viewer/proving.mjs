// The ball monster's proving grounds in 3D: the test level, with the monster
// running at one of its stations. The level, the numbers and the monster's code
// are all the game's own (proving_grounds.json, monster.mjs).
//
//   const ground = await createGround(element, panel)
//   ground.show()   ground.fit()   ground.walk()   ground.cam
//   ground.roofs(on)    the lab's ceiling, which is always there when walking
//   ground.routes(on)   every climb route
//   ground.navmesh(on) the map it finds its ways on; ground.legend: what its colours are
//   ground.minds(on)    what the hunting monster sees, remembers and searches
//   ground.choose({ behavior, station })
//   ground.monster()    the one running now
import * as THREE from '/vendor/three/three.module.js'
import { steer } from '/scene.js'
import * as rules from '/proving_rules.mjs'
import { createMonster, LAMP_OFF } from '/monster.mjs'
import { createMonsterView } from '/monster_view.mjs'
import { createHunt, createNavMap, readCode, EYE, RED, GOLD, TEAL, BLUE, vec, spaced, paint, line, pairs, tube, ring, clear, add } from '/hunt_view.mjs'

const REACH = 1.2, STEP = 2.5 // studs: how close to things you can walk, how high you step up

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
    if (first.light) lamps.push({ mesh, parts, was: parts.map(() => 1) })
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
  const view = createMonsterView(world), huntParts = [...solid, ...cabinets], map = createNavMap(world, () => monster)
  const hunt = createHunt(world, { monster: () => monster, walking: () => walking(), cam: () => cam, redraw: () => { say(); redraw() }, restart: () => { start(); redraw() }, bring, click: 'Double-click', ground: 0 })
  let sources, changed = [], monster = null, paused = false, wrong = '', due = 0, way = null
  async function read() { ({ sources, changed } = await readCode()) }
  await read()
  const alone = () => !joins && !walking()
  function start() {
    wrong = ''
    way = null
    for (const mesh of trail.children) mesh.geometry.dispose()
    trail.clear()
    try {
      const { x, y, z } = beside()
      monster = createMonster({ data, sources, behavior, at: station.at, player: alone() ? undefined : [x, y - EYE, z], preset: hunt.preset() })
      hunt.begin(monster)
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
    hunt.follow()
    due = Math.min(due + dt, 0.05)
    const from = monster.ball.props.CFrame.Position
    try { for (; due >= 1 / 60; due -= 1 / 60) monster.step(1 / 60) } catch (e) { return fail(e) }
    if (follow && !walking()) { const to = monster.ball.props.CFrame.Position; cam.x += to.X - from.X; cam.y += to.Y - from.Y; cam.z += to.Z - from.Z }
    view.draw(monster, { player: !walking() })
    hunt.draw(huntParts, offset)
    map.draw()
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
    // The lab's lamps: red in an alert, and flickering near the monster, as in the museum.
    const alert = !!monster.ball.attributes.CageAlert
    for (const { mesh, parts, was } of lamps) {
      let changed = false
      parts.forEach((part, k) => {
        const lit = monster.lampAt(part.at), now = alert ? -lit : lit
        if (was[k] === now) return
        was[k] = now
        changed = true
        const own = alert ? monster.alert : part.color, dark = (1 - lit) * monster.lampDark
        mesh.setColorAt(k, tone.setRGB(...own.map((v, c) => v / 255 + (LAMP_OFF[c] - v / 255) * dark)))
      })
      if (changed) mesh.instanceColor.needsUpdate = true
    }
    say()
  }

  // ---------------------------------------------------------------- What the behavior does here
  const marks = new THREE.Group(), all = new THREE.Group(), trail = new THREE.Group()
  all.visible = false
  world.add(marks, all, trail)
  const frame = ({ at, size, turn }, color) => { // a box's edges
    const mesh = new THREE.LineSegments(new THREE.EdgesGeometry(new THREE.BoxGeometry(...size)), paint(THREE.LineBasicMaterial, { color }))
    mesh.applyMatrix4(placed({ at, turn }))
    return mesh
  }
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
    hunt.clear()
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
      facts.push('Drawn round it: its sight (yellow at the edge, red ahead), and in blue how far it hears you walk, or half that through a wall. Red post: where it last saw you. Green: its search. Yellow post: where it goes to be away.', '3 cabinets to hide in are only here, not in the game\'s level.')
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
      const hunting = hunt.now()
      text = `${paused ? 'Paused' : 'Now'}: ${hunting || (monster.phase() === 'None' ? 'Waiting' : spaced(monster.phase()))}, ${ON[Context]}.${health === 0 ? ' The player is dead, and comes back in a moment.' : limbs ? ` It holds ${limbs} of the player's limbs.` : ''}`
    }
    if (now.textContent !== text) now.textContent = text
  }
  function bring() { // the player, if there is none yet
    if (joins || walking() || !monster) return
    joins = true
    const b = beside()
    monster.put([b.x, b.y - EYE, b.z])
    show()
  }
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
      ...behavior === 'Hunt' ? hunt.rows() : [],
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
    if (walking()) { hunt.exit(); if (!joins) monster?.leave() }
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
    hunt.enter()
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
    if (!root.hidden && behavior === 'Hunt' && hunt.key(e)) show()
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
  return { show, fit, walk, cam, choose, redraw, minds: hunt.minds, legend: map.legend, navmesh: on => { map.on(on); if (on) map.draw(); redraw() }, monster: () => monster, roofs: on => { roofed = on; redraw() }, routes: on => { all.visible = on; redraw() } }
}
