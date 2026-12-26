// A museum's Hatcheries as they run, nothing drawn: every egg, and the swarm of spiders that came out of them, stepped
// by the game's own Luau (SwarmMind.lua over CrawlMap.lua, EggFeel.lua) with its own numbers. The 3D view (eggs.mjs,
// hatchlings.mjs) and the night simulator's map (night_view.mjs) both show one of these, so they show the same eggs and
// spiders at the same moment.
//
//   const hatchery = createHatchery(load, mapOf)   load(name): a file of ReplicatedStorage/Shared, as Luau
//                                                  mapOf(L) -> { ways, map }: G.ways and G.luaMap(L) of the generator that made L
//   hatchery.level(L)                a layout, or none; all eggs shut again
//   hatchery.step(dt, people, shut)  people: [{ at: [x, y, z] (feet), look: [x, y, z] (which way), hidden, fire: [x, y, z, dx, dy, dz, reach] } or nothing];
//                                    a place in the list is a person. shut: the openings (of L.openings) that are shut
//   hatchery.follow(time, people, shut)   the same, for a night that goes in steps: people as they are at `time`
//   hatchery.until(time, budget)     goes on up to `time`, with everyone where they were on the way there. With more to do
//                                    than `budget` milliseconds allow, the swarm misses some of it: it changes nothing else
//   hatchery.eggs      [{ n, egg, state }]     egg: of L.eggs, n its place there; state: EggFeel's
//   hatchery.spiders   SwarmMind's, those out now     hatchery.look(spider) -> its nine numbers (Swarm.Look)
//   hatchery.phase(state)            'Shut', 'Hatching' or 'Empty'
//                                    me: true on whoever is at the controls; shakes: how often a second one of a night, who has none, shakes their head
//   hatchery.web             how it is with my own face (WebStruggle's State), or nothing; hatchery.shake(ask): I shook my head
//   hatchery.webs()          [{ at, web }]   everybody with web on them: where they stand, and how much (0..1)
//   hatchery.seen      { hatched, held, burnt, off, wrapped }     how many eggs, how often one took hold of somebody, how many died,
//                                    were shaken off, and how often somebody was wrapped in web
//   hatchery.clock     seconds the swarm has gone
//   hatchery.hatch(n), hatchery.kill(k), hatchery.clear()     that egg bursts now -> whether it was shut; that spider dies; none left
//   hatchery.config, hatchery.eggConfig         its numbers: tables, that another's can take the place of
//
// Where the spiders can crawl takes a second to work out for a big museum, so that is left until somebody is about.
import { R, table } from './luau.mjs'

