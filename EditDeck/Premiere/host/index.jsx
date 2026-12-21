/* Edit Deck — host script (ExtendScript, ES3). Every public action is called
   through ed_run(name, arg) and returns "OK|message" or "ERR|message". */

var TICKS = 254016000000;

function ed_run(name, arg) {
    try {
        var fn = ED[name];
        if (!fn) { return "ERR|Unknown action: " + name; }
        var r = fn(arg);
        return "OK|" + (r || "Done");
    } catch (e) {
        return "ERR|" + (e && e.message ? e.message : String(e));
    }
}

/* ---------- helpers ---------- */

function seqOrThrow() {
    var s = app.project.activeSequence;
    if (!s) { throw new Error("Open a sequence first."); }
    return s;
}

function qeSeq() {
    app.enableQE();
    var q = qe.project.getActiveSequence(), dom = app.project.activeSequence;
    /* QE can lag behind right after a sequence is created or switched: re-sync once */
    if (dom && (!q || q.name !== dom.name)) {
        try { app.project.openSequence(dom.sequenceID); } catch (e) {}
        q = qe.project.getActiveSequence();
    }
    if (!q) { throw new Error("Open a sequence first."); }
    if (dom && q.name !== dom.name) { throw new Error("Premiere is still switching sequences — click the timeline once and try again."); }
    return q;
}

function selection(seq) {
    var sel = seq.getSelection();
    var out = [];
    if (sel) { for (var i = 0; i < sel.length; i++) { out.push(sel[i]); } }
    return out;
}

function selectionOrThrow(seq) {
    var s = selection(seq);
    if (!s.length) { throw new Error("Select one or more clips in the timeline."); }
    return s;
}

function trackSafe(fn, track) { try { return fn(track); } catch (e) { return false; } }
function isLocked(t) { return trackSafe(function (x) { return x.isLocked(); }, t); }
function isTargeted(t) { return trackSafe(function (x) { return x.isTargeted(); }, t); }

/* Find which track a TrackItem lives on: {type:"v"|"a", index:n} */
function locate(seq, item) {
    var groups = [["v", seq.videoTracks], ["a", seq.audioTracks]];
    for (var g = 0; g < groups.length; g++) {
        var tracks = groups[g][1];
        for (var i = 0; i < tracks.numTracks; i++) {
            var clips = tracks[i].clips;
            for (var c = 0; c < clips.numItems; c++) {
                if (clips[c].nodeId === item.nodeId) { return { type: groups[g][0], index: i }; }
            }
        }
    }
    return null;
}

/* Match a DOM TrackItem to its QE counterpart (QE is needed for razor/effects). */
function qeClipFor(q, loc, item) {
    var qt = loc.type === "v" ? q.getVideoTrackAt(loc.index) : q.getAudioTrackAt(loc.index);
    var want = Number(item.start.ticks);
    for (var j = 0; j < qt.numItems; j++) {
        var it = qt.getItemAt(j);
        if (!it || it.type === "Empty") { continue; }
        var st = it.start && it.start.ticks !== undefined ? Number(it.start.ticks) : Math.round(it.start.secs * TICKS);
        if (Math.abs(st - want) < TICKS / 1000) { return it; }
    }
    return null;
}

function playheadTicks(seq) { return Number(seq.getPlayerPosition().ticks); }

/* ---- what a look (effect, preset, transition…) is applied to ----
   The selected clips, or — when nothing is selected — the clip under the playhead
   (top-most unlocked video clip and first unlocked audio clip). */
function clipAt(track, t) {
    var cl = track.clips;
    for (var c = 0; c < cl.numItems; c++) {
        if (Number(cl[c].start.ticks) <= t && t < Number(cl[c].end.ticks)) { return cl[c]; }
    }
    return null;
}
function clipsAtPlayhead(seq) {
    var t = playheadTicks(seq), out = [], i, hit;
    for (i = seq.videoTracks.numTracks - 1; i >= 0; i--) {
        if (isLocked(seq.videoTracks[i])) { continue; }
        hit = clipAt(seq.videoTracks[i], t);
        if (hit) { hit._loc = { type: "v", index: i }; out.push(hit); break; }
    }
    for (i = 0; i < seq.audioTracks.numTracks; i++) {
        if (isLocked(seq.audioTracks[i])) { continue; }
        hit = clipAt(seq.audioTracks[i], t);
        if (hit) { hit._loc = { type: "a", index: i }; out.push(hit); break; }
    }
    return out;
}
var usedPlayhead = false;
function targets(seq) {
    var s = selection(seq);
    usedPlayhead = false;
    if (s.length) { return s; }
    s = clipsAtPlayhead(seq);
    if (!s.length) { throw new Error("Select clips, or put the playhead over a clip."); }
    usedPlayhead = true;
    return s;
}
function whereNote(items) {
    return usedPlayhead && items && items.length ? " (clip under playhead: " + items[0].name + ")" : "";
}

/* Premiere's effect / transition name lists, read once per session. */
var FX_LISTS = {};
function fxList(kind) {
    if (FX_LISTS[kind]) { return FX_LISTS[kind]; }
    app.enableQE();
    var raw;
    /* plain if/else: chained ?: is unreliable in ExtendScript */
    if (kind === "v") { raw = qe.project.getVideoEffectList(); }
    else if (kind === "a") { raw = qe.project.getAudioEffectList(); }
    else if (kind === "vt") { raw = qe.project.getVideoTransitionList(); }
    else { raw = qe.project.getAudioTransitionList(); }
    var out = [];
    for (var i = 0; i < raw.length; i++) { out.push(String(raw[i])); }
    if (out.length) { FX_LISTS[kind] = out; }
    return out;
}

function fps(seq) { return TICKS / Number(seq.timebase); }

function pad2(n) { return (n < 10 ? "0" : "") + n; }

/* sequence-time timecode for QE (razor needs the sequence's own format, incl. drop-frame) */
function tcAt(seq, ticks) {
    var rate = fps(seq), nom = Math.round(rate), frames = Math.round(ticks / (TICKS / rate)), sample = "";
    try { sample = String(qeSeq().CTI.timecode); } catch (e) {}
    var df = sample.indexOf(";") >= 0;
    if (df) {
        var drop = nom >= 60 ? 4 : 2, perMin = nom * 60 - drop, per10 = perMin * 10 + drop;
        var d10 = Math.floor(frames / per10), m = frames % per10;
        frames += drop * 9 * d10 + (m > drop ? drop * Math.floor((m - drop) / perMin) : 0);
    }
    var f = frames % nom, t = Math.floor(frames / nom);
    return pad2(Math.floor(t / 3600)) + ":" + pad2(Math.floor(t / 60) % 60) + ":" + pad2(t % 60) + (df ? ";" : ":") + pad2(f);
}
function framesToTC(frames, rate) {
    var r = Math.round(rate), f = frames % r, secs = Math.floor(frames / r);
    return pad2(Math.floor(secs / 3600)) + ":" + pad2(Math.floor(secs / 60) % 60) + ":" + pad2(secs % 60) + ":" + pad2(f);
}

function findComponent(item, name) {
    var comps = item.components;
    for (var i = 0; i < comps.numItems; i++) {
        if (comps[i].displayName === name) { return comps[i]; }
    }
    return null;
}

function findProp(comp, name) {
    for (var i = 0; i < comp.properties.numItems; i++) {
        if (comp.properties[i].displayName === name) { return comp.properties[i]; }
    }
    return null;
}

function childBin(parent, name) {
    for (var i = 0; i < parent.children.numItems; i++) {
        var c = parent.children[i];
        if (c.type === ProjectItemType.BIN && c.name === name) { return c; }
    }
    return null;
}

function ensureBin(name) {
    var root = app.project.rootItem;
    var b = childBin(root, name);
    if (!b) { root.createBin(name); b = childBin(root, name); }
    return b;
}

var ED = {};

/* ---------- EDIT ---------- */

ED.razorAll = function () {
    var seq = seqOrThrow(), q = qeSeq(), tc = q.CTI.timecode, n = 0, i;
    for (i = 0; i < q.numVideoTracks; i++) { if (!isLocked(seq.videoTracks[i])) { q.getVideoTrackAt(i).razor(tc); n++; } }
    for (i = 0; i < q.numAudioTracks; i++) { if (!isLocked(seq.audioTracks[i])) { q.getAudioTrackAt(i).razor(tc); n++; } }
    return "Cut " + n + " tracks at " + tc;
};

ED.razorTargeted = function () {
    var seq = seqOrThrow(), q = qeSeq(), tc = q.CTI.timecode, n = 0, i;
    for (i = 0; i < q.numVideoTracks; i++) { var v = seq.videoTracks[i]; if (isTargeted(v) && !isLocked(v)) { q.getVideoTrackAt(i).razor(tc); n++; } }
    for (i = 0; i < q.numAudioTracks; i++) { var a = seq.audioTracks[i]; if (isTargeted(a) && !isLocked(a)) { q.getAudioTrackAt(i).razor(tc); n++; } }
    if (!n) { throw new Error("No targeted, unlocked tracks."); }
    return "Cut " + n + " targeted tracks at " + tc;
};

ED.splitSelected = function () {
    var seq = seqOrThrow(), q = qeSeq(), tc = q.CTI.timecode, ph = playheadTicks(seq);
    var sel = selectionOrThrow(seq), done = {}, n = 0;
    for (var i = 0; i < sel.length; i++) {
        var it = sel[i];
        if (Number(it.start.ticks) < ph && Number(it.end.ticks) > ph) {
            var loc = locate(seq, it);
            if (!loc) { continue; }
            var key = loc.type + loc.index;
            if (done[key]) { continue; }
            done[key] = true;
            (loc.type === "v" ? q.getVideoTrackAt(loc.index) : q.getAudioTrackAt(loc.index)).razor(tc);
            n++;
        }
    }
    if (!n) { throw new Error("Playhead isn't over any selected clip."); }
    return "Split selection on " + n + " track(s)";
};

/* Premiere 27's remove(ripple=true) leaves the gap, so ripple is done by hand:
   remove the clip, then shift every later clip on that track left by its length. */
function removeSelected(ripple) {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq);
    sel.sort(function (a, b) { return Number(b.start.ticks) - Number(a.start.ticks); });
    for (var i = 0; i < sel.length; i++) {
        var it = sel[i];
        if (!ripple) { it.remove(false, true); continue; }
        var loc = locate(seq, it);
        var st = Number(it.start.ticks), en = Number(it.end.ticks), later = [];
        if (loc) {
            var track = (loc.type === "v" ? seq.videoTracks : seq.audioTracks)[loc.index];
            if (isLocked(track)) { continue; }
            for (var c = 0; c < track.clips.numItems; c++) {
                if (Number(track.clips[c].start.ticks) >= en) { later.push(track.clips[c]); }
            }
        }
        it.remove(false, true);
        var t = new Time();
        t.ticks = String(-(en - st));
        for (var j = 0; j < later.length; j++) { later[j].move(t); }
    }
    return (ripple ? "Ripple deleted " : "Lifted ") + sel.length + " clip(s)";
}
ED.rippleDelete = function () { return removeSelected(true); };
ED.lift = function () { return removeSelected(false); };

ED.toggleEnable = function () {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq);
    for (var i = 0; i < sel.length; i++) { sel[i].disabled = !sel[i].disabled; }
    return "Toggled " + sel.length + " clip(s)";
};

ED.addMarker = function (arg) {
    var seq = seqOrThrow();
    var parts = String(arg || "").split("|");
    var m = seq.markers.createMarker(seq.getPlayerPosition().seconds);
    m.name = parts[0] || "Marker";
    if (parts[1] !== undefined && parts[1] !== "") { try { m.setColorByIndex(Number(parts[1])); } catch (e) {} }
    return "Marker added: " + m.name;
};

ED.markersAtSelection = function () {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), seen = {}, n = 0;
    for (var i = 0; i < sel.length; i++) {
        var t = sel[i].start.seconds;
        if (seen[t]) { continue; }
        seen[t] = true;
        seq.markers.createMarker(t).name = sel[i].name;
        n++;
    }
    return "Added " + n + " marker(s)";
};

function editPoints(seq) {
    var pts = [], groups = [seq.videoTracks, seq.audioTracks];
    for (var g = 0; g < 2; g++) {
        for (var i = 0; i < groups[g].numTracks; i++) {
            var clips = groups[g][i].clips;
            for (var c = 0; c < clips.numItems; c++) {
                pts.push(Number(clips[c].start.ticks));
                pts.push(Number(clips[c].end.ticks));
            }
        }
    }
    return pts;
}

ED.nextEdit = function () {
    var seq = seqOrThrow(), ph = playheadTicks(seq), pts = editPoints(seq), best = null;
    for (var i = 0; i < pts.length; i++) { if (pts[i] > ph + 1 && (best === null || pts[i] < best)) { best = pts[i]; } }
    if (best === null) { throw new Error("No edit after the playhead."); }
    seq.setPlayerPosition(String(best));
    return "Moved to next edit";
};

ED.prevEdit = function () {
    var seq = seqOrThrow(), ph = playheadTicks(seq), pts = editPoints(seq), best = null;
    for (var i = 0; i < pts.length; i++) { if (pts[i] < ph - 1 && (best === null || pts[i] > best)) { best = pts[i]; } }
    if (best === null) { throw new Error("No edit before the playhead."); }
    seq.setPlayerPosition(String(best));
    return "Moved to previous edit";
};

ED.inOutFromSelection = function () {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), lo = null, hi = null;
    for (var i = 0; i < sel.length; i++) {
        var s = Number(sel[i].start.ticks), e = Number(sel[i].end.ticks);
        if (lo === null || s < lo) { lo = s; }
        if (hi === null || e > hi) { hi = e; }
    }
    seq.setInPoint(String(lo));
    seq.setOutPoint(String(hi));
    return "In/Out set around selection";
};

ED.subsequence = function () {
    var seq = seqOrThrow();
    var sub = seq.createSubsequence(false);
    return "Created " + (sub ? sub.name : "subsequence") + " from In/Out";
};

/* ---------- EFFECTS ---------- */

var lastTargets = [];
function eachSelectedQE(kind, cb) {
    var seq = seqOrThrow(), q = qeSeq(), sel = targets(seq), n = 0;
    lastTargets = [];
    for (var i = 0; i < sel.length; i++) {
        var loc = sel[i]._loc || locate(seq, sel[i]);
        if (!loc || (kind && loc.type !== kind)) { continue; }
        var qc = qeClipFor(q, loc, sel[i]);
        if (qc) { cb(qc, sel[i], seq, loc); n++; lastTargets.push(sel[i]); }
    }
    if (!n) { throw new Error(usedPlayhead ? "No " + (kind === "a" ? "audio" : "video") + " clip under the playhead." : "No selected " + (kind === "a" ? "audio" : "video") + " clips."); }
    return n;
}

/* getXByName returns an object even for unknown names, so check the real list. */
function inList(list, name) {
    for (var i = 0; i < list.length; i++) { if (list[i] === name) { return true; } }
    return false;
}

ED.videoEffect = function (name) {
    app.enableQE();
    if (!inList(fxList("v"), name)) { throw new Error("Video effect not found: " + name); }
    var fx = qe.project.getVideoEffectByName(name);
    var n = eachSelectedQE("v", function (qc) { qc.addVideoEffect(fx); });
    return name + " → " + n + " clip(s)" + whereNote(lastTargets);
};

ED.audioEffect = function (name) {
    app.enableQE();
    if (!inList(fxList("a"), name)) { throw new Error("Audio effect not found: " + name); }
    var fx = qe.project.getAudioEffectByName(name);
    var n = eachSelectedQE("a", function (qc) { qc.addAudioEffect(fx); });
    return name + " → " + n + " clip(s)" + whereNote(lastTargets);
};

