// Draws and checks Shards textures. No packages: scripts/render.js draws with the Edge or Chrome on this PC.
//   node art.js tga <in.svg> <out.tga> <width> [height]    vector -> the game's texture
//   node art.js png <page.html> <out.png> <width> <height> a prototype page (it may link files next to it)
//   node art.js check <a.tga> [...]                        size, alpha and edges; exit 1 when one is wrong
//   node art.js sheet <out.png> <a.tga> [...]              each at 1x and 4x on dark, mid and light ground
const fs = require('fs'), path = require('path');
const { pathToFileURL } = require('url');
const render = require(path.join(__dirname, '../../../../scripts/render'));

// an uncompressed 32-bit TGA as RGBA, top row first
function readTGA(file) {
  const b = fs.readFileSync(file), w = b.readUInt16LE(12), h = b.readUInt16LE(14), from = 18 + b[0];
  if (b[2] !== 2 || b[16] !== 32) throw Error(file + ': not an uncompressed 32-bit TGA');
  if (b.length < from + w * h * 4) throw Error(file + ': cut short');
  const data = Buffer.alloc(w * h * 4), topFirst = b[17] & 0x20;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const s = from + ((topFirst ? y : h - 1 - y) * w + x) * 4, d = (y * w + x) * 4;
    data[d] = b[s + 2]; data[d + 1] = b[s + 1]; data[d + 2] = b[s]; data[d + 3] = b[s + 3];
  }
  return { w, h, data };
}

function check(file) {
  const { w, h, data } = readTGA(file), wrong = [], sides = new Set();
  let clear = 0, solid = 0;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const a = data[(y * w + x) * 4 + 3];
    if (a === 0) clear++;
    if (a === 255) solid++;
    if (a > 8) {
      if (y === 0) sides.add('top');
      if (y === h - 1) sides.add('bottom');
      if (x === 0) sides.add('left');
      if (x === w - 1) sides.add('right');
    }
  }
  const two = n => !(n & (n - 1));
  if (!two(w) || !two(h)) wrong.push('sides must be powers of two');
  if (clear === w * h) wrong.push('empty');
  const pct = n => Math.round(n / (w * h) * 100) + '%';
  console.log(`${wrong.length ? 'BAD ' : 'ok  '}${path.basename(file)} ${w}x${h} clear ${pct(clear)} solid ${pct(solid)}` +
    (sides.size ? ` touches: ${[...sides].join(' ')} (fine for a tile or slice, cut off for an ornament)` : '') + (wrong.length ? ' - ' + wrong.join(', ') : ''));
  return !wrong.length;
}

function sheet(out, files) {
  const art = files.map(f => ({ name: path.basename(f), ...readTGA(f) }));
  const grounds = ['#111112', '#6b4a2f', '#cfc4a8'], pad = 16;
  const cell = Math.max(...art.map(a => a.w * 5 + pad * 3)), W = Math.max(360, cell * grounds.length);
  const heights = art.map(a => a.h * 4 + pad * 2 + 22), H = heights.reduce((a, b) => a + b, 0);
  const items = art.map(a => ({ name: a.name, w: a.w, h: a.h, px: a.data.toString('base64') }));
  render.page(`<!doctype html><style>*{margin:0}body{background:#242426}canvas{display:block}</style><canvas id=c width=${W} height=${H}></canvas><script>
const art=${JSON.stringify(items)},grounds=${JSON.stringify(grounds)},hs=${JSON.stringify(heights)},g=c.getContext('2d');let y=0;
art.forEach((a,i)=>{const t=document.createElement('canvas');t.width=a.w;t.height=a.h;
t.getContext('2d').putImageData(new ImageData(Uint8ClampedArray.from(atob(a.px),q=>q.charCodeAt(0)),a.w,a.h),0,0);
g.fillStyle='#f2f2f2';g.font='12px sans-serif';g.fillText(a.name+'  '+a.w+'x'+a.h,8,y+15);
grounds.forEach((k,j)=>{const x=j*${cell};g.fillStyle=k;g.fillRect(x,y+22,${cell},hs[i]-22);
g.drawImage(t,x+${pad},y+22+${pad});g.imageSmoothingEnabled=false;g.drawImage(t,x+${pad * 2}+a.w,y+22+${pad},a.w*4,a.h*4);g.imageSmoothingEnabled=true});y+=hs[i]})</script>`, out, W, H);
}

// a page in its own folder, so relative links to pictures and fonts keep working
function png(src, out, w, h) {
  const base = pathToFileURL(path.dirname(path.resolve(src))).href + '/';
  render.page(`<!doctype html><base href="${base}">` + fs.readFileSync(src, 'utf8').replace(/^\s*<!doctype html>/i, ''), out, w, h);
}

const [cmd, ...a] = process.argv.slice(2);
if (cmd === 'tga' && a.length >= 3) {
  const tmp = a[1] + '.tmp.png', w = +a[2], h = +(a[3] || a[2]);
  try { render.svg(fs.readFileSync(a[0], 'utf8'), tmp, w, h); render.tga(tmp, a[1]); } finally { fs.rmSync(tmp, { force: true }); }
  if (!check(a[1])) process.exitCode = 1;
} else if (cmd === 'png' && a.length === 4) png(a[0], a[1], +a[2], +a[3]);
else if (cmd === 'check' && a.length) { if (a.map(check).includes(false)) process.exitCode = 1; }
else if (cmd === 'sheet' && a.length > 1) sheet(a[0], a.slice(1));
else { console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(0, 5).join('\n')); process.exitCode = 1; }
