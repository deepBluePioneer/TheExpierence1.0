// The studio of the figure that is showing: the museum Theater's stage at its real size (19 by 7.5 studs, 2.4 high) in a pale room, with a
// 5-stud player beside it for scale, soft shadows and GTAO. frame(state, cam) poses the figure and draws one frame.
// The stage's boards are a stud wide and run as a treadmill: when the figure walks it stays in the middle and the
// boards go back under it by as much as its planted foot has carried it.
import * as THREE from 'three';
import {EffectComposer} from 'three/addons/postprocessing/EffectComposer.js';
import {GTAOPass} from 'three/addons/postprocessing/GTAOPass.js';
import {OutputPass} from 'three/addons/postprocessing/OutputPass.js';
import {Pass} from 'three/addons/postprocessing/Pass.js';
import {RenderPass} from 'three/addons/postprocessing/RenderPass.js';
import {FIG, STUD} from './figure.js';

const V3 = THREE.Vector3;
// A figure may stand on a floor of its own: floor: {w, d, h (studs), wood, skirt, board: studs between its gaps,
// player: {x, z (studs, from its middle), turn}: the 5-stud player stands on it there}, and bring props(THREE): things
// that stand on it too.
const F = FIG.floor ?? {};
export const COL = {bg: '#efe6d6', ground: '#e9dcc6', shadow: '#7a5a3a', wood: F.wood ?? '#c8a678', skirt: F.skirt ?? '#8a4650', player: '#b9b2a6'};
export const STAGE = {w: (F.w ?? 19) * STUD, d: (F.d ?? 7.5) * STUD, h: (F.h ?? 2.4) * STUD};
const BOARD = (F.board ?? 1) * STUD;

const GROUND_VERT = /* glsl */ `varying vec3 vW; void main(){ vec4 w = modelMatrix * vec4(position, 1.0); vW = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }`;
const GROUND_FRAG = /* glsl */ `uniform vec3 uG; uniform vec3 uBg; varying vec3 vW;
  void main(){
    // a speckle so the floor reads as a surface, fading into the room
    float n = fract(sin(dot(floor(vW.xz * 40.0), vec2(12.9898, 78.233))) * 43758.5453);
    vec3 col = uG * (0.985 + 0.03 * n);
    gl_FragColor = vec4(mix(col, uBg, smoothstep(5.0, 15.0, length(vW.xz))), 1.0);
  }`;

