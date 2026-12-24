// Draws SVG / HTML to PNG with the Chrome or Edge already on this PC (no packages). Used by store-art.js.
//   node scripts/render.js <in.svg> <out.png> <width> [height]
const fs = require('fs'), os = require('os'), path = require('path'), zlib = require('zlib');
const { spawnSync } = require('child_process');
const { pathToFileURL } = require('url');

const BROWSERS = [process.env.CHROME,
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome', '/usr/bin/chromium'];
const browser = () => BROWSERS.find(b => b && fs.existsSync(b)) || (() => { throw Error('No Chrome or Edge found: set CHROME=<path>'); })();

// html: a whole page; w x h: its size in px; the background stays see-through
function page(html, out, w, h) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'shards-art-'));
  try {
    const src = path.join(dir, 'page.html'), png = path.join(dir, 'page.png');
    fs.writeFileSync(src, html);
    const r = spawnSync(browser(), ['--headless=new', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
      '--force-device-scale-factor=1', '--default-background-color=00000000', `--user-data-dir=${path.join(dir, 'profile')}`,
      '--virtual-time-budget=4000', `--window-size=${w},${h}`, `--screenshot=${png}`, pathToFileURL(src).href], { encoding: 'utf8', timeout: 60000 });
    if (!fs.existsSync(png)) throw Error('The browser drew nothing: ' + (r.stderr || r.error || ''));
    const { width, height } = size(png);
    if (width !== w || height !== h) throw Error(`Asked for ${w}x${h}, got ${width}x${height}`);
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.copyFileSync(png, out);
  } finally { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }); }
}

// a picture as a JPEG of at most `limit` bytes, as good as fits (the browser encodes it: page.html prints it as text)
function jpeg(picture, out, limit) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'shards-art-'));
  try {
    const src = path.join(dir, 'page.html');
    fs.writeFileSync(src, `<!doctype html><img src="data:image/png;base64,${fs.readFileSync(picture, 'base64')}"><pre></pre><script>onload = () => {
      const i = document.images[0], c = document.createElement('canvas'); c.width = i.naturalWidth; c.height = i.naturalHeight; c.getContext('2d').drawImage(i, 0, 0);
      let q = .95, t; do t = c.toDataURL('image/jpeg', q).split(',')[1]; while (t.length * .75 > ${limit} && (q -= .03) > .5);
      i.remove(); document.querySelector('pre').textContent = 'JPEG:' + q.toFixed(2) + ':' + t + ':END'; }</script>`);
    const r = spawnSync(browser(), ['--headless=new', '--disable-gpu', `--user-data-dir=${path.join(dir, 'profile')}`, '--virtual-time-budget=8000',
      '--dump-dom', pathToFileURL(src).href], { encoding: 'utf8', timeout: 60000, maxBuffer: 1 << 28 });
    const m = /JPEG:([\d.]+):([\w+/=]+):END/.exec(r.stdout || '');
    if (!m) throw Error('The browser made no JPEG: ' + (r.stderr || r.error || ''));
    fs.writeFileSync(out, Buffer.from(m[2], 'base64'));
    return +m[1];
  } finally { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }); }
}

function svg(markup, out, w, h = w) {
  page(`<!doctype html><style>*{margin:0}svg{display:block;width:${w}px;height:${h}px}</style>${markup}`, out, w, h);
}

// width and height of a PNG or JPEG
function size(file) {
  const b = fs.readFileSync(file);
  if (b[0] === 0x89) return { width: b.readUInt32BE(16), height: b.readUInt32BE(20) };
  for (let i = 2; i < b.length;) {
    if (b[i] !== 0xff) { i++; continue; }
    if (b[i + 1] >= 0xc0 && b[i + 1] <= 0xc3) return { width: b.readUInt16BE(i + 7), height: b.readUInt16BE(i + 5) };
    i += 2 + b.readUInt16BE(i + 2);
  }
  throw Error('Not a PNG or JPEG: ' + file);
}

// the pixels of an 8-bit PNG as RGBA
function pixels(file) {
  const b = fs.readFileSync(file), { width, height } = size(file), n = { 2: 3, 6: 4 }[b[25]];
  if (b[24] !== 8 || !n || b[28]) throw Error('Unsupported PNG: ' + file);
  const parts = [];
  for (let i = 8; i < b.length;) {
    const len = b.readUInt32BE(i);
    if (b.toString('latin1', i + 4, i + 8) === 'IDAT') parts.push(b.subarray(i + 8, i + 8 + len));
    i += 12 + len;
  }
  const raw = zlib.inflateSync(Buffer.concat(parts)), stride = width * n, px = Buffer.alloc(stride * height), out = Buffer.alloc(width * height * 4, 255);
  for (let y = 0; y < height; y++) {
    const f = raw[y * (stride + 1)];
    for (let x = 0; x < stride; x++) {
      const at = y * stride + x, a = x >= n ? px[at - n] : 0, up = y ? px[at - stride] : 0, c = x >= n && y ? px[at - stride - n] : 0;
      const p = a + up - c, pa = Math.abs(p - a), pb = Math.abs(p - up), pc = Math.abs(p - c);
      px[at] = raw[y * (stride + 1) + 1 + x] + [0, a, up, (a + up) >> 1, pa <= pb && pa <= pc ? a : pb <= pc ? up : c][f];
    }
  }
  for (let i = 0; i < width * height; i++) px.copy(out, i * 4, i * n, i * n + n);
  return { width, height, data: out };
}

// a PNG as the 32-bit TGA the game reads (sides must be powers of two)
function tga(png, out) {
  const { width, height, data } = pixels(png), h = Buffer.alloc(18), body = Buffer.alloc(data.length);
  if ((width & (width - 1)) || (height & (height - 1))) throw Error('Texture sides must be powers of two');
  h[2] = 2; h.writeUInt16LE(width, 12); h.writeUInt16LE(height, 14); h[16] = 32; h[17] = 0x28;
  for (let i = 0; i < data.length; i += 4) { body[i] = data[i + 2]; body[i + 1] = data[i + 1]; body[i + 2] = data[i]; body[i + 3] = data[i + 3]; }
  fs.writeFileSync(out, Buffer.concat([h, body]));
}

module.exports = { page, jpeg, svg, size, pixels, tga };
if (require.main === module) {
  const [src, out, w, h] = process.argv.slice(2);
  if (!w) { console.log('node scripts/render.js <in.svg> <out.png> <width> [height]'); process.exit(1); }
  svg(fs.readFileSync(src, 'utf8'), out, +w, +(h || w));
}
