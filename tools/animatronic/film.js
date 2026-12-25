// The tour of the figure that is showing: what the operator presses and when, the cameras, the pointer and the labels, each a pure function
// of tour time. live.js plays it when nobody is driving: it starts each tape at its time here and runs the machine on.
import {DISPLAY} from './console.js';
import {CLIPS, FIG, PARTS} from './figure.js';

const THEATER = [
  {t: 0, clip: 'show', view: 'hero'},
  {t: 5.0, view: 'head'},
  {t: 6.2, display: 'labels'},
  {t: 11.5, view: 'torso'},
  {t: 16.5, view: 'valves'},
  {t: 20.5, display: 'labels'},
  {t: 21.0, view: 'stage'},
  {t: 21.8, clip: 'after'},
  {t: 27.5, view: 'legs'},
  {t: 28.3, clip: 'roam'},
  {t: 34.5, view: 'hero'},
  {t: 35.3, clip: 'run'},
  {t: 40.0, clip: 'attackRun'},
  {t: 43.4, clip: 'roam'},
  {t: 44.0, view: 'front'},
  {t: 44.8, damage: 1},
  {t: 46.0, damage: 2},
  {t: 47.2, damage: 3},
  {t: 48.4, damage: 4},
  {t: 49.6, damage: 5},
  {t: 51.2, clip: 'attackRoam'},
  {t: 54.6, clip: 'stunned'},
  {t: 56.5, damage: 0},
  {t: 57.3, clip: 'show', view: 'hero'},
];
// a figure may bring its own tour (script) and say how long it is
export const SCRIPT = FIG.script ?? THEATER;
export const DURATION = FIG.duration ?? 60;
const smoother = (x) => {
  const u = Math.min(1, Math.max(0, x));
  return u * u * u * (u * (u * 6 - 15) + 10);
};
export const ss = (a, b, t) => smoother((t - a) / (b - a));

// ------------------------------------------------------------ the display toggles and the damage at tour time t
export const displayAt = (t) => {
  const out = Object.fromEntries(DISPLAY.map((k) => [k, 0]));
  for (const e of SCRIPT) if (e.display && e.t <= t) out[e.display] = out[e.display] ? 0 : 1;
  return out;
};
const lastFlip = (key, t) => SCRIPT.filter((e) => e.display === key && e.t <= t).pop()?.t ?? -9;
export const damageAt = (t) => SCRIPT.filter((e) => e.damage !== undefined && e.t <= t).pop()?.damage ?? 0;
/** the tapes the tour starts, in order: [time, clip] */
export const CLIP_EVENTS = SCRIPT.filter((e) => e.clip).map((e) => [e.t, e.clip]);

// ------------------------------------------------------------ views: the target is measured from the middle of the
// stage's top (metres), the angles in degrees; u is seconds on the view. `open` names the costume a view takes off.
const {hero: HERO, head: HEAD, torso: TORSO, valves: VALVES, legs: LEGS} = FIG.cam; // the figure's own heights
const BASE = {
  stage: (u) => ({tx: -0.2, ty: 0.62, tz: 0, az: 24 + 1.2 * u, el: 9, d: 13.6, sx: 0, sy: -80}),
  hero: (u) => ({tx: 0, ty: HERO[0], tz: 0, az: 30 + 2 * u, el: 8, d: HERO[1], sx: 0, sy: -80}),
  front: (u) => ({tx: 0, ty: HERO[0], tz: 0, az: -6 + 1.5 * u, el: 4, d: HERO[1] - 0.2, sx: 0, sy: -80}),
  head: (u) => ({tx: 0, ty: HEAD[0], tz: HEAD[1], az: 38 + 2.5 * u, el: 6, d: HEAD[2], sx: 0, sy: -80}),
  torso: (u) => ({tx: 0, ty: TORSO[0], tz: 0, az: -32 - 2 * u, el: 9, d: TORSO[1], sx: 0, sy: -80}),
  valves: (u) => ({tx: 0, ty: VALVES[0], tz: -0.05, az: 205 - 2 * u, el: 12, d: VALVES[1], sx: 0, sy: -80}),
  legs: (u) => ({tx: 0, ty: LEGS[0], tz: 0, az: -64 + 1.5 * u, el: 7, d: LEGS[1], sx: 0, sy: -80}),
};
// a figure may change any view: views: {stage: {ty, d, az ...}}; az is added to the view's slow drift
export const VIEW_FN = Object.fromEntries(
  Object.entries(BASE).map(([k, f]) => [k, (u) => {
    const [b, o] = [f(u), FIG.views?.[k]];
    return o ? {...b, ...o, az: o.az === undefined ? b.az : o.az + (b.az - f(0).az)} : b;
  }]),
);
export const VIEW_OPEN = {head: 'head', torso: 'body', valves: 'body', legs: 'legs'};
const VIEWS = SCRIPT.filter((e) => e.view).map((e) => [e.t, e.view]);
const blend = (a, b, k) => {
  const o = {};
  for (const key in b) o[key] = key === 'az' ? a.az + ((((b.az - a.az + 540) % 360) - 180) * k) : a[key] + (b[key] - a[key]) * k;
  const swing = Math.min(1, Math.abs(((b.az - a.az + 540) % 360) - 180) / 90);
  o.d += Math.max(0, Math.max(a.d, b.d) + 0.6 * swing - o.d) * Math.sin(Math.PI * k);
  return o;
};
export const camAt = (t, orbit = 0) => {
  let i = 0;
  while (i < VIEWS.length - 1 && VIEWS[i + 1][0] <= t) i++;
  const cur = VIEW_FN[VIEWS[i][1]](t - VIEWS[i][0]);
  let o = cur;
  if (i > 0) {
    const k = ss(VIEWS[i][0], VIEWS[i][0] + 1.6, t);
    if (k < 1) o = blend(VIEW_FN[VIEWS[i - 1][1]](t - VIEWS[i - 1][0]), cur, k);
  }
  if (orbit > 0) o = {...o, az: o.az + 14 * Math.max(0, t - lastFlip('orbit', t)) * orbit};
  return o;
};
export const viewAt = (t) => VIEWS.filter(([a]) => a <= t).pop();