export function createStage({canvas}) {
  const renderer = new THREE.WebGLRenderer({canvas, antialias: false, preserveDrawingBuffer: true, powerPreference: 'high-performance'});
  renderer.toneMapping = THREE.NeutralToneMapping;
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.VSMShadowMap;
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(COL.bg);
  scene.fog = new THREE.Fog(COL.bg, 14, 34);
  const camera = new THREE.PerspectiveCamera(28, 16 / 9, 0.05, 90);
  const composer = new EffectComposer(renderer, new THREE.WebGLRenderTarget(4, 4, {type: THREE.HalfFloatType, samples: 8}));
  composer.addPass(new RenderPass(scene, camera));
  const gtao = new GTAOPass(scene, camera, 4, 4);
  gtao.output = GTAOPass.OUTPUT.Default;
  gtao.blendIntensity = 0.8;
  gtao.updateGtaoMaterial({radius: 0.12, distanceExponent: 1.4, thickness: 0.6, scale: 1.0, samples: 16, distanceFallOff: 1.0, screenSpaceRadius: false});
  gtao.updatePdMaterial({lumaPhi: 10, depthPhi: 2, normalPhi: 3, radius: 6, rings: 2, samples: 16});
  class Toggle extends Pass {
    constructor(fn) {
      super();
      this.needsSwap = false;
      this.fn = fn;
    }
    render() {
      this.fn();
    }
  }
  const groundVis = (on) => () => {
    ground.visible = on;
    shade.visible = on;
  };
  composer.addPass(new Toggle(groundVis(false)));
  composer.addPass(gtao);
  composer.addPass(new Toggle(groundVis(true)));
  composer.addPass(new OutputPass());

  {
    const env = new THREE.Scene();
    env.background = new THREE.Color('#e9dcc6');
    const card = (w, h, pos, k) => {
      const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({color: new THREE.Color(1, 0.98, 0.95).multiplyScalar(k), side: THREE.DoubleSide}));
      m.position.copy(pos);
      m.lookAt(0, 0, 0);
      env.add(m);
    };
    card(12, 12, new V3(0, 14, 2), 2.4);
    card(3, 14, new V3(-12, 4, 6), 3.0);
    card(3, 14, new V3(12, 4, -4), 2.0);
    card(18, 2, new V3(0, 2, 14), 1.5);
    const g = new THREE.Mesh(new THREE.CircleGeometry(40, 32), new THREE.MeshBasicMaterial({color: '#d8c6a8', side: THREE.DoubleSide}));
    g.rotation.x = -Math.PI / 2;
    g.position.y = -2;
    env.add(g);
    const pm = new THREE.PMREMGenerator(renderer);
    scene.environment = pm.fromScene(env, 0.02).texture;
    scene.environmentIntensity = 0.95;
    pm.dispose();
  }
  const SUN_DIR = new V3(-0.4, 0.8, 0.5).normalize();
  const sun = new THREE.DirectionalLight('#fff6ea', 2.3);
  sun.castShadow = true;
  const EXT = 3.2;
  Object.assign(sun.shadow.camera, {left: -EXT, right: EXT, top: EXT, bottom: -EXT, near: 0.5, far: 24});
  sun.shadow.mapSize.set(4096, 4096);
  sun.shadow.radius = 8;
  sun.shadow.blurSamples = 16;
  sun.shadow.bias = -0.0004;
  sun.shadow.normalBias = 0.004;
  sun.target.position.set(0, STAGE.h + 0.6, 0);
  sun.position.copy(sun.target.position).addScaledVector(SUN_DIR, 10);
  scene.add(sun, sun.target);
  scene.add(new THREE.HemisphereLight('#fffaf2', '#d9c6a6', 0.7));

  const ground = new THREE.Mesh(
    new THREE.PlaneGeometry(200, 200),
    new THREE.ShaderMaterial({vertexShader: GROUND_VERT, fragmentShader: GROUND_FRAG, uniforms: {uG: {value: new THREE.Color(COL.ground)}, uBg: {value: new THREE.Color(COL.bg)}}, toneMapped: false}),
  );
  ground.rotation.x = -Math.PI / 2;
  scene.add(ground);
  const shade = new THREE.Mesh(new THREE.PlaneGeometry(200, 200), new THREE.ShadowMaterial({color: COL.shadow, opacity: 0.3, polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -8}));
  shade.rotation.x = -Math.PI / 2;
  shade.receiveShadow = true;
  scene.add(shade);

  // the stage: boards on a skirted platform
  const solid = (geo, color, rough = 0.8) => {
    const m = new THREE.Mesh(geo, new THREE.MeshStandardMaterial({color, roughness: rough, envMapIntensity: 0.5}));
    m.castShadow = true;
    m.receiveShadow = true;
    scene.add(m);
    return m;
  };
  solid(new THREE.BoxGeometry(STAGE.w, 0.06, STAGE.d), COL.wood, 0.7).position.set(0, STAGE.h - 0.03, 0);
  solid(new THREE.BoxGeometry(STAGE.w - 0.06, STAGE.h - 0.06, STAGE.d - 0.06), COL.skirt, 0.9).position.set(0, (STAGE.h - 0.06) / 2, 0);
  // the gaps between its boards, a stud apart
  const GAPS = Math.floor(STAGE.d / BOARD) + 2;
  const gapMat = new THREE.MeshBasicMaterial({color: '#8a6f4c', polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -4});
  const gaps = Array.from({length: GAPS}, () => {
    const m = new THREE.Mesh(new THREE.PlaneGeometry(STAGE.w - 0.02, 0.012), gapMat);
    m.rotation.x = -Math.PI / 2;
    scene.add(m);
    return m;
  });
  const boards = (walked) => {
    const f = ((walked % BOARD) + BOARD) % BOARD;
    gaps.forEach((m, k) => {
      const z = (k - GAPS / 2 + 0.5) * BOARD - f + BOARD / 2;
      m.visible = Math.abs(z) < STAGE.d / 2 - 0.02;
      m.position.set(0, STAGE.h + 0.0006, z);
    });
  };
  // a player, 5 studs tall, on the floor in front: legs, torso, arms and head of whole studs
  {
    const P = new THREE.Group();
    if (F.player) P.position.set(F.player.x * STUD, STAGE.h, F.player.z * STUD);
    else P.position.set(-1.75, 0, STAGE.d / 2 + 0.85);
    P.rotation.y = F.player?.turn ?? Math.PI * 0.92;
    scene.add(P);
    const S = STUD;
    const part = (w, h, d, x, y) => {
      const m = solid(new THREE.BoxGeometry(w * S - 0.012, h * S - 0.012, d * S - 0.012), COL.player);
      m.position.set(x * S, y * S, 0);
      P.add(m);
    };
    part(1, 2, 1, -0.5, 1);
    part(1, 2, 1, 0.5, 1);
    part(2, 2, 1, 0, 3);
    part(1, 2, 1, -1.5, 3);
    part(1, 2, 1, 1.5, 3);
    part(1.1, 1, 1.1, 0, 4.5);
  }

  const figure = FIG.build(THREE);
  figure.root.position.set(0, STAGE.h, 0);
  scene.add(figure.root);
  const props = FIG.props?.(THREE) ?? [];
  for (const prop of props) {
    prop.position.y += STAGE.h;
    scene.add(prop);
  }
  // The floor runs under a figure as it walks, so it stays in the middle. An attack is the exception: for as long
  // as one lasts the floor is held still and the figure goes where the attack takes it; then the floor catches up.
  let ref = 0;

  const size = {w: 1600, h: 900};
  const resize = (w, h, pr) => {
    size.w = w;
    size.h = h;
    renderer.setPixelRatio(pr);
    renderer.setSize(w, h, false);
    composer.setPixelRatio(pr);
    composer.setSize(w, h);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
  };
  // st: {pose, shell: {head, body, legs}, explode, damage, dock}; cam: {tx, ty, tz, az, el (radians), d, sx, sy},
  // the target measured from the middle of the stage's top
  const frame = (st, cam) => {
    figure.update(st.pose, st);
    for (const prop of props) if (prop.userData.show) prop.visible = prop.userData.show(st);
    const walked = st.pose.root?.z ?? 0;
    const far = FIG.kin.feetOf ? 3 * (st.dt ?? 1) : Infinity; // m: how far the floor may catch up in a frame
    if (!(st.hold && FIG.kin.feetOf)) ref += Math.min(far, Math.max(-far, walked - ref));
    figure.walk.position.z = walked - ref;
    boards(ref);
    const ty = cam.ty + STAGE.h;
    camera.position.set(cam.tx + cam.d * Math.cos(cam.el) * Math.sin(cam.az), ty + cam.d * Math.sin(cam.el), cam.tz + cam.d * Math.cos(cam.el) * Math.cos(cam.az));
    camera.lookAt(cam.tx, ty, cam.tz);
    camera.setViewOffset(size.w, size.h, -(cam.sx ?? 0), -(cam.sy ?? 0), size.w, size.h);
    camera.updateMatrixWorld();
    composer.render();
  };
  const pv = new V3();
  const project = (p) => {
    pv.copy(p).project(camera);
    if (pv.z > 1) return null;
    return [(pv.x * 0.5 + 0.5) * size.w, (-pv.y * 0.5 + 0.5) * size.h];
  };
  /** where a named point of the figure is on screen, after the last frame */
  const where = (name) => figure.anchors[name] ? project(figure.anchors[name].getWorldPosition(pv)) : null;
  const setQuality = ({samples, ao, shadow}) => {
    if (samples !== undefined)
      for (const t of [composer.renderTarget1, composer.renderTarget2]) {
        t.samples = samples;
        t.dispose();
      }
    if (ao !== undefined) gtao.enabled = ao;
    if (shadow !== undefined) {
      sun.shadow.mapSize.set(shadow, shadow);
      sun.shadow.map?.dispose();
      sun.shadow.map = null;
    }
  };
  return {renderer, scene, camera, figure, composer, gtao, sun, resize, frame, project, where, size, setQuality};
}
