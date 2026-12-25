// Every solid thing in a museum as a box, measured from the finished layout and not from the code that placed it: what
// check_clipping.mjs tests against each other and check_swarm.mjs against the Hatchlings.
//   things(L) -> [{ kind, room, x, z, u: [x, z] (along its hu), hu, hv (half its sides), y0, y1, id, r }]
import { G as W } from './make_level.mjs'
import { CAST } from '../animatronic/cast.js'
import { CAST_STUD as STUD } from '../animatronic/machine.js' // the cast's own: it stands larger than it is modelled
const box=(kind,room,x,z,u,hu,hv,y0,y1,id)=>({kind,room,x,z,u,hu,hv,y0,y1,id,r:Math.hypot(hu,hv)})
export const things=L=>{const o=[],X=[1,0]
 for(const p of L.examples)for(const [w,d,lo,hi] of W.PROPS[p.kind].parts)o.push(box('prop',p.room,p.x,p.z,X,(p.turned?d:w)/2,(p.turned?w:d)/2,p.y+lo,p.y+hi,p.kind))
 // the Hatchery's eggs: as far as each reaches fully open, leaning and shivering (Eggs.lua)
 for(const e of L.eggs||[])o.push(box('egg',e.room,e.x,e.z,X,e.reach,e.reach,e.y,e.y+e.high,'egg '+e.tile))
 for(const l of L.lights){const F=W.FIXTURES[l.kind],k=l.roof?'lamp':'standing lamp',id=l.kind+Math.round(l.x)+','+Math.round(l.z);for(const [s,y0,y1,,own=F.ring] of F.parts){const e=own?own[1]:0,h=s.length?[s[l.turned?1:0]/2,s[l.turned?0:1]/2]:[(s+e)*.92,(s+e)*.92];o.push(box(k,l.room,l.x,l.z,X,h[0],h[1],l.y+y0,l.y+y1,id))}
  if(l.roof)o.push(box('lamp',l.room,l.x,l.z,X,.1,.1,l.y,l.roof,id))}
 for(const s of L.spots){const id='spot '+s.on;if(s.up||s.flood)o.push(box('floor spot',s.room,s.x,s.z,X,.5,.5,s.y-.6,s.y+.4,id));else{o.push(box('spotlight',s.room,s.x,s.z,X,.5,.5,s.y-.9,s.y+.4,id));if(s.roof)o.push(box('spotlight',s.room,s.x,s.z,X,.1,.1,s.y,s.roof,id))}}
 for(const p of L.speakers){o.push(box('speaker',p.room,p.x,p.z,X,1.2,1.2,p.y-.54,p.y,p.name));if(p.roof>p.y+.1)o.push(box('speaker',p.room,p.x,p.z,X,.1,.1,p.y,p.roof,p.name))}
 for(const s of L.signs){o.push(box('sign',s.sides.map(d=>d.room).join('|'),s.x,s.z,s.u,s.wide/2,.15,s.y0,s.y1,'sign '+s.sides.map(d=>d.names[0])))}
 // locked doors (their leaves, the lock and the sheet over them), and the alcoves with keys, behind their walls
 for(const l of L.locks){for(const d of l.doors){const id='door '+l.room+d.opening;o.push(box('door',l.room,d.x,d.z,d.u,d.half,W.LEAF.thick/2+.08,d.y0+.05,d.y1,id),box('door',l.room,d.x,d.z,d.u,1.3,W.LEAF.lock,d.y0+2.7,d.y0+5.3,id));if(d.high-d.y1>.1)o.push(box('sheet',l.room,d.x,d.z,d.u,d.half,W.LEAF.sheet,d.y1,d.high,id))}
  const A=W.ALCOVE,k=l.key,b=.5+(A.deep+A.shell)/2;o.push(box('alcove',k.room,k.wall[0]-k.n[0]*b,k.wall[1]-k.n[1]*b,k.u,A.half+A.shell,(A.deep+A.shell)/2,k.low-A.shell,k.high+A.shell,'alcove '+l.name))}
 // a doorway, through its wall and the frames on both sides: only paintings keep out of it
 for(const {a,b,axis,line,s0,s1} of L.openings){const x=axis==='x',m=(s0+s1)/2*L.tile,l=line*L.tile,h=[...L.walls.edges.values()].find(e=>e.door&&e.axis===axis&&(x?e.j===line&&e.i>=s0&&e.i<s1:e.i===line&&e.j>=s0&&e.j<s1))?.door.height;if(h!=null)o.push(box('doorway',a+'|'+b,x?m:l,x?l:m,x?[1,0]:[0,1],Math.abs(s1-s0)/2*L.tile+.3,1.3,-99,h,'doorway '+a+'|'+b))}
 for(const c of L.crafts){const C=Math.cos(c.yaw),S=Math.sin(c.yaw);for(const [a,b,w,d,lo,hi] of W.CRAFTS[c.kind])o.push(box('craft',c.room,c.x+a*C-b*S,c.z+a*S+b*C,[C,S],w/2,d/2,c.y+lo,c.y+hi,c.kind+Math.round(c.x)));for(const [x,z,y0,y1] of c.wires)o.push(box('craft',c.room,x,z,X,.06,.06,y0,y1,c.kind+Math.round(c.x)))}
 for(const p of L.hung){const m=(p.a0+p.a1)/2;o.push(box('painting',p.room,p.o[0]+p.u[0]*m+p.n[0]*.3,p.o[1]+p.u[1]*m+p.n[1]*.3,p.u,(p.a1-p.a0)/2,.3,p.y0,p.y1,p.art.title))}
 for(const g of L.glass)if(g.type==='WindowGlass')o.push(box('window',g.room,g.at[0],g.at[2],[-g.out[2],g.out[0]],g.size[0]/2,.6,g.at[1]-g.size[1]/2,g.at[1]+g.size[1]/2,g.name))
 for(const t of L.trim){if(!t.by)continue;const P=[...t.base,...t.base.map(v=>v.map((x,c)=>x+t.by[c]))];let e=[1,0],big=0;for(let i=0;i<P.length;i++)for(let j=0;j<i;j++){const v=[P[i][0]-P[j][0],P[i][2]-P[j][2]],n=Math.hypot(...v);if(n>big){big=n;e=[v[0]/n,v[1]/n]}}
  // tightest box along one of its own edges
  let best;for(let i=0;i<t.base.length;i++){const q=t.base[(i+1)%t.base.length],v=[q[0]-t.base[i][0],q[2]-t.base[i][2]],n=Math.hypot(...v);const u=n>.01?[v[0]/n,v[1]/n]:e,A=P.map(p=>p[0]*u[0]+p[2]*u[1]),B=P.map(p=>-p[0]*u[1]+p[2]*u[0]),a0=Math.min(...A),a1=Math.max(...A),b0=Math.min(...B),b1=Math.max(...B),ar=(a1-a0)*(b1-b0);if(!best||ar<best.ar)best={ar,u,a0,a1,b0,b1}}
  const {u,a0,a1,b0,b1}=best,a=(a0+a1)/2,b=(b0+b1)/2,Y=P.map(p=>p[1]);if(t.part==='handrail'&&Math.max(...Y)-Math.min(...Y)>1)continue
  o.push(box('trim:'+t.part,t.room,a*u[0]-b*u[1],a*u[1]+b*u[0],u,(a1-a0)/2,(b1-b0)/2,Math.min(...Y),Math.max(...Y),t.part))}
 // the Theater's cast on its stage: each figure where the generator stands it (Museum/Cast.lua), as far as it reaches through the tapes it plays there (its REACH)
 for(const c of L.cast||[]){const {id,REACH}=CAST.find(F=>F.id===c.figure.toLowerCase()),m=(REACH.front-REACH.back)/2/STUD;o.push(box('mascot',c.room,c.x+c.fx*m,c.z+c.fz*m,[-c.fz,c.fx],REACH.side/STUD,(REACH.front+REACH.back)/2/STUD,c.y,c.y+REACH.high/STUD,'mascot '+id))}
 for(const f of W.wallRuns(L)){const m=[(f.a[0]+f.b[0])/2,(f.a[1]+f.b[1])/2],lo=f.door?(f.door.top??f.door.y1??f.door.high??null):f.floor;if(f.door&&lo===null)continue;o.push(box('wall',f.room,m[0],m[1],f.u,f.long/2,.45,typeof lo==='number'?lo:f.floor,f.top,'wall'))}
 return o}
