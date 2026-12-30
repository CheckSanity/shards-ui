// The store's pictures, all from vectors and screenshots (store/README.md). Needs Chrome or Edge, no packages.
//   node scripts/store-art.js logo      store/logo/mark.svg -> avatar, PNGs, the game's icon, banner and GitHub's preview
//   node scripts/store-art.js banner    the banner and GitHub's preview again: a monitor and a handheld with the party screenshots
//   node scripts/store-art.js collect   the game's screenshots taken with /shots take -> store/shots/raw/<input>-<scene>
//   node scripts/store-art.js shots     store/shots/shots.json + raw -> store/shots/*.png and .jpg, and those into README.md
//   node scripts/store-art.js all       collect, then shots and the banner
//   ... shots --only=map,bags          just these pictures again
//   ... shots next, all next            another gallery, store/shots/next.json -> store/shots/next/: to look at, README.md stays as it is
//   node scripts/store-art.js frame <picture> <out.png> [title] [text]   any picture in the handheld
const fs = require('fs'), path = require('path');
const { pathToFileURL } = require('url');
const render = require('./render');
const ROOT = path.join(__dirname, '..'), STORE = path.join(ROOT, 'store'), RAW = path.join(STORE, 'shots/raw');
const read = f => fs.readFileSync(path.join(STORE, f), 'utf8');
const url = f => pathToFileURL(path.resolve(f)).href;
const esc = s => String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;');
const say = f => console.log(path.relative(ROOT, f).replace(/\\/g, '/'));

// docs/DESIGN.md tokens
const C = { void: '#111112', panel: '#1b1b1c', raised: '#242426', text: '#f2f2f2', soft: '#a3a3a3', gold: '#e6b450', brown: '#5c3a1e' };
const font = (w, f) => `@font-face{font-family:Inter;font-weight:${w};src:url("${url(path.join(ROOT, 'Shards/Media/Fonts', f))}")}`;
const BASE = `${font(500, 'Inter-Medium.ttf')}${font(600, 'Inter-SemiBold.ttf')}
*{box-sizing:border-box;margin:0}body{position:relative;overflow:hidden;background:${C.void};color:${C.text};font:500 34px/1.4 Inter;width:var(--w);height:var(--h)}
svg{display:block}.mark{color:${C.text}}.mark .lit{fill:${C.gold}}
.glow{position:absolute;inset:0;background:radial-gradient(60% 75% at 72% 60%,${C.brown}99,transparent 70%)}
.ghost{position:absolute;opacity:.045}.ghost .lit{fill:currentColor}
h1{font-weight:600;letter-spacing:-.025em;line-height:1.05}p{color:${C.soft}}
.device{position:absolute;filter:drop-shadow(0 50px 60px #000b)}`;
const page = (css, body, out, w, h) => { render.page(`<!doctype html><meta charset="utf-8"><style>${BASE}${css}body{--w:${w}px;--h:${h}px}</style>${body}`, out, w, h); say(out); };
const mark = () => `<div class="mark">${read('logo/mark.svg')}</div>`;
const ghost = css => `<div class="ghost" style="${css}">${read('logo/mark.svg')}</div>`;
const device = (picture, css) => `<div class="device" style="${css}">${read('art/handheld.svg').replace('xlink:href=""', `href="${url(picture)}"`)}</div>`;

function logo() {
  const info = JSON.parse(read('project.json')), out = f => path.join(STORE, 'logo', f);
  const icon = (f, s) => page(`body{background:linear-gradient(145deg,#2b2b2e,${C.void} 75%)}.mark{position:absolute;inset:11%}`, mark(), f, s, s);
  icon(out('avatar-400.png'), 400); // CurseForge asks for exactly 400 x 400
  icon(out('avatar-1024.png'), 1024);
  for (const [name, color, lit] of [['mark-light', C.text, C.gold], ['mark-black', '#000', '#000'], ['mark-white', '#fff', '#fff']]) {
    render.page(`<!doctype html><style>*{margin:0}svg{width:512px;height:512px;display:block;color:${color}}.lit{fill:${lit}}</style>${read('logo/mark.svg')}`, out(name + '.png'), 512, 512);
    say(out(name + '.png'));
  }
  const small = path.join(STORE, 'logo/.icon.png'), tga = path.join(ROOT, 'Shards/Media/Textures/logo.tga');
  icon(small, 128); render.tga(small, tga); fs.unlinkSync(small); say(tga);
  banners();
}

