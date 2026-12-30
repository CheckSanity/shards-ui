// Generates the Shards UI emote icons: white line drawings on transparent,
// 64x64, 32-bit TGA (the game tints and sizes them).
// Usage: node scripts/gen-emote-icons.js Shards/Media/Textures/Emotes
const fs = require('fs');
const path = require('path');
let out = process.argv[2];
fs.mkdirSync(out, { recursive: true });
const S = 64;
const DEG = Math.PI / 180;

// ---- signed-distance shapes (image space, y down) --------------------------
const disc = (cx, cy, r) => (x, y) => Math.hypot(x - cx, y - cy) - r;
const ring = (cx, cy, r, w) => (x, y) => Math.abs(Math.hypot(x - cx, y - cy) - r) - w / 2;
function seg(ax, ay, bx, by, w) {
  return (x, y) => {
    const px = x - ax, py = y - ay, dx = bx - ax, dy = by - ay;
    const t = Math.max(0, Math.min(1, (px * dx + py * dy) / (dx * dx + dy * dy)));
    return Math.hypot(px - dx * t, py - dy * t) - w / 2;
  };
}
// arc from angle a0 to a1 (degrees, 0 = right, 90 = down)
function arc(cx, cy, r, a0, a1, w) {
  return (x, y) => {
    let a = Math.atan2(y - cy, x - cx) / DEG;
    while (a < a0) a += 360;
    if (a <= a1) return Math.abs(Math.hypot(x - cx, y - cy) - r) - w / 2;
    const e = (ang) => [cx + r * Math.cos(ang * DEG), cy + r * Math.sin(ang * DEG)];
    const [x0, y0] = e(a0), [x1, y1] = e(a1);
    return Math.min(Math.hypot(x - x0, y - y0), Math.hypot(x - x1, y - y1)) - w / 2;
  };
}
// filled lower half-disc (an open, laughing mouth)
const halfDisc = (cx, cy, r) => (x, y) => Math.max(Math.hypot(x - cx, y - cy) - r, cy - y);
// filled heart
function heart(cx, cy, s) {
  return (x, y) => {
    const u = (x - cx) / s, v = -(y - cy) / s + 0.25;
    const q = Math.pow(u * u + v * v - 1, 3) - u * u * v * v * v;
    return q <= 0 ? -1 : 1;
  };
}
// filled drop pointing up
function drop(cx, cy, r) {
  const d = disc(cx, cy, r);
  return (x, y) => {
    if (y < cy && y > cy - r * 2.1) {
      const half = r * (y - (cy - r * 2.1)) / (r * 2.1);
      if (Math.abs(x - cx) <= half) return -1;
    }
    return d(x, y);
  };
}
const union = (...fs) => (x, y) => Math.min(...fs.map((f) => f(x, y)));

function writeIcon(name, shape) {
  const header = Buffer.alloc(18);
  header[2] = 2; header.writeUInt16LE(S, 12); header.writeUInt16LE(S, 14); header[16] = 32; header[17] = 0x08;
  const data = Buffer.alloc(S * S * 4);
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    // 4x supersampling for smooth edges
    let cov = 0;
    for (let sy = 0; sy < 2; sy++) for (let sx = 0; sx < 2; sx++) {
      const d = shape(x + 0.25 + sx * 0.5, y + 0.25 + sy * 0.5);
      cov += Math.max(0, Math.min(1, 0.5 - d));
    }
    const row = S - 1 - y; // TGA origin bottom-left
    const i = (row * S + x) * 4;
    data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = Math.round((cov / 4) * 255);
  }
  fs.writeFileSync(path.join(out, name + '.tga'), Buffer.concat([header, data]));
}

// ---- line icons (one stroke width, round ends) -------------------------------
const W = 4;
function rrect(x0, y0, x1, y1, r, w) { // rounded-rectangle outline
  const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, hx = (x1 - x0) / 2 - r, hy = (y1 - y0) / 2 - r;
  return (x, y) => {
    const qx = Math.abs(x - cx) - hx, qy = Math.abs(y - cy) - hy;
    const d = Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
    return Math.abs(d) - w / 2;
  };
}
const capsule = (ax, ay, bx, by, r) => (x, y) => Math.abs(seg(ax, ay, bx, by, 2 * r)(x, y)) - W / 2;
const face = ring(32, 32, 24, W);
const dots = union(disc(24, 27, 2.6), disc(40, 27, 2.6));
const smile = arc(32, 33, 10, 30, 150, W);
const frown = arc(32, 50, 9, 225, 315, W);
const heartLine = union(arc(23.5, 26, 8.5, 150, 360, W), arc(40.5, 26, 8.5, 180, 390, W),
  seg(16.1, 30.3, 32, 49, W), seg(47.9, 30.3, 32, 49, W));