/* arg: "name|start|end|both|seconds|v|a" e.g. "Cross Dissolve|both|0.5|v" */
ED.transition = function (arg) {
    var p = String(arg).split("|"), name = p[0], where = p[1] || "both", secs = Number(p[2]) || 0.5, kind = p[3] || "v";
    app.enableQE();
    if (!inList(fxList(kind === "a" ? "at" : "vt"), name)) {
        throw new Error("Transition not found: " + name);
    }
    var tr = kind === "a" ? qe.project.getAudioTransitionByName(name) : qe.project.getVideoTransitionByName(name);
    var seq0 = seqOrThrow();
    /* nothing selected → put it on the cut nearest the playhead */
    if (!selection(seq0).length) {
        var t = playheadTicks(seq0), tracks = kind === "a" ? seq0.audioTracks : seq0.videoTracks, q = qeSeq();
        var order = [], i;
        for (i = 0; i < tracks.numTracks; i++) { order.push(i); }
        if (kind !== "a") { order.reverse(); }
        for (var k = 0; k < order.length; k++) {
            var ti = order[k];
            if (isLocked(tracks[ti])) { continue; }
            var c = clipAt(tracks[ti], t);
            if (!c) { continue; }
            var atStart = (t - Number(c.start.ticks)) <= (Number(c.end.ticks) - t);
            var qc0 = qeClipFor(q, { type: kind, index: ti }, c);
            if (!qc0) { continue; }
            qc0.addTransition(tr, atStart, framesToTC(Math.max(1, Math.round(secs * fps(seq0))), fps(seq0)));
            return name + " added at the " + (atStart ? "start" : "end") + " of " + c.name + " (nearest cut to the playhead)";
        }
        throw new Error("Select clips, or put the playhead over a clip.");
    }
    var n = eachSelectedQE(kind, function (qc, item, seq) {
        var tc = framesToTC(Math.max(1, Math.round(secs * fps(seq))), fps(seq));
        if (where === "start" || where === "both") { qc.addTransition(tr, true, tc); }
        if (where === "end" || where === "both") { qc.addTransition(tr, false, tc); }
    });
    return name + " added to " + n + " clip(s)";
};

/* arg: "scaleMul|1.1", "scale|100", "opacity|50" */
ED.motion = function (arg) {
    var p = String(arg).split("|"), mode = p[0], val = Number(p[1]);
    var seq = seqOrThrow(), sel = targets(seq), n = 0;
    for (var i = 0; i < sel.length; i++) {
        var it = sel[i];
        if (it.mediaType && it.mediaType !== "Video") { continue; }
        var comp = findComponent(it, mode === "opacity" ? "Opacity" : "Motion");
        if (!comp) { continue; }
        var prop = findProp(comp, mode === "opacity" ? "Opacity" : "Scale");
        if (!prop) { continue; }
        var v = mode === "scaleMul" ? prop.getValue() * val : val;
        prop.setValue(v, true);
        n++;
    }
    if (!n) { throw new Error("No selected video clips."); }
    return "Updated " + n + " clip(s)" + whereNote(sel);
};

ED.listEffects = function () {
    app.enableQE();
    var v = fxList("v"), a = fxList("a"), vt = fxList("vt"), at = fxList("at");
    return [v.join("~"), a.join("~"), vt.join("~"), at.join("~")].join("^");
};

/* ---------- ORGANIZE ---------- */

var BIN_SETS = ["Footage", "Audio", "Music", "SFX", "Graphics", "Sequences", "Exports"];

ED.makeBins = function () {
    var made = 0;
    for (var i = 0; i < BIN_SETS.length; i++) {
        if (!childBin(app.project.rootItem, BIN_SETS[i])) { ensureBin(BIN_SETS[i]); made++; }
    }
    return made ? "Created " + made + " bin(s)" : "Bins already exist";
};

var EXT = {
    Footage: "mp4 mov mxf avi mts m2ts mkv braw r3d webm m4v 3gp mpg mpeg prores",
    Audio: "wav mp3 aif aiff m4a aac flac ogg",
    Graphics: "png jpg jpeg tif tiff psd ai eps gif svg heic webp mogrt aep bmp exr dpx"
};

function classify(item) {
    try { if (item.isSequence()) { return "Sequences"; } } catch (e) {}
    var path = "";
    try { path = item.getMediaPath() || ""; } catch (e2) {}
    var ext = path.split(".").pop().toLowerCase();
    for (var k in EXT) { if ((" " + EXT[k] + " ").indexOf(" " + ext + " ") >= 0) { return k; } }
    return null;
}

ED.autoSort = function () {
    var root = app.project.rootItem, moves = [], i;
    for (i = 0; i < root.children.numItems; i++) {
        var c = root.children[i];
        if (c.type === ProjectItemType.BIN) { continue; }
        var dest = classify(c);
        if (dest) { moves.push([c, dest]); }
    }
    for (i = 0; i < moves.length; i++) { moves[i][0].moveBin(ensureBin(moves[i][1])); }
    return "Sorted " + moves.length + " item(s) into bins";
};

function deleteEmpty(bin) {
    var removed = 0;
    for (var i = bin.children.numItems - 1; i >= 0; i--) {
        var c = bin.children[i];
        if (c.type === ProjectItemType.BIN) {
            removed += deleteEmpty(c);
            if (c.children.numItems === 0) { c.deleteBin(); removed++; }
        }
    }
    return removed;
}
ED.deleteEmptyBins = function () { return "Removed " + deleteEmpty(app.project.rootItem) + " empty bin(s)"; };

ED.label = function (idx) {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), seen = {}, n = 0;
    for (var i = 0; i < sel.length; i++) {
        var pi = sel[i].projectItem;
        if (!pi || seen[pi.nodeId]) { continue; }
        seen[pi.nodeId] = true;
        pi.setColorLabel(Number(idx));
        n++;
    }
    return "Labelled " + n + " source clip(s)";
};

function eachTrack(which, cb) {
    var seq = seqOrThrow(), n = 0, i;
    if (which !== "a") { for (i = 0; i < seq.videoTracks.numTracks; i++) { cb(seq.videoTracks[i], "v"); n++; } }
    if (which !== "v") { for (i = 0; i < seq.audioTracks.numTracks; i++) { cb(seq.audioTracks[i], "a"); n++; } }
    return n;
}

ED.lockAll = function (on) { var v = on === "1" ? 1 : 0; return (v ? "Locked " : "Unlocked ") + eachTrack("", function (t) { t.setLocked(v); }) + " tracks"; };
ED.muteAudio = function (on) { var v = on === "1" ? 1 : 0; return (v ? "Muted " : "Unmuted ") + eachTrack("a", function (t) { t.setMute(v); }) + " audio tracks"; };
ED.targetAll = function (on) { var v = on === "1"; return (v ? "Targeted " : "Untargeted ") + eachTrack("", function (t) { t.setTargeted(v, true); }) + " tracks"; };

ED.status = function () {
    var s = app.project.activeSequence;
    if (!s) { return "No sequence open"; }
    return s.name + " · " + selection(s).length + " selected";
};

/* ---------- LIBRARY ---------- */

var LIB_ROOT = "Edit Deck Library";

function findByPath(bin, path) {
    for (var i = 0; i < bin.children.numItems; i++) {
        var c = bin.children[i];
        if (c.type === ProjectItemType.BIN) {
            var hit = findByPath(c, path);
            if (hit) { return hit; }
        } else {
            var p = "";
            try { p = c.getMediaPath(); } catch (e) {}
            if (p && p === path) { return c; }
        }
    }
    return null;
}

function libBin(cat) {
    var root = ensureBin(LIB_ROOT);
    var b = childBin(root, cat);
    if (!b) { root.createBin(cat); b = childBin(root, cat); }
    return b;
}

/* Reuse the project item if this file is already imported anywhere; otherwise import
   it into "Edit Deck Library/<category>". */
function importAsset(path, cat) {
    if (!new File(path).exists) { throw new Error("File not found: " + path); }
    var hit = findByPath(app.project.rootItem, path);
    if (hit) { return { item: hit, fresh: false }; }
    var bin = libBin(cat || "Misc");
    app.project.importFiles([path], true, bin, false);
    hit = findByPath(bin, path) || findByPath(app.project.rootItem, path);
    if (!hit) { throw new Error("Premiere could not import " + path); }
    return { item: hit, fresh: true };
}

function itemDuration(pi) {
    try {
        var d = Number(pi.getOutPoint().ticks) - Number(pi.getInPoint().ticks);
        if (d > 0) { return d; }
    } catch (e) {}
    return 5 * TICKS;
}

function trackFree(track, s, e) {
    for (var c = 0; c < track.clips.numItems; c++) {
        var cl = track.clips[c];
        if (Number(cl.start.ticks) < e && Number(cl.end.ticks) > s) { return false; }
    }
    return !isLocked(track);
}

/* Audio: lowest free audio track. Video/image: first free track above anything
   already under the playhead, so overlays and B-roll land on top. */
function pickTrack(seq, kind, s, e) {
    var i;
    if (kind === "a") {
        for (i = 0; i < seq.audioTracks.numTracks; i++) { if (trackFree(seq.audioTracks[i], s, e)) { return i; } }
        return -1;
    }
    var top = -1;
    for (i = 0; i < seq.videoTracks.numTracks; i++) { if (!trackFree(seq.videoTracks[i], s, e)) { top = i; } }
    /* skip hidden tracks (eye off): anything put there wouldn't show */
    for (i = top + 1; i < seq.videoTracks.numTracks; i++) { if (trackFree(seq.videoTracks[i], s, e) && !trackSafe(function (x) { return x.isMuted(); }, seq.videoTracks[i])) { return i; } }
    return -1;
}

ED.importAsset = function (arg) {
    var p = String(arg).split("|");
    var r = importAsset(p[0], p[1]);
    return (r.fresh ? "Imported " : "Already in project: ") + r.item.name;
};

/* arg: "path|category|kind(a|v|i)|track(auto|v1..|a1..)" */
ED.placeAsset = function (arg) {
    var p = String(arg).split("|"), path = p[0], cat = p[1], kind = p[2] === "a" ? "a" : "v", want = p[3] || "auto";
    var seq = seqOrThrow();
    var pi = importAsset(path, cat).item;
    var s = playheadTicks(seq), e = s + itemDuration(pi), idx;
    if (want === "auto") {
        idx = pickTrack(seq, kind, s, e);
        if (idx < 0) { throw new Error("No free " + (kind === "a" ? "audio" : "video") + " track at the playhead. Add a track or pick one."); }
    } else {
        kind = want.charAt(0) === "a" ? "a" : "v";
        idx = Number(want.substr(1)) - 1;
        var max = kind === "a" ? seq.audioTracks.numTracks : seq.videoTracks.numTracks;
        if (idx < 0 || idx >= max) { throw new Error("Track " + want.toUpperCase() + " doesn't exist in this sequence."); }
    }
    var track = (kind === "a" ? seq.audioTracks : seq.videoTracks)[idx];
    track.overwriteClip(pi, seq.getPlayerPosition().seconds);
    return "Added " + pi.name + " to " + (kind === "a" ? "A" : "V") + (idx + 1);
};

/* arg: "path" — Motion Graphics template at the playhead on the first free video track. */
ED.placeMogrt = function (path) {
    var seq = seqOrThrow();
    if (!new File(path).exists) { throw new Error("File not found: " + path); }
    var s = playheadTicks(seq);
    var v = pickTrack(seq, "v", s, s + 5 * TICKS);
    if (v < 0) { throw new Error("No free video track at the playhead."); }
    var a = pickTrack(seq, "a", s, s + 5 * TICKS);
    var item = seq.importMGT(path, String(s), v, a < 0 ? 0 : a);
    if (!item) { throw new Error("Premiere could not place this template."); }
    return "Added " + item.name + " to V" + (v + 1);
};

/* ---------- PRESETS ---------- */
/* A preset = the effect stack of one clip (names + static parameter values), saved
   by the panel as JSON in the library and re-applied to any selected clips. */

var BUILT_IN = { "Opacity": 1, "Motion": 1, "Volume": 1, "Channel Volume": 1, "Panner": 1 };
var SKIP = { "Time Remapping": 1 };

function ser(v) {
    if (v === null || v === undefined) { return "null"; }
    var t = typeof v;
    if (t === "number") { return isFinite(v) ? String(v) : "null"; }
    if (t === "boolean") { return v ? "true" : "false"; }
    if (t === "string") {
        return '"' + v.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/\t/g, "\\t") + '"';
    }
    if (v instanceof Array) {
        var a = [];
        for (var i = 0; i < v.length; i++) { a.push(ser(v[i])); }
        return "[" + a.join(",") + "]";
    }
    if (t === "object") {
        var o = [];
        for (var k in v) { if (v.hasOwnProperty(k)) { o.push(ser(String(k)) + ":" + ser(v[k])); } }
        return "{" + o.join(",") + "}";
    }
    return "null";
}

function parseJSON(s) {
    if (typeof JSON !== "undefined" && JSON.parse) { return JSON.parse(s); }
    return eval("(" + s + ")");
}

/* set: { "Amount": 40, "Strafe#2": 10 } — "#n" picks the n-th setting with that name. */
function paramByName(comp, key) {
    var name = key, nth = 1, h = key.lastIndexOf("#");
    if (h > 0) { name = key.substr(0, h); nth = Number(key.substr(h + 1)) || 1; }
    for (var i = 0; i < comp.properties.numItems; i++) {
        var nm = comp.properties[i].displayName;
        if (nm === name || (name === "Use Composition Shutter" && nm.indexOf("Use Composition") === 0)) {
            if (--nth === 0) { return comp.properties[i]; }
        }
    }
    return null;
}

function setByName(comp, set) {
    for (var key in set) {
        if (!set.hasOwnProperty(key)) { continue; }
        var pr = paramByName(comp, key);
        if (pr) { try { pr.setValue(set[key], true); } catch (e) {} }
    }
}

/* keys: [{ p: "Scale Height", at: "start"|"end", k: [[sec, value], ...] }]
   Times are seconds from the clip's start, or (negative) from its end. */
function addKeys(item, comp, keys) {
    var inS = item.inPoint.seconds, outS = item.outPoint.seconds;
    for (var i = 0; i < keys.length; i++) {
        var kd = keys[i], pr = paramByName(comp, kd.p);
        if (!pr) { continue; }
        try { pr.setTimeVarying(true); } catch (e) { continue; }
        for (var j = 0; j < kd.k.length; j++) {
            var t = kd.at === "end" ? outS + kd.k[j][0] : inS + kd.k[j][0];
            t = Math.max(inS, Math.min(outS, t));
            try {
                pr.addKey(t);
                pr.setValueAtKey(t, kd.k[j][1], true);
                if (kd.ease) { pr.setInterpolationTypeAtKey(t, 5, true); }
            } catch (e2) {}
        }
    }
}

ED.capturePreset = function () {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), item = null, loc = null;
    for (var i = 0; i < sel.length; i++) {
        loc = locate(seq, sel[i]);
        if (loc && loc.type === "v") { item = sel[i]; break; }
    }
    if (!item) { item = sel[0]; loc = locate(seq, item); }
    var comps = [], extra = 0;
    for (var c = 0; c < item.components.numItems; c++) {
        var comp = item.components[c];
        if (SKIP[comp.displayName]) { continue; }
        var props = [];
        for (var p = 0; p < comp.properties.numItems; p++) {
            var pr = comp.properties[p], val = null, nm = pr.displayName;
            if (!nm || nm.charAt(0) === "_" || nm === "Error occurred") { props.push({ n: nm, v: null }); continue; }
            try { val = pr.getValue(); } catch (e) {}
            if (typeof val === "number" && Math.abs(val) > 1e12) { val = null; }
            if (typeof val === "object" && val !== null) {
                if (val.length !== undefined) {
                    var arr = [];
                    for (var x = 0; x < val.length; x++) { arr.push(Number(val[x])); }
                    val = arr;
                } else { val = null; }
            }
            props.push({ n: nm, v: val });
        }
        if (!BUILT_IN[comp.displayName]) { extra++; }
        comps.push({ name: comp.displayName, props: props });
    }
    return ser({ kind: loc && loc.type === "a" ? "a" : "v", effects: extra, comps: comps, from: item.name });
};

ED.applyPreset = function (json) {
    var pre = parseJSON(json), seq = seqOrThrow(), sel = targets(seq), q = qeSeq(), n = 0, skipped = 0;
    var kind = pre.kind === "a" ? "a" : "v";
    var list = fxList(kind);
    for (var i = 0; i < sel.length; i++) {
        var item = sel[i], loc = item._loc || locate(seq, item);
        if (!loc || loc.type !== kind) { continue; }
        /* Premiere inserts each new effect at the top of the effect stack (right
           after the built-ins), so add them in reverse to keep the saved order. */
        var base = 0, c, k, fx = [];
        while (base < item.components.numItems && (BUILT_IN[item.components[base].displayName] || SKIP[item.components[base].displayName])) { base++; }
        for (c = 0; c < pre.comps.length; c++) {
            if (BUILT_IN[pre.comps[c].name]) { continue; }
            if (!inList(list, pre.comps[c].name)) { skipped++; continue; }
            fx.push(pre.comps[c]);
        }
        var qc = fx.length ? qeClipFor(q, loc, item) : null;
        if (fx.length && !qc) { continue; }
        for (k = fx.length - 1; k >= 0; k--) {
            if (kind === "a") { qc.addAudioEffect(qe.project.getAudioEffectByName(fx[k].name)); }
            else { qc.addVideoEffect(qe.project.getVideoEffectByName(fx[k].name)); }
        }
        var fxPos = 0;
        for (c = 0; c < pre.comps.length; c++) {
            var pc = pre.comps[c], comp = null;
            if (BUILT_IN[pc.name]) {
                comp = findComponent(item, pc.name);
            } else {
                if (fxPos >= fx.length || fx[fxPos] !== pc) { continue; }
                var cand = item.components[base + fxPos];
                fxPos++;
                if (cand && cand.displayName === pc.name) { comp = cand; }
            }
            if (!comp) { continue; }
            if (pc.set) { setByName(comp, pc.set); }
            if (pc.keys) { addKeys(item, comp, pc.keys); }
            if (!pc.props) { continue; }
            for (k = 0; k < pc.props.length && k < comp.properties.numItems; k++) {
                var pp = pc.props[k], target = comp.properties[k];
                if (pp.v === null || target.displayName !== pp.n) { continue; }
                try { target.setValue(pp.v, true); } catch (e2) {}
            }
        }
        n++;
    }
    if (!n) { throw new Error("Select " + (kind === "a" ? "audio" : "video") + " clips to apply this preset to."); }
    return "Preset applied to " + n + " clip(s)" + (skipped ? " (" + skipped + " effect(s) not installed)" : "") + whereNote(sel);
};

