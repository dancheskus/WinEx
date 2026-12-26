(() => {
const T = window.T, $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)]
const el = (tag, cls, html) => { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e }
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), lerp = (a, b, k) => a + (b - a) * k
const ease = k => k < .5 ? 4 * k * k * k : 1 - Math.pow(-2 * k + 2, 3) / 2
const still = matchMedia('(prefers-reduced-motion: reduce)')
const vis = (node, cb) => new IntersectionObserver(es => es.forEach(e => cb(e.isIntersecting))).observe(node)
const num = n => String(n).replace('.', T.dec)
const size = mb => mb >= 1000 ? num(+(mb / 1000).toFixed(1)) + ' ' + T.gb : mb >= 1 ? num(+mb.toFixed(1)) + ' ' + T.mb : Math.round(mb * 1000) + ' ' + T.kb
const date = d => new Intl.DateTimeFormat(T.lang, { day: 'numeric', month: 'short', year: 'numeric' }).format(d)

/* ---------- Files ---------- */
// kind, size in MB, date, colour, zone, resting place in the mess (desktop x, y; phone x, y), icon size, tilt
const DATA = [
  ['folder', 8400, '2026-12-18', '#45a5ff', 0, .70, .24, .16, .66, 104, -9],
  ['folder', 12600, '2026-08-30', '#ff8a5c', 1, .89, .52, .80, .72, 120, 11],
  ['folder', 3900, '2026-05-02', '#c884ff', 2, .63, .84, .45, .93, 92, 7],
  ['movie', 5200, '2026-06-14', '#12306f', 1, .79, .43, .52, .70, 100, 14],
  ['movie', 1800, '2026-12-21', '#5a1f66', 1, .955, .80, .90, .87, 84, -12],
  ['image', 6.4, '2026-08-21', '#ff7a45', 1, .92, .22, .66, .61, 92, 8],
  ['image', 11.2, '2026-09-09', '#3fb6a8', 1, .67, .60, .28, .79, 96, -14],
  ['image', 3.1, '2026-12-24', '#f5b22e', 1, .80, .70, .64, .82, 108, -6],
  ['image', 4.7, '2026-08-19', '#39a7f0', 1, .48, .13, .92, .60, 78, 16],
  ['pdf', 1.2, '2026-11-11', '#e5484d', 0, .80, .17, .36, .60, 82, -16],
  ['pdf', .34, '2026-08-12', '#e5484d', 0, .72, .93, .12, .92, 76, 18],
  ['sheet', .9, '2026-12-01', '#1f9d57', 0, .87, .91, .78, .94, 84, -5],
  ['doc', .012, '2026-12-23', '#8b98b8', 0, .26, .92, .08, .78, 74, -15],
  ['doc', 2.3, '2026-10-05', '#2f6fe4', 0, .60, .33, .44, .80, 84, 6],
  ['zip', 2300, '2026-01-15', '#f0a51c', 2, .955, .37, .94, .75, 86, -8],
  ['zip', 48, '2026-03-28', '#f0a51c', 2, .44, .89, .26, .93, 74, 12],
  ['audio', 7.8, '2026-10-30', '#ee4f8b', 2, .30, .135, .30, .69, 72, 9],
  ['iso', 4100, '2026-02-07', '#6f7fa6', 2, .71, .44, .62, .95, 78, -10],
]
let uid = 0
const FOLD = 'M14 5h26l12 12v38a4 4 0 01-4 4H14a4 4 0 01-4-4V9a4 4 0 014-4z'
function icon(kind, c) {
  const id = 'g' + uid++, svg = s => `<svg viewBox="0 0 64 64" aria-hidden="true">${s}</svg>`
  const page = s => svg(`<path d="${FOLD}" fill="#fff"/><path d="M40 5v8a4 4 0 004 4h8z" fill="#c9d6ee"/>${s}`)
  switch (kind) {
    case 'folder': return svg(`<path d="M5 15a5 5 0 015-5h13c2 0 3 1 4 2l3 4h24a5 5 0 015 5v28H5z" fill="${c}"/><path d="M5 15a5 5 0 015-5h13c2 0 3 1 4 2l3 4h24a5 5 0 015 5v28H5z" fill="#0b1b44" opacity=".22"/><rect x="4" y="21" width="56" height="34" rx="5" fill="${c}"/><rect x="6" y="21" width="52" height="1.6" rx=".8" fill="#fff" opacity=".55"/>`)
    case 'image': return svg(`<rect x="4" y="11" width="56" height="42" rx="5" fill="#fff"/><clipPath id="${id}"><rect x="7" y="14" width="50" height="36" rx="3"/></clipPath><g clip-path="url(#${id})"><path d="M7 14h50v36H7z" fill="${c}"/><circle cx="43" cy="25" r="6" fill="#fff3c4"/><path d="M0 52l19-23 14 16 8-9 20 18z" fill="#0b1b44" opacity=".55"/><path d="M0 56l12-13 14 13z" fill="#0b1b44" opacity=".5"/></g>`)
    case 'movie': return svg(`<rect x="4" y="12" width="56" height="40" rx="6" fill="${c}"/><g fill="#fff" opacity=".75">${[0,1,2,3,4,5].map(i => `<rect x="${8 + i * 8.6}" y="15" width="5" height="4" rx="1"/><rect x="${8 + i * 8.6}" y="45" width="5" height="4" rx="1"/>`).join('')}</g><path d="M27 25v14l12-7z" fill="#fff"/>`)
    case 'pdf': return page(`<rect x="10" y="38" width="42" height="13" fill="${c}"/><text x="31" y="48.3" text-anchor="middle" font-size="10.5" font-weight="800" fill="#fff" font-family="system-ui">PDF</text><path d="M17 22h16M17 28h26" stroke="#c9d6ee" stroke-width="2.6"/>`)
    case 'sheet': return page(`<path d="M17 26h28v24H17z" fill="${c}"/><path d="M17 34h28M17 42h28M26 26v24" stroke="#fff" stroke-width="2"/>`)
    case 'zip': return page(`<path d="${[0,1,2,3,4].map(i => `M${27 + i % 2 * 4} ${8 + i * 5}h4v3h-4z`).join('')}" fill="${c}"/><rect x="25" y="34" width="12" height="15" rx="3" fill="${c}"/><rect x="29" y="41" width="4" height="5" rx="1" fill="#fff"/>`)
    case 'audio': return page(`<path d="M25 46V27l15-3v18" fill="none" stroke="${c}" stroke-width="3.6"/><circle cx="21.5" cy="46" r="4.5" fill="${c}"/><circle cx="36.5" cy="42.5" r="4.5" fill="${c}"/>`)
    case 'iso': return svg(`<circle cx="32" cy="32" r="27" fill="#dfe7f7"/><path d="M32 32L12 14a27 27 0 0120-9z" fill="#ffd9ec"/><path d="M32 32l20 18a27 27 0 01-20 9z" fill="#c9f0ff"/><circle cx="32" cy="32" r="9" fill="${c}"/><circle cx="32" cy="32" r="4" fill="#fff"/>`)
    default: return page(`<path d="M17 24h28M17 31h28M17 38h28M17 45h17" stroke="${c}" stroke-width="2.8"/>`)
  }
}
const F = DATA.map((d, i) => ({ i, name: T.files[i], kind: d[0], mb: d[1], date: new Date(d[2] + 'T12:00'), color: d[3], zone: d[4], dx: d[5], dy: d[6], mx: d[7], my: d[8], s: d[9], r: d[10],
  type: T.types[d[0]], x: 0, y: 0, ox: 0, oy: 0, vx: 0, vy: 0, hov: 0, row: i, lx: null, order: ((i * 7) % 18) / 17 }))