// a monitor and a handheld in front of it; without screenshots the drawn screen
function banners() {
  const info = JSON.parse(read('project.json')), drawn = path.join(STORE, 'art/screen.svg');
  const desk = rawOf('desktop-party') || drawn, hand = rawOf('handheld-party') || drawn;
  const shape = desk === drawn ? 9 / 16 : render.size(desk).height / render.size(desk).width;
  const banner = (f, w, h, k) => page(`.words{position:absolute;left:${90 * k}px;top:0;bottom:0;width:${w * .33}px;display:flex;flex-direction:column;justify-content:center}
    .screen{position:absolute;left:${w * .41}px;top:${(h - w * .46 * shape) / 2 - h * .02}px;width:${w * .46}px;height:${w * .46 * shape}px;border:${9 * k}px solid #0b0b0c;border-radius:${12 * k}px;
      background:#0b0b0c url("${url(desk)}") center/cover;box-shadow:0 0 0 ${1.5 * k}px #4a4a4e,0 ${40 * k}px ${70 * k}px #000c}
    .words svg{width:${104 * k}px;margin:0 0 ${26 * k}px -${14 * k}px}h1{font-size:${92 * k}px}p{font-size:${29 * k}px;margin-top:${18 * k}px}`,
    `<div class="glow"></div>${ghost(`width:${h * 1.7}px;right:-${h * .3}px;top:-${h * .35}px`)}<div class="words">${mark()}<h1>${esc(info.name)}</h1><p>${esc(info.tagline)}</p></div>
    <div class="screen"></div>${device(hand, `width:${w * .27}px;left:${w * .715}px;top:${h * .95 - w * .27 * .44}px`)}`, f, w, h);
  banner(path.join(STORE, 'art/banner.png'), 1600, 500, 1);
  banner(path.join(STORE, 'art/social.png'), 1280, 640, .9); // GitHub: Settings > General > Social preview
}

