// Reads the chats of every AI into one plain shape. Nothing here writes anything.
//   { agent, id, cwd, title, model, started, ended, summary, files: [], turns: [{ who: 'user'|'ai', ts, text }], auto }
// Only what was said is kept: no tool output, no system text. `auto` marks runs no person started (codex exec, guards).
import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const MAX_USER = 6000, MAX_AI = 5000;
const cut = (s, n) => (s.length > n ? s.slice(0, n) + ` [... ${s.length - n} more characters]` : s);

// Text the tools put around a message: not the user's words.
export function clean(t) {
  return String(t || '')
    .replace(/<(system-reminder|local-command-caveat|local-command-stdout|command-message|task-notification|environment_context|user_instructions|permissions instructions)>[\s\S]*?<\/\1>/g, '')
    .replace(/<command-name>([^<]*)<\/command-name>/g, '$1').replace(/<command-args>([^<]*)<\/command-args>/g, ' $1')
    .replace(/<\/?pasted_content[^>]*>/g, '')
    .replace(/\n{3,}/g, '\n\n').trim();
}
const isNoise = t => !t || /^\/(model|effort|clear|exit|usage|login|status|config|compact)\b/.test(t) || /^\[Request interrupted/.test(t) || /^Caveat: The messages below/.test(t);

function add(turns, who, ts, text) {
  const t = cut(text, who === 'user' ? MAX_USER : MAX_AI);
  const last = turns[turns.length - 1];
  // short pieces of one answer belong together
  if (last && last.who === who && who === 'ai' && last.text.length + t.length < 2500) { last.text += '\n' + t; last.ts = ts || last.ts; }
  else turns.push({ who, ts: ts || (last ? last.ts : ''), text: t });
}

// Claude Code, and DeepSeek running in Claude Code (told apart by the model that answered).
export function readClaude(file) {
  const c = { agent: 'claude', id: path.basename(file, '.jsonl'), cwd: '', title: '', model: '', started: '', ended: '', summary: '', files: [], turns: [], auto: false };
  const files = new Set(); let custom = '', ai = '';
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (line.startsWith('{"type":"ai-title"')) { try { ai = JSON.parse(line).aiTitle || ai; } catch { } continue; }
    if (line.startsWith('{"type":"custom-title"')) { try { custom = JSON.parse(line).customTitle || custom; } catch { } continue; }
    if (!line.includes('"type":"user"') && !line.includes('"type":"assistant"')) continue;
    if (line.length > 400000 && line.includes('"toolUseResult"')) continue;
    let e; try { e = JSON.parse(line); } catch { continue; }
    if ((e.type !== 'user' && e.type !== 'assistant') || e.isSidechain || !e.message) continue;
    if (e.cwd && !c.cwd) c.cwd = e.cwd;
    if (e.entrypoint === 'sdk-cli' || e.entrypoint === 'sdk-ts' || e.entrypoint === 'sdk-py') c.auto = true;
    if (e.timestamp) { c.started ||= e.timestamp; c.ended = e.timestamp; }
    const m = e.message, blocks = typeof m.content === 'string' ? [{ type: 'text', text: m.content }] : (m.content || []);
    if (e.type === 'assistant') {
      if (m.model && m.model !== '<synthetic>') c.model = m.model;
      for (const b of blocks) if (b.type === 'tool_use' && b.input && /^(Edit|Write|MultiEdit|NotebookEdit)$/.test(b.name)) { const f = b.input.file_path || b.input.notebook_path; if (f) files.add(f); }
    }
    const text = clean(blocks.filter(b => b.type === 'text').map(b => b.text).join('\n'));
    // the summary Claude Code wrote when it compacted the chat: the best account of it there is, already paid for
    if (e.isCompactSummary) { c.summary = cut(text.replace(/^This session is being continued[\s\S]*?(?:conversation\.|Summary:)\s*(?:Summary:\s*)?/, ''), 12000); continue; }
    if (e.isMeta || isNoise(text)) continue;
    add(c.turns, e.type === 'user' ? 'user' : 'ai', e.timestamp, text);
  }
  if (/^deepseek/i.test(c.model)) c.agent = 'deepseek';
  c.title = custom || ai; c.files = [...files];
  return c;
}

