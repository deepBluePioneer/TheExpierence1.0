// The ball monster in the night simulator: the same one as in 3D (monster.mjs, with Hunt's own Luau), with its eyes, ears and
// head, in the open museum. night.mjs moves the crew; this puts them in its world, and tells what it did.
//
//   const lair = lairOf(L, PROPS, CRAFTS, sources)   the museum as it meets it; plain data, so that it can be sent to a worker. sources: FILES' text
//   const hunter = createHunter(place, { preset, seed, crew, tune })   place: placeOf(L, PROPS, lair); tune: { a number of HuntConfig: its value }
//   hunter.wake(spot)   it comes in there      hunter.strength(part, bold, more)   how strong it is now
//   hunter.temper(times)   the mood it is in, where it is now
//   hunter.tune(name, value)   changes one of HuntConfig's numbers from now on
//   hunter.step(crew, seconds) -> what it is up to (hunt() of monster.mjs, with at, space, held, dead, thrown)
//   hunter.calm(seconds)   goes off now, and leaves everyone alone that long      hunter.unlock(k)   a room's doors, for good
//   hunter.monster   monster.mjs's own, to draw from      hunter.onTick = share => {}   told after each small part of a step, for the 3D view beside it
import { createMonster, FILES } from './monster.mjs'
import { museumLevel } from './museum.mjs'

export { FILES }
export const TICK = 1 / 30 // seconds: twice the game's 1/60, for speed
const DOOR = 0.5 // studs thick
const VIEW = 90 // studs people see it from: a guess
// How fast it goes about, searches and rushes grows with its strength, up to FASTEST times as much. Not EasePace, its slow spells
// in a chase: they are what someone who runs gets away in.
const PACES = ['SweepPace', 'StalkPace', 'HurryPace', 'WithdrawPace', 'AwayPace', 'RushPace', 'CirclePace'], FASTEST = 1.4

export const lairOf = (L, PROPS, CRAFTS, sources) => ({
  data: museumLevel(L, PROPS, CRAFTS), sources,
  heights: L.spaces.map(({ name }) => new Map((L.floors.get(name) || []).filter(t => t.y !== null).map(({ i, j, y }) => [`${i},${j}`, y]))),
  doors: (L.locks || []).map(l => l.doors.map(({ x, z, u, half, y0, y1 }) => ({ at: [x, (y0 + y1) / 2, z], size: [u[0] ? 2 * half : DOOR, y1 - y0, u[0] ? DOOR : 2 * half] }))),
})

