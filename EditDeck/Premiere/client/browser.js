/* Edit Deck Browser — a Finder-style file browser in its own dockable Premiere panel.
   Pinned folders in the sidebar, list / icon views with thumbnails, quick preview,
   drag to the timeline or Project panel, double-click to add at the playhead. */
(function () {
  var $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  var cep = window.__adobe_cep__;
  function setStatus(m, k) { var s = $("status"); s.textContent = m; s.className = k || ""; }
  if (!req || !window.EDP) { setStatus("Open this panel inside Premiere Pro.", "err"); return; }
  var fs = req("fs"), pathMod = req("path"), os = req("os"), cp = req("child_process"), crypto = req("crypto");
  var EDP = window.EDP, HOME = os.homedir();

  /* ---------- host calls ---------- */
  function run(fn, arg, cb) {
    if (!cep) { setStatus("Open this panel inside Premiere Pro.", "err"); return; }
    cep.evalScript("ed_run(" + JSON.stringify(fn) + "," + JSON.stringify(String(arg == null ? "" : arg)) + ")", function (res) {
      res = String(res || ""); var i = res.indexOf("|"), ok = res.slice(0, i) === "OK", msg = i >= 0 ? res.slice(i + 1) : (res || "No response from Premiere");
      if (cb && ok) { cb(msg); return; }
      setStatus(msg, ok ? "ok" : "err");
    });
  }

  /* ---------- settings (a file, shared with nothing else) ---------- */
  var CONF = pathMod.join(EDP.confDir, "browser.json"), conf = {};
  try { conf = JSON.parse(fs.readFileSync(CONF, "utf8")); } catch (e) {}
  var lib = "";
  try { lib = JSON.parse(fs.readFileSync(pathMod.join(EDP.confDir, "config.json"), "utf8")).libraryRoot || ""; } catch (e) {}
  function isDir(p) { try { return fs.statSync(p).isDirectory(); } catch (e) { return false; } }
  if (!conf.pins) { conf.pins = []; }
  /* the old Finder-style defaults (Downloads, Desktop, Movies, the library, its Bin) are now in Projects / Deck library */
  if (!conf.v2) {
    var oldDef = [lib && pathMod.join(lib, "Bin"), lib, pathMod.join(HOME, "Downloads"), pathMod.join(HOME, "Desktop"), EDP.videos];
    conf.pins = conf.pins.filter(function (p) { return oldDef.indexOf(p) < 0; });
    conf.v2 = 1;
  }
  conf.open = conf.open || {};
  conf.view = conf.view || "list"; conf.sort = conf.sort || "name"; conf.dir = conf.dir || 1;
  function save() { try { fs.mkdirSync(EDP.confDir, { recursive: true }); fs.writeFileSync(CONF, JSON.stringify(conf, null, 1)); } catch (e) {} }

  /* ---------- kinds ---------- */
  var K = { v: "mp4 mov m4v mxf avi webm mkv mts m2ts mpg 3gp r3d braw", a: "wav mp3 aif aiff m4a aac flac ogg", i: "png jpg jpeg gif tif tiff psd bmp webp heic svg exr",
    t: "mogrt aegraphic", l: "cube 3dl look", pdf: "pdf", p: "prproj" };
  var EXT = {};
  Object.keys(K).forEach(function (k) { K[k].split(" ").forEach(function (x) { EXT[x] = k; }); });
  var KIND_NAME = { v: "Video", a: "Audio", i: "Image", t: "Template", l: "LUT", pdf: "PDF", p: "Premiere project", d: "Folder", s: "Sequence", b: "Bin" };
  function kindOf(name) { return EXT[(name.split(".").pop() || "").toLowerCase()] || "f"; }
  function placeable(k) { return k === "v" || k === "a" || k === "i"; }

  /* ---------- state ---------- */
  var cwd = conf.last && isDir(conf.last) ? conf.last : (conf.pins[0] || HOME);
  var back = [], fwd = [], items = [], shown = [], sel = {}, anchor = -1, watcher = null;

  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function fmtSize(b) { return b == null ? "--" : b > 1e9 ? (b / 1e9).toFixed(1) + " GB" : b > 1e6 ? (b / 1e6).toFixed(1) + " MB" : b > 1e3 ? Math.round(b / 1e3) + " KB" : b + " B"; }
  function fmtDate(t) {
    var d = new Date(t), now = new Date(), hm = d.toTimeString().slice(0, 5);
    if (d.toDateString() === now.toDateString()) { return "Today at " + hm; }
    var y = new Date(now - 864e5);
    if (d.toDateString() === y.toDateString()) { return "Yesterday at " + hm; }
    return d.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" }) + " at " + hm;
  }

  /* ---------- read a folder ---------- */
  function load() {
    var names = [];
    try { names = fs.readdirSync(cwd); } catch (e) { setStatus("Can't open " + cwd + ": " + e.code, "err"); }
    items = [];
    names.forEach(function (n) {
      if (n.charAt(0) === "." || n === "_Cache" || /\.(part|edtmp\.mp4)$/.test(n) || n === "Icon\r") { return; }
      var p = pathMod.join(cwd, n), st;
      try { st = fs.statSync(p); } catch (e) { return; }
      var d = st.isDirectory() && !/\.(app|prproj|fcpbundle)$/i.test(n);
      items.push({ name: n, path: p, dir: d, size: d ? null : st.size, mtime: st.mtimeMs, k: d ? "d" : kindOf(n) });
    });
    conf.last = cwd; save();
    watch();
    draw();
  }
  function watch() {
    if (watcher) { try { watcher.close(); } catch (e) {} }
    var t = null;
    try { watcher = fs.watch(cwd, function () { clearTimeout(t); t = setTimeout(function () { if (pview || searching) { return; } var keep = Object.keys(sel); load(); keep.forEach(function (p) { sel[p] = 1; }); draw(); }, 400); }); } catch (e) { watcher = null; }
  }
  function go(p, noHist) {
    if (!isDir(p)) { setStatus("Folder not found (is the drive connected?)", "err"); return; }
    if (!noHist && p !== cwd) { back.push(cwd); fwd = []; }
    cwd = p; sel = {}; anchor = -1; $("q").value = ""; if ($("sq")) { $("sq").value = ""; } searching = ""; pview = null;
    hidePv(); load(); $("list").scrollTop = 0; $("list").focus();
  }

  /* ---------- draw ---------- */
  function sorted() {
    var q = $("q").value.trim().toLowerCase(), s = conf.sort, d = conf.dir;
    var arr = items.filter(function (it) { return !q || it.name.toLowerCase().indexOf(q) >= 0; });
    arr.sort(function (a, b) {
      if (a.dir !== b.dir && s === "name") { return a.dir ? -1 : 1; }
      var x = s === "date" ? a.mtime - b.mtime : s === "size" ? (a.size || 0) - (b.size || 0) : s === "kind" ? (KIND_NAME[a.k] || "File").localeCompare(KIND_NAME[b.k] || "File") : 0;
      if (!x) { x = a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" }); }
      return x * d;
    });
    return arr;
  }
  function icon(it) {
    if (it.k === "d") { return '<span class="ic d"><svg class="i" style="color:#5aa9ff"><use href="#i-folder"/></svg></span>'; }
    if (it.k === "b") { return '<span class="ic d"><svg class="i" style="color:#b18cff"><use href="#i-folder"/></svg></span>'; }
    var lbl = { v: "VID", a: "AUD", i: "IMG", t: "MGT", l: "LUT", pdf: "PDF", p: "PR", s: "SEQ" }[it.k] || (it.name.split(".").pop() || "").slice(0, 3).toUpperCase();
    return '<span class="ic ' + (it.k === "p" ? "t" : it.k) + '">' + esc(lbl) + "</span>";
  }
  function draw() {
    shown = sorted();
    var L = $("list");
    L.className = conf.view === "grid" ? "grid" : "";
    var arrow = function (k) { return conf.sort === k ? (conf.dir > 0 ? " ▴" : " ▾") : ""; };
    var h = '<div class="hdr"><div class="c-name" data-sort="name">Name' + arrow("name") + '</div><div class="c-date" data-sort="date">Date Modified' + arrow("date") +
      '</div><div class="c-size" data-sort="size">Size' + arrow("size") + '</div><div class="c-kind" data-sort="kind">Kind' + arrow("kind") + "</div></div>";
    if (!shown.length) { h += '<div class="empty">' + ($("q").value ? "No matches" : "Empty folder") + "</div>"; }
    shown.forEach(function (it, i) {
      var s = sel[it.path] ? " sel" : "";
      if (conf.view === "grid") {
        h += '<div class="g' + s + '" data-i="' + i + '" draggable="true" title="' + esc(it.name) + '"><div class="th" data-th="' + i + '">' +
          (it.k === "d" ? '<svg class="i"><use href="#i-folder"/></svg>' : "<b>" + esc((KIND_NAME[it.k] || (it.name.split(".").pop() || "file").toUpperCase())) + "</b>") +
          "</div><span>" + esc(it.name) + "</span></div>";
      } else {
        h += '<div class="r' + s + '" data-i="' + i + '" draggable="true"><div class="c-name">' + icon(it) + "<span>" + esc(it.name) + '</span></div><div class="c-date">' + fmtDate(it.mtime) +
          '</div><div class="c-size">' + (it.dir ? "--" : fmtSize(it.size)) + '</div><div class="c-kind">' + (it.proj ? esc(it.proj) : (KIND_NAME[it.k] || "Document")) + "</div></div>";
      }
    });
    L.innerHTML = h;
    if (conf.view === "grid") { thumbs(); }
    $("title").textContent = searching ? "Search: " + searching : pview ? "Premiere › " + pview.name : (pathMod.basename(cwd) || cwd);
    $("bBack").disabled = !back.length; $("bFwd").disabled = !fwd.length; $("bUp").disabled = pathMod.dirname(cwd) === cwd;
    $("vList").classList.toggle("on", conf.view !== "grid"); $("vGrid").classList.toggle("on", conf.view === "grid");
    $("bPin").classList.toggle("on", conf.pins.indexOf(cwd) >= 0);
    crumbs(); side();
    var n = Object.keys(sel).length;
    setStatus(n ? n + " of " + shown.length + " selected" : shown.length + " item" + (shown.length === 1 ? "" : "s"));
  }
  function crumbs() {
    var parts = [], p = cwd;
    while (true) { parts.unshift(p); var up = pathMod.dirname(p); if (up === p) { break; } p = up; }
    if (parts.length > 5) { parts = parts.slice(-5); }
    $("path").innerHTML = parts.map(function (q) { return '<a data-go="' + esc(q) + '">' + esc(pathMod.basename(q) || q) + "</a>"; }).join("<i>›</i>");
  }
  function drives() {
    if (EDP.win) { return []; }
    try { return fs.readdirSync("/Volumes").map(function (n) { return pathMod.join("/Volumes", n); }).filter(function (p) { try { return fs.lstatSync(p).isDirectory(); } catch (e) { return false; } }); } catch (e) { return []; }
  }
  var projDir = "";
  /* ---------- projects (folders under the Projects roots set in Organize › Projects) ---------- */
  function projectRoots() {
    var r = [];
    try { var pj = JSON.parse(fs.readFileSync(pathMod.join(EDP.confDir, "projects.json"), "utf8")); r = [pj.mac, pj.ext]; } catch (e) {}
    if (lib) { r.push(pathMod.join(lib, "Bin"), pathMod.join(pathMod.dirname(lib), "Projects")); }
    var seen = {};
    return r.filter(function (p) { if (!p || seen[p] || !isDir(p)) { return false; } seen[p] = 1; return true; });
  }
  function skipName(n) { return n.charAt(0) === "." || n.charAt(0) === "_" || /^Adobe Premiere Pro /i.test(n) || n === "Icon\r"; }
  function subdirs(p) {
    try { return fs.readdirSync(p).filter(function (n) { return !skipName(n) && !/\.(app|prproj|fcpbundle)$/i.test(n) && isDir(pathMod.join(p, n)); }).sort(function (a, b) { return a.localeCompare(b, undefined, { numeric: true }); }); }
    catch (e) { return []; }
  }
  function projects() {
    var out = [];
    projectRoots().forEach(function (root) {
      var vol = EDP.volumeOf ? EDP.volumeOf(root) : "";
      subdirs(root).forEach(function (n) { out.push({ name: n, path: pathMod.join(root, n), tag: vol ? "SSD" : "Mac" }); });
    });
    return out;
  }
  function row(p, name, depth, opts) {
    opts = opts || {};
    var kids = opts.tree ? subdirs(p) : [], isOpen = !!conf.open[p];
    var canOpen = kids.length > 0 || (!!opts.project && !!prprojIn(p));   /* a project opens to show its Premiere bins too */
    var h = '<div class="sl' + (p === cwd ? " on" : "") + '" data-go="' + esc(p) + '"' + (opts.pin != null ? ' data-pin="' + opts.pin + '" draggable="true"' : "") +
      ' title="' + esc(p) + '" style="padding-left:' + (6 + depth * 12) + 'px">' +
      (opts.tree ? '<b class="tw" data-tw="' + esc(p) + '">' + (canOpen ? (isOpen ? "▾" : "▸") : "") + "</b>" : "") +
      '<svg class="i"><use href="#i-folder"/></svg><span>' + esc(name) + "</span>" +
      (opts.tag ? '<em class="tg">' + opts.tag + "</em>" : "") +
      (opts.pin != null ? '<b class="x" data-unpin="' + opts.pin + '" title="Unpin">×</b>' : "") + "</div>";
    if (opts.tree && isOpen) {
      if (opts.project) { h += premiereRow(p, depth + 1); }
      kids.forEach(function (k) { h += row(pathMod.join(p, k), k, depth + 1, { tree: depth < 2 }); });
    }
    return h;
  }
  function side() {
    var h = "";
    if (conf.pins.length) {
      h += "<h4>Pinned</h4>";
      conf.pins.forEach(function (p, i) { h += row(p, pathMod.basename(p) || p, 0, { pin: i, tree: true }); });
    }
    var pr = projects();
    h += "<h4>Projects</h4>" + (pr.length ? pr.map(function (x) {
      return row(x.path, x.name, 0, { tree: true, project: true, tag: x.path === projDir ? "open" : x.tag });
    }).join("") : '<div class="hint">No projects yet — Organize › Projects</div>');
    if (lib && isDir(lib)) { h += "<h4>Deck library</h4>" + row(lib, pathMod.basename(lib), 0, { tree: true }); }
    $("sideList").innerHTML = h;
  }

  /* ---------- Premiere bins, read straight from the .prproj (gzipped XML), cached until the file changes ---------- */
  var zlib = req("zlib"), pbCache = {}, projFile = "";
  function prprojIn(dir) {
    try {
      var hit = fs.readdirSync(dir).filter(function (f) { return /\.prproj$/i.test(f) && f.charAt(0) !== "."; });
      var exact = hit.filter(function (f) { return f.replace(/\.prproj$/i, "") === pathMod.basename(dir); })[0];
      return (exact || hit[0]) ? pathMod.join(dir, exact || hit[0]) : "";
    } catch (e) { return ""; }
  }
  function unx(t) { return t.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&apos;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, "&"); }
  function readPrproj(file) {
    var st; try { st = fs.statSync(file); } catch (e) { return null; }
    var c = pbCache[file]; if (c && c.mtime === st.mtimeMs) { return c; }
    var x; try { x = zlib.gunzipSync(fs.readFileSync(file)).toString("utf8"); } catch (e) { return null; }
    var objs = {}, re = /\n\t<(\w+) Object(?:UID|ID)="([^"]+)"/g, m, starts = [];
    while ((m = re.exec(x))) { starts.push({ tag: m[1], id: m[2], at: m.index }); }
    starts.forEach(function (o, i) { objs[o.id] = { tag: o.tag, body: x.slice(o.at, i + 1 < starts.length ? starts[i + 1].at : x.length) }; });
    var rm = /<RootProjectItem ObjectURef="([^"]+)"/.exec(x);
    if (!rm) { return null; }
    function nameOf(b) { var n = /<ProjectItem[^>]*>[\s\S]*?<Name>([^<]*)<\/Name>/.exec(b); return n ? unx(n[1]) : ""; }
    /* walk a clip's references until its Media (file path) or Sequence turns up */
    function resolve(uid) {
      var q = [[uid, 0]], seen = {};
      while (q.length) {
        var cur = q.shift(), o = objs[cur[0]];
        if (!o || seen[cur[0]]) { continue; }
        seen[cur[0]] = 1;
        if (o.tag === "Sequence") { return { k: "s", id: cur[0] }; }
        if (o.tag === "Media") {
          var p = /<ActualMediaFilePath>([^<]*)</.exec(o.body) || /<FilePath>([^<]*)</.exec(o.body);
          return { k: "c", path: p && p[1].indexOf("/") >= 0 ? unx(p[1]) : "" };
        }
        if (cur[1] >= 7) { continue; }
        var r = /Object(?:URef|Ref)="([^"]+)"/g, mm;
        while ((mm = r.exec(o.body))) { q.push([mm[1], cur[1] + 1]); }
      }
      return { k: "c", path: "" };
    }
    var byUid = {};
    function items(uid, depth) {
      var o = objs[uid]; if (!o || depth > 12) { return []; }
      var out = [], r = /<Item Index="\d+" ObjectURef="([^"]+)"\/>/g, mm;
      while ((mm = r.exec(o.body))) {
        var it = objs[mm[1]]; if (!it) { continue; }
        var nm = nameOf(it.body), node;
        if (it.tag === "BinProjectItem") { node = { k: "b", name: nm, uid: mm[1] }; byUid[mm[1]] = node; node.kids = items(mm[1], depth + 1); }
        else if (it.tag === "ClipProjectItem") { var mc = /<MasterClip ObjectURef="([^"]+)"/.exec(it.body); node = mc ? resolve(mc[1]) : { k: "c", path: "" }; node.name = nm; }
        else { continue; }
        out.push(node);
      }
      return out;
    }
    var root = { k: "b", name: pathMod.basename(file).replace(/\.prproj$/i, ""), uid: "", kids: [] };
    byUid[""] = root;
    root.kids = items(rm[1], 0);
    pbCache[file] = { mtime: st.mtimeMs, root: root, byUid: byUid };
    return pbCache[file];
  }
  function pbRows(file, node, depth) {
    var h = "";
    node.kids.filter(function (k) { return k.k === "b"; }).forEach(function (b) {
      var key = "pb:" + file + "|" + b.uid, isOpen = !!conf.open[key], sub = b.kids.some(function (k) { return k.k === "b"; });
      h += '<div class="sl pb' + (pview && pview.file === file && pview.uid === b.uid ? " on" : "") + '" data-pbin="' + esc(file) + '" data-uid="' + esc(b.uid) + '" style="padding-left:' + (6 + depth * 12) + 'px">' +
        '<b class="tw" data-tw="' + esc(key) + '">' + (sub ? (isOpen ? "▾" : "▸") : "") + '</b><svg class="i" style="color:#b18cff"><use href="#i-folder"/></svg><span>' + esc(b.name) + "</span></div>";
      if (isOpen && depth < 8) { h += pbRows(file, b, depth + 1); }
    });
    return h;
  }
  /* the Premiere bins entry under an expanded project */
  function premiereRow(dir, depth) {
    var file = prprojIn(dir); if (!file) { return ""; }
    var key = "pb:" + file + "|", isOpen = !!conf.open[key];
    var h = '<div class="sl pb' + (pview && pview.file === file && pview.uid === "" ? " on" : "") + '" data-pbin="' + esc(file) + '" data-uid="" style="padding-left:' + (6 + depth * 12) + 'px">' +
      '<b class="tw" data-tw="' + esc(key) + '">' + (isOpen ? "▾" : "▸") + '</b><svg class="i" style="color:#b18cff"><use href="#i-folder"/></svg><span>Premiere bins</span></div>';
    if (isOpen) { var pr = readPrproj(file); if (pr) { h += pbRows(file, pr.root, depth + 1); } }
    return h;
  }
  var pview = null;
  function showPbin(file, uid) {
    var pr = readPrproj(file);
    if (!pr || !pr.byUid[uid]) { setStatus("Couldn't read that project's bins.", "err"); return; }
    var node = pr.byUid[uid], mt = pr.mtime;
    pview = { file: file, uid: uid, name: node.name };
    searching = ""; if ($("sq")) { $("sq").value = ""; }
    items = node.kids.map(function (k) {
      if (k.k === "b") { return { name: k.name, path: "pb:" + file + "|" + k.uid, dir: true, k: "b", pbin: { file: file, uid: k.uid }, mtime: mt }; }
      if (k.k === "s") { return { name: k.name, path: "seq:" + file + "|" + k.id, k: "s", seq: k.id, file: file, mtime: mt }; }
      var st = null; try { st = k.path ? fs.statSync(k.path) : null; } catch (e) {}
      return st ? { name: k.name, path: k.path, size: st.size, mtime: st.mtimeMs, k: kindOf(k.path) } : { name: k.name, path: "missing:" + Math.random(), k: "f", missing: true, mtime: mt };
    });
    sel = {}; hidePv(); draw();
  }
  function seqAction(it) {
    if (projFile && pathMod.normalize(projFile) === pathMod.normalize(it.file)) { run("fbOpenSeq", it.seq); }
    else { run("fbImportSeq", JSON.stringify({ file: it.file, id: it.seq, name: it.name })); }
  }

  /* ---------- search every project and the Deck library ---------- */
  var searching = "";
  function searchAll(q) {
    var out = [], ql = q.toLowerCase(), cap = 400, roots = {};
    projectRoots().forEach(function (r) { roots[r] = 1; });   /* the library's Bin is walked as projects, not again as library */
    var places = projects().map(function (x) { return { dir: x.path, proj: x.name }; });
    if (lib && isDir(lib)) { places.push({ dir: lib, proj: "Deck library" }); }
    places.forEach(function (pl) {
      (function walk(d, depth) {
        if (out.length >= cap || depth > 6) { return; }
        var names = [];
        try { names = fs.readdirSync(d); } catch (e) { return; }
        names.forEach(function (n) {
          if (out.length >= cap || skipName(n) || /^(\d+\s*)?prox(y|ies)$/i.test(n) || /\.(part|edtmp\.\w+)$/.test(n)) { return; }
          var p = pathMod.join(d, n), st;
          try { st = fs.statSync(p); } catch (e2) { return; }
          var isD = st.isDirectory() && !/\.(app|prproj|fcpbundle)$/i.test(n);
          if (n.toLowerCase().indexOf(ql) >= 0) { out.push({ name: n, path: p, dir: isD, size: isD ? null : st.size, mtime: st.mtimeMs, k: isD ? "d" : kindOf(n), proj: pl.proj }); }
          if (isD && !roots[p]) { walk(p, depth + 1); }
        });
      })(pl.dir, 0);
    });
    return out;
  }
  function runSearch() {
    var q = $("sq").value.trim();
    if (q.length < 2) { if (searching) { searching = ""; load(); } return; }
    searching = q; items = searchAll(q); sel = {}; hidePv(); draw();
    $("title").textContent = "Search: " + q;
  }

  /* ---------- copy into the open project ---------- */
  /* the open project's folder for this kind of file: video → B-Roll, music / SFX / voice → their folders, images → Assets */
  function targetFolder(it) {
    if (!projDir) { return ""; }
    var dirs = subdirs(projDir), pickDir = function (re) { return dirs.filter(function (n) { return re.test(n); })[0] || ""; };
    var src = it.path.toLowerCase(), f = "";
    if (it.k === "v") { f = pickDir(/b-?roll/i) || pickDir(/footage/i); }
    else if (it.k === "a") { f = (/sfx|sound ?effect|whoosh/.test(src) && pickDir(/sfx/i)) || (/voice|vo\b/.test(src) && pickDir(/voice/i)) || pickDir(/music/i) || pickDir(/audio/i); }
    else { f = pickDir(/assets|graphics/i); }
    return pathMod.join(projDir, f || "");
  }
  function inProject(p) { return projDir && (p + pathMod.sep).indexOf(projDir + pathMod.sep) === 0; }
  function copyTo(list) {
    list = list.filter(function (it) { return real(it) && !it.dir && !inProject(it.path); });
    if (!projDir) { setStatus("Open an Edit Deck project in Premiere first.", "err"); return; }
    if (!list.length) { setStatus("Those files are already in the open project.", "err"); return; }
    var byBin = {}, n = 0;
    list.forEach(function (it) {
      var dir = targetFolder(it), out = pathMod.join(dir, it.name), k = 2;
      try {
        fs.mkdirSync(dir, { recursive: true });
        while (fs.existsSync(out) && fs.statSync(out).size !== it.size) { out = pathMod.join(dir, it.name.replace(/(\.[^.]+)?$/, " " + (k++) + "$1")); }
        if (!fs.existsSync(out)) { fs.copyFileSync(it.path, out); }
        var bin = dir === projDir ? pathMod.basename(projDir) : pathMod.basename(dir);
        (byBin[bin] = byBin[bin] || []).push(out); n++;
      } catch (e) { setStatus("Couldn't copy " + it.name + ": " + e.message, "err"); }
    });
    Object.keys(byBin).forEach(function (b) { run("fbImport", JSON.stringify({ paths: byBin[b], bin: b })); });
    if (n) { setStatus("Copied " + n + " file(s) into " + pathMod.basename(projDir) + " and imported", "ok"); }
  }

  /* ---------- thumbnails (images direct, video first frame via ffmpeg, cached) ---------- */
  var FF = EDP.which("ffmpeg"), TH = pathMod.join(EDP.confDir, "Thumbs"), thQ = [], thBusy = 0;
  function fileURL(p) { return "file://" + (EDP.win ? "/" : "") + encodeURI(p.replace(/\\/g, "/")).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
  function thumbs() {
    thQ = [];
    shown.forEach(function (it, i) {
      var el = document.querySelector('[data-th="' + i + '"]');
      if (!el) { return; }
      if (it.k === "i" && !/\.(psd|tiff?|heic|exr)$/i.test(it.name)) { el.style.backgroundImage = "url('" + fileURL(it.path).replace(/'/g, "%27") + "')"; el.innerHTML = ""; return; }
      if (it.k === "v" && FF) { thQ.push([it, el]); }
    });
    pump();
  }
  function pump() {
    while (thBusy < 2 && thQ.length) {
      (function (job) {
        var it = job[0], el = job[1];
        var key = crypto.createHash("md5").update(it.path + "|" + it.mtime).digest("hex"), out = pathMod.join(TH, key + ".jpg");
        var show = function () { el.style.backgroundImage = "url('" + fileURL(out) + "')"; el.innerHTML = ""; };
        if (fs.existsSync(out)) { show(); return; }
        try { fs.mkdirSync(TH, { recursive: true }); } catch (e) {}
        thBusy++;
        cp.execFile(FF, ["-v", "error", "-y", "-ss", "1", "-i", it.path, "-frames:v", "1", "-vf", "scale=240:-2", out], function () {
          thBusy--;
          if (fs.existsSync(out)) { show(); }
          else { cp.execFile(FF, ["-v", "error", "-y", "-i", it.path, "-frames:v", "1", "-vf", "scale=240:-2", out], function () { if (fs.existsSync(out)) { show(); } }); }
          pump();
        });
      })(thQ.shift());
    }
  }

  /* ---------- preview (Space) ---------- */
  var pvOn = !!conf.pv;
  function hidePv() { var m = $("pv").querySelector("video,audio"); if (m) { m.pause(); } $("pv").hidden = true; $("pv").innerHTML = ""; }
  function preview() {
    var it = current();
    if (it && it.k === "s") {
      var here = projFile && pathMod.normalize(projFile) === pathMod.normalize(it.file);
      $("pv").innerHTML = '<div class="meta"><b>' + esc(it.name) + "</b><small>Sequence · " + esc(pathMod.basename(it.file)) + "</small>" +
        '<button class="btn p" data-act="seq">' + (here ? "Open sequence" : "Import into open project") + "</button></div>";
      $("pv").hidden = false; return;
    }
    if (!pvOn || !it || it.dir || it.missing) { hidePv(); return; }
    var media = "";
    if (it.k === "v") { media = '<video src="' + fileURL(it.path) + '" controls autoplay muted playsinline></video>'; }
    else if (it.k === "a") { media = '<audio src="' + fileURL(it.path) + '" controls autoplay></audio>'; }
    else if (it.k === "i" && !/\.(psd|exr)$/i.test(it.name)) { media = '<img src="' + fileURL(it.path) + '">'; }
    $("pv").innerHTML = (media ? '<div class="media">' + media + "</div>" : "") + '<div class="meta"><b>' + esc(it.name) + "</b><small>" + (KIND_NAME[it.k] || "Document") + " · " + fmtSize(it.size) + " · " + fmtDate(it.mtime) + "</small>" +
      (placeable(it.k) || it.k === "t" ? '<button class="btn p" data-act="add">Add at playhead</button><button class="btn" data-act="import">Import here</button>' + (projDir && !inProject(it.path) ? '<button class="btn" data-act="copyto">Copy to project</button>' : "") : it.k === "p" ? '<button class="btn p" data-act="openproj">Open project</button>' : "") +
      '<button class="btn" data-act="reveal">Show in ' + EDP.fileManager + "</button></div>";
    $("pv").hidden = false;
  }

  /* ---------- selection ---------- */
  function current() { var k = Object.keys(sel); if (k.length !== 1) { return null; } for (var i = 0; i < shown.length; i++) { if (shown[i].path === k[0]) { return shown[i]; } } return null; }
  function selected() { return shown.filter(function (it) { return sel[it.path]; }); }
  function pick(i, ev) {
    var it = shown[i];
    if (!it) { return; }
    if (ev && (ev.metaKey || ev.ctrlKey)) { if (sel[it.path]) { delete sel[it.path]; } else { sel[it.path] = 1; } anchor = i; }
    else if (ev && ev.shiftKey && anchor >= 0) { sel = {}; for (var j = Math.min(anchor, i); j <= Math.max(anchor, i); j++) { sel[shown[j].path] = 1; } }
    else { sel = {}; sel[it.path] = 1; anchor = i; }
    paintSel();
    var el = document.querySelector('[data-i="' + i + '"]'); if (el && el.scrollIntoViewIfNeeded) { el.scrollIntoViewIfNeeded(false); }
    preview();
  }

  /* update the highlight only (re-drawing would swap the rows under a double-click) */
  function paintSel() {
    document.querySelectorAll("#list [data-i]").forEach(function (el) { var it = shown[+el.dataset.i]; el.classList.toggle("sel", !!(it && sel[it.path])); });
    var n = Object.keys(sel).length;
    setStatus(n ? n + " of " + shown.length + " selected" : shown.length + " item" + (shown.length === 1 ? "" : "s"));
  }

  /* ---------- actions ---------- */
  function open(it) {
    if (!it) { return; }
    if (it.pbin) { showPbin(it.pbin.file, it.pbin.uid); return; }
    if (it.k === "s") { seqAction(it); return; }
    if (it.missing) { setStatus("That clip's media is offline.", "err"); return; }
    if (it.dir) { go(it.path); return; }
    if (it.k === "p") { run("deckOpen", it.path); return; }
    add([it]);
  }
  /* a file or folder on disk (not a Premiere bin, sequence or offline clip shown from a .prproj) */
  function real(it) { return !it.pbin && it.k !== "s" && !it.missing; }
  function add(list) {
    list = list.filter(function (it) { return placeable(it.k) || it.k === "t"; });
    if (!list.length) { setStatus("Pick a video, sound, image or template.", "err"); return; }
    var i = 0;
    (function next() {
      if (i >= list.length) { return; }
      var it = list[i++];
      if (it.k === "t") { run("placeMogrt", it.path, function (m) { setStatus(m, "ok"); next(); }); return; }
      run("placeAsset", [it.path, pathMod.basename(cwd), it.k === "a" ? "a" : "v", "auto"].join("|"), function (m) { setStatus(m, "ok"); next(); });
    })();
  }
  function importTo(list) {
    var paths = list.filter(real).map(function (it) { return it.path; });
    if (!paths.length) { return; }
    run("fbImport", JSON.stringify({ paths: paths, bin: pathMod.basename(cwd) }));
  }
  function pin(p) { if (conf.pins.indexOf(p) < 0) { conf.pins.push(p); save(); draw(); setStatus("Pinned " + pathMod.basename(p), "ok"); } }

  /* ---------- events ---------- */
  var L = $("list");
  L.addEventListener("mousedown", function (ev) {
    var h = ev.target.closest("[data-sort]");
    if (h) { var s = h.dataset.sort; if (conf.sort === s) { conf.dir = -conf.dir; } else { conf.sort = s; conf.dir = 1; } save(); draw(); return; }
    var r = ev.target.closest("[data-i]");
    if (!r) { if (ev.button === 0) { sel = {}; paintSel(); hidePv(); } return; }
    var i = +r.dataset.i;
    if (ev.button === 2 && sel[shown[i].path]) { return; }
    if (!(sel[shown[i].path] && !ev.shiftKey && !ev.metaKey && !ev.ctrlKey && Object.keys(sel).length > 1)) { pick(i, ev); }
  });
  L.addEventListener("dblclick", function (ev) { var r = ev.target.closest("[data-i]"); if (r) { open(shown[+r.dataset.i]); } else if (current()) { open(current()); } });
  L.addEventListener("keydown", function (ev) {
    var cur = -1; shown.forEach(function (it, i) { if (sel[it.path] && cur < 0) { cur = i; } });
    var cols = conf.view === "grid" ? Math.max(1, Math.floor(L.clientWidth / 102)) : 1;
    if (ev.key === "ArrowDown" || (ev.key === "ArrowRight" && conf.view === "grid")) { ev.preventDefault(); pick(Math.min(shown.length - 1, cur + (ev.key === "ArrowDown" ? cols : 1)), ev.shiftKey ? ev : null); }
    else if (ev.key === "ArrowUp" && (ev.metaKey || ev.ctrlKey)) { ev.preventDefault(); $("bUp").onclick(); }
    else if (ev.key === "ArrowDown" && (ev.metaKey || ev.ctrlKey)) { ev.preventDefault(); open(current()); }
    else if (ev.key === "ArrowUp" || (ev.key === "ArrowLeft" && conf.view === "grid")) { ev.preventDefault(); pick(Math.max(0, cur - (ev.key === "ArrowUp" ? cols : 1)), ev.shiftKey ? ev : null); }
    else if (ev.key === "Enter") { ev.preventDefault(); var s = selected(); if (s.length === 1) { open(s[0]); } else { add(s); } }
    else if (ev.key === " ") { ev.preventDefault(); pvOn = !pvOn; conf.pv = pvOn; save(); $("bPv").classList.toggle("on", pvOn); preview(); }
    else if (ev.key === "Backspace" && (ev.metaKey || ev.ctrlKey)) { /* never delete from here */ }
    else if (ev.key === "Backspace") { ev.preventDefault(); $("bUp").onclick(); }
    else if (ev.key.length === 1 && !ev.metaKey && !ev.ctrlKey) {   /* type-to-select, like Finder */
      var c = ev.key.toLowerCase(); for (var i = 0; i < shown.length; i++) { if (shown[i].name.toLowerCase().charAt(0) === c) { pick(i); break; } }
    }
  });
  /* drag to the timeline / Project panel (several files at once) */
  L.addEventListener("dragstart", function (ev) {
    var r = ev.target.closest("[data-i]"); if (!r) { return; }
    var it = shown[+r.dataset.i];
    if (!sel[it.path]) { sel = {}; sel[it.path] = 1; }
    var list = selected().filter(real);
    if (!list.length) { ev.preventDefault(); return; }
    ev.dataTransfer.effectAllowed = "copy";
    list.forEach(function (x, j) { ev.dataTransfer.setData("com.adobe.cep.dnd.file." + j, x.path); });
    ev.dataTransfer.setData("text/uri-list", list.map(function (x) { return fileURL(x.path); }).join("\r\n"));
    ev.dataTransfer.setData("text/plain", list.map(function (x) { return x.path; }).join("\n"));
  });
  /* drop a folder from the list onto the sidebar → pin it */
  $("side").addEventListener("dragover", function (ev) { ev.preventDefault(); $("side").classList.add("drop"); });
  $("side").addEventListener("dragleave", function () { $("side").classList.remove("drop"); });
  $("side").addEventListener("drop", function (ev) {
    ev.preventDefault();
    var p = (ev.dataTransfer.getData("text/plain") || "").split("\n")[0];
    if (p && isDir(p)) { pin(p); }
  });
  $("side").addEventListener("click", function (ev) {
    var x = ev.target.closest("[data-unpin]");
    if (x) { conf.pins.splice(+x.dataset.unpin, 1); save(); draw(); ev.stopPropagation(); return; }
    var tw = ev.target.closest("[data-tw]");
    if (tw) { var tp = tw.dataset.tw; if (conf.open[tp]) { delete conf.open[tp]; } else { conf.open[tp] = 1; } save(); side(); ev.stopPropagation(); return; }
    var pb = ev.target.closest("[data-pbin]"); if (pb) { showPbin(pb.dataset.pbin, pb.dataset.uid); document.body.classList.remove("side"); return; }
    var s = ev.target.closest("[data-go]"); if (s) { go(s.dataset.go); document.body.classList.remove("side"); }
  });
  $("path").addEventListener("click", function (ev) { var a = ev.target.closest("[data-go]"); if (a) { go(a.dataset.go); } });
  $("pv").addEventListener("click", function (ev) {
    var b = ev.target.closest("[data-act]"), it = current(); if (!b || !it) { return; }
    if (b.dataset.act === "add") { add([it]); }
    if (b.dataset.act === "import") { importTo([it]); }
    if (b.dataset.act === "copyto") { copyTo([it]); }
    if (b.dataset.act === "seq") { seqAction(it); }
    if (b.dataset.act === "openproj") { run("deckOpen", it.path); }
    if (b.dataset.act === "reveal") { reveal(it.path); }
  });
  function reveal(p) { if (EDP.win) { cp.execFile("explorer.exe", ["/select,", p]); } else { cp.execFile("/usr/bin/open", ["-R", p]); } }

  /* right-click menu */
  var menu = $("menu");
  L.addEventListener("contextmenu", function (ev) {
    ev.preventDefault();
    var r = ev.target.closest("[data-i]"), list = r ? selected() : [], one = list.length === 1 ? list[0] : null;
    var h = "";
    if (one && one.k === "s") { h += '<div data-m="seq">' + (projFile && pathMod.normalize(projFile) === pathMod.normalize(one.file) ? "Open sequence" : "Import into open project") + "</div><hr>"; }
    if (one && one.pbin) { h += '<div data-m="open">Open bin</div><hr>'; }
    if (one && one.dir && !one.pbin) { h += '<div data-m="open">Open</div><div data-m="pin">Pin to sidebar</div>'; }
    if (list.some(function (it) { return placeable(it.k) || it.k === "t"; })) { h += '<div data-m="add">Add at playhead</div>'; }
    var rl = list.filter(real);
    if (rl.length) { h += '<div data-m="import">Import here' + (rl.length > 1 ? " (" + rl.length + ")" : "") + "</div>"; }
    if (projDir && rl.some(function (it) { return !it.dir && !inProject(it.path); })) { h += '<div data-m="copyto">Copy to ' + esc(pathMod.basename(projDir)) + "</div>"; }
    if (rl.length) { h += "<hr>"; }
    if (one && real(one)) { h += '<div data-m="reveal">Show in ' + EDP.fileManager + '</div><div data-m="copy">Copy path</div><hr>'; }
    h += '<div data-m="pinhere">Pin this folder</div><div data-m="newf">New folder</div><div data-m="refresh">Refresh</div>';
    menu.innerHTML = h; menu.hidden = false;
    menu.style.left = Math.min(ev.clientX, innerWidth - 180) + "px"; menu.style.top = Math.min(ev.clientY, innerHeight - menu.offsetHeight - 4) + "px";
    menu.onclick = function (e) {
      var m = (e.target.closest("[data-m]") || {}).dataset; if (!m || !m.m) { return; }
      menu.hidden = true;
      if (m.m === "open") { open(one); }
      if (m.m === "pin") { pin(one.path); }
      if (m.m === "add") { add(list); }
      if (m.m === "import") { importTo(list); }
      if (m.m === "copyto") { copyTo(list); }
      if (m.m === "seq") { seqAction(one); }
      if (m.m === "reveal") { reveal(one.path); }
      if (m.m === "copy") { var t = document.createElement("textarea"); t.value = one.path; document.body.appendChild(t); t.select(); document.execCommand("copy"); t.remove(); setStatus("Path copied", "ok"); }
      if (m.m === "pinhere") { pin(cwd); }
      if (m.m === "refresh") { load(); }
      if (m.m === "newf") {
        var n = "untitled folder", k = 2; while (fs.existsSync(pathMod.join(cwd, n))) { n = "untitled folder " + k++; }
        try { fs.mkdirSync(pathMod.join(cwd, n)); load(); } catch (e2) { setStatus(e2.message, "err"); }
      }
    };
  });
  document.addEventListener("mousedown", function (ev) { if (!menu.hidden && !ev.target.closest("#menu")) { menu.hidden = true; } });

  $("bBack").onclick = function () { if (back.length) { fwd.push(cwd); go(back.pop(), true); } };
  $("bFwd").onclick = function () { if (fwd.length) { back.push(cwd); go(fwd.pop(), true); } };
  $("bUp").onclick = function () { var up = pathMod.dirname(cwd); if (up !== cwd) { var from = cwd; go(up); var it = shown.filter(function (x) { return x.path === from; })[0]; if (it) { sel = {}; sel[from] = 1; draw(); } } };
  $("vList").onclick = function () { conf.view = "list"; save(); draw(); };
  $("vGrid").onclick = function () { conf.view = "grid"; save(); draw(); };
  $("bPv").onclick = function () { pvOn = !pvOn; conf.pv = pvOn; save(); $("bPv").classList.toggle("on", pvOn); preview(); };
  $("bPin").onclick = function () { var i = conf.pins.indexOf(cwd); if (i >= 0) { conf.pins.splice(i, 1); save(); draw(); } else { pin(cwd); } };
  $("bSide").onclick = function () {
    if (document.body.classList.contains("narrow")) { document.body.classList.toggle("side"); return; }
    conf.hideSide = !conf.hideSide; save(); $("side").hidden = !!conf.hideSide;
  };
  $("q").addEventListener("input", function () { sel = {}; draw(); });
  var sqT = null;
  $("sq").addEventListener("input", function () { clearTimeout(sqT); sqT = setTimeout(runSearch, 250); });
  $("sq").addEventListener("keydown", function (ev) { if (ev.key === "Escape") { $("sq").value = ""; runSearch(); } if (ev.key === "ArrowDown") { L.focus(); pick(0); } });
  $("q").addEventListener("keydown", function (ev) { if (ev.key === "Escape") { $("q").value = ""; draw(); L.focus(); } if (ev.key === "ArrowDown") { L.focus(); pick(0); } });

  /* narrow panel → sidebar folds away */
  function fit() { document.body.classList.toggle("narrow", innerWidth < 430); }
  window.addEventListener("resize", fit);
  /* drives plugged in, project switched */
  var volSig = "";
  setInterval(function () { var v = drives().join("|"); if (v !== volSig) { volSig = v; side(); } }, 4000);
  function refreshProject() { run("deckCurrent", "", function (p) { projFile = p && p !== "-" ? p : ""; var d = projFile ? pathMod.dirname(projFile) : ""; if (d !== projDir) { projDir = d; side(); } }); }
  window.addEventListener("focus", refreshProject);

  /* follow Premiere's panel brightness */
  if (cep) {
    var skin = function () {
      try {
        var c = JSON.parse(cep.getHostEnvironment()).appSkinInfo.panelBackgroundColor.color, v = Math.round((c.red + c.green + c.blue) / 3);
        var sh = function (d) { var x = Math.max(0, Math.min(255, v + d)); return "rgb(" + x + "," + x + "," + x + ")"; }, r = document.documentElement.style;
        r.setProperty("--bg", sh(-6)); r.setProperty("--side", sh(-2)); r.setProperty("--row2", sh(-3)); r.setProperty("--line", sh(16)); r.setProperty("--line-2", sh(33));
      } catch (e) {}
    };
    skin(); try { cep.addEventListener("com.adobe.csxs.events.ThemeColorChanged", skin); } catch (e) {}
  }

  $("side").hidden = !!conf.hideSide;
  $("bPv").classList.toggle("on", pvOn);
  fit(); load(); refreshProject();
  window.EDBrowser = { go: go, pin: pin, showPbin: showPbin, state: function () { return { cwd: cwd, items: shown.length, pins: conf.pins.slice() }; } };
})();
