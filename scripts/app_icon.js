// The app's icon: a chemist's bill with a capsule before it. This file is the
// drawing; it writes every icon file of every device:
//
//   node scripts/app_icon.js
//
// It needs Playwright with Chromium. Small sizes are drawings of their own
// (fewer, larger parts, edges on whole pixels): a large one made small would
// be a blur on the taskbar. The same mark in one colour, for inside the app,
// is lib/presentation/widgets/brand_mark.dart.
const fs = require('fs'), path = require('path'), zlib = require('zlib'), { chromium } = require('playwright');
const root = path.join(__dirname, '..');
const f=v=>String(Math.round(v*100)/100);
// ── shapes
function plateShape(m,k=0.2237){const s=1024-2*m,r=s*k,P=(X,Y)=>f(X)+','+f(Y);
  const TL=(a,b)=>P(m+a*r,m+b*r),TR=(a,b)=>P(m+s-a*r,m+b*r),BR=(a,b)=>P(m+s-a*r,m+s-b*r),BL=(a,b)=>P(m+a*r,m+s-b*r);
  const A=[[1.52866483,0],[1.08849323,0],[0.86840689,0],[0.66993427,0.065496],[0.63149399,0.074911],[0.37282392,0.16905899],[0.16906013,0.37282401],[0.07491176,0.63149399],[0,0.86840701],[0,1.08849299],[0,1.52866483]];
  const corner=(F,fwd)=>{const q=(fwd?A:[...A].reverse()).map(([a,b])=>F(a,b));return `L${q[0]} C${q[1]} ${q[2]} ${q[3]} L${q[4]} C${q[5]} ${q[6]} ${q[7]} C${q[8]} ${q[9]} ${q[10]} `};
  // Every corner walked clockwise.
  const rev=F=>{const q=[...A].reverse().map(([a,b])=>F(a,b));return `L${q[0]} C${q[1]} ${q[2]} ${q[3]} C${q[4]} ${q[5]} ${q[6]} L${q[7]} C${q[8]} ${q[9]} ${q[10]} `};
  return 'M'+TL(1.52866483,0)+' '+corner(TR,true)+rev(BR)+corner(BL,true)+rev(TL)+'Z';}
function rounded(pts,radius){let d='';const n=pts.length;for(let i=0;i<n;i++){const a=pts[(i+n-1)%n],b=pts[i],c=pts[(i+1)%n],r=typeof radius==='function'?radius(i):radius;
  const to=(u,v)=>{const L=Math.hypot(v[0]-u[0],v[1]-u[1]),k=Math.min(r,L/2)/L;return [u[0]+(v[0]-u[0])*k,u[1]+(v[1]-u[1])*k]};
  const p=to(b,a),q=to(b,c);d+=(i?'L':'M')+f(p[0])+','+f(p[1])+' Q'+f(b[0])+','+f(b[1])+' '+f(q[0])+','+f(q[1])+' ';}return d+'Z';}
/** Paper with a torn edge below. */
function bill(x0,x1,top,bottom,teeth,deep,corner,soft){const w=(x1-x0)/teeth,p=[[x0,top],[x1,top],[x1,bottom-deep]];
  for(let i=0;i<teeth;i++){const x=x1-w*i;p.push([x-w/2,bottom]);p.push([x-w,bottom-deep]);}
  return rounded(p,i=>i<2?corner:(i===2||i===p.length-1?0.01:soft));}
