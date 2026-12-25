// The cast of the museum Theater's stage: three pneumatic show figures on one machine (machine.js) and one kit
// (rig.js). Each is {id, name, kin: its machine, build(THREE, {flat}), REACH, DAMAGE, PARTS, place, cam, star}.
// The teardown page shows one at a time (figure.js); the level viewer stands all of them on the stage.
import {FIGURE as dodo} from './dodo.js';
import {FIGURE as maestro} from './maestro.js';
import {FIGURE as owl} from './owl.js';

export const CAST = [dodo, owl, maestro];
