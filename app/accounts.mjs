// Which accounts there are at Claude, Codex, Google (agy) and DeepSeek on this computer, their plans and how full each one is.
//   node accounts.mjs read [file]      asks all of them at once and writes the answer to the file (else prints it); 3 to 8 seconds
//   node accounts.mjs who <ai> <n>     a short mark of the account behind a sign-in, to notice that one was added twice
// Asked are only the programs of the providers themselves: cswap for Claude, codex app-server, agy; for DeepSeek its balance page.
// No question to a model, nothing is used up. No name, address or id leaves this file: the answer has numbers, plans and figures.
// Where the accounts lie: Accounts.ps1. For tests every program can be another one (AI_LAUNCHER_CSWAP, _CODEX, _AGY, _DEEPSEEK).
import fs from 'node:fs'; import path from 'node:path'; import os from 'node:os'; import crypto from 'node:crypto';
import { spawn } from 'node:child_process';

const E = process.env, HOME = E.USERPROFILE || os.homedir(), DIR = path.join(HOME, '.ai-launcher-accounts');
const there = f => { try { return fs.existsSync(f); } catch { return false; } }, first = (...f) => f.find(x => x && there(x)) || '';
const mark = t => (t ? crypto.createHash('sha256').update(String(t).toLowerCase()).digest('hex').slice(0, 12) : '');
const TOOL = {
  cswap: E.AI_LAUNCHER_CSWAP ?? first(path.join(HOME, '.local', 'bin', 'cswap.exe')),
  claude: E.AI_LAUNCHER_CLAUDE ?? first(path.join(HOME, '.local', 'bin', 'claude.exe')),
  codex: E.AI_LAUNCHER_CODEX ?? first(path.join(E.APPDATA || '', 'npm', 'node_modules', '@openai', 'codex', 'bin', 'codex.js')),
  agy: E.AI_LAUNCHER_AGY ?? first(path.join(E.LOCALAPPDATA || '', 'agy', 'bin', 'agy.exe')),
};
const plain = t => (/^[\w][\w .+-]{0,29}$/.test(String(t || '')) ? String(t) : '');            // a plan's name, and nothing else that might come there
const nice = t => { const s = plain(t).replace(/_/g, ' '); return s && s[0].toUpperCase() + s.slice(1); };
const unix = t => { const n = Date.parse(t || ''); return isNaN(n) ? 0 : Math.round(n / 1000); }, share = x => Math.round(Math.min(1, Math.max(0, x)) * 1000) / 1000;
const span = min => (min <= 360 ? '5 h' : min <= 1500 ? 'day' : min <= 11000 ? 'week' : 'month');

