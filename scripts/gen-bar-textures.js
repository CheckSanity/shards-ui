// Generates the Shards UI bar-effect pieces as 32-bit TGA: white pixels, the
// shape lives in alpha (the game tints, sizes and moves them).
//   bar-blob    soft oval pool of light (mana)
//   bar-streak  thin line fading in from the left (energy gusts)
//   bar-spark   small soft dot (rage embers)
//   bar-heat    glow rising from the bottom (rage)
//   bar-sweep   soft vertical band (health sweep)
//   bar-edge    glow for the bar's leading edge
//   bar-glow    light growing towards the right: behind a cast bar's edge
//   spot        a round soft spot: the dark behind the character
//   pill        capsule for tabs and chips
//   shadow      soft falloff, drawn in 8 pieces around frames (Theme:CreateShadow)
// Usage: node scripts/gen-bar-textures.js Shards/Media/Textures
const fs = require('fs');
const path = require('path');
const out = process.argv[2];

function writeTGA(name, W, H, alphaFn) {
  const header = Buffer.alloc(18);
  header[2] = 2; header.writeUInt16LE(W, 12); header.writeUInt16LE(H, 14); header[16] = 32; header[17] = 0x08;
  const data = Buffer.alloc(W * H * 4);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    // u, v in 0..1, v = 0 at the top of the image
    const a = Math.max(0, Math.min(1, alphaFn((x + 0.5) / W, (y + 0.5) / H)));
    const i = ((H - 1 - y) * W + x) * 4; // TGA rows run bottom-up
    data[i] = 255; data[i + 1] = 255; data[i + 2] = 255; data[i + 3] = Math.round(a * 255);
  }
  fs.writeFileSync(path.join(out, name + '.tga'), Buffer.concat([header, data]));
}
const smooth = (t) => { t = Math.max(0, Math.min(1, t)); return t * t * (3 - 2 * t); };

writeTGA('bar-blob', 128, 64, (u, v) => {
  const d = Math.hypot((u - 0.5) * 2, (v - 0.5) * 2);
  return Math.pow(smooth(1 - d), 1.6);
});
writeTGA('bar-streak', 128, 8, (u, v) => {
  const across = Math.exp(-Math.pow((v - 0.5) / 0.22, 2));
  const along = Math.pow(u, 1.5) * smooth((1 - u) / 0.08); // fades in, soft head
  return across * along;
});
writeTGA('bar-spark', 16, 16, (u, v) => smooth(1 - Math.hypot((u - 0.5) * 2, (v - 0.5) * 2)));
writeTGA('bar-heat', 8, 64, (u, v) => Math.pow(v, 1.8));
writeTGA('bar-sweep', 64, 8, (u) => Math.pow(Math.sin(Math.PI * u), 2));
writeTGA('bar-edge', 32, 8, (u) => Math.exp(-Math.pow((u - 0.5) / 0.18, 2)));
writeTGA('bar-glow', 64, 8, (u) => Math.pow(u, 1.9));
writeTGA('spot', 128, 128, (u, v) => Math.pow(smooth(1 - Math.hypot((u - 0.5) * 2, (v - 0.5) * 2)), 0.8));
console.log('written to', out);

// pill: a capsule for tabs and chips; drawn as left cap / middle / right cap
// (texcoords 0-.25, .25-.75, .75-1) so it stretches to any width
writeTGA('pill', 64, 32, (u, v) => {
  const x = u * 64, y = v * 32, r = 16;
  const cx = Math.max(r, Math.min(64 - r, x));
  const d = Math.hypot(x - cx, y - 16) - (r - 0.5);
  return Math.max(0, Math.min(1, 0.5 - d));
});

// shadow: soft falloff around a square corner, for Theme:CreateShadow. The
// game draws it as 8 pieces OUTSIDE the frame (corners: the four quadrants,
// edges: the centre row / column stretched), so nothing sits under the
// frame and see-through panels stay clear. Alpha 1 at the frame edge, 0 at
// the outer edge; the game sizes the extent and tints the strength.
writeTGA('shadow', 64, 64, (u, v) => {
  const dx = Math.max(0, Math.abs(u - 0.5) * 2 - 0) * 32; // 0 at the centre line, 32 at the image edge
  const dy = Math.max(0, Math.abs(v - 0.5) * 2 - 0) * 32;
  const d = Math.min(1, Math.hypot(dx, dy) / 32);
  return Math.pow(smooth(1 - d), 1.6);
});
