/* Edit Deck — one-click speed ramps with curve presets and a custom curve editor.
   A curve is a list of points [x 0..1, v -1..1]:  v = 0 normal speed, +1 fast, −1 slow-mo.
   Speeds between are interpolated in log space, so 100% → 400% feels even. */
(function () {
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };

  var PRESETS = [
    ["Speed up", [[0, 0], [0.5, 1], [1, 0]]],
    ["Fast hold", [[0, 0], [0.2, 1], [0.8, 1], [1, 0]]],
    ["Ramp up", [[0, 0], [0.55, 0.15], [1, 1]]],
    ["Ramp down", [[0, 1], [0.45, 0.15], [1, 0]]],
    ["Slow-mo hit", [[0, 0], [0.5, -1], [1, 0]]],
    ["Fast · slow · fast", [[0, 1], [0.4, -1], [0.6, -1], [1, 1]]],
    ["Bullet time", [[0, 0], [0.15, -1], [0.85, -1], [1, 0]]],
    ["Slow into hit", [[0, 0], [0.6, -0.2], [1, -1]]],
    ["Burst out", [[0, -1], [0.4, -0.8], [1, 1]]],
    ["Whip spike", [[0, 0], [0.4, 0.05], [0.5, 1], [0.6, 0.05], [1, 0]]],
    ["Double pulse", [[0, 0], [0.25, 1], [0.5, 0], [0.75, 1], [1, 0]]],
    ["S-curve", [[0, -1], [0.5, 0], [1, 1]]],
    ["Heartbeat", [[0, 0], [0.2, 1], [0.32, -0.6], [0.46, 1], [0.6, 0], [1, 0]]],
    ["Drift", [[0, 0.5], [0.5, -0.5], [1, 0.5]]],
    ["Fast in", [[0, 1], [0.3, 1], [1, 0]]],
    ["Slow out", [[0, 0], [0.7, 0], [1, -1]]]
  ];
  var KEY = "ed.ramp.";
  function get(k, d) { try { var v = localStorage.getItem(KEY + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } }
  function put(k, v) { try { localStorage.setItem(KEY + k, JSON.stringify(v)); } catch (e) {} }
  var custom = get("custom", []);
  var curve = get("curve", PRESETS[0][1]).map(function (p) { return p.slice(); });
  var curName = get("name", PRESETS[0][0]);

  /* monotone cubic interpolation (no overshoot) */
  function evalCurve(pts, x) {
    if (x <= pts[0][0]) { return pts[0][1]; }
    var n = pts.length;
    if (x >= pts[n - 1][0]) { return pts[n - 1][1]; }
    var d = [], m = [], i;
    for (i = 0; i < n - 1; i++) { d.push((pts[i + 1][1] - pts[i][1]) / Math.max(1e-6, pts[i + 1][0] - pts[i][0])); }
    m[0] = d[0]; m[n - 1] = d[n - 2];
    for (i = 1; i < n - 1; i++) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2; }
    for (i = 0; i < n - 1; i++) {
      if (d[i] === 0) { m[i] = m[i + 1] = 0; continue; }
      var a = m[i] / d[i], b = m[i + 1] / d[i], h = a * a + b * b;
      if (h > 9) { var t = 3 / Math.sqrt(h); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i]; }
    }
    for (i = 0; i < n - 1 && x > pts[i + 1][0]; i++) {}
    var x0 = pts[i][0], x1 = pts[i + 1][0], hh = x1 - x0, s = (x - x0) / hh, s2 = s * s, s3 = s2 * s;
    return (2 * s3 - 3 * s2 + 1) * pts[i][1] + (s3 - 2 * s2 + s) * hh * m[i] + (-2 * s3 + 3 * s2) * pts[i + 1][1] + (s3 - s2) * hh * m[i + 1];
  }
  function speedOf(v) {
    var A = +$("rpNormal").value / 100, F = +$("rpFast").value / 100, S = +$("rpSlow").value / 100;
    v = Math.max(-1, Math.min(1, v));
    return v >= 0 ? A * Math.pow(F / A, v) : A * Math.pow(S / A, -v);
  }

  /* ---------- mini curve icons ---------- */
  function path(pts, w, h, pad) {
    var d = "";
    for (var i = 0; i <= 40; i++) {
      var x = i / 40, y = evalCurve(pts, x);
      d += (i ? "L" : "M") + (pad + x * (w - 2 * pad)).toFixed(1) + " " + (h / 2 - y * (h / 2 - pad)).toFixed(1);
    }
    return d;
  }
  function chips() {
    var all = PRESETS.concat(custom.map(function (c) { return [c[0], c[1], true]; }));
    $("rpChips").innerHTML = all.map(function (p, i) {
      return '<button class="rp-chip' + (p[0] === curName ? " on" : "") + '" data-i="' + i + '" title="' + p[0] + ' — click to apply">' +
        '<svg viewBox="0 0 60 26"><line x1="3" y1="13" x2="57" y2="13" class="mid"/><path d="' + path(p[1], 60, 26, 3) + '"/></svg>' +
        '<span>' + p[0] + (p[2] ? ' <i data-del="' + i + '" title="Delete">×</i>' : "") + '</span></button>';
    }).join("");
    return all;
  }

  /* ---------- curve editor ---------- */
  var cv, ctx, drag = -1;
  function W() { return cv.width; } function H() { return cv.height; }
  var PAD = 10;
  function toPx(p) { return [PAD + p[0] * (W() - 2 * PAD), H() / 2 - p[1] * (H() / 2 - PAD)]; }
  function fromPx(x, y) { return [Math.max(0, Math.min(1, (x - PAD) / (W() - 2 * PAD))), Math.max(-1, Math.min(1, (H() / 2 - y) / (H() / 2 - PAD)))]; }
  function draw() {
    var dpr = window.devicePixelRatio || 1, r = cv.getBoundingClientRect();
    if (cv.width !== Math.round(r.width * dpr)) { cv.width = Math.round(r.width * dpr); cv.height = Math.round(r.height * dpr); }
    var w = W(), h = H();
    ctx.clearRect(0, 0, w, h);
    ctx.lineWidth = 1 * dpr;
    ctx.strokeStyle = "rgba(255,255,255,.08)";
    for (var g = 1; g < 4; g++) { ctx.beginPath(); ctx.moveTo(PAD + g * (w - 2 * PAD) / 4, PAD); ctx.lineTo(PAD + g * (w - 2 * PAD) / 4, h - PAD); ctx.stroke(); }
    ctx.strokeStyle = "rgba(255,255,255,.25)"; ctx.setLineDash([3 * dpr, 3 * dpr]);
    ctx.beginPath(); ctx.moveTo(PAD, h / 2); ctx.lineTo(w - PAD, h / 2); ctx.stroke(); ctx.setLineDash([]);
    ctx.fillStyle = "rgba(255,255,255,.35)"; ctx.font = (9 * dpr) + "px -apple-system,sans-serif";
    ctx.fillText($("rpFast").value + "%", PAD + 2, PAD + 9 * dpr); ctx.fillText($("rpNormal").value + "%", PAD + 2, h / 2 - 3 * dpr); ctx.fillText($("rpSlow").value + "%", PAD + 2, h - PAD - 2);
    /* filled area under the speed curve */
    ctx.fillStyle = "rgba(255,138,60,.14)"; ctx.beginPath(); ctx.moveTo(PAD, h / 2);
    for (var i = 0; i <= 80; i++) { var pf = toPx([i / 80, evalCurve(curve, i / 80)]); ctx.lineTo(pf[0], pf[1]); }
    ctx.lineTo(w - PAD, h / 2); ctx.closePath(); ctx.fill();
    var grad = ctx.createLinearGradient(0, 0, w, 0); grad.addColorStop(0, "#ff4d4d"); grad.addColorStop(1, "#ffb43c");
    ctx.strokeStyle = grad; ctx.lineWidth = 2.2 * dpr; ctx.beginPath();
    for (i = 0; i <= 80; i++) { var p = toPx([i / 80, evalCurve(curve, i / 80)]); if (i) { ctx.lineTo(p[0], p[1]); } else { ctx.moveTo(p[0], p[1]); } }
    ctx.stroke();
    curve.forEach(function (pt, j) {
      var q = toPx(pt); ctx.fillStyle = j === drag ? "#fff" : "#ffb43c";
      ctx.beginPath(); ctx.arc(q[0], q[1], 4.5 * dpr, 0, 7); ctx.fill();
    });
    var lo = 1e9, hi = 0;
    for (i = 0; i <= 64; i++) { var sp = speedOf(evalCurve(curve, i / 64)); lo = Math.min(lo, sp); hi = Math.max(hi, sp); }
    $("rpInfo").textContent = curName + " · Time Remapping · " + Math.round(lo * 100) + "% → " + Math.round(hi * 100) + "%";
  }
  function hit(ev) {
    var r = cv.getBoundingClientRect(), dpr = cv.width / r.width, x = (ev.clientX - r.left) * dpr, y = (ev.clientY - r.top) * dpr;
    for (var i = 0; i < curve.length; i++) { var q = toPx(curve[i]); if (Math.abs(q[0] - x) < 9 * dpr && Math.abs(q[1] - y) < 9 * dpr) { return { i: i, x: x, y: y }; } }
    return { i: -1, x: x, y: y };
  }
  function edited() { curName = "Custom"; put("curve", curve); put("name", curName); chips(); draw(); }

  function setCurve(name, pts) {
    curve = pts.map(function (p) { return p.slice(); }); curName = name;
    put("curve", curve); put("name", curName); chips(); draw();
  }
  function settings() {
    var pts = [];
    for (var i = 0; i <= 64; i++) { pts.push(Math.round(speedOf(evalCurve(curve, i / 64)) * 1000) / 1000); }
    return { curve: pts, name: curName, range: $("rpRange").value, window: +$("rpWindow").value,
      interp: +$("rpInterp").value, audio: $("rpAudio").value };
  }
  function apply() {
    ED.setStatus("Building Time Remapping ramp…");
    ED.run("speedRampTR", JSON.stringify(settings()));
  }

  function init() {
    cv = $("rpCurve"); ctx = cv.getContext("2d");
    ["rpNormal", "rpFast", "rpSlow", "rpRange", "rpWindow", "rpInterp", "rpAudio"].forEach(function (id) {
      var el = $(id), v = get(id, null);
      if (v !== null) { el.value = v; if (el.tagName === "SELECT" && el.selectedIndex < 0) { el.selectedIndex = 0; } }
      el.addEventListener("input", function () { put(id, el.value); syncRange(); draw(); });
      el.addEventListener("change", function () { put(id, el.value); syncRange(); draw(); });
    });
    function syncRange() { $("rpWinRow").hidden = $("rpRange").value !== "playhead"; $("rpWinVal").textContent = (+$("rpWindow").value).toFixed(1) + "s"; }
    syncRange();
    chips();
    $("rpChips").onclick = function (ev) {
      var del = ev.target.closest("[data-del]"), all = PRESETS.concat(custom.map(function (c) { return [c[0], c[1], true]; }));
      if (del) { ev.stopPropagation(); custom.splice(+del.dataset.del - PRESETS.length, 1); put("custom", custom); chips(); return; }
      var b = ev.target.closest("[data-i]");
      if (!b) { return; }
      var p = all[+b.dataset.i];
      setCurve(p[0], p[1]);
      if ($("rpOneClick").checked) { apply(); }
    };
    cv.onmousedown = function (ev) {
      var h = hit(ev);
      if (ev.button === 2 || ev.altKey) {   /* right-click / ⌥-click removes a point (ends stay) */
        if (h.i > 0 && h.i < curve.length - 1) { curve.splice(h.i, 1); edited(); }
        return;
      }
      if (h.i < 0) {   /* click on empty space adds a point */
        var np = fromPx(h.x, h.y), at = 0;
        while (at < curve.length && curve[at][0] < np[0]) { at++; }
        curve.splice(at, 0, np); drag = at;
      } else { drag = h.i; }
      draw();
    };
    cv.oncontextmenu = function (ev) { ev.preventDefault(); };
    window.addEventListener("mousemove", function (ev) {
      if (drag < 0) { return; }
      var r = cv.getBoundingClientRect(), dpr = cv.width / r.width, p = fromPx((ev.clientX - r.left) * dpr, (ev.clientY - r.top) * dpr);
      var lo = drag > 0 ? curve[drag - 1][0] + 0.01 : 0, hi = drag < curve.length - 1 ? curve[drag + 1][0] - 0.01 : 1;
      if (drag === 0) { p[0] = 0; } else if (drag === curve.length - 1) { p[0] = 1; } else { p[0] = Math.max(lo, Math.min(hi, p[0])); }
      curve[drag] = p; curName = "Custom"; draw();
    });
    window.addEventListener("mouseup", function () { if (drag >= 0) { drag = -1; edited(); } });
    $("rpApply").onclick = apply;
    $("rpSave").onclick = function () {
      var name = ($("rpName").value || "").trim() || "My ramp " + (custom.length + 1);
      custom.push([name, curve.map(function (p) { return [Math.round(p[0] * 1000) / 1000, Math.round(p[1] * 1000) / 1000]; })]);
      put("custom", custom); curName = name; put("name", name); $("rpName").value = ""; chips(); draw();
      ED.setStatus("Saved speed ramp preset \"" + name + "\"", "ok");
    };
    $("rpFlip").onclick = function () { setCurve(curName === "Custom" ? "Custom" : curName + " (mirrored)", curve.map(function (p) { return [1 - p[0], p[1]]; }).reverse()); };
    $("rpInvert").onclick = function () { setCurve(curName + " (inverted)", curve.map(function (p) { return [p[0], -p[1]]; })); };
    $("rpReset").onclick = function () { ED.run("openRamp", ""); };
    var oc = get("oneClick", true); $("rpOneClick").checked = oc;
    $("rpOneClick").onchange = function () { put("oneClick", $("rpOneClick").checked); };
    if (window.ResizeObserver) { new ResizeObserver(draw).observe(cv); }
    draw();
  }
  ED.speedRampCurve = { evalCurve: evalCurve, presets: PRESETS };
  init();
})();