const hand = union(rrect(20, 28, 42, 54, 8, W), seg(23, 30, 23, 15, W), seg(29, 28, 29, 10, W),
  seg(35, 28, 35, 12, W), seg(41, 33, 41, 18, W));
const z = (x, y, s) => union(seg(x, y, x + s, y, W * 0.85), seg(x + s, y, x, y + s, W * 0.85), seg(x, y + s, x + s, y + s, W * 0.85));

const icons = {
  hi: union(rrect(7, 9, 57, 45, 10, W), seg(18, 45, 13, 56, W), seg(13, 56, 28, 45, W),
    seg(22, 19, 22, 35, W), seg(32, 19, 32, 35, W), seg(22, 27, 32, 27, W), seg(42, 26, 42, 35, W), disc(42, 19.5, 2.4)),
  wave: union(hand, arc(32, 30, 27, 300, 330, W), arc(32, 30, 27, 210, 240, W)),
  bye: union(hand, seg(6, 22, 12, 24, W), seg(4, 32, 11, 32, W), seg(6, 42, 12, 40, W)),
  laugh: union(face, arc(24, 30, 4.5, 200, 340, W), arc(40, 30, 4.5, 200, 340, W),
    seg(21, 36, 43, 36, W), arc(32, 36, 11, 0, 180, W)),
  cheer: union(seg(10, 54, 22, 26, W), seg(10, 54, 38, 42, W), seg(22, 26, 38, 42, W),
    seg(38, 12, 38, 18, W), seg(48, 20, 54, 16, W), seg(44, 30, 52, 30, W),
    disc(30, 10, 2.4), disc(54, 40, 2.4), disc(50, 8, 2.4)),
  thanks: heartLine,
  dance: union(seg(24, 46, 24, 14, W), seg(46, 40, 46, 10, W), seg(24, 14, 46, 10, W), seg(24, 21, 46, 17, W),
    ring(19, 46, 5, W), ring(41, 40, 5, W)),
  spit: union(arc(32, 40, 12, -30, 210, W), seg(21.6, 34, 32, 10, W), seg(42.4, 34, 32, 10, W)),
  cry: union(face, seg(20, 27, 28, 27, W), seg(36, 27, 44, 27, W), frown, drop(24, 39, 3)),
  angry: union(face, dots, frown, seg(19, 19, 28, 23, W), seg(45, 19, 36, 23, W)),
  sleep: union(z(10, 34, 16), z(32, 20, 12), z(48, 8, 9)),
  shrug: union(face, dots, arc(27, 41, 5, 200, 340, W), arc(37, 39, 5, 20, 160, W)),
  gasp: union(face, dots, ring(32, 41, 5.5, W)),
  // a hen from the side: comb, beak, tail, legs
  chicken: union(arc(30, 34, 16, 0, 150, W), seg(46, 34, 46, 18, W), arc(39, 18, 7, 180, 360, W), seg(32, 18, 30, 26, W),
    seg(30, 26, 20, 27, W), seg(20, 27, 9, 18, W), seg(9, 18, 16.1, 42, W), seg(47, 19, 56, 22, W), seg(56, 22, 47, 26, W),
    disc(40, 19, 2.2), seg(36, 10, 35, 5, W), seg(42, 10, 44, 5, W), seg(26, 50, 26, 59, W), seg(35, 50, 35, 59, W)),
  // a wink and a small heart by the lips
  kiss: union(face, disc(24, 27, 2.6), seg(36, 27, 44, 27, W), arc(30, 37, 3.2, 270, 450, W * 0.85),
    arc(30, 43.4, 3.2, 270, 450, W * 0.85), heart(43, 41, 4.6)),
  // two hands and the sound between them
  applaud: union(capsule(14, 48, 23, 29, 7.5), capsule(50, 48, 41, 29, 7.5), seg(32, 5, 32, 14, W), seg(17, 8, 21, 15, W),
    seg(47, 8, 43, 15, W)),
  // a bent arm
  flex: union(seg(14, 12, 24, 12, W), seg(24, 12, 25, 22, W), seg(25, 22, 21, 25, W), seg(21, 25, 24, 37, W), seg(14, 12, 9, 40, W),
    arc(37, 36, 13, 180, 330, W), arc(33, 37, 24, 5, 170, W), seg(48.3, 29.5, 57, 39, W)),
  // an open mouth with fangs
  roar: union(face, seg(19, 19, 27, 23, W), seg(45, 19, 37, 23, W), rrect(20, 30, 44, 47, 7, W),
    seg(27, 31, 29, 37, W * 0.85), seg(37, 31, 35, 37, W * 0.85)),
  // a hand to the brow
  salute: union(ring(28, 35, 19, W), disc(22, 34, 2.6), disc(34, 34, 2.6), arc(28, 38, 7, 30, 150, W),
    capsule(40, 24, 55, 14, 4.5)),
  // someone bent at the waist
  bow: union(ring(15, 27, 7, W), seg(24, 22, 40, 18, W), arc(40, 26, 8, 270, 360, W), seg(48, 26, 48, 56, W),
    seg(30, 22, 27, 40, W), seg(40, 56, 48, 56, W)),
  // a steam engine
  train: union(seg(10, 28, 38, 28, W), seg(10, 28, 10, 46, W), seg(10, 46, 54, 46, W), seg(38, 14, 38, 46, W),
    seg(35, 14, 57, 14, W), seg(54, 14, 54, 46, W), seg(18, 28, 18, 18, W), seg(14, 18, 22, 18, W), seg(43, 24, 49, 24, W),
    ring(19, 51, 5, W), ring(33, 51, 5, W), ring(47, 51, 5, W), disc(20, 9, 2.6), disc(28, 6, 2.2)),
  launcher: union(face, dots, smile),
};
for (const [name, shape] of Object.entries(icons)) writeIcon(name, shape);

