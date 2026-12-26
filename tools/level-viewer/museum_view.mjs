// The ball monster and the player in the museum's 3D view.
//
//   const guests = await createGuests(scene, panel, PROPS, CRAFTS)   scene: from createScene (scene.js); PROPS: generator.mjs's
//   guests.level(L)   the museum they are in: started again if it is a new one
//   guests.on(yes)    lets them in, or takes them out
//   guests.enter()   guests.exit()   the camera has gone inside, as the player; and it is about to come back out
//   guests.monster()
//
//   const mirror = createMirror(scene)   the night simulator's own night in 3D, beside its map: nothing here runs by itself
//   mirror.on(yes)   takes the place of the guests, and gives it back
//   mirror.night(night, L, lair, hatchery, cast)   another night (night.mjs) is on
//   mirror.before(step, lazy)   mirror.after(lazy)   round every step of it: how it looks is kept, at every tick of the monster, or
//                               (lazy, for high speeds) only after the last step      mirror.time(t)   shows it as it was then
//   mirror.watch(key)   the camera goes along with 'monster' or a player's number; 'all': it stays put      mirror.near()   close to them again
//
// It runs as in the proving grounds (monster.mjs), on the solid parts of the museum (museum.mjs).
import * as THREE from '/vendor/three/three.module.js'
import * as rules from '/proving_rules.mjs'
import { museumLevel } from '/museum.mjs'
import { createMonster, BODY, toneOf, LAMP_OFF } from '/monster.mjs'
import { CF, V } from '/roblox.mjs'
import { createMonsterView } from '/monster_view.mjs'
import { createHunt, createNavMap, readCode, EYE, ring, clear, add, ask } from '/hunt_view.mjs'

const APART = 120 // studs it starts from the player, or as near to that as there is a room
const TICK = 1 / 60
const HUNTS = new Set(['Chase', 'Strike', 'Lunge']) // what the helmet warns of (HelmetController)

