// The ball monster, run by the game's own Luau: the server's brain (NavCrawler
// and its behaviors) and the client's limbs (TentacleBall) and cracks, in a
// stand-in for Roblox (roblox.mjs) around the test level.
//
//   const monster = createMonster({ data, sources, behavior, at, player })
//   monster.step(dt)   monster.ball   monster.world   monster.phase()
//   monster.walkTo([x, z])   monster.goTo([x, y, z])   monster.put([x, y, z])   monster.leave()   where the player goes (straight, or round what is in the way), is, or isn't
//   data: { parts, routes, stations, zones }, as proving_grounds.json; and, if it isn't that level: cabinets, and ground: false for none under it
//   monster.hide(cabinet)   monster.unhide()   monster.torch(on)   monster.roam(on)   monster.noise([x, y, z], loudness)
//   createMonster({ ..., crew: 3, limbs: false })   several people someone else moves (night.mjs), beside or instead of the one who walks here:
//     monster.crew[k].join(at) .go(at, facing, seconds) .hide(cabinet) .leave()   .held() .dead() .thrown() (pulled out of a cabinet: once)   .at()
//   monster.shut(name, { at, size }) / monster.unlock(name)   a door that is shut: nothing sees or walks through
//   monster.hunt()   what Hunt senses, plans and is told, to draw; undefined for the other behaviors
//
// FILES says which of the game's files it needs; sources has their text.
import { createRoblox, V, CF, Enum, about } from './roblox.mjs'
import { cast, cabinetsOf } from './proving_rules.mjs'
import { createNav } from './nav.mjs'
import { R } from './luau.mjs'

const CLIENT = 'StarterPlayerScripts', SHARED = 'ReplicatedStorage/Shared', CONFIG = `${SHARED}/NavCrawlerConfig.lua`
export const FILES = [
  ...['NavCrawler', 'NavArm', 'NavGrapple', 'NavCage', 'NavCageCrack', 'NavCageBreak', 'NavCageEscape', 'ClimbRoutes', 'NavHunt', 'NavSnatch', 'NavHaul', 'NavCeiling', 'CeilingWay', 'LooseWay', 'HuntSenses', 'HuntDirector', 'HuntSearch', 'TerrorDirector', 'NavFeeler', 'HuntPace', 'MoveDeck', 'HuntHabits', 'Scares/Show', 'Scares/Haunt', 'Scares/Lurk', 'Scares/Dart', 'Scares/Feel', 'Scares/Follow'].map(f => `ServerStorage/Components/${f}.lua`),
  ...['NavCrawlerConfig', 'TentacleBallConfig', 'ProbeRoute', 'ArmTiming', 'HuntConfig', 'HuntMoves', 'HuntTempers', 'Places', 'DangleTips', 'HidingSpots', 'HidingConfig', 'LightFlicker', 'LightingConfig', 'CullConfig', 'RouteHolder', 'BallState'].map(f => `${SHARED}/${f}.lua`), 'ReplicatedStorage/Tags.lua', 'ReplicatedStorage/AI/BehaviorTree.lua',
  ...['VerletChain', 'DistanceField', 'SpatialHash'].map(f => `ReplicatedStorage/Verlet/${f}.lua`),
  ...['TentacleBall', 'LimbLibrary', 'ViewCull'].map(f => `${CLIENT}/Components/${f}.lua`),
  `${CLIENT}/ClientControllers/Monster/TentacleBallController.lua`, `${CLIENT}/ClientControllers/ProvingGrounds/CrackController.lua`,
]
const WALK = 16, RESPAWN = 4, SPAWN_HEIGHT = 4 // studs a second; seconds; MonsterSpawnService's
// A person's parts: [size, middle], from the feet up, facing north. Stand-ins for real ones, which are only in Studio.
const mirrored = (name, size, [x, y, z]) => [[`Left${name}`, size, [-x, y, z]], [`Right${name}`, size, [x, y, z]]]
export const BODY = [
  ['HumanoidRootPart', [2, 2, 1], [0, 3, 0]], ['Head', [1.2, 1.2, 1.2], [0, 4.6, 0]], ['UpperTorso', [2, 1.6, 1], [0, 3.2, 0]], ['LowerTorso', [2, 0.4, 1], [0, 2.2, 0]],
  ...mirrored('UpperArm', [1, 1.17, 1], [1.5, 3.3, 0]), ...mirrored('LowerArm', [0.9, 1.05, 0.9], [1.5, 2.4, 0]), ...mirrored('Hand', [0.85, 0.5, 0.85], [1.5, 1.8, 0]),
  ...mirrored('UpperLeg', [1, 1.2, 1], [0.5, 1.6, 0]), ...mirrored('LowerLeg', [0.95, 1.1, 0.95], [0.5, 0.7, 0]), ...mirrored('Foot', [1, 0.4, 1.1], [0.5, 0.2, -0.05]),
]
const SHIRT = [62, 108, 178], TROUSERS = [56, 62, 74], SKIN = [226, 178, 144]
export const toneOf = name => /Arm|Hand|Head/.test(name) ? SKIN : /Leg|Foot|Lower/.test(name) ? TROUSERS : SHIRT // of someone's part
export const LAMP_OFF = [30, 26, 22].map(v => v / 255) // LightingController's
const v3 = p => new V(p[0], p[1], p[2])

