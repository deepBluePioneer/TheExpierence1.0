// Does anything in the level clip through anything else, or flicker? Run it after adding or moving anything:
//   node check_clipping.mjs                 the level open in the viewer (draft.lua)
//   node check_clipping.mjs a.lua b.lua     other drafts
//   node check_clipping.mjs 1-20 15         new museums: their seeds, and how many rooms
// Every solid thing is a box, tested against all the others, the walls and the roof. Not tested: trim against
// trim, which joins on purpose, sloping handrails, and overlaps under EPS studs.
// A new kind of thing needs a line in things().
// Then the flicker (z-fighting): what scene.js draws is searched for faces of different colours that look the same way
// in the same plane and overlap where they can be seen. Nothing needs adding for that.
// And the rain (Rain.lua): none of it may fall through a roof.
// And door frames at a round post: they start in the middle of the wall, or there is a gap behind them to look through.
import fs from 'node:fs'
import { G as W, artList, museum } from './make_level.mjs'
const EPS = 0.12
const box=(kind,room,x,z,u,hu,hv,y0,y1,id)=>({kind,room,x,z,u,hu,hv,y0,y1,id,r:Math.hypot(hu,hv)})
const deep=(a,b)=>{let m=Math.min(a.y1,b.y1)-Math.max(a.y0,b.y0);if(m<=EPS)return 0;const dx=b.x-a.x,dz=b.z-a.z;if(Math.hypot(dx,dz)>a.r+b.r)return 0
 for(const ax of [a.u,[-a.u[1],a.u[0]],b.u,[-b.u[1],b.u[0]]]){const h=o=>o.hu*Math.abs(o.u[0]*ax[0]+o.u[1]*ax[1])+o.hv*Math.abs(-o.u[1]*ax[0]+o.u[0]*ax[1]);const p=h(a)+h(b)-Math.abs(dx*ax[0]+dz*ax[1]);if(p<=EPS)return 0;m=Math.min(m,p)}return m}
const things=L=>{const o=[],X=[1,0]
 for(const p of L.examples)for(const [w,d,lo,hi] of W.PROPS[p.kind].parts)o.push(box('prop',p.room,p.x,p.z,X,(p.turned?d:w)/2,(p.turned?w:d)/2,p.y+lo,p.y+hi,p.kind))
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
 for(const f of W.wallRuns(L)){const m=[(f.a[0]+f.b[0])/2,(f.a[1]+f.b[1])/2],lo=f.door?(f.door.top??f.door.y1??f.door.high??null):f.floor;if(f.door&&lo===null)continue;o.push(box('wall',f.room,m[0],m[1],f.u,f.long/2,.45,typeof lo==='number'?lo:f.floor,f.top,'wall'))}
 return o}
const wallish=k=>/^trim|painting|window|wall/.test(k)
// A locked door fills an opening of the wall it is in, and the sheet over it runs through the middle of the sign's board.
const pair=(a,b,p,q)=>a.kind===p&&q.test(b.kind)||b.kind===p&&q.test(a.kind)
const skip=(a,b)=>pair(a,b,'door',/^(wall|sheet)$/)||pair(a,b,'sheet',/^(wall|sign)$/)||[a,b].some(o=>o.kind==='doorway')&&![a,b].some(o=>o.kind==='painting')||a.id===b.id&&a.kind===b.kind||a.kind==='wall'&&(wallish(b.kind)||b.kind==='sign')||b.kind==='wall'&&(wallish(a.kind)||a.kind==='sign')||/^trim/.test(a.kind)&&/^trim/.test(b.kind)||/window/.test(a.kind+b.kind)&&/trim:(window|curtain)/.test(a.kind+b.kind)||a.kind==='sign'&&b.kind==='trim:door'||b.kind==='sign'&&a.kind==='trim:door'

