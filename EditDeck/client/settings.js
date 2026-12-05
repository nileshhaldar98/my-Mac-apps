/* Edit Deck — custom keyboard shortcuts + drag-and-drop install. */
(function () {
  var ED = window.EditDeck;
  var $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  var KEY = "ed.shortcuts";

  /* ---------- commands ---------- */
  var FIXED = [
    { id: "palette", label: "Quick search", run: function () { ED.togglePalette && ED.togglePalette(); }, def: "Meta+K" },
    { id: "search", label: "Library search", run: function () { ED.focusSearch && ED.focusSearch(); }, def: "/" },
    { id: "preset", label: "Save preset from selected clip", run: function () { ED.openPresetSave && ED.openPresetSave(); }, def: "Meta+Shift+S" },
    { id: "tab-edit", label: "Go to Edit tab", run: function () { ED.showTab("edit"); }, def: "Alt+1" },
    { id: "tab-fx", label: "Go to Effects tab", run: function () { ED.showTab("fx"); }, def: "Alt+2" },
    { id: "tab-lib", label: "Go to Library tab", run: function () { ED.showTab("lib"); }, def: "Alt+3" },
    { id: "tab-dl", label: "Go to Get tab", run: function () { ED.showTab("dl"); }, def: "Alt+4" },
    { id: "tab-org", label: "Go to Organize tab", run: function () { ED.showTab("org"); }, def: "Alt+5" }
  ];
  var cmdCache = null;
  function commands() {
    if (cmdCache) { return cmdCache; }
    var list = FIXED.slice(), seen = {};
    document.querySelectorAll("button[data-fn]").forEach(function (b) {
      var id = "fn:" + b.dataset.fn + ":" + (b.dataset.arg || "");
      if (seen[id]) { return; }
      seen[id] = 1;
      var label = (b.querySelector("span") || b).textContent.trim();
      var card = b.closest(".card"), group = card && card.querySelector("h3") ? card.querySelector("h3").textContent.trim() : "";
      list.push({ id: id, label: label + (group ? " · " + group : ""), run: function () { b.click(); }, def: "" });
    });
    cmdCache = list;
    return list;
  }

  function load() { try { return JSON.parse(localStorage.getItem(KEY) || "{}"); } catch (e) { return {}; } }
  function save(m) { try { localStorage.setItem(KEY, JSON.stringify(m)); } catch (e) {} }
  var custom = load();
  function bindingFor(c) { return custom[c.id] !== undefined ? custom[c.id] : c.def; }

  function comboOf(ev) {
    var k = ev.key;
    if (["Meta", "Control", "Alt", "Shift"].indexOf(k) >= 0) { return ""; }
    if (ev.code && /^Key[A-Z]$/.test(ev.code)) { k = ev.code.slice(3); }
    else if (ev.code && /^Digit\d$/.test(ev.code)) { k = ev.code.slice(5); }
    else if (k === " ") { k = "Space"; }
    else if (k.length === 1) { k = k.toUpperCase(); }
    var mods = [];
    if (ev.ctrlKey) { mods.push("Ctrl"); }
    if (ev.altKey) { mods.push("Alt"); }
    if (ev.shiftKey && k.length > 1 || ev.shiftKey && /[A-Z0-9]/.test(k)) { mods.push("Shift"); }
    if (ev.metaKey) { mods.push("Meta"); }
    return mods.concat([k]).join("+");
  }
  function pretty(c) {
    if (!c) { return "—"; }
    return c.replace("Ctrl", "⌃").replace("Alt", "⌥").replace("Shift", "⇧").replace("Meta", "⌘").replace(/\+/g, "").replace("Space", "Space");
  }

  /* ---------- global handler ---------- */
  var recording = null;
  document.addEventListener("keydown", function (ev) {
    if (recording) { return; }
    var combo = comboOf(ev);
    if (!combo || (combo.indexOf("+") < 0 && combo.length > 1 && combo !== "Space" && !/^F\d+$/.test(combo))) { return; }
    var tag = (ev.target.tagName || "").toLowerCase();
    var typing = tag === "input" || tag === "textarea" || tag === "select";
    if (typing && combo.indexOf("+") < 0) { return; }      /* plain keys never steal typing */
    var list = commands();
    for (var i = 0; i < list.length; i++) {
      if (bindingFor(list[i]) === combo) { ev.preventDefault(); list[i].run(); return; }
    }
  });

  /* ---------- settings screen ---------- */
  function render() {
    var list = commands();
    $("kbList").innerHTML = list.map(function (c, i) {
      return '<div class="kb"><span>' + c.label.replace(/</g, "&lt;") + '</span><button class="kbtn" data-i="' + i + '">' + pretty(bindingFor(c)) +
        '</button><i data-clear="' + i + '" title="Remove">×</i></div>';
    }).join("");
  }
  $("kbList").addEventListener("click", function (ev) {
    var list = commands();
    if (ev.target.dataset.clear !== undefined) {
      custom[list[+ev.target.dataset.clear].id] = "";
      save(custom); render(); return;
    }
    if (ev.target.dataset.i === undefined) { return; }
    var btn = ev.target, cmd = list[+btn.dataset.i];
    btn.textContent = "Press keys…";
    btn.classList.add("rec");
    recording = function (e2) {
      e2.preventDefault(); e2.stopPropagation();
      if (e2.key === "Escape") { stop(); render(); return; }
      var combo = comboOf(e2);
      if (!combo) { return; }
      list.forEach(function (o) { if (o.id !== cmd.id && bindingFor(o) === combo) { custom[o.id] = ""; } });
      custom[cmd.id] = combo;
      save(custom); stop(); render();
      ED.setStatus("Shortcut set: " + pretty(combo) + " → " + cmd.label, "ok");
    };
    window.addEventListener("keydown", recording, true);
    function stop() { window.removeEventListener("keydown", recording, true); recording = null; }
  });
  $("kbReset").onclick = function () { custom = {}; save(custom); render(); ED.setStatus("Shortcuts reset to defaults", "ok"); };
  $("setBtn").onclick = function () { var p = $("settings"); p.hidden = !p.hidden; if (!p.hidden) { render(); } };
  $("setClose").onclick = function () { $("settings").hidden = true; };
  try { $("palAuto").checked = localStorage.getItem("ed.palAuto") === "1"; } catch (e) {}
  $("palAuto").onchange = function () { try { localStorage.setItem("ed.palAuto", $("palAuto").checked ? "1" : "0"); } catch (e) {} };

  /* ---------- drop files to install ---------- */
  if (!req) { return; }
  var fs = req("fs"), pathMod = req("path"), cp = req("child_process");
  var KIND = [
    [/\.(mogrt)$/i, "Templates"], [/\.(edpreset)$/i, "Presets"], [/\.(cube|3dl)$/i, "LUTs"],
    [/\.(prfpset)$/i, "Premiere Presets"], [/\.(wav|mp3|aif|aiff|m4a|aac|flac)$/i, "Audio"],
    [/\.(mp4|mov|m4v|mxf|avi|webm)$/i, "Video"], [/\.(png|jpg|jpeg|gif|tif|tiff|psd|bmp)$/i, "Images"]
  ];
  function destFor(name) {
    for (var i = 0; i < KIND.length; i++) { if (KIND[i][0].test(name)) { return KIND[i][1]; } }
    return null;
  }
  function installRoot() {
    var r = ED.libRoots ? ED.libRoots() : [];
    return r.length ? pathMod.join(r[0], "Installed") : null;
  }
  function copyInto(src, dir) {
    fs.mkdirSync(dir, { recursive: true });
    var dst = pathMod.join(dir, pathMod.basename(src));
    fs.cpSync ? fs.cpSync(src, dst, { recursive: true }) : fs.copyFileSync(src, dst);
    return dst;
  }

  function install(paths) {
    /* With a library folder set up: copy into "Drop Here" and let the auto-installer
       unzip, sort and install everything. */
    var lib = ED.libraryRoot && ED.libraryRoot();
    if (lib) {
      var inbox = pathMod.join(lib, "Drop Here"), ok = 0, bad = 0;
      paths.forEach(function (p) {
        try {
          if (/\.plugin$/i.test(p)) { bad++; return; }
          copyInto(p, inbox); ok++;
        } catch (e) { bad++; }
      });
      ED.setStatus("Installing " + ok + " item(s)…" + (bad ? " · " + bad + " skipped" : ""), ok ? "ok" : "err");
      if (ED.syncLibrary) { ED.syncLibrary(true); }
      return;
    }
    var root = installRoot();
    if (!root) { ED.setStatus("Add a library folder first (Library › ⚙).", "err"); return; }
    var n = 0, skipped = 0, notes = {}, pending = 0;
    function done() {
      if (pending) { return; }
      if (ED.libRescan) { ED.libRescan(); }
      var msg = "Installed " + n + " item(s)" + (skipped ? " · " + skipped + " not supported" : "");
      if (notes.prfpset) { msg += " · .prfpset: import via Effects panel › ≡ › Import Presets"; }
      ED.setStatus(msg, n ? "ok" : "err");
    }
    paths.forEach(function (p) {
      var st;
      try { st = fs.statSync(p); } catch (e) { skipped++; return; }
      var base = pathMod.basename(p);
      if (/\.plugin$/i.test(base)) { skipped++; return; }
      if (/\.zip$/i.test(base)) {
        pending++;
        var out = pathMod.join(root, base.replace(/\.zip$/i, ""));
        fs.mkdirSync(out, { recursive: true });
        cp.execFile("/usr/bin/ditto", ["-x", "-k", p, out], function (err) {
          pending--;
          if (err) { skipped++; } else { n++; }
          done();
        });
        return;
      }
      try {
        if (st.isDirectory()) { copyInto(p, root); n++; return; }
        var kind = destFor(base);
        if (!kind) { skipped++; return; }
        if (kind === "Premiere Presets") { notes.prfpset = 1; }
        copyInto(p, pathMod.join(root, kind));
        n++;
      } catch (e) { skipped++; }
    });
    done();
  }

  function pathsFrom(dt) {
    var out = [];
    if (dt.files) {
      for (var i = 0; i < dt.files.length; i++) { if (dt.files[i].path) { out.push(dt.files[i].path); } }
    }
    if (!out.length) {
      (dt.getData("text/uri-list") || "").split(/\r?\n/).forEach(function (u) {
        if (/^file:\/\//.test(u)) { out.push(decodeURIComponent(u.replace(/^file:\/\/(localhost)?/, ""))); }
      });
    }
    return out;
  }

  var drop = $("dropZone"), depth = 0;
  function external(ev) { return ev.dataTransfer && Array.prototype.indexOf.call(ev.dataTransfer.types || [], "Files") >= 0; }
  window.addEventListener("dragenter", function (ev) { if (external(ev)) { depth++; drop.hidden = false; } });
  window.addEventListener("dragleave", function () { if (--depth <= 0) { depth = 0; drop.hidden = true; } });
  window.addEventListener("dragover", function (ev) { if (external(ev)) { ev.preventDefault(); ev.dataTransfer.dropEffect = "copy"; } });
  window.addEventListener("drop", function (ev) {
    if (!external(ev)) { return; }
    ev.preventDefault();
    depth = 0; drop.hidden = true;
    var paths = pathsFrom(ev.dataTransfer);
    if (!paths.length) { ED.setStatus("Couldn't read the dropped files.", "err"); return; }
    install(paths);
  });
  ED.install = install;
})();
