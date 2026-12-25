// A figure of the cast as a page you drive: the figure, the stage and the console run in real time. A button to every behaviour
// swaps the tape, and ATTACK plays the attack of the behaviour it is in (the cylinders go on from where they are: machine.js createPlayer), the play button pauses it, the ruler
// over the tape scrubs, SPEED sets its pace. A click on a cell of the tape opens or shuts that valve for that step and
// the tape is worked out again; edits are kept in this browser, RESET TAPE puts the tape back, COPY AS LUAU puts it
// on the clipboard as the table the game's file holds. Seven views (HEAD, TORSO, VALVES and LEGS take the costume off
// the part they look at), five display modes, six stages of damage, an orbit you drag and a zoom on the wheel. Left
// alone it plays film.js's script as an auto tour with the operator's cursor, looped; a click, drag, wheel or key
// hands control to the visitor, 25 s of quiet hands it back.
import {warmComposer} from 'teardown-kit/warm.js';
import {CASTS, createConsole, DAMAGES, DISPLAY, VIEWS} from './console.js';
import {camAt, CLIP_EVENTS, damageAt, displayAt, DURATION, makeCursor, makeLabels, ss, VIEW_FN, VIEW_OPEN, viewAt} from './film.js';
import {ATTACK_OF, BEHAVIOURS, CH, CLIP_IDS, CLIPS, createPlayer, FIG, isEdited, rowsOf, setBit, setRows, STAGE_CLIPS, toLuau} from './figure.js';
import {createStage} from './stage.js';

const W = 1600;
const H = 900;
const IDLE = 25;
const D2R = Math.PI / 180;
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const wrap = (d) => ((((d + 180) % 360) + 360) % 360) - 180;
const SPEED = [0.1, 2];
const speedK = (v) => (v - SPEED[0]) / (SPEED[1] - SPEED[0]);

const CSS = `
html,body{background:#efe6d6;overflow:hidden}
#app{position:absolute!important;inset:auto!important;left:0;top:0;width:${W}px;height:${H}px;transform-origin:0 0}
#gl{touch-action:none;cursor:grab;display:block;width:${W}px;height:${H}px}
#gl.drag{cursor:grabbing}
.bt{pointer-events:auto;cursor:pointer}
.bt:hover{filter:brightness(.96)}
.hit{position:absolute;pointer-events:auto;cursor:ew-resize}
.cells{position:absolute;pointer-events:auto;cursor:cell}
.tourchip{position:absolute;left:800px;top:112px;transform:translateX(-50%);display:flex;align-items:center;gap:7px;height:22px;padding:0 11px;border:1px solid #eadfcd;border-radius:4px;background:rgba(252,249,244,.95);color:#2a2521;font:700 9px 'JetBrains Mono',monospace;letter-spacing:1.3px;white-space:nowrap;cursor:pointer;pointer-events:auto}
.tourchip i{display:block;width:6px;height:6px;border-radius:50%;background:#e3562a}
.tourchip.on i{animation:blink 1.2s steps(2) infinite}
@keyframes blink{50%{opacity:.15}}
.turn{position:fixed;left:0;right:0;bottom:18px;text-align:center;font:600 12px/1.4 'JetBrains Mono',monospace;letter-spacing:1px;color:#9b8f80;text-transform:uppercase;display:none}
@media (orientation:portrait) and (max-width:820px){.turn{display:block}}
`;

