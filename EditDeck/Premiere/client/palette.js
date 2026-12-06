/* Edit Deck — Quick palette: one search box for every action, asset, effect,
   transition and preset. Paste a link to jump straight to Download.
   Opens with ⌃⌥⌘Space or ⌘K inside the panel, and by itself when the panel is
   brought forward from the keyboard (Premiere shortcut). */
(function () {
  var ED = window.EditDeck;
  var $ = function (id) { return document.getElementById(id); };
  var ov = $("pal"), input = $("palInput"), list = $("palList");
  var items = [], idx = 0;
  var ICON = { a: "♪", v: "▶", i: "▣", t: "T", p: "◆", fx: "ƒ", afx: "ƒ", tr: "⇄", atr: "⇄", qa: "⚡", act: "›", dl: "↓" };

  function actions() {
    var out = [];
    document.querySelectorAll("button[data-fn]").forEach(function (b) {
      var label = (b.querySelector("span") || b).textContent.trim();
      var sec = b.closest("section"), card = b.closest(".card");
      var group = card && card.querySelector("h3") ? card.querySelector("h3").textContent.trim() : (sec ? sec.id : "");
      out.push({ type: "act", name: label, sub: group, key: (label + " " + group + " " + b.dataset.fn).toLowerCase(), btn: b });
    });
    return out;
  }

  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]; }); }

  function search() {
    var raw = input.value.trim();
    if (/^https?:\/\//i.test(raw)) {
      items = [{ type: "dl", name: "Download this link…", sub: raw, url: raw }];
    } else {
      var q = raw.toLowerCase().split(/\s+/).filter(Boolean);
      var pool = actions().concat(ED.libItems ? ED.libItems() : []);
      items = pool.filter(function (a) {
        for (var i = 0; i < q.length; i++) { if (a.key.indexOf(q[i]) < 0) { return false; } }
        return true;
      });
      if (q.length) {
        items.sort(function (x, y) { return score(y, q) - score(x, q); });
      } else {
        items = items.filter(function (a) { return a.type === "act"; });
      }
      items = items.slice(0, 60);
    }
    idx = 0;
    draw();
  }

  function score(a, q) {
    var n = a.name.toLowerCase(), s = 0;
    if (n.indexOf(q[0]) === 0) { s += 3; }
    if (n === q.join(" ")) { s += 5; }
    if (a.type === "act") { s += 1; }
    return s;
  }

  function draw() {
    list.innerHTML = items.map(function (a, i) {
      var t = a.type === "act" ? "qa" : (a.type === "dl" ? "v" : a.type);
      return '<div class="li' + (i === idx ? " sel" : "") + '" data-i="' + i + '"><span class="ty t-' + t + '">' + (ICON[a.type] || "•") +
        '</span><span class="nm"><b>' + esc(a.name) + '</b><small>' + esc(a.type === "act" ? a.sub : (a.cat ? a.cat + (a.sub ? " / " + a.sub : "") : a.sub || "")) + '</small></span></div>';
    }).join("") || '<p class="hint" style="padding:10px">Nothing found.</p>';
    var sel = list.querySelector(".sel");
    if (sel) { sel.scrollIntoView({ block: "nearest" }); }
  }

  function run(a) {
    if (!a) { return; }
    close();
    if (a.type === "act") { a.btn.click(); return; }
    if (a.type === "dl") {
      ED.showTab("dl");
      $("dlUrl").value = a.url;
      $("dlCheck").click();
      return;
    }
    if (ED.libAdd) { ED.libAdd(a); }
  }

  function open() {
    ov.hidden = false;
    input.value = "";
    search();
    setTimeout(function () { input.focus(); }, 0);
  }
  function close() { ov.hidden = true; }

  input.addEventListener("input", search);
  input.addEventListener("keydown", function (ev) {
    if (ev.key === "ArrowDown") { idx = Math.min(items.length - 1, idx + 1); draw(); ev.preventDefault(); }
    else if (ev.key === "ArrowUp") { idx = Math.max(0, idx - 1); draw(); ev.preventDefault(); }
    else if (ev.key === "Enter") { run(items[idx]); ev.preventDefault(); }
    else if (ev.key === "Escape") { close(); ev.preventDefault(); }
  });
  list.addEventListener("click", function (ev) {
    var row = ev.target.closest(".li");
    if (row) { run(items[+row.dataset.i]); }
  });
  ov.addEventListener("mousedown", function (ev) { if (ev.target === ov) { close(); } });
  $("palBtn").onclick = open;

  ED.togglePalette = function () { if (ov.hidden) { open(); } else { close(); } };

  /* Panel brought forward by keyboard (e.g. the Premiere shortcut) → open palette.
     A focus caused by clicking is followed by a mousedown, so it's ignored. */
  var clicked = false, focusTimer;
  window.addEventListener("mousedown", function () { clicked = true; }, true);
  window.addEventListener("focus", function () {
    clicked = false;
    clearTimeout(focusTimer);
    focusTimer = setTimeout(function () {
      var auto = false;
      try { auto = localStorage.getItem("ed.palAuto") === "1"; } catch (e) {}
      if (!clicked && auto && ov.hidden) { open(); }
    }, 180);
  });

  ED.openPalette = open;
})();