// The first screen: these already lie in the window's list, the others are strewn over it (x, y in parts of the window)
for (const i of [0, 1, 2, 9, 11, 13]) F[i].home = 0
const MESS = { 3: [.37, .67], 4: [.97, .66], 5: [.60, .61], 6: [.52, .84], 7: [.79, .75], 8: [.88, .54], 10: [.10, .77], 12: [.02, .94], 14: [.94, .90], 15: [.69, .93], 16: [.23, .60], 17: [.30, .92] }

/* ---------- The stage ---------- */
const stage = $('#top'), pin = $('#pin'), win = $('#win'), content = $('#content'), layer = $('#files'), hoverBar = $('#hover'), status = $('#status')
const caps = $$('.cap'), zones = $$('.zone'), zoneOpen = [1, 1, 1], zoneK = [1, 1, 1]
const BUB = ['#3b74c9', '#a8557f', '#7b58b5', '#3d9160', '#a27a3c', '#3a93a0']
for (const f of F) {
  f.bub = el('div', 'bub'); f.bub.style.background = BUB[f.i % 6] + '80'; f.bub.style.borderColor = BUB[f.i % 6]
  f.meta = el('div', 'meta', `<span></span><span>${date(f.date)}</span><span>${f.type}</span><span>${size(f.mb)}</span>`)
  f.ico = el('div', 'ico', icon(f.kind, f.color)); f.lab = el('div', 'lab', `${f.name}<small>${size(f.mb)}</small>`); f.small = f.lab.lastChild
  layer.append(f.bub, f.meta, f.ico, f.lab)
}
// Until the last scene the same zones are the desktop behind the window, with a few icons of their own (photos are rolled up)
const PEEK = [[['doc', '#2f6fe4'], ['folder', '#45a5ff'], ['folder', '#ff8a5c'], ['sheet', '#1f9d57']], [], [['image', '#39a7f0'], ['folder', '#c884ff'], ['pdf', '#e5484d'], ['zip', '#f0a51c']]]
const peeks = PEEK.map((icons, i) => { const p = el('div', 'peek', icons.map(x => icon(...x)).join('')); p.setAttribute('aria-hidden', true); zones[i].append(p); return p })
let deskRects = [], over = 0
let W, H, C, R, phone, messTop, drop,  rowH, grid, zoneRects, zoneSpots = [], bubbles = []
function pack() { // circles by size, pulled to the middle until they touch
  const total = F.reduce((s, f) => s + f.mb, 0), area = C.w * C.h * .56
  const cs = F.map(f => ({ r: Math.max(phone ? 10 : 15, Math.sqrt(area * f.mb / total / Math.PI)), a: f.i * 2.4, d: 40 + f.i * 14 })).map(c => ({ r: c.r, x: Math.cos(c.a) * c.d, y: Math.sin(c.a) * c.d }))
  for (let n = 0; n < 500; n++) {
    for (const c of cs) { c.x *= .985; c.y *= 1 - .015 * C.w / C.h }
    for (let i = 0; i < 18; i++) for (let j = i + 1; j < 18; j++) {
      const a = cs[i], b = cs[j], dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy) || 1, o = a.r + b.r + 5 - d
      if (o > 0) { const t = a.r + b.r, ux = dx / d * o / t, uy = dy / d * o / t; a.x -= ux * b.r; a.y -= uy * b.r; b.x += ux * a.r; b.y += uy * a.r }
    }
  }
  const l = Math.min(...cs.map(c => c.x - c.r)), r = Math.max(...cs.map(c => c.x + c.r)), t = Math.min(...cs.map(c => c.y - c.r)), b = Math.max(...cs.map(c => c.y + c.r))
  const k = Math.min((C.w - 20) / (r - l), (C.h - 20) / (b - t))
  return cs.map(c => ({ r: c.r * k, x: C.x + C.w / 2 + (c.x - (l + r) / 2) * k, y: C.y + C.h / 2 + (c.y - (t + b) / 2) * k }))
}
function layout() {
  W = pin.clientWidth; H = pin.clientHeight; phone = W <= 860
  R = { x: win.offsetLeft, y: win.offsetTop, w: win.offsetWidth, h: win.offsetHeight }
  messTop = caps[0].offsetTop + caps[0].offsetHeight + 34 // on a phone the mess lies under the text
  let x = R.x, y = R.y, n = content
  while (n !== win) { x += n.offsetLeft; y += n.offsetTop; n = n.offsetParent }
  C = { x, y, w: content.offsetWidth, h: content.offsetHeight }
  drop = phone ? messTop - R.y : 0 // there the window waits lower on the first screen
  rowH = clamp(C.h / 18, 23, 34); hoverBar.style.height = rowH + 'px'
  const cols = C.w > 540 ? 5 : 4, rows = Math.ceil(18 / cols)
  grid = { cols, cw: C.w / cols, ch: C.h / rows, max: Math.min(C.w / cols * .74, C.h / rows - 34, 110) }
  bubbles = pack()
  // Behind the window: it covers their left part with the icons there, and no edge of theirs is in line with its own
  const seen = W * .975 - R.x - R.w; over = Math.min(seen * .62, 110)
  const side = R.x + R.w - over, sw = seen + over, top = R.y + 48, half = (R.h - 48 - 56 - 38 - 28) / 2
  $('#zones').style.setProperty('--over', over + 'px')
  deskRects = [{ x: side, y: top + half + 14, w: sw, h: half }, { x: side, y: top + half * 2 + 28, w: sw, h: 38 }, { x: side, y: top, w: sw, h: half }]
  peeks.forEach((p, i) => { p.style.width = sw + 'px'; p.style.height = Math.max(0, deskRects[i].h - 38) + 'px' })
  const zw = phone ? R.w : W * .96 - R.x // without the window the zones take its side of the desktop too
  const g = 14, z = phone ? [[0, 0, .44, 1], [.44, 0, .56, .54], [.44, .54, .56, .46]] : [[0, 0, .4, 1], [.4, .45, .6, .55], [.4, 0, .6, .45]]
  zoneRects = z.map(([a, b, c, d]) => ({ x: R.x + a * zw + (a ? g / 2 : 0), y: R.y + b * R.h + (b ? g / 2 : 0), w: c * zw - g / 2, h: d * R.h - (d < 1 ? g / 2 : 0) }))
  zoneRects.forEach((r, zi) => {
    const own = F.filter(f => f.zone === zi), h = r.h - 48
    let best = { s: 0, q: -1e9 }
    for (let c = 1; c <= own.length; c++) { const rw = Math.ceil(own.length / c), s = Math.min(r.w / c * .72, h / rw - 30, 84) - (phone && r.w / c < 58 ? 30 : 0); const q = s - 14 * Math.abs(Math.log(r.w / c / (h / rw))); if (q > best.q) best = { s, c, rw, q } }
    const s = Math.max(best.s, 18), c = best.c || 3, rw = best.rw || Math.ceil(own.length / 3)
    own.forEach((f, k) => { zoneSpots[f.i] = { x: r.x + r.w / c * (k % c + .5), y: r.y + 43 + h / rw * (Math.floor(k / c) + .5) - 9, s } })
  })
  for (const f of F) { f.lw = f.lab.offsetWidth; f.meta.style.width = C.w + 'px'; f.meta.style.height = rowH + 'px'; const b = bubbles[f.i]; f.bub.style.width = f.bub.style.height = b.r * 2 + 'px'; f.bub.style.margin = -b.r + 'px' }
}
/* Sorting */
let sortKey = 'name', sortUp = true
const coll = new Intl.Collator(T.lang)
function sort() {
  const val = { name: (a, b) => (a.kind !== 'folder') - (b.kind !== 'folder') || coll.compare(a.name, b.name), date: (a, b) => a.date - b.date, type: (a, b) => coll.compare(a.type, b.type) || coll.compare(a.name, b.name), size: (a, b) => a.mb - b.mb }[sortKey]
  ;[...F].sort((a, b) => sortUp ? val(a, b) : -val(a, b)).forEach((f, i) => f.place = i)
  F.filter(f => f.home != null).sort((a, b) => a.place - b.place).forEach((f, i) => f.home = i)
  $$('#cols button').forEach(b => b.dataset.sort === sortKey ? b.setAttribute('aria-sort', sortUp ? 'ascending' : 'descending') : b.removeAttribute('aria-sort'))
}
$('#cols').onclick = e => { const k = e.target.dataset.sort; if (!k) return; sortUp = k === sortKey ? !sortUp : k !== 'size' && k !== 'date'; sortKey = k; sort() }

