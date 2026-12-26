// The game's copy of a figure, read off its teardown model: the plain data export.mjs writes to the game's Luau
// files, and the same data posed here as Shared/Machines/Figure.lua poses it (so a page can show the copy, and
// check_machines.mjs can hold the Luau against it). No files are read or written here: THREE is handed in.
//
// Nothing about a model is written twice. study() builds the model, moves every joint, valve and the root by a
// little, and reads off what each group and part does:
//   a group that moves is a bone: it turns about one axis by a sum of joint angles, and slides by a sum of inputs;
//   a part that keeps its place in a group belongs to that group's bone;
//   a part stretched between two points (a tie rod) is a span between the two bones that hold its ends;
//   a cylinder is a span from its anchor to its crank's pin, with a body at the anchor's end (rig.js knows these);
//   a point the machine stands on (a foot) belongs to the bone it keeps its place in.
// worst() poses the data at random and holds it against the model. A part that can't be placed is left out and listed.
//
// Shapes: a box is a Block, a cylinder a Rod (a round bar along its Up), a ball a Ball (an ellipsoid). A loft is cut
// into a few Balls or Rods along its path, a ring is a flat Rod, a tube a few Rods, anything else the Ball that fills
// its box, unless the model gives its own (mesh.userData.plain: [{shape, size, at, right, up}], in the mesh's frame).
// The shell (GAME: bare or skin) is given as it is as well, piece by piece: the balls, tubes, lofts, turned plates and rings the
// model makes it of (and what else it marks with a region: rig.js's shell does), for the game to make smooth meshes of in code (Shared/Machines/Skin.lua).
// One with userData.smooth {path, radii, side, color} is that loft there, in its parent's frame, instead of what it is here.
// A figure keeps its biggest parts, as many as its budget (GAME) lets: all of a size go in or out together. A small one
// that holds others together is kept as well (mesh.userData.must).
import {CAST} from './cast.js';
import {BROOD} from './hatchery/brood.js';

/** the game's copy of each: its file, how many parts it may have, and what its model is built with */
export const GAME = {
  dodo: {file: 'DodoFigure', parts: 150, bare: true},
  owl: {file: 'OwlFigure', parts: 150, bare: true},
  maestro: {file: 'MaestroFigure', parts: 150, bare: true},
  spider: {file: 'SpiderFigure', parts: 64, skin: true},
  egg: {file: 'EggFigure', parts: 76, build: {brood: false}, skin: true},
};
export const FIGURES = [...CAST, ...BROOD];
export const SHAPE_NAMES = ['', 'Ball', 'Block', 'Rod', 'Wedge'];
const SHAPES = {Ball: 1, Block: 2, Rod: 3, Wedge: 4};
const MATS = {Plastic: 1, Metal: 2, Neon: 3};

