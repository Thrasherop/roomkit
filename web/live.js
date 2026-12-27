/* Room kit: shows a running game on a 3D screen (only light games that ask for it, silently, while you stand near).
 * Godot has no call for "use this canvas as a texture". The room makes a 637x359 texture; we spot that one as it is
 * created, then copy the game's canvas straight into it on the graphics card. Load this before Godot's own script. */
(() => {
  const W = 637, H = 359; let tex = null, gl = null;
  for (const fn of ['texImage2D', 'texStorage2D']) { const real = WebGL2RenderingContext.prototype[fn];
    WebGL2RenderingContext.prototype[fn] = function (...a) { const w = a[3], h = a[4]; real.apply(this, a); if (w === W && h === H && !tex) { gl = this; tex = this.getParameter(this.TEXTURE_BINDING_2D); } }; }
  window.RoomLive = () => { let f = null; const stop = () => { f?.remove(); f = null; };
    return { stop, show(s) { stop(); if (!s) return; f = document.createElement('iframe'); f.src = s.url + (s.url.includes('?') ? '&' : '?') + 'live=1&attract=1'; f.tabIndex = -1; f.ariaHidden = 'true'; f.style.cssText = 'position:absolute;left:0;top:0;width:960px;height:600px;border:0;z-index:-1;pointer-events:none'; document.body.append(f); },
      upload(c) { if (!tex) return; const was = gl.getParameter(gl.TEXTURE_BINDING_2D), flip = gl.getParameter(gl.UNPACK_FLIP_Y_WEBGL), pbo = gl.getParameter(gl.PIXEL_UNPACK_BUFFER_BINDING);
        gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER, null); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false); gl.bindTexture(gl.TEXTURE_2D, tex); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, c);
        gl.bindTexture(gl.TEXTURE_2D, was); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, flip); gl.bindBuffer(gl.PIXEL_UNPACK_BUFFER, pbo); } }; };
})();
