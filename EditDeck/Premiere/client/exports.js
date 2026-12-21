/* Edit Deck — Export presets: one-click H.264 exports tuned so Instagram and YouTube don't wreck the quality.
   The presets are made from Premiere's own "Match Source - High bitrate" preset (frame size and rate follow the
   sequence, so pick the Timeline format first) with higher bitrates, written to Media Encoder's user preset folder so
   they also show in Premiere's Export window. One click renders the open sequence inside Premiere (no Media Encoder) and saves the file in
   the Edit Deck project's Exports folder. */
(function () {
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  if (!req || !$("exBtns")) { return; }
  var fs = req("fs"), pathMod = req("path"), os = req("os"), crypto = req("crypto");
  var HOME = os.homedir();

  /* target / max in Mbps (2-pass VBR, AAC 320 kbps comes from the base preset) */
  var PRESETS = [
    { id: "ig", name: "Edit Deck - Instagram Reels and Feed", sfx: "IG", t: 20, m: 25,
      tip: "Reels, Feed, Stories. Use Timeline format 9:16 Reel 1080 or 4:5 Feed first." },
    { id: "yt", name: "Edit Deck - YouTube 1080p", sfx: "YT", t: 24, m: 32,
      tip: "YouTube and Shorts at 1080p. Use 16:9 YouTube 1080 (or 9:16 for Shorts) first." },
    { id: "yt4k", name: "Edit Deck - YouTube 4K", sfx: "YT4K", t: 60, m: 80,
      tip: "YouTube 4K. Use Timeline format 16:9 YouTube 4K first." },
    { id: "master", name: "Edit Deck - Master High Quality", sfx: "Master", t: 50, m: 70,
      tip: "A high quality copy to keep, or to send to a client." }
  ];

  function isDir(p) { try { return fs.statSync(p).isDirectory(); } catch (e) { return false; } }
  function newest(dir, re) {
    try { return fs.readdirSync(dir).filter(function (n) { return re.test(n) && isDir(pathMod.join(dir, n)); }).sort().pop() || ""; }
    catch (e) { return ""; }
  }
  /* Premiere's own H.264 "Match Source - High bitrate" preset */
  function basePreset() {
    var app = newest("/Applications", /^Adobe Premiere Pro/);
    if (!app) { return ""; }
    var inner = newest(pathMod.join("/Applications", app), /\.app$/);
    var f = pathMod.join("/Applications", app, inner, "Contents/MediaIO/systempresets/4E49434B_48323634/00 - Match Source - High bitrate.epr");
    return fs.existsSync(f) ? f : "";
  }
  /* ~/Documents/Adobe/Adobe Media Encoder/<newest version>/Presets — Premiere's Export window lists these too */
  function presetDir() {
    var ame = pathMod.join(HOME, "Documents", "Adobe", "Adobe Media Encoder");
    var v = newest(ame, /^\d+\.\d+$/);
    return v ? pathMod.join(ame, v, "Presets") : "";
  }
  function setParam(s, id, val) {
    var i = s.indexOf("<ParamIdentifier>" + id + "</ParamIdentifier>");
    if (i < 0) { return s; }
    var a = s.lastIndexOf("<ExporterParam", i), b = s.indexOf("</ExporterParam>", i);
    var blk = s.slice(a, b).replace(/<ParamValue>[^<]*<\/ParamValue>/, "<ParamValue>" + val + "</ParamValue>");
    return s.slice(0, a) + blk + s.slice(b);
  }
  function uuid() {
    var h = crypto.randomBytes(16).toString("hex");
    return [h.slice(0, 8), h.slice(8, 12), "4" + h.slice(13, 16), "a" + h.slice(17, 20), h.slice(20, 32)].join("-");
  }
  var paths = {};
  function ensure() {
    var base = basePreset(), dir = presetDir();
    if (!base || !dir) { return false; }
    var src;
    try { src = fs.readFileSync(base, "utf8"); fs.mkdirSync(dir, { recursive: true }); } catch (e) { return false; }
    PRESETS.forEach(function (p) {
      var out = pathMod.join(dir, p.name + ".epr");
      paths[p.id] = out;
      if (fs.existsSync(out)) { return; }
      var s = src.replace(/<PresetName>[\s\S]*?<\/PresetName>/, "<PresetName>" + p.name + "</PresetName>")
        .replace(/<PresetComments>[\s\S]*?<\/PresetComments>/, "<PresetComments>" + p.tip + " H.264, " + p.t + " Mbps 2-pass VBR, frame size and rate match the sequence.</PresetComments>")
        .replace(/<PresetID>[^<]*<\/PresetID>/, "<PresetID>" + uuid() + "</PresetID>");
      s = setParam(s, "ADBEVideoTargetBitrate", p.t + ".");
      s = setParam(s, "ADBEVideoMaxBitrate", p.m + ".");
      try { fs.writeFileSync(out, s); } catch (e) {}
    });
    return true;
  }

  /* <Edit Deck project>/08 Exports when the open project is one, else Movies/Edit Deck Exports */
  function exportDir() {
    var c = ED.deckCache && ED.deckCache(null);
    if (c) {
      var proj = pathMod.dirname(c), hit = "";
      try { hit = fs.readdirSync(proj).filter(function (n) { return /export/i.test(n) && isDir(pathMod.join(proj, n)); })[0] || ""; } catch (e) {}
      var d = pathMod.join(proj, hit || "08 Exports");
      try { fs.mkdirSync(d, { recursive: true }); return d; } catch (e2) {}
    }
    var m = pathMod.join(window.EDP.videos, "Edit Deck Exports");
    try { fs.mkdirSync(m, { recursive: true }); } catch (e3) {}
    return m;
  }

  $("exBtns").innerHTML = PRESETS.map(function (p) {
    return '<button class="a" data-ex="' + p.id + '" title="' + p.tip + '"><span>' + p.name.replace(/^Edit Deck - /, "") + "</span></button>";
  }).join("");
  $("exBtns").onclick = function (ev) {
    var b = ev.target.closest("[data-ex]");
    if (!b) { return; }
    if (!ensure()) { ED.setStatus("Couldn't find Premiere's H.264 preset to build from.", "err"); return; }
    var p = PRESETS.filter(function (x) { return x.id === b.dataset.ex; })[0];
    ED.setStatus("Exporting in Premiere…");
    ED.run("deckExport", JSON.stringify({ epr: paths[p.id], dir: exportDir(), sfx: p.sfx }));
  };
  $("exOpen").onclick = function () { window.EDP.open(exportDir()); };
  setTimeout(ensure, 3000);
})();
