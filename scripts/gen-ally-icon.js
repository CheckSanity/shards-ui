// Generates the Shards UI "recent ally" chat icon: two filled figures (head
// and shoulders), the front one cut out of the back one by a small gap.
// White on transparent, 64x64, 32-bit TGA; the game tints it.
// Usage: node scripts/gen-ally-icon.js Shards/Media/Textures/Chat
const fs = require('fs');
const path = require('path');
const out = process.argv[2] || 'Shards/Media/Textures/Chat';
fs.mkdirSync(out, { recursive: true });
const S = 64;
const SS = 4; // 4x4 supersampling
const GAP = 3.5;

// signed distance (negative inside) to a figure: head disc + shoulders
// (the top half of an ellipse, flat bottom at `base`)
function figure(cx, headY, headR, bodyY, bodyR, base) {
  return (x, y) => {
    const head = Math.hypot(x - cx, y - headY) - headR;
    const nx = (x - cx) / bodyR, ny = (y - bodyY) / (bodyR * 0.95);
    let body = (Math.hypot(nx, ny) - 1) * bodyR;
    body = Math.max(body, y - base); // cut flat at the bottom
    return Math.min(head, body);
  };
}

const front = figure(40, 25, 9.5, 58, 18, 57);
const back = figure(22, 19, 8, 50, 15, 49);
const inside = (x, y) => front(x, y) <= 0 || (back(x, y) <= 0 && front(x, y) > GAP);

const header = Buffer.alloc(18);
header[2] = 2; header.writeUInt16LE(S, 12); header.writeUInt16LE(S, 14); header[16] = 32; header[17] = 0x08;
const data = Buffer.alloc(S * S * 4);
for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
  let hit = 0;
  for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
    if (inside(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS)) hit++;
  }
  const i = ((S - 1 - y) * S + x) * 4; // bottom-up rows
  data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = Math.round((hit / (SS * SS)) * 255);
}
fs.writeFileSync(path.join(out, 'ally.tga'), Buffer.concat([header, data]));
console.log('wrote', path.join(out, 'ally.tga'));