export function createMonster({ data, sources, behavior, at, player: spot, tuning = {}, preset, seed, limbs = true, crew: many = 0 }) {
  const world = createRoblox({ sources, seed }), { workspace, Instance, place, folder, load, services, players, run } = world

  // ---------------------------------------------------------------- The level
  const level = place(workspace, new Instance('Folder', 'TestArena'))
  if (data.ground !== false) place(workspace, new Instance('Part', 'Baseplate', { Size: new V(2048, 16, 2048), CFrame: new CF(new V(0, -8, 0)), Anchored: true }))
  let hanging
  const panes = new Map() // part -> what the level calls it
  for (const p of data.parts) {
    if (!p.solid && p.unseen) continue
    const m = p.turn, part = new Instance(p.shape === 'Wedge' ? 'WedgePart' : 'Part', p.name, {
      Size: v3(p.size), CFrame: new CF(v3(p.at), ...m ? [v3(m), v3(m.slice(3)), v3(m.slice(6))] : []), Shape: p.shape === 'Wedge' ? undefined : { Name: p.shape }, Anchored: true, CanCollide: p.solid, CanQuery: !p.unseen, Material: Enum.Material[p.material || 'Plastic'],
    })
    if (p.pane) { part.tags.add('CageWall'); panes.set(part, p); if (p.front) part.attributes.Front = true }
    place(p.hanging ? hanging ||= place(level, Object.assign(new Instance('Folder', 'Hanging'), { tags: new Set(['Hanging']) })) : level, part)
  }
  for (const { name, at, size } of data.zones) {
    const zone = new Instance('Part', name, { Size: v3(size), CFrame: new CF(v3(at)), Anchored: true, CanCollide: false, CanQuery: false })
    zone.tags.add(name === 'LungeZone' ? 'CageLungeZone' : name)
    place(level, zone)
  }
  // Cabinets to hide in: only where there is something that looks into them.
  const cabinets = behavior === 'Hunt' ? (data.cabinets || cabinetsOf(data)).map((c, k) => {
    const z = v3(c.out).by(-1), x = new V(0, 1).Cross(z), box = place(level, new Instance('Part', `Cabinet${k + 1}`, { Size: v3(c.size), CFrame: new CF(v3(c.at)), Anchored: true, CanCollide: true }))
    const spot = new Instance('Part', `Hide${k + 1}`, { Size: new V(1, 1, 1), CFrame: new CF(v3(c.at).plus(new V(0, -1)), x, new V(0, 1), z), Anchored: true, CanCollide: false, CanQuery: false })
    Object.assign(spot.attributes, { HideId: `Cabinet${k + 1}`, HideType: 'Cabinet', Exit: new CF(new V(c.exit[0], c.at[1] - c.size[1] / 2 + 3, c.exit[2]), x, new V(0, 1), z) })
    spot.tags.add('HidingSpot')
    place(level, spot)
    return { ...c, box, spot, solid: true }
  }) : []
  const shut = new Set(cabinets.flatMap(c => c.closes)), routes = data.routes.filter(r => !shut.has(r))
  for (const { name, points } of routes) {
    const part = new Instance('Part', name, { Size: new V(1, 1, 1), CFrame: new CF(v3(points[0])), Anchored: true, CanCollide: false, CanQuery: false })
    points.forEach((p, k) => {
      const y = v3(p.slice(3)), x = Math.abs(y.X) < 0.9 ? new V(1).Cross(y).Unit : new V(0, 0, 1).Cross(y).Unit
      place(part, new Instance('Attachment', String(k + 1), { World: new CF(v3(p), x, y, x.Cross(y)) }))
    })
    part.tags.add('ClimbRoute')
    place(level, part)
  }
  const solids = [...data.parts.filter(p => p.solid), ...cabinets], ends = routes.map(r => [r.points[0].slice(0, 3), r.points.at(-1).slice(0, 3)])
  const low = [0, 2].map(k => Math.min(...solids.map(p => p.at[k] - p.size[k] / 2)) - 24), high = [0, 2].map(k => Math.max(...solids.map(p => p.at[k] + p.size[k] / 2)) + 24)
  const ground = data.ground === false ? [] : [{ shape: 'Block', at: [0, -8, 0], size: [2048, 16, 2048] }], broken = []
  const doors = new Map() // shut ones: name -> { part, box }
  const navs = data.navs ||= new Map(), hiding = cabinets.length ? 'hiding ' : '' // kept for the next monster in the same level
  const navOf = () => {
    const key = hiding + broken.map(p => p.name).join()
    if (!navs.has(key)) navs.set(key, createNav([...ground, ...solids.filter(p => !p.overhead && !broken.includes(p))], ends, [...low, ...high]))
    return key
  }
  world.path = (agent, from, to) => {
    const key = navOf()
    const way = navs.get(key)({ radius: agent.get('AgentRadius'), height: agent.get('AgentHeight'), spacing: agent.get('WaypointSpacing'), cost: agent.get('Costs').entries()[0][1], shut: shutNow() }, from.all, to.all)
    const label = agent.get('Costs').entries()[0][0]
    return way?.map(({ p, link }) => ({ Position: v3(p), Label: link ? label : '' }))
  }
  const shutNow = () => doors.size ? [...doors].map(([name, { box }]) => ({ name, box })) : undefined
  const PERSON = { radius: 1.5, height: 5, spacing: 12, cost: 1e9 }
  if (behavior) load(CONFIG).set('Behavior', behavior)
  for (const [key, value] of Object.entries(tuning)) load(CONFIG).set(key, value)
  const config = load(CONFIG)
  if (preset) load(`${SHARED}/HuntConfig.lua`).set('Preset', preset)

  // ---------------------------------------------------------------- Glass that breaks: every shard is what is nearest its site
  services.GeometryService = {
    GenerateFragmentSites(pane, options) {
      const { x, y, wide, high } = faceOf(pane), across = Math.ceil(wide / options.get('SiteSpacing')), up = Math.ceil(high / options.get('SiteSpacing')), sites = []
      for (let i = 0; i < across; i++) for (let j = 0; j < up; j++) sites.push(pane.props.CFrame.Position.plus(x.by(((i + Math.random()) / across - 0.5) * wide)).plus(y.by(((j + Math.random()) / up - 0.5) * high)))
      return world.table(sites)
    },
    FragmentAsync(pane, sites) {
      const { x, y, n, wide, high, thick } = faceOf(pane), middle = pane.props.CFrame.Position
      const flat = sites.arr.map(s => { const o = s.plus(middle.by(-1)); return [o.Dot(x), o.Dot(y)] }), found = []
      flat.forEach(([a, b], k) => {
        let shape = [[-wide, -high], [wide, -high], [wide, high], [-wide, high]].map(p => p.map(v => v / 2))
        flat.forEach(([c, d], n) => { // cut off what is nearer another site
          if (n === k || a === c && b === d) return
          const side = ([p, q]) => (p - (a + c) / 2) * (c - a) + (q - (b + d) / 2) * (d - b)
          shape = shape.flatMap((p, i) => {
            const q = shape[(i + 1) % shape.length], [u, w] = [side(p), side(q)], t = u / (u - w)
            return [...u <= 0 ? [p] : [], ...u * w < 0 ? [[p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t]] : []]
          })
        })
        if (shape.length < 3) return
        const [mx, my] = [0, 1].map(i => shape.reduce((sum, p) => sum + p[i], 0) / shape.length)
        const shard = new Instance('MeshPart', 'Shard', { CFrame: new CF(middle.plus(x.by(mx)).plus(y.by(my)), x, y, n), CanCollide: false, CanQuery: false })
        shard.outline = shape.map(p => [p[0] - mx, p[1] - my])
        shard.thick = thick
        found.push(world.table([], [['Instance', shard], ['Index', k + 1]]))
      })
      broken.push(panes.get(pane))
      return world.table(found)
    },
  }
  const faceOf = pane => { // its two long ways, and its thin one
    const { Size: s, CFrame: at } = pane.props, [thin, a, b] = [[s.X, at.x], [s.Y, at.y], [s.Z, at.z]].sort((p, q) => p[0] - q[0])
    const n = a[1].Cross(b[1])
    return { x: a[1], wide: a[0], y: b[1], high: b[0], n, thick: thin[0] }
  }

  // ---------------------------------------------------------------- Whose limbs it is made of, and the ball
  const donors = place(folder('ReplicatedStorage.Assets.LimbDonors'), new Instance('Folder', 'StandIn'))
  for (const [name, size] of BODY) if (!/Root|Torso/.test(name)) place(donors, new Instance('MeshPart', name, { Size: v3(size), Color: SKIN, CanCollide: false, CanQuery: false, Anchored: true }))
  donors.AddTag('LimbDonor')
  place(folder('MaterialService'), new Instance('MaterialVariant', 'RawMeat'))
  const ball = new Instance('Part', 'Ball', { Size: new V(6, 6, 6), Shape: { Name: 'Ball' }, CFrame: new CF(v3(at).plus(new V(0, SPAWN_HEIGHT, 0))), Color: [140, 47, 57], AssemblyMass: 113 })
  ball.attributes.HeadRoots = false
  const camera = place(workspace, new Instance('Camera', 'Camera', { CFrame: ball.props.CFrame }))
  workspace.props.CurrentCamera = camera

  // ---------------------------------------------------------------- The player
  const player = place(folder('Players'), new Instance('Player', 'Player', { UserId: 1 }))
  let heading, dead = 0, feet, turn = 0, cabinet, stun = 0, lit = false, roaming = false, rest = 0, going = [], flushed
  function figure(name, root) {
    const body = new Instance('Model', name)
    place(body, new Instance('Humanoid', 'Humanoid', { Health: 100, MaxHealth: 100, RigType: { Name: 'R15', kind: 'EnumItem' } }))
    for (const [name, size, middle] of BODY) {
      const part = place(body, new Instance('MeshPart', name, { Size: v3(size), CFrame: root.times(new CF(v3(middle))), CanCollide: false, Color: toneOf(name), AssemblyMass: 12 }))
      part.middle = v3(middle)
    }
    return body
  }
  function dress() {
    const body = figure('Player', about(new V(0, 1), turn).plus(feet))
    cabinet = undefined
    going = []
    if (lit) light(body)
    player.props.Character = place(workspace, body)
  }
  const light = body => place(body, new Instance('Tool', 'Flashlight')).SetAttribute('On', true)
  const rootOf = () => player.props.Character?.find('HumanoidRootPart')
  function into(which) { // a cabinet
    const root = rootOf()
    if (!root) return
    cabinet = which
    feet = v3(which.at).plus(new V(0, -which.size[1] / 2))
    turn = Math.atan2(-which.out[0], -which.out[2])
    heading = undefined
    root.SetAttribute('HideSpotId', which.spot.attributes.HideId)
    root.SetAttribute('HideType', 'Cabinet')
    root.SetAttribute('HideSince', world.time)
  }
  function out(thrown) {
    if (!cabinet) return
    feet = v3(cabinet.exit)
    feet = floorUnder(thrown ? feet.plus(v3(cabinet.out).by(2)) : feet)
    cabinet = undefined
    if (thrown) stun = 1.2 // HidingConfig.StunTime
    rootOf()?.SetAttribute('HideSpotId', '')
  }
  // Walking about by itself: from station to station, round what is in the way, with rests.
  function wander(dt) {
    if (cabinet || stun > 0 || heading || going.length || (rest -= dt) > 0) return
    const { at } = data.stations[1 + Math.floor(luck() * (data.stations.length - 1))]
    going = wayTo(at) || []
    rest = 1 + luck() * 5
  }
  // What can be seen from a spot, from above: [[x, z], ...], the spot first. ahead, wide: radians; as far as walls, props and shut doors let it.
  function fan(at, ahead, wide, range, steps = 24) {
    const near = [...solids.filter(p => !p.overhead && Math.hypot(p.at[0] - at[0], p.at[2] - at[2]) < range + Math.hypot(...p.size) / 2), ...[...doors.values()].map(({ part }) => ({ shape: 'Block', at: part.props.CFrame.Position.all, size: part.props.Size.all }))]
    return [[at[0], at[2]], ...Array.from({ length: steps + 1 }, (_, k) => { const a = ahead + (k / steps - 0.5) * wide, to = [Math.cos(a) * range, 0, Math.sin(a) * range], far = cast(near, at, to)?.t ?? 1; return [at[0] + to[0] * far, at[2] + to[2] * far] })]
  }
  // Does something solid stand between two points? Looked up by the squares the line crosses: there are thousands of walls and props.
  const SQUARE = 8, squares = new Map(), square = (x, z) => x * 65536 + z, squareOf = v => Math.floor(v / SQUARE)
  for (const p of solids) {
    const [w, l] = p.turn ? [0, 2].map(k => p.size.reduce((sum, s, n) => sum + Math.abs(p.turn[n * 3 + k]) * s, 0) / 2) : [p.size[0] / 2, p.size[2] / 2]
    for (let x = squareOf(p.at[0] - w - 0.01); x <= squareOf(p.at[0] + w + 0.01); x++) for (let z = squareOf(p.at[2] - l - 0.01); z <= squareOf(p.at[2] + l + 0.01); z++) { const all = squares.get(square(x, z)); if (all) all.push(p); else squares.set(square(x, z), [p]) }
  }
  function blocked(a, b) {
    const way = b.map((v, k) => v - a[k]), [x0, x1] = a[0] < b[0] ? [a[0], b[0]] : [b[0], a[0]], long = b[0] - a[0]
    for (let x = squareOf(x0); x <= squareOf(x1); x++) {
      // Where the line enters and leaves this row of squares.
      const [s, t] = Math.abs(long) < 1e-9 ? [0, 1] : [x * SQUARE, (x + 1) * SQUARE].map(v => Math.max(0, Math.min(1, (v - a[0]) / long))), [m, n] = [a[2] + way[2] * s, a[2] + way[2] * t]
      for (let z = squareOf(Math.min(m, n) - 0.01); z <= squareOf(Math.max(m, n) + 0.01); z++) { const all = squares.get(square(x, z)); if (all && cast(all, a, way)) return true }
    }
    return false
  }
  // Nothing in between, of what is solid?
  const open = (a, b) => {
    if ([...doors.values()].some(({ part }) => cast([{ shape: 'Block', at: part.props.CFrame.Position.all, size: part.props.Size.all }], a, b.map((v, k) => v - a[k])))) return false
    return !blocked(a, b)
  }
  // The way on foot, round what is in it: points, or undefined.
  const wayTo = at => navs.get(navOf())({ ...PERSON, shut: shutNow() }, feet.all, at)?.filter(w => !w.link).map(w => w.p).slice(1)
  const luck = seed === undefined ? Math.random : (n => () => { n = n * 16807 % 2147483647; return n / 2147483647 })(seed + 77)
  const join = at => { feet = v3(at); spot = at; players.push(player); dress() }
  if (spot) join(spot)
  // What is within reach of a point; kept, as the next one is usually beside it.
  const mine = {}, plots = solids.map(o => ({ o, x: o.at[0], z: o.at[2], w: 16 + (o.turn ? Math.hypot(...o.size) : o.size[0]) / 2, l: 16 + (o.turn ? Math.hypot(...o.size) : o.size[2]) / 2 }))
  const nearby = (p, kept = mine) => {
    const { around, middle } = kept
    if (!around || Math.hypot(p.X - middle.X, p.Z - middle.Z) > 8) {
      kept.middle = p
      kept.around = plots.filter(q => Math.abs(q.x - p.X) < q.w && Math.abs(q.z - p.Z) < q.l).map(q => q.o)
    }
    return kept.around
  }
  const floorUnder = (p, step = 2.5, kept = mine) => { const y = p.Y + step, found = cast(nearby(p, kept), [p.X, y, p.Z], [0, -60, 0]); return new V(p.X, found ? y - found.t * 60 : data.ground === false ? p.Y : 0, p.Z) }
  let walked // where they were before they were put somewhere else, when they walk there themselves
  function live(dt) {
    const body = player.props.Character
    if (!feet || !body) return
    const human = body.find('Humanoid').props, held = body.all().some(o => o.props.ClassName === 'AlignPosition')
    if (human.Health > 0 && (!body.find('Head') || !body.find('UpperTorso'))) { human.Health = 0; dead = RESPAWN }
    if (human.Health <= 0) {
      if ((dead -= dt) <= 0) { body.Destroy(); feet = spot && v3(spot); heading = undefined; dress() }
      return
    }
    if (cabinet && flushed !== cabinet.spot.attributes.FlushAt) { flushed = cabinet.spot.attributes.FlushAt; if (flushed > (rootOf()?.attributes.HideSince ?? Infinity)) out(true) }
    stun -= dt
    if (roaming) wander(dt)
    if (!heading && going.length && !cabinet && stun <= 0) { const [x, , z] = going.shift(); heading = new V(x, 0, z) }
    const from = feet
    if (heading && !held && !cabinet && stun <= 0) {
      const way = heading.plus(feet.by(-1)), far = Math.hypot(way.X, way.Z)
      if (far < 0.3) heading = undefined
      else {
        const go = new V(way.X / far, 0, way.Z / far).by(Math.min(far, WALK * dt)), chest = feet.plus(new V(0, 3, 0))
        turn = Math.atan2(-way.X, -way.Z)
        if (cast(nearby(chest), chest.all, go.by(1 + 1.2 / go.Magnitude).all)) { heading = undefined; going = [] } else feet = floorUnder(feet.plus(go))
      }
    }
    const root = about(new V(0, 1), turn).plus(feet), speed = feet.plus((walked || from).by(-1)).by(1 / dt)
    walked = undefined
    for (const part of body.children) if (part.middle) { part.props.CFrame = root.times(new CF(part.middle)); part.props.AssemblyLinearVelocity = speed; part.shape = undefined }
  }

  // ---------------------------------------------------------------- People someone else moves
  const crew = Array.from({ length: many }, (_, k) => {
    const who = place(folder('Players'), new Instance('Player', `Player${k + 1}`, { UserId: k + 2 })), kept = {}
    let at, from, to, turn = 0, left = 0, long = 0, inside, flushed, thrown = false
    const root = () => who.props.Character?.find('HumanoidRootPart'), human = () => who.props.Character?.find('Humanoid').props
    const come = () => { inside = undefined; root()?.SetAttribute('HideSpotId', '') }
    return {
      who,
      join(spot) { this.leave(); at = from = to = floorUnder(v3(spot), 2.5, kept); left = 0; who.props.Character = place(workspace, figure(`Player${k + 1}`, about(new V(0, 1), turn).plus(at))); if (!players.includes(who)) players.push(who) },
      leave() { who.props.Character?.Destroy(); who.props.Character = at = inside = undefined; thrown = false; if (players.includes(who)) players.splice(players.indexOf(who), 1) },
      go([x, y, z], facing, seconds) { if (!at || inside) return; from = at; to = floorUnder(new V(x, y ?? at.Y, z), 2.5, kept); left = long = seconds; if (facing) turn = Math.atan2(-facing[0], -facing[1]) },
      hide(which) {
        if (which === inside || !root()) return
        if (!which) return come()
        inside = which; flushed = which.spot.attributes.FlushAt
        at = from = to = v3(which.at).plus(new V(0, -which.size[1] / 2)); left = 0; turn = Math.atan2(-which.out[0], -which.out[2])
        for (const [name, value] of [['HideSpotId', which.spot.attributes.HideId], ['HideType', 'Cabinet'], ['HideSince', world.time]]) root().SetAttribute(name, value)
      },
      here: () => !!at, at: () => at?.all, body: () => at && who.props.Character ? who.props.Character.children.filter(p => p.part && p.props.Name !== 'HumanoidRootPart') : [], held: () => !!who.props.Character?.all().some(o => o.props.ClassName === 'AlignPosition'), dead: () => !!at && human().Health <= 0,
      thrown() { const was = thrown; thrown = false; return was },
      worth(v) { if (who.attributes.HuntWorth !== v) who.SetAttribute('HuntWorth', v) },
      own: contacts => contacts.entries().find(([p]) => p === who)?.[1], is: player => player === who,
      live(dt) {
        const body = who.props.Character
        if (!at || !body) return
        if (human().Health > 0 && (!body.find('Head') || !body.find('UpperTorso'))) human().Health = 0
        if (human().Health <= 0) return
        if (inside && inside.spot.attributes.FlushAt !== flushed) { at = from = to = floorUnder(v3(inside.exit).plus(v3(inside.out).by(2)), 2.5, kept); come(); thrown = true }
        const was = at
        if (left > 0) { left = Math.max(0, left - dt); at = from.plus(to.plus(from.by(-1)).by(1 - left / long)) }
        const speed = at.plus(was.by(-1)).by(1 / dt), base = about(new V(0, 1), turn).plus(at)
        for (const part of body.children) if (part.middle) { part.props.CFrame = base.times(new CF(part.middle)); part.props.AssemblyLinearVelocity = speed; part.shape = undefined }
      },
      settle(dt) { for (const part of who.props.Character?.children || []) if (part.children.length) settle(part, dt) },
    }
  })

  // ---------------------------------------------------------------- Lights near it
  // How bright a lamp is now, 1 as usual: near the ball it flickers, harder the nearer, as LightingController does it in the
  // game (its own maths and numbers, the Steady style that a generated museum's lamps have).
  const factor = load(`${SHARED}/LightFlicker.lua`).get('Factor'), lighting = load(`${SHARED}/LightingConfig.lua`)
  function lampAt([x, y, z]) {
    const [bx, by, bz] = ball.props.CFrame.Position.all, near = 1 - Math.hypot(x - bx, y - by, z - bz) / lighting.get('BallRange')
    if (near <= 0 || ball.attributes.HuntQuiet) return 1
    const spot = Math.floor(x * 3.1 + y * 7.7 + z * 1.3), seed = (spot % 10007 + 10007) % 10007 + 1
    return R.first(factor(seed, 'Steady', world.time, lighting, near))
  }

  // ---------------------------------------------------------------- Running it
  ball.tags.add('TentacleBall')
  place(workspace, ball)
  const crawler = load('ServerStorage/Components/NavCrawler.lua').get('new')(ball)
  const controllers = FILES.filter(f => f.includes('ClientControllers')).map(load)
  for (const c of controllers) c.get('KnitInit')(c)
  // Without limbs it is the brain alone, for long checks. grow() puts them on after all; grow(false): they stay as they are.
  let grown = false, started = false, owed = 0
  function grow(yes = true) {
    grown = yes
    owed = 0
    if (yes && !started) { started = true; for (const c of controllers) c.get('KnitStart')(c) }
  }
  if (limbs) grow()
  let last = {}
  const FALL = new V(0, -workspace.props.Gravity, 0)
  const settle = (part, dt) => { // AlignPosition and AlignOrientation, as good as
    for (const o of part.children) {
      const { ClassName, Position, CFrame: to, Responsiveness } = o.props, share = 1 - Math.exp(-Responsiveness * dt), { CFrame: from } = part.props
      if (ClassName === 'AlignPosition') {
        const by = Position.plus(from.Position.by(-1)).by(share)
        part.props.CFrame = from.plus(by)
        part.props.AssemblyLinearVelocity = by.by(1 / dt)
      } else if (ClassName === 'AlignOrientation') {
        const off = to.Rotation.times(from.Rotation.Inverse()), axis = new V(off.y.Z - off.z.Y, off.z.X - off.x.Z, off.x.Y - off.y.X), sine = axis.Magnitude / 2
        const angle = Math.atan2(sine, (off.x.X + off.y.Y + off.z.Z - 1) / 2)
        if (angle < 1e-4 || sine < 1e-5) { part.props.AssemblyAngularVelocity = new V(); continue }
        const turned = about(axis.by(0.5 / sine), angle * share).times(from.Rotation)
        // Kept square: small errors would add up.
        const x = turned.x.Unit, y = turned.y.plus(x.by(-x.Dot(turned.y))).Unit
        part.props.CFrame = new CF(from.Position, x, y, x.Cross(y))
        part.props.AssemblyAngularVelocity = axis.by(0.5 / sine * angle * share / dt)
      }
    }
    part.shape = undefined
  }
  // Broken glass, if any. (Looked for again only when the level has more or fewer things in it: it has thousands.)
  let looked = -1, pieces
  const shardsNow = () => {
    if (looked !== level.children.length) { looked = level.children.length; pieces = level.find('CageShards') }
    return pieces?.children || []
  }
  function shards(dt) {
    for (const shard of shardsNow()) {
      const { props } = shard, at = props.CFrame
      if (props.Still) continue
      let v = props.AssemblyLinearVelocity.plus(FALL.by(dt)), next = at.Position.plus(v.by(dt)), spin = props.AssemblyAngularVelocity
      const floor = floorUnder(new V(next.X, at.Position.Y, next.Z), 0.1).Y + 0.15
      if (next.Y < floor) { next = new V(next.X, floor, next.Z); v = new V(v.X * 0.5, Math.abs(v.Y) * 0.2, v.Z * 0.5); spin = spin.by(0.5); if (v.Magnitude < 3) props.Still = true }
      const fast = spin.Magnitude, turned = fast > 0.01 ? about(spin.by(1 / fast), fast * dt).times(at.Rotation) : at.Rotation
      Object.assign(props, { AssemblyLinearVelocity: v, AssemblyAngularVelocity: spin })
      // At rest it lies flat.
      props.CFrame = props.Still ? new CF(next, new V(at.x.X, 0, at.x.Z + 0.01).Unit, new V(0, 0, 0), new V(0, 1)) : new CF(next, turned.x, turned.y, turned.z)
      if (props.Still) { const { x, z } = props.CFrame; props.CFrame = new CF(next, x, z.Cross(x), z) }
    }
  }
  return {
    world, ball, config, alert: load(`${SHARED}/TentacleBallConfig.lua`).get('LabAlertColor'),
    load, limbs: () => workspace.find('TentacleBallVisuals').children, cracks: () => workspace.find('GlassCracks').children, shards: () => shardsNow(), glass: () => [...panes].filter(([part]) => part.props.Parent).map(([, p]) => p),
    body: () => feet && player.props.Character ? player.props.Character.children.filter(p => p.part && p.props.Name !== 'HumanoidRootPart') : [],
    // What it is doing: the innermost of a sequence's behaviors says.
    phase() {
      let doing = crawler.own('_arm')
      for (let next = doing; next; next = doing.own('_crack') || doing.own('_break')) doing = next
      return ball.attributes.CageEscape || doing?.own('Phase') || ball.attributes.Behavior
    },
    walkTo: ([x, z]) => { out(false); going = []; heading = new V(x, 0, z) }, // straight there
    goTo(at) { // round what is in the way -> whether there is one
      if (!feet || this.health() <= 0) return false
      out(false)
      const way = wayTo(at)
      if (way) { heading = undefined; going = way }
      return !!way
    },
    put(at, facing) { if (cabinet) return; if (!feet) join(at); else if (Math.hypot(at[0] - feet.X, at[2] - feet.Z) < 2) walked = feet; feet = v3(at); heading = undefined; going = []; if (facing !== undefined) turn = facing },
    leave() { if (!feet) return; players.length = 0; player.props.Character?.Destroy(); player.props.Character = feet = heading = undefined },
    cabinets, hidden: () => cabinet, at: () => feet?.all, stunned: () => stun > 0,
    hide(which) { if (feet && this.health() > 0 && !this.held() && stun <= 0) into(which) },
    unhide: () => out(false),
    torch(on) { lit = on; const body = player.props.Character, tool = body?.find('Flashlight'); if (on && body && !tool) light(body); else if (!on) tool?.Destroy() },
    torchOn: () => lit,
    // It has caught fire (FireService): it lets go, and runs from whoever did it, for so many seconds at least. k: which of the crew; none: the one who walks here.
    scorch(seconds, k) { const h = crawler.own('_arm'); if (h?.own('Director')) h.get('Scorch')(h, k === undefined ? player : crew[k].who, seconds) },
    roam(on) { roaming = on; heading = undefined; going = [] }, roaming: () => roaming,
    noise: (at, loudness) => load('ServerStorage/Components/HuntSenses.lua').get('Make')(v3(at), loudness),
    live, // for checks: only the player's part of a step, the brain itself, and the ball put somewhere
    crew, person: PERSON,
    shut(name, { at, size }) {
      if (doors.has(name)) return
      const part = place(level, new Instance('Part', name, { Size: v3(size), CFrame: new CF(v3(at)), Anchored: true, CanCollide: true }))
      doors.set(name, { part, box: [at[0] - size[0] / 2, at[0] + size[0] / 2, at[2] - size[2] / 2, at[2] + size[2] / 2] })
    },
    unlock(name) { doors.get(name)?.part.Destroy(); doors.delete(name) },
    fan, open,
    // What its cones reach, seen from above: [{ name, points: [[x, z], ...] }], as far as walls let them.
    sight(steps = 24) {
      const h = crawler.own('_arm'), c = h.own('Config'), look = h.own('Look'), from = ball.props.CFrame.Position, at = from.all, ahead = Math.atan2(look.Z, look.X)
      return c.get('Cones').arr.map(cone => {
        const near = cone.get('Angle') >= 360, range = cone.get('Range') * (near ? 1 : c.get('SightRange')), angle = cone.get('Angle') + (360 - cone.get('Angle')) * c.get('SightWide'), all = angle > 359.5, wide = angle * Math.PI / 180
        const points = fan(at, ahead, wide, range, steps)
        return { name: cone.get('Name'), points: all ? points.slice(1) : points }
      })
    },
    brain: () => crawler.own('_arm'), speed: () => ball.props.AssemblyLinearVelocity.Magnitude, drawn: () => controllers[0].own('_balls').entries()[0][1], // the client's TentacleBall
    teleport(at) { const to = floorUnder(v3(at)).plus(new V(0, 5, 0)); ball.props.CFrame = ball.props.CFrame.plus(to.plus(ball.props.CFrame.Position.by(-1))); crawler.own('_align').props.Position = to },
    jobs: () => crawler.own('_arm').own('_tree').own('Root').own('Children').arr.map(branch => branch.own('Children').arr.at(-1).own('Name')), // Hunt's behavior tree: what it may do, in the order it tries
    hunt() {
      const h = crawler.own('_arm')
      if (!h?.own('Director')) return
      const d = h.own('Director'), deck = h.own('Deck'), times = Object.fromEntries(deck.own('Times').entries()), c = h.own('Contact'), s = h.own('Stalk'), of = o => o?.all, known = h.own('Senses').own('Contacts').entries().map(([, o]) => o)[0]
      return {
        job: h.own('Phase'), target: crew.findIndex(p => p.is(h.own('Target'))), look: of(h.own('Look')), config: h.own('Config'), goal: of(h.own('_goal')), going: h.own('_goal') !== undefined && h.own('_result') === undefined && h.own('_order') === undefined, home: of(h.own('Home')), lost: h.own('_lostSince') !== undefined, chasing: !!c,
        sight: known?.own('Sight') || 0, hearing: known?.own('Hearing') || 0, certain: !!known?.own('Certain'), visible: !!known?.own('Visible'), sees: h.own('Senses').own('Contacts').entries().some(([, o]) => o.own('Visible')), cone: known?.own('Cone') || '', lastSeen: of(known?.own('LastSeen')),
        stalk: s && { center: of(s.own('Center')), radius: s.own('Radius'), inner: s.own('Inner'), pass: s.own('Pass'), left: s.own('Left'), cause: s.own('Cause'), spot: s.own('Spot') && { at: of(s.own('Spot').own('Position')), kind: s.own('Spot').own('Kind') }, spots: s.own('Spots').arr.map(p => ({ at: of(p.own('Position')), kind: p.own('Kind') })) },
        suspect: h.own('Suspect')?.props.Name, prying: h.own('_pryUntil') !== undefined, tip: of(R.first(h.own('Feeler').get('Tip')(h.own('Feeler')))), doing: h.own('Doing'), snatch: h.own('Snatch').own('Phase'), haul: h.own('Haul').own('Phase'), ceiling: h.own('Ceiling').own('Phase'), dangling: h.own('Ceiling').own('Dangling'), faking: h.own('Snatch').own('Faking'), dart: of(h.own('_dart')?.own('Goal')), climbing: !!h.own('_climb'),
        stage: d.own('Stage'), wants: d.own('Wants'), force: d.own('Force'), away: of(d.own('Goal')), ambush: d.own('Ambushing'), arrived: d.own('_arrived'), hint: of(d.own('Hint')), quiet: !!ball.attributes.HuntQuiet, scaring: !!ball.attributes.HuntTerror, gentle: R.first(d.get('IsGentle')(d)), watched: d.own('Watched'), terror: (t => ({ phase: t.own('Phase'), goal: of(t.own('Goal')), who: crew.findIndex(p => p.is(t.own('Player'))), shown: times.Show || 0, seen: t.own('Seen'), haunted: times.Haunt || 0, startled: t.own('Startled'), lurked: times.Lurk || 0, sprung: t.own('Sprung'), struck: t.own('Struck'), aloft: t.own('Aloft'), kind: t.own('Kind') }))(d.own('Terror')), scares: d.own('Scares'),
        menace: d.own('Menace').entries()[0]?.[1] || 0, times, habits: Object.fromEntries(['Hide', 'Exit', 'Up'].map(k => [k, R.first(deck.own('Habits').get('Level')(deck.own('Habits'), k))])), unlocked: Object.fromEntries(deck.own('Learned').entries()), counts: Object.fromEntries(deck.own('Counts').entries()), unlock: name => deck.get('Learn')(deck, name), // times: how often it made each move (HuntMoves)
      }
    },
    // What ways are found on, to draw: the same one until something in the way changes. agent (the ball), person: [radius, height] as they ask for it.
    nav: () => navs.get(navOf()), shutNow, routes, agent: [ball.props.Size.X / 2 + config.get('AgentPadding'), ball.props.Size.X + config.get('SurfaceGap')], person: [PERSON.radius, PERSON.height],
    facing: () => about(new V(0, 1), turn).LookVector.all, // the way the player looks
    moving: () => !!heading || going.length > 0,
    lampAt, lampRange: lighting.get('BallRange'), lampDark: lighting.get('DarkColorBlend'), // lampDark: how far a dimmed lamp's own colour goes to LAMP_OFF
    held: () => !!player.props.Character?.all().some(o => o.props.ClassName === 'AlignPosition'),
    track() { // the way it is walking: points, the same list for as long as it is the same way
      const track = crawler.own('_track')
      if (track !== last.track) last = { track, points: track?.get('Samples').arr.map(s => s.get('Position').all) }
      return last.points
    },
    health: () => player.props.Character?.find('Humanoid').props.Health,
    grow, lazy: false, // lazy: its limbs move only when asked to (catchUp), however many steps went by
    catchUp(dt = owed) { if (grown && dt > 0) run.signal('PreRender').Fire(Math.min(dt, 0.1)); owed = 0 },
    step(dt) {
      world.advance(dt)
      live(dt)
      for (const p of crew) p.live(dt)
      crawler.get('Step')(crawler, dt)
      settle(ball, dt)
      for (const part of player.props.Character?.children || []) if (part.children.length) settle(part, dt)
      for (const p of crew) p.settle(dt)
      shards(dt)
      camera.props.CFrame = ball.props.CFrame
      if (grown) this.lazy ? owed += dt : run.signal('PreRender').Fire(dt)
      if (world.faults.length) throw Error(world.faults[0])
    },
  }
}
