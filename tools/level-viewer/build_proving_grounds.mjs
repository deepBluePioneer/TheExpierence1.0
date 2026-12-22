/* Builds proving_grounds.json, the ball monster's test level, from the game's own code:

       node build_proving_grounds.mjs

   Runs src/ServerStorage/ProvingGroundsArena's steps in order, and the climb
   route builder they use, with luau.mjs and roblox.mjs. The game's files are only read.
   Run it again when those files or NavCrawlerConfig change. */
import fs from 'node:fs'
import path from 'node:path'
import { createRoblox, V, CF } from './roblox.mjs'
import { Table } from './luau.mjs'
const SRC = path.join(import.meta.dirname, '../../src'), STEPS = 'ServerStorage/ProvingGroundsArena'
const steps = fs.readdirSync(path.join(SRC, STEPS)).filter(f => /^Step\d+\.lua$/.test(f)).sort().map(f => `${STEPS}/${f}`)
const files = [...steps, 'ServerStorage/Components/SurfaceRouteBuilder.lua', 'ReplicatedStorage/Tags.lua', 'ReplicatedStorage/Shared/NavCrawlerConfig.lua']
const { workspace, Instance, load, place, shapeOf } = createRoblox({ sources: Object.fromEntries(files.map(f => [f, fs.readFileSync(path.join(SRC, f), 'utf8')])) })
place(workspace, new Instance('Part', 'Baseplate', { Size: new V(2048, 16, 2048), CFrame: new CF(new V(0, -8, 0)), Anchored: true }))
place(workspace, new Instance('Part', 'SpawnLocation', { Size: new V(12, 1, 12), Anchored: true }))

// ---------------------------------------------------------------- Build it, and write it down
for (const step of steps) console.log(`${path.basename(step)}: ${String(load(step)()).split('\n').join('\n    ')}`)
const arena = workspace.find('TestArena')
const short = v => Math.round(v * 1000) / 1000 + 0, spot = v => v.all.map(short)
const labelsOf = part => part.children.filter(c => c.props.ClassName === 'SurfaceGui').map(gui => {
  const all = gui.all(), back = all.find(c => c.props.ClassName === 'Frame')
  return { face: gui.props.Face.Name, back: back?.props.BackgroundColor3, texts: all.filter(c => c.props.ClassName === 'TextLabel').map(({ props: t }) => ({ text: t.Text, color: t.TextColor3, at: t.Position || [0, 0], size: t.Size, left: t.TextXAlignment?.Name === 'Left' || undefined })) }
})
const routes = [], stations = [], parts = [], zones = []
for (const o of arena.all()) {
  const { Name, CFrame: at, Size, Color, Material, Transparency, CanCollide } = o.props
  if (o.tags.has('ClimbRoute')) {
    const points = o.children.filter(c => c.props.ClassName === 'Attachment').map(c => c.props.World)
    routes.push({ name: Name, made: o.attributes.Generated ? 'builder' : 'hand', points: points.map(p => [...spot(p.Position), ...spot(p.UpVector)]) })
    continue
  }
  if (!o.part || o.under(arena.find('ClimbRoutes'))) continue
  const group = o.GetFullName().split('.')[2]
  if (o.tags.has('MonsterSpawn')) {
    const said = o.props.Parent.find('Sign')?.all().find(c => c.props.ClassName === 'TextLabel')
    stations.push({ name: o.attributes.Station, order: o.attributes.Order, group, at: spot(at.Position), about: said?.props.Text.split('\n')[1] })
  }
  if (Transparency >= 1) {
    if (/Zone$/.test(Name)) zones.push({ name: Name, at: spot(at.Position), size: spot(Size) })
    continue
  }
  const labels = labelsOf(o), { shape, turn } = shapeOf(o)
  parts.push({
    name: Name, group, room: /LabRoom/.test(o.GetFullName()) || undefined, shape,
    at: spot(at.Position), size: spot(Size), turn: turn?.map(short),
    color: Color, material: Material.Name, clear: Transparency || undefined, solid: CanCollide, unseen: o.props.CanQuery === false || undefined, light: o.tags.has('LabLight') || undefined, front: o.attributes.Front, pane: o.tags.has('CageWall') || undefined,
    labels: labels.length ? labels : undefined,
  })
}
stations.sort((a, b) => a.order - b.order)
const config = Object.fromEntries(load('ReplicatedStorage/Shared/NavCrawlerConfig.lua').entries().filter(([, v]) => !(v instanceof Table)))
const player = spot(workspace.find('SpawnLocation').props.CFrame.Position)
const rows = (name, all) => `"${name}": [\n${all.map(v => JSON.stringify(v)).join(',\n')}\n]`
fs.writeFileSync(path.join(import.meta.dirname, 'proving_grounds.json'), `{\n"config": ${JSON.stringify(config)},\n"player": ${JSON.stringify(player)},\n${rows('stations', stations)},\n${rows('zones', zones)},\n${rows('parts', parts)},\n${rows('routes', routes)}\n}\n`)
console.log(`\nproving_grounds.json: ${parts.length} parts, ${stations.length} stations, ${routes.length} climb routes`)
