// The neural network behind the glass: faint, still, one drawing. Only when something is chosen or started, a weak signal runs along a few of its fibres.
//
//   Net.start(canvas)   Net.fire(x, y)   Net.calm(true|false)
'use strict';

const Net = (() => {
  let c, g, W = 0, H = 0, cells = [], fibres = [], still = null, runs = [], calm = false, busy = false;
  const random = s => () => { s |= 0; s = s + 0x6D2B79F5 | 0; let t = Math.imul(s ^ s >>> 15, 1 | s); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
  const at = (f, t) => { const u = 1 - t; return [u * u * f.a.x + 2 * u * t * f.mx + t * t * f.b.x, u * u * f.a.y + 2 * u * t * f.my + t * t * f.b.y]; };
  function build() {
    const r = random(11), k = devicePixelRatio; W = innerWidth; H = innerHeight; c.width = Math.round(W * k); c.height = Math.round(H * k); g.setTransform(k, 0, 0, k, 0, 0); cells = []; fibres = [];
    for (let i = 0; i < 900 && cells.length < W * H / 13000; i++) { const p = { x: r() * W, y: r() * H, s: .8 + r() * 1.5, near: [] }; if (cells.every(q => Math.hypot(p.x - q.x, p.y - q.y) > 62)) cells.push(p); }
    for (const a of cells) for (const b of [...cells].sort((p, q) => Math.hypot(a.x - p.x, a.y - p.y) - Math.hypot(a.x - q.x, a.y - q.y)).slice(1, 4)) if (!a.near.some(f => f.a === b || f.b === b)) { const f = { a, b, mx: (a.x + b.x) / 2 + (r() - .5) * 46, my: (a.y + b.y) / 2 + (r() - .5) * 46 }; fibres.push(f); a.near.push(f); b.near.push(f); }
    still = document.createElement('canvas'); still.width = c.width; still.height = c.height; const s = still.getContext('2d'); s.setTransform(k, 0, 0, k, 0, 0); s.lineWidth = .8;
    for (const f of fibres) { s.strokeStyle = 'rgba(178, 176, 255, .085)'; s.beginPath(); s.moveTo(f.a.x, f.a.y); s.quadraticCurveTo(f.mx, f.my, f.b.x, f.b.y); s.stroke(); }
    for (const p of cells) { s.fillStyle = 'rgba(205, 202, 255, .15)'; s.beginPath(); s.arc(p.x, p.y, p.s, 0, 7); s.fill(); } show();
  }
  function show() { g.clearRect(0, 0, W, H); if (still) g.drawImage(still, 0, 0, W, H); }
  function draw(now) {
    show(); runs = runs.filter(r => now < r.t0 + r.ms + 420);
    for (const r of runs) { const p = (now - r.t0) / r.ms; if (p < 0) continue; const fade = r.power * Math.max(0, 1 - Math.max(0, now - r.t0 - r.ms) / 420), end = Math.min(1, p); g.lineWidth = 1.1; g.strokeStyle = `rgba(196, 180, 255, ${.34 * fade})`; g.beginPath(); for (let i = 0; i <= 12; i++) { const t = Math.max(0, end - .5) + (end - Math.max(0, end - .5)) * i / 12, [x, y] = at(r.f, r.back ? 1 - t : t); i ? g.lineTo(x, y) : g.moveTo(x, y); } g.stroke(); if (p < 1) { const [x, y] = at(r.f, r.back ? 1 - end : end); g.fillStyle = `rgba(232, 224, 255, ${.6 * fade})`; g.beginPath(); g.arc(x, y, 1.5, 0, 7); g.fill(); } }
    if (runs.length) requestAnimationFrame(draw); else { busy = false; show(); }
  }
  return {
    start(canvas) { c = canvas; g = c.getContext('2d'); build(); let t; addEventListener('resize', () => { clearTimeout(t); t = setTimeout(build, 80); }); },
    calm(on) { calm = on; if (on) { runs = []; show(); } },
    fire(x, y, power = 1) {
      if (calm || !cells.length || document.hidden) return; const from = cells.reduce((a, b) => (Math.hypot(b.x - x, b.y - y) < Math.hypot(a.x - x, a.y - y) ? b : a)), seen = new Set([from]), now = performance.now(); let edge = [[from, 0, power]];
      for (let step = 0; step < 4; step++) { const next = []; for (const [p, t, w] of edge) for (const f of p.near) { const q = f.a === p ? f.b : f.a; if (seen.has(q)) continue; seen.add(q); const ms = Math.hypot(q.x - p.x, q.y - p.y) * 2.6; runs.push({ f, back: f.b === p, t0: now + t, ms, power: w }); next.push([q, t + ms, w * .62]); } edge = next; }
      if (!busy) { busy = true; requestAnimationFrame(draw); }
    },
  };
})();