/* Motion blur: add Transform with its own shutter angle. The blur shows when you
   animate Transform's Position/Scale/Rotation (not the built-in Motion). */
ED.motionBlur = function (angle) {
    var a = Number(angle) || 180, n = 0;
    app.enableQE();
    var fx = qe.project.getVideoEffectByName("Transform");
    var added = eachSelectedQE("v", function (qc) { qc.addVideoEffect(fx); });
    var sel = lastTargets;
    for (var i = 0; i < sel.length; i++) {
        var comp = null, c;
        for (c = sel[i].components.numItems - 1; c >= 0; c--) {
            if (sel[i].components[c].displayName === "Transform") { comp = sel[i].components[c]; break; }
        }
        if (!comp) { continue; }
        for (c = 0; c < comp.properties.numItems; c++) {
            var pr = comp.properties[c], nm = pr.displayName;
            if (nm.indexOf("Use Composition") === 0) { pr.setValue(false, true); }
            else if (nm === "Shutter Angle") { pr.setValue(a, true); }
            else if (nm === "Uniform Scale") { pr.setValue(true, true); }
        }
        n++;
    }
    return "Motion blur " + a + "° on " + Math.min(n, added) + " clip(s) — animate the Transform effect to see it";
};

/* Export the frame under the playhead as <path>.png (for LUT previews). */
ED.grabFrame = function (path) {
    seqOrThrow();
    var q = qeSeq();
    q.exportFramePNG(q.CTI.timecode, path);
    return "Frame grabbed";
};

/* ---------- GUIDES ---------- */
ED.seqInfo = function () {
    var s = seqOrThrow();
    return s.frameSizeHorizontal + "|" + s.frameSizeVertical + "|" + s.name;
};

/* Put a guide PNG on the first completely empty video track (above everything),
   spanning the whole sequence. */
ED.placeGuide = function (path) {
    var seq = seqOrThrow();
    var pi = importAsset(path, "Guides").item;
    var idx = -1, i;
    for (i = seq.videoTracks.numTracks - 1; i >= 0; i--) {
        if (seq.videoTracks[i].clips.numItems === 0 && !isLocked(seq.videoTracks[i])) { idx = i; } else { break; }
    }
    if (idx < 0) { throw new Error("Add an empty video track on top for the guide (Sequence › Add Tracks)."); }
    var track = seq.videoTracks[idx];
    track.overwriteClip(pi, 0);
    var endT = Number(seq.end);
    if (track.clips.numItems) {
        var c = track.clips[0];
        try { var t = new Time(); t.ticks = String(endT); c.end = t; } catch (e) {}
    }
    return "Guide on V" + (idx + 1) + " — turn it off (eye) or delete it before export";
};

/* ---------- REUSABLE PROJECTS ---------- */
ED.saveSequenceProject = function (path) {
    var seq = seqOrThrow();
    seq.exportAsProject(path);
    if (!new File(path).exists) { throw new Error("Premiere didn't write the project file."); }
    return "Saved " + seq.name + " as reusable project";
};

ED.importProject = function (path) {
    if (!new File(path).exists) { throw new Error("File not found: " + path); }
    var name = decodeURI(new File(path).name).replace(/\.prproj$/i, "");
    var bin = libBin("Projects");
    bin.createBin(name);
    var target = childBin(bin, name) || bin;
    app.project.importFiles([path], true, target, false);
    return "Imported " + name + " into Edit Deck Library › Projects › " + name;
};

/* ---------- WORKFLOW SEQUENCES (Raw · Rough Cut · Edit · Color · Export) ---------- */

var ED_WIN = $.os.indexOf("Windows") >= 0;
/* paths compared the same way on Mac and Windows (Windows: backslashes, any case) */
function normP(p) { var s = String(p || "").replace(/\\/g, "/"); return ED_WIN ? s.toLowerCase() : s; }

function findSeqPreset() {
    var rel = "/Settings/SequencePresets/HD 1080p/HD 1080p 25 fps.sqpreset";
    if (ED_WIN) {
        var wapps = new Folder(($.getenv("ProgramFiles") || "C:\\Program Files") + "/Adobe").getFiles("Adobe Premiere Pro*");
        for (var w = wapps.length - 1; w >= 0; w--) {
            var wf = new File(wapps[w].fsName + rel);
            if (wf.exists) { return wf.fsName; }
        }
        return null;
    }
    var apps = new Folder("/Applications").getFiles("Adobe Premiere Pro*");
    for (var i = apps.length - 1; i >= 0; i--) {
        var inner = new Folder(apps[i].fsName).getFiles("*.app");
        for (var j = 0; j < inner.length; j++) {
            var f = new File(inner[j].fsName + "/Contents/Settings/SequencePresets/HD 1080p/HD 1080p 25 fps.sqpreset");
            if (f.exists) { return f.fsName; }
        }
    }
    return "";
}

function seqByName(name) {
    var all = app.project.sequences, hit = null;
    for (var i = 0; i < all.numSequences; i++) { if (all[i].name === name) { hit = all[i]; } }
    return hit;
}

function frameTicks(fps) {
    var f = Number(fps);
    var ntsc = { "23.976": 24, "29.97": 30, "59.94": 60, "47.952": 48, "119.88": 120 };
    if (ntsc[String(fps)]) { return String(Math.round(TICKS * 1001 / (ntsc[String(fps)] * 1000))); }
    return String(Math.round(TICKS / f));
}

function projectSelection() {
    var out = [];
    try {
        var sel = app.getCurrentProjectViewSelection();
        if (sel) { for (var i = 0; i < sel.length; i++) { if (sel[i].type === ProjectItemType.CLIP) { out.push(sel[i]); } } }
    } catch (e) {}
    return out;
}

/* arg = JSON {names:[], prefix, size:"match"|"WxH", fps:"match"|"25", v, a, fill} */
ED.makeSequences = function (arg) { return makeSeqCore(parseJSON(arg) || {}, projectSelection()); };
function makeSeqCore(o, clips) {
    var names = o.names || ["Raw", "Rough Cut", "Edit", "Color", "Export"];
    if (!names.length) { throw new Error("Pick at least one sequence."); }
    var preset = findSeqPreset();
    if (!preset) { throw new Error("Couldn't find Premiere's sequence presets."); }
    app.enableQE();
    var base = null;
    /* "match": take resolution / frame rate from the first selected clip */
    if ((o.size === "match" || o.fps === "match")) {
        if (!clips.length) { throw new Error("Select a clip in the Project panel to match its settings."); }
        var tmpName = "__ed_match_" + new Date().getTime();
        app.project.createNewSequenceFromClips(tmpName, [clips[0]]);
        var tmp = seqByName(tmpName);
        if (tmp) { base = tmp.getSettings(); app.project.deleteSequence(tmp); }
    }
    var root = app.project.rootItem, bin = ensureBin("Sequences");
    if (o.prefix) {
        var sub = childBin(bin, o.prefix);
        if (!sub) { bin.createBin(o.prefix); sub = childBin(bin, o.prefix); }
        if (sub) { bin = sub; }
    }
    var made = [], skipped = 0, first = null;
    for (var i = 0; i < names.length; i++) {
        var nm = (o.prefix ? o.prefix + " — " : "") + pad2(i + 1) + " " + names[i];
        if (seqByName(nm)) { skipped++; continue; }
        qe.project.newSequence(nm, preset);
        var s = seqByName(nm);
        if (!s) { continue; }
        var st = s.getSettings();
        if (o.size === "match" && base) { st.videoFrameWidth = base.videoFrameWidth; st.videoFrameHeight = base.videoFrameHeight; st.videoPixelAspectRatio = base.videoPixelAspectRatio; }
        else if (o.size) { var wh = String(o.size).split("x"); st.videoFrameWidth = Number(wh[0]); st.videoFrameHeight = Number(wh[1]); }
        if (o.fps === "match" && base) { st.videoFrameRate = base.videoFrameRate; }
        else if (o.fps) { var t = new Time(); t.ticks = frameTicks(o.fps); st.videoFrameRate = t; }
        st.audioSampleRate = Number(o.rate || 48000);
        st.videoFieldType = 0;
        s.setSettings(st);
        /* track counts */
        var qs = qe.project.getActiveSequence();
        var addV = Math.max(0, Number(o.v || 0) - s.videoTracks.numTracks), addA = Math.max(0, Number(o.a || 0) - s.audioTracks.numTracks);
        if (qs && (addV || addA)) { try { qs.addTracks(addV, s.videoTracks.numTracks, addA, 1, s.audioTracks.numTracks, 0, 0); } catch (e1) {} }
        try { s.projectItem.moveBin(bin); } catch (e2) {}
        made.push(s);
        if (!first) { first = s; }
    }
    /* put the selected Project-panel clips into the first (Raw) sequence, back to back */
    var placed = 0;
    if (o.fill && first && clips.length) {
        var at = 0;
        for (var c = 0; c < clips.length; c++) {
            try { first.videoTracks[0].overwriteClip(clips[c], at / TICKS); at += itemDuration(clips[c]); placed++; } catch (e3) {}
        }
    }
    if (first) { app.project.openSequence(first.sequenceID); }
    if (!made.length) { return skipped ? "Those sequences already exist" : "No sequences created"; }
    var s0 = made[0].getSettings();
    return "Created " + made.length + " sequence(s) · " + s0.videoFrameWidth + "×" + s0.videoFrameHeight + " @ " +
        (Math.round(TICKS / Number(s0.videoFrameRate.ticks) * 1000) / 1000) + " fps" +
        (placed ? " · " + placed + " clip(s) in " + made[0].name : "") + (skipped ? " · " + skipped + " already existed" : "");
};

/* ---------- PROXIES ---------- */

function walkClips(bin, out) {
    for (var i = 0; i < bin.children.numItems; i++) {
        var c = bin.children[i];
        if (c.type === ProjectItemType.BIN) { walkClips(c, out); }
        else if (c.type === ProjectItemType.CLIP) { out.push(c); }
    }
}
function isVideoItem(it) {
    var m = "";
    try { m = it.getMediaPath(); } catch (e) {}
    return /\.(mp4|mov|m4v|mxf|avi|mts|m2ts|mkv|webm|3gp|mpg|mpeg)$/i.test(m) ? m : "";
}

/* arg: sel | seq | all → JSON [{id, path, name, has}] */
ED.proxyList = function (scope) {
    var items = [], seen = {}, out = [];
    if (scope === "seq") {
        var seq = seqOrThrow();
        for (var t = 0; t < seq.videoTracks.numTracks; t++) {
            var tr = seq.videoTracks[t];
            for (var k = 0; k < tr.clips.numItems; k++) { try { items.push(tr.clips[k].projectItem); } catch (e) {} }
        }
    } else if (scope === "all") { walkClips(app.project.rootItem, items); }
    else {
        items = projectSelection();
        if (!items.length) { throw new Error("Select clips in the Project panel first."); }
    }
    for (var i = 0; i < items.length; i++) {
        var it = items[i];
        if (!it || seen[it.nodeId]) { continue; }
        seen[it.nodeId] = 1;
        var p = isVideoItem(it);
        if (!p) { continue; }
        var can = true;
        try { can = it.canProxy(); } catch (e2) {}
        if (!can) { continue; }
        var has = false;
        try { has = it.hasProxy(); } catch (e3) {}
        out.push('{"id":' + ser(it.nodeId) + ',"path":' + ser(p) + ',"name":' + ser(it.name) + ',"has":' + (has ? "true" : "false") + "}");
    }
    return "[" + out.join(",") + "]";
};

function itemByNode(bin, id) {
    for (var i = 0; i < bin.children.numItems; i++) {
        var c = bin.children[i];
        if (c.nodeId === id) { return c; }
        if (c.type === ProjectItemType.BIN) { var r = itemByNode(c, id); if (r) { return r; } }
    }
    return null;
}

/* arg: JSON [{id, proxy}] → attach all in one call */
ED.proxyAttach = function (arg) {
    var list = parseJSON(arg) || [], ok = 0, bad = 0;
    for (var i = 0; i < list.length; i++) {
        var it = itemByNode(app.project.rootItem, list[i].id);
        var r = false;
        try { r = it && it.attachProxy(list[i].proxy, 0); } catch (e) {}
        if (r) { ok++; } else { bad++; }
    }
    try { app.setEnableProxies(1); } catch (e2) {}
    return "Attached " + ok + " proxy file(s)" + (bad ? " · " + bad + " failed" : "") + " · proxies ON";
};

ED.proxyToggle = function (arg) {
    var on;
    if (arg === "1" || arg === "0") { on = arg === "1"; }
    else { on = !app.getEnableProxies(); }
    app.setEnableProxies(on ? 1 : 0);
    return "Proxies " + (on ? "ON" : "OFF");
};

/* ---------- MORE EDIT ACTIONS ---------- */

function tm(ticks) { var t = new Time(); t.ticks = String(Math.round(ticks)); return t; }
function frameT(seq) { return Math.round(fps(seq)); }

/* every targeted clip (video and audio) with its QE twin */
function eachQE(cb) {
    var seq = seqOrThrow(), q = qeSeq(), sel = targets(seq), n = 0;
    for (var i = 0; i < sel.length; i++) {
        var loc = sel[i]._loc || locate(seq, sel[i]);
        if (!loc) { continue; }
        var qc = qeClipFor(q, loc, sel[i]);
        if (qc) { cb(qc, sel[i], loc, seq); n++; }
    }
    if (!n) { throw new Error("Select clips, or put the playhead over a clip."); }
    return n;
}

/* Re-time one clip like Speed/Duration with "Ripple edit": the clip gets
   length × oldSpeed / newSpeed (exact, via setSpeed's duration argument) and the
   clips after it on the same track move to follow. */
