// What the hunting monster is doing and why, in words: for the 3D views and the night simulator.
//   doing(monster.hunt())   it speaks to "you", the one who plays
export const spaced = name => name.replace(/([a-z])([A-Z])/g, '$1 $2').replace(' Of ', ' of ').replace(/^Arms Armour$/, 'Arms & Armour') // as RoomName.lua
const CHASES = { Circle: ', going round to in front of you', Pass: ', running past you to get in front', Around: ', taking another way to get ahead of you', Wait: ', waiting ahead of you', Pause: ', stopped, letting you run', Rush: ', rushing', Ease: ', easing off', Freeze: ', stopped dead', Dart: ', darting aside', Climb: ', over the walls', Fake: ', faking a grab', Warn: ', rearing to grab', Coil: ', grabbing', Reach: ', grabbing', Volley: ', grabbing', Miss: ', missed' }
const KINDS = { Walk: 'goes there', Look: 'looks', Feel: 'feels with an arm' }

const HAULS = { Brace: 'stopping to grapple the walls', Shoot: 'grappling the walls ahead', Pull: 'hauling itself along the walls' }
const CEILING = { Brace: 'stopping under the ceiling', Shoot: 'grappling the ceiling', Up: 'hauling itself up to the ceiling', Aloft: 'on the ceiling', Down: 'dropping', Land: 'landing' }
export function doing(h) { const more = h.dangling ? 'on the ceiling, its limbs hanging down for someone to walk into' : CEILING[h.ceiling] || HAULS[h.haul]; return job(h) + (more ? `, ${more}` : '') }
function job(h) {
  const s = h.stalk, round = { Noise: 'a noise', Lost: 'where it lost them', Hint: "the director's hint" }
  if (h.job === 'Stalk' && s) return `Searching round ${round[s.cause]}${s.pass ? `, pass ${s.pass} within ${s.radius} studs` : ''}${s.spot ? ` (${h.tip ? 'feeling' : KINDS[s.spot.kind]})` : ''}`
  if (h.job === 'Stalk') return 'Searching'
  if (h.job === 'Terror') return `Terror: ${{ Sneak: { Haunt: 'sneaking to the next room', Lurk: 'sneaking to under a ceiling in the next room', Follow: 'sneaking to under a ceiling in the next room', Dart: 'sneaking to beside a doorway', Feel: 'sneaking to beside a doorway' }[h.terror?.kind] || 'sneaking to where it can be seen', Rise: 'hauling itself up to the ceiling', Crawl: 'crawling along the ceiling', Lurk: 'waiting on the ceiling for someone to come in', Spring: 'someone came in under it', Poise: h.terror?.kind === 'Dart' ? 'waiting beside a doorway until you look' : 'waiting beside a doorway, its limb ready', Dart: 'darting across a doorway', Feel: 'feeling round the door frame with a limb', Trail: 'following you along the ceiling', Still: 'stopped dead on the ceiling: you turned round', Strike: 'dropping on them', Haunt: 'pacing in the next room to make the lights flicker', Show: 'standing in plain sight, staring at you', Scurry: 'spotted, so it scurries away' }[h.doing] || 'looking for a spot'}`
  if (h.job === 'Away') return h.arrived ? h.ambush ? 'Lying in ambush' : h.dangling ? 'Away, waiting' : 'Away, prowling' : h.ambush ? 'Going to lie in ambush' : 'Going away'
  return { Flank: `Chasing${CHASES[h.doing] || ''}`, Chase: `${h.lost ? 'Chasing, to where it last saw them' : 'Chasing: it sees them'}${CHASES[h.snatch === 'None' ? h.doing : h.faking ? 'Fake' : h.snatch] || ''}`, Grab: h.snatch === 'Rip' ? 'Tearing' : 'Holding them, closing in', Gather: 'Pulling its arm in', CheckHiding: 'Checking a cabinet', Sweep: 'Patrolling' }[h.job] || spaced(h.job)
}
