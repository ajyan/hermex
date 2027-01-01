// The painter her room's things share: a solid, given as a distance, is painted in soft steps of three colors, with a
// shadow side, the dark where things meet, and its shadow on the floor. By day the light is the window's, from the
// upper left; by night it is the lamp's, from the right. One unit is 20 of the room picture's points.
const Solids = (() => {
  const { abs, min, max, sqrt, sin, cos, atan2, hypot, floor, exp, PI } = Math;
  const clamp = (v, a = 0, b = 1) => max(a, min(b, v)), mixN = (a, b, t) => a + (b - a) * t;
  const ease = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
  const smin = (a, b, k) => { const h = max(k - abs(a - b), 0) / k; return min(a, b) - h * h * k / 4; };
  const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const blend = (a, b, t) => [0, 1, 2].map(i => a[i] + (b[i] - a[i]) * t);

  // Value noise, for grain and thread.
  const hash = (x, y, z) => { let h = (x * 374761393 + y * 668265263 + z * 1440662683) | 0; h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296; };
  const noise = (x, y, z) => {
    const i = floor(x), j = floor(y), k = floor(z), s = t => t * t * (3 - 2 * t), u = s(x - i), v = s(y - j), w = s(z - k);
    const at = (a, b) => mixN(hash(i + a, j + b, k), hash(i + a, j + b, k + 1), w);
    return mixN(mixN(at(0, 0), at(1, 0), u), mixN(at(0, 1), at(1, 1), u), v);
  };

  // The solids. Each returns the nearer of two distances and remembers which part it was.
  const pick = (a, b, id) => { if (b < a) { Solids.part = id; return b; } return a; };
  const boxD = (x, y, z, a, b, c, r = 0) => { const p = abs(x) - a + r, q = abs(y) - b + r, s = abs(z) - c + r; return hypot(max(p, 0), max(q, 0), max(s, 0)) + min(max(p, q, s), 0) - r; };
  const canD = (x, y, z, rad, h, r = 0) => { const p = hypot(x, z) - rad + r, q = abs(y) - h + r; return hypot(max(p, 0), max(q, 0)) + min(max(p, q), 0) - r; };
  const eggD = (x, y, z, a, b, c) => { const k = hypot(x / a, y / b, z / c), g = hypot(x / a / a, y / b / b, z / c / c); return g < 1e-9 ? -min(a, b, c) : k * (k - 1) / g; };
  const rodD = (x, y, z, ax, ay, az, bx, by, bz, r0, r1) => {
    const px = x - ax, py = y - ay, pz = z - az, ex = bx - ax, ey = by - ay, ez = bz - az, t = clamp((px * ex + py * ey + pz * ez) / (ex * ex + ey * ey + ez * ez));
    return hypot(px - ex * t, py - ey * t, pz - ez * t) - mixN(r0, r1, t);
  };
  // A cushion with the flat outline `edge` (a distance, negative inside), `deep` at its thickest.
  const cushion = (edge, z, wide, deep) => { const q = max(edge + wide, 0) / wide, k = hypot(q, z / deep); return (k - 1) * min(wide, deep) * 0.8; };

  const turn = (a, b, t) => [a * cos(t) - b * sin(t), a * sin(t) + b * cos(t)];

  // The room's own moonlight (`moonlit` in world.js), and the lamp's warm side over it.
  const moonlight = a => [a[0] * 0.36 + 10, a[1] * 0.34 + 8, a[2] * 0.54 + 24];
  const nearLamp = a => [min(255, a[0] * 0.95 + 14), a[1] * 0.82 + 10, a[2] * 0.58 + 18]; // on what stands close to it
  const lamplight = a => [min(255, a[0] * 0.92 + 14), a[1] * 0.68 + 8, a[2] * 0.5 + 14];


  // One ray after another over a picture `wide` by `high` pixels. The caller says where each pixel is.
  //   distance(x, y, z)       the solid, standing on y 0; it calls pick() to say which part is nearest
  //   paint(x, y, z, part)    { ramp: three colors, shift, shine, gloss, floor: how light its darkest is at night }, and for a lamp's shade { lit: [edge, middle] }
  //   light(x, y, z)          where the light is from there, and how strong: [x, y, z, 0...1]
  //   floor(x, z)             how much of its shadow the floor takes there, 0...1
  //   under(x, z)             the wide soft shadow under a large thing
  // `fill` is how much of the lamp's light the room throws back onto a thing's far side at night.
  // `sharp` is how hard the edge of a shadow is, `reach` how far one falls.
  function render({ wide, high, at, distance: D, paint, light, floor, night, spread = 2, under = () => 0, sharp = 9, reach = 2.6, fill = 0 }) {
    const tilt = 0.2, ct = cos(tilt), st = sin(tilt), out = new Uint8ClampedArray(wide * high * 4);
    const near = (x, y, z) => { // how open the place is to the sky: 0 in a corner, 1 in the clear
      return (nx, ny, nz) => { let o = 0, k = 1; for (let i = 1; i <= 5; i++) { const h = 0.05 * i * (1 + i * 0.12); o += (h - D(x + nx * h, y + ny * h, z + nz * h)) * k; k *= 0.72; } return clamp(1 - 1.5 * o); };
    };
    const shade = (x, y, z, lx, ly, lz, sharp) => { let s = 1, t = 0.03; for (let i = 0; i < 34 * reach / 2.6 && t < reach; i++) { const d = D(x + lx * t, y + ly * t, z + lz * t); s = min(s, sharp * d / t); if (s < 0.002) return 0; t += clamp(d, 0.018, 0.16); } return clamp(s); };
    const see = (sx, sy) => { // one ray: premultiplied colour and cover
      const oy = sy * ct + 4 * st, oz = -sy * st + 4 * ct; // from the eye's plane, looking a little down
      let t = 1.6;
      for (let i = 0; i < 150 && t < 6.9; i++) {
        const y = oy - st * t, z = oz - ct * t, d = D(sx, y, z);
        if (d < 0.0012) {
          const id = Solids.part, x = sx, e = 0.0022, [lx, ly, lz, strength] = light(x, y, z);
          let nx = D(x + e, y, z) - D(x - e, y, z), ny = D(x, y + e, z) - D(x, y - e, z), nz = D(x, y, z + e) - D(x, y, z - e); const n = hypot(nx, ny, nz) || 1; nx /= n; ny /= n; nz /= n;
          const p = paint(x, y, z, id), lit = nx * lx + ny * ly + nz * lz, open = near(x, y, z)(nx, ny, nz);
          if (night && p.lit) return [...blend(rgb(p.lit[0]), rgb(p.lit[1]), ease(0, 0.95, nz)), 1];
          const key = clamp(lit * 1.15 + 0.12) * shade(x + nx * 0.012, y + ny * 0.012, z + nz * 0.012, lx, ly, lz, sharp);
          const sky = 0.5 + 0.5 * ny, foots = ease(0, 0.24, y) * 0.35 + 0.65;
          let tone = clamp((0.16 + key * 0.68 + sky * 0.16) * mixN(0.52, 1, open) * foots + p.shift);
          // Three tones, with soft steps between them, as the hills and the leaves have.
          tone = mixN(tone, ease(0.12, 0.44, tone) * 0.5 + ease(0.5, 0.92, tone) * 0.5, 0.55);
          if (night) tone = mixN(tone, 1, p.floor || fill * 0.3);
          const [dark, mid, light3] = p.ramp.map(rgb);
          let c = tone < 0.5 ? blend(dark, mid, tone * 2) : blend(mid, light3, tone * 2 - 1);
          const hx = lx, hy = ly + st, hz = lz + ct, hn = hypot(hx, hy, hz), spec = max(0, (nx * hx + ny * hy + nz * hz) / hn) ** (p.gloss * 2) * p.shine * key;
          if (night) c = blend(blend(moonlight(c), moonlight(blend(mid, light3, 0.6)), 0.3), (fill ? nearLamp : lamplight)(blend(mid, c, 0.7)), mixN(fill, 1, clamp(key * 1.15)) * 0.8 * strength);
          c = blend(c, night ? [255, 214, 150] : [255, 252, 240], clamp(spec) * (night ? 0.7 * strength : 0.85));
          return [c[0], c[1], c[2], 1];
        }
        t += d * 0.8;
      }
      // The floor: darkest where something touches it, then a short shadow away from the light, and the wide soft one
      // that a large thing keeps `under` it.
      const g = oy / st, x = sx, z = oz - ct * g, room = floor(x, z);
      if (room <= 0) return [0, 0, 0, 0];
      const [lx, ly, lz] = light(x, 0, z);
      const d = max(D(x, 0.01, z), 0), touch = exp(-d * 15) * 0.62, cast = exp(-max(D(x + lx * 0.3, ly * 0.3, z + lz * 0.3), 0) * 6) * exp(-d * 2.2) * 0.4;
      const a = clamp(1 - (1 - touch) * (1 - cast) * (1 - under(x, z))) * room * (night ? 0.95 : 0.8);
      const tint = night ? [26, 16, 38] : [92, 52, 40];
      return [tint[0] * a, tint[1] * a, tint[2] * a, a];
    };
    for (let j = 0; j < high; j++) for (let i = 0; i < wide; i++) {
      const sum = [0, 0, 0, 0];
      for (let a = 0; a < spread; a++) for (let b = 0; b < spread; b++) {
        const c = see(...at(i + (a + 0.5) / spread, j + (b + 0.5) / spread));
        for (let k = 0; k < 4; k++) sum[k] += c[k];
      }
      const place = (j * wide + i) * 4, cover = sum[3];
      if (cover) for (let k = 0; k < 3; k++) out[place + k] = sum[k] / cover;
      out[place + 3] = cover / spread ** 2 * 255;
    }
    return out;
  }

  return { part: 0, clamp, mixN, ease, smin, blend, noise, pick, boxD, canD, eggD, rodD, cushion, turn, render };
})();
if (typeof module !== 'undefined') module.exports = Solids;