function retime(seq, l, startTicks, sp) {
    var tr = l.type === "v" ? seq.videoTracks[l.index] : seq.audioTracks[l.index], frame = TICKS / fps(seq);
    var item = clipAt(tr, startTicks + 1);
    if (!item) { return false; }
    var lenF = Math.round((Number(item.end.ticks) - Number(item.start.ticks)) / frame), p = Math.abs(Number(item.getSpeed())) || 1;
    var newF = Math.max(1, Math.round(lenF * p / sp));
    /* setSpeed with a duration re-times exactly and ripples the rest of the track */
    var qc = qeClipFor(qeSeq(), l, item);
    if (qc) {
        qc.setSpeed(sp, framesToTC(newF, fps(seq)), false, false, true);
        var chk = clipAt(tr, startTicks + 1);
        if (chk && Math.abs(Math.round((Number(chk.end.ticks) - Number(chk.start.ticks)) / frame) - newF) > 0) { var qc2 = qeClipFor(qeSeq(), l, chk); if (qc2) { qc2.setSpeed(sp, framesToTC(newF, fps(seq)), false, false, true); } }
    }
    return true;
}
/* the targeted video clips plus their own audio (same source, same start) */
function retimeJobs(seq) {
    var sel = targets(seq), frame = TICKS / fps(seq), jobs = [], seen = {}, i, k;
    function add(l, st) { var key = l.type + l.index + ":" + st; if (!seen[key]) { seen[key] = 1; jobs.push({ loc: l, t: st }); } }
    for (i = 0; i < sel.length; i++) {
        var it = sel[i], l = it._loc || locate(seq, it);
        if (!l) { continue; }
        if (l.type === "a" && usedPlayhead) { continue; }   /* playhead fallback: don't grab the music */
        var st = Number(it.start.ticks), pid = it.projectItem ? it.projectItem.nodeId : "";
        add(l, st);
        for (k = 0; k < seq.audioTracks.numTracks && l.type === "v"; k++) {
            var ac = clipAt(seq.audioTracks[k], st + frame / 2);
            if (ac && !isLocked(seq.audioTracks[k]) && ac.projectItem && ac.projectItem.nodeId === pid && Math.abs(Number(ac.start.ticks) - st) < frame) { add({ type: "a", index: k }, Number(ac.start.ticks)); }
        }
    }
    if (!jobs.length) { throw new Error("Select clips, or put the playhead over a clip."); }
    return jobs;
}
function setClipSpeed(seq, loc, startTicks, want) { return retime(seq, loc, startTicks, want); }
/* arg: percent, e.g. "50" or "200" */
/* Premiere's setSpeed ripple is unreliable: snapshot the layout, then put every clip where a true ripple would */
function layoutSnap(seq) {
    function one(tr) { var r = []; for (var z = 0; z < tr.clips.numItems; z++) { r.push([Number(tr.clips[z].start.ticks), Number(tr.clips[z].end.ticks)]); } return r; }
    var v = [], a = [], i;
    for (i = 0; i < seq.videoTracks.numTracks; i++) { v.push(one(seq.videoTracks[i])); }
    for (i = 0; i < seq.audioTracks.numTracks; i++) { a.push(one(seq.audioTracks[i])); }
    return { v: v, a: a };
}
function placeClips(seq, tr, from, targets) {
    var frame = TICKS / fps(seq), park = Number(seq.end) + 60 * TICKS, mv = [], z, n = 0;
    for (z = 0; z < targets.length; z++) { var c = tr.clips[from + z]; if (c && Math.abs(Number(c.start.ticks) - targets[z]) > frame / 2) { mv.push(z); } }
    for (z = mv.length - 1; z >= 0; z--) { tr.clips[from + mv[z]].move(tm(park)); }
    for (z = 0; z < mv.length; z++) { var c2 = tr.clips[from + mv[z]]; c2.move(tm(targets[mv[z]] - Number(c2.start.ticks))); n++; }
    return n;
}
function rippleFix(seq, snap) {
    function fix(tr, orig) {
        if (tr.clips.numItems !== orig.length) { return; }
        var tg = [], shift = 0;
        for (var z = 0; z < orig.length; z++) {
            tg.push(orig[z][0] + shift);
            shift += (Number(tr.clips[z].end.ticks) - Number(tr.clips[z].start.ticks)) - (orig[z][1] - orig[z][0]);
        }
        placeClips(seq, tr, 0, tg);
    }
    var i;
    for (i = 0; i < seq.videoTracks.numTracks && i < snap.v.length; i++) { fix(seq.videoTracks[i], snap.v[i]); }
    for (i = 0; i < seq.audioTracks.numTracks && i < snap.a.length; i++) { fix(seq.audioTracks[i], snap.a[i]); }
}
ED.speed = function (arg) {
    var pct = Number(arg) || 100, seq = seqOrThrow(), jobs = retimeJobs(seq), n = 0;
    /* later clips first, so earlier ripples don't move the ones still to do */
    jobs.sort(function (x, y) { return y.t - x.t; });
    var snap = layoutSnap(seq);
    for (var i = 0; i < jobs.length; i++) { if (retime(seq, jobs[i].loc, jobs[i].t, pct / 100)) { n++; } }
    rippleFix(seq, snap);
    return "Speed " + pct + "% on " + n + " clip(s) · rippled, pitch kept";
};
ED.reverse = function () {
    var n = eachQE(function (qc) { try { qc.setReverse(true); } catch (e) { qc.setSpeed(1, "", true, false, true); } });
    return "Reversed " + n + " clip(s)";
};
ED.fitFrame = function () {
    var n = eachQE(function (qc, it, loc) { if (loc.type === "v") { qc.setScaleToFrameSize(true); } });
    return "Scaled " + n + " clip(s) to frame size";
};
ED.removeEffects = function () {
    var n = eachQE(function (qc) { qc.removeEffects(); });
    return "Removed effects from " + n + " clip(s)";
};

/* arg: frames (+/-) */
ED.nudge = function (arg) {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), f = Number(arg) || 1;
    var d = tm(f * TICKS / fps(seq));
    var moved = 0;
    for (var i = 0; i < sel.length; i++) {
        if (f < 0 && Number(sel[i].start.ticks) + f * TICKS / fps(seq) < 0) { continue; }
        try { sel[i].move(d); moved++; } catch (e) {}
    }
    if (!moved) { throw new Error("Can't move there — the clip is at the start of the sequence."); }
    return "Moved " + moved + " clip(s) " + (f > 0 ? "+" : "") + f + " frame(s)";
};

ED.resetMotion = function () {
    var seq = seqOrThrow(), sel = targets(seq), n = 0;
    for (var i = 0; i < sel.length; i++) {
        var m = findComponent(sel[i], "Motion");
        if (!m) { continue; }
        var p;
        if ((p = findProp(m, "Position"))) { try { p.setTimeVarying(false); } catch (e) {} p.setValue([0.5, 0.5], true); }
        if ((p = findProp(m, "Scale"))) { try { p.setTimeVarying(false); } catch (e) {} p.setValue(100, true); }
        if ((p = findProp(m, "Rotation"))) { try { p.setTimeVarying(false); } catch (e) {} p.setValue(0, true); }
        n++;
    }
    if (!n) { throw new Error("No video clips selected."); }
    return "Reset position, scale and rotation on " + n + " clip(s)" + whereNote(sel);
};
ED.rotate90 = function () {
    var seq = seqOrThrow(), sel = targets(seq), n = 0;
    for (var i = 0; i < sel.length; i++) {
        var m = findComponent(sel[i], "Motion"), p = m && findProp(m, "Rotation");
        if (p) { p.setValue((Number(p.getValue()) || 0) + 90, true); n++; }
    }
    if (!n) { throw new Error("No video clips selected."); }
    return "Rotated " + n + " clip(s) 90°" + whereNote(sel);
};

function audioIds(seq) {
    var ids = {};
    for (var i = 0; i < seq.audioTracks.numTracks; i++) { var cl = seq.audioTracks[i].clips; for (var c = 0; c < cl.numItems; c++) { ids[cl[c].nodeId] = 1; } }
    return ids;
}
ED.duplicateUp = function () {
    var seq = seqOrThrow(), sel = selectionOrThrow(seq), n = 0, jobs = [];
    for (var i = 0; i < sel.length; i++) {
        var it = sel[i], loc = locate(seq, it);
        if (loc && loc.type === "v" && it.projectItem) {
            jobs.push({ pi: it.projectItem, idx: loc.index, s: Number(it.start.ticks), e: Number(it.end.ticks), ins: it.inPoint.seconds, outs: it.outPoint.seconds, spd: Number(it.getSpeed()) || 1 });
        }
    }
    for (var j = 0; j < jobs.length; j++) {
        var jb = jobs[j];
        if (jb.idx + 1 >= seq.videoTracks.numTracks) { qeSeq().addTracks(1, seq.videoTracks.numTracks, 0, 1, seq.audioTracks.numTracks, 0, 0); }
        var up = seq.videoTracks[jb.idx + 1];
        if (!trackFree(up, jb.s, jb.e)) { continue; }
        var before = audioIds(seq);
        jb.pi.setInPoint(jb.ins, 4); jb.pi.setOutPoint(jb.outs, 4);
        up.overwriteClip(jb.pi, tm(jb.s));
        try { jb.pi.clearInPoint(); jb.pi.clearOutPoint(); } catch (e) {}
        /* picture only: drop the audio that came along */
        for (var a = 0; a < seq.audioTracks.numTracks; a++) {
            var cl = seq.audioTracks[a].clips;
            for (var c = cl.numItems - 1; c >= 0; c--) { if (!before[cl[c].nodeId]) { cl[c].remove(false, false); } }
        }
        if (Math.abs(jb.spd - 1) > 0.004) { setClipSpeed(seq, { type: "v", index: jb.idx + 1 }, jb.s, jb.spd); }
        n++;
    }
    if (!n) { throw new Error("No room above the selected video clips."); }
    return "Duplicated " + n + " clip(s) to the track above";
};

ED.selectAfter = function () {
    var seq = seqOrThrow(), t = playheadTicks(seq), n = 0;
    eachTrack("", function (tr) {
        if (isLocked(tr)) { return; }
        for (var c = 0; c < tr.clips.numItems; c++) {
            var it = tr.clips[c], on = Number(it.end.ticks) > t;
            it.setSelected(on, true);
            if (on) { n++; }
        }
    });
    return "Selected " + n + " clip(s) after the playhead";
};

/* close gaps that are empty on EVERY unlocked track, so picture and sound stay in sync */
ED.closeGaps = function () {
    var seq = seqOrThrow(), spans = [], all = [];
    eachTrack("", function (tr) {
        if (isLocked(tr)) { return; }
        for (var c = 0; c < tr.clips.numItems; c++) { var it = tr.clips[c]; spans.push([Number(it.start.ticks), Number(it.end.ticks)]); all.push(it); }
    });
    if (!spans.length) { throw new Error("The sequence is empty."); }
    spans.sort(function (a, b) { return a[0] - b[0]; });
    var gaps = [], end = 0, minGap = TICKS / fps(seq) / 2;
    for (var i = 0; i < spans.length; i++) {
        if (spans[i][0] - end > minGap) { gaps.push([end, spans[i][0]]); }
        end = Math.max(end, spans[i][1]);
    }
    if (!gaps.length) { return "No gaps to close"; }
    /* shift each clip left by the total gap length before it */
    var moved = 0;
    for (var k = 0; k < all.length; k++) {
        var st = Number(all[k].start.ticks), shift = 0;
        for (var g = 0; g < gaps.length; g++) { if (gaps[g][1] <= st) { shift += gaps[g][1] - gaps[g][0]; } }
        if (shift) { all[k].move(tm(-shift)); moved++; }
    }
    var tot = 0; for (var z = 0; z < gaps.length; z++) { tot += gaps[z][1] - gaps[z][0]; }
    return "Closed " + gaps.length + " gap(s) · " + (Math.round(tot / TICKS * 10) / 10) + "s removed";
};

/* trim the clip under the playhead (or the selection) so it starts / ends at the playhead.
   Done like Premiere does it: cut at the playhead, then lift the unwanted piece —
   on the video and its audio together, and correct for speed changes. */
ED.trimToPlayhead = function (which) {
    var seq = seqOrThrow(), q = qeSeq(), t = playheadTicks(seq), sel = targets(seq), tc = q.CTI.timecode, frame = TICKS / fps(seq);
    var jobs = [], seen = {};
    function addJob(type, idx) { if (!seen[type + idx]) { seen[type + idx] = 1; jobs.push({ type: type, idx: idx }); } }
    for (var i = 0; i < sel.length; i++) {
        var it = sel[i], s = Number(it.start.ticks), e = Number(it.end.ticks);
        if (t <= s || t >= e) { continue; }
        var loc = it._loc || locate(seq, it);
        if (!loc) { continue; }
        addJob(loc.type, loc.index);
        /* its partner(s): same source, under the playhead, starting at the same frame */
        var pid = it.projectItem ? it.projectItem.nodeId : "";
        var groups = [["v", seq.videoTracks], ["a", seq.audioTracks]];
        for (var g = 0; g < 2; g++) {
            for (var k = 0; k < groups[g][1].numTracks; k++) {
                var tr = groups[g][1][k];
                if (isLocked(tr)) { continue; }
                var p = clipAt(tr, t);
                if (p && p.projectItem && p.projectItem.nodeId === pid && Math.abs(Number(p.start.ticks) - s) < frame) { addJob(groups[g][0], k); }
            }
        }
    }
    if (!jobs.length) { throw new Error("Put the playhead inside the clip you want to trim."); }
    for (var j = 0; j < jobs.length; j++) { (jobs[j].type === "v" ? q.getVideoTrackAt(jobs[j].idx) : q.getAudioTrackAt(jobs[j].idx)).razor(tc); }
    var n = 0;
    for (j = 0; j < jobs.length; j++) {
        var track = jobs[j].type === "v" ? seq.videoTracks[jobs[j].idx] : seq.audioTracks[jobs[j].idx];
        var cl = track.clips;
        for (var c = cl.numItems - 1; c >= 0; c--) {
            var x = cl[c];
            var hit = which === "end" ? Math.abs(Number(x.start.ticks) - t) < frame / 2 : Math.abs(Number(x.end.ticks) - t) < frame / 2;
            if (hit) { x.remove(false, false); n++; break; }
        }
    }
    return "Trimmed " + (which === "end" ? "end" : "start") + " to the playhead on " + n + " track(s)";
};

ED.goTo = function (where) {
    var seq = seqOrThrow();
    seq.setPlayerPosition(where === "end" ? String(seq.end) : "0");
    return where === "end" ? "Sequence end" : "Sequence start";
};
ED.markIO = function (which) {
    var seq = seqOrThrow(), p = seq.getPlayerPosition();
    if (which === "out") { seq.setOutPoint(p.seconds); return "Out point set"; }
    if (which === "clear") { seq.setInPoint(0); seq.setOutPoint(Number(seq.end) / TICKS); return "In/Out cleared"; }
    seq.setInPoint(p.seconds); return "In point set";
};
ED.extractInOut = function () {
    var seq = seqOrThrow(), a = Number(seq.getInPoint()), b = Number(seq.getOutPoint());
    if (!(b > a) || (a <= 0 && b >= Number(seq.end) / TICKS - 0.01)) { throw new Error("Set In and Out points first (I / O)."); }
    qeSeq().extract();
    return "Extracted In→Out (" + (Math.round((b - a) * 10) / 10) + "s)";
};
ED.link = function (on) {
    var seq = seqOrThrow(); selectionOrThrow(seq);
    if (on === "1") { seq.linkSelection(); return "Linked"; }
    seq.unlinkSelection(); return "Unlinked";
};
ED.removeEmptyTracks = function () {
    var seq = seqOrThrow(), v = seq.videoTracks.numTracks, a = seq.audioTracks.numTracks, q = qeSeq();
    q.removeEmptyVideoTracks(); q.removeEmptyAudioTracks();
    return "Removed " + (v - seq.videoTracks.numTracks) + " video and " + (a - seq.audioTracks.numTracks) + " audio track(s)";
};
ED.sceneDetect = function () {
    var seq = seqOrThrow(); selectionOrThrow(seq);
    seq.performSceneEditDetectionOnSelection("ApplyCuts", false, "MediumSensitivity");
    return "Scene Edit Detection started — cuts appear when it finishes";
};
/* arg "9x16" etc → a reframed copy of the sequence */
ED.autoReframe = function (arg) {
    var seq = seqOrThrow(), r = String(arg || "9x16").split("x");
    var name = seq.name + " " + r[0] + "x" + r[1];
    var ns = seq.autoReframeSequence(Number(r[0]), Number(r[1]), "default", name, false);
    if (!ns) { throw new Error("Auto Reframe failed."); }
    return "Auto Reframe: created \"" + name + "\"";
};
ED.clearMarkers = function () {
    var seq = seqOrThrow(), ms = seq.markers, m = ms.getFirstMarker(), kill = [];
    while (m) { if (!isEditedMarker(m)) { kill.push(m); } m = ms.getNextMarker(m); }
    for (var i = 0; i < kill.length; i++) { ms.deleteMarker(kill[i]); }
    return "Removed " + kill.length + " marker(s) (Edited markers kept)";
};

/* ---------- EDITED MARKERS: mark finished parts and skip them on playback ---------- */
var EDITED = "✓ Edited";
function isEditedMarker(m) { return String(m.name).indexOf(EDITED) === 0 || m.name === "Edited"; }