export function readCodex(file) {
  const c = { agent: 'codex', id: '', cwd: '', title: '', model: '', started: '', ended: '', summary: '', files: [], turns: [], auto: false };
  const files = new Set();
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (!line) continue;
    let e; try { e = JSON.parse(line); } catch { continue; }
    const p = e.payload || {};
    if (e.timestamp) { c.started ||= e.timestamp; c.ended = e.timestamp; }
    if (e.type === 'session_meta') {
      if (c.id) continue;   // a resumed or forked chat repeats the head of its parent
      c.id = p.id || ''; c.cwd = p.cwd || '';
      c.auto = p.originator === 'codex_exec' || p.source === 'exec' || !!(p.source && p.source.subagent);
    } else if (e.type === 'turn_context') { if (p.model) c.model = p.model; }
    else if (e.type === 'compacted' && p.message) c.summary = cut(clean(p.message), 12000);
    else if (e.type === 'response_item' && p.type === 'message' && (p.role === 'user' || p.role === 'assistant')) {
      const raw = (p.content || []).map(b => b.text || '').join('\n');
      if (p.role === 'user' && /^\s*(<|# AGENTS\.md|# CLAUDE\.md)/.test(raw) && !clean(raw).replace(/<[^>]+>[\s\S]*<\/[^>]+>/g, '').replace(/^# (AGENTS|CLAUDE)\.md[\s\S]*/, '').trim()) continue;
      const text = clean(raw);
      if (!isNoise(text)) add(c.turns, p.role === 'user' ? 'user' : 'ai', e.timestamp, text);
    } else if (e.type === 'response_item' && /apply_patch/.test(p.name || '')) {
      for (const m of String(p.input || p.arguments || '').matchAll(/\*\*\* (?:Update|Add) File: ([^\n\\]+(?:\\(?!n)[^\n\\]+)*)/g)) files.add(m[1].trim());
    }
  }
  c.files = [...files];
  return c;
}

// agy (Antigravity CLI) keeps the text of its chats in its own search table; the chats themselves are binary.
export function readAgy(dir) {   // dir: ~/.gemini, or the folder of a further account
  const db = path.join(dir, 'antigravity-cli', 'conversation_summaries.db');
  if (!fs.existsSync(db)) return [];
  const d = new DatabaseSync(db, { readOnly: true, timeout: 3000 });
  try {
    const text = d.prepare('select user_body u, agent_body a, last_step_created_at t from conversations_fts where conversation_id = ? and chunk_index >= 0 order by cast(chunk_index as integer)');
    return d.prepare("select conversation_id id, title, last_modified_time t, workspace_uris w, agent_name n, step_count s from conversation_summaries where parent_conversation_id = ''").all().map(r => {
      let cwd = ''; try { cwd = decodeURIComponent((JSON.parse(r.w)[0] || '').replace(/^file:\/\/\//, '')).replace(/\//g, '\\'); } catch { }
      const ended = new Date(String(r.t).replace(' ', 'T').replace(/(\.\d{3})\d*/, '$1').replace(/\+00:00$/, 'Z'));
      const c = { agent: 'agy', id: r.id, cwd, title: r.title, model: r.n || '', started: '', ended: isNaN(ended) ? '' : ended.toISOString(), summary: '', files: [], turns: [], auto: false, steps: r.s };
      for (const k of text.all(r.id)) {
        const u = clean(k.u), a = clean(k.a);
        if (!isNoise(u)) add(c.turns, 'user', c.ended, u);
        if (a) c.turns.push({ who: 'ai', ts: c.ended, text: cut(a, 12000) });
      }
      return c;
    });
  } finally { d.close(); }
}

// The shared form: how the text of a chat travels between computers when the chat itself does not.
export function readShared(file) {
  const [head, ...rest] = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l));
  return { files: [], summary: '', auto: false, ...head, turns: rest };
}
const SECRET = /\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|xox[abpr]-[\w-]{10,}|\d{8,10}:AA[\w-]{30,})/g;
export const noSecrets = t => t.replace(SECRET, '[secret removed]');
export function toShared(c) {
  const { turns, ...head } = c;
  return [head, ...turns].map(x => noSecrets(JSON.stringify(x))).join('\n') + '\n';
}