function plus(cx,cy,l,t,r,inner=5){const h=l/2,q=t/2;return rounded([[-q,-h],[q,-h],[q,-q],[h,-q],[h,q],[q,q],[q,h],[-q,h],[-q,q],[-h,q],[-h,-q],[-q,-q]].map(([x,y])=>[cx+x,cy+y]),i=>[2,5,8,11].includes(i)?inner:r);}
const bar=(x,y,w,h,c)=>`<rect x="${f(x)}" y="${f(y)}" width="${f(w)}" height="${f(h)}" rx="${f(h/2)}" fill="${c}"/>`;
const DEFS=`<defs>
<linearGradient id="bg" x1="0.10" y1="0" x2="0.82" y2="1"><stop offset="0" stop-color="#2AC488"/><stop offset="0.46" stop-color="#0E815C"/><stop offset="1" stop-color="#05362B"/></linearGradient>
<radialGradient id="light" cx="0.34" cy="-0.06" r="0.85"><stop offset="0" stop-color="#C4FFE2" stop-opacity="0.34"/><stop offset="1" stop-color="#C4FFE2" stop-opacity="0"/></radialGradient>
<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.26"/><stop offset="0.3" stop-color="#fff" stop-opacity="0.04"/><stop offset="1" stop-color="#fff" stop-opacity="0.05"/></linearGradient>
<linearGradient id="paper" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="0.6" stop-color="#F9FDFB"/><stop offset="1" stop-color="#D3EADE"/></linearGradient>
<linearGradient id="ink" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#14946B"/><stop offset="1" stop-color="#07573F"/></linearGradient>
<linearGradient id="amber" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFD56B"/><stop offset="0.5" stop-color="#FFB637"/><stop offset="1" stop-color="#F98E1D"/></linearGradient>
<linearGradient id="shell" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="0.55" stop-color="#F7FBF9"/><stop offset="1" stop-color="#C9DFD4"/></linearGradient>
<filter id="far" x="-50%" y="-50%" width="200%" height="210%"><feDropShadow dx="0" dy="30" stdDeviation="28" flood-color="#021C16" flood-opacity="0.45"/></filter>
<filter id="near" x="-50%" y="-50%" width="200%" height="210%"><feDropShadow dx="0" dy="12" stdDeviation="15" flood-color="#04261E" flood-opacity="0.5"/></filter>
<filter id="soft" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy="12" stdDeviation="12" flood-color="#000" flood-opacity="0.3"/></filter></defs>`;
const LINES='#A7D5BF';
function plate(m,k){const p=plateShape(m,k);return `<path d="${p}" fill="url(#bg)"/><path d="${p}" fill="url(#light)"/><path d="${p}" fill="none" stroke="url(#edge)" stroke-width="5"/>`;}
const square='<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#light)"/>';
function capsule(cx,cy,l,w,{ring=0,rich=true}={}){const x=cx-l/2,y=cy-w/2,r=w/2;
  const body=`<rect x="${f(x)}" y="${f(y)}" width="${f(l)}" height="${f(w)}" rx="${f(r)}" fill="url(#shell)"/><path d="M${f(cx)},${f(y)} H${f(x+l-r)} A${f(r)},${f(r)} 0 0 1 ${f(x+l-r)},${f(y+w)} H${f(cx)} Z" fill="url(#amber)"/>`;
  const around=ring?`<rect x="${f(x-ring)}" y="${f(y-ring)}" width="${f(l+2*ring)}" height="${f(w+2*ring)}" rx="${f(r+ring)}" fill="#0A6146"/>`:'';
  const shine=`<path d="M${f(x+r*0.88)},${f(y+w*0.215)} H${f(x+l-r*0.95)}" stroke="#fff" stroke-width="${f(w*0.112)}" stroke-linecap="round" opacity="0.9"/>`;
  return `<g transform="rotate(-45 ${f(cx)} ${f(cy)})">${around}${rich?`<g filter="url(#near)">${body}</g><rect x="${f(cx)}" y="${f(y)}" width="13" height="${f(w)}" fill="#8A4300" opacity="0.16"/>${shine}`:body}</g>`;}
/** Bill and capsule as they stand on the plate at a large size. */
const group=`<g filter="url(#far)"><path d="${bill(196,664,150,862,6,52,62,12)}" fill="url(#paper)"/></g><path d="${plus(430,364,256,94,22)}" fill="url(#ink)"/>${bar(260,556,240,42,LINES)}${bar(260,642,152,42,LINES)}${bar(260,728,100,42,LINES)}<g filter="url(#far)">${capsule(652,686,462,226)}</g>`;
/** For small sizes: fewer and larger parts, their edges on whole pixels. */
function small(px){const e=1024/px,g=v=>v*e; // drawn in pixels
  const D={16:{x:[2,10],y:[1,14],plus:[6,6],at:[6,5],teeth:2,deep:1.4,cap:[11,11,8.4,4.6],ring:0.9,corner:1.2},
           20:{x:[3,13],y:[2,18],plus:[8,2],at:[8,7],teeth:3,deep:1.6,cap:[13.4,13.6,10,5.6],ring:1,corner:1.6},
           24:{x:[3,15],y:[2,21],plus:[8,2],at:[9,8],teeth:3,deep:2,cap:[16,16.4,12,6.4],ring:1.1,corner:2,lines:[[5,14,4,2]]}}[px];
  if(!D)return null;
  const t=px===16?2:px===20?2:px===24?2:3;
  const [cx,cy,l,w]=D.cap;
  return `<path d="${bill(g(D.x[0]),g(D.x[1]),g(D.y[0]),g(D.y[1]),D.teeth,g(D.deep),g(D.corner),g(0.3))}" fill="#fff"/><path d="${plus(g(D.at[0]),g(D.at[1]),g(D.plus[0]),g(t),g(0.35),0.01)}" fill="#0B7352"/>${(D.lines||[]).map(([x,y,w,h])=>bar(g(x),g(y),g(w),g(h),LINES)).join('')}${capsule(g(cx),g(cy),g(l),g(w),{ring:g(D.ring),rich:false})}`;}
