// 从仓库根目录执行 node tools/art/bake_fc2_battle.cjs "<FC2 文件>" [--install]
// 仅使用 Node 内置库。先在 build/fc2-battle 下输出原条、上色条和全景，显式传 --install 才更新游戏。
'use strict';
const fs = require('node:fs'),
  zlib = require('node:zlib'),
  path = require('node:path'),
  crypto = require('node:crypto');
// 直接写 8 位 RGB PNG，避免调色板量化或导入外部绘图库。
function png(w, h, data) {
  const word = (n) => {
    let b = Buffer.alloc(4);
    b.writeUInt32BE(n >>> 0);
    return b;
  };
  function chunk(name, b) {
    const bytes = Buffer.concat([Buffer.from(name), b]);
    let crc = ~0;
    for (let v of bytes) {
      crc ^= v;
      for (let n = 0; n < 8; n++) crc = (crc >>> 1) ^ ((crc & 1) * 0xedb88320);
    }
    return Buffer.concat([word(b.length), bytes, word(~crc)]);
  }
  const px = Buffer.alloc(h * (1 + w * 3));
  let p = 0;
  for (let y = 0; y < h; y++) {
    p++;
    for (let x = 0; x < w; x++) {
      let c = typeof data === 'function' ? data(x, y) : data[y * w + x];
      px[p++] = c >> 16;
      px[p++] = c >> 8;
      px[p++] = c;
    }
  }
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', Buffer.concat([word(w), word(h), Buffer.from([8, 2, 0, 0, 0])])),
    chunk('IDAT', zlib.deflateSync(px, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

if (!process.argv[2] || process.argv[2].startsWith('--')) {
  console.error('用法：node tools/art/bake_fc2_battle.cjs "<FC2 原版文件>" [--install]');
  process.exit(1);
}
const raw = fs.readFileSync(process.argv[2]);
if (
  crypto.createHash('sha256').update(raw).digest('hex') !==
  '99ca1831810638f4260490c04d1c980f9b9bca9891b9782bdf8c8b99f6fea15a'
) {
  throw new Error('原版文件版本不符，请使用与 bake_fc2_tiles.gd 相同的文件。');
}
const rom = raw.subarray(16);
const output = path.resolve('build/fc2-battle');
const resource = path.resolve('assets/resources/Rom/Battle/Panoramas');
const palette = JSON.parse(fs.readFileSync('assets/resources/Rom/Indexed/palette.json', 'utf8')).colors.map(
  (n) => ((n & 255) << 16) | (n & 0xff00) | ((n >> 16) & 255),
);
const scenes = [
  ['Plains', 0x00],
  ['Hills', 0x01],
  ['Forest', 0x02],
  ['Water', 0x03],
  ['MountainPass', 0x06],
  ['City', 0x07],
  ['FortifiedCamp', 0x0b],
  ['Cave', 0x0e],
];
function write(name, w, h, pixels) {
  const dest = path.join(output, name + '.png');
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, png(w, h, pixels));
}

// FC2 战斗地图从屏页第 25 行起有三排 8×8 背景图块。偏移均不含 16 字节文件头。
// $A1CB 选横向区域，$DFEF / $E006 选 CHR 起点，$DFCA 装到 PPU 图块 $A4。
// 地图类别 $0C，32×32 元图块拆成 16×16 格，再用四张象限表取得图块。
function extract(id) {
  // 按图形区分，$06 是带门楼的关隘，$07 是连续雉堞的城墙。
  const rx = rom[0x521cb + id];
  const ptr = 0x65000 + 96 * 64 + rx * 2;
  const map = rom[ptr + 1] * 8192 + rom[ptr] * 72;
  const base = 0x28000 + rom[0x9dfef + id] + 256 * rom[0x9e006 + id];
  const p = 0x60000 + rom[0x6b820 + 0xc4 + id] + 256 * rom[0x6b900 + 0xc4 + id];
  if (rom[p] !== 5 || rom[p + 4] !== 255) throw new Error('战斗调色板异常 ' + id);
  const colors = [0x0f, ...rom.subarray(p + 1, p + 4)].map((v) => palette[v]);
  const pattern = new Uint8Array(256 * 24);
  for (let ty = 25; ty < 28; ty++)
    for (let tx = 0; tx < 32; tx++) {
      const x = tx >> 2,
        y = ty >> 2;
      const group = rom[map + y * 8 + x] | (((rom[map + 64 + y] >> (7 - x)) & 1) << 8);
      const block = rom[0x48000 + group * 4 + (ty & 2) + ((tx >> 1) & 1)];
      const tile = rom[0x48800 + block + 256 * ((ty & 1) * 2 + (tx & 1))];
      if (tile < 0xa4 || tile >= 0xda || (rom[0x48c00 + block] & 3) !== 1)
        throw new Error('战斗图块异常 ' + [id, tx, ty, tile]);
      const src = base + (tile - 0xa4) * 16;
      for (let r = 0; r < 8; r++)
        for (let i = 0; i < 8; i++) {
          const a = (rom[src + r] >> (7 - i)) & 1;
          const b = (rom[src + r + 8] >> (7 - i)) & 1;
          pattern[((ty - 25) * 8 + r) * 256 + tx * 8 + i] = a + 2 * b;
        }
    }
  return { pattern, original: Array.from(pattern, (index) => colors[index]) };
}

// 上色只读取当前格的两位索引、部件位置和邻近轮廓，不缩放、平滑或替换原图块。
const W = 1024,
  H = 270,
  LEFT = (W - 256) / 2;
const TOP = [11, 12, 9, 10, 12, 12, 12, 10];
// 关隘从屋顶让出五行给砖墙和门扇。天空取色、地面点纹与光照仍用原来的基准。
const PASS_RAISE = 5;
const stripTop = (t) => TOP[t] - (t === 4 ? PASS_RAISE : 0);
const mod = (a, m) => ((a % m) + m) % m;
const clamp = (a) => Math.max(0, Math.min(1, a));
function hash(x, y, seed = 0) {
  let n = Math.imul(x | 0, 0x1f1f1f1f) ^ Math.imul(y | 0, 0x6bc27969) ^ Math.imul(seed + 12, 0x3fe452ad);
  n = Math.imul(n ^ (n >>> 16), 0x45d9f3b);
  n = Math.imul(n ^ (n >>> 16), 0x45d9f3b);
  return ((n ^ (n >>> 16)) >>> 0) / 4294967296;
}
function noise(x, y, s = 0) {
  const i = Math.floor(x),
    j = Math.floor(y),
    u = x - i,
    v = y - j;
  const a = hash(i, j, s) * (1 - u) + hash(i + 1, j, s) * u;
  const b = hash(i, j + 1, s) * (1 - u) + hash(i + 1, j + 1, s) * u;
  return a * (1 - v) + b * v;
}
function blend(c, d, t) {
  t = clamp(t);
  const part = (k) => Math.round(((c >> k) & 255) * (1 - t) + ((d >> k) & 255) * t);
  return (part(16) << 16) | (part(8) << 8) | part(0);
}
function tint(c, f) {
  return f > 0 ? blend(c, 0xffebb2, f) : blend(c, 0x142039, -f);
}
const AIR = [
  [0x548bb3, 0x9bd9de, 0xfce9ba, 0x81b4aa, 0x528593],
  [0x9584a1, 0xf0ac83, 0xffe8ad, 0xc68972, 0x935c5a],
  null,
  [0x6284be, 0x9dd2e6, 0xffead6, 0x789abb, 0x50759a],
  [0x618aa9, 0xbbd5d1, 0xffe6b6, 0x82a3a6, 0x516c7e],
  [0x6993c4, 0xbad7dc, 0xffedcb, 0x92b3bc, 0x607a93],
  [0xaa6670, 0xf6a264, 0xffd588, 0xc07853, 0x7e4745],
];
// 单独保留无遮挡的云层，滚动时山脊、太阳和城楼始终在原位。
function clouds(t, x, y) {
  const [high, low, cloud] = AIR[t],
    d = y + TOP[t];
  const a = noise(x / 28, d / 4, t) * 0.78 + noise(x / 8, d / 2, t) * 0.22;
  const c = blend(high, low, (Math.floor(d / 3) * 3) / 15);
  return a > 0.6 && d > 2 ? blend(c, cloud, a > 0.73 ? 0.92 : a > 0.68 ? 0.72 : 0.46) : c;
}
function sky(t, x, y) {
  const [, , , far, near] = AIR[t],
    d = y + TOP[t];
  const rim = 2 + Math.floor(noise(x / 31, 3, t) * 12 + noise(x / 6, 7, t) * 3);
  const water = t === 3;
  const base = water ? 7 : t === 4 ? 14 : t === 5 ? 7 : t === 6 ? 13 : 10;
  if (y >= base - 1 - Math.floor(noise(x / 16, 1, t) * 4 + noise(x / 5, 3, t) * 3)) return near;
  if (y >= base - rim) return far;
  const sun = t === 1 || t === 6;
  if (sun && Math.hypot(x - (t === 6 ? 161 : 83), d - 10) < 6) return 0xffefb6;
  return clouds(t, x, y);
}
function cloth(x, y) {
  return x === 0 ? 0x57392d : y === 1 || y === 5 ? 0xffb34f : y < 4 ? 0xe64937 : 0xa62a33;
}
function stone(x, y, k) {
  const seed = hash((x + (y & 2 ? 2 : 0)) >> 2, y >> 1);
  const c = [0x233144, 0x536078, 0x3e4c60, 0x919ca1][k];
  return tint(c, seed > 0.81 ? 0.09 : seed < 0.2 ? -0.13 : 0);
}
function walls(t, x, y, k, u) {
  const pass = t === 4,
    dx = Math.abs(x - 127.5);
  if (pass) {
    if (y < 8 && dx <= 52 - y * 2) {
      if (y < 3 || dx > 40) return [0x172434, 0x465d69, 0x263649, 0x9fb1a2][k];
      if (y < 6) return [0x342438, 0xe6a94e, 0x9a422f, 0xd45d36][k];
      if (dx > 32 || (x & 15) > 10) return [0x451f27, 0xdf7440, 0x932d2c, 0xffc86c][k];
      return [0x261e2a, 0xffcf75, 0x902a28, 0xe4be85][k];
    }
    if (y < 8) return k === 3 ? 0xf0ead1 : skyline(t, u, y);
    if (dx < 40 && y < 13) {
      if (dx >= 32 || (x & 15) > 10) return [0x462431, 0xe97840, 0x952e29, 0xffc75e][k];
      return [0x252032, 0xffdf94, 0x962f28, 0xe3bc81][k];
    }
    if (y < 16 && (dx >= 48 || y < 13)) return k === 0 ? cloth((x % 8) - 1, y - 8) : skyline(t, u, y);
    if (dx >= 48) return [0x27354a, 0x637288, 0x475667, 0xb3af99][k];
    if (y < 16) return [0x292637, 0x6e695b, 0xa49776, 0xffdea0][k];
    if (y >= 17 && dx < Math.min(10, y - 14)) {
      if (y >= 19 && dx < Math.min(6, y - 16)) return [0x261c29, 0xd59053, 0x673334, 0xbd6740][k];
      return [0x513630, 0xa67854, 0xe2ae6f, 0xfdd494][k];
    }
  } else {
    const tower = x % 48 < 16 || x >= 240;
    if (y < (tower ? 5 : 8)) return k === 0 ? cloth((x % 8) - 1, y) : skyline(t, u, y);
    if (y < (tower ? 8 : 11)) return [0x29354b, 0x556179, 0x91846e, 0xe0c594][k];
    if (y >= 15 && dx < Math.min(10, 6 + (y - 15) * 2)) {
      if (y >= 17 && dx < Math.min(6, y - 13)) {
        return [dx < 1 ? 0x382130 : 0x44212b, 0xf6ba58, 0x993e32, 0xc65932][k];
      }
      return [0x362a36, 0xf3ca87, 0x9f7052, 0xeac086][k];
    }
  }
  return stone(u, y, k);
}
function campPole(x) {
  return [8, 72, 98, 146, 162, 184].find((p) => x >= p && x < p + (p % 16 === 2 ? 14 : 8));
}
function camp(x, y, k, u) {
  const fence = y >= 16 || (y >= 14 && k !== 1);
  if (x >= 114 && x <= 142 && y >= 9 && y < 14)
    return k === 1 ? sky(6, u, y) : [0x352139, 0, 0xffbd5d, 0xa4452c][k];
  if (fence) {
    const c = [0x35202a, 0x653130, 0xf7b557, 0x95512a][k];
    return tint(c, y > 20 ? -0.16 : hash(x >> 2, 7) * 0.14);
  }
  const pole = campPole(x);
  if (pole !== undefined && y < 14 && k !== 1) {
    if (x === pole) return 0x53322c;
    return k === 3 ? 0xffd265 : y < 5 ? 0xe64c26 : 0x9b2227;
  }
  return k === 1 ? sky(6, u, y) : [0x553240, 0, 0xffb251, 0xad5236][k];
}

function foliage(x, y, k) {
  const a = noise(x / 16, y / 8, 3),
    b = noise(x / 7, y / 7, 4);
  if (k === 1) return b < 0.42 ? 0x583c34 : b < 0.6 ? 0x855239 : 0xb57a48;
  if (k === 0) return y > 14 ? 0x142c32 : 0x163838;
  if (k === 2) return a > 0.64 ? 0xb3ce5e : a > 0.45 ? 0x81b948 : 0x529653;
  return a < 0.35 || y > 9 ? 0x225b4d : a < 0.55 ? 0x36794b : 0x488850;
}
function cliff(x, y, k) {
  const c = [0x15172c, 0xb49d8c, 0x505376, 0x2b304f][k];
  return tint(c, Math.round((noise(x / 11, y / 13, 4) - 0.62) * 4) * 0.085);
}
function paint(t, x, y, k, u = x) {
  const n = noise(u / 21, y / 6, t);
  switch (t) {
    case 0:
      if (k === 1) return sky(t, u, y);
      if (y < 8) return [0x1e5050, 0, 0x6c9e51, 0x377354][k];
      if (y < 13) return [0x254d3c, 0, n > 0.58 ? 0xcbce60 : 0x9dbd52, 0x618e46][k];
      return [0x255043, 0, n > 0.6 ? 0xb1bf56 : 0x97b645, n > 0.46 ? 0x598a3f : 0x40773e][k];
    case 1:
      if (k === 1) return sky(t, u, y);
      return tint([0x462d40, 0, 0xe6a058, 0x925040][k], n > 0.62 ? 0.13 : n < 0.35 ? -0.16 : 0);
    case 2:
      return foliage(u, y, k);
    case 3:
      if (y < 8) return k === 1 ? sky(t, u, y) : [0x32476a, 0, 0x4c7393, 0xf4e6d6][k];
      return [0x173e60, n > 0.45 ? 0x49b5bb : 0x3296ae, n > 0.55 ? 0x266b98 : 0x245984, 0xb8efe1][k];
    case 4:
    case 5:
      return walls(t, x, y, k, u);
    case 6:
      return camp(x, y, k, u);
    case 7:
      return cliff(u, y, k);
  }
}

// 横向选取完整的图块组。中心区直接拷贝上色结果，旁边不再出现第二座门。
function side(t, u) {
  if (u >= 0 && u < 256) return u;
  if (t === 4 || t === 6) return u < 0 ? mod(u, 64) : 192 + mod(u - 256, 64);
  if (t === 5) return u < 0 ? mod(u, 96) : 160 + mod(u - 256, 96);
  return mod(u, 256);
}
function ink(t, pattern) {
  return Array.from(pattern, (k, i) => paint(t, i % 256, i >> 8, k));
}

// 城楼的檐口沿用原图列距，额外的檐顶、雉堞和远山只填在天空一侧。
function pavilion(dx, h, width, decorated) {
  const d = Math.abs(dx),
    eave = width + 5;
  if (d > eave || h < 0) return null;
  const u = decorated
    ? [0x202339, 0x30445a, 0x496171, 0xe8ad56, 0x842d29, 0xffce72]
    : [0x3b455e, 0x52637b, 0x72869b, 0xe4bb8f, 0x8f5042, 0xc5a27d];
  const lift = Math.floor(4 * Math.pow(d / eave, 6));
  const ridge = 2 + Math.floor(6 * Math.pow(Math.max(0, d - width * 0.47) / (eave - width * 0.47), 0.7)) - lift;
  if (h < ridge) return h === ridge - 1 && d < width / 2 && d > width / 2 - 3 ? u[3] : null;
  if (h === ridge) return u[3];
  if (h <= 8 - lift) return (d + h * (dx < 0 ? -1 : 1)) % 4 === 0 ? u[2] : u[1];
  if (h <= 10 - lift) return h === 9 - lift ? u[0] : u[3];
  if (d > width) return null;
  if (h === 11 || h % 8 === 4) return u[0];
  return d % 6 === 1 ? u[5] : d % 6 <= 2 || h > 16 ? u[4] : u[1];
}
function skyline(t, u, y) {
  if (t === 5) {
    const x = u - 128;
    const roof = pavilion(x, y + TOP[t] - 1, 18, true) ?? pavilion(mod(x, 176) - 88, y + TOP[t] - 6, 10, false);
    if (roof !== null) return roof;
  }
  return sky(t, u, y);
}
function upper(t, u, y, k) {
  if (t === 2) return foliage(u, y + 4, k);
  if (t === 7) return cliff(u, y + 1, k);
  if (t === 4 && u > 66 && u < 190) {
    const dx = u - 128,
      d = Math.abs(dx);
    const edge = Math.floor(6 * (d / 62) ** 7);
    const ridge = -10 + Math.floor(Math.max(0, d - 34) * 0.39) - edge;
    if (y === ridge - 1 && d >= 31 && d < 35) return 0xdb923b;
    if (y === ridge && d < 59) return 0xffc369;
    if (y >= ridge + 1 && y < -2 - edge && d < 59) {
      const rib = mod(Math.round(dx * (1 - (y + 10) * 0.018)), 4);
      return [0x222e44, 0x54677a, 0x38485d, 0x29394f][rib];
    }
    if (y >= -2 - edge && d <= 60) {
      if (y === -2 - edge) return 0x182537;
      if (y === -1 - edge) return 0xd99a50;
      if (d <= 52 - y) return 0x462731;
    }
  }
  return skyline(t, u, y);
}
function backdrop(t, pattern, recolored) {
  const pixels = new Uint32Array(W * H);
  const top = stripTop(t);
  for (let x = 0; x < W; x++) {
    const u = x - LEFT,
      sx = side(t, u);
    for (let y = -top; y < 24; y++) {
      const idx = y < 0 ? (t === 2 ? (y + 17) % 8 : -y) * 256 + mod(sx + 11, 256) : y * 256 + sx;
      const k = pattern[idx];
      let c;
      if (y < 0) c = upper(t, u, y, k);
      else if (u === sx) c = recolored[idx];
      else c = paint(t, sx, y, k, u);
      pixels[(y + top) * W + x] = c;
      motionPixel(t, x, y, k, c);
    }
  }
  return pixels;
}

// 每张战场只烘焙远景的三条窄带。第一条 RGB 分别记录天空、可动幅度、旗面，
// 另两条是完整云层和移开旗面后露出的底景。树干、旗杆、墙体和地面不参与位移。
const BAND = Math.max(...TOP) + 24;
const AREA = W * BAND;
const motion = new Uint32Array(scenes.length * 3 * AREA);
function motionPixel(t, x, y, k, c) {
  const u = x - LEFT, sx = side(t, u), row = y + stripTop(t);
  const i = t * 3 * AREA + row * W + x;
  if (t === 0 && k !== 1 && y >= 7 && y < 21)
    motion[i] = Math.round(255 * clamp((21 - y) / 11)) << 8;
  if (t === 2 && k !== 1 && y < 13)
    motion[i] = Math.round(255 * clamp((13 - y) / 12)) << 8;
  if (t === 7 && k === 1) motion[i] = 0x00ff00;
  if (!AIR[t]) return;
  const cloud = clouds(t, u, y);
  motion[i + AREA] = cloud;
  let back = c;
  if (t >= 4 && t <= 6) {
    const campFlag = t === 6;
    const pole = campFlag ? campPole(sx) : sx - (sx % 8) + 1;
    const clothPixel = campFlag
      ? pole % 16 === 2 && sx > pole && y >= 0 && y < 14 && k !== 1
      : c === 0xffb34f || c === 0xe64937 || c === 0xa62a33;
    if (clothPixel) {
      back = skyline(t, u, y);
      motion[i + 2 * AREA] = back;
      motion[i] |= 0xff;
      // 给飘起和落下的旗边预留空间，避开墙垛、屋顶和木栅栏。
      const amplitude = Math.round(255 * (sx - pole) / (campFlag ? 13 : 5));
      const radius = campFlag ? 2 : 1;
      for (let dy = -radius; dy <= radius; dy++) {
        const h = y + dy;
        if (campFlag ? h >= 14 : h >= (t === 4 ? 16 : 8)) continue;
        motion[i + dy * W] |= amplitude << 8;
      }
    }
  }
  if (back === cloud) motion[i] |= 0xff0000;
}

// 战斗区只铺低对比底色。色对顺序与 scenes 一致，第一色用于远端交界，第二色用于场内。
// 不在阵位下画道路、道具或明显分块，照明与飘尘交给游戏。
const GROUND = [
  [0x476939, 0x60843e],
  [0x775137, 0x986844],
  [0x254735, 0x426842],
  [0x687164, 0x9b805d],
  [0x614735, 0x886042],
  [0x54504d, 0x7e7160],
  [0x693c2c, 0x965638],
  [0x242037, 0x38384b],
];
function floorFill(t, pixels) {
  const y0 = TOP[t] + 24;
  const [edge, base] = GROUND[t];
  for (let y = y0; y < H; y++) {
    const depth = y - y0;
    const flat = blend(edge, base, Math.min(1, depth / 9));
    // 8×8 内仅两个点，相邻点行错开四像素。底部循环的八行正好是一个完整周期。
    const offset = depth & 4;
    const dot = tint(flat, -0.065);
    for (let x = 0; x < W; x++) {
      pixels[y * W + x] = (depth & 3) === 1 && (x & 7) === 1 + offset ? dot : flat;
    }
  }
}

// FC2 画面在第 24 行截断。仅在条带下方补完建筑或地形的根部，再用很短的接触阴影收边。
// 所有取样都来自原图底边或它的上色结果，不覆盖原来的任意一行。
function footing(t, pattern, pixels) {
  const y0 = stripTop(t) + 24;
  for (let x = 0; x < W; x++) {
    const u = x - LEFT,
      sx = side(t, u),
      dx = Math.abs(u - 128);
    const k = pattern[23 * 256 + sx],
      last = pixels[(y0 - 1) * W + x];
    const n = noise(x / 9, 0, t),
      j = hash(x, 1, t);
    const at = (d) => W * (y0 + d) + x;
    function put(d, c) {
      pixels[at(d)] = c;
    }
    function fade(d, c, w) {
      put(d, blend(pixels[at(d)], c, w));
    }
    if (t === 0) {
      // 草叶尾端高度有别，密草逐次过渡到战斗区的稀疏点纹。
      const h = 1 + Math.floor(2 * n + 2 * j);
      for (let d = 0; d < h; d++) {
        const mask = pattern[256 * (22 - d) + mod(sx + d + 1, 256)];
        const c = mask === 0 ? 0x315b38 : mask === 2 ? 0x91a944 : 0x557736;
        fade(d, c, (h - d) / (h + 0.7));
      }
    } else if (t === 1) {
      // 沿两侧山坡接出低缓的碎石带，越接近场地，岩石的色差越小。
      const h = 2 + Math.floor(n * 3 + j * 1.5);
      for (let d = 0; d < h; d++) {
        const slope = k === 2 ? 1 : -1;
        const sample = pixels[(y0 - 1) * W + mod(x + slope * (d + 1), W)];
        fade(d, sample, (d === 0 ? 0.88 : 0.62) * (1 - d / h));
      }
      if (j < 0.12) fade(h, 0x5f3931, 0.33);
    } else if (t === 2) {
      const h = 2 + Math.floor(2 * n + j * 2);
      const trunk = k === 1,
        root = pattern[23 * 256 + mod(sx + 1, 256)] === 1 || pattern[23 * 256 + mod(sx - 1, 256)] === 1;
      for (let d = 0; d < h; d++) {
        let c = j + 0.54 * n > 0.9 ? 0x61813c : 0x193c31;
        if (trunk && d < 2) c = tint(last, -0.14 * d);
        else if (root && d === 1) c = 0x70482e;
        else if (root && d === 2) c = 0x382927;
        fade(d, c, 1 - d / h);
      }
      if (trunk || root) fade(3, 0x102d27, 0.48);
      else if (j > 0.77) {
        fade(2, 0x699044, 0.65);
        fade(3, 0x407041, 0.55);
      }
    } else if (t === 3) {
      // 收住最后一排浪花，用一两格湿沙接入后面的沙地。
      const h = 2 + Math.floor(2.9 * noise(x / 19, 0, 1) + 0.85 * n + 0.26 * j);
      for (let d = 0; d < h; d++) {
        const c = blend(k === 1 ? 0x459eab : 0x306d8a, 0x68a79c, (d + 1) / h);
        if (d === 1 && (x + 3) % 13 < 4) {
          put(d, 0x7cbcb5);
          continue;
        }
        put(d, c);
      }
      put(h - 1, j > 0.24 ? 0xcfe1ca : 0x9dc8b6);
      put(h, j > 0.68 ? 0xafab85 : 0x878d75);
      fade(h + 1, 0x796449, 0.62);
      fade(h + 2, 0x816844, 0.3);
    } else if (t === 4 || t === 5) {
      // 门洞最底行是竖条和门板，不能给它盖一条贯穿整幅的墙脚。
      const pass = t === 4,
        wall = pass ? 5 + PASS_RAISE : 4;
      const arch = u >= 117 && u <= 138;
      const door = u >= 122 && u <= 134;
      const base = pass ? 7 + PASS_RAISE : 5;
      const stud = pass ? 1 + Math.floor(PASS_RAISE / 2) : 1;
      if (arch) {
        for (let d = 0; d < base; d++) {
          let c = tint(last, pass ? (-0.3 * d) / (base - 1) : -0.06 * d);
          if (door) {
            if (pass) c = mod(u - 122, 3) === 0 ? 0x2d1d28 : 0x713837;
            else c = u === 122 || u === 128 ? 0x41202b : 0x8e372b;
            if (d === stud && (u === 126 || u === 130)) c = 0xe7ae52;
            if (d === base - 2) c = 0x321f29;
          }
          if (d === base - 1) c = door ? 0x997353 : 0x705447;
          put(d, c);
        }
        put(base, 0x433534);
        fade(base + 1, 0x453731, 0.55);
        fade(base + 2, 0x493a36, 0.19);
      } else {
        const onTower = pass ? sx >= 80 && sx < 176 : sx % 48 < 16 || sx >= 240;
        const h = wall + (onTower ? 1 : 0);
        for (let d = 0; d < h - 2; d++) {
          // 关隘按完整的两层错缝砖续画，避免灰缝垂直连成一线。
          const period = pass ? 4 : 2;
          const sy = y0 - period + (d % period);
          put(d, tint(pixels[sy * W + x], -0.1 - d * (pass ? 0.022 : 0.06)));
        }
        put(h - 2, (x & 7) === 0 ? 0x364052 : onTower ? 0x78756d : 0x616269);
        put(h - 1, 0x33333c);
        fade(h, 0x392d26, 0.65);
        fade(h + 1, 0x42322b, 0.23 + 0.18 * n);
        if (j < 0.15 && dx > 15) fade(h + 2, 0x614932, 0.35);
      }
    } else if (t === 6) {
      const gate = u >= 116 && u <= 139;
      const h = gate ? 4 : 2 + Math.floor(2 * hash((x + 1) >> 2, 2, 6));
      for (let d = 0; d < h; d++) {
        let c = tint(last, -0.14 * (d + 1));
        if (gate && d === 1) c = k === 0 ? 0x48282a : 0xbe743a;
        put(d, c);
      }
      fade(h, 0x342028, 0.83);
      fade(h + 1, 0x431f24, 0.34);
      if (!gate && j > 0.82) fade(h + 2, 0xc28b49, 0.32);
    } else {
      // 岩壁边缘保持深色，向外突出的一簇岩石逐渐没入地面。
      const h = 1 + Math.floor(n * 3 + j + (k === 0 ? 0 : 2));
      for (let d = 0; d < h; d++) {
        const c = d === 0 ? last : k === 0 ? 0x15172a : d === 1 ? 0x3f435b : 0x23243b;
        put(d, c);
      }
      fade(h, 0x121429, 0.78);
      fade(h + 1, 0x1e2033, 0.34);
    }
  }
}

const frames = scenes.map(([name, id], t) => {
  const { original, pattern } = extract(id);
  const plate = ink(t, pattern),
    p = backdrop(t, pattern, plate);
  floorFill(t, p);
  footing(t, pattern, p);
  // 最后核对每个原图像素，防止扩展覆盖原条。
  for (let i = 0; i < plate.length; i++) {
    const dst = (stripTop(t) + (i >> 8)) * W + LEFT + (i & 255);
    if (p[dst] !== plate[i]) throw new Error(name + ' 中心底景被覆盖 ' + i);
  }
  write('source/' + name, 256, 24, original);
  write('recolored/' + name, 256, 24, plate);
  write('panoramas/' + name, W, H, p);
  return { original, plate, p };
});
write('PanoramaMotion', W, BAND * 3 * scenes.length, motion);
write('strips', 1032, 8 * 56 - 8, (x, y) => {
  if (y % 56 >= 48 || (x >= 512 && x < 520)) return 0x151c28;
  const row = frames[Math.floor(y / 56)];
  return (x < 512 ? row.original : row.plate)[(y % 56 >> 1) * 256 + (x % 520 >> 1)];
});
write('overview', 968, 4 * (H + 8) - 8, (x, y) => {
  const cx = x % 488,
    cy = y % (H + 8);
  if (cx >= 480 || cy >= H) return 0x151c28;
  const frame = frames[Math.floor(y / (H + 8)) * 2 + Math.floor(x / 488)];
  return frame.p[cy * W + 272 + cx];
});
if (process.argv.includes('--install')) {
  fs.copyFileSync(path.join(output, 'PanoramaMotion.png'), path.join(resource, '..', 'PanoramaMotion.png'));
  for (const [name] of scenes) {
    fs.copyFileSync(path.join(output, 'panoramas', name + '.png'), path.join(resource, name + '.png'));
  }
}
console.log(
  '已验证 %d 条原始底景，中央 %d 个上色像素完整保留。',
  scenes.length,
  scenes.length * 256 * 24,
  output,
);
