// The ball monster, run by the game's own Luau: the server's brain (NavCrawler
// and its behaviors) and the client's limbs (TentacleBall) and cracks, in a
// stand-in for Roblox (roblox.mjs) around the test level.
//
//   const monster = createMonster({ data, sources, behavior, at, player })
//   monster.step(dt)   monster.ball   monster.world   monster.phase()
//   monster.walkTo([x, z])   monster.put([x, y, z])   monster.leave()   where the player goes, is, or isn't
//
// FILES says which of the game's files it needs; sources has their text.
import { createRoblox, V, CF, about } from './roblox.mjs'
import { cast } from './proving_rules.mjs'
import { createNav } from './nav.mjs'

const CLIENT = 'StarterPlayerScripts', SHARED = 'ReplicatedStorage/Shared', CONFIG = `${SHARED}/NavCrawlerConfig.lua`
export const FILES = [
  ...['NavCrawler', 'NavArm', 'NavGrapple', 'NavCage', 'NavCageCrack', 'NavCageBreak', 'NavCageEscape', 'ClimbRoutes'].map(f => `ServerStorage/Components/${f}.lua`),
  ...['NavCrawlerConfig', 'TentacleBallConfig', 'ProbeRoute', 'ArmTiming'].map(f => `${SHARED}/${f}.lua`), 'ReplicatedStorage/Tags.lua',
  ...['VerletChain', 'DistanceField', 'SpatialHash'].map(f => `ReplicatedStorage/Verlet/${f}.lua`),
  ...['TentacleBall', 'LimbLibrary'].map(f => `${CLIENT}/Components/${f}.lua`),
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
const v3 = p => new V(p[0], p[1], p[2])

export function createMonster({ data, sources, behavior, at, player: spot, tuning = {} }) {
  const world = createRoblox({ sources }), { workspace, Instance, place, folder, load, services, players, run } = world

  // ---------------------------------------------------------------- The level
  const level = place(workspace, new Instance('Folder', 'TestArena'))
  place(workspace, new Instance('Part', 'Baseplate', { Size: new V(2048, 16, 2048), CFrame: new CF(new V(0, -8, 0)), Anchored: true }))
  const panes = new Map() // part -> what the level calls it
  for (const p of data.parts) {
    if (!p.solid && p.unseen) continue
    const m = p.turn, part = new Instance(p.shape === 'Wedge' ? 'WedgePart' : 'Part', p.name, {
      Size: v3(p.size), CFrame: new CF(v3(p.at), ...m ? [v3(m), v3(m.slice(3)), v3(m.slice(6))] : []), Shape: p.shape === 'Wedge' ? undefined : { Name: p.shape }, Anchored: true, CanCollide: p.solid, CanQuery: !p.unseen,
    })
    if (p.pane) { part.tags.add('CageWall'); panes.set(part, p); if (p.front) part.attributes.Front = true }
    place(level, part)
  }
  for (const { name, at, size } of data.zones) {
    const zone = new Instance('Part', name, { Size: v3(size), CFrame: new CF(v3(at)), Anchored: true, CanCollide: false, CanQuery: false })
    zone.tags.add(name === 'LungeZone' ? 'CageLungeZone' : name)
    place(level, zone)
  }
  for (const { name, points } of data.routes) {
    const part = new Instance('Part', name, { Size: new V(1, 1, 1), CFrame: new CF(v3(points[0])), Anchored: true, CanCollide: false, CanQuery: false })
    points.forEach((p, k) => {
      const y = v3(p.slice(3)), x = Math.abs(y.X) < 0.9 ? new V(1).Cross(y).Unit : new V(0, 0, 1).Cross(y).Unit
      place(part, new Instance('Attachment', String(k + 1), { World: new CF(v3(p), x, y, x.Cross(y)) }))
    })
    part.tags.add('ClimbRoute')
    place(level, part)
  }
  const solids = data.parts.filter(p => p.solid), ends = data.routes.map(r => [r.points[0].slice(0, 3), r.points.at(-1).slice(0, 3)])
  const low = [0, 2].map(k => Math.min(...solids.map(p => p.at[k] - p.size[k] / 2)) - 24), high = [0, 2].map(k => Math.max(...solids.map(p => p.at[k] + p.size[k] / 2)) + 24)
  const ground = { shape: 'Block', at: [0, -8, 0], size: [2048, 16, 2048] }, broken = []
  const navs = data.navs ||= new Map() // kept for the next monster in the same level
  world.path = (agent, from, to) => {
    const key = broken.map(p => p.name).join()
    if (!navs.has(key)) navs.set(key, createNav([ground, ...solids.filter(p => !broken.includes(p))], ends, [...low, ...high]))
    const way = navs.get(key)({ radius: agent.get('AgentRadius'), height: agent.get('AgentHeight'), spacing: agent.get('WaypointSpacing'), cost: agent.get('Costs').entries()[0][1] }, from.all, to.all)
    const label = agent.get('Costs').entries()[0][0]
    return way?.map(({ p, link }) => ({ Position: v3(p), Label: link ? label : '' }))
  }
  if (behavior) load(CONFIG).set('Behavior', behavior)
  for (const [key, value] of Object.entries(tuning)) load(CONFIG).set(key, value)
  const config = load(CONFIG)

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
  let heading, dead = 0, feet, turn = 0
  function dress() {
    const body = new Instance('Model', 'Player'), root = about(new V(0, 1), turn).plus(feet)
    place(body, new Instance('Humanoid', 'Humanoid', { Health: 100, MaxHealth: 100, RigType: { Name: 'R15', kind: 'EnumItem' } }))
    for (const [name, size, middle] of BODY) {
      const part = place(body, new Instance('MeshPart', name, { Size: v3(size), CFrame: root.times(new CF(v3(middle))), CanCollide: false, Color: /Arm|Hand|Head/.test(name) ? SKIN : /Leg|Foot|Lower/.test(name) ? TROUSERS : SHIRT, AssemblyMass: 12 }))
      part.middle = v3(middle)
    }
    player.props.Character = place(workspace, body)
  }
  const join = at => { feet = v3(at); spot = at; players.push(player); dress() }
  if (spot) join(spot)
  const floorUnder = (p, step = 2.5) => { const y = p.Y + step, found = cast(solids, [p.X, y, p.Z], [0, -60, 0]); return new V(p.X, found ? Math.max(0, y - found.t * 60) : 0, p.Z) }
  function live(dt) {
    const body = player.props.Character
    if (!feet || !body) return
    const human = body.find('Humanoid').props, held = body.all().some(o => o.props.ClassName === 'AlignPosition')
    if (human.Health > 0 && (!body.find('Head') || !body.find('UpperTorso'))) { human.Health = 0; dead = RESPAWN }
    if (human.Health <= 0) {
      if ((dead -= dt) <= 0) { body.Destroy(); feet = spot && v3(spot); heading = undefined; dress() }
      return
    }
    const from = feet
    if (heading && !held) {
      const way = heading.plus(feet.by(-1)), far = Math.hypot(way.X, way.Z)
      if (far < 0.3) heading = undefined
      else {
        const go = new V(way.X / far, 0, way.Z / far).by(Math.min(far, WALK * dt)), chest = feet.plus(new V(0, 3, 0))
        turn = Math.atan2(-way.X, -way.Z)
        if (cast(solids, chest.all, go.by(1 + 1.2 / go.Magnitude).all)) heading = undefined; else feet = floorUnder(feet.plus(go))
      }
    }
    const root = about(new V(0, 1), turn).plus(feet), speed = feet.plus(from.by(-1)).by(1 / dt)
    for (const part of body.children) if (part.middle) { part.props.CFrame = root.times(new CF(part.middle)); part.props.AssemblyLinearVelocity = speed; part.shape = undefined }
  }

  // ---------------------------------------------------------------- Running it
  ball.tags.add('TentacleBall')
  place(workspace, ball)
  const crawler = load('ServerStorage/Components/NavCrawler.lua').get('new')(ball)
  const controllers = FILES.filter(f => f.includes('ClientControllers')).map(load)
  for (const c of controllers) c.get('KnitInit')(c)
  for (const c of controllers) c.get('KnitStart')(c)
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
  function shards(dt) {
    for (const shard of level.find('CageShards')?.children || []) {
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
    limbs: () => workspace.find('TentacleBallVisuals').children, cracks: () => workspace.find('GlassCracks').children, shards: () => level.find('CageShards')?.children || [], glass: () => [...panes].filter(([part]) => part.props.Parent).map(([, p]) => p),
    body: () => feet && player.props.Character ? player.props.Character.children.filter(p => p.part && p.props.Name !== 'HumanoidRootPart') : [],
    // What it is doing: the innermost of a sequence's behaviors says.
    phase() {
      let doing = crawler.own('_arm')
      for (let next = doing; next; next = doing.own('_crack') || doing.own('_break')) doing = next
      return ball.attributes.CageEscape || doing?.own('Phase') || ball.attributes.Behavior
    },
    walkTo: ([x, z]) => { heading = new V(x, 0, z) },
    put(at, facing) { if (!feet) join(at); feet = v3(at); heading = undefined; if (facing !== undefined) turn = facing },
    leave() { if (!feet) return; players.length = 0; player.props.Character?.Destroy(); player.props.Character = feet = heading = undefined },
    held: () => !!player.props.Character?.all().some(o => o.props.ClassName === 'AlignPosition'),
    track() { // the way it is walking: points, the same list for as long as it is the same way
      const track = crawler.own('_track')
      if (track !== last.track) last = { track, points: track?.get('Samples').arr.map(s => s.get('Position').all) }
      return last.points
    },
    health: () => player.props.Character?.find('Humanoid').props.Health,
    step(dt) {
      world.advance(dt)
      live(dt)
      crawler.get('Step')(crawler, dt)
      settle(ball, dt)
      for (const part of player.props.Character?.children || []) if (part.children.length) settle(part, dt)
      shards(dt)
      camera.props.CFrame = ball.props.CFrame
      run.signal('PreRender').Fire(dt)
      if (world.faults.length) throw Error(world.faults[0])
    },
  }
}