export function createHunter(place, { preset, seed, crew, tune = {}, shut = [] }) {
  const { data, sources, heights, doors } = place.lair, T = place.tile
  const heightAt = ({ space, at: [x, z] }) => heights[space].get(`${Math.floor(x / T)},${Math.floor(z / T)}`)
  const spot3 = s => [s.at[0], heightAt(s) ?? data.stations[0].at[1], s.at[1]]
  const monster = createMonster({ data, sources, behavior: 'Hunt', at: data.stations.at(-1).at, limbs: false, seed, preset, crew })
  const config = monster.hunt().config, base = {}
  // 'Moves.Lurk.Share' is Share in the table Lurk in the table Moves.
  const put = (key, value) => { const names = key.split('.'), last = names.pop(); names.reduce((t, name) => t.get(name), config).set(last, value) }
  for (const [key, value] of Object.entries(tune)) put(key, value)
  for (const k of shut) doors[k].forEach((d, n) => monster.shut(`Lock${k}_${n}`, d))
  // Its strength (by) and the temper of where it is (times) change some numbers, on top of what they are (base).
  const by = {}, lay = key => put(key, (base[key] ??= config.get(key)) * (by[key] ?? 1) * (times[key] ?? 1)), change = (key, so) => { by[key] = so; lay(key) }
  let times = {}
  const cabinets = place.hides.map(h => monster.cabinets.reduce((a, b) => Math.hypot(b.exit[0] - h.at[0], b.exit[2] - h.at[1]) < Math.hypot(a.exit[0] - h.at[0], a.exit[2] - h.at[1]) ? b : a))
  let space, last = -1, calmTo = 0, now = 0
  return {
    monster,
    // Is there a way for its body from one spot to the other? Props can shut it in.
    free: (a, b) => !!monster.nav()({ radius: monster.agent[0], height: monster.agent[1], spacing: 4, cost: 1, shut: monster.shutNow() }, spot3(a), spot3(b)),
    eyes: s => spot3(s)[1] + 4.5, // a player's, at a spot
    // Could someone there see it? (Which way they look is up to them.)
    inView(s) { const [x, y, z] = monster.ball.props.CFrame.Position.all; return Math.hypot(x - s.at[0], z - s.at[1]) <= VIEW && monster.open([s.at[0], this.eyes(s), s.at[1]], [x, y, z]) },
    wake(spot) { monster.teleport(spot3(spot)); space = spot.space },
    // part: 0 to 1, while the night builds up; bold: 1, and more with every painting. It sees and hears less far, rushes slower,
    // hunts for a shorter time and stays away longer. What it gains at full strength: more.faster, it moves by so much faster (0.2 for 20%); more.senses, it sees and hears further; more.round, its
    // sight widens, 1 for all round; more.scares, it scares people more often while it is away.
    strength(part, bold, { faster = 0, senses = 0, round = 0, scares = 0 } = {}) {
      const all = part * bold
      if (Math.abs(all - last) < 0.01) return
      last = all
      config.set('Strength', Math.min(1, all))
      for (const key of ['SightRange', 'WalkLoudness']) change(key, (0.4 + 0.6 * all) * (1 + senses * all))
      config.set('SightWide', Math.min(1, round * all))
      const speed = Math.min(FASTEST, 0.7 + 0.3 * part + faster * all)
      for (const key of PACES) change(key, speed)
      for (const key of ['TerrorApartMin', 'TerrorApartMax', 'TerrorAfterMin', 'TerrorAfterMax']) change(key, 1 / (1 + scares * all))
      for (const key of ['SweepMin', 'SweepMax']) change(key, part)
      for (const key of ['AwayMin', 'AwayMax']) change(key, 1 / all)
    },
    // Another value for one of HuntConfig's numbers, from now on.
    tune(key, value) { if (key in base) { base[key] = value; lay(key) } else put(key, value) },
    // So many times as much of these numbers from now on, and no others: { SightRange: 1.25 } (HuntTempers).
    temper(now = {}) { const was = times; times = now; for (const key of new Set([...Object.keys(was), ...Object.keys(now)])) lay(key) },
    calm(seconds) {
      const h = monster.brain(), director = h.own('Director')
      director.get('Leave')(director, monster.ball.props.CFrame.Position, true)
      config.set('LeaveGrace', seconds + 5); config.set('ProvokeRange', 0) // (the grace counts from when it left: until calmTo, below)
      calmTo = now + seconds
    },
    unlock(k) { doors[k].forEach((_, n) => monster.unlock(`Lock${k}_${n}`)) },
    // Round the props to a spot, for people: the corners between one point and the next, or undefined.
    around: (a, b) => monster.nav()(monster.person, spot3(a), spot3(b))?.slice(1).map(w => [w.p[0], w.p[2]]),
    // crew: night.mjs's people
    step(people, dt) {
      now += dt
      people.forEach((p, k) => {
        const one = monster.crew[k], away = ['gone', 'aboard'].includes(p.doing) || p.doing === 'out'
        if (away) { if (one.here() && !one.dead()) one.leave(); return }
        if (!one.here() || one.dead()) { one.leave(); one.join(spot3(p)) }
        if (p.doing === 'hidden' && p.hide) return one.hide(cabinets[place.hides.indexOf(p.hide)])
        one.hide(null)
        one.worth(p.worth || 0)
        const [x, y, z] = one.at(), far = Math.hypot(x - p.at[0], z - p.at[1])
        if (far > 12) one.join(spot3(p))
        else one.go([p.at[0], y, p.at[1]], p.face, dt)
      })
      if (calmTo) { // it stays away until then, however short a rest it meant to take
        const boss = monster.brain().own('Director'), till = monster.world.time + calmTo - now
        if (boss.own('Stage') === 'Away' && boss.own('_until') < till) boss.set('_until', till)
      }
      const n = Math.max(1, Math.round(dt / TICK))
      for (let k = 0; k < n; k++) { monster.step(dt / n); this.onTick?.((k + 1) / n) }
      if (calmTo && now >= calmTo) { calmTo = 0; config.set('LeaveGrace', base.grace); config.set('ProvokeRange', base.provoke) }
      const h = monster.hunt(), [x, , z] = monster.ball.props.CFrame.Position.all, director = monster.brain().own('Director').own('Menace')
      space = place.spaceAt([x, z]) ?? space
      return { ...h, at: [x, z], space, menaces: monster.crew.map(o => o.own(director) || 0), held: monster.crew.map(o => o.held()), dead: monster.crew.map(o => o.dead()), thrown: monster.crew.map(o => o.thrown()) }
    },
    begin() { base.grace = config.get('LeaveGrace'); base.provoke = config.get('ProvokeRange'); return this },
  }.begin()
}