/** everything here that needs three.js: makePlain(THREE) -> {study, dataOf, fileOf, bonesOf, pointOf, partsAt, worst} */
export function makePlain(THREE) {
const V = (x = 0, y = 0, z = 0) => new THREE.Vector3(x, y, z);
const rng = (seed) => () => (seed = (seed * 1664525 + 1013904223) >>> 0) / 2 ** 32;
const arr = (v) => [v.x, v.y, v.z];

/** a matrix as {p, x, y, z}: where it is and the way its axes point (unit), and s: how long each axis is */
function split(m) {
  const e = m.elements;
  const cols = [V(e[0], e[1], e[2]), V(e[4], e[5], e[6]), V(e[8], e[9], e[10])];
  const s = cols.map((c) => c.length());
  const [x, y, z] = cols.map((c, k) => c.clone().multiplyScalar(1 / (s[k] || 1)));
  return {p: V(e[12], e[13], e[14]), x, y, z, s};
}

/**
 * Reads a figure's model. -> {K, nJ, nC, NI, bones, parts, spans, contacts, left, check(data) -> worst error (m)}
 * An input is a joint's angle (radians, in the machine's order), then a valve's cylinder (0..1), then the root's
 * height (m) and its pitch (radians).
 */
function study(F, opt = GAME[F.id]) {
  const K = F.kin;
  const fig = F.build(THREE, {flat: false, ...opt.build});
  const [nJ, nC] = [K.JOINTS.length, K.CH.length];
  const NI = nJ + nC + 2;
  const many = !!K.feetOf;
  const poseOf = (u) => ({
    clip: null, tau: 0, step: 0, phase: '', bits: K.CH.map(() => 0), x: u.slice(nJ, nJ + nC),
    ang: Object.fromEntries(K.JOINTS.map((j, k) => [j.id, u[k]])),
    root: {x: 0, z: 0, yaw: 0, y: u[nJ + nC], pitch: u[nJ + nC + 1], air: 0, planted: 0},
  });
  const set = (u) => {
    fig.update(poseOf(u), {shell: {}, explode: 0, damage: 0, dock: true});
    fig.root.updateMatrixWorld(true);
  };
  const nodes = [];
  fig.root.traverse((o) => nodes.push(o));
  const at = new Map(nodes.map((o, k) => [o, k]));
  const snap = (u) => {
    set(u);
    return {u, local: nodes.map((o) => o.matrix.clone()), world: nodes.map((o) => o.matrixWorld.clone())};
  };
  // the poses it is read in: all at nothing, each input alone, and some at random
  const zero = Array(NI).fill(0);
  const step = (i) => (i < nJ ? 0.3 : i < nJ + nC ? 0.5 : i === nJ + nC ? 0.05 : 0.4);
  const Z = snap(zero);
  const one = zero.map((_v, i) => snap(zero.map((_w, k) => (k === i ? step(i) : 0))));
  const rand = rng(F.id.length * 7919 + 11);
  const anyPose = (rooted) => zero.map((_v, i) => {
    if (i < nJ) return K.JOINTS[i].range[0] + rand() * (K.JOINTS[i].range[1] - K.JOINTS[i].range[0]);
    if (i < nJ + nC) return rand();
    if (!rooted) return 0;
    return i === nJ + nC ? (rand() - 0.5) * 0.06 : many ? (rand() - 0.5) * 2 : 0;
  });
  const tries = Array.from({length: 16}, () => snap(anyPose(true)));
  const flat = Array.from({length: 16}, () => snap(anyPose(false))); // the root left alone: for what it stands on
  const all = [Z, ...one, ...tries];

  // ---- the groups that move: bones
  const q = new THREE.Quaternion(), s = V(), p = V();
  const parts3 = (m) => {
    const [pp, qq, ss] = [V(), new THREE.Quaternion(), V()];
    m.decompose(pp, qq, ss);
    return [pp, qq, ss];
  };
  const drive = new Map(); // node -> {p0, q0, axis, turn: [[input, k]], slide: [[input, v]]}
  for (const o of nodes) {
    if (o.isMesh || o === fig.root) continue;
    const k = at.get(o);
    const [p0, q0, s0] = parts3(Z.local[k]);
    if (Math.abs(s0.x - 1) + Math.abs(s0.y - 1) + Math.abs(s0.z - 1) > 1e-9) throw Error(`${F.id}: a group is scaled`);
    let axis = null;
    const turn = [], slide = [];
    for (let i = 0; i < NI; i++) {
      const [pi, qi] = parts3(one[i].local[k]);
      const d = qi.clone().multiply(q0.clone().invert());
      if (d.w < 0) d.set(-d.x, -d.y, -d.z, -d.w);
      const sin = Math.hypot(d.x, d.y, d.z);
      const a = 2 * Math.atan2(sin, d.w);
      if (a > 1e-9) {
        const n = V(d.x, d.y, d.z).multiplyScalar(1 / sin);
        axis ??= n;
        turn.push([i, (Math.sign(n.dot(axis)) * a) / step(i)]);
      }
      const dv = pi.clone().sub(p0).multiplyScalar(1 / step(i));
      if (dv.length() > 1e-9) slide.push([i, dv]);
    }
    if (!turn.length && !slide.length) continue;
    // does that say where it is, in every pose?
    for (const S of all) {
      const [pp, qq] = parts3(S.local[k]);
      const want = p0.clone();
      for (const [i, v] of slide) want.addScaledVector(v, S.u[i]);
      const turned = axis ? new THREE.Quaternion().setFromAxisAngle(axis, turn.reduce((a, [i, c]) => a + c * S.u[i], 0)).multiply(q0) : q0;
      if (want.distanceTo(pp) > 1e-7 || turned.angleTo(qq) > 1e-6) throw Error(`${F.id}: group ${k} (${o.children.length} children) does not move as a sum of its inputs: off by ${want.distanceTo(pp).toExponential(2)} m, ${turned.angleTo(qq).toExponential(2)} rad`);
    }
    drive.set(o, {p0, q0, axis: axis ?? V(0, 1, 0), turn, slide});
  }
  // the bone a node belongs to, and the node's place in that bone with nothing moved
  const boneOf = new Map([[fig.root, 0]]);
  const bones = [null];
  const hold = (o) => {
    // -> [bone, the still matrix from that bone's frame to o's parent's]
    const m = new THREE.Matrix4();
    let up = o.parent;
    while (up && !boneOf.has(up)) {
      m.premultiply(Z.local[at.get(up)]);
      up = up.parent;
    }
    return [boneOf.get(up), m];
  };
  for (const o of nodes) {
    const d = drive.get(o);
    if (!d) continue;
    const [parent, still] = hold(o);
    const S = split(still);
    const R = new THREE.Matrix4().makeBasis(S.x, S.y, S.z);
    const rest = split(R.clone().multiply(new THREE.Matrix4().makeRotationFromQuaternion(d.q0)));
    boneOf.set(o, bones.length);
    bones.push({
      parent, node: o,
      p: d.p0.clone().applyMatrix4(still), x: rest.x, y: rest.y,
      axis: d.axis.clone().applyMatrix4(R).normalize(),
      turn: d.turn, slide: d.slide.map(([i, v]) => [i, v.clone().applyMatrix4(R)]),
    });
  }
  const worldOf = (S, bone) => (bone ? S.world[at.get(bones[bone].node)] : S.world[0]);
  /** the bone in which a point of the figure keeps its place through these poses: [bone, where] or nothing */
  // near: how far it may wander in that bone (m). The machine's own feet wander a hundredth of a millimetre in the
  // model's shin, because the machine counts a joint's swing in round degrees and the model by its crank.
  const keeper = (points, poses, first = [], near = 2e-6) => {
    const order = [...new Set([...first, ...bones.keys()])];
    for (const b of order) {
      const local = points.map((pt, n) => pt.clone().applyMatrix4(worldOf(poses[n], b).clone().invert()));
      const mid = local.reduce((a, l) => a.add(l), V()).multiplyScalar(1 / local.length);
      if (local.every((l) => l.distanceTo(mid) < near)) return [b, mid];
    }
    return null;
  };

  // ---- the parts
  const parts = [];
  const spans = [];
  const left = []; // what could not be placed: [how big, why]
  const hidden = (o) => {
    for (let n = o; n; n = n.parent) if (!n.visible) return true;
    return false;
  };
  const look = (mesh) => {
    const m = mesh.material;
    const hex = m.color.getHex();
    const lit = m.userData.lit ? K.CH.findIndex((c) => c.id === m.userData.lit) : -1;
    return {
      color: [(hex >> 16) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255],
      mat: lit >= 0 ? MATS.Neon : (m.metalness ?? 0) >= 0.25 ? MATS.Metal : MATS.Plastic,
      stage: mesh.userData.stage ?? 0,
      lit: lit < 0 ? 0 : nJ + lit + 1,
      must: !!mesh.userData.must,
      worn: !!mesh.userData.region,
    };
  };
  const perp = (dir, like) => {
    const r = like.clone().addScaledVector(dir, -like.dot(dir));
    if (r.length() < 1e-6) r.copy(Math.abs(dir.y) < 0.9 ? V(0, 1, 0) : V(1, 0, 0)).addScaledVector(dir, -(Math.abs(dir.y) < 0.9 ? dir.y : dir.x));
    return r.normalize();
  };
  // a mesh's shapes, in its bone's frame: local is the matrix from the mesh's own frame to the bone's
  const shapesOf = (mesh, local) => {
    const L = split(local);
    const g = mesh.geometry;
    const P = g.parameters ?? {};
    const one = (shape, size, c = V(), x = L.x, y = L.y) => ({shape, size, at: c.clone().applyMatrix4(local), right: x, up: y});
    const way = (v) => v.clone().transformDirection(local);
    if (mesh.userData.plain) return mesh.userData.plain.map((s) => ({shape: s.shape, size: s.size.map((d) => d * L.s[0]), at: V(...s.at).applyMatrix4(local), right: way(V(...s.right)), up: way(V(...s.up))}));
    if (g.userData.loft) {
      const {path: pts, radii, side} = g.userData.loft;
      const scale = Math.cbrt(L.s[0] * L.s[1] * L.s[2]);
      const at = pts.map((pt) => V(...pt).applyMatrix4(local));
      const n = at.length;
      let total = 0;
      for (let i = 1; i < n; i++) total += at[i].distanceTo(at[i - 1]);
      const mean = (radii.reduce((a, r) => a + r[0] + r[1], 0) / (2 * n)) * scale;
      // a hoop or a rail is cut into round bars; anything fatter into balls that run into each other
      const thin = 2 * mean < 0.08 * total;
      const cuts = Math.min(g.userData.cuts ?? 99, thin ? Math.min(n - 1, 8) : Math.min(5, Math.max(1, Math.round(total / (2.4 * mean)))));
      const stops = [...new Set(Array.from({length: cuts + 1}, (_v, k) => Math.round((k * (n - 1)) / cuts)))];
      const out = [];
      for (let k = 1; k < stops.length; k++) {
        const [a, b] = [stops[k - 1], stops[k]];
        const dir = at[b].clone().sub(at[a]);
        const len = dir.length();
        if (len < 1e-6) continue;
        dir.multiplyScalar(1 / len);
        let [r0, r1] = [0, 0];
        for (let i = a; i <= b; i++) [r0, r1] = [r0 + radii[i][0], r1 + radii[i][1]];
        [r0, r1] = [(r0 / (b - a + 1)) * scale, (r1 / (b - a + 1)) * scale];
        const right = perp(dir, way(V(...side)));
        out.push({shape: thin ? 'Rod' : 'Ball', size: [2 * r0, thin ? len + Math.min(r0, r1) : len * (stops.length > 2 ? 1.5 : 1.15), 2 * r1], at: at[a].clone().lerp(at[b], 0.5), right, up: dir});
      }
      return out;
    }
    if (g.type === 'BoxGeometry') return [one('Block', [P.width * L.s[0], P.height * L.s[1], P.depth * L.s[2]])];
    if (g.type === 'CylinderGeometry') {
      const r = P.radiusTop + P.radiusBottom;
      return [one('Rod', [r * L.s[0], P.height * L.s[1], r * L.s[2]])];
    }
    if (g.type === 'SphereGeometry' && (P.thetaLength ?? Math.PI) >= Math.PI - 1e-6) return [one('Ball', L.s.map((k) => 2 * P.radius * k))];
    if (g.userData.turned) {
      // a slice of a thing turned about an upright axis: flat plates along its outline; all the way round, discs
      // each plate is as wide as its widest end. facets: cut to shape instead, that many side by side, so that nothing
      // shows between them or the next slice's: a block with a wedge down each side, and two wedges to a point.
      // facetted: the outline they keep to, [r of their corners, y] going up
      const {outline, t, a, w, cuts = 2, shift = [0, 0, 0], facets = 0, facetted = []} = g.userData.turned;
      const run = [0];
      for (let i = 1; i < outline.length; i++) run.push(run[i - 1] + Math.hypot(outline[i][0] - outline[i - 1][0], outline[i][1] - outline[i - 1][1]));
      const stops = [...new Set(Array.from({length: cuts + 1}, (_v, k) => run.findIndex((d) => d >= (k / cuts) * run.at(-1) - 1e-9)))];
      const mid = ((a + w / 2) * Math.PI) / 180;
      const [radial, across] = [V(Math.sin(mid), 0, Math.cos(mid)), V(Math.cos(mid), 0, -Math.sin(mid))];
      const half = (w * Math.PI) / 360;
      const thick = Math.max(t, 0.008);
      if (facets) {
        const out = [];
        const turn = (w * Math.PI) / 180 / facets;
        const [flat, wide] = [Math.cos(turn / 2), Math.sin(turn / 2) * 1.01]; // a hair wider: no light between two edges
        for (let f = 0; f < facets; f++) {
          const m = (a * Math.PI) / 180 + (f + 0.5) * turn;
          const [ahead, side] = [V(Math.sin(m), 0, Math.cos(m)), V(Math.cos(m), 0, -Math.sin(m))];
          facetted.slice(1).forEach((b, k) => {
            const [low, high] = [facetted[k], b].map(([r, y]) => ahead.clone().multiplyScalar(r * flat).setY(y));
            const [h0, h1] = [facetted[k][0] * wide, b[0] * wide];
            const up = high.clone().sub(low);
            const long = up.length();
            up.normalize();
            const face = side.clone().cross(up);
            const at = (x) => low.clone().add(high).multiplyScalar(0.5).addScaledVector(face, -thick / 2).addScaledVector(side, x).add(V(...shift)).applyMatrix4(local);
            if (h1) out.push({shape: 'Block', size: [2 * h1 * L.s[0], long * L.s[1], thick * L.s[2]], at: at(0), right: way(side), up: way(up)});
            for (const s of [-1, 1]) out.push({shape: 'Wedge', size: [thick * L.s[2], long * L.s[1], (h0 - h1) * L.s[0]], at: at((s * (h0 + h1)) / 2), right: way(face.clone().multiplyScalar(s)), up: way(up)});
          });
        }
        return out;
      }
      return stops.slice(1).map((b, k) => {
        const [[r0, y0], [r1, y1]] = [outline[stops[k]], outline[b]];
        const [r, y] = [(r0 + r1) / 2, (y0 + y1) / 2];
        if (w >= 359) return {shape: 'Rod', size: [2 * r * L.s[0], Math.max(Math.abs(y1 - y0), thick) * L.s[1], 2 * r * L.s[2]], at: V(shift[0], y + shift[1], shift[2]).applyMatrix4(local), right: L.x, up: L.y};
        const up = radial.clone().multiplyScalar(r1 - r0).setY(y1 - y0).normalize();
        const at = radial.clone().multiplyScalar(((r - t / 2) * (1 + Math.cos(half))) / 2).setY(y).add(V(...shift));
        return {shape: 'Block', size: [2 * Math.max(r0, r1) * Math.sin(half) * L.s[0], Math.hypot(r1 - r0, y1 - y0) * 1.03 * L.s[0], thick * L.s[0]], at: at.applyMatrix4(local), right: way(across), up: way(up)};
      });
    }
    if (g.type === 'TorusGeometry') {
      // a ring: a flat round bar across its thinnest way, wherever the model has turned it
      g.computeBoundingBox();
      const d = g.boundingBox.getSize(V());
      const thin = d.x <= d.y && d.x <= d.z ? 0 : d.y <= d.z ? 1 : 2;
      const [u, w1, w2] = [[L.x, L.y, L.z][thin], [L.x, L.y, L.z][(thin + 1) % 3], (thin + 2) % 3];
      const size = arr(d);
      return [{shape: 'Rod', size: [size[(thin + 1) % 3] * L.s[(thin + 1) % 3], size[thin] * L.s[thin], size[w2] * L.s[w2]], at: g.boundingBox.getCenter(V()).applyMatrix4(local), right: w1, up: u}];
    }
    if (g.type === 'TubeGeometry') {
      const pts = P.path.getPoints(4).map((pt) => pt.clone().applyMatrix4(local));
      return pts.slice(1).map((b, k) => {
        const dir = b.clone().sub(pts[k]);
        const len = dir.length();
        dir.multiplyScalar(1 / len);
        return {shape: 'Rod', size: [2 * P.radius * L.s[0], len + P.radius, 2 * P.radius * L.s[0]], at: pts[k].clone().lerp(b, 0.5), right: perp(dir, V(1, 0, 0)), up: dir};
      });
    }
    g.computeBoundingBox();
    const box = g.boundingBox;
    const d = box.getSize(V());
    return [one('Ball', [d.x * L.s[0], d.y * L.s[1], d.z * L.s[2]], box.getCenter(V()))];
  };
  const still = (k) => all.every((S) => S.local[k].elements.every((e, n) => Math.abs(e - Z.local[k].elements[n]) < 1e-9));
  for (const mesh of nodes) {
    if (!mesh.isMesh || hidden(mesh) || mesh.userData.cyl) continue;
    const k = at.get(mesh);
    const big = () => {
      mesh.geometry.computeBoundingSphere();
      return mesh.geometry.boundingSphere.radius * Math.max(...split(Z.world[k]).s) * 2;
    };
    if (still(k)) {
      const [bone, m] = hold(mesh);
      for (const sh of shapesOf(mesh, m.multiply(Z.local[k]))) parts.push({bone, ...sh, ...look(mesh)});
      continue;
    }
    // it moves in its group: a bar stretched between two points, each held by a bone, or a thing a bone carries
    const P = mesh.geometry.parameters ?? {};
    const long = mesh.geometry.type === 'CylinderGeometry' || mesh.geometry.type === 'BoxGeometry';
    if (long) {
      const h = (P.height ?? 1) / 2;
      const ends = [-h, h].map((y) => all.map((S) => V(0, y, 0).applyMatrix4(S.world[k])));
      const mine = [hold(mesh)[0]];
      const [a, b] = ends.map((e) => keeper(e, all, mine));
      const sc = split(Z.world[k]).s;
      if (a && b) {
        const r = mesh.geometry.type === 'CylinderGeometry' ? ((P.radiusTop + P.radiusBottom) / 2) * sc[0] : (P.width * sc[0]) / 2;
        spans.push({a, b, r, kind: 0, len: 0, rest: ends[0][0].distanceTo(ends[1][0]), ...look(mesh)});
        continue;
      }
    }
    const c = keeper(all.map((S) => V().applyMatrix4(S.world[k])), all, [hold(mesh)[0]]);
    if (c && mesh.geometry.type === 'SphereGeometry') {
      const sc = split(Z.world[k]).s;
      parts.push({bone: c[0], shape: 'Ball', size: sc.map((v) => 2 * P.radius * v), at: c[1], right: V(1, 0, 0), up: V(0, 1, 0), ...look(mesh)});
      continue;
    }
    left.push([big(), `${mesh.geometry.type} that moves in its group`]);
  }
  // ---- its shell, as the model shapes it: [bone, kind (1 ball, 2 tube, 3 loft, 4 turned, 5 ring), colour, numbers, whether it stays on
  // whatever happens (a beak, the shoes)], in the bone's frame
  const costume = [];
  for (const mesh of opt.bare || opt.skin ? nodes : []) {
    if (!mesh.isMesh || !mesh.userData.region || hidden(mesh)) continue;
    const k = at.get(mesh), g = mesh.geometry, P = g.parameters ?? {};
    if (!still(k)) throw Error(`${F.id}: a piece of its shell moves in its group`);
    const [bone, m] = hold(mesh);
    const around = m.clone();
    const L = split(m.multiply(Z.local[k]));
    const frame = [...arr(L.p), ...arr(L.x), ...arr(L.y)];
    let kind, numbers;
    if (mesh.userData.smooth) {
      const {path, radii, side} = mesh.userData.smooth;
      kind = 3;
      numbers = [...arr(V(...side).transformDirection(around)), ...path.flatMap((p, i) => [...arr(V(...p).applyMatrix4(around)), ...radii[i]])];
    } else if (g.userData.loft) {
      const {path, radii, side} = g.userData.loft;
      if (Math.max(...L.s) - Math.min(...L.s) > 1e-6) throw Error(`${F.id}: a loft is stretched`);
      kind = 3;
      numbers = [...arr(V(...side).transformDirection(m)), ...path.flatMap((p, i) => [...arr(V(...p).applyMatrix4(m)), ...radii[i].map((v) => v * L.s[0])])];
    } else if (g.type === 'SphereGeometry') {
      // a point of three's ball at phi is at (-cos, sin) of x and z
      kind = 1;
      numbers = [...frame, ...L.s.map((v) => v * P.radius), P.phiStart ?? 0, P.phiLength ?? 2 * Math.PI, P.thetaLength ?? Math.PI];
    } else if (g.type === 'CylinderGeometry' || g.type === 'ConeGeometry') {
      kind = 2;
      numbers = [...frame, L.s[0], L.s[2], P.radiusBottom ?? P.radius, P.radiusTop ?? 0, P.height * L.s[1], P.openEnded ? 1 : 0];
    } else if (g.userData.turned) {
      const {outline, t, a, w, shift = [0, 0, 0]} = g.userData.turned;
      if (Math.max(...L.s) - Math.min(...L.s) > 1e-6) throw Error(`${F.id}: a turned plate is stretched`);
      kind = 4;
      numbers = [...arr(V(...shift).applyMatrix4(m)), ...arr(L.x), ...arr(L.y), (a * Math.PI) / 180, (w * Math.PI) / 180, ...outline.flatMap(([r, y]) => [r - t / 2, y].map((v) => v * L.s[0]))];
    } else if (g.userData.hoop) {
      const {r, tube, y} = g.userData.hoop;
      kind = 5;
      numbers = [...arr(V(0, y, 0).applyMatrix4(m)), ...arr(L.x), ...arr(L.y), r * L.s[0], tube * L.s[0]];
    } else throw Error(`${F.id}: its shell has a ${g.type}`);
    costume.push([bone, kind, (mesh.userData.smooth?.color ? [1, 3, 5].map((k) => parseInt(mesh.userData.smooth.color.slice(k, k + 2), 16) / 255) : look(mesh).color).map((c) => Number(c.toFixed(3))), numbers, mesh.userData.stage ? 0 : 1]);
  }
  // the cylinders: a thin rod from anchor to pin, and the body on it
  for (const c of fig.cyls ?? []) {
    if (hidden(c.parent)) continue;
    const mesh = Object.values(c.parts)[0];
    const [pb, pm] = hold(mesh); // the parent's bone, and the matrix from it to the parent's frame
    const a = [pb, c.anchor.clone().applyMatrix4(pm)];
    const b = [boneOf.get(c.g), c.pinAt.clone()];
    const rest = c.anchor.distanceTo(c.pinAt.clone().applyMatrix4(Z.local[at.get(c.g)]));
    const body = c.j.pair ? 2 * (c.j.s + fig.DEAD - 0.03) : c.j.s + fig.DEAD * (7 / 12);
    const steel = {color: [0.77, 0.78, 0.81], mat: MATS.Metal, stage: 0, lit: 0};
    spans.push({a, b, r: c.rr, kind: 0, len: 0, rest, ...steel});
    spans.push({a, b, r: c.rb, kind: c.j.pair ? 2 : 1, len: body, rest: body, ...steel});
  }

  // ---- what the machine stands on
  let contacts = null;
  if (many) {
    const feet = [Z, ...one.slice(0, nJ), ...flat].map((S) => K.feetOf(poseOf(S.u).ang).map((f) => V(...f)));
    const poses = [Z, ...one.slice(0, nJ), ...flat];
    contacts = feet[0].map((_f, n) => {
      const got = keeper(feet.map((f) => f[n]), poses, [], 5e-5);
      if (!got) throw Error(`${F.id}: no bone holds the point it stands on, ${n}`);
      return got;
    });
  }

  // ---- only the biggest go to the game: all of a size together
  const size = (it) => {
    const d = it.size ? [...it.size].sort((a, b) => b - a) : [it.rest, 2 * it.r, 2 * it.r].sort((a, b) => b - a);
    return Math.sqrt(d[0] * d[1]);
  };
  const sizes = [...parts.filter((x) => !x.lit && !x.must).map(size), ...spans.map(size)].sort((a, b) => b - a);
  const lit = parts.filter((x) => x.lit).length;
  let least = 0;
  const room = opt.parts - lit;
  if (sizes.length > room) {
    least = sizes[room - 1];
    while (sizes.filter((v) => v >= least * (1 - 1e-6)).length > room) least = sizes[sizes.findLastIndex((v) => v > least * (1 + 1e-6))];
  }
  const keep = (it) => it.lit || it.must || size(it) >= least * (1 - 1e-6);
  const mine = new Set([...parts, ...spans].filter(keep));
  spans.forEach((x, k) => x.kind && mine.has(x) && mine.add(spans[k - 1])); // a cylinder and the rod in it
  if (opt.bare) settle([...parts, ...spans].filter((x) => !x.stage), mine, [Z, ...all.filter((_S, k) => k % Math.ceil(all.length / 16) === 1)].map((S) => (bone) => worldOf(S, bone)));
  const dropped = parts.length + spans.length - mine.size;
  return {F, K, fig, nJ, nC, NI, bones, parts: parts.filter((x) => mine.has(x)), spans: spans.filter((x) => mine.has(x)), costume, contacts, left, dropped, least, tries, at, worldOf};
}

// ------------------------------------------------------------ nothing hangs in the air
// With the shell off, a part or two that touch nothing else: what the model joins them by is kept too, small as it is;
// if no single part does, they go. A larger piece (a head) is always joined, by as many as it takes.
const TOUCH = 0.008; // m
function settle(items, mine, worlds) {
  // each as a solid, in each of a few poses: points all over it, and how far a point is from it
  const solids = worlds.map(() => new Map());
  const solid = (it, pose = 0) => {
    if (solids[pose].has(it)) return solids[pose].get(it);
    const world = worlds[pose];
    const m = new THREE.Matrix4();
    let [half, ball] = [null, it.shape === 'Ball'];
    if (it.size) {
      const [x, y] = [it.right, it.up].map((d) => d.clone().normalize());
      m.makeBasis(x, y, V().crossVectors(x, y)).setPosition(it.at).premultiply(world(it.bone));
      half = it.size.map((v) => v / 2);
    } else {
      const [a, b] = [it.a, it.b].map(([bone, p]) => p.clone().applyMatrix4(world(bone)));
      if (it.kind === 1 && it.len) b.sub(a).setLength(it.len).add(a); // a cylinder's body, on its anchor
      const y = b.clone().sub(a);
      half = [it.r, y.length() / 2, it.r];
      const x = V().crossVectors(y.normalize(), Math.abs(y.y) < 0.9 ? V(0, 1, 0) : V(1, 0, 0)).normalize();
      m.makeBasis(x, y, V().crossVectors(x, y)).setPosition(a.lerp(b, 0.5));
    }
    const back = m.clone().invert();
    const round = it.shape === 'Rod' || !it.size;
    const steps = half.map((h) => Math.max(1, Math.ceil(h / 0.01)));
    const points = [];
    for (let i = -steps[0]; i <= steps[0]; i++) for (let j = -steps[1]; j <= steps[1]; j++) for (let k = -steps[2]; k <= steps[2]; k++) {
      if (Math.abs(i) < steps[0] && Math.abs(j) < steps[1] && Math.abs(k) < steps[2]) continue; // its outside
      const e = [i / steps[0], j / steps[1], k / steps[2]];
      const l = ball ? Math.hypot(...e) : 1;
      const c = round ? Math.max(1, Math.hypot(e[0], e[2])) : l;
      points.push(V((e[0] * half[0]) / c, (e[1] * half[1]) / (ball ? l : 1), (e[2] * half[2]) / c).applyMatrix4(m));
    }
    const off = V();
    const far = (p) => {
      off.copy(p).applyMatrix4(back);
      if (ball) return (Math.hypot(off.x / half[0], off.y / half[1], off.z / half[2]) - 1) * Math.min(...half);
      const y = Math.abs(off.y) - half[1];
      if (round) return Math.hypot(Math.max(0, Math.hypot(off.x, off.z) - half[0]), Math.max(0, y));
      return Math.hypot(Math.max(0, Math.abs(off.x) - half[0]), Math.max(0, y), Math.max(0, Math.abs(off.z) - half[2]));
    };
    const made = {points, far, at: V().setFromMatrixPosition(m), r: Math.hypot(...half)};
    solids[pose].set(it, made);
    return made;
  };
  const points = (it) => solid(it).points;
  const known = new Map();
  const gap = (one, two) => {
    if (!known.has(one)) known.set(one, new Map());
    const mine = known.get(one);
    if (!mine.has(two)) {
      let most = 0;
      for (let pose = 0; pose < worlds.length && most < 4 * TOUCH; pose++) {
        const [p, q] = [solid(one, pose), solid(two, pose)];
        if (p.at.distanceTo(q.at) > p.r + q.r + 4 * TOUCH) most = Infinity;
        else most = Math.max(most, Math.min(...p.points.map(q.far), ...q.points.map(p.far)));
      }
      mine.set(two, most);
    }
    return mine.get(two);
  };
  const touch = (one, two, wide = 1) => gap(one, two) < wide * TOUCH;
  // A cylinder hangs on what it touches, and holds nothing up. (Parts come before spans in items.)
  const has = items.filter((it) => mine.has(it));
  const spare = items.filter((it) => !mine.has(it) && it.size);
  const seen = new Set();
  const islands = [];
  for (const it of has) {
    if (seen.has(it)) continue;
    const island = [it];
    seen.add(it);
    for (const one of island) if (one.size) for (const two of has) if (!seen.has(two) && touch(one, two)) island.push(two), seen.add(two);
    islands.push(island);
  }
  islands.sort((a, b) => b.length - a.length);
  const main = islands.shift();
  const apart = islands.filter((island) => !island.some((it) => points(it).some((p) => p.y < 0.01))); // (the post it is docked to stands by itself)
  // the shortest way over parts that were left out, from an island to the rest
  const way = (island, wide) => {
    const from = new Map(spare.filter((it) => island.some((one) => (one.size || island.length <= 2) && touch(it, one, wide))).map((it) => [it, null]));
    for (const it of from.keys()) {
      if (main.some((one) => one.size && touch(it, one, wide))) {
        const chain = [];
        for (let on = it; on; on = from.get(on)) chain.push(on);
        return chain;
      }
      for (const next of spare) if (!from.has(next) && touch(it, next, wide)) from.set(next, it);
    }
  };
  const loose = (island) => island.length <= 2 && island.every((it) => it.mat === MATS.Metal); // not worth more than a part to hold it
  for (let wide = 1; wide <= 3; wide++) {
    for (let k = 0; k < apart.length; k++) {
      const chain = way(apart[k], wide);
      if (!chain || (loose(apart[k]) && (wide > 1 || chain.length > 1))) continue;
      for (const it of chain) mine.add(it);
      main.push(...chain, ...apart.splice(k, 1)[0]);
      k = -1; // what could not be joined before may be now
    }
  }
  for (const island of apart) {
    if (!loose(island)) throw Error(`${island.length} parts hang in the air, and nothing in the model joins them`);
    for (const it of island) mine.delete(it);
  }
}

// ------------------------------------------------------------ the data, as the game's file has it
const n = (v) => {
  const r = Number(v.toFixed(5));
  return Object.is(r, -0) ? 0 : r;
};
const list = (v) => arr(v).map(n);
/** a study as plain data: what the Luau file holds (model.mjs poses the same) */
function dataOf(S) {
  const {F, K} = S;
  const clips = K.CLIP_IDS.map((id) => {
    const C = K.CLIPS[id];
    const rows = K.rowsOf(id);
    return {
      Id: id, Name: C.name, Bpm: C.bpm, Loop: !!C.loop, Next: C.next, From: C.from, After: C.after, Perch: C.perch,
      Leap: C.leap && {Hop: C.leap.hop, Along: C.leap.along, Tumble: C.leap.tumble},
      Phases: C.phases.map(([from, name]) => [from, name]),
      Rows: Object.fromEntries(K.CH.filter((c) => rows[c.id].includes('x')).map((c) => [c.id, rows[c.id]])),
    };
  });
  const data = {};
  const need = new Set();
  for (const [b] of S.contacts ?? []) for (let k = b; k; k = S.bones[k].parent) need.add(k);
  Object.assign(data, {
    Id: F.id, Name: F.name, Stud: n(K.STUD), Height: n(K.HEIGHT ?? 0), Dead: K.DEAD,
    ...(F.game ?? {}), // numbers of its own that the game wants (metres)
    Leg: K.LEG && {Thigh: K.LEG.thigh, Shank: K.LEG.shank, Ankle: K.LEG.ankle},
    Stage: K.STAGE_CLIPS.filter((id) => !K.CLIPS[id]?.from && K.CLIP_IDS.includes(id)),
    Damage: F.DAMAGE,
    Channels: K.CH.map((c) => [c.id, c.name, c.bore, c.stroke, c.out, c.back, c.n, !!c.single]),
    Joints: K.JOINTS.map((j) => [j.id, j.name, j.cyl.map((c) => c.id), j.arm, j.hz, j.zeta]),
    Fly: K.FLY && {Centre: K.FLY.centre, Mass: K.FLY.mass, Kick: K.FLY.kick, Eff: K.FLY.eff, Grip: K.FLY.grip, Hold: K.FLY.hold, Leap: {To: K.FLY.leap.to, Pitch: n(K.FLY.leap.pitch ?? 0), Catch: !!K.FLY.leap.catch}},
    Clips: clips,
    // parent, where (3), right (3), up (3), the axis it turns about (3), turns: input, by how much ..., slides: input, x, y, z ...
    Bones: S.bones.slice(1).map((b) => [b.parent, ...list(b.p), ...list(b.x), ...list(b.y), ...list(b.axis), b.turn.flatMap(([i, k]) => [i + 1, n(k)]), b.slide.flatMap(([i, v]) => [i + 1, ...list(v)])]),
    // bone, shape, size (3), where (3), right (3), up (3), colour (3), material, the stage of damage that takes it, the input that lights it
    Parts: S.parts.map((x) => [x.bone, SHAPES[x.shape], ...x.size.map(n), ...list(x.at), ...list(x.right), ...list(x.up), ...x.color.map((c) => Number(c.toFixed(3))), x.mat, x.stage, x.lit]),
    // bone and point (3) of each end, radius, kind (0 from end to end, 1 a body at the first end, 2 a body in the middle), the body's length, colour (3), material, stage
    Spans: S.spans.map((x) => [x.a[0], ...list(x.a[1]), x.b[0], ...list(x.b[1]), n(x.r), x.kind, n(x.len), ...x.color.map((c) => Number(c.toFixed(3))), x.mat, x.stage]),
    // bone, 1 a ball, 2 a tube, 3 a loft, 4 turned or 5 a ring, colour (3), its numbers (Skin.lua says which), 1: it never comes off
    Skin: S.costume.length ? S.costume.map(([b, kind, color, numbers, stays]) => [b, kind, color, numbers.map(n), stays]) : undefined,
    SkinToo: S.costume.length ? S.parts.flatMap((x, k) => (x.worn && !x.stage ? [k + 1] : [])) : undefined, // the parts of those that never do
    Contacts: S.contacts?.map(([b, at]) => [b, ...list(at)]),
    ContactBones: S.contacts && [...need].sort((a, b) => a - b),
  });
  if (F.plainer) data.Plainer = F.plainer(data, (u) => bonesOf(data, u)).map((p) => pruned(data, p));
  return data;
}
/** plainer bodies on the same machine, for one seen from further off: {Parts, Spans} on only the bones they need */
function pruned(data, {Parts, Spans, Skin, SkinToo}) {
  const need = new Set();
  for (const b of [...Parts.map((p) => p[0]), ...Spans.flatMap((s) => [s[0], s[4]])]) for (let k = b; k; k = data.Bones[k - 1][0]) need.add(k);
  const kept = [...need].sort((a, b) => a - b);
  const now = (b) => (b ? kept.indexOf(b) + 1 : 0);
  return {
    Bones: kept.map((b) => [now(data.Bones[b - 1][0]), ...data.Bones[b - 1].slice(1)]),
    Parts: Parts.map((p) => [now(p[0]), ...p.slice(1)]),
    Spans: Spans.map((s) => [now(s[0]), ...s.slice(1, 4), now(s[4]), ...s.slice(5)]),
    Skin: Skin?.map((s) => [now(s[0]), ...s.slice(1)]),
    SkinToo,
  };
}

const lua = (v, depth = 0) => {
  if (v === undefined || v === null) return 'nil';
  if (typeof v === 'string') return JSON.stringify(v);
  if (typeof v !== 'object') return String(v);
  if (Array.isArray(v)) {
    const flat = v.every((e) => typeof e !== 'object' || e === null);
    if (flat || depth > 1) return `{ ${v.map((e) => lua(e, depth + 2)).join(', ')} }`;
    return `{\n${v.map((e) => `${'\t'.repeat(depth + 1)}${lua(e, depth + 1)},`).join('\n')}\n${'\t'.repeat(depth)}}`;
  }
  const keys = Object.keys(v).filter((k) => v[k] !== undefined && v[k] !== null);
  if (depth > 1) return `{ ${keys.map((k) => `${k} = ${lua(v[k], depth + 2)}`).join(', ')} }`;
  return `{\n${keys.map((k) => `${'\t'.repeat(depth + 1)}${k} = ${lua(v[k], depth + 1)},`).join('\n')}\n${'\t'.repeat(depth)}}`;
};

function fileOf(S, data = dataOf(S)) {
  const {F} = S;
  return [
    '--!strict',
    '--[[',
    `\t${GAME[F.id].file}: ${F.name}, for the game. Made by tools/animatronic/export.mjs from its teardown model`,
    `\t(tools/animatronic): do not change it here; change the model or its tapes and run that again.`,
    '',
    `\tIts machine (Channels, Joints, Clips: what Shared/Machines/Machine plays) and a plain model of`,
    `\t${data.Parts.length} parts and ${data.Spans.length} stretched bars on ${data.Bones.length} bones (Shared/Machines/Figure poses it), in metres.`,
    `\tA bone: parent (0: the figure), where, right, up, the axis it turns about, { input, radians for each ... },`,
    `\t{ input, x, y, z for each ... }. An input: a joint's angle, in Joints' order; then a valve's cylinder (0 to 1),`,
    `\tin Channels' order; then the root's height and its pitch.`,
    `\tA part: bone, shape (1 Ball, 2 Block, 3 Rod along its up, 4 Wedge), size, where, right, up, colour, material (1 plastic,`,
    `\t2 metal, 3 glows), the stage of damage that takes it off (0: never), the input that lights it (0: none).`,
    `\tA span: bone and point of one end, of the other, radius, kind (0 end to end, 1 a body at the first end, 2 a`,
    `\tbody in the middle), the body's length, colour, material, stage.`,
    ...(data.Skin ? [`\tSkin: its shell again, as the model shapes it, for Shared/Machines/Skin to make smooth meshes of.`, `\tSkinToo: the parts it draws as well, besides those with a stage.`] : []),
    ...(data.Plainer ? [`\tPlainer: the same machine with fewer parts (${data.Plainer.map((p) => p.Parts.length + p.Spans.length).join(', then ')}), on only the bones they need.`] : []),
    ']]',
    '',
    `return table.freeze(${lua(data)}) -- stylua: ignore`,
    '',
  ].join('\n');
}

// ------------------------------------------------------------ the same data, posed here (as Figure.lua does it)
/** every bone's place in the figure, from the data: [{p, x, y, z}] with [0] the figure itself; u: the inputs */
function bonesOf(data, u) {
  const out = [{p: V(), x: V(1, 0, 0), y: V(0, 1, 0), z: V(0, 0, 1)}];
  for (const b of data.Bones) {
    const P = out[b[0]];
    const [turn, slide] = [b[13], b[14]];
    let a = 0;
    for (let k = 0; k < turn.length; k += 2) a += turn[k + 1] * u[turn[k] - 1];
    const p = V(b[1], b[2], b[3]);
    for (let k = 0; k < slide.length; k += 4) p.add(V(slide[k + 1], slide[k + 2], slide[k + 3]).multiplyScalar(u[slide[k] - 1]));
    const axis = V(b[10], b[11], b[12]);
    const x = V(b[4], b[5], b[6]).applyAxisAngle(axis, a);
    const y = V(b[7], b[8], b[9]).applyAxisAngle(axis, a);
    const into = (v) => P.x.clone().multiplyScalar(v.x).addScaledVector(P.y, v.y).addScaledVector(P.z, v.z);
    const [wx, wy] = [into(x), into(y)];
    out.push({p: into(p).add(P.p), x: wx, y: wy, z: wx.clone().cross(wy)});
  }
  return out;
}
const pointOf = (B, v) => B.x.clone().multiplyScalar(v[0]).addScaledVector(B.y, v[1]).addScaledVector(B.z, v[2]).add(B.p);

/** how far the data's bones are from the model's, at worst (m), over the study's random poses */
function worst(S, data) {
  let off = 0;
  for (const T of S.tries) {
    const B = bonesOf(data, T.u);
    S.bones.forEach((b, k) => {
      if (!k) return;
      const W = split(S.worldOf(T, k));
      off = Math.max(off, W.p.distanceTo(B[k].p), W.x.distanceTo(B[k].x) * 0.1, W.y.distanceTo(B[k].y) * 0.1);
    });
  }
  return off;
}


/**
 * The data's parts where they are with inputs u, in the figure's own frame (m), as Figure.lua's Parts gives them:
 * [{shape, size, at, right, up, color, mat, stage, glow}], its parts and then its spans.
 */
function partsAt(data, u) {
  const B = bonesOf(data, u);
  const out = [];
  for (const p of data.Parts) {
    const b = B[p[0]];
    const way = (x, y, z) => b.x.clone().multiplyScalar(x).addScaledVector(b.y, y).addScaledVector(b.z, z);
    out.push({shape: SHAPE_NAMES[p[1]], size: [p[2], p[3], p[4]], at: pointOf(b, [p[5], p[6], p[7]]), right: way(p[8], p[9], p[10]), up: way(p[11], p[12], p[13]), color: [p[14], p[15], p[16]], mat: p[17], stage: p[18], glow: p[19] ? u[p[19] - 1] : undefined});
  }
  for (const s of data.Spans) {
    const a = pointOf(B[s[0]], [s[1], s[2], s[3]]);
    const dir = pointOf(B[s[4]], [s[5], s[6], s[7]]).sub(a);
    const len = Math.max(dir.length(), 1e-9);
    dir.multiplyScalar(1 / len);
    const [r, kind, body] = [s[8], s[9], s[10]];
    const long = kind ? body : len;
    const right = (Math.abs(dir.y) < 0.9 ? V(dir.z, 0, -dir.x) : V(0, -dir.z, dir.y)).normalize();
    out.push({shape: 'Rod', size: [2 * r, long, 2 * r], at: a.addScaledVector(dir, kind === 1 ? body / 2 : len / 2), right, up: dir, color: [s[11], s[12], s[13]], mat: s[14], stage: s[15]});
  }
  return out;
}

return {study, dataOf, fileOf, bonesOf, pointOf, partsAt, worst};
}
