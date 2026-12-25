// The console of whichever figure of the cast is showing (figure.js), laid out at 1600 x 900: the state with one
// joint's linkage drawn live, every joint's angle, the
// air it is using, a button to every behaviour (each is a tape) and one for its attack, the views, the display toggles and the damage it has
// taken, the tape itself (the valves' bits with a playhead; a click on a cell opens or shuts that valve for that
// step), the scale and a sum to check by hand, and labels with leaders into the mechanism. update(s) redraws every
// live part from the frame's state: the same numbers that pose the model.
import {ATTACK_OF, BEHAVIOURS, CAST, CH, CLIP_IDS, CLIPS, DAMAGE, FIG, HEIGHT, J, JOINTS, PAGE, STUD, SUPPLY} from './figure.js';

export const C = {ink: '#2a2521', mute: '#9b8f80', faint: '#d9cdbb', line: '#eadfcd', panel: 'rgba(252,249,244,.95)', or: '#e3562a', green: '#2fa36b', blue: '#3c79a8'};
export const VIEWS = ['stage', 'hero', 'front', 'head', 'torso', 'valves', 'legs'];
export const VIEW_LABEL = {stage: 'STAGE', hero: 'HERO', front: 'FRONT', head: 'HEAD', torso: 'TORSO', valves: 'VALVES', legs: 'LEGS', ...FIG.viewLabel};
const ATTACKS = Object.keys(ATTACK_OF).length > 0;
export const DISPLAY = ['labels', 'shell', 'xray', 'exploded', 'orbit'];
export const DISPLAY_LABEL = {labels: 'LABELS', shell: 'SHELL OFF', xray: 'X-RAY', exploded: 'EXPLODED', orbit: 'ORBIT'};
export const DAMAGES = DAMAGE.map((_d, n) => `dmg${n}`);
export const CASTS = CAST.map((f) => `cast-${f.id}`);
const CSS = `
#app{font-family:Inter,system-ui,sans-serif;color:${C.ink};-webkit-font-smoothing:antialiased;font-variant-numeric:tabular-nums}
.ui{position:absolute;inset:0;pointer-events:none}
.mo{font-family:'JetBrains Mono',ui-monospace,monospace}
.cp{position:absolute;background:${C.panel};border:1px solid ${C.line};border-radius:6px;box-shadow:0 2px 10px rgba(120,90,50,.08)}
.ph{position:absolute;display:flex;align-items:center;gap:9px;font:700 10.5px 'JetBrains Mono',monospace;letter-spacing:1.8px}
.ph i{display:block;width:3px;height:13px;background:${C.or}}
.pn{position:absolute;font:500 9.5px 'JetBrains Mono',monospace;color:${C.mute};letter-spacing:1px}
.sm{font:500 9px 'JetBrains Mono',monospace;letter-spacing:1.6px;color:${C.mute};text-transform:uppercase;white-space:nowrap}
.bt{position:absolute;height:21px;padding:0 10px;display:flex;align-items:center;justify-content:center;border:1px solid ${C.faint};border-radius:4px;background:#fffdf9;font:700 9.4px 'JetBrains Mono',monospace;letter-spacing:1.3px;color:${C.ink};white-space:nowrap}
.call{position:absolute;white-space:nowrap}
.call b{display:flex;align-items:center;gap:6px;font:700 9.4px 'JetBrains Mono',monospace;letter-spacing:1.3px;color:${C.ink}}
.call b i{display:block;width:6px;height:6px;background:${C.or}}
.call span{display:block;font:500 7.8px 'JetBrains Mono',monospace;letter-spacing:1.2px;color:${C.mute};margin-top:2px}
.cur{position:absolute;left:0;top:0;z-index:50;filter:drop-shadow(0 1px 2px rgba(0,0,0,.3))}
.ring{position:absolute;width:34px;height:34px;margin:-17px 0 0 -17px;border-radius:50%;border:1.5px solid ${C.or};opacity:0;z-index:49}
`;
const el = (h) => {
  const d = document.createElement('div');
  d.innerHTML = h.trim();
  return d.firstElementChild;
};
const deg = (r) => (r * 180) / Math.PI;
const say = (s) => s.charAt(0) + s.slice(1).toLowerCase();

