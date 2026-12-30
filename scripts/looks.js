// The HUD's looks (docs/LOOKS.md): draws their textures and shows them put together as the game does it.
//   node scripts/looks.js draw <look> [name ...]   scripts/looks/<look>.js -> Shards/Media/Looks/<look>/*.tga (names: only the pictures that start so, faster)
//   node scripts/looks.js preview <look> <out.png> [windows]  the HUD, or panels, a window and the pad's buttons: the finished textures with the measures of Shards/Looks/<Look>.lua
//   node scripts/looks.js samples                 the small picture of each look the first setup shows -> Shards/Media/Looks/sample-<look>.tga
//   node scripts/looks.js check                    every look: files there, sizes, openings clear, all used
const fs = require('fs'), path = require('path'), os = require('os');
const { execFile } = require('child_process'), { pathToFileURL } = require('url');
const render = require('./render');
const ROOT = path.join(__dirname, '..'), LOOKS = path.join(ROOT, 'Shards/Looks'), MEDIA = path.join(ROOT, 'Shards/Media/Looks');

// the table a look registers: names, numbers, strings and tables only
function describe(file) {
  const src = fs.readFileSync(file, 'utf8').replace(/--.*$/gm, ''), m = /Register\("(\w+)",\s*/.exec(src);
  if (!m) throw Error(file + ': no ns.Look:Register');
  const tok = src.slice(m.index + m[0].length).match(/"[^"]*"|-?[\d.]+|\w+|[{}=,]/g); let i = 0;
  const value = () => {
    const t = tok[i++];
    if (t !== '{') return t[0] === '"' ? t.slice(1, -1) : t === 'true' ? true : isNaN(t) ? (() => { throw Error(`${file}: ${t} is not plain data`); })() : +t;
    const list = [], map = {};
    while (tok[i] !== '}') { if (tok[i + 1] === '=') { const k = tok[i]; i += 2; map[k] = value(); } else list.push(value()); if (tok[i] === ',') i++; }
    i++; return list.length ? list : map;
  };
  return { key: m[1], ...value() };
}
const looks = () => fs.readdirSync(LOOKS).filter(f => f.endsWith('.lua')).map(f => describe(path.join(LOOKS, f)));
const find = key => looks().find(l => l.key === key) || (() => { throw Error('No look ' + key); })();

function readTGA(file) {
  const b = fs.readFileSync(file), w = b.readUInt16LE(12), h = b.readUInt16LE(14), px = Buffer.alloc(w * h * 4), top = b[17] & 0x20;
  if (b[2] !== 2 || b[16] !== 32) throw Error(file + ': not an uncompressed 32-bit TGA');
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const s = 18 + b[0] + ((top ? y : h - 1 - y) * w + x) * 4, d = (y * w + x) * 4; px[d] = b[s + 2]; px[d + 1] = b[s + 1]; px[d + 2] = b[s]; px[d + 3] = b[s + 3]; }
  return { w, h, px };
}

