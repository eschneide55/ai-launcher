// The launcher's window: shows what Page.ps1 sends and sends back what the user does. It knows nothing about files, git or the AIs.
//   from PowerShell: { type: 'state' | 'running' | 'unread' | 'accounts' | 'sync' | 'ask' | 'chats' | 'usage' | 'answer' | 'decided' | 'heard' | 'graph' | 'note' | 'skills' | ... }
//   to PowerShell:   { do: 'ready' | 'select' | 'new' | 'resume' | 'reply' | ... }  (the list: Receive-Page in Page.ps1)
// This file: the list, the chosen project, menus, keys. sheets.js: what is asked, plans, chats, ask several. auto.js, web.js (Knowledge), skills.js.
// Opened in a browser it runs on made-up data (mock.js): index.html?sheet=agent, ?sheet=chats, ?view=web, ?pose=4
'use strict';

const $ = id => document.getElementById(id), web = window.chrome?.webview;
const send = (what, more = {}) => web ? web.postMessage({ do: what, ...more }) : window.Mock?.(what, more);
const AI = { claude: ['Claude', '#ffb08f'], codex: ['Codex', '#7cc4ff'], agy: ['agy', '#86efc4'], deepseek: ['DeepSeek', '#b79cff'] }, AIS = Object.keys(AI);
const TINTS = ['#f56fdc', '#7288ff', '#45c4ff', '#a878ff', '#ff9d78', '#57dfc0'], OTHERS = ['#7288ff', '#f56fdc', '#a878ff', '#45c4ff', '#7288ff', '#a878ff'];   // of the categories, and of the open items beside each
let S = { categories: [], chats: [], cards: {}, running: [], unread: [], openIn: 'terminal', selected: '' }, filter = '', cand = 0, shut = new Set(), sheet = null;

