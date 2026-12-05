/* Edit Deck — composition guides drawn at the sequence's own size, customisable,
   saved as transparent PNGs and laid over the whole sequence. */
(function () {
  var ED = window.EditDeck;
  var $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  var PHI = (1 + Math.sqrt(5)) / 2;

  var GUIDES = [
    { id: "thirds", name: "Rule of Thirds" },
    { id: "grid", name: "Grid (custom divisions)", div: true },
    { id: "phi", name: "Golden Ratio (Phi Grid)" },
    { id: "spiral", name: "Golden Spiral", orient: true },
    { id: "triangles", name: "Golden Triangles", orient: true },
    { id: "diagonals", name: "Diagonals" },
    { id: "armature", name: "Harmonic Armature" },
    { id: "center", name: "Center Cross + Circle", circle: true },
    { id: "safe", name: "Safe Areas · Broadcast (Action 93% / Title 90%)" },
    { id: "safe80", name: "Safe Areas · Title 80% (legacy)" },
    { id: "tiktok", name: "Safe Zone · TikTok UI (approx)", dim: true, zone: [0.08, 0.25, 0.03, 0.15] },
    { id: "reels", name: "Safe Zone · Instagram Reels UI (approx)", dim: true, zone: [0.12, 0.20, 0.04, 0.12] },
    { id: "shorts", name: "Safe Zone · YouTube Shorts UI (approx)", dim: true, zone: [0.08, 0.22, 0.03, 0.14] },
    { id: "rects", name: "Golden Rectangles", orient: true },
    { id: "dynsym", name: "Dynamic Symmetry" },
    { id: "diag45", name: "Diagonal Method (45°)" },
    { id: "tri", name: "Triangle Composition" },
    { id: "radial", name: "Radial / Vanishing Point", div: true },
    { id: "horizon", name: "Horizon Lines (⅓ · ½ · ⅔)" },
    { id: "eyeline", name: "Eye Line & Headroom" },
    { id: "cross", name: "Center Crosshair (full)" },
    { id: "ruler", name: "Edge Ruler (5% ticks)" },
    { id: "a239", name: "Aspect Frame 2.39:1 (Scope)", dim: true, r: 2.39 },
    { id: "a185", name: "Aspect Frame 1.85:1", dim: true, r: 1.85 },
    { id: "a169", name: "Aspect Frame 16:9", dim: true, r: 16 / 9 },
    { id: "a45", name: "Aspect Frame 4:5 (Feed)", dim: true, r: 4 / 5 },
    { id: "a11", name: "Aspect Frame 1:1 (Square)", dim: true, r: 1 },
    { id: "a916", name: "Aspect Frame 9:16 (Reels / Shorts)", dim: true, r: 9 / 16 }
  ];

  var KEY = "ed.guideOpts";
  var opts = { color: "#ffd60a", thick: 3, opacity: 80, div: 4, orient: 0, dim: 55, circle: 20 };
  try { var s = JSON.parse(localStorage.getItem(KEY) || "null"); if (s) { for (var k in s) { opts[k] = s[k]; } } } catch (e) {}
  function saveOpts() { try { localStorage.setItem(KEY, JSON.stringify(opts)); } catch (e) {} }

  var seqW = 1920, seqH = 1080, seqName = "";

  /* ---------- drawing ---------- */
  function line(c, x1, y1, x2, y2) { c.beginPath(); c.moveTo(x1, y1); c.lineTo(x2, y2); c.stroke(); }
  function foot(px, py, ax, ay, bx, by) {
    var dx = bx - ax, dy = by - ay, t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy);
    return [ax + t * dx, ay + t * dy];
  }

  function draw(g, c, W, H, o) {
    var lw = Math.max(1, o.thick * Math.min(W, H) / 1080);
    c.clearRect(0, 0, W, H);
    c.save();
    c.globalAlpha = o.opacity / 100;
    c.strokeStyle = o.color;
    c.lineWidth = lw;
    c.lineCap = "round";
    var i, n;
    if (o.orient & 1 && (g.id === "spiral" || g.id === "triangles" || g.id === "rects")) { c.translate(W, 0); c.scale(-1, 1); }
    if (o.orient & 2 && (g.id === "spiral" || g.id === "triangles" || g.id === "rects")) { c.translate(0, H); c.scale(1, -1); }

    switch (g.id) {
      case "thirds":
        for (i = 1; i < 3; i++) { line(c, W * i / 3, 0, W * i / 3, H); line(c, 0, H * i / 3, W, H * i / 3); }
        break;
      case "grid":
        n = Math.max(2, o.div | 0);
        for (i = 1; i < n; i++) { line(c, W * i / n, 0, W * i / n, H); line(c, 0, H * i / n, W, H * i / n); }
        break;
      case "phi":
        [1 - 1 / PHI, 1 / PHI].forEach(function (f) { line(c, W * f, 0, W * f, H); line(c, 0, H * f, W, H * f); });
        break;
      case "spiral": {
        var x = 0, y = 0, w = W, h = H;
        c.save(); c.globalAlpha = o.opacity / 100 * 0.35; c.strokeRect(0, 0, W, H); c.restore();
        for (i = 0; i < 12; i++) {
          var d = i % 4, pw, ph;
          c.beginPath();
          if (d === 0) { pw = w / PHI; c.ellipse(x + pw, y + h, pw, h, 0, Math.PI, 1.5 * Math.PI); c.stroke(); sub(x + pw, y, x + pw, y + h); x += pw; w -= pw; }
          else if (d === 1) { ph = h / PHI; c.ellipse(x, y + ph, w, ph, 0, 1.5 * Math.PI, 2 * Math.PI); c.stroke(); sub(x, y + ph, x + w, y + ph); y += ph; h -= ph; }
          else if (d === 2) { pw = w / PHI; c.ellipse(x + w - pw, y, pw, h, 0, 0, 0.5 * Math.PI); c.stroke(); sub(x + w - pw, y, x + w - pw, y + h); w -= pw; }
          else { ph = h / PHI; c.ellipse(x + w, y + h - ph, w, ph, 0, 0.5 * Math.PI, Math.PI); c.stroke(); sub(x, y + h - ph, x + w, y + h - ph); h -= ph; }
          if (w < 2 || h < 2) { break; }
        }
        break;
      }
      case "safe80":
        c.strokeRect(W * 0.1, H * 0.1, W * 0.8, H * 0.8);
        break;
      case "rects": {
        var rx = 0, ry = 0, rw = W, rh = H;
        for (i = 0; i < 10; i++) {
          var dd = i % 4;
          if (dd === 0) { var q0 = rw / PHI; line(c, rx + q0, ry, rx + q0, ry + rh); rx += q0; rw -= q0; }
          else if (dd === 1) { var q1 = rh / PHI; line(c, rx, ry + q1, rx + rw, ry + q1); ry += q1; rh -= q1; }
          else if (dd === 2) { var q2 = rw / PHI; line(c, rx + rw - q2, ry, rx + rw - q2, ry + rh); rw -= q2; }
          else { var q3 = rh / PHI; line(c, rx, ry + rh - q3, rx + rw, ry + rh - q3); rh -= q3; }
        }
        c.strokeRect(0, 0, W, H);
        break;
      }
      case "dynsym": {
        line(c, 0, 0, W, H); line(c, W, 0, 0, H);
        /* reciprocals: from each corner, perpendicular to the diagonal it isn't on, out to the far edge */
        var ex = H * H / W;
        line(c, W, 0, W - ex, H); line(c, 0, 0, ex, H); line(c, 0, H, ex, 0); line(c, W, H, W - ex, 0);
        break;
      }
      case "diag45": {
        var m = Math.min(W, H);
        line(c, 0, 0, m, m); line(c, W, 0, W - m, m); line(c, 0, H, m, H - m); line(c, W, H, W - m, H - m);
        break;
      }
      case "tri":
        line(c, W / 2, 0, 0, H); line(c, W / 2, 0, W, H); line(c, 0, H * 2 / 3, W, H * 2 / 3);
        break;
      case "radial":
        n = Math.max(4, (o.div | 0) * 2);
        for (i = 0; i < n; i++) {
          var ang = i * 2 * Math.PI / n, L = Math.hypot(W, H);
          line(c, W / 2, H / 2, W / 2 + Math.cos(ang) * L, H / 2 + Math.sin(ang) * L);
        }
        break;
      case "horizon":
        [1 / 3, 0.5, 2 / 3].forEach(function (f, k) {
          if (k === 1) { c.setLineDash([lw * 5, lw * 4]); } else { c.setLineDash([]); }
          line(c, 0, H * f, W, H * f);
        });
        c.setLineDash([]);
        break;
      case "eyeline":
        line(c, 0, H / 3, W, H / 3);
        c.setLineDash([lw * 4, lw * 3]); line(c, 0, H * 0.1, W, H * 0.1); c.setLineDash([]);
        line(c, W / 2, H * 0.1, W / 2, H / 3);
        break;
      case "cross":
        line(c, W / 2, 0, W / 2, H); line(c, 0, H / 2, W, H / 2);
        break;
      case "ruler":
        for (i = 1; i < 20; i++) {
          var tl = (i % 2 ? 0.015 : 0.03) * Math.min(W, H);
          line(c, W * i / 20, 0, W * i / 20, tl); line(c, W * i / 20, H, W * i / 20, H - tl);
          line(c, 0, H * i / 20, tl, H * i / 20); line(c, W, H * i / 20, W - tl, H * i / 20);
        }
        break;
      case "triangles": {
        line(c, 0, 0, W, H);
        var f1 = foot(W, 0, 0, 0, W, H), f2 = foot(0, H, 0, 0, W, H);
        line(c, W, 0, f1[0], f1[1]); line(c, 0, H, f2[0], f2[1]);
        break;
      }
      case "diagonals":
        line(c, 0, 0, W, H); line(c, W, 0, 0, H);
        break;
      case "armature":
        line(c, 0, 0, W, H); line(c, W, 0, 0, H);
        [[0, 0], [W, 0], [0, H], [W, H]].forEach(function (p) {
          line(c, p[0], p[1], W - p[0], H / 2);
          line(c, p[0], p[1], W / 2, H - p[1]);
        });
        break;
      case "center": {
        var r = Math.min(W, H) * o.circle / 100, t = Math.min(W, H) * 0.04;
        line(c, W / 2 - t, H / 2, W / 2 + t, H / 2); line(c, W / 2, H / 2 - t, W / 2, H / 2 + t);
        c.beginPath(); c.arc(W / 2, H / 2, r, 0, 2 * Math.PI); c.stroke();
        c.save(); c.globalAlpha = o.opacity / 100 * 0.35; line(c, W / 2, 0, W / 2, H); line(c, 0, H / 2, W, H / 2); c.restore();
        break;
      }
      case "safe":
        [0.93, 0.9].forEach(function (f, k) {
          if (k) { c.setLineDash([lw * 4, lw * 3]); }
          c.strokeRect(W * (1 - f) / 2, H * (1 - f) / 2, W * f, H * f);
        });
        c.setLineDash([]);
        break;
      default:
        if (g.zone) {
          var zt = H * g.zone[0], zb = H * g.zone[1], zl = W * g.zone[2], zr = W * g.zone[3];
          if (o.dim > 0) {
            c.save(); c.globalAlpha = o.dim / 100; c.fillStyle = "#000";
            c.fillRect(0, 0, W, zt); c.fillRect(0, H - zb, W, zb); c.fillRect(0, zt, zl, H - zt - zb); c.fillRect(W - zr, zt, zr, H - zt - zb);
            c.restore();
          }
          c.strokeRect(zl, zt, W - zl - zr, H - zt - zb);
        }
        if (g.r) {
          var fw = W, fh = W / g.r;
          if (fh > H) { fh = H; fw = H * g.r; }
          var fx = (W - fw) / 2, fy = (H - fh) / 2;
          if (o.dim > 0) {
            c.save(); c.globalAlpha = o.dim / 100; c.fillStyle = "#000";
            c.fillRect(0, 0, W, fy); c.fillRect(0, fy + fh, W, H - fy - fh); c.fillRect(0, fy, fx, fh); c.fillRect(fx + fw, fy, W - fx - fw, fh);
            c.restore();
          }
          c.strokeRect(fx, fy, fw, fh);
        }
    }
    c.restore();
    function sub(x1, y1, x2, y2) { c.save(); c.globalAlpha = o.opacity / 100 * 0.35; line(c, x1, y1, x2, y2); c.restore(); }
  }

  /* ---------- preview UI ---------- */
  function controls(g) {
    var h = '<div class="gopts">' +
      '<label>Colour</label><input type="color" data-o="color" value="' + opts.color + '">' +
      '<label>Thickness</label><input type="range" data-o="thick" min="1" max="12" value="' + opts.thick + '">' +
      '<label>Opacity</label><input type="range" data-o="opacity" min="10" max="100" value="' + opts.opacity + '">';
    if (g.div) { h += '<label>Divisions</label><input type="range" data-o="div" min="2" max="12" value="' + opts.div + '">'; }
    if (g.orient) { h += '<label>Orientation</label><select data-o="orient"><option value="0">Top-left</option><option value="1">Top-right</option><option value="2">Bottom-left</option><option value="3">Bottom-right</option></select>'; }
    if (g.circle) { h += '<label>Circle size</label><input type="range" data-o="circle" min="5" max="50" value="' + opts.circle + '">'; }
    if (g.dim) { h += '<label>Dim outside</label><input type="range" data-o="dim" min="0" max="90" value="' + opts.dim + '">'; }
    return h + "</div>";
  }

  function preview(a, box) {
    var g = a.guide;
    box.innerHTML = '<div class="pname">' + a.name + '</div><canvas id="guideCanvas"></canvas>' + controls(g) +
      '<p class="hint" id="guideSize"></p><button class="a primary" id="guideAdd" style="width:100%;margin-top:6px"><span>Add over whole sequence</span></button>';
    var sel = box.querySelector('select[data-o="orient"]');
    if (sel) { sel.value = String(opts.orient); }
    function redraw() {
      var cv = $("guideCanvas"), scale = Math.min(1, 640 / Math.max(seqW, seqH));
      cv.width = Math.round(seqW * scale); cv.height = Math.round(seqH * scale);
      draw(g, cv.getContext("2d"), cv.width, cv.height, opts);
      $("guideSize").textContent = seqW + " × " + seqH + (seqName ? " · " + seqName : " · default size — open a sequence") + " · Enter / + adds it";
    }
    box.querySelectorAll("[data-o]").forEach(function (el) {
      el.addEventListener("input", function () {
        var k = el.dataset.o;
        opts[k] = k === "color" ? el.value : Number(el.value);
        saveOpts(); redraw();
      });
    });
    $("guideAdd").onclick = function () { add(a); };
    ED.run("seqInfo", "", function (res) {
      var p = res.split("|");
      seqW = +p[0] || 1920; seqH = +p[1] || 1080; seqName = p[2] || "";
      redraw();
    });
    redraw();
  }

  /* ---------- add ---------- */
  function add(a, done) {
    if (!req) { return; }
    var fs = req("fs"), pathMod = req("path");
    var roots = ED.libRoots ? ED.libRoots() : [];
    if (!roots.length) { ED.setStatus("Add a library folder first (Library › ⚙).", "err"); return; }
    ED.run("seqInfo", "", function (res) {
      var p = res.split("|");
      seqW = +p[0]; seqH = +p[1];
      var cv = document.createElement("canvas");
      cv.width = seqW; cv.height = seqH;
      draw(a.guide, cv.getContext("2d"), seqW, seqH, opts);
      var o = opts, tag = [o.color.replace("#", ""), o.thick, o.opacity, a.guide.div ? o.div : "", a.guide.orient ? o.orient : "", a.guide.circle ? o.circle : "", a.guide.dim ? o.dim : ""].join("-");
      var dir = pathMod.join(roots[0], ".Edit Deck Guides");
      var file = pathMod.join(dir, a.guide.id + "_" + seqW + "x" + seqH + "_" + tag + ".png");
      try {
        fs.mkdirSync(dir, { recursive: true });
        fs.writeFileSync(file, Buffer.from(cv.toDataURL("image/png").split(",")[1], "base64"));
      } catch (e) { ED.setStatus("Couldn't save the guide: " + e.message, "err"); return; }
      ED.run("placeGuide", file, null, done);
    });
  }

  ED.guides = {
    items: function () {
      return GUIDES.map(function (g) {
        return { path: "builtin:g:" + g.id, name: g.name, type: "g", cat: "Guides", sub: g.r ? "Aspect frames" : (/^(safe|safe80|tiktok|reels|shorts)$/.test(g.id) ? "Safe areas" : "Composition"),
          key: (g.name + " guides grid overlay composition " + (g.r ? "aspect ratio" : "")).toLowerCase(), guide: g };
      });
    },
    preview: preview,
    add: add
  };
})();
