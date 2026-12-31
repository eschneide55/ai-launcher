// Knowledge: everything the AIs have written down (the wiki, the company's wiki, what each venture knows) as a web of pages and their links, the
// whole or one topic with what belongs to it. The pages come from `brain graph`; a page is read here, changed in the editor or in Obsidian.
'use strict';

const Web = (() => {
  const COLORS = ['#f56fdc', '#7288ff', '#45c4ff', '#a878ff', '#ff9d78', '#57dfc0', '#e2a6ff', '#9fd0ff', '#ff9fbf', '#a8b4ff'];
  let G = null, nodes = [], links = [], c, g, box, list, field, head, reader, W = 0, H = 0, cam = { x: 0, y: 0, k: 1 }, heat = 0, going = 0, over = null, held = null, pan = null, shown = null, scope = { kind: 'all' }, found = null, chats = false, want = '', shutG = new Set(), timer, moved = false, fit = true, settle = 0;                      // settle: steps of the first arranging still to do
  const glow = new Map(), wide = new Map();                  // drawn or measured once: the light round a page of each colour, and how wide a name is
  const light = col => { let s = glow.get(col); if (!s) { s = document.createElement('canvas'); s.width = s.height = 128; const q = s.getContext('2d'), l = q.createRadialGradient(64, 64, 10.24, 64, 64, 64); l.addColorStop(0, col + '55'); l.addColorStop(1, col + '00'); q.fillStyle = l; q.fillRect(0, 0, 128, 128); glow.set(col, s); } return s; };
  const half = (t, big) => { const k = (big ? '+' : '') + t; let w = wide.get(k); if (w === undefined) { w = g.measureText(t).width / 2 + 3; if (document.fonts.check('12px Inter')) wide.set(k, w); } return w; };
  
  const by = id => nodes.find(n => n.id === id), color = n => n.chat ? AI[n.agent]?.[1] || '#cfc8ff' : COLORS[n.g % COLORS.length];

  function build() {
    if (box) return; const cv = h('canvas', { tabindex: '0', 'aria-label': 'The web of all pages. The list on the left has the same pages.' }); c = cv; g = c.getContext('2d');
    field = h('input', { type: 'text', placeholder: 'Search what is known', spellcheck: 'false', 'aria-label': 'Search what is known', oninput: () => { clearTimeout(timer); timer = setTimeout(() => find(field.value), 200); }, onkeydown: e => { if (e.key === 'Enter') { const n = found && nodes.filter(x => found.has(x.id)).sort((a, b) => found.get(a.id) - found.get(b.id))[0]; if (n) choose(n, true); } if (e.key === 'Escape' && field.value) { e.stopPropagation(); field.value = ''; find(''); } } });
    list = h('div.topics'); head = h('div.told2'); reader = h('aside.reader.away', { 'aria-label': 'The page' });
    const look = toggle(chats, 'Chats too', v => { chats = v; make(); });
    box = h('div.sky', {}, c, head, h('div.tools', {}, look, act('glass', 'Everything', () => scoped({ kind: 'all' }))), reader);
    $('web').append(h('section.pane', { 'aria-label': 'Topics' }, h('label.find', {}, icon('M10.5 5a5.5 5.5 0 1 1 0 11 5.5 5.5 0 0 1 0-11zM15 15l4.5 4.5'), field), list), box);
    new ResizeObserver(size).observe(box); c.onpointerdown = down; c.onpointermove = moving; c.onpointerup = up; c.onpointerleave = () => { if (!held && !pan) hover(null); }; c.onwheel = e => { e.preventDefault(); zoom(e.deltaY < 0 ? 1.14 : 1 / 1.14, e.offsetX, e.offsetY); };
    c.ondblclick = e => { const n = at(e.offsetX, e.offsetY); if (n && !n.chat) scoped({ kind: 'page', id: n.id }); };
  }
  function size() { const k = devicePixelRatio; W = box.clientWidth; H = box.clientHeight; if (!W) return; c.width = Math.round(W * k); c.height = Math.round(H * k); wake(0); }

  // ---------- what is shown ----------
  function make() {
    if (!G) return; const old = new Map(nodes.map(n => [n.id, n])); let ns = G.nodes.map((n, i) => ({ ...n, i })), ls = G.links.map(([a, b]) => [ns[a], ns[b]]);
    if (chats) { const page = p => ns.find(n => n.id === S.cards[p]?.page); for (const x of S.chats.slice(0, 160)) { const p = x.project && page(x.project); if (!p) continue; const n = { id: x.ref, title: x.title || 'Untitled', chat: x, agent: x.agent, g: p.g, words: 0 }; ns.push(n); ls.push([n, p]); } }
    if (scope.kind === 'group') { const own = new Set(ns.filter(n => scope.groups.includes(n.g) && !n.chat)), near = new Set(own); for (const [a, b] of ls) { if (own.has(a)) near.add(b); if (own.has(b)) near.add(a); } ns = ns.filter(n => near.has(n)); ns.forEach(n => { n.far = !own.has(n); }); }
    if (scope.kind === 'page') { const me = ns.find(n => n.id === scope.id), near = new Map([[me, 0]]); let edge = [me]; for (let d = 1; d < 3; d++) { const next = []; for (const e of edge) for (const [a, b] of ls) { const o = a === e ? b : b === e ? a : null; if (o && !near.has(o) && !(d > 1 && near.size > 60)) { near.set(o, d); next.push(o); } } edge = next; } ns = ns.filter(n => near.has(n)); ns.forEach(n => { n.far = near.get(n) > 1; }); }
    const has = new Set(ns); links = ls.filter(([a, b]) => has.has(a) && has.has(b)); nodes = ns; const deg = new Map(); for (const [a, b] of links) { deg.set(a, (deg.get(a) || 0) + 1); deg.set(b, (deg.get(b) || 0) + 1); }
    const groups = [...new Set(nodes.map(n => n.g))]; nodes.forEach((n, i) => { const o = old.get(n.id), a = 2 * Math.PI * groups.indexOf(n.g) / groups.length, r = 60 + 30 * Math.sqrt(groups.length); n.deg = deg.get(n) || 0; n.r = n.chat ? 2.4 : 3.6 + Math.min(9, Math.sqrt(n.deg) * 1.9 + Math.sqrt(n.words || 0) / 26); n.x = o?.x ?? Math.cos(a) * r + Math.cos(i * 2.4) * (12 + i % 40); n.y = o?.y ?? Math.sin(a) * r + Math.sin(i * 2.4) * (12 + i % 40); n.vx = n.vy = 0; });
    if (scope.kind === 'page') { const me = by(scope.id); if (me) me.r += 3; } fit = true; heat = 1; settle = still() ? 320 : 90; drawList2(); wake(heat);
    const pages = nodes.filter(n => !n.chat).length, name = scope.kind === 'all' ? 'Everything that is known' : scope.kind === 'group' ? scope.name : by(scope.id)?.title; head.replaceChildren(h('b', {}, name || ''), `${pages} page${pages === 1 ? '' : 's'}, ${links.length} links` + (scope.kind === 'all' ? '' : ', with what belongs to it'));
  }
  function scoped(s) { scope = s; make(); if (s.kind === 'page') { const n = by(s.id); if (n) choose(n); } else if (s.kind === 'all') read(null); }
  function drawList2() {
    const top = list.scrollTop, count = G.groups.map((_, i) => G.nodes.filter(n => n.g === i).length), kids = [h('button.topic' + (scope.kind === 'all' && !shown ? '.on' : ''), { onclick: () => scoped({ kind: 'all' }) }, h('i.dot', { '--a': '#fff' }), h('span', {}, 'Everything'), h('small', {}, G.nodes.length))]; let area = '';
    G.groups.forEach((x, i) => {
      if (!count[i]) return;
      if (x.area !== area) { area = x.area; const all = G.groups.map((y, k) => y.area === area ? k : -1).filter(k => k >= 0); kids.push(h('button.topic.head', { title: `Only ${area}`, onclick: () => scoped({ kind: 'group', groups: all, name: area }) }, h('span', {}, area))); }
      const open = !shutG.has(x.name) && (count[i] < 13 || found || scope.groups?.includes(i)), on = scope.kind === 'group' && scope.groups.length === 1 && scope.groups[0] === i;
      kids.push(h('button.topic' + (on ? '.on' : ''), { onclick: () => { if (on) { shutG.has(x.name) ? shutG.delete(x.name) : shutG.add(x.name); drawList2(); } else { shutG.delete(x.name); scoped({ kind: 'group', groups: [i], name: x.name }); } } }, h('i.dot', { '--a': COLORS[i % COLORS.length] }), h('span', {}, x.name), h('small', {}, count[i])));
      if (open) for (const n of G.nodes.filter(n => n.g === i && (!found || found.has(n.id))).sort((a, b) => a.title.localeCompare(b.title))) kids.push(h('button.topic.sub' + (shown?.id === n.id ? '.on' : ''), { title: n.about || n.title, onclick: () => scoped({ kind: 'page', id: n.id }) }, h('i.dot', { '--a': COLORS[i % COLORS.length] }), h('span', {}, n.title)));
    });
    list.replaceChildren(...kids); list.scrollTop = top;
  }
  function find(q) {
    q = q.trim(); if (!q) { found = null; drawList2(); return wake(0); } const w = q.toLowerCase().split(/\s+/); found = new Map(); nodesAll().forEach(n => { const t = `${n.title} ${n.about || ''}`.toLowerCase(); if (w.every(x => t.includes(x))) found.set(n.id, n.title.toLowerCase().includes(w[0]) ? 0 : 1); });
    drawList2(); wake(0); send('webFind', { q });
  }
  const nodesAll = () => G?.nodes || [];

  // ---------- the forces ----------
  function step() {
    const n = nodes.length, k = heat; for (let i = 0; i < n; i++) { const a = nodes[i]; for (let j = i + 1; j < n; j++) { const b = nodes[j]; let dx = a.x - b.x, dy = a.y - b.y, d = dx * dx + dy * dy; if (d > 90000) continue; if (d < 1) { dx = .5 - (i % 2); dy = .5; d = 1; } const f = (a.g === b.g ? 620 : 980) * k * (a.chat || b.chat ? .45 : 1) / d, l = Math.sqrt(d), m = Math.min(f, 9) / l; a.vx += dx * m; a.vy += dy * m; b.vx -= dx * m; b.vy -= dy * m; } a.vx -= a.x * .010 * k; a.vy -= a.y * .013 * k; }
    for (const [a, b] of links) { const dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy) || 1, f = (d - (a.chat || b.chat ? 34 : 74)) * .05 * k / Math.sqrt(Math.max(1, Math.min(a.deg, b.deg) * .6)); a.vx += dx / d * f; a.vy += dy / d * f; b.vx -= dx / d * f; b.vy -= dy / d * f; }
    for (const a of nodes) { if (a === held) { a.vx = a.vy = 0; continue; } a.vx *= .72; a.vy *= .72; a.x += a.vx; a.y += a.vy; } heat *= .985;
  }
  function frame(now) { if (!nodes.length || !W) return; const m = 46, x = nodes.map(n => n.x), y = nodes.map(n => n.y), x0 = Math.min(...x), x1 = Math.max(...x), y0 = Math.min(...y), y1 = Math.max(...y), side = reader.classList.contains('away') ? 0 : Math.min(380, W * .6), k = Math.min(1.7, Math.max(.2, Math.min((W - side - 2 * m) / (x1 - x0 || 1), (H - 2 * m - 34) / (y1 - y0 || 1)))), to = { k, x: (W - side) / 2 - k * (x0 + x1) / 2, y: (H + 8) / 2 - k * (y0 + y1) / 2 }, s = now ? 1 : .12; cam.k += (to.k - cam.k) * s; cam.x += (to.x - cam.x) * s; cam.y += (to.y - cam.y) * s; }
  function wake(h = .3) { heat = Math.max(heat, h); if (!going && view === 'web' && G) going = requestAnimationFrame(tick); }
  function tick() {
    going = 0; if (view !== 'web' || document.hidden) return;
    if (settle > 0) { const t = performance.now(); while (settle > 0 && performance.now() - t < 7) { step(); settle--; } frame(true); if (!still() || !settle) draw(); going = requestAnimationFrame(tick); return; }      // a few steps a frame, so that nothing stands still meanwhile
    const live = heat > .02 && !still() || held; if (live) { step(); if (fit && !held) frame(); } draw(); if (live) going = requestAnimationFrame(tick); }

  // ---------- the picture ----------
  function draw() {
    const k = devicePixelRatio; g.setTransform(k, 0, 0, k, 0, 0); g.clearRect(0, 0, W, H); const focus = over || shown && by(shown.id), near = new Set(focus ? [focus] : []); if (focus) for (const [a, b] of links) { if (a === focus) near.add(b); if (b === focus) near.add(a); }
    const X = n => cam.x + n.x * cam.k, Y = n => cam.y + n.y * cam.k, dim = n => (found ? !found.has(n.id) : focus ? !near.has(n) : false);
    for (const [a, b] of links) { const hot = focus && (a === focus || b === focus); g.strokeStyle = hot ? 'rgba(226, 214, 255, .75)' : `rgba(178, 172, 255, ${focus || found ? .10 : a.chat ? .12 : .24})`; g.lineWidth = hot ? 1.3 : .8; const mx = (X(a) + X(b)) / 2 + (Y(b) - Y(a)) * .08, my = (Y(a) + Y(b)) / 2 - (X(b) - X(a)) * .08; g.beginPath(); g.moveTo(X(a), Y(a)); g.quadraticCurveTo(mx, my, X(b), Y(b)); g.stroke(); }
    const s = Math.max(.75, Math.min(1.5, cam.k));
    for (const n of nodes) { const x = X(n), y = Y(n), r = n.r * s, d = dim(n), col = color(n); g.globalAlpha = d ? .22 : n.far ? .6 : 1; if (!n.chat && !d) { g.drawImage(light(col), x - r * 2.5, y - r * 2.5, r * 5, r * 5); } g.fillStyle = col; g.beginPath(); g.arc(x, y, r, 0, 7); g.fill(); if (!n.chat) { g.fillStyle = 'rgba(255, 255, 255, .5)'; g.beginPath(); g.arc(x - r * .28, y - r * .3, r * .36, 0, 7); g.fill(); } if (n === focus || found?.has(n.id)) { g.strokeStyle = '#fff'; g.lineWidth = 1.4; g.beginPath(); g.arc(x, y, r + 2.5, 0, 7); g.stroke(); } g.globalAlpha = 1; }
    // Names: the chosen one and its neighbours first, then the largest, as far as they do not cover each other.
    const taken = [], order = nodes.filter(n => !dim(n) && (!n.chat || near.has(n) && near.size < 24 || n === over)).sort((a, b) => (b === focus) - (a === focus) || near.has(b) - near.has(a) || b.r - a.r); g.textAlign = 'center'; g.textBaseline = 'top';
    for (const n of order) { const big = n === focus; g.font = `${big ? 600 : 450} ${big ? 12.5 : 11}px Inter`; const t = n.title.length > 34 ? n.title.slice(0, 33) + '\u2026' : n.title, w = half(t, big), x = X(n), y = Y(n) + n.r * s + 4, q = [x - w, y - 1, x + w, y + 14]; if (!big && taken.some(b => q[0] < b[2] && q[2] > b[0] && q[1] < b[3] && q[3] > b[1])) continue; taken.push(q); g.lineWidth = 3; g.strokeStyle = 'rgba(14, 12, 62, .75)'; g.lineJoin = 'round'; g.strokeText(t, x, y); g.fillStyle = big || near.has(n) ? '#fff' : 'rgba(228, 224, 255, .82)'; g.fillText(t, x, y); }
  }
  // ---------- the pointer ----------
  const at = (px, py) => { let best = null, d = 13; for (const n of nodes) { const l = Math.hypot(cam.x + n.x * cam.k - px, cam.y + n.y * cam.k - py) - n.r * Math.max(.75, Math.min(1.5, cam.k)); if (l < d) { d = l; best = n; } } return best; };
  const hover = n => { if (n === over) return; over = n; c.classList.toggle('over', !!n); wake(0); };
  function zoom(f, x, y) { const k = Math.max(.2, Math.min(4, cam.k * f)); cam.x = x - (x - cam.x) * k / cam.k; cam.y = y - (y - cam.y) * k / cam.k; cam.k = k; fit = false; wake(0); }
  function down(e) { c.setPointerCapture(e.pointerId); moved = false; const n = at(e.offsetX, e.offsetY); if (n) held = n; else pan = { x: e.offsetX - cam.x, y: e.offsetY - cam.y }; held && (held.from = [e.offsetX, e.offsetY]); }
  function moving(e) { if (held) { if (!moved && Math.hypot(e.offsetX - held.from[0], e.offsetY - held.from[1]) < 4) return; moved = true; fit = false; held.x = (e.offsetX - cam.x) / cam.k; held.y = (e.offsetY - cam.y) / cam.k; c.classList.add('drag'); wake(.35); } else if (pan) { moved = true; fit = false; cam.x = e.offsetX - pan.x; cam.y = e.offsetY - pan.y; c.classList.add('drag'); wake(0); } else hover(at(e.offsetX, e.offsetY)); }
  function up() { const n = held; held = pan = null; c.classList.remove('drag'); if (!moved) n ? choose(n) : read(null); }

  // ---------- one page ----------
  function choose(n, near) { if (near && scope.kind !== 'page') scope = { kind: 'page', id: n.id }, make(); shown = by(n.id) || n; drawList2(); if (n.chat) readChat(n.chat); else { reader.dataset.id = n.id; send('note', { id: n.id }); } wake(0); }
  function read(kids) { if (!kids) { shown = null; reader.classList.add('away'); reader.inert = true; drawList2(); if (fit) wake(.05); return wake(0); } reader.replaceChildren(...kids); reader.classList.remove('away'); reader.inert = false; if (fit) wake(.06); }
  const shut = () => h('button.icon', { title: 'Close', style: 'margin:-6px -4px 0 0', onclick: () => read(null) }, icon('m7.5 7.5 9 9m0-9-9 9'));
  function readChat(x) { read([h('header', {}, h('b', {}, x.title || 'Untitled'), shut()), h('p.meta', {}, `${tellModel(x.agent, x.model)}  \u00b7  ${when(x.ended)}  \u00b7  ${x.project}`), h('div.md', {}, h('h3', {}, 'You asked'), h('p', {}, x.first || '\u2013'), h('h3', {}, 'Last answer'), h('p', {}, x.last || '\u2013')), h('div.row', {}, act('glass', 'Go on with this chat', () => send('resume', { ref: x.ref })))]); }
  function note(m) {
    if (reader.dataset.id !== m.id) return; const n = nodesAll().find(x => x.id === m.id); if (!n) return; const dir = m.id.split('/').slice(0, -1), i = nodesAll().indexOf(n), to = new Set(), from = new Set(); for (const [a, b] of G.links) { if (a === i) to.add(b); if (b === i) from.add(a); }
    const go = ref => { if (/^[a-z]+:/i.test(ref)) return null; const p = [...dir]; for (const s of decodeURIComponent(ref.split('#')[0]).split('/')) { if (s === '..') p.pop(); else if (s && s !== '.') p.push(s); } const t = nodesAll().find(x => x.id === p.join('/')); return t && (() => jump(t)); }, jump = t => { if (by(t.id)) choose(by(t.id)); else scoped({ kind: 'page', id: t.id }); };
    const chips = ks => h('div.pick', {}, ks.map(k => G.nodes[k]).map(t => h('button', { title: t.about || t.title, onclick: () => jump(t) }, t.title.length > 30 ? t.title.slice(0, 29) + '\u2026' : t.title))), near = [...new Set([...to, ...from])];
    read([h('header', {}, h('b', {}, n.title), shut()), h('p.meta', {}, [G.groups[n.g]?.name, `${n.words} words`, n.updated && `changed ${ago(n.updated).replace('now', 'just now').replace(/(min|h|d)$/, '$1 ago')}`].filter(Boolean).join('  \u00b7  ')), near.length ? chips(near) : null, md(m.text.replace(/^(---\r?\n[\s\S]*?\r?\n---\r?\n)?\s*# .*\r?\n/, ''), go), h('div.row', {}, act('glass', 'Its web', () => scoped({ kind: 'page', id: n.id })), act('glass', 'Edit', () => send('page', { file: n.id })), G.obsidian && act('glass', 'Obsidian', () => send('obsidian', { file: n.id })))].filter(Boolean)); reader.querySelector('.md').scrollTop = 0;
  }
  return {
    open() { build(); size(); send('graph'); if (G) wake(.05); else head.replaceChildren(h('b', {}, 'Reading the notes\u2026')); }, close() { over = null; },
    show(id) { if (!id) return; if (G) scoped({ kind: 'page', id }); else want = id; }, search(q) { build(); field.value = q || ''; if (G) find(field.value); },
    got(m) { if (m.type === 'note') return note(m); if (m.found) { if (m.q === field.value.trim() && found) { m.found.forEach((id, i) => { if (!found.has(id)) found.set(id, 2 + i); }); drawList2(); wake(0); } return; } if (!m.nodes) { head.replaceChildren(h('b', {}, m.problem || 'The notes could not be read.')); return; } const key = JSON.stringify([m.nodes.map(n => [n.id, n.updated]), m.links.length]); if (G?.key === key) return; G = { ...m, key }; make(); if (want) { scoped({ kind: 'page', id: want }); want = ''; } if (field.value) find(field.value); },
    ahead() { if (!G && !box) { build(); send('graph'); } },              // the pointer is on the tab: have it read by the time it is clicked
    pose() { fit = true; settle = 0; for (let i = 0; i < 260; i++) step(); frame(true); draw(); },
  };
})();