// ---------- small helpers ----------
function h(tag, props = {}, ...kids) {
  const [name, ...cls] = tag.split('.'), e = document.createElement(name || 'div'); if (cls.length) e.className = cls.join(' ');
  for (const [k, v] of Object.entries(props)) {
    if (v == null || v === false) continue;
    if (k === 'style') e.style.cssText = v; else if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (k.startsWith('--')) e.style.setProperty(k, v); else if (k in e && typeof v !== 'string') e[k] = v; else e.setAttribute(k, v);
  }
  e.append(...kids.flat().filter(x => x != null && x !== false)); return e;
}
const day = d => new Date(d.getFullYear(), d.getMonth(), d.getDate());
function ago(iso) {
  const t = new Date(iso), m = (Date.now() - t) / 60000; if (isNaN(m)) return '';
  return m < 1.5 ? 'now' : m < 60 ? `${Math.round(m)} min` : m < 1440 ? `${Math.round(m / 60)} h` : m < 10080 ? `${Math.round(m / 1440)} d` : t.toLocaleDateString('en-GB', { day: 'numeric', month: 'short' });
}
function when(iso) {
  const t = new Date(iso); if (isNaN(t)) return ''; const n = Math.round((day(new Date()) - day(t)) / 864e5), clock = t.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' });
  return n === 0 ? `today ${clock}` : n === 1 ? `yesterday ${clock}` : t.toLocaleDateString('en-GB', n < 300 ? { weekday: 'short', day: 'numeric', month: 'short' } : { day: 'numeric', month: 'short', year: 'numeric' });
}
// 'claude-opus-5-6' -> 'Opus 5.6', 'gpt-6.3-astra' -> 'Astra 6.3', 'gemini-4-neon' -> 'Gemini 4 Neon'
function modelName(id) {
  const t = String(id || '').replace(/\[.*?\]/g, '').replace(/-\d{8}$/, ''); if (!t) return ''; const big = s => s && s[0].toUpperCase() + s.slice(1);
  const c = /^claude-([a-z]+)-(\d+)(?:-(\d{1,2}))?$/.exec(t), g = /^gpt-([\d.]+)(?:-(.+))?$/.exec(t);
  return c ? `${big(c[1])} ${c[2]}${c[3] ? '.' + c[3] : ''}` : g ? (g[2] ? `${g[2].split('-').map(big).join(' ')} ${g[1]}` : `GPT-${g[1]}`) : t.split('-').map(big).join(' ').replace('Deepseek', 'DeepSeek');
}
const tellModel = (ai, model) => { const m = modelName(model); return m && ai !== 'claude' && !m.startsWith(AI[ai]?.[0]) ? `${AI[ai]?.[0] || ai} ${m}` : m || AI[ai]?.[0] || ''; };
// The few signs of Markdown that notes and answers use. Everything goes in as text: nothing in a note can become a tag.
function md(text, go) {
  const box = h('div.md'), lines = String(text || '').replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n/, '').split(/\r?\n/);
  const inline = (t, to) => { let i = 0; for (const m of t.matchAll(/`([^`]+)`|\*\*([^*]+)\*\*|\[([^\]]+)\]\(([^)\s]+)\)|(?<![\w*])\*([^*\s][^*]*)\*(?!\w)/g)) { to.append(t.slice(i, m.index)); i = m.index + m[0].length; to.append(m[1] ? h('code', {}, m[1]) : m[2] ? inline(m[2], h('strong')) : m[3] ? (go?.(m[4]) ? h('button.to', { onclick: () => go(m[4])() }, m[3]) : m[3]) : h('em', {}, m[5])); } to.append(t.slice(i)); return to; };
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i]; let m; if (!l.trim()) continue;
    if (/^\s*```/.test(l)) { const c = []; while (++i < lines.length && !/^\s*```/.test(lines[i])) c.push(lines[i]); box.append(h('pre', {}, h('code', {}, c.join('\n')))); }
    else if ((m = /^(#{1,4})\s+(.*)$/.exec(l))) box.append(inline(m[2], h('h' + m[1].length)));
    else if (/^\s*\|/.test(l) && /^\s*\|[\s:|-]+$/.test(lines[i + 1] || '')) { const cells = x => x.trim().replace(/^\||\|$/g, '').split(/(?<!\\)\|/).map(c => c.trim()), t = h('table', {}, h('tr', {}, cells(l).map(c => inline(c, h('th'))))); i++; while (/^\s*\|/.test(lines[i + 1] || '')) t.append(h('tr', {}, cells(lines[++i]).map(c => inline(c, h('td'))))); box.append(t); }
    else if ((m = /^\s*([-*]|\d+[.)])\s+(.*)$/.exec(l))) { const num = /\d/.test(m[1]), list = h(num ? 'ol' : 'ul'); i--; while (i + 1 < lines.length && (m = /^(\s*)([-*]|\d+[.)])\s+(.*)$/.exec(lines[i + 1])) ) { let t = m[3]; i++; while (i + 1 < lines.length && /^\s+\S/.test(lines[i + 1]) && !/^\s*([-*]|\d+[.)])\s/.test(lines[i + 1])) t += ' ' + lines[++i].trim(); list.append(inline(t, h('li', m[1].length > 1 ? { style: 'margin-left:14px' } : {}))); } box.append(list); }
    else if (/^\s*>\s?/.test(l)) { let t = l.replace(/^\s*>\s?/, ''); while (/^\s*>/.test(lines[i + 1] || '')) t += ' ' + lines[++i].replace(/^\s*>\s?/, ''); box.append(inline(t, h('blockquote'))); }
    else if (/^\s*(-{3,}|\*{3,})\s*$/.test(l)) continue;
    else { let t = l.trim(); while (i + 1 < lines.length && lines[i + 1].trim() && !/^\s*(#{1,4}\s|```|\||>|[-*]\s|\d+[.)]\s)/.test(lines[i + 1])) t += ' ' + lines[++i].trim(); box.append(inline(t, h('p'))); }
  }
  return box;
}
const all = () => S.categories.flatMap((c, i) => c.projects.map(p => ({ ...p, cat: i })));
const project = () => all().find(p => p.path === S.selected), category = () => { const m = /^#(\d+)$/.exec(S.selected); return m && S.categories[+m[1]]; };
const chatsOf = name => S.chats.filter(c => c.project === name), runs = path => S.running.filter(r => r.project === path), news = path => (S.unread || []).filter(u => u.project === path);
const busy = r => r.status === 'busy', middle = e => { const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; };
const told = r => busy(r) ? 'working' : r.status === 'waiting' ? 'needs you' : 'waiting';
// The light part of a switch goes to its chosen button.
function thumb(box) { const on = box.querySelector('[aria-checked=true], [aria-selected=true]'), t = box.querySelector('.thumb'); if (on?.offsetWidth) { t.style.width = on.offsetWidth + 'px'; t.style.transform = `translateX(${on.offsetLeft}px)`; } }

// ---------- views ----------
let view = 'projects';
function setView(to) {
  view = to; document.body.dataset.view = to; for (const b of $('views').querySelectorAll('button')) b.setAttribute('aria-selected', b.dataset.to === to); thumb($('views')); closeMenu();
  if (to === 'web') Web.open(); else Web.close(); if (to === 'skills') Skills.open(); orbs();
}
$('views').addEventListener('pointerover', e => { if (e.target.closest('[data-to=web]')) Web.ahead(); });
$('views').onclick = e => { const b = e.target.closest('button'); if (b) { setView(b.dataset.to); Net.fire(...middle(b), .8); } };

// ---------- the list ----------
// Every word of the search somewhere in the name; the start of a word counts more. No hit: the letters in this order.
function score(name, q) {
  const n = name.toLowerCase(); let s = 0;
  for (const w of q.toLowerCase().split(/\s+/).filter(Boolean)) { const i = n.indexOf(w); if (i < 0) { s = -1; break; } s += (i === 0 ? 3 : /[^a-z0-9]/.test(n[i - 1]) ? 2 : 1); }
  if (s >= 0) return s; if (q.trim().length < 3) return -1; let i = 0; for (const c of q.toLowerCase().replace(/\s+/g, '')) { i = n.indexOf(c, i) + 1; if (!i) return -1; } return .2;
}
const hits = () => all().map(p => ({ p, s: score(p.name, filter) })).filter(x => x.s >= 0).sort((a, b) => b.s - a.s).map(x => x.p);
function row(p, on) {
  const last = chatsOf(p.name)[0], r = runs(p.path), live = r.find(busy) || r[0], fresh = news(p.path), n = fresh[0], ai = n?.agent || live?.agent || last?.agent, w = filter.trim().split(/\s+/)[0], at = w ? p.name.toLowerCase().indexOf(w.toLowerCase()) : -1;
  return h('div.proj' + (n ? '.news' : live ? busy(live) ? '.busy' : '.idle' : '') + (on ? '.on' : ''), { role: 'option', 'aria-selected': String(on), 'data-path': p.path, '--a': AI[ai]?.[1], title: p.name, onclick: () => pick(p.path), ondblclick: () => chatsOf(p.name).length ? openChats(p.name) : send('new', { path: p.path, same: true }), oncontextmenu: e => { e.preventDefault(); pick(p.path); projectMenu(e.clientX, e.clientY); } },
    h('i.dot' + (ai ? '' : '.no')), h('b', {}, at < 0 ? p.name : [p.name.slice(0, at), h('mark', {}, p.name.slice(at, at + w.length)), p.name.slice(at + w.length)]),
    h('time', {}, n ? (fresh.length > 1 ? `${fresh.length} new` : n.what === 'done' ? 'done' : 'needs you') : live ? told(live) : last ? ago(last.ended) : ''));
}
function drawList() {
  const box = $('list'), top = box.scrollTop; box.textContent = '';
  if (filter.trim()) {
    const f = hits(); cand = Math.max(0, Math.min(cand, f.length));
    f.forEach((p, i) => box.append(row(p, i === cand)));
    if (!f.length) box.append(h('p.hint', {}, 'No project with that name.'));
    box.append(h('button.also' + (cand === f.length ? '.on' : ''), { onclick: () => openChats('', filter.trim()) }, `Search all chats for \u201c${filter.trim()}\u201d`));
  } else S.categories.forEach((c, i) => {
    const id = '#' + i, closed = shut.has(c.name), group = h('div.group', { role: 'group', 'aria-label': c.name, '--c': TINTS[i % TINTS.length] }), fresh = closed ? c.projects.reduce((n, p) => n + news(p.path).length, 0) : 0; box.append(group);
    group.append(h('div.cat' + (S.selected === id ? '.on' : ''), { title: closed ? 'Click to open' : 'Click to close', onclick: () => { closed ? shut.delete(c.name) : shut.add(c.name); pick(id); }, oncontextmenu: e => { e.preventDefault(); pick(id); projectMenu(e.clientX, e.clientY); } }, h('span', {}, c.name), h('small', {}, fresh ? `${fresh} new` : closed ? `${c.projects.length} hidden` : c.projects.length)));
    if (!closed) for (const p of c.projects) group.append(row(p, p.path === S.selected));
  });
  box.scrollTop = top; box.querySelector('.on')?.scrollIntoView({ block: 'nearest' });
}
function pick(id, tell = true) {
  const other = id !== S.selected; S.selected = id; if (other && tell) send('select', { path: id });
  drawList(); drawStage(other); if (other) spark();
}
function move(step) {
  if (filter.trim()) { cand = Math.max(0, Math.min(hits().length, cand + step)); drawList(); const p = hits()[cand]; if (p) { S.selected = p.path; send('select', { path: p.path }); drawStage(true); } return; }
  const open = S.categories.flatMap((c, i) => [...(shut.has(c.name) ? ['#' + i] : c.projects.map(p => p.path))]), i = open.indexOf(S.selected);
  if (open.length) pick(open[i < 0 ? 0 : Math.max(0, Math.min(open.length - 1, i + step))]);
}

// ---------- the stage: the chosen project ----------
function drawStage(changed) {
  const p = project(), c = category(), chats = p ? chatsOf(p.name) : [], card = p && S.cards[p.name], i = Math.max(0, p ? p.cat : c ? +S.selected.slice(1) : 0), root = document.documentElement.style;
  root.setProperty('--tint', TINTS[i % TINTS.length]); root.setProperty('--other', OTHERS[i % TINTS.length]);
  if (changed) for (const id of ['name', 'facts', 'recent', 'open']) { const e = $(id); e.classList.remove('swap'); void e.offsetWidth; e.classList.add('swap'); }
  $('name').textContent = p ? p.name : c ? c.name : 'Nothing chosen'; $('name').classList.toggle('long', $('name').textContent.length > 22);
  drawLive(p); const facts = p ? [p.path, ...(p.facts || [])] : [];
  $('name').title = facts.join('\n'); $('facts').textContent = p ? facts.join('  \u00b7  ') : c ? `${c.projects.length} project${c.projects.length === 1 ? '' : 's'} in this category` : 'Choose a project on the left, or make a new one.';
  const box = $('recent'), top = changed ? 0 : box.scrollTop; box.textContent = '';
  for (const x of chats.slice(0, 20)) box.append(chatRow(x));
  if (!chats.length) box.append(h('p.hint', {}, p ? 'No sessions here yet.' : 'Choose a project to see its chats.')); box.scrollTop = top;
  const items = card?.open || []; $('openPane').hidden = !card; document.querySelector('.panes').classList.toggle('one', !card);
  $('open').replaceChildren(...(items.length ? items.map(t => h('li', { title: t }, t)) : [h('p', {}, 'Nothing open in the wiki.')]));
  const s = p?.start, last = chats[0]; $('new').disabled = $('newOther').disabled = $('old').disabled = $('several').disabled = !p; $('cont').disabled = $('contOther').disabled = !last; $('older').hidden = !chats.length;
  $('new').lastElementChild.textContent = s ? [tellModel(s.agent, s.model), s.account].filter(Boolean).join(' \u00b7 ') : 'as last time'; $('new').title = s ? `Starts ${tellModel(s.agent, s.model)}, as last time in this project (Enter)` : '';
  $('cont').lastElementChild.textContent = last ? tellModel(last.agent, last.model) : 'no chat yet'; $('cont').title = last ? `${last.title}\nThe same chat with the same model (Ctrl+Enter)` : '';
}
// One line on what goes on here: news first, then who is at work. A click brings the session to the front.
function drawLive(p) {
  const box = $('live'), live = p ? runs(p.path) : [], fresh = p ? news(p.path) : [], n = fresh[0], l = live.find(busy) || live[0], more = (k, w) => k > 1 ? ` (and ${k - 1} more ${w})` : ''; box.textContent = ''; box.className = n ? 'news' : l ? busy(l) ? 'busy' : 'idle' : '';
  if (n) box.append(h('button.go', { title: [n.name, n.text, 'Click: go to it'].filter(Boolean).join('\n'), '--a': AI[n.agent]?.[1], onclick: () => send('tab', { id: n.id }) }, h('i.dot'), h('span', {}, `${AI[n.agent]?.[0] || n.agent} ${n.what === 'done' ? 'is done' : 'needs you'}: ${n.text || n.name}${more(fresh.length, 'not read')}`)), h('button.seen', { onclick: () => send('read', { id: n.id }) }, 'Mark as read'));
  else if (l) box.append(h('button.go', { title: 'Go to it', '--a': AI[l.agent]?.[1], disabled: !l.id, onclick: () => send('tab', { id: l.id }) }, h('i.dot'), h('span', {}, `${AI[l.agent]?.[0] || l.agent} ${busy(l) ? 'is working' : l.status === 'waiting' ? 'needs your permission' : 'is waiting for you'}${l.name ? ': ' + l.name : ''}${more(live.length, 'open')}`)));
}
function chatRow(x) {
  const n = (S.unread || []).find(u => u.id === x.id), r = S.running.find(r => r.id && r.id === x.id);
  return h('div.chat' + (n ? '.news' : r ? busy(r) ? '.busy' : '.idle' : ''), { '--a': AI[x.agent]?.[1], oncontextmenu: e => { e.preventDefault(); chatMenu(e.clientX, e.clientY, x); } },
    h('button.go', { title: `${tellModel(x.agent, x.model)}, ${when(x.ended)}${n?.text ? '\n' + n.text : x.first ? '\n' + x.first.slice(0, 220) : ''}\nClick: ${r ? 'go to its tab' : 'go on, same AI and model'}`, onclick: () => send('resume', { ref: x.ref }) }, h('i.dot'), h('span.title', {}, x.title || 'Untitled'), h('small', {}, tellModel(x.agent, x.model)), h('time', {}, n ? n.what === 'done' ? 'done' : 'needs you' : r ? told(r) : ago(x.ended))),
    r ? null : h('button.other', { title: 'Go on with another model, account or AI', onclick: () => send('resume', { ref: x.ref, other: true }) }, 'Switch'));
}
// A faint signal runs from the clicked row into the network behind the glass.
function spark() { const e = document.querySelector('.proj.on, .cat.on'); if (e) { const r = e.getBoundingClientRect(); Net.fire(r.right + 6, r.top + r.height / 2); } }

function drawSync(s) {
  const b = $('sync'); b.className = s.run ? 'run' : s.bad ? 'bad' : s.ok ? 'ok' : ''; b.lastElementChild.textContent = s.text; b.title = 'Click for details'; $('syncNow').disabled = !!s.run;
}
function drawOpenIn() { for (const b of $('openIn').querySelectorAll('button')) b.setAttribute('aria-checked', b.dataset.to === S.openIn); thumb($('openIn')); }
for (const [to, name, tip] of [['browser', 'Browser', 'Claude opens at claude.ai/code in your browser. It still runs on this computer, in a terminal tab that has to stay open.'], ['desktop', 'App', 'Claude opens in the Claude desktop app.'], ['terminal', 'CLI', 'Claude opens as Claude Code in a terminal tab. Codex, agy and DeepSeek always open here.']])
  $('openIn').append(h('button', { role: 'radio', 'data-to': to, title: tip, onclick: () => { S.openIn = to; drawOpenIn(); send('openIn', { to }); } }, name));

// ---------- menus ----------
function menu(x, y, items) {
  closeMenu(); const m = h('div.menu', { role: 'menu', tabindex: '-1' });
  for (const it of items) m.append(it === '-' ? h('hr') : h('button', { role: it.checked == null ? 'menuitem' : 'menuitemcheckbox', 'aria-checked': it.checked == null ? null : String(it.checked), disabled: !!it.off, onclick: () => { closeMenu(); it.run(); } }, h('span', {}, it.text), it.checked ? h('i.check') : null, it.key ? h('kbd', {}, it.key) : null));
  $('menus').append(m); const r = m.getBoundingClientRect(); m.style.left = Math.max(18, Math.min(x, innerWidth - r.width - 18)) + 'px'; m.style.top = Math.max(16, Math.min(y, innerHeight - r.height - 16)) + 'px';
  m.addEventListener('keydown', e => { const b = [...m.querySelectorAll('button:not(:disabled)')], i = b.indexOf(document.activeElement); if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); b[(i + (e.key === 'ArrowDown' ? 1 : b.length - 1) + (i < 0 && e.key === 'ArrowUp' ? 1 : 0)) % b.length].focus(); } if (e.key !== 'Tab') e.stopPropagation(); if (e.key === 'Escape') closeMenu(); });
  m.focus();
}
const closeMenu = () => { $('menus').textContent = ''; $('settings').setAttribute('aria-expanded', 'false'); };
addEventListener('pointerdown', e => { if (!e.target.closest('.menu')) closeMenu(); }, true); addEventListener('blur', closeMenu);
const cmd = (text, name, more = {}) => ({ text, run: () => send('menu', { name }), ...more });
function projectMenu(x, y) {
  const p = project(), c = category(); if (!p && !c) return;
  menu(x, y, [...(p ? [cmd('Open folder', 'folder'), cmd('Edit instructions (CLAUDE.md)', 'instructions'), cmd('Open memory folder', 'memory'), { text: 'Its skills', run: () => { setView('skills'); Skills.forProject(p.path); } }, { text: 'What it used of the plans', run: () => openAccounts('usage') }, '-',
    cmd('Resume a cloud session', 'teleport', { off: !p.github }), cmd('Open on GitHub', 'github', { off: !p.github }), cmd('Link to a GitHub repo', 'link'), '-',
    cmd('Sync its chats across computers', 'history', { checked: !!p.sync }), cmd('Share only the text of its chats', 'share', { checked: !!p.share, off: !!p.sync }), '-'] : []),
    cmd('Rename', 'rename', { key: 'F2' }), cmd('Move up', 'up'), cmd('Move down', 'down'), cmd('Remove from the list', 'remove', { key: 'Del' })]);
}
const chatMenu = (x, y, c, then) => menu(x, y, [{ text: 'Go on, same as last time', run: () => send('resume', { ref: c.ref }) }, { text: 'Go on with another model or AI', run: () => send('resume', { ref: c.ref, other: true }) }, { text: 'Give it skills', run: () => giveSkills(c) }, '-', { text: 'File under a project', run: () => fileMenu(x, y, c, then) }]);
const fileMenu = (x, y, c) => menu(x, y, all().map(p => ({ text: p.name, checked: p.name === c.project || null, run: () => send('file', { id: c.id, path: p.path }) })));
$('settings').onclick = e => {
  const r = e.currentTarget.getBoundingClientRect(), o = S.options || {};
  const x = r.right - 340, y = r.bottom + 6, more = (text, items) => ({ text, key: '\u203a', run: () => menu(x, y, items) });
  menu(x, y, [{ text: 'Accounts and plans', key: 'Ctrl P', run: () => openAccounts() }, cmd('Clean up the memory', 'cleanup'), cmd('Set up this computer', 'setup'), '-',
    cmd('Tell me when a chat is done', 'notify', { checked: !!o.notify }), cmd('Say it aloud too', 'aloud', { checked: !!o.aloud, off: !o.notify }), cmd('Auto answers with a voice', 'speak', { checked: !!o.speak }), '-',
    more('Window and hotkeys', [cmd('Hotkey that brings up this window', 'hotkey', { key: o.hotkey || 'off' }), cmd('Hotkey for Auto', 'autoKey', { key: o.autoKey || 'off' }), cmd('Stay in the tray when closed', 'tray', { checked: !!o.tray }), cmd('Start with Windows, in the tray', 'autostart', { checked: !!o.autostart }), '-', cmd('See-through window', 'clear', { checked: !!o.clear }), cmd('Calm visuals (nothing moves)', 'calm', { checked: !!o.calm })]),
    more('Sync', [cmd('Sync in the background', 'background', { checked: !!o.background }), cmd('Last sync details', 'syncDetails')]),
    more('Claude Code and claude.ai', [cmd('Claude Code settings', 'claudeSettings'), cmd('Instructions for all projects', 'globalRules'), cmd('Skills folder', 'skills'), '-', cmd('Connectors', 'connectors'), cmd('Cloud sessions', 'cloud'), cmd('Usage', 'usage')]),
    more('Files and wiki', [cmd('Wiki index', 'wikiIndex'), cmd('Wiki folder', 'wiki'), cmd('Raw sources: drop files here', 'sources'), '-', cmd('App folder', 'appFolder'), cmd('This app on GitHub', 'appGithub')]), '-', cmd('Quit', 'quit')]);
  e.currentTarget.setAttribute('aria-expanded', 'true');
};
$('more').onclick = e => { const r = e.currentTarget.getBoundingClientRect(); projectMenu(r.right - 290, r.top - 410); };