/* Where a file is in each scene. s: icon size, la: 0 label starts at (lx, ly), 1 is centred on it */
function pose(f, scene, raw, now) {
  if (scene === 0) {
    const s = f.s * (phone ? .56 : clamp(W / 1440, .7, 1.15)), t = still.matches ? 0 : now / 1000
    const [mx, my] = MESS[f.i] || [0, 0], under = Math.min(C.y + drop + 6.6 * rowH, H - 70)
    return { x: (phone ? f.mx * W : R.x + mx * R.w) + Math.sin(t * .7 + f.i) * 5, y: (phone ? lerp(under, H - 34, (f.my - .59) / .36) : R.y + my * R.h) + Math.cos(t * .9 + f.i * 2) * 6, s, r: f.r, lx: 0, ly: s / 2 + 2, la: 1, lo: 0, mo: 0, b: 0, o: 1, so: 0 }
  }
  if (scene === 1) { const y = C.y + (f.row + .5) * rowH, o = y + rowH / 2 <= C.y + C.h + 2 ? 1 : 0; return { x: C.x + 26, y, s: rowH * .8, r: 0, lx: 20, ly: -8, la: 0, lo: o, mo: o, b: 0, o, so: 0 } }
  if (scene === 2) {
    const z = clamp((raw - 1.8) / .5), s = lerp(Math.min(26, grid.max), grid.max, z), sp = lerp(.72, 1, z)
    return { x: C.x + (f.gx + .5) * grid.cw * sp, y: C.y + ((f.gy + .5) * grid.ch) * sp - 9, s, r: 0, lx: 0, ly: s / 2 + 4, la: 1, lo: 1, mo: 0, b: 0, o: 1, so: 0 }
  }
  if (scene === 3) { const b = bubbles[f.i], big = b.r > Math.max(phone ? 32 : 40, f.lw * (phone ? .41 : .5) + 4); return { x: b.x, y: b.y - (big ? b.r * .22 : 0), s: big ? b.r * .8 : b.r * 1.1, r: 0, lx: 0, ly: b.r * .36, la: 1, lo: big ? 1 : 0, mo: 0, b: 1, o: 1, so: 1, cy: big ? b.r * .22 : 0 } }
  const p = zoneSpots[f.i], k = zoneK[f.zone], zr = zoneRects[f.zone]
  return { x: p.x, y: lerp(zr.y + 19, p.y, k), s: p.s * lerp(.2, 1, k), r: 0, lx: 0, ly: p.s / 2 + 3, la: 1, lo: phone ? 0 : k, mo: 0, b: 0, o: k, so: 0 }
}
let raw = 0, ts = 0, last = 0, running = false, near = null, held = null, seen = -1
const mouse = { x: -999, y: -999, on: false }
const readScroll = () => { raw = clamp((scrollY - stage.offsetTop) / (stage.offsetHeight - H)) * 4 }
const marks = new Set()
function say() {
  if (near) status.textContent = `${near.name}   ${near.type}   ${size(near.mb)}`
  else if (marks.size) status.textContent = T.marked.replace('{n}', marks.size).replace('{s}', size([...marks].reduce((s, f) => s + f.mb, 0)))
  else status.textContent = T.items
}
function frame(now) {
  if (!running) return
  const dt = Math.min(.05, (now - last) / 1000 || .016); last = now
  ts = still.matches ? Math.round(raw) : ts + (raw - ts) * (1 - Math.exp(-dt * 9))
  if (Math.abs(raw - ts) < .0004) ts = raw
  const a = Math.min(3, Math.floor(ts)), k = clamp((ts - a - .14) / .66), scene = Math.round(ts), step = 60 * dt
  if (scene !== seen) { seen = scene; near = null; $('#zones').inert = scene < 4; pin.classList.toggle('dark', scene >= 3); pin.classList.toggle('nocols', scene > 1); layer.classList.toggle('ink', scene < 3); say() }

  caps.forEach((c, i) => { const o = clamp(1 - (Math.abs(ts - i) - .2) / .2); c.style.opacity = o; c.style.visibility = o > .01 ? 'visible' : 'hidden'; c.style.marginTop = (i - ts) * 90 + 'px' })
  const wi = ease(clamp((ts - .12) / .55)), wo = ease(clamp((ts - 3.12) / .5))
  win.style.opacity = 1 - wo; win.style.visibility = wo < .99 ? 'visible' : 'hidden'
  win.style.transform = `translateY(${(1 - wi) * drop}px) scale(${1 + wo * .12})`
  // The desktop's zones move out from behind the window to their places; on a phone they only come up there
  const peek = 1 - ease(clamp((ts - 3.05) / .3))
  zones.forEach((z, i) => {
    zoneK[i] += (zoneOpen[i] - zoneK[i]) * (1 - Math.exp(-dt * 11))
    const o = phone ? ease(clamp((ts - 3.3 - i * .08) / .4)) : 1, d = phone ? 1 : ease(clamp((ts - 3.12 - i * .04) / .6)), A = deskRects[i], B = zoneRects[i], h = lerp(A.h, B.h, d)
    Object.assign(z.style, { left: lerp(A.x, B.x, d) + 'px', top: lerp(A.y, B.y, d) + 'px', width: lerp(A.w, B.w, d) + 'px', height: h + 'px', opacity: o, visibility: o > .01 ? 'visible' : 'hidden', transform: `translateY(${(1 - o) * 60}px)`, clipPath: `inset(0 0 ${(h - 38) * (1 - lerp(1, zoneK[i], d))}px 0 round 18px)` })
    z.firstElementChild.style.paddingLeft = lerp(over + 10, 10, d) + 'px'; peeks[i].style.opacity = peek
  })

  let hoverRow = false
  const push = [1, 0, .35, .4, .3][scene]
  for (const f of F) {
    const q = 1 - Math.exp(-dt * 9), gx = f.place % grid.cols, gy = Math.floor(f.place / grid.cols)
    const settled = f.home != null && a === 0
    f.row += ((settled && ts < .3 ? f.home : f.place) - f.row) * q; f.gx = f.gx == null ? gx : f.gx + (gx - f.gx) * q; f.gy = f.gy == null ? gy : f.gy + (gy - f.gy) * q
    const B = pose(f, a + 1, ts, now), A = settled ? B : pose(f, a, ts, now), e = still.matches ? Math.round(k) : ease(clamp(k * 1.45 - f.order * .45)), P = {}
    for (const n of ['x', 'y', 's', 'r', 'lx', 'ly', 'la', 'lo', 'mo', 'b', 'o', 'so']) P[n] = lerp(A[n], B[n], e)
    P.cy = lerp(A.cy || 0, B.cy || 0, e)
    // Between scenes files fly along an arc, turning a little
    if (settled) P.y += (1 - wi) * drop
    const arc = settled ? 0 : Math.sin(Math.PI * e), side = f.i % 2 ? 1 : -1, ddx = B.x - A.x, ddy = B.y - A.y
    P.x += -ddy * .16 * arc * side; P.y += ddx * .16 * arc * side; P.r += arc * 24 * side
    // The mouse pushes files aside; a held file follows it, a thrown one springs back
    const px = P.x + f.ox, py = P.y + f.oy
    if (held === f) { f.vx = (mouse.x - px) * .35; f.vy = (mouse.y - py) * .35 }
    else {
      if (mouse.on && push && !(settled && scene === 0) && !held && near !== f) { const dx = px - mouse.x, dy = py - mouse.y, d = Math.hypot(dx, dy) || 1, rad = 130; if (d < rad) { const p = (1 - d / rad) * 3.2 * push * step; f.vx += dx / d * p; f.vy += dy / d * p } }
      f.vx -= f.ox * .035 * step; f.vy -= f.oy * .035 * step
      const damp = Math.pow(.88, step); f.vx *= damp; f.vy *= damp
    }
    f.ox += f.vx * step; f.oy += f.vy * step
    f.hov += ((near === f ? 1 : 0) - f.hov) * q
    const x = P.x + f.ox, y = P.y + f.oy, gone = marks.has(f) ? .45 : 1
    const sc = P.s / 64 * (1 + f.hov * (scene === 1 ? .12 : .14)), ls = phone ? .82 : 1
    f.ico.style.transform = `translate3d(${x}px,${y}px,0) rotate(${P.r + clamp(f.vx * 1.2, -25, 25)}deg) scale(${sc})`
    f.ico.style.opacity = P.o * (scene === 3 ? gone : 1); f.ico.style.pointerEvents = P.o > .5 && scene !== 1 ? 'auto' : 'none'
    f.lab.style.transform = `translate3d(${x + P.lx - f.lw * ls * P.la / 2}px,${y + P.ly + f.hov * (scene === 1 ? 0 : P.s * .07)}px,0) scale(${ls})`
    f.lab.style.opacity = P.lo * (arc > .02 ? 1 - arc * .6 : 1); f.small.style.opacity = P.so
    f.bub.style.transform = `translate3d(${x}px,${y + P.cy}px,0) scale(${P.b * (1 + f.hov * .05)})`; f.bub.style.opacity = P.b; f.bub.style.visibility = P.b > .01 ? 'visible' : 'hidden'
    f.meta.style.transform = `translate3d(${C.x}px,${P.y - rowH / 2}px,0)`; f.meta.style.opacity = P.mo > .55 ? (P.mo - .55) / .45 : 0; f.meta.style.visibility = P.mo > .55 ? 'visible' : 'hidden'
    if (scene === 1 && near === f) { hoverRow = true; hoverBar.style.transform = `translateY(${f.row * rowH}px)` }
  }
  hoverBar.style.opacity = hoverRow ? 1 : 0
  requestAnimationFrame(frame)
}
const start = () => { if (!running) { running = true; last = performance.now(); requestAnimationFrame(frame) } }
F.forEach(f => {
  for (const n of [f.ico, f.bub]) {
    n.onpointerenter = () => { if (!held) { near = f; say() } }
    n.onpointerleave = () => { if (near === f && !held) { near = null; say() } }
    n.onpointerdown = e => { f.down = [e.clientX, e.clientY]; if (e.pointerType === 'mouse' && e.button === 0) { held = f; e.preventDefault() } }
    n.onclick = e => { if (seen === 3 && f.down && Math.hypot(e.clientX - f.down[0], e.clientY - f.down[1]) < 6) { marks.has(f) ? marks.delete(f) : marks.add(f); f.bub.classList.toggle('off', marks.has(f)); near = null; say() } }
  }
})
addEventListener('pointerup', () => { held = null }); addEventListener('blur', () => { held = null })
pin.addEventListener('pointermove', e => {
  if (e.pointerType !== 'mouse') return
  const r = pin.getBoundingClientRect(); mouse.x = e.clientX - r.left; mouse.y = e.clientY - r.top; mouse.on = true
  if (seen === 1) { const i = Math.floor((mouse.y - C.y) / rowH), inside = mouse.x > C.x && mouse.x < C.x + C.w && mouse.y > C.y && mouse.y < C.y + C.h, f = inside ? F.find(f => f.place === i) || null : null; if (f !== near) { near = f; say() } }
})
pin.addEventListener('pointerleave', () => { mouse.on = false; if (!held) { near = null; say() } })
zones.forEach((z, i) => z.firstElementChild.onclick = e => { zoneOpen[i] = zoneOpen[i] ? 0 : 1; e.currentTarget.setAttribute('aria-expanded', !!zoneOpen[i]) })
sort(); layout(); readScroll(); ts = raw; F.forEach(f => f.row = f.home != null && ts < .3 ? f.home : f.place); say()
vis(stage, on => on ? start() : running = false)

