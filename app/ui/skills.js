// Skills: know-how an AI can be given for a chat or for every chat of a project (Know.ps1). A small, hand-checked library that every AI can use,
// and beside it what Claude Code has installed itself and what belongs to the company. An AI reads a skill only when the work calls for it.
'use strict';

const Skills = (() => {
  const KINDS = { library: ['Library', 'checked by hand, for every AI'], claude: ['In Claude already', 'Claude takes these by itself'], company: ['The company\u2019s', 'used by its own agents'] }, TINT = { library: '#b795ff', claude: '#ffb08f', company: '#74d3ff' };
  let list = [], on = {}, cur = '', text = {}, field, shelf, page, only = '';
  const usable = () => list.filter(s => s.kind === 'library'), of = path => (on[path] || []).filter(id => list.some(s => s.id === id)), has = (path, id) => of(path).includes(id);
  function build() {
    if (shelf) return; field = h('input', { type: 'text', placeholder: 'Find a skill', spellcheck: 'false', 'aria-label': 'Find a skill', oninput: () => draw() }); shelf = h('div.scroll'); page = h('section.pane', { 'aria-label': 'The skill' });
    $('skills').append(h('section.shelf', { 'aria-label': 'Skills' }, h('label.find', {}, icon('M10.5 5a5.5 5.5 0 1 1 0 11 5.5 5.5 0 0 1 0-11zM15 15l4.5 4.5'), field), shelf), page);
  }
  function draw() {
    if (!shelf) return; const q = field.value.trim().toLowerCase().split(/\s+/).filter(Boolean), names = new Map(all().map(p => [p.path, p.name])), top = shelf.scrollTop; shelf.replaceChildren();
    for (const [k, [name, about]] of Object.entries(KINDS)) {
      const own = list.filter(s => s.kind === k && q.every(w => `${s.name} ${s.about}`.toLowerCase().includes(w))); if (!own.length) continue;
      shelf.append(h('h3', {}, name, h('small', {}, about)), h('div.tiles', {}, own.map(s => { const at = [...names].filter(([p]) => has(p, s.id)).map(([, n]) => n); return h('button.skill' + (s.id === cur ? '.on' : ''), { '--a': TINT[k], onclick: () => pick(s.id) }, h('b', {}, s.name), h('small', {}, s.about), at.length ? h('em', {}, 'Always in ' + at.join(', ')) : null); })));
    }
    if (!shelf.children.length) shelf.append(h('p.hint', {}, list.length ? 'No skill with these words.' : 'Reading the skills\u2026')); shelf.scrollTop = top; drawPage();
  }
  function pick(id) { cur = id; if (!text[id]) send('skill', { id }); draw(); }
  function drawPage() {
    const s = list.find(x => x.id === cur); page.style.setProperty('--h', s ? TINT[s.kind] : '#b795ff');
    if (!s) return page.replaceChildren(h('h2', {}, 'What a skill is'), h('div.md', { style: 'border:0;padding-top:0' }, h('p', {}, 'A page of know-how for one kind of work: how to do it well, step by step, and what to check at the end.'), h('p', {}, 'You can give skills to one chat (when you start it, or with a right click on it), or to every new chat of a project (here). Auto adds a fitting one by itself.'), h('p', {}, 'The chat is told only the name and one line; it reads the page when the work calls for it. So a skill that is not needed costs next to nothing.')));
    const projects = all(), p = projects.find(x => x.path === (only || S.selected)) || projects[0], rows = s.kind !== 'library' ? h('p.note', {}, s.kind === 'claude' ? 'Claude Code finds it by itself in every session. The other AIs do not have it.' : 'It belongs to the company\u2019s repository and is used by its agents there.') : [h('p.note', {}, 'Give it to every new chat of:'), h('div.pick', { style: 'max-height:98px;overflow-y:auto' }, projects.map(x => h('button', { role: 'checkbox', 'aria-checked': String(has(x.path, s.id)), '--a': TINTS[x.cat % TINTS.length], onclick: () => { const v = !has(x.path, s.id); on[x.path] = v ? [...of(x.path), s.id] : of(x.path).filter(i => i !== s.id); send('skillFor', { path: x.path, id: s.id, on: v }); draw(); } }, x.name)))];
    page.replaceChildren(h('div', {}, h('h2', {}, s.name), h('p.note', { style: 'margin-top:5px' }, s.about)), ...[rows].flat(), h('div.row', {}, s.kind === 'library' && p ? h('button.prime', { onclick: () => send('new', { path: p.path, skills: [...new Set([...of(p.path), s.id])] }) }, `Start a chat with it in ${p.name.length > 18 ? p.name.slice(0, 17) + '\u2026' : p.name}`) : null, act('glass', 'Open the file', () => send('skillOpen', { id: s.id }))), h('p.note', {}, [s.from, s.licence, s.checked && `checked ${s.checked}`, `${s.words} words`].filter(Boolean).join('  \u00b7  ')), text[s.id] ? md(text[s.id].replace(/^\s*# .*\r?\n/, '')) : h('div.md', {}, h('p', {}, 'Reading\u2026')));
  }
  return { usable, of, draw, open() { build(); draw(); send('skills'); }, forProject(path) { only = path; draw(); }, got(m) { if (m.type === 'skill') { text[m.id] = m.text; if (m.id === cur) drawPage(); return; } list = m.list; on = m.on || {}; draw(); }, pick(id) { pick(id); } };
})();
