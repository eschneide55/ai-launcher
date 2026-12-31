// What stands in the place of the view for a while: questions of the launcher, plans and usage, the old chats, one question to several AIs, dropped files.
'use strict';

function show(card, { esc, enter, focus } = {}) {
  closeMenu(); const old = sheet; card.classList.add('card', 'out'); card.setAttribute('role', 'dialog'); card.setAttribute('aria-modal', 'true');
  if (old) { old.gone?.(); drop(old.card); } sheet = { card, esc, enter }; $('sheets').append(card); document.body.classList.add('sheet'); for (const v of document.querySelectorAll('.view')) v.inert = true; orbs();
  requestAnimationFrame(() => { card.classList.remove('out'); (focus || card.querySelector('input, textarea, .prime'))?.focus({ preventScroll: true }); });
}
const paint = (card, hex) => card.style.setProperty('--tint', hex);
const drop = card => { card.classList.add('out'); card.inert = true; setTimeout(() => card.remove(), 420); };
function hide() { if (!sheet) return; const s = sheet; sheet = null; s.gone?.(); drop(s.card); document.body.classList.remove('sheet'); for (const v of document.querySelectorAll('.view')) v.inert = false; $('tip')?.remove(); orbs(); }
// A dialog that can go at any time (outside: what to do) also goes with a click beside it.
addEventListener('pointerdown', e => { if (sheet?.outside && e.button === 0 && !e.target.closest('.card > *, #bar, .menu, #edges, #toasts')) sheet.outside(); });
const act = (kind, text, run) => h('button.' + kind, { onclick: run }, text);
const toggle = (on, text, run) => { const t = h('button.toggle', { role: 'switch', 'aria-checked': String(!!on), onclick: () => { const v = t.getAttribute('aria-checked') !== 'true'; t.setAttribute('aria-checked', v); run(v); } }, h('i'), text); return t; };