/* ---------- Languages ---------- */
$$('[data-lang]').forEach(a => a.addEventListener('click', () => { try { localStorage.setItem('lang', a.dataset.lang) } catch {} }))

// Opened as a file, a folder link needs its page's name
if (location.protocol === 'file:') $$('[data-lang]').forEach(a => a.href = a.getAttribute('href') + 'index.html')

/* ---------- On a phone: the link goes to the Mac ---------- */
const handheld = /iPhone|iPad|Android/.test(navigator.userAgent) || (/Mac/.test(navigator.platform) && navigator.maxTouchPoints > 1)
if (handheld && navigator.share) {
  $$('.dl').forEach(a => a.hidden = true)
  $$('.send').forEach(b => { b.hidden = false; b.onclick = () => navigator.share({ title: document.title, url: $('link[rel=canonical]').href }).catch(() => {}) })
}

/* ---------- Instead of Finder ---------- */
const fin = $('#fin')
fin.onclick = () => { const on = fin.getAttribute('aria-checked') !== 'true'; fin.setAttribute('aria-checked', on); $$('#fin-list b').forEach(b => { b.textContent = on ? 'WinEx' : 'Finder' }); $('#fin-list').classList.toggle('off', !on) }

/* ---------- Windows ---------- */
// Where a window is → where the arrow takes it (one display), as WinEx does
const SPOT = { full: [0, 0, 100, 100], left: [0, 0, 50, 100], right: [50, 0, 50, 100], tl: [0, 0, 50, 50], tr: [50, 0, 50, 50], bl: [0, 50, 50, 50], br: [50, 50, 50, 50] }
const GO = { // left, right, up, down
  free: ['left', 'right', 'full', 'min'], full: ['left', 'right', 'full', 'free'], left: ['right', 'free', 'tl', 'bl'], right: ['free', 'left', 'tr', 'br'],
  tl: ['tr', 'tr', 'full', 'left'], tr: ['tl', 'tl', 'full', 'right'], bl: ['br', 'br', 'left', 'min'], br: ['bl', 'bl', 'right', 'min'], min: ['min', 'min', 'free', 'min'],
}
const REST = { left: 'right', right: 'left', tl: 'bl', tr: 'br', bl: 'tl', br: 'tr' }
const INSIDE = [
  [0, 1, 2, 3, 4, 5].map(i => `<g transform="translate(${i % 3 * 64} ${(i / 3 | 0) * 58})"><path d="M4 8h16l5 6h27v32H4z" fill="${['#45a5ff', '#ff8a5c', '#c884ff', '#ffce46', '#33cc5c', '#45a5ff'][i]}"/></g>`).join(''),
  '<rect width="190" height="14" rx="7" fill="#e3eaf8"/><rect y="24" width="190" height="56" rx="6" fill="#a9ceff"/><rect y="90" width="150" height="7" rx="3" fill="#c6d1e8"/><rect y="104" width="110" height="7" rx="3" fill="#c6d1e8"/>',
  '<rect width="96" height="11" rx="4" fill="#ffce46"/>' + [24, 40, 56, 72, 88].map((y, i) => `<rect y="${y}" width="${[180, 160, 172, 120, 150][i]}" height="7" rx="3" fill="#d5dcec"/>`).join(''),
]
const screen_ = $('#screen'), FREE = [[14, 16, 52, 58], [36, 8, 50, 56], [30, 34, 48, 54]]
const wins = T.wins.map((n, i) => { const d = el('div', 'w', `<b><i></i><i></i><i></i><span>${n}</span></b><div><svg viewBox="0 0 190 116" preserveAspectRatio="xMinYMin meet">${INSIDE[i]}</svg></div>`); screen_.append(d); d.onpointerdown = () => { active = i; ask(null) }; return { d, n, at: 'free' } })
let active = 0, order = 3, snapOn = false
function place() {
  wins.forEach((w, i) => {
    const [x, y, wd, h] = SPOT[w.at] || FREE[i]
    Object.assign(w.d.style, { left: x + '%', top: y + '%', width: wd + '%', height: h + '%' })
    w.d.classList.toggle('on', i === active); w.d.classList.toggle('min', w.at === 'min')
  })
  wins[active].d.style.zIndex = ++order
}
function ask(spot) { // the other windows, for the space left
  screen_.querySelector('.pick')?.remove(); place()
  const rest = wins.filter((w, i) => i !== active && w.at === 'free')
  if (!spot || !rest.length || wins.some((w, i) => i !== active && w.at === spot)) return
  const p = el('div', 'pick'), [x, y, wd, h] = SPOT[spot]
  Object.assign(p.style, { left: x + 1.5 + '%', top: y + 2 + '%', width: wd - 3 + '%', height: h - 4 + '%', zIndex: ++order })
  rest.forEach(w => { const b = el('button', '', w.n); b.type = 'button'; b.setAttribute('aria-label', T.snapAsk.replace('{w}', w.n)); b.onclick = () => { w.at = spot; active = wins.indexOf(w); ask(null) }; p.append(b) })
  screen_.append(p)
}
const ARROWS = ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown']
function snap(key) { const w = wins[active]; w.at = GO[w.at][ARROWS.indexOf(key)]; ask(REST[w.at]) }
$$('[data-snap]').forEach(b => b.onclick = () => snap(b.dataset.snap))
vis(screen_, on => snapOn = on)
addEventListener('keydown', e => {
  if (!snapOn || !e.ctrlKey || !e.altKey || !ARROWS.includes(e.key)) return
  e.preventDefault(); snap(e.key)
  const b = $(`[data-snap=${e.key}]`); b.classList.add('lit'); clearTimeout(b.t); b.t = setTimeout(() => b.classList.remove('lit'), 250)
})
place()

