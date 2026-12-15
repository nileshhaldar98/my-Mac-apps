(function () {
  var cep = window.__adobe_cep__;
  var statusEl = document.getElementById("status");
  var $ = function (id) { return document.getElementById(id); };

  var clearTimer;
  function setStatus(msg, kind) {
    statusEl.textContent = msg;
    statusEl.className = kind || "";
    clearTimeout(clearTimer);
    if (kind) { clearTimer = setTimeout(function () { statusEl.className = ""; }, kind === "err" ? 6000 : 3000); }
  }

  /* cb: silent success handler (no status). onOk: called after a successful, shown result. */
  function run(fn, arg, cb, onOk) {
    if (!cep) { setStatus("Open this panel inside Premiere Pro.", "err"); return; }
    var script = "ed_run(" + JSON.stringify(fn) + "," + JSON.stringify(arg == null ? "" : String(arg)) + ")";
    cep.evalScript(script, function (res) {
      res = String(res || "");
      var i = res.indexOf("|");
      var ok = res.slice(0, i) === "OK";
      var msg = i >= 0 ? res.slice(i + 1) : (res || "No response from Premiere");
      if (cb && ok) { cb(msg); return; }
      setStatus(msg, ok ? "ok" : "err");
      if (ok && onOk) { onOk(msg); }
    });
  }

  /* match Premiere's own panel brightness (Window › Appearance), and follow it when it changes */
  function skin() {
    try {
      var env = JSON.parse(cep.getHostEnvironment()), c = env.appSkinInfo.panelBackgroundColor.color;
      var v = Math.round((c.red + c.green + c.blue) / 3), sh = function (d) { var x = Math.max(0, Math.min(255, v + d)); return "rgb(" + x + "," + x + "," + x + ")"; };
      var r = document.documentElement.style;
      r.setProperty("--bg", sh(-6)); r.setProperty("--surface", sh(2)); r.setProperty("--surface-2", sh(11)); r.setProperty("--surface-3", sh(21));
      r.setProperty("--line", sh(16)); r.setProperty("--line-2", sh(33));
      if (v > 140) { r.setProperty("--text", "#1b1b1b"); r.setProperty("--dim", "#555"); r.setProperty("--faint", "#888"); }
    } catch (e) {}
  }
  if (cep) { skin(); try { cep.addEventListener("com.adobe.csxs.events.ThemeColorChanged", skin); } catch (e) {} }

  /* tabs */
  var tabs = document.querySelectorAll("nav button");
  function showTab(name) {
    tabs.forEach(function (b) { b.classList.toggle("on", b.dataset.tab === name); });
    document.querySelectorAll("section.tab").forEach(function (s) { s.classList.toggle("on", s.id === name); });
    try { localStorage.setItem("ed.tab", name); } catch (e) {}
  }
  tabs.forEach(function (b) { b.onclick = function () { showTab(b.dataset.tab); }; });
  try { if (localStorage.getItem("ed.tab")) { showTab(localStorage.getItem("ed.tab")); } } catch (e) {}

  /* adjustment layer: the template ships in host/templates */
  function extDir() {
    try { var p = decodeURI(cep.getSystemPath("extension")); return p.replace(/^file:\/{2}/, "").replace(/^\/([A-Za-z]:)/, "$1"); } catch (e) { return ""; }
  }
  if ($("adjAdd")) { $("adjAdd").onclick = function () { run("adjAdd", extDir() + "/host/templates/Adjustment Layer.prproj"); }; }

  /* timeline format presets: size + frame rate in one click */
  if ($("fmtBtns")) {
    try { if (localStorage.getItem("ed.fmtFps")) { $("fmtFps").value = localStorage.getItem("ed.fmtFps"); } } catch (e) {}
    $("fmtFps").onchange = function () { try { localStorage.setItem("ed.fmtFps", $("fmtFps").value); } catch (e) {} };
    $("fmtBtns").onclick = function (ev) {
      var b = ev.target.closest("button");
      if (b) { run("seqFormat", [b.dataset.w, b.dataset.h, $("fmtFps").value].join("|")); }
    };
    $("fmtCustom").onclick = function () {
      var w = Math.round(+$("fmtW").value), h = Math.round(+$("fmtH").value);
      if (!(w >= 16 && h >= 16)) { setStatus("Type a width and height.", "err"); return; }
      run("seqFormat", [w + (w % 2), h + (h % 2), $("fmtFps").value].join("|"));
    };
  }

  /* generic action buttons */
  document.querySelectorAll("[data-fn]").forEach(function (b) {
    b.onclick = function () { run(b.dataset.fn, b.dataset.arg); };
  });

  /* markers */
  $("addMarker").onclick = function () {
    run("addMarker", $("markerName").value + "|" + $("markerColor").value);
  };

  /* effects */
  function fxFn(kind) { return kind === "a" ? "audioEffect" : "videoEffect"; }
  $("applyFx").onclick = function () {
    var name = $("fxName").value.trim();
    if (!name) { setStatus("Type an effect name.", "err"); return; }
    run(fxFn($("fxKind").value), name);
  };

  var FAV_KEY = "ed.favs";
  var defaults = [
    { n: "Lumetri Color", k: "v" }, { n: "Gaussian Blur", k: "v" }, { n: "Transform", k: "v" },
    { n: "Crop", k: "v" }, { n: "Ultra Key", k: "v" }, { n: "Warp Stabilizer", k: "v" },
    { n: "DeNoise", k: "a" }, { n: "Parametric Equalizer", k: "a" }
  ];
  function loadFavs() {
    try { var s = localStorage.getItem(FAV_KEY); if (s) { return JSON.parse(s); } } catch (e) {}
    return defaults.slice();
  }
  function saveFavs(f) { try { localStorage.setItem(FAV_KEY, JSON.stringify(f)); } catch (e) {} }
  var favs = loadFavs();

  function renderFavs() {
    var box = $("favs");
    box.innerHTML = "";
    favs.forEach(function (f, i) {
      var c = document.createElement("span");
      c.className = "chip";
      c.title = (f.k === "a" ? "Audio" : "Video") + " effect";
      c.textContent = (f.k === "a" ? "♪ " : "") + f.n;
      var x = document.createElement("i");
      x.textContent = "×";
      x.onclick = function (ev) { ev.stopPropagation(); favs.splice(i, 1); saveFavs(favs); renderFavs(); };
      c.appendChild(x);
      c.onclick = function () { run(fxFn(f.k), f.n); };
      box.appendChild(c);
    });
  }
  $("favFx").onclick = function () {
    var n = $("fxName").value.trim(), k = $("fxKind").value;
    if (!n) { setStatus("Type an effect name first.", "err"); return; }
    if (!favs.some(function (f) { return f.n === n && f.k === k; })) { favs.push({ n: n, k: k }); saveFavs(favs); renderFavs(); }
    setStatus("Saved " + n + " to favourites", "ok");
  };
  renderFavs();

  /* transitions */
  $("applyTr").onclick = function () {
    run("transition", [$("trName").value.trim(), $("trWhere").value, $("trSecs").value, $("trKind").value].join("|"));
  };

  /* effect / transition name autocomplete */
  var lists = { v: [], a: [], vt: [], at: [] };
  function fill(id, arr) {
    $(id).innerHTML = arr.map(function (n) { return '<option value="' + n.replace(/"/g, "&quot;") + '">'; }).join("");
  }
  function refreshLists() {
    fill("fxList", $("fxKind").value === "a" ? lists.a : lists.v);
    fill("trList", $("trKind").value === "a" ? lists.at : lists.vt);
  }
  $("fxKind").onchange = refreshLists;
  $("trKind").onchange = function () {
    $("trName").value = $("trKind").value === "a" ? "Constant Power" : "Cross Dissolve";
    refreshLists();
  };
  run("listEffects", "", function (res) {
    var p = res.split("^");
    var sp = function (s) { return s ? s.split("~").sort() : []; };
    lists = { v: sp(p[0]), a: sp(p[1]), vt: sp(p[2]), at: sp(p[3]) };
    refreshLists();
    setStatus("Ready · " + lists.v.length + " video effects loaded", "ok");
  });

  /* label colours (Premiere's 16 label slots) */
  var LABELS = [
    ["Violet", "#a990dd"], ["Iris", "#5f7fd7"], ["Caribbean", "#1db4a6"], ["Lavender", "#e384e3"],
    ["Cerulean", "#1a9ad6"], ["Forest", "#4e9a41"], ["Rose", "#f04f7d"], ["Mango", "#f3a33c"],
    ["Purple", "#8f3bd1"], ["Blue", "#3355dd"], ["Teal", "#30969a"], ["Magenta", "#d13fa3"],
    ["Tan", "#c9a777"], ["Green", "#3fae55"], ["Brown", "#8e5a3a"], ["Yellow", "#e5d532"]
  ];
  LABELS.forEach(function (l, i) {
    var s = document.createElement("div");
    s.className = "sw";
    s.style.background = l[1];
    s.title = l[0];
    s.onclick = function () { run("label", i); };
    $("swatches").appendChild(s);
  });

  /* live status: sequence name + selection count */
  /* Only ask Premiere while the panel is visible and not busy — every call runs
     on Premiere's main thread, so polling less keeps Premiere smooth. */
  var lastStatus = "", busy = false;
  setInterval(function () {
    if (!cep || statusEl.className || document.hidden || busy) { return; }
    busy = true;
    run("status", "", function (m) {
      busy = false;
      if (!statusEl.className && m !== lastStatus) { lastStatus = m; statusEl.textContent = m; }
    });
    setTimeout(function () { busy = false; }, 3000);
  }, 4000);
  statusEl.onclick = function () { setStatus("Ready"); };

  window.EditDeck = { run: run, showTab: showTab, setStatus: setStatus };
})();
