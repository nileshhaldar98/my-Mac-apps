/* Edit Deck — Mac / Windows differences in one place (paths, tools, drives, opening folders).
   Every other script uses window.EDP instead of hard-coded macOS paths. */
(function () {
  var req = window.require || (window.cep_node && window.cep_node.require);
  if (!req) { return; }
  var os = req("os"), path = req("path"), fs = req("fs"), cp = req("child_process");
  var WIN = process.platform === "win32";
  var HOME = os.homedir();
  var APPDATA = process.env.APPDATA || path.join(HOME, "AppData", "Roaming");
  var LOCAL = process.env.LOCALAPPDATA || path.join(HOME, "AppData", "Local");
  var PROGDATA = process.env.ProgramData || "C:\\ProgramData";
  var PROGFILES = process.env.ProgramFiles || "C:\\Program Files";
  var CONF = WIN ? path.join(APPDATA, "Edit Deck") : path.join(HOME, "Library/Application Support/Edit Deck");
  var COMMON = WIN ? path.join(APPDATA, "Adobe", "Common") : path.join(HOME, "Library/Application Support/Adobe/Common");
  var SYS_COMMON = WIN ? path.join(PROGDATA, "Adobe", "Common") : "/Library/Application Support/Adobe/Common";

  /* where command-line tools (ffmpeg, ffprobe, yt-dlp, whisper-cli) usually are */
  var BIN_DIRS = WIN
    ? [path.join(CONF, "bin"), path.join(LOCAL, "Microsoft", "WinGet", "Links"), path.join(PROGDATA, "chocolatey", "bin"),
       path.join(HOME, "scoop", "shims"), "C:\\ffmpeg\\bin", path.join(PROGFILES, "ffmpeg", "bin")]
    : ["/opt/homebrew/bin", "/usr/local/bin", path.join(HOME, ".local/bin")];
  var PATH_DIRS = BIN_DIRS.concat((process.env.PATH || process.env.Path || "").split(path.delimiter)).filter(Boolean);

  function isDir(p) { try { return fs.statSync(p).isDirectory(); } catch (e) { return false; } }

  var P = {
    win: WIN,
    mac: !WIN,
    home: HOME,
    confDir: CONF,
    adobeCommon: COMMON,
    sysAdobeCommon: SYS_COMMON,
    /* "Movies" on a Mac, "Videos" on Windows */
    videos: path.join(HOME, WIN ? "Videos" : "Movies"),
    fontDirs: WIN ? [path.join(LOCAL, "Microsoft", "Windows", "Fonts"), path.join(process.env.WINDIR || "C:\\Windows", "Fonts")]
                  : [path.join(HOME, "Library/Fonts"), "/Library/Fonts"],
    /* Windows fonts also need a registry entry, so Edit Deck doesn't install them there */
    fontInstallDir: WIN ? null : path.join(HOME, "Library/Fonts"),
    thisComputer: WIN ? "this PC" : "this Mac",
    fileManager: WIN ? "File Explorer" : "Finder",
    envPath: PATH_DIRS.join(path.delimiter),
    /* full path of a tool, or null */
    which: function (name) {
      var names = WIN ? [name + ".exe", name + ".cmd", name] : [name];
      for (var i = 0; i < PATH_DIRS.length; i++) {
        for (var j = 0; j < names.length; j++) {
          var p = path.join(PATH_DIRS[i], names[j]);
          try { if (fs.statSync(p).isFile()) { return p; } } catch (e) {}
        }
      }
      return null;
    },
    installHint: function (tool) {
      return WIN ? "winget install " + ({ ffmpeg: "Gyan.FFmpeg", "yt-dlp": "yt-dlp.yt-dlp", "whisper-cpp": "ggerganov.whisper.cpp" }[tool] || tool)
                 : "brew install " + tool;
    },
    /* open a folder in Finder / File Explorer */
    open: function (p) { cp.execFile(WIN ? "explorer.exe" : "/usr/bin/open", [p]); },
    /* unzip a .zip into a folder */
    unzip: function (zip, out, cb) {
      if (WIN) {
        cp.execFile("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command",
          "Expand-Archive -LiteralPath $env:ED_ZIP -DestinationPath $env:ED_OUT -Force"],
          { env: Object.assign({}, process.env, { ED_ZIP: zip, ED_OUT: out }) }, cb);
      } else {
        cp.execFile("/usr/bin/ditto", ["-x", "-k", zip, out], cb);
      }
    },
    /* LUT folders that Premiere itself ships */
    premiereLutDirs: function () {
      var out = [];
      try {
        if (WIN) {
          var adobe = path.join(PROGFILES, "Adobe");
          fs.readdirSync(adobe).forEach(function (a) {
            if (/^Adobe Premiere Pro/.test(a)) { out.push(path.join(adobe, a, "Lumetri", "LUTs")); }
          });
        } else {
          fs.readdirSync("/Applications").forEach(function (a) {
            if (!/^Adobe Premiere Pro/.test(a)) { return; }
            fs.readdirSync(path.join("/Applications", a)).forEach(function (b) {
              if (/\.app$/.test(b)) { out.push(path.join("/Applications", a, b, "Contents/Lumetri/LUTs")); }
            });
          });
        }
      } catch (e) {}
      return out;
    },
    /* the drive part of a path when it's an external drive: "/Volumes/X" or "E:\" ("" for the system disk) */
    volumeOf: function (p) {
      p = p || "";
      if (WIN) {
        var m = /^([A-Za-z]):/.exec(p);
        if (!m) { return ""; }
        var sys = (process.env.SystemDrive || "C:").charAt(0).toUpperCase();
        return m[1].toUpperCase() === sys ? "" : m[1].toUpperCase() + ":\\";
      }
      var v = /^\/Volumes\/[^\/]+/.exec(p);
      return v ? v[0] : "";
    },
    driveName: function (p) {
      var v = P.volumeOf(p);
      if (!v) { return "drive"; }
      return WIN ? v.replace(/\\$/, "") : v.replace("/Volumes/", "");
    },
    /* a token that changes when drives are plugged in or out */
    drivesSignature: function () {
      try { return WIN ? P.drives().join("|") : fs.readdirSync("/Volumes").join("|"); } catch (e) { return ""; }
    },
    /* writable external drives */
    drives: function () {
      var out = [];
      if (WIN) {
        var sys = (process.env.SystemDrive || "C:").charAt(0).toUpperCase();
        "DEFGHIJKLMNOPQRSTUVWXYZ".split("").forEach(function (l) {
          if (l === sys) { return; }
          var p = l + ":\\";
          try { if (!isDir(p)) { return; } fs.accessSync(p, fs.constants.W_OK); out.push(p); } catch (e) {}
        });
        return out;
      }
      try {
        fs.readdirSync("/Volumes").forEach(function (n) {
          var p = path.join("/Volumes", n);
          try {
            if (n.charAt(0) === "." || fs.lstatSync(p).isSymbolicLink() || !isDir(p)) { return; }
            fs.accessSync(p, fs.constants.W_OK);
            out.push(p);
          } catch (e) {}
        });
      } catch (e) {}
      return out;
    },
    drivesRoot: WIN ? "" : "/Volumes",
    /* file:// URL for <img>/<video> src */
    fileURL: function (p) {
      var s = String(p).replace(/\\/g, "/");
      if (WIN) { s = "/" + s; }
      return "file://" + s.split("/").map(function (x, i) { return WIN && i === 1 ? x : encodeURIComponent(x); }).join("/");
    }
  };
  window.EDP = P;

  /* Windows: the panel's wording says "this PC" / "File Explorer" instead of "this Mac" / "Finder" */
  if (WIN) {
    document.addEventListener("DOMContentLoaded", function () {
      var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null), n;
      while ((n = w.nextNode())) {
        if (/this Mac|Finder/.test(n.nodeValue)) { n.nodeValue = n.nodeValue.replace(/this Mac/g, "this PC").replace(/Finder/g, "File Explorer"); }
      }
    });
  }
})();
