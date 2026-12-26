// The 3D view: the parts GridBuilder makes (floors, walls, lintels, posts,
// ceilings), with stepped walls made flat and roofs of many kinds, drawn with Three.js (vendor/three). Studs, y up, north = -z.
//
//
//   const scene = createScene(element, onPick, G)   G: createGenerator's (generator.mjs), for the sizes of things
//   scene.update(layout, step, selected) // layout with .walls, .floors, .roofs, .props, .examples, .lights, .hung, .spots, .crafts and .sight: the generator's
//     scene.fit()   scene.walk(name)
//   scene.art(on)         shows or hides the paintings hung on the walls (layout.hung), their images from /art/<id>
//   scene.paintings(on)   shows or hides the painting grid on the walls
//   scene.props(on)       and the prop grid on the floors
//   scene.sightlines(on)  and how much of the ways can see each tile, in its place
//   scene.examples(on)    and the example props standing on it
//
//   scene.lighting(on)    lights the scene with its room lights alone, at night, each casting shadows
//   scene.textures(on)    puts each room's own floor, walls and ceiling on it, with their colours (looks.mjs); off: the map's colours
//   scene.trim(on)        shows or hides the trim (layout.trim): skirting, cornices, door frames, rugs and so on
//   scene.signs(on)       and the signs in the doorways (layout.signs)
//   scene.locks(on)       and the locked doors (layout.locks); scene.keys(on): their keys, with the paintings before them taken down
//   scene.audio(on)       marks every speaker's emitter (layout.speakers), with its name; rings as the light gizmos'
//   scene.glazing(on)     colours the glass by its kind, with its label
//   scene.gizmos(on)      marks every light, seen through walls: a dot, a line down to the floor,
//                         and a ring as far as it reaches there for those of the selected space
//   scene.roofs(on)       and the roofs; when walking they always show, as the ceilings
//
// The camera looks at a pivot from a distance; walking is a distance of 0.
import * as THREE from '/vendor/three/three.module.js'
import { spaced } from '/hunt_words.mjs'
import { CARVINGS, FINISHES, GLASS, GREY, SKINS } from '/looks.mjs'
import { EYE } from '/avatar.mjs'

THREE.ColorManagement.enabled = false // colours are shown as they are written

// A frame's surface, from its recipe (a design's texture, in Frames.lua); drawn, so that every one can differ.
const FRAMING = `
    uniform highp sampler2D recipes;
    float dice(vec2 p) { p = fract(p * vec2(.1031, .1130)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x * 7.13); }
    float cloud(vec2 p) {
      vec2 i = floor(p), f = fract(p);
      f = f * f * (3. - 2. * f);
      return mix(mix(dice(i), dice(i + vec2(1, 0)), f.x), mix(dice(i + vec2(0, 1)), dice(i + vec2(1, 1)), f.x), f.y);
    }
    float clouds(vec2 p) { return cloud(p) * .55 + cloud(p * 2.1 + 7.) * .3 + cloud(p * 4.3 + 19.) * .15; }
    float cracks(vec2 p) { // how near the line between two cells
      vec2 i = floor(p), f = fract(p);
      float one = 9., two = 9.;
      for (int x = -1; x < 2; x++) for (int y = -1; y < 2; y++) {
        vec2 c = vec2(x, y), o = c + vec2(dice(i + c), dice(i + c + 41.)) - f;
        float d = dot(o, o);
        if (d < one) { two = one; one = d; } else two = min(two, d);
      }
      return 1. - smoothstep(.02, .14, sqrt(two) - sqrt(one));
    }
    // Along (1 a repeat) and across (0 to 1) the carved band: -1 cut deep to 1 standing proud.
    float carved(int kind, float a, float t) {
      float f = fract(a), d = abs(f - .5) * 2., wave = sin(6.2832 * a);
      if (kind == 1) return sin(6.2832 * (a + t));
      if (kind == 2) return 1. - 2. * pow(abs(wave), 3.);
      if (kind == 3) return smoothstep(.55, .45, d) * 2. - 1.;
      if (kind == 4) return (f < .5) == (t < .5) ? .8 : -.8;
      if (kind == 5) return (t < 1. - d * d ? .9 - 1.6 * smoothstep(.12, 0., abs(f - .5)) : -.9);
      if (kind == 6) { float r = length(vec2(d * 1.15, (t - .5) * 2.)); return r < .8 ? 1. - r : r < 1. ? -1. : 0.; }
      if (kind == 7) return 1. - 2. * smoothstep(.1, .3, abs(t - .5 - .3 * wave));
      return 1. - 2. * smoothstep(.12, .32, abs(t - .15 - .7 * d));
    }
    vec3 framed(vec3 tone, vec3 s, float blur) {
      int row = int(-s.z - 1.5);
      float charred = clamp((fract(-s.z - 1.5) - .5) / .4, 0., 1.); // by fire (blacken)
      vec4 a = texelFetch(recipes, ivec2(0, row), 0), b = texelFetch(recipes, ivec2(1, row), 0), c = texelFetch(recipes, ivec2(2, row), 0);
      int finish = int(a.x + .5), carving = int(a.w + .5);
      vec2 p = s.xy / a.y + vec2(mod(c.w, 100.), floor(c.w / 100.));
      float much = a.z, sharp = 1. - smoothstep(.04, .2, blur), light = 0., worn = 0.;
      if (finish == 0) { // leaf laid in squares, its joints rubbed
        vec2 q = p * vec2(1.3, 2.2), f = abs(fract(q) - .5);
        light = (dice(floor(q)) - .5) * .35 + (clouds(p * 5.) - .5) * .25;
        worn = smoothstep(.44, .5, max(f.x, f.y)) * step(.35, cloud(p * 6.)) * .8;
      } else if (finish == 1) worn = smoothstep(.62 - .14 * much, .72, clouds(p * vec2(2.2, 5.)));
      else if (finish == 2) { worn = cracks(p * 10. + clouds(p * 6.) * 1.2) * smoothstep(.34, .6, clouds(p * 2.)) * .7; light = (clouds(p * 1.5) - .5) * .4; }
      else if (finish == 3) { float g = clouds(p * vec2(1.1, 17.)); light = (g - .5) * .9; worn = smoothstep(.6, .72, cloud(p * vec2(2.5, 42.))) * .6; }
      else if (finish == 4) { float g = clouds(p * 2.3); light = sin(g * 34.) * .22; worn = smoothstep(.62, .8, cloud(p * 6.)) * .5; }
      else if (finish == 5) light = sin(p.x * 11. + clouds(p * vec2(1.5, 3.)) * 9.) * .24 + (cloud(p * vec2(2., 30.)) - .5) * .2;
      else if (finish == 6) { worn = smoothstep(.6 - .1 * much, .64 - .1 * much, clouds(p * 4.5)); light = (cloud(p * vec2(2., 24.)) - .5) * .15; }
      else if (finish == 7) light = (cloud(p * vec2(1.6, 38.)) - .5) * .5 + (clouds(p * 1.7) - .5) * .35;
      else { float g = dice(floor(p * 26.)); worn = step(.9 - .06 * much, g) * .9; light = (clouds(p * 2.) - .5) * .25; }
      tone *= 1. + light * much * mix(.35, 1., sharp);
      tone = mix(tone, c.rgb * .9 * (1. - .93 * charred), clamp(worn * (.35 + .55 * much) * mix(.4, 1., sharp), 0., 1.));
      float t = (s.y - b.y) / (b.z - b.y);
      if (carving > 0 && t > 0. && t < 1.) {
        float seen = 1. - smoothstep(.2, .5, blur / b.x);
        tone *= 1. + seen * (.38 * carved(carving, s.x / b.x, t) - .05) * smoothstep(0., .08, min(t, 1. - t));
      }
      return min(vec3(1.), tone);
    }`

