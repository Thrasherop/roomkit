/* Room kit: two things Godot's web engine does that cost visitors time, and what can be done about them from outside.
 * Load this before Godot's own script.
 *
 * 1. Seconds of standstill. For every material Godot (4.7, Compatibility) first compiles a version with everything in it: light maps,
 *    omni, spot and area lights, and more. What it then draws with are other versions, each with "#define DISABLE_LIGHT_..." for what
 *    isn't there. The complete one would only be drawn with if a thing had all kinds of light on it at once, and it takes longest by
 *    far: 1.2 s each on a laptop, where the others take 0.05 s. A visitor's first walk through the mall stood still for 30 s in all.
 *    So the complete one is replaced by a shader that does nothing. The versions that are used pass unchanged.
 * 2. A wait in every frame. At its end the engine asks the graphics process whether the scissor test is on, and nothing goes on until
 *    the answer is there. The page knows it: it sees every time it is switched.
 *
 * tests/shaders.mjs fails if something is drawn with a shader that was left out, or if Godot changes how it names them. */
(() => {
  const P = WebGL2RenderingContext.prototype, { shaderSource, attachShader, useProgram, enable, disable, getParameter, getShaderParameter } = P, out = new WeakSet(), stats = window.roomkitShaders = { spared: 0, kept: 0, wrong: 0 };
  P.shaderSource = function (shader, s) {
    const n = s.indexOf('#define MAX_LIGHT_DATA_STRUCTS');
    if (n > 0 && s.startsWith('#version 300 es')) { if (/^#define DISABLE_LIGHT/m.test(s.slice(0, n))) stats.kept++; else { stats.spared++; out.add(shader); s = getShaderParameter.call(this, shader, 0x8B4F) === 0x8B31 ? '#version 300 es\nvoid main() { gl_Position = vec4(2.0); }' : '#version 300 es\nprecision lowp float;\nout vec4 c;\nvoid main() { c = vec4(0.0); }'; } }
    return shaderSource.call(this, shader, s);
  };
  P.attachShader = function (p, s) { if (out.has(s)) out.add(p); return attachShader.call(this, p, s); };
  P.useProgram = function (p) { this.roomkitLeftOut = p !== null && out.has(p); return useProgram.call(this, p); };
  for (const k of ['drawElements', 'drawElementsInstanced', 'drawArrays', 'drawArraysInstanced']) { const draw = P[k]; P[k] = function (a, b, c, d, e) { if (this.roomkitLeftOut) stats.wrong++; return draw.call(this, a, b, c, d, e); }; }
  const SCISSOR = 0x0C11, on = new WeakMap();
  P.enable = function (c) { if (c === SCISSOR) on.set(this, true); return enable.call(this, c); };
  P.disable = function (c) { if (c === SCISSOR) on.set(this, false); return disable.call(this, c); };
  P.getParameter = function (n) { return n === SCISSOR ? on.get(this) ?? false : getParameter.call(this, n); };      // off is how every context begins
})();
