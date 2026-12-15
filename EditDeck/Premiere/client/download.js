/* Edit Deck — Get tab: download a link (YouTube, Instagram, …) with yt-dlp into
   the library's Downloads folder, then optionally place it at the playhead. */
(function () {
  var req = window.require || (window.cep_node && window.cep_node.require);
  var $ = function (id) { return document.getElementById(id); };
  var ED = window.EditDeck;
  if (!req) { return; }
  var fs = req("fs"), pathMod = req("path"), cp = req("child_process"), os = req("os");

  var EDP = window.EDP;
  var ENV_PATH = EDP.envPath;
  var proc = null, info = null, lastFile = null;

  function ytdlp() { return EDP.which("yt-dlp"); }

  function tool(name) { return EDP.which(name); }

  /* Premiere can't decode VP9 / AV1 (common on Instagram & YouTube) — it imports
     only the audio. Check the video codec and convert to H.264 when needed. */
  var EDIT_OK = { h264: 1, hevc: 1, prores: 1, mpeg4: 1, mpeg2video: 1, dnxhd: 1, mjpeg: 1 };
  function makeEditable(file, done) {
    var probe = tool("ffprobe"), ff = tool("ffmpeg");
    if (!probe || !ff) { done(null); return; }
    cp.execFile(probe, ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height:format=duration", "-of", "json", file], function (err, out) {
      var j = {}; try { j = JSON.parse(out); } catch (e) {}
      var st = (j.streams || [])[0], dur = Number((j.format || {}).duration) || 0;
      if (err || !st || EDIT_OK[st.codec_name]) { done(null); return; }
      /* size by the short side, so a vertical 1080×1920 reel isn't treated as 4K */
      var short = Math.min(st.width || 1080, st.height || 1080), rate = short >= 2000 ? "35M" : short >= 1000 ? "10M" : "6M";
      var tmp = pathMod.join(pathMod.dirname(file), "." + pathMod.basename(file).replace(/\.[^.]+$/, "") + ".edtmp.mp4");   /* hidden while converting */
      function run(attempts) {
        var vargs = attempts[0];
        $("dlProgText").textContent = "Converting " + String(st.codec_name).toUpperCase() + " → H.264 for Premiere…";
        $("dlBar").style.width = "0";
        var c = cp.spawn(ff, ["-y", "-v", "error", "-progress", "pipe:1"].concat(vargs.inp, ["-i", file], vargs.out,
          ["-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", tmp]));
        proc = c;
        c.stdout.on("data", function (d) {
          var m = /out_time_ms=(\d+)/.exec(d.toString());
          if (m && dur) {
            var pc = Math.min(100, (Number(m[1]) / 1e6) / dur * 100);
            $("dlBar").style.width = pc.toFixed(0) + "%";
            $("dlProgText").textContent = "Converting to H.264 for Premiere… " + pc.toFixed(0) + "%";
          }
        });
        c.on("close", function (code) {
          proc = null;
          if (code === 0 && fs.existsSync(tmp)) {
            try { fs.renameSync(tmp, file); } catch (e) { done(e); return; }
            done(null, st.codec_name);
          } else {
            try { fs.unlinkSync(tmp); } catch (e) {}
            if (attempts.length > 1 && code !== null) { run(attempts.slice(1)); } else { done(new Error(code === null ? "cancelled" : "conversion failed")); }
          }
        });
      }
      /* fastest first: GPU decode + GPU encode (frames never leave the GPU),
         then CPU decode + GPU encode, then software x264 */
      var vt = ["-c:v", "h264_videotoolbox", "-b:v", rate, "-profile:v", "high", "-prio_speed", "1"];
      run([
        { inp: ["-hwaccel", "videotoolbox", "-hwaccel_output_format", "videotoolbox_vld"], out: vt },
        { inp: [], out: vt.concat(["-pix_fmt", "yuv420p"]) },
        { inp: [], out: ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p"] }
      ]);
    });
  }

  function show(id, on) { $(id).hidden = !on; }
  function fmtDur(s) {
    if (!s) { return ""; }
    s = Math.round(s);
    var m = Math.floor(s / 60), h = Math.floor(m / 60);
    return (h ? h + ":" + String(m % 60).padStart(2, "0") : m) + ":" + String(s % 60).padStart(2, "0");
  }

  function fillDest() {
    var roots = ED.libRoots ? ED.libRoots() : [];
    var opts = roots.map(function (r) { return pathMod.join(r, "Downloads"); });
    opts.push(pathMod.join(os.homedir(), "Downloads"));
    $("dlDest").innerHTML = opts.map(function (p) { return '<option value="' + p.replace(/"/g, "&quot;") + '">' + p.replace(os.homedir(), "~") + "</option>"; }).join("");
  }

  /* ---------- any link: direct files, Drive/Dropbox shares, Spotify ---------- */
  var ENVX = function () { return Object.assign({}, process.env, { PATH: ENV_PATH, HOME: os.homedir() }); };
  var UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126 Safari/537.36";
  function directUrl(u) {
    var m = /drive\.google\.com\/(?:file\/d\/|open\?id=|uc\?.*id=)([\w-]+)/.exec(u);
    if (m) { return "https://drive.usercontent.google.com/download?id=" + m[1] + "&export=download&confirm=t"; }
    if (/dropbox\.com\//.test(u)) { return u.replace(/([?&])dl=0/, "$1dl=1") + (/[?&]dl=1/.test(u) ? "" : (u.indexOf("?") > 0 ? "&dl=1" : "?dl=1")); }
    return u;
  }
  /* HEAD-like probe: final content type + file name, without downloading the body */
  function probe(u, cb) {
    cp.execFile("curl", ["-sIL", "-A", UA, "--max-time", "20", u], { env: ENVX(), maxBuffer: 4 * 1024 * 1024 }, function (err, out) {
      var blocks = String(out || "").split(/\r?\n\r?\n/).filter(function (b) { return /^HTTP/i.test(b.trim()); });
      var last = blocks.length ? blocks[blocks.length - 1] : "";
      var ct = (/^content-type:\s*([^;\r\n]+)/im.exec(last) || [])[1] || "";
      var cd = (/^content-disposition:.*filename\*?=(?:UTF-8'')?"?([^";\r\n]+)/im.exec(last) || [])[1] || "";
      var len = Number((/^content-length:\s*(\d+)/im.exec(last) || [])[1]) || 0;
      cb({ type: ct.toLowerCase().trim(), name: cd ? decodeURIComponent(cd) : "", size: len });
    });
  }
  function nameFrom(u, p) {
    var n = p.name;
    if (!n) { try { n = decodeURIComponent(new URL(u).pathname.split("/").pop() || ""); } catch (e) { n = ""; } }
    n = String(n || "download").replace(/[\/:*?"<>|]/g, "_").slice(0, 120);
    if (!/\.[a-z0-9]{2,5}$/i.test(n)) {
      var ext = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png", "image/gif": "gif", "image/webp": "webp", "video/mp4": "mp4",
        "video/quicktime": "mov", "audio/mpeg": "mp3", "audio/wav": "wav", "audio/x-wav": "wav", "application/zip": "zip", "image/svg+xml": "svg" }[p.type];
      if (ext) { n += "." + ext; }
    }
    return n;
  }
  function fmtSize(b) { return !b ? "" : b > 1e9 ? (b / 1e9).toFixed(1) + " GB" : b > 1e6 ? (b / 1e6).toFixed(1) + " MB" : Math.max(1, Math.round(b / 1e3)) + " KB"; }
  function showFile(u, p) {
    info = { _url: u, _direct: true, _name: nameFrom(u, p), _type: p.type };
    $("dlTitle").textContent = info._name;
    $("dlMeta").textContent = [p.type || "file", fmtSize(p.size)].filter(Boolean).join(" · ");
    $("dlThumb").removeAttribute("src");
    fillDest(); setChoices("file");
    show("dlInfo", true);
    ED.setStatus("Ready to download the file", "ok");
  }
  function setChoices(mode) {
    document.querySelectorAll("#dlChoices button").forEach(function (b) {
      b.hidden = mode === "file" ? b.dataset.q !== "file" : mode === "audio" ? b.dataset.q !== "mp3" : b.dataset.q === "file";
    });
  }
  /* Spotify streams are DRM-locked: read the track name + artist from the page, then get that song from YouTube as MP3 */
  function spotify(u) {
    ED.setStatus("Reading the Spotify page…", "ok");
    /* plain curl agent: Spotify serves the full player (no meta tags) to browsers */
    cp.execFile("curl", ["-sL", "--max-time", "20", u], { env: ENVX(), maxBuffer: 16 * 1024 * 1024 }, function (err, html) {
      var meta = function (k) { var m = new RegExp('<meta[^>]+(?:property|name)="' + k + '"[^>]+content="([^"]*)"', "i").exec(html || ""); return m ? m[1].replace(/&amp;/g, "&").replace(/&#x27;|&#39;/g, "'").replace(/&quot;/g, '"') : ""; };
      var title = meta("og:title"), desc = meta("og:description"), img = meta("og:image");
      if (!title) { ED.setStatus("Couldn't read that Spotify link.", "err"); return; }
      var artist = /\/(track|album)\//.test(u) ? (desc.split(" · ")[0] || "") : "";
      if (/\/(playlist|album|show)\//.test(u)) { ED.setStatus("Spotify: paste a single song link (playlists and albums aren't supported).", "err"); return; }
      info = { _url: "ytsearch1:" + title + " " + artist + " audio", title: title, _spotify: true };
      $("dlTitle").textContent = title;
      $("dlMeta").textContent = (artist ? artist + " · " : "") + "Spotify — saved as MP3 from the matching YouTube upload";
      if (img) { $("dlThumb").src = img; } else { $("dlThumb").removeAttribute("src"); }
      fillDest(); setChoices("audio");
      show("dlInfo", true);
      ED.setStatus("Ready: download as MP3", "ok");
    });
  }

  function check() {
    var url = $("dlUrl").value.trim();
    if (!/^https?:\/\//i.test(url)) { ED.setStatus("Paste a full link starting with https://", "err"); return; }
    if (proc) { ED.setStatus("A download is still running — cancel it first.", "err"); return; }
    show("dlInfo", false); show("dlProg", false); show("dlMissing", false);
    if (/open\.spotify\.com\//.test(url)) { if (!ytdlp()) { show("dlMissing", true); return; } spotify(url); return; }
    var du = directUrl(url);
    ED.setStatus("Checking link…", "ok");
    probe(du, function (p) {
      /* anything that isn't a web page is a file: download it as is */
      if (p.type && !/text\/html|application\/xhtml/.test(p.type) && !/youtube|youtu\.be|instagram|tiktok|vimeo|facebook|fb\.watch|twitter|x\.com/i.test(url)) { showFile(du, p); return; }
      if (du !== url) { showFile(du, p); return; }
      checkMedia(url);
    });
  }

  function checkMedia(url) {
    var bin = ytdlp();
    show("dlMissing", !bin);
    if (!bin) { return; }
    show("dlInfo", false); show("dlProg", false);
    ED.setStatus("Checking link…", "ok");
    cp.execFile(bin, ["-J", "--no-playlist", "--no-warnings", url], { env: Object.assign({}, process.env, { PATH: ENV_PATH, HOME: os.homedir() }), maxBuffer: 64 * 1024 * 1024 }, function (err, stdout, stderr) {
      if (err) {
        /* not a video page: offer the page's own file (or say what went wrong) */
        var why = String(stderr || err.message).split("\n").filter(Boolean).pop() || "";
        probe(url, function (p) {
          if (p.type && !/text\/html/.test(p.type)) { showFile(url, p); return; }
          ED.setStatus(/Unsupported URL/i.test(why) ? "No video or file found on that page." : "Couldn't read that link: " + why, "err");
        });
        return;
      }
      try { info = JSON.parse(stdout); } catch (e) { ED.setStatus("Unexpected reply from yt-dlp.", "err"); return; }
      info._url = url;
      $("dlTitle").textContent = info.title || info.id;
      $("dlMeta").textContent = [info.extractor_key, info.uploader, fmtDur(info.duration)].filter(Boolean).join(" · ");
      $("dlThumb").src = info.thumbnail || "";
      fillDest(); setChoices("video");
      /* what sizes exist? (short side, so vertical 2160×3840 counts as 4K) */
      var top = 0;
      (info.formats || []).forEach(function (f) { if (f.vcodec && f.vcodec !== "none" && f.width && f.height) { top = Math.max(top, Math.min(f.width, f.height)); } });
      $("dl4k").hidden = top < 2160; $("dl1440").hidden = top < 1440;
      var lbl = top >= 4320 ? "8K" : top >= 2160 ? "4K" : top >= 1440 ? "1440p" : top >= 1080 ? "1080p" : top ? top + "p" : "";
      $("dlBest").querySelector("span").textContent = "Video · Best" + (lbl ? " (" + lbl + ")" : "");
      if (top >= 1440) { $("dlMeta").textContent += " · up to " + lbl + " — converted to H.264 for Premiere"; }
      show("dlInfo", true);
      ED.setStatus("Choose what to download", "ok");
    });
  }

  function argsFor(q, dest) {
    var a = ["--no-playlist", "--no-warnings", "--no-mtime", "--newline", "--progress",
      "--progress-template", "download:EDPROG %(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
      "--print", "after_move:EDFILE %(filepath)s",
      "-P", dest, "-o", "%(title).100B [%(id)s].%(ext)s"];
    if (q === "mp3") { return a.concat(["-x", "--audio-format", "mp3", "--audio-quality", "0"]); }
    /* prefer H.264/AAC at the chosen size; anything else is converted afterwards */
    var sort = q === "best" ? "res,vcodec:h264,acodec:aac" : "res:" + q + ",vcodec:h264,acodec:aac";
    return a.concat(["-f", "bv*+ba/b", "-S", sort, "--merge-output-format", "mp4"]);
  }

  function startFile() {
    var dest = $("dlDest").value;
    try { fs.mkdirSync(dest, { recursive: true }); } catch (e) { ED.setStatus("Can't create " + dest, "err"); return; }
    var name = info._name, out = pathMod.join(dest, name), n = 1;
    while (fs.existsSync(out)) { out = pathMod.join(dest, name.replace(/(\.[^.]+)?$/, " (" + (++n) + ")$1")); }
    var part = out + ".part";
    show("dlProg", true); show("dlAdd", false); show("dlCancel", true);
    $("dlBar").style.width = "0"; $("dlProgText").textContent = "Starting…";
    proc = cp.spawn("curl", ["-L", "-f", "-A", UA, "-#", "-o", part, info._url], { env: ENVX() });
    proc.stderr.on("data", function (d) {
      var m = /([\d.]+)%/.exec(String(d).split("\r").pop() || "");
      if (m) { $("dlBar").style.width = m[1] + "%"; $("dlProgText").textContent = "Downloading " + m[1] + "%"; }
    });
    proc.on("close", function (code) {
      proc = null; show("dlCancel", false);
      if (code !== 0) { try { fs.unlinkSync(part); } catch (e) {} $("dlProgText").textContent = code === null ? "Cancelled." : "Download failed (the link may need a sign-in)."; ED.setStatus("Download didn't finish", "err"); return; }
      try { fs.renameSync(part, out); } catch (e) {}
      lastFile = out;
      $("dlBar").style.width = "100%";
      $("dlProgText").textContent = "Saved: " + pathMod.basename(out);
      ED.setStatus("Downloaded " + pathMod.basename(out), "ok");
      var kind = /\.(mp4|mov|m4v|webm|mkv)$/i.test(out) ? "v" : /\.(mp3|wav|m4a|aac|aif+|flac|ogg)$/i.test(out) ? "a" : /\.(png|jpe?g|gif|webp|tiff?|psd)$/i.test(out) ? "i" : "";
      if (kind) {
        var asset = { path: out, name: pathMod.basename(out), cat: "Downloads", type: kind };
        $("dlAdd").onclick = function () { ED.libAdd(asset); };
        show("dlAdd", true);
        if ($("dlAutoAdd").checked) { ED.libAdd(asset); }
      } else {
        $("dlAdd").querySelector("span").textContent = "Show in Finder";
        $("dlAdd").onclick = function () { EDP.open(pathMod.dirname(out)); };
        show("dlAdd", true);
      }
      if (ED.libRescan) { ED.libRescan(true); }
    });
  }

  function start(q) {
    if (!info || proc) { return; }
    if (q === "file") { startFile(); return; }
    $("dlAdd").querySelector("span").textContent = "Add to timeline";
    var bin = ytdlp();
    if (!bin) { show("dlMissing", true); return; }
    var dest = $("dlDest").value;
    try { fs.mkdirSync(dest, { recursive: true }); } catch (e) { ED.setStatus("Can't create " + dest, "err"); return; }
    lastFile = null;
    show("dlProg", true); show("dlAdd", false); show("dlCancel", true);
    $("dlBar").style.width = "0";
    $("dlProgText").textContent = "Starting…";
    var kind = q === "mp3" ? "a" : "v", buf = "", errTail = "";
    proc = cp.spawn(bin, argsFor(q, dest).concat([info._url]), { env: Object.assign({}, process.env, { PATH: ENV_PATH, HOME: os.homedir() }) });
    proc.stdout.on("data", function (d) {
      buf += d.toString();
      var lines = buf.split("\n");
      buf = lines.pop();
      lines.forEach(function (l) {
        var m = l.match(/EDPROG\s*([\d.]+)%\|([^|]*)\|(.*)/);
        if (m) {
          $("dlBar").style.width = m[1] + "%";
          $("dlProgText").textContent = "Downloading " + m[1] + "% · " + m[2].trim() + " · ETA " + m[3].trim();
        } else if (l.indexOf("EDFILE ") === 0) {
          lastFile = l.slice(7).trim();
        } else if (/Merger|ExtractAudio|ffmpeg/i.test(l)) {
          $("dlProgText").textContent = "Converting…";
        }
      });
    });
    proc.stderr.on("data", function (d) { errTail = (errTail + d.toString()).slice(-600); });
    proc.on("close", function (code) {
      proc = null;
      show("dlCancel", false);
      if (code !== 0 || !lastFile) {
        $("dlProgText").textContent = code === null ? "Cancelled." : "Failed: " + (errTail.split("\n").filter(Boolean).pop() || "unknown error");
        ED.setStatus("Download didn't finish", "err");
        return;
      }
      function finish(note) {
        $("dlBar").style.width = "100%";
        $("dlProgText").textContent = "Saved: " + pathMod.basename(lastFile) + (note ? " · " + note : "");
        ED.setStatus("Downloaded " + pathMod.basename(lastFile), "ok");
        var asset = { path: lastFile, name: pathMod.basename(lastFile), cat: "Downloads", type: kind };
        $("dlAdd").onclick = function () { ED.libAdd(asset); };
        show("dlAdd", true);
        if (ED.libRescan) { ED.libRescan(true); }
        if ($("dlAutoAdd").checked) { ED.libAdd(asset); }
      }
      if (kind !== "v") { finish(); return; }
      show("dlCancel", true);
      makeEditable(lastFile, function (err, from) {
        show("dlCancel", false);
        if (err) {
          $("dlProgText").textContent = err.message === "cancelled" ? "Cancelled." : "Couldn't convert the video for Premiere — install ffmpeg: " + EDP.installHint("ffmpeg") + "";
          ED.setStatus("Video needs converting before Premiere can show it", "err");
          return;
        }
        finish(from ? "converted from " + from.toUpperCase() + " to H.264" : "");
      });
    });
  }

  $("dlCheck").onclick = check;
  $("dlUrl").addEventListener("keydown", function (ev) { if (ev.key === "Enter") { check(); } });
  $("dlUrl").addEventListener("paste", function () { setTimeout(check, 50); });
  $("dlChoices").addEventListener("click", function (ev) { if (ev.target.dataset.q) { start(ev.target.dataset.q); } });
  $("dlCancel").onclick = function () { if (proc) { proc.kill("SIGTERM"); } };
  try { $("dlAutoAdd").checked = localStorage.getItem("ed.dlAutoAdd") === "1"; } catch (e) {}
  $("dlAutoAdd").onchange = function () { try { localStorage.setItem("ed.dlAutoAdd", $("dlAutoAdd").checked ? "1" : "0"); } catch (e) {} };
})();