// ---------- files dropped on a project ----------
let over = 0; const hasFiles = e => [...(e.dataTransfer?.types || [])].includes('Files');
function dropOn(e) { const r = e.target.closest?.('.proj'); for (const x of document.querySelectorAll('.proj.over')) if (x !== r) x.classList.remove('over'); r?.classList.add('over'); return r ? r.dataset.path : project()?.path; }
addEventListener('dragenter', e => { if (hasFiles(e)) { e.preventDefault(); over++; } });
addEventListener('dragleave', e => { if (hasFiles(e) && --over <= 0) { over = 0; document.body.classList.remove('dropping'); } });
addEventListener('dragover', e => {
  if (!hasFiles(e)) return; e.preventDefault(); if (sheet) { e.dataTransfer.dropEffect = 'none'; return; } if (view !== 'projects') setView('projects');
  const p = all().find(x => x.path === dropOn(e)); e.dataTransfer.dropEffect = p ? 'copy' : 'none'; document.body.classList.add('dropping'); $('drop').firstElementChild.textContent = p ? `Drop here to hand it to a session in ${p.name}` : 'Drop it on a project on the left';
});
addEventListener('drop', e => {
  if (!hasFiles(e)) return; e.preventDefault(); over = 0; const path = sheet ? '' : dropOn(e); document.body.classList.remove('dropping'); document.querySelectorAll('.proj.over').forEach(x => x.classList.remove('over'));
  if (path && e.dataTransfer.files.length) { if (web) web.postMessageWithAdditionalObjects({ do: 'files', path }, e.dataTransfer.files); else window.Mock?.('files', { path, names: [...e.dataTransfer.files].map(f => f.name) }); }
});

