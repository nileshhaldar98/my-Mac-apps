/* Edit Deck — Text: styled titles, pills and product cards as transparent overlays.
   Each text is saved as a PNG + a JSON of its settings, so "Edit selected" re-opens it
   and "Update" redraws it in place on the timeline. */
(function () {
  "use strict";
  var ED = window.EditDeck, $ = function (id) { return document.getElementById(id); };
  var req = window.require || (window.cep_node && window.cep_node.require);
  var fs = req ? req("fs") : null, pathMod = req ? req("path") : null;

  function get(k, d) { try { var v = localStorage.getItem("ed.txt." + k); return v === null ? d : JSON.parse(v); } catch (e) { return d; } }
  function put(k, v) { try { localStorage.setItem("ed.txt." + k, JSON.stringify(v)); } catch (e) {} }

  var SERIF = '"Playfair Display", "Didot", "Bodoni 72", Georgia, serif';
  var SANS = '"Montserrat", "Avenir Next", "Helvetica Neue", sans-serif';
  var BOLD = '"Poppins", "Avenir Next", "Helvetica Neue", sans-serif';

  /* palettes: dark (fill), light (card), accent (brand line), ink (text on light) */
  var PAL = {
    Teal: { dark: "#1F4E4A", light: "#FFFBF5", accent: "#2E7A72", ink: "#17302E" },
    Sage: { dark: "#4F6B58", light: "#F7F4EC", accent: "#6F8F76", ink: "#26352B" },
    Blush: { dark: "#8E4A50", light: "#FFF6F3", accent: "#B8666D", ink: "#4A2427" },
    Sand: { dark: "#6B4F35", light: "#FBF6EE", accent: "#9C7650", ink: "#3A2A1B" },
    Ink: { dark: "#1C1C1E", light: "#FFFFFF", accent: "#6E6E73", ink: "#1C1C1E" }
  };

  /* presets: what the text looks like. y = default vertical position (0 top → 1 bottom) */
  var PRESETS = [
    { id: "title", name: "Title pill", y: 0.15, text: "Dark Underarms?", hint: "Big hook title on a solid pill" },
    { id: "accent", name: "Accent pill", y: 0.72, text: "try these!", hint: "Italic serif on a light pill" },
    { id: "card", name: "Numbered card", y: 0.82, text: "Pigmentbio Sensitive Areas", sub: "BIODERMA", num: "1", hint: "Number badge, brand line and name" },
    { id: "label", name: "Label card", y: 0.82, text: "Dépiwhite Antiblemish Cream", sub: "ACM", hint: "Brand line and name, no number" },
    { id: "serif", name: "Serif", y: 0.5, text: "Consistency is key", hint: "Elegant serif with a soft shadow" },
    { id: "tracked", name: "Tracked caps", y: 0.9, text: "Dermatologist approved", hint: "Small spaced capitals on a pill" },
    { id: "darkcard", name: "Dark card", y: 0.82, text: "Nigrifix Underarm Roll-On", sub: "FIXDERMA", num: "3", hint: "Numbered card, dark version" },
    { id: "tip", name: "Tip", y: 0.8, text: "Patch test before using", sub: "TIP", hint: "Small label badge and a line" },
    { id: "quote", name: "Quote", y: 0.5, text: "Consistency beats intensity.", sub: "Dr. Pallavi", hint: "Quote card with an author line" },
    { id: "bignum", name: "Big number", y: 0.42, text: "products that work", num: "5", hint: "Huge number with a label" },
    { id: "lower", name: "Lower third", y: 0.78, text: "Dr. Pallavi Sharma", sub: "Dermatologist", hint: "Name and role, left side" },
    { id: "check", name: "Checklist", y: 0.6, text: "Gentle on skin\nFades dark spots\nNo white cast", hint: "One tick per line" },
    { id: "cap", name: "Caption style", y: 0.78, text: "use any caption design", hint: "Any of the caption styles, as still text" }
  ];
  function preset(id) { for (var i = 0; i < PRESETS.length; i++) { if (PRESETS[i].id === id) { return PRESETS[i]; } } return PRESETS[0]; }

  var state = get("state", { preset: "title", palette: "Teal", text: PRESETS[0].text, sub: "", num: "", size: 1, y: PRESETS[0].y, dur: 3, font: "" });
  var editNode = null, editFile = null;

  /* ---------- drawing ---------- */
  function rr(ctx, x, y, w, h, r) {
    r = Math.min(r, h / 2, w / 2);
    ctx.beginPath(); ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
  }
  function shadow(ctx, u, on) {
    if (on) { ctx.shadowColor = "rgba(20,40,38,.28)"; ctx.shadowBlur = 44 * u; ctx.shadowOffsetY = 16 * u; }
    else { ctx.shadowColor = "transparent"; ctx.shadowBlur = 0; ctx.shadowOffsetY = 0; }
  }
  function setFont(ctx, f, spacingEm, px) { ctx.font = f; try { ctx.letterSpacing = (spacingEm || 0) * px + "px"; } catch (e) {} }
  function serif(o) { return o.font ? '"' + o.font + '", ' + SERIF : SERIF; }
  /* look: "bold" = Poppins (the original reel look), "elegant" = Playfair Display */
  function bold(o) { return o.look !== "elegant"; }
  function main(o) { var b = bold(o) ? BOLD : SERIF; return o.font ? '"' + o.font + '", ' + b : b; }

  /* any caption style from the Captions tab, drawn as still text (no word highlighted) */
  function capStyle(ctx, W, H, o) {
    var C = window.EDCap;
    if (!C) { return; }
    var st = null;
    for (var i = 0; i < C.styles.length; i++) { if (C.styles[i].id === o.cap) { st = C.styles[i]; } }
    st = Object.assign({}, st || C.styles[0]);
    st.y = o.y; st.size = (st.size || 0.06) * (o.size || 1); st.inA = "none"; st.dur = 0;
    st.words = 99; st.chars = Math.max(st.chars || 20, 40);
    var words = String(o.text || "").split(/\s+/).filter(Boolean).map(function (w) { return { w: w, t0: 1e5, t1: 1e5 + 1 }; });
    if (!words.length) { return; }
    try { C.draw(ctx, W, H, [{ t0: 0, t1: 1e6, words: words }], 5, st); } catch (e) {}
  }

  /* o: settings, W/H: frame size. Draws centred at (W/2, H*o.y). */
  function draw(ctx, W, H, o) {
    var P = PAL[o.palette] || PAL.Teal, u = Math.min(W, H) / 1080 * (o.size || 1), cx = W / 2, cy = H * o.y, maxW = W * 0.92;
    var lines = String(o.text || "").split(/\n/), i, k;
    ctx.save(); ctx.textBaseline = "middle"; ctx.textAlign = "center";

    function fitPx(px, fontFn, spacing, list) {
      for (k = 0; k < 12; k++) {
        var wmax = 0; for (i = 0; i < list.length; i++) { setFont(ctx, fontFn(px), spacing, px); wmax = Math.max(wmax, ctx.measureText(list[i]).width); }
        if (wmax <= maxW * 0.86) { return { px: px, w: wmax }; }
        px *= 0.92;
      }
      return { px: px, w: wmax };
    }
    function pillBlock(fontFn, px0, spacing, fill, color, padX, padY, radius, shadowOn, upper) {
      var list = lines.map(function (l) { return upper ? l.toUpperCase() : l; });
      var f = fitPx(px0 * u, fontFn, spacing, list), px = f.px, lh = px * 1.22, h = list.length * lh;
      var bw = f.w + padX * 2 * u, bh = h + padY * 2 * u, x = cx - bw / 2, y = cy - bh / 2;
      shadow(ctx, u, shadowOn); ctx.fillStyle = fill; rr(ctx, x, y, bw, bh, radius * u); ctx.fill(); shadow(ctx, u, false);
      setFont(ctx, fontFn(px), spacing, px); ctx.fillStyle = color;
      for (i = 0; i < list.length; i++) { ctx.fillText(list[i], cx + (spacing ? spacing * px / 2 : 0), y + padY * u + lh * (i + 0.5) + px * 0.03); }
    }

    if (o.preset === "title") {
      if (bold(o)) { pillBlock(function (px) { return "800 " + px + "px " + main(o); }, 112, 0.02, P.dark, P.light, 70, 24, 40, true, true); }
      else { pillBlock(function (px) { return "700 " + px + "px " + main(o); }, 120, 0, P.dark, P.light, 68, 22, 40, true); }
    } else if (o.preset === "accent") {
      pillBlock(function (px) { return "italic " + (bold(o) ? 700 : 600) + " " + px + "px " + serif(o); }, 112, 0, P.light, P.dark, 64, 14, 40, true);
    } else if (o.preset === "tracked") {
      pillBlock(function (px) { return "500 " + px + "px " + SANS; }, 40, 0.22, P.dark, P.light, 56, 20, 30, false, true);
    } else if (o.preset === "cap") {
      capStyle(ctx, W, H, o);
    } else if (o.preset === "bignum") {
      var nn = String(o.num || "1"), npx = 330 * u;
      setFont(ctx, "800 " + npx + "px " + main(o), -0.02, npx);
      shadow(ctx, u, true); ctx.fillStyle = P.light; ctx.fillText(nn, cx, cy - npx * 0.18); shadow(ctx, u, false);
      var save = o.y; o = Object.assign({}, o); cy = cy + npx * 0.42;
      pillBlock(function (px) { return "700 " + px + "px " + main(o); }, 60, 0.02, P.dark, P.light, 50, 18, 34, false, true);
      o.y = save;
    } else if (o.preset === "lower") {
      var nm = lines.join(" "), role = String(o.sub || ""), lx = W * 0.06, npx2 = 64 * u, rpx = 34 * u;
      for (k = 0; k < 12; k++) { setFont(ctx, "700 " + npx2 + "px " + main(o), 0, npx2); if (ctx.measureText(nm).width + 60 * u <= W * 0.86) { break; } npx2 *= 0.93; rpx *= 0.93; }
      var nw2 = ctx.measureText(nm).width + 56 * u, nh = npx2 * 1.5;
      setFont(ctx, "600 " + rpx + "px " + SANS, 0.18, rpx); var rw = role ? ctx.measureText(role.toUpperCase()).width + 48 * u : 0, rh = rpx * 1.8;
      ctx.textAlign = "left";
      shadow(ctx, u, true); ctx.fillStyle = P.dark; rr(ctx, lx, cy - nh, nw2, nh, 18 * u); ctx.fill();
      if (role) { ctx.fillStyle = P.light; rr(ctx, lx, cy + 8 * u, rw, rh, 14 * u); ctx.fill(); }
      shadow(ctx, u, false);
      ctx.fillStyle = P.light; ctx.fillRect(lx, cy - nh, 10 * u, nh);
      setFont(ctx, "700 " + npx2 + "px " + main(o), 0, npx2); ctx.fillStyle = P.light; ctx.fillText(nm, lx + 30 * u, cy - nh / 2 + npx2 * 0.03);
      if (role) { setFont(ctx, "600 " + rpx + "px " + SANS, 0.18, rpx); ctx.fillStyle = P.dark; ctx.fillText(role.toUpperCase(), lx + 24 * u, cy + 8 * u + rh / 2); }
    } else if (o.preset === "check") {
      var cpx = 58 * u, rowH, cwid;
      for (k = 0; k < 12; k++) {
        setFont(ctx, "600 " + cpx + "px " + main(o), 0, cpx);
        cwid = 0; for (i = 0; i < lines.length; i++) { cwid = Math.max(cwid, ctx.measureText(lines[i]).width); }
        if (cwid + cpx * 2.4 + 120 * u <= maxW) { break; } cpx *= 0.93;
      }
      rowH = cpx * 1.7;
      var bw2 = cwid + cpx * 1.5 + 130 * u, bh2 = rowH * lines.length + 60 * u, bx = cx - bw2 / 2, by = cy - bh2 / 2;
      shadow(ctx, u, true); ctx.fillStyle = P.light; rr(ctx, bx, by, bw2, bh2, 40 * u); ctx.fill(); shadow(ctx, u, false);
      ctx.textAlign = "left";
      for (i = 0; i < lines.length; i++) {
        var ry = by + 30 * u + rowH * (i + 0.5), r0 = cpx * 0.55, ccx = bx + 50 * u + r0;
        ctx.fillStyle = P.dark; ctx.beginPath(); ctx.arc(ccx, ry, r0, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = P.light; ctx.lineWidth = r0 * 0.28; ctx.lineCap = "round"; ctx.lineJoin = "round";
        ctx.beginPath(); ctx.moveTo(ccx - r0 * 0.45, ry + r0 * 0.02); ctx.lineTo(ccx - r0 * 0.1, ry + r0 * 0.35); ctx.lineTo(ccx + r0 * 0.48, ry - r0 * 0.32); ctx.stroke();
        setFont(ctx, "600 " + cpx + "px " + main(o), 0, cpx); ctx.fillStyle = P.ink; ctx.fillText(lines[i], ccx + r0 + 30 * u, ry + cpx * 0.03);
      }
    } else if (o.preset === "quote") {
      var qpx = 66 * u, qlines = lines, qw;
      for (k = 0; k < 12; k++) {
        setFont(ctx, "italic 600 " + qpx + "px " + serif(o), 0, qpx);
        qw = 0; for (i = 0; i < qlines.length; i++) { qw = Math.max(qw, ctx.measureText(qlines[i]).width); }
        if (qw + 140 * u <= maxW) { break; } qpx *= 0.93;
      }
      var au = String(o.sub || ""), apx = qpx * 0.5, qlh = qpx * 1.25;
      var qbw = qw + 140 * u, qbh = qlh * qlines.length + (au ? apx * 2.2 : 0) + 150 * u, qx = cx - qbw / 2, qy = cy - qbh / 2;
      shadow(ctx, u, true); ctx.fillStyle = P.light; rr(ctx, qx, qy, qbw, qbh, 40 * u); ctx.fill(); shadow(ctx, u, false);
      setFont(ctx, "700 " + (150 * u) + "px " + serif(o), 0, 150 * u); ctx.fillStyle = P.accent; ctx.textAlign = "left"; ctx.fillText("\u201C", qx + 40 * u, qy + 70 * u);
      ctx.textAlign = "center"; setFont(ctx, "italic 600 " + qpx + "px " + serif(o), 0, qpx); ctx.fillStyle = P.ink;
      for (i = 0; i < qlines.length; i++) { ctx.fillText(qlines[i], cx, qy + 100 * u + qlh * (i + 0.5)); }
      if (au) { setFont(ctx, "600 " + apx + "px " + SANS, 0.2, apx); ctx.fillStyle = P.accent; ctx.fillText("— " + au.toUpperCase(), cx, qy + 100 * u + qlh * qlines.length + apx * 1.2); }
    } else if (o.preset === "serif") {
      var list = lines, f = fitPx(96 * u, function (px) { return "600 " + px + "px " + serif(o); }, 0, list), lh = f.px * 1.18;
      setFont(ctx, "600 " + f.px + "px " + serif(o), 0, f.px);
      ctx.shadowColor = "rgba(0,0,0,.45)"; ctx.shadowBlur = 30 * u; ctx.shadowOffsetY = 4 * u; ctx.fillStyle = "#ffffff";
      for (i = 0; i < list.length; i++) { ctx.fillText(list[i], cx, cy - (list.length - 1) * lh / 2 + i * lh); }
    } else {
      /* card / label: [number badge] + brand line + name on a light card */
      var dark = o.preset === "darkcard", tip = o.preset === "tip";
      var hasNum = (o.preset === "card" || dark) && String(o.num || "").length > 0, name = lines.join(" "), sub = tip ? "" : String(o.sub || "").toUpperCase();
      var tipTxt = tip ? String(o.sub || "TIP").toUpperCase() : "";
      var nameF = function (px) { return (bold(o) ? "700 " : "600 ") + px + "px " + main(o); }, subF = function (px) { return bold(o) ? "600 " + px + "px " + BOLD : "500 " + px + "px " + SANS; };
      var namePx = 68 * u, subPx = 30 * u, badge = hasNum ? 128 * u : 0, gap = hasNum ? 36 * u : 0, pad = 30 * u, padR = 62 * u;
      if (tip) { setFont(ctx, "700 " + (34 * u) + "px " + BOLD, 0.15, 34 * u); badge = ctx.measureText(tipTxt).width + 56 * u; gap = 30 * u; }
      for (k = 0; k < 12; k++) {
        setFont(ctx, nameF(namePx), 0, namePx); var nw = ctx.measureText(name).width;
        setFont(ctx, subF(subPx), 0.3, subPx); var sw = sub ? ctx.measureText(sub).width : 0;
        var tw = Math.max(nw, sw), cw = (hasNum || tip ? pad : padR) + badge + gap + tw + padR;
        if (cw <= maxW) { break; }
        namePx *= 0.93; subPx *= 0.93; badge *= 0.93;
      }
      var textH = namePx * 1.12 + (sub ? subPx * 1.35 : 0), chh = Math.max(badge, textH) + pad * 2;
      var x0 = cx - cw / 2, y0 = cy - chh / 2;
      var bgC = dark ? P.dark : P.light, fgC = dark ? P.light : P.dark;
      shadow(ctx, u, true); ctx.fillStyle = bgC; rr(ctx, x0, y0, cw, chh, 40 * u); ctx.fill(); shadow(ctx, u, false);
      var tx = x0 + (hasNum || tip ? pad : padR);
      if (tip) {
        var tph = 34 * u * 2;
        ctx.fillStyle = P.dark; rr(ctx, tx, cy - tph / 2, badge, tph, tph / 2); ctx.fill();
        setFont(ctx, "700 " + (34 * u) + "px " + BOLD, 0.15, 34 * u); ctx.fillStyle = P.light; ctx.textAlign = "center"; ctx.fillText(tipTxt, tx + badge / 2 + 34 * u * 0.075, cy + 34 * u * 0.03);
        tx += badge + gap;
      }
      if (hasNum) {
        ctx.fillStyle = fgC; ctx.beginPath(); ctx.arc(tx + badge / 2, cy, badge / 2, 0, Math.PI * 2); ctx.fill();
        var bp = badge * 0.62; setFont(ctx, (bold(o) ? "700 " : "italic 700 ") + bp + "px " + main(o), 0, bp); ctx.fillStyle = bgC; ctx.textAlign = "center";
        ctx.fillText(String(o.num), tx + badge / 2, cy - bp * 0.04);
        tx += badge + gap;
      }
      ctx.textAlign = "left";
      var ty = cy - textH / 2;
      if (sub) { setFont(ctx, subF(subPx), 0.3, subPx); ctx.fillStyle = dark ? P.accent2 || P.light : P.accent; ctx.globalAlpha = dark ? 0.75 : 1; ctx.fillText(sub, tx, ty + subPx * 0.6); ctx.globalAlpha = 1; ty += subPx * 1.35; }
      setFont(ctx, nameF(namePx), 0, namePx); ctx.fillStyle = dark ? P.light : P.ink; ctx.fillText(name, tx, ty + namePx * 0.56);
    }
    ctx.restore();
  }

  function fontsReady(o, cb) {
    if (!document.fonts || !document.fonts.load) { cb(); return; }
    var fams = [serif(o).split(",")[0], main(o).split(",")[0], '"Montserrat"', '"Poppins"'], loads = [];
    if (o.preset === "cap" && window.EDCap) { var cs = window.EDCap.styles.filter(function (x) { return x.id === o.cap; })[0]; if (cs && cs.font) { fams.push(String(cs.font).split(",")[0]); } }
    fams.forEach(function (fam) { ["400", "500", "600", "700", "800", "italic 600", "italic 700"].forEach(function (w) { loads.push(document.fonts.load(w + " 40px " + fam).catch(function () {})); }); });
    Promise.all(loads).then(function () { cb(); }, function () { cb(); });
  }

  window.EDText = { draw: draw, palettes: PAL, presets: PRESETS };
  if (!$("txPrev") || !$("txPresets")) { return; }

  /* ---------- UI ---------- */
  function read() {
    state.text = $("txText").value; state.sub = $("txSub").value; state.num = $("txNum").value;
    state.size = +$("txSize").value; state.y = +$("txY").value; state.dur = Math.max(0.2, +$("txDur").value || 3); state.font = $("txFont").value.trim(); state.look = $("txLook").value; if ($("txCap").value) { state.cap = $("txCap").value; }
    put("state", state);
  }
  function fill() {
    $("txText").value = state.text || ""; $("txSub").value = state.sub || ""; $("txNum").value = state.num || "";
    $("txSize").value = state.size || 1; $("txY").value = state.y; $("txDur").value = state.dur || 3; $("txFont").value = state.font || ""; $("txLook").value = state.look === "elegant" ? "elegant" : "bold";
    var p = preset(state.preset), id = p.id;
    var SUB = { card: "Brand line, e.g. BIODERMA", label: "Brand line", darkcard: "Brand line", tip: "Badge, e.g. TIP", quote: "Author", lower: "Role, e.g. Dermatologist", bignum: "" };
    var hasSub = SUB[id] !== undefined, hasNum = id === "card" || id === "darkcard" || id === "bignum";
    $("txSubRow").hidden = !hasSub && !hasNum; $("txSub").hidden = !SUB[id]; $("txSub").placeholder = SUB[id] || ""; $("txNum").hidden = !hasNum; $("txNext").hidden = !hasNum;
    $("txCapRow").hidden = id !== "cap";
    if (id === "cap") { $("txCap").value = state.cap || $("txCap").value; }
    $("txHint").textContent = editNode ? "Editing the selected text. Click Update to redraw it in place." : p.hint + ". Use a new line for two lines.";
    document.querySelectorAll(".tx-pre").forEach(function (b) { b.classList.toggle("on", b.dataset.id === state.preset); });
    document.querySelectorAll(".tx-sw").forEach(function (b) { b.classList.toggle("on", b.dataset.pal === state.palette); });
    $("txUpdate").hidden = !editNode;
  }
  function preview() {
    var cv = $("txPrev"), W = 1080, H = 1920, scale = cv.clientWidth ? cv.clientWidth / W : 0.25;
    cv.width = Math.round(W * scale); cv.height = Math.round(H * scale);
    var ctx = cv.getContext("2d"); ctx.setTransform(scale, 0, 0, scale, 0, 0); ctx.clearRect(0, 0, W, H);
    fontsReady(state, function () { ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.clearRect(0, 0, cv.width, cv.height); ctx.setTransform(scale, 0, 0, scale, 0, 0); draw(ctx, W, H, state); });
  }
  function thumbs() {
    $("txPresets").innerHTML = "";
    PRESETS.forEach(function (p) {
      var b = document.createElement("button"); b.className = "tx-pre"; b.dataset.id = p.id; b.title = p.hint;
      var cv = document.createElement("canvas"); cv.width = 216; cv.height = 96; b.appendChild(cv);
      var sp = document.createElement("span"); sp.textContent = p.name; b.appendChild(sp);
      $("txPresets").appendChild(b);
      var o = { preset: p.id, palette: state.palette, look: state.look, cap: state.cap || "aec0", text: p.text, sub: p.sub || "", num: p.num || "", size: 1, y: 0.5, font: "" };
      fontsReady(o, function () { var c = cv.getContext("2d"); c.clearRect(0, 0, 216, 96); c.save(); c.scale(216 / 1080, 96 / 480); draw(c, 1080, 480, o); c.restore(); });
    });
    $("txPals").innerHTML = Object.keys(PAL).map(function (k) { return '<button class="tx-sw" data-pal="' + k + '" title="' + k + '" style="background:linear-gradient(135deg,' + PAL[k].dark + ' 50%,' + PAL[k].light + ' 50%)"></button>'; }).join("");
  }
  function refresh() { fill(); preview(); }

  /* ---------- render + place ---------- */
  function outDir() {
    var d = (ED.deckCache && ED.deckCache("Text")) || pathMod.join(window.EDP.videos, "Edit Deck Text");
    try { fs.mkdirSync(d, { recursive: true }); } catch (e) {}
    return d;
  }
  function render(W, H, cb) {
    var cv = document.createElement("canvas"); cv.width = W; cv.height = H;
    var ctx = cv.getContext("2d");
    fontsReady(state, function () {
      draw(ctx, W, H, state);
      var safe = String(state.text || "Text").replace(/[\/\\:*?"<>|\n\r]/g, " ").replace(/\s+/g, " ").trim().slice(0, 40) || "Text";
      var file = pathMod.join(outDir(), "Text " + safe + " " + new Date().toISOString().replace(/[:T.]/g, "-").slice(0, 23) + ".png");
      fs.writeFileSync(file, Buffer.from(cv.toDataURL("image/png").split(",")[1], "base64"));
      fs.writeFileSync(file.replace(/\.png$/, ".json"), JSON.stringify({ editDeckText: 1, settings: state, W: W, H: H }));
      cb(file, safe);
    });
  }
  function place(update) {
    if (!fs) { ED.setStatus("Open this panel inside Premiere Pro.", "err"); return; }
    read();
    if (!String(state.text || "").trim()) { ED.setStatus("Type some text first.", "err"); return; }
    ED.run("textInfo", "", function (json) {
      var info; try { info = JSON.parse(json); } catch (e) { ED.setStatus("Couldn't read the sequence size.", "err"); return; }
      render(info.W, info.H, function (file, name) {
        var arg = { path: file, dur: state.dur, name: "Text · " + name, replaceNode: update ? editNode : null };
        ED.run("textPlace", JSON.stringify(arg), null, function () { if (update) { editFile = file; } });
      });
    });
  }
  function loadSelected() {
    ED.run("capSelected", "", function (json) {
      var o; try { o = JSON.parse(json); } catch (e) { return; }
      var side = String(o.path).replace(/\.png$/i, ".json"), data = null;
      try { data = JSON.parse(fs.readFileSync(side, "utf8")); } catch (e) {}
      if (!data || !data.editDeckText) { ED.setStatus("That clip wasn't made with Edit Deck Text.", "err"); return; }
      state = data.settings; editNode = o.node; editFile = o.path; put("state", state);
      refresh(); ED.setStatus("Loaded. Change it, then click Update.", "ok");
    });
  }

  /* ---------- wiring ---------- */
  if (window.EDCap && $("txCap")) {
    var cats = {}, order = [];
    window.EDCap.styles.forEach(function (x) { if (!cats[x.cat]) { cats[x.cat] = []; order.push(x.cat); } cats[x.cat].push(x); });
    order.sort(function (a, b) { return a === "Aesthetic" ? -1 : b === "Aesthetic" ? 1 : 0; });
    $("txCap").innerHTML = order.map(function (c) { return '<optgroup label="' + c + '">' + cats[c].map(function (x) { return '<option value="' + x.id + '">' + x.name.replace(/</g, "&lt;") + "</option>"; }).join("") + "</optgroup>"; }).join("");
    if (!state.cap) { state.cap = "aec0"; }
    $("txCap").value = state.cap;
    $("txCap").onchange = function () { read(); preview(); };
  }
  thumbs(); refresh();
  $("txPresets").onclick = function (e) {
    var b = e.target.closest(".tx-pre"); if (!b) { return; }
    var p = preset(b.dataset.id), was = preset(state.preset);
    read(); state.preset = p.id;
    if (!state.text || state.text === was.text) { state.text = p.text; }
    if (!state.sub && p.sub) { state.sub = p.sub; }
    if (!state.num && p.num) { state.num = p.num; }
    state.y = p.y; put("state", state); refresh();
  };
  $("txPals").onclick = function (e) { var b = e.target.closest(".tx-sw"); if (!b) { return; } read(); state.palette = b.dataset.pal; put("state", state); thumbs(); refresh(); };
  $("txLook").onchange = function () { read(); thumbs(); refresh(); };
  ["txText", "txSub", "txNum", "txSize", "txY", "txDur", "txFont"].forEach(function (id) { $(id).oninput = function () { read(); preview(); }; });
  $("txAdd").onclick = function () { editNode = null; place(false); fill(); };
  $("txUpdate").onclick = function () { if (editNode) { place(true); } };
  $("txLoad").onclick = loadSelected;
  $("txNew").onclick = function () { editNode = null; editFile = null; fill(); ED.setStatus("New text: Add at playhead makes a new clip.", "ok"); };
  $("txNext").onclick = function () { read(); var n = parseInt(state.num, 10); state.num = String(isNaN(n) ? 1 : n + 1); put("state", state); refresh(); };
  window.addEventListener("resize", preview);

})();