/* range: In→Out if set, else the selected clips, else sequence start → playhead */
ED.markEdited = function (arg) {
    var seq = seqOrThrow(), a, b, how;
    var sel = selection(seq), inP = Number(seq.getInPoint()), outP = Number(seq.getOutPoint()), endS = Number(seq.end) / TICKS;
    if (arg !== "upto" && outP > inP && !(inP <= 0 && outP >= endS - 0.01)) { a = inP; b = outP; how = "In→Out"; }
    else if (arg !== "upto" && sel.length) {
        a = 1e12; b = 0;
        for (var i = 0; i < sel.length; i++) { a = Math.min(a, sel[i].start.seconds); b = Math.max(b, sel[i].end.seconds); }
        how = "selected clips";
    } else { a = 0; b = seq.getPlayerPosition().seconds; how = "start → playhead"; }
    if (!(b - a > 0.04)) { throw new Error("Nothing to mark — set In/Out, select clips, or move the playhead forward."); }
    var m = seq.markers.createMarker(a);
    m.end = b;
    m.name = EDITED;
    m.comments = "Done — Edit Deck skips this part when 'Skip edited' is on.";
    try { m.setColorByIndex(0); } catch (e) {}
    EDIT_CACHE.t = 0;
    return "Marked " + (Math.round((b - a) * 10) / 10) + "s as edited (" + how + ")";
};
ED.clearEdited = function (arg) {
    var seq = seqOrThrow(), ms = seq.markers, m = ms.getFirstMarker(), kill = [], t = seq.getPlayerPosition().seconds;
    while (m) {
        if (isEditedMarker(m) && (arg !== "here" || (m.start.seconds <= t && t < m.end.seconds))) { kill.push(m); }
        m = ms.getNextMarker(m);
    }
    for (var i = 0; i < kill.length; i++) { ms.deleteMarker(kill[i]); }
    EDIT_CACHE.t = 0;
    return kill.length ? "Removed " + kill.length + " Edited marker(s)" : "No Edited marker here";
};
var EDIT_CACHE = { t: 0, id: "", r: [] };
function editedRanges(seq) {
    var now = new Date().getTime();
    if (EDIT_CACHE.id === seq.sequenceID && now - EDIT_CACHE.t < 1500) { return EDIT_CACHE.r; }
    var r = [], m = seq.markers.getFirstMarker();
    while (m) {
        if (isEditedMarker(m)) { var a = Number(m.start.ticks), b = Number(m.end.ticks); if (b > a) { r.push([a, b]); } }
        m = seq.markers.getNextMarker(m);
    }
    r.sort(function (x, y) { return x[0] - y[0]; });
    EDIT_CACHE = { t: now, id: seq.sequenceID, r: r };
    return r;
}
/* called by the panel ~8×/s while "Skip edited" is on: jump past an Edited range */
ED.skipEdited = function () {
    var seq = app.project.activeSequence;
    if (!seq) { return "-"; }
    var t = playheadTicks(seq), r = editedRanges(seq), jump = -1;
    for (var i = 0; i < r.length; i++) {
        if (t >= r[i][0] && t < r[i][1] - 1000) { jump = r[i][1]; }
        else if (jump >= 0 && r[i][0] <= jump && r[i][1] > jump) { jump = r[i][1]; }   /* chained ranges */
    }
    if (jump < 0) { return "-"; }
    seq.setPlayerPosition(String(jump));
    return "skip";
};

/* ---------- AUTO LABELS ---------- */
/* arg JSON: { "sfx":15, "music":9, "voice":13, "broll":4, "aroll":5, "graphics":11, "adjust":7, "overlay":6 } (Premiere label index) */
function roleOf(it, loc) {
    var path = "", nm = String(it.name).toLowerCase();
    try { path = String(it.projectItem.getMediaPath()).toLowerCase(); } catch (e) {}
    var s = path + " " + nm;
    if (loc.type === "a") {
        if (/\/sfx\/|sound ?effect|\bsfx\b|whoosh|swoosh|riser|impact|\bhit\b|boom|click|transition sound|foley/.test(s)) { return "sfx"; }
        if (/\/music\/|\bmusic\b|\bsong\b|\bbeat\b|instrumental|\bbgm\b|track \d/.test(s)) { return "music"; }
        if (/\bvo\b|voice|narrat|dialog|interview|\bmic\b|podcast/.test(s)) { return "voice"; }
        try { if (it.getLinkedItems && it.getLinkedItems().numItems > 0) { return "voice"; } } catch (e2) {}
        var d = Number(it.end.ticks) - Number(it.start.ticks);
        return d / TICKS < 6 ? "sfx" : "music";
    }
    try { if (it.isAdjustmentLayer()) { return "adjust"; } } catch (e3) {}
    try { if (it.isMGT()) { return "graphics"; } } catch (e4) {}
    if (/\/overlays?\/|overlay|light ?leak|grain|dust|flare|bokeh/.test(s)) { return "overlay"; }
    if (/\.(png|jpe?g|psd|ai|svg|gif|tiff?|webp|heic)$/.test(path) || /title|text|lower third|caption/.test(nm)) { return "graphics"; }
    return loc.index === 0 ? "aroll" : "broll";
}
ED.autoLabel = function (arg) {
    var map = parseJSON(arg) || {}, seq = seqOrThrow(), sel = selection(seq), useSel = sel.length > 0, count = {}, done = {}, n = 0;
    function one(it, loc) {
        var role = roleOf(it, loc), idx = map[role];
        if (idx === undefined || idx === null || idx < 0) { return; }
        var pi = it.projectItem;
        if (!pi) { return; }
        var key = pi.nodeId + role;
        if (!done[key]) { try { pi.setColorLabel(Number(idx)); } catch (e) {} done[key] = 1; }
        count[role] = (count[role] || 0) + 1; n++;
    }
    /* a source used as picture keeps its picture colour (its camera audio doesn't repaint it) */
    var g, c, onPicture = {};
    for (g = 0; g < seq.videoTracks.numTracks; g++) { for (c = 0; c < seq.videoTracks[g].clips.numItems; c++) { var pv = seq.videoTracks[g].clips[c].projectItem; if (pv) { onPicture[pv.nodeId] = 1; } } }
    function oneA(it, loc) { if (loc.type === "a" && it.projectItem && onPicture[it.projectItem.nodeId]) { return; } one(it, loc); }
    if (useSel) {
        for (var i = 0; i < sel.length; i++) { var l = locate(seq, sel[i]); if (l) { oneA(sel[i], l); } }
    } else {
        for (g = 0; g < seq.audioTracks.numTracks; g++) { for (c = 0; c < seq.audioTracks[g].clips.numItems; c++) { oneA(seq.audioTracks[g].clips[c], { type: "a", index: g }); } }
        for (g = 0; g < seq.videoTracks.numTracks; g++) { for (c = 0; c < seq.videoTracks[g].clips.numItems; c++) { one(seq.videoTracks[g].clips[c], { type: "v", index: g }); } }
    }
    var parts = [];
    for (var k in count) { if (count.hasOwnProperty(k)) { parts.push(count[k] + " " + k); } }
    return n ? "Labelled " + n + " clip(s): " + parts.join(", ") : "No clips to label";
};
/* one-click: label the selected clips as one role. arg "role|index" */
ED.labelAs = function (arg) {
    var p = String(arg).split("|"), seq = seqOrThrow(), sel = targets(seq), n = 0, seen = {};
    for (var i = 0; i < sel.length; i++) {
        var pi = sel[i].projectItem;
        if (!pi || seen[pi.nodeId]) { continue; }
        seen[pi.nodeId] = 1; pi.setColorLabel(Number(p[1])); n++;
    }
    return "Labelled " + n + " clip(s) as " + p[0] + whereNote(sel);
};

/* ---------- BEAT MARKERS ---------- */
/* the music clip: selected audio clip, else audio clip under the playhead (lowest track with music first) */
ED.beatTarget = function () {
    var seq = seqOrThrow(), sel = selection(seq), it = null, i;
    for (i = 0; i < sel.length && !it; i++) { var l = locate(seq, sel[i]); if (l && l.type === "a") { it = sel[i]; } }
    if (!it) { for (i = 0; i < sel.length && !it; i++) { it = sel[i]; } }
    if (!it) {
        var t = playheadTicks(seq);
        for (i = seq.audioTracks.numTracks - 1; i >= 0 && !it; i--) { it = clipAt(seq.audioTracks[i], t); }
    }
    if (!it) { throw new Error("Select the music clip, or put the playhead over it."); }
    var path = "";
    try { path = it.projectItem.getMediaPath(); } catch (e) {}
    if (!path) { throw new Error("That clip has no media file."); }
    return '{"path":' + ser(path) + ',"name":' + ser(it.name) + ',"in":' + it.inPoint.seconds + ',"out":' + it.outPoint.seconds +
        ',"start":' + it.start.seconds + ',"end":' + it.end.seconds + ',"speed":' + (function () { try { return it.getSpeed(); } catch (e) { return 1; } })() + '}';
};
function isBeatMarker(m) { return String(m.name).indexOf("♪") === 0; }
/* arg JSON {marks:[[seqSeconds,"bar"|"beat"|"hit"]], colors:{bar:4,beat:7,hit:1}, from, to} */
ED.addBeatMarkers = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), ms = seq.markers, NAMES = { bar: "♪ Bar", beat: "♪ Beat", hit: "♪ Hit" };
    /* replace earlier beat markers in the same range */
    var m = ms.getFirstMarker(), kill = [];
    while (m) { if (isBeatMarker(m) && m.start.seconds >= o.from - 0.001 && m.start.seconds <= o.to + 0.001) { kill.push(m); } m = ms.getNextMarker(m); }
    for (var k = 0; k < kill.length; k++) { ms.deleteMarker(kill[k]); }
    var c = { bar: 0, beat: 0, hit: 0 };
    for (var i = 0; i < o.marks.length; i++) {
        var mk = ms.createMarker(o.marks[i][0]), kind = o.marks[i][1];
        mk.name = NAMES[kind] || "♪";
        try { mk.setColorByIndex(Number(o.colors[kind])); } catch (e) {}
        c[kind] = (c[kind] || 0) + 1;
    }
    return "Beat markers: " + (c.bar ? c.bar + " bars " : "") + (c.beat ? c.beat + " beats " : "") + (c.hit ? c.hit + " hits" : "");
};
ED.clearBeats = function () {
    var seq = seqOrThrow(), ms = seq.markers, m = ms.getFirstMarker(), kill = [];
    while (m) { if (isBeatMarker(m)) { kill.push(m); } m = ms.getNextMarker(m); }
    for (var i = 0; i < kill.length; i++) { ms.deleteMarker(kill[i]); }
    return "Removed " + kill.length + " beat marker(s)";
};

/* ---------- SPEED RAMP ----------
   Premiere doesn't let panels write Time Remapping keyframes, so the ramp is built
   like most ramp tools do it: slice the clip along the curve and give every slice its
   own speed (with ripple, so nothing overlaps). Linked audio gets the same slices and
   speeds so it stays in sync (or is muted inside the ramp). */

/* arg JSON: { speeds:[...] (one per slice, 1 = 100%), range: "clip" | "playhead" | "inout",
               window: seconds, interp: 0|1|2, audio: "with" | "mute" }
   QE setSpeed(speed, duration) sets both exactly, so each slice gets its new length
   directly; the slices are then laid out tight and everything after is rippled. */
ED.speedRamp = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), q = qeSeq(), sel = selection(seq), frame = TICKS / fps(seq), rate = fps(seq);
    var phStart = playheadTicks(seq), it = null, loc = null, i, k;
    for (i = 0; i < sel.length && !it; i++) { var l0 = locate(seq, sel[i]); if (l0 && l0.type === "v") { it = sel[i]; loc = l0; } }
    if (!it) { var ph0 = clipsAtPlayhead(seq); for (i = 0; i < ph0.length && !it; i++) { if (ph0[i]._loc.type === "v") { it = ph0[i]; loc = ph0[i]._loc; } } }
    if (!it) { throw new Error("Select a video clip, or put the playhead over one."); }
    var s = Number(it.start.ticks), e = Number(it.end.ticks), a = s, b = e, p0 = Number(it.getSpeed()) || 1;
    if (o.range === "playhead") {
        var w = Math.max(0.2, Number(o.window) || 1) * TICKS;
        a = Math.max(s, phStart - w / 2); b = Math.min(e, phStart + w / 2);
        if (b - a < w * 0.99) { if (a === s) { b = Math.min(e, s + w); } else { a = Math.max(s, e - w); } }
    } else if (o.range === "inout") {
        var ip = Number(seq.getInPoint()) * TICKS, op = Number(seq.getOutPoint()) * TICKS;
        a = Math.max(s, ip); b = Math.min(e, op);
        if (!(b > a) || (ip <= 0 && op >= Number(seq.end) - frame)) { throw new Error("Set In and Out points over the clip first."); }
    }
    function snapF(t) { return Math.round(t / frame) * frame; }
    a = snapF(a); b = snapF(b);
    var speeds = o.speeds || [], nMax = Math.floor((b - a) / (2 * frame)), n = Math.min(speeds.length, nMax);
    if (n < 2) { throw new Error("The ramp range is too short — use a longer clip or window."); }
    if (n < speeds.length) { var rs = []; for (i = 0; i < n; i++) { rs.push(speeds[Math.floor((i + 0.5) * speeds.length / n)]); } speeds = rs; }
    /* slices: frame-aligned, new length = media length / speed */
    var sl = [], total = 0, gPos = 0;
    for (i = 0; i < n; i++) {
        var t0 = snapF(a + (b - a) * i / n), t1 = i === n - 1 ? b : snapF(a + (b - a) * (i + 1) / n);
        var sp = Math.max(0.05, Math.min(10, Number(speeds[i]) || 1)), lenF = Math.round((t1 - t0) / frame);
        var newF = Math.max(1, Math.round(lenF * p0 / sp));
        sl.push({ t: t0, len: t1 - t0, sp: sp, newF: newF, nl: newF * frame });
        total += newF * frame;
        if (newF * frame > t1 - t0) { gPos += newF * frame - (t1 - t0); }
    }
    var G = total - (b - a);
    /* tracks: the video + its audio partner(s) */
    var tracks = [loc], pid = it.projectItem ? it.projectItem.nodeId : "";
    for (i = 0; i < seq.audioTracks.numTracks; i++) {
        var at = seq.audioTracks[i];
        if (isLocked(at)) { continue; }
        var ac = clipAt(at, s + frame / 2);
        if (ac && ac.projectItem && ac.projectItem.nodeId === pid && Math.abs(Number(ac.start.ticks) - s) < frame) { tracks.push({ type: "a", index: i }); }
    }
    function domTrack(l) { return l.type === "v" ? seq.videoTracks[l.index] : seq.audioTracks[l.index]; }
    function qeTrack(l) {
        var qq = qeSeq(), t = l.type === "v" ? qq.getVideoTrackAt(l.index) : qq.getAudioTrackAt(l.index);
        if (!t || typeof t.razor !== "function") { throw new Error("Premiere is still switching sequences — click the timeline once and try again."); }
        return t;
    }
    var LOG = [];
    function fr(t) { return Math.round(t / frame * 10) / 10; }
    function dumpT(l, label) { if (!o.debug) { return; } var tr = domTrack(l), x = []; for (var z = 0; z < tr.clips.numItems; z++) { x.push(fr(Number(tr.clips[z].start.ticks)) + "-" + fr(Number(tr.clips[z].end.ticks)) + "@" + Math.round(tr.clips[z].getSpeed() * 100)); } LOG.push(label + ": " + x.join(" ")); }
    var follow = o.audio === "with";
    /* snapshot every track: Premiere's own ripple is unreliable, so the layout is fixed up afterwards */
    function starts(tr) { var r = []; for (var z = 0; z < tr.clips.numItems; z++) { r.push(Number(tr.clips[z].start.ticks)); } return r; }
    var snapV = [], snapA = [];
    for (i = 0; i < seq.videoTracks.numTracks; i++) { snapV.push(starts(seq.videoTracks[i])); }
    for (i = 0; i < seq.audioTracks.numTracks; i++) { snapA.push(starts(seq.audioTracks[i])); }
    for (k = 0; k < tracks.length; k++) {
        var T = tracks[k], sliced = T.type === "v" || follow;
        /* 1. cut: every slice edge (picture, and audio that follows) or just the ramp edges (muted audio) */
        var cuts = [];
        if (a > s) { cuts.push(a); }
        if (sliced) { for (i = 1; i < n; i++) { cuts.push(sl[i].t); } }
        if (b < e) { cuts.push(b); }
        for (i = 0; i < cuts.length; i++) { var tc = tcAt(seq, cuts[i]); qeTrack(T).razor(tc); }
        dumpT(T, "cut");
        /* 2. re-time, last slice first: setSpeed(speed, newDuration) ripples the rest of the track */
        if (sliced) {
            for (i = n - 1; i >= 0; i--) {
                var piece = clipAt(domTrack(T), sl[i].t + frame / 2), qc = piece && qeClipFor(qeSeq(), T, piece);
                if (!qc) { continue; }
                qc.setSpeed(sl[i].sp, framesToTC(sl[i].newF, rate), false, false, true);
                var chk = clipAt(domTrack(T), sl[i].t + frame / 2);
                if (chk && Math.abs(Number(chk.end.ticks) - Number(chk.start.ticks) - sl[i].nl) > frame / 2) { var qc2 = qeClipFor(qeSeq(), T, chk); if (qc2) { qc2.setSpeed(sl[i].sp, framesToTC(sl[i].newF, rate), false, false, true); } }
                if (T.type === "v" && Number(o.interp) > 0) { try { qeClipFor(qeSeq(), T, clipAt(domTrack(T), sl[i].t + frame / 2)).setTimeInterpolationType(Number(o.interp)); } catch (e2) {} }
            }
        } else {
            /* muted audio: one piece the length of the whole ramp, so later audio stays in sync */
            var mid = clipAt(domTrack(T), a + frame / 2), qm = mid && qeClipFor(qeSeq(), T, mid);
            if (qm) {
                var midF = Math.round(total / frame), mSp = Math.max(0.05, Math.min(10, p0 * Math.round((b - a) / frame) / midF));
                qm.setSpeed(mSp, framesToTC(midF, rate), false, false, true);
                var m2 = clipAt(domTrack(T), a + frame / 2);
                if (m2 && Math.abs(Number(m2.end.ticks) - Number(m2.start.ticks) - midF * frame) > frame / 2) { var qm2 = qeClipFor(qeSeq(), T, m2); if (qm2) { qm2.setSpeed(mSp, framesToTC(midF, rate), false, false, true); } m2 = clipAt(domTrack(T), a + frame / 2); }
                if (m2) { m2.disabled = true; }
            }
        }
        dumpT(T, "done");
    }
    /* fix-up: put each piece exactly where it belongs (park movers past the end, then place left to right) */
    var park = Number(seq.end) + Math.abs(G) + 20 * TICKS, moved = 0;
    function place(tr, from, targets) {
        var mv = [], z;
        for (z = 0; z < targets.length; z++) { var c = tr.clips[from + z]; if (c && Math.abs(Number(c.start.ticks) - targets[z]) > frame / 2) { mv.push(z); } }
        for (z = mv.length - 1; z >= 0; z--) { tr.clips[from + mv[z]].move(tm(park)); }
        for (z = 0; z < mv.length; z++) { var c2 = tr.clips[from + mv[z]]; c2.move(tm(targets[mv[z]] - Number(c2.start.ticks))); moved++; }
    }
    function isDone(l) { for (var z = 0; z < tracks.length; z++) { if (tracks[z].type === l.type && tracks[z].index === l.index) { return tracks[z]; } } return null; }
    function fixTrack(l, orig) {
        var tr = domTrack(l), T2 = isDone(l), z;
        if (!T2) { if (tr.clips.numItems === orig.length) { place(tr, 0, orig); } return; }
        var pieces = (T2.type === "v" || follow) ? n : 1, tg = [], pos = a, i0 = -1;
        for (z = 0; z < tr.clips.numItems; z++) { if (Number(tr.clips[z].start.ticks) >= a - frame / 2) { i0 = z; break; } }
        if (i0 < 0) { return; }
        for (z = 0; z < pieces; z++) { tg.push(pos); pos += pieces === 1 ? total : sl[z].nl; }
        if (b < e) { tg.push(b + G); }
        for (z = 0; z < orig.length; z++) { if (orig[z] >= e - frame / 2) { tg.push(orig[z] + G); } }
        if (tr.clips.numItems - i0 !== tg.length) { LOG.push("skip fix " + l.type + l.index); return; }
        place(tr, i0, tg);
    }
    for (i = 0; i < seq.videoTracks.numTracks; i++) { fixTrack({ type: "v", index: i }, snapV[i]); }
    for (i = 0; i < seq.audioTracks.numTracks; i++) { fixTrack({ type: "a", index: i }, snapA[i]); }
    seq.setPlayerPosition(String(Math.min(phStart, Number(seq.end))));
    if (o.debug) { dumpT(loc, "final"); LOG.push("moved " + moved); return LOG.join("\n"); }
    var lo = 1e9, hi = 0;
    for (i = 0; i < n; i++) { lo = Math.min(lo, sl[i].sp); hi = Math.max(hi, sl[i].sp); }
    return "Speed ramp on " + it.name + ": " + n + " steps · " + Math.round(lo * 100) + "% → " + Math.round(hi * 100) + "% · " +
        (G >= 0 ? "+" : "") + (Math.round(G / TICKS * 100) / 100) + "s" + (tracks.length > 1 ? (o.audio === "with" ? " · audio follows" : " · ramp audio removed") : "");
};

