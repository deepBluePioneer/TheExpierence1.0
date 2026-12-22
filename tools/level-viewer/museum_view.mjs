// The ball monster and the player in the museum's 3D view.
//
//   const guests = await createGuests(scene, panel, PROPS, CRAFTS)   scene: from createScene (scene.js); PROPS: walls.js's
//   guests.level(L)   the museum they are in: started again if it is a new one
//   guests.on(yes)    lets them in, or takes them out
//   guests.enter()   guests.exit()   the camera has gone inside, as the player; and it is about to come back out
//   guests.monster()
//
// It runs as in the proving grounds (monster.mjs), on the solid parts of the museum (museum.mjs).
import * as THREE from '/vendor/three/three.module.js'
import * as rules from '/proving_rules.mjs'
import { museumLevel } from '/museum.mjs'
import { createMonster, LAMP_OFF } from '/monster.mjs'
import { createMonsterView } from '/monster_view.mjs'
import { createHunt, createNavMap, readCode, EYE, ring, clear, add, ask } from '/hunt_view.mjs'

const APART = 120 // studs it starts from the player, or as near to that as there is a room
const TICK = 1 / 60

export async function createGuests(scene, panel, PROPS, CRAFTS) {
  let { sources } = await readCode()
  const { cam, walking } = scene, world = new THREE.Scene(), sun = new THREE.DirectionalLight('#fff4e0', 2), sky = new THREE.HemisphereLight('#ffffff', '#8a8580', 2.2)
  sun.position.set(90, 260, 120)
  const goal = new THREE.Group(), view = createMonsterView(world)
  world.add(sun, sky, goal)
  let L, data, all, sees, floors, monster, here = false, paused = false, follow = false, due = 0, wrong = '', lift = 0
  const redraw = () => { say(); scene.redraw() }
  const hunt = createHunt(world, { monster: () => monster, walking, cam: () => cam, redraw, restart: start, click: 'Click' })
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
      view.draw(monster, { player: !walking() })
      hunt.draw(sees, lift)
      map.draw()
    },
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
      cam.pace = yes ? 16 : undefined // as fast as in the game: it is a chase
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
