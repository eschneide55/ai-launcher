// The orb: the thin skin of a sphere, pushed about on the sphere; where it folds, its light piles up. The icon (logo/make-ai-launcher.py) is one
// moment of the same skin. WebGL2, two steps: the skin is added up as a mesh, each spot as bright as the skin is dense there; then the rim, and light to colour.
//   const o = new Orb(canvas, { fps: 30 });  o.mood = 'rest' | 'hear' | 'think' | 'speak';  o.level = 0..1 (how loud);  o.run(true|false);  o.pose(seconds)
'use strict';

class Orb {
  static SKIN = [[.4046, 2.5835, 2.0015], [.5523, 2.4309, 2.456], [.4401, 1.7846, .6717], [.0835, 4.6034, 1.6149], [.0629, 4.4847, 5.1108]];
  static VERT = `#version 300 es
  layout(location=0) in vec3 a; uniform float uT, uPush, uR, uTurn; uniform vec3 uK[5]; out vec3 v;
  vec3 push(vec3 p, bool back, float t){ vec3 o = vec3(0.); for (int i = 0; i < 5; i++) { vec3 k = uK[back ? 4 - i : i]; float a = k.x, f = k.y, s = k.z;
    o += a * vec3(sin(f * p.y + s + t) * cos(f * .7 * p.z - s), sin(f * p.z + s * 1.7) * cos(f * .8 * p.x + s + t * .6), sin(f * p.x + s * 2.3 - t) * cos(f * .6 * p.y - s)); } return o; }
  void main(){ v = a; vec3 q = a + uPush * push(a, false, uT); q += .55 * uPush * push(q, true, uT * 1.3 + 1.); q = normalize(q); float c = cos(uTurn), s = sin(uTurn);
    gl_Position = vec4(mat2(c, s, -s, c) * q.xy * uR, q.z * .5, 1.); }`;
  static SKINF = `#version 300 es
  precision highp float; in vec3 v; uniform vec3 uK[5]; uniform float uN; out vec4 o;
  void main(){ float d = min(length(cross(dFdx(v), dFdy(v))) * uN * uN / 12.566, 46.);
    float g = .05 + 1.5 * smoothstep(.25, .95, sin(2.1 * v.x + uK[0].z) * cos(1.7 * v.y - uK[1].z) + .5 * sin(2.6 * v.z + uK[2].z));
    float t = .5 + .5 * sin(1.6 * v.y + 1.9 * v.z + uK[1].z), s = .5 + .5 * sin(2.3 * v.x - 1.4 * v.y + uK[2].z);
    o = vec4(vec3(.06 + 1.12 * t + .45 * s * t, .07 + .22 * (1. - t) * s + .05 * t, 1.45 - .55 * t - .55 * s * t) * g * d, 1.); }`;
  static FULL = `#version 300 es
  void main(){ gl_Position = vec4(vec2((gl_VertexID << 1) & 2, gl_VertexID & 2) * 2. - 1., 0., 1.); }`;
  static TONE = `#version 300 es
  precision highp float; uniform sampler2D uL; uniform int uS; uniform float uN, uR, uGain, uRim, uT, uScale; out vec4 o;
  void main(){ vec2 p = gl_FragCoord.xy / uN * 2. - 1.; float d = length(p), a = atan(p.y, p.x), w = max(.0085, 1.5 / uN);
    float line = exp(-pow((d - uR) / w, 2.)), halo = exp(-abs(d - uR) / .05) * .30 + exp(-abs(d - uR) / .15) * .13, a1 = .5 + .5 * cos(a - 2.2 - uT * .3), a2 = .5 + .5 * cos(a + .7 - uT * .3);
    vec3 edge = vec3(.30 + .95 * a2 + .45 * (1. - a1) * (1. - a2), .16 + .42 * a1 * a2 + .10 * a1, 1.15 - .55 * (1. - a1) * (1. - a2)); float pw = (.55 + .75 * (.5 + .5 * sin(2. * a + .6 + uT * .4)) * (.6 + .4 * sin(5. * a + 1.))) * uRim;
    float inside = smoothstep(uR + .012, uR - .01, d); vec3 l = vec3(0.); for (int y = 0; y < uS; y++) for (int x = 0; x < uS; x++) l += min(texelFetch(uL, ivec2(gl_FragCoord.xy) * uS + ivec2(x, y), 0).rgb, 14.); l = l / float(uS * uS) * uScale * inside * uGain + edge * (line * 1.9 + halo) * pw + vec3(.22, .04, .34) * exp(-pow(d / .62, 2.)) * .10 * inside;
    vec3 m = 1. - exp(-1.25 * pow(max(l, 0.), vec3(.86))); float white = 1. - exp(-.35 * max(max(l.r, max(l.g, l.b)) - 1.6, 0.)); m += white * (1. - m) * .8;
    float al = clamp(inside * .92 + max(m.r, max(m.g, m.b)) * 1.15 * exp(-max(d - uR, 0.) / .09) * smoothstep(1., .93, d), 0., 1.); o = vec4(min(m, vec3(al)), al); }`;