/** Between the two: snapped to pixels, two or three lines, a thin dark edge round the capsule. */
function middle(px){const e=1024/px,s=v=>Math.round(v/e)*e,x0=s(176),x1=s(660),top=s(112),bottom=s(884),mid=(x0+x1)/2;
  let l=Math.round(264/e);let t=Math.round(98/e);if((l-t)%2)l++;const wide=Math.round((x1-x0)/e);if((wide-l)%2){l+=1;if((l-t)%2)t+=1;}
  const cy=s(112+0.30*772)+(l%2?e/2:0),h=Math.max(1,Math.round(48/e))*e,left=s(248),y1=s(572),gap=Math.max(2,Math.round(94/e))*e;
  return `<path d="${bill(x0,x1,top,bottom,px<40?4:5,56,64,10)}" fill="url(#paper)"/><path d="${plus(mid,cy,l*e,t*e,16,2)}" fill="url(#ink)"/>${bar(left,y1,s(240),h,LINES)}${bar(left,y1+gap,s(150),h,LINES)}${bar(left,y1+2*gap,s(86),h,LINES)}${capsule(664,696,484,240,{ring:px<44?30:24,rich:false})}`;}
const svg=(body,px)=>`<svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 1024 1024" style="display:block">${DEFS}${body}</svg>`;
/** The icon for a screen, [px] wide, with see-through corners. */
function icon(px) {
  const whole = small(px);
  if (whole) return svg(plate(0, 0.22) + whole, px);
  if (px <= 48) return svg(plate(0, 0.222) + middle(px), px);
  if (px < 64) return svg(plate(1024 / px, 0.222) + middle(px), px);
  return svg(plate(Math.round(px * 0.027) * 1024 / px) + group, px);
}
/** All of it, shrunk to [k] and put in the middle: for a device that cuts its own shape out of it. */
const inMiddle = (body, k) => `<g transform="translate(512 512) scale(${k}) translate(-519 -521)">${body}</g>`;
/** The mark in one colour. */
const mono = `<mask id="cut"><rect width="1024" height="1024" fill="#fff"/><path d="${plus(430, 364, 256, 94, 22)}" fill="#000"/>${bar(260, 560, 240, 52, '#000')}${bar(260, 662, 130, 52, '#000')}${tilted(652, 686, 462, 226, 40, '#000')}</mask>
<mask id="hollow"><rect width="1024" height="1024" fill="#fff"/>${half(652, 686, 462, 226, 40)}</mask>
<path d="${bill(196, 664, 150, 862, 6, 52, 62, 12)}" fill="#fff" mask="url(#cut)"/><g mask="url(#hollow)">${tilted(652, 686, 462, 226, 0, '#fff')}</g>`;
function tilted(cx, cy, l, w, more, c) {
  return `<rect transform="rotate(-45 ${cx} ${cy})" x="${cx - l / 2 - more}" y="${cy - w / 2 - more}" width="${l + 2 * more}" height="${w + 2 * more}" rx="${w / 2 + more}" fill="${c}"/>`;
}
/** The inside of its lower half. */
function half(cx, cy, l, w, wall) {
  const r = w / 2 - wall, x = cx - l / 2 + wall, y = cy - r;
  return `<path transform="rotate(-45 ${cx} ${cy})" d="M${cx - wall * 0.5},${y} H${x + r} A${r},${r} 0 0 0 ${x + r},${y + 2 * r} H${cx - wall * 0.5} Z" fill="#000"/>`;
}