export async function createGuests(scene, panel, PROPS, CRAFTS) {
  let { sources } = await readCode()
  const { cam, walking } = scene, world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2)
  sun.position.set(90, 260, 120)
  const goal = new THREE.Group(), view = createMonsterView(world)
  const lamp = new THREE.SpotLight('#fff0d7', 0, 100, 0.5, 0.6, 0) // the flashlight, on the monster
  world.add(sun, sky, goal, lamp, lamp.target)
  let L, data, all, sees, floors, monster, here = false, paused = false, follow = false, due = 0, wrong = '', lift = 0
  const redraw = () => { say(); scene.redraw() }
  const hunt = createHunt(world, { monster: () => monster, walking, cam: () => cam, redraw, restart: start, click: 'Click', player: () => scene.player, changed: () => side() })
  const map = createNavMap(world, () => monster)
  const names = { Monster: () => monster.ball.props.CFrame.Position.all.map((v, k) => v + (k === 1 ? 6 : 0)), Player: () => monster.at()?.map((v, k) => v + (k === 1 ? 7.5 : 0)) }
  const tags = Object.keys(names).map(textContent => add('span', { textContent, hidden: true }))
  const over = add('div', { className: 'labels who' }, ...tags)
  scene.root.querySelector('.labels').after(over)

  function start() {
    wrong = ''
    monster = undefined
    try {
      if (!data) {
        data = museumLevel(L, PROPS, CRAFTS)
        all = [...data.parts, ...data.cabinets]
        floors = data.parts.filter(p => p.floor)
        sees = all.filter(p => !p.hanging) // what stops its sight, as good as
      }
      if (!data.stations.length) throw Error('no room here has space for it to stand')
      const player = walking() ? [cam.x, cam.y - EYE, cam.z] : data.stations[0].at, off = ({ at }) => Math.abs(Math.hypot(at[0] - player[0], at[2] - player[2]) - APART)
      monster = createMonster({ data, sources, behavior: 'Hunt', at: data.stations.reduce((a, b) => off(b) < off(a) ? b : a).at, player, preset: hunt.preset() })
      lift = rules.stands(Object.fromEntries(monster.config.entries()))
      hunt.begin(monster)
    } catch (e) { fail(e) }
    redraw()
  }
  function fail(e) {
    console.error(e)
    monster = undefined
    wrong = e.message
    say()
  }

  // ---------------------------------------------------------------- Each frame
  scene.guests = {
    world,
    frame(dt, night) {
      sun.intensity = night ? 0.5 : 2
      sky.intensity = night ? 0.7 : 2.2
      world.visible = here && !!monster
      if (!world.visible || paused) return
      hunt.follow()
      due = Math.min(due + dt, 0.05)
      const from = monster.ball.props.CFrame.Position
      try { for (; due >= TICK; due -= TICK) monster.step(TICK) } catch (e) { return fail(e) }
      if (follow && !walking()) { const to = monster.ball.props.CFrame.Position; cam.x += to.X - from.X; cam.y += to.Y - from.Y; cam.z += to.Z - from.Z }
      if (!monster.moving()) clear(goal)
      say()
      return true
    },
    // The museum's lamps flicker near the monster.
    lights: () => here && monster && { factor: ({ x, y, z }) => monster.lampAt([x, y, z]), off: LAMP_OFF, deep: monster.lampDark },
    // Drawn after the camera is set, so nothing trails behind it.
    show(place) {
      for (const [k, tag] of tags.entries()) {
        const at = here && monster && !walking() && names[tag.textContent]()
        tag.hidden = !at || !place(tag, at)
      }
      if (!world.visible) return
      const beam = walking() && scene.player?.beam()
      lamp.intensity = beam?.on ? 5 : 0
      if (beam?.on) { lamp.position.set(...beam.at); lamp.target.position.set(...beam.at.map((v, k) => v + beam.to[k])); lamp.target.updateMatrixWorld() }
      view.draw(monster, { player: !walking() && !this.person() })
      hunt.draw(sees, lift)
      map.draw()
    },
    // The player seen from above: an R15 that walks, unless the monster has them, or has been at them.
    person() {
      const chest = here && monster && !walking() && !monster.held() && !monster.hidden() && monster.health() > 0 && monster.body().find(p => p.props.Name === 'UpperTorso')?.props.CFrame, at = chest && monster.at()
      return at ? { at, yaw: Math.atan2(-chest.z.X, chest.z.Z) } : undefined
    },
    players() { const who = this.person(); return who ? [who] : [] }, // whom the Hatchery's eggs feel (hatchery.mjs)
    ball: () => here && monster && !paused ? { at: monster.ball.props.CFrame.Position.all, hunts: HUNTS.has(monster.ball.attributes.Behavior), scorch: seconds => monster.scorch(seconds) } : undefined, // for fire (burn_view.mjs)
    tucked: () => here && !!monster?.hidden(),
    health: () => here && monster ? monster.health() : undefined,
    holds: () => here && !!monster && !!(monster.held() || monster.hidden() || monster.stunned()), // the monster has whoever walks, or they are in a cabinet
  }

  // A click sends the player there, round what is in the way; or into the cabinet it is on.
  cam.tap = e => {
    if (!here || !monster || walking()) return
    const { origin, direction } = scene.ray(e), from = origin.toArray(), way = direction.toArray().map(v => v * 4000), found = rules.cast(all, from, way)
    if (!found) return
    if (data.cabinets.includes(found.part)) { monster.hide(monster.cabinets[data.cabinets.indexOf(found.part)]); clear(goal); return redraw() }
    // On a wall or a prop: the floor just in front of it.
    const [x, y, z] = from.map((v, k) => v + way[k] * found.t + found.n[k] * (found.part.floor ? 0 : 2)), below = rules.cast(floors, [x, y + 0.5, z], [0, -80, 0])
    const to = below && [x, y + 0.5 - 80 * below.t, z]
    clear(goal)
    if (to && monster.goTo(to)) goal.add(ring(to, 1.8, '#ffffff', to[1] + 0.4))
    redraw()
  }
  addEventListener('keydown', e => { if (here && !scene.root.hidden && !document.body.classList.contains('proving') && hunt.key(e)) side() })

  // ---------------------------------------------------------------- The panel
  const now = add('p', { role: 'status' })
  function say() {
    const health = monster?.health(), text = wrong ? `It stopped: ${wrong}` : monster ? `${paused ? 'Paused' : 'Now'}: ${hunt.now()}.${health === 0 ? ' The player is dead, and comes back in a moment.' : monster.hidden() ? ' The player is hiding.' : ''}` : ''
    if (now.textContent !== text) now.textContent = text
  }
  function side() {
    panel.replaceChildren(
      add('h2', { textContent: 'Ball monster' }), now,
      add('div', { className: 'doing' },
        add('button', { textContent: 'Restart', onclick: start }),
        add('button', { textContent: paused ? 'Go on' : 'Pause', onclick: () => { paused = !paused; side(); redraw() } }),
        ask('Follow it', follow, on => { follow = on; if (on && monster && !walking()) { const [x, y, z] = monster.ball.props.CFrame.Position.all; Object.assign(cam, { x, y, z, dist: Math.min(cam.dist, 120) }) } }, { redraw }),
        ask('What it senses', hunt.shows(), hunt.minds, { redraw }),
        ask('Navmesh', map.shown(), on => { map.on(on); side() }, { redraw })),
      ...map.shown() ? [map.legend] : [],
      add('p', { textContent: 'Click the floor to send the player there. Walking inside, the player is you.' }),
      ...hunt.rows(),
      add('button', { textContent: 'Load its code again', title: 'After changing a file', onclick: async () => { try { ({ sources } = await readCode()); start() } catch (e) { fail(e) } } }))
    say()
  }

  return {
    monster: () => monster,
    level(next) {
      if (next === L) return
      L = next
      data = undefined
      if (here) start(); else monster = undefined
    },
    on(yes) {
      here = yes
      panel.hidden = !yes
      if (!yes) { clear(goal); return redraw() }
      if (!monster) start()
      side()
      if (!monster || walking()) return
      const [a, b] = [monster.at(), monster.ball.props.CFrame.Position.all]
      Object.assign(cam, { x: (a[0] + b[0]) / 2, y: a[1], z: (a[2] + b[2]) / 2, pitch: 1.05, dist: Math.max(140, Math.hypot(a[0] - b[0], a[2] - b[2]) * 1.8) })
      redraw()
    },
    enter() {
      if (!here || !monster) return
      hunt.enter()
      clear(goal)
      const [x, y, z] = monster.at() || data.stations[0].at
      Object.assign(cam, { x, y: y + EYE, z })
      redraw()
    },
    exit() { if (here) hunt.exit() },
  }
}