export const HATCHERY_FILES = ['EggConfig', 'EggModel', 'EggFeel', 'Machines/Machine', 'Machines/Figure', 'Machines/EggFigure', 'HatchlingConfig', 'SwarmMind', 'WebStruggle', 'WebVeil', 'HatchlingPose', 'Machines/SpiderFigure', 'Machines/Shell', 'Machines/Skin'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const STEP = 0.05 // seconds in one go: SwarmMind's own step
export const HEAD = 4.5 // studs from someone's feet to the middle of their head
const JUMP = 8 // studs: further than this in one step of the night, someone was put there and didn't walk
const maps = new WeakMap() // a layout -> its crawl map: only ever read
const NONE = []

export const lua = o => table([], Object.entries(o).filter(([, v]) => ['number', 'string', 'boolean', 'object'].includes(typeof v) && v !== null))

// Steps something (its .step) after a night that goes in steps of its own, with everyone on their way between two of them.
export function createFollower(STEP, one) {
  let path = [], now = 0
  return {
    clear() { path = []; now = 0 },
    follow(time, people, shut) { path.push({ time, people, shut }) },
    until(time, budget = Infinity) {
      const from = performance.now()
      while (now < time - 1e-9) {
        if (performance.now() - from > budget) now = Math.max(now, time - STEP)
        const next = Math.min(time, now + STEP)
        while (path.length > 2 && path[1].time <= next) path.shift()
        const [a, b] = path
        if (!a) return
        const share = b ? Math.max(0, Math.min(1, (next - a.time) / (b.time - a.time))) : 0
        one.step(next - now, a.people.map((p, k) => { const q = b?.people[k]; return p && q && Math.hypot(p.at[0] - q.at[0], p.at[2] - q.at[2]) < JUMP ? { ...p, at: p.at.map((v, c) => v + (q.at[c] - v) * share) } : p }), a.shut)
        now = next
      }
    },
  }
}

export function createHatchery(load, mapOf) {
  const mind = load('SwarmMind'), feel = load('EggFeel'), config = load('HatchlingConfig'), eggConfig = load('EggConfig')
  const asleep = state => !!R.first(feel.get('Asleep')(state))
  let L, swarm, closed = '', mine, about = NONE
  const owed = new Map() // person -> shakes they still have to make
  const fresh = () => ({ hatched: 0, held: 0, burnt: 0, off: 0, wrapped: 0 }), webOf = k => R.first(mind.get('Web')(swarm, k + 1))
  const COUNTS = { Burst: 'hatched', Hold: 'held', Burn: 'burnt', Off: 'off', Wrapped: 'wrapped' }
  // The swarm, once there is somebody for it.
  function wake() {
    if (swarm || !L?.eggs?.length) return !!swarm
    if (!maps.has(L)) maps.set(L, mapOf(L))
    const { ways, map } = maps.get(L)
    const eggs = L.eggs.map(e => { const [i, j] = e.tile.split(',').map(Number); return lua({ ...e, tile: (i + 2048) * 4096 + j + 2048 }) })
    swarm = R.first(mind.get('New')(ways, map, table(eggs), L.seed ?? 1))
    closed = ''
    made.eggs = swarm.get('Nests').arr.map((nest, n) => ({ n, egg: L.eggs[n], state: nest.get('Feel'), nest }))
    return true
  }
  const made = {
    mind, feel, config, eggConfig, asleep, eggs: NONE, seen: fresh(),
    get spiders() { return swarm ? swarm.get('Spiders').arr : NONE },
    get clock() { return swarm ? swarm.get('Clock') + swarm.get('Left') : 0 },
    get web() { return swarm && mine !== undefined ? webOf(mine) : undefined },
    shake(ask) { return !!(swarm && mine !== undefined && R.first(mind.get('Shake')(swarm, made.config, mine + 1, ask))) },
    webs() { return swarm ? about.flatMap((p, k) => { const web = p && webOf(k)?.get('Web'); return web ? [{ at: p.at, web, me: !!p.me }] : [] }) : NONE },
    level(next) {
      L = next; swarm = undefined; mine = undefined; about = NONE; owed.clear(); path.clear()
      made.seen = fresh()
      made.eggs = (L?.eggs || NONE).map((egg, n) => ({ n, egg, state: R.first(feel.get('New')()) }))
    },
    step(dt, people = NONE, shut = NONE) {
      if (!people.some(Boolean) && !swarm || !wake()) return
      const key = shut.join()
      if (key !== closed) { closed = key; const now = swarm.get('Closed'); for (let k = 1; k <= L.openings.length; k++) now.set(k, shut.includes(k - 1) || undefined) }
      const who = table(people.flatMap((p, k) => {
        if (!p) return []
        const [x, y, z] = p.at
        return [lua({ id: k + 1, x, y, z, hx: x, hy: y + HEAD, hz: z, lx: p.look?.[0], ly: p.look?.[1], lz: p.look?.[2], hidden: !!p.hidden, fire: p.fire ? table([...p.fire]) : undefined })]
      }))
      about = people
      const me = people.findIndex(p => p?.me)
      mine = me < 0 ? undefined : me
      people.forEach((p, k) => {
        const web = p?.shakes && webOf(k)
        if (!web || web.get('Phase') !== 'On') return owed.delete(k)
        const due = (owed.get(k) ?? 0) + dt * p.shakes
        owed.set(k, due % 1)
        if (due >= 1) mind.get('Shake')(swarm, made.config, k + 1, web.get('Ask'))
      })
      mind.get('Step')(swarm, made.config, made.eggConfig, who, dt)
      for (const { arr: [what] } of swarm.get('Events').arr) if (COUNTS[what]) made.seen[COUNTS[what]]++
    },
    look: spider => R.all(mind.get('Look')(swarm, spider)),
    phase(state) { return asleep(state) ? 'Shut' : state.get('Phase') === 'Empty' ? 'Empty' : 'Hatching' },
    hatch(n) {
      if (!wake() || !made.eggs[n] || !asleep(made.eggs[n].state)) return false
      mind.get('Burst')(swarm, made.eggs[n].nest)
      made.seen.hatched++ // its event is wiped as the next step begins
      return true
    },
    kill(k) { const one = made.spiders[k]; if (one && one.get('Phase') !== 'Dead') { mind.get('Kill')(swarm, made.config, one); made.seen.burnt++ } },
    clear() { if (swarm) mind.get('Clear')(swarm) },
  }
  const path = createFollower(STEP, made)
  return Object.assign(made, { follow: path.follow, until: path.until })
}
