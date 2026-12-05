/* Edit Deck — Get tab: download a link (YouTube, Instagram, …) with yt-dlp into
   the library's Downloads folder, then optionally place it at the playhead. */
(function () {
  var req = window.require || (window.cep_node && window.cep_node.require);
  var $ = function (id) { return document.getElementById(id); };
  var ED = window.EditDeck;
  if (!req) { return; }
  var fs = req("fs"), pathMod = req("path"), cp = req("child_process"), os = req("os");

  var BIN_DIRS = ["/opt/homebrew/bin", "/usr/local/bin", pathMod.join(os.homedir(), ".local/bin")];
  var ENV_PATH = BIN_DIRS.concat((process.env.PATH || "").split(":")).join(":");
  var proc = null, info = null, lastFile = null;

  function ytdlp() {
    for (var i = 0; i < BIN_DIRS.length; i++) {
      var p = pathMod.join(BIN_DIRS[i], "yt-dlp");
      if (fs.existsSync(p)) { return p; }
    }
    return null;
  }

  function tool(name) {
    for (var i = 0; i < BIN_DIRS.length; i++) {
      var p = pathMod.join(BIN_DIRS[i], name);
      if (fs.existsSync(p)) { return p; }
    }
    return null;
  }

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

  function check() {
    var url = $("dlUrl").value.trim();
    if (!/^https?:\/\//i.test(url)) { ED.setStatus("Paste a full link starting with https://", "err"); return; }
    var bin = ytdlp();
    show("dlMissing", !bin);
    if (!bin) { return; }
    show("dlInfo", false); show("dlProg", false);
    ED.setStatus("Checking link…", "ok");
    cp.execFile(bin, ["-J", "--no-playlist", "--no-warnings", url], { env: { PATH: ENV_PATH, HOME: os.homedir() }, maxBuffer: 64 * 1024 * 1024 }, function (err, stdout, stderr) {
      if (err) { ED.setStatus("Couldn't read that link: " + String(stderr || err.message).split("\n").filter(Boolean).pop(), "err"); return; }
      try { info = JSON.parse(stdout); } catch (e) { ED.setStatus("Unexpected reply from yt-dlp.", "err"); return; }
      info._url = url;
      $("dlTitle").textContent = info.title || info.id;
      $("dlMeta").textContent = [info.extractor_key, info.uploader, fmtDur(info.duration)].filter(Boolean).join(" · ");
      $("dlThumb").src = info.thumbnail || "";
      fillDest();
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

  function start(q) {
    if (!info || proc) { return; }
    var bin = ytdlp();
    if (!bin) { show("dlMissing", true); return; }
    var dest = $("dlDest").value;
    try { fs.mkdirSync(dest, { recursive: true }); } catch (e) { ED.setStatus("Can't create " + dest, "err"); return; }
    lastFile = null;
    show("dlProg", true); show("dlAdd", false); show("dlCancel", true);
    $("dlBar").style.width = "0";
    $("dlProgText").textContent = "Starting…";
    var kind = q === "mp3" ? "a" : "v", buf = "", errTail = "";
    proc = cp.spawn(bin, argsFor(q, dest).concat([info._url]), { env: { PATH: ENV_PATH, HOME: os.homedir() } });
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
          $("dlProgText").textContent = err.message === "cancelled" ? "Cancelled." : "Couldn't convert the video for Premiere — install ffmpeg: brew install ffmpeg";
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
