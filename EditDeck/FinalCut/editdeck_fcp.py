#!/usr/bin/env python3
"""Edit Deck for Final Cut Pro

One folder = one Final Cut library. The library (<name>.fcpbundle) is created inside the project folder,
every subfolder becomes a keyword collection, footage is imported in place (nothing is copied), and
01 Rough Cut · 02 Edit · 03 Export projects are created to match the footage. Final Cut keeps its render
files and cache inside the library, so deleting the project folder removes everything.

Works by writing an FCPXML file and opening it in Final Cut Pro (FCPXML 1.10, Final Cut Pro 10.6+).
Settings: ~/Library/Application Support/Edit Deck/fcp.json
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse
from fractions import Fraction
from xml.sax.saxutils import quoteattr

VERSION = "0.1.0"
HOME = os.path.expanduser("~")
CONF_DIR = os.path.join(HOME, "Library/Application Support/Edit Deck")
CONF = os.path.join(CONF_DIR, "fcp.json")

DEF = {
    "mac": "",
    "extOn": False,
    "ext": "",
    "folders": "01 Footage, 02 B-Roll, 03 Music, 04 SFX, 05 Voice Over, 06 Assets, 07 Exports",
    "projects": "Rough Cut, Edit, Export",
    "size": "match",
    "fps": "match",
}

VIDEO = {"mp4", "mov", "m4v", "mxf", "avi", "mts", "m2ts", "mkv", "webm", "mpg", "mpeg", "3gp", "r3d", "braw"}
AUDIO = {"wav", "mp3", "aif", "aiff", "m4a", "aac", "flac", "ogg"}
IMAGE = {"png", "jpg", "jpeg", "tif", "tiff", "psd", "gif", "heic", "webp", "exr", "dpx"}


# ------------------------------------------------------------------ dialogs (AppleScript)
def osa(script):
    r = subprocess.run(["osascript", "-e", script], capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def alert(msg, title="Edit Deck"):
    osa(f'display dialog {q(msg)} with title {q(title)} buttons {{"OK"}} default button "OK"')


def ask(msg, default=""):
    code, out = osa(f'text returned of (display dialog {q(msg)} default answer {q(default)} with title "Edit Deck")')
    return out if code == 0 else None


def choose(items, prompt, ok="Choose"):
    if not items:
        return None
    lst = "{" + ", ".join(q(i) for i in items) + "}"
    code, out = osa(f'choose from list {lst} with prompt {q(prompt)} with title "Edit Deck" OK button name {q(ok)}')
    return None if code != 0 or out == "false" else out


def choose_folder(prompt, start=None):
    loc = f" default location (POSIX file {q(start)})" if start and os.path.isdir(start) else ""
    code, out = osa(f"POSIX path of (choose folder with prompt {q(prompt)}{loc})")
    return out.rstrip("/") if code == 0 and out else None


def notify(msg):
    osa(f'display notification {q(msg)} with title "Edit Deck"')


# ------------------------------------------------------------------ settings
def deck_bin():
    try:
        root = json.load(open(os.path.join(CONF_DIR, "config.json"))).get("libraryRoot")
        if root:
            return os.path.join(root, "Bin")
    except Exception:
        pass
    return os.path.join(HOME, "Movies/Edit Deck Projects")


def load():
    cfg = dict(DEF)
    try:
        cfg.update(json.load(open(CONF)))
    except Exception:
        pass
    if not cfg["mac"]:
        cfg["mac"] = deck_bin()
    return cfg


def save(cfg):
    os.makedirs(CONF_DIR, exist_ok=True)
    json.dump(cfg, open(CONF, "w"), indent=2)


def split(s):
    return [re.sub(r'[/:*?"<>|]', "", p).strip() for p in str(s).split(",") if p.strip()]


def volume_of(p):
    m = re.match(r"^/Volumes/[^/]+", p or "")
    return m.group(0) if m else ""


def ext_ready(cfg):
    return bool(cfg["extOn"] and cfg["ext"] and (not volume_of(cfg["ext"]) or os.path.isdir(volume_of(cfg["ext"]))))


def drives():
    out = []
    for n in sorted(os.listdir("/Volumes")):
        p = os.path.join("/Volumes", n)
        if n.startswith(".") or os.path.islink(p) or not os.path.isdir(p) or not os.access(p, os.W_OK):
            continue
        out.append(p)
    return out


# ------------------------------------------------------------------ folders
def ext_of(n):
    return n.rsplit(".", 1)[-1].lower() if "." in n else ""


def folder_like(cfg, pattern):
    return next((f for f in split(cfg["folders"]) if re.search(pattern, f, re.I)), None)


def make_std(cfg, d):
    for f in split(cfg["folders"]):
        os.makedirs(os.path.join(d, f), exist_ok=True)
    os.makedirs(os.path.join(d, "_Cache"), exist_ok=True)


def scan_media(cfg, d):
    """→ [(keywords, path)] — keywords = folder names; loose files sorted by type"""
    foot, music = folder_like(cfg, "footage"), folder_like(cfg, "music")
    assets = folder_like(cfg, "assets|graphics")
    out = []

    def walk(cur, parts, depth):
        try:
            names = sorted(os.listdir(cur), key=str.lower)
        except OSError:
            return
        for n in names:
            if n.startswith(".") or n.startswith("_"):
                continue
            p = os.path.join(cur, n)
            if os.path.isdir(p):
                low = n.lower()
                if (depth > 6 or low == "proxies" or low.endswith(".fcpbundle") or low.startswith("adobe premiere pro ")
                        or (depth == 0 and "export" in low)):
                    continue
                walk(p, parts + [n], depth + 1)
            else:
                e = ext_of(n)
                if e not in VIDEO | AUDIO | IMAGE:
                    continue
                kw = parts
                if not parts:
                    b = (music if e in AUDIO else assets if e in IMAGE else foot)
                    kw = [b] if b and os.path.isdir(os.path.join(d, b)) else []
                out.append((kw, p))

    walk(d, [], 0)
    return out


# ------------------------------------------------------------------ media info (ffprobe)
def ffprobe():
    for p in ("/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe", shutil.which("ffprobe") or ""):
        if p and os.path.exists(p):
            return p
    return None


def probe(path):
    """→ dict(w, h, fps, dur, audio, channels, rate) — sensible defaults when ffprobe is missing"""
    info = {"w": 1920, "h": 1080, "fps": Fraction(25), "dur": Fraction(10), "video": False, "audio": False, "channels": 2, "rate": 48000}
    e = ext_of(path)
    info["video"] = e in VIDEO or e in IMAGE
    info["audio"] = e in AUDIO or e in VIDEO
    fp = ffprobe()
    if not fp:
        return info
    try:
        r = subprocess.run([fp, "-v", "error", "-show_streams", "-show_format", "-of", "json", path], capture_output=True, text=True, timeout=30)
        j = json.loads(r.stdout or "{}")
    except Exception:
        return info
    v = next((s for s in j.get("streams", []) if s.get("codec_type") == "video"), None)
    a = next((s for s in j.get("streams", []) if s.get("codec_type") == "audio"), None)
    info["video"] = v is not None
    info["audio"] = a is not None
    if v:
        info["w"], info["h"] = int(v.get("width", 1920)), int(v.get("height", 1080))
        # phone clips are often stored landscape with a rotation flag
        rot = 0
        try:
            rot = int((v.get("tags") or {}).get("rotate", 0))
        except ValueError:
            pass
        for sd in v.get("side_data_list", []) or []:
            if "rotation" in sd:
                rot = int(sd["rotation"])
        if abs(rot) in (90, 270):
            info["w"], info["h"] = info["h"], info["w"]
        try:
            info["fps"] = Fraction(v.get("avg_frame_rate") or v.get("r_frame_rate") or "25")
            if info["fps"] <= 0:
                info["fps"] = Fraction(25)
        except (ValueError, ZeroDivisionError):
            pass
    if a:
        info["channels"] = int(a.get("channels", 2))
        info["rate"] = int(a.get("sample_rate", 48000))
    try:
        info["dur"] = Fraction(str(j.get("format", {}).get("duration", "10")))
    except ValueError:
        pass
    return info


def frame_duration(fps):
    """FCPXML frameDuration for a frame rate: 1001/24000s for 23.976, 100/2500s for 25, …"""
    f = float(fps)
    for base in (24, 30, 48, 60, 120):
        if abs(f - base * 1000 / 1001) < 0.01:
            return Fraction(1001, base * 1000)
    r = round(f)
    return Fraction(100, r * 100) if r > 0 else Fraction(100, 2500)


def t(fr):
    fr = Fraction(fr)
    return "0s" if fr == 0 else (f"{fr.numerator}s" if fr.denominator == 1 else f"{fr.numerator}/{fr.denominator}s")


# ------------------------------------------------------------------ FCPXML
def fcpxml(cfg, d, name, items, with_projects, match_path=None):
    fmts, fmt_ids, assets, clips = [], {}, [], []
    proj_fmt = None

    def fmt_for(w, h, fd):
        key = (w, h, fd)
        if key not in fmt_ids:
            fid = f"r{len(fmt_ids) + 1}"
            fmt_ids[key] = fid
            fd_attr = f' frameDuration="{t(fd)}"' if fd else ""
            fmts.append(f'    <format id="{fid}"{fd_attr} width="{w}" height="{h}" colorSpace="1-1-1 (Rec. 709)"/>')
        return fmt_ids[key]

    for i, (kw, path) in enumerate(items):
        e = ext_of(path)
        info = probe(path)
        aid = f"a{i + 1}"
        src = "file://" + urllib.parse.quote(path)
        nm = os.path.splitext(os.path.basename(path))[0]
        if e in IMAGE:
            fid = fmt_for(info["w"], info["h"], None)
            assets.append(f'    <asset id="{aid}" name={quoteattr(nm)} start="0s" duration="0s" hasVideo="1" format="{fid}">\n'
                          f'      <media-rep kind="original-media" src={quoteattr(src)}/>\n    </asset>')
            dur = Fraction(5)
            clip_attrs = f'format="{fid}"'
        elif info["video"]:
            fd = frame_duration(info["fps"])
            fid = fmt_for(info["w"], info["h"], fd)
            frames = max(1, round(info["dur"] / fd))
            dur = fd * frames
            aud = f' hasAudio="1" audioSources="1" audioChannels="{info["channels"]}" audioRate="{info["rate"]}"' if info["audio"] else ""
            assets.append(f'    <asset id="{aid}" name={quoteattr(nm)} start="0s" duration="{t(dur)}" hasVideo="1" format="{fid}"{aud}>\n'
                          f'      <media-rep kind="original-media" src={quoteattr(src)}/>\n    </asset>')
            clip_attrs = f'format="{fid}" tcFormat="NDF"'
            if proj_fmt is None:
                proj_fmt = (info["w"], info["h"], fd)
        else:
            rate = info["rate"] or 48000
            dur = Fraction(max(1, round(info["dur"] * rate)), rate)
            assets.append(f'    <asset id="{aid}" name={quoteattr(nm)} start="0s" duration="{t(dur)}" hasAudio="1" audioSources="1" '
                          f'audioChannels="{info["channels"]}" audioRate="{rate}">\n'
                          f'      <media-rep kind="original-media" src={quoteattr(src)}/>\n    </asset>')
            clip_attrs = ""
        kws = "".join(f'\n        <keyword start="0s" duration="{t(dur)}" value={quoteattr(k)}/>' for k in kw)
        clips.append(f'      <asset-clip ref="{aid}" name={quoteattr(nm)} duration="{t(dur)}" {clip_attrs}>{kws}\n      </asset-clip>')

    if proj_fmt is None and match_path:   # footage imported earlier: match the projects to it
        mi = probe(match_path)
        proj_fmt = (mi["w"], mi["h"], frame_duration(mi["fps"]))
    projects = []
    names = split(cfg["projects"]) if with_projects else []
    if names:
        w, h, fd = proj_fmt or (1920, 1080, Fraction(100, 2500))
        if cfg["size"] != "match" and re.match(r"^\d+x\d+$", cfg["size"]):
            w, h = (int(x) for x in cfg["size"].split("x"))
        if cfg["fps"] != "match":
            fd = frame_duration(Fraction(cfg["fps"]))
        pid = fmt_for(w, h, fd)
        for i, n in enumerate(names):
            projects.append(f'      <project name={quoteattr(f"{i + 1:02d} {n}")}>\n'
                            f'        <sequence format="{pid}" duration="0s" tcStart="0s" tcFormat="NDF" audioLayout="stereo" audioRate="48k">\n'
                            f'          <spine/>\n        </sequence>\n      </project>')

    lib = "file://" + urllib.parse.quote(os.path.join(d, name + ".fcpbundle")) + "/"
    return ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE fcpxml>\n<fcpxml version="1.10">\n  <resources>\n'
            + "\n".join(fmts + assets) + "\n  </resources>\n"
            + f"  <library location={quoteattr(lib)}>\n    <event name={quoteattr(name)}>\n"
            + "\n".join(clips + projects) + "\n    </event>\n  </library>\n</fcpxml>\n"), (proj_fmt is not None)


# ------------------------------------------------------------------ actions
def state_path(d):
    return os.path.join(d, "_Cache", "edit-deck-fcp.json")


def load_state(d):
    try:
        return json.load(open(state_path(d)))
    except Exception:
        return {"imported": [], "projects": False}


def setup_or_sync(cfg, d, name):
    make_std(cfg, d)
    st = load_state(d)
    done = set(st.get("imported", []))
    items = [(kw, p) for kw, p in scan_media(cfg, d) if p not in done]
    want_projects = not st.get("projects")
    videos = [p for _, p in items if ext_of(p) in VIDEO] + [p for p in st.get("imported", []) if ext_of(p) in VIDEO and os.path.exists(p)]
    if want_projects and cfg["size"] == "match" and not videos:
        want_projects = False   # no footage yet: the projects are made once video arrives (next Sync)
    if not items and not want_projects:
        return "Already in sync — no new files."
    xml, _ = fcpxml(cfg, d, name, items, want_projects, videos[0] if videos else None)
    out = os.path.join(d, "_Cache", f"import-{time.strftime('%Y%m%d-%H%M%S')}.fcpxml")
    with open(out, "w", encoding="utf-8") as f:
        f.write(xml)
    r = subprocess.run(["open", "-a", "Final Cut Pro", out], capture_output=True, text=True)
    if r.returncode != 0:
        return "Couldn't open Final Cut Pro: " + (r.stderr.strip() or "is it installed?")
    st["imported"] = sorted(done | {p for _, p in items})
    if want_projects:
        st["projects"] = True
    json.dump(st, open(state_path(d), "w"), indent=2)
    msg = f"Sent {len(items)} file(s) to Final Cut Pro"
    if want_projects:
        msg += " with " + " · ".join(f"{i + 1:02d} {n}" for i, n in enumerate(split(cfg['projects'])))
    elif not st.get("projects"):
        msg += ". The projects (Rough Cut, Edit, Export) are made when you add footage and run Sync"
    return msg + ".\n\nLibrary: " + os.path.join(d, name + ".fcpbundle")


def roots(cfg):
    r = [("Mac", cfg["mac"], os.path.isdir(cfg["mac"]))]
    if cfg["extOn"] and cfg["ext"]:
        r.append(("Drive", cfg["ext"], ext_ready(cfg) and os.path.isdir(cfg["ext"])))
    return r


def project_rows(cfg):
    rows = []
    for kind, root, ok in roots(cfg):
        if not ok:
            rows.append((f"⚠︎ {os.path.basename(volume_of(root)) or root} not connected", None, None))
            continue
        for n in sorted(os.listdir(root), key=str.lower):
            d = os.path.join(root, n)
            if n.startswith((".", "_")) or not os.path.isdir(d):
                continue
            ready = os.path.exists(os.path.join(d, n + ".fcpbundle")) or os.path.exists(state_path(d))
            rows.append((f"{n}   [{kind}] — {'Sync / open' if ready else 'NEW: Set up'}", d, n))
    return rows


def settings(cfg):
    while True:
        opts = [
            f"Bin on this Mac: {cfg['mac']}",
            f"External drive: {'ON' if cfg['extOn'] else 'OFF'}" + (f" — {cfg['ext']}" if cfg["ext"] else ""),
            "Use Bin on an external drive…",
            f"Folders: {cfg['folders']}",
            f"Projects: {cfg['projects']}",
            f"Size / frame rate: {cfg['size']} / {cfg['fps']}",
            "Reset folders & projects",
            "Done",
        ]
        c = choose(opts, "Edit Deck settings", "Change")
        if not c or c == "Done":
            save(cfg)
            return
        if c.startswith("Bin on this Mac"):
            p = choose_folder("Choose the Bin folder on this Mac", cfg["mac"])
            if p:
                cfg["mac"] = p
        elif c.startswith("External drive"):
            cfg["extOn"] = not cfg["extOn"]
        elif c.startswith("Use Bin on an external"):
            ds = drives()
            if not ds:
                alert("No external drive is connected.")
                continue
            dv = choose([os.path.basename(x) for x in ds] + ["Choose another folder…"], "Which drive?")
            if dv == "Choose another folder…":
                p = choose_folder("Choose a folder on the external drive", "/Volumes")
                if p:
                    cfg["ext"], cfg["extOn"] = p, True
            elif dv:
                b = os.path.join("/Volumes", dv, "Bin")
                os.makedirs(b, exist_ok=True)
                cfg["ext"], cfg["extOn"] = b, True
        elif c.startswith("Folders"):
            v = ask("Folders made in every project (comma separated). Each becomes a keyword collection.", cfg["folders"])
            if v is not None:
                cfg["folders"] = v
        elif c.startswith("Projects"):
            v = ask("Projects (timelines) made automatically, comma separated.", cfg["projects"])
            if v is not None:
                cfg["projects"] = v
        elif c.startswith("Size"):
            v = ask("Size as WIDTHxHEIGHT, or match", cfg["size"])
            if v is not None:
                cfg["size"] = v.strip() or "match"
            v = ask("Frame rate (e.g. 25, 29.97), or match", cfg["fps"])
            if v is not None:
                cfg["fps"] = v.strip() or "match"
        elif c.startswith("Reset"):
            for k in ("folders", "projects", "size", "fps"):
                cfg[k] = DEF[k]
        save(cfg)


def main():
    cfg = load()
    os.makedirs(cfg["mac"], exist_ok=True)
    while True:
        rows = project_rows(cfg)
        new = sum(1 for r in rows if r[1] and "NEW" in r[0])
        menu = ["➕ Create new project…"] + [r[0] for r in rows] + ["⚙ Settings…", "📂 Open Bin folder", "Quit"]
        head = f"Edit Deck {VERSION} for Final Cut Pro" + (f"\n{new} new folder(s) found — pick one to set it up." if new else "\nPick a project to set it up or sync it.")
        c = choose(menu, head, "Go")
        if not c or c == "Quit":
            return
        if c.startswith("➕"):
            name = ask("New project name (e.g. Nilesh Gym Edit)")
            if not name:
                continue
            name = re.sub(r'[/:*?"<>|]', "", name).strip()
            root = cfg["mac"]
            if cfg["extOn"] and cfg["ext"]:
                w = choose(["On this Mac", "On external drive"], "Where?")
                if not w:
                    continue
                if w == "On external drive":
                    if not ext_ready(cfg):
                        alert("The external drive isn't connected.")
                        continue
                    root = cfg["ext"]
            d = os.path.join(root, name)
            if os.path.exists(os.path.join(d, name + ".fcpbundle")):
                alert(f"{name} already exists — pick it from the list to sync it.")
                continue
            os.makedirs(d, exist_ok=True)
            alert(setup_or_sync(cfg, d, name))
        elif c.startswith("⚙"):
            settings(cfg)
        elif c.startswith("📂"):
            subprocess.run(["open", cfg["mac"]])
        else:
            row = next((r for r in rows if r[0] == c), None)
            if row and row[1]:
                alert(setup_or_sync(cfg, row[1], row[2]))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # show the error instead of failing silently
        alert(f"Something went wrong:\n{e}")
        sys.exit(1)
