// As much of Roblox as the ball monster and its test level need: vectors,
// places, parts and tags, rays and overlaps, services, and stand-ins for the
// packages (Trove, Promise, Knit...). Each createRoblox() is a world of its own.
//
//   const world = createRoblox({ sources: { 'ServerStorage/Components/NavCrawler.lua': text, ... } })
//   world.load(file)     runs a module (once) and gives what it returns
//   world.advance(dt)    moves its clock on, and runs what was waiting for it
import { hit, away, closest } from './proving_rules.mjs'
import { compile, Table, table, R, LIBRARIES, text } from './luau.mjs'

// ---------------------------------------------------------------- Vectors and places
export class V {
  constructor(X = 0, Y = 0, Z = 0) { this.X = X; this.Y = Y; this.Z = Z }
  get all() { return [this.X, this.Y, this.Z] }
  get Magnitude() { return Math.sqrt(this.X * this.X + this.Y * this.Y + this.Z * this.Z) }
  get Unit() { return this.by(1 / this.Magnitude) }
  plus(o) { return new V(this.X + o.X, this.Y + o.Y, this.Z + o.Z) }
  by(n) { return new V(this.X * n, this.Y * n, this.Z * n) }
  times(o) { return new V(this.X * o.X, this.Y * o.Y, this.Z * o.Z) }
  Dot(o) { return this.X * o.X + this.Y * o.Y + this.Z * o.Z }
  Cross(o) { return new V(this.Y * o.Z - this.Z * o.Y, this.Z * o.X - this.X * o.Z, this.X * o.Y - this.Y * o.X) }
  Lerp(o, t) { return new V(this.X + (o.X - this.X) * t, this.Y + (o.Y - this.Y) * t, this.Z + (o.Z - this.Z) * t) }
  same(o) { return o instanceof V && this.X === o.X && this.Y === o.Y && this.Z === o.Z }
  said() { return this.all.join(', ') }
}
V.prototype.kind = 'Vector3'
const [O, AX, AY, AZ] = [new V(), new V(1), new V(0, 1), new V(0, 0, 1)]
export class CF { // a place, and the ways its x, y and z point
  constructor(p, x = AX, y = AY, z = AZ) { this.Position = p; this.x = x; this.y = y; this.z = z }
  get X() { return this.Position.X }
  get Y() { return this.Position.Y }
  get Z() { return this.Position.Z }
  get RightVector() { return this.x }
  get UpVector() { return this.y }
  get LookVector() { return this.z.by(-1) }
  get ZVector() { return this.z }
  get Rotation() { return new CF(O, this.x, this.y, this.z) }
  VectorToWorldSpace({ X, Y, Z }) {
    const { x, y, z } = this
    return new V(x.X * X + y.X * Y + z.X * Z, x.Y * X + y.Y * Y + z.Y * Z, x.Z * X + y.Z * Y + z.Z * Z)
  }
  PointToWorldSpace(v) { return this.VectorToWorldSpace(v).plus(this.Position) }
  VectorToObjectSpace(v) { return new V(this.x.Dot(v), this.y.Dot(v), this.z.Dot(v)) }
  PointToObjectSpace(v) { return this.VectorToObjectSpace(v.plus(this.Position.by(-1))) }
  Inverse() { const { x, y, z } = this; return new CF(this.PointToObjectSpace(O), new V(x.X, y.X, z.X), new V(x.Y, y.Y, z.Y), new V(x.Z, y.Z, z.Z)) }
  ToObjectSpace(o) { return this.Inverse().times(o) }
  times(o) { return o instanceof V ? this.PointToWorldSpace(o) : new CF(this.PointToWorldSpace(o.Position), this.VectorToWorldSpace(o.x), this.VectorToWorldSpace(o.y), this.VectorToWorldSpace(o.z)) }
  plus(v) { return new CF(this.Position.plus(v), this.x, this.y, this.z) }
}
CF.prototype.kind = 'CFrame'
export const angles = (x, y, z) => {
  const [cx, sx, cy, sy, cz, sz] = [Math.cos(x), Math.sin(x), Math.cos(y), Math.sin(y), Math.cos(z), Math.sin(z)]
  return new CF(O, AX, new V(0, cx, sx), new V(0, -sx, cx)).times(new CF(O, new V(cy, 0, -sy), AY, new V(sy, 0, cy))).times(new CF(O, new V(cz, sz), new V(-sz, cz)))
}
export const about = ({ X, Y, Z }, turn) => {
  const c = Math.cos(turn), s = Math.sin(turn), t = 1 - c
  return new CF(O, new V(t * X * X + c, t * X * Y + s * Z, t * X * Z - s * Y), new V(t * X * Y - s * Z, t * Y * Y + c, t * Y * Z + s * X), new V(t * X * Z + s * Y, t * Y * Z - s * X, t * Z * Z + c))
}
export const lookAt = (from, to, up = AY) => {
  const z = from.plus(to.by(-1)).Unit, side = up.Cross(z), wide = side.Magnitude
  const x = wide < 0.0142 * up.Magnitude ? AX : side.by(1 / wide) // straight along up: any way round
  return new CF(from, x, z.Cross(x), z)
}
class Color extends Array { get same() { return o => o instanceof Color && o.every((v, k) => v === this[k]) } }
Color.prototype.kind = 'Color3'
const color = (...all) => Color.from(all)

