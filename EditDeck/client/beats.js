/* Edit Deck — beat markers (bars / beats / hits, each its own colour)
   and "Skip edited parts" playback. */
(function (root) {
  var SR = 11025, HOP = 128, WIN = 512;

  /* ---------- analysis (pure JS, no Premiere needed) ---------- */
  function fft(re, im) {
    var n = re.length, i, j = 0, k, m;
    for (i = 1; i < n; i++) {
      var bit = n >> 1;
      for (; j & bit; bit >>= 1) { j ^= bit; }
      j ^= bit;
      if (i < j) { var t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; }
    }
    for (var len = 2; len <= n; len <<= 1) {
      var ang = -2 * Math.PI / len, wr = Math.cos(ang), wi = Math.sin(ang);
      for (i = 0; i < n; i += len) {
        var cr = 1, ci = 0;
        for (k = 0; k < len / 2; k++) {
          var a = i + k, b = a + len / 2;
          var xr = re[b] * cr - im[b] * ci, xi = re[b] * ci + im[b] * cr;
          re[b] = re[a] - xr; im[b] = im[a] - xi; re[a] += xr; im[a] += xi;
          m = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = m;
        }
      }
    }
  }
  /* spectral-flux onset envelope, one value per HOP */
  function envelope(x) {
    var frames = Math.max(0, Math.floor((x.length - WIN) / HOP)), env = new Float32Array(frames);
    var win = new Float32Array(WIN), prev = new Float32Array(WIN / 2), re = new Float32Array(WIN), im = new Float32Array(WIN);
    for (var i = 0; i < WIN; i++) { win[i] = 0.5 - 0.5 * Math.cos(2 * Math.PI * i / WIN); }
    for (var f = 0; f < frames; f++) {
      var o = f * HOP;
      for (i = 0; i < WIN; i++) { re[i] = x[o + i] * win[i]; im[i] = 0; }
      fft(re, im);
      var flux = 0;
      for (i = 1; i < WIN / 2; i++) {
        var mag = Math.log(1 + 100 * Math.sqrt(re[i] * re[i] + im[i] * im[i]));
        var d = mag - prev[i];
        if (d > 0) { flux += i < 20 ? d * 1.6 : d; }   /* lows (kick) count a bit more */
        prev[i] = mag;
      }
      env[f] = flux;
    }
    /* remove the slow trend, keep positive part, normalise */
    var out = new Float32Array(frames), W = 32, sum = 0, max = 1e-9;
    for (f = 0; f < frames; f++) {
      sum += env[f]; if (f >= W) { sum -= env[f - W]; }
      var v = env[f] - sum / Math.min(f + 1, W);
      out[f] = v > 0 ? v : 0;
      if (out[f] > max) { max = out[f]; }
    }
    for (f = 0; f < frames; f++) { out[f] /= max; }
    return out;
  }
  function tempoLag(env) {
    var fps = SR / HOP, minL = Math.round(fps * 60 / 190), maxL = Math.round(fps * 60 / 60), best = minL, bestS = -1;
    for (var L = minL; L <= maxL; L++) {
      var s = 0;
      for (var i = L; i < env.length; i++) { s += env[i] * env[i - L]; }
      s /= (env.length - L);
      var bpm = 60 * fps / L, w = Math.exp(-0.5 * Math.pow(Math.log2(bpm / 120) / 0.9, 2));   /* prefer ~120 bpm */
      if (s * w > bestS) { bestS = s * w; best = L; }
    }
    return best;
  }
  function analyse(x) {
    var env = envelope(x), fps = SR / HOP;
    if (env.length < fps * 2) { return { bpm: 0, beats: [], bars: [], hits: [] }; }
    var L = tempoLag(env);
    /* best phase for a beat grid of period L */
    var bestP = 0, bestS = -1;
    for (var p = 0; p < L; p++) {
      var s = 0;
      for (var i = p; i < env.length; i += L) { s += env[i]; }
      if (s > bestS) { bestS = s; bestP = p; }
    }
    /* walk the grid, snapping each beat to the local peak (±L/6) so it follows tempo drift */
    var beats = [], t = bestP, r = Math.max(1, Math.round(L / 6));
    while (t < env.length) {
      var pk = t, pv = -1;
      for (var k = Math.max(0, t - r); k <= Math.min(env.length - 1, t + r); k++) { if (env[k] > pv) { pv = env[k]; pk = k; } }
      beats.push(pk);
      t = pk + L;
    }
    /* downbeats: the 1-of-4 phase with the most energy */
    var acc = [0, 0, 0, 0];
    beats.forEach(function (b, i2) { acc[i2 % 4] += env[b]; });
    var ph = acc.indexOf(Math.max.apply(null, acc));
    var bars = beats.filter(function (b, i2) { return i2 % 4 === ph; });
    /* hits: strong peaks, at least 120 ms apart */
    var mean = 0, sd = 0, n = env.length;
    for (i = 0; i < n; i++) { mean += env[i]; } mean /= n;
    for (i = 0; i < n; i++) { sd += (env[i] - mean) * (env[i] - mean); } sd = Math.sqrt(sd / n);
    var thr = mean + 2.2 * sd, gap = Math.round(fps * 0.12), hits = [], last = -1e9;
    for (i = 1; i < n - 1; i++) {
      if (env[i] > thr && env[i] >= env[i - 1] && env[i] >= env[i + 1] && i - last >= gap) { hits.push(i); last = i; }
    }
    /* parabolic interpolation around each peak → sub-frame timing */
    var sec = function (f) {
      var a = env[f - 1] || 0, b = env[f], c = env[f + 1] || 0, den = a - 2 * b + c, d = den < 0 ? 0.5 * (a - c) / den : 0;
      return Math.max(0, ((f + Math.max(-0.5, Math.min(0.5, d))) * HOP + WIN / 4) / SR);
    };
    /* snap to the real transient: biggest energy jump in 2.5 ms steps within ±70 ms */
    var step = Math.round(SR * 0.0025);
    function snap(f) {
      var c = Math.round(sec(f) * SR), a0 = Math.max(step, c - Math.round(SR * 0.07)), a1 = Math.min(x.length - step, c + Math.round(SR * 0.07));
      var best = c, bestJ = 0, prevE = -1;
      for (var s0 = a0; s0 < a1; s0 += step) {
        var e = 0;
        for (var q = s0; q < s0 + step; q++) { e += x[q] * x[q]; }
        if (prevE >= 0) { var j = e - prevE * 1.0; if (j > bestJ) { bestJ = j; best = s0; } }
        prevE = e;
      }
      return best / SR;
    }
    return { bpm: Math.round(600 * fps / L) / 10, beats: beats.map(snap), bars: bars.map(snap), hits: hits.map(snap) };
  }
  root.EditDeckBeats = { analyse: analyse, SR: SR };

  /* ---------- panel wiring ---------- */
  if (typeof document === "undefined") { return; }
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);

  ["bk_bar", "bk_beat", "bk_hit", "bc_bar", "bc_beat", "bc_hit"].forEach(function (id) {
    var el = $(id), k = "ed.beat." + id;
    try { var v = localStorage.getItem(k); if (v !== null) { if (el.type === "checkbox") { el.checked = v === "1"; } else { el.value = v; } } } catch (e) {}
    el.addEventListener("change", function () { try { localStorage.setItem(k, el.type === "checkbox" ? (el.checked ? "1" : "0") : el.value); } catch (e) {} });
  });

  var cache = {};   /* media path → analysis, so re-marking is instant */
  if (req) {
    var fs = req("fs"), pathMod = req("path"), cp = req("child_process"), os = req("os");
    var FF = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].filter(function (p) { return fs.existsSync(p); })[0];
    $("beatGo").onclick = function () {
      var want = { bar: $("bk_bar").checked, beat: $("bk_beat").checked, hit: $("bk_hit").checked };
      if (!want.bar && !want.beat && !want.hit) { ED.setStatus("Tick bars, beats or hits.", "err"); return; }
      if (!FF) { ED.setStatus("Beat markers need ffmpeg: brew install ffmpeg", "err"); return; }
      ED.run("beatTarget", "", function (msg) {
        var c = JSON.parse(msg), t0 = Date.now();
        function place(res) {
          var spd = c.speed || 1, marks = [], taken = [];
          function toSeq(s) { return c.start + (s - c.in) / spd; }
          function ok(s) { return s >= c.in - 0.01 && s <= c.out + 0.01; }
          function near(t) { for (var i = 0; i < taken.length; i++) { if (Math.abs(taken[i] - t) < 0.07) { return true; } } return false; }
          /* bar wins over beat, beat over hit — so each spot gets one marker in its kind's colour */
          if (want.bar) { res.bars.forEach(function (s) { if (ok(s)) { var t = toSeq(s); marks.push([t, "bar"]); taken.push(t); } }); }
          if (want.beat) { res.beats.forEach(function (s) { if (ok(s)) { var t = toSeq(s); if (!near(t)) { marks.push([t, "beat"]); taken.push(t); } } }); }
          if (want.hit) { res.hits.forEach(function (s) { if (ok(s)) { var t = toSeq(s); if (!near(t)) { marks.push([t, "hit"]); taken.push(t); } } }); }
          marks.sort(function (a, b) { return a[0] - b[0]; });
          if (!marks.length) { ED.setStatus("No beats found in that part of the clip.", "err"); return; }
          var o = { marks: marks, colors: { bar: $("bc_bar").value, beat: $("bc_beat").value, hit: $("bc_hit").value }, from: c.start, to: c.end };
          ED.run("addBeatMarkers", JSON.stringify(o), null, function (m) {
            $("beatInfo").textContent = "♪ " + res.bpm + " BPM · " + c.name + " · " + ((Date.now() - t0) / 1000).toFixed(1) + "s";
          });
        }
        if (cache[c.path]) { place(cache[c.path]); return; }
        ED.setStatus("Listening for beats…");
        /* decode only the used part (plus a little), mono 11 kHz — fast */
        var from = Math.max(0, c.in - 2), dur = (c.out - c.in) + 4;
        var p = cp.spawn(FF, ["-v", "error", "-ss", String(from), "-t", String(dur), "-i", c.path, "-vn", "-ac", "1", "-ar", String(SR), "-f", "f32le", "-"]);
        var chunks = [];
        p.stdout.on("data", function (d) { chunks.push(d); });
        p.on("close", function (code) {
          var buf = Buffer.concat(chunks);
          if (code !== 0 || buf.length < 4 * SR) { ED.setStatus("Couldn't read the audio of " + c.name + ".", "err"); return; }
          var x = new Float32Array(buf.buffer, buf.byteOffset, Math.floor(buf.length / 4));
          setTimeout(function () {
            var res = analyse(x);
            ["beats", "bars", "hits"].forEach(function (k) { res[k] = res[k].map(function (s) { return s + from; }); });
            cache[c.path + "|" + from] = res;
            if (from === Math.max(0, c.in - 2)) { cache[c.path] = res; }
            place(res);
          }, 0);
        });
      });
    };
  }

  /* ---------- Skip edited parts ---------- */
  var skipTimer = null, inFlight = false;
  function setSkip(on) {
    clearInterval(skipTimer); skipTimer = null;
    if (!on) { return; }
    var cep = window.__adobe_cep__;
    if (!cep) { return; }
    skipTimer = setInterval(function () {
      if (inFlight) { return; }
      inFlight = true;
      cep.evalScript('ed_run("skipEdited","")', function () { inFlight = false; });
    }, 120);
  }
  var sk = $("skipEdited");
  try { sk.checked = localStorage.getItem("ed.skipEdited") === "1"; } catch (e) {}
  sk.onchange = function () {
    try { localStorage.setItem("ed.skipEdited", sk.checked ? "1" : "0"); } catch (e) {}
    setSkip(sk.checked);
    ED.setStatus(sk.checked ? "Skipping ✓ Edited parts during playback" : "Playing everything", "ok");
  };
  setSkip(sk.checked);
})(typeof window !== "undefined" ? window : global);
