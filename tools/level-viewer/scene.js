// The 3D view: the parts GridBuilder makes (floors, walls, lintels, posts,
// ceilings), with stepped walls made flat and roofs of many kinds, drawn with plain WebGL. Studs, y up, north = -z.
//
// Needs walls.js.
//
//   const scene = createScene(element, onPick)
//   scene.update(layout, step, selected) // layout with .walls, .floors, .roofs, .props, .examples, .lights, .hung, .spots, .crafts and .sight (walls.js)
//     scene.fit()   scene.walk(name)
//   scene.art(on)         shows or hides the paintings hung on the walls (layout.hung), their images from /art/<id>
//   scene.paintings(on)   shows or hides the painting grid on the walls
//   scene.props(on)       and the prop grid on the floors
//   scene.sightlines(on)  and how much of the ways can see each tile, in its place
//   scene.examples(on)    and the example props standing on it
//
//   scene.lighting(on)    lights the scene with its room lights alone, at night, each casting shadows
//   scene.glazing(on)     colours the glass by its kind, with its label
//   scene.gizmos(on)      marks every light, seen through walls: a dot, a line down to the floor,
//                         and a ring as far as it reaches there for those of the selected space
//   scene.roofs(on)       and the roofs; when walking they always show, as the ceilings
//
// The camera looks at a pivot from a distance; walking is a distance of 0.
function createScene(root, onPick) {
  const canvas = root.querySelector('canvas'), labels = root.querySelector('.labels')
  const gl = canvas.getContext('webgl2', { alpha: false })
  if (!gl) return null
  const WALL = 1, EYE = 5.5, REACH = 1.2 // studs: wall thickness, eye height, how close to a wall's middle you can walk
  const FRAME = [0.15, 0.14, 0.13], SILL = [0.75, 0.72, 0.67] // windows
  const STAIR = [0.8, 0.78, 0.74]
  const NIGHT_SKY = [0.03, 0.04, 0.08], MOON = [0.09, 0.11, 0.17], NIGHT_GLASS = [0.2, 0.24, 0.32], NIGHT_BRASS = [0.4, 0.38, 0.35]
  const CAN = [0.2, 0.19, 0.18] // spotlights
  const POWER = 2.4, NEAR = '0.5', SHARP = 256 // of the lights: how strong, where shadows start (studs), a shadow map's size
  const PANE = [0.6, 0.78, 0.88], BAR = [0.3, 0.34, 0.38], PAPER = [0.969, 0.957, 0.933], SKY = [0.72, 0.84, 0.93]
  // Sightlines: from seen by nearly nothing to seen from 400 studs of way and more.
  const HEAT = [[0.3, 0.66, 0.36], [0.96, 0.84, 0.32], [0.86, 0.26, 0.2]], HIDDEN = [0.27, 0.45, 0.85]
  const PIXELS = 384 // each painting's image is kept this many each way
  const PROP = { wall: [0.25, 0.68, 0.38], open: [0.24, 0.5, 0.86], clear: [0.93, 0.66, 0.27] }

  const CORNERS = [0, 0, 1, 0, 1, 1, 0, 0, 1, 1, 0, 1] // a face's two triangles

  // A program and where its uniforms are. All place a corner alike, so they can draw over each other.
  const program = (fragment, uniforms) => {
    const made = gl.createProgram()
    for (const [type, source] of [[gl.VERTEX_SHADER, `
      layout(location = 0) in vec3 p;
      layout(location = 1) in vec3 c;
      uniform mat4 m;
      out vec3 v, w;
      invariant gl_Position;
      void main() { v = c; w = p; gl_Position = m * vec4(p, 1.); gl_PointSize = clamp(1400. / gl_Position.w, 14., 34.); }`], [gl.FRAGMENT_SHADER, fragment]]) {
      const shader = gl.createShader(type)
      gl.shaderSource(shader, '#version 300 es\nprecision highp float;\nprecision highp samplerCubeShadow;\nprecision highp sampler2DArray;\n' + source)
      gl.compileShader(shader)
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader))
      gl.attachShader(made, shader)
    }
    gl.linkProgram(made)
    return { made, ...Object.fromEntries(uniforms.map(name => [name, gl.getUniformLocation(made, name)])) }
  }
  // Every color as it is, times tint. mode 1: a round dot with a dark rim.
  const plain = program(`
    in vec3 v, w;
    uniform vec4 tint;
    uniform int mode;
    out vec4 color;
    void main() {
      color = vec4(v, 1.) * tint;
      if (mode == 0) return;
      float off = length(gl_PointCoord - .5);
      if (off > .5) discard;
      if (off > .34) color.rgb = vec3(.1);
    }`, ['m', 'tint', 'mode'])
  // A painting: v is where on which image. Bare canvas until that one has loaded.
  const PICTURE = `
    uniform sampler2DArray art;
    vec3 picture(vec3 v) {
      vec4 image = texture(art, vec3(v.xy, floor(v.z + .5)));
      return mix(vec3(.8, .77, .7), image.rgb, image.a);
    }`
  const canvases = program(PICTURE + `
    in vec3 v, w;
    uniform vec4 tint;
    out vec4 color;
    void main() { color = vec4(picture(v), 1.) * tint; }`, ['m', 'tint', 'art'])
  // How far things are from a light.
  const caster = program('void main() {}', ['m'])
  // What one light adds: less with distance, as a Roblox PointLight, and at a slant, and none in shadow.
  const lamp = program(PICTURE + `
    in vec3 v, w;
    uniform vec3 at, glow, aim;
    uniform float range, cone, soft; // a spotlight's; cone -2: it shines all round
    uniform samplerCubeShadow shadow;
    uniform bool painting;
    out vec4 color;
    void main() {
      vec3 base = painting ? picture(v) : v;
      vec3 n = normalize(cross(dFdx(w), dFdy(w))), to = at - w; // the way the surface faces, and to the light
      float far = length(to), slant = dot(n, to) / far;
      if (far >= range || slant <= 0.) discard;
      float beam = cone < -1. ? 1. : smoothstep(cone, soft, dot(-to, aim) / far);
      if (beam <= 0.) discard;
      vec3 from = w + n * (.12 + far * .012) - at; // a little off the surface, or it would shade itself
      vec3 side = normalize(cross(from, vec3(.31, .87, .39))), up = normalize(cross(side, from));
      float lit = 0.;
      for (int k = 0; k < 4; k++) { // softer edges
        vec3 ray = from + (side * (k < 2 ? -1. : 1.) + up * (k % 2 == 0 ? -1. : 1.)) * far * .006;
        vec3 a = abs(ray);
        float deep = max(a.x, max(a.y, a.z)) * .985;
        lit += texture(shadow, vec4(ray, (range + ${NEAR} - 2. * range * ${NEAR} / deep) / (range - ${NEAR}) * .5 + .5)) * .25;
      }
      float fade = 1. - far * far / (range * range);
      color = vec4(base * (1. - exp(-glow * fade * fade * beam * (.2 + .8 * slant) * lit)), 1.);
    }`, ['m', 'at', 'glow', 'range', 'aim', 'cone', 'soft', 'art', 'painting'])
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer())
  for (const k of [0, 1]) {
    gl.enableVertexAttribArray(k)
    gl.vertexAttribPointer(k, 3, gl.FLOAT, false, 24, k * 12)
  }
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer())
  const frame = gl.createFramebuffer(), cubes = [] // a shadow map for each light: how far things are, all round it
  gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
  gl.enable(gl.DEPTH_TEST)
  gl.enable(gl.CULL_FACE)

  let L, T, walls, solids = [], ground = new Map(), art = true, paintings = false, props = false, sightlines = true, examples = true, roofs = true, lighting = false, gizmos = false, glazing = false, shone = [], stale = false, parts = [], // parts: where each kind of thing ends in the buffer
     tags = [], queued = false, last = 0
  const cam = { x: 0, y: 0, z: 0, yaw: 0, pitch: 1, dist: 600 }
  const keys = new Set()
  const walking = () => cam.dist === 0

  // ---------------------------------------------------------------- Geometry
  const rgb = hex => [1, 3, 5].map(k => parseInt(hex.slice(k, k + 2), 16) / 255)
  const mix = (a, b, t) => a.map((v, k) => v + (b[k] - v) * t)

  function update(layout, step, selected) {
    L = layout
    T = L.tile
    let out = new Float32Array(1 << 20), size = 0 // grows as needed
    const spaces = new Map(L.spaces.map(s => [s.name, s])), colors = new Map()
    for (const s of L.spaces) colors.set(s.name, s.name === selected ? [0.45, 0.65, 0.95] : rgb(s.color))
    // One face: corner p and two edges, counterclockwise from its front.
    const room = floats => {
      if (size + floats <= out.length) return
      const more = new Float32Array(out.length * 2)
      more.set(out)
      out = more
    }
    const face = (p, a, b, color, shade) => {
      room(36)
      for (let k = 0; k < 6; k++) {
        const u = CORNERS[k * 2], v = CORNERS[k * 2 + 1]
        for (let c = 0; c < 3; c++) {
          out[size + c] = p[c] + a[c] * u + b[c] * v
          out[size + 3 + c] = color[c] * shade
        }
        size += 6
      }
    }
    const vertex = (p, color) => {
      room(6)
      out.set(p, size)
      out.set(color, size + 3)
      size += 6
    }
    // A flat shape at height y, seen from above (up) or below.
    const flat = (points, y, color, up) => {
      for (let k = 2; k < points.length; k++) {
        for (const [x, z] of up ? [points[0], points[k], points[k - 1]] : [points[0], points[k - 1], points[k]]) vertex([x * T, y, z * T], color)
      }
    }
    // A wall from a to b (studs), at any angle.
    const h = WALL / 2
    const wall = ([ax, az], [bx, bz], y0, y1, color, half = h) => {
      const long = Math.hypot(bx - ax, bz - az), nx = -(bz - az) / long * half, nz = (bx - ax) / long * half
      const along = [bx - ax, 0, bz - az], over = [2 * nx, 0, 2 * nz], up = [0, y1 - y0, 0]
      const side = 0.68 + 0.12 * Math.abs(nx) / half, end = 0.68 + 0.12 * Math.abs(nz) / half // lighter facing east or west
      face([ax + nx, y0, az + nz], along, up, color, side)
      face([ax - nx, y0, az - nz], up, along, color, side)
      face([bx - nx, y0, bz - nz], up, over, color, end)
      face([ax - nx, y0, az - nz], over, up, color, end)
      face([ax - nx, y1, az - nz], over, along, color, 1)
      face([ax - nx, y0, az - nz], along, over, color, 0.5)
    }
    // The same with holes in it: from, to (studs from a), low, high.
    const holed = (a, b, y0, y1, color, holes) => {
      const long = Math.hypot(b[0] - a[0], b[1] - a[1]), on = d => [a[0] + (b[0] - a[0]) * d / long, a[1] + (b[1] - a[1]) * d / long]
      let done = 0
      for (const { from, to, low, high } of holes) {
        if (from > done) wall(on(done), on(from), y0, y1, color)
        wall(on(Math.max(0, from)), on(Math.min(long, to)), y0, low, color)
        wall(on(Math.max(0, from)), on(Math.min(long, to)), high, y1, color)
        done = to
      }
      if (done < long) wall(on(done), b, y0, y1, color)
    }
    // Where an angled wall ends, a round post fills the joint.
    const roundPost = (x, z, y0, y1, color, r = h) => {
      const ring = [...Array(16).keys()].map(k => [x + r * Math.cos(k * Math.PI / 8), z + r * Math.sin(k * Math.PI / 8)])
      ring.forEach(([px, pz], k) => {
        const [qx, qz] = ring[(k + 1) % 16]
        face([px, y0, pz], [0, y1 - y0, 0], [qx - px, 0, qz - pz], color, 0.68 + 0.12 * Math.abs(Math.cos((k + 0.5) * Math.PI / 8)))
      })
      const top = ring.map(([px, pz]) => [px / T, pz / T])
      flat(top, y1, color, true)
      flat(top, y0, color.map(v => v / 2), false)
    }

    walls = L.walls
    const { edges, posts, slants } = walls
    // The steps are those of the 2D map: grid, spaces, walls, doorways, posts.
    const painted = new Set(L.spaces.slice(0, step).map(s => s.name))
    const standing = step > L.spaces.length, openings = step - L.spaces.length - 1
    const done = openings > L.openings.length
    for (const [name, tiles] of L.floors) {
      const s = spaces.get(name), host = spaces.get(s.inside)
      const shown = painted.has(name) ? name : host && painted.has(host.name) ? host.name : null
      if (!shown) continue
      for (const { i, j, y: floor, shape } of tiles) {
        const shade = (i + j) % 2 ? 0.93 : 0.97, color = colors.get(shown)
        if (floor === null) ; // stairs
        else if (shape) flat(shape, floor, color.map(v => v * shade), true)
        else face([i * T, floor, j * T], [0, 0, T], [T, 0, 0], color, shade)
      }
    }

    // Stairs: 1 stud up at a time.
    for (const { name, axis, a0, a1, b0, b1, y0, y1 } of L.stairs) {
      if (!painted.has(name)) continue
      const low = Math.min(y0, y1), steps = Math.abs(y1 - y0), deep = (a1 - a0) * T / steps, half = (b1 - b0) * T / 2
      for (let n = 0; n < steps; n++) {
        const from = a0 * T + n * deep, up = y1 > y0 ? n + 1 : steps - n, mid = b0 * T + half
        const at = a => axis === 'x' ? [a, mid] : [mid, a]
        wall(at(from), at(from + deep), low, low + up, STAIR.map(v => v * (n % 2 ? 0.94 : 1)), half)
      }
    }

    const colorOf = s => mix(colors.get(s.name), s.kind === 'Corridor' ? [0.45, 0.48, 0.52] : [0.55, 0.45, 0.35], 0.35)
    if (standing) for (const { axis, i, j, space, door, base, top, hole } of edges.values()) {
      const y0 = door && door.index < openings ? door.height : base
      if (top <= y0) continue
      const x = axis === 'x', [ni, nj] = x ? [i + 1, j] : [i, j + 1]
      // Up to the posts, or into the middle of a round one.
      const from = posts.get(`${i},${j}`).round ? 0 : h, to = posts.get(`${ni},${nj}`).round ? 0 : h
      holed([i * T + (x ? from : 0), j * T + (x ? 0 : from)], [ni * T - (x ? to : 0), nj * T - (x ? 0 : to)], y0, top, colorOf(space),
        hole ? [{ ...hole, from: hole.from - from, to: Math.min(hole.to, T - to) - from }] : [])
    }
    if (standing) for (const { a, b, space, base, top, holes = [] } of slants) holed(a.map(v => v * T), b.map(v => v * T), base, top, colorOf(space), holes)
    if (done) for (const [key, { bottom, top, space, round, hole }] of posts) {
      const [x, z] = key.split(',').map(v => v * T)
      if (top <= bottom) continue
      if (round) roundPost(x, z, bottom, top, colorOf(space))
      else if (hole) {
        wall([x - h, z], [x + h, z], bottom, hole.low, colorOf(space))
        wall([x - h, z], [x + h, z], hole.high, top, colorOf(space))
      } else wall([x - h, z], [x + h, z], bottom, top, colorOf(space))
    }
    // Windows: an iron frame with glazing bars, and a stone sill inside.
    const windows = done ? L.windows : [], W2 = WINDOW.width / 2
    for (const { x, z, u, n, low, high } of windows) {
      const bar = (a0, a1, y0, y1, color, half, out = 0) => wall([x + u[0] * a0 + n[0] * out, z + u[1] * a0 + n[1] * out], [x + u[0] * a1 + n[0] * out, z + u[1] * a1 + n[1] * out], y0, y1, color, half)
      const third = (high - low) / 3
      bar(-W2, W2, low, low + 0.35, FRAME, 0.3)
      bar(-W2, W2, high - 0.35, high, FRAME, 0.3)
      bar(-W2, 0.35 - W2, low + 0.35, high - 0.35, FRAME, 0.3)
      bar(W2 - 0.35, W2, low + 0.35, high - 0.35, FRAME, 0.3)
      bar(-0.1, 0.1, low + 0.35, high - 0.35, FRAME, 0.15)
      for (const y of [low + third, high - third]) bar(0.35 - W2, W2 - 0.35, y - 0.1, y + 0.1, FRAME, 0.14)
      bar(-W2 - 0.5, W2 + 0.5, low - 0.36, low, SILL, 0.35, h + 0.35)
    }
    // What you stand on, and what stops you, when walking.
    ground = new Map()
    for (const [name, tiles] of L.floors) for (const { i, j, y, shape } of tiles) {
      ground.set(`${i},${j}`, [...ground.get(`${i},${j}`) || [], { y, shape, stairs: y === null && L.stairs.find(s => s.name === name) }])
    }
    solids = slants.map(({ a, b }) => [...a, ...b].map(v => v * T))
    for (const { axis, i, j, door } of edges.values()) if (!door) solids.push([i, j, i + (axis === 'x'), j + (axis === 'z')].map(v => v * T))

    if (done && examples) for (const { kind, x, y, z, turned, face } of L.examples) {
      PROPS[kind].parts.forEach(([across, deep, y0, y1, color], n) => {
        const [w, d] = turned ? [deep, across] : [across, deep]
        wall([x - w / 2, z], [x + w / 2, z], y + y0, y + y1, color, d / 2)
        if (n) return // the first part is the biggest
        // A dark band along the top of its front.
        const [fx, fz] = [x + face[0] * (w / 2 + 0.04), z + face[1] * (d / 2 + 0.04)], side = turned ? d / 2 : w / 2, band = Math.min(0.6, y1 / 4)
        wall([fx - (turned ? 0 : side), fz - (turned ? side : 0)], [fx + (turned ? 0 : side), fz + (turned ? side : 0)], y + y1 - band, y + y1 + 0.03, color.map(v => v * 0.35), 0.06)
        const [l, r, b, f] = [x - w / 2, x + w / 2, z - d / 2, z + d / 2]
        solids.push([l, b, r, b], [l, f, r, f], [l, b, l, f], [r, b, r, f])
      })
    }

    // Planes and spacecraft on wires, their noses dark.
    const crafts = done && examples ? L.crafts : []
    for (const { kind, x, y, z, yaw, wires } of crafts) {
      const at = (a, b) => [x + a * Math.cos(yaw) - b * Math.sin(yaw), z + a * Math.sin(yaw) + b * Math.cos(yaw)]
      CRAFTS[kind].forEach(([a, b, across, long, low, high], n) => {
        const color = n === 1 && b < 0 ? ROLES.exhibit.map(v => v * 0.45) : mix(ROLES.exhibit, [1, 1, 1], n ? 0.25 : 0)
        wall(at(a - across / 2, b), at(a + across / 2, b), y + low, y + high, color, long / 2)
      })
      for (const [wx, wz, low, high] of wires) wall([wx - 0.05, wz], [wx + 0.05, wz], low, high, BAR, 0.05)
    }

    // Paintings: each a frame on the wall; the pictures themselves come last.
    const hung = done && art ? L.hung : []
    const along = ({ o, u, n }, a, out) => [o[0] + u[0] * a + n[0] * out, o[1] + u[1] * a + n[1] * out]
    for (const p of hung) {
      const right = p.u[0] * p.n[1] > p.u[1] * p.n[0] // which way is right, seen from the room
      for (const { points, color } of frameFaces(p)) {
        const [a, b, c] = points, e = b.map((v, k) => v - a[k]), f = c.map((v, k) => v - a[k])
        const up = e[2] * f[0] - e[0] * f[2], out = e[0] * f[1] - e[1] * f[0], long = Math.hypot(e[1] * f[2] - e[2] * f[1], up, out)
        const lit = color.map(v => v * (0.76 + (0.2 * up + 0.16 * out) / (long || 1))) // as if from above
        const at = points.map(([x, y, off]) => { const [px, pz] = along(p, right ? p.a0 + x : p.a1 - x, off); return [px, p.y0 + y, pz] })
        for (let k = 2; k < at.length; k++) for (const v of [at[0], at[k - 1], at[k]]) vertex(v, lit)
      }
    }

    const casts = size / 6 // fixtures don't shade the light they hold
    // Room lights, each on a cord from the roof; their glowing parts come after, with all that isn't lit.
    const bulbs = []
    if (done) for (const { kind, x, y, z, color, roof, tile, turned } of L.lights) {
      const { parts: pieces, ring: whole } = FIXTURES[kind]
      const bar = ([long, thick], y0, y1, at) => turned ? wall([x, z - long / 2], [x, z + long / 2], y0, y1, at, thick / 2) : wall([x - long / 2, z], [x + long / 2, z], y0, y1, at, thick / 2)
      for (const [size, y0, y1, own, ring = whole] of pieces) {
        const at = own || mix(color, [1, 1, 1], 0.35)
        if (own) {
          if (size.length) bar(size, y + y0, y + y1, at)
          else roundPost(x, z, y + y0, y + y1, at, size)
        } else bulbs.push(() => {
          if (size.length) return bar(size, y + y0, y + y1, at)
          const [many, out] = ring || [1, 0]
          for (let k = 0; k < many; k++) roundPost(x + out * Math.cos(k * 2 * Math.PI / many), z + out * Math.sin(k * 2 * Math.PI / many), y + y0, y + y1, at, size)
        })
      }
      if (roof > y + 0.4) wall([x - 0.08, z], [x + 0.08, z], y + 0.3, roof, BAR, 0.08)
      if (tile) solids.push([x - 0.5, z, x + 0.5, z])
    }
    // Spotlights: a can, turned the way it shines, on a rod from the roof, an arm from the wall or on the floor.
    const spotlit = done ? L.spots : []
    for (const { x, y, z, aim, roof, wall: from, color, flood } of spotlit) {
      const big = flood ? 2 : 1
      const side = Math.hypot(aim[0], aim[2]) > 0.01 ? [-aim[2], 0, aim[0]].map(v => v / Math.hypot(aim[0], aim[2])) : [1, 0, 0]
      const over = [side[1] * aim[2] - side[2] * aim[1], side[2] * aim[0] - side[0] * aim[2], side[0] * aim[1] - side[1] * aim[0]]
      const on = (k, r, d) => [x, y, z].map((v, c) => v + aim[c] * d + (side[c] * Math.cos(k * Math.PI / 5) + over[c] * Math.sin(k * Math.PI / 5)) * r * big)
      const end = (d, r, color, front) => { for (let k = 1; k < 9; k++) for (const n of front ? [0, k + 1, k] : [0, k, k + 1]) vertex(on(n, r, d), color) }
      for (let k = 0; k < 10; k++) {
        const [a, b, c, d] = [on(k, 0.3, -1.1), on(k + 1, 0.3, -1.1), on(k + 1, 0.42, 0), on(k, 0.42, 0)]
        for (const v of [a, c, b, a, d, c]) vertex(v, CAN.map(v => v * (0.8 + 0.2 * Math.cos(k * Math.PI / 5))))
      }
      end(-1.1, 0.3, CAN, false)
      end(0, 0.42, CAN, true)
      bulbs.push(() => end(0.03, 0.32, mix(color, [1, 1, 1], 0.5), true))
      if (flood) roundPost(x, z, y - 1.1, y - 0.8, CAN, 1.1)
      if (roof > y + 0.4) wall([x - 0.06, z], [x + 0.06, z], y + 0.2, roof, BAR, 0.06)
      if (from) wall([x, z], from, y + 0.25, y + 0.4, BAR, 0.08)
    }
    const matte = size / 6
    for (const draw of bulbs) draw()

    // The painting grid: a panel for each slot, and every cell's outline over it.
    const grid = done && paintings ? paintingGrid(L, walls) : { cells: [], slots: [] }
    const corners = ({ o, u, n, a0, a1, y0, y1 }, off) => {
      const at = (a, y) => [o[0] + u[0] * a + n[0] * off, y, o[1] + u[1] * a + n[1] * off]
      return [at(a0, y0), at(a1, y0), at(a1, y1), at(a0, y1)]
    }
    for (const slot of grid.slots) {
      const [p, q, , r] = corners(slot, 0.07), across = q.map((v, k) => v - p[k]), up = r.map((v, k) => v - p[k])
      const color = [5, 3, 1].map(n => { // hue at 0.55 saturation, 0.9 value, as the game's gizmos
        const k = (n + slot.hue * 6) % 6
        return 0.9 * (1 - 0.55 * Math.max(0, Math.min(1, Math.min(k, 4 - k))))
      })
      // Its front is the side the room is on.
      if (slot.u[0] * slot.n[1] > slot.u[1] * slot.n[0]) face(p, across, up, color, 0.92)
      else face(p, up, across, color, 0.92)
    }
    // The prop grid: a panel on every tile, clear of any wall beside it.
    const spots = done && (props || sightlines) ? L.props : [], view = examples ? L.sight.full : L.sight.bare
    const heat = (i, j) => {
      if (!view.doors(i, j)) return HIDDEN
      const t = Math.min(1.999, view.seen(i, j) / 200), n = Math.floor(t)
      return mix(HEAT[n], HEAT[n + 1], t - n)
    }
    for (const { i, j, y, kind } of spots) face([i * T + h, y + 0.05, j * T + h], [0, 0, T - 2 * h], [T - 2 * h, 0, 0], sightlines ? heat(i, j) : PROP[kind], 1)
    parts = [casts, matte, size / 6]
    for (const { i, j, y } of spots) {
      const at = [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]].map(([x, z]) => [x * T, y + 0.08, z * T])
      at.forEach((p, k) => { for (const v of [p, at[(k + 1) % 4]]) vertex(v, [0.35, 0.33, 0.3]) })
    }
    for (const cell of grid.cells) {
      const at = corners(cell, 0.1)
      at.forEach((p, k) => { for (const v of [p, at[(k + 1) % 4]]) vertex(v, [0.2, 0.18, 0.15]) })
    }
    parts.push(size / 6)
    // Roofs, then their glass, then its bars.
    const sheet = (points, colors) => { // seen from above in the first color, from below in the second
      const [a, b, c] = points, u = b.map((v, k) => v - a[k]), v = c.map((w, k) => w - a[k])
      const n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]], long = Math.hypot(...n) || 1
      const lit = 0.72 + 0.26 * Math.abs(n[1]) / long + 0.1 * n[0] / long
      for (let k = 2; k < points.length; k++) for (const [order, color] of [[[0, k, k - 1], colors[0]], [[0, k - 1, k], colors[1]]]) {
        for (const at of order) vertex(points[at], color.map(v => v * lit))
      }
    }
    const tops = done ? L.roofs : [], tint = ({ label }) => glazing ? GLASS[label.type].color : PANE
    for (const glass of [false, true]) {
      for (const { space, colors, pieces, sides } of tops) {
        const shades = from => glass ? [tint(from), tint(from)] : colors
        for (const piece of pieces) if (piece.glass === glass) sheet(piece.points, shades(piece))
        for (const side of sides) if (side.glass === glass) {
          const { a, b, low, high, edge } = side
          sheet([[a[0], low[0], a[1]], [b[0], low[1], b[1]], [b[0], high[1], b[1]], [a[0], high[0], a[1]]], edge ? [colorOf(space), colorOf(space)] : shades(side))
        }
      }
      parts.push(size / 6)
    }
    for (const { bars } of tops) for (const ends of bars) for (const v of ends) vertex(v, BAR)
    parts.push(size / 6)
    // Window glass, seen from both sides.
    for (const w of windows) {
      const { x, z, u, low, high } = w
      const p = [x - u[0] * W2, low, z - u[1] * W2], across = [u[0] * WINDOW.width, 0, u[1] * WINDOW.width], up = [0, high - low, 0]
      face(p, across, up, tint(w), 1)
      face(p, up, across, tint(w), 1)
    }
    parts.push(size / 6)
    // Light gizmos: lines, then dots.
    const marks = done && gizmos ? [...L.lights, ...L.spots] : []
    for (const { room, x, y, z, color, range, at } of marks) {
      if (at) { // a spotlight: a line to what it lights
        for (const v of [[x, y, z], at]) vertex(v, color)
        continue
      }
      const floor = heightAt(x, z) + 0.1
      for (const v of [[x, y, z], [x, floor, z]]) vertex(v, color)
      if (room !== selected) continue
      const reach = Math.sqrt(Math.max(0, range ** 2 - (y - floor) ** 2)), on = k => [x + reach * Math.cos(k * Math.PI / 32), floor, z + reach * Math.sin(k * Math.PI / 32)]
      for (let k = 0; k < 64; k++) for (const v of [on(k), on(k + 1)]) vertex(v, color)
    }
    parts.push(size / 6)
    for (const { x, y, z, color } of marks) vertex([x, y, z], color)
    parts.push(size / 6)
    for (const p of hung) {
      const right = p.u[0] * p.n[1] > p.u[1] * p.n[0], from = p.a0 + p.bar, to = p.a1 - p.bar // which end is on the right, seen from the room
      const [a, b] = [from, to].sort((x, y) => right ? x - y : y - x).map(at => along(p, at, HANG.deep)), layer = layerOf(p.art.id)
      for (let k = 0; k < 6; k++) {
        const [s, t] = [CORNERS[k * 2], CORNERS[k * 2 + 1]]
        vertex([a[0] + (b[0] - a[0]) * s, t ? p.y1 - p.bar : p.y0 + p.bar, a[1] + (b[1] - a[1]) * s], [s, 1 - t, layer])
      }
    }
    parts.push(size / 6)
    gl.bufferData(gl.ARRAY_BUFFER, out.subarray(0, size), gl.STATIC_DRAW)
    shone = done && lighting ? reached(out, casts, matte, parts[3], parts[4], parts[9], parts[10]) : []
    stale = true

    labels.replaceChildren()
    tags = L.spaces.filter(s => s.kind === 'Room' && painted.has(s.name)).map(s => {
      const el = document.createElement('button')
      el.textContent = spaced(s.name)
      el.onclick = () => onPick(s.name)
      labels.appendChild(el)
      const [x0, x1, z0, z1] = s.box
      const holds = L.spaces.some(o => o.inside === s.name)
      return { el, room: true, x: (x0 + x1) / 2 * T, y: s.top + 4 + (roofs && done ? L.roofs.find(r => r.space === s)?.peak || 0 : 0), z: (holds ? z0 + 3 : (z0 + z1) / 2) * T }
    })
    // The names of the props, shown from near by.
    if (done && examples) for (const { kind, room: home, x, y, z } of L.examples) {
      const el = document.createElement('span')
      el.textContent = kind
      el.hidden = true
      labels.appendChild(el)
      tags.push({ el, home, x, y: y + PROPS[kind].parts[0][3] + 0.8, z })
    }
    if (done && examples) for (const { kind, room: home, x, y, z } of L.crafts) {
      const el = document.createElement('span')
      el.textContent = kind
      el.hidden = true
      labels.appendChild(el)
      tags.push({ el, home, x, y: y - 0.8, z })
    }
    if (done && glazing) for (const { name, type, room: home, at: [x, y, z] } of L.glass) {
      if (!roofs && type !== 'WindowGlass') continue
      const el = document.createElement('span')
      el.textContent = name
      el.hidden = true
      labels.appendChild(el)
      tags.push({ el, home, far: 200, x, y, z })
    }
    // The titles of the paintings, shown from close by when walking.
    for (const p of hung) {
      const el = document.createElement('span'), [x, z] = along(p, (p.a0 + p.a1) / 2, HANG.deep)
      el.textContent = p.art.artist ? `${p.art.title}, ${p.art.artist}` : p.art.title
      el.hidden = true
      labels.appendChild(el)
      tags.push({ el, n: p.n, x, y: p.y0 - 0.5, z })
    }
    redraw()
  }

  // ---------------------------------------------------------------- Paintings' images
  // All in one texture, a layer each, squeezed square; a layer stays its painting's for good.
  const layers = new Map(), waiting = [], RELOAD = 60 // images between making the smaller copies seen from afar
  let sheets = null, loading = 0, fresh = 0
  function layerOf(id) {
    if (!sheets) {
      sheets = gl.createTexture()
      gl.activeTexture(gl.TEXTURE1)
      gl.bindTexture(gl.TEXTURE_2D_ARRAY, sheets)
      gl.texStorage3D(gl.TEXTURE_2D_ARRAY, Math.floor(Math.log2(PIXELS)) + 1, gl.RGBA8, PIXELS, PIXELS, L.art.length)
      gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
      gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
      gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
      const sharp = gl.getExtension('EXT_texture_filter_anisotropic')
      if (sharp) gl.texParameteri(gl.TEXTURE_2D_ARRAY, sharp.TEXTURE_MAX_ANISOTROPY_EXT, 8)
      gl.activeTexture(gl.TEXTURE0)
      for (const p of [canvases, lamp]) {
        gl.useProgram(p.made)
        gl.uniform1i(p.art, 1)
      }
    }
    if (!layers.has(id)) {
      layers.set(id, layers.size)
      waiting.push(id)
      if (loading < 6) load()
    }
    return layers.get(id)
  }
  async function load() {
    loading++
    while (waiting.length) {
      const id = waiting.shift()
      try {
        const res = await fetch('/art/' + encodeURIComponent(id))
        if (!res.ok) continue
        const image = await createImageBitmap(await res.blob(), { resizeWidth: PIXELS, resizeHeight: PIXELS, resizeQuality: 'high' })
        gl.activeTexture(gl.TEXTURE1)
        gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, 0, 0, 0, layers.get(id), PIXELS, PIXELS, 1, gl.RGBA, gl.UNSIGNED_BYTE, image)
        if (++fresh % RELOAD === 0) gl.generateMipmap(gl.TEXTURE_2D_ARRAY)
        gl.activeTexture(gl.TEXTURE0)
        image.close()
        redraw()
      } catch { } // it stays bare canvas
    }
    if (--loading) return
    gl.activeTexture(gl.TEXTURE1)
    gl.generateMipmap(gl.TEXTURE_2D_ARRAY)
    gl.activeTexture(gl.TEXTURE0)
    redraw()
  }

  // ---------------------------------------------------------------- Lights
  // The triangles in reach of each light -> [{ light, ends }]: in the index buffer, where its
  // things that cast shadows start, then its fixtures, its roofs, its paintings, and where those end.
  function reached(out, casts, matte, roofFrom, roofTo, artFrom, artTo) {
    const CELL = 16, cells = new Map(), key = (i, j) => i * 4096 + j, list = []
    const boxes = new Float32Array(artTo * 2) // by triangle: least x, y, z, most x, y, z
    const sort = (from, to) => {
      for (let v = from; v < to; v += 3) {
        const b = v * 2
        for (let c = 0; c < 3; c++) {
          const [p, q, r] = [out[v * 6 + c], out[v * 6 + 6 + c], out[v * 6 + 12 + c]]
          boxes[b + c] = Math.min(p, q, r)
          boxes[b + 3 + c] = Math.max(p, q, r)
        }
        for (let i = Math.floor(boxes[b] / CELL); i <= Math.floor(boxes[b + 3] / CELL); i++) for (let j = Math.floor(boxes[b + 2] / CELL); j <= Math.floor(boxes[b + 5] / CELL); j++) {
          const at = key(i, j)
          if (!cells.has(at)) cells.set(at, [])
          cells.get(at).push(v)
        }
      }
    }
    sort(0, matte)
    sort(roofFrom, roofTo)
    sort(artFrom, artTo)
    const last = new Int32Array(artTo).fill(-1)
    const found = [...L.lights, ...L.spots].map((light, n) => {
      const { x, y, z, range } = light, groups = [[], [], [], []], at = [x, y, z]
      for (let i = Math.floor((x - range) / CELL); i <= Math.floor((x + range) / CELL); i++) for (let j = Math.floor((z - range) / CELL); j <= Math.floor((z + range) / CELL); j++) {
        for (const v of cells.get(key(i, j)) || []) {
          if (last[v] === n) continue
          last[v] = n
          let far = 0
          for (let c = 0; c < 3; c++) far += Math.max(0, boxes[v * 2 + c] - at[c], at[c] - boxes[v * 2 + 3 + c]) ** 2
          if (far < range * range) groups[v < casts ? 0 : v < matte ? 1 : v < roofTo ? 2 : 3].push(v)
        }
      }
      const ends = [list.length]
      for (const group of groups) {
        for (const v of group) list.push(v, v + 1, v + 2)
        ends.push(list.length)
      }
      return { light, ends }
    })
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint32Array(list), gl.STATIC_DRAW)
    return found
  }
  const some = (from, to) => { if (to > from) gl.drawElements(gl.TRIANGLES, to - from, gl.UNSIGNED_INT, from * 4) }
  // Looks out from every light, all six ways, and keeps how far it sees.
  function castShadows() {
    stale = false
    gl.useProgram(caster.made)
    gl.bindFramebuffer(gl.FRAMEBUFFER, frame)
    gl.drawBuffers([gl.NONE])
    gl.viewport(0, 0, SHARP, SHARP)
    shone.forEach(({ light: { x, y, z, range }, ends }, n) => {
      const fresh = !cubes[n]
      if (fresh) cubes[n] = gl.createTexture()
      gl.bindTexture(gl.TEXTURE_CUBE_MAP, cubes[n])
      if (fresh) {
        gl.texStorage2D(gl.TEXTURE_CUBE_MAP, 1, gl.DEPTH_COMPONENT16, SHARP, SHARP)
        for (const [name, value] of [['MIN_FILTER', gl.LINEAR], ['MAG_FILTER', gl.LINEAR], ['COMPARE_MODE', gl.COMPARE_REF_TO_TEXTURE], ['COMPARE_FUNC', gl.LEQUAL]]) gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl['TEXTURE_' + name], value)
      }
      const near = +NEAR, k = (range + near) / (near - range), by = 2 * range * near / (near - range)
      // Each way: right, up, ahead, as WebGL lays out a cube map.
      ;[[[0, 0, -1], [0, -1, 0], [1, 0, 0]], [[0, 0, 1], [0, -1, 0], [-1, 0, 0]], [[1, 0, 0], [0, 0, 1], [0, 1, 0]],
        [[1, 0, 0], [0, 0, -1], [0, -1, 0]], [[1, 0, 0], [0, -1, 0], [0, 0, 1]], [[-1, 0, 0], [0, -1, 0], [0, 0, -1]]].forEach(([r, u, f], side) => {
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_CUBE_MAP_POSITIVE_X + side, cubes[n], 0)
        gl.clear(gl.DEPTH_BUFFER_BIT)
        const m = []
        for (let c = 0; c < 4; c++) {
          const of = v => c < 3 ? v[c] : -(v[0] * x + v[1] * y + v[2] * z)
          m.push(of(r), of(u), -of(f) * k + (c === 3 ? by : 0), of(f))
        }
        gl.uniformMatrix4fv(caster.m, false, m)
        some(ends[0], ends[1])
        some(ends[2], ends[3])
      })
    })
    gl.bindFramebuffer(gl.FRAMEBUFFER, null)
  }
  // Adds every light in view to what is drawn.
  function shine(m, roofed) {
    gl.useProgram(lamp.made)
    gl.uniformMatrix4fv(lamp.m, false, m)
    gl.enable(gl.BLEND)
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_COLOR) // where lights meet, nearer to full brightness, never past it
    gl.depthMask(false)
    gl.depthFunc(gl.EQUAL)
    const row = k => [m[k], m[4 + k], m[8 + k], m[12 + k]], w = row(3)
    const edges = [0, 1].flatMap(k => [1, -1].map(sign => row(k).map((v, c) => w[c] + sign * v))).concat([w])
    shone.forEach(({ light: { x, y, z, range, color, brightness, aim, cone, soft }, ends }, n) => {
      if (edges.some(([a, b, c, d]) => a * x + b * y + c * z + d < -range * Math.hypot(a, b, c))) return
      gl.bindTexture(gl.TEXTURE_CUBE_MAP, cubes[n])
      gl.uniform3f(lamp.at, x, y, z)
      gl.uniform3fv(lamp.glow, color.map(v => v * brightness * POWER))
      gl.uniform1f(lamp.range, range)
      gl.uniform1f(lamp.cone, aim ? cone : -2)
      if (aim) {
        gl.uniform1f(lamp.soft, soft)
        gl.uniform3fv(lamp.aim, aim)
      }
      gl.uniform1i(lamp.painting, 0)
      some(ends[0], ends[roofed ? 3 : 2])
      if (ends[4] === ends[3]) return
      gl.uniform1i(lamp.painting, 1)
      some(ends[3], ends[4])
    })
    gl.depthFunc(gl.LESS)
    gl.depthMask(true)
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
    gl.disable(gl.BLEND)
  }

  // ---------------------------------------------------------------- Camera
  function fit() {
    if (!L) return
    const b = [0, 1, 2, 3].map(k => Math[k % 2 ? 'max' : 'min'](...L.spaces.map(s => s.box[k])) * T)
    const tall = canvas.clientHeight / Math.max(1, canvas.clientWidth)
    Object.assign(cam, { x: (b[0] + b[1]) / 2, y: 0, z: (b[2] + b[3]) / 2, yaw: 0.35, pitch: 0.95,
      dist: Math.max((b[1] - b[0]) * Math.max(tall, 0.6), b[3] - b[2]) * 1.15 })
    redraw()
  }
  // Stand in a room, on the tile nearest its middle that is kept clear of props.
  function walk(name) {
    const s = L.spaces.find(o => o.name === name) || L.spaces[0]
    const mid = [(s.box[0] + s.box[1]) / 2, (s.box[2] + s.box[3]) / 2]
    let best = Infinity
    const clear = new Set(L.props.filter(p => p.room === s.name && p.kind === 'clear').map(p => `${p.i},${p.j}`))
    for (const [key, who] of walls.owner) {
      if (who !== s.name || clear.size && !clear.has(key)) continue
      const [i, j] = key.split(',').map(Number), far = Math.hypot(i + 0.5 - mid[0], j + 0.5 - mid[1])
      if (far < best) { best = far; cam.x = (i + 0.5) * T; cam.z = (j + 0.5) * T }
    }
    Object.assign(cam, { y: EYE + (heightAt(cam.x, cam.z) || 0), yaw: 0, pitch: 0, dist: 0 })
    redraw()
  }
  // The floor's height at a point, a slope on stairs; undefined off the map.
  function heightAt(x, z) {
    const at = [x / T, z / T]
    const inside = shape => shape.every((p, k) => { // points in order, so always on the same side
      const q = shape[(k + 1) % shape.length]
      return (q[0] - p[0]) * (at[1] - p[1]) - (q[1] - p[1]) * (at[0] - p[0]) >= -1e-6
    })
    const here = ground.get(at.map(Math.floor).join())?.find(t => !t.shape || inside(t.shape))
    if (!here || !here.stairs) return here?.y
    const { axis, a0, a1, y0, y1 } = here.stairs
    return y0 + (y1 - y0) * Math.max(0, Math.min(1, (at[axis === 'x' ? 0 : 1] - a0) / (a1 - a0)))
  }
  // Walk by dx, dz, kept REACH from every wall: running into one slides you along it.
  function stride(dx, dz) {
    const far = Math.hypot(dx, dz), steps = Math.ceil(far / 0.5), reach = far + 2 * REACH
    const near = solids.filter(([ax, az, bx, bz]) => Math.min(ax, bx) < cam.x + reach && Math.max(ax, bx) > cam.x - reach
      && Math.min(az, bz) < cam.z + reach && Math.max(az, bz) > cam.z - reach)
    for (let n = 0; n < steps; n++) {
      cam.x += dx / steps
      cam.z += dz / steps
      for (const [ax, az, bx, bz] of [...near, ...near]) { // twice, for corners
        const ux = bx - ax, uz = bz - az
        const t = Math.max(0, Math.min(1, ((cam.x - ax) * ux + (cam.z - az) * uz) / (ux * ux + uz * uz)))
        const ox = cam.x - ax - ux * t, oz = cam.z - az - uz * t, off = Math.hypot(ox, oz)
        if (off >= REACH || !off) continue
        cam.x += ox / off * (REACH - off)
        cam.z += oz / off * (REACH - off)
      }
    }
    cam.y = EYE + (heightAt(cam.x, cam.z) ?? cam.y - EYE)
  }
  function move(dt) {
    const has = (...names) => names.some(n => keys.has(n)) ? 1 : 0
    const ahead = has('w', 'arrowup') - has('s', 'arrowdown'), side = has('d', 'arrowright') - has('a', 'arrowleft')
    const speed = (walking() ? 24 : cam.dist * 0.7) * (keys.has('shift') ? 2.5 : 1) * dt / (Math.hypot(ahead, side) || 1)
    const dx = (Math.sin(cam.yaw) * ahead + Math.cos(cam.yaw) * side) * speed
    const dz = (-Math.cos(cam.yaw) * ahead + Math.sin(cam.yaw) * side) * speed
    if (walking()) return stride(dx, dz)
    cam.x += dx
    cam.z += dz
    cam.y = Math.max(-20, cam.y + (has('e') - has('q')) * cam.dist * 0.5 * dt)
  }

  function redraw() {
    if (!queued) { queued = true; requestAnimationFrame(draw) }
  }
  function draw(now) {
    queued = false
    if (root.hidden || !L) return
    if (keys.size) {
      move(Math.min(0.05, last ? (now - last) / 1000 : 0))
      last = now
      redraw()
    } else last = 0
    const w = canvas.clientWidth, h = canvas.clientHeight, ratio = devicePixelRatio || 1
    if (canvas.width !== Math.round(w * ratio) || canvas.height !== Math.round(h * ratio)) {
      canvas.width = Math.round(w * ratio)
      canvas.height = Math.round(h * ratio)
    }
    const night = lighting && shone.length > 0, roofed = roofs || walking()
    if (night && stale) castShadows()
    gl.viewport(0, 0, canvas.width, canvas.height)
    gl.clearColor(...night ? NIGHT_SKY : walking() ? SKY : PAPER, 1)
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
    const [sy, cy, sp, cp] = [Math.sin(cam.yaw), Math.cos(cam.yaw), Math.sin(cam.pitch), Math.cos(cam.pitch)]
    const f = [sy * cp, -sp, -cy * cp], r = [cy, 0, sy], u = [sy * sp, cp, -cy * sp]
    const eye = [cam.x - f[0] * cam.dist, cam.y - f[1] * cam.dist, cam.z - f[2] * cam.dist]
    const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
    const near = walking() ? 0.3 : Math.max(1, cam.dist / 100), far = cam.dist * 4 + 2000
    const zoom = 1 / Math.tan((walking() ? 70 : 50) * Math.PI / 360), k = (far + near) / (near - far)
    // View then projection, by columns.
    const m = []
    for (let c = 0; c < 4; c++) {
      const of = v => c < 3 ? v[c] : -dot(v, eye), deep = -of(f)
      m.push(of(r) * zoom * h / w, of(u) * zoom, deep * k + (c === 3 ? 2 * far * near / (near - far) : 0), -deep)
    }
    const [casts, matte, solid, lines, roof, glass, bars, panes, rays, dots, pictures] = parts
    const tint = (color, a = 1) => gl.uniform4f(plain.tint, ...color, a), DAY = [1, 1, 1], dim = night ? MOON : DAY
    gl.useProgram(plain.made)
    gl.uniformMatrix4fv(plain.m, false, m)
    gl.uniform1i(plain.mode, 0)
    tint(dim)
    gl.drawArrays(gl.TRIANGLES, 0, casts)
    tint(night ? NIGHT_BRASS : DAY)
    gl.drawArrays(gl.TRIANGLES, casts, matte - casts)
    tint(dim)
    if (roofed) {
      gl.drawArrays(gl.TRIANGLES, lines, roof - lines)
      gl.drawArrays(gl.LINES, glass, bars - glass)
    }
    if (pictures > dots) {
      gl.useProgram(canvases.made)
      gl.uniformMatrix4fv(canvases.m, false, m)
      gl.uniform4f(canvases.tint, ...dim, 1)
      gl.drawArrays(gl.TRIANGLES, dots, pictures - dots)
    }
    if (night) shine(m, roofed)
    gl.useProgram(plain.made)
    tint(DAY)
    gl.drawArrays(gl.TRIANGLES, matte, solid - matte)
    gl.drawArrays(gl.LINES, solid, lines - solid)
    gl.enable(gl.BLEND)
    gl.depthMask(false)
    tint(night ? NIGHT_GLASS : DAY, night ? 0.25 : 0.35)
    if (roofed) gl.drawArrays(gl.TRIANGLES, roof, glass - roof)
    gl.drawArrays(gl.TRIANGLES, bars, panes - bars)
    gl.depthMask(true)
    gl.disable(gl.BLEND)
    if (dots > panes) {
      gl.disable(gl.DEPTH_TEST)
      tint(DAY)
      gl.drawArrays(gl.LINES, panes, rays - panes)
      gl.uniform1i(plain.mode, 1)
      gl.drawArrays(gl.POINTS, rays, dots - rays)
      gl.enable(gl.DEPTH_TEST)
    }
    const inside = walking() && walls.owner.get(`${Math.floor(cam.x / T)},${Math.floor(cam.z / T)}`)
    for (const { el, room, home, far = 60, n, x, y, z } of tags) {
      const at = row => m[row] * x + m[4 + row] * y + m[8 + row] * z + m[12 + row], deep = at(3)
      el.hidden = deep <= 0 || (room ? walking() : n ? !walking() || deep > 22 || (cam.x - x) * n[0] + (cam.z - z) * n[1] < 0 : walking() ? home !== inside || deep > far : deep > 260)
      if (el.hidden) continue
      el.style.transform = `translate(${(at(0) / deep + 1) / 2 * w}px, ${(1 - at(1) / deep) / 2 * h}px) translate(-50%, -50%)`
    }
  }

  // ---------------------------------------------------------------- Input
  canvas.oncontextmenu = e => e.preventDefault()
  canvas.onpointerdown = e => {
    document.activeElement?.blur() // so the keys steer the camera, not a field
    canvas.setPointerCapture(e.pointerId)
    let [x, y] = [e.clientX, e.clientY]
    const pan = !walking() && (e.button === 2 || e.shiftKey)
    canvas.onpointermove = e => {
      const dx = e.clientX - x, dy = e.clientY - y
      ;[x, y] = [e.clientX, e.clientY]
      if (pan) {
        const by = cam.dist / canvas.clientHeight
        cam.x -= (Math.cos(cam.yaw) * dx + Math.sin(cam.yaw) * dy) * by
        cam.z -= (Math.sin(cam.yaw) * dx - Math.cos(cam.yaw) * dy) * by
      } else {
        cam.yaw -= dx * 0.005
        cam.pitch = walking() ? Math.max(-1.4, Math.min(1.4, cam.pitch - dy * 0.005)) : Math.max(0.08, Math.min(1.55, cam.pitch + dy * 0.005))
      }
      redraw()
    }
    canvas.onpointerup = canvas.onpointercancel = () => { canvas.onpointermove = null }
  }
  canvas.addEventListener('wheel', e => {
    e.preventDefault()
    if (!walking()) cam.dist = Math.max(20, Math.min(4000, cam.dist * Math.exp(e.deltaY * 0.0015)))
    redraw()
  }, { passive: false })
  const STEER = new Set(['w', 'a', 's', 'd', 'q', 'e', 'arrowup', 'arrowdown', 'arrowleft', 'arrowright', 'shift'])
  addEventListener('keydown', e => {
    const key = e.key.toLowerCase()
    if (root.hidden || !STEER.has(key) || e.metaKey || e.ctrlKey || /INPUT|SELECT/.test(e.target.tagName)) return
    if (key.startsWith('arrow')) e.preventDefault()
    keys.add(key)
    redraw()
  })
  addEventListener('keyup', e => keys.delete(e.key.toLowerCase()))
  addEventListener('blur', () => keys.clear())
  new ResizeObserver(redraw).observe(canvas)

  return { update, fit, walk, heightAt, cam, art: on => { art = on }, paintings: on => { paintings = on }, props: on => { props = on }, sightlines: on => { sightlines = on }, examples: on => { examples = on }, roofs: on => { roofs = on }, lighting: on => { lighting = on }, gizmos: on => { gizmos = on }, glazing: on => { glazing = on } }
}
