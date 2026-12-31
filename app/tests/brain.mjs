// Tests of the memory (app/brain) with made-up data in a throwaway folder: two computers with their own user folders and
// one shared raw/chats. No AI, no network, nothing of the real workspace.   node app/tests/brain.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
const engine = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'brain', 'brain.mjs');
process.emitWarning = () => {}; const { DatabaseSync } = await import('node:sqlite');
const T = fs.mkdtempSync(path.join(os.tmpdir(), 'brain-test-')); let pass = 0, fail = 0;
const ok = (n, c, d = '') => { c ? pass++ : fail++; console.log(`${c ? 'PASS' : 'FAIL'} ${n}${c ? '' : '  ' + String(d).slice(0, 400)}`); };
const w = (f, t) => { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, t); };
const jl = a => a.map(x => JSON.stringify(x)).join('\n') + '\n';
const data = d => d.replace(/[^A-Za-z0-9]/g, '-');
const run = (pc, ...a) => { const r = spawnSync(process.execPath, [engine, ...a], { encoding: 'utf8', env: { ...process.env, USERPROFILE: pc.home, BRAIN_ROOT: pc.root, BRAIN_DIR: '' } }); return { out: r.stdout.trim(), err: r.stderr.trim(), code: r.status }; };
const id = (a, n) => `${a}-0000-4000-8000-${String(n).padStart(12, '0')}`;
const say = (pc, who, text, i, extra = {}) => ({ parentUuid: null, isSidechain: false, type: who, cwd: extra.cwd || pc.wash, entrypoint: extra.entry || 'cli', timestamp: `2026-12-0${i}T10:00:00.000Z`, message: { role: who, model: who === 'assistant' ? extra.model || 'claude-opus-5-6' : undefined, content: [{ type: 'text', text }, ...(extra.tools || [])] }, ...(extra.top || {}) });
function computer(name) {
  const home = path.join(T, name), root = path.join(home, 'Claude'), pc = { home, root, wash: path.join(root, 'Wash'), music: path.join(home, 'Music') };
  w(path.join(root, 'app', 'projects.json'), JSON.stringify({ categories: [{ name: 'Company', projects: [{ name: 'HQ', path: '~\\Claude\\HQ' }] }, { name: 'General', projects: [{ name: 'Wash', path: '~\\Claude\\Wash' }, { name: 'Music', path: '~\\Music', syncHistory: false, shareText: true }, { name: 'Private', path: '~\\Private', syncHistory: false }] }] }));
  w(path.join(root, 'CLAUDE.md'), '# Rules\n\nBe kind.\n'); w(path.join(root, 'Wash', 'CLAUDE.md'), '# Wash\n\nSee wiki/projects/wash.md\n');
  w(path.join(root, 'wiki', 'index.md'), '# Index\n- [Wash](projects/wash.md)\n'); w(path.join(root, 'wiki', 'projects', 'wash.md'), `---\ntype: project\nupdated: 2026-12-08\nsources: [raw/chats/Claude-Wash/aaaaaaaa]\n---\n# Washing machine\nWorn dampers, to repair or replace.\n\n## Open\n- Count the dampers.\n\n## Prices\nA damper costs CHF 33. See [the machine](../entities/washer.md) and [gone](nowhere.md).\n`);
  w(path.join(root, 'wiki', 'entities', 'washer.md'), '---\ntype: entity\nupdated: 2026-12-08\n---\n# Washer\nThe machine from Z\u00fcrich.\n');
  w(path.join(root, 'wiki', 'log.md'), '# Log\n\n' + Array.from({ length: 30 }, (_, i) => `## [2026-1${i < 15 ? 1 : 2}-${String(1 + i % 15).padStart(2, '0')}] update | entry ${i}\n[Page](projects/p.md), [web](https://example.com/a) ${'text '.repeat(80)}\n\n`).join(''));
  return pc;
}
const A = computer('A'), B = computer('B');
w(path.join(A.music, '_claude-notes', 'import.md'), '# Import rules\n\nOnly flacword files, token sk-' + 'b'.repeat(30) + '.\n');
const dirOf = (pc, d) => path.join(pc.home, '.claude', 'projects', data(d));
// Claude, with a compaction, a tool call, an automatic run, DeepSeek, a company chat, a music chat, a private chat
w(path.join(dirOf(A, A.wash), id('aaaaaaaa', 1) + '.jsonl'), jl([say(A, 'user', 'How much is a damper?', 1), say(A, 'assistant', 'Old answer about hinges.', 1), say(A, 'user', 'This session is being continued from a previous conversation that ran out of context. The summary below covers the earlier portion of the conversation.\n\nSummary:\nThe user repairs a washer with zebrafish glue.', 2, { top: { isCompactSummary: true } }), say(A, 'user', '<system-reminder>secretword</system-reminder>And <b>shipping</b> to Bern?', 3), say(A, 'assistant', 'Shipping is CHF 9.', 3, { tools: [{ type: 'tool_use', name: 'Write', input: { file_path: 'C:\\x\\prices.md' } }] }), { type: 'user', isSidechain: false, message: { role: 'user', content: [{ type: 'tool_result', tool_use_id: 't', content: 'toolnoise' }] } }, { type: 'ai-title', aiTitle: 'Damper prices', sessionId: 'x' }]));
w(path.join(dirOf(A, A.wash), id('bbbbbbbb', 2) + '.jsonl'), jl([say(A, 'user', 'robot asks', 4, { entry: 'sdk-cli' }), say(A, 'assistant', 'robotword', 4, { entry: 'sdk-cli' })]));
w(path.join(dirOf(A, A.wash), id('cccccccc', 3) + '.jsonl'), jl([say(A, 'user', 'deep question', 5), say(A, 'assistant', 'deep answer', 5, { model: 'deepseek-v4-pro' })]));
w(path.join(dirOf(A, path.join(A.root, 'HQ')), id('dddddddd', 4) + '.jsonl'), jl([say(A, 'user', 'companyword plan', 5, { cwd: path.join(A.root, 'HQ') }), say(A, 'assistant', 'fine', 5)]));
w(path.join(dirOf(A, A.music), id('eeeeeeee', 5) + '.jsonl'), jl([say(A, 'user', 'download the new album, key ghp_' + 'a'.repeat(36), 6, { cwd: A.music }), say(A, 'assistant', 'Vetted with nicotine and beets.', 6, { cwd: A.music })]));
w(path.join(dirOf(A, path.join(A.home, 'Private')), id('ffffffff', 6) + '.jsonl'), jl([say(A, 'user', 'privateword', 6), say(A, 'assistant', 'ok', 6)]));
const cx = (n, cwd, extra = {}) => ({ id: `01a2b84b-3f16-7453-9042-${String(n).padStart(12, '0')}`, lines: [{ timestamp: '2026-12-07T10:00:00.000Z', type: 'session_meta', payload: { id: `01a2b84b-3f16-7453-9042-${String(n).padStart(12, '0')}`, cwd, originator: 'codex_cli', source: 'cli', ...extra } }, { timestamp: '2026-12-07T10:00:01.000Z', type: 'turn_context', payload: { model: 'gpt-6.3-astra' } }, { timestamp: '2026-12-07T10:00:02.000Z', type: 'response_item', payload: { type: 'message', role: 'user', content: [{ type: 'input_text', text: 'codexword please' }] } }, { timestamp: '2026-12-07T10:00:03.000Z', type: 'response_item', payload: { type: 'message', role: 'assistant', content: [{ type: 'output_text', text: 'done by codex' }] } }] });
const cxFile = (pc, c) => path.join(pc.home, '.codex', 'sessions', '2026', '12', '07', `rollout-2026-12-07T11-00-00-${c.id}.jsonl`), c1 = cx(1, A.wash), c2 = cx(2, A.wash, { originator: 'codex_exec', source: 'exec' }), c3 = cx(3, path.join(A.home, 'Private'));
for (const c of [c1, c2, c3]) w(cxFile(A, c), jl(c.lines));
fs.mkdirSync(path.join(B.home, '.codex'), { recursive: true });
// agy: its own small database
const g = path.join(A.home, '.gemini', 'antigravity-cli', 'conversation_summaries.db'); fs.mkdirSync(path.dirname(g), { recursive: true });
const db = new DatabaseSync(g); db.exec("create table conversation_summaries(conversation_id text, title text, step_count int, last_modified_time text, workspace_uris text, agent_name text, parent_conversation_id text); create table conversations_fts(conversation_id, chunk_index, user_body, agent_body, last_step_created_at)");
db.prepare('insert into conversation_summaries values(?,?,?,?,?,?,?)').run(id('99999999', 9), 'Agy title', 4, '2026-12-09 10:00:00.1234567+00:00', JSON.stringify(['file:///' + A.wash.replace(/\\/g, '/').replace(/ /g, '%20')]), '', '');
db.prepare('insert into conversations_fts values(?,?,?,?,?)').run(id('99999999', 9), 0, 'agyword question', 'agy answer', ''); db.close();
try {
  let r = run(A, 'index', '--json'); ok('index: builds', r.code === 0 && JSON.parse(r.out).failed.length === 0, r.out + r.err);
  ok('index: nothing to do the second time', JSON.parse(run(A, 'index', '--json').out).changed === 0);
  r = run(A, 'search', 'damper costs'); ok('search: the wiki part comes first', /^w:projects\/wash#\d+/.test(r.out), r.out);
  ok('search: with and without umlaut', /w:entities\/washer/.test(run(A, 'search', 'zurich').out));
  ok('search: quotes and signs do no harm', run(A, 'search', '"dam*per (AND) -x: \'').code === 0);
  for (const [word, what] of [['toolnoise', 'tool output'], ['secretword', 'system text'], ['robotword', 'automatic runs'], ['companyword', 'the company']]) ok(`search: ${what} stays out`, run(A, 'search', word).out === 'nothing found', run(A, 'search', word).out);
  ok('search: the company when asked', /companyword/.test(run(A, 'search', 'companyword', '--project', 'HQ').out));
  const list = JSON.parse(run(A, 'chats', '--project', 'Wash', '--json').out), by = Object.fromEntries(list.map(c => [c.agent, c]));
  ok('chats: all four AIs, newest first', list.map(c => c.agent).join() === 'agy,codex,deepseek,claude', list.map(c => c.agent).join());
  ok('chats: title, model, can be opened here', by.claude.title === 'Damper prices' && by.deepseek.model === 'deepseek-v4-pro' && by.claude.here && by.codex.here, JSON.stringify(by));
  ok('chats: search in what was said', JSON.parse(run(A, 'chats', 'codexword', '--project', 'Wash', '--json').out).length === 1);
  r = run(A, 'brief', '--dir', A.wash).out; ok('brief: page, open points, chats of all AIs, short', /wiki\/projects\/wash\.md/.test(r) && /Count the dampers/.test(r) && /codex:/.test(r) && /agy:/.test(r) && r.length < 3200, r);
  r = run(A, 'handoff', 'c:aaaaaaaa').out; ok('handoff: summary without its preamble, asks, files, last answer', /zebrafish glue/.test(r) && !/being continued/.test(r) && /shipping/.test(r) && /prices\.md/.test(r) && /CHF 9/.test(r), r);
  ok('handoff: unknown chat is an error', run(A, 'handoff', 'c:12345678').code === 1);
  ok('read: one part, a page by title', /CHF 33/.test(run(A, 'read', 'w:projects/wash#3').out) && /Washer/.test(run(A, 'read', 'Washer').out));
  ok('related: over links', /w:entities\/washer/.test(run(A, 'related', 'Wash').out) && /c:aaaaaaaa/.test(run(A, 'related', 'Wash').out), run(A, 'related', 'Wash').out);
  // between computers
  const chats = pc => path.join(pc.root, 'raw', 'chats'); r = JSON.parse(run(A, 'exchange', '--json').out); ok('exchange: Codex, agy and shared text go out', r.sent === 4, JSON.stringify(r));
  const sent = [...(function* f(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) e.isDirectory() ? yield* f(path.join(d, e.name)) : yield path.join(d, e.name); })(chats(A))], all = sent.map(f => fs.readFileSync(f, 'utf8')).join('\n');
  ok('exchange: private and automatic chats stay', !/privateword/.test(all) && !sent.some(f => f.includes(c2.id) || f.includes(c3.id)), sent.join());
  ok('exchange: keys are taken out of shared text', !/ghp_a/.test(all) && /secret removed/.test(all));
  ok('exchange: nothing the second time', JSON.parse(run(A, 'exchange', '--json').out).sent === 0);
  fs.cpSync(chats(A), chats(B), { recursive: true }); r = JSON.parse(run(B, 'exchange', '--json').out); ok('exchange: the other computer gets the Codex chat', r.received === 1 && fs.existsSync(cxFile(B, c1)), JSON.stringify(r));
  run(B, 'index'); const m = JSON.parse(run(B, 'chats', '--project', 'Music', '--json').out)[0];
  ok('other computer: finds the music chat, knows it cannot open it', m && m.agent === 'claude' && !m.here && /nicotine/.test(run(B, 'handoff', m.ref).out), JSON.stringify(m));
  ok('other computer: finds the notes kept outside the workspace, without their key', /p:Music\/_claude-notes\/import\.md/.test(run(B, 'search', 'flacword').out) && !/sk-b/.test(run(B, 'read', 'p:Music/_claude-notes/import.md').out), run(B, 'search', 'flacword').out);
  fs.appendFileSync(cxFile(B, c1), JSON.stringify({ timestamp: '2026-12-08T10:00:00.000Z', type: 'response_item', payload: { type: 'message', role: 'user', content: [{ type: 'input_text', text: 'more from B' }] } }) + '\n');
  run(B, 'exchange'); fs.cpSync(chats(B), chats(A), { recursive: true }); run(A, 'exchange'); ok('exchange: a chat continued on B comes back to A', /more from B/.test(fs.readFileSync(cxFile(A, c1), 'utf8')));
  fs.appendFileSync(cxFile(A, c1), '{"x":"only A"}\n'); fs.appendFileSync(cxFile(B, c1), '{"y":"only B, longer than A"}\n'); run(B, 'exchange'); fs.cpSync(chats(B), chats(A), { recursive: true }); run(A, 'exchange'); ok('exchange: two different ends are never mixed or lost', /only A/.test(fs.readFileSync(cxFile(A, c1), 'utf8')) && /only B/.test(fs.readFileSync(cxFile(B, c1), 'utf8')));
  // upkeep
  w(path.join(A.root, 'app', 'chat-topics.json'), JSON.stringify({ [id('cccccccc', 3)]: '~\\Music' })); run(A, 'index'); ok('filed by hand: the chat changes its project', JSON.parse(run(A, 'chats', '--project', 'Music', '--json').out).some(c => c.agent === 'deepseek'));
  const before = fs.readFileSync(path.join(A.root, 'wiki', 'log.md'), 'utf8'); r = run(A, 'tidy').out; ok('tidy: only reports without --fix', fs.readFileSync(path.join(A.root, 'wiki', 'log.md'), 'utf8') === before && /broken link.*nowhere/.test(r) && /not in the index: wiki\/entities\/washer/.test(r), r);
  run(A, 'tidy', '--fix'); const log = fs.readFileSync(path.join(A.root, 'wiki', 'log.md'), 'utf8'), arch = ['2026-11', '2026-12'].map(x => fs.readFileSync(path.join(A.root, 'wiki', 'log-archive', x + '.md'), 'utf8')).join('');
  ok('tidy: every log entry is still there, once', Array.from({ length: 30 }, (_, i) => (log + arch).split(`| entry ${i}\n`).length === 2).every(Boolean) && log.split('## [').length === 13);
  ok('tidy: links of moved entries still lead there', arch.split('](../projects/p.md)').length === 19 && !arch.includes('](projects') && arch.includes('](https://example.com/a)') && log.includes('](projects/p.md)'));
  ok('tidy: AGENTS.md follows CLAUDE.md', /Be kind/.test(fs.readFileSync(path.join(A.root, 'AGENTS.md'), 'utf8'))); const once = log; run(A, 'tidy', '--fix'); ok('tidy: a second time changes nothing', fs.readFileSync(path.join(A.root, 'wiki', 'log.md'), 'utf8') === once);
  run(A, 'log', 'query | A question', 'And its answer'); ok('log: adds an entry', /## \[\d{4}-\d\d-\d\d\] query \| A question\nAnd its answer\n$/.test(fs.readFileSync(path.join(A.root, 'wiki', 'log.md'), 'utf8')));
  // a second Codex account has a folder of its own (Accounts.ps1)
  const two = path.join(A.home, '.ai-launcher-accounts', 'codex-2'), c9 = cx(9, A.wash), n = JSON.parse(run(A, 'chats', '--json').out).length; w(path.join(two, 'listed'), 'x'); w(path.join(two, 'sessions', '2026', '12', '07', path.basename(cxFile(A, c9))), jl(c9.lines)); w(path.join(two, 'sessions', '2026', '12', '07', path.basename(cxFile(A, c1))), jl(c1.lines));
  run(A, 'index'); r = JSON.parse(run(A, 'chats', '--json').out); ok('accounts: chats of a second one are there, a chat that lies at both once', r.length === n + 1 && r.filter(c => c.id === c1.id).length === 1 && r.some(c => c.id === c9.id), `${n} ${r.length}`);
  fs.rmSync(path.join(dirOf(A, A.wash), id('aaaaaaaa', 1) + '.jsonl')); ok('index: a deleted chat leaves the memory', JSON.parse(run(A, 'index', '--json').out).gone === 1 && run(A, 'search', 'zebrafish').out === 'nothing found');
  // how it finds: aliases, compounds, hyphens, and pages before long chats
  const page = (f, t) => w(path.join(A.root, 'wiki', f), t); page('topics/net.md', '---\ntype: topic\naliases: [Kabelsalat, "second word"]\nupdated: 2026-12-08\n---\n# Wi-Fi drops\nThe stick is slow. See [Wash](../projects/wash.md).\n## What helped\nAnother antenna, and the heat pump of the neighbour is off.\n'); page('topics/dry.md', '# Drying\nDer Trockner hat eine W\u00e4rmepumpe. Pr\u00fcfung im Mai.\n'); page('topics/dry2.md', '# Drying again\nEin Trockner, eine W\u00e4rmepumpe.\n'); page('topics/dry3.md', '# Third\nTrockner und W\u00e4rmepumpe, Trockner.\n');
  const long = Array.from({ length: 12 }, (_, i) => say(A, 'user', `antenna helped slow stick drops neighbour number ${i} ${'and more words '.repeat(60)}`, 9, {})).map((x, i) => ({ ...x, uuid: `u${i}`, sessionId: id('dddddddd', 40) })); w(path.join(dirOf(A, A.wash), id('dddddddd', 40) + '.jsonl'), jl(long));
  const both = await Promise.all([1, 2, 3].map(() => new Promise(d => { let t = ''; const c = spawn(process.execPath, [engine, 'index', '--json'], { env: { ...process.env, USERPROFILE: A.home, BRAIN_ROOT: A.root, BRAIN_DIR: '' } }); c.stderr.on('data', x => { t += x; }); c.on('close', code => d(code + t)); }))); ok('index: three at the same moment do not disturb each other', both.join() === '0,0,0', both.join());
  const top = q => run(A, 'search', q).out.split(' ')[0];
  ok('search: by an alias, with a hyphen or without', /^w:topics\/net/.test(top('Kabelsalat')) && /^w:topics\/net/.test(top('wifi')) && /^w:topics\/net/.test(top('wi-fi drops')) && !/aliases|Kabelsalat/.test(run(A, 'read', 'w:topics/net').out.split('\n').slice(4).join()), run(A, 'search', 'wifi').out);
  ok('search: a German compound nobody wrote, another ending, a slip of the pen', /w:topics\/dry/.test(top('W\u00e4rmepumpentrockner')) && /w:topics\/dry#/.test(top('Pr\u00fcfungen')) && /w:topics\/net/.test(run(A, 'search', 'antennna').out), run(A, 'search', 'antennna').out);
  ok('search: a long chat with all the words does not push the page out of the list', /(^|\n)w:topics\/net/.test(run(A, 'search', 'slow stick antenna helped').out) && /c:dddddddd/.test(run(A, 'search', 'slow stick antenna helped').out), run(A, 'search', 'slow stick antenna helped').out);
  const g = JSON.parse(run(A, 'graph').out), at = f => g.nodes.findIndex(n => n.id === f); ok('graph: pages, topics and links', at('wiki/topics/net.md') >= 0 && g.links.some(([a, b]) => a === at('wiki/topics/net.md') && b === at('wiki/projects/wash.md')) && g.groups.some(x => x.name === 'Topics') && !g.nodes.some(n => /log\.md$/.test(n.id)), JSON.stringify(g).slice(0, 300));
  ok('graph: search gives pages only', JSON.parse(run(A, 'webfind', 'antenna').out).found.join() === 'wiki/topics/net.md', run(A, 'webfind', 'antenna').out);
  ok('tidy: names pages without aliases', /no 'aliases'.*topics\/dry\.md/.test(run(A, 'tidy').out) && !/no 'aliases'.*topics\/net\.md/.test(run(A, 'tidy').out));
  fs.writeFileSync(path.join(A.root, '.brain', 'memory.db'), 'broken'); ok('index: a broken index is made anew', run(A, 'search', 'damper').code === 0 && /w:projects\/wash/.test(run(A, 'search', 'damper').out), run(A, 'search', 'damper').err);
} finally { fs.rmSync(T, { recursive: true, force: true }); }
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