/* ---------- Right click ---------- */
const spot = $('#spot'), hint = $('#hint'), undo = $('#undo'), history = []
let state = [{ name: '', color: '#45a5ff', kind: 'folder' }]
const main = T.lang === 'ru' ? 'Отпуск' : 'Holiday'; state[0].name = main
function draw(pop) {
  spot.replaceChildren(...state.map((it, i) => {
    const d = el('div', 'item' + (state.length > 1 ? ' small' : '') + (it.cut ? ' cut' : '') + (pop === i ? ' pop' : '') + (it.gone ? ' gone' : ''), icon(it.kind, it.color)), n = el('input')
    n.value = it.name; n.setAttribute('aria-label', it.name); n.onchange = () => { if (n.value.trim() && n.value !== it.name) { save(); it.name = n.value.trim() } draw() }; n.onkeydown = e => { if (e.key === 'Enter') n.blur() }
    d.append(n); return d
  }))
  undo.hidden = !history.length
}
const save = () => { history.push(JSON.stringify(state)); if (history.length > 30) history.shift() }
const tell = t => { hint.textContent = t.replace('{name}', state[0].name) }
const alive = () => { if (state[0].gone) back() }
function back() { if (!history.length) return; state = JSON.parse(history.pop()); draw(0); tell(T.hints.undone) }
undo.onclick = back
const acts = {
  cut() { save(); state[0].cut = !state[0].cut; draw() }, rename() { const n = spot.querySelector('input'); n.focus({ preventScroll: true }); n.select() },
  delete() { save(); spot.firstChild.classList.add('gone'); state[0].gone = true; undo.hidden = false },
  duplicate() { if (state.length > 2) return; save(); state.push({ ...state[0], cut: false, name: main + T.hints.copySuffix + (state.length > 1 ? ' ' + state.length : '') }); draw(state.length - 1) },
  compress() { if (state.some(s => s.kind === 'zip')) return; save(); state.push({ name: main + '.zip', kind: 'zip', color: '#f0a51c' }); draw(state.length - 1) },
}
$('#ctx').addEventListener('click', e => {
  const b = e.target.closest('button'); if (!b) return
  alive()
  if (b.dataset.tag) { save(); state[0].color = b.dataset.tag; draw(0); tell(T.hints.tag) } else { acts[b.dataset.do]?.(); tell(T.hints[b.dataset.do]) }
})
for (const ev of ['pointerover', 'focusin']) $('#ctx').addEventListener(ev, e => { const b = e.target.closest('button'); if (b) tell(b.dataset.tag ? T.hints.tag : T.hints[b.dataset.do]) })
$$('[data-tag]').forEach(b => b.style.backgroundColor = b.dataset.tag)
// What the user put into the menu, or took out of it
const parts = { app: on => { $('[data-row=app]').hidden = !on }, term: on => { $('[data-row=term]').hidden = !on }, tags: on => $$('.dots button').forEach((b, i) => { b.hidden = on && ![0, 3, 4].includes(i) }) }
$$('[data-part]').forEach(c => { const set = () => parts[c.dataset.part](c.checked); c.onchange = set; set() })
spot.oncontextmenu = e => { if (e.target.tagName === 'INPUT') return; e.preventDefault(); if (!still.matches) $('#ctx').animate([{ transform: 'scale(.9)', opacity: 0 }, { transform: 'none', opacity: 1 }], { duration: 180, easing: 'ease-out' }) }
draw(); tell(T.hints.idle)