// one picture for the gallery, 2560 wide: 1440 tall, a plain screenshot as tall as it is
function shot(s, picture, out) {
  const W = 2560, H = 1440, { width, height } = render.size(picture);
  const words = `<div class="words"><h1>${esc(s.title)}</h1><p>${esc(s.text)}</p></div>`;
  const head = `.words{position:absolute;left:0;right:0;top:78px;text-align:center}h1{font-size:92px}p{font-size:42px;margin-top:20px}`;
  if (s.frame === 'handheld') {
    page(head, `<div class="glow" style="background:radial-gradient(60% 60% at 50% 65%,${C.brown}88,transparent 70%)"></div>${ghost('width:1900px;left:-500px;top:-250px')}${words}
      ${device(picture, 'width:2340px;left:110px;top:352px')}`, out, W, H);
  } else if (s.frame === 'zoom') { // s.crop: x, y, width, height as parts of the picture
    const [x, y, w, h] = s.crop, k = Math.min(2200 / (w * width), 960 / (h * height)), bw = w * width * k, bh = h * height * k;
    page(head + `.z{position:absolute;left:${(W - bw) / 2}px;top:${360 + (960 - bh) / 2}px;width:${bw}px;height:${bh}px;overflow:hidden;border-radius:12px;box-shadow:0 40px 90px #000c}
      .z img{position:absolute;width:${width * k}px;left:${-x * width * k}px;top:${-y * height * k}px}`,
      `<div class="glow" style="background:radial-gradient(60% 60% at 50% 65%,${C.brown}77,transparent 70%)"></div>${ghost('width:1900px;right:-500px;top:-250px')}${words}<div class="z"><img src="${url(picture)}"></div>`, out, W, H);
  } else if (s.frame === 'grid') { // s.shots: the same or other places side by side, each with its label; every crop has the first one's shape
    const cols = s.cols || 2, rows = Math.ceil(s.shots.length / cols), gap = 40, label = 64, top = 330;
    const [, , cw, ch] = s.shots[0].crop, shape = cw * width / (ch * height);
    const bw = Math.min((2360 - gap * (cols - 1)) / cols, ((H - top - 60 - gap * (rows - 1)) / rows - label) * shape), bh = bw / shape;
    const left = i => { const n = Math.min(cols, s.shots.length - Math.floor(i / cols) * cols); return (W - n * bw - (n - 1) * gap) / 2 + (i % cols) * (bw + gap); };
    const y0 = top + (H - top - 60 - rows * (bh + label) - (rows - 1) * gap) / 2;
    const cells = s.shots.map((c, i) => {
      const file = rawOf(c.raw), at = render.size(file), [x, y, w] = c.crop, k = bw / (w * at.width);
      return `<div class="c" style="left:${left(i)}px;top:${y0 + Math.floor(i / cols) * (bh + label + gap)}px"><div class="z"><img src="${url(file)}" style="width:${at.width * k}px;left:${-x * at.width * k}px;top:${-y * at.height * k}px"></div><b>${esc(c.label)}</b></div>`;
    }).join('');
    page(head + `.c{position:absolute;width:${bw}px}.z{position:relative;height:${bh}px;overflow:hidden;border-radius:12px;box-shadow:0 30px 70px #000c}
      .z img{position:absolute}.c b{display:block;font-weight:600;font-size:34px;line-height:${label}px;text-align:center}`,
      `<div class="glow" style="background:radial-gradient(60% 60% at 50% 65%,${C.brown}77,transparent 70%)"></div>${words}${cells}`, out, W, H);
  } else { // full: the screenshot itself, untouched
    page('img{position:absolute;inset:0;width:100%;height:100%}', `<img src="${url(picture)}">`, out, W, Math.round(W * height / width));
  }
}

const rawOf = name => ['png', 'jpg', 'jpeg'].map(e => path.join(RAW, `${name}.${e}`)).find(f => fs.existsSync(f));

const LIMIT = 2e6; // CurseForge's gallery takes nothing from 2 MB up
// plain screenshots, grids and a shot with "jpeg": true are JPEGs: as PNGs they are over the limit
const isJpeg = s => s.frame === 'full' || s.frame === 'grid' || s.jpeg;
const outOf = (s, i, dir = '') => `store/shots/${dir}${String(i + 1).padStart(2, '0')}-${s.name || s.raw}.${isJpeg(s) ? 'jpg' : 'png'}`;

