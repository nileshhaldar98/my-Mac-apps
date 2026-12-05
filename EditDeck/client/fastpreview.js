/* Edit Deck — instant previews (no rendering, no frame export).
   · LUTs: the .cube is parsed once and applied in JavaScript to a built-in sample
     frame (or a frame you grabbed once), with a draggable before/after split.
   · Effects, transitions, Deck FX, text animations: a looping CSS animation on two
     dummy clips (A → B). It's a quick approximation of the look, shown instantly. */
(function () {
  var ED = window.EditDeck;
  var req = window.require || (window.cep_node && window.cep_node.require);
  var fs = req ? req("fs") : null;
  var W = 480, H = 270;

  /* ---------- dummy clips, drawn once ---------- */
  var dummies = null;
  function paint(ctx, warm) {
    var g = ctx.createLinearGradient(0, 0, 0, H);
    if (warm) { g.addColorStop(0, "#ff9a5a"); g.addColorStop(.55, "#ffd2a1"); g.addColorStop(.56, "#3f6b3a"); g.addColorStop(1, "#1d331d"); }
    else { g.addColorStop(0, "#3a7bd5"); g.addColorStop(.55, "#a9d1f7"); g.addColorStop(.56, "#c9a36b"); g.addColorStop(1, "#6e5132"); }
    ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
    ctx.fillStyle = warm ? "#ffe9b0" : "#fffbe6";
    ctx.beginPath(); ctx.arc(warm ? 360 : 110, 70, 34, 0, 7); ctx.fill();
    ctx.fillStyle = warm ? "#26402a" : "#4d3a22";
    ctx.beginPath(); ctx.moveTo(0, 170); ctx.quadraticCurveTo(140, 110, 260, 160); ctx.quadraticCurveTo(380, 200, 480, 140); ctx.lineTo(480, 270); ctx.lineTo(0, 270); ctx.fill();
    /* a face-ish skin patch + grey ramp: the parts people judge a grade by */
    ctx.fillStyle = "#e0ac8a"; ctx.beginPath(); ctx.ellipse(warm ? 150 : 330, 150, 34, 44, 0, 0, 7); ctx.fill();
    ctx.fillStyle = "#3b2a22"; ctx.beginPath(); ctx.ellipse(warm ? 150 : 330, 116, 36, 18, 0, 3.1, 6.3); ctx.fill();
    for (var i = 0; i < 12; i++) { var v = Math.round(i * 255 / 11); ctx.fillStyle = "rgb(" + v + "," + v + "," + v + ")"; ctx.fillRect(i * 40, 252, 40, 18); }
    ctx.fillStyle = "rgba(255,255,255,.85)"; ctx.font = "700 22px -apple-system, Helvetica";
    ctx.fillText(warm ? "B" : "A", 14, 32);
  }
  function getDummies() {
    if (dummies) { return dummies; }
    dummies = [false, true].map(function (warm) {
      var c = document.createElement("canvas"); c.width = W; c.height = H;
      paint(c.getContext("2d"), warm);
      return c.toDataURL("image/jpeg", 0.9);
    });
    return dummies;
  }

  /* ---------- LUTs ---------- */
  var lutCache = {};
  function parseCube(path) {
    if (lutCache[path]) { return lutCache[path]; }
    var txt = fs.readFileSync(path, "utf8").split(/\r?\n/), size = 0, dmin = [0, 0, 0], dmax = [1, 1, 1], data = [], n = 0;
    for (var i = 0; i < txt.length; i++) {
      var l = txt[i].trim();
      if (!l || l.charAt(0) === "#") { continue; }
      if (/^LUT_3D_SIZE/i.test(l)) { size = parseInt(l.split(/\s+/)[1], 10); data = new Float32Array(size * size * size * 3); continue; }
      if (/^DOMAIN_MIN/i.test(l)) { dmin = l.split(/\s+/).slice(1).map(Number); continue; }
      if (/^DOMAIN_MAX/i.test(l)) { dmax = l.split(/\s+/).slice(1).map(Number); continue; }
      if (/^[A-Za-z]/.test(l)) { continue; }
      if (!size) { continue; }
      var p = l.split(/\s+/);
      data[n++] = +p[0]; data[n++] = +p[1]; data[n++] = +p[2];
    }
    if (!size || n < size * size * size * 3) { throw new Error("Not a 3D .cube LUT"); }
    var o = { size: size, data: data, min: dmin, max: dmax };
    lutCache[path] = o;
    return o;
  }
  /* trilinear lookup on an ImageData, in place. ~10 ms for 480×270 */
  function applyLut(img, L) {
    var d = img.data, s = L.size, t = L.data, m = s - 1, s2 = s * s;
    var sx = m / 255 / (L.max[0] - L.min[0]), sy = m / 255 / (L.max[1] - L.min[1]), sz = m / 255 / (L.max[2] - L.min[2]);
    var ox = L.min[0] * 255, oy = L.min[1] * 255, oz = L.min[2] * 255;
    for (var i = 0; i < d.length; i += 4) {
      var r = Math.min(m, Math.max(0, (d[i] - ox) * sx)), g = Math.min(m, Math.max(0, (d[i + 1] - oy) * sy)), b = Math.min(m, Math.max(0, (d[i + 2] - oz) * sz));
      var r0 = r | 0, g0 = g | 0, b0 = b | 0, r1 = r0 < m ? r0 + 1 : m, g1 = g0 < m ? g0 + 1 : m, b1 = b0 < m ? b0 + 1 : m;
      var fr = r - r0, fg = g - g0, fb = b - b0;
      for (var c = 0; c < 3; c++) {
        /* .cube order: red changes fastest */
        var c000 = t[(r0 + g0 * s + b0 * s2) * 3 + c], c100 = t[(r1 + g0 * s + b0 * s2) * 3 + c];
        var c010 = t[(r0 + g1 * s + b0 * s2) * 3 + c], c110 = t[(r1 + g1 * s + b0 * s2) * 3 + c];
        var c001 = t[(r0 + g0 * s + b1 * s2) * 3 + c], c101 = t[(r1 + g0 * s + b1 * s2) * 3 + c];
        var c011 = t[(r0 + g1 * s + b1 * s2) * 3 + c], c111 = t[(r1 + g1 * s + b1 * s2) * 3 + c];
        var x0 = c000 + (c100 - c000) * fr, x1 = c010 + (c110 - c010) * fr, x2 = c001 + (c101 - c001) * fr, x3 = c011 + (c111 - c011) * fr;
        var y0 = x0 + (x1 - x0) * fg, y1 = x2 + (x3 - x2) * fg;
        d[i + c] = (y0 + (y1 - y0) * fb) * 255;
      }
    }
    return img;
  }

  /* the source frame: built-in sample, or one you grabbed once (kept until you grab again) */
  var srcImg = null, srcKey = "";
  function source(cb) {
    var custom = "";
    try { custom = localStorage.getItem("ed.lutFrame") || ""; } catch (e) {}
    if (custom && fs && !fs.existsSync(custom)) { custom = ""; }
    var key = custom || "dummy";
    if (srcImg && srcKey === key) { cb(srcImg); return; }
    var im = new Image();
    im.onload = function () { srcImg = im; srcKey = key; cb(im); };
    im.onerror = function () { try { localStorage.removeItem("ed.lutFrame"); } catch (e) {} srcImg = null; im.src = getDummies()[0]; };
    im.src = custom ? "file://" + encodeURI(custom) + "?" + Date.now() : getDummies()[0];
  }
  var baseData = null, baseKey = "";
  function lut(a, media, opts) {
    var t0 = performance.now();
    var L;
    try { L = parseCube(a.path); }
    catch (e) { if (opts && opts.fallback) { opts.fallback(); } else { media.innerHTML = '<span class="hint">Only .cube LUTs preview instantly.</span>'; } return; }
    source(function (im) {
      var w = W, h = Math.round(W * (im.naturalHeight || H) / (im.naturalWidth || W));
      var before = document.createElement("canvas"); before.width = w; before.height = h;
      var bx = before.getContext("2d"); bx.drawImage(im, 0, 0, w, h);
      if (baseKey !== srcKey + w + "x" + h) { baseData = bx.getImageData(0, 0, w, h); baseKey = srcKey + w + "x" + h; }
      var after = document.createElement("canvas"); after.width = w; after.height = h;
      var out = new ImageData(new Uint8ClampedArray(baseData.data), w, h);
      after.getContext("2d").putImageData(applyLut(out, L), 0, 0);
      var ms = Math.round(performance.now() - t0);
      media.innerHTML = '<div class="ba2"></div><div class="ba-l"><span>Before</span><span>After · ' + ms + ' ms</span></div>' +
        '<span class="hint">' + (opts && opts.note ? opts.note : "") +
        ' · <a class="lnk" data-grab>Use a frame from my sequence</a>' + (srcKey !== "dummy" ? ' · <a class="lnk" data-dummy>Use sample</a>' : "") + '</span>';
      var box = media.querySelector(".ba2");
      before.className = "ba-b"; after.className = "ba-a";
      box.appendChild(before); box.appendChild(after);
      var knob = document.createElement("i"); box.appendChild(knob);
      function split(x) {
        var r = box.getBoundingClientRect(), f = Math.max(0, Math.min(1, (x - r.left) / r.width));
        after.style.clipPath = "inset(0 0 0 " + (f * 100) + "%)"; knob.style.left = (f * 100) + "%";
      }
      after.style.clipPath = "inset(0 0 0 50%)"; knob.style.left = "50%";
      box.onmousemove = function (ev) { if (ev.buttons || box.dataset.hover) { split(ev.clientX); } };
      box.onmouseenter = function () { box.dataset.hover = "1"; };
      box.onmouseleave = function () { delete box.dataset.hover; after.style.clipPath = "inset(0 0 0 50%)"; knob.style.left = "50%"; };
      var g = media.querySelector("[data-grab]"), dm = media.querySelector("[data-dummy]");
      if (g) { g.onclick = function () { grab(function () { lut(a, media, opts); }); }; }
      if (dm) { dm.onclick = function () { try { localStorage.removeItem("ed.lutFrame"); } catch (e) {} srcImg = null; lut(a, media, opts); }; }
      if (opts && opts.after) { opts.after(); }
    });
  }
  function grab(done) {
    if (!req) { return; }
    var path = req("path"), os = req("os"), base = path.join(os.tmpdir(), "editdeck", "lutframe");
    try { fs.mkdirSync(path.dirname(base), { recursive: true }); } catch (e) {}
    ED.setStatus("Grabbing the frame at the playhead…");
    ED.run("grabFrame", base, function () {
      var tries = 0;
      (function wait() {
        if (fs.existsSync(base + ".png")) {
          try { localStorage.setItem("ed.lutFrame", base + ".png"); } catch (e) {}
          srcImg = null; ED.setStatus("LUT previews now use that frame", "ok"); done(); return;
        }
        if (++tries > 30) { ED.setStatus("Couldn't grab a frame. Open a sequence first.", "err"); return; }
        setTimeout(wait, 100);
      })();
    });
  }

  /* ---------- effects & transitions: CSS approximations ---------- */
  var STYLES = [
    [/whip|swish|pan in|pan out|parallax|push|slide/i, "whip"],
    [/spin|roll|rotate|twist/i, "spin"],
    [/crash|punch|zoom|dolly|vertigo|seamless|stretch|pop|bounce/i, "zoom"],
    [/glitch|rgb|chromatic|split|vhs|datamosh|digital|pixel/i, "glitch"],
    [/shake|earthquake|jitter|handheld|wiggle|float/i, "shake"],
    [/flash|strobe|burn|leak|flare|light|energy|plasma|neon|glow|sparkle/i, "flash"],
    [/blur|defocus|dream/i, "blur"],
    [/wipe|iris|clock|reveal|mask/i, "wipe"],
    [/dissolve|fade|cross|dip|flicker/i, "fade"],
    [/bw|black & white|mono|noir/i, "mono"],
    [/vintage|70s|sepia|kodak|warm|film|grain|bleach|technicolor|fuji|cool|infrared|night|day to night|color|look/i, "grade"],
    [/mirror|kaleido/i, "mirror"],
    [/sketch|cartoon|halftone|oil|watercolor|outline|chrome|holographic|glass|bulge|warp|wave|liquid/i, "stylize"]
  ];
  function styleFor(a) {
    var s = (a.path || "") + " " + a.name;
    for (var i = 0; i < STYLES.length; i++) { if (STYLES[i][0].test(s)) { return STYLES[i][1]; } }
    return "fade";
  }
  function gradeFilter(a) {
    var n = a.name.toLowerCase();
    if (/bleach/.test(n)) { return "saturate(.5) contrast(1.35)"; }
    if (/technicolor|pop/.test(n)) { return "saturate(1.6) contrast(1.2)"; }
    if (/kodak|warm|70s|vintage|sepia/.test(n)) { return "sepia(.35) saturate(1.1) contrast(1.05)"; }
    if (/fuji|cool/.test(n)) { return "hue-rotate(-10deg) saturate(.95) brightness(1.02)"; }
    if (/night/.test(n)) { return "brightness(.55) hue-rotate(180deg) saturate(.6)"; }
    if (/infrared/.test(n)) { return "hue-rotate(170deg) saturate(1.4)"; }
    if (/vision/.test(n)) { return "grayscale(1) sepia(1) hue-rotate(60deg) saturate(3) brightness(.9)"; }
    if (/stylize|sketch/.test(n)) { return "grayscale(1) contrast(2.2) brightness(1.2)"; }
    return "contrast(1.15) saturate(1.1)";
  }
  function fx(a, media, note) {
    var d = getDummies(), st = styleFor(a);
    var isTr = a.type === "tr" || a.type === "atr" || /transition/i.test(a.path || "");
    var isText = /text/i.test(a.path || "");
    var dir = /\bin\b|start of clip/i.test((a.path || "") + " " + a.name) ? "in" : (/\bout\b|end of clip/i.test((a.path || "") + " " + a.name) ? "out" : "");
    var cls = "fxp fx-" + st + (isTr ? " tr" : "") + (dir ? " d-" + dir : "");
    var filt = st === "grade" || st === "stylize" || st === "mono" ? ' style="--g:' + (st === "mono" ? "grayscale(1) contrast(1.1)" : gradeFilter(a)) + '"' : "";
    var html = '<div class="' + cls + '"' + filt + '>' +
      (isTr ? '<img class="b" src="' + d[1] + '">' : "") +
      '<img class="a" src="' + d[0] + '">' +
      (isText ? '<b class="txt">TITLE</b>' : "") + '<s class="fl"></s></div>' +
      '<span class="hint">' + (note || "") + ' Quick look on a sample clip · the real effect may differ.</span>';
    media.innerHTML = html;
    if (isText) { media.querySelector(".fxp").classList.add("text"); }
  }

  /* styles live here so the module is self-contained */
  var css = document.createElement("style");
  css.textContent = [
    ".ba2{position:relative;border-radius:6px;overflow:hidden;cursor:ew-resize;line-height:0}",
    ".ba2 canvas{width:100%;display:block}.ba2 .ba-a{position:absolute;inset:0;height:100%}",
    ".ba2 i{position:absolute;top:0;bottom:0;width:2px;margin-left:-1px;background:#fff;box-shadow:0 0 6px #000;pointer-events:none}",
    ".lnk{color:var(--a1);cursor:pointer}",
    ".fxp{position:relative;aspect-ratio:16/9;border-radius:6px;overflow:hidden;background:#000}",
    ".fxp img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}",
    ".fxp .fl{position:absolute;inset:0;pointer-events:none;opacity:0}",
    ".fxp .txt{position:absolute;left:0;right:0;top:40%;text-align:center;color:#fff;font:800 28px/1 -apple-system,Helvetica;letter-spacing:3px;text-shadow:0 2px 10px #000}",
    ".fxp:not(.tr):not(.text) .a{animation:var(--an) 1.8s ease-in-out infinite}",
    ".fxp.text .txt{animation:var(--an) 1.8s ease-in-out infinite}",
    ".fxp.tr .a{animation:var(--an) 2s ease-in-out infinite}",
    ".fx-zoom{--an:fxZoom}.fx-spin{--an:fxSpin}.fx-whip{--an:fxWhip}.fx-glitch{--an:fxGlitch}.fx-shake{--an:fxShake}",
    ".fx-flash{--an:fxFlashA}.fx-blur{--an:fxBlur}.fx-wipe{--an:fxWipe}.fx-fade{--an:fxFade}.fx-mirror{--an:fxMirror}",
    ".fx-grade .a,.fx-stylize .a,.fx-mono .a{animation:fxGrade 2.4s steps(1) infinite!important}",
    ".fx-flash .fl{background:radial-gradient(circle at 70% 30%,#fff7d0,#ff8a3c 45%,transparent 75%);mix-blend-mode:screen;animation:fxLeak 1.8s ease-in-out infinite}",
    ".fx-glitch .fl{background:repeating-linear-gradient(0deg,rgba(255,0,80,.25) 0 3px,transparent 3px 9px);animation:fxScan .35s steps(3) infinite}",
    "@keyframes fxGrade{0%{filter:none}50%{filter:var(--g)}}",
    "@keyframes fxZoom{0%,15%{transform:scale(1);filter:blur(0)}45%{transform:scale(1.6);filter:blur(3px)}70%,100%{transform:scale(1);filter:blur(0)}}",
    "@keyframes fxSpin{0%,15%{transform:rotate(0) scale(1)}50%{transform:rotate(200deg) scale(1.5);filter:blur(4px)}85%,100%{transform:rotate(360deg) scale(1);filter:blur(0)}}",
    "@keyframes fxWhip{0%,20%{transform:translateX(0);filter:blur(0)}45%{transform:translateX(-120%);filter:blur(8px)}46%{transform:translateX(120%)}75%,100%{transform:translateX(0);filter:blur(0)}}",
    "@keyframes fxGlitch{0%,100%{transform:none;filter:none}20%{transform:translate(-6px,2px) skewX(6deg);filter:hue-rotate(90deg) saturate(2)}40%{transform:translate(5px,-3px);filter:contrast(1.8)}60%{transform:translate(-3px,0) scaleY(1.04);filter:hue-rotate(-60deg)}80%{transform:none}}",
    "@keyframes fxShake{0%,100%{transform:scale(1.08) translate(0,0)}10%{transform:scale(1.08) translate(-8px,5px) rotate(-1deg)}20%{transform:scale(1.08) translate(7px,-6px)}30%{transform:scale(1.08) translate(-5px,-4px) rotate(1deg)}40%{transform:scale(1.08) translate(6px,4px)}50%{transform:scale(1.08) translate(-3px,2px)}60%{transform:scale(1.08) translate(0,0)}}",
    "@keyframes fxFlashA{0%,30%,100%{filter:none}45%{filter:brightness(2.4) saturate(1.4)}}",
    "@keyframes fxLeak{0%,25%,100%{opacity:0}50%{opacity:.95}}",
    "@keyframes fxScan{0%{transform:translateY(0);opacity:.8}100%{transform:translateY(12px);opacity:.3}}",
    "@keyframes fxBlur{0%,15%,100%{filter:blur(0)}50%{filter:blur(10px)}}",
    "@keyframes fxWipe{0%,15%{clip-path:inset(0 0 0 0)}55%,75%{clip-path:inset(0 0 0 100%)}100%{clip-path:inset(0 0 0 0)}}",
    "@keyframes fxFade{0%,15%{opacity:1}50%,65%{opacity:0}100%{opacity:1}}",
    "@keyframes fxMirror{0%,30%{transform:none}50%,80%{transform:scaleX(-1)}}",
    ".fxp.tr.fx-zoom .a{animation-name:trZoom}.fxp.tr.fx-spin .a{animation-name:trSpin}.fxp.tr.fx-whip .a{animation-name:trWhip}",
    "@keyframes trZoom{0%,20%{transform:scale(1);opacity:1}48%{transform:scale(2.2);filter:blur(6px);opacity:1}50%,100%{opacity:0}}",
    "@keyframes trSpin{0%,20%{transform:none;opacity:1}48%{transform:rotate(180deg) scale(1.8);filter:blur(6px);opacity:1}50%,100%{opacity:0}}",
    "@keyframes trWhip{0%,20%{transform:none;opacity:1}48%{transform:translateX(-110%);filter:blur(10px);opacity:1}50%,100%{opacity:0}}",
    ".fxp.tr.fx-fade .a,.fxp.tr.fx-flash .a,.fxp.tr.fx-blur .a,.fxp.tr.fx-glitch .a,.fxp.tr.fx-shake .a,.fxp.tr.fx-grade .a,.fxp.tr.fx-stylize .a,.fxp.tr.fx-mirror .a,.fxp.tr.fx-mono .a{animation:fxFade 2s ease-in-out infinite!important}",
    ".fxp.tr.fx-wipe .a{animation:fxWipe 2s ease-in-out infinite!important}",
    ".fxp.text .a{animation:none!important;filter:brightness(.7)}",
    ".fxp.text.fx-fade .txt{animation-name:fxFade}.fxp.text.fx-zoom .txt{animation-name:txPop}.fxp.text.fx-whip .txt{animation-name:txSlide}",
    "@keyframes txPop{0%,10%{transform:scale(0);opacity:0}30%{transform:scale(1.25);opacity:1}40%,85%{transform:scale(1)}100%{transform:scale(1);opacity:0}}",
    "@keyframes txSlide{0%,10%{transform:translateX(-120%);opacity:0}35%,80%{transform:none;opacity:1}100%{opacity:0}}"
  ].join("\n");
  document.head.appendChild(css);

  ED.fastPreview = { lut: lut, fx: fx, dummies: getDummies };
})();
