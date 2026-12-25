// Makes the game's copy of every figure from its teardown model: node tools/animatronic/export.mjs
//
// Each figure becomes one Luau file of plain data in src/ReplicatedStorage/Shared/Machines: its machine (valves,
// joints, tapes: what machine.js is handed) and a plainer model of blocks, wedges, round bars and balls that Roblox parts can
// make, so nothing is uploaded. The game (Shared/Machines/Machine.lua and Figure.lua) and the level viewer run that
// data; check_machines.mjs holds it against the teardown. How a model is read: plain.js.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import * as THREE from '../level-viewer/vendor/three/three.module.js';
import {FIGURES, GAME, makePlain} from './plain.js';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.join(HERE, '../../src/ReplicatedStorage/Shared/Machines');
const {study, dataOf, fileOf, worst} = makePlain(THREE);

{
  fs.mkdirSync(OUT, {recursive: true});
  for (const F of FIGURES) {
    const S = study(F);
    const data = dataOf(S);
    const off = worst(S, data);
    if (off > 2e-4) throw Error(`${F.id}: its copy is ${off.toExponential(2)} m off its model`);
    const text = fileOf(S, data);
    fs.writeFileSync(path.join(OUT, `${GAME[F.id].file}.lua`), text);
    const big = S.left.sort((a, b) => b[0] - a[0]);
    console.log(`${GAME[F.id].file}.lua: ${data.Bones.length} bones, ${data.Parts.length} parts, ${data.Spans.length} spans${data.Contacts ? `, stands on ${data.Contacts.length} points` : ''}, ${(text.length / 1024).toFixed(0)} KB; ${S.dropped} smaller than ${(S.least * 1000).toFixed(0)} mm left out; off its model by ${(off * 1e6).toFixed(0)} um at most${big.length ? `; ${big.length} not placed, the biggest ${(big[0][0] * 1000).toFixed(0)} mm (${big[0][1]})` : ''}`);
  }
}
