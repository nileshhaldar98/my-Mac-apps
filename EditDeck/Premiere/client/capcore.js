/* Edit Deck — caption engine: style catalog, page grouping, animated canvas renderer.
   Pure canvas + JS, no Premiere / Node needed (so it previews instantly and renders to video). */
(function (root) {
  "use strict";

  /* ---------- fonts (installed families first, system fallbacks after) ---------- */
  var F = {
    heavy: '"Montserrat", "Avenir Next", "Helvetica Neue", sans-serif',
    poppins: '"Poppins", "Avenir Next", "Helvetica Neue", sans-serif',
    inter: '"Inter", "Helvetica Neue", sans-serif',
    anton: '"Anton", "Impact", "Haettenschweiler", sans-serif',
    impact: '"Impact", "Anton", sans-serif',
    akira: '"Akira Expanded", "Basement Grotesque", "Arial Black", sans-serif',
    basement: '"Basement Grotesque", "Arial Black", sans-serif',
    uni: '"Uni Sans Heavy", "Uni Sans", "Montserrat", "Avenir Next", sans-serif',
    syne: '"Syne", "Futura", sans-serif',
    space: '"Space Grotesk", "Avenir Next", sans-serif',
    futura: '"Futura", "Avenir Next", sans-serif',
    avenir: '"Avenir Next", "Helvetica Neue", sans-serif',
    condensed: '"Roboto Condensed", "Avenir Next Condensed", "DIN Condensed", sans-serif',
    din: '"DIN Alternate", "DIN Condensed", "Roboto Condensed", sans-serif',
    raleway: '"Raleway", "Avenir Next", sans-serif',
    lato: '"Lato", "Helvetica Neue", sans-serif',
    playfair: '"Playfair Display", "Didot", "Bodoni 72", serif',
    didot: '"Didot", "Playfair Display", "Bodoni 72", serif',
    bodoni: '"Bodoni 72", "Didot", serif',
    garamond: '"EB Garamond", "Garamond", "Baskerville", serif',
    gloock: '"Gloock", "Playfair Display", serif',
    caprasimo: '"Caprasimo", "Cooper Black", "Georgia", serif',
    alfa: '"Alfa Slab One", "Rockwell", serif',
    slab: '"Montagu Slab", "Rockwell", serif',
    rockwell: '"Rockwell", "Alfa Slab One", serif',
    komika: '"Komika Axis", "KomikaX", "Marker Felt", "Chalkboard SE", sans-serif',
    marker: '"Marker Felt", "Chalkboard SE", sans-serif',
    chalk: '"Chalkboard SE", "Marker Felt", sans-serif',
    hand: '"Bradley Hand", "Noteworthy", cursive',
    brush: '"DK Magical Brush", "SignPainter", "Brush Script MT", cursive',
    script: '"Better Yesterday", "Snell Roundhand", "Lavanderia", cursive',
    signpainter: '"SignPainter", "SignPainter-HouseScript", "Brush Script MT", cursive',
    type: '"American Typewriter", "Courier New", monospace',
    mono: '"IBM Plex Mono", "Menlo", "Courier New", monospace',
    phosphate: '"Phosphate", "Impact", sans-serif',
    copper: '"Copperplate", "Optima", serif',
    monoton: '"Monoton", "Futura", sans-serif',
    surf: '"Surfing Capital", "Marker Felt", cursive',
    optima: '"Optima", "Avenir Next", sans-serif',
    gill: '"Gill Sans", "Avenir Next", sans-serif'
  };

  /* ---------- base style ---------- */
  var BASE = {
    font: F.heavy, weight: 800, italic: false, size: 0.075, case: "upper", spacing: 0,
    color: "#ffffff", grad: null, stroke: null, shadow: { c: "rgba(0,0,0,.55)", b: 0.12, x: 0, y: 0.05 }, glow: null, extrude: null,
    box: null, active: { color: "#ffd400" }, upcoming: null, hl: "#ffd400", alt: null,
    reveal: "page", inA: "pop", dur: 0.18, idle: "none", exit: "cut",
    words: 3, lines: 1, chars: 22, y: 0.72, width: 0.84, emoji: false, tilt: 0
  };
  function S(id, name, cat, o) { var s = JSON.parse(JSON.stringify(BASE)); for (var k in o) { if (o.hasOwnProperty(k)) { s[k] = o[k]; } } s.id = id; s.name = name; s.cat = cat; return s; }
  var ST = [];
  function add(s) { ST.push(s); }
  var BLK = { c: "#000000", w: 0.16 }, SH = { c: "rgba(0,0,0,.6)", b: 0.16, x: 0, y: 0.06 };

  /* 1 · Bold Pop — heavy white, black outline, coloured spoken word */
  [["Lemon", "#ffd400"], ["Lime", "#7dff3a"], ["Aqua", "#33e6ff"], ["Bubblegum", "#ff5fc8"], ["Fire", "#ff3b30"], ["Tangerine", "#ff8a00"], ["Grape", "#b26bff"], ["Mint", "#3dffb4"]].forEach(function (c, i) {
    add(S("pop" + i, "Bold Pop · " + c[0], "Bold", { stroke: BLK, active: { color: c[1], scale: 1.12 }, hl: c[1], inA: "pop" }));
  });
  /* 2 · Highlight Box — spoken word sits on a rounded colour block */
  [["Yellow", "#ffd400", "#111"], ["Green", "#22c55e", "#fff"], ["Blue", "#2f6bff", "#fff"], ["Pink", "#ff2d87", "#fff"], ["Red", "#ef233c", "#fff"], ["Purple", "#7c3aed", "#fff"], ["Orange", "#ff7a00", "#fff"], ["Black", "#0b0b0b", "#fff"]].forEach(function (c, i) {
    add(S("box" + i, "Highlight · " + c[0], "Highlight", { font: F.poppins, weight: 800, shadow: SH, active: { color: c[2], box: c[1], scale: 1.06 }, hl: c[1], inA: i % 2 ? "slide" : "pop" }));
  });
  /* 3 · Karaoke — the whole line waits, words light up as they're said */
  [["Classic", "#ffffff", "rgba(255,255,255,.35)", F.heavy], ["Gold", "#ffd400", "rgba(255,255,255,.45)", F.poppins], ["Cyan", "#33e6ff", "rgba(255,255,255,.4)", F.inter], ["Rose", "#ff6fae", "rgba(255,255,255,.4)", F.poppins], ["Lime", "#a3ff3a", "rgba(255,255,255,.35)", F.heavy], ["Clean", "#ffffff", "rgba(255,255,255,.25)", F.avenir]].forEach(function (c, i) {
    add(S("kar" + i, "Karaoke · " + c[0], "Karaoke", { font: c[3], reveal: "karaoke", words: 6, lines: 2, chars: 30, size: 0.062, stroke: i < 2 ? { c: "#000", w: 0.1 } : null, shadow: SH, active: { color: c[1], scale: 1.04 }, upcoming: { color: c[2] }, inA: "fade", case: i === 5 ? "none" : "upper" }));
  });
  /* 4 · Clean — modern, calm, readable */
  [["Inter", F.inter, 600], ["Avenir", F.avenir, 600], ["Futura", F.futura, 500], ["Gill", F.gill, 500], ["Lato", F.lato, 700], ["Raleway", F.raleway, 600]].forEach(function (c, i) {
    add(S("cln" + i, "Clean · " + c[0], "Minimal", { font: c[1], weight: c[2], case: "none", size: 0.058, words: 5, lines: 2, chars: 32, shadow: { c: "rgba(0,0,0,.5)", b: 0.25, x: 0, y: 0.03 }, active: null, hl: null, inA: "fade", dur: 0.22, y: 0.78 }));
  });
  /* 5 · Subtitle bar — classic broadcast lower-third block */
  [["Black", "rgba(0,0,0,.72)", "#fff"], ["White", "rgba(255,255,255,.92)", "#111"], ["Yellow text", "rgba(0,0,0,.75)", "#ffe14d"], ["Glass", "rgba(20,20,30,.45)", "#fff"], ["Blue", "rgba(30,64,175,.9)", "#fff"], ["Red", "rgba(200,20,40,.9)", "#fff"]].forEach(function (c, i) {
    add(S("sub" + i, "Subtitle · " + c[0], "Subtitle", { font: F.inter, weight: 600, case: "none", size: 0.05, words: 7, lines: 2, chars: 38, color: c[2], shadow: null, box: { mode: "line", c: c[1], pad: 0.28, r: 0.18 }, active: null, hl: null, inA: "fade", dur: 0.12, y: 0.82 }));
  });
  /* 6 · Neon — glowing tubes */
  [["Pink", "#ff4fd8"], ["Blue", "#3fb6ff"], ["Green", "#39ff88"], ["Purple", "#a259ff"], ["Red", "#ff3355"], ["Orange", "#ff9d2e"], ["Ice", "#c9f6ff"], ["Gold", "#ffd84a"]].forEach(function (c, i) {
    add(S("neo" + i, "Neon · " + c[0], "Neon", { font: i % 2 ? F.syne : F.futura, weight: 700, color: "#ffffff", glow: { c: c[1], b: 0.45 }, shadow: null, active: { color: c[1], glow: c[1], scale: 1.08 }, hl: c[1], inA: i % 3 === 0 ? "flicker" : "fade", idle: i % 4 === 1 ? "pulse" : "none" }));
  });
  /* 7 · Comic — bouncy, tilted, fun */
  [["Bam", "#ffd400", "#e11d48"], ["Pow", "#ffffff", "#2563eb"], ["Zap", "#a3e635", "#111"], ["Boing", "#ff7ad9", "#111"], ["Wham", "#ff8a00", "#111"], ["Splat", "#5eead4", "#111"]].forEach(function (c, i) {
    add(S("com" + i, "Comic · " + c[0], "Fun", { font: i % 2 ? F.komika : F.marker, weight: 800, color: c[1], stroke: { c: c[2], w: 0.14 }, extrude: { c: c[2], d: 0.07 }, shadow: null, active: { color: "#ffffff", scale: 1.18 }, hl: "#ffffff", inA: "bounce", tilt: 4, words: 2 }));
  });
  /* 8 · Editorial — elegant serif */
  [["Playfair", F.playfair, true], ["Didot", F.didot, false], ["Bodoni", F.bodoni, true], ["Garamond", F.garamond, true], ["Gloock", F.gloock, false], ["Optima", F.optima, false]].forEach(function (c, i) {
    add(S("edi" + i, "Editorial · " + c[0], "Elegant", { font: c[1], weight: 500, italic: c[2], case: "none", size: 0.066, words: 4, lines: 2, chars: 28, shadow: { c: "rgba(0,0,0,.45)", b: 0.3, x: 0, y: 0.02 }, active: { color: "#f5d9a8" }, hl: "#f5d9a8", inA: i % 2 ? "rise" : "blur", dur: 0.32 }));
  });
  /* 9 · Typewriter — letters type on */
  [["Paper", F.type, "#fdf6e3", null], ["Terminal", F.mono, "#39ff88", null], ["Ink", F.type, "#ffffff", { mode: "line", c: "rgba(0,0,0,.6)", pad: 0.25, r: 0.08 }], ["Mono", F.mono, "#ffffff", null], ["Amber", F.mono, "#ffb000", null]].forEach(function (c, i) {
    add(S("typ" + i, "Typewriter · " + c[0], "Retro", { font: c[1], weight: 600, case: "none", size: 0.056, color: c[2], box: c[3], words: 6, lines: 2, chars: 30, active: null, hl: null, inA: "type", reveal: "page", shadow: SH, glow: i === 1 ? { c: "#39ff88", b: 0.25 } : null }));
  });
  /* 10 · Gradient — colour-ramped heavy type */
  [["Sunset", ["#ffd36e", "#ff4e6a"]], ["Ocean", ["#7ef9ff", "#2f6bff"]], ["Candy", ["#ff9ee5", "#a259ff"]], ["Toxic", ["#e8ff6b", "#1fdd6f"]], ["Gold", ["#fff3b0", "#d49a00"]], ["Ice", ["#ffffff", "#8fd3ff"]], ["Lava", ["#ffb347", "#ff2e00"]], ["Aurora", ["#7cffcb", "#9f7aea"]]].forEach(function (c, i) {
    add(S("grd" + i, "Gradient · " + c[0], "Bold", { font: i % 2 ? F.anton : F.heavy, weight: 900, grad: c[1], stroke: { c: "#000", w: 0.1 }, active: { scale: 1.14 }, hl: null, inA: i % 2 ? "zoom" : "pop" }));
  });
  /* 11 · Meme — chunky condensed type */
  [["Classic", "#ffffff"], ["Yellow", "#ffe600"], ["Loud", "#ffffff"], ["Red", "#ff3030"], ["Green", "#4dff4d"]].forEach(function (c, i) {
    add(S("mem" + i, "Meme · " + c[0], "Bold", { font: F.impact, weight: 400, color: c[1], stroke: { c: "#000", w: 0.2 }, shadow: null, size: 0.09, active: i === 2 ? { color: "#ff3030", scale: 1.25 } : { scale: 1.1 }, hl: "#ff3030", inA: i === 2 ? "shake" : "pop", words: 3 }));
  });
  /* 12 · One word — a single huge word at a time */
  [["Punch", F.anton, "#ffffff", "pop"], ["Stamp", F.akira, "#ffffff", "zoom"], ["Yellow", F.heavy, "#ffd400", "pop"], ["Slam", F.basement, "#ffffff", "drop"], ["Stretch", F.anton, "#7dff3a", "stretch"], ["Spin", F.uni, "#ffffff", "spin"], ["Flip", F.heavy, "#33e6ff", "flip"], ["Whisper", F.didot, "#ffffff", "blur"]].forEach(function (c, i) {
    add(S("one" + i, "One Word · " + c[0], "One word", { font: c[1], weight: 900, color: c[2], size: 0.12, words: 1, chars: 12, stroke: i === 7 ? null : { c: "#000", w: 0.12 }, italic: i === 7, case: i === 7 ? "none" : "upper", active: null, hl: c[2] === "#ffffff" ? "#ffd400" : "#ffffff", inA: c[3], reveal: "page", y: 0.6 }));
  });
  /* 13 · Glitch — RGB split hits */
  [["RGB", "#ffffff"], ["Cyber", "#00f0ff"], ["Hot", "#ff2a6d"], ["Matrix", "#39ff88"]].forEach(function (c, i) {
    add(S("gli" + i, "Glitch · " + c[0], "Glitch", { font: i % 2 ? F.space : F.basement, weight: 800, color: c[1], shadow: null, active: { color: "#ffffff", scale: 1.06 }, hl: c[1], inA: "glitch", idle: "jitter", glitch: true }));
  });
  /* 14 · Two-tone — alternating word colours */
  [["Yellow/White", "#ffffff", "#ffd400"], ["Cyan/White", "#ffffff", "#33e6ff"], ["Pink/White", "#ffffff", "#ff5fc8"], ["Green/White", "#ffffff", "#7dff3a"], ["Orange/Cream", "#fff4dc", "#ff8a00"], ["Red/White", "#ffffff", "#ff3b30"]].forEach(function (c, i) {
    add(S("two" + i, "Two-Tone · " + c[0], "Bold", { font: i % 2 ? F.poppins : F.heavy, weight: 900, color: c[1], alt: c[2], stroke: BLK, active: { scale: 1.12 }, hl: null, inA: i % 2 ? "slide" : "pop", words: 4, lines: 2, chars: 24 }));
  });
  /* 15 · Outline — hollow letters, the spoken word fills in */
  [["White", "#ffffff"], ["Yellow", "#ffd400"], ["Cyan", "#33e6ff"], ["Pink", "#ff5fc8"], ["Lime", "#a3ff3a"]].forEach(function (c, i) {
    add(S("out" + i, "Outline · " + c[0], "Bold", { font: i % 2 ? F.akira : F.anton, weight: 900, color: "rgba(0,0,0,0)", stroke: { c: c[1], w: i % 2 ? 0.04 : 0.025 }, shadow: null, active: { color: c[1], scale: 1.08 }, hl: null, inA: "fade", outline: true }));
  });
  /* 16 · Handwritten — personal, soft */
  [["Brush", F.brush, "#ffffff"], ["Script", F.script, "#ffffff"], ["Marker", F.hand, "#ffe9a8"], ["Sign", F.signpainter, "#ffd400"], ["Surf", F.surf, "#7ef9ff"]].forEach(function (c, i) {
    add(S("hnd" + i, "Handwritten · " + c[0], "Elegant", { font: c[1], weight: 400, case: "none", size: i === 1 ? 0.12 : 0.09, color: c[2], shadow: SH, active: { scale: 1.08 }, hl: null, inA: "rise", dur: 0.3, words: 3 }));
  });
  /* 17 · Retro — offset shadows and slab type */
  [["70s", F.caprasimo, "#ffcf5c", "#c2410c"], ["Arcade", F.monoton, "#ff4fd8", "#3fb6ff"], ["Diner", F.alfa, "#ffffff", "#ef233c"], ["Western", F.slab, "#f5d9a8", "#5b3412"], ["Poster", F.phosphate, "#ffd400", "#1d4ed8"], ["Engraved", F.copper, "#f1e3c2", "#3b2f1e"]].forEach(function (c, i) {
    add(S("ret" + i, "Retro · " + c[0], "Retro", { font: c[1], weight: 400, color: c[2], extrude: { c: c[3], d: 0.09 }, stroke: null, shadow: null, active: { scale: 1.1, color: "#ffffff" }, hl: "#ffffff", inA: "drop", words: 3 }));
  });
  /* 18 · Podcast — two lines in the lower third, karaoke underline */
  [["Lower third", "#ffffff", "#ffd400"], ["Clean bar", "#ffffff", "#33e6ff"], ["Studio", "#f5f5f5", "#ff5fc8"], ["Talk", "#ffffff", "#7dff3a"], ["Night", "#e5e7eb", "#a78bfa"]].forEach(function (c, i) {
    add(S("pod" + i, "Podcast · " + c[0], "Subtitle", { font: F.inter, weight: 700, case: "none", size: 0.052, words: 8, lines: 2, chars: 40, color: c[1], reveal: "karaoke", upcoming: { color: "rgba(255,255,255,.55)" }, active: { color: c[2], underline: c[2] }, hl: null, box: i === 1 ? { mode: "page", c: "rgba(0,0,0,.55)", pad: 0.4, r: 0.25 } : null, shadow: SH, inA: "fade", y: 0.8 }));
  });
  /* 19 · Motion — words that keep moving */
  [["Wave", "#ffffff", "wave"], ["Float", "#ffd400", "float"], ["Pulse", "#33e6ff", "pulse"], ["Jelly", "#ff5fc8", "wave"]].forEach(function (c, i) {
    add(S("mot" + i, "Motion · " + c[0], "Fun", { font: F.poppins, weight: 900, color: "#ffffff", stroke: BLK, active: { color: c[1], scale: 1.12 }, hl: c[1], inA: i === 3 ? "stretch" : "pop", idle: c[2] }));
  });
  /* 20 · Emoji — auto emoji pops above the line */
  [["Pop", "#ffd400"], ["Sticker", "#ff2d87"], ["Party", "#ff5fc8"], ["Chill", "#33e6ff"]].forEach(function (c, i) {
    add(S("emo" + i, "Emoji · " + c[0], "Emoji", { font: F.heavy, weight: 900, stroke: i === 1 ? null : BLK, active: { color: c[1], scale: 1.12 }, hl: c[1], inA: "pop", emoji: true, box: i === 1 ? { mode: "word", c: "rgba(255,255,255,.95)", pad: 0.18, r: 0.2 } : null, color: i === 1 ? "#111111" : "#ffffff" }));
  });
  /* 21 · Sticker — every word on its own block */
  [["White", "#ffffff", "#111"], ["Black", "#111111", "#fff"], ["Yellow", "#ffd400", "#111"], ["Pastel", "#ffd6e8", "#3b0764"], ["Mint", "#c7ffe8", "#064e3b"]].forEach(function (c, i) {
    add(S("stk" + i, "Sticker · " + c[0], "Highlight", { font: F.poppins, weight: 800, color: c[2], shadow: { c: "rgba(0,0,0,.35)", b: 0.15, x: 0, y: 0.05 }, box: { mode: "word", c: c[1], pad: 0.16, r: 0.18 }, active: { scale: 1.12 }, hl: null, inA: "pop", tilt: 3 }));
  });
  /* 22 · Cinematic — wide tracked caps */
  [["Trailer", F.futura, "#ffffff"], ["Gold", F.copper, "#e7c77a"], ["Silver", F.optima, "#dfe6ee"], ["Bold", F.akira, "#ffffff"], ["Cold", F.din, "#cfe8ff"]].forEach(function (c, i) {
    add(S("cin" + i, "Cinematic · " + c[0], "Elegant", { font: c[1], weight: i === 3 ? 900 : 500, spacing: 0.18, size: 0.05, words: 4, chars: 28, color: c[2], shadow: { c: "rgba(0,0,0,.6)", b: 0.35, x: 0, y: 0 }, active: null, hl: null, inA: "blur", dur: 0.4, reveal: "page", y: 0.5 }));
  });


  /* ===== 129 → 300: more original families ===== */
  var PAL = {
    sunny: ["#ffd400", "#ff8a00", "#ff3b30"], ocean: ["#33e6ff", "#2f6bff", "#a259ff"], candy: ["#ff5fc8", "#ffd400", "#33e6ff"], forest: ["#a3ff3a", "#3dffb4", "#ffd400"],
    rainbow: ["#ff3b30", "#ff8a00", "#ffd400", "#7dff3a", "#33e6ff", "#a259ff"], pastel: ["#ffb3d9", "#b3e5ff", "#c9ffb3", "#fff0b3", "#d9b3ff"], fire: ["#fff3b0", "#ffb347", "#ff4e00"], mono: ["#ffffff", "#bdbdbd", "#ffffff"]
  };
  /* 23 · Rainbow words — every word its own colour */
  Object.keys(PAL).forEach(function (k, i) {
    add(S("rbw" + i, "Rainbow · " + k[0].toUpperCase() + k.slice(1), "Fun", { font: [F.heavy, F.poppins, F.anton, F.uni][i % 4], weight: 900, palette: PAL[k], stroke: { c: "#000", w: 0.12 }, active: { scale: 1.14 }, hl: null, inA: ["pop", "bounce", "slide", "stretch"][i % 4], words: 3 }));
  });
  /* 24 · Highlighter — a marker stripe sweeps behind the spoken word */
  [["Yellow", "#ffe94d"], ["Pink", "#ff7ac6"], ["Green", "#8dff6b"], ["Blue", "#6bc8ff"], ["Orange", "#ffaa4d"], ["Lilac", "#c4a1ff"], ["Mint", "#7dffd6"], ["Coral", "#ff8a7a"]].forEach(function (c, i) {
    add(S("mrk" + i, "Highlighter · " + c[0], "Highlight", { font: i % 2 ? F.inter : F.poppins, weight: 800, case: i % 3 === 2 ? "none" : "upper", color: "#ffffff", shadow: SH, active: { marker: c[1], color: "#111111" }, hl: c[1], inA: "fade", words: 4, lines: 2, chars: 26 }));
  });
  /* 25 · Hard shadow — flat colour drop shadow, poster feel */
  [["Red", "#ffffff", "#ff2d55"], ["Blue", "#ffffff", "#2f6bff"], ["Yellow", "#111111", "#ffd400"], ["Green", "#ffffff", "#16a34a"], ["Purple", "#ffffff", "#7c3aed"], ["Orange", "#fff7e6", "#ea580c"], ["Teal", "#ffffff", "#0d9488"], ["Black", "#ffd400", "#000000"]].forEach(function (c, i) {
    add(S("hsh" + i, "Hard Shadow · " + c[0], "Retro", { font: [F.anton, F.heavy, F.alfa, F.basement][i % 4], weight: 900, color: c[1], stroke: c[1] === "#111111" ? { c: "#ffffff", w: 0.06 } : null, shadow: { c: c[2], b: 0, x: 0.09, y: 0.09 }, active: { scale: 1.1 }, hl: null, inA: ["drop", "pop", "slide", "zoom"][i % 4] }));
  });
  /* 26 · Double outline — two rings of colour */
  [["Candy", "#ffffff", "#ff2d87", "#000"], ["Electric", "#ffffff", "#2f6bff", "#000"], ["Toxic", "#111111", "#a3ff3a", "#000"], ["Sunset", "#ffffff", "#ff8a00", "#3b0764"], ["Ice", "#ffffff", "#33e6ff", "#0b1d3a"], ["Gold", "#ffffff", "#d4a017", "#000"], ["Cherry", "#ffffff", "#e11d48", "#000"], ["Grape", "#ffffff", "#9333ea", "#000"]].forEach(function (c, i) {
    add(S("dbl" + i, "Double Outline · " + c[0], "Bold", { font: i % 2 ? F.uni : F.heavy, weight: 900, color: c[1], stroke: { c: c[2], w: 0.09 }, stroke2: { c: c[3], w: 0.2 }, shadow: null, active: { scale: 1.12, color: c[1] === "#111111" ? "#ffffff" : "#ffe94d" }, hl: "#ffe94d", inA: ["pop", "stretch"][i % 2] }));
  });
  /* 27 · Pill — rounded pills per word, multicolour */
  [["Candy", PAL.candy], ["Ocean", PAL.ocean], ["Sunny", PAL.sunny], ["Forest", PAL.forest], ["Pastel", PAL.pastel], ["Mono", ["#ffffff", "#e5e5e5"]], ["Night", ["#111827", "#1f2937"]], ["Rainbow", PAL.rainbow]].forEach(function (c, i) {
    var dark = i === 6;
    add(S("pil" + i, "Pill · " + c[0], "Highlight", { font: F.poppins, weight: 800, color: dark ? "#ffffff" : "#111111", shadow: { c: "rgba(0,0,0,.3)", b: 0.12, x: 0, y: 0.04 }, box: { mode: "word", c: c[1][0], pal: c[1], pad: 0.22, r: 0.6 }, active: { scale: 1.12 }, hl: null, inA: ["pop", "bounce"][i % 2], words: 3, case: i % 2 ? "none" : "upper" }));
  });
  /* 28 · Big keyword — keywords jump bigger in another colour */
  [["Yellow", "#ffd400"], ["Red", "#ff3b30"], ["Cyan", "#33e6ff"], ["Green", "#7dff3a"], ["Pink", "#ff5fc8"], ["Orange", "#ff8a00"], ["Purple", "#b26bff"], ["White", "#ffffff"]].forEach(function (c, i) {
    add(S("kw" + i, "Big Keyword · " + c[0], "Bold", { font: [F.heavy, F.anton, F.poppins, F.akira][i % 4], weight: 900, color: c[1] === "#ffffff" ? "#d4d4d4" : "#ffffff", stroke: BLK, hl: c[1], hlScale: 1.45, active: { scale: 1.08 }, inA: "pop", words: 4, lines: 2, chars: 22 }));
  });
  /* 29 · Sport — slanted heavy italics */
  [["Red", "#ffffff", "#e11d48"], ["Blue", "#ffffff", "#1d4ed8"], ["Gold", "#111111", "#facc15"], ["Green", "#ffffff", "#15803d"], ["Black", "#ffffff", "#111111"], ["Orange", "#ffffff", "#ea580c"]].forEach(function (c, i) {
    add(S("spt" + i, "Sport · " + c[0], "Bold", { font: i % 2 ? F.condensed : F.anton, weight: 900, italic: true, skew: -0.18, color: c[1], box: { mode: "line", c: c[2], pad: 0.3, r: 0.04, skew: true }, shadow: null, active: { scale: 1.08, color: c[1] === "#111111" ? "#ffffff" : "#ffd400" }, hl: null, inA: "slide", words: 3 }));
  });
  /* 30 · Luxury — metallic gradients on serif */
  [["Gold", ["#fff1c1", "#b8860b"], F.playfair], ["Rose gold", ["#ffe1d6", "#b76e79"], F.didot], ["Silver", ["#ffffff", "#9ca3af"], F.bodoni], ["Champagne", ["#fff8e7", "#c9a66b"], F.garamond], ["Bronze", ["#ffd8a8", "#8c5a2b"], F.gloock], ["Platinum", ["#f8fafc", "#64748b"], F.copper]].forEach(function (c, i) {
    add(S("lux" + i, "Luxury · " + c[0], "Elegant", { font: c[2], weight: 600, case: i % 2 ? "upper" : "none", spacing: i % 2 ? 0.08 : 0, grad: c[1], shadow: { c: "rgba(0,0,0,.6)", b: 0.25, x: 0, y: 0.03 }, active: { scale: 1.05 }, hl: null, inA: "blur", dur: 0.35, words: 4, size: 0.064 }));
  });
  /* 31 · Spotlight — everything dim, the spoken word bright and big */
  [["White", "#ffffff"], ["Yellow", "#ffd400"], ["Cyan", "#33e6ff"], ["Pink", "#ff5fc8"], ["Lime", "#a3ff3a"], ["Orange", "#ff9d2e"]].forEach(function (c, i) {
    add(S("spl" + i, "Spotlight · " + c[0], "Karaoke", { font: [F.heavy, F.poppins, F.inter][i % 3], weight: 900, color: "rgba(255,255,255,.38)", reveal: "karaoke", upcoming: { color: "rgba(255,255,255,.22)" }, active: { color: c[1], scale: 1.22, glow: i > 2 ? c[1] : null }, hl: null, shadow: null, inA: "fade", words: 4, lines: 2, chars: 24 }));
  });
  /* 32 · Desi — Devanagari-ready fonts for Hindi captions */
  [["Kohinoor", '"Kohinoor Devanagari", "Devanagari Sangam MN", sans-serif', "#ffffff", "#ffd400"], ["Sangam", '"Devanagari Sangam MN", "Kohinoor Devanagari", sans-serif', "#ffffff", "#ff8a00"], ["Bold Pop", '"Kohinoor Devanagari", "Devanagari MT", sans-serif', "#ffffff", "#7dff3a"], ["Box", '"Kohinoor Devanagari", sans-serif', "#111111", "#ffd400"], ["Neon", '"Kohinoor Devanagari", sans-serif', "#ffffff", "#ff4fd8"], ["Saffron", '"Devanagari MT", "Kohinoor Devanagari", sans-serif', "#fff4dc", "#ff9933"], ["Karaoke", '"Kohinoor Devanagari", sans-serif', "#ffffff", "#33e6ff"], ["Cinema", '"Kohinoor Devanagari", sans-serif', "#ffffff", "#ffd400"]].forEach(function (c, i) {
    var o = { font: c[1], weight: 700, case: "none", size: 0.07, color: c[2], stroke: i === 3 || i === 4 ? null : { c: "#000", w: 0.12 }, active: { color: c[3], scale: 1.1 }, hl: c[3], inA: "pop", words: 3 };
    if (i === 3) { o.active = { color: "#111111", box: c[3], scale: 1.05 }; o.color = "#ffffff"; o.shadow = SH; }
    if (i === 4) { o.glow = { c: c[3], b: 0.4 }; o.shadow = null; }
    if (i === 6) { o.reveal = "karaoke"; o.upcoming = { color: "rgba(255,255,255,.4)" }; o.words = 6; o.lines = 2; o.chars = 30; }
    if (i === 7) { o.extrude = { c: "#7c2d12", d: 0.06 }; o.inA = "zoom"; }
    add(S("dsi" + i, "Desi · " + c[0], "Hindi", o));
  });
  /* 33 · Soft — lowercase, airy, pastel */
  [["Peach", "#ffd8c2"], ["Sky", "#cfe9ff"], ["Mint", "#d1ffe8"], ["Lavender", "#e6d9ff"], ["Butter", "#fff3c4"], ["Blush", "#ffd1e3"]].forEach(function (c, i) {
    add(S("sft" + i, "Soft · " + c[0], "Minimal", { font: [F.poppins, F.raleway, F.lato][i % 3], weight: 600, case: "lower", size: 0.06, color: "#ffffff", shadow: { c: "rgba(0,0,0,.35)", b: 0.3, x: 0, y: 0.02 }, active: { color: c[1] }, hl: c[1], inA: "rise", dur: 0.28, words: 4, lines: 2, chars: 26 }));
  });
  /* 34 · Long shadow 3D */
  [["Sun", "#ffd400", "#b45309"], ["Sky", "#7ef9ff", "#1e3a8a"], ["Bubble", "#ff9ee5", "#86198f"], ["Leaf", "#a3ff3a", "#14532d"], ["Snow", "#ffffff", "#334155"], ["Flame", "#ffb347", "#7f1d1d"]].forEach(function (c, i) {
    add(S("l3d" + i, "3D · " + c[0], "Retro", { font: i % 2 ? F.caprasimo : F.heavy, weight: 900, color: c[1], extrude: { c: c[2], d: 0.16, steps: 10 }, shadow: null, stroke: null, active: { scale: 1.1, color: "#ffffff" }, hl: "#ffffff", inA: ["drop", "bounce", "pop"][i % 3] }));
  });
  /* 35 · Gamer — tech fonts, neon edges */
  [["Cyan", "#00f0ff"], ["Magenta", "#ff00d4"], ["Acid", "#b6ff00"], ["Red", "#ff2a2a"], ["Violet", "#8b5cf6"], ["Amber", "#ffb000"]].forEach(function (c, i) {
    add(S("gam" + i, "Gamer · " + c[0], "Glitch", { font: i % 2 ? F.akira : F.space, weight: 900, color: "#0b0b0f", stroke: { c: c[1], w: 0.07 }, glow: { c: c[1], b: 0.3 }, shadow: null, active: { color: c[1], scale: 1.1 }, hl: c[1], inA: i % 2 ? "glitch" : "zoom", idle: i === 4 ? "jitter" : "none", glitch: i % 2 === 1 }));
  });
  /* 36 · Film — vintage cream serif with flicker */
  [["Silent", "#f3ead7"], ["Sepia", "#e8c99b"], ["Noir", "#ffffff"], ["Kodak", "#ffd27a"], ["Festival", "#ffefc4"]].forEach(function (c, i) {
    add(S("flm" + i, "Film · " + c[0], "Elegant", { font: [F.garamond, F.playfair, F.type, F.didot, F.copper][i], weight: 500, italic: i === 1, case: i === 4 ? "upper" : "none", spacing: i === 4 ? 0.12 : 0, size: 0.058, color: c[1], shadow: { c: "rgba(0,0,0,.7)", b: 0.2, x: 0, y: 0.02 }, active: null, hl: null, inA: "flicker", dur: 0.3, words: 5, lines: 2, chars: 30, y: 0.8 }));
  });
  /* 37 · Card — every word on a tilted card */
  [["Paper", "#fffdf5", "#111"], ["Kraft", "#d8b384", "#2b1a0b"], ["Night", "#16161d", "#fff"], ["Lemon", "#fff36b", "#111"], ["Bubble", "#ffd1ef", "#4a044e"], ["Mint", "#c9ffe3", "#064e3b"]].forEach(function (c, i) {
    add(S("crd" + i, "Card · " + c[0], "Fun", { font: i % 2 ? F.marker : F.poppins, weight: 800, color: c[2], box: { mode: "word", c: c[1], pad: 0.2, r: 0.08 }, shadow: { c: "rgba(0,0,0,.4)", b: 0.2, x: 0.02, y: 0.06 }, tilt: 6, active: { scale: 1.15 }, hl: null, inA: "spin", words: 3 }));
  });
  /* 38 · Bar — full-width lower bar, accent on the spoken word */
  [["Ink", "rgba(10,10,12,.85)", "#ffd400"], ["Snow", "rgba(255,255,255,.93)", "#2563eb"], ["Ruby", "rgba(127,29,29,.9)", "#ffd4d4"], ["Navy", "rgba(23,37,84,.9)", "#7ef9ff"], ["Forest", "rgba(20,83,45,.9)", "#d9ff8a"], ["Plum", "rgba(59,7,100,.9)", "#ffb3f0"]].forEach(function (c, i) {
    add(S("bar" + i, "Bar · " + c[0], "Subtitle", { font: F.inter, weight: 700, case: "none", size: 0.05, words: 7, lines: 2, chars: 36, color: i === 1 ? "#111111" : "#ffffff", shadow: null, box: { mode: "page", c: c[1], pad: 0.5, r: 0.12 }, active: { color: c[2] }, hl: null, inA: "fade", reveal: "page", y: 0.82 }));
  });
  /* 39 · Stack — one or two words, huge, stacked lines */
  [["Anton", F.anton, "#ffffff", "#ffd400"], ["Akira", F.akira, "#ffffff", "#33e6ff"], ["Syne", F.syne, "#ffffff", "#ff5fc8"], ["Basement", F.basement, "#ffffff", "#7dff3a"], ["Condensed", F.condensed, "#ffffff", "#ff8a00"], ["Phosphate", F.phosphate, "#ffd400", "#ffffff"], ["Futura", F.futura, "#ffffff", "#ff3b30"], ["Gloock", F.gloock, "#fff4dc", "#ffd27a"]].forEach(function (c, i) {
    add(S("stc" + i, "Stack · " + c[0], "One word", { font: c[1], weight: 900, color: c[2], size: 0.13, words: 2, lines: 2, chars: 10, width: 0.7, stroke: { c: "#000", w: 0.09 }, active: { color: c[3], scale: 1.05 }, hl: c[3], inA: ["zoom", "drop", "pop", "stretch"][i % 4], y: 0.55, case: i === 7 ? "none" : "upper" }));
  });
  /* 40 · Duo — two colours, keyword pill */
  [["Yellow", "#ffd400", "#111111"], ["Blue", "#2f6bff", "#ffffff"], ["Pink", "#ff2d87", "#ffffff"], ["Green", "#22c55e", "#ffffff"], ["Orange", "#ff7a00", "#ffffff"], ["Red", "#ef233c", "#ffffff"], ["Violet", "#7c3aed", "#ffffff"], ["Teal", "#0d9488", "#ffffff"]].forEach(function (c, i) {
    add(S("duo" + i, "Duo · " + c[0], "Highlight", { font: i % 2 ? F.heavy : F.uni, weight: 900, stroke: BLK, active: { scale: 1.1, color: c[1] }, hl: c[1], hlBox: c[1], hlText: c[2], inA: "pop", words: 3 }));
  });
  /* 41 · Typewriter Box — type-on inside a label */
  [["Label", "#ffffff", "#111"], ["Tape", "#ffd400", "#111"], ["Stamp", "#ef233c", "#fff"], ["Receipt", "#f5f5f0", "#333"], ["Code", "#0b0f19", "#39ff88"]].forEach(function (c, i) {
    add(S("tbx" + i, "Label · " + c[0], "Retro", { font: i === 4 ? F.mono : F.type, weight: 700, case: i === 2 ? "upper" : "none", size: 0.052, color: c[2], box: { mode: "line", c: c[1], pad: 0.3, r: 0.04 }, shadow: null, active: null, hl: null, inA: "type", words: 6, lines: 2, chars: 30, tilt: i === 2 ? 2 : 0 }));
  });
  /* 42 · Bounce Party — bouncy words, colourful outline */
  [["Lemon", "#ffd400"], ["Berry", "#ff2d87"], ["Sky", "#33e6ff"], ["Kiwi", "#7dff3a"], ["Peach", "#ff9d6b"], ["Grape", "#a259ff"]].forEach(function (c, i) {
    add(S("bnc" + i, "Bounce · " + c[0], "Fun", { font: i % 2 ? F.komika : F.poppins, weight: 900, color: "#ffffff", stroke: { c: c[1], w: 0.12 }, stroke2: { c: "#000", w: 0.2 }, shadow: null, active: { scale: 1.2 }, hl: c[1], reveal: "word", inA: "bounce", idle: "wave", words: 3 }));
  });
  /* 43 · Word by word — classic reveal as spoken */
  [["White", "#ffffff", F.heavy], ["Yellow", "#ffd400", F.anton], ["Clean", "#ffffff", F.inter], ["Cyan", "#33e6ff", F.poppins], ["Serif", "#fff4dc", F.playfair], ["Condensed", "#ffffff", F.condensed], ["Pink", "#ff5fc8", F.uni], ["Lime", "#a3ff3a", F.space]].forEach(function (c, i) {
    add(S("wbw" + i, "Word by Word · " + c[0], "Bold", { font: c[2], weight: i === 4 ? 600 : 900, case: i === 2 || i === 4 ? "none" : "upper", color: c[1], stroke: i === 2 || i === 4 ? null : { c: "#000", w: 0.12 }, shadow: SH, active: null, hl: null, reveal: "word", inA: ["pop", "slide", "fade", "zoom", "rise", "drop", "stretch", "flip"][i], words: 4, lines: 2, chars: 22 }));
  });
  /* 44 · Fire & Ice — hot and cold glows */
  [["Fire", "#ffd36e", "#ff3d00"], ["Ice", "#e0fbff", "#00b7ff"], ["Plasma", "#ffd6ff", "#d000ff"], ["Toxic", "#eaffd0", "#3cff00"], ["Solar", "#fff6d0", "#ffae00"], ["Blood", "#ffd6d6", "#ff0033"]].forEach(function (c, i) {
    add(S("fni" + i, "Glow · " + c[0], "Neon", { font: [F.anton, F.heavy, F.syne][i % 3], weight: 900, color: c[1], glow: { c: c[2], b: 0.6 }, stroke: { c: c[2], w: 0.03 }, shadow: null, active: { color: "#ffffff", glow: c[2], scale: 1.12 }, hl: "#ffffff", inA: "zoom", idle: i % 2 ? "pulse" : "none" }));
  });
  /* 45 · Minimal Mono — tiny, tracked, modern */
  [["Light", "#ffffff"], ["Dim", "#d4d4d4"], ["Warm", "#ffe8cc"], ["Cool", "#d6ecff"], ["Acid", "#e2ff6b"]].forEach(function (c, i) {
    add(S("mmn" + i, "Mono · " + c[0], "Minimal", { font: F.mono, weight: 500, case: "upper", spacing: 0.14, size: 0.04, color: c[1], shadow: { c: "rgba(0,0,0,.6)", b: 0.3, x: 0, y: 0 }, active: { color: i === 4 ? "#ffffff" : "#ffd400" }, hl: null, inA: "type", words: 6, lines: 2, chars: 34, y: 0.86 }));
  });
  /* 46 · Wavy — words ride a wave */
  [["Ocean", "#33e6ff"], ["Candy", "#ff5fc8"], ["Lemon", "#ffd400"], ["Mint", "#3dffb4"], ["Coral", "#ff8a7a"]].forEach(function (c, i) {
    add(S("wav" + i, "Wavy · " + c[0], "Fun", { font: [F.caprasimo, F.poppins, F.komika, F.heavy, F.syne][i], weight: 900, color: "#ffffff", stroke: { c: "#000", w: 0.1 }, active: { color: c[1], scale: 1.12 }, hl: c[1], inA: "rise", idle: "wave", words: 4 }));
  });
  /* 47 · Magazine — mixed weights, keyword in serif italic */
  [["Vogue", F.didot, "#ffffff"], ["Times", F.garamond, "#ffffff"], ["Bold", F.playfair, "#ffd400"], ["Soft", F.gloock, "#ffd1e3"], ["Classic", F.bodoni, "#e7c77a"]].forEach(function (c, i) {
    add(S("mag" + i, "Magazine · " + c[0], "Elegant", { font: F.inter, weight: 800, case: "upper", size: 0.058, color: "#ffffff", shadow: SH, hl: c[2], hlFont: c[1], hlScale: 1.25, active: { scale: 1.05 }, inA: "rise", words: 4, lines: 2, chars: 26 }));
  });


  /* 48 · more Emoji */
  [["Neon", F.syne, { glow: { c: "#ff4fd8", b: 0.4 }, stroke: null, active: { color: "#ff4fd8", scale: 1.1 } }], ["Box", F.poppins, { active: { color: "#111111", box: "#ffd400", scale: 1.06 }, shadow: SH, stroke: null }], ["Karaoke", F.inter, { reveal: "karaoke", upcoming: { color: "rgba(255,255,255,.4)" }, words: 6, lines: 2, chars: 30, active: { color: "#33e6ff" }, stroke: null, shadow: SH }],
   ["Comic", F.komika, { color: "#ffd400", stroke: { c: "#111", w: 0.14 }, extrude: { c: "#111", d: 0.07 }, active: { color: "#ffffff", scale: 1.15 }, inA: "bounce" }], ["One word", F.anton, { words: 1, size: 0.12, y: 0.6, active: null, inA: "zoom", stroke: { c: "#000", w: 0.1 } }],
   ["Rainbow", F.heavy, { palette: ["#ff3b30", "#ffd400", "#7dff3a", "#33e6ff", "#a259ff"], stroke: { c: "#000", w: 0.12 }, active: { scale: 1.14 } }], ["Soft", F.raleway, { case: "lower", weight: 700, stroke: null, shadow: { c: "rgba(0,0,0,.35)", b: 0.3, x: 0, y: 0.02 }, active: { color: "#ffd1e3" }, inA: "rise" }],
   ["Hindi", '"Kohinoor Devanagari", sans-serif', { case: "none", weight: 700, stroke: { c: "#000", w: 0.12 }, active: { color: "#ff9933", scale: 1.1 } }]].forEach(function (c, i) {
    var o = { font: c[1], weight: 900, emoji: true, stroke: BLK, hl: "#ffd400", inA: "pop" };
    for (var k in c[2]) { if (c[2].hasOwnProperty(k)) { o[k] = c[2][k]; } }
    add(S("emo" + (i + 4), "Emoji · " + c[0], "Emoji", o));
  });

  /* 49 · Aesthetic — serif type on soft cards and pills (skincare, beauty, lifestyle reels).
     Palette: [name, dark, light, accent, soft tint for dark footage] */
  var AES = [["Teal", "#1F4E4A", "#FFFBF5", "#2E7A72", "#A8D5CC"], ["Sage", "#4F6B58", "#F7F4EC", "#7E9C84", "#CFE3C9"], ["Blush", "#8E4A50", "#FFF6F3", "#C9787E", "#F6C9C4"],
    ["Sand", "#6B4F35", "#FBF6EE", "#B08A62", "#EBD3B0"], ["Ink", "#1C1C1E", "#FFFFFF", "#6E6E73", "#E5E5EA"]];
  AES.forEach(function (c, i) {
    add(S("aec" + i, "Aesthetic Card · " + c[0], "Aesthetic", { font: F.playfair, weight: 600, case: "none", size: 0.056, words: 5, lines: 2, chars: 28, color: c[1], box: { mode: "page", c: c[2], pad: 0.55, r: 0.45 }, shadow: null, active: { color: c[3] }, hl: c[3], inA: "rise", dur: 0.3, reveal: "page", y: 0.8 }));
    add(S("aed" + i, "Aesthetic Dark Card · " + c[0], "Aesthetic", { font: F.playfair, weight: 600, case: "none", size: 0.056, words: 5, lines: 2, chars: 28, color: c[2], box: { mode: "page", c: c[1], pad: 0.55, r: 0.45 }, shadow: null, active: { color: c[4] }, hl: c[4], inA: "rise", dur: 0.3, reveal: "page", y: 0.8 }));
    add(S("aep" + i, "Aesthetic Pill · " + c[0], "Aesthetic", { font: F.playfair, weight: 600, italic: true, case: "none", size: 0.062, words: 4, lines: 1, chars: 24, color: c[1], box: { mode: "line", c: c[2], pad: 0.5, r: 0.6 }, shadow: null, active: null, hl: c[3], inA: "fade", dur: 0.25, reveal: "page", y: 0.78 }));
    add(S("aes" + i, "Aesthetic Serif · " + c[0], "Aesthetic", { font: F.playfair, weight: 600, case: "none", size: 0.064, words: 4, lines: 2, chars: 26, color: "#ffffff", shadow: { c: "rgba(0,0,0,.45)", b: 0.35, x: 0, y: 0.03 }, active: { color: c[4] }, hl: c[4], inA: "blur", dur: 0.32, y: 0.78 }));
    add(S("aet" + i, "Aesthetic Tracked · " + c[0], "Aesthetic", { font: F.heavy, weight: 500, case: "upper", spacing: 0.2, size: 0.04, words: 5, lines: 2, chars: 30, color: c[2], box: { mode: "line", c: c[1], pad: 0.7, r: 0.3 }, shadow: null, active: { color: c[4] }, hl: c[4], inA: "fade", dur: 0.22, reveal: "page", y: 0.82 }));
  });
  root.EDAesthetic = AES;

  /* ---------- auto emoji ---------- */
  var EMO = { love: "❤️", heart: "❤️", happy: "😄", laugh: "😂", funny: "😂", lol: "😂", sad: "😢", cry: "😭", wow: "😮", amazing: "🤩", fire: "🔥", hot: "🔥", money: "💰", rich: "💰", cash: "💵", rupees: "💸", dollar: "💵", time: "⏰", fast: "⚡", quick: "⚡", speed: "⚡", power: "💪", strong: "💪", gym: "🏋️", workout: "🏋️", food: "🍔", eat: "🍽️", pizza: "🍕", coffee: "☕", music: "🎵", song: "🎶", dance: "💃", party: "🎉", celebrate: "🎉", win: "🏆", winner: "🏆", best: "🏆", idea: "💡", think: "🤔", brain: "🧠", learn: "📚", book: "📖", study: "📚", phone: "📱", camera: "📷", video: "🎬", film: "🎬", edit: "✂️", travel: "✈️", world: "🌍", home: "🏠", house: "🏡", car: "🚗", sun: "☀️", rain: "🌧️", night: "🌙", star: "⭐", goal: "🎯", target: "🎯", rocket: "🚀", growth: "📈", grow: "🌱", business: "💼", work: "💼", sleep: "😴", tired: "😩", angry: "😡", cool: "😎", secret: "🤫", stop: "🛑", warning: "⚠️", yes: "✅", no: "❌", check: "✅", question: "❓", gift: "🎁", baby: "👶", dog: "🐶", cat: "🐱", water: "💧", ice: "🧊", magic: "✨", beautiful: "✨", new: "🆕", free: "🆓", look: "👀", see: "👀", watch: "👀", listen: "👂", hello: "👋", hi: "👋", bye: "👋", thanks: "🙏", please: "🙏", god: "🙏", health: "🩺", doctor: "🩺", sick: "🤒", game: "🎮", play: "🎮", ball: "⚽", cricket: "🏏", football: "⚽", kitchen: "🍳", cook: "👨‍🍳", room: "🛋️", bedroom: "🛏️", design: "🎨", art: "🎨", color: "🎨", light: "💡", mind: "🧠", crazy: "🤪", secretly: "🤫", important: "❗", never: "🚫", always: "♾️", number: "🔢", one: "1️⃣", two: "2️⃣", three: "3️⃣" };
  function emojiFor(words) {
    for (var i = 0; i < words.length; i++) { var k = words[i].w.toLowerCase().replace(/[^a-z]/g, ""); if (EMO[k]) { return EMO[k]; } }
    return "";
  }

  /* ---------- grouping words → caption pages ---------- */
  function paginate(words, style) {
    var pages = [], cur = [], maxW = style.words || 3, maxC = (style.chars || 22) * Math.max(1, style.lines || 1) / (style.lines > 1 ? 1.6 : 1);
    function flush() { if (cur.length) { pages.push({ t0: cur[0].t0, t1: cur[cur.length - 1].t1, words: cur }); cur = []; } }
    for (var i = 0; i < words.length; i++) {
      var w = words[i];
      if (cur.length) {
        var prev = cur[cur.length - 1], len = cur.map(function (x) { return x.w; }).join(" ").length + 1 + w.w.length;
        if (w.joinPrev) { cur.push(w); continue; }
        if (w.breakBefore || cur.length >= maxW || len > maxC || w.t0 - prev.t1 > 0.55 || /[.!?]$/.test(prev.w) || (cur.length >= 2 && /[,;:]$/.test(prev.w))) { flush(); }
      }
      cur.push(w);
    }
    flush();
    for (i = 0; i < pages.length; i++) {
      var p = pages[i], next = pages[i + 1];
      p.t1 = Math.max(p.t1, p.t0 + 0.35);
      p.t1 = next ? Math.min(Math.max(p.t1 + 0.12, p.t1), next.t0) : p.t1 + 0.25;
      if (style.emoji) { p.emoji = emojiFor(p.words); }
    }
    return pages;
  }

  /* ---------- easing ---------- */
  function clamp(x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
  var E = {
    out: function (t) { return 1 - Math.pow(1 - t, 3); },
    back: function (t) { var c = 1.9; t -= 1; return 1 + (c + 1) * t * t * t + c * t * t; },
    elastic: function (t) { return t === 0 || t === 1 ? t : Math.pow(2, -9 * t) * Math.sin((t * 10 - 0.75) * 2.0944) + 1; },
    bounce: function (t) { var n = 7.5625, d = 2.75; if (t < 1 / d) { return n * t * t; } if (t < 2 / d) { t -= 1.5 / d; return n * t * t + 0.75; } if (t < 2.5 / d) { t -= 2.25 / d; return n * t * t + 0.9375; } t -= 2.625 / d; return n * t * t + 0.984375; }
  };
  function hash(n) { var x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); }

  /* ---------- layout ---------- */
  function caseOf(t, c) { return c === "upper" ? t.toUpperCase() : c === "lower" ? t.toLowerCase() : t; }
  function fontStr(st, px) { return (st.italic ? "italic " : "") + (st.weight || 700) + " " + Math.round(px) + "px " + st.font; }
  var LCACHE = {};
  function layout(ctx, W, H, page, st) {
    var key = page.t0 + "|" + page.words.map(function (w) { return w.w; }).join(" ") + "|" + st.id + "|" + W + "x" + H + "|" + st.size + st.font + st.case + st.lines + st.width;
    if (LCACHE[key]) { return LCACHE[key]; }
    var base = Math.min(W, H) * st.size, px = base, maxW = W * (st.width || 0.84), lines, sp;
    for (var attempt = 0; attempt < 8; attempt++) {
      ctx.font = fontStr(st, px);
      try { ctx.letterSpacing = (st.spacing || 0) * px + "px"; } catch (e) {}
      sp = ctx.measureText(" ").width * 1.05 + (st.box && st.box.mode === "word" ? px * 0.28 : 0) + (st.active && st.active.box ? px * 0.22 : 0) + (st.active && st.active.scale > 1 ? px * (st.active.scale - 1) * 1.6 : 0) + (st.tilt ? px * 0.08 : 0);
      lines = [[]]; var lw = 0;
      for (var i = 0; i < page.words.length; i++) {
        var txt = caseOf(page.words[i].w, st.case), big = page.words[i].hl && st.hlScale ? st.hlScale : 1;
        if (big !== 1 || (page.words[i].hl && st.hlFont)) { ctx.font = fontStr(st.hlFont && page.words[i].hl ? { italic: true, weight: 600, font: st.hlFont } : st, px * big); }
        var ww = ctx.measureText(txt).width; ctx.font = fontStr(st, px);
        if (lines[lines.length - 1].length && lw + sp + ww > maxW) { lines.push([]); lw = 0; }
        lines[lines.length - 1].push({ i: i, txt: txt, w: ww, big: big }); lw += (lw ? sp : 0) + ww;
      }
      var widest = 0; lines.forEach(function (l) { var s = 0; l.forEach(function (x, j) { s += x.w + (j ? sp : 0); }); widest = Math.max(widest, s); });
      if (lines.length <= Math.max(1, st.lines || 1) && widest <= maxW) { break; }
      px *= 0.88;
    }
    var bigMax = 1; for (var bi = 0; bi < page.words.length; bi++) { if (page.words[bi].hl && st.hlScale) { bigMax = st.hlScale; } }
    var lh = px * 1.18 * (bigMax > 1 ? (1 + (bigMax - 1) * 0.6) : 1), total = lines.length * lh, cy = H * st.y, y0 = cy - total / 2 + lh / 2, out = [];
    lines.forEach(function (l, li) {
      var s = 0; l.forEach(function (x, j) { s += x.w + (j ? sp : 0); });
      var x0 = W / 2 - s / 2;
      l.forEach(function (x) { out.push({ i: x.i, txt: x.txt, w: x.w, big: x.big, cx: x0 + x.w / 2, cy: y0 + li * lh, line: li }); x0 += x.w + sp; });
    });
    var res = { px: px, lh: lh, words: out, lines: lines.length, top: y0 - lh / 2, bottom: y0 + (lines.length - 0.5) * lh };
    LCACHE[key] = res;
    return res;
  }

  /* ---------- per-word animation state ---------- */
  function enter(kind, p, k) {
    var s = { a: 1, sx: 1, sy: 1, dx: 0, dy: 0, rot: 0, blur: 0, chars: 1, glitch: 0 };
    if (p >= 1 || kind === "none") { return s; }
    var q = clamp(p);
    switch (kind) {
      case "pop": var b = E.back(q); s.sx = s.sy = 0.4 + 0.6 * b; s.a = clamp(q * 3); break;
      case "zoom": s.sx = s.sy = 1 + 0.9 * (1 - E.out(q)); s.a = clamp(q * 2.5); break;
      case "bounce": s.dy = -0.7 * (1 - E.bounce(q)); s.a = clamp(q * 4); break;
      case "drop": s.dy = -1.1 * (1 - E.bounce(q)); s.a = clamp(q * 4); break;
      case "slide": s.dy = 0.55 * (1 - E.out(q)); s.a = E.out(q); break;
      case "rise": s.dy = 0.35 * (1 - E.out(q)); s.a = E.out(q); s.blur = (1 - q) * 0.12; break;
      case "fade": s.a = E.out(q); break;
      case "blur": s.a = E.out(q); s.blur = (1 - E.out(q)) * 0.3; s.sx = s.sy = 1 + 0.08 * (1 - q); break;
      case "stretch": var el = E.elastic(q); s.sx = 1 + 0.7 * (1 - el); s.sy = 1 - 0.45 * (1 - el); s.a = clamp(q * 4); break;
      case "flip": s.sy = Math.max(0.02, E.back(q)); s.a = clamp(q * 3); break;
      case "spin": s.rot = -0.5 * (1 - E.back(q)); s.sx = s.sy = 0.5 + 0.5 * E.back(q); s.a = clamp(q * 3); break;
      case "shake": s.dx = Math.sin(q * 50) * 0.12 * (1 - q); s.sx = s.sy = 1 + 0.25 * (1 - E.out(q)); break;
      case "glitch": s.glitch = (1 - q); s.dx = (hash(k + Math.floor(q * 12)) - 0.5) * 0.3 * (1 - q); s.a = q < 0.15 ? 0.4 : 1; break;
      case "flicker": s.a = q > 0.9 ? 1 : (hash(k * 7 + Math.floor(q * 14)) > 0.45 ? 1 : 0.15); break;
      case "type": s.chars = q; break;
    }
    return s;
  }

  /* ---------- draw one frame ---------- */
  function pageAt(pages, t) {
    for (var i = 0; i < pages.length; i++) { if (t >= pages[i].t0 && t < pages[i].t1) { return pages[i]; } }
    return null;
  }
  function roundRect(ctx, x, y, w, h, r) {
    r = Math.min(r, h / 2, w / 2);
    ctx.beginPath(); ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r); ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
  }
  function fillFor(ctx, st, wd, px, color) {
    if (st.grad && !color) { var g = ctx.createLinearGradient(0, -px * 0.45, 0, px * 0.45); g.addColorStop(0, st.grad[0]); g.addColorStop(1, st.grad[1]); return g; }
    return color || st.color;
  }
  /* state signature for a frame: equal signatures → identical pixels (lets the encoder reuse frames) */
  function frameKey(pages, t, st) {
    var p = pageAt(pages, t);
    if (!p) { return "blank"; }
    if (st.idle && st.idle !== "none" || st.glitch) { return null; }
    var key = p.t0 + ":", lastStart = 0;
    for (var i = 0; i < p.words.length; i++) {
      var w = p.words[i], start = st.reveal === "word" ? w.t0 : p.t0 + i * (st.inA === "type" ? 0 : 0.05);
      if (st.inA === "type") { start = p.t0; }
      lastStart = Math.max(lastStart, start);
      var on = t >= w.t0 && (i === p.words.length - 1 || t < p.words[i + 1].t0);
      key += (on ? "A" : t >= w.t0 ? "s" : "u");
    }
    var animEnd = lastStart + (st.inA === "type" ? Math.max(0.4, (p.t1 - p.t0) * 0.6) : (st.dur || 0.18)) + 0.09;
    if (t < animEnd) { return null; }
    return key;
  }
  function draw(ctx, W, H, pages, t, st, opt) {
    opt = opt || {};
    var oy = opt.offsetY || 0;
    ctx.save();
    if (oy) { ctx.translate(0, -oy); }
    var p = pageAt(pages, t);
    if (!p) { ctx.restore(); return; }
    var L = layout(ctx, W, H, p, st), px = L.px, words = p.words, n = words.length;
    ctx.textAlign = "center"; ctx.textBaseline = "middle";
    ctx.font = fontStr(st, px);
    try { ctx.letterSpacing = (st.spacing || 0) * px + "px"; } catch (e) {}
    ctx.lineJoin = "round"; ctx.miterLimit = 2;
    var activeIdx = -1;
    for (var i = 0; i < n; i++) { if (t >= words[i].t0) { activeIdx = i; } }
    /* page / line boxes */
    if (st.box && (st.box.mode === "page" || st.box.mode === "line")) {
      var pad = st.box.pad * px, pa = enter(st.inA === "type" ? "fade" : "fade", (t - p.t0) / 0.12, 0).a;
      ctx.globalAlpha = pa; ctx.fillStyle = st.box.c;
      if (st.box.mode === "page") {
        var minx = 1e9, maxx = -1e9; L.words.forEach(function (w) { minx = Math.min(minx, w.cx - w.w / 2); maxx = Math.max(maxx, w.cx + w.w / 2); });
        roundRect(ctx, minx - pad, L.top - pad * 0.6, maxx - minx + pad * 2, L.bottom - L.top + pad * 1.2, st.box.r * px); ctx.fill();
      } else {
        for (var li = 0; li < L.lines; li++) {
          var lx0 = 1e9, lx1 = -1e9, lcy = 0;
          L.words.forEach(function (w) { if (w.line === li) { lx0 = Math.min(lx0, w.cx - w.w / 2); lx1 = Math.max(lx1, w.cx + w.w / 2); lcy = w.cy; } });
          ctx.save(); if (st.box.skew) { ctx.translate((lx0 + lx1) / 2, lcy); ctx.transform(1, 0, -0.18, 1, 0, 0); ctx.translate(-(lx0 + lx1) / 2, -lcy); }
          roundRect(ctx, lx0 - pad, lcy - L.lh / 2 + px * 0.04, lx1 - lx0 + pad * 2, L.lh, st.box.r * px); ctx.fill(); ctx.restore();
        }
      }
      ctx.globalAlpha = 1;
    }
    /* typewriter: characters revealed across the whole page */
    var typeTotal = 0, typeShown = 0;
    if (st.inA === "type") {
      L.words.forEach(function (w) { typeTotal += w.txt.length; });
      var tq = clamp((t - p.t0) / Math.max(0.4, (p.t1 - p.t0) * 0.6));
      typeShown = Math.floor(typeTotal * tq + 0.0001);
    }
    var charsBefore = 0;
    /* emoji */
    if (st.emoji && p.emoji) {
      var es = enter("pop", (t - p.t0) / 0.25, 1);
      ctx.save(); ctx.globalAlpha = es.a; ctx.translate(W / 2, L.top - px * 0.75); ctx.scale(es.sx, es.sy);
      ctx.font = Math.round(px * 1.15) + "px \"Apple Color Emoji\", sans-serif"; ctx.fillText(p.emoji, 0, 0); ctx.restore();
      ctx.font = fontStr(st, px);
    }
    for (var k = 0; k < L.words.length; k++) {
      var lw = L.words[k], wd = words[lw.i];
      var start = st.reveal === "word" ? wd.t0 : p.t0 + lw.i * 0.05;
      if (st.inA === "type") { start = p.t0; }
      if (t < start && st.reveal === "word") { charsBefore += lw.txt.length; continue; }
      var A = enter(st.inA, (t - start) / (st.dur || 0.18), lw.i + p.t0 * 10);
      var isActive = st.active && lw.i === activeIdx && t < p.t1, spoken = t >= wd.t0;
      var color = null, sc = 1;
      if (st.alt && lw.i % 2 === 1) { color = st.alt; }
      if (st.palette) { color = st.palette[lw.i % st.palette.length]; }
      if (wd.hl && st.hl) { color = st.hl; }
      if (st.upcoming && !spoken) { color = st.upcoming.color; }
      if (isActive) {
        var ap = E.out(clamp((t - wd.t0) / 0.1));
        if (st.active.color) { color = st.active.color; }
        sc = 1 + ((st.active.scale || 1) - 1) * ap;
      }
      var idleDy = 0, idleRot = 0, idleS = 1;
      if (st.idle === "wave") { idleDy = Math.sin(t * 5 + lw.i * 0.9) * 0.06; }
      else if (st.idle === "float") { idleDy = Math.sin(t * 2.2) * 0.05; }
      else if (st.idle === "pulse" && isActive) { idleS = 1 + Math.sin(t * 12) * 0.04; }
      else if (st.idle === "jitter") { idleRot = (hash(Math.floor(t * 12) + lw.i) - 0.5) * 0.04; }
      var tilt = st.tilt ? ((lw.i % 2 ? 1 : -1) * st.tilt * Math.PI / 180) : 0;
      ctx.save();
      ctx.globalAlpha = A.a;
      ctx.translate(lw.cx + A.dx * px, lw.cy + (A.dy + idleDy) * px);
      ctx.rotate(A.rot + tilt + idleRot);
      ctx.scale(A.sx * sc * idleS, A.sy * sc * idleS);
      if (st.skew) { ctx.transform(1, 0, st.skew, 1, 0, 0); }
      var big = lw.big || 1, useHlFont = wd.hl && st.hlFont;
      if (big !== 1 || useHlFont) { ctx.font = fontStr(useHlFont ? { italic: true, weight: 600, font: st.hlFont } : st, px * big); }
      if (A.blur > 0.01) { ctx.filter = "blur(" + (A.blur * px * 0.3).toFixed(1) + "px)"; }
      var txt = lw.txt;
      if (st.inA === "type") {
        var left = typeShown - charsBefore; charsBefore += txt.length;
        if (left <= 0) { ctx.restore(); continue; }
        if (left < txt.length) { txt = txt.slice(0, left); ctx.textAlign = "left"; ctx.translate(-lw.w / 2, 0); }
      }
      /* word / active boxes */
      var boxC = isActive && st.active.box ? st.active.box : (st.box && st.box.mode === "word" ? (st.box.pal ? st.box.pal[lw.i % st.box.pal.length] : st.box.c) : null);
      if (wd.hl && st.hlBox) { boxC = st.hlBox; color = st.hlText || color; }
      if (isActive && st.active.marker) {
        var mp = E.out(clamp((t - wd.t0) / 0.14));
        ctx.save(); ctx.shadowColor = "transparent"; ctx.fillStyle = st.active.marker; ctx.globalAlpha *= 0.95;
        roundRect(ctx, -lw.w / 2 - px * 0.08, -px * 0.36, (lw.w + px * 0.16) * mp, px * 0.78, px * 0.08); ctx.fill(); ctx.restore();
      }
      if (boxC) {
        var bp = (st.box && st.box.pad || 0.16) * px, bw = lw.w + bp * 2, bh = px * 1.12;
        ctx.save(); ctx.shadowColor = "transparent"; ctx.fillStyle = boxC; roundRect(ctx, -lw.w / 2 - bp, -bh / 2 + px * 0.02, bw, bh, (st.box && st.box.r || 0.2) * px); ctx.fill(); ctx.restore();
      }
      /* extrude (retro offset) */
      if (st.extrude) {
        ctx.save(); ctx.fillStyle = st.extrude.c;
        var d = st.extrude.d * px, steps = st.extrude.steps || 4;
        for (var e = steps; e >= 1; e--) { ctx.fillText(txt, d * e / steps, d * e / steps); }
        ctx.restore();
      }
      /* glitch RGB split */
      if (A.glitch > 0.02 || (st.glitch && st.idle === "jitter" && hash(Math.floor(t * 9)) > 0.86)) {
        var gx = (A.glitch > 0.02 ? A.glitch : 0.4) * px * 0.12;
        ctx.save(); ctx.globalCompositeOperation = "lighter"; ctx.globalAlpha *= 0.85;
        ctx.fillStyle = "#ff1744"; ctx.fillText(txt, -gx, 0); ctx.fillStyle = "#00e5ff"; ctx.fillText(txt, gx, 0); ctx.restore();
      }
      /* shadow + glow + stroke + fill */
      if (st.glow || (isActive && st.active.glow)) {
        ctx.save(); ctx.shadowColor = (isActive && st.active.glow) || st.glow.c; ctx.shadowBlur = ((st.glow && st.glow.b) || 0.4) * px;
        ctx.fillStyle = (isActive && st.active.glow) || st.glow.c; ctx.fillText(txt, 0, 0); ctx.fillText(txt, 0, 0); ctx.restore();
      }
      var strokeW = st.stroke ? st.stroke.w * px * 2 : 0;
      if (st.stroke2) { ctx.save(); ctx.lineWidth = st.stroke2.w * px * 2; ctx.strokeStyle = st.stroke2.c; if (st.shadow) { ctx.shadowColor = st.shadow.c; ctx.shadowBlur = st.shadow.b * px; ctx.shadowOffsetY = st.shadow.y * px; } ctx.strokeText(txt, 0, 0); ctx.restore(); }
      if (st.shadow && !boxC) { ctx.shadowColor = st.shadow.c; ctx.shadowBlur = st.shadow.b * px; ctx.shadowOffsetX = st.shadow.x * px; ctx.shadowOffsetY = st.shadow.y * px; }
      if (strokeW) {
        ctx.lineWidth = strokeW; ctx.strokeStyle = st.outline && isActive ? color : st.stroke.c;
        ctx.strokeText(txt, 0, 0);
        ctx.shadowColor = "transparent";
      }
      var fill = st.outline ? (isActive ? color : "rgba(0,0,0,0)") : fillFor(ctx, st, lw, px, color);
      ctx.fillStyle = fill;
      ctx.fillText(txt, 0, 0);
      ctx.shadowColor = "transparent";
      if (isActive && st.active.underline) {
        ctx.fillStyle = st.active.underline; var uw = lw.w * E.out(clamp((t - wd.t0) / 0.15));
        roundRect(ctx, -lw.w / 2, px * 0.52, uw, px * 0.09, px * 0.045); ctx.fill();
      }
      ctx.restore();
    }
    ctx.restore();
  }
  /* vertical band a style occupies — the renderer only encodes this strip */
  function band(ctx, W, H, pages, st) {
    var top = H, bot = 0;
    for (var i = 0; i < pages.length; i++) { var L = layout(ctx, W, H, pages[i], st); top = Math.min(top, L.top); bot = Math.max(bot, L.bottom); }
    if (top >= bot) { return { y: 0, h: H }; }
    var px = Math.min(W, H) * st.size, padTop = px * (st.emoji ? 2.2 : 1.3) + (st.inA === "drop" ? px * 1.2 : 0), padBot = px * 1.1;
    var y = Math.max(0, Math.floor((top - padTop) / 2) * 2), h = Math.min(H - y, Math.ceil((bot + padBot - y) / 2) * 2);
    return { y: y, h: h };
  }

  root.EDCap = { styles: ST, base: BASE, fonts: F, paginate: paginate, draw: draw, layout: layout, band: band, frameKey: frameKey, pageAt: pageAt, emojiFor: emojiFor, clearCache: function () { LCACHE = {}; } };
})(typeof window !== "undefined" ? window : this);