export function runLive() {
  const style = document.createElement('style');
  style.textContent = CSS;
  document.head.appendChild(style);
  document.title = `${FIG.name}: ${FIG.title ?? 'a pneumatic show figure'}`;
  // the tapes as they were last left in this browser
  const SAVED = `${FIG.id}-tapes-1`;
  let saved = {};
  try {
    saved = JSON.parse(localStorage.getItem(SAVED) || '{}');
    for (const id of CLIP_IDS) {
      const rows = saved[id];
      if (rows && CH.every((c) => typeof rows[c.id] === 'string' && rows[c.id].length === CLIPS[id].steps)) setRows(id, rows);
      else delete saved[id];
    }
    for (const id in saved) if (!CLIPS[id]) delete saved[id];
  } catch {
    saved = {};
  }
  const keep = () => {
    try {
      localStorage.setItem(SAVED, JSON.stringify(saved));
    } catch {
      // no storage here: the edits last as long as the page
    }
  };
  const app = document.getElementById('app');
  const canvas = document.createElement('canvas');
  canvas.id = 'gl';
  app.appendChild(canvas);
  const st = createStage({canvas});
  const ui = createConsole(app);
  const tourCursor = makeCursor(ui);
  const labels = makeLabels(st);

  // ------------------------------------------------------------ quality tiers
  const TIERS = [
    {samples: 8, ao: true, shadow: 4096, pr: 2},
    {samples: 4, ao: false, shadow: 2048, pr: 1.5},
    {samples: 2, ao: false, shadow: 1024, pr: 1},
  ];
  const light = matchMedia('(pointer: coarse)').matches || Math.min(innerWidth, innerHeight) < 700;
  let tier = light ? 2 : 0;
  let scale = 1;
  const fit = () => {
    scale = Math.min(innerWidth / W, innerHeight / H);
    app.style.transform = `translate(${(innerWidth - W * scale) / 2}px, ${(innerHeight - H * scale) / 2}px) scale(${scale})`;
    st.resize(W, H, clamp((devicePixelRatio || 1) * scale, 0.75, TIERS[tier].pr));
  };
  const applyTier = () => {
    const {pr, ...q} = TIERS[tier];
    st.setQuality(q);
    fit();
  };
  applyTier();
  addEventListener('resize', fit);
  const toStage = (cx, cy) => {
    const r = app.getBoundingClientRect();
    return [(cx - r.left) / scale, (cy - r.top) / scale];
  };
  const tourChip = document.createElement('div');
  tourChip.className = 'tourchip';
  ui.root.appendChild(tourChip);
  const note = document.createElement('div');
  note.className = 'turn';
  note.textContent = 'Turn your phone sideways for the full console';
  document.body.appendChild(note);

  // ------------------------------------------------------------ state
  let T = 0;
  const player = createPlayer(BEHAVIOURS[0]);
  let pose = player.pose();
  let speed = 1;
  let paused = false;
  let view = 'hero';
  let viewAt0 = 0;
  let hurt = 0; // the stage of damage asked for
  let damage = 0; // where its pieces are on the way there
  let copiedAt = -9;
  const disp = Object.fromEntries(DISPLAY.map((k) => [k, {on: 0, t: -9}]));
  const off = {az: 0, el: 0, k: 1};
  const cam = {...VIEW_FN.hero(0)};
  const open = {head: 0, body: 0, legs: 0}; // how far a view has taken each part's costume off
  let ring = {t: -9, x: 0, y: 0};
  const eased = (k, dur = 0.7) => {
    const d = disp[k];
    const x = ss(d.t, d.t + dur, T);
    return d.on ? x : 1 - x;
  };
  const pulse = (k) => (ring = {t: T, x: ui.spots[k][0], y: ui.spots[k][1]});

  // ------------------------------------------------------------ the tour
  const AP = {on: true, t0: 0, loop: 0, next: 0};
  let lastInput = 0;
  const startTour = () => {
    AP.on = true;
    AP.t0 = T;
    AP.loop = 0;
    AP.next = 0;
    paused = false;
    speed = 1;
    Object.assign(off, {az: 0, el: 0, k: 1});
  };
  const takeOver = () => {
    lastInput = T;
    if (!AP.on) return;
    AP.on = false;
    const cyc = (T - AP.t0) % DURATION;
    const [t0, v] = viewAt(cyc);
    view = v;
    viewAt0 = T - (cyc - t0);
  };
  tourChip.addEventListener('pointerdown', (e) => {
    e.stopPropagation();
    lastInput = T;
    if (AP.on) takeOver();
    else startTour();
  });
  addEventListener('pointerdown', (e) => {
    if (e.target !== tourChip) takeOver();
  });
  // the tour's toggles land in the same state the visitor drives, so a takeover keeps them
  const syncDisplay = (cyc) => {
    const want = displayAt(cyc);
    for (const k of DISPLAY) {
      if (disp[k].on !== want[k]) {
        disp[k].on = want[k];
        disp[k].t = T;
      }
    }
  };

  // ------------------------------------------------------------ controls
  for (const c of BEHAVIOURS)
    ui.btn[c].addEventListener('click', () => {
      takeOver();
      pulse(c);
      player.play(c);
      paused = false;
    });
  // another of the cast: the page opens again on that figure
  CASTS.forEach((k) =>
    ui.btn[k].addEventListener('click', () => {
      const id = k.slice(5);
      if (id === FIG.id) return;
      location.hash = id;
      location.reload();
    }),
  );
  // it attacks from what it is doing, and goes back to it
  ui.btn.attack?.addEventListener('click', () => {
    takeOver();
    pulse('attack');
    player.play(ATTACK_OF[CLIPS[player.clip].from ?? player.clip]);
    paused = false;
  });
  for (const v of VIEWS)
    ui.btn[v].addEventListener('click', () => {
      takeOver();
      pulse(v);
      view = v;
      viewAt0 = T;
      Object.assign(off, {az: 0, el: 0, k: 1});
    });
  for (const k of DISPLAY)
    ui.btn[k].addEventListener('click', () => {
      takeOver();
      pulse(k);
      disp[k].on = disp[k].on ? 0 : 1;
      disp[k].t = T;
    });
  DAMAGES.forEach((k, n) =>
    ui.btn[k].addEventListener('click', () => {
      takeOver();
      pulse(k);
      hurt = n;
    }),
  );
  ui.btn.play.addEventListener('click', () => {
    takeOver();
    pulse('play');
    paused = !paused;
  });
  ui.btn.reset.addEventListener('click', () => {
    takeOver();
    pulse('reset');
    setRows(player.clip);
    delete saved[player.clip];
    keep();
    ui.changed();
  });
  ui.btn.copy.addEventListener('click', () => {
    takeOver();
    pulse('copy');
    const text = toLuau(player.clip);
    const done = () => (copiedAt = T);
    const byHand = () => {
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      try {
        if (document.execCommand('copy')) done();
      } catch {
        // nothing to copy with
      }
      ta.remove();
    };
    if (navigator.clipboard?.writeText) navigator.clipboard.writeText(text).then(done, byHand);
    else byHand();
    window.LIVE.copied = text;
  });
  const slider = (x0, w, y, h, apply) => {
    const d = document.createElement('div');
    d.className = 'hit';
    Object.assign(d.style, {left: `${x0 - 8}px`, top: `${y}px`, width: `${w + 16}px`, height: `${h}px`});
    const move = (e) => {
      const [x] = toStage(e.clientX, e.clientY);
      apply(clamp((x - x0) / w, 0, 1));
      lastInput = T;
    };
    d.addEventListener('pointerdown', (e) => {
      takeOver();
      d.setPointerCapture(e.pointerId);
      const up = () => {
        removeEventListener('pointermove', move);
        removeEventListener('pointerup', up);
      };
      addEventListener('pointermove', move);
      addEventListener('pointerup', up);
      move(e);
    });
    ui.root.appendChild(d);
  };
  // drag along the ruler over the tape to scrub it
  const {TL} = ui;
  slider(TL.x, TL.w, TL.y - TL.ruler - 4, TL.ruler + 4, (k) => {
    player.seek(k * CLIPS[player.clip].len);
    paused = true;
  });
  slider(ui.SP.x, ui.SP.w, ui.SP.y - 11, 22, (k) => (speed = SPEED[0] + k * (SPEED[1] - SPEED[0])));
  // a click on a cell opens or shuts that valve for that step; a drag paints the same along
  {
    const d = document.createElement('div');
    d.className = 'cells';
    Object.assign(d.style, {left: `${TL.x}px`, top: `${TL.y}px`, width: `${TL.w}px`, height: `${TL.rows * TL.row}px`});
    let paint = null; // {on, row, step}: what a drag is painting, and the last cell it reached
    const cell = (e) => {
      const [x, y] = toStage(e.clientX, e.clientY);
      const C = CLIPS[player.clip];
      return [clamp(Math.floor((y - TL.y) / TL.row), 0, TL.rows - 1), clamp(Math.floor(((x - TL.x) / TL.w) * C.steps), 0, C.steps - 1)];
    };
    const put = (e) => {
      const [row, step] = cell(e);
      if (paint === null) paint = {on: !CLIPS[player.clip].bits[row][step], row, step};
      // every cell between the last one reached and this one, so a fast drag leaves no gaps
      let any = false;
      for (let k = Math.min(paint.step, step); k <= Math.max(paint.step, step); k++) {
        if (!!CLIPS[player.clip].bits[paint.row][k] === paint.on) continue;
        setBit(player.clip, paint.row, k, paint.on);
        any = true;
      }
      paint.step = step;
      if (any) ui.changed();
      lastInput = T;
    };
    d.addEventListener('pointerdown', (e) => {
      takeOver();
      d.setPointerCapture(e.pointerId);
      paint = null;
      put(e);
      const up = () => {
        removeEventListener('pointermove', put);
        removeEventListener('pointerup', up);
        if (isEdited(player.clip)) saved[player.clip] = rowsOf(player.clip);
        else delete saved[player.clip];
        keep();
      };
      addEventListener('pointermove', put);
      addEventListener('pointerup', up);
    });
    ui.root.appendChild(d);
  }
  const KEYS = {s: 'show', a: 'after', f: 'search', r: 'roam', n: 'run', k: 'attack', t: 'stunned', l: 'labels', h: 'shell', x: 'xray', e: 'exploded', o: 'orbit', ' ': 'play', ...FIG.keys};
  addEventListener('keydown', (e) => {
    if (e.altKey || e.ctrlKey || e.metaKey) return;
    const key = e.key.toLowerCase();
    const v = VIEWS[Number(key) - 1];
    if (v) ui.btn[v].click();
    else if (ui.btn[KEYS[key]]) ui.btn[KEYS[key]].click();
    else if (key === '[' || key === ']') ui.btn[DAMAGES[clamp(hurt + (key === ']' ? 1 : -1), 0, DAMAGES.length - 1)]].click();
    else return;
    e.preventDefault();
  });
  let drag = null;
  canvas.addEventListener('pointerdown', (e) => {
    drag = {x: e.clientX, y: e.clientY};
    canvas.setPointerCapture(e.pointerId);
    canvas.classList.add('drag');
  });
  canvas.addEventListener('pointermove', (e) => {
    if (!drag) return;
    off.az -= ((e.clientX - drag.x) / scale) * 0.3;
    off.el = clamp(off.el + ((e.clientY - drag.y) / scale) * 0.2, -25, 60);
    drag = {x: e.clientX, y: e.clientY};
    lastInput = T;
  });
  const endDrag = () => {
    drag = null;
    canvas.classList.remove('drag');
  };
  canvas.addEventListener('pointerup', endDrag);
  canvas.addEventListener('pointercancel', endDrag);
  canvas.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault();
      takeOver();
      off.k = clamp(off.k * Math.exp(e.deltaY * 0.0012), 0.4, 2.4);
    },
    {passive: false},
  );

  // ------------------------------------------------------------ the frame
  startTour();
  let last = performance.now();
  const perf = {n: 0, sum: 0, slow: 0, age: 0};
  const frame = (now) => {
    const dt = Math.min(0.1, Math.max(0, (now - last) / 1000));
    last = now;
    T += dt;
    if (tier < TIERS.length - 1) {
      perf.age += dt;
      if (perf.age > 0.6) {
        perf.sum += dt;
        perf.n++;
        if (perf.sum >= 0.5 && perf.n >= 6) {
          perf.slow = perf.sum / perf.n > 0.022 ? perf.slow + 1 : 0;
          perf.sum = 0;
          perf.n = 0;
          if (perf.slow >= (perf.age < 6 ? 1 : 2)) {
            tier++;
            applyTier();
            Object.assign(perf, {age: 0, slow: 0});
          }
        }
      }
    }

    let tgt;
    let cursor;
    let since;
    if (AP.on) {
      const c = T - AP.t0;
      const loop = Math.floor(c / DURATION);
      const cyc = c - loop * DURATION;
      if (loop > AP.loop) {
        AP.loop = loop;
        AP.next = 0;
      }
      while (AP.next < CLIP_EVENTS.length && CLIP_EVENTS[AP.next][0] <= cyc) player.play(CLIP_EVENTS[AP.next++][1]);
      hurt = damageAt(cyc);
      syncDisplay(cyc);
      tgt = camAt(cyc, displayAt(cyc).orbit);
      const [t0, v] = viewAt(cyc);
      view = v;
      since = cyc - t0;
      cursor = tourCursor(cyc);
      if (AP.loop > 0 && cyc < 0.8) {
        const end = tourCursor(DURATION - 0.01);
        const k = ss(0, 0.8, cyc);
        cursor = {...cursor, x: end.x + (cursor.x - end.x) * k, y: end.y + (cursor.y - end.y) * k};
      }
    } else {
      if (T - lastInput > IDLE) startTour();
      since = T - viewAt0;
      tgt = VIEW_FN[view](since);
      tgt.az += off.az + (disp.orbit.on ? 14 * (T - disp.orbit.t) : 0);
      tgt.el = clamp(tgt.el + off.el, -12, 88);
      tgt.d *= off.k;
      const rk = Math.max(0, 1 - (T - ring.t) / 0.55);
      cursor = {x: -99, y: -99, press: false, ring: rk, ringX: ring.x, ringY: ring.y};
    }
    // one input: time on the tape. The figure, the panels and the labels all read this pose.
    pose = paused && !AP.on ? player.pose() : player.step(dt * (AP.on ? 1 : speed));
    const clip = player.clip;
    damage += clamp(hurt - damage, -dt * 4, dt * 1.7); // knocked off piece by piece; put back faster

    const k = 1 - Math.exp(-dt / (AP.on ? 0.18 : 0.45));
    cam.az += wrap(tgt.az - cam.az) * k;
    for (const key of ['tx', 'ty', 'tz', 'el', 'd', 'sx', 'sy']) cam[key] += (tgt[key] - cam[key]) * k;
    // the costume: SHELL OFF takes all of it, X-RAY leaves a ghost, and a close view opens the part it looks at
    const ko = 1 - Math.exp(-dt / 0.3);
    for (const r in open) open[r] += ((VIEW_OPEN[view] === r && since > 0.4 ? 1 : 0) - open[r]) * ko;
    const all = (1 - eased('shell')) * (1 - 0.82 * eased('xray'));
    const shell = {head: all * (1 - open.head), body: all * (1 - open.body), legs: all * (1 - open.legs)};
    st.frame({pose, shell, explode: eased('exploded', 0.8), damage, dock: STAGE_CLIPS.includes(clip), dt, hold: !!(CLIPS[clip].from || CLIPS[clip].perch)}, {...cam, az: cam.az * D2R, el: cam.el * D2R});
    const display = Object.fromEntries(DISPLAY.map((x) => [x, disp[x].on]));
    ui.update({pose, clip, view, display, damage: hurt, edited: isEdited(clip), copied: T - copiedAt < 1.4, paused: AP.on ? false : paused, speed: AP.on ? 1 : speed, speedK: speedK(AP.on ? 1 : speed), callouts: labels(eased('labels', 0.5) * ss(1.1, 1.7, since)), cursor});
    if (tourChip.classList.contains('on') !== AP.on || !tourChip.firstChild) {
      tourChip.classList.toggle('on', AP.on);
      tourChip.innerHTML = AP.on ? '<i></i>AUTO TOUR · CLICK TO TAKE OVER' : '▶ RESUME TOUR';
    }
    if (!window.SIM_SHOWN) {
      window.SIM_SHOWN = true;
      dispatchEvent(new Event('simframe'));
    }
    requestAnimationFrame(frame);
  };
  // every shader compiles at once off the main thread before the first frame (kit/warm.js)
  warmComposer(st.renderer, st.composer, st.scene, st.camera).then(() => requestAnimationFrame(frame));
  window.LIVE = {
    st,
    cam,
    startTour,
    takeOver,
    off,
    player,
    /** hold this tape at time t (seconds) */
    seek(t, clip = player.clip) {
      takeOver();
      if (clip !== player.clip) player.play(clip);
      player.seek(t);
      paused = true;
    },
    get tier() {
      return tier;
    },
    get T() {
      return T;
    },
    get state() {
      return {clip: player.clip, tau: pose.tau, root: pose.root, view, paused, speed, damage, hurt, tour: AP.on, open, display: Object.fromEntries(DISPLAY.map((x) => [x, disp[x].on]))};
    },
  };
}