/* ---------- Keys ---------- */
const FINDER = [['⌘↓', '⌘O'], ['Enter'], ['⌘↑'], ['⌘[', '⌘]'], ['⌘F'], ['⌘L'], ['⌘R'], ['⌘⌫'], ['⌥⌘⌫'], []]
const WINDOWS = [['Enter'], ['F2'], ['Backspace', '⌥↑'], ['⌥←', '⌥→'], ['F3'], ['F4', '⌥D'], ['F5'], ['⌦ Delete'], ['⇧⌦'], ['⇧F10']]
let winKeys = true, keysOn = false
const keylist = $('#keylist')
function keys() { keylist.replaceChildren(...T.keys.map((n, i) => { const c = (winKeys ? WINDOWS : FINDER)[i]; return el('li', '', `<span>${n}</span><span class="caps">${c.map(k => `<kbd class="cap-key" style="animation-delay:${i * 30}ms;font-family:inherit">${k}</kbd>`).join('') || '—'}</span>`) })) }
$$('#mode button').forEach((b, i) => b.onclick = () => { winKeys = !!i; $$('#mode button').forEach((x, n) => x.setAttribute('aria-pressed', n === i)); keys() })
keys(); vis(keylist, on => keysOn = on)
addEventListener('keydown', e => {
  if (!keysOn || /INPUT/.test(e.target.tagName) || (e.key === 'Enter' && e.target.closest('button, a'))) return
  const k = e.key, m = e.metaKey, o = e.altKey, c = e.code
  const i = winKeys
    ? k === 'Enter' ? 0 : k === 'F2' ? 1 : (k === 'Backspace' && !m) || (o && k === 'ArrowUp') ? 2 : o && /ArrowLeft|ArrowRight/.test(k) ? 3 : k === 'F3' ? 4 : k === 'F4' || (o && c === 'KeyD') ? 5 : k === 'F5' ? 6 : k === 'Delete' ? (e.shiftKey ? 8 : 7) : k === 'F10' && e.shiftKey ? 9 : -1
    : k === 'Enter' ? 1 : !m ? -1 : k === 'ArrowDown' || c === 'KeyO' ? 0 : k === 'ArrowUp' ? 2 : /Bracket/.test(c) ? 3 : c === 'KeyF' ? 4 : c === 'KeyL' ? 5 : c === 'KeyR' ? 6 : k === 'Backspace' ? (o ? 8 : 7) : -1
  if (i < 0) return
  if (!m && k !== 'F5') e.preventDefault()
  const li = keylist.children[i]; li.classList.add('lit'); clearTimeout(li.t); li.t = setTimeout(() => li.classList.remove('lit'), 700)
})

/* ---------- Media to an iPhone: a file flies into its app and comes out with a cover ---------- */
const mediaFiles = $('#media-files'), phoneBox = $('#phone'), mediaHint = $('#media-hint'), mediaAll = $('#media-all'), TM = T.media
const LOOK = [['audio', '#ee4f8b'], ['folder', '#45a5ff'], ['movie', '#12306f'], ['movie', '#5a1f66'], ['doc', '#2f6fe4'], ['folder', '#ff8a5c']]
const art = (w, s) => `<svg viewBox="0 0 ${w} 120" aria-hidden="true">${s}</svg>`
const COVERS = [
  art(120, '<path d="M0 0h120v120H0z" fill="#ee4f8b"/><circle cx="84" cy="36" r="20" fill="#ffce46"/><path d="M22 74h70L78 92H38zM56 70V32l26 38z" fill="#fff"/><path d="M0 98q15-10 30 0t30 0 30 0 30 0v22H0z" fill="#a3245a"/>'),
  art(120, '<path d="M0 0h120v120H0z" fill="#0a2f8f"/><path d="M0 0h120v66H0z" fill="#ff8a5c"/><circle cx="60" cy="66" r="28" fill="#ffce46"/><path d="M0 66h120v54H0z" fill="#0a2f8f"/><path d="M36 76h48M44 88h32M52 100h16" stroke="#ffce46" stroke-width="5" stroke-linecap="round"/>'),
  art(80, '<path d="M0 0h80v120H0z" fill="#0b1b44"/><path d="M40 0l34 120H6z" fill="#ffce46" opacity=".28"/><path d="M4 120V74h12V56h12v64zM52 120V48h12v18h12v54z" fill="#3b74c9"/><path d="M28 120V38h6V24h4V10h4v14h4v14h6v82z" fill="#ffce46"/><path d="M34 50h12M34 62h12M34 74h12M34 86h12" stroke="#0b1b44" stroke-width="4"/>'),
  art(80, '<path d="M0 0h80v120H0z" fill="#5a1f66"/><path d="M46 34L0 14v44zM50 34l30-12v28z" fill="#ffce46" opacity=".55"/><path d="M42 44h12l5 54H37z" fill="#fff"/><path d="M41 58h14l1 12H40zM39 82h18l1 10H38z" fill="#ff4d4a"/><path d="M42 28h12v14H42z" fill="#ffce46"/><path d="M40 28l8-9 8 9z" fill="#ff4d4a"/><path d="M0 98h80v22H0z" fill="#2c0d38"/>'),
  art(80, '<path d="M0 0h80v120H0z" fill="#1f9d57"/><path d="M0 0h8v120H0z" fill="#0b1b44" opacity=".25"/><path d="M20 98V68q0-8 8-8h20l4-16 7 8h9l3 9-13 5v32h-8V82H29v16z" fill="#ff8a5c"/><path d="M20 70q-9-4-6-15" fill="none" stroke="#ff8a5c" stroke-width="5" stroke-linecap="round"/><circle cx="60" cy="56" r="1.8" fill="#0b1b44"/><path d="M20 18h48M20 27h30" stroke="#fff" stroke-width="4" stroke-linecap="round"/>'),
  art(120, '<path d="M0 0h120v120H0z" fill="#39a7f0"/><circle cx="26" cy="28" r="12" fill="#ffce46"/><path d="M0 92q60-34 120 0v28H0z" fill="#f5b22e"/><path d="M64 80q0-26 8-40" fill="none" stroke="#7a4a1d" stroke-width="6" stroke-linecap="round"/><path d="M72 40q-24-14-34 6 18-8 34-6zm0 0q22-16 36 4-18-6-36-4zm0 0q-10-24 14-26-10 12-14 26z" fill="#1f9d57"/><path d="M22 90l12 12M34 90l-12 12" stroke="#e5484d" stroke-width="5" stroke-linecap="round"/>'),
]
phoneBox.firstElementChild.append(...TM.apps.map((app, a) => { const s = el('section', '', `<h3>${app}</h3><div></div>`)
  s.lastChild.append(...[a * 2, a * 2 + 1].map(i => el('div', 'slot', `<div class="cover${COVERS[i].includes('0 0 80') ? ' tall' : ''}">${COVERS[i]}</div><b>${TM.items[i][1]}</b><small>${TM.items[i][2]}</small>`))); return s }))
