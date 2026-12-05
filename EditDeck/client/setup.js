/* Edit Deck — library folder setup + auto-install.
   One folder holds everything. Edit Deck creates the sub-folders, and whatever
   you paste into them is installed for you:
     LUTs/   → Lumetri › Creative › Look
     Fonts/  → macOS fonts (usable in Essential Graphics / titles)
     Titles/, Motion Graphics/, Transitions/ (.mogrt) → Essential Graphics panel
     Drop Here/ → sorted into the right folder automatically
     .zip packs anywhere → unzipped in place
   Loaded before library.js so the chosen folder is the Library's first folder. */
(function () {
  var ED = window.EditDeck;
  var req = window.require || (window.cep_node && window.cep_node.require);
  if (!req) { return; }
  var fs = req("fs"), pathMod = req("path"), os = req("os"), cp = req("child_process");
  var HOME = os.homedir();
  var CONF_DIR = pathMod.join(HOME, "Library/Application Support/Edit Deck");
  var CONF = pathMod.join(CONF_DIR, "config.json");
  var LUT_DIR = pathMod.join(HOME, "Library/Application Support/Adobe/Common/LUTs/Creative");
  var FONT_DIR = pathMod.join(HOME, "Library/Fonts");
  var MOGRT_DIR = pathMod.join(HOME, "Library/Application Support/Adobe/Common/Motion Graphics Templates/Edit Deck");
  var DEFAULT_ROOT = pathMod.join(HOME, "Movies/Edit Deck Library");

  var FOLDERS = [
    ["Drop Here", "Paste anything here — Edit Deck sorts it into the right folder for you."],
    ["Transitions", "Transition templates (.mogrt), presets (.edpreset/.prfpset) and transition clips (.mov/.mp4)."],
    ["Effects", "Effect presets (.edpreset, .prfpset). Premiere .prfpset: Effects panel › ≡ › Import Presets."],
    ["Presets", "Presets you save with Edit Deck (⌘⇧S) land here."],
    ["LUTs", ".cube / .3dl files. Installed into Lumetri › Creative › Look automatically."],
    ["Fonts", ".ttf / .otf fonts. Installed into macOS automatically (restart Premiere to see new fonts). Folders starting with _ are kept but not installed."],
    ["Titles", "Text / title templates (.mogrt). Also added to the Essential Graphics panel."],
    ["Motion Graphics", "Motion graphics templates (.mogrt), lower thirds, callouts. Also added to Essential Graphics."],
    ["Overlays", "Light leaks, film grain, dust, flares, textures (.mov/.mp4/.png)."],
    ["Backgrounds", "Background videos and images."],
    ["SFX", "Sound effects — whooshes, hits, risers, clicks."],
    ["Music", "Music tracks and beds."],
    ["Footage", "B-roll and stock footage."],
    ["Images", "Images, icons, logos, PNG elements."],
    ["Projects", "Reusable Premiere projects (.prproj) — save from Library › Save project."],
    ["Downloads", "Files from the Get tab."],
    ["Bin", "Your edit projects. Each folder here becomes a Premiere project; its subfolders become bins. Organize › Projects › Create / Set up / Sync bins. Delete a folder to delete the whole project."]
  ];

  function readConf() { try { return JSON.parse(fs.readFileSync(CONF, "utf8")); } catch (e) { return {}; } }
  function writeConf(c) {
    try { fs.mkdirSync(CONF_DIR, { recursive: true }); fs.writeFileSync(CONF, JSON.stringify(c, null, 2)); } catch (e) {}
  }

  function createStructure(root) {
    FOLDERS.forEach(function (f) {
      var d = pathMod.join(root, f[0]);
      try {
        fs.mkdirSync(d, { recursive: true });
        var note = pathMod.join(d, ".what goes here.txt");
        if (!fs.existsSync(note)) { fs.writeFileSync(note, f[1] + "\n"); }
      } catch (e) {}
    });
  }

  /* Make the configured folder the Library's first folder (before library.js reads it). */
  function adopt(root) {
    var roots;
    try { roots = JSON.parse(localStorage.getItem("ed.libRoots") || "null"); } catch (e) {}
    if (!roots) { roots = ["/Users/" + os.userInfo().username + "/Files/Video Editing/Assets"].filter(fs.existsSync); }
    var drop = (conf && conf.removeRoots) || [];
    roots = roots.filter(function (r) { return r !== root && drop.indexOf(r) < 0; });
    roots.unshift(root);
    try { localStorage.setItem("ed.libRoots", JSON.stringify(roots)); } catch (e) {}
  }

  var conf = readConf();
  var ROOT = conf.libraryRoot || null;
  if (ROOT) { createStructure(ROOT); adopt(ROOT); }

  /* ---------- sorting ---------- */
  var AUDIO = /\.(wav|mp3|aif|aiff|m4a|aac|flac|ogg)$/i, VIDEO = /\.(mp4|mov|m4v|mxf|avi|webm)$/i,
      IMAGE = /\.(png|jpg|jpeg|gif|tif|tiff|psd|bmp|svg|ai)$/i, FONT = /\.(ttf|otf|ttc|dfont|woff2?)$/i;
  function classify(file, size) {
    var n = pathMod.basename(file).toLowerCase(), all = file.toLowerCase();
    function has(re) { return re.test(all); }
    if (FONT.test(n)) { return "Fonts"; }
    if (/\.(cube|3dl|look)$/.test(n)) { return "LUTs"; }
    if (/\.prproj$/.test(n)) { return "Projects"; }
    if (/\.(edpreset|prfpset|ffx)$/.test(n)) { return has(/transition|whip|zoom in|zoom out|swipe|slide/) ? "Transitions" : "Effects"; }
    if (/\.mogrt$/.test(n)) {
      if (has(/transition/)) { return "Transitions"; }
      if (has(/title|text|typo|lower.?third|caption|subtitle|kinetic/)) { return "Titles"; }
      return "Motion Graphics";
    }
    if (AUDIO.test(n)) {
      if (has(/music|song|track|beat|bgm|loop/)) { return "Music"; }
      if (has(/sfx|whoosh|swoosh|hit|impact|riser|click|pop|boom|sound/)) { return "SFX"; }
      return size > 4 * 1024 * 1024 ? "Music" : "SFX";
    }
    if (VIDEO.test(n) || IMAGE.test(n)) {
      if (has(/transition/)) { return "Transitions"; }
      if (has(/overlay|leak|grain|dust|flare|bokeh|texture|scratch|film burn|light/)) { return "Overlays"; }
      if (has(/background|\bbg\b|backdrop|wallpaper/)) { return "Backgrounds"; }
      return VIDEO.test(n) ? "Footage" : "Images";
    }
    return null;
  }

  function moveFile(src, dst) {
    fs.mkdirSync(pathMod.dirname(dst), { recursive: true });
    if (fs.existsSync(dst)) {
      var ext = pathMod.extname(dst), base = dst.slice(0, dst.length - ext.length), i = 2;
      while (fs.existsSync(base + " " + i + ext)) { i++; }
      dst = base + " " + i + ext;
    }
    try { fs.renameSync(src, dst); } catch (e) { fs.copyFileSync(src, dst); fs.unlinkSync(src); }
    return dst;
  }

  function listFiles(dir, out) {
    var ents;
    try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch (e) { return out; }
    ents.forEach(function (e) {
      if (e.name.charAt(0) === "." || (e.name.charAt(0) === "_" && e.isDirectory())) { return; }   /* hidden + "_archive" folders */
      var full = pathMod.join(dir, e.name);
      if (e.isDirectory()) { listFiles(full, out); } else { out.push(full); }
    });
    return out;
  }

  function removeEmptyDirs(dir, keep) {
    var ents;
    try { ents = fs.readdirSync(dir); } catch (e) { return; }
    ents.forEach(function (n) {
      var full = pathMod.join(dir, n);
      try { if (fs.statSync(full).isDirectory()) { removeEmptyDirs(full, false); } } catch (e) {}
    });
    if (!keep) {
      try {
        var left = fs.readdirSync(dir).filter(function (n) { return n !== ".DS_Store"; });
        if (!left.length) { try { fs.unlinkSync(pathMod.join(dir, ".DS_Store")); } catch (e) {} fs.rmdirSync(dir); }
      } catch (e) {}
    }
  }

  /* Unzip any .zip packs (once each) next to where they were pasted. */
  var zipSeen = true;   /* scan once at start, then only after a .zip appears */
  function unzipAll(root, cb) {
    if (!zipSeen) { cb(0); return; }
    zipSeen = false;
    var zips = listFiles(root, []).filter(function (f) { return /\.zip$/i.test(f) && f.indexOf(pathMod.join(root, "Downloads")) !== 0 && f.indexOf(pathMod.join(root, "Bin") + pathMod.sep) !== 0 && !handled["zip:" + f]; });
    zips.forEach(function (z) { handled["zip:" + z] = 1; });
    var done = 0, n = 0;
    if (!zips.length) { cb(0); return; }
    zips.forEach(function (z) {
      var out = z.replace(/\.zip$/i, "");
      cp.execFile("/usr/bin/ditto", ["-x", "-k", z, out], function (err) {
        if (!err) {
          n++;
          /* keep the zip out of the way, but don't delete the user's file */
          try { moveFile(z, pathMod.join(root, ".Edit Deck Unzipped", pathMod.basename(z))); } catch (e) {}
          try { var mac = pathMod.join(out, "__MACOSX"); if (fs.existsSync(mac)) { fs.rmSync(mac, { recursive: true, force: true }); } } catch (e) {}
          /* pack.zip that holds one folder → flatten so it isn't pack/pack/… */
          try {
            var inner = fs.readdirSync(out).filter(function (x) { return x.charAt(0) !== "."; });
            if (inner.length === 1 && fs.statSync(pathMod.join(out, inner[0])).isDirectory()) {
              var tmp = out + ".edtmp";
              fs.renameSync(pathMod.join(out, inner[0]), tmp);
              fs.rmSync(out, { recursive: true, force: true });
              fs.renameSync(tmp, pathMod.join(pathMod.dirname(out), inner[0]));
            }
          } catch (e) {}
        }
        if (++done === zips.length) { cb(n); }
      });
    });
  }

  /* Drop Here/<pack>/<file> → <Category>/<pack>/<file> */
  function sortInbox(root) {
    var inbox = pathMod.join(root, "Drop Here"), moved = 0, unknown = 0;
    listFiles(inbox, []).forEach(function (f) {
      var st; try { st = fs.statSync(f); } catch (e) { return; }
      var kind = classify(f, st.size);
      if (!kind) { unknown++; return; }
      var rel = pathMod.relative(inbox, f);
      try { moveFile(f, pathMod.join(root, kind, rel)); moved++; } catch (e) {}
    });
    removeEmptyDirs(inbox, true);
    return { moved: moved, unknown: unknown };
  }


  /* Every LUT name Premiere already loads (its own Lumetri folder, plus the user and
     system Common/LUTs folders). Premiere refuses duplicates ("LUT Name Reserved"),
     so a LUT with one of these names is never copied again. */
  var knownLuts = null;
  function lutKnown(file) {
    if (!knownLuts) {
      knownLuts = {};
      var dirs = [pathMod.join(HOME, "Library/Application Support/Adobe/Common/LUTs"), "/Library/Application Support/Adobe/Common/LUTs"];
      try {
        fs.readdirSync("/Applications").forEach(function (a) {
          if (/^Adobe Premiere Pro/.test(a)) {
            fs.readdirSync(pathMod.join("/Applications", a)).forEach(function (b) {
              if (/\.app$/.test(b)) { dirs.push(pathMod.join("/Applications", a, b, "Contents/Lumetri/LUTs")); }
            });
          }
        });
      } catch (e) {}
      dirs.forEach(function (d) {
        listFiles(d, []).forEach(function (f) { knownLuts[pathMod.basename(f).replace(/\.[^.]+$/, "").toLowerCase()] = 1; });
      });
    }
    return !!knownLuts[pathMod.basename(file).replace(/\.[^.]+$/, "").toLowerCase()];
  }
  var handled = {};   /* source files already checked this session — skip the disk check next time */
  function copyMissing(files, dir) {
    var n = 0;
    files.forEach(function (f) {
      if (handled[f]) { return; }
      handled[f] = 1;
      var dst = pathMod.join(dir, pathMod.basename(f));
      if (fs.existsSync(dst)) { return; }
      try { fs.mkdirSync(dir, { recursive: true }); fs.copyFileSync(f, dst, fs.constants.COPYFILE_FICLONE); n++; } catch (e) {}
    });
    return n;
  }

  var busy = false, again = false;
  function sync(loud) {
    if (!ROOT || !fs.existsSync(ROOT)) { return; }
    if (busy) { again = true; return; }
    busy = true;
    unzipAll(ROOT, function (unzipped) {
      var s = sortInbox(ROOT);
      var lutFiles = listFiles(pathMod.join(ROOT, "LUTs"), []).filter(function (f) { return /\.(cube|3dl)$/i.test(f) && !handled[f] && !lutKnown(f); });
      var luts = copyMissing(lutFiles, LUT_DIR);
      lutFiles.forEach(function (f) { knownLuts[pathMod.basename(f).replace(/\.[^.]+$/, "").toLowerCase()] = 1; });
      /* folders starting with "_" (e.g. "_All Fonts (not installed)") are an archive: not auto-installed */
      var fontRoot = pathMod.join(ROOT, "Fonts");
      var fonts = copyMissing(listFiles(fontRoot, []).filter(function (f) {
        return /\.(ttf|otf|ttc|dfont)$/i.test(f) && !/(^|\/)_/.test(pathMod.relative(fontRoot, f));
      }), FONT_DIR);
      var mogrts = copyMissing(["Titles", "Motion Graphics", "Transitions"].reduce(function (all, d) {
        return all.concat(listFiles(pathMod.join(ROOT, d), []).filter(function (f) { return /\.mogrt$/i.test(f); }));
      }, []), MOGRT_DIR);
      var prf = loud ? listFiles(pathMod.join(ROOT, "Effects"), []).concat(listFiles(pathMod.join(ROOT, "Transitions"), [])).filter(function (f) { return /\.prfpset$/i.test(f); }).length : 0;
      var bits = [];
      if (unzipped) { bits.push(unzipped + " pack(s) unzipped"); }
      if (s.moved) { bits.push(s.moved + " file(s) sorted"); }
      if (luts) { bits.push(luts + " LUT(s) → Lumetri"); }
      if (fonts) { bits.push(fonts + " font(s) installed"); }
      if (mogrts) { bits.push(mogrts + " template(s) → Essential Graphics"); }
      if (bits.length) {
        ED.setStatus("Auto-install: " + bits.join(" · ") + ((luts || fonts) ? " — restart Premiere to see new fonts/LUTs" : ""), "ok");
        if (ED.libRescan) { ED.libRescan(true); }
      } else if (loud) {
        ED.setStatus("Everything is installed" + (s.unknown ? " · " + s.unknown + " file(s) in Drop Here weren't recognised" : "") +
          (prf ? " · .prfpset: import via Effects panel › ≡ › Import Presets" : ""), "ok");
      }
      busy = false;
      if (again) { again = false; setTimeout(sync, 500); }
    });
  }

  var timer, watcher;
  function watch() {
    if (watcher) { try { watcher.close(); } catch (e) {} watcher = null; }
    if (!ROOT) { return; }
    try {
      watcher = fs.watch(ROOT, { recursive: true }, function (ev, name) {
        if (!name || /(^|\/)[._]|\.DS_Store|\.what goes here|\.edtmp/.test(name)) { return; }
        if (/\.zip$/i.test(name)) { zipSeen = true; }
        /* only folders that auto-install need a sync */
        if (!/^(Drop Here|LUTs|Fonts|Titles|Motion Graphics|Transitions)(\/|$)/.test(name) && !zipSeen) { return; }
        clearTimeout(timer); timer = setTimeout(sync, 2500);
      });
    } catch (e) {}
  }

  /* ---------- first-run / change folder ---------- */
  function pickFolder(start) {
    var r = window.cep && window.cep.fs ? window.cep.fs.showOpenDialogEx(false, true, "Choose where Edit Deck keeps your assets", start || HOME) : null;
    var p = r && r.data && r.data[0];
    return p ? decodeURIComponent(p.replace(/^file:\/\//, "")) : null;
  }
  function useRoot(p) {
    conf.libraryRoot = p;
    writeConf(conf);
    createStructure(p);
    adopt(p);
    location.reload();
  }
  /* Picking e.g. ~/Movies puts everything in ~/Movies/Edit Deck Library; picking a folder
     that already looks like a library (or is empty) uses it as is. */
  function withName(p) {
    var base = pathMod.basename(p), empty = false;
    try { empty = !fs.readdirSync(p).filter(function (n) { return n.charAt(0) !== "."; }).length; } catch (e) {}
    if (empty || /edit deck|librar|assets/i.test(base) || fs.existsSync(pathMod.join(p, "Drop Here"))) { return p; }
    return pathMod.join(p, "Edit Deck Library");
  }
  function openInFinder(p) { cp.execFile("/usr/bin/open", [p]); }

  var $ = function (id) { return document.getElementById(id); };
  function setupUI() {
    var box = $("setup");
    if (!box) { return; }
    $("setupDefault").textContent = "Use " + DEFAULT_ROOT.replace(HOME, "~");
    $("setupDefault").onclick = function () { useRoot(DEFAULT_ROOT); };
    $("setupChoose").onclick = function () { var p = pickFolder(); if (p) { useRoot(withName(p)); } };
    $("setupLater").onclick = function () { box.hidden = true; try { localStorage.setItem("ed.setupLater", "1"); } catch (e) {} };
    if (!ROOT && localStorage.getItem("ed.setupLater") !== "1") { box.hidden = false; }

    var row = $("libFolderRow");
    if (row) {
      $("libFolderPath").textContent = ROOT ? ROOT.replace(HOME, "~") : "Not set up yet";
      $("libFolderOpen").onclick = function () { if (ROOT) { openInFinder(ROOT); } else { box.hidden = false; } };
      $("libFolderChange").onclick = function () { var p = pickFolder(ROOT); if (p) { useRoot(withName(p)); } };
      $("libFolderSync").onclick = function () { if (ROOT) { sync(true); } else { box.hidden = false; } };
    }
  }

  ED.classify = classify;
  ED.libraryRoot = function () { return ROOT; };
  ED.syncLibrary = sync;
  ED.openLibraryFolder = function (sub) { if (ROOT) { openInFinder(sub ? pathMod.join(ROOT, sub) : ROOT); } };

  document.addEventListener("DOMContentLoaded", setupUI);
  if (document.readyState !== "loading") { setupUI(); }
  if (ROOT) { setTimeout(function () { sync(false); watch(); }, 1500); }
})();