function start(tool, args, env = {}) {
  const js = /\.m?js$/.test(tool), e = { ...E, ...env }; for (const k in e) if (e[k] == null) delete e[k];
  return spawn(js ? process.execPath : tool, js ? [tool, ...args] : args, { env: e, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
}
const run = (tool, args, { env, seconds = 25 } = {}) => new Promise(ok => {
  const p = start(tool, args, env); let out = '', err = '', late = false;
  const t = setTimeout(() => { late = true; p.kill(); }, seconds * 1000);
  p.stdout.on('data', d => out += d); p.stderr.on('data', d => err += d); p.stdin.on('error', () => {}); p.stdin.end();
  p.on('error', () => { clearTimeout(t); ok({ code: -1, out, err, late }); }); p.on('close', code => { clearTimeout(t); ok({ code, out, err, late }); });
});

// The first account of Codex and Google is the computer's own sign-in, every further one a folder in which somebody has signed in ("listed").
function numbers(kind) {
  let n = []; try { n = fs.readdirSync(DIR).map(d => new RegExp(`^${kind}-(\\d{1,3})$`).exec(d)).filter(m => m && +m[1] > 1 && there(path.join(DIR, m[0], 'listed'))).map(m => +m[1]); } catch { }
  return [1, ...n.sort((a, b) => a - b)];
}
const codexEnv = n => ({ OPENAI_API_KEY: null, CODEX_HOME: n > 1 ? path.join(DIR, `codex-${n}`) : E.CODEX_HOME });
const agyEnv = n => ({ GEMINI_API_KEY: null, GOOGLE_API_KEY: null, DO_NOT_TRACK: '1', ...(n > 1 ? { SSH_CONNECTION: '127.0.0.1 1 127.0.0.1 22' } : {}) });
const agyArgs = n => (n > 1 ? [`--gemini_dir=${path.join(DIR, `google-${n}`)}`] : []);

// ---------- Claude ----------
async function claude() {
  if (!TOOL.cswap) {                                                         // without cswap: the one sign-in there is, without figures
    if (!TOOL.claude) return { several: false, here: 0, accounts: [] };
    const r = await run(TOOL.claude, ['auth', 'status', '--json']); let j = {}; try { j = JSON.parse(r.out); } catch { }
    if (r.late) return null;
    return { several: false, here: 1, accounts: [{ n: 1, plan: nice(j.subscriptionType), signedIn: j.loggedIn === true, limits: [], ends: 0, owner: mark(j.orgId) }] };
  }
  const r = await run(TOOL.cswap, ['list', '--json'], { env: { PYTHONUTF8: '1', CLAUDE_CONFIG_DIR: null }, seconds: 45 }); if (r.code !== 0) return null;
  const j = JSON.parse(r.out); if (j.schemaVersion !== 1) return null;
  return { several: true, here: j.activeAccountNumber || 0, accounts: (j.accounts || []).map(a => {
    const u = a.usage || a.lastGoodUsage || {}, w = (x, name) => x && x.pct != null && { name, used: share(x.pct / 100), resets: unix(x.resetsAt) };
    return { n: a.number, plan: plain(a.plan?.label), signedIn: !['relogin_required', 'no_credentials'].includes(a.usageStatus) && a.plan?.expired !== true, limits: [w(u.fiveHour, '5 h'), w(u.sevenDay, 'week')].filter(Boolean), old: !a.usage && !!a.lastGoodUsage, ends: unix(a.loginExpiresAt), owner: mark(a.organizationUuid) };
  }).sort((a, b) => a.n - b.n) };
}

// ---------- Codex: its own app server says who is signed in and how full the plan is ----------
const askCodex = (n, seconds = 14) => new Promise(ok => {
  const p = start(TOOL.codex, ['app-server'], codexEnv(n)), got = {}; let text = '', over = false;
  const end = () => { if (over) return; over = true; clearTimeout(t); p.kill(); ok(got); }, t = setTimeout(end, seconds * 1000);
  p.on('error', end); p.on('close', end); p.stdin.on('error', () => {}); p.stderr.resume();
  p.stdout.on('data', d => { text += d; const l = text.split('\n'); text = l.pop(); for (const x of l) { let m; try { m = JSON.parse(x); } catch { continue; } if (m.id === 2) got.who = m; if (m.id === 3) got.how = m; } if (got.who && got.how) end(); });
  for (const m of [{ id: 1, method: 'initialize', params: { clientInfo: { name: 'ai-launcher', title: 'AI Launcher', version: '1' } } }, { method: 'initialized' }, { id: 2, method: 'account/read', params: { refreshToken: false } }, { id: 3, method: 'account/rateLimits/read' }]) p.stdin.write(JSON.stringify(m) + '\n');
});
async function codex() {
  if (!TOOL.codex) return { several: false, here: 0, accounts: [] };
  const all = await Promise.all(numbers('codex').map(async n => {
    const { who, how } = await askCodex(n); if (!who) return { n, silent: true };
    const a = who.result?.account, l = how?.result?.rateLimits;
    return { n, plan: nice(a?.planType), signedIn: !!a, ends: 0, limits: [l?.primary, l?.secondary].filter(x => x && x.usedPercent != null).map(x => ({ name: span(x.windowDurationMins), used: share(x.usedPercent / 100), resets: x.resetsAt || 0 })) };
  }));
  return { several: true, here: 1, accounts: all };
}

// ---------- Google ----------
async function agy() {
  if (!TOOL.agy) return { several: false, here: 0, accounts: [] };
  const all = await Promise.all(numbers('google').map(async n => {
    const o = { env: agyEnv(n), seconds: 25 }, s = await run(TOOL.agy, [...agyArgs(n), 'login', '--status'], o); if (s.late) return { n, silent: true };
    const signedIn = s.code === 0 && !/not signed in/i.test(s.out + s.err), limits = [];
    if (signedIn) try {
      const g = JSON.parse((await run(TOOL.agy, [...agyArgs(n), 'usage', '--json'], o)).out).command.data.groups.find(x => /Gemini/.test(x.name));
      for (const b of g.buckets) if (b.remaining_fraction != null) limits.push({ name: b.window === '5h' ? '5 h' : b.window === 'weekly' ? 'week' : plain(b.window), used: share(1 - b.remaining_fraction), resets: unix(b.reset_time) });
    } catch { }
    return { n, plan: '', signedIn, ends: 0, limits: limits.sort((a, b) => (a.name === '5 h' ? -1 : 1)) };
  }));
  return { several: true, here: 1, accounts: all };
}

// ---------- DeepSeek: a key each, handed over by Accounts.ps1 in DEEPSEEK_KEYS as {"1":"..."}; what is left on it ----------
async function deepseek() {
  let keys = {}; try { keys = JSON.parse(E.DEEPSEEK_KEYS || '{}'); } catch { }
  const accounts = await Promise.all(Object.keys(keys).map(async n => {
    try {
      const r = await fetch(E.AI_LAUNCHER_DEEPSEEK || 'https://api.deepseek.com/user/balance', { headers: { Authorization: `Bearer ${keys[n]}` }, signal: AbortSignal.timeout(9000) });
      if (r.status === 401) return { n: +n, plan: 'Key', signedIn: false, ends: 0, limits: [] };
      const b = (await r.json()).balance_infos?.[0]; return { n: +n, plan: 'Key', signedIn: true, ends: 0, limits: [], left: b ? `${Number(b.total_balance).toFixed(2)} ${plain(b.currency)}` : '', empty: b ? Number(b.total_balance) <= 0 : false };
    } catch { return { n: +n, silent: true }; }
  }));
  return { several: true, here: 1, accounts };
}

const [, , what, a, b] = process.argv;
if (what === 'read') {
  let was = {}; if (a) try { was = JSON.parse(fs.readFileSync(a, 'utf8')); } catch { }
  const parts = { claude, codex, agy, deepseek }, got = { at: Math.round(Date.now() / 1000) };
  await Promise.all(Object.entries(parts).map(async ([k, f]) => {
    let r = null; try { r = await f(); } catch { }
    // no answer says nothing about an account: what was known of it stays, marked as old
    if (!r) r = was[k] ? { ...was[k], accounts: was[k].accounts.map(x => ({ ...x, old: true })) } : { several: k !== 'claude' || !!TOOL.cswap, here: 0, accounts: [] };
    r.accounts = r.accounts.map(x => (x.silent ? { plan: '', signedIn: true, ends: 0, limits: [], ...was[k]?.accounts?.find(y => y.n === x.n), n: x.n, old: true } : x)); got[k] = r;
  }));
  const text = JSON.stringify(got);
  if (a) { fs.mkdirSync(path.dirname(a), { recursive: true }); fs.writeFileSync(`${a}.${process.pid}`, text); fs.renameSync(`${a}.${process.pid}`, a); } else console.log(text);
} else if (what === 'who') {
  const n = +b || 1; let id = '';
  if (a === 'codex' && TOOL.codex) id = (await askCodex(n, 20)).how?.result?.accountId || '';
  if (a === 'agy' && TOOL.agy) id = /[^\s<(]+@[^\s>)]+/.exec((await run(TOOL.agy, [...agyArgs(n), 'login', '--status'], { env: agyEnv(n) })).out)?.[0] || '';
  console.log(mark(id));
} else if (what === 'trust') {
  // trust <dir> <account>: a folder the user trusts in Claude Code on the sign-in of the computer is trusted on a further account too, so that
  // a chat that changes the plan while nobody looks does not stop at that question. Only what the user has said yes to, only for this folder.
  const home = E.USERPROFILE || E.HOME, read = f => JSON.parse(fs.readFileSync(f, 'utf8')), norm = p => p.replace(/\\/g, '/').replace(/\/+$/, '').toLowerCase();
  const sessions = path.join(home, '.claude-swap-backup', 'sessions'), own = fs.existsSync(sessions) ? fs.readdirSync(sessions).find(d => d.startsWith(`${+b}-`)) : null, file = own && path.join(sessions, own, '.claude.json');
  let said = 'no profile yet'; if (file && fs.existsSync(file)) {
    const yes = Object.entries(read(path.join(home, '.claude.json')).projects || {}).filter(([, v]) => v.hasTrustDialogAccepted).map(([k]) => k), up = []; for (let d = path.resolve(a); ; d = path.dirname(d)) { up.push(norm(d)); if (d === path.dirname(d)) break; }
    const key = up.map(d => yes.find(k => norm(k) === d)).find(Boolean), theirs = read(file), has = key && Object.entries(theirs.projects || {}).some(([k, v]) => v.hasTrustDialogAccepted && up.includes(norm(k)));
    said = !key ? 'not trusted' : has ? 'already' : 'copied';
    if (said === 'copied') { theirs.projects = { ...theirs.projects, [key]: { ...theirs.projects?.[key], hasTrustDialogAccepted: true } }; fs.writeFileSync(`${file}.${process.pid}`, JSON.stringify(theirs, null, 2)); fs.renameSync(`${file}.${process.pid}`, file); }
  }
  console.log(said);
} else { console.error('read [file] | who <ai> <n> | trust <dir> <n>'); process.exitCode = 1; }
setTimeout(() => process.exit(), 300).unref();