class Random {
  constructor(seed) { this.seed = seed } // not Roblox's own numbers: a seed gives the same ones each time, but others than in the game
  next() {
    if (this.seed === undefined) return Math.random()
    let t = this.seed = this.seed + 0x6D2B79F5 | 0
    t = Math.imul(t ^ t >>> 15, t | 1)
    t ^= t + Math.imul(t ^ t >>> 7, t | 61)
    return ((t ^ t >>> 14) >>> 0) / 4294967296
  }
  NextNumber(least = 0, most = 1) { return least + this.next() * (most - least) }
  NextInteger(least, most) { return least + Math.floor(this.next() * (most - least + 1)) }
  NextUnitVector() { const y = this.next() * 2 - 1, turn = this.next() * 2 * Math.PI, r = Math.sqrt(1 - y * y); return new V(Math.cos(turn) * r, y, Math.sin(turn) * r) }
}

export class Signal {
  all = new Set()
  Connect(f) { this.all.add(f); return { Disconnect: () => this.all.delete(f) } }
  Fire(...args) { for (const f of [...this.all]) f(...args) }
}

const enums = new Map()
const enumOf = name => { if (!enums.has(name)) enums.set(name, { Name: name, kind: 'EnumItem', said: () => name }); return enums.get(name) }
export const Enum = new Proxy({}, { get: (_, kind) => new Proxy({}, { get: (_, name) => name === 'read' || name[0] === '$' ? undefined : enumOf(name) }) })

// ---------------------------------------------------------------- A world
const PART = { Transparency: 0, CanCollide: true, MaterialVariant: '', Anchored: false, Size: new V(4, 1.2, 2), CFrame: new CF(O), AssemblyLinearVelocity: O, AssemblyAngularVelocity: O, AssemblyMass: 1 }
const PARTS = new Set(['Part', 'WedgePart', 'MeshPart'])
const PLACES = new Set(['CFrame', 'Size', 'Shape', 'Position'])
const BLOCK = 8 // studs: parts are looked up by the blocks they reach