// chat icons, same line style: node scripts/gen-emote-icons.js <emotesDir> <chatDir>
if (process.argv[3]) {
  out = process.argv[3];
  fs.mkdirSync(out, { recursive: true });
  const chatIcons = {
    copy: union(rrect(22, 22, 54, 54, 6, W), seg(10, 40, 10, 16, W), seg(10, 16, 16, 10, W), seg(16, 10, 40, 10, W)),
    // the one close button (skin kit)
    close: union(seg(17, 17, 47, 47, W), seg(47, 17, 17, 47, W)),
    // about the same (sidegrade): two short level lines
    equal: union(seg(18, 25, 46, 25, W * 1.1), seg(18, 39, 46, 39, W * 1.1)),
    // direction to a quest objective (rotated in game; points up at 0)
    arrow: (x, y) => { const half = Math.max(0, (y - 10) / 44 * 18); const inTri = Math.min(half - Math.abs(x - 32), y - 10, 54 - y); const notch = (54 - y) - (18 - Math.abs(x - 32)) * (10 / 18); return -Math.min(inTri, notch); },
    // check mark (checkboxes, menus) and the map's full screen / window toggle
    check: union(seg(15, 34, 27, 46, W * 1.15), seg(27, 46, 50, 19, W * 1.15)),
    maximize: union(seg(12, 24, 12, 12, W), seg(12, 12, 24, 12, W), seg(52, 24, 52, 12, W), seg(52, 12, 40, 12, W),
      seg(12, 40, 12, 52, W), seg(12, 52, 24, 52, W), seg(52, 40, 52, 52, W), seg(52, 52, 40, 52, W)),
    minimize: union(seg(26, 14, 26, 26, W), seg(26, 26, 14, 26, W), seg(38, 14, 38, 26, W), seg(38, 26, 50, 26, W),
      seg(26, 50, 26, 38, W), seg(26, 38, 14, 38, W), seg(38, 50, 38, 38, W), seg(38, 38, 50, 38, W)),
    down: union(seg(32, 12, 32, 48, W), seg(18, 36, 32, 50, W), seg(46, 36, 32, 50, W)),
    // chat: pinned (always shown) / unpinned (fades when idle)
    pin: union(rrect(22, 8, 42, 18, 3, W), seg(25, 18, 22, 32, W), seg(39, 18, 42, 32, W),
      seg(16, 32, 48, 32, W), seg(32, 32, 32, 56, W)),
    'pin-off': union(rrect(22, 8, 42, 18, 3, W), seg(25, 18, 22, 32, W), seg(39, 18, 42, 32, W),
      seg(16, 32, 48, 32, W), seg(32, 32, 32, 56, W), seg(8, 56, 56, 8, W)),
    // a chevron to open / fold a roll card
    chevron: union(seg(18, 26, 32, 40, W), seg(32, 40, 46, 26, W)),
    // top strip menu groups
    'menu-character': union(ring(32, 20, 9, W), arc(32, 54, 20, 200, 340, W), seg(14, 54, 50, 54, W)),
    'menu-world': union(ring(32, 32, 22, W), seg(10, 32, 54, 32, W), arc(54, 32, 26, 145, 215, W), arc(10, 32, 26, 325, 395, W)),
    'menu-social': union(ring(23, 25, 7, W), arc(23, 55, 14, 205, 335, W), ring(42, 21, 7, W), arc(42, 51, 14, 205, 335, W)),
    'menu-system': union(ring(32, 32, 14, W), ring(32, 32, 5, W), ...Array.from({ length: 8 }, (_, i) => {
      const a = i * Math.PI / 4; return seg(32 + Math.cos(a) * 17, 32 + Math.sin(a) * 17, 32 + Math.cos(a) * 21, 32 + Math.sin(a) * 21, 7);
    })),
    // minimap: mail (an envelope) and the calendar
    'mm-mail': union(rrect(8, 16, 56, 48, 4, W), seg(9, 18, 32, 36, W), seg(55, 18, 32, 36, W)),
    'mm-calendar': union(rrect(10, 14, 54, 54, 5, W), seg(10, 25, 54, 25, W), seg(22, 7, 22, 18, W), seg(42, 7, 42, 18, W),
      disc(22, 35, 3), disc(32, 35, 3), disc(42, 35, 3), disc(22, 45, 3), disc(32, 45, 3)),
    // friends: whisper (a speech bubble) and invite
    whisper: union(rrect(10, 13, 54, 43, 5, W), seg(22, 43, 22, 54, W), seg(22, 54, 34, 43, W)),
    plus: union(seg(32, 15, 32, 49, W * 1.15), seg(15, 32, 49, 32, W * 1.15)),
    'mm-more': union(disc(18, 32, 4.5), disc(32, 32, 4.5), disc(46, 32, 4.5)),
    // loot window filters
    'loot-all': union(seg(14, 20, 50, 20, W), seg(14, 32, 50, 32, W), seg(14, 44, 50, 44, W)),
    'loot-mine': union(ring(32, 22, 9, W), arc(32, 56, 19, 200, 340, W)),
    'loot-group': union(ring(23, 25, 7, W), arc(23, 55, 14, 205, 335, W), ring(42, 21, 7, W), arc(42, 51, 14, 205, 335, W)),
    // money: a stack of coins beside one coin (rows, collapsed line)
    'loot-money': union(rrect(8, 40, 38, 52, 6, W), rrect(8, 26, 38, 38, 6, W), rrect(8, 12, 38, 24, 6, W),
      ring(46, 40, 12, W), disc(46, 40, 3.4)),
    // a filled coin for amounts (tinted gold / silver / copper in game)
    coin: (x, y) => Math.max(disc(32, 32, 26)(x, y), -ring(32, 32, 17, 4)(x, y)),
    'loot-rolls': union(rrect(13, 13, 51, 51, 9, W), disc(23, 23, 3.4), disc(32, 32, 3.4), disc(41, 41, 3.4)),
  };
  for (const [name, shape] of Object.entries(chatIcons)) writeIcon(name, shape);

  // ---- top strip menu: solid glyphs with cut-outs (they're shown at ~17 px,
  // where 1 px lines blur; solid shapes stay readable) -------------------------
  const box = (x0, y0, x1, y1, r = 0) => (x, y) => {
    const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, hx = (x1 - x0) / 2 - r, hy = (y1 - y0) / 2 - r;
    const qx = Math.abs(x - cx) - hx, qy = Math.abs(y - cy) - hy;
    return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
  };
  const poly = (...pts) => (x, y) => { // signed distance to a polygon
    let d = Infinity, s = 1;
    for (let i = 0, j = pts.length - 1; i < pts.length; j = i, i++) {
      const [ax, ay] = pts[i], [bx, by] = pts[j];
      const ex = bx - ax, ey = by - ay, wx = x - ax, wy = y - ay;
      const t = Math.max(0, Math.min(1, (wx * ex + wy * ey) / (ex * ex + ey * ey)));
      d = Math.min(d, Math.hypot(wx - ex * t, wy - ey * t));
      const c1 = y >= ay, c2 = y < by, c3 = ex * wy > ey * wx;
      if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) s = -s;
    }
    return s * d;
  };
  const cut = (a, ...bs) => (x, y) => Math.max(a(x, y), ...bs.map((b) => -b(x, y)));
  const inter = (...fs) => (x, y) => Math.max(...fs.map((f) => f(x, y)));
  const grow = (f, d) => (x, y) => f(x, y) - d;
  const rot = (f, cx, cy, deg) => (x, y) => {
    const a = -deg * DEG, dx = x - cx, dy = y - cy;
    return f(cx + dx * Math.cos(a) - dy * Math.sin(a), cy + dx * Math.sin(a) + dy * Math.cos(a));
  };
  const GAP = 3.5, F = 6;
  const bust = (cx, hy, hr, by, br, bottom) => union(disc(cx, hy, hr), inter(disc(cx, by, br), box(0, 0, 64, bottom)));
  const front = bust(25, 25, 8.5, 60, 18, 56);
  const knobs = [[16, 40], [32, 20], [48, 44]].map(([x, y]) => disc(x, y, 6.5));
  const menuIcons = {
    'mi-character': bust(32, 19, 10.5, 60, 22, 56),
    // skill levels: three rising bars
    'mi-skills': union(box(9, 34, 21, 56, 3), box(26, 20, 38, 56, 3), box(43, 8, 55, 56, 3)),
    'mi-professions': rot(union(box(16, 8, 48, 22, 3), box(28.5, 20, 35.5, 58, 3.5)), 32, 32, 40),
    'mi-spellbook': cut(box(14, 8, 50, 56, 5), box(19, 0, 22.5, 64),
      poly([35, 17], [38.5, 27.5], [46, 31], [38.5, 34.5], [35, 45], [31.5, 34.5], [24, 31], [31.5, 27.5])),
    'mi-talents': union(disc(32, 50, 8), disc(12, 18, 6.5), disc(52, 18, 6.5), disc(32, 11, 6.5),
      seg(32, 50, 12, 18, 5), seg(32, 50, 52, 18, 5), seg(32, 50, 32, 11, 5)),
    'mi-achievement': union(inter(disc(32, 10, 19), box(0, 10, 64, 64)), box(12, 8, 52, 14, 2),
      arc(13, 19, 6.5, 90, 270, 5), arc(51, 19, 6.5, -90, 90, 5), box(28.5, 26, 35.5, 46), box(19, 44, 45, 54, 3)),
    'mi-quest': cut(box(14, 8, 50, 56, 6), seg(32, 18, 32, 34, 7), disc(32, 45, 4.4)),
    'mi-social': union(front, cut(bust(42, 19, 7.5, 50, 15, 50), grow(front, GAP))),
    'mi-guild': union(seg(10, 10, 54, 10, F), cut(poly([16, 12], [48, 12], [48, 55], [32, 44], [16, 55]),
      poly([32, 20], [39, 28], [32, 36], [25, 28]))),
    'mi-lfg': union(ring(27, 27, 13.5, 7.5), seg(37, 37, 52, 52, 9)),
    'mi-pvp': union(seg(11, 11, 51, 51, 6.5), seg(36, 52, 52, 36, F), seg(53, 11, 13, 51, 6.5), seg(12, 36, 28, 52, F)),
    'mi-collections': union(box(9, 9, 30, 30, 5), box(34, 9, 55, 30, 5), box(9, 34, 30, 55, 5), rrect(35.5, 35.5, 53.5, 53.5, 5, 3.5)),
    'mi-map': cut(union(poly([9, 15], [24, 9], [24, 49], [9, 55]), poly([24, 9], [40, 15], [40, 55], [24, 49]),
      poly([40, 15], [55, 9], [55, 49], [40, 55])), box(22.2, 0, 25.8, 64), box(38.2, 0, 41.8, 64)),
    'mi-store': rot(cut(grow(poly([6, 32], [20, 17], [58, 17], [58, 47], [20, 47]), 1.5), disc(21, 32, 4.5)), 32, 32, -45),
    'mi-help': cut(disc(32, 32, 25), arc(32, 25, 8.5, 180, 405, 6.5), seg(38, 31, 32, 36, 6.5), seg(32, 36, 32, 38, 6.5),
      disc(32, 46.5, 4)),
    'mi-menu': union(box(10, 13, 54, 21, 4), box(10, 28, 54, 36, 4), box(10, 43, 54, 51, 4)),
    'mi-bags': union(arc(32, 21, 10, 180, 360, F), cut(box(11, 20, 53, 57, 9), seg(11, 33, 53, 33, GAP)), box(28, 36, 36, 43, 2)),
    'mi-settings': union(...knobs, cut(union(seg(16, 9, 16, 55, 4.5), seg(32, 9, 32, 55, 4.5), seg(48, 9, 48, 55, 4.5)),
      ...knobs.map((k) => grow(k, GAP)))),
    'mi-reputation': cut(grow(poly([13, 11], [51, 11], [51, 31], [32, 55], [13, 31]), 1.5),
      seg(22, 25, 32, 35, 5), seg(32, 35, 42, 25, 5)),
    // a paw: the pad and four toes
    'mi-pet': union(grow(poly([23, 47], [32, 38], [41, 47], [38, 53], [26, 53]), 6),
      rot(box(8, 24, 20, 39, 6), 14, 31.5, -22), rot(box(17, 9, 29, 26, 6), 23, 17.5, -10),
      rot(box(35, 9, 47, 26, 6), 41, 17.5, 10), rot(box(44, 24, 56, 39, 6), 50, 31.5, 22)),
    // a coin in front of a short stack
    'mi-currency': union(cut(union(box(7, 44, 35, 55, 5.5), box(7, 31, 35, 42, 5.5), box(7, 18, 35, 29, 5.5)),
      grow(disc(42, 36, 17), GAP)), cut(disc(42, 36, 17), ring(42, 36, 9, 4))),
    // pet mood: a face, tinted by the mood in game
    'pet-happy': cut(disc(32, 32, 26), disc(23.5, 25, 4), disc(40.5, 25, 4), arc(32, 34, 11, 25, 155, 5.5)),
    'pet-content': cut(disc(32, 32, 26), disc(23.5, 25, 4), disc(40.5, 25, 4), seg(22, 42, 42, 42, 5.5)),
    'pet-unhappy': cut(disc(32, 32, 26), disc(23.5, 25, 4), disc(40.5, 25, 4), arc(32, 52, 11, 215, 325, 5.5)),
  };
  for (const [name, shape] of Object.entries(menuIcons)) writeIcon(name, shape);

  // ---- loot roll buttons, same solid style (shown at ~16 px): need is a die
  // tilted a little, greed two coins, the front one ringed, pass a disc
  // with a cross cut out. Each fills about the same area so none looks louder.
  const rollIcons = {
    'roll-need': rot(cut(box(10, 10, 54, 54, 9), disc(21.5, 21.5, 5), disc(32, 32, 5), disc(42.5, 42.5, 5),
      disc(42.5, 21.5, 5), disc(21.5, 42.5, 5)), 32, 32, -12),
    'roll-greed': union(cut(disc(25, 39, 19), grow(disc(39, 25, 19), GAP)), cut(disc(39, 25, 19), ring(39, 25, 11.5, 4))),
    'roll-pass': cut(disc(32, 32, 25), seg(23, 23, 41, 41, 7), seg(41, 23, 23, 41, 7)),
  };
  for (const [name, shape] of Object.entries(rollIcons)) writeIcon(name, shape);
  console.log('chat icons written to', out);
}
console.log('icons written to', out);