// The camera and what moves it, for any scene. cam: its pivot x, y, z, where it looks, and dist studs away from the pivot; 0: walking.
// cam.back: how far behind the pivot the eye is when walking. cam.tap(event), if there is one, is told of clicks. stride(dx, dz), if there is one, walks it: else wish() says where to; draw(dt) draws the scene, dt seconds after the last frame when something is moving.
export function steer(root, canvas, cam, stride, draw) {
  const keys = new Set(), walking = () => cam.dist === 0
  let queued = false, last = 0, tapped = false // tapped: Space went down since the last step, however short
  const has = (...names) => names.some(n => keys.has(n)) ? 1 : 0
  // Which way the keys say, 1 long at most, and whether to jump.
  function wish() {
    const ahead = has('w', 'arrowup') - has('s', 'arrowdown'), side = has('d', 'arrowright') - has('a', 'arrowleft'), long = Math.hypot(ahead, side) || 1
    return { x: (Math.sin(cam.yaw) * ahead + Math.cos(cam.yaw) * side) / long, z: (-Math.cos(cam.yaw) * ahead + Math.sin(cam.yaw) * side) / long, jump: tapped || !!has(' ') }
  }
  function move(dt) {
    if (walking() && !stride) return
    const speed = (walking() ? cam.pace || 24 : cam.dist * 0.7) * (keys.has('shift') && !(walking() && cam.pace) ? 2.5 : 1) * dt // cam.pace: walks at just this
    const { x, z } = wish(), dx = x * speed, dz = z * speed
    if (walking()) return stride(dx, dz)
    cam.x += dx
    cam.z += dz
    cam.y = Math.max(-20, cam.y + (has('e') - has('q')) * cam.dist * 0.5 * dt)
  }
  function redraw() {
    if (!queued) { queued = true; requestAnimationFrame(frame) }
  }
  function frame(now) {
    queued = false
    if (root.hidden) { last = 0; return }
    const dt = Math.min(0.05, last ? (now - last) / 1000 : 0)
    if (keys.size) move(dt)
    const more = draw(dt) // true: something in it moves by itself
    if (dt) tapped = false
    last = keys.size || more ? now : 0
    if (last) redraw()
  }
  // Where whoever walks inside sees from, which way, and what is up on their screen.
  const seeing = () => { const [a, b] = [cam.yaw, cam.pitch], [s, c] = [Math.sin(b), Math.cos(b)]; return { at: [cam.x, cam.y, cam.z], look: [Math.sin(a) * c, -s, -Math.cos(a) * c], up: [Math.sin(a) * s, c, -Math.cos(a) * s] } }
  // Puts the eye away from the pivot, looking at it.
  function look(eye, aspect) {
    const [up, side, roll] = cam.shake || [0, 0, 0] // radians (first_person.mjs); cam.widen: degrees wider than usual
    eye.rotation.set(-cam.pitch + up, -cam.yaw + side, roll, 'YXZ')
    eye.position.set(0, 0, cam.dist || cam.back || 0).applyEuler(eye.rotation).add(cam)
    Object.assign(eye, { fov: walking() ? 70 + (cam.widen || 0) : 50, aspect, near: walking() ? 0.3 : Math.max(1, cam.dist / 100), far: cam.dist * 4 + 2000 })
    eye.updateProjectionMatrix()
  }

  canvas.oncontextmenu = e => e.preventDefault()
  canvas.onpointerdown = e => {
    document.activeElement?.blur() // so the keys steer the camera, not a field
    if (document.pointerLockElement) return // the mouse looks round by itself (first_person.mjs)
    canvas.setPointerCapture(e.pointerId)
    let [x, y] = [e.clientX, e.clientY], far = 0
    const pan = !walking() && (e.button === 2 || e.shiftKey)
    canvas.onpointermove = e => {
      const dx = e.clientX - x, dy = e.clientY - y
      ;[x, y] = [e.clientX, e.clientY]
      far += Math.abs(dx) + Math.abs(dy)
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
    canvas.onpointerup = canvas.onpointercancel = e => {
      canvas.onpointermove = null
      if (e.type === 'pointerup' && e.button === 0 && !pan && far < 5) cam.tap?.(e) // a click, not a drag
    }
  }
  canvas.addEventListener('wheel', e => {
    e.preventDefault()
    if (!walking()) cam.dist = Math.max(20, Math.min(4000, cam.dist * Math.exp(e.deltaY * 0.0015)))
    redraw()
  }, { passive: false })
  const STEER = new Set(['w', 'a', 's', 'd', 'q', 'e', 'arrowup', 'arrowdown', 'arrowleft', 'arrowright', 'shift', ' '])
  addEventListener('keydown', e => {
    const key = e.key.toLowerCase()
    if (root.hidden || !STEER.has(key) || e.metaKey || e.ctrlKey || /INPUT|SELECT/.test(e.target.tagName)) return
    if (key === ' ' && !(walking() && !stride)) return // jumps; elsewhere it is the buttons'
    if (key.startsWith('arrow') || key === ' ') e.preventDefault()
    if (key === ' ' && !e.repeat) tapped = true
    keys.add(key)
    redraw()
  })
  addEventListener('keyup', e => keys.delete(e.key.toLowerCase()))
  addEventListener('blur', () => keys.clear())
  new ResizeObserver(redraw).observe(canvas)
  return { walking, redraw, look, wish, seeing }
}

export function createScene(root, onPick, G) {
  const { ALCOVE, CRAFTS, FIXTURES, HANG, LEAF, OUTSIDE, PROPS, ROLES, SIGN, SPEAKER, WINDOW, finishOf, frameFaces, paintingGrid, roofSkin } = G
  const canvas = root.querySelector('canvas'), labels = root.querySelector('.labels')
  let renderer
  try { renderer = new THREE.WebGLRenderer({ canvas, antialias: true }) } catch { return null } // no WebGL
  renderer.outputColorSpace = THREE.LinearSRGBColorSpace
  const APART = 0.06 // studs between surfaces that would else share a plane, and flicker: roofs over walls and doorways; under them, in shares of it, round posts, angled walls, square posts and walls
  const WALL = 1 // studs: wall thickness
  const FRAME = [0.15, 0.14, 0.13], SILL = [0.75, 0.72, 0.67] // windows
  const STAIR = [0.8, 0.78, 0.74]
  const NIGHT_SKY = [0.03, 0.04, 0.08], MOON = [0.09, 0.11, 0.17], NIGHT_GLASS = [0.2, 0.24, 0.32], NIGHT_BRASS = [0.4, 0.38, 0.35]
  const CAN = [0.2, 0.19, 0.18] // spotlights
  const SOUND = [0.35, 0.95, 0.75] // audio locations
  const TORCH_POWER = 0.35 // of the flashlight, by its brightness in the game
  const FIRE_POWER = 1.35 // of the flamethrower's light, by its brightness in the game, measured in Studio
  const POWER = 2.4, NEAR = 0.5, SHARP = 256 // of the lights: how strong, where shadows start (studs), a shadow map's size
  const PANE = [0.6, 0.78, 0.88], BAR = [0.3, 0.34, 0.38], PAPER = [0.969, 0.957, 0.933], SKY = [0.72, 0.84, 0.93]
  // Sightlines: from seen by nearly nothing to seen from 400 studs of way and more.
  const HEAT = [[0.3, 0.66, 0.36], [0.96, 0.84, 0.32], [0.86, 0.26, 0.2]], HIDDEN = [0.27, 0.45, 0.85]
  const PIXELS = 384 // each painting's image is kept this many each way
  const PROP = { wall: [0.25, 0.68, 0.38], open: [0.24, 0.5, 0.86], clear: [0.93, 0.66, 0.27], kept: [0.55, 0.4, 0.75] }

  const CORNERS = [0, 0, 1, 0, 1, 1, 0, 0, 1, 1, 0, 1] // a face's two triangles

  // ---------------------------------------------------------------- Materials
  const CHAR = [0.05, 0.045, 0.04] // BurnConfig's: what a painting's colours turn to
  // Surfaces all place a corner alike, so the lights can draw over them.
  const VERTEX = `
    attribute vec3 color, skin;
    varying vec3 v, w, s;
    invariant gl_Position;
    void main() { v = color; w = position; s = skin; gl_Position = projectionMatrix * viewMatrix * vec4(position, 1.); }`
  // A painting: v is where on which image. Bare canvas until that one has loaded. s: how charred it is, and how much of it has burnt through.
  const PICTURE = `
    uniform sampler2DArray art;
    varying vec3 s;
    float speck(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
    float patches(vec2 p) {
      vec2 i = floor(p), f = fract(p);
      f *= f * (3. - 2. * f);
      return mix(mix(speck(i), speck(i + vec2(1., 0.)), f.x), mix(speck(i + vec2(0., 1.)), speck(i + 1.), f.x), f.y);
    }
    vec3 base() {
      if (s.y > 0. && (s.y >= 1. || patches(v.xy * 9. + v.z) * .7 + patches(v.xy * 31.) * .3 < s.y)) discard;
      vec4 image = texture(art, vec3(v.xy, floor(v.z + .5)));
      return mix(mix(vec3(.8, .77, .7), image.rgb, image.a), vec3(${CHAR.join()}), s.x);
    }`
  // The rest: its colour, with a texture over it if it has one: s is where on which of them, or -1.
  // Below -1.5 it is a painting's frame: s is then studs along it, studs in from its edge, and which row of the frames' recipes, from -2 down.
  const COLORED = `
    uniform sampler2DArray skins;
    varying vec3 s;
    ${FRAMING}
    vec4 look() {
      vec4 image = texture(skins, vec3(s.xy, max(0., floor(s.z + .5))));
      return s.z < -.5 ? vec4(1.) : image;
    }
    vec3 base() {
      vec2 blur = fwidth(s.xy);
      if (s.z < -1.5) return framed(v, s, max(blur.x, blur.y));
      return min(vec3(1.), v * look().rgb);
    }`
  const sheets = { value: null }, skins = { value: null }, recipes = { value: null } // the paintings' images, the textures, and what is on each frame
  // The flashlight of whoever walks inside. It casts no shadows: it is so near the eye that they would all be out of sight.
  // Its numbers are FlashlightConfig's: how strong, how wide and how far its beam and its halo are; it is dimmer on what is close, more so on paintings.
  const torch = { on: { value: false }, at: { value: new THREE.Vector3() }, to: { value: new THREE.Vector3(0, 0, -1) }, glow: { value: new THREE.Color() }, beam: { value: new THREE.Vector3() }, halo: { value: new THREE.Vector3() }, dim: { value: new THREE.Vector4() },
    set({ glow, beam, halo, dim }) { const wide = ([much, angle, far]) => [much, Math.cos(angle * Math.PI / 360), far]; torch.glow.value.setRGB(...glow); torch.beam.value.set(...wide(beam)); torch.halo.value.set(...wide(halo)); torch.dim.value.set(...dim) } }
  // The light of their flamethrower: one at its nozzle and one in the stream, as PointLights without shadows; then of the two nearest things that burn (burn_view.mjs). at: where, and how far it shines; glow: its colour, as strong as it is.
  const FIRES = 4, fire = { at: { value: Array.from({ length: FIRES }, () => new THREE.Vector4()) }, glow: { value: Array.from({ length: FIRES }, () => new THREE.Vector3()) } }
  const TORCH = `
    uniform vec4 fireAt[${FIRES}];
    uniform vec3 fireGlow[${FIRES}];
    vec3 firelight() {
      vec3 much = vec3(0.), n = normalize(cross(dFdx(w), dFdy(w)));
      for (int k = 0; k < ${FIRES}; k++) {
        if (fireAt[k].w <= 0.) continue;
        vec3 to = fireAt[k].xyz - w;
        float far = length(to), fade = max(0., 1. - far / max(fireAt[k].w, .01));
        much += fireGlow[k] * fade * fade * (.2 + .8 * max(0., dot(n, to) / max(far, .01)));
      }
      return much * ${FIRE_POWER.toFixed(2)};
    }
    // Light adds up as it does in Roblox: before it is turned into what a screen shows.
    vec3 withFire(vec3 lit) { return pow(pow(lit, vec3(2.2)) + firelight(), vec3(1. / 2.2)); }
    uniform bool torchOn;
    uniform vec3 torchAt, torchTo, torchGlow, torchBeam, torchHalo;
    uniform vec4 torchDim;
    vec3 torchlight(float art) {
      if (!torchOn) return vec3(0.);
      vec3 n = normalize(cross(dFdx(w), dFdy(w))), to = torchAt - w;
      float far = length(to), slant = max(0., dot(n, to) / far), ahead = dot(-to, torchTo) / far;
      vec2 fade = max(vec2(0.), 1. - far / vec2(torchBeam.z, torchHalo.z));
      float much = torchBeam.x * smoothstep(torchBeam.y, mix(torchBeam.y, 1., .6), ahead) * fade.x * fade.x + torchHalo.x * smoothstep(torchHalo.y, 1., ahead) * fade.y * fade.y;
      much *= mix(torchDim.y, 1., smoothstep(torchDim.x, torchDim.z, far)) * mix(1., torchDim.w, art);
      return 1. - exp(-torchGlow * much * ${TORCH_POWER.toFixed(2)} * (.2 + .8 * slant));
    }`
  const surface = (look, more, alpha = '1.') => new THREE.ShaderMaterial({ vertexShader: VERTEX, uniforms: { tint: { value: new THREE.Color(1, 1, 1) }, opacity: { value: 1 }, art: sheets, skins, recipes, torchOn: torch.on, torchAt: torch.at, torchTo: torch.to, torchGlow: torch.glow, torchBeam: torch.beam, torchHalo: torch.halo, torchDim: torch.dim, fireAt: fire.at, fireGlow: fire.glow }, ...more,
    fragmentShader: `varying vec3 v, w; uniform vec3 tint; uniform float opacity; ${look} ${TORCH}
    void main() { gl_FragColor = vec4(base() * min(vec3(1.2), withFire(tint + torchlight(${look === PICTURE ? '1.' : '0.'}))), ${alpha}); }` })
  const matter = surface(COLORED), brass = surface(COLORED), canvases = surface(PICTURE)
  const colored = { vertexColors: true }, over = { ...colored, transparent: true, depthTest: false, depthWrite: false } // over: seen through walls
  const bright = surface(COLORED), outline = new THREE.LineBasicMaterial(colored), bar = new THREE.LineBasicMaterial(colored)
  const pane = surface(COLORED, { transparent: true, depthWrite: false }, 'opacity * look().a * (s.z < -.5 ? 1. : 1.6)'), ray = new THREE.LineBasicMaterial(over)
  const dot = new THREE.ShaderMaterial({ transparent: true, depthTest: false, depthWrite: false, // round, with a dark rim
    vertexShader: `attribute vec3 color; varying vec3 v;
    void main() { v = color; gl_Position = projectionMatrix * viewMatrix * vec4(position, 1.); gl_PointSize = clamp(1400. / gl_Position.w, 14., 34.); }`,
    fragmentShader: `varying vec3 v;
    void main() {
      float off = length(gl_PointCoord - .5);
      if (off > .5) discard;
      gl_FragColor = vec4(off > .34 ? vec3(.1) : v, 1.);
    }` })
  // What one light adds: less with distance, as a Roblox PointLight, and at a slant, and none in shadow.
  // Three's own lights can't do this many: each surface takes about 16 shadows at most, and a level has 200 lights and more.
  const lamp = (look, uniforms) => new THREE.ShaderMaterial({ vertexShader: VERTEX, uniforms: { ...uniforms, art: sheets, skins, recipes },
    transparent: true, depthWrite: false, depthFunc: THREE.EqualDepth,
    blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcColorFactor, // where lights meet, nearer to full brightness, never past it
    fragmentShader: `
    varying vec3 v, w;
    uniform vec3 at, glow, aim;
    uniform float range, cone, soft; // a spotlight's; cone -2: it shines all round
    uniform samplerCubeShadow shadow;
    ${look}
    void main() {
      vec3 n = normalize(cross(dFdx(w), dFdy(w))), to = at - w; // the way the surface faces, and to the light
      float far = length(to), slant = dot(n, to) / far;
      if (far >= range || slant <= 0.) discard;
      float beam = cone < -1. ? 1. : smoothstep(cone, soft, dot(-to, aim) / far);
      if (beam <= 0.) discard;
      vec3 from = w + n * (.12 + far * .012) - at; // a little off the surface, or it would shade itself
      vec3 side = normalize(cross(from, vec3(.31, .87, .39))), up = normalize(cross(side, from));
      const float near = ${NEAR.toFixed(2)};
      float lit = 0.;
      for (int k = 0; k < 4; k++) { // softer edges
        vec3 ray = from + (side * (k < 2 ? -1. : 1.) + up * (k % 2 == 0 ? -1. : 1.)) * far * .006;
        vec3 a = abs(ray);
        float deep = max(a.x, max(a.y, a.z)) * .985;
        lit += texture(shadow, vec4(ray, (range + near - 2. * range * near / deep) / (range - near) * .5 + .5)) * .25;
      }
      float fade = 1. - far * far / (range * range);
      gl_FragColor = vec4(base() * (1. - exp(-glow * fade * fade * beam * (.2 + .8 * slant) * lit)), 1.);
    }` })

  const world = new THREE.Scene(), eye = new THREE.PerspectiveCamera()
  eye.rotation.order = 'YXZ'
  // Every kind of thing is a stretch of one buffer: x, y, z, r, g, b for each corner, then its texture: across, down, which.
  const STRIDE = 9
  let position, color, skin
  const shape = (from, to, index = null) => {
    const made = new THREE.BufferGeometry()
    made.setAttribute('position', position)
    made.setAttribute('color', color)
    made.setAttribute('skin', skin)
    made.setIndex(index)
    made.setDrawRange(from, to - from)
    return made
  }
  const add = (Kind, material, from, to, order = 0, index = null) => {
    const thing = new Kind(shape(from, to, index), material)
    thing.frustumCulled = false
    thing.renderOrder = order
    if (to > from) world.add(thing)
    return thing
  }

  let L, T, walls, hatched, staged = [], solids = [], blocks = [], ground = new Map(), art = true, paintings = false, props = false, sightlines = false, examples = true, roofs = true, lighting = false, gizmos = false, glazing = false, textures = true, trim = true, signs = true, locks = true, keys = false, audio = false, shone = [], overhead = [], stale = false, // shone: the lights when lit; overhead: the roofs
     tags = [], shown = null
  const cam = { x: 0, y: 0, z: 0, yaw: 0, pitch: 1, dist: 600 }
  const { walking, redraw, look, wish, seeing } = steer(root, canvas, cam, null, draw)

  // ---------------------------------------------------------------- Geometry
  const rgb = hex => [1, 3, 5].map(k => parseInt(hex.slice(k, k + 2), 16) / 255)
  const mix = (a, b, t) => a.map((v, k) => v + (b[k] - v) * t)

  function update(layout, step, selected) {
    L = layout
    T = L.tile
    shown = [layout, step, selected]
    const ready = dress(), skinned = textures && ready
    if (ready && signs) letter()
    let out = new Float32Array(1 << 20), size = 0 // grows as needed
    const spaces = new Map(L.spaces.map(s => [s.name, s])), colors = new Map()
    for (const s of L.spaces) colors.set(s.name, s.name === selected ? [0.45, 0.65, 0.95] : rgb(s.color))
    // A colour may have a fourth number: which texture is on it. The colour is then what the texture is tinted to.
    const NAMES = Object.keys(SKINS), paints = new Map()
    const paint = (name, tone) => [...tone.map((v, c) => v / means.get(name)[c]), NAMES.indexOf(name)]
    // part: 0 a space's floor, 1 its walls; no space: the outside of the walls.
    const finish = (name, part) => {
      const key = name + part
      if (!paints.has(key)) {
        const s = spaces.get(name), [skin, tone] = s ? finishOf(s)[part] : OUTSIDE
        paints.set(key, paint(skin, name && name === selected ? colors.get(name) : rgb(tone)))
      }
      return paints.get(key)
    }
    // Where a point is on its texture: laid flat on floors, upright on walls, from the same origin for all so they line up.
    const NONE = [0, 0, -1], none = () => NONE
    const laid = (n, which = -1) => {
      if (which < 0) return none
      const tile = SKINS[NAMES[which]], over = Math.hypot(n[0], n[2])
      if (Math.abs(n[1]) > over) return p => [p[0] / tile, p[2] / tile, which]
      return p => [(p[0] * n[2] - p[2] * n[0]) / over / tile, -p[1] / tile, which]
    }
    const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    // One face: corner p and two edges, counterclockwise from its front.
    const room = floats => {
      if (size + floats <= out.length) return
      const more = new Float32Array(out.length * 2)
      more.set(out)
      out = more
    }
    const face = (p, a, b, color, shade) => {
      const on = laid(cross(a, b), color[3])
      for (let k = 0; k < 6; k++) {
        const u = CORNERS[k * 2], v = CORNERS[k * 2 + 1]
        vertex(p.map((at, c) => at + a[c] * u + b[c] * v), color, shade, on)
      }
    }
    const vertex = (p, color, shade = 1, on = none) => {
      room(STRIDE)
      out.set(p, size)
      for (let c = 0; c < 3; c++) out[size + 3 + c] = color[c] * shade
      out.set(on(p), size + 6)
      size += STRIDE
    }
    // A flat shape at height y, seen from above (up) or below.
    const flat = (points, y, color, up, shade = 1) => {
      const on = laid([0, 1, 0], color[3])
      for (let k = 2; k < points.length; k++) {
        for (const [x, z] of up ? [points[0], points[k], points[k - 1]] : [points[0], points[k - 1], points[k]]) vertex([x * T, y, z * T], color, shade, on)
      }
    }
    // A wall from a to b (studs), at any angle. color: one, or { right, left, a, b }: a colour for each side, seen from a, and each end.
    const h = WALL / 2
    const wall = ([ax, az], [bx, bz], y0, y1, color, half = h) => {
      const long = Math.hypot(bx - ax, bz - az), nx = -(bz - az) / long * half, nz = (bx - ax) / long * half
      const along = [bx - ax, 0, bz - az], over = [2 * nx, 0, 2 * nz], up = [0, y1 - y0, 0]
      const { right, left, a = right, b = right } = color.right ? color : { right: color, left: color }
      const side = 0.68 + 0.12 * Math.abs(nx) / half, end = 0.68 + 0.12 * Math.abs(nz) / half // lighter facing east or west
      face([ax + nx, y0, az + nz], along, up, right, side)
      face([ax - nx, y0, az - nz], up, along, left, side)
      face([bx - nx, y0, bz - nz], up, over, b, end)
      face([ax - nx, y0, az - nz], over, up, a, end)
      face([ax - nx, y1, az - nz], over, along, right, 1)
      face([ax - nx, y0, az - nz], along, over, right, 0.5)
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
    // Where an angled wall ends, a round post fills the joint. color: one, or a function of the way a side faces.
    const roundPost = (x, z, y0, y1, color, r = h) => {
      const facing = typeof color === 'function' ? color : () => color
      const ring = [...Array(16).keys()].map(k => [x + r * Math.cos(k * Math.PI / 8), z + r * Math.sin(k * Math.PI / 8)])
      ring.forEach(([px, pz], k) => {
        const [qx, qz] = ring[(k + 1) % 16]
        face([px, y0, pz], [0, y1 - y0, 0], [qx - px, 0, qz - pz], facing((px + qx) / 2 - x, (pz + qz) / 2 - z), 0.68 + 0.12 * Math.abs(Math.cos((k + 0.5) * Math.PI / 8)))
      })
      const top = ring.map(([px, pz]) => [px / T, pz / T])
      flat(top, y1, facing(0, 0), true)
      flat(top, y0, facing(0, 0), false, 0.5)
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
        const shade = skinned ? 1 : (i + j) % 2 ? 0.93 : 0.97, color = skinned ? finish(shown, 0) : colors.get(shown)
        if (floor === null) ; // stairs
        else if (shape) flat(shape, floor, color, true, shade)
        else face([i * T, floor, j * T], [0, 0, T], [T, 0, 0], color, shade)
      }
    }

    // Stairs: 1 stud up at a time.
    for (const { name, axis, a0, a1, b0, b1, y0, y1 } of L.stairs) {
      if (!painted.has(name)) continue
      const low = Math.min(y0, y1), steps = Math.abs(y1 - y0), deep = (a1 - a0) * T / steps, half = (b1 - b0) * T / 2
      for (let n = 0; n < steps; n++) {
        const tone = STAIR.map(v => v * (n % 2 ? 0.94 : 1)), from = a0 * T + n * deep, up = y1 > y0 ? n + 1 : steps - n, mid = b0 * T + half
        const at = a => axis === 'x' ? [a, mid] : [mid, a]
        wall(at(Math.max(from, a0 * T + 0.02)), at(Math.min(from + deep, a1 * T - 0.02)), low, low + up, skinned ? paint('MarbleFloor', tone) : tone, half)
      }
    }

    const colorOf = s => mix(colors.get(s.name), s.kind === 'Corridor' ? [0.45, 0.48, 0.52] : [0.55, 0.45, 0.35], 0.35)
    // A wall has the finish of the space on each side of it; right: going +x, the south side.
    const sided = (space, right, left) => skinned ? { right: finish(right, 1), left: finish(left, 1) } : colorOf(space)
    const by = (...tiles) => finish(tiles.map(t => walls.owner.get(t.join())).find(Boolean), 1)
    if (standing) for (const { axis, i, j, p, q, space, door, base, top, hole: window, alcove } of edges.values()) {
      const hole = window || alcove
      const y0 = door && door.index < openings ? door.height : base
      if (top <= y0) continue
      const x = axis === 'x', [ni, nj] = x ? [i + 1, j] : [i, j + 1]
      // Up to the posts, or into the middle of a round one.
      const from = posts.get(`${i},${j}`).round ? 0 : h, to = posts.get(`${ni},${nj}`).round ? 0 : h
      holed([i * T + (x ? from : 0), j * T + (x ? 0 : from)], [ni * T - (x ? to : 0), nj * T - (x ? 0 : to)], y0, top, x ? sided(space, q, p) : sided(space, p, q),
        hole ? [{ ...hole, from: hole.from - from, to: Math.min(hole.to, T - to) - from }] : [])
    }
    const ends = new Map() // where angled walls meet -> how high above the others each one's top is, all different
    if (standing) for (const { a, b, left, right, space, base, top, holes = [] } of slants) {
      const met = [a, b].flatMap(p => { const key = p.join(); if (!ends.has(key)) ends.set(key, []); return [ends.get(key)] })
      const more = [0.4, 0.55, 0.7].find(v => !met.some(used => used.includes(v))) ?? 0.4
      for (const used of met) used.push(more)
      holed(a.map(v => v * T), b.map(v => v * T), base, top + APART * more, sided(space, right, left), holes)
    }
    if (done) for (const [key, { bottom, top: flush, space, round, hole }] of posts) {
      const top = flush + APART * (round ? 0.85 : 0.25), [x, z] = key.split(',').map(v => v * T)
      if (top <= bottom) continue
      const [i, j] = [x / T, z / T]
      const color = !skinned ? colorOf(space) : round ? (dx, dz) => dx || dz ? by([Math.floor((x + dx * T) / T), Math.floor((z + dz * T) / T)]) : finish(space.name, 1)
        : { right: by([i, j], [i - 1, j]), left: by([i, j - 1], [i - 1, j - 1]), a: by([i - 1, j], [i - 1, j - 1]), b: by([i, j], [i, j - 1]) }
      if (round) roundPost(x, z, bottom, top, color)
      else if (hole) {
        wall([x - h, z], [x + h, z], bottom, hole.low, color)
        wall([x - h, z], [x + h, z], hole.high, top, color)
      } else wall([x - h, z], [x + h, z], bottom, top, color)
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
      bar(-W2 - 0.5, W2 + 0.5, low - 0.38, low, skinned ? paint('MarbleFloor', SILL) : SILL, 0.35, h + 0.35)
    }
    const locked = done ? L.locks : []
    // What you stand on, and what stops you, when walking.
    ground = new Map()
    for (const [name, tiles] of L.floors) for (const { i, j, y, shape } of tiles) {
      ground.set(`${i},${j}`, [...ground.get(`${i},${j}`) || [], { y, shape, stairs: y === null && L.stairs.find(s => s.name === name) }])
    }
    blocks = []
    solids = slants.map(({ a, b }) => [...a, ...b].map(v => v * T))
    for (const { axis, i, j, door } of edges.values()) if (!door) solids.push([i, j, i + (axis === 'x'), j + (axis === 'z')].map(v => v * T))

    if (locks) for (const { doors } of locked) for (const { x, z, u, half } of doors) solids.push([x - u[0] * half, z - u[1] * half, x + u[0] * half, z + u[1] * half])
    if (done && examples) for (const { kind, x, y, z, turned, face } of L.examples) {
      PROPS[kind].parts.forEach(([across, deep, y0, y1, color], n) => {
        const [w, d] = turned ? [deep, across] : [across, deep]
        wall([x - w / 2, z], [x + w / 2, z], y + y0, y + y1, color, d / 2)
        if (n) return // the first part is the biggest
        // A dark band along the top of its front.
        const [fx, fz] = [x + face[0] * (w / 2 + 0.04), z + face[1] * (d / 2 + 0.04)], side = (turned ? d : w) / 2 - 0.02, band = Math.min(0.6, y1 / 4)
        wall([fx - (turned ? 0 : side), fz - (turned ? side : 0)], [fx + (turned ? 0 : side), fz + (turned ? side : 0)], y + y1 - band, y + y1 + 0.03, color.map(v => v * 0.35), 0.06)
        blocks.push({ l: x - w / 2, r: x + w / 2, b: z - d / 2, f: z + d / 2, low: y + y0, top: y + y1 })
      })
    }
    // The Hatchery's eggs are drawn by eggs.mjs; here only what is walked into: an egg's body, not its open petals.
    hatched = done && examples && L.eggs || undefined
    // The Theater's cast is drawn by mascot_view.mjs, each figure at its place on each stage's top.
    staged = done && examples ? L.examples.filter(e => e.kind === 'stage').map(({ x, y, z, face }) => ({ x, y: y + PROPS.stage.parts[0][3], z, face })) : []
    for (const { x, y, z, solid, high } of hatched || []) blocks.push({ l: x - solid, r: x + solid, b: z - solid, f: z + solid, low: y, top: y + high }) // as the game's Collider (Fittings.lua)

    // Trim: a flat shape, drawn out; or only the shape, on the floor.
    const tones = new Map(), toneOf = tone => {
      const key = String(tone)
      if (!tones.has(key)) tones.set(key, typeof tone === 'string' ? rgb(tone) : skinned ? paint(tone[0], rgb(tone[1])) : rgb(tone[1]))
      return tones.get(key)
    }
    const plain = (points, color, away) => { // away: a way it faces
      const n = cross(points[1].map((v, c) => v - points[0][c]), points[2].map((v, c) => v - points[0][c])), long = Math.hypot(...n)
      if (long < 1e-6) return
      const turned = n[0] * away[0] + n[1] * away[1] + n[2] * away[2] < 0, up = n[1] / long * (turned ? -1 : 1)
      const on = laid(n, color[3]), shade = up > 0.5 ? 1 : up < -0.5 ? 0.5 : 0.68 + 0.12 * Math.abs(n[0]) / long
      for (let k = 2; k < points.length; k++) for (const p of turned ? [points[0], points[k], points[k - 1]] : [points[0], points[k - 1], points[k]]) vertex(p, color, shade, on)
    }
    if (done && trim) for (const { tone, base, by, bare } of L.trim) {
      const color = toneOf(tone)
      if (!by) { plain(base, color, [0, 1, 0]); continue }
      const far = base.map(p => p.map((v, c) => v + by[c])), mid = [0, 1, 2].map(c => base.reduce((sum, p) => sum + p[c], 0) / base.length)
      plain(far, color, by)
      if (by[1]) plain(base, color, by.map(v => -v))
      base.forEach((p, k) => {
        if (bare.includes(k)) return
        const m = (k + 1) % base.length, q = base[m]
        plain([p, q, far[m], far[k]], color, p.map((v, c) => (v + q[c]) / 2 - mid[c]))
      })
    }

    const bulbs = [] // what glows; drawn after all that is lit
    let bulbOf // the light one belongs to
    // Signs: a board with a brass rim on two rods, a line for each name; the lettering glows.
    if (done && signs) for (const { x, z, y0, y1, high, wide, line, u, sides } of L.signs) {
      const on = a => [x + u[0] * a, z + u[1] * a], half = wide / 2, { edge, thick } = SIGN
      wall(on(-half - edge), on(half + edge), y0 - edge, y1 + edge, rgb('#8f7440'), thick / 2)
      for (const a of [-half * 0.7, half * 0.7]) wall(on(a - 0.05), on(a + 0.05), y1 + edge, high, BAR, 0.05)
      for (const { n, names } of sides) bulbs.push(() => {
        const right = [n[1], 0, -n[0]], off = thick / 2 + 0.03
        const corner = (a, y) => [x + right[0] * a + n[0] * off, y, z + right[2] * a + n[1] * off]
        const middle = (y0 + y1 + names.length * line) / 2, shade = 0.88 + 0.12 * Math.abs(n[0])
        face(corner(-half, y0), right.map(v => v * wide), [0, y1 - y0, 0], rgb(BOARD), shade)
        names.forEach((name, k) => {
          const slot = slots.get(name)
          if (slot === undefined) return
          const crop = wide / line / 8 / 2, low = middle - (k + 1) * line, at = (s, t) => [0.5 + s * crop, (slot % 8 + 1 - t) / 8, Object.keys(SKINS).length + Math.floor(slot / 8)]
          for (let c = 0; c < 6; c++) {
            const [s, t] = [CORNERS[c * 2], CORNERS[c * 2 + 1]], p = corner((s - 0.5) * wide, low + t * line)
            vertex([p[0] + n[0] * 0.02, p[1], p[2] + n[1] * 0.02], [1, 1, 1], shade, () => at(s * 2 - 1, t))
          }
        })
      })
    }

    // Locked rooms: two iron leaves in every doorway, a sheet over them, and a lock in its colour and shape. A key lies in its alcove.
    // A flat shape with that many sides (0: round), facing out of a wall.
    const badge = ([x, y, z], u, n, sides, size, color) => {
      const many = sides || 20, turn = sides === 4 ? Math.PI / 4 : 0, ring = [...Array(many).keys()].map(k => { const t = turn + k * 2 * Math.PI / many; return [x + u[0] * Math.sin(t) * size, y + Math.cos(t) * size, z + u[1] * Math.sin(t) * size] })
      const front = u[0] * n[1] - u[1] * n[0] > 0
      ring.forEach((p, k) => { const q = ring[(k + 1) % many]; for (const v of front ? [[x, y, z], q, p] : [[x, y, z], p, q]) vertex(v, color, 0.88 + 0.12 * Math.abs(n[0])) })
    }
    if (locks) for (const { color, sides, doors } of locked) for (const { x, z, u, n, half, y0, y1, high } of doors) {
      const on = (a, out = 0) => [x + u[0] * a + n[0] * out, z + u[1] * a + n[1] * out], tone = rgb(color), iron = rgb('#4a4d52'), t = LEAF.thick / 2, mid = y0 + 4
      for (const side of [-1, 1]) {
        const [a, b] = [0, half - 0.02].map(v => v * side).sort((p, q) => p - q), bar = (y, tall, c, more) => wall(on(a + 0.02), on(b - 0.02), y, y + tall, c, t + more)
        // Two panels, which slide one behind the other into the wall.
        const seam = (a + b) / 2, thin = [side < 0 ? t : t - 0.06, side < 0 ? t - 0.06 : t]
        wall(on(a), on(seam), y0 + 0.05, y1, iron, thin[0])
        wall(on(seam), on(b), y0 + 0.05, y1, iron, thin[1])
        bar(y0 + 0.3, 0.7, mix(iron, [0, 0, 0], 0.3), 0.06)
        bar(y1 - 0.9, 0.6, mix(iron, [0, 0, 0], 0.3), 0.06)
        bar(mid - 0.45, 0.9, mix(tone, [0, 0, 0], 0.25), 0.08)
      }
      if (high - y1 > 0.1) wall(on(-half + 0.02), on(half - 0.02), y1 + 0.03, high - 0.02, iron, LEAF.sheet)
      wall(on(-1.3), on(1.3), mid - 1.3, mid + 1.3, rgb('#26282b'), LEAF.lock)
      for (const way of [-1, 1]) bulbs.push(() => badge([on(0, way * (LEAF.lock + 0.02))[0], mid, on(0, way * (LEAF.lock + 0.02))[1]], u, n.map(v => v * way), sides, 0.95, tone))
    }
    for (const { color, sides, key: { wall: [x, z], n, u, low, high } } of locked) {
      const at = (a, out) => [x + u[0] * a + n[0] * out, z + u[1] * a + n[1] * out], { half: w, deep, shell } = ALCOVE, back = -h - deep, dark = rgb('#5b4636'), tone = rgb(color)
      // Its lining: the foot, the top and the sides, then the back.
      const slab = (a, b, y0, y1, d0, d1) => wall(at(a, (d0 + d1) / 2), at(b, (d0 + d1) / 2), y0, y1, dark, Math.abs(d1 - d0) / 2)
      slab(-w - shell, w + shell, low - shell, low, back, -h)
      slab(-w - shell, w + shell, high, high + shell, back, -h)
      slab(-w - shell, -w, low, high, back, -h)
      slab(w, w + shell, low, high, back, -h)
      slab(-w - shell, w + shell, low - shell, high + shell, back - shell, back)
      // The key hangs in the middle of it.
      const d = -h - deep / 2, y = (low + high) / 2
      bulbs.push(() => {
        for (const way of [-1, 1]) badge([at(0, d + way * 0.07)[0], y + 0.4, at(0, d + way * 0.07)[1]], u, n.map(v => v * way), sides, 0.42, tone)
        for (const [a, b, y0, y1] of [[-0.07, 0.07, y - 0.8, y + 0.1], [0.07, 0.32, y - 0.78, y - 0.64], [0.07, 0.26, y - 0.52, y - 0.4]]) wall(at(a, d), at(b, d), y0, y1, tone, 0.06)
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
    const off = new Set(keys ? locked.map(l => l.key.hung) : []), hung = done && art ? L.hung.filter((_, k) => !off.has(k)) : []
    const along = ({ o, u, n }, a, out) => [o[0] + u[0] * a + n[0] * out, o[1] + u[1] * a + n[1] * out]
    if (textures && hung.length) { // each frame's recipe: a row of three
      const rows = new Float32Array(hung.length * 12)
      hung.forEach(({ frame: { texture: t }, rail }, k) => rows.set([
        FINISHES.indexOf(t.finish), t.scale, t.much, CARVINGS.indexOf(t.carving), t.every, t.band[0] * rail, t.band[1] * rail, 0, ...rgb(t.under), t.at[0] + 100 * Math.floor(t.at[1])], k * 12))
      recipes.value?.dispose()
      recipes.value = new THREE.DataTexture(rows, 3, hung.length, THREE.RGBAFormat, THREE.FloatType)
      recipes.value.needsUpdate = true
    }
    const places = new Map(L.hung.map((p, k) => [p, k]))
    burnable = new Map() // a painting's place in L.hung -> { frame, picture }: its corners in the buffer, [from, to]
    const framed = size / STRIDE
    for (const [row, p] of hung.entries()) {
      const from = size / STRIDE
      const right = p.u[0] * p.n[1] > p.u[1] * p.n[0] // which way is right, seen from the room
      const W = p.a1 - p.a0, H = p.y1 - p.y0
      for (const { points, color, plain } of frameFaces(p)) {
        const [a, b, c] = points, e = b.map((v, k) => v - a[k]), f = c.map((v, k) => v - a[k])
        const up = e[2] * f[0] - e[0] * f[2], out = e[0] * f[1] - e[1] * f[0], long = Math.hypot(e[1] * f[2] - e[2] * f[1], up, out)
        const lit = color.map(v => v * (0.76 + (0.2 * up + 0.16 * out) / (long || 1))) // as if from above
        const at = points.map(([x, y, off]) => { const [px, pz] = along(p, right ? p.a0 + x : p.a1 - x, off); return [px, p.y0 + y, pz] })
        // Along the side it is on, from that side's middle; and in from the edge, or down the frame's outer face.
        const level = Math.abs(e[0]) >= Math.abs(e[1]), edge = ([x, y]) => Math.min(x, y, W - x, H - y), outer = points.every(q => edge(q) < 0.001)
        const skin = textures && !plain ? points.map(q => [level ? q[0] - W / 2 : q[1] - H / 2, outer ? q[2] - p.frame.deep : edge(q), -2 - row]) : null
        for (let k = 2; k < at.length; k++) for (const n of [0, k - 1, k]) vertex(at[n], lit, 1, skin ? () => skin[n] : undefined)
      }
      burnable.set(places.get(p), { frame: [from, size / STRIDE] })
    }
    const unframed = size / STRIDE

    const casts = size / STRIDE // fixtures don't shade the light they hold
    // Room lights, each on a cord from the roof; their glowing parts come after, with all that isn't lit.
    if (done) for (const [n, { kind, x, y, z, color, roof, tile, turned }] of L.lights.entries()) {
      const { parts: pieces, ring: whole } = FIXTURES[kind]
      const bar = ([long, thick], y0, y1, at) => turned ? wall([x, z - long / 2], [x, z + long / 2], y0, y1, at, thick / 2) : wall([x - long / 2, z], [x + long / 2, z], y0, y1, at, thick / 2)
      for (const [size, y0, y1, own, ring = whole] of pieces) {
        const at = own || mix(color, [1, 1, 1], 0.35)
        if (own) {
          if (size.length) bar(size, y + y0, y + y1, at)
          else roundPost(x, z, y + y0, y + y1, at, size)
        } else bulbs.push(() => {
          bulbOf = n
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
    for (const [n, { x, y, z, aim, roof, wall: from, color, flood }] of spotlit.entries()) {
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
      bulbs.push(() => { bulbOf = L.lights.length + n; end(0.03, 0.32, mix(color, [1, 1, 1], 0.5), true) })
      if (flood) roundPost(x, z, y - 1.1, y - 0.8, CAN, 1.1)
      if (roof > y + 0.4) wall([x - 0.06, z], [x + 0.06, z], y + 0.2, roof, BAR, 0.06)
      if (from) wall([x, z], from, y + 0.25, y + 0.4, BAR, 0.08)
    }
    // Speakers: a dark can with a grille under it, on a rod where the roof is higher.
    if (done) for (const { x, y, z, roof } of L.speakers) {
      roundPost(x, z, y - 0.5, y, [0.15, 0.15, 0.17], SPEAKER.wide)
      roundPost(x, z, y - SPEAKER.thick, y - 0.5, [0.32, 0.32, 0.35], SPEAKER.wide * 0.85)
      if (roof > y + 0.1) wall([x - 0.1, z], [x + 0.1, z], y, roof, BAR, 0.1)
    }
    const matte = size / STRIDE
    glowing = new Map() // each light's bulbs in the buffer: [from, to]
    for (const draw of bulbs) {
      const from = size / STRIDE
      bulbOf = undefined
      draw()
      if (bulbOf !== undefined) glowing.set(bulbOf, [...glowing.get(bulbOf) || [], [from, size / STRIDE]])
    }

    // The painting grid: a panel for each slot, and every cell's outline over it.
    const grid = done && paintings ? paintingGrid(L) : { cells: [], slots: [] }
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
    const parts = [casts, matte, size / STRIDE] // where each kind of thing ends in the buffer
    for (const { i, j, y } of spots) {
      const at = [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]].map(([x, z]) => [x * T, y + 0.08, z * T])
      at.forEach((p, k) => { for (const v of [p, at[(k + 1) % 4]]) vertex(v, [0.35, 0.33, 0.3]) })
    }
    for (const cell of grid.cells) {
      const at = corners(cell, 0.1)
      at.forEach((p, k) => { for (const v of [p, at[(k + 1) % 4]]) vertex(v, [0.2, 0.18, 0.15]) })
    }
    parts.push(size / STRIDE)
    // Roofs, then their glass, then its bars.
    const sheet = (flush, colors) => { // seen from above in the first color, from below in the second
      const points = flush.map(([x, y, z]) => [x, y + APART, z])
      const [a, b, c] = points, u = b.map((v, k) => v - a[k]), v = c.map((w, k) => w - a[k])
      const n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]], long = Math.hypot(...n) || 1
      const lit = 0.72 + 0.26 * Math.abs(n[1]) / long + 0.1 * n[0] / long
      for (let k = 2; k < points.length; k++) for (const [order, color] of [[[0, k, k - 1], colors[0]], [[0, k - 1, k], colors[1]]]) {
        const on = laid(n, color[3])
        for (const at of order) vertex(points[at], color, lit, on)
      }
    }
    const tops = done ? L.roofs : [], tint = ({ label }) => {
      const tone = glazing ? GLASS[label.type].color : PANE
      return skinned ? paint('Glass', tone) : tone
    }
    const roofing = (color, below) => { const skin = roofSkin(color, below); return skin ? paint(skin, color) : color }
    for (const glass of [false, true]) {
      for (const { space, colors, pieces, sides } of tops) {
        const lined = skinned ? colors.map(roofing) : colors
        const shades = from => glass ? [tint(from), tint(from)] : skinned && from.low ? [lined[1], lined[1]] : lined
        for (const piece of pieces) if (piece.glass === glass) sheet(piece.points, shades(piece))
        for (const side of sides) if (side.glass === glass) {
          const { a, b, low, high, edge } = side
          sheet([[a[0], low[0], a[1]], [b[0], low[1], b[1]], [b[0], high[1], b[1]], [a[0], high[0], a[1]]], edge ? skinned ? [finish(undefined, 1), finish(space.name, 1)] : [colorOf(space), colorOf(space)] : shades(side))
        }
      }
      parts.push(size / STRIDE)
    }
    for (const { bars, frame } of tops) for (const ends of [...bars, ...frame]) for (const [x, y, z] of ends) vertex([x, y + APART, z], BAR) // frame: round each upright glass side (Roofs.lua)
    parts.push(size / STRIDE)
    // Window glass, seen from both sides.
    for (const w of windows) {
      const { x, z, u, low, high } = w
      const p = [x - u[0] * W2, low, z - u[1] * W2], across = [u[0] * WINDOW.width, 0, u[1] * WINDOW.width], up = [0, high - low, 0]
      face(p, across, up, tint(w), 1)
      face(p, up, across, tint(w), 1)
    }
    parts.push(size / STRIDE)
    // Light gizmos: lines, then dots.
    const marks = done && gizmos ? [...L.lights, ...L.spots] : []
    if (done && audio) for (const { room, at: [x, y, z], max } of L.speakers) marks.push({ room, x, y, z, color: SOUND, range: max })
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
    parts.push(size / STRIDE)
    for (const { x, y, z, color } of marks) vertex([x, y, z], color)
    parts.push(size / STRIDE)
    for (const p of hung) {
      const right = p.u[0] * p.n[1] > p.u[1] * p.n[0], from = p.a0 + p.bar, to = p.a1 - p.bar // which end is on the right, seen from the room
      const [a, b] = [from, to].sort((x, y) => right ? x - y : y - x).map(at => along(p, at, HANG.deep)), layer = layerOf(p.art.id), first = size / STRIDE
      for (let k = 0; k < 6; k++) {
        const [s, t] = [CORNERS[k * 2], CORNERS[k * 2 + 1]]
        vertex([a[0] + (b[0] - a[0]) * s, t ? p.y1 - p.bar : p.y0 + p.bar, a[1] + (b[1] - a[1]) * s], [s, 1 - t, layer])
      }
      burnable.get(places.get(p)).picture = [first, first + 6]
    }
    parts.push(size / STRIDE)
    for (const thing of world.children) thing.geometry.dispose()
    world.clear()
    const buffer = new THREE.InterleavedBuffer(out.subarray(0, size), STRIDE)
    position = new THREE.InterleavedBufferAttribute(buffer, 3, 0)
    color = new THREE.InterleavedBufferAttribute(buffer, 3, 3)
    skin = new THREE.InterleavedBufferAttribute(buffer, 3, 6)
    const [, , solid, lines, roof, glass, bars, panes, rays, dots, pictures] = parts
    add(THREE.Mesh, matter, 0, casts)
    add(THREE.Mesh, brass, casts, matte)
    add(THREE.Mesh, bright, matte, solid)
    add(THREE.LineSegments, outline, solid, lines)
    add(THREE.Mesh, canvases, dots, pictures)
    overhead = [add(THREE.Mesh, matter, lines, roof), add(THREE.Mesh, pane, roof, glass, 2), add(THREE.LineSegments, bar, glass, bars)]
    add(THREE.Mesh, pane, bars, panes, 2)
    add(THREE.LineSegments, ray, panes, rays, 3)
    add(THREE.Points, dot, rays, dots, 4)
    shone = done && lighting ? reached(out, casts, matte, lines, roof, dots, pictures) : []
    stale = true
    usual = buffer.array.slice(matte * STRIDE, solid * STRIDE)
    usual.from = matte
    dimmed.clear()
    // What stops fire: all that is lit, the roofs and the glass. Frames and glass keep no mark.
    stops = { all: buffer.array, parts: done ? [[0, framed, true], [framed, unframed, false], [unframed, casts, true], [lines, roof, true], [roof, glass, false], [bars, panes, false]] : [], cells: undefined }
    if (charredOf !== L) { charredOf = L; charred.clear() } // another museum
    for (const [k, [dark, through]] of charred) blacken(k, dark, through)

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
    if (done && audio) for (const { name, room: home, at: [x, y, z] } of L.speakers) {
      const el = document.createElement('span')
      el.textContent = name
      el.hidden = true
      labels.appendChild(el)
      tags.push({ el, home, far: 200, x, y: y - 0.8, z })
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

  // ---------------------------------------------------------------- Textures
  const ACROSS = 512
  // Room for so many images, all alike; they come one by one (place).
  function stack(size, many) {
    const all = new THREE.DataArrayTexture(null, size, size, many)
    all.source.dataReady = false
    all.wrapS = all.wrapT = THREE.RepeatWrapping
    all.minFilter = THREE.LinearMipmapLinearFilter
    all.magFilter = THREE.LinearFilter
    all.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy())
    all.generateMipmaps = true
    all.mipmapsAutoUpdate = false
    all.needsUpdate = true
    return all
  }
  // Puts an image in its layer; smaller: and makes the smaller copies of them all.
  function place(all, image, layer, smaller) {
    all.mipmapsAutoUpdate = smaller
    renderer.copyTextureToTexture(new THREE.Texture(image), all, null, new THREE.Vector3(0, 0, layer))
    redraw()
  }
  // Glass, with waves and streaks in it, thicker in places.
  function drawGlass(g) {
    const all = g.createImageData(ACROSS, ACROSS), turn = 2 * Math.PI / ACROSS
    for (let k = 0; k < ACROSS * ACROSS; k++) {
      const x = k % ACROSS * turn, y = Math.floor(k / ACROSS) * turn // whole turns, so its edges meet
      const wave = Math.sin(3 * x + 2 * Math.sin(y) + Math.sin(2 * y)) * 0.5 + Math.sin(5 * x - 5 * y + 1.5 * Math.sin(x + y)) * 0.5
      const streak = Math.max(0, Math.sin(2 * x + 2 * y + 0.6 * Math.sin(3 * y))) ** 12
      const light = 215 + 20 * wave + 40 * streak
      all.data.set([light, light, light, 135 + 30 * wave + 90 * streak], k * 4)
    }
    g.putImageData(all, 0, 0)
  }
  // Whether the textures are there; the first time, fetches them and shows the layout again once they are.
  const means = new Map() // each one's average colour, which it is tinted from
  let dressed = false
  function dress() {
    if (skins.value) return dressed
    const names = Object.keys(SKINS)
    skins.value = stack(ACROSS, names.length + LETTERS)
    Promise.all(names.map(async name => {
      const g = new OffscreenCanvas(ACROSS, ACROSS).getContext('2d', { willReadFrequently: true })
      if (name === 'Glass') {
        drawGlass(g)
        means.set(name, [1, 1, 1])
      } else {
        const res = await fetch(`/textures/${name}.jpg`)
        if (!res.ok) throw Error(`${name}: ${res.status}`)
        if (GREY.has(name)) g.filter = 'grayscale(1)'
        g.drawImage(await createImageBitmap(await res.blob()), 0, 0, ACROSS, ACROSS)
        const { data } = g.getImageData(0, 0, ACROSS, ACROSS), sum = [0, 0, 0]
        for (let k = 0; k < data.length; k++) if (k % 4 < 3) sum[k % 4] += data[k]
        means.set(name, sum.map(v => v / ACROSS ** 2 / 255))
      }
      return createImageBitmap(g.canvas, { premultiplyAlpha: 'none' })
    })).then(images => {
      images.forEach((image, k) => place(skins.value, image, k, k === images.length - 1))
      dressed = true
      update(...shown)
    }).catch(console.error) // it keeps the map's colours
    return false
  }

  // The names on the signs, eight to a layer, after the textures. Drawn again only when there are new ones.
  const LETTERS = 8, BOARD = '#20282a', slots = new Map()
  function letter() {
    const names = [...new Set(L.signs.flatMap(s => s.sides.flatMap(side => side.names)))]
    if (names.every(name => slots.has(name))) return
    slots.clear()
    names.slice(0, LETTERS * 8).forEach((name, k) => slots.set(name, k))
    const g = new OffscreenCanvas(ACROSS, ACROSS).getContext('2d'), high = ACROSS / 8, all = [...slots.keys()], last = Math.ceil(all.length / 8) - 1
    for (let n = 0; n <= last; n++) {
      g.fillStyle = BOARD
      g.fillRect(0, 0, ACROSS, ACROSS)
      g.fillStyle = '#efe3c4'
      g.font = `600 ${high * 0.66}px Georgia, serif`
      g.textAlign = 'center'
      g.textBaseline = 'middle'
      all.slice(n * 8, n * 8 + 8).forEach((name, k) => g.fillText(name, ACROSS / 2, (k + 0.54) * high, Math.min(ACROSS, (name.length * 0.62 + 1.6) / SIGN.line * high) - 24))
      place(skins.value, g.canvas.transferToImageBitmap(), Object.keys(SKINS).length + n, n === last)
    }
  }

  // ---------------------------------------------------------------- Paintings' images
  // All in one texture, a layer each, squeezed square; a layer stays its painting's for good.
  const layers = new Map(), waiting = [], RELOAD = 60 // images between making the smaller copies seen from afar
  let loading = 0, left = 0, fresh = 0, kept = null
  function layerOf(id) {
    sheets.value ||= stack(PIXELS, L.art.length)
    if (!layers.has(id)) {
      layers.set(id, layers.size)
      waiting.push(id)
      left++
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
        if (!res.ok) throw Error(res.status)
        const image = await createImageBitmap(await res.blob(), { resizeWidth: PIXELS, resizeHeight: PIXELS, resizeQuality: 'high' })
        kept?.image.close()
        kept = { image, layer: layers.get(id) }
        place(sheets.value, image, kept.layer, ++fresh % RELOAD === 0)
      } catch { } // it stays bare canvas
      if (--left === 0 && kept) place(sheets.value, kept.image, kept.layer, true)
    }
    loading--
  }

  // ---------------------------------------------------------------- Lights
  // The triangles in reach of each light -> [{ light, ends, lit }]: in the index, where its fixtures
  // start, then its things that cast shadows, its roofs, its paintings, and where those end.
  // lit: what draws its light on them.
  const lamps = [] // each light's materials and shadow map, kept for the next layout
  function lampOf(n) {
    if (lamps[n]) return lamps[n]
    const target = new THREE.WebGLCubeRenderTarget(SHARP, { format: THREE.RedFormat }) // its colour isn't used: the smallest there is
    const depth = target.depthTexture = new THREE.CubeDepthTexture(SHARP, THREE.UnsignedShortType)
    depth.minFilter = depth.magFilter = THREE.LinearFilter
    depth.compareFunction = THREE.LessEqualCompare
    const uniforms = { at: { value: new THREE.Vector3() }, glow: { value: new THREE.Color() }, aim: { value: new THREE.Vector3() }, range: { value: 0 }, cone: { value: -2 }, soft: { value: 0 }, shadow: { value: depth } }
    return lamps[n] = { target, uniforms, matter: lamp(COLORED, uniforms), canvases: lamp(PICTURE, uniforms) }
  }
  function reached(out, casts, matte, roofFrom, roofTo, artFrom, artTo) {
    const CELL = 16, cells = new Map(), key = (i, j) => i * 4096 + j, list = []
    const boxes = new Float32Array(artTo * 2) // by triangle: least x, y, z, most x, y, z
    const sort = (from, to) => {
      for (let v = from; v < to; v += 3) {
        const b = v * 2
        for (let c = 0; c < 3; c++) {
          const [p, q, r] = [0, 1, 2].map(k => out[(v + k) * STRIDE + c])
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
          if (far < range * range) groups[v < casts ? 1 : v < matte ? 0 : v < roofTo ? 2 : 3].push(v)
        }
      }
      const ends = [list.length]
      for (const group of groups) {
        for (const v of group) list.push(v, v + 1, v + 2)
        ends.push(list.length)
      }
      return { light, ends }
    })
    const index = new THREE.BufferAttribute(new Uint32Array(list), 1)
    casting.geometry.dispose()
    casting.geometry = shape(0, 0, index)
    found.forEach((one, n) => {
      const { light: { x, y, z, range, color, brightness, aim, cone, soft }, ends } = one, { uniforms, matter, canvases } = lampOf(n)
      uniforms.at.value.set(x, y, z)
      uniforms.glow.value.setRGB(...color.map(v => v * brightness * POWER))
      uniforms.range.value = range
      uniforms.cone.value = aim ? cone : -2
      if (aim) {
        uniforms.soft.value = soft
        uniforms.aim.value.set(...aim)
      }
      one.lit = [add(THREE.Mesh, matter, ends[0], ends[3], 1, index), add(THREE.Mesh, canvases, ends[3], ends[4], 1, index)]
      for (const thing of one.lit) { // left out when its light is out of view
        thing.frustumCulled = true
        thing.geometry.boundingSphere = new THREE.Sphere(uniforms.at.value, range)
      }
    })
    return found
  }
  // How bright each light is, 1 as usual: factor(light) is asked for every one. Its bulbs go toward `off`, by `deep` at most.
  // Fire (burn_view.mjs). How charred a painting is, and how much of its canvas has burnt through; kept until another museum comes.
  let burnable = new Map(), charredOf, stops
  const charred = new Map()
  function blacken(k, dark, through) {
    const at = burnable.get(k)
    if (!at?.picture || !color) return
    const { array } = color.data, [from, to] = at.frame
    at.whole ??= array.slice(from * STRIDE, to * STRIDE)
    for (let v = from; v < to; v++) for (let c = 0; c < 3; c++) { const own = at.whole[(v - from) * STRIDE + 3 + c]; array[v * STRIDE + 3 + c] = own + (CHAR[c] - own) * dark }
    for (let v = from; v < to; v++) { const own = at.whole[(v - from) * STRIDE + 8]; if (own <= -2) array[v * STRIDE + 8] = own - dark * 0.4 } // what is under the leaf too (framed)
    for (let v = at.picture[0]; v < at.picture[1]; v++) { array[v * STRIDE + 6] = dark; array[v * STRIDE + 7] = through }
    color.data.addUpdateRange(from * STRIDE, (to - from) * STRIDE)
    color.data.addUpdateRange(at.picture[0] * STRIDE, 6 * STRIDE)
    color.data.needsUpdate = true
  }
  // What is solid in a direction, by the very triangles that are drawn: looked up by squares of floor, sorted the first time they are asked for.
  const CUBE = 8
  function hit(from, way, far) {
    if (!stops) return
    const { all, parts } = stops, key = (i, j) => (i + 4096) * 8192 + j + 4096
    if (!stops.cells) {
      const cells = stops.cells = new Map()
      for (const [a, b, keeps] of parts) for (let v = a; v + 2 < b; v += 3) {
        const [p, q, r] = [0, 1, 2].map(k => (v + k) * STRIDE), xs = [all[p], all[q], all[r]], zs = [all[p + 2], all[q + 2], all[r + 2]]
        for (let i = Math.floor(Math.min(...xs) / CUBE); i <= Math.floor(Math.max(...xs) / CUBE); i++) for (let j = Math.floor(Math.min(...zs) / CUBE); j <= Math.floor(Math.max(...zs) / CUBE); j++) {
          const at = key(i, j)
          if (!cells.has(at)) cells.set(at, [])
          cells.get(at).push(keeps ? v : ~v)
        }
      }
    }
    let best = far, found
    const [ox, oy, oz] = from, [dx, dy, dz] = way, to = [ox + dx * far, oz + dz * far]
    for (let i = Math.floor(Math.min(ox, to[0]) / CUBE); i <= Math.floor(Math.max(ox, to[0]) / CUBE); i++) for (let j = Math.floor(Math.min(oz, to[1]) / CUBE); j <= Math.floor(Math.max(oz, to[1]) / CUBE); j++) for (const e of stops.cells.get(key(i, j)) || []) {
      const p = (e < 0 ? ~e : e) * STRIDE, q = p + STRIDE, r = q + STRIDE, ax = all[p], ay = all[p + 1], az = all[p + 2]
      const ux = all[q] - ax, uy = all[q + 1] - ay, uz = all[q + 2] - az, vx = all[r] - ax, vy = all[r + 1] - ay, vz = all[r + 2] - az
      const nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx, slope = nx * dx + ny * dy + nz * dz
      if (Math.abs(slope) < 1e-9) continue
      const t = (nx * (ax - ox) + ny * (ay - oy) + nz * (az - oz)) / slope
      if (t <= 1e-4 || t >= best) continue
      const wx = ox + dx * t - ax, wy = oy + dy * t - ay, wz = oz + dz * t - az, area = nx * nx + ny * ny + nz * nz
      const a = ((wy * vz - wz * vy) * nx + (wz * vx - wx * vz) * ny + (wx * vy - wy * vx) * nz) / area, b = ((uy * wz - uz * wy) * nx + (uz * wx - ux * wz) * ny + (ux * wy - uy * wx) * nz) / area
      if (a < -1e-6 || b < -1e-6 || a + b > 1 + 1e-6) continue
      best = t
      const long = Math.sqrt(area) * (slope > 0 ? -1 : 1)
      found = { far: t, n: [nx / long, ny / long, nz / long], keeps: e >= 0 }
    }
    return found && { ...found, at: from.map((v, k) => v + way[k] * found.far) }
  }
  let glowing = new Map(), usual
  const dimmed = new Map() // light -> its factor, while that isn't 1
  function flicker(factor, off, deep) {
    let changed = false
    for (const [n, light] of [...L.lights, ...L.spots].entries()) {
      const now = factor ? factor(light) : 1
      if (now === (dimmed.get(n) ?? 1)) continue
      if (now === 1) dimmed.delete(n); else dimmed.set(n, now)
      if (shone[n]) lamps[n].uniforms.glow.value.setRGB(...light.color.map(v => v * light.brightness * POWER * now))
      const { array } = color.data, dark = (1 - now) * deep
      for (const [from, to] of glowing.get(n) || []) for (let v = from; v < to; v++) for (let c = 0; c < 3; c++) {
        const own = usual[(v - usual.from) * STRIDE + 3 + c]
        array[v * STRIDE + 3 + c] = dark ? own + (off[c] - own) * dark : own
      }
      changed = true
    }
    if (!changed) return
    color.data.addUpdateRange(usual.from * STRIDE, usual.length)
    color.data.needsUpdate = true
  }
  // Looks out from every light, all six ways, and keeps how far it sees.
  const casting = new THREE.Mesh(new THREE.BufferGeometry(), new THREE.MeshBasicMaterial({ colorWrite: false }))
  const dark = new THREE.Scene().add(casting), around = new THREE.CubeCamera(NEAR, 1, null)
  casting.frustumCulled = false
  function castShadows() {
    stale = false
    shone.forEach(({ light: { x, y, z, range }, ends }, n) => {
      around.position.set(x, y, z)
      around.renderTarget = lamps[n].target
      for (const way of around.children) {
        way.far = range
        way.updateProjectionMatrix()
      }
      casting.geometry.setDrawRange(ends[1], ends[3] - ends[1])
      around.update(renderer, dark)
    })
  }

  // ---------------------------------------------------------------- Camera
  function fit() {
    if (!L) return
    const b = [0, 1, 2, 3].map(k => Math[k % 2 ? 'max' : 'min'](...L.spaces.map(s => s.box[k])) * T)
    const tall = canvas.clientHeight / Math.max(1, canvas.clientWidth)
    Object.assign(cam, { x: (b[0] + b[1]) / 2, y: 0, z: (b[2] + b[3]) / 2, yaw: 0.35, pitch: 0.95,
      dist: Math.max((b[1] - b[0]) * Math.max(tall, 0.6), b[3] - b[2]) * (made.guests?.fit || 1.15) })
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
  const spot = new THREE.Vector3()
  function draw(dt) {
    if (!L) return
    const w = canvas.clientWidth, h = canvas.clientHeight, ratio = devicePixelRatio || 1
    if (renderer.getPixelRatio() !== ratio) renderer.setPixelRatio(ratio)
    if (canvas.width !== Math.floor(w * ratio) || canvas.height !== Math.floor(h * ratio)) renderer.setSize(w, h, false)
    const night = lighting && shone.length > 0, roofed = roofs || walking()
    if (night && stale) castShadows()
    const DAY = [1, 1, 1], dim = night ? MOON : DAY
    renderer.setClearColor(new THREE.Color(...night ? NIGHT_SKY : walking() ? SKY : PAPER))
    for (const { uniforms: { tint } } of [matter, canvases]) tint.value.setRGB(...dim)
    brass.uniforms.tint.value.setRGB(...night ? NIGHT_BRASS : DAY)
    bar.color.setRGB(...dim)
    pane.uniforms.tint.value.setRGB(...night ? NIGHT_GLASS : DAY)
    pane.uniforms.opacity.value = night ? 0.25 : 0.35
    for (const thing of overhead) thing.visible = roofed
    for (const { lit: [thing], ends } of shone) thing.geometry.setDrawRange(ends[0], ends[roofed ? 3 : 2] - ends[0])
    const walked = made.player?.step(dt, wish()), own = walking() ? seeing() : undefined, people = [own ? { me: true, at: [cam.x, cam.y - EYE, cam.z], look: own.look, hidden: !!made.guests?.tucked?.(), fire: made.player?.flame() } : undefined, ...made.guests?.players?.() || []]
    const crawled = made.hatchlings?.frame(dt, hatched && L, people, locks ? L.locks.flatMap(l => l.doors.map(d => d.opening)) : [], eye.position.toArray(), own && Math.hypot(eye.position.x - cam.x, eye.position.y - cam.y, eye.position.z - cam.z) < 2.5 ? own : undefined), stirred = made.eggs?.frame(night, hatched) // the Hatchlings first: their swarm steps the eggs, and is drawn with them
    const performed = made.mascots?.frame(dt, night, staged, L, people, locks ? L.locks.flatMap(l => l.doors.map(d => d.opening)) : [])
    const moved = made.guests?.frame(dt, night), burnt = made.burns?.frame(dt, L, people), moving = moved || walked || stirred || crawled || performed || burnt, lights = made.guests?.lights()
    if (lights || dimmed.size) flicker(lights?.factor, lights?.off || [0, 0, 0], lights?.deep || 0)
    look(eye, w / h)
    eye.updateMatrixWorld()
    made.guests?.show((el, [x, y, z]) => pin(el, spot.set(x, y, z).applyMatrix4(eye.matrixWorldInverse), w, h))
    renderer.autoClear = true
    renderer.render(world, eye)
    renderer.autoClear = false // over the museum, behind its walls
    made.burns?.stain(renderer, eye)
    made.eggs?.draw(renderer, eye)
    made.mascots?.draw(renderer, eye)
    if (made.guests?.world.visible) renderer.render(made.guests.world, eye)
    made.burns?.draw(renderer, eye, night)
    made.player?.draw(renderer, eye, night)
    const inside = walking() && walls.owner.get(`${Math.floor(cam.x / T)},${Math.floor(cam.z / T)}`)
    for (const { el, room, home, far = 60, n, x, y, z } of tags) {
      const at = spot.set(x, y, z).applyMatrix4(eye.matrixWorldInverse), deep = -at.z
      el.hidden = deep <= 0 || (room ? walking() : n ? !walking() || deep > 22 || (cam.x - x) * n[0] + (cam.z - z) * n[1] < 0 : walking() ? home !== inside || deep > far : deep > 260)
      if (!el.hidden) pin(el, at, w, h)
    }
    return moving
  }
  // Puts a label where a point is on screen, as the camera has it -> false: behind it.
  function pin(el, at, w, h) {
    if (at.z >= 0) return false
    at.applyMatrix4(eye.projectionMatrix)
    el.style.transform = `translate(${(at.x + 1) / 2 * w}px, ${(1 - at.y) / 2 * h}px) translate(-50%, -50%)`
    return true
  }

  const caster = new THREE.Raycaster()
  const made = {
    // For those who move about in it (museum_view.mjs): .guests has their own .world, drawn with this one; frame(dt, night), true while they move; lights(), what they do to its lights (flicker), if anything; show(place); holds(), whether the camera may not walk; tucked(), whether they are in a cabinet; person(), who is there when nobody walks inside: { at, yaw }.
    // .player: whoever walks inside (first_person.mjs), if that is loaded. ground: what they walk on and into; lamps(): the lights as they burn now; torch, fire: their flashlight's light, and their flamethrower's.
    // onScreen(at): where a point is on screen, in screen heights from its middle, y down; undefined behind you.
    room: () => walls.owner.get(`${Math.floor(cam.x / T)},${Math.floor(cam.z / T)}`), // the one the camera is in
    onScreen(at) { const p = new THREE.Vector3(...at).applyMatrix4(eye.matrixWorldInverse); if (p.z < 0) { p.applyMatrix4(eye.projectionMatrix); return [p.x / 2 * eye.aspect, -p.y / 2] } },
    ground: { walls: () => solids, blocks: () => blocks, floor: (x, z) => heightAt(x, z) }, torch, fire, night: () => lighting && shone.length > 0,
    lamps: () => [...L.lights, ...L.spots].map((light, n) => dimmed.has(n) ? { ...light, brightness: light.brightness * dimmed.get(n) } : light),
    hit, char(k, dark, through) { charred.set(k, [dark, through]); blacken(k, dark, through) }, // for fire: what is solid that way (burning.mjs), and how burnt a painting is
    root, walking, redraw, ray(e) { caster.setFromCamera(new THREE.Vector2(e.offsetX / canvas.clientWidth * 2 - 1, 1 - e.offsetY / canvas.clientHeight * 2), eye); return caster.ray },
    update, fit, walk, heightAt, cam, art: on => { art = on }, paintings: on => { paintings = on }, props: on => { props = on }, sightlines: on => { sightlines = on }, examples: on => { examples = on }, roofs: on => { roofs = on }, lighting: on => { lighting = on }, gizmos: on => { gizmos = on }, glazing: on => { glazing = on }, textures: on => { textures = on }, trim: on => { trim = on }, signs: on => { signs = on }, locks: on => { locks = on }, keys: on => { keys = on }, audio: on => { audio = on } }
  return made
}
