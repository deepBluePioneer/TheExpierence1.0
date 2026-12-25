// The figure this page is showing: of the page's figures (page.js), the one named after # in the address (#owl,
// #maestro; #egg), or the first. The page's files read its machine and its model's facts from here, so the same
// console, stage and tour serve every figure.
import {PAGE} from './page.js';

const CAST = PAGE.cast;
if (!CAST) throw new Error('figure.js: the page has not said which figures it shows (page.js)');
const asked = (globalThis.location?.hash ?? '').slice(1);
export const FIG = CAST.find((f) => f.id === asked) ?? CAST[0];
export {CAST, PAGE};
export const {STUD, IN, SUPPLY, ATM, HEIGHT, LEG, HIP, CH, JOINTS, J, legsOf, CLIPS, CLIP_IDS, BEHAVIOURS, ATTACK_OF, STAGE_CLIPS, poseAt, REST, createPlayer, setBit, rowsOf, setRows, isEdited, toLuau} = FIG.kin;
export const {DAMAGE, REACH, PARTS} = FIG;