/* ---------- CAPTIONS ---------- */
function capBin() {
    var root = app.project.rootItem, i;
    for (i = 0; i < root.children.numItems; i++) { if (root.children[i].type === ProjectItemType.BIN && root.children[i].name === "Edit Deck Captions") { return root.children[i]; } }
    return root.createBin("Edit Deck Captions");
}
/* sequence facts + the audio pieces to transcribe (timeline order) */
ED.capInfo = function (arg) {
    var o = parseJSON(arg || "{}"), seq = seqOrThrow(), st = seq.getSettings(), rate = fps(seq), i, k;
    var a = 0, b = Number(seq.end) / TICKS, sel = selection(seq);
    if (o.scope === "inout") {
        var ip = Number(seq.getInPoint()), op = Number(seq.getOutPoint());
        if (!(op > ip) || (ip <= 0 && op >= b - 0.05)) { throw new Error("Set In and Out points first."); }
        a = ip; b = op;
    } else if (o.scope === "sel") {
        if (!sel.length) { throw new Error("Select the clips to caption."); }
        a = 1e9; b = 0;
        for (i = 0; i < sel.length; i++) { a = Math.min(a, sel[i].start.seconds); b = Math.max(b, sel[i].end.seconds); }
    }
    /* pick voice tracks: explicit, or the unmuted audio track with the most coverage in range */
    var tracks = [], cover = [];
    for (i = 0; i < seq.audioTracks.numTracks; i++) {
        var tr = seq.audioTracks[i], c = 0, muted = false;
        try { muted = tr.isMuted(); } catch (e) {}
        for (k = 0; k < tr.clips.numItems; k++) { var it = tr.clips[k]; c += Math.max(0, Math.min(b, it.end.seconds) - Math.max(a, it.start.seconds)); }
        cover.push({ i: i, c: muted ? 0 : c, n: tr.clips.numItems });
    }
    if (o.track === "all") { for (i = 0; i < cover.length; i++) { if (cover[i].c > 0) { tracks.push(i); } } }
    else if (o.track && o.track !== "auto") { tracks.push(Number(o.track)); }
    else { cover.sort(function (x, y) { return y.c - x.c; }); if (cover.length && cover[0].c > 0) { tracks.push(cover[0].i); } }
    if (!tracks.length) { throw new Error("No audio in that range."); }
    var segs = [];
    for (i = 0; i < tracks.length; i++) {
        var T = seq.audioTracks[tracks[i]];
        for (k = 0; k < T.clips.numItems; k++) {
            var c2 = T.clips[k], s0 = c2.start.seconds, e0 = c2.end.seconds;
            if (e0 <= a || s0 >= b) { continue; }
            if (o.scope === "sel") { var hit = false; for (var z = 0; z < sel.length; z++) { if (sel[z].start.seconds < e0 && sel[z].end.seconds > s0) { hit = true; } } if (!hit) { continue; } }
            var path = ""; try { path = c2.projectItem.getMediaPath(); } catch (e1) {}
            if (!path || c2.disabled) { continue; }
            var sp = 1; try { sp = c2.getSpeed(); } catch (e2) {}
            var cs = Math.max(a, s0), ce = Math.min(b, e0);
            segs.push('{"path":' + ser(path) + ',"in":' + (c2.inPoint.seconds + (cs - s0) * sp) + ',"dur":' + (ce - cs) + ',"start":' + cs + ',"speed":' + sp + '}');
        }
    }
    var names = [];
    for (i = 0; i < seq.audioTracks.numTracks; i++) { names.push(ser("A" + (i + 1))); }
    return '{"W":' + st.videoFrameWidth + ',"H":' + st.videoFrameHeight + ',"fps":' + rate + ',"a":' + a + ',"b":' + b + ',"seq":' + ser(seq.name) + ',"seqID":' + ser(seq.sequenceID) +
        ',"project":' + ser(app.project.path) + ',"tracks":[' + tracks.join(",") + '],"audioTracks":[' + names.join(",") + '],"segs":[' + segs.join(",") + ']}';
};
/* import the rendered caption overlay and lay it on a fresh top track (or swap the media of the selected one) */
ED.capPlace = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), i;
    var ids = {}, bin = capBin();
    if (o.replaceNode) {
        var target = null;
        (function walk(b) { for (var q = 0; q < b.children.numItems && !target; q++) { var c = b.children[q]; if (c.type === ProjectItemType.BIN) { walk(c); } else if (c.nodeId === o.replaceNode) { target = c; } } })(app.project.rootItem);
        if (target) {
            target.changeMediaPath(o.path, true);
            /* re-position every use of it in this sequence */
            for (i = 0; i < seq.videoTracks.numTracks; i++) {
                var tr0 = seq.videoTracks[i];
                for (var k0 = 0; k0 < tr0.clips.numItems; k0++) { var c0 = tr0.clips[k0]; if (c0.projectItem && c0.projectItem.nodeId === o.replaceNode) { capMotion(c0, o); } }
            }
            return "Captions updated";
        }
    }
    for (i = 0; i < bin.children.numItems; i++) { ids[bin.children[i].nodeId] = 1; }
    app.project.importFiles([o.path], true, bin, false);
    var pi = null;
    for (i = 0; i < bin.children.numItems; i++) { if (!ids[bin.children[i].nodeId]) { pi = bin.children[i]; } }
    if (!pi) { throw new Error("Premiere couldn't import the caption file."); }
    try { pi.setColorLabel(5); } catch (e0) {}
    /* new empty video track on top */
    var nv = seq.videoTracks.numTracks, top = nv - 1, empty = true;
    for (var k = 0; k < seq.videoTracks[top].clips.numItems; k++) { var it = seq.videoTracks[top].clips[k]; if (it.end.seconds > o.start && it.start.seconds < o.start + o.dur) { empty = false; } }
    if (!empty) { qeSeq().addTracks(1, nv, 0, 1, seq.audioTracks.numTracks, 0, 0); seq = app.project.activeSequence; top = seq.videoTracks.numTracks - 1; }
    var vt = seq.videoTracks[top];
    vt.overwriteClip(pi, tm(o.start * TICKS));
    var placed = clipAt(vt, o.start * TICKS + TICKS / 1000);
    if (placed) { capMotion(placed, o); try { placed.name = o.name || pi.name; } catch (e1) {} }
    return "Captions added on V" + (top + 1) + " · " + (o.count || 0) + " captions";
};
function capMotion(clip, o) {
    for (var c = 0; c < clip.components.numItems; c++) {
        var co = clip.components[c];
        if (co.displayName !== "Motion") { continue; }
        for (var j = 0; j < co.properties.numItems; j++) {
            var p = co.properties[j];
            if (p.displayName === "Position") { p.setValue([0.5, (o.bandY + o.bandH / 2) / o.H], true); }
            if (p.displayName === "Scale") { p.setValue(100 / (o.q || 1), true); }
        }
    }
}
/* media path + node of the selected caption clip, for re-editing */
ED.capSelected = function () {
    var seq = seqOrThrow(), sel = selection(seq);
    for (var i = 0; i < sel.length; i++) { var p = ""; try { p = sel[i].projectItem.getMediaPath(); } catch (e) {} if (p) { return '{"path":' + ser(p) + ',"node":' + ser(sel[i].projectItem.nodeId) + '}'; } }
    throw new Error("Select the caption clip on the timeline first.");
};
/* ---------- TEXT (styled overlays from the Text tab) ---------- */
function textBin() {
    var root = app.project.rootItem, i;
    for (i = 0; i < root.children.numItems; i++) { if (root.children[i].type === ProjectItemType.BIN && root.children[i].name === "Edit Deck Text") { return root.children[i]; } }
    return root.createBin("Edit Deck Text");
}
ED.textInfo = function () {
    var seq = seqOrThrow(), st = seq.getSettings();
    return '{"W":' + st.videoFrameWidth + ',"H":' + st.videoFrameHeight + ',"fps":' + fps(seq) + ',"t":' + seq.getPlayerPosition().seconds + '}';
};
/* arg: {path, dur, name, replaceNode?} — new clip at the playhead on the first free track above
   what's there (a new top track if none is free), or swap the picture of the text being edited */
/* one-click adjustment layer: reuse one from the project, else import Edit Deck's template.
   arg = template .prproj path. Spans the selected clips, else In→Out, else 5 s from the playhead,
   on the first free track above, scaled to cover the frame. */
function findAdj(b) {
    for (var i = 0; i < b.children.numItems; i++) {
        var c = b.children[i];
        if (c.type === ProjectItemType.BIN) { var r = findAdj(c); if (r) { return r; } }
        else { try { if (c.isAdjustmentLayer()) { return c; } } catch (e) {} }
    }
    return null;
}
ED.adjAdd = function (arg) {
    var seq = seqOrThrow(), adj = findAdj(app.project.rootItem), i;
    if (!adj) {
        var t = new File(arg);
        if (!t.exists) { throw new Error("Adjustment layer template is missing — reinstall Edit Deck."); }
        /* the template holds a sequence with the layer in it; importing that sequence brings the layer along */
        var before = {};
        for (i = 0; i < app.project.sequences.numSequences; i++) { before[app.project.sequences[i].sequenceID] = 1; }
        app.project.importSequences(t.fsName, ["94c3d60c-1d3a-479e-af5a-747068a07a9a"]);
        for (i = app.project.sequences.numSequences - 1; i >= 0; i--) {
            var q = app.project.sequences[i];
            if (!before[q.sequenceID] && q.name === "Edit Deck Adjustment") { try { app.project.deleteSequence(q); } catch (ed) {} }
        }
        try { app.project.openSequence(seq.sequenceID); } catch (eo) {}
        seq = app.project.activeSequence;
        adj = findAdj(app.project.rootItem);
        if (!adj) { throw new Error("Premiere couldn't import the adjustment layer."); }
    }
    var s = -1, e = -1, sel = selection(seq);
    for (i = 0; i < sel.length; i++) {
        var a = Number(sel[i].start.ticks), b = Number(sel[i].end.ticks);
        s = s < 0 ? a : Math.min(s, a); e = Math.max(e, b);
    }
    if (s < 0) {
        var io = null;
        try { var ip = Number(seq.getInPointAsTime().ticks), op = Number(seq.getOutPointAsTime().ticks); if (op > ip && ip > 0) { io = [ip, op]; } } catch (e0) {}
        if (io) { s = io[0]; e = io[1]; } else { s = playheadTicks(seq); e = s + 5 * TICKS; }
    }
    var v = pickTrack(seq, "v", s, e);
    if (v < 0) {
        qeSeq().addTracks(1, seq.videoTracks.numTracks, 0, 1, seq.audioTracks.numTracks, 0, 0);
        seq = app.project.activeSequence; v = seq.videoTracks.numTracks - 1;
    }
    var vt = seq.videoTracks[v];
    vt.overwriteClip(adj, tm(s));
    var placed = clipAt(vt, s + TICKS / 1000);
    if (placed) {
        placed.end = tm(e);
        /* cover the frame whatever size the layer was made at */
        var w = 0, h = 0, md = "";
        try { md = adj.getProjectMetadata(); var m = /VideoInfo[^>]*>\s*(\d+)\s*x\s*(\d+)/.exec(md); if (m) { w = +m[1]; h = +m[2]; } } catch (e1) {}
        var st = seq.getSettings(), sc = (w && h) ? Math.ceil(Math.max(st.videoFrameWidth / w, st.videoFrameHeight / h) * 100) : 100;
        for (var k = 0; k < placed.components.numItems; k++) {
            var co = placed.components[k];
            if (co.displayName !== "Motion") { continue; }
            for (var j = 0; j < co.properties.numItems; j++) { if (co.properties[j].displayName === "Scale") { co.properties[j].setValue(Math.max(100, sc), true); } }
        }
    }
    return "Adjustment layer on V" + (v + 1) + " · " + (Math.round((e - s) / TICKS * 10) / 10) + "s — add effects to it in Effect Controls";
};

/* arg "W|H|fps" (fps "keep" leaves it) — sets the active sequence's frame size and rate */
ED.seqFormat = function (arg) {
    var p = String(arg).split("|"), seq = seqOrThrow(), st = seq.getSettings();
    st.videoFrameWidth = Number(p[0]); st.videoFrameHeight = Number(p[1]);
    if (p[2] && p[2] !== "keep") { var ft = new Time(); ft.ticks = frameTicks(p[2]); st.videoFrameRate = ft; }
    seq.setSettings(st);
    st = seq.getSettings();
    return seq.name + " → " + st.videoFrameWidth + "×" + st.videoFrameHeight + " @ " + (Math.round(TICKS / Number(st.videoFrameRate.ticks) * 1000) / 1000) + " fps";
};