const clips = L => {
  const sum = {}
  const o=things(L),cells=new Map();o.forEach((a,i)=>{for(let x=Math.floor((a.x-a.r)/16);x<=(a.x+a.r)/16;x++)for(let z=Math.floor((a.z-a.r)/16);z<=(a.z+a.r)/16;z++){const k=x+','+z;(cells.get(k)||cells.set(k,[]).get(k)).push(i)}})
 const seen=new Set();for(const c of cells.values())for(let i=0;i<c.length;i++)for(let j=0;j<i;j++){const [p,q]=c[i]<c[j]?[c[i],c[j]]:[c[j],c[i]],k=p*1e5+q;if(seen.has(k))continue;seen.add(k);const a=o[p],b=o[q];if(skip(a,b))continue;const d=deep(a,b);if(!d)continue
  const key=[a.kind,b.kind].sort().join(' x ');const s=sum[key]=sum[key]||{n:0,most:0,eg:''};s.n++;if(d>s.most){s.most=d;s.eg=[a.room,a.id,'/',b.room,b.id,'at',a.x.toFixed(0),b.y0.toFixed(1),a.z.toFixed(0)].join(' ')}}
 // through the roof
 for(const a of o){if(!/lamp|speaker|spotlight|craft|prop/.test(a.kind)||a.hu<.2)continue;const r=L.roofs.find(r=>r.space.name===a.room);if(!r)continue;for(const [u,v] of [[1,1],[1,-1],[-1,1],[-1,-1]]){const x=a.x+u*a.hu*a.u[0]-v*a.hv*a.u[1],z=a.z+u*a.hu*a.u[1]+v*a.hv*a.u[0],y=W.undersideAt?.(r,x,z);if(y!==undefined&&a.y1>y+EPS){const s=sum[a.kind+' x roof']=sum[a.kind+' x roof']||{n:0,most:0,eg:''};s.n++;if(a.y1-y>s.most){s.most=a.y1-y;s.eg=a.room+' '+a.id}break}}}

  return sum
}

// Rain that would fall indoors: a drop goes through everything until its fall is over.
const wet = L => {
  const cells = new Map(), key = (x, z) => `${Math.floor(x / 8)},${Math.floor(z / 8)}`
  for (const { points } of L.roofs.flatMap(r => r.pieces)) {
    const [xs, zs] = [0, 2].map(c => points.map(p => p[c])), piece = { points, low: Math.min(...points.map(p => p[1])) }
    for (let x = Math.floor(Math.min(...xs) / 8); x <= Math.max(...xs) / 8; x++) for (let z = Math.floor(Math.min(...zs) / 8); z <= Math.max(...zs) / 8; z++) cells.set(`${x},${z}`, [...cells.get(`${x},${z}`) || [], piece])
  }
  const over = (x, z) => Math.max(-Infinity, ...(cells.get(key(x, z)) || []).filter(({ points }) => {
    let within = false
    points.forEach((p, k) => { const q = points.at(k - 1); if (p[2] > z !== q[2] > z && x < (q[0] - p[0]) * (z - p[2]) / (q[2] - p[2]) + p[0]) within = !within })
    return within
  }).map(p => p.low))
  const found = [], glass = L.glass.filter(g => g.tag)
  for (const { name, rain: r } of glass) {
    if (!r) continue
    let drops = 0
    for (let a = 0; a <= 8; a++) for (let b = 0; b <= 8; b++) {
      const s = (a / 8 - 0.5) * r.wide, t = (b / 8 - 0.5) * r.deep
      if (over(r.x + s * r.u[0] - t * r.u[1], r.z + s * r.u[1] + t * r.u[0]) > (r.fall ? r.y - r.fall - 1.3 : -Infinity)) drops++
    }
    if (drops) found.push(`${name}: ${Math.round(drops / 0.81)}% of its rain`)
  }
  return { found, dry: glass.filter(g => !g.rain).length, of: glass.length }
}