export function createRoblox({ sources = {}, seed } = {}) {
  let changes = 0, tagged = 0 // to anything rays meet, and to who has which tag
  const world = { time: 0, faults: [] }

  class Instance {
    children = []
    attributes = {}
    tags = new Set()
    signals = undefined
    constructor(kind, name = kind, props = {}) {
      this.part = PARTS.has(kind)
      this.props = { ClassName: kind, Name: name, ...this.part ? PART : {}, ...props }
    }
    all() { return this.children.flatMap(c => [c, ...c.all()]) }
    find(name) { return this.children.find(c => c.props.Name === name) }
    under(o) { for (let p = this.props.Parent; p; p = p.props.Parent) if (p === o) return true; return false }
    read(key) {
      const v = this.props[key]
      if (v !== undefined) return v
      if (key === 'Position' && this.part) return this.props.CFrame.Position
      if (key === 'WorldPosition') return this.read('WorldCFrame').Position
      if (key === 'WorldCFrame') return this.props.World || this.props.Parent.props.CFrame
      return SIGNALS.has(key) ? this.signal(key) : this.find(key)
    }
    write(key, value) {
      const { props } = this, old = props[key]
      if (key === 'Position' && this.part) { key = 'CFrame'; value = new CF(value, props.CFrame.x, props.CFrame.y, props.CFrame.z) }
      if (key === 'Parent') return this.move(value)
      const met = props.CanCollide || props.CanQuery !== false
      props[key === 'WorldCFrame' ? 'World' : key] = value
      if (!this.part) return
      if (PLACES.has(key)) this.shape = undefined
      if ((key === 'CanCollide' || key === 'CanQuery' || key === 'Anchored' ? old !== value : PLACES.has(key) && met && props.Anchored) && this.under(workspace)) changes++
    }
    move(to) {
      const from = this.props.Parent, all = this.children.length ? [this, ...this.all()] : [this], was = this.under(game), out = workspace.signals && this.under(workspace)
      if (out) for (const o of all) workspace.signal('DescendantRemoving').Fire(o)
      if (from) from.children.splice(from.children.indexOf(this), 1)
      this.props.Parent = to
      if (to) to.children.push(this)
      const is = this.under(game)
      if (all.some(o => o.tags.size)) tagged++
      if (all.some(o => o.part && (o.props.CanCollide || o.props.CanQuery !== false))) changes++
      for (const o of all) for (const tag of o.tags) if (was !== is) tagSignal(is ? 'added' : 'removed', tag).Fire(o)
      if (workspace.signals && this.under(workspace)) for (const o of all) workspace.signal('DescendantAdded').Fire(o)
    }
    signal(name) { this.signals ||= {}; return this.signals[name] ||= new Signal() }
    FindFirstChild(name, deep) { return deep ? this.all().find(c => c.props.Name === name) : this.find(name) }
    FindFirstChildOfClass(kind) { return this.children.find(c => c.props.ClassName === kind) }
    FindFirstAncestor(name) { for (let p = this.props.Parent; p; p = p.props.Parent) if (p.props.Name === name) return p }
    FindFirstAncestorOfClass(kind) { for (let p = this.props.Parent; p; p = p.props.Parent) if (p.props.ClassName === kind) return p }
    GetChildren() { return table([...this.children]) }
    GetDescendants() { return table(this.all()) }
    IsA(kind) { const own = this.props.ClassName; return own === kind || (kind === 'BasePart' ? this.part : kind === 'Light' && /Light$/.test(own)) }
    IsDescendantOf(o) { return this.under(o) }
    GetFullName() { return this.props.Parent && this.props.Parent !== game ? `${this.props.Parent.GetFullName()}.${this.props.Name}` : this.props.Name }
    Destroy() { this.move(undefined) }
    ClearAllChildren() { for (const c of [...this.children]) c.Destroy() }
    AddTag(tag) { if (!this.tags.has(tag)) { this.tags.add(tag); tagged++; if (this.under(game)) tagSignal('added', tag).Fire(this) } }
    HasTag(tag) { return this.tags.has(tag) }
    GetTags() { return table([...this.tags]) }
    SetAttribute(name, value) {
      const old = this.attributes[name]
      if (old === value) return
      if (value === undefined) delete this.attributes[name]; else this.attributes[name] = value
      this.signals?.AttributeChanged?.Fire(name)
      this.signals?.[`@${name}`]?.Fire()
    }
    GetAttribute(name) { return this.attributes[name] }
    GetAttributeChangedSignal(name) { return this.signal(`@${name}`) }
    CanSetNetworkOwnership() { return false }
    GetClosestPointOnSurface(at) { return new V(...closest(shapeOf(this), at.all)) }
    SetNetworkOwner() {}
    said() { return this.props.Name }
    Clone() {
      const made = new Instance(this.props.ClassName)
      Object.assign(made.props, this.props, { Parent: undefined })
      Object.assign(made.attributes, this.attributes)
      for (const t of this.tags) made.tags.add(t)
      for (const c of this.children) c.Clone().write('Parent', made)
      return made
    }
  }
  Instance.prototype.kind = 'Instance'
  const SIGNALS = new Set(['AttributeChanged', 'DescendantAdded', 'DescendantRemoving', 'ChildAdded', 'ChildRemoved', 'PreRender', 'RenderStepped', 'Heartbeat', 'Changed'])

  // ---------------------------------------------------------------- Rays and overlaps
  // A part as the rules have it, and how far it reaches from its middle.
  const shapeOf = part => {
    if (part.shape) return part.shape
    const { CFrame: at, Size, Shape, ClassName } = part.props, turned = Math.min(at.x.X, at.y.Y, at.z.Z) < 0.99999
    return part.shape = {
      at: at.Position.all, size: Size.all, turn: turned ? [at.x, at.y, at.z].flatMap(v => v.all) : undefined, shape: ClassName === 'WedgePart' ? 'Wedge' : Shape?.Name || 'Block',
      far: ['X', 'Y', 'Z'].map(k => (Math.abs(at.x[k]) * Size.X + Math.abs(at.y[k]) * Size.Y + Math.abs(at.z[k]) * Size.Z) / 2),
    }
  }
  // Everything rays could meet, by the blocks it reaches; what isn't anchored moves, so it is looked at every time.
  let index
  const blockOf = (x, y, z) => ((x + 512) * 1024 + (y + 512)) * 1024 + (z + 512)
  const blocks = (low, high, visit) => {
    const at = v => Math.max(-500, Math.min(500, Math.floor(v / BLOCK))), x1 = at(high[0]), y0 = at(low[1]), y1 = at(high[1]), z0 = at(low[2]), z1 = at(high[2])
    for (let x = at(low[0]); x <= x1; x++) for (let y = y0; y <= y1; y++) for (let z = z0; z <= z1; z++) visit(blockOf(x, y, z))
  }
  function indexed() {
    if (index?.changes === changes) return index
    index = { changes, near: new Map(), loose: [], big: [] }
    workspace.all().forEach((part, n) => {
      if (!part.part || !part.props.CanCollide && part.props.CanQuery === false) return
      part.order = n
      const { at, far } = shapeOf(part)
      if (!part.props.Anchored) index.loose.push(part)
      else if (Math.max(...far) > 200) index.big.push(part)
      else blocks(at.map((v, k) => v - far[k]), at.map((v, k) => v + far[k]), key => { const all = index.near.get(key); if (all) all.push(part); else index.near.set(key, [part]) })
    })
    return index
  }
  let look = 0
  function candidates(low, high, params, from, way) { // from, way: a ray's, to look only in the blocks it crosses
    const { near, loose, big } = indexed(), found = [], solid = params?.get('RespectCanCollide'), list = params?.get('FilterDescendantsInstances'), only = params?.get('FilterType')?.Name === 'Include'
    if (list && list.setAt !== list.version) { list.inside = new Set(list.arr); list.setAt = list.version }
    const listed = part => { for (let p = part; p; p = p.props.Parent) if (list.inside.has(p)) return true; return false }
    const visit = part => {
      if (part.look === look) return
      part.look = look
      const { props } = part
      if (solid ? !props.CanCollide : props.CanQuery === false) return
      if (!part.shape) { // it moved: no need to work out its shape when it is far off
        const { X, Y, Z } = props.CFrame.Position, s = props.Size, r = (s.X + s.Y + s.Z) / 2
        if (X + r < low[0] || X - r > high[0] || Y + r < low[1] || Y - r > high[1] || Z + r < low[2] || Z - r > high[2]) return
      }
      const { at, far } = shapeOf(part)
      for (let k = 0; k < 3; k++) if (at[k] + far[k] < low[k] || at[k] - far[k] > high[k]) return
      if (list && listed(part) !== only) return
      found.push(part)
    }
    look++
    big.forEach(visit)
    loose.forEach(visit)
    const visitAll = key => { const all = near.get(key); if (all) for (const part of all) visit(part) }
    if (!from || Math.abs(way[0]) < BLOCK && Math.abs(way[2]) < BLOCK) blocks(low, high, visitAll)
    else { // slice by slice along the longer way
      const k = Math.abs(way[0]) > Math.abs(way[2]) ? 0 : 2, a = [...low], b = [...high]
      for (let x = Math.floor(low[k] / BLOCK), last = Math.floor(high[k] / BLOCK); x <= last; x++) {
        const s = Math.max(0, Math.min(1, (x * BLOCK - from[k]) / way[k])), t = Math.max(0, Math.min(1, ((x + 1) * BLOCK - from[k]) / way[k]))
        for (let n = 0; n < 3; n++) if (n === k) a[n] = b[n] = (x + 0.5) * BLOCK; else { const p = from[n] + way[n] * s, q = from[n] + way[n] * t; a[n] = Math.min(p, q) - 0.01; b[n] = Math.max(p, q) + 0.01 }
        blocks(a, b, visitAll)
      }
    }
    return found
  }
  class Workspace extends Instance {
    Raycast(o, d, params) {
      let best
      const from = o.all, way = d.all, to = from.map((v, k) => v + way[k])
      for (const part of candidates(from.map((v, k) => Math.min(v, to[k])), from.map((v, k) => Math.max(v, to[k])), params, from, way)) {
        const found = hit(shapeOf(part), from, way)
        if (found && (!best || found.t < best.t || found.t === best.t && part.order < best.part.order)) best = { ...found, part }
      }
      return best && { Position: o.plus(d.by(best.t)), Normal: new V(...best.n), Distance: d.Magnitude * best.t, Instance: best.part }
    }
    GetPartBoundsInRadius(at, radius, params) {
      return table(candidates(at.all.map(v => v - radius), at.all.map(v => v + radius), params).filter(p => away(shapeOf(p), at.all) <= radius).sort((a, b) => a.order - b.order))
    }
    GetPartBoundsInBox({ Position: at }, size, params) {
      const low = at.all.map((v, k) => v - size.all[k] / 2), high = at.all.map((v, k) => v + size.all[k] / 2)
      return table(candidates(low, high, params).filter(p => { const { at, far } = shapeOf(p); return far.every((h, k) => at[k] + h > low[k] && at[k] - h < high[k]) }).sort((a, b) => a.order - b.order))
    }
    GetServerTimeNow() { return world.time }
    BulkMoveTo(parts, places) { parts.arr.forEach((p, n) => { p.props.CFrame = places.arr[n]; p.shape = undefined }) }
  }

  // ---------------------------------------------------------------- Services
  const game = new Instance('DataModel', 'game'), workspace = new Workspace('Workspace')
  const place = (parent, child) => { child.write('Parent', parent); return child }
  place(game, workspace)
  workspace.props.Gravity = 196.2
  const folder = names => names.split('.').reduce((at, name) => at.find(name) || place(at, new Instance('Folder', name)), game)
  const run = new Instance('RunService')
  for (const name of ['MaterialService', 'Lighting', 'ReplicatedStorage', 'ServerStorage']) folder(name)
  const tags = new Map(), tagSignals = new Map()
  const tagSignal = (when, tag) => { const key = `${when} ${tag}`; if (!tagSignals.has(key)) tagSignals.set(key, new Signal()); return tagSignals.get(key) }
  const taggedWith = tag => {
    let kept = tags.get(tag)
    if (kept?.tagged !== tagged) tags.set(tag, kept = { tagged, all: game.all().filter(o => o.tags.has(tag)) })
    return kept.all
  }
  const players = []
  const services = {
    RunService: run,
    CollectionService: { GetTagged: tag => table([...taggedWith(tag)]), GetInstanceAddedSignal: tag => tagSignal('added', tag), GetInstanceRemovedSignal: tag => tagSignal('removed', tag) },
    ChangeHistoryService: { TryBeginRecording: () => undefined },
    HttpService: { GenerateGUID: () => `id${Math.random()}` },
    Players: { GetPlayers: () => table([...players]), GetPlayerByUserId: id => players.find(p => p.props.UserId === id), get LocalPlayer() { return players[0] || new Instance('Player') } },
    PathfindingService: { CreatePath: agent => ({ // world.path does the work
      ComputeAsync(from, to) { const found = world.path?.(agent, from, to); this.found = found; this.Status = enumOf(found ? 'Success' : 'NoPath') },
      GetWaypoints() { return table(this.found) },
    }) },
    GeometryService: {}, // the monster's world adds what breaks glass
  }
  game.GetService = name => services[name] || game.find(name)

  // ---------------------------------------------------------------- Packages, as stand-ins that work at once
  const waiting = []
  const later = (wait, f) => { const item = { at: world.time + wait, f }; waiting.push(item); return item }
  const fault = e => { if (!e?.told && e instanceof Error) { world.faults.push(e.message); console.error(e) } return e?.why ?? e }
  class Promise {
    constructor(work) {
      this.state = 'waiting'
      this.next = []
      const settle = state => (...values) => this.settle(state, values)
      try { work(settle('done'), settle('failed'), () => {}) } catch (e) { this.settle('failed', [fault(e)]) }
    }
    settle(state, values) {
      if (this.state !== 'waiting') return
      if (values[0] instanceof Promise) return void values[0].then(v => this.settle('done', v), v => this.settle('failed', v))
      Object.assign(this, { state, values })
      for (const f of this.next.splice(0)) f()
    }
    then(done, failed) { const go = () => this.state === 'done' ? done(this.values) : this.state === 'failed' && failed(this.values); if (this.state === 'waiting') this.next.push(go); else go() }
    andThen(done, failed) {
      return new Promise((resolve, reject) => {
        const by = f => values => { try { resolve(...R.all(f(...values))) } catch (e) { reject(fault(e)) } }
        this.then(done ? by(done) : v => resolve(...v), failed ? by(failed) : v => reject(...v))
      })
    }
    catch(failed) { return this.andThen(undefined, failed) }
    finally(f) { return this.andThen((...v) => { f(); return R.many(v) }, (...v) => { f(); throw Object.assign(Error(), { told: true, why: v[0] }) }) }
    cancel() { this.state = 'off'; this.next = [] }
  }
  const PromisePackage = {
    new: work => new Promise(work), resolve: (...v) => new Promise(done => done(...v)), reject: (...v) => new Promise((_, no) => no(...v)),
    delay: wait => new Promise(done => later(wait, () => done(wait))),
  }
  class Trove {
    all = []
    Add(o, way) { this.all.push([o, way]); return o }
    Construct(kind, ...all) { return this.Add((typeof kind === 'function' ? kind : R.get(kind, 'new'))(...all)) }
    Extend() { return this.Add(new Trove()) }
    Connect(signal, f) { return this.Add(signal.Connect(f)) }
    AddPromise(p) { return this.Add(p) }
    Clean() {
      for (const [o, way] of this.all.splice(0).reverse()) {
        if (typeof o === 'function') { o(); continue }
        const name = way || ['Destroy', 'Disconnect', 'cancel', 'destroy'].find(n => o instanceof Table ? o.get(n) : typeof o[n] === 'function')
        if (name) R.method(o, name)
      }
    }
    Destroy() { this.Clean() }
  }
  class Zone { // ZoneRoot's: who is in a part
    constructor(part) { Object.assign(this, { part, localPlayerEntered: new Signal(), localPlayerExited: new Signal() }) }
    findPoint(at) { return away(shapeOf(this.part), at.all) === 0 }
    getPlayers() { return table(players.filter(p => { const root = p.props.Character?.find('HumanoidRootPart'); return root && this.findPoint(root.props.CFrame.Position) })) }
    findLocalPlayer() { return this.getPlayers().length > 0 }
    destroy() {}
  }
  class PartCache {
    free = []
    constructor(template, _, folder) { Object.assign(this, { template, folder }) }
    GetPart() { return this.free.pop() || place(this.folder, this.template.Clone()) }
    ReturnPart(part) { part.props.CFrame = AWAY; this.free.push(part) }
    Dispose() {}
  }
  const AWAY = new CF(new V(0, -10000, 0))
  const quiet = new Proxy(() => undefined, { get: (_, key) => key === 'read' || typeof key === 'symbol' ? undefined : () => undefined }) // sounds and debug windows: nothing happens
  const packages = {
    promise: PromisePackage, Trove: { new: () => new Trove() }, Signal: { new: () => new Signal() }, Zone: { new: part => new Zone(part) },
    timer: { new: () => ({ Tick: new Signal(), StartNow() {}, Destroy() {} }) }, partcache: { new: (...all) => new PartCache(...all) },
    Knit: { CreateController: t => t, CreateService: t => t, GetController: () => quiet, GetService: () => quiet }, iris: quiet, imgizmo: quiet, IrisBind: quiet,
  }
  for (const name of Object.keys(packages)) place(folder(name === 'Zone' ? 'ReplicatedStorage.CustomPackages.ZoneRoot' : name === 'IrisBind' ? 'ReplicatedStorage.Source.Shared' : 'ReplicatedStorage.Packages'), new Instance('ModuleScript', name, { Package: name }))
  // The game's files stand where Rojo puts them.
  const scripts = {}
  for (const file of Object.keys(sources)) {
    const [top, ...rest] = file.replace(/\.lua$/, '').split('/'), name = rest.pop()
    const at = folder([top === 'StarterPlayerScripts' ? 'StarterPlayer.StarterPlayerScripts' : top, 'Source', ...rest].join('.'))
    if (!at.find(name)) scripts[file] = place(at, new Instance('ModuleScript', name, { File: file }))
  }

  const loaded = new Map()
  const load = file => {
    if (!loaded.has(file)) {
      if (!(file in sources)) throw Error(`no ${file}`)
      loaded.set(file, R.first(compiled(sources[file], file)(R, G, scripts[file])))
    }
    return loaded.get(file)
  }
  const plain = name => ({ new: (...all) => ({ kind: name, all }) }) // kept, and not looked into
  const params = kind => ({ new: () => { const made = table([], [['FilterDescendantsInstances', table()], ['FilterType', enumOf('Exclude')]]); made.kind = kind; return made } })
  const G = {
    ...LIBRARIES, game, workspace, Enum,
    Vector3: { new: (x, y, z) => new V(x, y, z), xAxis: AX, yAxis: AY, zAxis: AZ, zero: O, one: new V(1, 1, 1) },
    CFrame: { new: (x, y, z) => x === undefined ? new CF(O) : x instanceof V ? y ? lookAt(x, y) : new CF(x) : new CF(new V(x, y, z)), identity: new CF(O), Angles: angles, fromOrientation: (x, y, z) => angles(0, y, 0).times(angles(x, 0, 0)).times(angles(0, 0, z)), lookAt, fromAxisAngle: (axis, turn) => about(axis.Unit, turn), fromMatrix: (p, x, y, z) => new CF(p, x, y, z || x.Cross(y).Unit) },
    Color3: { new: (r = 0, g = 0, b = 0) => color(...[r, g, b].map(v => Math.round(v * 255))), fromRGB: color, fromHex: hex => color(...[1, 3, 5].map(k => parseInt(hex.slice(k, k + 2), 16))) },
    UDim2: { fromScale: (x, y) => [x, y], fromOffset: () => undefined },
    Random: { new: seed_ => new Random(seed_ ?? (seed === undefined ? undefined : seed++)) },
    Instance: { new: kind => new Instance(kind) }, RaycastParams: params('RaycastParams'), OverlapParams: params('OverlapParams'),
    ColorSequence: plain('ColorSequence'), NumberSequence: plain('NumberSequence'), NumberSequenceKeypoint: plain('NumberSequenceKeypoint'),
    time: () => world.time, os: { clock: () => world.time }, warn: (...all) => console.warn(all.map(text).join(' ')), print: (...all) => console.log(all.map(text).join(' ')),
    task: { defer: (f, ...all) => later(0, () => f(...all)), delay: (wait, f, ...all) => later(wait, () => f(...all)), spawn: (f, ...all) => f(...all) },
    require: m => m.props.Package ? packages[m.props.Package] : load(m.props.File),
  }
  world.advance = dt => {
    world.time += dt
    for (let k = 0; k < waiting.length;) if (waiting[k].at <= world.time) waiting.splice(k, 1)[0].f(); else k++
  }
  return Object.assign(world, { table, globals: G, game, workspace, run, services, players, Instance, load, place, folder, shapeOf, taggedWith, loose: () => indexed().loose, changes: () => changes })
}

// Read once, however many worlds run it.
const kept = new Map()
function compiled(source, file) {
  if (kept.get(file)?.source !== source) kept.set(file, { source, run: compile(source, file) })
  return kept.get(file).run
}
