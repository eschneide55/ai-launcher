// Auto: the orb listens or takes a line of text, says what it will do, lets two seconds pass in which the user can stop it, and does it.
// The deciding is done outside (Auto.ps1, auto.mjs); here are the orb, the microphone and the pause.
'use strict';

const Auto = (() => {
  // There is one orb. It comes over from its button and goes back when this is closed: making a second one holds up the page for a fifth of a second.
  const fetch = () => { clearTimeout(orb.back); orb.pace(60); orb.c.title = 'Click to close'; orb.c.onclick = close; return orb; };
  const back = () => { orb.pace(30); orb.c.title = ''; orb.c.onclick = null; orb.mood = 'rest'; orb.level = orb.lv = 0; $('auto').querySelector('i').append(orb.c); orbs(); orb.draw(); };
  let me = null;                                                          // what is open: { orb, words, plan, foot, input, mic, timer, state }
  const IDEAS = ['\u201cGo on with the last chat in \u2026\u201d', '\u201cAsk Claude and Codex what they think of \u2026\u201d', '\u201cWhat is still open in \u2026?\u201d'];
  const say = (text, dim) => { me.words.textContent = text; me.words.classList.toggle('dim', !!dim); };
  const mood = m => { if (me) { me.orb.mood = m; if (m !== 'hear') me.orb.level = 0; if (still()) me.orb.pose(m === 'rest' ? 1 : 2.4); } };
  const count = () => { clearTimeout(me?.timer); };
  const what = a => { const w = tellModel(a.ai, a.model); return a.do === 'new' ? [`New session in ${a.where}, ${w}${a.skills?.length ? `, with ${a.skills.join(', ')}` : ''}`, a.text] : a.do === 'resume' ? [`Go on with \u201c${a.title}\u201d, ${w}`, a.text] : a.do === 'ask' ? [`Ask ${a.who.map(x => tellModel(x.ai, x.model)).join(', ')} in ${a.where}`, a.text] : a.do === 'tab' ? [`Go to \u201c${a.title || AI[a.ai]?.[0]}\u201d`, ''] : a.do === 'show' ? [`Show ${a.where}`, ''] : [`Show ${{ plans: 'your plans', usage: 'the usage', chats: 'the chats', knowledge: 'the knowledge web' }[a.what] || a.what}`, '']; };
  const close = () => { if (!me) return; me.acts = null; hide(); };
  function rest() { count(); me.plan.replaceChildren(); me.foot.replaceChildren(h('button.glass', { title: 'Also: Esc, or a click beside it', onclick: close }, 'Close', h('kbd', {}, 'Esc'))); mood('rest'); }
  function go(text) { text = text.trim(); if (!text) return; Mic.cancel(); rest(); me.input.value = ''; me.asked = text; say(text, true); mood('think'); me.state = 'thinking'; send('auto', { text }); }
  function listen() {
    if (!S.options?.hears) { me.input.focus(); return toast('Speech is not set up on this computer. Type instead.'); }
    send('autoStop'); rest(); say('I am listening\u2026', true); mood('hear'); me.mic.classList.add('on'); send('ears'); const now = me;
    Mic.start({ level: v => { if (me === now) { now.orb.level = v; } }, fail: why => { if (me === now) { now.mic.classList.remove('on'); mood('rest'); say(why); } },
      done: wav => { if (me !== now) return; now.mic.classList.remove('on'); if (!wav) { mood('rest'); say('I heard nothing. Click the microphone and try again, or type.', true); return; } mood('think'); say('One moment\u2026', true); send('speech', { wav }); } });
  }
  function run() { count(); const last = me.acts; me.ran = !!last; hide(); if (last) send('autoGo'); }
  function open(ear = false) {
    if (me) { if (ear) listen(); return; } if (sheet && !sheet.accounts && sheet.esc) return;           // a question of the launcher waits: not over it
    const o = fetch(), c = o.c, input = h('input', { type: 'text', placeholder: 'Say or type what you want', spellcheck: 'false', 'aria-label': 'What you want' }), mic = h('button.mic', { title: 'Speak', hidden: !S.options?.hears, onclick: () => Mic.on ? Mic.stop() : listen() }, icon('M12 4a2.6 2.6 0 0 1 2.6 2.6v4.8a2.6 2.6 0 0 1-5.2 0V6.6A2.6 2.6 0 0 1 12 4zM6.5 11a5.5 5.5 0 0 0 11 0M12 16.5V20'));
    const x = { words: h('p.words', { 'aria-live': 'polite' }), plan: h('div.plan'), foot: h('div.row'), input, mic, state: '' };
    const card = h('div.auto', {}, c, x.words, x.plan, h('div.line', {}, h('label.find', {}, input, mic)), x.foot);
    show(card, { esc: () => { if (me.acts) { count(); send('autoStop'); me.acts = null; rest(); say('Stopped. What else?', true); me.input.focus(); } else hide(); }, enter: () => { if (input.value.trim()) go(input.value); else if (me.acts) run(); }, focus: input });
    sheet.outside = close; me = x; me.orb = o; o.mood = 'rest'; o.level = 0; if (still()) o.pose(1); else { o.lv = .5; o.draw(); } rest();
    sheet.gone = () => { count(); Mic.cancel(); const ran = me.ran; me = null; o.back = setTimeout(back, 400); if (!ran) send('autoStop'); };
    say(`Tell me what to do. ${IDEAS[Math.floor(Math.random() * IDEAS.length)]}`, true); if (ear) listen();
  }
  function got(m) {
    if (!me) return;
    if (m.type === 'heard') { if (m.text) go(m.text); else { mood('rest'); say(m.problem || 'I heard no words.', true); } return; }
    if (m.type === 'speaking') { if (m.seconds) { mood('speak'); clearTimeout(me.quiet); const now = me; me.quiet = setTimeout(() => { if (me === now && me.orb.mood === 'speak') mood('rest'); }, m.seconds * 1000); } else if (me.orb.mood === 'speak') mood('rest'); return; }
    rest(); me.state = ''; say(m.say || 'Done.'); const acts = m.actions || []; me.acts = acts.length ? acts : null; me.input.focus();
    if (!acts.length) return; me.plan.replaceChildren(...acts.map(a => { const [t, s] = what(a); return h('div', {}, h('i.dot', { '--a': AI[a.ai || a.who?.[0]?.ai]?.[1] || '#b795ff' }), h('b', {}, t), s && h('small', { title: s }, s)); }));
    const quick = acts.every(a => ['show', 'open', 'tab'].includes(a.do)), ms = quick ? 900 : Math.max(2600, Math.min(6000, 1400 + 38 * (m.say || '').length));
    me.foot.replaceChildren(act('glass', 'Stop', () => sheet.esc()), act('glass', 'Change it', () => { count(); send('autoStop'); me.acts = null; const t = me.asked; rest(); say('Say it another way.', true); me.input.value = t; me.input.focus(); me.input.select(); }), h('button.prime.count', { '--for': ms + 'ms', onclick: run }, 'Do it'));
    const now = me; me.timer = setTimeout(() => { if (me === now && now.acts === acts) { if (now.input.value.trim()) { now.foot.querySelector('.count')?.classList.remove('count'); return; } run(); } }, ms);
  }
  return { open, got, hold: count };
})();