const slots = $$('.slot'), sentTo = new Set()
let round = 0
const mediaBtns = TM.items.map((it, i) => { const li = el('li'), b = el('button', '', icon(...LOOK[i]) + `<span>${it[0].replace(/([._])/g, '$1<wbr>')}</span>`); b.type = 'button'; b.draggable = true; li.append(b); mediaFiles.append(li)
  b.onclick = () => sendMedia(i); b.ondragstart = e => { e.dataTransfer.setData('text/plain', it[0]); e.dataTransfer.effectAllowed = 'copy'; dragged = i }; b.ondragend = () => { dragged = -1; phoneBox.classList.remove('over') }
  return b })
let dragged = -1
function mediaState() { const all = sentTo.size === slots.length; mediaAll.textContent = all ? TM.again : TM.all; return all }
function sendMedia(i, told = true) {
  if (sentTo.has(i)) return
  sentTo.add(i); const b = mediaBtns[i], from = b.querySelector('svg'), to = slots[i].firstElementChild, now = round
  if (told) mediaHint.textContent = TM.items[i][3]
  const held = document.activeElement === b
  const a = from.getBoundingClientRect(), z = to.getBoundingClientRect(); b.disabled = true; mediaState()
  if (held) (mediaBtns.find(x => !x.disabled) || mediaAll).focus({ preventScroll: true })
  const land = () => { if (now === round) slots[i].classList.add('in') }
  if (still.matches || !b.animate) return land()
  const f = el('div', 'media-fly'); f.append(from.cloneNode(true)); const home = $('#media-demo').getBoundingClientRect()
  Object.assign(f.style, { left: a.left - home.left + 'px', top: a.top - home.top + 'px', width: a.width + 'px', height: a.height + 'px' }); $('#media-demo').append(f)
  const x = z.left + z.width / 2 - a.left - a.width / 2, y = z.top + z.height / 2 - a.top - a.height / 2
  f.animate([{ transform: 'none' }, { transform: `translate(${x * .45}px,${y * .45 - 70}px) rotate(-10deg) scale(1.25)`, offset: .5 }, { transform: `translate(${x}px,${y}px) scale(.8)` }], { duration: 620, easing: 'cubic-bezier(.45,0,.3,1)' }).finished.then(land, () => {}).then(() => f.remove())
}
mediaAll.onclick = () => {
  const now = ++round
  if (sentTo.size === slots.length) { sentTo.clear(); slots.forEach(s => s.classList.remove('in')); mediaBtns.forEach(b => b.disabled = false); mediaHint.textContent = TM.idle; mediaState(); return }
  round = now - 1
  const left = TM.items.map((_, i) => i).filter(i => !sentTo.has(i))
  mediaAll.disabled = true
  left.forEach((i, n) => setTimeout(() => sendMedia(i, false), still.matches ? 0 : n * 130))
  setTimeout(() => { mediaAll.disabled = false; mediaState(); mediaHint.textContent = TM.done }, still.matches ? 0 : left.length * 130 + 500)
}
phoneBox.ondragover = e => { if (dragged < 0) return; e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; phoneBox.classList.add('over') }
phoneBox.ondragleave = e => { if (!phoneBox.contains(e.relatedTarget)) phoneBox.classList.remove('over') }
phoneBox.ondrop = e => { if (dragged < 0) return; e.preventDefault(); phoneBox.classList.remove('over'); const i = dragged; dragged = -1; sendMedia(i) }
mediaHint.textContent = TM.idle; mediaState()

