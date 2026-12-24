// How the level viewer shows a museum: its colours, textures and words. What is in the museum, and where, is the
// generator's (src/ServerStorage/Museum, run by generator.mjs): nothing here changes it.

// ---------------------------------------------------------------- The map
const KIND_COLOR = { Room: '#e9dcc4', Corridor: '#d9d6cf' }, ZONE_COLOR = { gallery: '#f1d9b0', front: '#f4e3a1', staff: '#ccd3d8' }
const SPACE_COLOR = {
  Atrium: '#d4e5ee', HallOfLegends: '#eadbc0', Greenhouse: '#d6ead2', Elevator: '#d9d0ea', EastAsianGallery: '#f0d6d0',
  FlightHall: '#d7dded', HallOfFossils: '#e2e8d4', ArmsArmour: '#dcdee4', Warehouse: '#e1dfcf', Offices: '#e3e1dc',
}
export const spaceColor = ({ name, kind }, zone) => SPACE_COLOR[name] || ZONE_COLOR[zone] || KIND_COLOR[kind]

// ---------------------------------------------------------------- Lights
export const LAY_NAMES = { grand: 'round a great one in the middle', ring: 'in a ring', pairs: 'in pairs down its length', rows: 'in rows', line: 'in a line', sides: 'down the sides', scatter: 'scattered, high and low' }
const LIT = 0.1 // the least light a way needs, of a lamp's most: about 83% of its range away
const AROUND = [...Array(600).keys()].map(r => [Math.cos(r / 300 * Math.PI), Math.sin(r / 300 * Math.PI)])

// Everything a lamp shines on, over a grid from studs(): visit(stud, level), level 0 to 1.
// It lights the floor and the tops of props; walls stop it, tall props and door tops cast shadows.
function shine({ block, roof, W, x0, z0 }, { x, y, z, range }, visit) {
  const at = (px, pz, d) => {
    const far = d * d + (y - block[pz * W + px]) ** 2
    if (far < range * range) visit(pz * W + px, (1 - far / range ** 2) ** 2)
  }
  if (block[Math.floor(z - z0) * W + Math.floor(x - x0)] < Infinity) at(Math.floor(x - x0), Math.floor(z - z0), 0)
  for (let k = 0; k < AROUND.length; k++) {
    const [dx, dz] = AROUND[k]
    let under = -Infinity, over = Infinity
    for (let d = 1; d < range; d++) {
      const px = Math.floor(x - x0 + dx * d), pz = Math.floor(z - z0 + dz * d), n = pz * W + px
      if (block[n] === Infinity) break
      over = Math.min(over, (roof[n] - y) / d)
      const slope = (block[n] - y) / d
      if (slope >= under && slope < over) at(px, pz, d)
      under = Math.max(under, slope)
      if (under >= over) break
    }
  }
}

// How well a space is lit -> { way, dark }: the share of its way that is, and of its floor that isn't.
export function litShare(L, map, name) {
  const T = L.tile, level = (i, j) => map.level[(j * T + 2 - map.z0) * map.W + i * T + 2 - map.x0]
  const share = tiles => tiles.length ? tiles.filter(t => level(t.i, t.j) >= LIT).length / tiles.length : 1
  return { way: share(L.way.filter(t => t.room === name)), dark: 1 - share(L.props.filter(p => p.room === name)) }
}
// How brightly every square stud is lit by the light it gets most from, with the props in the way.
// grid: the generator's studs(L, props)
export function lightMap(L, grid) {
  const { W, H, x0, z0 } = grid, level = new Float32Array(W * H)
  for (const lamp of L.lights) shine(grid, lamp, (at, much) => { level[at] = Math.max(level[at], much) })
  return { W, x0, z0, level }
}

// ---------------------------------------------------------------- Glass
// Each kind's (Glass.lua) name and its colour in the 3D view's glass overlay.
export const GLASS = {
  WindowGlass: { label: 'window', color: [0.2, 0.7, 1] },
  RoofGlass: { label: 'roof glass', color: [0.95, 0.3, 0.8] },
  RoofSideGlass: { label: 'upright roof glass', color: [1, 0.62, 0.15] },
  IndoorGlass: { label: 'indoor glass', color: [0.6, 0.6, 0.6] },
}

// ---------------------------------------------------------------- Frames
export const FINISHES = ['leaf', 'rubbed', 'crackle', 'grain', 'burl', 'striped', 'chipped', 'brushed', 'speckled'] // in the order of FRAMING in scene.js, as are the carvings
export const CARVINGS = ['none', 'rope', 'flutes', 'dentils', 'checks', 'leaves', 'eggs', 'scroll', 'zigzag']

// ---------------------------------------------------------------- Textures
// Colour images only: textures/<name>.jpg (textures/CREDITS.md). The number is how many studs one copy goes
// across, as in the game (LevelBuilder's MATERIALS) for those it has. Glass is drawn in scene.js.
export const SKINS = {
  MarbleFloor: 12, StoneFloor: 10, Tatami: 10, Parquet: 8, Concrete: 14, SteelPlate: 10, Plaster: 12,
  CheckerTile: 16, WallTile: 12, FloorTile: 10, WallCloth: 9, Carpet: 4, WoodPanel: 10, Cedar: 8, RedBrick: 8, SandBlocks: 10, PaleBrick: 12,
  RoofSlate: 16, RoofClay: 14, Corrugated: 10, PatternedPaving: 10, ConcreteWall: 14, Granite: 14, WoodFloor: 10, TreadPlate: 4, Rubber: 10,
  Glass: 12,
}
export const GREY = new Set(['WallCloth', 'Carpet', 'Rubber', 'Cedar', 'WoodPanel']) // only the pattern counts, so they take any colour well
