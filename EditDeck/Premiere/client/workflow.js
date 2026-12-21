/* Edit Deck — Workflow: one-click edit sequences and one-click proxies. */
(function () {
  var ED = window.EditDeck;
  var $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);

  function remember(ids) {
    ids.forEach(function (id) {
      var el = $(id), k = "ed.wf." + id;
      try {
        var v = localStorage.getItem(k);
        if (v !== null) { if (el.type === "checkbox") { el.checked = v === "1"; } else { el.value = v; } }
      } catch (e) {}
      el.addEventListener("change", function () {
        try { localStorage.setItem(k, el.type === "checkbox" ? (el.checked ? "1" : "0") : el.value); } catch (e) {}
      });
    });
  }
  function open(id) { $(id).hidden = false; }
  document.querySelectorAll("[data-close]").forEach(function (b) { b.onclick = function () { $(b.dataset.close).hidden = true; }; });

  /* ---------- sequences ---------- */
  remember(["wfPrefix", "wfSize", "wfW", "wfH", "wfFps", "wfRate", "wfV", "wfA", "wfFill", "wfExtra"]);
  var names = $("wfNames").querySelectorAll("input");
  names.forEach(function (c) {
    var k = "ed.wf.n." + c.value;
    try { if (localStorage.getItem(k) !== null) { c.checked = localStorage.getItem(k) === "1"; } } catch (e) {}
    c.onchange = function () { try { localStorage.setItem(k, c.checked ? "1" : "0"); } catch (e) {} };
  });
  function syncCustom() { $("wfCustom").hidden = $("wfSize").value !== "custom"; }
  $("wfSize").addEventListener("change", syncCustom); syncCustom();
  $("wfSeqBtn").onclick = function () { open("wfSeq"); };

  $("wfSeqGo").onclick = function () {
    var list = [];
    names.forEach(function (c) { if (c.checked) { list.push(c.value); } });
    $("wfExtra").value.split(",").forEach(function (n) { n = n.trim(); if (n) { list.push(n); } });
    if (!list.length) { ED.setStatus("Pick at least one sequence.", "err"); return; }
    var size = $("wfSize").value;
    if (size === "custom") {
      var w = parseInt($("wfW").value, 10), h = parseInt($("wfH").value, 10);
      if (!(w >= 16 && h >= 16)) { ED.setStatus("Type a width and height.", "err"); return; }
      size = (w - w % 2) + "x" + (h - h % 2);
    }
    var o = { names: list, prefix: $("wfPrefix").value.trim(), size: size, fps: $("wfFps").value,
      rate: $("wfRate").value, v: $("wfV").value, a: $("wfA").value, fill: $("wfFill").checked };
    ED.setStatus("Creating " + list.length + " sequences…");
    ED.run("makeSequences", JSON.stringify(o), null, function () { $("wfSeq").hidden = true; });
  };

  /* ---------- proxies ---------- */
  remember(["pxScope", "pxCodec", "pxSize", "pxJobs", "pxWhere", "pxRedo", "pxAuto"]);
  $("wfProxyBtn").onclick = function () { open("wfProxy"); };
  if (!req) { return; }
  var fs = req("fs"), pathMod = req("path"), cp = req("child_process"), os = req("os");
  function ffmpeg() { return window.EDP.which("ffmpeg"); }

  function probeSize(file, cb) {
    var pr = window.EDP.which("ffprobe") || pathMod.join(pathMod.dirname(ffmpeg()), "ffprobe");
    cp.execFile(pr, ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", file], function (err, out) {
      var m = /(\d+),(\d+)/.exec(out || "");
      cb(m ? +m[1] : 1920, m ? +m[2] : 1080);
    });
  }
  function target(w, h, v) {
    var k = v.charAt(0) === "w" ? Math.min(1, (+v.slice(1)) / Math.max(w, h)) : 1 / (+v);
    function ev(x) { x = Math.round(x * k); return Math.max(2, x - x % 2); }
    return [ev(w), ev(h)];
  }
  /* fastest first: decode + scale + encode all on the GPU; then GPU decode/scale with CPU encode; then all CPU */
  function attempts(codec, W, H) {
    var gpu = ["-hwaccel", "videotoolbox", "-hwaccel_output_format", "videotoolbox_vld", "@IN"];
    var vt = "scale_vt=w=" + W + ":h=" + H, cpu = "scale=" + W + ":" + H;
    if (codec === "h264") {
      return [
        gpu.concat(["-vf", vt, "-c:v", "h264_videotoolbox", "-b:v", "5M", "-prio_speed", "1", "-c:a", "aac", "-b:a", "192k"]),
        ["@IN", "-vf", cpu, "-c:v", "h264_videotoolbox", "-b:v", "5M", "-c:a", "aac", "-b:a", "192k"],
        ["@IN", "-vf", cpu, "-c:v", "libx264", "-preset", "ultrafast", "-crf", "23", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k"]
      ];
    }
    return [
      gpu.concat(["-vf", vt, "-c:v", "prores_videotoolbox", "-profile:v", "proxy", "-c:a", "pcm_s16le"]),
      gpu.concat(["-vf", vt + ",hwdownload,format=nv12", "-c:v", "prores_ks", "-profile:v", "0", "-c:a", "pcm_s16le"]),
      ["@IN", "-vf", cpu, "-c:v", "prores_ks", "-profile:v", "0", "-c:a", "pcm_s16le"]
    ];
  }
  function secs(t) { var m = /(\d+):(\d+):([\d.]+)/.exec(t); return m ? (+m[1]) * 3600 + (+m[2]) * 60 + parseFloat(m[3]) : 0; }

  var running = [], stopped = false;
  var pxBusy = false, pxAgain = false;
  function busy(on) {
    pxBusy = on;
    $("pxGo").disabled = on; $("pxStop").disabled = !on; $("pxProg").hidden = false;
  }
  $("pxStop").onclick = function () {
    stopped = true;
    running.forEach(function (p) { try { p.kill("SIGKILL"); } catch (e) {} });
  };

  function proxyDir(src, where) {
    where = where || $("pxWhere").value;
    if (where === "lib" && ED.libraryRoot && ED.libraryRoot()) { return pathMod.join(ED.libraryRoot(), "Proxies"); }
    if (where === "proj" && ED.deckProxies && ED.deckProxies()) { return ED.deckProxies(); }
    return pathMod.join(pathMod.dirname(src), "Proxies");
  }

  function encode(job, onPct, done) {
    var ff = ffmpeg(), codec = $("pxCodec").value;
    probeSize(job.path, function (w, h) { var t = target(w, h, $("pxSize").value); run(attempts(codec, t[0], t[1])); });
    var tmp = pathMod.join(pathMod.dirname(job.out), "." + pathMod.basename(job.out).replace(/\.[^.]+$/, "") + ".edtmp" + pathMod.extname(job.out));
    var tries;
    function run(list) { tries = list; go(0); }
    function go(i) {
      if (stopped) { done(false); return; }
      var a = ["-hide_banner", "-nostdin", "-y"];
      tries[i].forEach(function (x) { if (x === "@IN") { a.push("-i", job.path); } else { a.push(x); } });
      a.push("-map", "0:v:0", "-map", "0:a?", "-map_metadata", "0", tmp);
      var p = cp.spawn(ff, a), dur = 0, buf = "";
      running.push(p);
      p.stderr.on("data", function (d) {
        buf = (buf + d).slice(-600);
        if (!dur) { var m = /Duration: (\d+:\d+:[\d.]+)/.exec(buf); if (m) { dur = secs(m[1]); } }
        var t = /time=(\d+:\d+:[\d.]+)/g, last = null, mm;
        while ((mm = t.exec(buf))) { last = mm[1]; }
        if (dur && last) { onPct(Math.min(1, secs(last) / dur)); }
      });
      p.on("close", function (code) {
        running.splice(running.indexOf(p), 1);
        if (code === 0) {
          try { fs.renameSync(tmp, job.out); done(true); } catch (e) { done(false); }
          return;
        }
        try { fs.unlinkSync(tmp); } catch (e) {}
        if (!stopped && i + 1 < tries.length) { go(i + 1); } else { done(false); }
      });
    }
  }

  /* o: {scope, where, redo, quiet} — the button passes the panel's choices; auto mode passes all / proj / no redo / quiet */
  function makeProxies(o) {
    if (!ffmpeg()) { if (!o.quiet) { ED.setStatus("Proxies need ffmpeg: " + window.EDP.installHint("ffmpeg"), "err"); } return; }
    ED.run("proxyList", o.scope, function (msg) {
      var list = [];
      try { list = JSON.parse(msg); } catch (e) {}
      var redo = o.redo, ext = $("pxCodec").value === "h264" ? ".mp4" : ".mov";
      var jobs = [], attach = [], skipped = 0;
      list.forEach(function (it) {
        if (it.has && !redo) { skipped++; return; }
        var dir = proxyDir(it.path, o.where);
        try { fs.mkdirSync(dir, { recursive: true }); }
        catch (e) {
          if (!ED.libraryRoot || !ED.libraryRoot()) { return; }
          dir = pathMod.join(ED.libraryRoot(), "Proxies");
          fs.mkdirSync(dir, { recursive: true });
        }
        var out = pathMod.join(dir, pathMod.basename(it.path).replace(/\.[^.]+$/, "") + "_Proxy" + ext);
        if (!redo && fs.existsSync(out)) { attach.push({ id: it.id, proxy: out }); return; }   /* made earlier: just reattach */
        jobs.push({ id: it.id, path: it.path, name: it.name, out: out, pct: 0 });
      });
      if (!jobs.length && !attach.length) {
        if (o.quiet) { return; }
        ED.setStatus(list.length ? "All " + skipped + " clip(s) already have proxies." : "No video clips found.", list.length ? "ok" : "err");
        return;
      }
      stopped = false; busy(true);
      var total = jobs.length, next = 0, finished = 0, failed = 0, t0 = Date.now();
      var lanes = Math.min(+$("pxJobs").value || 3, Math.max(1, total));
      function draw() {
        var sum = 0; jobs.forEach(function (j) { sum += j.pct; });
        var pct = total ? sum / total : 1;
        $("pxBar").style.width = Math.round(pct * 100) + "%";
        var cur = jobs.filter(function (j) { return j.pct > 0 && j.pct < 1; }).map(function (j) { return j.name; }).slice(0, 2).join(", ");
        $("pxText").textContent = finished + " / " + total + " done" + (cur ? " · " + cur : "");
        ED.setStatus("Proxies " + Math.round(pct * 100) + "% · " + finished + "/" + total);
      }
      function finish() {
        busy(false);
        if (pxAgain) { pxAgain = false; setTimeout(ED.autoProxies, 1000); }
        $("pxGo").disabled = false; $("pxStop").disabled = true;
        var secsTaken = Math.round((Date.now() - t0) / 1000);
        if (!attach.length) { ED.setStatus(stopped ? "Stopped." : "No proxies were made (" + failed + " failed).", "err"); return; }
        ED.run("proxyAttach", JSON.stringify(attach), null, function (m) {
          $("pxText").textContent = m + " · " + secsTaken + "s" + (failed ? " · " + failed + " failed" : "") + (skipped ? " · " + skipped + " already had one" : "");
        });
      }
      function lane() {
        if (stopped || next >= total) {
          if (!running.length && (finished + failed >= total || stopped)) { finish(); }
          return;
        }
        var j = jobs[next++];
        encode(j, function (p) { j.pct = p; draw(); }, function (ok) {
          j.pct = 1;
          if (ok) { finished++; attach.push({ id: j.id, proxy: j.out }); } else { failed++; }
          draw(); lane();
        });
      }
      draw();
      if (!total) { finish(); return; }
      for (var i = 0; i < lanes; i++) { lane(); }
    });
  }
  $("pxGo").onclick = function () {
    makeProxies({ scope: $("pxScope").value, where: $("pxWhere").value, redo: $("pxRedo").checked });
  };
  /* called by Projects after Create / Set up and after new footage is synced: every video in the open
     Edit Deck project without a proxy gets one in <project>/09 Proxies, and it's attached in Premiere */
  ED.autoProxies = function () {
    if (!$("pxAuto").checked || !ED.deckProxies || !ED.deckProxies()) { return; }
    if (pxBusy) { pxAgain = true; return; }
    makeProxies({ scope: "all", where: "proj", redo: false, quiet: true });
  };
})();