/* ---------- Renaming ---------- */
const OLD = ['IMG_4021.jpg', 'IMG_4022.jpg', 'IMG_4025.heic', 'IMG_4031.jpg', 'DSC00817.png', 'IMG_4038.mov'], ren = $('#ren'), rows = $('#ren-rows')
rows.append(...OLD.map(n => el('tr', '', `<td>${n}</td><td></td>`)))
ren.onsubmit = e => e.preventDefault()
function rename() {
  const v = Object.fromEntries(new FormData(ren)), nn = ren.newName.value
  ren.find.disabled = ren.to.disabled = !!nn
  OLD.forEach((o, i) => {
    const dot = o.lastIndexOf('.'); let b = o.slice(0, dot); const n = String(i + 1).padStart(2, '0')
    if (nn) b = nn; else if (v.find) b = b.replace(new RegExp(v.find.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi'), () => v.to || '')
    b = (v.prefix || '') + b; b = v.num === 'start' ? n + ' ' + b : v.num === 'end' ? b + ' ' + n : b
    const now = b + o.slice(dot), td = rows.children[i].lastChild, was = td.dataset.v || ''
    if (now === was) return
    td.dataset.v = now
    if (now === o) return td.replaceChildren(el('em', '', T.same))
    let p = 0; while (p < was.length && was[p] === now[p]) p++
    td.replaceChildren(...[...now].map((ch, j) => { const s = el('span', j >= p ? 'new' : ''); s.textContent = ch; s.style.animationDelay = i * 25 + (j - p) * 12 + 'ms'; return s }))
  })
}
ren.oninput = rename; ren.newName.value = T.renameTo; rename()

/* ---------- Search ---------- */
const q = $('#q'), results = $('#results')
results.append(...F.map(f => { const li = el('li', '', icon(f.kind, f.color)); li.append(f.name); return li }))
const KINDS = { folder: 'folder folders папка папки', image: 'image images picture pictures photo photos изображение изображения картинка картинки фото', movie: 'movie movies video videos видео фильм фильмы', audio: 'music audio музыка аудио', zip: 'archive archives архив архивы', pdf: 'pdf', sheet: 'spreadsheet таблица', iso: 'diskimage образ', doc: 'document documents документ документы' }
const unit = u => /^(g|г)/i.test(u) ? 1000 : /^(k|к)/i.test(u) ? .001 : 1
function test(f, w) {
  const m = w.match(/^([^:]+):(.+)$/), key = m && m[1], val = m && m[2]
  if (m && /^(kind|тип)$/.test(key)) return val.split(',').some(x => (KINDS[f.kind] || '').split(' ').includes(x) || (KINDS.doc.split(' ').includes(x) && /pdf|sheet/.test(f.kind)))
  if (m && /^(ext|расширение)$/.test(key)) return val.split(',').some(x => f.name.toLowerCase().endsWith('.' + x.replace(/^\./, '')))
  if (m && /^(size|размер)$/.test(key)) { const s = val.match(/^([<>])=?([\d.,]+)\s*([a-zа-я]*)$/i); if (s) { if (f.kind === 'folder') return false; const n = parseFloat(s[2].replace(',', '.')) * unit(s[3]); return s[1] === '>' ? f.mb > n : f.mb < n } }
  if (m && /^(date|дата)$/.test(key)) { const s = val.match(/^([<>])(\d{4}-\d\d-\d\d)$/); if (s) { const d = new Date(s[2] + 'T12:00'); return s[1] === '>' ? f.date > d : f.date < d } }
  return f.name.toLowerCase().includes(w)
}
function find() {
  const ws = q.value.toLowerCase().trim().split(/\s+/).filter(Boolean); let n = 0
  F.forEach((f, i) => { const ok = ws.every(w => test(f, w)); n += ok; results.children[i].classList.toggle('no', !ok) })
  $('#found').textContent = T.found.replace('{n}', n)
  $$('#queries button').forEach(b => b.setAttribute('aria-pressed', b.textContent === q.value))
}
T.queries.forEach(t => { const b = el('button'); b.type = 'button'; b.textContent = t; b.onclick = () => { q.value = q.value === t ? '' : t; find() }; $('#queries').append(b) })
q.oninput = find; q.value = T.queries[0]; find()

/* ---------- More ---------- */
const SYM = ['M3 5h18v14H3zM12 5v14', 'M9 18V5l11-2v13M9 18a3 3 0 11-6 0 3 3 0 016 0zM20 16a3 3 0 11-6 0 3 3 0 016 0z', 'M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15', 'M4 4h16v5H4zM5 9v11h14V9M10 13h4', 'M3 5h18l-7 8v6l-4 2v-8z', 'M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4M4 12h16', 'M4 15L14 5l6 6-9 9H8zM9 10l6 6M8 20h12', 'M9 6L4 11l5 5M4 11h10a5 5 0 010 10h-3', 'M4 20V4M4 20h16M7 15l4-5 3 3 5-7', 'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12zM12 9a3 3 0 100 6 3 3 0 000-6', 'M3 17h18M6 13V7h5v6zM13 13V7h5v6z']
const BACK = '<svg viewBox="0 0 596 480"><path d="M18 440V50Q18 12 56 12h150q24 0 38 20l28 34h268q38 0 38 38v336z" fill="#e29614"/></svg>'
const FRONT = '<svg class="front" viewBox="0 0 596 480"><rect y="102" width="596" height="368" rx="38" fill="#ffce46"/><path d="M0 330h596v74H0z" fill="#1f79ee"/><rect x="30" y="102" width="536" height="8" rx="4" fill="#fff" opacity=".6"/></svg>'
const big = $('#bigfolder'), mt = $('#more-text'); big.innerHTML = BACK + '<div></div>' + FRONT
let shown = -1
function show(i) {
  if (i === shown) return; shown = i
  big.children[1].replaceWith(el('div', 'sheet', `<svg class="sym" viewBox="0 0 24 24"><path d="${SYM[i]}"/></svg>`)); mt.textContent = T.more[i][1]
  $$('#more-list button').forEach((b, n) => b.setAttribute('aria-pressed', n === i))
}
$$('#more-list button').forEach((b, i) => { b.onclick = b.onfocus = () => show(i); b.onpointerenter = e => { if (e.pointerType === 'mouse') show(i) } })
show(0)

/* ---------- Download: files dive into the folder ---------- */
const mouth = $('#mouth'); mouth.innerHTML = BACK + FRONT
const fly = [1, 5, 3, 9, 14, 7, 11, 16, 13, 6].map((n, i) => { const d = el('span', 'fly', icon(F[n].kind, F[n].color)); mouth.insertBefore(d, mouth.lastChild); return { d, a: Math.PI * (1.04 + .92 * (i * 3 % 10) / 9), dist: 1 + (i % 3) * .22, i, e: 1 } })
let burst = 0
mouth.onclick = () => { burst = performance.now() }
let getOn = false
vis($('#get'), on => { if (on && !getOn) { getOn = true; requestAnimationFrame(dive) } else getOn = on })
function dive(now) {
  if (!getOn) return
  const r = mouth.getBoundingClientRect(), p = clamp((innerHeight * 1.02 - r.top) / (innerHeight * .62)), reach = Math.min(innerWidth * .4, 560), pop = burst ? Math.sin(Math.PI * clamp((now - burst) / 1300)) : 0
  for (const f of fly) {
    const goal = still.matches ? (burst && pop > .1 ? .4 : 1) : Math.min(ease(clamp(p * 1.5 - f.i * .05)), 1 - pop * .85)
    f.e += (goal - f.e) * .16
    const out = 1 - f.e
    f.d.style.transform = `translate(${Math.cos(f.a) * reach * out * f.dist}px,${Math.sin(f.a) * reach * .62 * out * f.dist}px) rotate(${out * 200 * (f.i % 2 ? 1 : -1)}deg) scale(${lerp(.75, 1.15, clamp(out * 2))})`
  }
  requestAnimationFrame(dive)
}

/* The latest version, straight from GitHub; without an answer the page keeps the one it was published with */
let asked = false
vis($('#get'), on => { if (!on || asked) return; asked = true
  fetch('https://api.github.com/repos/dancheskus/WinEx/releases/latest').then(r => r.ok ? r.json() : Promise.reject()).then(j => {
    const z = j.assets.find(a => /^WinEx-[\d.]+\.zip$/.test(a.name)); if (!z) return
    $$('.dl').forEach(a => a.href = z.browser_download_url); $('#ver').textContent = T.version.replace('{v}', j.tag_name.replace(/^v/, '')).replace('{s}', size(Math.round(z.size / 1e6))) + '.'
  }).catch(() => {})
})
addEventListener('scroll', () => { readScroll() }, { passive: true })
let rt; addEventListener('resize', () => { clearTimeout(rt); rt = setTimeout(() => { layout(); readScroll() }, 60) })
})()
