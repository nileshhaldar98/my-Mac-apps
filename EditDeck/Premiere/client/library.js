/* Edit Deck — Library tab.
   Browse like Finder (category › folder › files), search instantly, preview at the
   top of the list, add with ↵ / + / double-click, or drag to the timeline.
   The list only draws the rows on screen, and the index is cached on disk so the
   Library opens instantly even with thousands of files. */
(function () {
  var req = window.require || (window.cep_node && window.cep_node.require);
  var $ = function (id) { return document.getElementById(id); };
  var ED = window.EditDeck;
  if (!req) { $("libSpacer").innerHTML = '<p class="hint" style="padding:8px">Node.js is not available in this panel.</p>'; return; }
  var fs = req("fs"), pathMod = req("path"), os = req("os"), cpx = req("child_process");

  var DEFAULT_ROOTS = [pathMod.join(os.homedir(), "Files/Video Editing/Assets")];
  var TYPES = {
    a: "wav mp3 aif aiff m4a aac flac ogg",
    v: "mp4 mov m4v mxf avi webm",
    i: "png jpg jpeg gif tif tiff psd bmp",
    t: "mogrt",
    p: "edpreset",
    l: "cube 3dl",
    j: "prproj"
  };
  var ICON = { a: "♪", v: "▶", i: "▣", t: "T", p: "◆", fx: "ƒ", afx: "ƒ", tr: "⇄", atr: "⇄", qa: "⚡", l: "◐", g: "▦", j: "▤" };
  var FILE_TYPES = { a: 1, v: 1, i: 1, t: 1 };
  /* Category order in the strip (anything else follows alphabetically). */
  var ORDER = ["SFX", "Music", "Overlays", "Transitions", "Titles", "Motion Graphics", "Backgrounds", "Footage", "Images", "LUTs",
    "Effects", "Presets", "Deck FX", "Projects", "Downloads", "Guides", "Premiere Effects", "Premiere Transitions", "Quick Actions"];
  var SKIP_DIRS = /^((\d+[\s._-]*)?fonts?|drop here|bin)$/i;   /* Bin = edit projects, not assets */
  var ROW = 34;
  var CONF_DIR = window.EDP.confDir;
  var CACHE = pathMod.join(CONF_DIR, "index.json");
  var LUT_DIR = pathMod.join(window.EDP.adobeCommon, "LUTs", "Creative");
  var FFMPEG = window.EDP.which("ffmpeg");
  var TMP = pathMod.join(os.tmpdir(), "editdeck");
  try { fs.mkdirSync(TMP, { recursive: true }); } catch (e) {}

  function load(key, fallback) {
    try { var s = localStorage.getItem(key); if (s) { return JSON.parse(s); } } catch (e) {}
    return fallback;
  }
  function save(key, val) { try { localStorage.setItem(key, JSON.stringify(val)); } catch (e) {} }
  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function clean(name) { return name.replace(/^\d+[\s._-]*/, ""); }
  function cleanPath(p) { return p.split(" / ").map(clean).join(" / "); }
  var collator = new Intl.Collator(undefined, { numeric: true, sensitivity: "base" });
  function fileURL(p) { return window.EDP.fileURL(p); }

  var roots = load("ed.libRoots", DEFAULT_ROOTS.filter(fs.existsSync));
  var BUNDLED = pathMod.join(decodeURIComponent(location.pathname), "..", "..", "Deck FX");
  function allRoots() { return fs.existsSync(BUNDLED) ? roots.concat([BUNDLED]) : roots.slice(); }
  var favs = load("ed.libFavs", {});
  var recent = load("ed.libRecent", []);

  var files = [], builtins = [], assets = [];
  var tree = {};          /* "cat\u0000sub" → { dirs: {name: count}, files: [] } */
  var catCount = {};
  var view = [];          /* rows on screen: {dir:name,count} or asset */
  var selIdx = -1, cat = "", sub = "", special = "";   /* special: "fav" | "recent" */
  var lastSig = "";

  /* ---------- LUTs ---------- */
  var lutNames = null;
  function lutNameSet() {
    if (lutNames) { return lutNames; }
    lutNames = {};
    var dirs = [pathMod.join(window.EDP.adobeCommon, "LUTs"), pathMod.join(window.EDP.sysAdobeCommon, "LUTs")].concat(window.EDP.premiereLutDirs());
    dirs.forEach(function (d) { (function scan(d) {
      var ents; try { ents = fs.readdirSync(d, { withFileTypes: true }); } catch (e) { return; }
      ents.forEach(function (e) {
        if (e.isDirectory()) { scan(pathMod.join(d, e.name)); }
        else if (/\.(cube|3dl|look)$/i.test(e.name)) { lutNames[e.name.replace(/\.[^.]+$/, "").toLowerCase()] = 1; }
      });
    })(d); });
    return lutNames;
  }
  function lutKey(a) { return pathMod.basename(a.path).replace(/\.[^.]+$/, "").toLowerCase(); }
  function lutInstalled(a) { return !!lutNameSet()[lutKey(a)]; }
  function installLuts(list, cb) {
    var n = 0;
    try { fs.mkdirSync(LUT_DIR, { recursive: true }); } catch (e) {}
    list.forEach(function (a) {
      if (lutInstalled(a)) { return; }   /* Premiere already has a LUT with this name */
      try { fs.copyFileSync(a.path, pathMod.join(LUT_DIR, pathMod.basename(a.path))); lutNameSet()[lutKey(a)] = 1; n++; } catch (e) {}
    });
    ED.setStatus(n ? "Installed " + n + " LUT(s) — Lumetri › Creative › Look (restart Premiere once)" : "Already installed in Lumetri", "ok");
    if (cb) { cb(n); }
  }
  var frameCache = { t: 0, path: "" };
  function lutPreview(a, media) {
    var inFolder = view.filter(function (x) { return x.type === "l"; });
    if (ED.fastPreview && /\.cube$/i.test(a.path)) {
      ED.fastPreview.lut(a, media, {
        note: (lutInstalled(a) ? "✓ In Lumetri" : "＋ installs it into Lumetri › Creative › Look") +
          (inFolder.length > 1 ? ' · <a id="lutAll" class="lnk">Install all ' + inFolder.length + ' here</a>' : ""),
        fallback: function () { lutPreviewFF(a, media); },
        after: function () { var all = $("lutAll"); if (all) { all.onclick = function () { installLuts(inFolder); }; } }
      });
      return;
    }
    lutPreviewFF(a, media);
  }
  function lutPreviewFF(a, media) {
    if (!FFMPEG) { media.innerHTML = '<span class="hint">Install ffmpeg (' + window.EDP.installHint("ffmpeg") + ') to preview LUTs on your footage.</span>'; return; }
    media.innerHTML = '<span class="hint">Rendering preview…</span>';
    function render(src) {
      var out = pathMod.join(TMP, "lut-" + Date.now() + ".jpg");
      var lut = a.path.replace(/\\/g, "/").replace(/:/g, "\\:").replace(/'/g, "\\'");
      cpx.execFile(FFMPEG, ["-v", "error", "-y", "-i", src, "-vf", "scale=480:-2,lut3d=file='" + lut + "'", "-frames:v", "1", out], function (err) {
        if (cur !== a) { return; }
        if (err) { media.innerHTML = '<span class="hint">Couldn\'t render this LUT.</span>'; return; }
        var inFolder = view.filter(function (x) { return x.type === "l"; });
        media.innerHTML = '<div class="ba"><img src="' + fileURL(src) + '?' + frameCache.t + '"><img src="' + fileURL(out) + '"></div>' +
          '<div class="ba-l"><span>Before</span><span>After</span></div>' +
          '<span class="hint">' + (lutInstalled(a) ? "✓ In Lumetri" : "＋ installs it into Lumetri › Creative › Look") +
          (inFolder.length > 1 ? ' · <a id="lutAll" style="color:var(--a1);cursor:pointer">Install all ' + inFolder.length + ' here</a>' : "") + '</span>';
        var all = $("lutAll");
        if (all) { all.onclick = function () { installLuts(inFolder); }; }
      });
    }
    if (Date.now() - frameCache.t < 4000 && frameCache.path && fs.existsSync(frameCache.path)) { render(frameCache.path); return; }
    var base = pathMod.join(TMP, "frame");
    ED.run("grabFrame", base, function () {
      var p = base + ".png";
      setTimeout(function () {
        if (cur !== a) { return; }
        if (!fs.existsSync(p)) { media.innerHTML = '<span class="hint">Open a sequence to preview LUTs on your footage.</span>'; return; }
        frameCache = { t: Date.now(), path: p };
        render(p);
      }, 400);
    });
  }

  /* ---------- indexing ---------- */
  function typeOf(file) {
    var ext = file.split(".").pop().toLowerCase();
    for (var k in TYPES) { if ((" " + TYPES[k] + " ").indexOf(" " + ext + " ") >= 0) { return k; } }
    return null;
  }
  function walk(root, dir, out, done) {
    fs.readdir(dir, { withFileTypes: true }, function (err, ents) {
      if (err) { done(); return; }
      var pending = 1;
      function finish() { if (--pending === 0) { done(); } }
      ents.forEach(function (e) {
        if (e.name.charAt(0) === "." || e.name.charAt(0) === "_") { return; }
        var full = pathMod.join(dir, e.name);
        if (e.isDirectory()) {
          if (SKIP_DIRS.test(e.name) || /\.(prproj|aep)$/i.test(e.name)) { return; }
          pending++;
          walk(root, full, out, finish);
        } else {
          var t = typeOf(e.name);
          if (!t) { return; }
          var rel = pathMod.relative(root, full).split(pathMod.sep);
          if (root === BUNDLED) { rel = ["Deck FX"].concat(rel); }
          var c = rel.length > 1 ? clean(rel[0]) : clean(pathMod.basename(root));
          var s = rel.length > 2 ? rel.slice(1, -1).join(" / ") : "";   /* raw names keep your 01, 02… order; numbers are hidden on screen */
          out.push({ path: full, name: e.name.replace(/\.[^.]+$/, ""), type: t, cat: c, sub: s, key: (e.name + " " + c + " " + s).toLowerCase() });
        }
      });
      finish();
    });
  }

  function buildTree() {
    tree = {}; catCount = {};
    function node(c, s) { var k = c + "\u0000" + s; return tree[k] || (tree[k] = { dirs: {}, files: [] }); }
    assets.forEach(function (a) {
      catCount[a.cat] = (catCount[a.cat] || 0) + 1;
      var parts = a.sub ? a.sub.split(" / ") : [];
      node(a.cat, a.sub).files.push(a);
      for (var i = 0; i < parts.length; i++) {
        var parent = node(a.cat, parts.slice(0, i).join(" / "));
        parent.dirs[parts[i]] = (parent.dirs[parts[i]] || 0) + 1;
      }
    });
  }

  function setFiles(list) {
    files = list;
    assets = files.concat(builtins);
    buildTree();
    renderCats();
    render(true);
  }

  var scanning = false, rescanAgain = false;
  function rescan(quiet) {
    if (scanning) { rescanAgain = true; return; }
    var list = allRoots(), out = [], left = list.length;
    if (!left) { setFiles([]); return; }
    scanning = true;
    if (!quiet && !files.length) { $("libCount").textContent = "Scanning…"; }
    list.forEach(function (r) {
      walk(r, r, out, function () {
        if (--left) { return; }
        scanning = false;
        out.sort(function (a, b) { return collator.compare(a.name, b.name); });
        var sig = out.length + ":" + out.map(function (a) { return a.path; }).join("\n");
        if (sig !== lastSig) {
          lastSig = sig;
          setFiles(out);
          try { fs.mkdirSync(CONF_DIR, { recursive: true }); fs.writeFile(CACHE, JSON.stringify({ roots: allRoots(), files: out }), function () {}); } catch (e) {}
        }
        if (rescanAgain) { rescanAgain = false; setTimeout(function () { rescan(true); }, 300); }
      });
    });
  }
  function loadCache() {
    try {
      var c = JSON.parse(fs.readFileSync(CACHE, "utf8"));
      if (JSON.stringify(c.roots) === JSON.stringify(allRoots()) && c.files && c.files.length) {
        lastSig = c.files.length + ":" + c.files.map(function (a) { return a.path; }).join("\n");
        setFiles(c.files);
      }
    } catch (e) {}
  }

  var watchers = [], watchTimer;
  function watchRoots() {
    watchers.forEach(function (w) { try { w.close(); } catch (e) {} });
    watchers = [];
    roots.forEach(function (r) {
      try {
        watchers.push(fs.watch(r, { recursive: true }, function (ev, name) {
          if (name && /(^|\/)[._]|Drop Here/.test(name)) { return; }
          clearTimeout(watchTimer);
          watchTimer = setTimeout(function () { rescan(true); }, 2000);
        }));
      } catch (e) {}
    });
  }

  /* ---------- category strip + breadcrumb ---------- */
  function catNames() {
    return Object.keys(catCount).sort(function (a, b) {
      var x = ORDER.indexOf(a), y = ORDER.indexOf(b);
      if (x < 0) { x = 99; } if (y < 0) { y = 99; }
      return x - y || collator.compare(a, b);
    });
  }
  function renderCats() {
    if (cat && !catCount[cat]) { cat = ""; sub = ""; }
    var html = '<span class="chip' + (!cat && !special ? " on" : "") + '" data-cat="">All (' + assets.length + ')</span>' +
      '<span class="chip' + (special === "fav" ? " on" : "") + '" data-special="fav">★</span>' +
      '<span class="chip' + (special === "recent" ? " on" : "") + '" data-special="recent">Recent</span>';
    catNames().forEach(function (n) {
      html += '<span class="chip' + (n === cat && !special ? " on" : "") + '" data-cat="' + esc(n) + '">' + esc(n) + ' (' + catCount[n] + ')</span>';
    });
    $("libCats").innerHTML = html;
    renderSub();
    var on = $("libCats").querySelector(".on");
    if (on && on.scrollIntoViewIfNeeded) { on.scrollIntoViewIfNeeded(false); }
  }
  $("libCats").addEventListener("click", function (ev) {
    var c = ev.target.closest(".chip");
    if (!c) { return; }
    special = c.dataset.special || "";
    cat = special ? "" : c.dataset.cat;
    sub = "";
    renderCats(); render(true);
  });

  function renderSub() {
    var el = $("libSub"), nd = cat ? tree[cat + "\u0000"] : null;
    var names = nd ? Object.keys(nd.dirs).sort(collator.compare) : [];
    var first = sub.split(" / ")[0];
    el.innerHTML = '<option value="">' + (cat ? "All folders in " + esc(cat) : "All folders") + '</option>' + names.map(function (n) {
      return '<option value="' + esc(n) + '"' + (n === first ? " selected" : "") + '>' + esc(clean(n)) + ' (' + nd.dirs[n] + ')</option>';
    }).join("");
    el.disabled = !names.length;
  }
  $("libSub").onchange = function () { sub = $("libSub").value; render(true); };
  $("libType").onchange = function () { render(true); };

  function renderCrumb() {
    var h = "";
    var q = $("libSearch").value.trim();
    if (cat || special) { h += '<button data-up="1" title="Back (←)">‹</button>'; }
    if (special) { h += '<a data-go="">Library</a><span class="sep">›</span><a>' + (special === "fav" ? "★ Favourites" : "Recent") + '</a>'; }
    else if (!cat) { h += '<a>' + (q || $("libType").value ? "Results" : "Library") + '</a>'; }
    else {
      h += '<a data-go="">Library</a><span class="sep">›</span><a data-go="' + esc(cat) + '" data-sub="">' + esc(cat) + '</a>';
      var parts = sub ? sub.split(" / ") : [];
      parts.forEach(function (p, i) {
        h += '<span class="sep">›</span><a data-go="' + esc(cat) + '" data-sub="' + esc(parts.slice(0, i + 1).join(" / ")) + '">' + esc(clean(p)) + '</a>';
      });
    }
    $("libCrumb").innerHTML = h;
    if ($("libSub").value !== sub.split(" / ")[0]) { renderSub(); }
  }
  $("libCrumb").addEventListener("click", function (ev) {
    if (ev.target.closest("[data-up]")) { up(); return; }
    var a = ev.target.closest("a[data-go]");
    if (!a) { return; }
    cat = a.dataset.go; sub = a.dataset.sub || ""; special = "";
    renderCats(); render(true);
  });
  function up() {
    if (special) { special = ""; }
    else if (sub) { var p = sub.split(" / "); p.pop(); sub = p.join(" / "); }
    else { cat = ""; }
    renderCats(); render(true);
  }
  function openDir(name) { sub = sub ? sub + " / " + name : name; render(true); }
  var TYPE_OK = { fx: { fx: 1, afx: 1, qa: 1 }, tr: { tr: 1, atr: 1 } };
  function typeOk(a) { var t = $("libType").value; return !t || (TYPE_OK[t] ? !!TYPE_OK[t][a.type] : a.type === t); }

  /* ---------- list (virtual) ---------- */
  function buildView() {
    var q = $("libSearch").value.toLowerCase().trim().split(/\s+/).filter(Boolean);
    var ty = $("libType").value;
    if (special === "fav") { return assets.filter(function (a) { return favs[a.path] && typeOk(a) && match(a, q); }); }
    if (special === "recent") {
      var by = {};
      assets.forEach(function (a) { by[a.path] = a; });
      return recent.map(function (p) { return by[p]; }).filter(function (a) { return a && typeOk(a) && match(a, q); });
    }
    if (q.length || ty) {
      /* search inside the current folder (or everything at the top) */
      var pre = sub + " / ";
      var hits = assets.filter(function (a) {
        if (cat && a.cat !== cat) { return false; }
        if (sub && a.sub !== sub && a.sub.indexOf(pre) !== 0) { return false; }
        return typeOk(a) && match(a, q);
      });
      var w = q[0] || "";
      hits.sort(function (x, y) {
        var xs = x.name.toLowerCase().indexOf(w) === 0 ? 0 : 1, ys = y.name.toLowerCase().indexOf(w) === 0 ? 0 : 1;
        return xs - ys || collator.compare(x.name, y.name);
      });
      return hits;
    }
    if (!cat) {
      return catNames().map(function (n) { return { dir: n, count: catCount[n], top: true }; });
    }
    var nd = tree[cat + "\u0000" + sub] || { dirs: {}, files: [] };
    var dirs = Object.keys(nd.dirs).sort(collator.compare).map(function (n) { return { dir: n, count: nd.dirs[n] }; });
    return dirs.concat(nd.files);
  }
  function match(a, q) {
    for (var i = 0; i < q.length; i++) { if (a.key.indexOf(q[i]) < 0) { return false; } }
    return true;
  }

  var list = $("libList"), spacer = $("libSpacer"), drawn = { from: -1, to: -1 };
  function render(resetSel) {
    view = buildView();
    if (resetSel) { selIdx = view.length ? 0 : -1; list.scrollTop = 0; }
    else { selIdx = Math.min(selIdx, view.length - 1); }
    spacer.style.height = Math.max(view.length * ROW, 1) + "px";
    drawn = { from: -1, to: -1 };
    draw();
    renderCrumb();
    var nFiles = view.filter(function (r) { return !r.dir; }).length, nDirs = view.length - nFiles;
    $("libCount").textContent = !view.length ? (roots.length ? "Nothing here" : "Add a library folder with ⚙") :
      (nDirs ? nDirs + " folder" + (nDirs > 1 ? "s" : "") : "") + (nDirs && nFiles ? " · " : "") + (nFiles ? nFiles + " item" + (nFiles > 1 ? "s" : "") : "");
    if (!view.length) { spacer.innerHTML = '<p class="hint" style="padding:10px">' + ($("libSearch").value ? "No matches. Try fewer words." : (special === "fav" ? "Star (★) assets to keep them here." : "Nothing here yet.")) + '</p>'; }
  }
  function rowHTML(r, i) {
    var cls = "li" + (i === selIdx ? " sel" : "") + (r.dir ? " dir" : "") + (cur && r === cur && playing() ? " playing" : "");
    var top = "top:" + (i * ROW) + "px";
    if (r.dir) {
      return '<div class="' + cls + '" style="' + top + '" data-i="' + i + '"><span class="ty">' + (r.top ? (ICON[typeIcon(r.dir)] || "▤") : "▸") + '</span>' +
        '<span class="nm"><b>' + esc(r.top ? r.dir : clean(r.dir)) + '</b></span><span class="cnt">' + r.count + '</span><span class="chev">›</span></div>';
    }
    var where = (special || $("libSearch").value.trim() || $("libType").value) ? '<small>' + esc(r.cat + (r.sub ? " / " + cleanPath(r.sub) : "")) + '</small>' : "";
    return '<div class="' + cls + '" style="' + top + '" data-i="' + i + '"' + ' draggable="true"' + (FILE_TYPES[r.type] ? ' title="Drag to the timeline · double-click to add"' : ' title="Drag onto the timeline, double-click or ↵ — applies to selected clips or the clip under the playhead"') + '>' +
      '<span class="ty t-' + r.type + '">' + ICON[r.type] + '</span>' +
      '<span class="nm"><b>' + esc(r.name) + '</b>' + where + '</span>' +
      '<span class="st' + (favs[r.path] ? " on" : "") + '" data-star="' + i + '" title="Favourite">★</span>' +
      '<button class="add" data-add="' + i + '" title="Add (↵)">+</button></div>';
  }
  function typeIcon(c) {
    return { "SFX": "a", "Music": "a", "Overlays": "v", "Footage": "v", "Backgrounds": "v", "Transitions": "tr", "Titles": "t", "Motion Graphics": "t",
      "Images": "i", "LUTs": "l", "Effects": "p", "Presets": "p", "Deck FX": "p", "Projects": "j", "Guides": "g", "Premiere Effects": "fx",
      "Premiere Transitions": "tr", "Quick Actions": "qa", "Downloads": "v" }[c];
  }
  function draw() {
    if (!view.length) { return; }
    var h = list.clientHeight || 300, from = Math.max(0, Math.floor(list.scrollTop / ROW) - 6), to = Math.min(view.length, Math.ceil((list.scrollTop + h) / ROW) + 6);
    if (from === drawn.from && to === drawn.to) { return; }
    drawn = { from: from, to: to };
    var html = "";
    for (var i = from; i < to; i++) { html += rowHTML(view[i], i); }
    spacer.innerHTML = html;
  }
  var raf = 0;
  list.addEventListener("scroll", function () { if (!raf) { raf = requestAnimationFrame(function () { raf = 0; draw(); }); } });
  window.addEventListener("resize", function () { drawn = { from: -1, to: -1 }; draw(); });

  function redrawRow(i) {
    if (i < drawn.from || i >= drawn.to || !view[i]) { return; }
    var old = spacer.querySelector('.li[data-i="' + i + '"]');
    if (!old) { return; }
    var t = document.createElement("div");
    t.innerHTML = rowHTML(view[i], i);
    spacer.replaceChild(t.firstChild, old);
  }
  function select(i, scroll, autoPreview) {
    if (!view.length) { return; }
    var prev = selIdx;
    selIdx = Math.max(0, Math.min(view.length - 1, i));
    redrawRow(prev); redrawRow(selIdx);
    if (scroll) {
      var y = selIdx * ROW;
      if (y < list.scrollTop) { list.scrollTop = y; }
      else if (y + ROW > list.scrollTop + list.clientHeight) { list.scrollTop = y + ROW - list.clientHeight; }
      draw();
    }
    if (autoPreview && view[selIdx] && !view[selIdx].dir) { preview(view[selIdx]); }
  }

  /* ---------- preview placement (⚙ › Library preview) ---------- */
  var body = $("libBody"), pvPos = load("ed.pvPos", "auto"), autoplay = load("ed.pvAutoplay", true);
  function layout() {
    var pos = pvPos;
    if (pos === "auto") { pos = ($("lib").clientWidth || window.innerWidth) >= 520 ? "right-auto" : "bottom-auto"; }
    var cls = "pv-" + pos;
    if (body.className !== cls) { body.className = cls; }
    var right = /^right/.test(pos);
    if (!cur) {
      pv.hidden = !right;
      if (right) { pv.innerHTML = '<span class="hint" style="margin:0">Select something to preview it here.</span>'; }
    }
    drawn = { from: -1, to: -1 }; draw();
  }
  function setPos(p) {
    pvPos = p; save("ed.pvPos", p);
    document.querySelectorAll("#pvPos button").forEach(function (b) { b.classList.toggle("on", b.dataset.pos === p); });
    layout();
  }
  document.querySelectorAll("#pvPos button").forEach(function (b) { b.onclick = function () { setPos(b.dataset.pos); }; });
  var apBox = $("pvAutoplay");
  if (apBox) { apBox.checked = autoplay; apBox.onchange = function () { autoplay = apBox.checked; save("ed.pvAutoplay", autoplay); }; }
  if (window.ResizeObserver) { new ResizeObserver(function () { layout(); }).observe($("lib")); }

  /* ---------- preview ---------- */
  var player = new Audio(), cur = null, pv = $("libPreview");
  player.preload = "auto";
  function playing() { return cur && cur.type === "a" && !player.paused; }
  player.addEventListener("timeupdate", function () {
    var bar = pv.querySelector(".pv-bar i");
    if (bar && player.duration) { bar.style.width = (100 * player.currentTime / player.duration) + "%"; }
  });
  ["play", "pause", "ended"].forEach(function (e) {
    player.addEventListener(e, function () {
      var b = pv.querySelector("[data-pv=play]");
      if (b) { b.textContent = player.paused ? "▶" : "❚❚"; }
      var i = view.indexOf(cur);
      if (i >= 0) { redrawRow(i); }
    });
  });
  player.addEventListener("error", function () { if (cur && cur.type === "a") { setHint("This audio format can't play in the panel — it still adds to the timeline."); } });
  function setHint(t) { var m = pv.querySelector(".pv-media"); if (m) { m.innerHTML = '<span class="hint">' + t + '</span>'; } }

  function preview(a) {
    stopMedia();
    cur = a;
    pv.hidden = false;
    var top = '<div class="pv-top"><span class="ty t-' + a.type + '" style="width:24px;height:24px;border-radius:7px;display:grid;place-items:center;font-size:11px;font-weight:700">' + ICON[a.type] + '</span>' +
      (a.type === "a" ? '<button class="pv-btn" data-pv="play" title="Play / pause (Space)">❚❚</button>' : "") +
      '<b title="' + esc(a.path || a.name) + '">' + esc(a.name) + '</b>' +
      '<button class="pv-btn go" data-pv="add" title="Add (↵)">+</button><button class="pv-btn" data-pv="close" title="Close (Esc)">✕</button></div>';
    var body = "";
    if (a.type === "a") { body = '<div class="pv-bar" data-pv="seek"><i></i></div>'; }
    else if (a.type === "v") { body = '<div class="pv-media"><video autoplay muted loop playsinline src="' + fileURL(a.path) + '"></video></div>'; }
    else if (a.type === "i") { body = '<div class="pv-media"><img src="' + fileURL(a.path) + '"></div>'; }
    else { body = '<div class="pv-media"></div>'; }
    pv.innerHTML = top + body;
    var media = pv.querySelector(".pv-media");
    if (a.type === "a") { player.src = fileURL(a.path); player.play().catch(function () {}); }
    else if (a.type === "v") {
      var v = media.querySelector("video");
      v.onerror = function () { setHint("This format can't preview in the panel — it still adds to the timeline."); };
    }
    else if (a.type === "l") { lutPreview(a, media); }
    else if (a.type === "g") { ED.guides.preview(a, media); }
    else if (a.type === "p") {
      try {
        var pre = JSON.parse(fs.readFileSync(a.path, "utf8"));
        var fx = (pre.comps || []).filter(function (c) { return ["Opacity", "Motion", "Volume", "Channel Volume", "Panner"].indexOf(c.name) < 0; }).map(function (c) { return c.name; });
        var note = (pre.kind === "a" ? "Audio" : "Video") + ' preset · ' + (fx.length ? esc(fx.join(", ")) : "Motion / Opacity") + '.';
        if (pre.kind !== "a" && ED.fastPreview) { ED.fastPreview.fx(a, media, note); }
        else { media.innerHTML = '<span class="hint">' + note + ' Select clips, then ＋.</span>'; }
      } catch (e) { media.innerHTML = '<span class="hint">Unreadable preset file.</span>'; }
    }
    else if (a.type === "j") {
      var st = null; try { st = fs.statSync(a.path); } catch (e) {}
      media.innerHTML = '<span class="hint">Reusable project' + (st ? " · " + (st.size / 1048576).toFixed(1) + " MB" : "") + '. ＋ imports it into its own bin.</span>';
    }
    else if (a.type === "t") { media.innerHTML = '<span class="hint">Motion Graphics template — ＋ adds it at the playhead.</span>'; }
    else {
      var desc = esc(a.desc || ((a.type === "tr" || a.type === "atr") ? "Premiere transition — adds to the nearest cut or the selected clips." : "Premiere effect — applies to the selected clips."));
      if (ED.fastPreview && (a.type === "fx" || a.type === "tr")) { ED.fastPreview.fx(a, media, desc); }
      else { media.innerHTML = '<span class="hint">' + desc + '</span>'; }
    }
  }
  function stopMedia() {
    try { player.pause(); } catch (e) {}
    var v = pv.querySelector("video"); if (v) { v.pause(); v.removeAttribute("src"); v.load(); }
  }
  function closePreview() { stopMedia(); var was = cur; cur = null; pv.innerHTML = ""; layout(); var i = view.indexOf(was); if (i >= 0) { redrawRow(i); } }
  pv.addEventListener("click", function (ev) {
    var b = ev.target.closest("[data-pv]");
    if (!b || !cur) { return; }
    var k = b.dataset.pv;
    if (k === "play") { if (player.paused) { player.play(); } else { player.pause(); } }
    else if (k === "add") { add(cur); }
    else if (k === "close") { closePreview(); }
    else if (k === "seek" && player.duration) {
      var r = b.getBoundingClientRect();
      player.currentTime = player.duration * Math.max(0, Math.min(1, (ev.clientX - r.left) / r.width));
      if (player.paused) { player.play(); }
    }
  });
  function togglePreview(a) {
    if (cur === a && a.type === "a") { if (player.paused) { player.play(); } else { player.pause(); } return; }
    preview(a);
  }

  /* ---------- add to timeline ---------- */
  function remember(a) {
    if (!a.path) { return; }
    recent = [a.path].concat(recent.filter(function (p) { return p !== a.path; })).slice(0, 60);
    save("ed.libRecent", recent);
  }
  function add(a) {
    if (!a || a.dir) { return; }
    if (a.type === "v") { stopMedia(); }
    var done = function () { remember(a); };
    if (a.type === "l") {
      installLuts([a], function (fresh) {
        ED.run("videoEffect", "Lumetri Color", null, function () {
          done();
          ED.setStatus(fresh ? "LUT installed + Lumetri added. Restart Premiere once, then pick \"" + a.name + "\" in Lumetri › Creative › Look"
            : "Lumetri Color added — pick \"" + a.name + "\" in Creative › Look (or Basic › Input LUT)", "ok");
        });
      });
      return;
    }
    if (a.type === "g") { ED.guides.add(a, done); return; }
    if (a.type === "j") { ED.run("importProject", a.path, null, done); return; }
    if (a.type === "fx") { ED.run("videoEffect", a.name, null, done); return; }
    if (a.type === "afx") { ED.run("audioEffect", a.name, null, done); return; }
    if (a.type === "tr" || a.type === "atr") { ED.run("transition", [a.name, "both", "0.5", a.type === "atr" ? "a" : "v"].join("|"), null, done); return; }
    if (a.type === "qa") { ED.run(a.fn, a.arg, null, done); return; }
    if (a.type === "p") {
      var json;
      try { json = fs.readFileSync(a.path, "utf8"); } catch (e) { ED.setStatus("Can't read preset file.", "err"); return; }
      ED.run("applyPreset", json, null, done);
    }
    else if (a.type === "t") { ED.run("placeMogrt", a.path, null, done); }
    else if (a.type === "a" && $("libMono") && $("libMono").checked) {
      toMono(a.path, function (p) { ED.run("placeAsset", [p, a.cat, a.type, $("libTrack").value].join("|"), null, done); });
    }
    else { ED.run("placeAsset", [a.path, a.cat, a.type, $("libTrack").value].join("|"), null, done); }
  }

  /* Mono: Premiere's script API can't change a clip's channel format, so make a mono copy (once, cached) and place that */
  var MONO_DIR = pathMod.join(window.EDP.confDir, "Mono");
  function toMono(src, cb) {
    if (!FFMPEG) { ED.setStatus("Mono needs ffmpeg: " + window.EDP.installHint("ffmpeg"), "err"); cb(src); return; }
    var st; try { st = fs.statSync(src); } catch (e) { cb(src); return; }
    var key = req("crypto").createHash("md5").update(src + "|" + st.size + "|" + st.mtimeMs).digest("hex").slice(0, 10);
    var out = pathMod.join(MONO_DIR, pathMod.basename(src).replace(/\.[^.]+$/, "") + " (mono " + key + ").wav");
    if (fs.existsSync(out)) { cb(out); return; }
    try { fs.mkdirSync(MONO_DIR, { recursive: true }); } catch (e) {}
    ED.setStatus("Making a mono copy…");
    cpx.execFile(FFMPEG, ["-v", "error", "-y", "-i", src, "-vn", "-ac", "1", "-c:a", "pcm_s24le", out], function (err) {
      if (err) { ED.setStatus("Couldn't make a mono copy — placing the original.", "err"); cb(src); return; }
      cb(out);
    });
  }

  /* ---------- mouse + keyboard ---------- */
  list.addEventListener("click", function (ev) {
    var t = ev.target;
    if (t.dataset.add) { add(view[+t.dataset.add]); return; }
    if (t.dataset.star) {
      var a = view[+t.dataset.star];
      if (favs[a.path]) { delete favs[a.path]; } else { favs[a.path] = 1; }
      save("ed.libFavs", favs);
      t.classList.toggle("on", !!favs[a.path]);
      return;
    }
    var row = t.closest(".li");
    if (!row) { return; }
    var i = +row.dataset.i, r = view[i];
    if (r.dir) { if (r.top) { cat = r.dir; sub = ""; renderCats(); render(true); } else { openDir(r.dir); } return; }
    select(i);
    togglePreview(r);
    list.focus();
  });
  list.addEventListener("dblclick", function (ev) {
    var row = ev.target.closest(".li");
    if (row && !ev.target.dataset.add && !ev.target.dataset.star && !view[+row.dataset.i].dir) { add(view[+row.dataset.i]); }
  });

  function keys(ev) {
    var r = view[selIdx];
    if (ev.key === "ArrowDown") { select(selIdx + 1, true, autoplay && cur && !(view[selIdx + 1] || {}).dir); ev.preventDefault(); }
    else if (ev.key === "ArrowUp") { select(selIdx - 1, true, autoplay && cur && !(view[selIdx - 1] || {}).dir); ev.preventDefault(); }
    else if (ev.key === "ArrowRight" && r && r.dir) { openRow(r); ev.preventDefault(); }
    else if ((ev.key === "ArrowLeft" || (ev.key === "Backspace" && ev.target !== $("libSearch"))) && (cat || special)) { up(); ev.preventDefault(); }
    else if (ev.key === "Enter" && r) { if (r.dir) { openRow(r); } else { add(r); } ev.preventDefault(); }
    else if (ev.key === "Escape") { if ($("libSearch").value) { $("libSearch").value = ""; render(true); } else { closePreview(); } }
    else if (ev.key === " " && ev.target !== $("libSearch") && r && !r.dir) { togglePreview(r); ev.preventDefault(); }
  }
  function openRow(r) { if (r.top) { cat = r.dir; sub = ""; renderCats(); render(true); } else { openDir(r.dir); } }
  list.addEventListener("keydown", keys);
  $("libSearch").addEventListener("keydown", function (ev) {
    if (ev.key === "ArrowDown" || ev.key === "ArrowUp" || ev.key === "Enter" || ev.key === "Escape") { keys(ev); }
    else if (ev.key === "Backspace" && !$("libSearch").value && (cat || special)) { up(); ev.preventDefault(); }
  });
  var searchTimer;
  $("libSearch").addEventListener("input", function () { clearTimeout(searchTimer); searchTimer = setTimeout(function () { render(true); }, 90); });
  ED.focusSearch = function () { ED.showTab("lib"); $("libSearch").focus(); $("libSearch").select(); };

  /* Drag out of the panel:
     · files (sounds, video, images, templates) → Premiere imports them where you drop
     · effects, transitions, presets, Deck FX, LUTs, quick actions → applied when you
       let go over Premiere: to the selected clips, or the clip under the playhead
       (transitions: the cut nearest the playhead). */
  var dragItem = null;
  list.addEventListener("dragstart", function (ev) {
    var row = ev.target.closest && ev.target.closest(".li");
    var a = row && view[+row.dataset.i];
    if (!a || a.dir) { ev.preventDefault(); return; }
    dragItem = a;
    ev.dataTransfer.effectAllowed = "copy";
    if (FILE_TYPES[a.type]) {
      ev.dataTransfer.setData("com.adobe.cep.dnd.file.0", a.path);
      ev.dataTransfer.setData("text/uri-list", fileURL(a.path));
      ev.dataTransfer.setData("text/plain", a.path);
      remember(a);
    } else {
      ev.dataTransfer.setData("text/x-editdeck", a.name);
      ED.setStatus("Let go over the timeline to apply " + a.name + " (selected clips, or the clip under the playhead)", "ok");
    }
  });
  list.addEventListener("dragend", function (ev) {
    var a = dragItem;
    dragItem = null;
    if (!a || FILE_TYPES[a.type]) { return; }
    var outside = ev.clientX < 0 || ev.clientY < 0 || ev.clientX > window.innerWidth || ev.clientY > window.innerHeight ||
      (ev.screenX === 0 && ev.screenY === 0);
    if (outside) { add(a); } else { ED.setStatus("Drag it out onto the timeline to apply — or double-click / ↵", "ok"); }
  });

  /* stop sound when leaving the tab */
  document.querySelectorAll("nav button").forEach(function (b) { b.addEventListener("click", function () { if (b.dataset.tab !== "lib") { stopMedia(); } }); });

  /* track choices */
  var opts = '<option value="auto">Auto</option>';
  for (var i = 1; i <= 12; i++) { opts += '<option value="v' + i + '">V' + i + '</option>'; }
  for (i = 1; i <= 16; i++) { opts += '<option value="a' + i + '">A' + i + '</option>'; }
  $("libTrack").innerHTML = opts;

  /* ---------- settings: folders ---------- */
  function renderRoots() {
    $("libRoots").innerHTML = roots.map(function (r, i) {
      return '<div class="root"><span>' + esc(r) + '</span><i data-rm="' + i + '" title="Remove">×</i></div>';
    }).join("") || '<p class="hint">No folders yet.</p>';
  }
  $("libRoots").addEventListener("click", function (ev) {
    if (ev.target.dataset.rm === undefined) { return; }
    roots.splice(+ev.target.dataset.rm, 1);
    save("ed.libRoots", roots);
    renderRoots(); watchRoots(); rescan();
  });
  $("libSettingsBtn").onclick = function () { $("libSettings").hidden = !$("libSettings").hidden; };
  $("libRescan").onclick = function () { lastSig = ""; rescan(); };
  $("libAddRoot").onclick = function () {
    var r = window.cep && window.cep.fs ? window.cep.fs.showOpenDialogEx(false, true, "Choose an assets folder") : null;
    var p = r && r.data && r.data[0];
    if (!p) { return; }
    p = decodeURIComponent(p.replace(/^file:\/\//, ""));
    if (roots.indexOf(p) < 0) { roots.push(p); save("ed.libRoots", roots); }
    renderRoots(); watchRoots(); rescan();
  };

  /* ---------- save preset ---------- */
  function openPresetSave() {
    if (!roots.length) { ED.setStatus("Add a library folder first (⚙).", "err"); return; }
    ED.showTab("lib");
    $("presetSaveRow").hidden = false;
    $("presetName").focus();
  }
  function savePreset() {
    var name = $("presetName").value.trim().replace(/[\/\\:*?"<>|]/g, "-");
    if (!name) { ED.setStatus("Give the preset a name.", "err"); return; }
    ED.run("capturePreset", "", function (json) {
      var dir = pathMod.join(roots[0], "Presets"), existed;
      try {
        fs.mkdirSync(dir, { recursive: true });
        var file = pathMod.join(dir, name + ".edpreset");
        existed = fs.existsSync(file);
        fs.writeFileSync(file, json, "utf8");
      } catch (e) { ED.setStatus("Couldn't save preset: " + e.message, "err"); return; }
      $("presetName").value = "";
      $("presetSaveRow").hidden = true;
      ED.setStatus((existed ? "Updated" : "Saved") + ' preset "' + name + '"', "ok");
      cat = "Presets"; sub = ""; special = ""; $("libSearch").value = "";
      rescan();
    });
  }
  $("presetSaveBtn").onclick = openPresetSave;
  $("presetSaveGo").onclick = savePreset;
  $("presetName").addEventListener("keydown", function (ev) {
    if (ev.key === "Enter") { savePreset(); ev.preventDefault(); }
    if (ev.key === "Escape") { $("presetSaveRow").hidden = true; }
  });
  ED.openPresetSave = openPresetSave;

  /* ---------- save the open sequence as a reusable project ---------- */
  $("projSaveBtn").onclick = function () { $("projSaveRow").hidden = !$("projSaveRow").hidden; if (!$("projSaveRow").hidden) { $("projName").focus(); } };
  function saveProject() {
    var name = $("projName").value.trim().replace(/[\/\\:*?"<>|]/g, "-");
    if (!name) { ED.setStatus("Name the project template.", "err"); return; }
    if (!roots.length) { ED.setStatus("Add a library folder first (⚙).", "err"); return; }
    var dir = pathMod.join(roots[0], "Projects");
    try { fs.mkdirSync(dir, { recursive: true }); } catch (e) {}
    ED.run("saveSequenceProject", pathMod.join(dir, name + ".prproj"), null, function () {
      $("projName").value = ""; $("projSaveRow").hidden = true;
      cat = "Projects"; sub = ""; rescan();
    });
  }
  $("projSaveGo").onclick = saveProject;
  $("projName").addEventListener("keydown", function (ev) { if (ev.key === "Enter") { saveProject(); } if (ev.key === "Escape") { $("projSaveRow").hidden = true; } });

  /* ---------- Premiere built-ins + quick actions ---------- */
  var QUICK = [
    ["Motion Blur 180°", "motionBlur", "180", "Adds Transform with a 180° shutter. Animate Transform's Position/Scale/Rotation to see the blur."],
    ["Motion Blur 360° (strong)", "motionBlur", "360", "Adds Transform with a 360° shutter for heavy blur on fast moves."],
    ["Punch in 110%", "motion", "scaleMul|1.1", "Scales the selected clips up by 10%."],
    ["Reset scale 100%", "motion", "scale|100", "Sets Motion > Scale back to 100."],
    ["Flip horizontal", "videoEffect", "Horizontal Flip", "Mirrors the selected clips."]
  ];
  function mk(type, name, c, s, extra) {
    var o = { path: "builtin:" + type + ":" + name, name: name, type: type, cat: c, sub: s, key: (name + " " + c + " " + s).toLowerCase() };
    for (var k in extra || {}) { o[k] = extra[k]; }
    return o;
  }
  function loadBuiltins() {
    ED.run("listEffects", "", function (res) {
      var p = res.split("^"), sp = function (s) { return s ? s.split("~") : []; }, b = [];
      QUICK.forEach(function (q) { b.push(mk("qa", q[0], "Quick Actions", "", { fn: q[1], arg: q[2], desc: q[3] })); });
      sp(p[0]).forEach(function (n) { b.push(mk("fx", n, "Premiere Effects", "Video")); });
      sp(p[1]).forEach(function (n) { b.push(mk("afx", n, "Premiere Effects", "Audio")); });
      sp(p[2]).forEach(function (n) { b.push(mk("tr", n, "Premiere Transitions", "Video")); });
      sp(p[3]).forEach(function (n) { b.push(mk("atr", n, "Premiere Transitions", "Audio")); });
      if (ED.guides) { b = b.concat(ED.guides.items()); }
      b.sort(function (x, y) { return collator.compare(x.name, y.name); });
      builtins = b;
      setFiles(files);
    });
  }

  /* refresh when the panel regains focus (at most every 60 s), in case a watch event was missed */
  var lastFocusScan = Date.now();
  window.addEventListener("focus", function () {
    if (Date.now() - lastFocusScan > 60000) { lastFocusScan = Date.now(); rescan(true); }
  });

  ED.libRoots = function () { return roots.slice(); };
  ED.libItems = function () { return assets; };
  ED.libAdd = add;
  ED.toMono = toMono;
  if ($("libMono")) {
    try { $("libMono").checked = localStorage.getItem("ed.libMono") === "1"; } catch (e) {}
    $("libMono").onchange = function () { try { localStorage.setItem("ed.libMono", $("libMono").checked ? "1" : "0"); } catch (e) {} };
  }
  ED.libRescan = function (quiet) { rescan(quiet); };

  renderRoots();
  setPos(pvPos);
  loadCache();
  renderCats();
  render(true);
  setTimeout(function () { watchRoots(); rescan(true); }, 50);
  loadBuiltins();
})();