/* ---------- auto labels ---------- */
(function () {
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };
  var LABELS = [["Violet", "#a990dd"], ["Iris", "#5f7fd7"], ["Caribbean", "#1db4a6"], ["Lavender", "#e384e3"], ["Cerulean", "#1a9ad6"], ["Forest", "#4e9a41"],
    ["Rose", "#f04f7d"], ["Mango", "#f3a33c"], ["Purple", "#8f3bd1"], ["Blue", "#3355dd"], ["Teal", "#30969a"], ["Magenta", "#d13fa3"],
    ["Tan", "#c9a777"], ["Green", "#3fae55"], ["Brown", "#8e5a3a"], ["Yellow", "#e5d532"]];
  var ROLES = [["aroll", "A-roll", 1], ["broll", "B-roll", 4], ["sfx", "SFX", 15], ["music", "Music", 11], ["voice", "Voice / VO", 7],
    ["graphics", "Graphics", 3], ["overlay", "Overlays", 12], ["adjust", "Adjustment", 0], ["hero", "Best take", 6], ["fix", "Needs fix", 14]];
  var map = {};
  try { map = JSON.parse(localStorage.getItem("ed.roleColors") || "{}"); } catch (e) {}
  ROLES.forEach(function (r) { if (map[r[0]] === undefined) { map[r[0]] = r[2]; } });
  function save() { try { localStorage.setItem("ed.roleColors", JSON.stringify(map)); } catch (e) {} }
  function draw() {
    $("roleBtns").innerHTML = ROLES.map(function (r) {
      return '<button class="a" data-role="' + r[0] + '"><i class="role-dot" style="background:' + LABELS[map[r[0]]][1] + '"></i><span>' + r[1] + '</span></button>';
    }).join("");
    $("roleColors").innerHTML = ROLES.map(function (r) {
      return '<div class="row"><i class="role-dot" style="background:' + LABELS[map[r[0]]][1] + '"></i><span>' + r[1] + '</span><select data-rc="' + r[0] + '">' +
        LABELS.map(function (l, i) { return '<option value="' + i + '"' + (i === map[r[0]] ? " selected" : "") + ">" + l[0] + "</option>"; }).join("") + "</select></div>";
    }).join("");
  }
  draw();
  $("roleBtns").onclick = function (ev) {
    var b = ev.target.closest("[data-role]");
    if (!b) { return; }
    var r = ROLES.filter(function (x) { return x[0] === b.dataset.role; })[0];
    ED.run("labelAs", r[1] + "|" + map[r[0]]);
  };
  $("roleColors").onchange = function (ev) {
    var k = ev.target.dataset.rc;
    if (!k) { return; }
    map[k] = +ev.target.value; save(); draw();
  };
  $("autoLabelGo").onclick = function () { ED.run("autoLabel", JSON.stringify(map)); };
})();