  constructor(canvas, { fps = 60 } = {}) {
    this.c = canvas; this.mood = 'rest'; this.level = 0; this.t = 0; this.turn = 0; this.lv = 0; this.speed = 1; this.on = false; this.last = 0; this.pace(fps); this.setup();
    canvas.addEventListener('webglcontextlost', e => { e.preventDefault(); this.g = null; }); canvas.addEventListener('webglcontextrestored', () => { this.setup(); this.draw(); if (this.on) this.tick(); });   // the graphics driver started anew
  }
  pace(fps) { this.rest = 1000 / fps - 3; }                                 // at rest; when it does something it always has every frame
  setup() {
    const canvas = this.c, g = this.g = canvas.getContext('webgl2', { premultipliedAlpha: true, antialias: false, powerPreference: 'low-power' }); this.n = 0; if (!g) return;
    this.fine = !!g.getExtension('EXT_color_buffer_float') || !!g.getExtension('EXT_color_buffer_half_float');
    const make = (v, f) => { const p = g.createProgram(); for (const [k, s] of [[g.VERTEX_SHADER, v], [g.FRAGMENT_SHADER, f]]) { const x = g.createShader(k); g.shaderSource(x, s); g.compileShader(x); g.attachShader(p, x); } g.linkProgram(p); return { p, u: null }; };
    this.skin = make(Orb.VERT, Orb.SKINF); this.tone = make(Orb.FULL, Orb.TONE);
    const A = 190, B = 130, v = [], x = []; for (let j = 0; j <= B; j++) for (let i = 0; i <= A; i++) { const p = Math.PI * j / B, q = 2 * Math.PI * i / A; v.push(Math.sin(p) * Math.cos(q), Math.cos(p), Math.sin(p) * Math.sin(q)); if (i < A && j < B) { const k = j * (A + 1) + i; x.push(k, k + 1, k + A + 1, k + 1, k + A + 2, k + A + 1); } }
    this.count = x.length; this.va = g.createVertexArray(); g.bindVertexArray(this.va); g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer()); g.bufferData(g.ARRAY_BUFFER, new Float32Array(v), g.STATIC_DRAW); g.enableVertexAttribArray(0); g.vertexAttribPointer(0, 3, g.FLOAT, false, 0, 0); g.bindBuffer(g.ELEMENT_ARRAY_BUFFER, g.createBuffer()); g.bufferData(g.ELEMENT_ARRAY_BUFFER, new Uint32Array(x), g.STATIC_DRAW); g.bindVertexArray(null);
    this.none = g.createVertexArray(); this.tex = g.createTexture(); this.fb = g.createFramebuffer();
  }
  // The graphics driver compiles beside us; asking for the result before it is there would hold up the whole page.
  ready() {
    const g = this.g; if (this.skin.u && this.tone.u) return true; const beside = g.getExtension('KHR_parallel_shader_compile');
    for (const x of [this.skin, this.tone]) {
      if (x.u) continue; if (beside && !g.getProgramParameter(x.p, beside.COMPLETION_STATUS_KHR)) return false;
      if (!g.getProgramParameter(x.p, g.LINK_STATUS)) { console.error(g.getProgramInfoLog(x.p)); this.g = null; return false; }
      x.u = {}; for (let i = 0; i < g.getProgramParameter(x.p, g.ACTIVE_UNIFORMS); i++) { const n = g.getActiveUniform(x.p, i).name; x.u[n.replace('[0]', '')] = g.getUniformLocation(x.p, n); }
    }
    return true;
  }
  size() {
    const g = this.g, n = Math.max(24, Math.round(this.c.clientWidth * devicePixelRatio)); if (n === this.n) return; this.n = this.c.width = this.c.height = n; const m = this.m = n * (this.s = n < 420 ? 3 : 2);   // drawn finer than shown: the folds are thinner than a pixel
    g.bindTexture(g.TEXTURE_2D, this.tex); g.texImage2D(g.TEXTURE_2D, 0, this.fine ? g.RGBA16F : g.RGBA8, m, m, 0, g.RGBA, this.fine ? g.HALF_FLOAT : g.UNSIGNED_BYTE, null); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.NEAREST); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.NEAREST);
    g.bindFramebuffer(g.FRAMEBUFFER, this.fb); g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, this.tex, 0);
  }
  draw() {
    const g = this.g; if (!g || !this.c.clientWidth) return; if (!this.ready()) { if (!this.on && this.g) { clearTimeout(this.wait); this.wait = setTimeout(() => this.draw(), 30); } return; } this.size(); const n = this.n, k = Orb.SKIN.flat(), R = .86, l = this.lv, s = this.skin.u, t = this.tone.u;
    g.viewport(0, 0, this.m, this.m); g.disable(g.DEPTH_TEST); g.enable(g.BLEND); g.blendFunc(g.ONE, g.ONE); g.bindFramebuffer(g.FRAMEBUFFER, this.fb); g.clearColor(0, 0, 0, 0); g.clear(g.COLOR_BUFFER_BIT);
    g.useProgram(this.skin.p); g.uniform3fv(s.uK, k); g.uniform1f(s.uT, this.t); g.uniform1f(s.uTurn, this.turn); g.uniform1f(s.uPush, 1 + .32 * l); g.uniform1f(s.uR, R * (1 + .02 * l)); g.uniform1f(s.uN, this.m * (this.fine ? 1 : .35)); g.bindVertexArray(this.va); g.drawElements(g.TRIANGLES, this.count, g.UNSIGNED_INT, 0);
    g.disable(g.BLEND); g.bindFramebuffer(g.FRAMEBUFFER, null); g.viewport(0, 0, n, n); g.useProgram(this.tone.p); g.uniform1i(t.uS, this.s); g.activeTexture(g.TEXTURE0); g.bindTexture(g.TEXTURE_2D, this.tex); g.uniform1i(t.uL, 0); g.uniform1f(t.uN, n); g.uniform1f(t.uR, R * (1 + .02 * l)); g.uniform1f(t.uT, this.turn); g.uniform1f(t.uScale, this.fine ? 1 : 8.2); g.uniform1f(t.uGain, (n < 180 ? 1.75 : 1.35) * (1 + .9 * l)); g.uniform1f(t.uRim, (n < 180 ? 1.3 : 1) * (1 + 1.1 * l)); g.bindVertexArray(this.none); g.drawArrays(g.TRIANGLES, 0, 3); g.bindVertexArray(null);
  }
  step(dt) {
    const m = this.mood, now = performance.now() / 1000, want = m === 'think' ? 5 : m === 'speak' ? 2.2 : m === 'hear' ? 1.6 : 1; this.speed += (want - this.speed) * Math.min(1, dt * 3);
    const l = m === 'speak' ? .22 + .4 * Math.abs(Math.sin(now * 7.1) * Math.sin(now * 3.3 + 1)) : m === 'think' ? .16 + .1 * Math.sin(now * 5) : m === 'hear' ? .12 + this.level * .9 : 0; this.lv += (l - this.lv) * Math.min(1, dt * 9);
    this.t += dt * .13 * this.speed; this.turn += dt * .05 * this.speed;
  }
  run(on) { if (on === this.on) return; this.on = on; this.last = 0; if (on) this.tick(); }
  tick() {
    if (!this.on || !this.g) return; const slow = this.mood === 'rest' && this.lv < .01;
    const next = () => requestAnimationFrame(t => { if (!this.on) return; if (this.last && t - this.last < (slow ? this.rest : 13)) return next(); this.step(Math.min(.1, this.last ? (t - this.last) / 1000 : .016)); this.last = t; this.draw(); this.tick(); }); next();
  }
  pose(t) { this.t = t; this.turn = 0; this.draw(); }
}