// README.md: <!-- shot: <name> | <words> --> gets its picture on the next line, when there is one
function readme(list) {
  const file = path.join(ROOT, 'README.md'), names = list.map(s => s.name || s.raw);
  const text = fs.readFileSync(file, 'utf8').replace(/(<!-- shot: ([\w-]+) \| (.+?) -->)(\r?\n!\[[^\n]*)?/g, (_, mark, name, words) => {
    const i = names.indexOf(name);
    if (i < 0) throw Error(`README.md: no "${name}" in shots.json`);
    const f = outOf(list[i], i);
    return fs.existsSync(path.join(ROOT, f)) ? `${mark}\n![${words}](${f})` : mark;
  });
  fs.writeFileSync(file, text);
}

const only = (process.argv.find(a => a.startsWith('--only=')) || '').slice(7).split(',');

function shots(name) { // name: another gallery than the one in use
  const list = JSON.parse(read(`shots/${name || 'shots'}.json`)), missing = [];
  if (name) fs.mkdirSync(path.join(STORE, 'shots', name), { recursive: true });
  list.forEach((s, i) => {
    if (only[0] && !only.includes(s.name || s.raw)) return;
    const need = s.frame === 'grid' ? s.shots.map(c => c.raw) : [s.raw], lack = need.filter(n => !rawOf(n));
    if (lack.length) { missing.push(...lack); return; }
    const picture = rawOf(need[0]), out = path.join(ROOT, outOf(s, i, name && name + '/'));
    if (isJpeg(s)) {
      const png = out.replace(/jpg$/, 'tmp.png');
      shot(s, picture, png); render.jpeg(png, out, LIMIT * .97); fs.unlinkSync(png); say(out);
    } else shot(s, picture, out);
    if (fs.statSync(out).size >= LIMIT) console.log('  over 2 MB: CurseForge will not take it');
  });
  if (!name) {
    readme(list);
    // pictures of an older gallery, once every new one is there
    const mine = new Set(list.map((s, i) => path.basename(outOf(s, i))));
    if (!missing.length) for (const f of fs.readdirSync(path.join(STORE, 'shots'))) if (/^\d\d-.*\.(png|jpg)$/.test(f) && !mine.has(f)) fs.unlinkSync(path.join(STORE, 'shots', f));
    for (const [, f] of read('curseforge.md').matchAll(/main\/(store\/shots\/[\w.-]+)/g)) if (!fs.existsSync(path.join(ROOT, f))) console.log(`curseforge.md: no picture ${f}`);
  }
  if (missing.length) console.log(`Not taken yet: ${[...new Set(missing)].join(', ')}`);
}

function collect() {
  const game = process.env.WOW_FOREVER || 'C:/Program Files (x86)/World of Warcraft/_forever_';
  const accounts = path.join(game, 'WTF/Account'), pictures = path.join(game, 'Screenshots');
  const when = t => { const m = /(\d\d)(\d\d)(\d\d)_(\d\d)(\d\d)(\d\d)/.exec(t); return m && Date.UTC(2000 + +m[3], m[1] - 1, +m[2], +m[4], +m[5], +m[6]); };
  const files = fs.readdirSync(pictures).filter(f => /^WoWScrnShot_.*\.(png|jpe?g)$/i.test(f));
  const log = [];
  for (const a of fs.readdirSync(accounts)) {
    const f = path.join(accounts, a, 'SavedVariables/Shards_Shots.lua');
    if (!fs.existsSync(f)) continue;
    for (const entry of fs.readFileSync(f, 'utf8').match(/\{[^{}]*\}/g) || []) {
      const time = /"?time"?\]?\s*=\s*"([^"]+)"/.exec(entry), name = /"?name"?\]?\s*=\s*"([\w-]+)"/.exec(entry);
      if (time && name) log.push({ time: when(time[1]), name: name[1] });
    }
  }
  if (!log.length) return console.log('No /shots take noted yet. The game writes its notes on /reload or logout.');
  fs.mkdirSync(RAW, { recursive: true });
  for (const e of log.sort((a, b) => a.time - b.time)) { // the last one of a scene wins
    const f = files.find(x => Math.abs(when(x) - e.time) <= 2000);
    if (!f) continue;
    const old = rawOf(e.name), to = path.join(RAW, e.name + path.extname(f).toLowerCase());
    if (old && old !== to) fs.unlinkSync(old);
    fs.copyFileSync(path.join(pictures, f), to); say(to);
  }
}

const args = process.argv.slice(3).filter(a => !a.startsWith('--only=')), cmd = process.argv[2];
if (cmd === 'logo') logo();
else if (cmd === 'banner') banners();
else if (cmd === 'shots') shots(args[0]);
else if (cmd === 'collect') collect();
else if (cmd === 'all') { collect(); shots(args[0]); if (!args[0]) banners(); }
else if (cmd === 'frame' && args[1]) shot({ frame: 'handheld', title: args[2], text: args[3] }, args[0], path.resolve(args[1]));
else { console.log('node scripts/store-art.js logo | banner | all [gallery] | collect | shots [gallery] | frame <picture> <out.png> [title] [text]'); process.exitCode = 1; }