export function createConsole(app) {
  const style = document.createElement('style');
  style.textContent = CSS;
  document.head.appendChild(style);
  const ui = el(`<div class="ui"></div>`);
  app.appendChild(ui);
  const add = (h) => {
    const n = el(h);
    ui.appendChild(n);
    return n;
  };
  const panel = (x, y, w, h, title, n) => {
    add(`<div class="cp" style="left:${x}px;top:${y}px;width:${w}px;height:${h}px"></div>`);
    add(`<div class="ph" style="left:${x + 14}px;top:${y + 13}px"><i></i>${title}</div>`);
    add(`<div class="pn" style="right:${1600 - x - w + 14}px;top:${y + 15}px">${n}</div>`);
  };
  const rule = (x, y, w) => add(`<div style="position:absolute;left:${x}px;top:${y}px;width:${w}px;height:1px;background:${C.line}"></div>`);

  // ------------------------------------------------------------ header
  add(`<div style="position:absolute;left:0;top:0;width:160px;height:89px;background:${C.or}"></div>`);
  add(`<svg style="position:absolute;left:26px;top:27px" width="46" height="34"><g fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"><circle cx="13" cy="13" r="10"/><path d="M22 9h14q8 1 6 10l-3 5"/><path d="M22 18h13"/></g><circle cx="12" cy="11" r="2.6" fill="#fff"/></svg>`);
  add(`<div class="mo" style="position:absolute;left:85px;top:35px;color:#fff;font-size:16px;font-weight:600;letter-spacing:4px">${FIG.code}</div>`);
  add(`<div class="sm" style="position:absolute;left:182px;top:22px;letter-spacing:2.4px">${FIG.where ?? 'MUSEUM THEATER · TEST ENEMY'}</div>`);
  add(`<div style="position:absolute;left:181px;top:37px;font-size:33px;font-weight:700;letter-spacing:-.6px;line-height:1">${FIG.name} <span style="color:${C.or};font-weight:400">/</span></div>`);
  add(`<div class="mo" style="position:absolute;left:182px;top:77px;font-size:11.2px;letter-spacing:2.2px;color:#6d6357">${FIG.kind ?? 'PNEUMATIC SHOW FIGURE / A TAPE TO EVERY BEHAVIOUR'}</div>`);
  add(`<div class="sm" style="position:absolute;left:1087px;top:49px;letter-spacing:2.6px;font-size:9.6px">${CH.length} VALVES · ${JOINTS.length} JOINTS</div>`);
  add(`<div class="mo" style="position:absolute;left:1352px;top:47px;color:${C.or};font-size:12px;letter-spacing:-1px">//////</div>`);
  add(`<div style="position:absolute;left:1418px;top:34px;color:${C.or};font-size:39px;font-weight:700;letter-spacing:-.8px;line-height:1">${(SUPPLY / 1e5).toFixed(1)}</div>`);
  add(`<div style="position:absolute;left:1500px;top:33px;width:1px;height:44px;background:${C.faint}"></div>`);
  add(`<div class="sm" style="position:absolute;left:1516px;top:34px;line-height:14px;letter-spacing:2.2px">${FIG.air ?? 'BAR<br>SHOP<br>AIR'}</div>`);

  // ------------------------------------------------------------ 01 show state, with the jaw's linkage
  panel(28, 126, 282, 250, 'STATE', '01');
  const chip = add(`<div style="position:absolute;left:42px;top:166px;width:13px;height:24px;border-radius:2px"></div>`);
  const stTitle = add(`<div style="position:absolute;left:66px;top:164px;font-size:15px;font-weight:600"></div>`);
  const stSub = add(`<div class="sm" style="position:absolute;left:67px;top:183px"></div>`);
  rule(42, 202, 254);
  const sch = add(`<svg style="position:absolute;left:42px;top:210px" width="254" height="158"></svg>`);

  // ------------------------------------------------------------ 02 joints
  panel(28, 390, 282, 282, 'JOINTS', '02');
  const BAR_W = 104;
  const rows = JOINTS.map((j, i) => {
    const y = 425 + i * 14.4;
    add(`<div class="sm" style="position:absolute;left:42px;top:${y}px;font-size:8.4px">${j.name}</div>`);
    add(`<div style="position:absolute;left:132px;top:${y + 5}px;width:${BAR_W}px;height:3px;background:#efe6d8;border-radius:2px"></div>`);
    if (j.pair) add(`<div style="position:absolute;left:${132 + BAR_W / 2}px;top:${y + 2}px;width:1px;height:9px;background:${C.faint}"></div>`);
    const f = add(`<div style="position:absolute;top:${y + 5}px;height:3px;background:${C.or};border-radius:2px"></div>`);
    const val = add(`<div class="mo" style="position:absolute;right:${1600 - 296}px;top:${y - 2}px;font-size:9.6px;font-weight:600"></div>`);
    return {f, val};
  });

  // ------------------------------------------------------------ 08 scale
  panel(28, 686, 282, 190, 'SCALE', '08');
  const scale = [
    ...(FIG.scale ?? [
      ['FIGURE', `${+(HEIGHT / STUD).toFixed(1)} STUDS · ${HEIGHT.toFixed(2)} M`],
      ['WIDTH', `${FIG.wide} STUDS · ${(FIG.wide * STUD).toFixed(2)} M`],
      ['PLAYER', `5 STUDS · ${(5 * STUD).toFixed(2)} M`],
      ['STAGE', '19 × 7.5 × 2.4 STUDS'],
    ]),
    ['1 STUD', `${STUD} M`],
    ['THIS TAPE', ''],
    ['IT WALKS', ''],
  ].map(([k, val], i) => {
    add(`<div class="sm" style="position:absolute;left:42px;top:${724 + i * 20.5}px">${k}</div>`);
    return add(`<div class="mo" style="position:absolute;right:${1600 - 296}px;top:${722 + i * 20.5}px;font-size:10.5px;font-weight:600">${val}</div>`);
  });

  // ------------------------------------------------------------ 03 air
  panel(1313, 126, 258, 170, 'AIR', '03');
  const flowNow = add(`<div style="position:absolute;left:1327px;top:156px;font-size:30px;font-weight:700;line-height:1"></div>`);
  add(`<div class="sm" style="position:absolute;left:1420px;top:160px;line-height:13px">LITRES A MINUTE<br>OF FREE AIR</div>`);
  const spark = add(`<svg style="position:absolute;left:1327px;top:194px" width="230" height="48"></svg>`);
  rule(1327, 250, 230);
  const airStats = add(`<div class="sm" style="position:absolute;left:1327px;top:259px;line-height:15px"></div>`);

  // ------------------------------------------------------------ 04 behaviour, 05 views, 06 display and damage
  const btn = {};
  const btnRow = (keys, labels, x0, y, wmax = 230) => {
    let x = x0;
    let yy = y;
    for (const k of keys) {
      const w = Math.round(labels[k].length * 7.1 + 22);
      if (x + w > x0 + wmax) {
        x = x0;
        yy += 29;
      }
      btn[k] = add(`<div class="bt" style="left:${x}px;top:${yy}px;width:${w}px;height:23px">${labels[k]}</div>`);
      x += w + 6;
    }
  };
  add(`<div class="sm" style="position:absolute;left:700px;top:26px;letter-spacing:2.4px">${PAGE.label}</div>`);
  btnRow(CASTS, Object.fromEntries(CAST.map((f) => [`cast-${f.id}`, f.short])), 700, 44, 380);
  panel(1313, 306, 258, 128, 'BEHAVIOUR', '04');
  btnRow([...BEHAVIOURS, ...(ATTACKS ? ['attack'] : [])], {...Object.fromEntries(BEHAVIOURS.map((k) => [k, CLIPS[k].name])), attack: 'ATTACK'}, 1327, 342);
  panel(1313, 444, 258, 126, 'VIEWS', '05');
  btnRow(VIEWS, VIEW_LABEL, 1327, 480);
  panel(1313, 580, 258, 128, 'DISPLAY', '06');
  btnRow(DISPLAY, DISPLAY_LABEL, 1327, 615);
  add(`<div class="sm" style="position:absolute;left:1327px;top:681px">DAMAGE</div>`);
  DAMAGES.forEach((k, n) => (btn[k] = add(`<div class="bt" style="left:${1389 + n * 28}px;top:675px;width:24px;height:21px;padding:0">${n}</div>`)));

  // ------------------------------------------------------------ 09 check one by hand
  panel(1313, 718, 258, 158, 'CHECK ONE BY HAND', '09');
  if (FIG.check) {
    // a sum of the figure's own
    add(`<div class="mo" style="position:absolute;left:1327px;top:750px;width:232px;font-size:9.4px;line-height:1.7;color:#5f564b">${FIG.check[0]}</div>`);
    add(`<div class="mo" style="position:absolute;left:1327px;top:788px;font-size:10px;font-weight:700;letter-spacing:.4px;line-height:1.85">${FIG.check[1]}</div>`);
    rule(1327, 832, 230);
    add(`<div class="sm" style="position:absolute;left:1327px;top:841px;line-height:14px">${FIG.check[2]}</div>`);
  } else {
    const j = J[FIG.star.joint];
    const c = j.cyl[0];
    const half = (j.s * 500).toFixed(1);
    add(`<div class="mo" style="position:absolute;left:1327px;top:750px;width:232px;font-size:9.4px;line-height:1.7;color:#5f564b">${say(FIG.star.name)}: a ${c.bore} in bore, ${c.stroke} in stroke cylinder on a ${(j.arm * 1000).toFixed(0)} mm crank.</div>`);
    add(`<div class="mo" style="position:absolute;left:1327px;top:788px;font-size:10px;font-weight:700;letter-spacing:.4px;line-height:1.85">2 · asin(${half} / ${(j.arm * 1000).toFixed(0)}) = ${deg(j.theta).toFixed(1)}°<br>π · ${((c.bore * 25.4) / 2).toFixed(2)}² mm² · ${(SUPPLY / 1e6).toFixed(2)} MPa = ${c.force.toFixed(0)} N</div>`);
    rule(1327, 832, 230);
    add(`<div class="sm" style="position:absolute;left:1327px;top:841px;line-height:14px">EVERY MOVE HAS TWO POSITIONS.<br>THREE: TWO CYLINDERS BACK TO BACK.</div>`);
  }

  // ------------------------------------------------------------ 07 the tape
  panel(316, 646, 968, 230, 'TAPE', '07');
  const TL = {x: 494, w: 640, y: 684, row: 9, rows: CH.length, ruler: 12};
  btn.play = add(`<div class="bt" style="left:332px;top:686px;width:44px;height:44px;border-radius:50%;border:none;background:${C.or};color:#fff;font-size:15px"></div>`);
  const tlTime = add(`<div class="mo" style="position:absolute;left:332px;top:740px;font-size:9.6px;color:${C.mute};letter-spacing:1px;line-height:16px"></div>`);
  btn.copy = add(`<div class="bt" style="left:332px;top:784px;width:84px;height:21px;padding:0;letter-spacing:.9px">COPY AS LUAU</div>`);
  btn.reset = add(`<div class="bt" style="left:332px;top:811px;width:84px;height:21px;padding:0;letter-spacing:.9px">RESET TAPE</div>`);
  add(`<div class="sm" style="position:absolute;left:332px;top:841px;line-height:13px;font-size:8px;letter-spacing:1.2px">CLICK A CELL<br>TO EDIT</div>`);
  const opPhase = add(`<div class="mo" style="position:absolute;left:${TL.x}px;width:${TL.w}px;top:658px;text-align:center;font-size:9.6px;font-weight:700;letter-spacing:1.6px;color:${C.or}"></div>`);
  const grid = add(`<svg style="position:absolute;left:${TL.x}px;top:${TL.y - TL.ruler}px;overflow:visible" width="${TL.w}" height="${CH.length * TL.row + TL.ruler}"></svg>`);
  const lamps = CH.map((c, i) => {
    add(`<div class="mo" style="position:absolute;right:${1600 - TL.x + 16}px;top:${TL.y + i * TL.row - 1.5}px;font-size:7.4px;font-weight:500;letter-spacing:1.1px;color:#6d6357;line-height:${TL.row}px">${c.name}</div>`);
    return add(`<div style="position:absolute;left:${TL.x - 11}px;top:${TL.y + i * TL.row + 1.5}px;width:6px;height:6px;border-radius:1px"></div>`);
  });
  const head = add(`<div style="position:absolute;top:${TL.y - 5}px;width:1.5px;height:${CH.length * TL.row + 7}px;background:${C.ink}"></div>`);
  let gridOf = {};
  let sparkOf = {};
  const drawGrid = (id) => {
    if (gridOf[id]) return gridOf[id];
    const T = CLIPS[id];
    const PX = TL.w / T.steps;
    const y0 = TL.ruler;
    let h = '';
    CH.forEach((_c, i) => (h += `<rect x="0" y="${y0 + i * TL.row + 1.5}" width="${TL.w}" height="${TL.row - 3}" fill="#f3ebde"/>`));
    // a line to every beat, a number to every bar
    for (let k = 0; k <= T.steps; k += 4) {
      const bar = k % 16 === 0;
      h += `<line x1="${k * PX}" x2="${k * PX}" y1="${bar ? 0 : y0 - 3}" y2="${y0 + CH.length * TL.row}" stroke="${bar ? C.faint : '#e6dccb'}" stroke-width="1"/>`;
      if (bar && k < T.steps) h += `<text x="${k * PX + 4}" y="8" font-size="7" letter-spacing="1" fill="${C.mute}" font-family="JetBrains Mono">${k / 16 + 1}</text>`;
    }
    CH.forEach((_c, i) => {
      const y = y0 + i * TL.row;
      let from = -1;
      for (let k = 0; k <= T.steps; k++) {
        const on = k < T.steps && T.bits[i][k];
        if (on && from < 0) from = k;
        if (!on && from >= 0) {
          h += `<rect x="${from * PX + 0.5}" y="${y + 1.5}" width="${(k - from) * PX - 1}" height="${TL.row - 3}" rx="1" fill="${C.ink}"/>`;
          from = -1;
        }
      }
    });
    return (gridOf[id] = h);
  };
  const drawSpark = (id) => {
    if (sparkOf[id]) return sparkOf[id];
    const T = CLIPS[id];
    const top = Math.max(...CLIP_IDS.map((k) => CLIPS[k].peak));
    let p = '';
    const n = T.flow.length - 1;
    for (let i = 0; i <= 230; i++) p += `${i ? 'L' : 'M'}${i} ${(43 - (T.flow[Math.round((i / 230) * n)] / top) * 40).toFixed(1)}`;
    return (sparkOf[id] = `<line x1="0" x2="230" y1="43.5" y2="43.5" stroke="${C.ink}" stroke-width="1"/><path d="${p}" fill="none" stroke="${C.blue}" stroke-width="1.1"/>`);
  };
  add(`<div class="sm" style="position:absolute;left:1152px;top:684px">TIME</div>`);
  const tlClock = add(`<div class="mo" style="position:absolute;left:1152px;top:698px;font-size:15px;font-weight:700"></div>`);
  add(`<div class="sm" style="position:absolute;left:1152px;top:732px">STEP</div>`);
  const tlStep = add(`<div class="mo" style="position:absolute;left:1152px;top:746px;font-size:11px;font-weight:600"></div>`);
  const tlNext = add(`<div class="sm" style="position:absolute;left:1152px;top:776px;line-height:13px"></div>`);
  add(`<div class="sm" style="position:absolute;left:1152px;top:818px">SPEED</div>`);
  const SP = {x: 1154, w: 78, y: 846};
  add(`<div style="position:absolute;left:${SP.x}px;top:${SP.y - 1}px;width:${SP.w}px;height:3px;background:#efe6d8;border-radius:2px"></div>`);
  const spFill = add(`<div style="position:absolute;left:${SP.x}px;top:${SP.y - 1}px;height:3px;background:${C.or};border-radius:2px"></div>`);
  const spKnob = add(`<div style="position:absolute;top:${SP.y - 7}px;width:15px;height:15px;margin-left:-7.5px;border-radius:50%;background:#fff;border:2px solid ${C.or};box-sizing:border-box"></div>`);
  const spVal = add(`<div class="mo" style="position:absolute;left:1242px;top:${SP.y - 6}px;font-size:10px;font-weight:700"></div>`);

  // ------------------------------------------------------------ footer, labels, the pointer
  add(`<div class="sm" style="position:absolute;left:27px;top:884px;letter-spacing:2.2px">MECHANISM STUDY &nbsp;·&nbsp; PROCEDURAL MODEL &nbsp;·&nbsp; ONE INPUT: TIME ON THE TAPE</div>`);
  add(`<div class="sm" style="position:absolute;right:28px;top:884px;letter-spacing:2.2px">${FIG.after ?? 'AN ORIGINAL FIGURE, AFTER 1970S STAGE SHOWS'} <span style="color:${C.or}">//////</span></div>`);
  const callSvg = add(`<svg data-callouts style="position:absolute;inset:0;overflow:visible" width="1600" height="900"></svg>`);
  const callG = add(`<div data-callouts style="position:absolute;inset:0"></div>`);
  const ring = add(`<div class="ring"></div>`);
  const cur = add(`<div class="cur"><svg width="22" height="22" viewBox="0 0 34 34"><path d="M4 3 L30 13.5 L17.5 17.5 L13.5 30 Z" fill="#111" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/></svg></div>`);
  const centre = (n) => {
    const r = n.getBoundingClientRect();
    return [r.left + r.width / 2, r.top + r.height / 2];
  };
  const spots = Object.fromEntries(Object.entries(btn).map(([k, n]) => [k, centre(n)]));
  const pointer = (c) => {
    cur.style.display = c.x < 0 ? 'none' : 'block';
    cur.style.transform = `translate(${(c.x - 3).toFixed(2)}px, ${(c.y - 2).toFixed(2)}px) scale(${c.press ? 0.88 : 1})`;
    ring.style.left = `${c.ringX}px`;
    ring.style.top = `${c.ringY}px`;
    ring.style.opacity = String(c.ring * 0.85);
    ring.style.transform = `scale(${(0.35 + 0.9 * (1 - c.ring)).toFixed(3)})`;
  };
  let shown = '';
  let version = 0;

  return {
    spots,
    btn,
    root: ui,
    TL,
    SP,
    speedKnob: (k) => [SP.x + k * SP.w, SP.y],
    /** a tape was edited: draw it again */
    changed() {
      gridOf = {};
      sparkOf = {};
      version++;
    },
    update(s) {
      const p = s.pose;
      const T = CLIPS[s.clip];
      const open = p.bits.reduce((a, b) => a + b, 0);
      // the state chip, and one joint's crank and cylinder as they stand now
      chip.style.background = s.clip === BEHAVIOURS[0] ? C.green : C.or;
      stTitle.textContent = say(p.phase);
      stSub.textContent = `STEP ${p.step + 1} OF ${T.steps} · ${open} VALVE${open === 1 ? '' : 'S'} OPEN`;
      {
        const j = J[FIG.star.joint];
        const row = j.rows[0];
        const K = 700; // pixels to a metre
        const [ox, oy] = [120, 58];
        const a = p.ang[j.id];
        const at = (r, t) => [ox - r * K * Math.cos(t), oy - r * K * Math.sin(t)];
        const [px, py] = at(j.arm, a);
        const [ax, ay] = at(j.d, j.beta);
        const len = Math.hypot(px - ax, py - ay);
        const [ux, uy] = [(px - ax) / len, (py - ay) / len];
        const body = (j.s + 0.035) * K;
        const txt = (x, y, t, anchor = 'start') => `<text x="${x}" y="${y}" font-size="7.4" letter-spacing="1" fill="${C.mute}" font-family="JetBrains Mono" text-anchor="${anchor}">${t}</text>`;
        const on = p.bits[row];
        const {fixed, moving, name} = FIG.star;
        let h = fixed ? txt(ox + 8, 14, fixed[0]) : '';
        if (fixed) h += `<path d="${fixed[1](ox, oy)}" fill="#fbf8f2" stroke="${C.ink}" stroke-width="1.1"/>`;
        if (moving) h += `<g transform="rotate(${deg(a).toFixed(2)} ${ox} ${oy})"><path d="${moving(ox, oy)}" fill="#fbf8f2" stroke="${C.ink}" stroke-width="1.1"/></g>`;
        h += `<line x1="${ox}" y1="${oy}" x2="${px.toFixed(1)}" y2="${py.toFixed(1)}" stroke="${C.ink}" stroke-width="2.4" stroke-linecap="round"/>`;
        h += `<line x1="${ax.toFixed(1)}" y1="${ay.toFixed(1)}" x2="${px.toFixed(1)}" y2="${py.toFixed(1)}" stroke="${on ? C.or : C.ink}" stroke-width="1.8"/>`;
        h += `<line x1="${ax.toFixed(1)}" y1="${ay.toFixed(1)}" x2="${(ax + ux * body).toFixed(1)}" y2="${(ay + uy * body).toFixed(1)}" stroke="${C.ink}" stroke-width="9" stroke-linecap="butt"/>`;
        h += `<line x1="${(ax + ux * 2).toFixed(1)}" y1="${(ay + uy * 2).toFixed(1)}" x2="${(ax + ux * (body - 2)).toFixed(1)}" y2="${(ay + uy * (body - 2)).toFixed(1)}" stroke="#fbf8f2" stroke-width="6.4"/>`;
        h += `<circle cx="${ox}" cy="${oy}" r="4" fill="#fff" stroke="${C.ink}" stroke-width="1.3"/><circle cx="${px.toFixed(1)}" cy="${py.toFixed(1)}" r="3" fill="${on ? C.or : C.ink}"/><circle cx="${ax.toFixed(1)}" cy="${ay.toFixed(1)}" r="3" fill="${C.ink}"/>`;
        h += txt(ox - 12, oy - 8, 'CRANK', 'end') + txt(ax + 12, ay + 4, 'CYLINDER') + txt(ox + 40, oy + 40, name);
        h += `<line x1="0" x2="254" y1="128.5" y2="128.5" stroke="${C.line}"/>`;
        [[name, `${deg(a).toFixed(1)}°`], ['ROD OUT', `${p.mm[row].toFixed(1)} MM`], ['PUSH', `${j.cyl[0].force.toFixed(0)} N`]].forEach(([k, val], i) => {
          h += txt(i * 88, 142, k) + `<text x="${i * 88}" y="156" font-size="11.5" font-weight="700" fill="${C.ink}" font-family="JetBrains Mono">${val}</text>`;
        });
        sch.innerHTML = h;
      }
      // every joint: a single fills from the left, a pair swings about the middle
      JOINTS.forEach((j, i) => {
        const a = p.ang[j.id];
        const {f, val} = rows[i];
        if (j.pair) {
          const k = Math.max(-1, Math.min(1, a / (j.theta / 2)));
          f.style.left = `${132 + BAR_W / 2 + Math.min(0, -k) * (BAR_W / 2)}px`;
          f.style.width = `${Math.abs(k) * (BAR_W / 2)}px`;
          val.textContent = `${Math.abs(deg(a)) < 0.05 ? '' : a > 0 ? 'L ' : 'R '}${Math.abs(deg(a)).toFixed(1)}°`;
        } else {
          f.style.left = '132px';
          f.style.width = `${Math.max(0, Math.min(1, a / j.theta)) * BAR_W}px`;
          val.textContent = `${deg(a).toFixed(1)}°`;
        }
        f.style.background = j.rows.some((r) => p.bits[r]) ? C.or : '#8d8274';
      });
      // air, and what this tape is
      flowNow.textContent = p.flow.toFixed(0);
      if (shown !== `${s.clip} ${version}`) {
        shown = `${s.clip} ${version}`;
        grid.innerHTML = drawGrid(s.clip);
        airStats.innerHTML = `${T.strokes} STROKES ${T.loop ? 'A LOOP' : 'IN ALL'} · ${T.air.toFixed(1)} L<br>MEAN ${T.mean.toFixed(0)} L/MIN AT ${(SUPPLY / 1e5).toFixed(1)} BAR`;
        scale.at(-2).textContent = `${T.bpm} BPM · ${T.steps} STEPS · ${T.len.toFixed(1)} S`;
        scale.at(-1).textContent = T.high > 0.3 ? `LEAPS ${(T.high / STUD).toFixed(1)} STUDS UP` : T.moves ? `${(T.pace / STUD).toFixed(2)} STUDS A SECOND` : FIG.kin.feetOf || FIG.kin.LEG ? 'NO: IT STANDS' : 'NO: IT IS BOLTED DOWN';
        tlNext.innerHTML = T.loop ? 'ROUND<br>AGAIN' : `ONCE, THEN<br>${CLIPS[T.next]?.name ?? 'IT HOLDS'}`;
      }
      const u = p.tau / T.len;
      spark.innerHTML = drawSpark(s.clip) + `<line x1="${(u * 230).toFixed(1)}" x2="${(u * 230).toFixed(1)}" y1="0" y2="46" stroke="${C.or}" stroke-width="1.2"/>`;
      // behaviour, views, display, damage
      const onBtn = (k, on) => {
        btn[k].style.background = on ? C.or : '#fffdf9';
        btn[k].style.color = on ? '#fff' : C.ink;
        btn[k].style.borderColor = on ? C.or : C.faint;
      };
      for (const k of BEHAVIOURS) onBtn(k, s.clip === k || T.from === k);
      if (ATTACKS) onBtn('attack', !!T.from);
      for (const k of VIEWS) onBtn(k, s.view === k);
      for (const k of DISPLAY) onBtn(k, !!s.display[k]);
      DAMAGES.forEach((k, n) => onBtn(k, s.damage === n));
      for (const f of CAST) onBtn(`cast-${f.id}`, f === FIG);
      // the tape: the playhead, the lamp beside each row
      btn.play.innerHTML = s.paused ? '▶' : '❚❚';
      opPhase.textContent = `${T.name} · ${p.phase}${s.damage ? ` · LOST ${DAMAGE[s.damage]}` : ''}`;
      head.style.left = `${(TL.x + u * TL.w).toFixed(1)}px`;
      lamps.forEach((n, i) => (n.style.background = p.bits[i] ? C.or : C.faint));
      tlTime.innerHTML = `STEP ${p.step + 1}<br>${T.bpm} BPM`;
      tlClock.textContent = `${p.tau.toFixed(1).padStart(4, '0')} s`;
      tlStep.textContent = `${String(p.step + 1).padStart(3, '0')} / ${T.steps}`;
      btn.copy.textContent = s.copied ? 'COPIED' : 'COPY AS LUAU';
      btn.reset.style.opacity = s.edited ? '1' : '.4';
      const sk = SP.x + s.speedK * SP.w;
      spFill.style.width = `${(s.speedK * SP.w).toFixed(1)}px`;
      spKnob.style.left = `${sk.toFixed(1)}px`;
      spVal.textContent = `${s.speed.toFixed(1)}×`;
      // labels: an orange square, the name, the note, a thin leader to the part
      let lh = '';
      let ch = '';
      for (const c of s.callouts) {
        if (c.o < 0.02 || !c.at) continue;
        const [ax, ay] = c.at;
        const [lx, ly] = c.label;
        const right = lx > ax;
        const ex = right ? lx - 6 : lx + c.w + 6;
        lh += `<polyline points="${ax.toFixed(1)},${ay.toFixed(1)} ${ex.toFixed(1)},${(ly + 6).toFixed(1)}" fill="none" stroke="${C.or}" stroke-width=".9" opacity="${c.o.toFixed(2)}"/><circle cx="${ax.toFixed(1)}" cy="${ay.toFixed(1)}" r="2.4" fill="${C.or}" opacity="${c.o.toFixed(2)}"/>`;
        ch += `<div class="call" style="left:${lx.toFixed(1)}px;top:${(ly - 1).toFixed(1)}px;opacity:${c.o.toFixed(2)}"><b><i></i>${c.name}</b><span>${c.sub}</span></div>`;
      }
      callSvg.innerHTML = lh;
      callG.innerHTML = ch;
      pointer(s.cursor);
    },
    pointer,
  };
}
