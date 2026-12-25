// The machine every figure of the cast runs on, with no drawing in it: a pneumatic stage-show figure of the late 1970s
// kind, in metres, seconds and radians. One input, time on a tape, drives everything:
//
//   time -> the tape's bits (one row a valve) -> each cylinder's extension (flow-limited, a constant speed out and
//   back) -> each joint's angle (the cylinder pushes a crank: an exact triangle) -> the frame's shake on its stops
//   -> where its feet are -> how far the planted one has carried it
//
// Every movement has two positions, as the real figures' had: a valve is open or shut. Three positions (eyes, head and
// body: left, centre, right) come from two cylinders mounted back to back, one resting extended and one retracted.
// A behaviour is a tape (CLIPS): the show, after hours, searching, roaming, running, stunned. Each has its own attack
// (ATTACK_OF), a tape played once that starts from what the behaviour was doing and goes back to it. Changing tape
// only changes which valves are open; the cylinders go on from where they are (createPlayer).
// A figure is its cylinders, its joints, its legs and its tapes (kin.js: the dodo; owl-kin.js; maestro-kin.js), handed
// to makeMachine. The panels read the same numbers that pose the model.
// A figure on two legs gives `leg`. One on many (hatchery/spider-kin.js) gives `feet`: where each foot is in its own
// frame; the feet that reach lowest are the planted ones, and the body goes where they put it: forward, sideways and
// round. One with none (hatchery/egg-kin.js) gives neither and stays where it is.
export const STUD = 0.28; // metres in a Roblox stud
// The stage's cast stands this much larger in the museum than it is modelled: a machine of its own `stud` (metres of the
// model in a stud). Well over a 5-stud player; walking, still through a doorway, 16 studs wide and 14 up to its sign.
export const CAST_SIZE = 1.5;
export const CAST_STUD = STUD / CAST_SIZE;
export const IN = 0.0254;
export const SUPPLY = 6.2e5; // Pa above the air outside: 6.2 bar, 90 psi shop air
export const ATM = 1.013e5;

// A cylinder, one to a tape row: bore and stroke in inches (stock sizes), seconds to travel out and back. The rod's
// diameter follows the bore and sets how much less air the return stroke takes.
// n: cylinders on the one valve (the air of all of them); single: a spring takes it back, so only the stroke out
// takes air. A bore of 0 is a relay: a tape row that switches something and moves nothing.
const ROD = {0.25: 0.125, 0.3125: 0.125, 0.4375: 0.1875, 0.75: 0.25, 1.0625: 0.3125, 1.5: 0.4375, 2: 0.625};
export const ch = (id, name, bore, stroke, out, back = out, {n = 1, single = false} = {}) => {
  const area = Math.PI * ((bore * IN) / 2) ** 2;
  const rod = Math.PI * (((ROD[bore] ?? 0) * IN) / 2) ** 2;
  const s = stroke * IN;
  // litres of free air a stroke takes: the swept volume at supply pressure, let down to the air outside
  const free = (v) => ((v * (SUPPLY + ATM)) / ATM) * 1000;
  return {id, name, bore, stroke, s, out, back, n, single, area, force: SUPPLY * area, airOut: n * free(area * s), airBack: single ? 0 : n * free((area - rod) * s)};
};

// ------------------------------------------------------------ writing a tape
// A row is a valve, a character a step (a sixteenth note), x the valve open. A row left out stays shut.
export const _ = '................';
export const X = 'xxxxxxxxxxxxxxxx';
export const BEAT = 'x...x...x...x...';
export const PUMP = 'xx..xx..xx..xx..';
export const bars = (...b) => b.join('');
/** a row of n steps, open over each [from, to) given: on(24, [0, 8], [14, 20]) */
export const on = (n, ...spans) => Array.from({length: n}, (_v, k) => (spans.some(([a, b]) => k >= a && k < b) ? 'x' : '.')).join('');
/** a row of n steps, open for `long` steps every `every` steps from `from` until `to`: beats(32, 4, 28, 4, 2) */
export const beats = (n, from, to, every, long = 1) => Array.from({length: n}, (_v, k) => (k >= from && k < to && (k - from) % every < long ? 'x' : '.')).join('');
/** rows laid over each other: a valve is open where any of them has it open */
export const mix = (...rows) => Array.from({length: Math.max(...rows.map((r) => r.length))}, (_v, k) => (rows.some((r) => r[k] === 'x') ? 'x' : '.')).join('');
/** a pattern said over and over for n steps: rep(32, 'x...') */
export const rep = (n, pattern) => pattern.repeat(Math.ceil(n / pattern.length)).slice(0, n);
// One stride of each leg in 12 steps: a knee folds and lifts its foot, its hip swings it forward, the knee
// straightens, then the other knee folds: the figure drops onto the forward foot, and that hip pulls it over.
export const GAIT = {kneeL: 'xxxx........', hipL: '..xxxxxx....', kneeR: '......xxxx..', hipR: 'xx......xxxx'};
export const gait = (n, G = GAIT) => Object.fromEntries(Object.entries(G).map(([k, r]) => [k, r.repeat(n)]));
export const strides = (n, a, b, per = 6) => Array.from({length: n}, (_v, k) => [k * per, k % 2 ? b : a]);

