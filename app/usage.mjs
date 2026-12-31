// What each project used of the plans in the last 30 days (the launcher's Plans > Usage). Reads the chats of Claude Code and Codex on this
// computer; what was read of a file is kept in a cache, so only new text is read again.
//   node usage.mjs <cache file>   the projects come as JSON on the input: { projects: [{ name, dir, company }], topics: { chat id: dir }, codex: [homes] }
// Gives lines { type: 'usage', done: part } and at the end { type: 'usage', days: [30 dates], ai: { claude: [{ name, use: [per day], tokens, chats, models }], codex: [...] } }. 'use' is weighted by price, because plans count a
// large model and new text more than a small one and text that is read again. The providers do not publish how exactly they count.
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { pathToFileURL } from 'node:url';

// Dollars per million tokens: [new input, written to the cache, read from the cache, output] (platform.claude.com, read 2026-12-31; Codex: only the relation counts).
const PRICES = [[/fable|mythos/, [8, 10, .2, 40]], [/opus-(5-[56]|[6-9])/, [4, 5, .2, 20]], [/opus/, [5, 6.25, .5, 25]], [/sonnet-(5-[56]|[6-9])/, [2, 2.5, .1, 10]], [/sonnet/, [3, 3.75, .3, 15]], [/haiku-5/, [.1, .125, .01, .5]], [/haiku/, [1, 1.25, .1, 5]], [/./, [1.25, 1.25, .125, 10]]];
export const weigh = (model, t) => { const p = PRICES.find(x => x[0].test(model))[1]; return (t[0] * p[0] + t[1] * p[1] + t[2] * p[2] + t[3] * p[3]) / 1e6; };
const FIRM = 'Company', DAYS = 30, dayOf = t => { const d = new Date(t); return isNaN(d) ? '' : `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };

function* files(dir, depth = 5) {
  let l; try { l = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const e of l) { const f = path.join(dir, e.name); if (e.isDirectory()) { if (depth) yield* files(f, depth - 1); } else if (e.name.endsWith('.jsonl')) yield f; }
}
// { cwd, id, days: { day: { model: [new, written, read, output] } }, end, last } of one chat, or of what came to it since 'was'. These files can have hundreds of
// megabytes, nearly all of it text and pictures: only the lines with figures are taken apart. Claude Code writes an answer in several lines with
// the same id and growing figures: the last one counts ('last' keeps the newest few for the next time).
const NL = 10, CHUNK = 1 << 23;
export function readChat(file, ai, was = null) {
  const r = was ? { cwd: was.cwd, id: was.id, days: was.days, end: was.end, model: was.model } : { cwd: '', id: '', days: {}, end: 0, model: '' }, last = new Map(was?.last || []), marks = ai === 'claude' ? ['"usage":{'] : ['"turn_context"', '"token_count"'];
  const add = (t, m, v, k = 1) => { const d = dayOf(t); if (!d) return; const x = (r.days[d] ||= {})[m] ||= [0, 0, 0, 0]; v.forEach((n, i) => { x[i] += k * (n || 0); }); };
  const take = l => {
    if (ai === 'claude') {
      let j; try { j = JSON.parse(l); } catch { return; } const m = j.message, u = m?.usage; if (j.type !== 'assistant' || !u || !m.model || m.model === '<synthetic>') return;
      const v = [j.timestamp, m.model, [u.input_tokens, u.cache_creation_input_tokens, u.cache_read_input_tokens, u.output_tokens].map(x => x || 0)], id = m.id || j.uuid, old = last.get(id);
      if (old) { add(...old, -1); last.delete(id); } add(...v); last.set(id, v); if (last.size > 40) last.delete(last.keys().next().value);
    } else if (l.includes('"turn_context"')) { const m = /"model":"([^"]+)"/.exec(l); if (m) r.model = m[1]; } else {
      let j; try { j = JSON.parse(l); } catch { return; } const u = j.payload?.info?.last_token_usage; if (u) add(j.timestamp, r.model, [u.input_tokens - (u.cached_input_tokens || 0), 0, u.cached_input_tokens, u.output_tokens]);
    }
  };
  const fd = fs.openSync(file, 'r');
  try {
    const size = fs.fstatSync(fd).size;
    if (!r.cwd) { const b = Buffer.alloc(Math.min(size, 400000)); fs.readSync(fd, b, 0, b.length, 0); const t = b.toString('utf8'), c = /"cwd":"((?:[^"\\]|\\.)*)"/.exec(t); r.cwd = c ? JSON.parse(`"${c[1]}"`) : ''; r.id = (ai === 'claude' ? /"sessionId":"([^"]+)"/ : /"id":"([^"]+)"/).exec(t)?.[1] || ''; }
    let at = r.end, rest = Buffer.alloc(0); const buf = Buffer.allocUnsafe(CHUNK);
    while (at < size) {
      const n = fs.readSync(fd, buf, 0, CHUNK, at); if (!n) break; at += n; const b = rest.length ? Buffer.concat([rest, buf.subarray(0, n)]) : buf.subarray(0, n), stop = b.lastIndexOf(NL) + 1;
      for (let i = 0; i < stop;) {
        let k = -1; for (const m of marks) { const x = b.indexOf(m, i); if (x >= 0 && x < stop && (k < 0 || x < k)) k = x; } if (k < 0) break;
        const from = b.lastIndexOf(NL, k) + 1; let to = b.indexOf(NL, k); if (to < 0) to = stop; take(b.toString('utf8', from, to)); i = to + 1;
      }
      rest = Buffer.from(b.subarray(stop)); r.end = at - rest.length;
    }
  } finally { fs.closeSync(fd); }
  r.last = [...last]; return r;
}
export function projectOf(cwd, id, o) {
  const n = p => path.resolve(p || '.').toLowerCase().replace(/[\\/]+$/, ''), d = n(o.topics?.[id] || cwd); let best = null;
  for (const p of o.projects) { const x = n(p.dir); if ((d === x || d.startsWith(x + path.sep)) && (!best || x.length > best.x.length)) best = { x, p }; }
  return !best ? 'Outside the projects' : best.p.company ? FIRM : best.p.name;
}
export async function usage(o, cacheFile, now = Date.now(), tell = null) {
  let cache = {}, total = 0, seen = 0; try { cache = JSON.parse(fs.readFileSync(cacheFile, 'utf8')); } catch { } if (cache.v !== 2) cache = { v: 2, files: {} };
  const days = Array.from({ length: DAYS }, (_, i) => dayOf(now - (DAYS - 1 - i) * 864e5)), from = now - DAYS * 864e5, keep = {}, out = { claude: new Map(), codex: new Map() }, work = [];
  const add = (ai, f, r) => {
    const name = projectOf(r.cwd, r.id, o), row = out[ai].get(name) || { name, company: name === FIRM, use: days.map(() => 0), tokens: 0, chats: new Set(), models: {} };
    for (const [d, ms] of Object.entries(r.days)) { const i = days.indexOf(d); if (i < 0) continue; for (const [m, t] of Object.entries(ms)) { const w = weigh(m, t); row.use[i] += w; row.tokens += t[0] + t[1] + t[3]; row.models[m] = (row.models[m] || 0) + w; row.chats.add(r.id); } } if (row.chats.size) out[ai].set(name, row);
  };
  for (const [ai, roots] of [['claude', [path.join(o.home || os.homedir(), '.claude', 'projects')]], ['codex', (o.codex || []).map(h => path.join(h, 'sessions'))]]) for (const root of roots) for (const f of files(root)) {
    let s; try { s = fs.statSync(f); } catch { continue; } if (s.mtimeMs < from) continue; const was = cache.files[f]; total += s.size;
    if (was && was.end <= s.size && was.at === Math.round(s.mtimeMs)) { keep[f] = was; add(ai, f, was); seen += s.size; } else work.push([ai, f, s, was && was.end <= s.size ? was : null]);
  }
  let told = 0; for (const [ai, f, s, was] of work) {
    try { const r = readChat(f, ai, was); if (r.cwd) { keep[f] = { ...r, at: Math.round(s.mtimeMs) }; add(ai, f, r); } } catch { }
    seen += s.size; if (Date.now() - told > 400) { told = Date.now(); tell?.(seen / total); await new Promise(setImmediate); }
  }
  if (cacheFile) { fs.mkdirSync(path.dirname(cacheFile), { recursive: true }); fs.writeFileSync(`${cacheFile}.${process.pid}`, JSON.stringify({ v: 2, files: keep })); fs.renameSync(`${cacheFile}.${process.pid}`, cacheFile); }
  return { days, ai: Object.fromEntries(Object.entries(out).map(([k, m]) => [k, [...m.values()].map(r => ({ ...r, use: r.use.map(x => +x.toFixed(4)), chats: r.chats.size, models: Object.entries(r.models).sort((a, b) => b[1] - a[1]).slice(0, 4).map(([n, w]) => ({ name: n, use: +w.toFixed(4) })) })).sort((a, b) => b.use.reduce((x, y) => x + y, 0) - a.use.reduce((x, y) => x + y, 0))])) };
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let s = ''; for await (const d of process.stdin.setEncoding('utf8')) s += d; const say = m => console.log(JSON.stringify({ type: 'usage', ...m }));
  say(await usage(JSON.parse(s.replace(/^\ufeff/, '')), process.argv[2], Date.now(), done => say({ done })));
}