// ------------------------------------------------------------ the operator's pointer
const REST = [[860, 430], [760, 380], [940, 480], [820, 340]];
export function makeCursor(ui) {
  const EV = SCRIPT.filter((e) => e.t > 0).flatMap((e) => {
    const out = [];
    if (e.clip) out.push({t: e.t, spot: ui.spots[CLIPS[e.clip].from ? 'attack' : e.clip]});
    if (e.view) out.push({t: e.t + (e.clip ? 0.35 : 0), spot: ui.spots[e.view]});
    if (e.display) out.push({t: e.t, spot: ui.spots[e.display]});
    if (e.damage !== undefined) out.push({t: e.t, spot: ui.spots[`dmg${e.damage}`]});
    return out;
  });
  const WP = [[0, 900, 560]];
  EV.forEach((e, i) => {
    WP.push([e.t - 0.16, ...e.spot], [e.t + 0.22, ...e.spot]);
    WP.push([e.t + 1.4, ...REST[i % REST.length]]);
  });
  WP.sort((a, b) => a[0] - b[0]);
  return (t) => {
    let i = 0;
    while (i < WP.length - 2 && t > WP[i + 1][0]) i++;
    const [t0, x0, y0] = WP[i];
    const [t1, x1, y1] = WP[i + 1];
    const k = ss(t0, t1, t);
    const len = Math.hypot(x1 - x0, y1 - y0);
    const bow = Math.sin(Math.PI * k) * Math.min(24, len * 0.07);
    let press = false;
    let ring = 0;
    let rx = 0;
    let ry = 0;
    for (const e of EV) {
      if (t >= e.t - 0.07 && t < e.t + 0.09) press = true;
      if (t >= e.t && t < e.t + 0.55) {
        ring = 1 - (t - e.t) / 0.55;
        [rx, ry] = e.spot;
      }
    }
    return {x: x0 + (x1 - x0) * k + (len ? (-(y1 - y0) / len) * bow : 0), y: y0 + (y1 - y0) * k + (len ? ((x1 - x0) / len) * bow : 0), press, ring, ringX: rx, ringY: ry};
  };
}

// ------------------------------------------------------------ the labels: named points of the figure (its PARTS)
export function makeLabels(st) {
  return (o) => {
    if (o < 0.02) return [];
    const pts = PARTS.map((p) => ({p, at: st.where(p.at)})).filter((x) => x.at && x.at[0] > 330 && x.at[0] < 1290 && x.at[1] > 120 && x.at[1] < 630);
    // two columns, stacked by height so no two labels touch
    const xs = pts.map((x) => x.at[0]);
    const mid = (Math.min(...xs) + Math.max(...xs)) / 2;
    const L = pts.filter((x) => x.at[0] < mid).sort((a, b) => a.at[1] - b.at[1]);
    const R = pts.filter((x) => x.at[0] >= mid).sort((a, b) => a.at[1] - b.at[1]);
    const out = [];
    const stack = (col, x, w) => {
      let y = 150;
      for (const c of col) {
        y = Math.max(y, Math.min(600, c.at[1] - 10));
        if (y > 606) break; // no room left over the tape
        out.push({name: c.p.name, sub: c.p.sub, at: c.at, label: [x, y], w, o});
        y += 34;
      }
    };
    stack(L, 340, 190);
    stack(R, 1100, 190);
    return out;
  };
}