// Android shows a circle of 72 out of 108 and may cut anywhere outside 66.
const cut = 0.64;
const pictures = {
  // see-through corners
  icon: (px) => icon(px),
  // a Mac icon stands smaller, over its shadow
  mac: (px) => px < 128 ? icon(px) : svg(`<g filter="url(#soft)">${plate(100)}</g><g transform="translate(512 512) scale(0.87) translate(-512 -512)">${group}</g>`, px),
  square: (px) => svg(square + group, px),
  whole: (px) => svg(square + inMiddle(group, cut * 1.08), px),
  behind: (px) => svg(square, px),
  before: (px) => svg(inMiddle(group, cut), px),
  mono: (px) => svg(inMiddle(mono, cut), px),
};

const files = [];
const add = (name, kind, px, solid) => files.push({ name, kind, px, solid });
const res = 'android/app/src/main/res/';
for (const [d, k] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  add(`${res}mipmap-${d}/ic_launcher.png`, 'icon', 48 * k);
  add(`${res}drawable-${d}/ic_launcher_background.png`, 'behind', 108 * k, true);
  add(`${res}drawable-${d}/ic_launcher_foreground.png`, 'before', 108 * k);
  add(`${res}drawable-${d}/ic_launcher_monochrome.png`, 'mono', 108 * k);
}
const apple = 'Assets.xcassets/AppIcon.appiconset/';
for (const px of [16, 32, 64, 128, 256, 512, 1024]) add(`macos/Runner/${apple}app_icon_${px}.png`, 'mac', px);
for (const name of fs.readdirSync(path.join(root, 'ios/Runner', apple)).filter((n) => n.endsWith('.png'))) {
  const [, side, times] = name.match(/Icon-App-([\d.]+)x[\d.]+@(\d)x/);
  add(`ios/Runner/${apple}${name}`, 'square', Math.round(side * times), true);
}
add('web/favicon.png', 'icon', 32);
for (const px of [192, 512]) {
  add(`web/icons/Icon-${px}.png`, 'icon', px);
  add(`web/icons/Icon-maskable-${px}.png`, 'whole', px, true);
}
// Every size Windows asks for: title bar, taskbar and desktop, at 100 to 200 %.
const windows = [16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256];