/**
 * A figure's machine: height (m, floor to its top standing), leg: {thigh, shank, ankle} (m), channels: the
 * cylinders [id, name, bore, stroke, out, back, {n, single}], joints: [id, name, [channels], arm, hz, zeta], clips:
 * its tapes by id ({name, bpm, loop, next | from, after, phases, rows}), stage: the tapes it plays standing on its stage.
 * feet: instead of leg, for a figure on many feet: (angle of a joint by id) => [[x, y, z], ...], each foot in the
 * figure's own frame (m; y over the floor it stands on with every foot down, z forward, x to its left).
 * dead: a cylinder's length closed, less its stroke (m): 60 mm for these sizes, less for miniature ones.
 */
export function makeMachine({height: HEIGHT, leg: LEG, feet: FEET, fly, channels, joints, clips: DEFS, stage = ['show', 'after'], dead: DEAD = 0.06, stud = STUD}) {
  const HIP = LEG ? LEG.thigh + LEG.shank + LEG.ankle : 0; // the hip's height standing
  const CH = channels.map((c) => ch(...c));
  const ROW = Object.fromEntries(CH.map((c, i) => [c.id, i]));

  // The joints: the crank's arm (m), and how the frame rings when the cylinder hits its stop (Hz, damping ratio).
  // A cylinder closed is its stroke and 60 mm of body and rod end; a back-to-back pair is two of them, 50 mm each.
  const joint = (id, name, chs, arm, hz, zeta) => {
    const cyl = chs.map((c) => CH[ROW[c]]);
    const pair = cyl.length === 2;
    const s = cyl[0].s;
    const S = pair ? 2 * s : s; // all the travel there is
    const L0 = pair ? 2 * (s + DEAD - 0.01) : s + DEAD; // pin to pin, closed
    // The crank turns through theta as the pin crosses a chord as long as the travel. The cylinder's far end is
    // anchored on that chord's line, so its length at either end of the swing is exact: closed, and closed + travel.
    const theta = 2 * Math.asin(S / (2 * arm));
    // in the crank's own plane, the arm along x when the cylinder is closed
    const ux = (arm * Math.cos(theta) - arm) / S;
    const uy = (arm * Math.sin(theta)) / S;
    const ax = arm - ux * L0;
    const ay = -uy * L0;
    const d = Math.hypot(ax, ay);
    const beta = Math.atan2(ay, ax);
    /** how far the arm has turned (radians) with the cylinder e metres out */
    const phi = (e) => beta + Math.acos(Math.min(1, Math.max(-1, (arm * arm + d * d - (L0 + e) ** 2) / (2 * arm * d))));
    const phiS = phi(s);
    return {
      id, name, cyl, pair, arm, s, S, L0, theta, d, beta, phi, phiS, hz, zeta,
      rows: chs.map((c) => ROW[c]),
      /** metres out, from the valves' cylinders (0..1 each): a pair rests in the middle, its first cylinder extended */
      ext: (x) => (pair ? s * (1 - x[0]) + s * x[1] : s * x[0]),
      /** the joint's angle: 0 at rest; a pair's is positive to the figure's left */
      ang: (e) => (pair ? phiS - phi(e) : phi(e)),
      range: pair ? [phiS - theta, phiS] : [0, theta],
    };
  };
  const JOINTS = joints.map((j) => joint(...j));
  const J = Object.fromEntries(JOINTS.map((j) => [j.id, j]));
  const JN = Object.fromEntries(JOINTS.map((j, k) => [j.id, k]));

  // ------------------------------------------------------------ the legs
  // Seen from the side, z forward and y up, from the hip: the thigh hangs down and swings forward by the hip's angle,
  // the shank folds back from it by the knee's. A sprung ankle keeps the foot level. reach: how far down the sole is.
  const leg = (hip, knee) => ({
    z: LEG.thigh * Math.sin(hip) + LEG.shank * Math.sin(hip - knee),
    reach: LEG.thigh * Math.cos(hip) + LEG.shank * Math.cos(hip - knee) + LEG.ankle,
  });
  /** both legs from the joints' angles (by id): [left, right] */
  const legsOf = (ang) => [leg(ang.hipL, ang.kneeL), leg(ang.hipR, ang.kneeR)];
  /** every foot of a figure on many, from the joints' angles (by id): [[x, y, z], ...] */
  const feetOf = FEET && ((ang) => FEET((id) => ang[id]));
  const many = FEET && ((th) => FEET((id) => th[JN[id]]));
  const NEAR = 0.0008; // m: a foot this near the lowest one is on the floor too
  // (x, z) turned by a about the figure's height, as its model is turned
  const turned = (x, z, a) => [x * Math.cos(a) + z * Math.sin(a), -x * Math.sin(a) + z * Math.cos(a)];
  /** which feet are down (a bit each) and how high the lowest is */
  const down = (f) => {
    let low = Infinity;
    for (const p of f) low = Math.min(low, p[1]);
    let mask = 0;
    f.forEach((p, k) => p[1] <= low + NEAR && (mask |= 1 << k));
    return [mask, low];
  };
  // ---- a figure that leaps (fly): a ram under it kicks it off the floor, and from there it is a thrown thing.
  // fly: {centre: its middle's height standing (m), mass (kg), kick: the ram's channel, eff: the share of the ram's
  // work that ends up as speed, grip: the joints that open its legs (0 curled .. their full angle open),
  // leap: {to: [forward, height] (m): where its middle is at the top of the leap, pitch: how far its nose has come up
  // by then (radians), catch: it holds on there for as long as its legs are curled}}. A tape may carry its own leap
  // ({hop: metres up, along: m/s forward, tumble: radians it turns over before it lands}), and may start on a perch
  // (perch: metres above the floor: it stands on that until it leaps off, and lands on the floor). The game aims each
  // leap (createPlayer().aim).
  const FLY = fly && {...fly, row: ROW[fly.kick], open: fly.grip.map((id) => JN[id]), work: fly.eff * CH[ROW[fly.kick]].force * CH[ROW[fly.kick]].s};
  if (FLY) FLY.speed = Math.sqrt((2 * FLY.work) / FLY.mass); // m/s: all a leap can have
  const G = 9.81;
  const GROUND = 0, AIR = 1, HELD = 2;
  /** how open its legs are: 0 curled, 1 straight */
  const openness = (s) => FLY.open.reduce((a, k) => a + s.th[k] / JOINTS[k].theta, 0) / FLY.open.length;
  // a point of the figure with its nose pitched up by a, about its middle
  const pitched = (p, a) => (a ? [p[0], FLY.centre + (p[1] - FLY.centre) * Math.cos(a) + p[2] * Math.sin(a), -(p[1] - FLY.centre) * Math.sin(a) + p[2] * Math.cos(a)] : p);
  const toward = (v, goal, by) => v + Math.min(by, Math.max(-by, goal - v));
  function launch(s) {
    const L = {...(s.leap ?? FLY.leap), ...(s.aim ? {to: s.aim} : null)};
    let vy, vz;
    if (L.hop !== undefined) [vy, vz] = [Math.sqrt(2 * G * L.hop), L.along ?? 0];
    else {
      vy = Math.sqrt(2 * G * Math.max(0.02, L.to[1] - FLY.centre - s.y));
      vz = L.to[0] / (vy / G);
    }
    const k = Math.min(1, FLY.speed / Math.hypot(vy, vz)); // it has only so much: a leap too far falls short
    Object.assign(s, {floor: 0, mode: AIR, vy: vy * k, vz: vz * k, t: 0, top: (vy * k) / G, goal: L.tumble ?? L.pitch ?? 0, catches: !!L.catch && k === 1});
    s.spin = Math.abs(s.goal) / (L.tumble ? 2 * s.top : s.top);
  }
  // The feet that were down and still are carry the body: it moves and turns as one piece so that they stay where
  // they were on the floor, as nearly as they all can at once (least squares). -> how far they scrubbed (m, a foot)
  function carry(s, dt = 0) {
    const f = many(s.th).map((p) => pitched(p, s.pitch));
    const [mask, low] = down(f);
    if (FLY && dt) {
      const k = s.xs[FLY.row];
      if (s.mode === GROUND && k >= 1 && s.kicked < 1 && Math.abs(s.pitch) < 0.3) launch(s);
      s.kicked = k;
      if (s.mode === HELD && openness(s) > 0.6) {
        // it lets go: it drops, and comes round to land on its feet
        Object.assign(s, {mode: AIR, vy: 0, vz: 0, goal: 0, catches: false, t: s.top + 1});
        s.spin = Math.abs(s.pitch) / Math.sqrt((2 * Math.max(0.02, s.y - s.floor + low)) / G);
      }
      if (s.mode === AIR) {
        s.t += dt;
        s.vy -= G * dt;
        s.y += s.vy * dt;
        const [wx, wz] = turned(0, s.vz * dt, s.yaw);
        s.x += wx;
        s.z += wz;
        s.pitch = toward(s.pitch, s.goal, s.spin * dt);
        if (s.catches && s.t >= s.top) {
          if (openness(s) < 0.45) Object.assign(s, {mode: HELD, vy: 0, vz: 0});
          else if (s.t > s.top + 0.1) Object.assign(s, {catches: false, goal: 0, spin: Math.abs(s.pitch) / Math.max(0.05, s.top - 0.1)}); // nothing to hold: it comes down
        }
        if (s.mode === AIR && s.vy < 0 && s.y <= s.floor - low) {
          s.mode = GROUND;
          s.pitch = Math.abs(s.pitch - Math.PI) < 0.7 ? Math.PI : Math.abs(s.pitch) < 0.7 ? 0 : s.pitch;
        }
      }
      if (s.mode !== GROUND) {
        s.last = null;
        s.planted = 0;
        return 0;
      }
      // on the floor on its back or its nose, it rights itself once its legs have been open a quarter of a second
      s.openFor = openness(s) > 0.6 ? s.openFor + dt : 0;
      if (s.pitch && s.openFor > 0.25) s.pitch = toward(s.pitch, 0, 9 * dt);
    }
    const both = s.last ? mask & s.planted : 0;
    let slip = 0;
    if (both) {
      let n = 0, ax = 0, az = 0, bx = 0, bz = 0;
      f.forEach((b, k) => {
        if (!((both >> k) & 1)) return;
        n++;
        ax += s.last[k][0];
        az += s.last[k][2];
        bx += b[0];
        bz += b[2];
      });
      ax /= n;
      az /= n;
      bx /= n;
      bz /= n;
      let sin = 0, cos = 0;
      if (n > 1)
        f.forEach((b, k) => {
          if (!((both >> k) & 1)) return;
          const [px, pz, qx, qz] = [s.last[k][0] - ax, s.last[k][2] - az, b[0] - bx, b[2] - bz];
          sin += px * qz - pz * qx;
          cos += px * qx + pz * qz;
        });
      const d = n > 1 ? Math.atan2(sin, cos) : 0;
      const [rx, rz] = turned(bx, bz, d);
      const [cx, cz] = [ax - rx, az - rz];
      f.forEach((b, k) => {
        if (!((both >> k) & 1)) return;
        const [qx, qz] = turned(b[0], b[2], d);
        slip += Math.hypot(s.last[k][0] - qx - cx, s.last[k][2] - qz - cz) / n;
      });
      const [wx, wz] = turned(cx, cz, s.yaw);
      s.x += wx;
      s.z += wz;
      s.yaw += d;
    }
    s.last = f;
    s.planted = mask;
    s.y = s.floor - low;
    return slip;
  }

  for (const d of Object.values(DEFS)) if (d.from) d.next = d.from;
  const ORIGINAL = Object.fromEntries(Object.entries(DEFS).map(([k, d]) => [k, {...d.rows}]));

  // ------------------------------------------------------------ one tick of the machine
  // Each cylinder runs at a constant speed toward the end its valve asks for (the exhaust is throttled), and each joint
  // follows its cylinder through a frame that rings a little. The foot that reaches furthest down is the planted one:
  // it stays where it is on the floor, and the figure moves over it.
  const HZ = 240;
  const DT = 1 / HZ;
  const SUB = 4;
  const fresh = () => {
    const s = {xs: CH.map(() => 0), th: JOINTS.map(() => 0), om: JOINTS.map(() => 0), x: 0, z: 0, yaw: 0, y: 0, floor: 0, pitch: 0, mode: 0, vy: 0, vz: 0, t: 0, top: 0, goal: 0, spin: 0, catches: false, kicked: 0, openFor: 0, leap: null, aim: null, planted: 0, footZ: 0, last: null, slip: 0};
    if (many) carry(s);
    return s;
  };
  const feet = (th) => [leg(th[JN.hipL], th[JN.kneeL]), leg(th[JN.hipR], th[JN.kneeR])];
  /** moves the state s on by dt (1/240 s) with these valves open -> litres of free air it took */
  function tick(s, on, dt = DT) {
    let q = 0;
    CH.forEach((c, k) => {
      const before = s.xs[k];
      s.xs[k] = Math.min(1, Math.max(0, before + (on(k) ? dt / c.out : -dt / c.back)));
      const moved = s.xs[k] - before;
      q += (moved > 0 ? c.airOut : c.airBack) * Math.abs(moved);
    });
    JOINTS.forEach((j, k) => {
      const want = j.ang(j.ext(j.rows.map((r) => s.xs[r])));
      const w = 2 * Math.PI * j.hz;
      for (let n = 0; n < SUB; n++) {
        s.om[k] += (w * w * (want - s.th[k]) - 2 * j.zeta * w * s.om[k]) * (dt / SUB);
        s.th[k] += s.om[k] * (dt / SUB);
      }
    });
    // holding on, its legs close only as far as what they hold lets them
    if (FLY?.hold && s.mode === HELD) for (const k of FLY.open) if (s.th[k] < FLY.hold * JOINTS[k].theta) [s.th[k], s.om[k]] = [FLY.hold * JOINTS[k].theta, 0];
    if (many) s.slip = carry(s, dt);
    if (!LEG) return q;
    const f = feet(s.th);
    const other = 1 - s.planted;
    if (f[other].reach > f[s.planted].reach + 1e-5) {
      s.planted = other; // the weight goes over: this foot is the one on the floor now
      s.footZ = f[other].z;
    }
    s.z -= f[s.planted].z - s.footZ; // the planted foot stays; the hip moves over it
    s.footZ = f[s.planted].z;
    s.y = f[s.planted].reach - HIP;
    return q;
  }

  // ------------------------------------------------------------ a tape played: tables over its length
  // Worked out once at 240 samples a second: a loop after one run through, so that it closes; a tape that plays once,
  // from rest. Read back by time (poseAt), and what the panels show of a tape: its strokes, air, stride and pace.
  function play(id) {
    const def = DEFS[id];
    const steps = Math.max(...Object.values(def.rows).map((r) => r.length));
    const stepS = 60 / def.bpm / 4;
    const len = steps * stepS;
    const N = Math.round(len * HZ);
    const dt = len / N; // a whole number of samples to the tape, so each is a hair off 1/240 s
    const bits = CH.map((c) => Uint8Array.from((def.rows[c.id] ?? '').padEnd(steps, '.'), (k) => (k === 'x' ? 1 : 0)));
    const x = CH.map(() => new Float32Array(N + 1));
    const ang = JOINTS.map(() => new Float32Array(N + 1));
    const flow = new Float32Array(N + 1);
    const z = new Float32Array(N + 1);
    const y = new Float32Array(N + 1);
    const rx = new Float32Array(N + 1); // sideways, round, nose up, and off the floor: only a figure on many feet has them
    const yaw = new Float32Array(N + 1);
    const pitch = new Float32Array(N + 1);
    const mode = new Uint8Array(N + 1);
    const planted = new Uint32Array(N + 1);
    const s = fresh();
    if ((many && def.from) || def.after) {
      // an attack is worked out from where its behaviour leaves the figure, not from rest: that tape run through once.
      // So is any tape that says which one it comes after (after: 'gapes').
      const B = DEFS[def.after ?? def.from];
      const n = Math.max(...Object.values(B.rows).map((r) => r.length));
      const per = 60 / B.bpm / 4;
      const rows = CH.map((c) => (B.rows[c.id] ?? '').padEnd(n, '.'));
      for (let i = 0; i < Math.round(n * per * HZ); i++) {
        const st = Math.min(n - 1, Math.floor((i * DT) / per + 1e-9));
        tick(s, (k) => rows[k][st] === 'x');
      }
    }
    s.leap = def.leap ?? null;
    if (many && def.perch) {
      s.floor = def.perch;
      carry(s);
    }
    let slip = 0;
    let high = 0;
    let from = {x: 0, z: 0, yaw: 0};
    const stepAt = (i) => Math.min(steps - 1, Math.floor((i * dt) / stepS + 1e-9));
    let air = 0;
    let z0 = 0;
    for (let pass = def.loop ? 0 : 2; pass < 3; pass++) {
      air = 0;
      slip = 0;
      z0 = s.z;
      from = {x: s.x, z: s.z, yaw: s.yaw};
      for (let i = 0; i <= N; i++) {
        CH.forEach((_c, k) => (x[k][i] = s.xs[k]));
        JOINTS.forEach((_j, k) => (ang[k][i] = s.th[k]));
        z[i] = s.z - z0;
        if (many) {
          // from where it stood and the way it faced when this run of the tape began
          [rx[i], z[i]] = turned(s.x - from.x, s.z - from.z, -from.yaw);
          yaw[i] = s.yaw - from.yaw;
          pitch[i] = s.pitch;
          mode[i] = s.mode;
          high = Math.max(high, s.y - (def.perch ?? 0));
        }
        y[i] = s.y;
        planted[i] = s.planted;
        if (i === N) break;
        const st = stepAt(i);
        const q = tick(s, (k) => bits[k][st], dt);
        slip += s.slip;
        air += q;
        flow[i] = q / dt;
      }
    }
    // a loop closes: its last sample is its first (it has gone round twice already, so they are a hair apart)
    if (def.loop) for (const t of [...x, ...ang, y, pitch]) t[N] = t[0];
    flow[N] = def.loop ? flow[0] : 0;
    let strokes = 0;
    for (const [c, row] of bits.entries()) for (let k = 0; CH[c].bore && k < steps; k++) if (row[k] !== row[def.loop ? (k + steps - 1) % steps : Math.max(0, k - 1)] || (!def.loop && k === 0 && row[0])) strokes += CH[c].n;
    // the flow a gauge would show: the last half second's
    const gauge = new Float32Array(N + 1);
    const win = HZ / 2;
    let sum = 0;
    for (let i = -win; i <= N; i++) {
      sum += def.loop ? flow[((i % N) + N) % N] : i < 0 ? 0 : flow[i];
      if (i >= 0) {
        gauge[i] = (sum / win) * 60;
        sum -= def.loop ? flow[(((i - win) % N) + N) % N] : i - win < 0 ? 0 : flow[i - win];
      }
    }
    const stride = z[N];
    // side, turn: how far sideways and round a run of the tape takes it; slip: how far a planted foot scrubbed in it
    return {...def, id, steps, stepS, len, N, bits, x, ang, z, y, rx, yaw, pitch, mode, high, planted, flow: gauge, strokes, air, mean: (air / len) * 60, peak: Math.max(...gauge), stride, pace: stride / len, moves: Math.abs(stride) > 0.02, side: rx[N], turn: yaw[N], turns: Math.abs(yaw[N]) > 0.1, slip};
  }
  // a tape's tables are worked out when it is first asked for
  const CLIP_IDS = Object.keys(DEFS);
  const CLIPS = {};
  const played = {};
  for (const id of CLIP_IDS) Object.defineProperty(CLIPS, id, {enumerable: true, get: () => (played[id] ??= play(id)), set: (c) => (played[id] = c)});
  /** what it can be doing: a tape each */
  const BEHAVIOURS = CLIP_IDS.filter((id) => !DEFS[id].from);
  /** the attack of each behaviour: {roam: 'attackRoam', ...} */
  const ATTACK_OF = Object.fromEntries(CLIP_IDS.filter((id) => DEFS[id].from).map((id) => [DEFS[id].from, id]));
  /** the tapes played on its stage, where it stands on its spot: the show, after hours, and the attacks from those */
  const STAGE_CLIPS = [...stage, ...stage.map((id) => ATTACK_OF[id]).filter(Boolean)];

  const read = (a, u, N) => {
    const i = Math.min(N - 1, Math.floor(u));
    return a[i] + (a[i + 1] - a[i]) * (u - i);
  };
  const phaseOf = (C, step) => {
    let name = C.phases[0][1];
    for (const [from, n] of C.phases) if (from <= step) name = n;
    return name;
  };
  const shape = (C, tau, x, ang, flow, root) => {
    const step = Math.min(C.steps - 1, Math.floor(tau / C.stepS));
    return {clip: C.id, tau, step, phase: phaseOf(C, step), bits: CH.map((_c, k) => C.bits[k][step]), x, mm: CH.map((c, k) => x[k] * c.s * 1000), ang, flow, root};
  };
  /**
   * The figure at time t (seconds) on a tape, from its table: which step, the valves, every cylinder (x 0..1, mm out),
   * every joint's angle (radians, by id), the air flow (litres of free air a minute), and root: how far it has walked
   * (z, metres), how far its hips have sunk (y, 0 or less), and which foot is planted (0 left, 1 right).
   * A loop goes round; a tape that plays once holds its last frame.
   */
  function poseAt(id, t) {
    const C = CLIPS[id];
    const laps = C.loop ? Math.floor(t / C.len) : 0;
    const tau = C.loop ? t - laps * C.len : Math.min(C.len, Math.max(0, t));
    const u = Math.min(C.N, (tau / C.len) * C.N);
    const ang = {};
    JOINTS.forEach((j, k) => (ang[j.id] = read(C.ang[k], u, C.N)));
    const i = Math.min(C.N, Math.round(u));
    const root = {z: laps * C.stride + read(C.z, u, C.N), y: read(C.y, u, C.N), planted: C.planted[i]};
    if (many) {
      // every lap moves and turns it as the one before did, from where that one left it
      let [px, pz] = [0, 0];
      if (laps && Math.abs(C.turn) > 1e-9) {
        // the sum of the loop's step turned 0, 1, 2 ... times: (x + iz) * (1 - e^(-i n a)) / (1 - e^(-i a))
        const [nr, ni, dr, di] = [1 - Math.cos(laps * C.turn), Math.sin(laps * C.turn), 1 - Math.cos(C.turn), Math.sin(C.turn)];
        const [qr, qi] = [(nr * dr + ni * di) / (dr * dr + di * di), (ni * dr - nr * di) / (dr * dr + di * di)];
        [px, pz] = [C.side * qr - C.stride * qi, C.side * qi + C.stride * qr];
      } else if (laps) [px, pz] = [laps * C.side, laps * C.stride];
      const [lx, lz] = turned(read(C.rx, u, C.N), read(C.z, u, C.N), laps * C.turn);
      Object.assign(root, {x: px + lx, z: pz + lz, yaw: laps * C.turn + read(C.yaw, u, C.N), pitch: read(C.pitch, u, C.N), air: C.mode[i]});
    }
    return shape(C, tau, CH.map((_c, k) => read(C.x[k], u, C.N)), ang, read(C.flow, u, C.N), root);
  }
  /** every joint at rest: no valve open */
  const REST = {x: CH.map(() => 0), ang: Object.fromEntries(JOINTS.map((j) => [j.id, 0])), root: many ? {x: 0, z: 0, yaw: 0, y: fresh().y, pitch: 0, air: 0, planted: fresh().planted} : {z: 0, y: 0, planted: 0}};

  // ------------------------------------------------------------ the tapes played live, one after another
  // What the game would run: the machine's state goes on from tick to tick, so a new tape starts from wherever the
  // cylinders are. A tape that plays once hands over to its `next`.
  function createPlayer(first = CLIP_IDS[0]) {
    let s = fresh();
    let id = first;
    let clock = 0;
    let owed = 0;
    const recent = new Float32Array(HZ / 2); // the last half second's air, for the gauge
    let at = 0;
    let sum = 0;
    const pose = () => {
      const C = CLIPS[id];
      const ang = {};
      JOINTS.forEach((j, k) => (ang[j.id] = s.th[k]));
      return shape(C, Math.min(clock, C.len - 1e-6), [...s.xs], ang, (sum / recent.length / DT) * 60, many ? {x: s.x, z: s.z, yaw: s.yaw, y: s.y, pitch: s.pitch, air: s.mode, planted: s.planted} : {z: s.z, y: s.y, planted: s.planted});
    };
    return {
      get clip() {
        return id;
      },
      /** change tape: from its start, the cylinders from where they are */
      play(next) {
        if (!CLIPS[next]) return;
        id = next;
        clock = 0;
        s.leap = DEFS[id].leap ?? null;
        if (many && s.mode === GROUND) {
          s.floor = DEFS[id].perch ?? 0;
          carry(s);
        }
      },
      /** where its next leap should top out: [forward, height] (m) from where it stands; nothing: as its tape says */
      aim(to = null) {
        s.aim = to;
      },
      /** jump to time t of this tape, as its table has it */
      seek(t) {
        const C = CLIPS[id];
        const p = poseAt(id, Math.min(C.len - 1e-4, Math.max(0, t)));
        clock = p.tau;
        s.xs = [...p.x];
        s.th = JOINTS.map((j) => p.ang[j.id]);
        s.om = JOINTS.map(() => 0);
        if (many) {
          Object.assign(s, {last: null, pitch: p.root.pitch, floor: DEFS[id].perch && p.root.y > DEFS[id].perch / 2 ? DEFS[id].perch : 0, mode: p.root.air ? HELD : GROUND, x: p.root.x, z: p.root.z, yaw: p.root.yaw, y: p.root.y, vy: 0, vz: 0});
          if (!p.root.air) carry(s);
          return;
        }
        const f = feet(s.th);
        s.planted = p.root.planted;
        s.footZ = f[s.planted].z;
        s.y = p.root.y;
      },
      /** dt seconds on -> the pose */
      step(dt) {
        owed += dt;
        while (owed >= DT) {
          owed -= DT;
          let C = CLIPS[id];
          if (clock >= C.len) {
            if (C.loop) clock -= C.len;
            else {
              id = C.next ?? id;
              clock = C.next ? 0 : C.len;
              s.leap = DEFS[id].leap ?? null;
              if (many && s.mode === GROUND) s.floor = DEFS[id].perch ?? 0;
              C = CLIPS[id];
            }
          }
          const st = Math.min(C.steps - 1, Math.floor(clock / C.stepS));
          const q = clock < C.len ? tick(s, (k) => C.bits[k][st]) : tick(s, () => 0);
          sum += q - recent[at];
          recent[at] = q;
          at = (at + 1) % recent.length;
          clock += DT;
        }
        return pose();
      },
      pose,
    };
  }

  // ------------------------------------------------------------ changing a tape (the page's editor)
  /** opens or shuts one valve for one step of a tape, and plays the tape again */
  function setBit(id, row, step, on) {
    const def = DEFS[id];
    const C = CLIPS[id];
    const r = (def.rows[CH[row].id] ?? '').padEnd(C.steps, '.');
    def.rows[CH[row].id] = r.slice(0, step) + (on ? 'x' : '.') + r.slice(step + 1);
    CLIPS[id] = play(id);
  }
  /** a tape's rows as they are now, by valve: strings, a character a step */
  const rowsOf = (id) => Object.fromEntries(CH.map((c) => [c.id, (DEFS[id].rows[c.id] ?? '').padEnd(CLIPS[id].steps, '.')]));
  /** puts rows back: the ones given (a saved edit), or the tape as it was written */
  function setRows(id, rows = ORIGINAL[id]) {
    DEFS[id].rows = {...rows};
    CLIPS[id] = play(id);
  }
  const isEdited = (id) => CH.some((c) => (DEFS[id].rows[c.id] ?? '').padEnd(CLIPS[id].steps, '.') !== (ORIGINAL[id][c.id] ?? '').padEnd(CLIPS[id].steps, '.'));
  /** a tape as a Luau table, for the game's file */
  function toLuau(id) {
    const C = CLIPS[id];
    const rows = rowsOf(id);
    const q = (t) => `"${t}"`;
    return [
      `-- ${C.name}: ${C.steps} steps at ${C.bpm} beats a minute, ${C.len.toFixed(2)} s${C.loop ? ', and round again' : `, once, then ${C.next}`}.`,
      `-- ${C.strokes} strokes, ${C.air.toFixed(1)} litres of free air${C.moves ? `, ${C.stride.toFixed(2)} m forward (${(C.pace / stud).toFixed(2)} studs a second)` : ''}. One string a valve, a character a step, x: open.`,
      `${id} = {`,
      `\tname = ${q(C.name)}, bpm = ${C.bpm}, loop = ${C.loop}${C.next ? `, next = ${q(C.next)}` : ''}${C.from ? `, from = ${q(C.from)}` : ''},`,
      `\tphases = { ${C.phases.map(([from, n]) => `{ ${from}, ${q(n)} }`).join(', ')} },`,
      `\trows = {`,
      ...CH.filter((c) => rows[c.id].includes('x')).map((c) => `\t\t${c.id} = ${q(rows[c.id])},`),
      `\t},`,
      `},`,
    ].join('\n');
  }
  return {STUD: stud, IN, SUPPLY, ATM, HEIGHT, LEG, HIP, DEAD, FLY, CH, JOINTS, J, legsOf, feetOf, CLIPS, CLIP_IDS, BEHAVIOURS, ATTACK_OF, STAGE_CLIPS, poseAt, REST, createPlayer, setBit, rowsOf, setRows, isEdited, toLuau};
}
