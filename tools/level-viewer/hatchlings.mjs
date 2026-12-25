// The Hatchlings in the 3D view, as the game has them: the swarm of small mechanical spiders that pours out of the
// Hatchery's eggs. What they do is SwarmMind.lua (the game's server), how they look doing it HatchlingPose.lua and
// Machines/SpiderFigure.lua, and their numbers HatchlingConfig.lua, all run here. They hunt whoever walks inside, or
// the players of a night that is being watched, over floors, walls and ceilings through the whole museum. The
// flamethrower kills them and a locked door stops them. They hurt no one, neither here nor in the game.
//
//   const hatchlings = await createHatchlings(scene, eggs, mapOf)    eggs: eggs.mjs, whose world and slider panel they
//                                                             share; mapOf: createHatchery's (hatchery.mjs)
//   hatchlings.frame(dt, L, people, shut, eye) -> whether any moves      L: a layout with .eggs, or none; people, shut:
//                                                             hatchery.step's; eye: [x, y, z], from where it is seen
//   hatchlings.show(hatchery)                                 shows this one (hatchery.mjs: the night simulator's), which
//                                                             someone else steps, eggs and all; undefined: its own again
//   hatchlings.hatchery                                       the one that is shown
//   hatchlings.counts                                         [whole, simple, plainest]: how many were last drawn so
//   hatchlings.config                                         its numbers, as the sliders have them
import { R, table } from '/luau.mjs'
import { createRoblox } from '/roblox.mjs'
import { HATCHERY_FILES, createHatchery } from '/hatchery.mjs'
import { createFlock } from '/figure_view.mjs'

const SLOW = 0.1 // seconds a frame counts for, at most
const NONE = []

export async function createHatchlings(scene, eggs, mapOf) {
  const sources = Object.fromEntries(await Promise.all(HATCHERY_FILES.map(async file => {
    const res = await fetch(`/game/${file}`)
    if (!res.ok) throw Error(`${file}: ${res.status}`)
    return [file, await res.text()]
  })))
  const shared = () => { const { load } = createRoblox({ sources }); return name => load(`ReplicatedStorage/Shared/${name}.lua`) }
  const file = shared(), own = createHatchery(file, mapOf), { config } = own, defaults = shared()('HatchlingConfig'), pose = file('HatchlingPose')
  const fill = pose.get('Fill'), placed = pose.get('Place'), partsOf = pose.get('Parts'), detailOf = pose.get('Detail')
  eggs.panel.add('Hatchlings', 'HatchlingConfig', config, defaults, 'hatchlings2', false)

  const input = table(Array(R.first(pose.get('Inputs')())).fill(0)), place = table(Array(12).fill(0))
  const bodies = [1, 2, 3].map(() => ({ flock: undefined, parts: undefined, count: 0 })) // one flock for each detail, made as it is needed, and again as it must hold more
  let layout, hatchery = own, dressed, still = false
  own.eggConfig = eggs.config // the sliders'

  function level(L) {
    layout = L
    if (hatchery === own) own.level(L)
  }
  function put(detail, spider, slot, damage, eye) {
    const body = bodies[detail - 1], count = hatchery.spiders.length
    fill(spider.get('Phase'), spider.get('Since'), spider.get('Moving'), hatchery.clock, spider.get('Id'), input)
    placed(...hatchery.look(spider), place)
    body.parts = R.first(partsOf(detail, input, place, spider.get('Size'), damage, body.parts))
    if (!body.flock || slot >= body.flock.count) { // the ones drawn already this frame are drawn once more, next frame
      body.flock?.dispose()
      body.flock = createFlock(eggs.world, body.parts, Math.max(24, Math.ceil(count * 1.25)))
    }
    body.flock.put(slot, body.parts, eye)
  }

  return {
    config, defaults, pose,
    get hatchery() { return hatchery },
    get counts() { return bodies.map(b => b.count) },
    show(other) {
      hatchery = other || own
      if (other) Object.assign(other, { config, eggConfig: eggs.config }) // the sliders'
      layout = null
    },
    frame(dt, L, people = NONE, shut = NONE, eye = [0, 0, 0]) {
      if (L !== layout) level(L)
      if (hatchery === own) own.step(Math.min(dt, SLOW), people, shut)
      if (dressed !== hatchery.eggs) { dressed = hatchery.eggs; eggs.ruled.clear(); for (const { n, state } of dressed) eggs.ruled.set(n, state) } // drawn as it has them (eggs.mjs)
      const all = hatchery.spiders, damage = Math.floor(config.get('Damage')), glow = config.get('Eye').arr
      if (!all.length && still) return false
      const far = all.map(s => ({ s, far: Math.hypot(s.get('X') - eye[0], s.get('Y') - eye[1], s.get('Z') - eye[2]) })).sort((a, b) => a.far - b.far)
      for (const body of bodies) body.count = 0
      far.forEach(({ s, far }, k) => { const detail = R.first(detailOf(k + 1, far, config)); put(detail, s, bodies[detail - 1].count++, damage, glow) })
      for (const { flock, count } of bodies) if (flock) { flock.only(count); flock.done() }
      still = !all.length
      return true
    },
  }
}