function check() {
  let bad = 0; const no = t => { bad++; console.log('BAD ' + t); };
  for (const l of looks()) {
    const dir = path.join(MEDIA, l.key), used = new Set();
    const tex = name => { used.add(name + '.tga'); const f = path.join(dir, name + '.tga'); if (!fs.existsSync(f)) { no(`${l.key}: no ${name}.tga`); return null; }
      const t = readTGA(f); if ((t.w & (t.w - 1)) || (t.h & (t.h - 1))) no(`${l.key}/${name}: sides must be powers of two`); return t; };
    // the opening must be clear, or the art lies over the bars / the icon
    const clear = (t, name, [x0, y0, x1, y1], w) => { const k = t.w / w; let n = 0;
      for (let y = Math.ceil(y0 * k); y < Math.floor(y1 * k); y++) for (let x = Math.ceil(x0 * k); x < Math.floor(x1 * k); x++) if (t.px[(y * t.w + x) * 4 + 3]) n++;
      if (n) no(`${l.key}/${name}: ${n} pixels inside the opening`); };
    if (l.bar) tex(l.bar.fill);
    for (const [kind, f] of Object.entries(l.frames || {})) { let seam;
      const [w, h] = f.canvas;
      if (f.wear) tex(f.wear);
      for (const name of [...(f.files || [f.file]), f.ring, f.inner]) { if (!name) continue;
      const t = tex(name); if (!t) continue;
      if (t.w / w !== t.h / h) no(`${l.key}/${name}: canvas ${w}x${h} has not the shape of ${t.w}x${t.h}`);
      const end = f.corner || f.cap;
      if (end * 2 >= w || end <= f.opening[0] || (f.corner && (end * 2 >= h || end <= f.opening[1]))) no(`${l.key}/${kind}: cap must lie between the opening's side and the middle`);
      if (name !== f.inner) clear(t, name, f.opening, w);
      // the middle is stretched: its columns must all be alike
      const k = t.w / w, a = end * k, b = (w - end) * k - 1; let far = 0;
      for (let y = 0; y < t.h; y++) for (let x = a; x <= b; x++) for (let c = 0; c < 4; c++) if (t.px[(y * t.w + x) * 4 + 3] > 8) far = Math.max(far, Math.abs(t.px[(y * t.w + x) * 4 + c] - t.px[(y * t.w + a) * 4 + c]));
      // any left end meets any right end: the middles of all the files must be the same
      if (f.files && f.files.includes(name)) { const col = Array.from({ length: t.h }, (_, y) => [...t.px.subarray((y * t.w + a) * 4, (y * t.w + a) * 4 + 4)]).flat(); seam = seam || col; if (col.some((v, i) => (col[i | 3] > 20 || seam[i | 3] > 20) && Math.abs(v - seam[i]) > 12)) no(`${l.key}/${name}: its middle is not the one of ${f.files[0]}`); }
      if (far > 12) no(`${l.key}/${name}: the middle (stretched) changes along its length, by ${far}`);
      if (f.corner) { let down = 0; const v = end * k, e = (h - end) * k - 1;
        for (let x = 0; x < t.w; x++) for (let y = v; y <= e; y++) for (let c = 0; c < 4; c++) if (t.px[(y * t.w + x) * 4 + 3] > 8) down = Math.max(down, Math.abs(t.px[(y * t.w + x) * 4 + c] - t.px[(v * t.w + x) * 4 + c]));
        if (down > 12) no(`${l.key}/${name}: the sides (stretched) change along their length, by ${down}`); }
      }
    }
    for (const n of [l.ground, l.sheet && l.sheet.file, l.sheet && l.sheet.edge, l.sheet && l.sheet.dots]) if (n) tex(n);
    if (l.button) for (const n of l.button.rims.flat()) { const t = tex(n), m = (l.button.canvas - l.button.size) / 2 + l.button.inset; if (t) clear(t, n, [m, m, l.button.canvas - m, l.button.canvas - m], l.button.canvas); }
    if (l.button && l.button.shade) tex(l.button.shade);
    if (fs.existsSync(dir)) for (const f of fs.readdirSync(dir)) if (!used.has(f)) no(`${l.key}/${f}: not used`);
    if (!fs.readFileSync(path.join(ROOT, 'Shards/Shards.toc'), 'utf8').toLowerCase().includes(`looks\\${l.key}.lua`)) no(`${l.key}: not in Shards.toc`);
  }
  for (const k of ['simple', ...looks().map(l => l.key)]) if (!fs.existsSync(path.join(MEDIA, `sample-${k}.tga`))) no(`${k}: no sample-${k}.tga (looks.js samples)`);
  console.log(bad ? `${bad} wrong` : `ok: ${looks().length} look(s)`);
  if (bad) process.exitCode = 1;
}