/* Browser panel: import files / folders into a bin named after the folder they came from (folders keep their structure) */
ED.fbImport = function (arg) {
    var o = parseJSON(arg) || {}, paths = o.paths || [], files = [], dirs = [], i;
    for (i = 0; i < paths.length; i++) { if (new Folder(paths[i]).exists && !/\.prproj$/i.test(paths[i])) { dirs.push(paths[i]); } else { files.push(paths[i]); } }
    var bin = libBin(o.bin || "Browser"), n = 0;
    if (files.length) { app.project.importFiles(files, true, bin, false); n += files.length; }
    for (i = 0; i < dirs.length; i++) { app.project.importFiles([dirs[i]], true, bin, false); n++; }
    return "Imported " + n + " item(s) into the \"" + bin.name + "\" bin";
};

ED.textPlace = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), i, k;
    if (o.replaceNode) {
        var target = null;
        (function walk(b) { for (var q = 0; q < b.children.numItems && !target; q++) { var c = b.children[q]; if (c.type === ProjectItemType.BIN) { walk(c); } else if (c.nodeId === o.replaceNode) { target = c; } } })(app.project.rootItem);
        if (target) {
            target.changeMediaPath(o.path, true);
            try { target.name = o.name; } catch (e0) {}
            return "Text updated";
        }
    }
    var bin = textBin(), ids = {};
    for (i = 0; i < bin.children.numItems; i++) { ids[bin.children[i].nodeId] = 1; }
    app.project.importFiles([o.path], true, bin, false);
    var pi = null;
    for (i = 0; i < bin.children.numItems; i++) { if (!ids[bin.children[i].nodeId]) { pi = bin.children[i]; } }
    if (!pi) { throw new Error("Premiere couldn't import the text image."); }
    try { pi.setColorLabel(6); pi.name = o.name; } catch (e1) {}
    var s = playheadTicks(seq), e = s + o.dur * TICKS, v = pickTrack(seq, "v", s, e);
    if (v < 0) {
        qeSeq().addTracks(1, seq.videoTracks.numTracks, 0, 1, seq.audioTracks.numTracks, 0, 0);
        seq = app.project.activeSequence; v = seq.videoTracks.numTracks - 1;
    }
    var vt = seq.videoTracks[v];
    vt.overwriteClip(pi, tm(s));
    var placed = clipAt(vt, s + TICKS / 1000);
    if (placed) {
        placed.end = tm(e);
        try { placed.name = o.name; } catch (e2) {}
        for (k = 0; k < placed.components.numItems; k++) {
            var co = placed.components[k];
            if (co.displayName !== "Motion") { continue; }
            for (var j = 0; j < co.properties.numItems; j++) {
                if (co.properties[j].displayName === "Scale") { co.properties[j].setValue(100, true); }
                if (co.properties[j].displayName === "Position") { co.properties[j].setValue([0.5, 0.5], true); }
            }
        }
    }
    return "Text added on V" + (v + 1) + " · " + (Math.round(o.dur * 10) / 10) + "s";
};

/* Premiere's own caption track from an SRT */
ED.capSRT = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), bin = capBin(), ids = {}, i;
    for (i = 0; i < bin.children.numItems; i++) { ids[bin.children[i].nodeId] = 1; }
    app.project.importFiles([o.path], true, bin, false);
    var pi = null;
    for (i = 0; i < bin.children.numItems; i++) { if (!ids[bin.children[i].nodeId]) { pi = bin.children[i]; } }
    if (!pi) { throw new Error("Premiere couldn't import the SRT."); }
    seq.createCaptionTrack(pi, 0, Sequence.CAPTION_FORMAT_SUBTITLE);
    return "Premiere caption track added (" + o.count + " captions)";
};

/* ---------- SPEED RAMP · real Time Remapping ----------
   Panels can't key Time Remapping on a timeline clip, but Premiere imports it from XML.
   So the ramped part becomes a nest that holds the clip with a true Time Remapping
   speed graph (double-click the nest to tweak the graph). Nothing else is rebuilt. */
