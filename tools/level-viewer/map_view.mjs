// The Map tool on screen, as the game shows it (MapController): while the map is in your hand the museum's plan is in
// the lower right corner, north up, with every room's name, an arrow where you are and a dot for every other player. The plan, its
// picture and every number are the game's own Luau: MapPlan, MapPicture, MapConfig.
//
//   const map = createMap(root, sources)     sources: the text of MAP_FILES
//     map.level(L)       L: the museum, as Luau has it (generator.mjs: G.luaOf), or none
//     map.draw({ held, at, yaw, others, dt })     at: [x, y, z]; yaw: 0 is north; others: their places
//     map.on             whether it shows        map.picture -> { wide, high, bytes }, for the check
import { createRoblox } from './roblox.mjs'
import { Many } from './luau.mjs'

const [CONFIG, PLAN, PICTURE] = ['ReplicatedStorage/Shared/MapConfig.lua', 'ReplicatedStorage/Shared/MapPlan.lua', 'StarterPlayerScripts/Components/MapPicture.lua']
export const MAP_FILES = [CONFIG, PLAN, PICTURE, 'ReplicatedStorage/Shared/RoomName.lua']
const many = v => v instanceof Many ? v.all : [v], css = c => `rgb(${c.arr.join(' ')})`, clamp = v => Math.max(0, Math.min(1, v))

// The game's plan of a museum and its picture; no screen.
export function mapMaths(sources) {
  const { load } = createRoblox({ sources }), config = load(CONFIG), Plan = load(PLAN), Picture = load(PICTURE)
  return {
    config,
    plan: L => Plan.get('Unpack')(Plan.get('Pack')(Plan.get('Of')(L))), // as it comes to a player
    point: (plan, [x, , z]) => many(Plan.get('Point')(plan, x, z)).map(clamp),
    // The rooms' names as written on it: scale is a tile's size, least and most the lettering's.
    labels: (plan, scale, least = config.get('NameLeast'), most = config.get('NameMost')) => Plan.get('Labels')(plan, scale, least, most).arr
      .map(l => ({ name: l.get('Name'), lines: l.get('Lines').arr, x: l.get('X'), z: l.get('Z'), size: l.get('Size'), wide: l.get('Wide'), high: l.get('High') })),
    line: Plan.get('Line'),
    picture(plan) {
      const [pixels, wide, high] = many(Picture.get('Size')(plan, config.get('Pixels'))), data = Picture.get('Draw')(plan, pixels, config)
      return { pixels, wide, high, bytes: new Uint8ClampedArray(data.buffer) }
    },
  }
}

export function createMap(root, sources) {
  const maths = mapMaths(sources), num = name => maths.config.get(name), box = document.createElement('div'), canvas = document.createElement('canvas'), you = document.createElement('b')
  box.className = 'minimap'
  box.hidden = true
  box.append(canvas, you)
  root.append(box)
  const pen = canvas.getContext('2d'), dots = []
  let names = [], namedAt
  const rooms = new Map() // tile -> the room on it
  let layout, plan, picture // drawn when it is first looked at
  function made() {
    if (plan || !layout) return plan
    plan = maths.plan(layout)
    picture = maths.picture(plan)
    rooms.clear()
    for (const [name, tiles] of layout.get('floors').entries()) for (const t of tiles.arr) rooms.set(`${t.get('i')},${t.get('j')}`, name)
    Object.assign(canvas, { width: picture.wide, height: picture.high })
    pen.putImageData(new ImageData(picture.bytes, picture.wide, picture.high), 0, 0)
    return plan
  }
  return {
    get on() { return !box.hidden },
    get picture() { return picture },
    level(L) { layout = L; plan = picture = namedAt = undefined },
    draw({ held, at, yaw, others = [], dt = 0 }) {
      box.hidden = !held || !made()
      if (box.hidden) { for (const dot of dots) dot.at = undefined; return }
      const tiles = [plan.get('Wide'), plan.get('High')], wide = Math.min(num('Width') * root.clientWidth, num('High') * root.clientHeight * tiles[0] / tiles[1]), size = [wide, wide * tiles[1] / tiles[0]].map(v => Math.max(8, Math.floor(v)))
      Object.assign(canvas.style, { width: `${size[0]}px`, height: `${size[1]}px` })
      const [r, g, b] = num('PaperColor').arr
      Object.assign(box.style, { right: `${num('Margin')}px`, bottom: `${num('Margin')}px`, padding: `${num('Pad')}px`, background: `rgb(${r} ${g} ${b} / ${1 - num('Paper')})`, outlineColor: css(num('Wall')) })
      const place = (el, [u, v], turn = '') => { el.style.left = `${num('Pad') + u * size[0]}px`; el.style.top = `${num('Pad') + v * size[1]}px`; el.style.transform = `translate(-50%, -50%)${turn}` }
      if (namedAt !== size[0]) {
        namedAt = size[0]
        for (const { el } of names) el.remove()
        names = maths.labels(plan, size[0] / tiles[0]).map(l => {
          const el = document.createElement('span')
          el.textContent = l.lines.join('\n')
          Object.assign(el.style, { fontSize: `${l.size}px`, lineHeight: maths.line })
          place(el, [l.x / tiles[0], l.z / tiles[1]])
          canvas.after(el)
          return { el, name: l.name }
        })
      }
      const room = rooms.get([at[0], at[2]].map(v => Math.floor(v / plan.get('Tile'))).join())
      for (const { el, name } of names) el.style.color = css(num(name === room ? 'YouColor' : 'Wall'))
      you.style.color = css(num('YouColor'))
      you.style.fontSize = `${num('You')}px`
      you.textContent = '▲'
      place(you, maths.point(plan, at), ` rotate(${yaw}rad)`)
      const blend = 1 - Math.exp(-num('Ease') * dt)
      for (let k = dots.length; k < others.length; k++) {
        const el = document.createElement('i')
        el.style.background = `hsl(${(k + 1) * 0.618034 % 1 * 360} 100% 65%)` // MapController's colorOf: hue by who they are, saturation 0.7
        box.append(el)
        dots.push({ el })
      }
      dots.forEach((dot, k) => {
        dot.el.hidden = !others[k]
        if (!others[k]) return void (dot.at = undefined)
        const to = maths.point(plan, others[k])
        dot.at = dot.at ? dot.at.map((v, c) => v + (to[c] - v) * blend) : to
        dot.el.style.width = dot.el.style.height = `${num('Other')}px`
        place(dot.el, dot.at)
      })
    },
  }
}