// ---------------------------------------------------------------- The night simulator, in 3D
const WEB = '#b9b6ad', GONE = '#3a3833', STAGE = { webbed: '#8d877b', wiping: '#f2a600', clean: '#257de0', restored: '#008a17' }
const LIMBS = BODY.filter(([name]) => name !== 'HumanoidRootPart')
export function createMirror(scene) {
  const { cam, walking } = scene, world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2), view = createMonsterView(world)
  sun.position.set(90, 260, 120)
  world.add(sun, sky)
  const box = new THREE.BoxGeometry(), tone = new THREE.Color(), put = new THREE.Matrix4()
  const over = add('div', { className: 'labels who' })
  over.append(...['Monster', 1, 2, 3, 4, 5, 6].map(k => add('span', { textContent: +k ? `Player ${k}` : k, hidden: true })))
  scene.root.querySelector('.labels').after(over)
  let night, L, lair, here = false, before, frames = [], shown = 0, watched = 'all', spot, people = [], bodies = [], covers, things
  // Boxes, all in one go: each { at, along (the way its width goes, [x, z]), size, color }.
  function boxes(old, list, look) {
    let made = old
    if (!made || made.instanceMatrix.count < list.length) {
      if (made) { world.remove(made); made.dispose() }
      made = new THREE.InstancedMesh(box, new THREE.MeshLambertMaterial(look), Math.max(32, list.length))
      made.frustumCulled = false
      world.add(made)
    }
    made.count = list.length
    list.forEach(({ at: [x, y, z], along: [a, b], size: [w, h, d], color }, k) => {
      made.setMatrixAt(k, put.set(a * w, 0, -b * d, x, 0, h, 0, y, b * w, 0, a * d, z, 0, 0, 0, 1))
      made.setColorAt(k, tone.set(color))
    })
    made.instanceMatrix.needsUpdate = true
    if (made.instanceColor) made.instanceColor.needsUpdate = true
    return made
  }
  // Someone's body before the monster has come in: from then on it has them in its own world, as it may pull them about.
  function figure(k, [x, y, z], [a, b]) {
    const own = bodies[k] ??= LIMBS.map(([name, size, middle]) => ({ middle, props: { Name: name, Size: new V(...size), Color: toneOf(name) } }))
    for (const { middle: [p, q, r], props } of own) props.CFrame = new CF(new V(x - b * p - a * r, y + q, z + a * p - b * r), new V(-b, 0, a), new V(0, 1, 0), new V(-a, 0, -b)) // it looks along -z
    return own
  }
  const beast = () => night.hunter.monster, awake = () => night.state.beast.stage !== 'Asleep' && !!night.state.beast.hunt
  const inside = p => !['out', 'gone', 'aboard'].includes(p.doing)
  function keep(time) {
    const on = awake(), monster = beast(), at = night.state.crew.map((p, k) => !inside(p) ? undefined : on && monster.crew[k].at() || [p.at[0], night.hunter.eyes(p) - 4.5, p.at[1]])
    const parts = night.state.crew.flatMap((p, k) => on && monster.crew[k].here() ? monster.crew[k].body() : !at[k] ? [] : figure(k, at[k], p.face || [0, 1]))
    frames.push({ time, look: view.take(on ? monster : undefined, parts), at, beast: on ? monster.ball.props.CFrame.Position.all : undefined, scaring: !!monster.ball.attributes.HuntTerror })
    if (frames.length > 40) frames.shift()
  }
  // The museum as far as they have got with it: webs, bare spots, what is carried about, doors still locked and keys.
  function museum() {
    const { art, crew, locks } = night.state, front = (p, up, size, color) => { const [a, b] = p.face || [0, 1], y = night.hunter.eyes(p) - 4.5; return { at: [p.at[0] + a * 1.6, y + up, p.at[1] + b * 1.6], along: [-b, a], size, color } }
    const flat = [], solid = []
    for (const a of art) {
      if (a.stage === 'restored' || a.stage === 'burnt') continue
      const { o, u, n, a0, a1, y0, y1, frame } = L.hung[a.hung], mid = (a0 + a1) / 2, deep = (frame?.deep || 0.3) + 0.12, taken = a.by?.piece === a && !['fetch', 'lift'].includes(a.by.doing), home = a.stage === 'webbed' && !taken && a.spot === a.home
      flat.push({ at: [o[0] + u[0] * mid + n[0] * deep / 2, (y0 + y1) / 2, o[1] + u[1] * mid + n[1] * deep / 2], along: u, size: [a1 - a0 + 0.1, y1 - y0 + 0.1, deep], color: home ? WEB : GONE })
      if (taken) solid.push(front(a.by, 3.2, [2.6, 2.2, 0.25], STAGE[a.stage]))
      else if (!home) solid.push({ at: [a.spot.at[0], night.hunter.eyes(a.spot) - 4.5 + 1.1, a.spot.at[1]], along: [1, 0], size: [2.6, 2.2, 0.25], color: STAGE[a.stage] })
    }
    locks.forEach((l, k) => {
      if (l.stage !== 'used') for (const { at, size } of lair.doors[k]) solid.push({ at, along: [1, 0], size, color: l.color })
      if (l.stage === 'held') solid.push(front(l.by, 5.8, [0.5, 1, 0.3], l.color))
      else if (l.stage === 'dropped') solid.push({ at: [l.spot.at[0], night.hunter.eyes(l.spot) - 4, l.spot.at[1]], along: [1, 0], size: [0.5, 1, 0.3], color: l.color })
    })
    covers = boxes(covers, flat, { transparent: true, opacity: 0.85 })
    things = boxes(things, solid, {})
  }
  const now = () => { // the two moments that `shown` is between
    let k = frames.length - 1
    while (k > 0 && frames[k].time > shown) k--
    const a = frames[k], b = frames[k + 1]
    return a && { a, b, share: b ? Math.max(0, Math.min(1, (shown - a.time) / (b.time - a.time))) : 0 }
  }
  const between = (p, q, share) => p && q && Math.hypot(p[0] - q[0], p[2] - q[2]) < 8 ? p.map((v, k) => v + (q[k] - v) * share) : p
  const guest = {
    world, fit: 1.45, // it is seen in a small, low window
    frame(_, dark) {
      sun.intensity = dark ? 0.5 : 2
      sky.intensity = dark ? 0.7 : 2.2
      const at = night && now()
      world.visible = here && !!at
      if (!world.visible) return
      view.put(at.a.look, at.b?.look, at.share)
      people = [between(at.a.beast, at.b?.beast, at.share), ...at.a.at.map((p, k) => between(p, at.b?.at[k], at.share))]
      over.firstChild.style.background = at.a.scaring ? '#7b3fa0' : ''
      museum()
      const to = watched === 'all' || spot || walking() ? undefined : people[watched === 'monster' ? 0 : +watched + 1]
      if (to) { const far = Math.hypot(to[0] - cam.x, to[2] - cam.z) > 60 ? 1 : 0.2; cam.x += (to[0] - cam.x) * far; cam.y += (to[1] - cam.y) * far; cam.z += (to[2] - cam.z) * far }
    },
    lights: () => here && night && awake() && { factor: ({ x, y, z }) => beast().lampAt([x, y, z]), off: LAMP_OFF, deep: beast().lampDark },
    show(place) { [...over.children].forEach((tag, k) => { const at = here && people[k]; tag.hidden = !at || !place(tag, [at[0], at[1] + (k ? 7 : 6), at[2]]) }) },
    players: () => here ? people.slice(1).filter(Boolean) : [],
    // For fire (burn_view.mjs). Whoever walks inside is nobody of the crew: it runs from the one nearest to it.
    ball: () => { if (!here || !night || !awake()) return; const at = beast().ball.props.CFrame.Position.all; return { at, scorch(seconds) { const far = beast().crew.map(p => p.at()).map(p => p ? Math.hypot(p[0] - at[0], p[2] - at[2]) : Infinity), k = far.indexOf(Math.min(...far)); if (far[k] < Infinity) beast().scorch(seconds, k) } } },
    hangs: k => !night || night.hangs(k), scorch: (k, burn, worth) => night?.scorch(k, burn, worth),
    holds: () => false,
  }
  return {
    on(yes) {
      if (yes === here) return
      here = yes
      if (yes) { before = scene.guests; scene.guests = guest } else {
        scene.guests = before
        people = []
        for (const tag of over.children) tag.hidden = true
        if (night) { night.hunter.onTick = undefined; beast().grow(false) }
        night = undefined; frames = []
        scene.hatchlings?.show()
        scene.mascots?.show()
      }
      scene.redraw()
    },
    night(next, layout, where, hatchery, cast) { // hatchery, cast: hatchery.mjs's and cast.mjs's, stepped with the night
      scene.hatchlings?.show(hatchery)
      scene.mascots?.show(cast)
      scene.burns?.again()
      if (night && night !== next) { night.hunter.onTick = undefined; beast().grow(false) }
      night = next; L = layout; lair = where; frames = []
      beast().grow()
      beast().catchUp(1 / 60)
      keep(night.state.time)
      shown = night.state.time
    },
    // About to go on by `step` seconds; lazy: too fast to draw every tick, so done() tells when to look.
    before(step, lazy) {
      const from = night.state.time
      beast().lazy = lazy
      night.hunter.onTick = lazy ? undefined : share => keep(from + step * share)
    },
    after(lazy) { if (lazy) beast().catchUp(); if (lazy || !awake()) keep(night.state.time) },
    time(t) { shown = t; scene.redraw() },
    walker: () => here && walking() ? { me: true, at: [cam.x, cam.y - EYE, cam.z], look: [Math.sin(cam.yaw) * Math.cos(cam.pitch), -Math.sin(cam.pitch), -Math.cos(cam.yaw) * Math.cos(cam.pitch)], hidden: !!guest.tucked?.(), fire: scene.player?.flame() } : undefined, // whoever walks inside: the spiders hunt them too (hatchery.mjs)
    struck: (way, cast, k) => { if (here && walking()) scene.player?.struck(way, cast.mind.get('Knock'), { health: () => cast.health(k), heal: () => cast.heal(k) }) }, // one of the Theater's cast hit whoever walks inside
    near() { if (spot) this.at(spot); else if (watched !== 'all') Object.assign(cam, { dist: Math.min(cam.dist, 90), pitch: Math.max(cam.pitch, 1.2) }) },
    room: () => spot?.room, // whoever walks inside starts in the room that is watched
    // At a place: { room: its name, at, wide, far: the camera's distance, pitch, face: the way it is seen from }, the last three if they matter.
    at: ({ at: [x, y, z], wide, face, far = wide * 0.75, pitch = 0.7 }) => Object.assign(cam, { x, y, z, dist: far, pitch, yaw: face ? -Math.atan2(face[0], face[1]) : 0.35 }),
    watch(key, place) { // place: for a key that is a place, not someone
      const was = watched, there = spot
      watched = key; spot = place
      if (walking()) return
      if (key !== 'all' && (was === 'all' || spot || there)) this.near()
      else if (key === 'all' && was !== 'all') scene.fit()
      scene.redraw()
    },
  }
}