// scene.js without a screen -> a function: the corners it draws for a level (9 numbers each), and where each kind of thing ends.
const drawing = async () => {
  const dir = new URL('.', import.meta.url)
  const element = () => ({ replaceChildren() { }, appendChild() { }, addEventListener() { }, querySelector: element, style: {}, clientWidth: 9, clientHeight: 9 })
  Object.assign(globalThis, { document: { createElement: element }, addEventListener() { }, ResizeObserver: class { observe() { } }, requestAnimationFrame() { }, devicePixelRatio: 1 })
  let scene = fs.readFileSync(new URL('scene.js', dir), 'utf8')
  const swap = (from, to) => {
    if (!scene.includes(from)) throw Error(`check_clipping.mjs: scene.js no longer has "${from}"`)
    scene = scene.replaceAll(from, to)
  }
  swap("'/vendor/three/three.module.js'", `'${new URL('vendor/three/three.module.js', dir)}'`)
  for (const name of ['looks', 'hunt_words']) swap(`'/${name}.mjs'`, `'${new URL(`${name}.mjs`, dir)}'`)
  swap('new THREE.WebGLRenderer({ canvas, antialias: true })', '{ capabilities: { getMaxAnisotropy: () => 1 } }')
  swap('function dress() {', 'function dress() { return true') // no images: every texture's own colour is white
  swap('means.get(name)', '[1, 1, 1]')
  swap('function letter() {', 'function letter() { return')
  swap('function layerOf(id) {', 'function layerOf(id) { return 0')
  swap('const buffer = new THREE.InterleavedBuffer(', 'globalThis.drawn = { out, parts }\n    const buffer = new THREE.InterleavedBuffer(')
  const { createScene } = await import('data:text/javascript;base64,' + Buffer.from(scene).toString('base64'))
  const view = createScene(element(), () => { }, W)
  return L => { view.update(L, L.spaces.length + L.openings.length + 3, null); return globalThis.drawn }
}
const SAME = 0.008, LEAST = 0.02 // studs apart that count as one plane; square studs that show
const flickers = (L, { out, parts: [casts, matte, solid, lines, roof, glass, bars, panes] }) => {
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2], less = (a, b) => a.map((v, c) => v - b[c])
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
  const planes = new Map(), T = L.tile
  for (const [from, to, what] of [[0, casts, 'thing'], [casts, matte, 'fixture'], [matte, solid, 'glowing thing'], [lines, roof, 'roof'], [roof, glass, 'roof glass'], [bars, panes, 'window']]) {
    for (let k = from; k + 2 < to; k += 3) {
      const p = [0, 1, 2].map(n => [...out.subarray((k + n) * 9, (k + n) * 9 + 3)]), n = cross(less(p[1], p[0]), less(p[2], p[0])), long = Math.hypot(...n)
      if (long < 0.002) continue
      const face = { p, n: n.map(v => v / long), what, color: [3, 4, 5, 8].map(c => out[k * 9 + c].toFixed(3)).join(), low: [0, 1, 2].map(c => Math.min(p[0][c], p[1][c], p[2][c])), high: [0, 1, 2].map(c => Math.max(p[0][c], p[1][c], p[2][c])) }
      face.d = dot(face.n, p[0])
      const at = Math.floor(face.d / 0.03)
      for (const near of [at, at + 1]) {
        const key = face.n.map(v => Math.round(v * 40)).join() + ',' + near
        if (!planes.has(key)) planes.set(key, [])
        planes.get(key).push(face)
      }
    }
  }
  // Inside a wall or post, or under a floor, nobody sees it.
  const walls = new Map()
  const wall = (a, b, y0, y1, holes = []) => {
    if (holes.length) { // only what is under and over its windows
      wall(a, b, y0, Math.min(...holes.map(h => h.low)))
      return wall(a, b, Math.max(...holes.map(h => h.high)), y1)
    }
    const many = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 4), keys = new Set()
    for (let k = 0; k <= many; k++) for (const u of [-1, 1]) for (const v of [-1, 1]) keys.add(`${Math.floor((a[0] + (b[0] - a[0]) * k / many + u) / 8)},${Math.floor((a[1] + (b[1] - a[1]) * k / many + v) / 8)}`)
    for (const key of keys) walls.set(key, [...walls.get(key) || [], { a, b, y0, y1 }])
  }
  for (const e of L.walls.edges.values()) wall([e.i * T, e.j * T], e.axis === 'x' ? [e.i * T + T, e.j * T] : [e.i * T, e.j * T + T], e.door ? e.door.height : e.base, e.top, e.hole || e.alcove ? [e.hole || e.alcove] : [])
  for (const e of L.walls.slants) wall(e.a.map(v => v * T), e.b.map(v => v * T), e.base, e.top, e.holes)
  const hidden = ([x, y, z], down) => {
    const [i, j] = [Math.floor(x / T), Math.floor(z / T)], room = L.walls.owner.get(`${i},${j}`), floor = L.floors.get(room)?.find(t => t.i === i && t.j === j)?.y
    if (down && (floor == null || y <= floor + 0.05)) return true
    return (walls.get(`${Math.floor(x / 8)},${Math.floor(z / 8)}`) || []).some(({ a, b, y0, y1 }) => {
      if (y < y0 || y > y1 + 0.05) return false
      const [dx, dz] = [b[0] - a[0], b[1] - a[1]], t = Math.max(0, Math.min(1, ((x - a[0]) * dx + (z - a[1]) * dz) / (dx * dx + dz * dz)))
      return Math.abs(x - a[0] - dx * t) <= 0.5 && Math.abs(z - a[1] - dz * t) <= 0.5
    })
  }
  // The part of one triangle that is in another, on their plane.
  const shared = (P, Q) => {
    let left = P
    for (let k = 0; k < 3 && left.length; k++) {
      const a = Q[k], b = Q[(k + 1) % 3], side = p => (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
      left = left.flatMap((p, n) => {
        const q = left[(n + 1) % left.length], [s, t] = [side(p), side(q)]
        return [...(s >= 0 ? [p] : []), ...(s * t < 0 ? [p.map((v, c) => v + (q[c] - v) * s / (s - t))] : [])]
      })
    }
    return left
  }
  const sum = {}, seen = new Set()
  for (const list of planes.values()) {
    const wide = c => list.reduce((m, f) => Math.max(m, f.high[c]), -1e9) - list.reduce((m, f) => Math.min(m, f.low[c]), 1e9), c = wide(0) > wide(2) ? 0 : 2
    list.sort((a, b) => a.low[c] - b.low[c])
    list.forEach((a, n) => {
      for (let m = n + 1; m < list.length && list[m].low[c] < a.high[c]; m++) {
        const b = list[m]
        if (a.color === b.color || [0, 1, 2].some(k => b.low[k] > a.high[k] + SAME || a.low[k] > b.high[k] + SAME) || dot(a.n, b.n) < 0.9999 || b.p.some(p => Math.abs(dot(p, a.n) - a.d) > SAME)) continue
        const e = less(a.p[1], a.p[0]), u = e.map(v => v / Math.hypot(...e)), w = cross(a.n, u), flat = p => [dot(p, u), dot(p, w)], both = shared(a.p.map(flat), b.p.map(flat))
        const area = Math.abs(both.reduce((s, p, k) => { const q = both[(k + 1) % both.length]; return s + p[0] * q[1] - p[1] * q[0] }, 0)) / 2
        const spread = k => Math.max(...both.map(p => p[k])) - Math.min(...both.map(p => p[k]))
        if (area < LEAST || area < 0.012 * Math.hypot(spread(0), spread(1))) continue // too small, or a sliver
        const [s, t] = [0, 1].map(k => both.reduce((v, p) => v + p[k], 0) / both.length), at = [0, 1, 2].map(k => u[k] * s + w[k] * t + a.n[k] * a.d), key = at.map(v => v.toFixed(2)).join()
        if (seen.has(key) || hidden(at.map((v, k) => v + a.n[k] * 0.02), a.n[1] < -0.5)) continue
        seen.add(key)
        const pair = [a.what, b.what].sort().join(' x ') + (a.n[1] > 0.5 ? ', from above' : a.n[1] < -0.5 ? ', from below' : ', from the side'), found = sum[pair] = sum[pair] || { n: 0, most: 0 }
        found.n++
        if (area > found.most) Object.assign(found, { most: area, eg: `${L.walls.owner.get(`${Math.floor(at[0] / T)},${Math.floor(at[2] / T)}`)} at ${at.map(v => v.toFixed(1)).join(' ')}, colours ${a.color} and ${b.color}` })
      }
    })
  }
  return sum
}