function xmlRate(rate) { var nt = Math.abs(rate - Math.round(rate)) > 0.01; return { tb: Math.round(rate), ntsc: nt ? "TRUE" : "FALSE" }; }
function xmlEsc(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;"); }
function fileURL(path) { return "file://localhost" + encodeURI(path).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
function rampBin() {
    var root = app.project.rootItem, i;
    for (i = 0; i < root.children.numItems; i++) { if (root.children[i].type === ProjectItemType.BIN && root.children[i].name === "Edit Deck Ramps") { return root.children[i]; } }
    return root.createBin("Edit Deck Ramps");
}
function sampleCurve(c, u) {
    if (!c || !c.length) { return 1; }
    var x = Math.max(0, Math.min(1, u)) * (c.length - 1), i = Math.min(c.length - 2, Math.floor(x)), f = x - i;
    if (c.length === 1) { return c[0]; }
    return Math.exp(Math.log(c[i]) * (1 - f) + Math.log(c[i + 1]) * f);
}
/* timeline-frame → source-frame keyframes on whole frames (Premiere stores them that way):
   fewest keyframes whose straight segments stay within ~0.6 frame of the ideal curve */
function remapKeys(curve, srcF, S0) {
    var N = 800, t = 0, T = [0], i;
    for (i = 1; i <= N; i++) { t += (srcF / N) / Math.max(0.05, Math.min(20, sampleCurve(curve, (i - 0.5) / N))); T.push(t); }
    var newF = Math.max(2, Math.round(t)), k = newF / t, SF = Math.round(srcF);
    for (i = 0; i <= N; i++) { T[i] *= k; }
    var src = [];
    for (var f = 0; f <= newF; f++) {
        var lo = 0, hi = N;
        while (hi - lo > 1) { var m = (lo + hi) >> 1; if (T[m] <= f) { lo = m; } else { hi = m; } }
        var span = T[hi] - T[lo], g = span > 0 ? (f - T[lo]) / span : 0;
        src.push((lo + g) / N * SF);
    }
    src[newF] = SF;
    var keys = [[0, 0]], W = 0, V = 0, TOL = 0.6;
    while (W < newF) {
        var best = Math.min(newF, W + 1);
        for (var E = W + 1; E <= newF && E - W <= 240; E++) {
            var VE = E === newF ? SF : Math.round(src[E]), ok = true;
            for (var q = W + 1; q < E && ok; q++) { if (Math.abs(V + (VE - V) * (q - W) / (E - W) - src[q]) > TOL) { ok = false; } }
            if (!ok) { break; }
            best = E;
        }
        V = best === newF ? SF : Math.round(src[best]); W = best;
        keys.push([W, V]);
    }
    var S = Math.round(S0), out = [];
    if (S > 0) { out.push([0, 0]); }
    for (i = 0; i < keys.length; i++) { out.push([S + keys[i][0], S + keys[i][1]]); }
    return { keys: out, newF: newF, inF: S };
}
function rampXML(name, seq, pi, path, rate, mediaF, newF, keys, blend, inF) {
    var r = xmlRate(rate), st = seq.getSettings(), w = st.videoFrameWidth, h = st.videoFrameHeight, kx = [];
    for (var i = 0; i < keys.length; i++) { kx.push("<keyframe><when>" + keys[i][0] + "</when><value>" + keys[i][1] + "</value></keyframe>"); }
    var RT = "<rate><timebase>" + r.tb + "</timebase><ntsc>" + r.ntsc + "</ntsc></rate>";
    function prm(id, v, extra) { return "<parameter authoringApp=\"PremierePro\"><parameterid>" + id + "</parameterid><name>" + id + "</name>" + (extra || "") + "<value>" + v + "</value></parameter>"; }
    return '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE xmeml>\n<xmeml version="4"><sequence id="ramp"><name>' + xmlEsc(name) + "</name><duration>" + newF + "</duration>" + RT +
        "<media><video><format><samplecharacteristics>" + RT + "<width>" + w + "</width><height>" + h + "</height><pixelaspectratio>square</pixelaspectratio></samplecharacteristics></format><track>" +
        '<clipitem id="c1"><name>' + xmlEsc(pi.name) + "</name><duration>" + mediaF + "</duration>" + RT + "<start>0</start><end>" + newF + "</end><in>" + inF + "</in><out>" + (inF + newF) + "</out>" +
        '<file id="f1"><name>' + xmlEsc(pi.name) + "</name><pathurl>" + xmlEsc(fileURL(path)) + "</pathurl>" + RT + "<duration>" + mediaF + "</duration><media><video><samplecharacteristics><width>" + w + "</width><height>" + h + "</height></samplecharacteristics></video></media></file>" +
        "<filter><effect><name>Time Remap</name><effectid>timeremap</effectid><effectcategory>motion</effectcategory><effecttype>motion</effecttype><mediatype>video</mediatype>" +
        prm("variablespeed", 1, "<valuemin>0</valuemin><valuemax>1</valuemax>") + prm("speed", 100, "<valuemin>-100000</valuemin><valuemax>100000</valuemax>") + prm("reverse", "FALSE") + prm("frameblending", blend ? "TRUE" : "FALSE") +
        "<parameter authoringApp=\"PremierePro\"><parameterid>graphdict</parameterid><name>graphdict</name><valuemin>0</valuemin><valuemax>" + mediaF + "</valuemax><value>0</value>" + kx.join("") + "<interpolation><name>FCPCurve</name></interpolation></parameter>" +
        "</effect></filter></clipitem></track></video></media></sequence></xmeml>";
}
function copyLooks(from, to) {
    var n = 0;
    for (var c = 0; c < from.components.numItems && c < 2; c++) {
        var A = from.components[c], B = to.components[c];
        if (!B || A.displayName !== B.displayName) { continue; }
        for (var j = 0; j < A.properties.numItems && j < B.properties.numItems; j++) {
            try { var pa = A.properties[j]; if (pa.isTimeVarying()) { continue; } var v = pa.getValue(); if (v !== undefined && v !== null) { B.properties[j].setValue(v, true); n++; } } catch (e) {}
        }
    }
    return n;
}
ED.speedRampTR = function (arg) {
    var o = parseJSON(arg), seq = seqOrThrow(), rate = fps(seq), frame = TICKS / rate, parentID = seq.sequenceID;
    var phStart = playheadTicks(seq), sel = selection(seq), it = null, loc = null, i, k;
    for (i = 0; i < sel.length && !it; i++) { var l0 = locate(seq, sel[i]); if (l0 && l0.type === "v") { it = sel[i]; loc = l0; } }
    if (!it) { var ph0 = clipsAtPlayhead(seq); for (i = 0; i < ph0.length && !it; i++) { if (ph0[i]._loc.type === "v") { it = ph0[i]; loc = ph0[i]._loc; } } }
    if (!it) { throw new Error("Select a video clip, or put the playhead over one."); }
    var pi = it.projectItem;
    if (!pi || pi.type !== ProjectItemType.CLIP || !pi.getMediaPath()) { throw new Error("Speed ramp needs a normal video clip (not a nest, graphic or adjustment layer)."); }
    var s = Number(it.start.ticks), e = Number(it.end.ticks), a = s, b = e, p0 = Math.abs(Number(it.getSpeed())) || 1;
    if (it.isSpeedReversed && it.isSpeedReversed()) { throw new Error("Un-reverse the clip first."); }
    if (o.range === "playhead") {
        var w = Math.max(0.2, Number(o.window) || 1) * TICKS;
        a = Math.max(s, phStart - w / 2); b = Math.min(e, phStart + w / 2);
        if (b - a < w * 0.99) { if (a === s) { b = Math.min(e, s + w); } else { a = Math.max(s, e - w); } }
    } else if (o.range === "inout") {
        var ip = Number(seq.getInPoint()) * TICKS, op = Number(seq.getOutPoint()) * TICKS;
        a = Math.max(s, ip); b = Math.min(e, op);
        if (!(b > a) || (ip <= 0 && op >= Number(seq.end) - frame)) { throw new Error("Set In and Out points over the clip first."); }
    }
    a = Math.round(a / frame) * frame; b = Math.round(b / frame) * frame;
    var lenF = Math.round((b - a) / frame);
    if (lenF < 4) { throw new Error("The ramp range is too short."); }
    var vt = seq.videoTracks[loc.index];
    if (isLocked(vt)) { throw new Error("That track is locked."); }
    /* audio partners of this clip */
    var partners = [], pid = pi.nodeId;
    for (i = 0; i < seq.audioTracks.numTracks; i++) {
        var at = seq.audioTracks[i]; if (isLocked(at)) { continue; }
        var ac = clipAt(at, s + frame / 2);
        if (ac && ac.projectItem && ac.projectItem.nodeId === pid && Math.abs(Number(ac.start.ticks) - s) < frame) { partners.push(i); }
    }
    /* 1. isolate the range: razor video (+ partner audio) at a and b */
    function qeT(kind, idx) { /* Premiere can lag right after a sequence switch: retry briefly */
        for (var tries = 0; tries < 8; tries++) {
            try { var q = qeSeq(), tr = kind === "v" ? q.getVideoTrackAt(idx) : q.getAudioTrackAt(idx); if (tr && typeof tr.razor === "function") { return tr; } } catch (eq) {}
            try { app.project.openSequence(parentID); } catch (eo) {}
            $.sleep(60);
        }
        throw new Error("Premiere is still switching sequences — click the timeline once and try again.");
    }
    function cutAt(t) {
        if (t <= s + frame / 2 || t >= e - frame / 2) { return; }
        var tc = tcAt(seq, t);
        qeT("v", loc.index).razor(tc);
        for (var z = 0; z < partners.length; z++) { qeT("a", partners[z]).razor(tc); }
    }
    cutAt(a); cutAt(b);
    var piece = clipAt(vt, a + frame / 2);
    if (!piece) { throw new Error("Couldn't isolate the ramp range."); }
    /* 2. build the Time Remapping curve */
    var mediaRate = rate;
    try { var fi = pi.getFootageInterpretation(); if (fi && fi.frameRate > 0) { mediaRate = fi.frameRate; } } catch (e0) {}
    var mediaSec = 0;
    try { mediaSec = Number(pi.getOutPoint(1).seconds) - Number(pi.getInPoint(1).seconds); } catch (e1) {}
    if (!(mediaSec > 0)) { mediaSec = (Number(piece.outPoint.seconds) + 60); }
    var mediaF = Math.ceil(mediaSec * rate) + 1;
    var S0 = Number(piece.inPoint.seconds) * rate, srcF = lenF * p0;
    var curve = o.curve && o.curve.length ? o.curve : [1];
    var R = remapKeys(curve, srcF, S0), newF = R.newF;
    /* 3. import the ramp nest */
    var stamp = (new Date()).getTime(), nm = "Ramp · " + pi.name.replace(/\.[^.]+$/, "") + " · " + (o.name || "curve");
    var xf = new File(Folder.temp.fsName + "/editdeck_ramp_" + stamp + ".xml");
    xf.encoding = "UTF-8"; xf.open("w"); xf.write(rampXML(nm, seq, pi, pi.getMediaPath(), rate, mediaF, newF, R.keys, Number(o.interp) === 1, R.inF)); xf.close();
    var ids = {}, bin = rampBin();
    for (i = 0; i < app.project.sequences.numSequences; i++) { ids[app.project.sequences[i].sequenceID] = 1; }
    app.project.importFiles([xf.fsName], true, bin, false);
    try { xf.remove(); } catch (e2) {}
    var nest = null;
    for (i = 0; i < app.project.sequences.numSequences; i++) { if (!ids[app.project.sequences[i].sequenceID]) { nest = app.project.sequences[i]; } }
    if (!nest) { throw new Error("Premiere didn't accept the ramp. Nothing was changed except the cuts — press Cmd+Z."); }
    var inner = nest.videoTracks[0].clips.numItems ? nest.videoTracks[0].clips[0] : null;
    if (inner) { copyLooks(piece, inner); }
    if (inner && Number(o.interp) === 2) { try { app.project.openSequence(nest.sequenceID); var qi = qeSeq().getVideoTrackAt(0).getItemAt(0); if (qi) { qi.setTimeInterpolationType(2); } } catch (e3) {} }
    app.project.openSequence(parentID);
    seq = app.project.activeSequence; vt = seq.videoTracks[loc.index];
    /* 4. swap the piece for the nest, rippling everything after it */
    var delta = newF * frame - (b - a), keepAudio = o.audio === "keep";
    piece = clipAt(vt, a + frame / 2);
    if (piece) { piece.remove(false, false); }
    if (!keepAudio) {
        for (i = 0; i < partners.length; i++) { var ap = clipAt(seq.audioTracks[partners[i]], a + frame / 2); if (ap && Math.abs(Number(ap.start.ticks) - a) < frame) { ap.remove(false, false); } }
    }
    function shiftAll(list) {
        for (var t = 0; t < list.numTracks; t++) {
            var tr = list[t]; if (isLocked(tr)) { continue; }
            var mv = [];
            for (var z = 0; z < tr.clips.numItems; z++) { if (Number(tr.clips[z].start.ticks) >= b - frame / 2) { mv.push(z); } }
            if (delta > 0) { for (z = mv.length - 1; z >= 0; z--) { tr.clips[mv[z]].move(tm(delta)); } }
            else { for (z = 0; z < mv.length; z++) { tr.clips[mv[z]].move(tm(delta)); } }
        }
    }
    if (keepAudio && delta < 0) {
        for (i = 0; i < partners.length; i++) { /* trim kept audio to the new length */
            var ka = clipAt(seq.audioTracks[partners[i]], a + frame / 2);
            if (ka) { var ktc = tcAt(seq, a + newF * frame); qeT("a", partners[i]).razor(ktc); var rest = clipAt(seq.audioTracks[partners[i]], a + newF * frame + frame / 2); if (rest && Math.abs(Number(rest.start.ticks) - (a + newF * frame)) < frame && Number(rest.end.ticks) <= b + frame) { rest.remove(false, false); } }
        }
    }
    if (Math.abs(delta) > frame / 2) { shiftAll(seq.videoTracks); shiftAll(seq.audioTracks); }
    /* the nest has no sound: lock audio while placing it so its empty audio half can't overwrite anything */
    var relock = [];
    for (i = 0; i < seq.audioTracks.numTracks; i++) { if (!isLocked(seq.audioTracks[i])) { try { seq.audioTracks[i].setLocked(1); relock.push(i); } catch (el) {} } }
    try { vt.overwriteClip(nest.projectItem, tm(a)); }
    finally { for (i = 0; i < relock.length; i++) { try { seq.audioTracks[relock[i]].setLocked(0); } catch (eu) {} } }
    for (i = 0; i < seq.audioTracks.numTracks; i++) { /* in case Premiere placed it anyway */
        var na = clipAt(seq.audioTracks[i], a + frame / 2);
        if (na && na.projectItem && na.projectItem.nodeId === nest.projectItem.nodeId) { na.remove(false, false); }
    }
    var placed = clipAt(vt, a + frame / 2);
    if (placed) { try { placed.name = nm; } catch (e4) {} }
    seq.setPlayerPosition(String(a));
    var lo = 1e9, hi = 0;
    for (i = 0; i < curve.length; i++) { lo = Math.min(lo, curve[i]); hi = Math.max(hi, curve[i]); }
    return "Time Remap ramp on " + pi.name + ": " + (R.keys.length - (R.inF > 0 ? 1 : 0)) + " speed keyframes · " + Math.round(lo * 100) + "% → " + Math.round(hi * 100) + "% · " +
        (delta >= 0 ? "+" : "") + (Math.round(delta / TICKS * 100) / 100) + "s · double-click the nest to edit the graph";
};

/* open the nest under the playhead / selected, to tweak its speed graph */
ED.openRamp = function () {
    var seq = seqOrThrow(), sel = selection(seq), it = sel.length ? sel[0] : null;
    if (!it) { var ph = clipsAtPlayhead(seq); for (var i = 0; i < ph.length && !it; i++) { if (ph[i]._loc.type === "v") { it = ph[i]; } } }
    if (!it || !it.projectItem) { throw new Error("Select a ramp nest first."); }
    for (var k = 0; k < app.project.sequences.numSequences; k++) {
        var q = app.project.sequences[k];
        if (q.projectItem && q.projectItem.nodeId === it.projectItem.nodeId) { app.project.openSequence(q.sequenceID); return "Opened " + q.name + " — right-click the clip › Show Clip Keyframes › Time Remapping › Speed"; }
    }
    throw new Error("That clip isn't a ramp nest.");
};

/* undo-friendly cleanup: put every slice of a ramped clip back to one speed (no re-join) */
ED.rampReset = function (arg) {
    var sp = Number(arg) || 1, seq = seqOrThrow(), jobs = retimeJobs(seq), n = 0;
    jobs.sort(function (x, y) { return y.t - x.t; });
    var snap = layoutSnap(seq);
    for (var i = 0; i < jobs.length; i++) { if (retime(seq, jobs[i].loc, jobs[i].t, sp)) { n++; } }
    rippleFix(seq, snap);
    return "Set " + n + " slice(s) to " + Math.round(sp * 100) + "%";
};

/* ---------- DECK PROJECTS (one folder = one project) ---------- */

/* previews, auto-saves and captures go into <Mac cache folder>/<kind>/<project name>, so the SSD keeps only the
   project and its media and the whole Cache folder can be deleted any time */
function deckScratch(root, name) {
    var n = 0;
    var map = [["FirstVideoPreviewFolder", "Previews"], ["FirstAudioPreviewFolder", "Previews"], ["FirstAutoSaveFolder", "Auto-Save"],
        ["FirstVideoCaptureFolder", "Captured"], ["FirstAudioCaptureFolder", "Captured"], ["FirstCapsuleMediaFolder", "Motion Graphics"]];
    if (!root || typeof ScratchDiskType === "undefined") { return 0; }
    for (var i = 0; i < map.length; i++) {
        var f = new Folder(root + "/" + map[i][1] + "/" + name);
        if (!f.exists) { new Folder(root + "/" + map[i][1]).create(); f.create(); }
        try { if (ScratchDiskType[map[i][0]] !== undefined) { app.setScratchDiskPath(f.fsName, ScratchDiskType[map[i][0]]); n++; } } catch (e) {}
    }
    return n;
}

function binPath(root, parts) {
    var b = root;
    /* ["01 Footage", "Mattes"]: an older project may already have "Mattes" at the top — keep using that bin */
    if (parts.length > 1 && /footage/i.test(parts[0])) {
        var fb = childBin(root, parts[0]);
        if (!(fb && childBin(fb, parts[1])) && childBin(root, parts[1])) { parts = parts.slice(1); }
    }
    for (var i = 0; i < parts.length; i++) {
        var c = childBin(b, parts[i]);
        if (!c) { b.createBin(parts[i]); c = childBin(b, parts[i]); }
        if (!c) { break; }
        b = c;
    }
    return b;
}

/* files: [{bin:["01 Footage","A-Cam"], path}] → imports the ones not already in project P */
function deckImport(P, files, folders) {
    var have = {}, all = [], i;
    walkClips(P.rootItem, all);
    for (i = 0; i < all.length; i++) { try { have[normP(all[i].getMediaPath())] = 1; } catch (e) {} }
    for (i = 0; i < (folders || []).length; i++) { binPath(P.rootItem, folders[i]); }   /* empty folders still get a bin */
    var groups = {}, keys = [];
    for (i = 0; i < files.length; i++) {
        if (have[normP(files[i].path)]) { continue; }
        var k = files[i].bin.join("/");
        if (!groups[k]) { groups[k] = { bin: files[i].bin, paths: [] }; keys.push(k); }
        groups[k].paths.push(files[i].path);
    }
    var n = 0;
    for (i = 0; i < keys.length; i++) {
        var g = groups[keys[i]];
        try { P.importFiles(g.paths, true, binPath(P.rootItem, g.bin), false); n += g.paths.length; } catch (e2) {}
    }
    return n;
}

/* makes "01 Rough Cut", "02 Edit", … in project P, matched to the first video clip (works on any open project, not just the front one) */
function deckSequences(P, o) {
    if (!o.seqs || !o.seqs.length) { return ""; }
    var all = [], vid = null, i;
    walkClips(P.rootItem, all);
    for (i = 0; i < all.length && !vid; i++) { if (isVideoItem(all[i])) { vid = all[i]; } }
    if (!vid) { return "sequences will be made when you add footage and click Sync"; }
    var have = {};
    for (i = 0; i < P.sequences.numSequences; i++) { have[P.sequences[i].name] = 1; }
    var bin = binPath(P.rootItem, [o.seqBin || "Sequences"]), made = [], st = null;
    for (i = 0; i < o.seqs.length; i++) {
        var nm = pad2(i + 1) + " " + o.seqs[i];
        if (have[nm]) { continue; }
        var s = P.createNewSequenceFromClips(nm, [vid], bin);
        if (!s) { continue; }
        var T = [s.videoTracks, s.audioTracks];
        for (var t = 0; t < 2; t++) {
            for (var k = 0; k < T[t].numTracks; k++) { for (var c = T[t][k].clips.numItems - 1; c >= 0; c--) { try { T[t][k].clips[c].remove(false, false); } catch (e) {} } }
        }
        st = s.getSettings();
        if (o.size && o.size !== "match") { var wh = String(o.size).split("x"); st.videoFrameWidth = Number(wh[0]); st.videoFrameHeight = Number(wh[1]); }
        if (o.fps && o.fps !== "match") { var ft = new Time(); ft.ticks = frameTicks(o.fps); st.videoFrameRate = ft; }
        if ((o.size && o.size !== "match") || (o.fps && o.fps !== "match")) { s.setSettings(st); st = s.getSettings(); }
        made.push(s);
    }
    if (!made.length) { return ""; }
    try { P.openSequence(made[0].sequenceID); } catch (e3) {}
    return made.length + " sequence(s) · " + st.videoFrameWidth + "×" + st.videoFrameHeight + " @ " +
        (Math.round(TICKS / Number(st.videoFrameRate.ticks) * 1000) / 1000) + " fps";
}

/* Tidy an existing project, nothing on disk moves:
   - clips loose at the top whose file sits directly in the project folder → Footage / Music / Assets bin by type
   - sequences loose at the top or in an old "Sequences" bin → the Sequences bin of the layout (old bin removed if empty) */
var DECK_AUDIO = new RegExp("\\.(wav|mp3|aif|aiff|m4a|aac|flac|ogg)$", "i");
var DECK_IMAGE = new RegExp("\\.(png|jpe?g|tiff?|psd|ai|gif|heic|webp|exr|dpx)$", "i");
function deckTidy(P, o) {
    var n = 0, i, root = P.rootItem, moves = [];
    for (i = 0; i < root.children.numItems; i++) {
        var c = root.children[i], m = "";
        if (c.type !== ProjectItemType.CLIP) { continue; }
        if (c.isSequence && c.isSequence()) { continue; }
        try { m = c.getMediaPath(); } catch (e) {}
        var nm = normP(m);
        if (!m || !o.dir || nm.substring(0, nm.lastIndexOf("/")) !== normP(o.dir)) { continue; }
        var b = "";
        if (DECK_AUDIO.test(m)) { b = o.musicBin; } else if (DECK_IMAGE.test(m)) { b = o.assetsBin; }
        if (!b) { b = o.footBin; }
        if (b) { moves.push([c, b]); }
    }
    var seqTo = o.seqBin && o.seqBin !== "Sequences" ? o.seqBin : "";
    if (seqTo) {
        var old = childBin(root, "Sequences"), places = [root];
        if (old) { places.push(old); }
        for (var p = 0; p < places.length; p++) {
            for (i = 0; i < places[p].children.numItems; i++) {
                var it = places[p].children[i];
                if (it.isSequence && it.isSequence()) { moves.push([it, seqTo]); }
            }
        }
    }
    for (i = 0; i < moves.length; i++) { try { moves[i][0].moveBin(binPath(root, [moves[i][1]])); n++; } catch (e2) {} }
    var oldBin = childBin(root, "Sequences");
    if (seqTo && oldBin && oldBin.children.numItems === 0) { try { oldBin.deleteBin(); } catch (e3) {} }
    return n;
}

function deckProjectAt(path) {
    for (var i = 0; i < app.projects.numProjects; i++) { if (normP(app.projects[i].path) === normP(path)) { return app.projects[i]; } }
    return null;
}

/* arg JSON {dir, name, seqs:[], size, fps, files, folders} */
ED.deckCreate = function (arg) {
    var o = parseJSON(arg) || {};
    var path = o.dir + "/" + o.name + ".prproj";
    if (new File(path).exists) { throw new Error("This project already exists — use Open."); }
    if (!app.newProject(path)) { throw new Error("Premiere couldn't create the project."); }
    var P = deckProjectAt(path);
    if (!P) { throw new Error("The new project didn't open."); }
    var sc = deckScratch(o.cache, o.name);
    var n = deckImport(P, o.files || [], o.folders || []);
    var tidy = deckTidy(P, o);
    var seqMsg = deckSequences(P, o);
    P.save();
    return "Created " + o.name + " · " + n + " file(s) imported · " + (sc ? "cache on this Mac" : "cache: Premiere default") + (seqMsg ? " · " + seqMsg : "");
};

/* arg JSON {dir, files, folders, seqs, size, fps} — imports new files into the project in that folder (and makes missing sequences) */
ED.deckSync = function (arg) {
    var o = parseJSON(arg) || {}, P = null;
    for (var i = 0; i < app.projects.numProjects; i++) { if (normP(app.projects[i].path).indexOf(normP(o.dir) + "/") === 0) { P = app.projects[i]; } }
    if (!P) { throw new Error("That project isn't open."); }
    var n = deckImport(P, o.files || [], o.folders || []);
    var tidy = deckTidy(P, o);
    var seqMsg = deckSequences(P, o);
    if (n || seqMsg || tidy) { P.save(); }
    if (!n && !seqMsg && !tidy) { return "Already in sync — no new files"; }
    return "Synced · " + n + " new file(s) imported" + (tidy ? " · " + tidy + " item(s) tidied into bins" : "") + (seqMsg ? " · " + seqMsg : "");
};

ED.deckOpen = function (path) {
    if (!new File(path).exists) { throw new Error("Project file not found — is the drive connected?"); }
    if (app.project && normP(app.project.path) === normP(path)) { return "Already open"; }
    app.openDocument(path);
    return "Opened " + decodeURI(new File(path).name).replace(/\.prproj$/i, "");
};

/* arg JSON {epr, dir, sfx} — queue the open sequence in Media Encoder as <dir>/<sequence> <sfx>.mp4 and start it */
ED.deckExport = function (arg) {
    var o = parseJSON(arg) || {};
    var seq = app.project && app.project.activeSequence;
    if (!seq) { throw new Error("Open a sequence first."); }
    if (!new File(o.epr).exists) { throw new Error("Export preset not found."); }
    var base = String(seq.name).replace(/[\/:*?"<>|]/g, "-") + " " + o.sfx, out = o.dir + "/" + base + ".mp4", n = 2;
    while (new File(out).exists) { out = o.dir + "/" + base + " " + (n++) + ".mp4"; }
    if (!(Number(seq.end) > 0)) { throw new Error("The open sequence \"" + seq.name + "\" is empty."); }
    /* render inside Premiere (no Media Encoder) */
    var r = String(seq.exportAsMediaDirect(out, o.epr, app.encoder.ENCODE_ENTIRE));
    if (!new File(out).exists) { throw new Error("Export failed: " + r); }
    return "Exported " + seq.name + " → " + decodeURI(new File(out).name);
};

/* Browser: open a sequence of the open project by its sequence ID */
ED.fbOpenSeq = function (id) {
    for (var i = 0; i < app.project.sequences.numSequences; i++) {
        if (app.project.sequences[i].sequenceID === id) { app.project.openSequence(id); return "Opened " + app.project.sequences[i].name; }
    }
    throw new Error("That sequence isn't in the open project (save the project and try again).");
};
/* Browser: bring a sequence from another .prproj into the open project.
   Premiere 27's importSequences returns true but imports nothing, so this imports that project into a
   "From <project>" bin (its sequences with their clips), then opens the one asked for. */
ED.fbImportSeq = function (arg) {
    var o = parseJSON(arg) || {}, f = new File(o.file);
    if (!f.exists) { throw new Error("Project file not found — is the drive connected?"); }
    var P = app.project, name = decodeURI(f.name).replace(/\.prproj$/i, ""), before = P.sequences.numSequences;
    var binName = "From " + name, bin = null;
    for (var i = 0; i < P.rootItem.children.numItems; i++) {
        var c = P.rootItem.children[i];
        if (c.name === binName && c.type === ProjectItemType.BIN) { bin = c; }
    }
    if (!bin) { bin = P.rootItem.createBin(binName); }
    P.importFiles([f.fsName], true, bin, false);
    var got = P.sequences.numSequences - before;
    if (got < 1) { throw new Error("Premiere didn't import " + name + "."); }
    var want = null;
    for (var k = before; k < P.sequences.numSequences; k++) { if (P.sequences[k].name === o.name) { want = P.sequences[k]; } }
    if (want) { P.openSequence(want.sequenceID); }
    return "Imported " + name + " into the \"" + binName + "\" bin (" + got + " sequence" + (got > 1 ? "s" : "") + ")" + (want ? " · opened " + want.name : "");
};

ED.deckCurrent = function () { return app.project && app.project.path ? String(app.project.path) : "-"; };