async function draw(key, only) {
  const art = require('./looks/' + key), dir = path.join(MEDIA, key), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'shards-look-'));
  fs.mkdirSync(dir, { recursive: true });
  try { // each picture in a process of its own: they are drawn at the same time
    await Promise.all(Object.entries(art).filter(([name]) => !only.length || only.some(o => name.startsWith(o))).map(([name, a]) => new Promise((ok, fail) => {
      const src = path.join(tmp, name + '.svg'), png = path.join(tmp, name + '.png');
      fs.writeFileSync(src, a.svg);
      execFile(process.execPath, [path.join(__dirname, 'render.js'), src, png, a.w, a.h], e => { if (e) return fail(e); render.tga(png, path.join(dir, name + '.tga')); console.log(`${key}/${name}.tga ${a.w}x${a.h}`); ok(); });
    })));
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

const font = name => pathToFileURL(path.join(ROOT, 'Shards/Media/Fonts', name)).href;
function preview(key, out, windows) {
  const sample = windows === 'sample', plain = key === 'simple';
  const l = plain ? { bar: {} } : find(key), files = {}, W = sample ? 1024 : windows ? 1050 : 1240, H = sample ? 256 : windows ? 1090 : 1510;
  if (!plain) for (const f of fs.readdirSync(path.join(MEDIA, key))) { const t = readTGA(path.join(MEDIA, key, f)); files[f.slice(0, -4)] = { w: t.w, h: t.h, px: t.px.toString('base64') }; }
  const shot = pathToFileURL(path.join(ROOT, 'store/shots/04-desktop-quiet.jpg')).href;
  render.page(`<!doctype html><meta charset=utf-8><style>@font-face{font-family:ui;src:url(${font('Inter-SemiBold.ttf')})}@font-face{font-family:heading;src:url(${font('AlegreyaSans-Shards.ttf')})}*{margin:0}body{overflow:hidden}canvas{position:absolute;left:0;top:0}img{position:absolute;left:-1300px;top:-120px}</style>${sample ? '' : `<img src="${shot}">`}<canvas id=c width=${W} height=${H}></canvas><script>
const L=${JSON.stringify(l)},F=${JSON.stringify(files)},T={},g=c.getContext('2d');g.imageSmoothingQuality='high';
for(const n in F){const f=F[n],t=document.createElement('canvas');t.width=f.w;t.height=f.h;t.getContext('2d').putImageData(new ImageData(Uint8ClampedArray.from(atob(f.px),q=>q.charCodeAt(0)),f.w,f.h),0,0);T[n]=t}
const rgb=c=>'rgba('+c.slice(0,3).map(v=>Math.round(v*255)).join()+','+(c[3]??1)+')';
// as Look:Bar: the fill cut by the value, the tint multiplied
function bar(x,y,w,h,v,col){g.fillStyle=rgb(L.bar.track);g.fillRect(x,y,w,h);if(!v)return;const t=document.createElement('canvas');t.width=Math.ceil(w*v*2);t.height=h*2;const q=t.getContext('2d'),s=T[L.bar.fill];
 q.drawImage(s,0,0,s.width*v,s.height,0,0,t.width,t.height);q.globalCompositeOperation='multiply';q.fillStyle=rgb(col);q.fillRect(0,0,t.width,t.height);g.drawImage(t,x,y,w*v,h);
 const d=g.createLinearGradient(0,y,0,y+h);d.addColorStop(0,'rgba(0,0,0,'+L.bar.shade+')');d.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=d;g.fillRect(x,y,w,h);if(v<1){g.fillStyle=rgb(L.bar.edge);g.fillRect(x+w*v,y,1,h)}}
// as Look:Frame / Fit
const made={};
// as dealer() in Core/Look.lua
const dealer=(count,seed)=>{const past=[];return()=>{const n=past.length;let v;do{seed=seed*16807%2147483647;v=Math.floor(seed/2147483647*count)+1}while(count>3&&(v===past[n-1]||v===past[n-2]||v===past[n-12]));past.push(v);return v}};
const deal=(kind,s)=>{const c=s.files.length,q=1000+37*kind.length+s.canvas[1];return made[kind]=made[kind]||{left:dealer(c,q),right:dealer(c,q*3),wear:dealer(16,q*5)}};
function frame(kind,x,y,w,h,mirror){const s=L.frames[kind],o=s.opening,k=h/(o[3]-o[1]),d=s.file?null:deal(kind,s),t=T[s.file||s.files[d.left()-1]],t2=s.file?t:T[s.files[d.right()-1]],p=t.width/s.canvas[0];let l=o[0]*k,r=(s.canvas[0]-o[2])*k;g.save();if(mirror){g.translate(2*x+w,0);g.scale(-1,1)}
 const X=x-l,Y=y-o[1]*k,HH=s.canvas[1]*k,C=s.cap*k,WW=w+l+r;g.drawImage(t,0,0,s.cap*p,t.height,X,Y,C,HH);g.drawImage(t,s.cap*p,0,(s.canvas[0]-2*s.cap)*p,t.height,X+C,Y,WW-2*C,HH);g.drawImage(t2,(s.canvas[0]-s.cap)*p,0,s.cap*p,t.height,X+WW-C,Y,C,HH);g.restore();if(s.wear&&!s.file)for(let i=1;i<3;i++){const W=T[s.wear],v=d.wear()-1,from=(v>>1)/8,th=Math.max(1,(s.rim-1)*k);g.save();g.translate(x+w/2,i<2?y-k-th/2:y+h+k+th/2);g.scale(v%2?-1:1,i<2?1:-1);if(i>1)g.globalAlpha=.35;g.drawImage(W,from*W.width,0,W.width/8,W.height,-(w/2-11*k),-th/2,w-22*k,th);g.restore()}}
const RING={focus:[1,1,1,.9],danger:[.88,.33,.24,1],dispel:[.44,.69,.31,1],threat:[.91,.54,.24,1]};
const tinted=(n,c)=>{const s=T[n],t=document.createElement('canvas');t.width=s.width;t.height=s.height;const q=t.getContext('2d');q.drawImage(s,0,0);q.globalCompositeOperation='source-in';q.fillStyle=rgb(c);q.fillRect(0,0,t.width,t.height);return t};
function ring(kind,x,y,w,h,mirror,c,which){const s=L.frames[kind],n=s[which||'ring'];if(!n)return;const file=s.file;T['@']=tinted(n,c);s.file='@';g.save();g.globalAlpha=c[3];(s.corner?nine:frame)(kind,x,y,w,h,mirror);g.restore();if(file)s.file=file;else delete s.file}
function nine(kind,x,y,w,h){const s=L.frames[kind],t=T[s.file],o=s.opening,p=t.width/s.canvas[0],c=s.corner,W=s.canvas[0],H=s.canvas[1],X=[x-o[0],x-o[0]+c,x+w+W-o[2]-c,x+w+W-o[2]],Y=[y-o[1],y-o[1]+c,y+h+H-o[3]-c,y+h+H-o[3]],U=[0,c,W-c,W],V=[0,c,H-c,H];
 for(let i=0;i<3;i++)for(let j=0;j<3;j++)if(i!==1||j!==1)g.drawImage(t,U[i]*p,V[j]*p,(U[i+1]-U[i])*p,(V[j+1]-V[j])*p,X[i],Y[j],X[i+1]-X[i],Y[j+1]-Y[j])}
function tile(x,y,w,h1,h2,a,c,name,r,threat){if(!L.frames.tile)return;const t=L.bar.healthTint,h=h2?h1+2+h2:h1;nine('tile',x,y,w,h);bar(x,y,w,h1,a,c.map(v=>v*t));if(h2){L.frames.tile.divider.forEach((d,i)=>{g.fillStyle=rgb(d);g.fillRect(x,y+h1+i,w,1)});bar(x,y+h1+2,w,h2,.7,[.29,.5,.83])}
 if(r)ring('tile',x,y,w,h,false,RING[r]);if(threat)ring('tile',x,y,w,h,false,RING.threat,'inner');g.fillStyle='#f4f1ea';g.font='10px ui';g.fillText(name,x+7,y+13)}
function unit(x,y,w,h1,h2,a,b,c1,c2,mirror){const t=L.bar.healthTint;frame('unit',x,y,w,h2?h1+2+h2:h1,mirror);bar(x,y,w,h1,a,c1.map(v=>v*t));if(h2){L.frames.unit.divider.forEach((d,i)=>{g.fillStyle=rgb(d);g.fillRect(x,y+h1+i,w,1)});bar(x,y+h1+2,w,h2,b,c2)}}
function small(x,y,w,h1,h2,a,c1,c2){const s=L.frames.small;if(!s)return;frame('small',x,y,w,h2?h1+2+h2:h1);bar(x,y,w,h1,a,c1);if(h2){(s.divider||[]).forEach((d,i)=>{g.fillStyle=rgb(d);g.fillRect(x,y+h1+i,w,1)});bar(x,y+h1+2,w,h2,.7,c2)}}
function button(x,y,s,on,full){const B=L.button,k=s/B.size,i=B.inset*k,z=B.canvas*k,m=(z-s)/2;g.fillStyle=full?'#4b6b8c':rgb(B.empty);g.fillRect(x+i,y+i,s-2*i,s-2*i);if(B.shade)g.drawImage(T[B.shade],x+i,y+i,s-2*i,s-2*i);const v=(made.rim=made.rim||dealer(B.rims.length*2,4241))()-1;g.save();g.translate(x+s/2,0);if(v%2)g.scale(-1,1);g.drawImage(T[B.rims[v>>1][on?1:0]],-z/2,y-m,z,z);g.restore()}
const fillbg=(x,y,w,h)=>{g.fillStyle='#19191a';g.fillRect(x,y,w,h)};
onload=async()=>{await Promise.all(['ui','heading'].map(f=>document.fonts.load('12px '+f)));const war=[.78,.61,.43],host=[.77,.28,.23],pri=[.95,.95,.95],rage=[.79,.26,.23],mana=[.29,.5,.83],cast=[.6,.45,.16];
 const scene=()=>{unit(30,20,250,24,12,.58,.64,war,rage);unit(330,20,250,24,12,.41,.78,host,mana,true);unit(30,84,200,20,8,1,1,pri,mana);unit(330,84,250,24,0,.09,0,host,mana,true);ring('unit',330,84,250,24,true,RING.danger);frame('cast',30,140,250,18);fillbg(30,140,250,18);bar(31,141,248,16,.62,cast);frame('cast',330,140,200,14);fillbg(330,140,200,14);bar(331,141,198,12,.3,cast);
  for(let i=0;i<6;i++)button(30+i*52,176,48,i===1,i<4);for(let i=0;i<6;i++)button(350+i*38,184,34,i===1,i<4);const d=c=>c.map(v=>v*L.bar.healthTint);
  small(30,250,120,8,0,.7,d(host));small(180,250,140,10,3,.85,d([.3,.7,.3]),rage);small(350,250,180,16,0,.5,d(pri));small(30,282,200,16,0,.45,cast);small(260,282,240,16,0,.75,[.2,.42,.55]);ring('small',260,282,240,16,false,RING.danger);
  const cl=[war,pri,[.25,.78,.92],[.67,.83,.45],[1,.96,.41],[.53,.53,.93],[.96,.55,.73],[0,.44,.87]],nm=['Brannoc','Liora','Kael','Sylvi','Vex','Morwen','Aldric','Toruk'],R=[0,'focus',0,'dispel','danger',0,'focus',0],TH=[0,0,1,0,0,0,1,0];
  // icons 30, 22, 18; name and level; combo points
  const icon=(x,y,s)=>{if(!L.frames.icon)return;if(s>=L.frames.icon.min)nine('icon',x,y,s,s);const q=g.createLinearGradient(x,y,x+s,y+s);q.addColorStop(0,'#7d5a34');q.addColorStop(1,'#2f4a3a');g.fillStyle=q;g.fillRect(x,y,s,s)};
  for(let i=0;i<4;i++)icon(330+i*36,14+410-2,30);for(let i=0;i<5;i++)icon(30+i*26,430,22);for(let i=0;i<5;i++)icon(170+i*22,432,18);
  g.font='14px ui';g.fillStyle='#ececec';g.fillText('Brannoc',30,14);g.globalAlpha=.8;g.font='11px ui';g.fillStyle='#a3a3a3';g.fillText('60',92,13);g.globalAlpha=1;
  if(L.frames.pip){const G=L.frames.pip.gap,pw=(250-G*4)/5;for(let i=0;i<5;i++){bar(30+i*(pw+G),464,pw,6,i<3?1:0,[.91,.69,.29]);nine('pip',30+i*(pw+G),464,pw,6)}}
  // nameplates: your target's in the small frame, another plain
  small(340,466,150,10,0,.64,[.72,.28,.24]);g.fillStyle='rgba(0,0,0,.35)';g.fillRect(340,481,150,4);g.fillStyle='#b8862f';g.fillRect(340,481,80,4);
  g.fillStyle='rgba(0,0,0,.4)';g.fillRect(515,467,80,8);g.fillStyle='#7d2f28';g.fillRect(515,467,60,8);
  for(let i=0;i<5;i++)tile(30+i*110,316,104,34,i%2?4:0,[.9,.6,1,.45,.2][i],cl[i],nm[i],R[i],TH[i]);
  for(let i=0;i<16;i++)tile(30+(i%8)*69,372+(i>>3)*27,66,24,0,.3+.7*((i*37%65)/65),cl[i%8],nm[i%8],R[i%8],TH[i%8])};
 const col=k=>rgb(L.colors[k]);
 const win=()=>{const HF='heading';
  const plate=(k,x,y,w,h,c)=>{nine(k,x,y,w,h);g.fillStyle=c;g.fillRect(x,y,w,h)},txt=(s,x,y,c,z,r)=>{g.fillStyle=c||'#f2f2f2';g.font=(z||12)+'px ui';g.textAlign=r?'right':'left';g.fillText(s,x,y);g.textAlign='left'},head=(s,x,y,k,z)=>{g.fillStyle=col(k);g.font=z+'px '+HF;g.fillText(s,x,y)};
  const press=(x,y,w,s,c)=>{nine('press',x,y,w,26);g.fillStyle=c;g.fillRect(x,y,w,26);g.textAlign='center';g.fillStyle='#f2f2f2';g.font='12px ui';g.fillText(s,x+w/2,y+17);g.textAlign='left'};
  const slot=(x,y,s,i)=>{nine('icon',x,y,s,s);const q=g.createLinearGradient(x,y,x+s,y+s);q.addColorStop(0,['#7d5a34','#4b6b8c','#5d8259','#6a3f3a'][i%4]);q.addColorStop(1,'#1f1a18');g.fillStyle=q;g.fillRect(x,y,s,s)};
  const window=(x,y,w,h)=>{plate('window',x,y,w,h,col('surface'));if(L.ground)g.drawImage(T[L.ground],x,y,w,h)};
  const sheet=(x,y,w,h)=>{if(!L.sheet)return;const S=L.sheet;g.drawImage(T[S.file],x,y,w,h);L.frames['@']={file:S.edge,canvas:S.canvas,corner:S.corner,opening:[0,0,...S.canvas]};nine('@',x,y,w,h);delete L.frames['@']};
  const dots=(x,y,w)=>{if(!L.sheet)return;const t=tinted(L.sheet.dots,L.sheet.line);g.globalAlpha=L.sheet.line[3];for(let i=0;i<w;i+=32){const c=Math.min(32,w-i);g.drawImage(t,0,0,c,4,x+i,y,c,4)}g.globalAlpha=1};
  const blue=[0,.44,.87].map(v=>v+(1-v)*(L.lift||0)),Q=[rgb(blue),'#1eff00',rgb([.64,.21,.93].map(v=>v+(1-v)*(L.lift||0)))];
  window(24,14,1000,600);g.fillStyle=col('rail');g.fillRect(24,14,52,600);for(let i=0;i<5;i++){g.fillStyle=i?'#8a8378':'#f2f2f2';g.fillRect(40,64+i*40,20,20)}
  const line=(x,y,w,h)=>{g.fillStyle='rgba(255,255,255,.07)';g.fillRect(x,y,w,h)};line(76,46,948,1);line(76,102,948,1);line(76,574,948,1);line(76,14,1,600);
  head('Character',90,35,'title',13);if(L.colors.dangerHover){g.fillStyle=col('dangerHover');g.fillRect(990,18,24,24);txt('✕',997,35)}head('Brannoc',92,72,'text' in (L.colors||{})?'text':'title',15);txt('Level 60 Human Warrior',92,90,col('textSecondary'),11);g.fillStyle=col('track');g.fillRect(708,82,300,8);g.fillStyle='#5d8259';g.fillRect(708,82,190,8);txt('XP 63%',708,76,0,11);
  const eq=(x,y,w,r,i)=>{const q=g.createLinearGradient(x,0,x+w,0),c=L.colors.slot;q.addColorStop(r?1:0,rgb(c));q.addColorStop(r?0:1,rgb([...c.slice(0,3),0]));g.fillStyle=q;g.fillRect(x,y,w,40);slot(r?x+w-38:x+2,y+2,36,i);txt(['Watchman Helm','Dawn Amulet','Storm Mantle'][i%3],r?x+w-46:x+46,y+18,Q[i%3],12,r);txt('ilvl 62 · Plate',r?x+w-46:x+46,y+33,col('textSecondary'),11,r)};
  for(let i=0;i<8;i++){eq(88,116+i*46,200,0,i);eq(492,116+i*46,200,1,i+1)}for(let i=0;i<3;i++)eq(89+i*202,490,194,0,i+1);
  g.save();g.translate(390,297);g.scale(92,181);const sp=g.createRadialGradient(0,0,0,0,0,1);sp.addColorStop(0,'rgba(0,0,0,.8)');sp.addColorStop(.45,'rgba(0,0,0,.5)');sp.addColorStop(1,'rgba(0,0,0,0)');g.fillStyle=sp;g.fillRect(-1,-1,2,2);g.restore();
  sheet(708,108,312,462);head('Stats',728,129,'title',12);txt('',0,0);line(704,142,320,1);g.fillStyle=col('tabLine');g.fillRect(728,139,30,2);head('Attributes',718,164,'caption',11);
  ['Str','Agi','Sta','Int','Spi'].forEach((k,i)=>{g.textAlign='center';g.fillStyle=col('textSecondary');g.font='10px ui';g.fillText(k,748+i*59,184);g.fillStyle='#f2f2f2';g.font='15px ui';g.fillText([312,94,287,31,52][i],748+i*59,204);g.textAlign='left'});
  let y=236;for(const [t,R] of [['Melee',[['Damage','146 - 201'],['Attack power','1024'],['Crit','24.6%'],['Hit','6%']]],['Defense',[['Armor','6840'],['Dodge','7.2%'],['Parry','11.4%'],['Block','15%']]]]){head(t,718,y,'caption',11);y+=8;for(const [k,v] of R){const on=k==='Attack power'&&L.colors.rowHover;if(on){g.fillStyle=col('rowHover');g.fillRect(718,y,292,22)}txt(k,728,y+15,on?0:col('textSecondary'));const a=g.measureText(k).width;txt(v,1000,y+15,0,12,1);const b=g.measureText(v).width;dots(733+a,y+14,262-a-b);y+=24}y+=22}
  window(24,650,440,420);head('Farmer Oldwin',38,671,'title',13);sheet(32,688,424,330);head('The Old Mill',42,717,'heading',17);['Gnolls came down from the hills again. Last night they','took two sheep and scared my youngest. Take your blade','and thin the pack by the old mill.'].forEach((t,i)=>txt(t,42,744+i*19,col('page'),13));head('Objectives',42,826,'caption',12);txt('Gnoll Armband: 0/8',42,848,col('page'));head('Rewards',42,884,'caption',12);slot(46,900,34,1);txt('Plowman Belt',90,921,Q[0]);slot(250,900,34,2);txt('Watch Sickle',294,921,Q[1]);press(38,1034,102,'Accept','#5c3a1e');press(350,1034,102,'Decline',col('raised'));
  plate('panel',500,650,250,92,col('chatPanel'));txt('[Party] Liora: ready?',510,672,'#dadada');txt('Kael yells: run!',510,690,'#e6a090');plate('panel',500,764,190,44,col('tooltip'));txt('Frostbolt',510,782);txt('Rank 4 · 30 yd',510,799,'#a3a3a3',11);
  const d=[.54,.25,.21];nine('plate',780,670,120,9);bar(780,670,120,9,.8,d);nine('plate',930,670,72,6);bar(930,670,72,6,1,d);nine('plate',780,710,120,4);bar(780,710,120,4,.5,d);small(780,740,150,12,0,.64,[.65,.4,.35]);
  for(const [ox,s] of [[560,44],[700,34],[840,34]])for(const [i,[dx,dy]] of [[-1,0],[0,-1],[1,0],[0,1]].entries())button(ox+dx*s*.98-s/2,930+dy*s*.98-s/2,s,false,i<3)};
 if(${sample}){ // 624 x 156 in the game; the words over it and the icons in its openings are the game's (Config/LookPreview.lua)
  g.setTransform(${W}/624,0,0,${W}/624,0,0);const cut=(x,y,s)=>g.clearRect(x,y,s,s);
  const sky=g.createLinearGradient(0,0,0,156);sky.addColorStop(0,'#39423a');sky.addColorStop(1,'#1f251f');g.fillStyle=sky;g.fillRect(0,0,624,156);
  const flat=(x,y,w,h,v,c)=>{g.fillStyle='#19191a';g.fillRect(x,y,w,h);g.fillStyle=rgb(c);g.fillRect(x,y,w*v,h)},tint=c=>c.map(v=>v*(L.bar.healthTint||.8));
  if(${plain}){flat(18,31,276,22,.72,tint(war));flat(18,55,276,7,.5,rage);flat(18,75,276,15,.62,cast);g.fillStyle='#111112';g.fillRect(320,6,294,144);g.fillStyle='rgba(255,255,255,.07)';g.fillRect(320,32,294,1);g.fillStyle='rgba(255,255,255,.04)';g.fillRect(330,112,274,28)}
  else{unit(18,31,276,22,7,.72,.5,war,rage);frame('cast',18,75,276,15);fillbg(18,75,276,15);bar(19,76,274,13,.62,cast);
   nine('window',322,8,290,140);g.fillStyle=rgb(L.colors.surface);g.fillRect(322,8,290,140);if(L.ground)g.drawImage(T[L.ground],322,8,290,140);
   if(L.sheet){const S=L.sheet;g.drawImage(T[S.file],326,33,282,111);L.frames['@']={file:S.edge,canvas:S.canvas,corner:S.corner*.8,opening:[0,0,...S.canvas]};nine('@',326,33,282,111)}nine('icon',336,116,20,20)}
  for(let i=0;i<5;i++){const x=16+i*46,q=${plain}?2:L.button.inset*40/L.button.size+.5;if(!${plain})button(x,102,40,i===1,false);cut(x+q,102+q,40-2*q)}cut(336,116,20);
  return}
 if(${!!windows}){g.fillStyle='rgba(60,66,58,.55)';g.fillRect(0,0,${W},${H});win();return}
 scene();for(const k in made)delete made[k];g.setTransform(2,0,0,2,20,500);scene()}</script>`, out, W, H);
}

const [cmd, a, b] = process.argv.slice(2);
if (cmd === 'draw' && a) draw(a, process.argv.slice(4)).then(check);
else if (cmd === 'preview' && b) preview(a, b, process.argv[5]);
else if (cmd === 'samples') {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'shards-look-'));
  for (const k of ['simple', ...looks().map(l => l.key)]) { const png = path.join(tmp, k + '.png'); preview(k, png, 'sample'); render.tga(png, path.join(MEDIA, `sample-${k}.tga`)); }
  fs.rmSync(tmp, { recursive: true, force: true }); check();
} else if (cmd === 'check') check();
else { console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(0, 5).join('\n')); process.exitCode = 1; }
