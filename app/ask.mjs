// One question to several AIs at once (the launcher's "Ask several"; Helpers.ps1 starts it). Reads its orders as JSON from the input:
//   { dir, question, brief (text for the start, or ''), who: [{ key, ai, model, run: [program, ...arguments before], env }] }
// and writes a line of JSON whenever there is something new: { type: 'answer', key, state: 'working'|'done'|'failed', text, session, model, seconds }.
// They answer side by side, only read (no file is changed) and in the folder of the project. 'session' is the chat to go on with.
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { pathToFileURL } from 'node:url';

const RULE = 'Answer this question in the chat, in text. Read what you need, but do not write, change or delete any file.';
const READ = 'Read,Grep,Glob,WebSearch,WebFetch';

// How each AI is asked, and what a line of its output says: { text } the whole text so far, { more } a further piece, { session }, { model }, { bad }.
export const WAYS = {
  claude: w => { const id = randomUUID(); return {
    args: ['-p', '--output-format', 'stream-json', '--verbose', '--include-partial-messages', '--session-id', id, ...(w.model ? ['--model', w.model] : []), '--permission-mode', 'dontAsk', '--tools', READ, '--allowedTools', READ, '--strict-mcp-config'],
    session: id, input: (q, brief) => [brief, RULE, q].filter(Boolean).join('\n\n'), line: readClaude }; },
  codex: w => ({ args: ['exec', '--json', '-s', 'read-only', '--skip-git-repo-check', '-c', "project_doc_fallback_filenames=['CLAUDE.md']", '-c', 'web_search="live"', ...(w.model ? ['-m', w.model] : []), '-'], input: (q, brief) => [brief, RULE, q].filter(Boolean).join('\n\n'), line: readCodex }),
  agy: w => ({ args: [...(w.model ? ['--model', w.model] : []), '--output-format', 'stream-json', '--print-timeout', '10m'], last: (q, brief) => ['-p', [brief, RULE, q].filter(Boolean).join('\n\n').slice(0, 24000)], line: readAgy }),
};
WAYS.deepseek = WAYS.claude;
function readClaude(j) {
  if (j.type === 'system' && j.subtype === 'init') return { model: j.model };
  if (j.parent_tool_use_id) return null;
  if (j.type === 'stream_event' && j.event?.type === 'content_block_start' && j.event.content_block?.type === 'text') return { more: '', part: true };
  if (j.type === 'stream_event' && j.event?.delta?.type === 'text_delta') return { more: j.event.delta.text };
  if (j.type === 'assistant' && j.error) return { bad: (j.message?.content || []).map(c => c.text || '').join(' ').trim() || j.error };
  if (j.type === 'result') return j.is_error ? { bad: String(j.result || (j.errors || []).join(' ') || 'It stopped with an error.') } : { text: String(j.result ?? '') };
  return null;
}
function readCodex(j) {
  if (j.type === 'thread.started') return { session: j.thread_id };
  if (j.type === 'item.completed' && j.item?.type === 'agent_message') return { more: j.item.text, part: true };
  if (j.type === 'turn.failed' || (j.type === 'error' && !/^Reconnecting/.test(j.message || ''))) return { bad: String(j.error?.message || j.message || 'It stopped with an error.') };
  return null;
}
function readAgy(j) {
  const s = j.step_update;
  if (j.conversation_id && j.event === 'init') return { session: j.conversation_id };
  if (s?.step_type === 'agent_response' && s.text_delta) return { more: s.text_delta };
  if (j.event === 'result') return j.result?.status === 'SUCCESS' ? { text: String(j.result.response ?? ''), session: j.result.conversation_id } : { bad: String(j.result?.error || j.result?.status || 'It stopped with an error.') };
  return null;
}

export function askOne(w, order, say) {
  const way = WAYS[w.ai](w), t0 = Date.now(), me = { type: 'answer', key: w.key, state: 'working', text: '', session: way.session || '', model: w.model || '', seconds: 0 };
  return new Promise(done => {
    let rest = '', bad = '', err = '', timer = null, dirty = false;
    const tell = () => { timer = null; if (dirty) { dirty = false; me.seconds = Math.round((Date.now() - t0) / 1000); say({ ...me }); } }, soon = () => { dirty = true; timer ||= setTimeout(tell, 140); };
    const end = code => { clearTimeout(timer); me.seconds = Math.round((Date.now() - t0) / 1000); me.state = bad || (code && !me.text) || !me.text ? 'failed' : 'done'; if (me.state === 'failed') me.text = bad || err.trim().split('\n').pop()?.slice(0, 400) || 'No answer came.'; me.text = me.text.trim(); say({ ...me }); done(me); };
    const take = l => {
      if (!l.startsWith('{')) return; let r; try { r = way.line(JSON.parse(l)); } catch { return; } if (!r) return;
      if (r.session) me.session = r.session; if (r.model) me.model = r.model; if (r.bad) bad = r.bad;
      if (r.part && me.text) me.text += '\n\n'; if (r.more) me.text += r.more; if (r.text != null && r.text.trim()) { me.text = r.text; bad = ''; } soon();
    };
    const env = { ...process.env, ...w.env }; for (const k of Object.keys(env)) if (/^(CLAUDECODE|CLAUDE_CODE_|AI_LAUNCHER_SESSION|AI_LAUNCHER_ACCOUNT)/.test(k) || env[k] === null) delete env[k];
    const text = way.input?.(order.question, order.brief), c = spawn(w.run[0], [...w.run.slice(1), ...way.args, ...(way.last?.(order.question, order.brief) || [])], { cwd: order.dir, env, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    c.on('error', e => { err = e.message; end(1); }); c.stdin.on('error', () => {}); c.stdin.end(text || '');
    c.stdout.setEncoding('utf8').on('data', d => { rest += d; const l = rest.split('\n'); rest = l.pop(); l.forEach(take); }); c.stderr.setEncoding('utf8').on('data', d => { err = (err + d).slice(-4000); });
    c.on('close', code => { if (rest) take(rest); end(code); });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let s = ''; for await (const d of process.stdin.setEncoding('utf8')) s += d; const order = JSON.parse(s.replace(/^\ufeff/, ''));
  await Promise.all(order.who.map(w => askOne(w, order, m => process.stdout.write(JSON.stringify(m) + '\n'))));
}