/** A PNG as small as it goes; without see-through parts, which an iPhone icon may not have, if it is [solid]. */
function png(px, rgba, solid) {
  const n = solid ? 3 : 4, row = px * n, raw = Buffer.alloc(px * row), out = Buffer.alloc(px * (row + 1));
  for (let i = 0, o = 0; i < rgba.length; i += 4, o += n) rgba.copy(raw, o, i, i + n);
  for (let y = 0; y < px; y++) {
    let best = Infinity;
    for (let kind = 0; kind < 5; kind++) {
      const line = Buffer.alloc(row + 1);
      line[0] = kind;
      let sum = 0;
      for (let x = 0; x < row; x++) {
        const at = y * row + x, a = x < n ? 0 : raw[at - n], b = y ? raw[at - row] : 0, c = x < n || !y ? 0 : raw[at - row - n];
        const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
        const guess = [0, a, b, (a + b) >> 1, pa <= pb && pa <= pc ? a : pb <= pc ? b : c][kind];
        const v = (line[x + 1] = raw[at] - guess);
        sum += Math.min(v & 255, 256 - (v & 255));
      }
      if (sum < best) {
        best = sum;
        line.copy(out, y * (row + 1));
      }
    }
  }
  const chunk = (type, body) => {
    const b = Buffer.alloc(body.length + 12);
    b.writeUInt32BE(body.length, 0);
    b.write(type, 4, 'latin1');
    body.copy(b, 8);
    b.writeUInt32BE(zlib.crc32(b.subarray(4, 8 + body.length)), 8 + body.length);
    return b;
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(px, 0);
  head.writeUInt32BE(px, 4);
  head[8] = 8;
  head[9] = solid ? 2 : 6;
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', head),
    chunk('IDAT', zlib.deflateSync(out, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

/** A Windows icon file: plain pictures, the largest one packed as a PNG. */
function ico(shots) {
  const head = Buffer.alloc(6 + 16 * shots.length), bodies = [];
  head.writeUInt16LE(1, 2);
  head.writeUInt16LE(shots.length, 4);
  let at = head.length;
  shots.forEach(({ px, rgba, png }, i) => {
    let body = png;
    if (px < 256) {
      const row = Math.ceil(px / 32) * 4;
      body = Buffer.alloc(40 + px * px * 4 + row * px);
      body.writeUInt32LE(40, 0);
      body.writeInt32LE(px, 4);
      body.writeInt32LE(px * 2, 8);
      body.writeUInt16LE(1, 12);
      body.writeUInt16LE(32, 14);
      body.writeUInt32LE(px * px * 4 + row * px, 20);
      for (let y = 0; y < px; y++) {
        for (let x = 0; x < px; x++) {
          const from = ((px - 1 - y) * px + x) * 4, to = 40 + (y * px + x) * 4;
          body[to] = rgba[from + 2];
          body[to + 1] = rgba[from + 1];
          body[to + 2] = rgba[from];
          body[to + 3] = rgba[from + 3];
          if (!rgba[from + 3]) body[40 + px * px * 4 + y * row + (x >> 3)] |= 0x80 >> (x & 7);
        }
      }
    }
    const e = 6 + 16 * i;
    head[e] = head[e + 1] = px % 256;
    head.writeUInt16LE(1, e + 4);
    head.writeUInt16LE(32, e + 6);
    head.writeUInt32LE(body.length, e + 8);
    head.writeUInt32LE(at, e + 12);
    at += body.length;
    bodies.push(body);
  });
  return Buffer.concat([head, ...bodies]);
}

/** What the installer can show: a plain picture without see-through parts. */
function bmp(w, h, rgba) {
  const row = Math.ceil((w * 3) / 4) * 4, b = Buffer.alloc(54 + row * h);
  b.write('BM', 0, 'latin1');
  b.writeUInt32LE(b.length, 2);
  b.writeUInt32LE(54, 10);
  b.writeUInt32LE(40, 14);
  b.writeInt32LE(w, 18);
  b.writeInt32LE(h, 22);
  b.writeUInt16LE(1, 26);
  b.writeUInt16LE(24, 28);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const from = ((h - 1 - y) * w + x) * 4, to = 54 + y * row + x * 3;
      b[to] = rgba[from + 2];
      b[to + 1] = rgba[from + 1];
      b[to + 2] = rgba[from];
    }
  }
  return b;
}

/** The installer's pictures, at twice their size: beside its last page and in its corner. */
const side = `<svg xmlns="http://www.w3.org/2000/svg" width="328" height="628" viewBox="0 0 328 628">${DEFS}<rect width="328" height="628" fill="url(#bg)"/><rect width="328" height="628" fill="url(#light)"/><g transform="translate(164 300) scale(0.27) translate(-519 -521)">${group}</g></svg>`;
const corner = `<svg xmlns="http://www.w3.org/2000/svg" width="110" height="110"><rect width="110" height="110" fill="#fff"/><g transform="translate(5 5)">${icon(100)}</g></svg>`;

(async () => {
  const browser = await chromium.launch(), page = await browser.newPage();
  const pixels = async (src, w, h, solid) => {
    const raw = await page.evaluate(async ([src, w, h, solid]) => {
      const img = new Image();
      img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(src);
      await img.decode();
      const c = document.createElement('canvas');
      c.width = w;
      c.height = h;
      const g = c.getContext('2d', { alpha: !solid });
      g.drawImage(img, 0, 0);
      const parts = [], data = g.getImageData(0, 0, w, h).data;
      for (let i = 0; i < data.length; i += 24576) parts.push(btoa(String.fromCharCode(...data.subarray(i, i + 24576))));
      return parts.join('');
    }, [src, w, h, !!solid]);
    return Buffer.from(raw, 'base64');
  };
  const draw = async (kind, px, solid) => {
    const rgba = await pixels(pictures[kind](px), px, px, solid);
    return { px, rgba, png: png(px, rgba, solid) };
  };
  for (const { name, kind, px, solid } of files) fs.writeFileSync(path.join(root, name), (await draw(kind, px, solid)).png);
  const shots = [];
  for (const px of windows) shots.push(await draw('icon', px));
  fs.writeFileSync(path.join(root, 'windows/runner/resources/app_icon.ico'), ico(shots));
  fs.writeFileSync(path.join(root, 'windows/installer/side.bmp'), bmp(328, 628, await pixels(side, 328, 628, true)));
  fs.writeFileSync(path.join(root, 'windows/installer/corner.bmp'), bmp(110, 110, await pixels(corner, 110, 110, true)));
  await browser.close();
  console.log(`${files.length + 3} files`);
})();
