/* Edit Deck — Projects: one folder = one Premiere project.
   Subfolders become bins, Rough Cut / Edit / Export are made for you, and previews, auto-saves and
   Edit Deck's own files go into <project>/_Cache — delete the folder and everything is gone. */
(function () {
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  if (!req || !$("pjList")) { return; }
  var fs = req("fs"), pathMod = req("path"), os = req("os");

  var KEY = "ed.projects";
  var DEF = {
    mac: pathMod.join(os.homedir(), "Movies", "Edit Deck Projects"),
    extOn: false, ext: "", where: "mac",
    folders: "01 Footage, 02 B-Roll, 03 Music, 04 SFX, 05 Voice Over, 06 Assets, 07 Sequences, 08 Exports",
    seqs: "Rough Cut, Edit, Export", size: "match", fps: "match"
  };
  var cfg = {};
  try { cfg = JSON.parse(localStorage.getItem(KEY) || "{}"); } catch (e) {}
  /* projects live in <Deck library>/Bin when there is a library, else ~/Movies/Edit Deck Projects */
  try { if (ED.libraryRoot && ED.libraryRoot()) { DEF.mac = pathMod.join(ED.libraryRoot(), "Bin"); } } catch (e) {}
  if (cfg.folders === "01 Footage, 02 Audio, 03 Graphics, 04 Exports") { delete cfg.folders; }   /* old default → new layout */
  Object.keys(DEF).forEach(function (k) { if (cfg[k] === undefined) { cfg[k] = DEF[k]; } });
  function save() { try { localStorage.setItem(KEY, JSON.stringify(cfg)); } catch (e) {} }

  var MEDIA = /\.(mp4|mov|m4v|mxf|avi|mts|m2ts|mkv|webm|mpg|mpeg|3gp|r3d|braw|wav|mp3|aif|aiff|m4a|aac|flac|ogg|png|jpe?g|tiff?|psd|ai|gif|heic|webp|exr|dpx)$/i;
  function list(s) { return String(s || "").split(",").map(function (x) { return x.trim().replace(/[\/:*?"<>|]/g, ""); }).filter(Boolean); }
  function footBin() { return list(cfg.folders).filter(function (f) { return /footage/i.test(f); })[0] || ""; }
  function binLike(re) { return list(cfg.folders).filter(function (f) { return re.test(f); })[0] || ""; }
  var AUDIO = /\.(wav|mp3|aif|aiff|m4a|aac|flac|ogg)$/i, IMAGE = /\.(png|jpe?g|tiff?|psd|ai|gif|heic|webp|exr|dpx)$/i;
  /* loose files at the top of a project folder: video → Footage, audio → Music, images → Assets */
  function looseBin(dir, name) {
    var b = AUDIO.test(name) ? binLike(/music/i) : IMAGE.test(name) ? binLike(/assets|graphics/i) : "";
    b = b || footBin();
    return b && isDir(pathMod.join(dir, b)) ? b : "";
  }
  function seqBin() { return list(cfg.folders).filter(function (f) { return /sequence/i.test(f); })[0] || "Sequences"; }
  /* standard folders (except Exports and the Sequences one) in every project; mkdir is a no-op when they exist */
  function makeStd(dir) { list(cfg.folders).forEach(function (f) { try { fs.mkdirSync(pathMod.join(dir, f), { recursive: true }); } catch (e) {} }); }
  function isDir(p) { try { return fs.statSync(p).isDirectory(); } catch (e) { return false; } }
  function volumeOf(p) { var m = /^\/Volumes\/[^\/]+/.exec(p || ""); return m ? m[0] : ""; }
  function driveName(p) { return (volumeOf(p) || "").replace("/Volumes/", "") || "drive"; }
  function extReady() { return !!(cfg.extOn && cfg.ext && (!volumeOf(cfg.ext) || isDir(volumeOf(cfg.ext)))); }
  function roots() {
    var r = [{ kind: "mac", path: cfg.mac, ok: true }];
    if (cfg.extOn && cfg.ext) { r.push({ kind: "ext", path: cfg.ext, ok: extReady() }); }
    return r;
  }
  function prprojIn(dir) {
    try {
      var hit = fs.readdirSync(dir).filter(function (f) { return /\.prproj$/i.test(f) && f.charAt(0) !== "."; });
      var exact = hit.filter(function (f) { return f.replace(/\.prproj$/i, "") === pathMod.basename(dir); })[0];
      return (exact || hit[0]) ? pathMod.join(dir, exact || hit[0]) : "";
    } catch (e) { return ""; }
  }

  /* walk a project folder → bins + media files. Skips _Cache, hidden, Exports, Proxies and Premiere's own folders. */
  function scanMedia(dir) {
    var files = [], folders = [], fb = footBin() && isDir(pathMod.join(dir, footBin())) ? footBin() : "";
    (function walk(d, parts, depth) {
      var names = [];
      try { names = fs.readdirSync(d); } catch (e) { return; }
      names.sort().forEach(function (n) {
        if (n.charAt(0) === "." || n.charAt(0) === "_" || /\.edtmp\./.test(n)) { return; }
        var p = pathMod.join(d, n);
        if (isDir(p)) {
          if (depth > 6 || /^Adobe Premiere Pro /i.test(n) || /^proxies$/i.test(n) || (depth === 0 && /export/i.test(n))) { return; }
          folders.push(parts.concat([n]));
          walk(p, parts.concat([n]), depth + 1);
        } else if (MEDIA.test(n)) {
          var lb = parts.length ? "" : looseBin(dir, n);
          files.push({ bin: parts.length ? parts : (lb ? [lb] : []), path: p });
        }
      });
    })(dir, [], 0);
    var mb = binLike(/music/i), ab = binLike(/assets|graphics/i);
    return { files: files, folders: folders, dir: dir, footBin: fb, musicBin: mb && isDir(pathMod.join(dir, mb)) ? mb : "",
      assetsBin: ab && isDir(pathMod.join(dir, ab)) ? ab : "", seqBin: seqBin(), seqs: list(cfg.seqs), size: cfg.size, fps: cfg.fps };
  }

  /* ---------- current project + cache path for other tools ---------- */
  var current = "";
  function refreshCurrent(cb) {
    ED.run("deckCurrent", "", function (p) { current = p === "-" ? "" : p; draw(); if (cb) { cb(); } });
  }
  /* <project folder>/_Cache/<sub> when the open project is an Edit Deck project, else null */
  ED.deckCache = function (sub) {
    if (!current) { return null; }
    var c = pathMod.join(pathMod.dirname(current), "_Cache");
    if (!isDir(c)) { return null; }
    var d = sub ? pathMod.join(c, sub) : c;
    try { fs.mkdirSync(d, { recursive: true }); } catch (e) { return null; }
    return d;
  };

  /* ---------- list ---------- */
  var found = [];
  function scan() {
    found = [];
    roots().forEach(function (r) {
      if (!r.ok) { found.push({ kind: r.kind, missing: true, path: r.path }); return; }
      var names = [];
      try { names = fs.readdirSync(r.path); } catch (e) { return; }
      names.sort(function (a, b) { return a.localeCompare(b); }).forEach(function (n) {
        var d = pathMod.join(r.path, n);
        if (n.charAt(0) === "." || !isDir(d)) { return; }
        found.push({ kind: r.kind, name: n, dir: d, proj: prprojIn(d) });
      });
    });
    draw();
  }
  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }
  function draw() {
    var fresh = found.filter(function (f) { return !f.missing && !f.proj; });
    $("pjNew").hidden = !fresh.length;
    $("pjNew").innerHTML = fresh.length ? "<b>" + fresh.length + " new folder" + (fresh.length > 1 ? "s" : "") + " found</b> — click <b>Set up</b> to make " +
      (fresh.length > 1 ? "them projects" : "it a project") + "." : "";
    $("pjList").innerHTML = found.length ? found.map(function (f, i) {
      if (f.missing) {
        return '<div class="pj off"><span class="pj-tag ext">Drive</span><span class="pj-name">' + esc(driveName(f.path)) + " not connected</span></div>";
      }
      var on = f.proj && f.proj === current;
      return '<div class="pj' + (on ? " on" : "") + '"><span class="pj-tag ' + f.kind + '">' + (f.kind === "ext" ? "Drive" : "Mac") + "</span>" +
        '<span class="pj-name" title="' + esc(f.dir) + '">' + esc(f.name) + "</span>" +
        (on ? '<small>open</small>' : f.proj ? '<button class="a" data-pj-open="' + i + '"><span>Open</span></button>'
          : '<button class="a primary" data-pj-setup="' + i + '"><span>Set up</span></button>') + "</div>";
    }).join("") : '<p class="hint">No projects yet. Type a name above and click Create.</p>';
    $("pjWhereRow").hidden = !cfg.extOn;
    document.querySelectorAll("#pjWhere button").forEach(function (b) { b.classList.toggle("on", b.dataset.w === cfg.where); });
    var inDeck = !!ED.deckCache(null);
    $("pjSync").disabled = !inDeck;
    $("pjHint").textContent = inDeck ? "Open project is an Edit Deck project · previews, auto-saves and captions go into its _Cache folder."
      : "Folders: " + list(cfg.folders).join(" · ") + " · Sequences: " + list(cfg.seqs).join(" · ");
  }

  /* Premiere makes "Adobe Premiere Pro Audio/Video Previews" next to a new project before Edit Deck points
     previews at _Cache; remove them while they are still empty */
  function dropEmptyPremiereFolders(dir) {
    function empty(d) { try { return fs.readdirSync(d).every(function (n) { var p = pathMod.join(d, n); return n === ".DS_Store" || n.slice(0, 2) === "._" || (isDir(p) && empty(p));   /* ._ = macOS metadata on exFAT drives */ }); } catch (e) { return false; } }
    try {
      fs.readdirSync(dir).forEach(function (n) {
        var p = pathMod.join(dir, n);
        if (/^Adobe Premiere Pro (Audio|Video) Previews$/.test(n) && isDir(p) && empty(p)) { fs.rmSync(p, { recursive: true }); }
      });
    } catch (e) {}
  }

  /* ---------- create / set up / open / sync ---------- */
  function build(dir, name) {
    try {
      fs.mkdirSync(dir, { recursive: true });
      makeStd(dir);
      ["Previews", "Auto-Save", "Captured", "Captions", "Proxies"].forEach(function (f) { fs.mkdirSync(pathMod.join(dir, "_Cache", f), { recursive: true }); });
      fs.writeFileSync(pathMod.join(dir, "_Cache", "edit-deck.json"), JSON.stringify({ name: name, created: new Date().toISOString() }));
    } catch (e) { ED.setStatus("Couldn't create the folder: " + e.message, "err"); return; }
    var m = scanMedia(dir);
    ED.setStatus("Creating " + name + "…");
    m.name = name;
    ED.run("deckCreate", JSON.stringify(m), null,
      function () { dropEmptyPremiereFolders(dir); refreshCurrent(scan); });
  }
  $("pjCreate").onclick = function () {
    var name = $("pjName").value.trim().replace(/[\/:*?"<>|]/g, "");
    if (!name) { ED.setStatus("Type a project name.", "err"); return; }
    var where = cfg.extOn && cfg.where === "ext" ? "ext" : "mac";
    if (where === "ext" && !extReady()) { ED.setStatus("External drive " + driveName(cfg.ext) + " isn't connected.", "err"); return; }
    var dir = pathMod.join(where === "ext" ? cfg.ext : cfg.mac, name);
    if (prprojIn(dir)) { ED.setStatus(name + " already exists — click Open in the list.", "err"); return; }
    $("pjName").value = "";
    build(dir, name);
  };
  $("pjList").onclick = function (ev) {
    var b = ev.target.closest("button");
    if (!b) { return; }
    if (b.dataset.pjOpen) { var f = found[+b.dataset.pjOpen]; ED.run("deckOpen", f.proj, null, function () { refreshCurrent(scan); }); }
    if (b.dataset.pjSetup) { var g = found[+b.dataset.pjSetup]; build(g.dir, g.name); }
  };
  $("pjSync").onclick = function () {
    var c = ED.deckCache(null);
    if (!c) { ED.setStatus("Open an Edit Deck project first.", "err"); return; }
    makeStd(pathMod.dirname(c));
    var m = scanMedia(pathMod.dirname(c));
    dropEmptyPremiereFolders(m.dir);
    ED.setStatus("Syncing bins…");
    ED.run("deckSync", JSON.stringify(m));
  };
  $("pjRefresh").onclick = function () { refreshCurrent(scan); };
  $("pjWhere").onclick = function (ev) { var b = ev.target.closest("button"); if (b) { cfg.where = b.dataset.w; save(); draw(); } };

  /* ---------- settings sheet ---------- */
  /* writable external drives (skips the Mac's own disk and read-only disk images) */
  function drives() {
    var out = [];
    try {
      fs.readdirSync("/Volumes").forEach(function (n) {
        var p = pathMod.join("/Volumes", n);
        try {
          if (n.charAt(0) === "." || fs.lstatSync(p).isSymbolicLink() || !isDir(p)) { return; }
          fs.accessSync(p, fs.constants.W_OK);
          out.push(p);
        } catch (e) {}
      });
    } catch (e) {}
    return out;
  }
  function drawDrives() {
    var list = drives(), cur = volumeOf(cfg.ext);
    $("pjDrive").innerHTML = list.length ? list.map(function (p) {
      return '<option value="' + esc(p) + '"' + (p === cur ? " selected" : "") + ">" + esc(p.replace("/Volumes/", "")) + "</option>";
    }).join("") : '<option value="">No external drive connected</option>';
    $("pjDrive").disabled = $("pjDriveBin").disabled = !list.length;
  }
  function choose(title, start) {
    var r = window.cep && window.cep.fs ? window.cep.fs.showOpenDialogEx(false, true, title, start) : null;
    return r && r.data && r.data.length ? r.data[0] : "";
  }
  function drawSettings() {
    $("pjMacPath").textContent = cfg.mac;
    $("pjExtOn").checked = cfg.extOn;
    $("pjExtBox").hidden = !cfg.extOn;
    $("pjExtPath").textContent = cfg.ext || "Not set: pick a drive above and click Use Bin on this drive";
    drawDrives();
    $("pjExtState").textContent = !cfg.ext ? "" : extReady() ? "● Connected" : "● Not connected";
    $("pjExtState").className = "pj-state " + (extReady() ? "ok" : "bad");
    $("pjFolders").value = cfg.folders; $("pjSeqs").value = cfg.seqs; $("pjSize").value = cfg.size; $("pjFps").value = cfg.fps;
  }
  $("pjSetBtn").onclick = function () { drawSettings(); $("pjSettings").hidden = false; };
  $("pjMacChange").onclick = function () { var p = choose("Choose where projects live on this Mac", cfg.mac); if (p) { cfg.mac = p; save(); drawSettings(); scan(); } };
  $("pjMacOpen").onclick = function () { try { fs.mkdirSync(cfg.mac, { recursive: true }); } catch (e) {} req("child_process").execFile("open", [cfg.mac]); };
  $("pjExtOn").onchange = function () { cfg.extOn = $("pjExtOn").checked; if (!cfg.extOn) { cfg.where = "mac"; } save(); drawSettings(); scan(); };
  $("pjDriveBin").onclick = function () {
    var v = $("pjDrive").value;
    if (!v) { return; }
    var bin = pathMod.join(v, "Bin");
    try { fs.mkdirSync(bin, { recursive: true }); } catch (e) { ED.setStatus("Couldn't create Bin on " + driveName(v) + ": " + e.message, "err"); return; }
    cfg.ext = bin; cfg.extOn = true; cfg.where = "ext"; save(); drawSettings(); scan();
    ED.setStatus("Projects on " + driveName(v) + " live in " + bin, "ok");
  };
  $("pjExtOpen").onclick = function () { if (cfg.ext && isDir(cfg.ext)) { req("child_process").execFile("open", [cfg.ext]); } else { ED.setStatus("Drive not connected.", "err"); } };
  $("pjExtChange").onclick = function () {
    var p = choose("Choose a projects folder on the external drive", cfg.ext || "/Volumes");
    if (!p) { return; }
    if (!volumeOf(p)) { ED.setStatus("That folder is on this Mac, not an external drive.", "err"); }
    cfg.ext = p; cfg.where = "ext"; save(); drawSettings(); scan();
  };
  ["pjFolders", "pjSeqs", "pjSize", "pjFps"].forEach(function (id) {
    $(id).addEventListener("change", function () {
      var k = { pjFolders: "folders", pjSeqs: "seqs", pjSize: "size", pjFps: "fps" }[id];
      cfg[k] = $(id).value; save(); draw();
    });
  });
  $("pjReset").onclick = function () { ["folders", "seqs", "size", "fps"].forEach(function (k) { cfg[k] = DEF[k]; }); save(); drawSettings(); draw(); };

  /* on open, and whenever the panel gets focus: drives come and go, projects switch */
  try { fs.mkdirSync(cfg.mac, { recursive: true }); } catch (e) {}
  scan(); refreshCurrent();
  window.addEventListener("focus", function () { refreshCurrent(scan); });
  /* drive plugged in or out → update the list (and the settings sheet if it's open) */
  var volSeen = "";
  setInterval(function () {
    var v = "";
    try { v = fs.readdirSync("/Volumes").join("|"); } catch (e) {}
    if (v === volSeen) { return; }
    var first = !volSeen; volSeen = v;
    if (first) { return; }
    scan();
    if (!$("pjSettings").hidden) { drawSettings(); }
  }, 3000);
})();
