// Generates the Shards UI role icons (group frames): plain filled white shapes
// on transparent, 64x64, 32-bit TGA. The game tints and sizes them.
//   tank   = a shield        healer = a plus        leader = a crown
// Damage dealers get no icon (docs/GROUP_FRAMES.md).
// Usage: node scripts/gen-role-icons.js Shards/Media/Textures/Roles
const fs = require('fs');
const path = require('path');
const out = process.argv[2] || 'Shards/Media/Textures/Roles';
fs.mkdirSync(out, { recursive: true });
const S = 64;
const SS = 4; // 4x4 supersampling for smooth edges

// rounded rectangle, filled
function rrect(x0, y0, x1, y1, r) {
  const cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, hx = (x1 - x0) / 2 - r, hy = (y1 - y0) / 2 - r;
  return (x, y) => {
    const qx = Math.abs(x - cx) - hx, qy = Math.abs(y - cy) - hy;
    return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r <= 0;
  };
}

// heater shield: flat top with soft corners, straight sides, curving to a point
function shield(cx, top, halfW, shoulder, bottom, corner) {
  const topBox = rrect(cx - halfW, top, cx + halfW, shoulder + corner * 2, corner);
  return (x, y) => {
    if (y < top || y > bottom) return false;
    if (y <= shoulder) return topBox(x, y);
    const t = (y - shoulder) / (bottom - shoulder); // 0 at the shoulder, 1 at the point
    const hw = halfW * Math.pow(1 - t * t, 0.75);
    return Math.abs(x - cx) <= hw;
  };
}

const union = (...fs) => (x, y) => fs.some((f) => f(x, y));

function writeIcon(name, inside) {
  const header = Buffer.alloc(18);
  header[2] = 2; header.writeUInt16LE(S, 12); header.writeUInt16LE(S, 14); header[16] = 32; header[17] = 0x08;
  const data = Buffer.alloc(S * S * 4);
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    let cov = 0;
    for (let sy = 0; sy < SS; sy++) for (let sx = 0; sx < SS; sx++) {
      if (inside(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS)) cov++;
    }
    const row = S - 1 - y; // TGA origin bottom-left
    const i = (row * S + x) * 4;
    data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = Math.round((cov / (SS * SS)) * 255);
  }
  fs.writeFileSync(path.join(out, name + '.tga'), Buffer.concat([header, data]));
}

// crown: a band with three points (the middle one taller)
function crown() {
  const band = rrect(10, 40, 54, 54, 3);
  const tri = (cx, top, half) => (x, y) => y >= top && y <= 42 && Math.abs(x - cx) <= half * (y - top) / (42 - top);
  return union(band, tri(14, 16, 8), tri(32, 8, 10), tri(50, 16, 8));
}

writeIcon('tank', shield(32, 8, 21, 30, 58, 5));
writeIcon('leader', crown());
writeIcon('healer', union(rrect(8, 23, 56, 41, 4), rrect(23, 8, 41, 56, 4)));
console.log('role icons written to', out);