function gaps(L) {
  const T = L.tile, found = [], frames = L.trim.filter(t => t.part === 'door' && t.by && !t.by[1] && Math.max(...t.base.map(p => p[1])) - Math.min(...t.base.map(p => p[1])) > 5)
  for (const { axis, line, s0, s1 } of L.openings) for (const [end, into] of [[s0, 0.5], [s1, -0.5]]) {
    const x = axis === 'x'
    if (!L.walls.posts.get(x ? `${end},${line}` : `${line},${end}`)?.round) continue
    for (const { room, base } of frames) {
      const along = base.map(p => p[x ? 0 : 2]), off = Math.abs(base[0][x ? 2 : 0] - line * T)
      if (off < 1 && along.some(v => Math.abs(v - end * T - into) < 0.01) && base.every(p => Math.abs(p[x ? 2 : 0] - base[0][x ? 2 : 0]) < 0.01) && off > 0.01) found.push(`a door frame stands ${off.toFixed(2)} studs off its round post: ${room} at ${base[0].map(v => v.toFixed(1)).join(' ')}`)
    }
  }
  return found
}

const draw = await drawing(), art = await artList(), [first, rooms = 15] = process.argv.slice(2), [from, to = from] = (first?.match(/^\d+(-\d+)?$/) ? first.split('-') : []).map(Number)
const levels = from ? Array.from({ length: to - from + 1 }, (_, k) => [`seed ${from + k}, ${rooms} rooms`, from + k, +rooms]) : first ? process.argv.slice(2).map(f => [f, f]) : [['the open level', new URL('draft.lua', import.meta.url)]]
for (const [name, ...which] of levels) {
  const L = museum(...which, ...which.length < 2 ? [undefined] : [], art), found = Object.entries(clips(L)), flicker = Object.entries(flickers(L, draw(L))), rain = wet(L), gap = gaps(L)
  console.log(`${name}: ${found.length ? 'CLIPPING' : 'nothing clips'}, ${flicker.length ? 'FLICKERING' : 'nothing flickers'}, ${rain.found.length ? 'RAIN INDOORS' : 'no rain indoors'} (${rain.of - rain.dry} of ${rain.of} panes have rain)`)
  for (const line of [...rain.found, ...gap]) console.log(`  ${line}`)
  for (const [pair, { n, most, eg }] of found) console.log(`  ${pair}: ${n}, up to ${most.toFixed(2)} studs. ${eg}`)
  for (const [pair, { n, most, eg }] of flicker) console.log(`  ${pair}: ${n}, up to ${most.toFixed(2)} square studs. ${eg}`)
  if (found.length || flicker.length || rain.found.length || gap.length) process.exitCode = 1
}
