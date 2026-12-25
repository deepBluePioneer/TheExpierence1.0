// The kit every figure of the cast is built with, in metres, from code: materials, shapes, a joint (a pivot, a crank
// and its cylinder, placed by the figure's machine so its lengths are exact), and the parts of the frame all three
// share: the air dock, the pelvis with its air receiver and two legs, the waist (a turntable, then the lean), the
// neck (turn, nod, tilt) and the eyes. A figure (dodo.js, owl.js, maestro.js) gives the numbers and adds its own
// frame and costume. Each faces +z, its left is +x, and it stands on y = 0. Nothing here imports three.js: the caller
// hands it in, so the teardown page and the museum's level viewer build the same figures with their own copies.
//
//   const rig = makeRig(THREE, kin, COL, D, {flat})      kin: the figure's machine; D: where its parts are
//   rig.dock(); rig.walk(costume); rig.waist(); rig.neck(parent); rig.eyes(parent) ...
//   const figure = rig.finish(anchors)
//   figure.update(pose, {shell, explode, damage, dock})
//                                            pose from the machine; shell: {head, body, legs} 0 (off) .. 1; damage
//                                            0 .. 5: the costume knocked off piece by piece; dock: its air dock shown
//   figure.root, figure.walk, figure.anchors   the model; the part of it that walks (all but its dock); named points
// fine: how small its smallest parts may be (1 for the cast; less for a miniature machine).
export function makeRig(THREE, kin, COL, D, {flat = false, fine = 1} = {}) {
  const {CH, HIP, J, LEG, REST} = kin;
  const DEAD = kin.DEAD ?? 0.06; // a cylinder's length closed, less its stroke
  const V3 = THREE.Vector3;
  const v = (x, y, z) => new V3(x, y, z);
  const X = v(1, 0, 0);
  const Y = v(0, 1, 0);
  const Z = v(0, 0, 1);
  const root = new THREE.Group();

  // ------------------------------------------------------------ materials
  const M = (color, rough = 0.7, metal = 0, more = {}) =>
    flat ? new THREE.MeshLambertMaterial({color, ...more}) : new THREE.MeshStandardMaterial({color, roughness: rough, metalness: metal, envMapIntensity: 0.5, ...more});
  const FRAME = M(COL.frame, 0.55, 0.3);
  const STEEL = M(COL.steel, 0.34, 0.85);
  const BRASS = M('#b28a3e', 0.38, 0.8);
  const DARK = M('#24272c', 0.5, 0.2);
  const TANK = M('#66706a', 0.5, 0.3);
  const EYE = M('#f4f0e6', 0.25);
  const IRIS = M(COL.iris ?? '#c98a2b', 0.3);
  const PUPIL = M('#141416', 0.3);
  const LID = M(COL.lid ?? '#9aa9b8', 0.6);
  // the costume: one material to a region and colour, so a region can fade
  const skins = {head: {}, body: {}, legs: {}};
  const skin = (region, color) => (skins[region][color] ??= M(color, 0.86, 0, {side: THREE.DoubleSide}));
  const shells = []; // {mesh, home, out, stage}: where it sits, which way it goes when pulled apart, when it is lost
  let tear = 0; // the stage of damage that knocks off the pieces made next (0: never)

  // ------------------------------------------------------------ shapes
  const put = (parent, geo, mat, at) => {
    const m = new THREE.Mesh(geo, mat);
    if (at) m.position.copy(at);
    m.castShadow = true;
    m.receiveShadow = true;
    parent.add(m);
    return m;
  };
  const box = (w, h, d) => new THREE.BoxGeometry(w, h, d);
  const rod = (r, len, n = 12) => new THREE.CylinderGeometry(r, r, len, n);
  const UNIT = new THREE.CylinderGeometry(1, 1, 1, 14);
  const UNIT_BOX = new THREE.BoxGeometry(1, 1, 1);
  // stretch a unit shape (a rod, or a square bar) from a to b
  const span = (m, a, b, r, r2 = r) => {
    const dir = b.clone().sub(a);
    const len = dir.length();
    m.position.copy(a).addScaledVector(dir, 0.5);
    m.scale.set(r, Math.max(len, 1e-5), r2);
    m.quaternion.setFromUnitVectors(Y, dir.multiplyScalar(1 / Math.max(len, 1e-9)));
    return m;
  };
  const strut = (parent, a, b, r, mat = FRAME) => span(put(parent, UNIT, mat), a, b, r);
  const bar = (parent, a, b, w, mat = FRAME, t = w) => span(put(parent, UNIT_BOX, mat), a, b, w, t);
  const axle = (parent, at, axis, r, len, mat = STEEL) => {
    const m = put(parent, rod(r, len), mat, at);
    m.quaternion.setFromUnitVectors(Y, axis);
    return m;
  };
  // an ellipse swept along a path: points [x, y, z], radii [across the side vector, across the other] at each
  const loft = (path, radii, side = [1, 0, 0], around = 14) => {
    const P = path.map((p) => v(...p));
    const pos = [];
    const idx = [];
    const n = P.length;
    for (let i = 0; i < n; i++) {
      const t = P[Math.min(n - 1, i + 1)].clone().sub(P[Math.max(0, i - 1)]).normalize();
      const s = v(...side);
      s.addScaledVector(t, -s.dot(t)).normalize();
      const top = new V3().crossVectors(t, s);
      for (let k = 0; k < around; k++) {
        const a = (k / around) * Math.PI * 2;
        const q = P[i].clone().addScaledVector(s, Math.cos(a) * radii[i][0]).addScaledVector(top, Math.sin(a) * radii[i][1]);
        pos.push(q.x, q.y, q.z);
      }
    }
    for (let i = 0; i < n - 1; i++)
      for (let k = 0; k < around; k++) {
        const a = i * around + k;
        const b = i * around + ((k + 1) % around);
        idx.push(a, b, a + around, b, b + around, a + around);
      }
    pos.push(P[0].x, P[0].y, P[0].z, P[n - 1].x, P[n - 1].y, P[n - 1].z);
    for (let k = 0; k < around; k++) {
      idx.push(n * around, (k + 1) % around, k);
      idx.push(n * around + 1, (n - 1) * around + k, (n - 1) * around + ((k + 1) % around));
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    g.setIndex(idx);
    g.computeVertexNormals();
    g.userData.loft = {path, radii, side}; // what it was made from: the game's plainer copy is built from this (export.mjs)
    return g;
  };
  const ball = fine < 1 ? new THREE.SphereGeometry(1, 12, 8) : new THREE.SphereGeometry(1, 40, 28);
  const half = (front) => new THREE.SphereGeometry(1, 28, 28, front ? 0 : Math.PI, Math.PI);
  const shell = (region, parent, geo, color, at = v(0, 0, 0), out = v(0, 0, 0), scale = null) => {
    const m = put(parent, geo, skin(region, color), at);
    if (scale) m.scale.set(...scale);
    m.renderOrder = 4;
    shells.push({mesh: m, home: at.clone(), out, region, stage: tear});
    Object.assign(m.userData, {stage: tear, region}); // for the game's copy (export.mjs)
    return m;
  };

  // ------------------------------------------------------------ a joint: a pivot, a crank and its cylinder
  // The moving group turns about n at the pivot; its crank lies along eu when the group has not turned. The cylinder
  // runs from an anchor on the parent (worked out by kin.js so its closed and open lengths are exact) to the crank's
  // pin. A pair is two bodies back to back, a rod out of each end. brace: where on the parent a strut holds the
  // anchor, or a function of the anchor. key: a name of its own, when more than one mount follows the same joint
  // (several cylinders on one valve).
  const cyls = [];
  const groups = {};
  const mount = (j, parent, pivot, n, eu, {offset = 0, plane = 0, brace = null, arm = true, key = j.id} = {}) => {
    const ev = new V3().crossVectors(n, eu);
    const o = pivot.clone().addScaledVector(n, plane);
    const g = new THREE.Group();
    g.position.copy(pivot);
    parent.add(g);
    groups[key] = {g, n, offset, id: j.id};
    const w = Math.min(0.02, Math.max(0.006 * fine, j.arm * 0.3));
    if (arm) {
      bar(g, n.clone().multiplyScalar(plane), n.clone().multiplyScalar(plane).addScaledVector(eu, j.arm), w, FRAME, w * 0.6);
      axle(g, n.clone().multiplyScalar(plane).addScaledVector(eu, j.arm), n, w * 0.45, w * 1.6);
    }
    if (plane) strut(g, v(0, 0, 0), n.clone().multiplyScalar(plane), w * 0.5, STEEL);
    const aA = j.pair ? offset + j.phiS - j.beta : offset + j.beta;
    const anchor = o.clone().addScaledVector(eu, j.d * Math.cos(aA)).addScaledVector(ev, j.d * Math.sin(aA));
    const rb = (j.cyl[0].bore * 0.0254) / 2 + 0.003 * fine;
    const rr = Math.max(0.0025 * fine, rb * 0.32);
    put(parent, box(rb * 2.4, rb * 2.4, rb * 2.4), DARK, anchor);
    if (brace) strut(parent, anchor, typeof brace === 'function' ? brace(anchor) : brace, Math.max(0.005 * fine, rb * 0.5));
    const rods = j.rows.map(() => M(COL.steel, 0.3, 0.85));
    const parts = j.pair
      ? {rodA: put(parent, UNIT, rods[0]), bodyA: put(parent, UNIT, STEEL), bodyB: put(parent, UNIT, STEEL), rodB: put(parent, UNIT, rods[1]), eye: put(parent, ball, rods[1])}
      : {body: put(parent, UNIT, STEEL), rod: put(parent, UNIT, rods[0]), eye: put(parent, ball, rods[0])};
    parts.eye.scale.setScalar(rr * 1.9);
    // parent, g and pinAt (the crank's pin, in the moving group's own frame): what the game's copy is made from (export.mjs)
    cyls.push({j, o, eu, ev, offset, anchor, rb, rr, rods, parts, parent, g, pinAt: n.clone().multiplyScalar(plane).addScaledVector(eu, j.arm), pin: new V3(), dir: new V3(), a: new V3(), b: new V3()});
    for (const m of Object.values(parts)) m.userData.cyl = true;
    g.anchor = anchor;
    return g;
  };
  const mark = (parent, x, y, z) => {
    const o = new THREE.Object3D();
    o.position.set(x, y, z);
    parent.add(o);
    return o;
  };
  const posed = []; // what else follows the pose: (pose) => {}

  // ------------------------------------------------------------ the dock: where it stands for the show
  // A plate bolted to the stage behind its heels, and a post whose coupler fills the air receiver on its back.
  const gDock = new THREE.Group();
  root.add(gDock);
  const dock = () => {
    const [dw, dh, dd] = D.dock.size;
    const z = D.dock.z;
    const post = D.dock.post;
    const [tx, ty, tz] = D.tank.at;
    put(gDock, box(dw, dh, dd), FRAME, v(0, dh / 2, z));
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) put(gDock, rod(0.013, 0.012, 6), STEEL, v(sx * (dw / 2 - 0.04), dh + 0.006, z + sz * (dd / 2 - 0.04)));
    put(gDock, box(0.04, post, 0.04), FRAME, v(0, dh + post / 2, z - 0.02));
    strut(gDock, v(0, post, z - 0.02), v(tx, ty - 0.05, tz - 0.092), 0.012);
    strut(gDock, v(tx, ty - 0.05, tz - 0.092), v(tx, ty - 0.041, tz - 0.048), 0.017, BRASS);
    put(gDock, new THREE.TubeGeometry(new THREE.CatmullRomCurve3([v(0.03, 0.02, z - 0.06), v(0.035, post * 0.5, z - 0.05), v(0.03, post * 0.94, z - 0.035), v(tx + 0.005, ty - 0.055, tz - 0.13)]), 20, 0.007, 8), DARK);
    return gDock;
  };

  // ------------------------------------------------------------ everything that walks: pelvis, air, legs
  // It sinks and rises on the planted leg (pose.root.y). The hips' cranks point back under the body, their cylinders
  // above them; a knee's cylinder lies along its thigh. A sprung ankle keeps each foot level.
  // costume(sx, {gHip, gKnee, gAnkle, toes}) dresses a leg; sx: 1 its left, -1 its right.
  const gWalk = new THREE.Group();
  root.add(gWalk);
  const ankles = [];
  const walk = (costume) => {
    put(gWalk, box(2 * D.legX - 0.04, 0.04, 0.04), FRAME, v(0, HIP, 0));
    axle(gWalk, v(0, HIP, 0), X, 0.011, 2 * (D.legX + D.hipOut) + 0.03);
    put(gWalk, rod(D.turnR ?? 0.1, 0.015, 32), STEEL, v(0, D.turnY - 0.0075, 0));
    {
      const T = D.tank;
      const at = v(...T.at);
      axle(gWalk, at, X, T.r, T.len, TANK);
      for (const sx of [-1, 1]) {
        put(gWalk, ball, TANK, at.clone().add(v((sx * T.len) / 2, 0, 0))).scale.set(T.r * 0.5, T.r, T.r);
        strut(gWalk, at.clone().add(v(sx * 0.05, 0.03, T.r - 0.01)), v(sx * 0.05, HIP - 0.01, -0.02), 0.008);
      }
      put(gWalk, new THREE.TubeGeometry(new THREE.CatmullRomCurve3([v(0.07, at.y, at.z + T.r), v(0.09, at.y + 0.015, -0.07), v(0.07, HIP + 0.005, -0.035), v(0.05, HIP + 0.01, -0.02)]), 16, 0.007, 8), DARK);
    }
    const [toeY, toeZ] = [D.toe[0] - LEG.ankle, D.toe[1]]; // the toe hinge, from the ankle
    const [soleW, soleL, soleZ = 0] = D.sole ?? [0.075, 0.21];
    const [toeW, toeL] = D.toePlate ?? [0.09, 0.17];
    const legs = [];
    let gFoot;
    for (const sx of [1, -1]) {
      const side = sx > 0 ? 'L' : 'R';
      const [jHip, jKnee] = [J[`hip${side}`], J[`knee${side}`]];
      const gHip = mount(jHip, gWalk, v(sx * D.legX, HIP, 0), v(-1, 0, 0), v(0, 0, -1), {plane: -sx * D.hipOut, brace: v(sx * (D.legX - 0.03), HIP + 0.02, -0.02)});
      bar(gHip, v(0, 0.02, 0), v(0, -LEG.thigh - 0.015, 0), 0.03);
      // the knee's crank stands so that its cylinder's foot lands straight up the thigh
      const gKnee = mount(jKnee, gHip, v(0, -LEG.thigh, 0), X, v(0, Math.cos(jKnee.beta), -Math.sin(jKnee.beta)), {plane: -sx * D.kneeIn, brace: v(0, -LEG.thigh + jKnee.d, 0)});
      axle(gHip, v(0, -LEG.thigh, 0), X, 0.009, 0.11);
      bar(gKnee, v(0, 0.015, 0), v(0, -LEG.shank, 0), 0.03);
      axle(gKnee, v(0, -LEG.shank, 0), X, 0.008, 0.09);
      const gAnkle = new THREE.Group();
      gAnkle.position.set(0, -LEG.shank, 0);
      gKnee.add(gAnkle);
      ankles.push({g: gAnkle, hip: jHip.id, knee: jKnee.id});
      put(gAnkle, box(0.05, 0.045, 0.07), FRAME, v(0, -0.0225, 0.005));
      put(gAnkle, box(soleW, 0.006, soleL), FRAME, v(0, -LEG.ankle + 0.005, soleZ));
      // the toes hang on a hinge at the ball of the foot: one foot's tap if the figure has a foot tap (its right)
      let toes;
      if (sx < 0 && J.foot) {
        toes = gFoot = mount(J.foot, gAnkle, v(0, toeY, toeZ), v(-1, 0, 0), v(0, 0, -1), {plane: D.tapOut, brace: v(-0.02, -0.03, 0.03)});
      } else {
        toes = new THREE.Group();
        toes.position.set(0, toeY, toeZ);
        gAnkle.add(toes);
      }
      strut(gAnkle, v(0, -LEG.ankle + 0.008, toeZ), v(0, toeY, toeZ), 0.008);
      axle(toes, v(0, 0, 0), X, 0.007, toeW + 0.01);
      put(toes, box(toeW, 0.005, toeL), FRAME, v(0, 0.023 - D.toe[0], toeL / 2 + 0.005));
      const leg = {sx, gHip, gKnee, gAnkle, toes};
      costume?.(sx, leg);
      legs.push(leg);
    }
    tear = 0;
    return {gWalk, gFoot, legs};
  };

  // ------------------------------------------------------------ the waist: body turn, then lean
  // The spine stands on the lean pivot with the shoulder bar across it, hoops that carry the body's shell, and on
  // its back the valve manifold: a valve and its lamp to every tape row.
  let lamps = [];
  const waist = () => {
    const gTurn = mount(J.body, gWalk, v(0, D.turnY, 0), Y, Z, {plane: 0.045, brace: v(D.legX - 0.03, HIP + 0.02, 0.02)});
    put(gTurn, box(0.2, 0.015, 0.3), STEEL, v(0, 0.0075, -0.01));
    for (const sx of [-1, 1]) put(gTurn, box(0.02, 0.115, 0.04), FRAME, v(sx * 0.04, 0.0725, 0));
    const gLean = mount(J.lean, gTurn, v(0, D.leanY, 0), X, Y, {arm: false});
    const foot = D.mast ? v(0, D.mast[1], D.mast[0]) : gLean.anchor; // the mast the lean cylinder pushes from
    bar(gTurn, v(0, 0.015, foot.z), v(0, foot.y, foot.z), 0.025);
    axle(gLean, v(0, 0, 0), X, 0.012, 0.12);
    put(gLean, box(0.04, D.spineTop + 0.02, 0.04), FRAME, v(0, (D.spineTop - 0.02) / 2, 0));
    const [shX, shY] = D.shoulder;
    put(gLean, box(shX * 2 - 0.04, 0.03, 0.03), FRAME, v(0, shY, 0));
    const B = D.body;
    for (const y of D.hoops ?? [0.04, 0.27, 0.5]) {
      const f = Math.sqrt(1 - ((y - B.at[1]) / B.r[1]) ** 2);
      const [rx, rz] = [B.r[0] * f - 0.025, B.r[2] * f - 0.025];
      const ring = [];
      for (let i = 0; i <= 48; i++) ring.push([rx * Math.cos((i / 48) * 2 * Math.PI), y, B.at[2] + rz * Math.sin((i / 48) * 2 * Math.PI)]);
      put(gLean, loft(ring, ring.map(() => [0.006, 0.006]), [0, 1, 0], 6), FRAME);
      for (const sx of [-1, 1]) strut(gLean, v(sx * 0.02, y, 0), v(sx * rx, y, B.at[2]), 0.005);
      strut(gLean, v(0, y, 0.02), v(0, y, B.at[2] + rz), 0.005);
    }
    const PER = Math.ceil(CH.length / 2);
    const my = D.manifold ?? 0.43;
    put(gLean, box(PER * 0.026 + 0.02, 0.12, 0.05), DARK, v(0, my, -0.045));
    lamps = CH.map((_c, i) => {
      const at = v(((PER - 1) / 2 - (i % PER)) * 0.026, my + (i < PER ? 0.028 : -0.028), -0.082);
      put(gLean, box(0.02, 0.04, 0.024), BRASS, at);
      const m = M('#5a2a1c', 0.4, 0, {emissive: COL.accent, emissiveIntensity: 0});
      put(gLean, box(0.012, 0.012, 0.006), m, at.clone().add(v(0, 0.008, -0.014)));
      return m;
    });
    return {gTurn, gLean};
  };

  // ------------------------------------------------------------ the neck: turn, nod, tilt
  // On `parent` (the leaning frame, or a joint of the figure's own under the head): a shaft that turns, a yoke that
  // nods at its top and, if the figure has a tilt, a pivot that tilts on that. -> the head's frame is gTilt.
  // plane: how far up the shaft the head turn's crank and cylinders are (below its foot if less than 0).
  const neck = (parent, {brace = v(0.214, D.shoulder[1], 0.015), at = D.neck, blocks = parent, plane = 0.04} = {}) => {
    const gHead = mount(J.head, parent, v(...at), Y, Z, {plane, brace});
    if (blocks) for (const y of [0, 0.08]) put(blocks, box(0.05, 0.03, 0.05), FRAME, v(D.neck[0], D.neck[1] + y, D.neck[2]));
    axle(gHead, v(0, D.nodY / 2 - 0.005, 0), Y, 0.016, D.nodY + 0.03);
    put(gHead, box(0.1, 0.03, 0.03), FRAME, v(0, D.nodY - 0.03, 0));
    for (const sx of [-1, 1]) put(gHead, box(0.012, 0.05, 0.03), FRAME, v(sx * 0.044, D.nodY - 0.005, 0));
    const gNod = mount(J.nod, gHead, v(0, D.nodY, 0), X, v(0, 0, -1), {brace: v(0, D.nodY - 0.084, 0)});
    axle(gNod, v(0, 0, 0), X, 0.008, 0.11);
    put(gNod, box(0.05, 0.05, 0.05), FRAME, v(0, 0.01, 0));
    let gTilt;
    if (J.tilt) {
      axle(gNod, v(0, 0.03, -0.02), Z, 0.008, 0.12);
      gTilt = mount(J.tilt, gNod, v(0, 0.03, 0), Z, X, {plane: -0.06, brace: v(0.025, -0.01, -0.03)});
    } else {
      gTilt = new THREE.Group();
      gTilt.position.set(0, 0.03, 0);
      gNod.add(gTilt);
    }
    return {gHead, gNod, gTilt};
  };

  // ------------------------------------------------------------ the eyes and their lids
  // The left eye is driven; a tie rod over the top makes the right one follow. Two lids on one axle.
  // D.eye: [out, up, forward] in the head's frame; D.eyeAt: where on the skull their struts and braces start.
  const eyes = (gTilt) => {
    const [ex, ey, ez] = D.eye;
    const {bar: braceAt = [0, 0.02, 0.19], plate: [px, pz] = [0.052, 0.17]} = D.eyeAt ?? {};
    const eyeball = (g) => {
      put(g, ball, EYE).scale.setScalar(D.eyeR);
      const cap = (r, wide, mat) => {
        const geo = new THREE.SphereGeometry(r, 24, 8, 0, Math.PI * 2, 0, wide);
        geo.rotateX(Math.PI / 2);
        put(g, geo, mat);
      };
      cap(D.eyeR * 1.006, D.iris ?? 0.62, IRIS);
      cap(D.eyeR * 1.012, D.pupil ?? 0.36, PUPIL);
      bar(g, v(0, D.eyeR + 0.015, 0), v(0, D.eyeR + 0.015, -0.03), 0.007, FRAME, 0.004); // the lever the tie rod joins
    };
    const gEyeL = mount(J.eyes, gTilt, v(ex, ey, ez), Y, v(0, 0, -1), {plane: -D.eyeR - 0.01, brace: v(...braceAt)});
    const gEyeR = new THREE.Group();
    gEyeR.position.set(-ex, ey, ez);
    gTilt.add(gEyeR);
    for (const [g, sx] of [[gEyeL, 1], [gEyeR, -1]]) {
      eyeball(g);
      axle(gTilt, v(sx * ex, ey + 0.005, ez), Y, 0.004, 2 * D.eyeR + 0.04);
      for (const y of [ey + D.eyeR + 0.025, ey - D.eyeR - 0.015]) strut(gTilt, v(sx * px, y, pz), v(sx * ex, y, ez), 0.004);
    }
    const tie = put(gTilt, UNIT, STEEL);
    const gLids = mount(J.lids, gTilt, v(0, ey, ez), X, v(0, 0, -1), {brace: v(...braceAt)});
    axle(gLids, v(0, 0, 0), X, 0.004, ex * 2 + 0.1);
    for (const sx of [-1, 1]) put(gLids, new THREE.SphereGeometry(D.eyeR * 1.09, 22, 10, 0, Math.PI * 2, 0, (57 * Math.PI) / 180), LID, v(sx * ex, 0, 0));
    const up = D.eyeR + 0.015;
    posed.push((pose) => {
      const a = pose.ang.eyes;
      gEyeR.rotation.y = a;
      span(tie, v(ex - 0.03 * Math.sin(a), ey + up, ez - 0.03 * Math.cos(a)), v(-ex - 0.03 * Math.sin(a), ey + up, ez - 0.03 * Math.cos(a)), 0.003);
    });
    return {gEyeL, gEyeR, gLids};
  };

  // ------------------------------------------------------------ posing
  const finish = (anchors) => {
  const q = new THREE.Quaternion();
  const steel = new THREE.Color(COL.steel);
  const accent = new THREE.Color(COL.accent);
  const place = (m, from, dir, start, len, r) => {
    m.position.copy(from).addScaledVector(dir, start + len / 2);
    m.scale.set(r, Math.max(len, 1e-4), r);
    m.quaternion.copy(q);
  };
  const look = {head: -1, body: -1, legs: -1, explode: -1, damage: -1};
  /**
   * pose: {x: every cylinder 0..1, ang: every joint's angle, bits, root}; shell: how solid each region's costume is;
   * damage: 0 (whole) to 5, a stage's pieces falling away over each whole number; dock: its air dock is there
   */
  const update = (pose = REST, {shell: sh = {}, explode = 0, damage = 0, dock = true} = {}) => {
    for (const key in groups) {
      const {g, n, offset, id} = groups[key];
      g.quaternion.setFromAxisAngle(n, pose.ang[id] + offset);
    }
    gWalk.position.y = pose.root?.y ?? 0;
    gWalk.rotation.y = pose.root?.yaw ?? 0; // only a figure on many feet is carried sideways or round (machine.js)
    for (const a of ankles) a.g.quaternion.setFromAxisAngle(X, pose.ang[a.hip] - pose.ang[a.knee]);
    gDock.visible = dock;
    for (const f of posed) f(pose);
    for (const c of cyls) {
      const {j, parts: p} = c;
      const al = pose.ang[j.id] + c.offset;
      c.pin.copy(c.o).addScaledVector(c.eu, j.arm * Math.cos(al)).addScaledVector(c.ev, j.arm * Math.sin(al));
      c.dir.copy(c.pin).sub(c.anchor);
      const L = c.dir.length();
      c.dir.multiplyScalar(1 / L);
      q.setFromUnitVectors(Y, c.dir);
      p.eye.position.copy(c.pin);
      if (j.pair) {
        // the first cylinder rests extended and pulls in; the second takes up whatever length is left
        const eA = j.s * (1 - pose.x[j.rows[0]]);
        const body = j.s + DEAD - 0.03;
        const lead = DEAD / 3;
        place(p.rodA, c.anchor, c.dir, 0, lead + eA, c.rr);
        place(p.bodyA, c.anchor, c.dir, lead + eA, body, c.rb);
        place(p.bodyB, c.anchor, c.dir, lead + eA + body, body, c.rb);
        place(p.rodB, c.anchor, c.dir, lead + eA + 2 * body, L - (lead + eA + 2 * body), c.rr);
      } else {
        const body = j.s + DEAD * (7 / 12);
        place(p.body, c.anchor, c.dir, 0, body, c.rb);
        place(p.rod, c.anchor, c.dir, body, L - body, c.rr);
      }
      // the accent marks a valve that is open now
      if (pose.bits) c.rods.forEach((m, i) => m.color.copy(pose.bits[j.rows[i]] ? accent : steel));
    }
    if (pose.bits) lamps.forEach((m, i) => (m.emissiveIntensity = pose.bits[i] ? 0.9 : 0));
    // the costume: each region fades on its own, and the pieces slide apart
    for (const r of ['head', 'body', 'legs']) {
      const k = sh[r] ?? 1;
      if (Math.abs(k - look[r]) < 1e-3) continue;
      look[r] = k;
      for (const m of Object.values(skins[r])) {
        const clear = k < 0.995;
        if (m.transparent !== clear) {
          m.transparent = clear;
          m.needsUpdate = true;
        }
        m.opacity = k;
        m.depthWrite = k > 0.6;
        m.visible = k > 0.02;
      }
    }
    if (Math.abs(explode - look.explode) > 1e-4 || Math.abs(damage - look.damage) > 1e-4) {
      look.explode = explode;
      look.damage = damage;
      for (const s of shells) {
        // a piece knocked off: thrown outward, then it drops, then it is gone
        const k = s.stage ? Math.min(1, Math.max(0, damage - (s.stage - 1))) : 0;
        s.mesh.visible = k < 0.999;
        s.mesh.position.copy(s.home).addScaledVector(s.out, explode + 0.6 * k);
        s.mesh.position.y -= 1.5 * k * k;
      }
    }
  };
    update();
    return {root, walk: gWalk, update, anchors, groups, posed, cyls, DEAD, D, pieces: shells.map((s) => ({region: s.region, stage: s.stage}))};
  };

  return {
    THREE, v, X, Y, Z, root, gDock, gWalk, groups, posed,
    M, FRAME, STEEL, BRASS, DARK, TANK, EYE, IRIS, PUPIL, LID,
    put, box, rod, UNIT, UNIT_BOX, span, strut, bar, axle, loft, ball, half, mark, mount,
    /** dresses `parent` in a piece of costume: region 'head' | 'body' | 'legs'; out: which way it goes when pulled apart */
    shell,
    /** the pieces made next come off at this stage of damage (0: never) */
    tear: (stage) => (tear = stage),
    dock, walk, waist, neck, eyes, finish,
  };
}
