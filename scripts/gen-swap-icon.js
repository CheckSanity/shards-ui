// Generates the Shards UI "swap" icon (our window / Blizzard's): two thin arrows, one to
// the right over one to the left. White on transparent, 64x64, 32-bit TGA; the game tints it.
// Usage: node scripts/gen-swap-icon.js Shards/Media/Textures/Chat
const fs = require('fs');
const path = require('path');
const out = process.argv[2] || 'Shards/Media/Textures/Chat';
const S = 64, SS = 4, HALF = 2.9; // half the line's width

const arrow = (y, tail, tip, back) => [[tail, y, tip, y], [tip, y, tip + back, y - 11], [tip, y, tip + back, y + 11]];
const lines = [...arrow(21, 9, 55, -11), ...arrow(43, 55, 9, 11)];

function dist(px, py, [x1, y1, x2, y2]) {
  const dx = x2 - x1, dy = y2 - y1;
  const t = Math.max(0, Math.min(1, ((px - x1) * dx + (py - y1) * dy) / (dx * dx + dy * dy)));
  return Math.hypot(px - x1 - t * dx, py - y1 - t * dy);
}

const header = Buffer.alloc(18);
header[2] = 2; header.writeUInt16LE(S, 12); header.writeUInt16LE(S, 14); header[16] = 32; header[17] = 0x08;
const data = Buffer.alloc(S * S * 4);
for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
  let hit = 0;
  for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
    if (lines.some((l) => dist(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS, l) <= HALF)) hit++;
  }
  const i = ((S - 1 - y) * S + x) * 4; // bottom-up rows
  data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = Math.round((hit / (SS * SS)) * 255);
}
fs.writeFileSync(path.join(out, 'swap.tga'), Buffer.concat([header, data]));
console.log('wrote', path.join(out, 'swap.tga'));