function ask(m) {
  const answer = v => { hide(); send('reply', { id: m.id, value: v }); }, no = m.kind === 'message' ? (m.buttons === 'YesNo' ? 'No' : 'OK') : null;
  if (m.kind === 'message') {
    const parts = m.text.split(/\n\n([\s\S]*)/), head = parts.length > 1 && parts[0].length < 90 && !parts[0].includes('\n');
    const yes = act('prime', m.buttons === 'YesNo' ? 'Yes' : 'OK', () => answer(m.buttons === 'YesNo' ? 'Yes' : 'OK')), nope = m.buttons === 'YesNo' && act('glass', 'No', () => answer('No'));
    return show(h('div.small', {}, head ? h('h2', { style: 'font-size:18px;line-height:1.35' }, parts[0]) : null, h('p.say', {}, head ? parts[1] : m.text), h('div.row.end', {}, nope, yes)), { esc: () => answer(no), focus: nope || yes });
  }
  if (m.kind === 'text') {
    const i = h('input', { type: m.secret ? 'password' : 'text', value: m.value || '', spellcheck: 'false' }), ok = () => answer(i.value.trim());
    show(h('div.small', {}, h('h2', {}, m.title), h('label.field', {}, m.caption, h('div.in', {}, i)), h('div.row.end', {}, act('glass', 'Cancel', () => answer(null)), act('prime', 'OK', ok))), { esc: () => answer(null), enter: ok, focus: i }); setTimeout(() => i.select(), 40); return;
  }
  if (m.kind === 'project') return askProject(m, answer);
  if (m.kind === 'agent') return askAgent(m, answer);
  if (m.kind === 'files') return askFiles(m, answer);
}
function askProject(m, answer) {
  const f = {}, field = (k, label, extra) => h('label.field', {}, label, h('div.in', {}, f[k] = h('input', { type: 'text', spellcheck: 'false' }), extra)); let auto = '';
  const ok = () => { if (!f.name.value.trim() || !f.dir.value.trim()) { (f.name.value.trim() ? f.dir : f.name).focus(); return; } answer({ name: f.name.value.trim(), dir: f.dir.value.trim(), repo: f.repo.value.trim(), purpose: f.purpose.value.trim() }); };
  const card = h('div', {}, h('div', {}, h('h2', {}, 'New project'), h('p.about', {}, `In ${m.category}`)), field('name', 'Name'), field('dir', 'Folder (made if it is missing)', act('glass', 'Browse', () => { window.onfolder = d => { f.dir.value = d; if (!f.name.value) f.name.value = d.split(/[\\/]/).pop(); }; send('browse'); })),
    field('purpose', 'What is it for? (goes into its CLAUDE.md, optional)'), field('repo', 'GitHub repo to download into it (owner/name or link, optional)'), h('div.row.end', {}, act('glass', 'Cancel', () => answer(null)), act('prime', 'Create', ok)));
  f.name.oninput = () => { if (f.dir.value === auto) { const s = f.name.value.replace(/[\\/:*?"<>|]/g, '').trim().replace(/\.+$/, ''); f.dir.value = auto = s ? m.root + '\\' + s : ''; } };
  show(card, { esc: () => answer(null), enter: ok, focus: f.name });
}
const ARC = i => { const a = (-90 + 90 * i + 9 - 90) * Math.PI / 180, b = (-90 + 90 * i + 81 - 90) * Math.PI / 180, p = t => `${(20 + 16 * Math.cos(t)).toFixed(2)} ${(20 + 16 * Math.sin(t)).toFixed(2)}`; return `M${p(a)}A16 16 0 0 1 ${p(b)}`; };
function arcIcon(i) {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('viewBox', '0 0 40 40');
  for (let k = 0; k < 4; k++) { const p = document.createElementNS(s.namespaceURI, 'path'); p.setAttribute('d', ARC(k)); if (k !== i) p.setAttribute('class', 'rest'); s.append(p); }
  return s;
}
// Which AI, account and model. For an old chat (m.keep: its AI) the note says whether the chat itself goes on or its record is handed over.
function askAgent(m, answer) {
  let ai = m.agent, model = m.model, brief = true, account = m.account || 0; const skills = new Set(m.skills || []), tiles = h('div.ais', { role: 'radiogroup', 'aria-label': 'AI' }), models = h('div.models.scroll', { role: 'radiogroup', 'aria-label': 'Model' }), problem = h('p.problem'), which = h('div.pick', { role: 'radiogroup', 'aria-label': 'Account' }), note = h('p.note');
  const skillBox = skillPick(skills), start = act('prime', m.keep ? 'Go on' : 'Start', () => ok()), ok = () => { if (!start.disabled) answer({ agent: ai, model, brief, account, skills: [...skills] }); };
  const to = id => { ai = id; model = id === m.agent ? m.model : ''; account = id === m.agent ? m.account || 0 : 0; draw(); };   // another AI: the account in use there
  const draw = () => {
    const a = m.agents.find(x => x.id === ai), v = S.accounts?.[ai], app = ai === 'claude' && S.openIn === 'desktop', many = v?.list.length > 1 && !app; if (!v?.list.some(x => x.n === account)) account = v?.now || 0;
    const mine = v?.list.find(x => x.n === account), list = a.modelsOf?.[account] || a.models; if (!list.some(x => x.id === model)) model = list[0]?.id || '';
    which.hidden = !many; which.replaceChildren(...(many ? v.list.map(x => h('button', { role: 'radio', 'aria-checked': String(x.n === account), '--a': AI[ai][1], title: tellAccount(ai, x), onclick: () => { account = x.n; draw(); } }, ring(ai, x), [x.name, x.plan].filter(Boolean).join(' \u00b7 '))) : []));
    const old = m.keep && (ai === m.keep ? 'The chat itself goes on, with everything in it.' : `${AI[ai][0]} gets the record of the old chat (about 2,000 tokens) and goes on from there.`);
    const more = app && v?.list.length > 1 ? 'The Claude app uses the sign-in of the app itself. To start on one of your accounts, set the switch at the top to CLI or Browser.' : !many ? '' : !mine.signedIn ? `${mine.name} is signed out: sign in again under Plans.` : mine.full ? `${mine.name} is full at the moment.` : account === v.now && v.now !== v.use ? `${v.list.find(x => x.n === v.use)?.name} is full or signed out, so ${mine.name} takes over.` : S.openIn === 'browser' && ai === 'claude' && !mine.here ? `claude.ai in your browser has to be signed in to ${mine.name} too.` : '';
    skillBox && (skillBox.hidden = app);
    note.textContent = [old, more, app && skillBox ? 'It also takes no skills and no briefing from here.' : ''].filter(Boolean).join(' '); note.hidden = !note.textContent;
    tiles.replaceChildren(...m.agents.map((x, i) => h('button.ai', { role: 'radio', 'aria-checked': String(x.id === ai), '--a': AI[x.id][1], onclick: () => { to(x.id); tiles.children[i].focus(); } }, arcIcon(i), x.name)));
    models.replaceChildren(...list.map(x => h('button.model', { role: 'radio', 'aria-checked': String(x.id === model), onclick: () => { model = x.id; draw(); }, ondblclick: ok }, h('span', {}, x.text), h('small', {}, x.id || `as set in ${a.name}`))));
    models.querySelector('[aria-checked=true]')?.scrollIntoView({ block: 'nearest' }); problem.textContent = a.problem; problem.hidden = !a.problem; start.disabled = !!a.problem || (many && !mine.signedIn); paint(card, AI[ai][1]);
  };
  const card = h('div', {}, h('div', {}, h('h2', {}, m.heading), h('p.about', {}, m.about)), tiles, which, note, models, problem, skillBox, m.handoff || m.keep ? null : toggle(true, 'Start with a briefing from the memory (about 300 tokens)', v => { brief = v; }), h('div.row.end', {}, act('glass', 'Cancel', () => answer(null)), start));
  draw(); show(card, { esc: () => answer(null), enter: ok, focus: start }); sheet.accounts = draw;
  sheet.key = e => { const k = { ArrowLeft: -1, ArrowRight: 1 }[e.key], v = { ArrowUp: -1, ArrowDown: 1 }[e.key]; if (k) { to(m.agents[(m.agents.findIndex(x => x.id === ai) + k + m.agents.length) % m.agents.length].id); return true; } if (v) { const a = m.agents.find(x => x.id === ai), l = a.modelsOf?.[account] || a.models, i = l.findIndex(x => x.id === model) + v; if (l[i]) { model = l[i].id; draw(); } return true; } };
}
// "Skills: ..." in a dialog: what this session is given to work with (skills.js).
function skillPick(chosen) {
  const list = Skills.usable(); if (!list.length) return null; const box = h('div.pick');
  const draw = () => box.replaceChildren(...list.filter(s => chosen.has(s.id)).map(s => h('button', { 'aria-checked': 'true', title: s.about + '\nClick: leave it out', onclick: () => { chosen.delete(s.id); draw(); } }, s.name)), h('button', { onclick: e => { const r = e.currentTarget.getBoundingClientRect(); menu(r.left, r.bottom + 5, list.map(s => ({ text: s.name, checked: chosen.has(s.id) || null, run: () => { chosen.has(s.id) ? chosen.delete(s.id) : chosen.add(s.id); draw(); } }))); } }, chosen.size ? '+' : '+ Skills'));
  draw(); return box;
}
function giveSkills(c) {
  const chosen = new Set(), list = Skills.usable(), p = all().find(x => x.name === c.project); if (!list.length) return toast('There are no skills on this computer yet.');
  (p ? Skills.of(p.path) : []).forEach(id => chosen.add(id)); const go = () => { hide(); send('resume', { ref: c.ref, skills: [...chosen] }); };
  show(h('div', {}, h('div', {}, h('h2', {}, 'Skills for this chat'), h('p.about', {}, c.title)), h('p.note', {}, 'It reads a skill when the work calls for it, so an unused one costs next to nothing.'), h('div.pick', {}, list.map(s => { const b = h('button', { role: 'checkbox', 'aria-checked': String(chosen.has(s.id)), title: s.about, onclick: () => { chosen.has(s.id) ? chosen.delete(s.id) : chosen.add(s.id); b.setAttribute('aria-checked', chosen.has(s.id)); } }, s.name); return b; })), h('div.row.end', {}, act('glass', 'Cancel', hide), act('prime', 'Go on with these', go))), { esc: hide, enter: go });
}

// ---------- files dropped on a project ----------
const size = n => n < 1000 ? n + ' B' : n < 1e6 ? Math.round(n / 1e3) + ' KB' : (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + ' MB';
function askFiles(m, answer) {
  let how = 'new'; const text = h('textarea', { placeholder: 'What should be done with it? (empty: it looks at it and asks you)', spellcheck: 'false' }), ok = () => answer({ how, text: text.value.trim() });
  const ways = [['new', `New session \u00b7 ${tellModel(m.start.agent, m.start.model)}`], ...(m.last ? [['last', `Last chat \u00b7 ${tellModel(m.last.agent, m.last.model)}`]] : []), ['pick', 'Choose the AI']], pick = h('div.pick', { role: 'radiogroup' });
  const draw = () => pick.replaceChildren(...ways.map(([k, t]) => h('button', { role: 'radio', 'aria-checked': String(k === how), title: k === 'last' ? m.last.title : null, onclick: () => { how = k; draw(); } }, t))); draw();
  show(h('div', {}, h('div', {}, h('h2', {}, m.files.length === 1 ? 'Hand over a file' : `Hand over ${m.files.length} files`), h('p.about', {}, `To a session in ${m.project}. ${m.files.length === 1 ? 'It stays where it is.' : 'They stay where they are.'}`)), h('div.filed', {}, m.files.map(f => h('div', {}, h('span', {}, f.name), h('small', {}, f.dir ? 'folder' : size(f.size))))), text, pick, h('div.row.end', {}, act('glass', 'Cancel', () => answer(null)), act('prime', 'Start', ok))), { esc: () => answer(null), enter: ok, focus: text });
}

// ---------- one question to several AIs ----------
function openSeveral(m, go = false) {
  const p = project(), usable = m.agents.filter(a => !a.problem); let chosen = (m.who?.length ? m.who : (S.options?.asked || '').split(',').map(t => { const [ai, ...x] = t.trim().split(' '); return { ai, model: x.join(' ') }; })).filter(w => usable.find(a => a.id === w.ai)?.models.some(x => x.id === w.model));
  if (!chosen.length) chosen = usable.slice(0, 3).map(a => ({ ai: a.id, model: '' }));
  const has = (ai, model) => chosen.findIndex(w => w.ai === ai && w.model === model), text = h('textarea', { placeholder: 'Your question, for all of them', style: 'height:96px;flex:none' }, m.question || ''), whom = h('div.whom'), all = new Set(), count = h('p.note'), run = act('prime', 'Ask', () => start());
  const draw = () => {
    whom.replaceChildren(...m.agents.map(a => h('div', { '--a': AI[a.id][1] }, h('b', {}, h('i.dot'), a.name), a.problem ? h('p.problem', {}, a.problem) : h('div.pick', {}, (a.models.length < 8 || all.has(a.id) ? a.models : a.models.filter((x, i) => i < 5 || has(a.id, x.id) >= 0)).map(x => h('button', { role: 'checkbox', 'aria-checked': String(has(a.id, x.id) >= 0), title: x.id || `as set in ${a.name}`, onclick: () => { const i = has(a.id, x.id); if (i >= 0) chosen.splice(i, 1); else if (chosen.length < 4) chosen.push({ ai: a.id, model: x.id }); else return toast('Four at most: more do not fit side by side.'); draw(); } }, x.text.replace(/ \(newest\)$/, ''))), a.models.length > 7 && h('button.more', { 'aria-expanded': String(all.has(a.id)), onclick: () => { all.has(a.id) ? all.delete(a.id) : all.add(a.id); draw(); } }, all.has(a.id) ? 'Fewer' : 'More\u2026')))));
    count.textContent = chosen.length ? `${chosen.length} answer${chosen.length > 1 ? 's' : ''} side by side. They read in the project, but change nothing.` : 'Choose at least one.'; run.disabled = !chosen.length;
  };
  const start = () => { const q = text.value.trim(); if (!q) return text.focus(); if (chosen.length) answers(m, q, chosen); };
  if (go && m.question && chosen.length) return answers(m, m.question, chosen);
  draw(); show(h('div', { style: 'width:min(620px,calc(100vw - 60px))' }, h('div', {}, h('h2', {}, 'Ask several'), h('p.about', {}, p ? `In ${p.name}` : '')), text, whom, h('div.row', {}, count, h('div.grow'), act('glass', 'Cancel', hide), run)), { esc: hide, enter: start, focus: text });
}
function answers(m, question, who) {
  const cols = who.map((w, i) => { const c = { text: '', state: 'working', key: String(i) }; c.time = h('time'); c.model = h('small', {}, modelName(w.model)); c.box = h('div.text'); c.go = act('glass', 'Go on with this one', () => { hide(); send('askGo', { key: c.key }); }); c.go.hidden = true; c.el = h('section.answer', { '--a': AI[w.ai][1] }, h('header', {}, h('b.working', {}, AI[w.ai][0]), c.model, c.time), c.box, c.go); return c; });
  const again = act('glass', 'Ask something else', () => { send('askStop'); openSeveral({ ...m, question: '', who }); });
  show(h('div.wide', {}, h('div.row', {}, h('h2', { style: 'flex:1' }, 'Ask several'), again, act('glass', 'Close', hide)), h('p.asked', { title: question }, question), h('div.answers', {}, cols.map(c => c.el))), { esc: hide, focus: again });
  sheet.gone = () => send('askStop'); let due = 0;
  sheet.got = a => {
    if (a.type === 'asked') { for (const c of cols) if (c.state === 'working') { c.state = 'failed'; c.box.textContent = c.text || 'No answer came.'; c.el.querySelector('b').classList.remove('working'); c.el.classList.add('failed'); } return; }
    const c = cols.find(c => c.key === String(a.key)); if (a.type !== 'answer' || !c) return; const done = a.state !== 'working'; c.state = a.state; c.time.textContent = `${a.seconds} s`; if (a.model) c.model.textContent = modelName(a.model);
    if (done || Date.now() > due) { due = Date.now() + 120; const end = c.box.scrollTop + c.box.clientHeight > c.box.scrollHeight - 30; if (a.state === 'failed') c.box.textContent = a.text; else c.box.replaceChildren(md(a.text)); if (end && !done) c.box.scrollTop = c.box.scrollHeight; } c.text = a.text;
    if (done) { c.el.querySelector('b').classList.remove('working'); c.el.classList.toggle('failed', a.state === 'failed'); c.go.hidden = a.state !== 'done' || !a.session; }
  };
  send('ask', { path: S.selected, question, who });
}

// ---------- accounts and plans (Accounts.ps1) ----------
// Everywhere the figure is what is left: a full ring is an untouched plan.
const left = x => Math.round((1 - x.used) * 100), WINDOWS = { '5 h': '5 hours', week: 'Week', month: 'Month', day: 'Day' };
function fresh(t) { if (!t || t * 1000 < Date.now()) return ''; const d = new Date(t * 1000), n = Math.round((day(d) - day(new Date())) / 864e5); return 'resets ' + (n === 0 ? d.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' }) : d.toLocaleDateString('en-GB', n < 7 ? { weekday: 'short', hour: '2-digit', minute: '2-digit' } : { day: 'numeric', month: 'short' })); }
const account = ai => { const v = S.accounts?.[ai]; return v?.list.find(x => x.n === v.now); };
const tellAccount = (ai, x) => `${AI[ai][0]}: ` + (!x ? 'no account yet' : [x.name, x.plan].filter(Boolean).join(', ') + '\n' + (!x.signedIn ? 'Signed out' : x.left || x.limits.map(l => `${WINDOWS[l.name] || l.name}: ${left(l)} % left`).join('\n') || 'No figures yet'));
function ring(ai, x) {
  const ns = 'http://www.w3.org/2000/svg', s = document.createElementNS(ns, 'svg'), ok = x && x.signedIn && (x.limits.length || x.left), part = ok ? Math.max(0, 100 - x.used * 100) : 0; s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('class', 'ring' + (ok ? '' : ' none') + (ok && part < 10 ? ' low' : '')); s.dataset.ai = ai; s.style.setProperty('--a', AI[ai][1]);
  for (const k of ok && part > 0 ? ['all', 'left'] : ['all']) { const c = document.createElementNS(ns, 'circle'); for (const [n, v] of [['class', k], ['cx', 12], ['cy', 12], ['r', 9], ...(k === 'left' ? [['pathLength', 100], ['stroke-dasharray', `${Math.max(2, part)} 200`]] : [])]) c.setAttribute(n, v); s.append(c); }
  return s;
}
function drawPlans() { $('plans').querySelector('.rings').replaceChildren(...AIS.map(ai => ring(ai, account(ai)))); $('plans').title = 'Accounts and plans: what is left\n\n' + AIS.map(ai => tellAccount(ai, account(ai))).join('\n\n'); }
$('plans').onclick = e => openAccounts(e.target.closest('.ring')?.dataset.ai);
let accountNr = 0;       // what was asked for last; an answer from before that would show the old state again for a moment
function openAccounts(ai = '') {
  if (!S.accounts) return; let edit = 0, sure = 0; ai ||= 'claude';
  const tabs = h('div.tabs', { role: 'tablist', 'aria-label': 'AI' }), list = h('div.accts.scroll'), said = h('span.note'), tell = (what, n = 0, value) => send('account', { ai, what, n, value, nr: ++accountNr });
  const auto = h('button.toggle', { role: 'switch', onclick: () => { const v = S.accounts[ai]; v.auto = !v.auto; auto.setAttribute('aria-checked', v.auto); tell('auto', 0, v.auto); } }, h('i'), 'When it is full, go on with another one: same AI, same model'), add = act('prime', '', () => tell('add')), again = act('glass', 'Read again', () => tell('refresh'));
  const usage = usageView();
  const card = (v, x) => {
    const now = x.n === v.now, chosen = x.n === v.use, e = h('div.acct' + (now ? '.now' : ''), { '--a': AI[ai][1], role: 'group', 'aria-label': x.name });
    const own = x.here && ai !== 'deepseek', name = edit === x.n ? h('input', { type: 'text', value: x.name, maxlength: '24', spellcheck: 'false', 'aria-label': 'Name' }) : h('b', {}, x.name);
    if (edit === x.n) { const ok = () => { if (edit !== x.n) return; edit = 0; const t = name.value.trim(); if (t !== x.name) { x.name = t || x.name; tell('name', x.n, t); } draw(); }; name.onblur = ok; name.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); ok(); } if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); edit = 0; draw(); } }; }
    const more = h('button.glass.square', { title: 'More for this account', 'aria-haspopup': 'menu', onclick: ev => { const r = ev.currentTarget.getBoundingClientRect(); menu(r.right - 290, r.bottom + 5, [{ text: 'Rename', run: () => { edit = x.n; draw(); } }, { text: ai === 'deepseek' ? 'Change the key' : 'Sign in again', run: () => tell('signin', x.n) }, ...(ai === 'claude' && v.several ? [{ text: 'Make it the sign-in of this computer', off: own, run: () => tell('computer', x.n) }] : []), '-', { text: 'Remove from this computer', off: own, run: () => { sure = x.n; draw(); } }]); } }, '\u22ef');
    e.append(h('div.top', {}, name, x.plan && h('span.chip', {}, x.plan), !x.signedIn ? h('span.chip.bad', {}, 'Signed out') : x.full && h('span.chip.bad', {}, 'Full'), now && h('span.chip.hot', {}, chosen ? 'In use' : 'Takes over'), h('div.grow'), !x.signedIn && act('glass', ai === 'deepseek' ? 'New key' : 'Sign in again', () => tell('signin', x.n)), !chosen && x.signedIn && act('glass', 'Use this', () => { v.use = x.n; if (!x.full) v.now = x.n; draw(); drawPlans(); tell('use', x.n); }), more));
    if (sure === x.n) e.append(h('p', {}, `Take ${x.name} off this computer? Its sign-in here is deleted, the account itself stays.${ai === 'deepseek' ? '' : ' The company on this computer can then not use it either.'}`), h('div.row.end', {}, act('glass', 'Keep', () => { sure = 0; draw(); }), act('glass.warn', 'Remove', () => { sure = 0; tell('remove', x.n); draw(); })));
    else if (x.signedIn) {
      if (x.left) e.append(h('p', {}, `${x.left} left on this key`));
      for (const l of x.limits) e.append(h('div.meter' + (left(l) < 10 ? '.low' : ''), { '--a': AI[ai][1] }, h('span', {}, WINDOWS[l.name] || l.name), h('i', { '--w': left(l) + '%' }), h('em', {}, left(l) + ' % left'), h('time', {}, fresh(l.resets))));
      if (!x.left && !x.limits.length) e.append(h('p', {}, S.accounts.reading ? 'Asking how much is left\u2026' : 'It does not say how much is left.'));
      if (x.ends && x.ends * 1000 - Date.now() < 7 * 864e5) e.append(h('p.bad', {}, `Sign in again by ${new Date(x.ends * 1000).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })}: this sign-in ends then.`));
      if (own && v.list.length > 1) e.append(h('p.note', {}, ai === 'claude' ? 'The sign-in of this computer: every terminal uses it.' : 'The sign-in of this computer.'));
    }
    return e;
  };
  const draw = () => {
    const use = ai === 'usage', v = S.accounts[ai], at = list.scrollTop; paint(box, use ? '#b795ff' : AI[ai][1]);
    tabs.replaceChildren(...AIS.map(k => { const w = S.accounts[k], x = account(k); return h('button.tab', { role: 'tab', 'aria-selected': String(k === ai), '--a': AI[k][1], 'data-ai': k, onclick: () => { ai = k; edit = sure = 0; draw(); } }, ring(k, x), h('b', {}, k === 'agy' ? 'Google' : AI[k][0]), h('small', {}, !x ? 'no account' : w.list.length > 1 ? `${x.name}, 1 of ${w.list.length}` : x.name)); }),
      h('button.tab', { role: 'tab', 'aria-selected': String(use), '--a': '#b795ff', 'data-ai': 'usage', onclick: () => { ai = 'usage'; draw(); } }, icon('M5 6h13M5 12h8.5M5 18h4.5'), h('b', {}, 'Usage'), h('small', {}, 'by project')));
    list.hidden = again.hidden = said.hidden = add.hidden = use; usage.el.hidden = !use; auto.hidden = use || v.list.length < 2; if (use) return usage.open();
    list.replaceChildren(...(v.problem ? [h('p.hint', {}, v.problem)] : []), ...v.list.map(x => card(v, x)), ...(!v.problem && !v.list.length ? [h('p.hint', {}, ai === 'deepseek' ? 'DeepSeek works with a key from platform.deepseek.com. It is paid by use, and sealed for this Windows user.' : 'No account here yet.')] : []));
    list.scrollTop = at; list.querySelector('input')?.focus(); list.querySelector('input')?.select(); auto.setAttribute('aria-checked', v.auto); add.textContent = ai === 'deepseek' ? 'Add a key' : 'Add an account'; add.disabled = !!v.problem;
    said.textContent = S.accounts.reading ? 'Reading\u2026' : S.accounts.at ? `Read ${ago(S.accounts.at * 1000).replace('now', 'just now').replace(/(min|h|d)$/, '$1 ago')}` : 'Not read yet';
  };
  const box = h('div.wide.plans', {}, h('div.row', {}, h('h2', { style: 'flex:1' }, 'Accounts and plans'), said, again), h('div.body', {}, tabs, h('div', { style: 'display:grid;min-height:0' }, list, usage.el)), h('div.row', {}, auto, h('div.grow'), act('glass', 'Close', hide), add));
  draw(); show(box, { esc: hide, focus: tabs.querySelector('[aria-selected=true]') }); sheet.accounts = draw; sheet.got = usage.got;
  const order = [...AIS, 'usage']; sheet.key = e => { const v = { ArrowUp: -1, ArrowDown: 1 }[e.key]; if (v && e.target.closest('.tab')) { ai = order[(order.indexOf(ai) + v + 5) % 5]; edit = sure = 0; draw(); tabs.querySelector('[aria-selected=true]').focus(); return true; } };
}
function icon(d) { const ns = 'http://www.w3.org/2000/svg', s = document.createElementNS(ns, 'svg'), p = document.createElementNS(ns, 'path'); s.setAttribute('viewBox', '0 0 24 24'); p.setAttribute('d', d); s.append(p); return s; }

// ---------- usage per project (usage.mjs) ----------
let used = null, usedAt = 0;
const tokens = n => n >= 1e9 ? (n / 1e9).toFixed(1) + ' billion' : n >= 1e6 ? (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + ' million' : Math.round(n / 1e3) + ' thousand';
function usageView() {
  let ai = 'claude', span = 7, company = false, asked = false; const bars = h('div.bars.scroll', { role: 'list' }), note = h('p.note');
  const sw = (items, get, set) => { const b = h('div.switch', { role: 'radiogroup' }, h('i.thumb'), items.map(([v, t]) => h('button', { role: 'radio', onclick: () => { set(v); draw(); } }, t))); b.draw = () => { [...b.querySelectorAll('button')].forEach((x, i) => x.setAttribute('aria-checked', items[i][0] === get())); thumb(b); }; return b; };
  const who = sw([['claude', 'Claude'], ['codex', 'Codex']], () => ai, v => { ai = v; }), days = sw([[7, '7 days'], [30, '30 days']], () => span, v => { span = v; }), all = toggle(false, 'With the company', v => { company = v; draw(); });
  const el = h('div.usage', {}, h('div.row', {}, who, days, all), bars, note);
  const tip = (e, r, sum) => { $('tip')?.remove(); if (!r) return; const t = h('div', { id: 'tip' }, h('b', {}, r.name), h('span', {}, `${r.chats} chat${r.chats === 1 ? '' : 's'} in 30 days, ${tokens(r.tokens)} tokens written and read new`), h('span', {}, (r.models || []).slice(0, 3).map(m => modelName(m.name || m[0] || m)).join(', '))); document.body.append(t); const b = t.getBoundingClientRect(); t.style.left = Math.min(e.clientX + 14, innerWidth - b.width - 16) + 'px'; t.style.top = Math.min(e.clientY + 14, innerHeight - b.height - 16) + 'px'; };
  function draw() {
    who.draw(); days.draw(); el.style.setProperty('--a', AI[ai][1]); if (!used) return;
    if (used.problem) { bars.replaceChildren(h('p.hint', {}, used.problem)); note.textContent = ''; return; }
    const part = r => { const from = [...used.days].sort().slice(-span)[0]; return r.use.reduce((s, v, i) => s + (used.days[i] >= from ? v : 0), 0); }, rows = (used.ai[ai] || []).map(r => ({ ...r, v: part(r) })).filter(r => r.v > 0), firm = rows.filter(r => r.company), seen = rows.filter(r => company || !r.company).sort((a, b) => b.v - a.v), sum = seen.reduce((s, r) => s + r.v, 0), top = seen[0]?.v || 1, pct = v => { const p = 100 * v / sum; return p < 1 ? '< 1 %' : Math.round(p) + ' %'; };
    bars.replaceChildren(...(seen.length ? seen.map(r => h('div.bar', { role: 'listitem', 'aria-label': `${r.name}: ${pct(r.v)}`, onpointermove: e => tip(e, r), onpointerleave: () => $('tip')?.remove() }, h('b', {}, r.name), h('i', { '--w': 100 * r.v / top + '%' }), h('em', {}, pct(r.v)))) : [h('p.hint', {}, `No ${AI[ai][0]} chats in your projects in these ${span} days.`)]));
    const share = firm.reduce((s, r) => s + r.v, 0) / (rows.reduce((s, r) => s + r.v, 0) || 1);
    note.textContent = `Share of what your ${AI[ai][0]} chats on this computer used, weighted by model price; the providers do not say exactly how they count.` + (!company && share > .005 ? ` Without the company, which used ${Math.round(share * 100)} % of all.` : '');
  }
  return { el, open() { draw(); if (!asked && Date.now() - usedAt > 60000) { asked = true; if (!used) bars.replaceChildren(h('p.hint', {}, 'Reading your chats\u2026 (the first time takes about 20 seconds)')); send('usage'); } requestAnimationFrame(draw); },
    got(m) { if (m.type !== 'usage') return; if (m.done != null && !m.days) { if (!used) bars.replaceChildren(h('p.hint', {}, `Reading your chats\u2026 ${Math.round(m.done * 100)} %`)); return; } used = m; usedAt = Date.now(); draw(); } };
}

// ---------- the chats of all AIs ----------
// Without a search they come from what is here already, a search goes to the memory.
let chatBox = null;
function openChats(name, q = '') {
  if (S.noBrain) return send('noBrain');
  let rows = [], at = 0, everywhere = !name, timer; const input = h('input', { type: 'text', placeholder: 'Search what was said', spellcheck: 'false', value: q, 'aria-label': 'Search what was said' }), found = h('div.found.scroll', { role: 'listbox' }), told = h('div.told.scroll'), count = h('span.about', { style: 'margin:0;flex:1' });
  const cur = () => rows[at], go = other => { const c = cur(); if (c) { hide(); send('resume', { ref: c.ref, other }); } };
  const buttons = [act('prime', 'Go on', () => go(false)), act('glass', 'Switch model or AI', () => go(true)), act('glass', 'File under a project', e => { const r = e.currentTarget.getBoundingClientRect(); fileMenu(r.left, r.top - 330, cur()); })];
  const draw = () => {
    at = Math.max(0, Math.min(at, rows.length - 1)); found.replaceChildren(...rows.map((c, i) => h('div.hit' + (i === at ? '.on' : ''), { role: 'option', 'aria-selected': String(i === at), '--a': AI[c.agent]?.[1], onclick: () => { at = i; draw(); }, ondblclick: () => go(false) }, h('i.dot'), h('b', {}, c.title || 'Untitled'), h('time', {}, when(c.ended)), h('small', {}, h('i', {}, AI[c.agent]?.[0] || c.agent), [modelName(c.model), c.project || 'no project', `${c.turns} messages`, !c.here && 'from another computer'].filter(Boolean).map(x => '  \u00b7  ' + x).join('')))));
    found.querySelector('.on')?.scrollIntoView({ block: 'nearest' }); const c = cur(); told.replaceChildren(...(c ? [h('h2', {}, c.title || 'Untitled'), h('h4', {}, 'You asked'), h('p', {}, c.first || '\u2013'), h('h4', {}, 'Last answer'), h('p', {}, c.last || '\u2013')] : [h('p', {}, input.value.trim() ? 'Nothing found. Try fewer or other words.' : 'No chats yet.')]));
    count.textContent = `${rows.length} chat${rows.length === 1 ? '' : 's'}`; for (const b of buttons) b.disabled = !c;
  };
  const load = () => { const t = input.value.trim(); if (t) send('search', { q: t, project: everywhere ? '' : name }); else { rows = everywhere ? S.chats.filter(c => !c.company) : chatsOf(name); draw(); } };
  const wide = toggle(everywhere, 'All projects', v => { everywhere = v; at = 0; load(); }); wide.hidden = !name;
  const find = h('label.find', {}, input); input.oninput = () => { clearTimeout(timer); at = 0; timer = setTimeout(load, 260); };
  show(h('div.wide', {}, h('div.row', {}, h('h2', { style: 'margin-right:14px' }, name ? name : 'All chats'), find, wide), h('div.body', {}, found, told), h('div.row', {}, count, act('glass', 'Close', hide), buttons[2], buttons[1], buttons[0])), { esc: hide, enter: () => go(false), focus: input });
  sheet.key = e => { const v = { ArrowUp: -1, ArrowDown: 1, PageUp: -8, PageDown: 8 }[e.key]; if (v) { at += v; draw(); return true; } };
  chatBox = { card: sheet.card, got: m => { if (m.q === input.value.trim()) { rows = m.rows; draw(); } }, load }; load();
}