// ---------- keys ----------
addEventListener('keydown', e => {
  if (e.key === 'F5' || (e.ctrlKey && /^[rpj]$/i.test(e.key))) { e.preventDefault(); if (e.key === 'F5') send('sync'); else if (sheet) return; else if (/p/i.test(e.key)) openAccounts(); else if (/j/i.test(e.key)) Auto.open(); return; }
  if (sheet) {
    if (e.key === 'Escape') { e.preventDefault(); sheet.esc?.(); } else if (sheet.key?.(e)) e.preventDefault();
    else if (e.key === 'Enter' && sheet.enter && !(e.target.closest('button') && !e.target.closest('.ai, .model, .prime')) && !(e.target.tagName === 'TEXTAREA' && !e.ctrlKey)) { e.preventDefault(); sheet.enter(); }
    return;
  }
  if (e.ctrlKey && /^[123]$/.test(e.key)) { e.preventDefault(); return setView(['projects', 'web', 'skills'][e.key - 1]); }
  if (e.ctrlKey && e.key.toLowerCase() === 'f' && view === 'projects') { e.preventDefault(); return openChats(''); }
  if (view !== 'projects') { if (e.key === 'Escape') { e.preventDefault(); setView('projects'); } return; }
  const typing = document.activeElement === $('filter');
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); move(e.key === 'ArrowDown' ? 1 : -1); }
  else if (e.key === 'Enter' && !e.target.closest('button')) { e.preventDefault(); const f = filter.trim() ? hits() : null; if (f && cand >= f.length) return openChats('', filter.trim()); const p = f ? f[cand] : project(); if (p) { S.selected = p.path; clearFilter(); pick(p.path, false); send(e.ctrlKey ? 'last' : 'new', { path: p.path, same: !e.shiftKey }); } }
  else if (e.key === 'Escape') { if (filter) clearFilter(); else if (S.options?.tray) send('window', { what: 'close' }); }   // away into the tray
  else if (e.key === 'F2') send('menu', { name: 'rename' });
  else if (e.key === 'Delete' && !filter && (project() || category())) { e.preventDefault(); send('menu', { name: 'remove' }); }
  else if (!typing && e.key.length === 1 && e.key !== ' ' && !e.ctrlKey && !e.altKey && !e.metaKey) $('filter').focus();
});
addEventListener('contextmenu', e => e.preventDefault());
const clearFilter = () => { $('filter').value = filter = ''; cand = 0; drawList(); };
$('filter').oninput = e => { filter = e.target.value; cand = 0; drawList(); const p = filter.trim() && hits()[0]; if (p && p.path !== S.selected) { S.selected = p.path; send('select', { path: p.path }); drawStage(true); } };
$('new').onclick = () => send('new', { path: S.selected, same: true }); $('newOther').onclick = () => send('new', { path: S.selected }); $('cont').onclick = () => send('last', { path: S.selected }); $('contOther').onclick = () => send('last', { path: S.selected, other: true });
$('old').onclick = $('older').onclick = () => openChats(project()?.name || ''); $('several').onclick = () => send('several'); $('auto').onclick = () => Auto.open();
$('page').onclick = () => send('page', { file: S.cards[project()?.name]?.page }); $('inWeb').onclick = () => { const f = S.cards[project()?.name]?.page; setView('web'); Web.show(f); }; $('findChats').onclick = () => openChats(''); $('syncNow').onclick = () => send('sync'); $('sync').onclick = () => send('menu', { name: 'syncDetails' });
$('addProject').onclick = () => send('menu', { name: 'addProject' }); $('addCategory').onclick = () => send('menu', { name: 'addCategory' });
document.querySelectorAll('[data-win]').forEach(b => b.onclick = () => send('window', { what: b.dataset.win }));
$('bar').onmousedown = e => { if (e.button === 0 && !e.target.closest('button, .switch')) { e.preventDefault(); send('window', { what: e.detail === 2 ? 'max' : 'move' }); } };
$('edges').onpointerdown = e => { if (e.button === 0 && e.target.dataset.edge) { e.preventDefault(); send('window', { what: 'size', edge: e.target.dataset.edge }); } };

