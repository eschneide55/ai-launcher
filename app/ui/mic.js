// The microphone for Auto: records until the user has finished speaking and gives a WAV (16 kHz, mono) as Base64. Nothing leaves this page but that.
//   Mic.start({ level(0..1), done(base64 | ''), fail(why) })   Mic.stop()  ends it now and gives what there is   Mic.cancel()
'use strict';

const Mic = (() => {
  let now = null;
  const wav = parts => { const n = parts.reduce((a, p) => a + p.length, 0), v = new DataView(new ArrayBuffer(44 + n * 2)), t = (o, s) => [...s].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0))); t(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); t(8, 'WAVEfmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, 16000, true); v.setUint32(28, 32000, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true); t(36, 'data'); v.setUint32(40, n * 2, true); let o = 44; for (const p of parts) for (const x of p) { v.setInt16(o, Math.max(-1, Math.min(1, x)) * 32767, true); o += 2; } const b = new Uint8Array(v.buffer); let s = ''; for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768)); return btoa(s); };
  function end(give) { const m = now; if (!m) return; now = null; m.stream?.getTracks().forEach(t => t.stop()); m.node && (m.node.onaudioprocess = null); m.audio?.close(); m.level(0); if (give) m.done(m.heard > 3 ? wav(m.parts) : ''); }
  return {
    get on() { return !!now; }, stop: () => end(true), cancel: () => end(false),
    async start({ level, done, fail }) {
      end(false); const m = now = { level, done, parts: [], heard: 0, quiet: 0, floor: .004, blocks: 0 };
      try { m.stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true } }); } catch (e) { if (now === m) now = null; return fail(e.name === 'NotFoundError' ? 'No microphone was found.' : 'Windows does not let the launcher use the microphone (Settings, Privacy, Microphone).'); }
      if (now !== m) { m.stream.getTracks().forEach(t => t.stop()); return; }
      m.audio = new AudioContext({ sampleRate: 16000 }); const from = m.audio.createMediaStreamSource(m.stream), n = m.node = m.audio.createScriptProcessor(1024, 1, 1); from.connect(n); n.connect(m.audio.destination);
      n.onaudioprocess = e => {   // 64 ms each
        const d = e.inputBuffer.getChannelData(0).slice(); let s = 0; for (const x of d) s += x * x; const r = Math.sqrt(s / d.length); m.blocks++; m.floor = Math.min(r, m.floor * 1.02 + .00002); const loud = r > Math.max(.009, m.floor * 3.2);
        if (loud) { m.heard++; m.quiet = 0; } else m.quiet++; m.parts.push(d); if (!m.heard && m.parts.length > 8) m.parts.shift(); level(Math.min(1, r * 9));
        if ((m.heard > 3 && m.quiet > 20) || m.blocks > 940 || (!m.heard && m.blocks > 125)) end(true);   // 1.3 s of silence, a minute, or 8 s without a word
      };
    },
  };
})();
