// The Theater's cast as it goes about, nothing drawn: off, performing, patrolling, attacking, by the game's own Luau
// (CastMind.lua over Museum/WalkMap.lua) with its own numbers (MascotConfig.Mind), as CastService runs it. The 3D view
// (mascot_view.mjs) and the night simulator's map (night_view.mjs) both show one of these.
//
//   const cast = createCast(load, mapOf)   load(name): a file of ReplicatedStorage/Shared, as Luau
//                                          mapOf(L) -> { ways, map, walks, walk }: G.ways, G.luaMap(L), G.walks, G.walkMap(L, map)
//   cast.level(L)                 a layout, or none: all of them on their marks, off, and nobody hurt
//   cast.step(dt, people, shut)   as hatchery.mjs's; so are cast.follow(time, people, shut) and cast.until(time, budget)
//   cast.members                  CastMind's, one for each of L.cast (none before somebody is about)
//   cast.alight                   a Set of places in L.cast: who is on fire (burning.mjs says)
//   cast.onHit(k, member, way)    is called as an attack lands on people[k]; way: [x, z], away from it
//   cast.health(k)                0 to 100: it mends a point a second, as a Roblox character's does
//   cast.order(state, n)          one of CastMind's States for the nth or all of them, or undefined: by themselves
//   cast.one()                    one sets off now, as if the night were well on (CastService's "One")
//   cast.config                   MascotConfig, a table; cast.mind: its Mind, with its sliders (another's can take its place)
//   cast.clock                    seconds it has gone
//
// Where they can walk takes a second to work out for a big museum, so that is left until somebody is about.
import { R, table } from './luau.mjs'
import { createFollower, HEAD, lua } from './hatchery.mjs'

export const CAST_FILES = ['MascotConfig', 'CastMind'].map(name => `ReplicatedStorage/Shared/${name}.lua`)
const BEAT = 0.05 // seconds between two steps of theirs (CastService)
const MENDS = 1 // of 100, a second
const NONE = []

export function createCast(load, mapOf) {
  const file = load('CastMind'), config = load('MascotConfig'), num = name => made.mind.get(name)
  config.get('Mind').set('Sliders', config.get('MindSliders'))
  let L, troupe, owed = 0, closed = '', hurt = new Map()
  function wake() {
    if (troupe || !L?.cast?.length) return !!troupe
    const { ways, map, walks, walk } = mapOf(L)
    troupe = R.first(file.get('New')(ways, walks, map, walk, table(L.cast.map(lua)), L.seed ?? 1))
    closed = ''
    return true
  }
  function beat(dt, people, shut) {
    const key = shut.join()
    if (key !== closed) { closed = key; const now = troupe.get('Closed'); for (let k = 1; k <= L.openings.length; k++) now.set(k, shut.includes(k - 1) || undefined) }
    made.members.forEach((m, n) => m.set('Alight', made.alight.has(n)))
    const who = table(people.flatMap((p, k) => p && made.health(k) > 0 ? [lua({ id: k + 1, x: p.at[0], y: p.at[1], z: p.at[2], hx: p.at[0], hy: p.at[1] + HEAD, hz: p.at[2], hidden: !!p.hidden })] : []))
    file.get('Step')(troupe, made.mind, who, dt, people.some(Boolean))
    for (const { arr: [what, m, id] } of troupe.get('Events').arr) if (what === 'Struck') {
      const k = id - 1, p = people[k], off = [p.at[0] - m.get('X'), p.at[2] - m.get('Z')], far = Math.hypot(...off), face = m.get('Face')
      hurt.set(k, Math.min(100, (hurt.get(k) || 0) + num('Hurts')))
      made.hits++
      made.onHit?.(k, m, far > 0.1 ? off.map(v => v / far) : [Math.cos(face), Math.sin(face)])
    }
  }
  const made = {
    config, mind: config.get('Mind'), alight: new Set(), hits: 0, onHit: undefined,
    get members() { return troupe ? troupe.get('Members').arr : NONE },
    get clock() { return troupe ? troupe.get('Clock') + owed : 0 },
    health: k => 100 - (hurt.get(k) || 0),
    heal: k => { hurt.delete(k) },
    level(next) { L = next; troupe = undefined; owed = 0; hurt.clear(); path.clear(); made.alight.clear(); made.hits = 0 },
    step(dt, people = NONE, shut = NONE) {
      if (!people.some(Boolean) && !troupe || !wake()) return
      for (const [k, much] of hurt) if (much < 100) { if (much > dt * MENDS) hurt.set(k, much - dt * MENDS); else hurt.delete(k) }
      for (owed += dt; owed >= BEAT - 1e-9; owed -= BEAT) beat(BEAT, people, shut)
    },
    order(state, n) { if (wake()) file.get('Order')(troupe, n === undefined ? undefined : made.members[n], state) },
    one() {
      if (!wake()) return
      troupe.set('Woken', true); troupe.set('NextOut', 0); troupe.set('Night', Math.max(troupe.get('Night'), num('Grace') + 1))
      for (const m of made.members) m.set('Since', m.get('Since') + num('ShowFor'))
    },
  }
  const path = createFollower(BEAT, made)
  return Object.assign(made, { follow: path.follow, until: path.until })
}