// ---------- the orb: beside the project's name, or large in Auto ----------
let orb = null; const still = () => !!S.options?.calm || matchMedia('(prefers-reduced-motion: reduce)').matches;
function orbs() { if (!orb) return; const on = !document.hidden && (!!orb.c.closest('.auto') || document.hasFocus() && !sheet && view === 'projects');   // at rest when nobody is here: it costs a little
  if (still()) { orb.run(false); orb.pose(1); } else { orb.run(on); if (!on && !orb.last) orb.draw(); } }
document.addEventListener('visibilitychange', orbs); addEventListener('focus', orbs); addEventListener('blur', orbs);

// ---------- from PowerShell ----------
function toast(text) { const t = h('div.toast', {}, text); $('toasts').append(t); setTimeout(() => { t.style.opacity = 0; setTimeout(() => t.remove(), 450); }, 4600); }
function receive(m) {
  switch (m.type) {
    case 'state': {
      const was = S.selected; delete m.type; Object.assign(S, m);
      if (m.options) { const b = document.body.classList; b.toggle('calm', !!m.options.calm); for (const k of ['clear', 'solid', 'square']) b.toggle(k, m.options.glass === k); Net.calm(still()); }
      drawOpenIn(); drawPlans(); drawList(); drawStage(was !== S.selected); orbs(); if (m.chats && chatBox?.card === sheet?.card) chatBox?.load(); Skills.draw(); break;
    }
    case 'running': S.running = m.running; drawList(); drawStage(false); break;
    case 'unread': { const more = m.unread.filter(u => !(S.unread || []).some(x => x.id === u.id && x.at === u.at)); S.unread = m.unread; drawList(); drawStage(false); if (more.length && !sheet) { const e = document.querySelector('.proj.news'); if (e) Net.fire(...middle(e), 1.4); } break; }
    case 'accounts': if (m.nr < accountNr) break; S.accounts = m.accounts; drawPlans(); if (sheet?.accounts) { if (!document.activeElement?.closest?.('.acct input')) sheet.accounts(); } else if (m.open && !sheet) openAccounts(m.open); break;
    case 'usage': case 'answer': case 'asked': sheet?.got?.(m); break;
    case 'several': openSeveral(m); break;
    case 'asking': openSeveral(m, true); break;
    case 'decided': case 'heard': case 'speaking': Auto.got(m); break;
    case 'auto': Auto.open(m.listen); break;
    case 'open': if (sheet) hide(); if (m.what === 'chats') openChats('', m.q); else if (m.what === 'knowledge') { setView('web'); Web.search(m.q); } else openAccounts(m.what === 'usage' ? 'usage' : ''); break;
    case 'graph': case 'note': Web.got(m); break;
    case 'skills': case 'skill': Skills.got(m); break;
    case 'sync': drawSync(m); break;
    case 'ask': ask(m); break;
    case 'chats': chatBox?.got(m); break;
    case 'folder': window.onfolder?.(m.dir); break;
    case 'busy': $('busy').hidden = !m.on; document.body.style.cursor = m.on ? 'progress' : ''; break;
    case 'size': document.body.classList.toggle('max', !!m.max); break;
    case 'launch': Net.fire(...middle($('new')), 1.8); toast('It opens now\u2026'); break;
    case 'toast': toast(m.text); break;
    case 'show': if (!sheet) { if (view === 'projects') { clearFilter(); $('filter').focus(); } } drawList(); break;
  }
}
setInterval(() => { if (!document.hidden && !sheet) drawList(); }, 60000);   // "5 min" becomes "6 min"
addEventListener('resize', () => { thumb($('views')); thumb($('openIn')); });
addEventListener('DOMContentLoaded', () => {
  Net.start($('net')); orb = new Orb($('orb'), { fps: 30 }); setView('projects'); document.fonts.ready.then(() => { thumb($('views')); thumb($('openIn')); });
  if (web) { web.addEventListener('message', e => receive(e.data)); send('ready'); }
  else { const s = document.createElement('script'); s.src = 'mock.js'; document.body.append(s); }
});
