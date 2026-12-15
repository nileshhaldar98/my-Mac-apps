/* Edit Deck — Captions tab: offline Whisper transcription, 129 styles + your own,
   caption editor, and a fast alpha-video renderer that drops the captions on the timeline. */
(function () {
  "use strict";
  var ED = window.EditDeck, C = window.EDCap, $ = function (id) { return document.getElementById(id); };
  if (!ED || !C || !$("cap")) { return; }
  var req = window.require || (window.cep_node && window.cep_node.require);
  var fs, pathMod, cp, os, https;
  if (req) { fs = req("fs"); pathMod = req("path"); cp = req("child_process"); os = req("os"); https = req("https"); }

  function get(k, d) { try { var v = localStorage.getItem("ed.cap." + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } }
  function put(k, v) { try { localStorage.setItem("ed.cap." + k, JSON.stringify(v)); } catch (e) {} }
  function clone(o) { return JSON.parse(JSON.stringify(o)); }
  function esc(t) { return String(t).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }

  /* ---------- state ---------- */
  var mine = get("mine", []);                       /* saved custom styles */
  var styleId = get("style", "pop0"), style = null;
  var multi = get("multi", []), mixOrder = get("mixOrder", "seq"), multiMode = false; /* extra styles mixed caption-by-caption */
  var words = get("words", null);                    /* [{w,t0,t1,hl}] in sequence seconds */
  var info = get("info", null);                      /* last capInfo (W,H,fps,a,b) */
  var editNode = null;                               /* project item being re-edited */
  var SAMPLE = [["This", 0], ["is", 0.22], ["how", 0.38], ["you", 0.55], ["make", 0.72], ["money", 0.98], ["fast!", 1.35], ["Watch", 2.0], ["the", 2.25], ["amazing", 2.4], ["result", 2.85], ["right", 3.3], ["now", 3.5]].map(function (a, i, arr) { return { w: a[0], t0: a[1], t1: (arr[i + 1] ? arr[i + 1][1] : a[1] + 0.45) - 0.03, hl: a[0] === "money" }; });

  function allStyles() { return C.styles.concat(mine); }
  function findStyle(id) { var l = allStyles(); for (var i = 0; i < l.length; i++) { if (l[i].id === id) { return l[i]; } } return C.styles[0]; }
  function current() { return style || (style = clone(findStyle(styleId))); }
  /* the styles in play: the selected (editable) one first, then the other picks */
  function mixList() {
    var l = [current()];
    multi.forEach(function (id) { if (id !== styleId) { var f = findStyle(id); if (f.id === id) { l.push(clone(f)); } } });
    return l;
  }
  function pageIdx(pages, t) { for (var i = 0; i < pages.length; i++) { if (t >= pages[i].t0 && t < pages[i].t1) { return i; } } return -1; }
  function styleFor(list, i) {
    if (list.length < 2 || i < 0) { return list[0]; }
    if (mixOrder === "random") { var h = (i + 1) * 2654435761 % 4294967296; return list[Math.floor(h / 4294967296 * list.length)]; }
    return list[i % list.length];
  }
  function mixDraw(ctx, W, H, pages, t, list) { C.draw(ctx, W, H, pages, t, styleFor(list, pageIdx(pages, t))); }
  function mixKey(pages, t, list) { var i = pageIdx(pages, t), k = C.frameKey(pages, t, styleFor(list, i)); return k && k !== "blank" ? i + "#" + k : k; }
  function mixBand(meas, W, H, pages, list) {
    var y0 = H, y1 = 0;
    list.forEach(function (st) { var b = C.band(meas, W, H, pages, st); y0 = Math.min(y0, b.y); y1 = Math.max(y1, b.y + b.h); });
    return { y: y0, h: Math.max(2, y1 - y0) };
  }

  /* ---------- live preview ---------- */
  var pv = $("capPrev"), pctx = pv.getContext("2d"), pvPages = null, pvKey = "", t0 = performance.now();
  function aspect() { return info ? info.W / info.H : 9 / 16; }
  function sizePreview() {
    var w = pv.clientWidth || 300, dpr = window.devicePixelRatio || 1, a = aspect();
    var h = Math.min(w / a, 260);
    pv.style.height = h + "px"; pv.width = Math.round(w * dpr); pv.height = Math.round(h * dpr);
  }
  function previewWords() { return words && words.length ? words : SAMPLE; }
  function tick() {
    requestAnimationFrame(tick);
    if (!$("cap").classList.contains("on") || document.hidden) { return; }
    var st = current(), ws = previewWords(), key = st.id + JSON.stringify(st).length + ws.length + (words ? 1 : 0) + (editVersion) + multi.join();
    if (key !== pvKey) { pvPages = C.paginate(ws, st); pvKey = key; }
    var first = pvPages.length ? pvPages[0].t0 : 0, last = pvPages.length ? pvPages[pvPages.length - 1].t1 : 1;
    var span = Math.min(last - first, words ? 12 : 4.2), t = first + ((performance.now() - t0) / 1000) % (span + 0.6);
    /* render at the real frame size, scaled into the preview: what you see is what you get */
    var W = info ? info.W : 1080, H = info ? info.H : 1920, k = pv.height / H;
    pctx.setTransform(1, 0, 0, 1, 0, 0); pctx.clearRect(0, 0, pv.width, pv.height);
    pctx.setTransform(k, 0, 0, k, (pv.width - W * k) / 2, 0);
    mixDraw(pctx, W, H, pvPages, t, mixList());
    markNow(t);
  }
  var editVersion = 0;

  /* ---------- style grid ---------- */
  var cats = ["All", "Mine", "Aesthetic", "Bold", "Highlight", "Karaoke", "Minimal", "Subtitle", "Neon", "Fun", "Elegant", "Retro", "Glitch", "One word", "Emoji", "Hindi"], cat = get("cat", "All");
  function drawThumb(cv, st) {
    var W = 1080, H = 1920, dpr = 1, w = cv.width = 200, h = cv.height = 108, ctx = cv.getContext("2d");
    var pages = C.paginate(SAMPLE, st), page = pages[1] || pages[0];
    var t = page.t0 + Math.min(page.t1 - page.t0 - 0.02, 0.9);
    for (var i = 0; i < page.words.length; i++) { if (page.words[i].w === "money") { t = page.words[i].t0 + 0.3; } }
    var L = C.layout(ctx, W, H, page, st), k = Math.min(w * 0.94 / (W * (st.width || 0.84)), h * 0.8 / Math.max(1, L.bottom - L.top + Math.min(W, H) * st.size * (st.emoji ? 1.6 : 0.4)));
    var cyy = (L.top + L.bottom) / 2 - (st.emoji ? Math.min(W, H) * st.size * 0.5 : 0);
    ctx.setTransform(k, 0, 0, k, w / 2 - W / 2 * k, h / 2 - cyy * k);
    C.draw(ctx, W, H, pages, t, st);
    void dpr;
  }
  var thumbQ = [], thumbBusy = false;
  function pumpThumbs() {
    if (thumbBusy) { return; } thumbBusy = true;
    (function step() {
      var n = 0;
      while (thumbQ.length && n < 12) { var j = thumbQ.shift(); drawThumb(j[0], j[1]); n++; }
      if (thumbQ.length) { requestAnimationFrame(step); } else { thumbBusy = false; }
    })();
  }
  function renderGrid() {
    var q = ($("capSearch").value || "").toLowerCase(), grid = $("capGrid"), list = allStyles().filter(function (s) {
      if (cat === "Mine" && !s.mine) { return false; }
      if (cat !== "All" && cat !== "Mine" && s.cat !== cat) { return false; }
      return !q || (s.name + " " + s.cat).toLowerCase().indexOf(q) >= 0;
    });
    grid.innerHTML = "";
    thumbQ = [];
    list.forEach(function (s) {
      var b = document.createElement("button");
      b.className = "cap-st" + (s.id === styleId ? " on" : "") + (multi.indexOf(s.id) >= 0 && s.id !== styleId ? " mix" : ""); b.dataset.id = s.id; b.title = s.name + (multiMode ? "" : "  (⌘-click to mix several styles)");
      var cv = document.createElement("canvas"); b.appendChild(cv);
      var sp = document.createElement("span"); sp.textContent = s.name; b.appendChild(sp);
      if (s.mine) { var x = document.createElement("i"); x.textContent = "✕"; x.dataset.del = s.id; x.title = "Delete this style"; b.appendChild(x); }
      grid.appendChild(b); thumbQ.push([cv, s]);
    });
    pumpThumbs();
    $("capCount").textContent = list.length + " of " + allStyles().length + " styles";
  }
  function renderCats() {
    $("capCats").innerHTML = cats.map(function (c) { return '<button class="a' + (c === cat ? " on" : "") + '" data-cat="' + c + '">' + c + "</button>"; }).join("");
  }
  function renderMix() {
    var l = mixList(), box = $("capMix");
    box.innerHTML = '<button class="a' + (multiMode ? " on" : "") + '" data-mm="1">' + (multiMode ? "✓ " : "") + "Select multiple</button>" +
      (l.length > 1 ? '<span class="cap-mixn">' + l.length + " styles mixed</span>" +
        '<button class="a' + (mixOrder === "seq" ? " on" : "") + '" data-mo="seq">In order</button><button class="a' + (mixOrder === "random" ? " on" : "") + '" data-mo="random">Shuffle</button><button class="a" data-mc="1">Clear</button>' : "");
    $("capPrevName").textContent = l.length > 1 ? l.map(function (x) { return x.name; }).join(" + ") : current().name;
    document.querySelectorAll(".cap-st").forEach(function (b) { b.classList.toggle("mix", multi.indexOf(b.dataset.id) >= 0 && b.dataset.id !== styleId); });
  }
  function toggleMix(id) {
    if (multi.indexOf(styleId) < 0) { multi.unshift(styleId); }
    var at = multi.indexOf(id);
    if (at >= 0) {
      if (multi.length > 1) { multi.splice(at, 1); if (id === styleId) { pick(multi[0], true); } }
    } else { multi.push(id); }
    if (multi.length < 2) { multi = []; }
    put("multi", multi); pvKey = ""; renderMix();
  }
  function pick(id, keepMix) {
    if (!keepMix) { multi = []; put("multi", multi); }
    styleId = id; put("style", id); style = clone(findStyle(id)); fillForm(); pvKey = "";
    $("capPrevName").textContent = style.name;
    document.querySelectorAll(".cap-st").forEach(function (b) { b.classList.toggle("on", b.dataset.id === id); });
    if ($("capMix")) { renderMix(); }
  }

  /* ---------- customize form ---------- */
  function hex(c, d) {
    if (!c || typeof c !== "string") { return d; }
    if (c[0] === "#" && c.length === 7) { return c; }
    if (c[0] === "#" && c.length === 4) { return "#" + c[1] + c[1] + c[2] + c[2] + c[3] + c[3]; }
    var m = c.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/); if (m) { return "#" + [m[1], m[2], m[3]].map(function (v) { return ("0" + (+v).toString(16)).slice(-2); }).join(""); }
    return d;
  }
  function fillForm() {
    var s = current();
    $("cf_font").value = s.font.split(",")[0].replace(/"/g, "").trim();
    $("cf_weight").value = String(s.weight || 700); $("cf_case").value = s.case || "none";
    $("cf_size").value = s.size; $("cf_y").value = s.y; $("cf_words").value = s.words; $("cf_lines").value = String(s.lines || 1);
    $("cf_color").value = hex(s.grad ? s.grad[0] : s.color, "#ffffff");
    $("cf_active").value = hex(s.active && s.active.color, "#ffd400");
    $("cf_hl").value = hex(s.hl, "#ffd400");
    $("cf_strokeC").value = hex(s.stroke && s.stroke.c, "#000000"); $("cf_strokeW").value = s.stroke ? s.stroke.w : 0;
    $("cf_box").value = hex((s.active && s.active.box) || (s.box && s.box.c), "#ffd400");
    $("cf_inA").value = s.inA; $("cf_reveal").value = s.reveal; $("cf_idle").value = s.idle || "none";
    $("cf_scale").value = (s.active && s.active.scale) || 1;
    $("cf_useBox").checked = !!(s.active && s.active.box); $("cf_shadow").checked = !!s.shadow; $("cf_glow").checked = !!s.glow;
    $("cf_emoji").checked = !!s.emoji; $("cf_italic").checked = !!s.italic; $("cf_tilt").checked = !!s.tilt;
  }
  function readForm() {
    var s = current(), fam = $("cf_font").value.trim();
    if (fam) { var rest = s.font.split(",").slice(1).join(","); s.font = '"' + fam.replace(/"/g, "") + '"' + (rest ? "," + rest : ', "Helvetica Neue", sans-serif'); }
    s.weight = +$("cf_weight").value; s.case = $("cf_case").value; s.size = +$("cf_size").value; s.y = +$("cf_y").value;
    s.words = Math.max(1, +$("cf_words").value || 3); s.lines = +$("cf_lines").value; s.chars = Math.max(12, s.words * 7);
    if (s.grad) { s.grad = [$("cf_color").value, s.grad[1]]; } else if (!s.outline) { s.color = $("cf_color").value; }
    s.active = s.active || {};
    s.active.color = $("cf_active").value; s.active.scale = +$("cf_scale").value;
    s.active.box = $("cf_useBox").checked ? $("cf_box").value : null;
    if (s.box && s.box.mode === "word") { s.box.c = $("cf_box").value; }
    s.hl = $("cf_hl").value;
    var sw = +$("cf_strokeW").value; s.stroke = sw > 0 ? { c: $("cf_strokeC").value, w: sw } : (s.outline ? s.stroke : null);
    s.inA = $("cf_inA").value; s.reveal = $("cf_reveal").value; s.idle = $("cf_idle").value;
    s.shadow = $("cf_shadow").checked ? (s.shadow || { c: "rgba(0,0,0,.55)", b: 0.14, x: 0, y: 0.05 }) : null;
    s.glow = $("cf_glow").checked ? (s.glow || { c: $("cf_active").value, b: 0.4 }) : null;
    s.emoji = $("cf_emoji").checked; s.italic = $("cf_italic").checked; s.tilt = $("cf_tilt").checked ? 4 : 0;
    if (s.reveal === "karaoke" && !s.upcoming) { s.upcoming = { color: "rgba(255,255,255,.4)" }; }
    if (s.reveal !== "karaoke") { s.upcoming = null; }
    C.clearCache(); pvKey = "";
  }
  function fontList() {
    var names = {}, add = function (n) { n = n.replace(/[-_ ]?(Regular|Bold|Black|Italic|Light|Medium|SemiBold|ExtraBold|Thin|Heavy|ExtraLight|BoldItalic|BlackItalic|VariableFont.*|_\d+pt.*)$/i, "").replace(/([a-z])([A-Z])/g, "$1 $2").trim(); if (n.length > 1) { names[n] = 1; } };
    Object.keys(C.fonts).forEach(function (k) { add(C.fonts[k].split(",")[0].replace(/"/g, "")); });
    if (fs) {
      window.EDP.fontDirs.forEach(function (d) {
        try { fs.readdirSync(d).forEach(function (f) { if (/\.(otf|ttf|ttc)$/i.test(f)) { add(f.replace(/\.(otf|ttf|ttc)$/i, "")); } }); } catch (e) {}
      });
    }
    ["Helvetica Neue", "Avenir Next", "Futura", "Impact", "Arial Black", "Georgia", "Didot", "Bodoni 72", "Baskerville", "Rockwell", "American Typewriter", "Marker Felt", "Chalkboard SE", "Noteworthy", "Copperplate", "Optima", "Gill Sans", "Menlo", "Phosphate", "Chalkduster", "Bradley Hand", "SignPainter", "Snell Roundhand", "Trattatello", "DIN Alternate", "DIN Condensed", "Avenir Next Condensed", "Kohinoor Devanagari", "Devanagari Sangam MN"].forEach(add);
    $("capFonts").innerHTML = Object.keys(names).sort().map(function (n) { return '<option value="' + esc(n) + '">'; }).join("");
  }

  /* ---------- caption editor ---------- */
  function fmt(t) { var m = Math.floor(t / 60), s = t - m * 60; return m + ":" + ("0" + s.toFixed(1)).slice(-4); }
  var listPages = [];
  function renderList() {
    var box = $("capList");
    if (!words || !words.length) { return; }
    listPages = C.paginate(words, current());
    box.innerHTML = listPages.map(function (p, i) {
      return '<div class="cap-row" data-i="' + i + '"><time data-go="' + p.t0 + '">' + fmt(p.t0 - (info ? info.a : 0)) + "</time>" +
        '<div class="tx" contenteditable="true" spellcheck="true">' + p.words.map(function (w, k) { return (w.hl ? "<b>" : "") + esc(w.w) + (w.hl ? "</b>" : ""); }).join(" ") + "</div>" +
        '<button class="a ghost" data-merge="' + i + '" title="Merge with next">⤓</button><button class="a ghost" data-del="' + i + '" title="Delete">✕</button></div>';
    }).join("");
    $("capInfo").textContent = words.length + " words · " + listPages.length + " captions";
  }
  var lastNow = -1;
  function markNow(t) {
    if (!words || !listPages.length) { return; }
    var idx = -1; for (var i = 0; i < listPages.length; i++) { if (t >= listPages[i].t0 && t < listPages[i].t1) { idx = i; } }
    if (idx === lastNow) { return; } lastNow = idx;
    document.querySelectorAll(".cap-row.now").forEach(function (r) { r.classList.remove("now"); });
    var r = document.querySelector('.cap-row[data-i="' + idx + '"]'); if (r) { r.classList.add("now"); }
  }
  /* text edited: keep timing, spread it over the new words */
  function commitRow(i, el) {
    var p = listPages[i]; if (!p) { return; }
    var tokens = [];
    el.childNodes.forEach(function (n) {
      var hl = n.nodeName === "B", txt = (n.textContent || "").split(/\s+/).filter(Boolean);
      txt.forEach(function (w) { tokens.push({ w: w, hl: hl }); });
    });
    var a = p.words[0].t0, b = p.words[p.words.length - 1].t1, start = words.indexOf(p.words[0]);
    var rep = tokens.map(function (tk, k) {
      var old = p.words[k];
      if (tokens.length === p.words.length && old) { return { w: tk.w, t0: old.t0, t1: old.t1, hl: tk.hl }; }
      var d = (b - a) / tokens.length; return { w: tk.w, t0: a + k * d, t1: a + (k + 1) * d - 0.01, hl: tk.hl };
    });
    words.splice.apply(words, [start, p.words.length].concat(rep));
    saveWords();
  }
  function saveWords() { put("words", words); editVersion++; pvKey = ""; renderList(); }

  /* ---------- transcription ---------- */
  var MODELS = {
    "large-v3-turbo-q5_0": { file: "ggml-large-v3-turbo-q5_0.bin", mb: 574 },
    "small": { file: "ggml-small.bin", mb: 488 },
    "base.en": { file: "ggml-base.en.bin", mb: 148 }
  };
  function modelDir() { return pathMod.join(window.EDP.confDir, "models"); }
  function modelPath(id) { return pathMod.join(modelDir(), MODELS[id].file); }
  function bin(names) { for (var i = 0; i < names.length; i++) { if (fs.existsSync(names[i])) { return names[i]; } } return null; }
  var FF = req ? window.EDP.which("ffmpeg") : null;
  var WH = req ? (window.EDP.which("whisper-cli") || window.EDP.which("whisper-cpp")) : null;
  function bar(id, f) { var b = $(id); b.hidden = f == null; if (f != null) { b.firstChild.style.width = Math.round(f * 100) + "%"; } }
  function modelStatus() {
    if (!req) { return; }
    var id = $("capModel").value, have = fs.existsSync(modelPath(id));
    $("capGo").querySelector("span").textContent = have ? "Transcribe" : "Download model (" + MODELS[id].mb + " MB) & transcribe";
    if (!WH) { $("capHint").textContent = "Needs whisper.cpp — " + (window.EDP.win ? "put whisper-cli.exe in %APPDATA%\\Edit Deck\\bin or on PATH" : "in Terminal: brew install whisper-cpp"); }
  }
  function download(id, done) {
    var dest = modelPath(id), tmp = dest + ".part";
    try { fs.mkdirSync(modelDir(), { recursive: true }); } catch (e) {}
    var url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + MODELS[id].file;
    (function getUrl(u, hops) {
      https.get(u, function (res) {
        if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location && hops < 6) { res.resume(); getUrl(new URL(res.headers.location, u).toString(), hops + 1); return; }
        if (res.statusCode !== 200) { done("Download failed (" + res.statusCode + ")"); return; }
        var total = +res.headers["content-length"] || MODELS[id].mb * 1e6, got = 0, out = fs.createWriteStream(tmp);
        res.on("data", function (c) { got += c.length; bar("capBar", got / total); ED.setStatus("Downloading speech model… " + Math.round(got / total * 100) + "%"); });
        res.pipe(out);
        out.on("finish", function () { fs.renameSync(tmp, dest); done(null); });
      }).on("error", function (e) { done(String(e.message || e)); });
    })(url, 0);
  }
  function decode(seg, cb) {
    var args = ["-v", "error", "-ss", String(Math.max(0, seg.in)), "-t", String(seg.dur * Math.abs(seg.speed || 1)), "-i", seg.path, "-vn", "-ac", "1", "-ar", "16000"];
    var sp = Math.abs(seg.speed || 1);
    if (Math.abs(sp - 1) > 0.01) { var f = [], r = sp; while (r > 2) { f.push("atempo=2"); r /= 2; } while (r < 0.5) { f.push("atempo=0.5"); r /= 0.5; } f.push("atempo=" + r.toFixed(4)); args.push("-af", f.join(",")); }
    args.push("-f", "f32le", "-");
    var p = cp.spawn(FF, args), chunks = [];
    p.stdout.on("data", function (d) { chunks.push(d); });
    p.on("close", function () { var b = Buffer.concat(chunks); cb(new Float32Array(b.buffer, b.byteOffset, Math.floor(b.length / 4))); });
  }
  function writeWav(file, pcm) {
    var n = pcm.length, buf = Buffer.alloc(44 + n * 2);
    buf.write("RIFF", 0); buf.writeUInt32LE(36 + n * 2, 4); buf.write("WAVEfmt ", 8); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(1, 22);
    buf.writeUInt32LE(16000, 24); buf.writeUInt32LE(32000, 28); buf.writeUInt16LE(2, 32); buf.writeUInt16LE(16, 34); buf.write("data", 36); buf.writeUInt32LE(n * 2, 40);
    for (var i = 0; i < n; i++) { var v = Math.max(-1, Math.min(1, pcm[i])); buf.writeInt16LE(Math.round(v * 32767), 44 + i * 2); }
    fs.writeFileSync(file, buf);
  }
  function transcribe() {
    if (!req) { ED.setStatus("Open this panel inside Premiere Pro.", "err"); return; }
    if (!FF) { ED.setStatus("Captions need ffmpeg: " + window.EDP.installHint("ffmpeg"), "err"); return; }
    if (!WH) { ED.setStatus("Captions need whisper.cpp: " + window.EDP.installHint("whisper-cpp"), "err"); return; }
    var id = $("capModel").value;
    if (!fs.existsSync(modelPath(id))) {
      ED.setStatus("Downloading speech model (" + MODELS[id].mb + " MB, once)…");
      download(id, function (err) { if (err) { bar("capBar", null); ED.setStatus(err, "err"); return; } modelStatus(); transcribe(); });
      return;
    }
    var opts = { scope: $("capScope").value, track: $("capTrack").value };
    ED.setStatus("Reading the timeline…");
    ED.run("capInfo", JSON.stringify(opts), function (json) {
      var I; try { I = JSON.parse(json); } catch (e) { ED.setStatus("Couldn't read the timeline.", "err"); return; }
      info = I; put("info", info); editNode = null; sizePreview(); fillTracks(I.audioTracks);
      var total = Math.ceil((I.b - I.a) * 16000), mix = new Float32Array(total), i = 0, t0 = Date.now();
      bar("capBar", 0.02);
      ED.setStatus("Preparing audio (" + I.segs.length + " clip" + (I.segs.length === 1 ? "" : "s") + ")…");
      (function next() {
        if (i >= I.segs.length) { return runWhisper(mix, I, t0); }
        var seg = I.segs[i++];
        decode(seg, function (pcm) {
          var off = Math.round((seg.start - I.a) * 16000);
          for (var k = 0; k < pcm.length && off + k < total; k++) { if (off + k >= 0) { mix[off + k] += pcm[k]; } }
          bar("capBar", 0.02 + 0.08 * i / I.segs.length); next();
        });
      })();
    });
  }
  function runWhisper(mix, I, t0) {
    var dir = pathMod.join(os.tmpdir(), "editdeck-cap"), wav = pathMod.join(dir, "voice.wav"), base = pathMod.join(dir, "words");
    try { fs.mkdirSync(dir, { recursive: true }); } catch (e) {}
    /* skip leading silence: Whisper smears the first words back into it */
    var lead = 0, win = 160;
    for (var q = 0; q + win <= mix.length; q += win) { var e = 0; for (var r = q; r < q + win; r++) { e += mix[r] * mix[r]; } if (Math.sqrt(e / win) > 0.01) { lead = Math.max(0, q - 2400); break; } }
    writeWav(wav, lead ? mix.subarray(lead) : mix);
    var a0 = I.a + lead / 16000;
    try { fs.unlinkSync(base + ".json"); } catch (e) {}
    var lang = $("capLang").value, args = ["-m", modelPath($("capModel").value), "-f", wav, "-oj", "-of", base, "-ml", "1", "-sow", "-t", String(Math.max(4, os.cpus().length)), "-pp"];
    /* Hinglish: transcribe Hindi, then write it in Roman letters (the turbo model can't translate, so -tr gave nothing) */
    if (lang === "hi-en") { args.push("-l", "hi"); } else { args.push("-l", lang); }
    var dur = I.b - I.a;
    ED.setStatus("Listening… (" + Math.round(dur) + " s of audio)");
    var p = cp.spawn(WH, args), err = "";
    p.stderr.on("data", function (d) {
      var s = String(d); err += s; err = err.slice(-2000);
      var m = s.match(/progress\s*=\s*(\d+)%/); if (m) { bar("capBar", 0.1 + 0.9 * (+m[1]) / 100); ED.setStatus("Listening… " + m[1] + "%"); }
    });
    p.on("close", function (code) {
      bar("capBar", null);
      var j; try { j = JSON.parse(fs.readFileSync(base + ".json", "utf8")); } catch (e) { ED.setStatus("Transcription failed: " + (err.split("\n").filter(Boolean).pop() || code), "err"); return; }
      var out = [];
      (j.transcription || []).forEach(function (s) {
        var t = (s.text || "").trim(); if (!t || /^\[.*\]$|^\(.*\)$/.test(t)) { return; }
        var a = a0 + s.offsets.from / 1000, b = a0 + s.offsets.to / 1000;
        if (/^[.,!?;:%)"'’”…-]+$/.test(t) && out.length) { out[out.length - 1].w += t; out[out.length - 1].t1 = b; return; }
        if (s.text[0] !== " " && out.length && out[out.length - 1].t1 >= a - 0.05) { out[out.length - 1].w += t; out[out.length - 1].t1 = b; return; }
        out.push({ w: t, t0: a, t1: b });
      });
      if (lang === "hi-en" && window.EDHinglish) { out.forEach(function (o) { o.w = window.EDHinglish(o.w); }); }
      /* emphasis guess: numbers, money, long words */
      out.forEach(function (w) { var k = w.w.replace(/[^\w₹$%]/g, ""); w.hl = /\d|₹|\$|%/.test(k) || k.length >= 8; });
      words = out; saveWords();
      ED.setStatus("Transcribed " + out.length + " words in " + ((Date.now() - t0) / 1000).toFixed(1) + " s — pick a style, then Add to timeline", "ok");
    });
  }
  function fillTracks(names) {
    var sel = $("capTrack"), keep = sel.value;
    sel.innerHTML = '<option value="auto">Voice: auto</option><option value="all">All tracks</option>' + (names || []).map(function (n, i) { return '<option value="' + i + '">' + n + "</option>"; }).join("");
    sel.value = keep; if (sel.selectedIndex < 0) { sel.value = "auto"; }
  }

  /* ---------- render to alpha video ---------- */
  var stopFlag = false;
  function render() {
    if (!req) { ED.setStatus("Open this panel inside Premiere Pro.", "err"); return; }
    if (!words || !words.length) { ED.setStatus("Transcribe first.", "err"); return; }
    if (!FF) { ED.setStatus("Captions need ffmpeg: " + window.EDP.installHint("ffmpeg"), "err"); return; }
    ED.run("capInfo", JSON.stringify({ scope: "all" }), function (json) {
      var live; try { live = JSON.parse(json); } catch (e) { live = info; }
      var list = clone(mixList()), st = list[0], q = +$("capQuality").value || 1;
      var W = live.W, H = live.H, rate = live.fps, pages = C.paginate(words, st);
      if (!pages.length) { ED.setStatus("No captions to add.", "err"); return; }
      var a = Math.max(0, pages[0].t0 - 0.05), b = pages[pages.length - 1].t1 + 0.05;
      var meas = document.createElement("canvas").getContext("2d"), band = mixBand(meas, W, H, pages, list);
      var cw = Math.round(W * q / 2) * 2, ch = Math.max(2, Math.round(band.h * q / 2) * 2);
      var cv = document.createElement("canvas"); cv.width = cw; cv.height = ch;
      var ctx = cv.getContext("2d", { willReadFrequently: true });
      var dir = (ED.deckCache && ED.deckCache("Captions")) || pathMod.join(window.EDP.videos, "Edit Deck Captions");
      try { fs.mkdirSync(dir, { recursive: true }); } catch (e) {}
      var stamp = new Date().toISOString().replace(/[:T]/g, "-").slice(0, 19), name = "Captions " + (live.seq || "").replace(/[\/:*?"<>|]/g, "") + " " + stamp;
      var out = pathMod.join(dir, name + ".mov");
      var ff = cp.spawn(FF, ["-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", cw + "x" + ch, "-r", String(rate), "-i", "-", "-c:v", "qtrle", "-pix_fmt", "argb", out]);
      var ffErr = ""; ff.stderr.on("data", function (d) { ffErr += d; });
      var frames = Math.ceil((b - a) * rate), f = 0, lastKey = "x", lastBuf = null, blank = Buffer.alloc(cw * ch * 4), started = Date.now(), unique = 0;
      stopFlag = false; $("capStop").hidden = false; bar("capBar2", 0);
      ED.setStatus("Rendering captions…");
      function frameBuf(t) {
        var key = mixKey(pages, t, list);
        if (key === "blank") { lastKey = key; return blank; }
        if (key && key === lastKey && lastBuf) { return lastBuf; }
        ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.clearRect(0, 0, cw, ch);
        ctx.setTransform(q, 0, 0, q, 0, -band.y * q);
        mixDraw(ctx, W, H, pages, t, list);
        var img = ctx.getImageData(0, 0, cw, ch);
        lastBuf = Buffer.from(img.data.buffer); lastKey = key || ("u" + f); unique++;
        return lastBuf;
      }
      (function pump() {
        var budget = Date.now() + 30;
        while (f < frames) {
          if (stopFlag) { ff.stdin.end(); finish(true); return; }
          var t = a + (f + 0.5) / rate, buf = frameBuf(t); f++;
          if (!ff.stdin.write(buf)) { ff.stdin.once("drain", pump); tick2(); return; }
          if (Date.now() > budget) { tick2(); setTimeout(pump, 0); return; }
        }
        ff.stdin.end(); tick2();
      })();
      function tick2() { bar("capBar2", f / frames); }
      ff.on("close", function (code) { if (!stopFlag) { finish(false, code); } });
      function finish(stopped, code) {
        $("capStop").hidden = true; bar("capBar2", null);
        if (stopped) { ED.setStatus("Stopped.", "err"); try { fs.unlinkSync(out); } catch (e) {} return; }
        if (code !== 0) { ED.setStatus("Render failed: " + ffErr.slice(0, 160), "err"); return; }
        var secs = ((Date.now() - started) / 1000).toFixed(1);
        fs.writeFileSync(out.replace(/\.mov$/, ".json"), JSON.stringify({ words: words, style: st, styles: list, order: mixOrder, info: info }));
        var arg = { path: out, start: a, dur: b - a, W: W, H: H, bandY: band.y, bandH: band.h, q: q, name: name, count: pages.length, replaceNode: editNode };
        ED.setStatus("Placing captions… (rendered " + frames + " frames in " + secs + " s)");
        ED.run("capPlace", JSON.stringify(arg), null, function () { void unique; });
      }
    });
  }
  /* Premiere's native caption track via SRT */
  function srt() {
    if (!words || !words.length) { ED.setStatus("Transcribe first.", "err"); return; }
    var pages = C.paginate(words, current()), lines = [];
    function ts(t) { t = Math.max(0, t); var h = Math.floor(t / 3600), m = Math.floor(t / 60) % 60, s = Math.floor(t) % 60, ms = Math.round((t % 1) * 1000); if (ms === 1000) { ms = 999; } return [h, m, s].map(function (v) { return ("0" + v).slice(-2); }).join(":") + "," + ("00" + ms).slice(-3); }
    pages.forEach(function (p, i) { lines.push(String(i + 1), ts(p.t0) + " --> " + ts(p.t1), p.words.map(function (w) { return w.w; }).join(" "), ""); });
    var dir = (ED.deckCache && ED.deckCache("Captions")) || pathMod.join(window.EDP.videos, "Edit Deck Captions"); try { fs.mkdirSync(dir, { recursive: true }); } catch (e) {}
    var file = pathMod.join(dir, "Captions " + new Date().toISOString().replace(/[:T]/g, "-").slice(0, 19) + ".srt");
    fs.writeFileSync(file, lines.join("\n"), "utf8");
    ED.run("capSRT", JSON.stringify({ path: file, count: pages.length }));
  }
  function loadExisting() {
    ED.run("capSelected", "", function (json) {
      var o; try { o = JSON.parse(json); } catch (e) { return; }
      var side = o.path.replace(/\.[^.]+$/, ".json");
      if (!fs.existsSync(side)) { ED.setStatus("That clip wasn't made by Edit Deck captions.", "err"); return; }
      var d = JSON.parse(fs.readFileSync(side, "utf8"));
      words = d.words; info = d.info; put("info", info); editNode = o.node;
      style = d.style; styleId = d.style.id; put("style", styleId);
      multi = (d.styles || []).length > 1 ? d.styles.map(function (x) { return x.id; }) : []; put("multi", multi);
      if (d.order) { mixOrder = d.order; put("mixOrder", mixOrder); }
      d.styles && d.styles.slice(1).forEach(function (x) { if (findStyle(x.id).id !== x.id) { x.mine = true; x.cat = "Mine"; mine.push(x); put("mine", mine); } });
      renderGrid(); renderMix();
      fillForm(); saveWords(); sizePreview();
      ED.setStatus("Loaded — edit, then Add to timeline updates that clip in place", "ok");
    });
  }

  /* ---------- wiring ---------- */
  function init() {
    renderCats(); fontList(); pick(findStyle(styleId).id, true); renderGrid(); sizePreview();
    renderMix();
    if (words) { renderList(); }
    $("capCats").onclick = function (e) { var b = e.target.closest("[data-cat]"); if (!b) { return; } cat = b.dataset.cat; put("cat", cat); renderCats(); renderGrid(); };
    $("capSearch").oninput = renderGrid;
    $("capMix").onclick = function (e) {
      var b = e.target.closest("button"); if (!b) { return; }
      if (b.dataset.mm) { multiMode = !multiMode; if (multiMode && multi.indexOf(styleId) < 0) { multi = [styleId]; } }
      if (b.dataset.mo) { mixOrder = b.dataset.mo; put("mixOrder", mixOrder); pvKey = ""; }
      if (b.dataset.mc) { multi = []; put("multi", multi); multiMode = false; }
      renderMix();
    };
    $("capGrid").onclick = function (e) {
      var del = e.target.closest("[data-del]");
      if (del) { e.stopPropagation(); mine = mine.filter(function (s) { return s.id !== del.dataset.del; }); put("mine", mine); renderGrid(); return; }
      var b = e.target.closest(".cap-st"); if (!b) { return; }
      if (multiMode || e.metaKey || e.ctrlKey || e.shiftKey) { toggleMix(b.dataset.id); } else { pick(b.dataset.id); }
      renderList();
    };
    document.querySelectorAll("#capForm input, #capForm select").forEach(function (el) {
      el.addEventListener(el.type === "range" || el.type === "color" || el.type === "text" || el.type === "number" ? "input" : "change", function () { readForm(); renderList(); });
    });
    $("capSaveStyle").onclick = function () {
      readForm();
      var s = clone(current()), n = $("capStyleName").value.trim() || ("My style " + (mine.length + 1));
      s.id = "mine" + Date.now(); s.name = n; s.cat = "Mine"; s.mine = true; mine.push(s); put("mine", mine);
      cat = "Mine"; put("cat", cat); renderCats(); renderGrid(); pick(s.id);
      ED.setStatus("Saved style “" + n + "”", "ok");
    };
    $("capModel").onchange = modelStatus; modelStatus();
    $("capGo").onclick = transcribe;
    $("capLoad").onclick = loadExisting;
    $("capAdd").onclick = render;
    $("capSRT").onclick = srt;
    $("capStop").onclick = function () { stopFlag = true; };
    $("capList").addEventListener("click", function (e) {
      var go = e.target.closest("[data-go]"); if (go) { ED.run("goTo", String(+go.dataset.go), function () {}); t0 = performance.now() - ((+go.dataset.go) - (listPages[0] ? listPages[0].t0 : 0)) * 1000; return; }
      var mg = e.target.closest("[data-merge]"), dl = e.target.closest("[data-del]");
      if (mg) { var i = +mg.dataset.merge, n = listPages[i + 1]; if (n) { n.words.forEach(function (w) { w.joinPrev = true; w.breakBefore = false; }); n.words[0].joinPrev = true; saveWords(); } return; }
      if (dl) { var pg = listPages[+dl.dataset.del]; if (pg) { words = words.filter(function (w) { return pg.words.indexOf(w) < 0; }); saveWords(); } return; }
      if (e.altKey && e.target.closest(".tx")) {
        var sel = window.getSelection(), node = sel.anchorNode, row = e.target.closest(".cap-row");
        if (node && row) {
          var txt = node.textContent || "", off = sel.anchorOffset, s0 = txt.lastIndexOf(" ", off - 1) + 1, e0 = txt.indexOf(" ", off); if (e0 < 0) { e0 = txt.length; }
          var w = txt.slice(s0, e0).trim(), pg2 = listPages[+row.dataset.i];
          pg2.words.forEach(function (x) { if (x.w === w) { x.hl = !x.hl; } }); saveWords();
        }
      }
    });
    $("capList").addEventListener("focusout", function (e) { var tx = e.target.closest(".tx"); if (tx) { commitRow(+tx.parentNode.dataset.i, tx); } });
    $("capList").addEventListener("keydown", function (e) { if (e.key === "Enter" && e.target.closest(".tx")) { e.preventDefault(); e.target.blur(); } });
    $("capReplGo").onclick = function () {
      var f = $("capFind").value, r = $("capRepl").value; if (!f || !words) { return; }
      var n = 0; words.forEach(function (w) { if (w.w.toLowerCase().replace(/[^\w]/g, "") === f.toLowerCase().replace(/[^\w]/g, "")) { w.w = w.w.replace(new RegExp(f.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i"), r); n++; } });
      saveWords(); ED.setStatus("Replaced " + n, "ok");
    };
    if (window.ResizeObserver) { new ResizeObserver(sizePreview).observe(pv); }
    requestAnimationFrame(tick);
  }
  init();
  ED.captions = { render: render, transcribe: transcribe, setWords: function (w) { words = w; saveWords(); } };
})();
