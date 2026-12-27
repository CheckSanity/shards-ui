// Generates the Shards UI eye icons for the "always shown / fades when idle"
// buttons (chat, quest list, loot, meter): white line art on transparent,
// 64x64, 32-bit TGA, the same stroke as the other Chat\ icons. The game tints them.
//   eye     = an open eye (always shown)
//   eye-off = a closed eye with lashes (fades when idle)
//   trash   = a trash can (remove a row)
//   mi-performance = a pulse line (top menu: performance window)
// Usage: node scripts/gen-eye-icons.js Shards/Media/Textures/Chat
const fs = require('fs');
const path = require('path');
const out = process.argv[2] || 'Shards/Media/Textures/Chat';
fs.mkdirSync(out, { recursive: true });
const S = 64;
const SS = 4; // 4x4 supersampling for smooth edges
const STROKE = 2.1; // half the line width, in pixels

// distance to a segment
function segment(ax, ay, bx, by) {
  return (x, y) => {
    const dx = bx - ax, dy = by - ay;
    const t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)));
    return Math.hypot(x - (ax + dx * t), y - (ay + dy * t));
  };
}

// distance to a circular arc through (cx - a, y0) and (cx + a, y0) bulging by
// `sag` (negative: up, positive: down); the ends are round caps
function arc(cx, y0, a, sag) {
  const s = Math.abs(sag);
  const R = (a * a + s * s) / (2 * s);
  // circle centre: on the far side of the chord from the bulge
  const cy = sag < 0 ? y0 + (R - s) : y0 - (R - s);
  const half = Math.asin(a / R);          // half the arc's angle
  const mid = sag < 0 ? -Math.PI / 2 : Math.PI / 2; // y grows downwards
  return (x, y) => {
    let d = Math.atan2(y - cy, x - cx) - mid;
    while (d > Math.PI) d -= 2 * Math.PI;
    while (d < -Math.PI) d += 2 * Math.PI;
    if (Math.abs(d) <= half) return Math.abs(Math.hypot(x - cx, y - cy) - R);
    return Math.min(Math.hypot(x - (cx - a), y - y0), Math.hypot(x - (cx + a), y - y0)); // round caps
  };
}

const disc = (cx, cy, r) => (x, y) => Math.max(0, Math.hypot(x - cx, y - cy) - r);
const lines = (...fs) => (x, y) => Math.min(...fs.map((f) => f(x, y)));

function writeIcon(name, dist) {
  const header = Buffer.alloc(18);
  header[2] = 2; header.writeUInt16LE(S, 12); header.writeUInt16LE(S, 14); header[16] = 32; header[17] = 0x08;
  const data = Buffer.alloc(S * S * 4);
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    let hit = 0;
    for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
      if (dist(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS) <= STROKE) hit++;
    }
    const a = Math.round((hit / (SS * SS)) * 255);
    const row = S - 1 - y; // bottom-up rows
    const i = (row * S + x) * 4;
    data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = a;
  }
  fs.writeFileSync(path.join(out, name + '.tga'), Buffer.concat([header, data]));
  console.log('wrote', path.join(out, name + '.tga'));
}

// open eye: almond outline (two arcs meeting at the corners) and a solid pupil
writeIcon('eye', lines(
  arc(32, 32, 24, -14), // upper lid
  arc(32, 32, 24, 14),  // lower lid
  disc(32, 32, 7),
));

// closed eye: the lid drawn as a downward curve, lashes hanging from it
const lidY = 24, lidA = 24, lidSag = 11;
const lidR = (lidA * lidA + lidSag * lidSag) / (2 * lidSag);
const lidCy = lidY - (lidR - lidSag); // circle centre above the lid
function lash(deg, len) {
  const t = (deg * Math.PI) / 180;
  const sx = 32 + lidR * Math.sin(t), sy = lidCy + lidR * Math.cos(t);
  return segment(sx, sy, sx + len * Math.sin(t), sy + len * Math.cos(t));
}
writeIcon('eye-off', lines(
  arc(32, lidY, lidA, lidSag),
  lash(0, 9), lash(-26, 8), lash(26, 8), lash(-48, 7), lash(48, 7),
));

// trash can (remove a row): lid with a handle, a slightly tapered bin, two ribs
const poly = (...pts) => lines(...pts.slice(1).map((p, i) => segment(pts[i][0], pts[i][1], p[0], p[1])));
writeIcon('trash', lines(
  segment(11, 17, 53, 17),                         // lid
  poly([25, 17], [25, 10], [39, 10], [39, 17]),    // handle
  poly([16, 23], [19, 54], [45, 54], [48, 23]),    // bin
  segment(27, 29, 27.5, 47), segment(37, 29, 36.5, 47), // ribs
));

// pulse line (the performance window's button in the top menu)
writeIcon('mi-performance', poly([7, 34], [19, 34], [27, 12], [38, 52], [45, 34], [57, 34]));
