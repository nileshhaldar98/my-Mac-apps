--[[
  Edit Deck for DaVinci Resolve
  One folder = one Resolve project. Subfolders become Media Pool bins, footage is imported,
  and 01 Rough Cut · 02 Edit · 03 Export timelines are created to match the footage.

  Run it from Workspace › Scripts › Edit Deck (works in the free version; Lua needs nothing installed).
  Works on macOS and Windows.
  Settings: ~/Library/Application Support/Edit Deck/resolve.conf (Mac) · %APPDATA%\Edit Deck\resolve.conf (Windows)
]]

local VERSION = "0.2.0"

local resolve = resolve or Resolve()
local fusion = fu or resolve:Fusion()
local ui = fusion.UIManager
local disp = bmd.UIDispatcher(ui)
local pm = resolve:GetProjectManager()

local WIN = package.config:sub(1, 1) == "\\"
-- paths use "/" everywhere; Windows accepts that too
local function fwd(p) return (string.gsub(p or "", "\\", "/")) end
local HOME = fwd(WIN and (os.getenv("USERPROFILE") or "") or (os.getenv("HOME") or ""))
local CONF_DIR = WIN and (fwd(os.getenv("APPDATA") or (HOME .. "/AppData/Roaming")) .. "/Edit Deck")
                      or (HOME .. "/Library/Application Support/Edit Deck")
local SYS_DRIVE = string.upper(string.sub(os.getenv("SystemDrive") or "C:", 1, 1))
local THIS_PC = WIN and "this PC" or "this Mac"
local CONF = CONF_DIR .. "/resolve.conf"

------------------------------------------------------------------ helpers
local function trim(s) s = string.gsub(s or "", "^%s+", ""); s = string.gsub(s, "%s+$", ""); return s end

local function split(s)
  local out = {}
  for part in string.gmatch(s or "", "[^,]+") do
    part = trim(string.gsub(part, '[/:*?"<>|]', ""))
    if part ~= "" then table.insert(out, part) end
  end
  return out
end

-- same path? (Windows: any slash, any case)
local function key(p) p = fwd(p); return WIN and string.lower(p) or p end

local function isDir(p) return p ~= nil and p ~= "" and bmd.direxists(p) end
local function exists(p) return p ~= nil and p ~= "" and (bmd.fileexists(p) or bmd.direxists(p)) end
local function base(p) return string.match(p, "([^/]+)/*$") or p end
local function parent(p) return string.match(p, "^(.*)/[^/]+/*$") or p end

local function mkdirs(p)
  if isDir(p) then return true end
  local acc, first = "", true
  for part in string.gmatch(p, "[^/]+") do
    -- Windows: "E:" starts the path; Mac: paths start with "/"
    if first and string.match(part, "^%a:$") then acc = part else acc = acc .. "/" .. part end
    first = false
    if not isDir(acc) then bmd.createdir(acc) end
  end
  return isDir(p)
end

-- entries of a folder: { {Name=, IsDir=}, … } without hidden files
local function list(dir)
  local out = {}
  local t = bmd.readdir(dir .. "/*") or {}
  for _, e in ipairs(t) do
    if type(e) == "table" and e.Name and string.sub(e.Name, 1, 1) ~= "." then table.insert(out, e) end
  end
  table.sort(out, function(a, b) return string.lower(a.Name) < string.lower(b.Name) end)
  return out
end

local function readFile(p) local f = io.open(p, "r"); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
local function writeFile(p, s) local f = io.open(p, "w"); if not f then return false end; f:write(s); f:close(); return true end

-- the external-drive part of a path: "/Volumes/X" on a Mac, "E:/" on Windows (nil for the system disk)
local function volumeOf(p)
  p = fwd(p)
  if WIN then
    local l = string.match(p, "^(%a):")
    if l and string.upper(l) ~= SYS_DRIVE then return string.upper(l) .. ":/" end
    return nil
  end
  return string.match(p, "^/Volumes/[^/]+")
end
local function driveName(p) local v = volumeOf(p); if not v then return "drive" end; return WIN and string.sub(v, 1, 2) or string.sub(v, 10) end

------------------------------------------------------------------ settings
local DEF = {
  mac = "", extOn = "0", ext = "", where = "mac",
  folders = "01 Footage, 02 B-Roll, 03 Music, 04 SFX, 05 Voice Over, 06 Assets, 07 Timelines, 08 Exports",
  timelines = "Rough Cut, Edit, Export", size = "match", fps = "match",
}
local cfg = {}

local function deckBin()
  -- the Premiere panel keeps the Deck library path here; projects default to <Deck>/Bin
  local s = readFile(CONF_DIR .. "/config.json")
  local root = s and string.match(s, '"libraryRoot"%s*:%s*"([^"]*)"')
  if root and root ~= "" then return fwd(string.gsub(root, "\\\\", "/")) .. "/Bin" end
  return HOME .. (WIN and "/Videos" or "/Movies") .. "/Edit Deck Projects"
end

local function loadConf()
  for k, v in pairs(DEF) do cfg[k] = v end
  local s = readFile(CONF)
  if s then
    for line in string.gmatch(s, "[^\n]+") do
      local k, v = string.match(line, "^([%w_]+)=(.*)$")
      if k then cfg[k] = v end
    end
  end
  if cfg.mac == "" then cfg.mac = deckBin() end
end

local function saveConf()
  mkdirs(CONF_DIR)
  local lines = {}
  for k, _ in pairs(DEF) do table.insert(lines, k .. "=" .. (cfg[k] or "")) end
  table.sort(lines)
  writeFile(CONF, table.concat(lines, "\n") .. "\n")
end

local function extOn() return cfg.extOn == "1" and cfg.ext ~= "" end
local function extReady() return extOn() and (not volumeOf(cfg.ext) or isDir(volumeOf(cfg.ext))) end

------------------------------------------------------------------ folder scanning
local MEDIA = { mp4=1, mov=1, m4v=1, mxf=1, avi=1, mts=1, m2ts=1, mkv=1, webm=1, mpg=1, mpeg=1, ["3gp"]=1, r3d=1, braw=1, ari=1,
  wav=1, mp3=1, aif=1, aiff=1, m4a=1, aac=1, flac=1, ogg=1,
  png=1, jpg=1, jpeg=1, tif=1, tiff=1, psd=1, gif=1, heic=1, webp=1, exr=1, dpx=1 }
local AUDIO = { wav=1, mp3=1, aif=1, aiff=1, m4a=1, aac=1, flac=1, ogg=1 }
local IMAGE = { png=1, jpg=1, jpeg=1, tif=1, tiff=1, psd=1, gif=1, heic=1, webp=1, exr=1, dpx=1 }
local function ext(n) return string.lower(string.match(n, "%.([^%.]+)$") or "") end

local function folderLike(pattern)
  for _, f in ipairs(split(cfg.folders)) do if string.find(string.lower(f), pattern) then return f end end
  return nil
end

local function makeStd(dir)
  for _, f in ipairs(split(cfg.folders)) do mkdirs(dir .. "/" .. f) end
  for _, f in ipairs({ "CacheClip", "Proxy", "Optimized", "Gallery", "Captures" }) do mkdirs(dir .. "/_Cache/" .. f) end
end

-- files: { {bin={...}, path=} }, folders: { {...}, … }
local function scanMedia(dir)
  local files, folders = {}, {}
  local foot, music, assets = folderLike("footage"), folderLike("music"), folderLike("assets") or folderLike("graphics")
  local function walk(d, parts, depth)
    for _, e in ipairs(list(d)) do
      local n, p = e.Name, d .. "/" .. e.Name
      if string.sub(n, 1, 1) ~= "_" then
        if e.IsDir then
          local lower = string.lower(n)
          local skip = depth > 6 or lower == "proxies" or string.find(lower, "^adobe premiere pro ")
            or string.find(lower, "%.fcpbundle$") or (depth == 0 and string.find(lower, "export"))
          if not skip then
            local sub = {}
            for i, v in ipairs(parts) do sub[i] = v end
            table.insert(sub, n)
            table.insert(folders, sub)
            walk(p, sub, depth + 1)
          end
        elseif MEDIA[ext(n)] then
          local bin = parts
          if #parts == 0 then   -- loose files at the top: sort by type
            local b = (AUDIO[ext(n)] and music) or (IMAGE[ext(n)] and assets) or foot
            bin = (b and isDir(dir .. "/" .. b)) and { b } or {}
          end
          table.insert(files, { bin = bin, path = p })
        end
      end
    end
  end
  walk(dir, {}, 0)
  return files, folders
end

------------------------------------------------------------------ Resolve
local function projectExists(name)
  for _, n in pairs(pm:GetProjectListInCurrentFolder() or {}) do if n == name then return true end end
  return false
end

local function subBin(mp, parentFolder, name)
  for _, f in pairs(parentFolder:GetSubFolderList() or {}) do if f:GetName() == name then return f end end
  return mp:AddSubFolder(parentFolder, name)
end

local function binPath(mp, parts)
  local f = mp:GetRootFolder()
  for _, p in ipairs(parts) do local nxt = subBin(mp, f, p); if not nxt then break end; f = nxt end
  return f
end

local function walkClips(folder, out)
  for _, c in pairs(folder:GetClipList() or {}) do table.insert(out, c) end
  for _, f in pairs(folder:GetSubFolderList() or {}) do walkClips(f, out) end
  return out
end

-- cache, proxies, optimized media and stills go into <project>/_Cache (keys differ between Resolve versions: try each)
local function pointCache(project, dir)
  local done = 0
  local tries = {
    { "perfCacheClipsLocation", dir .. "/_Cache/CacheClip" },
    { "perfProxyMediaLocation", dir .. "/_Cache/Proxy" },
    { "perfOptimizedMediaLocation", dir .. "/_Cache/Optimized" },
    { "colorGalleryStillsLocation", dir .. "/_Cache/Gallery" },
    { "videoCaptureLocation", dir .. "/_Cache/Captures" },
  }
  for _, t in ipairs(tries) do
    local ok, res = pcall(function() return project:SetSetting(t[1], t[2]) end)
    if ok and res then done = done + 1 end
  end
  return done
end

local function importNew(project, files, folders)
  local mp = project:GetMediaPool()
  local have = {}
  for _, c in ipairs(walkClips(mp:GetRootFolder(), {})) do
    local fp = c:GetClipProperty("File Path")
    if fp and fp ~= "" then have[key(fp)] = true end
  end
  for _, parts in ipairs(folders) do binPath(mp, parts) end
  local groups, order, n = {}, {}, 0
  for _, f in ipairs(files) do
    if not have[key(f.path)] then
      local key = table.concat(f.bin, "/")
      if not groups[key] then groups[key] = { bin = f.bin, paths = {} }; table.insert(order, key) end
      table.insert(groups[key].paths, f.path)
    end
  end
  for _, key in ipairs(order) do
    local g = groups[key]
    mp:SetCurrentFolder(binPath(mp, g.bin))
    local items = mp:ImportMedia(g.paths)
    if items then for _ in pairs(items) do n = n + 1 end end
  end
  mp:SetCurrentFolder(mp:GetRootFolder())
  return n
end

local function firstVideo(project)
  for _, c in ipairs(walkClips(project:GetMediaPool():GetRootFolder(), {})) do
    local t = string.lower(c:GetClipProperty("Type") or "")
    if string.find(t, "video") then return c end
  end
  return nil
end

local function makeTimelines(project)
  local names = split(cfg.timelines)
  if #names == 0 then return "" end
  local vid = firstVideo(project)
  if not vid then return "timelines will be made when you add footage and click Sync" end
  local w, h = string.match(vid:GetClipProperty("Resolution") or "", "(%d+)%s*x%s*(%d+)")
  if cfg.size ~= "match" then w, h = string.match(cfg.size, "(%d+)x(%d+)") end
  local fps = cfg.fps ~= "match" and cfg.fps or (vid:GetClipProperty("FPS") or "")
  if w and h then project:SetSetting("timelineResolutionWidth", w); project:SetSetting("timelineResolutionHeight", h) end
  if fps ~= "" then pcall(function() project:SetSetting("timelineFrameRate", tostring(fps)) end) end

  local have = {}
  for i = 1, project:GetTimelineCount() do local t = project:GetTimelineByIndex(i); if t then have[t:GetName()] = true end end
  local mp = project:GetMediaPool()
  local binName = folderLike("timeline") or folderLike("sequence") or "Timelines"
  mp:SetCurrentFolder(binPath(mp, { binName }))
  local made = 0
  for i, nm in ipairs(names) do
    local full = string.format("%02d %s", i, nm)
    if not have[full] then if mp:CreateEmptyTimeline(full) then made = made + 1 end end
  end
  mp:SetCurrentFolder(mp:GetRootFolder())
  if made == 0 then return "" end
  return made .. " timeline(s) · " .. (w or "?") .. "×" .. (h or "?") .. " @ " .. fps .. " fps"
end

-- loose clips at the top of the Media Pool whose file sits directly in the project folder → bin by type
local function tidy(project, dir)
  local mp = project:GetMediaPool()
  local root = mp:GetRootFolder()
  local foot, music, assets = folderLike("footage"), folderLike("music"), folderLike("assets") or folderLike("graphics")
  local n = 0
  for _, c in pairs(root:GetClipList() or {}) do
    local fp = c:GetClipProperty("File Path") or ""
    if fp ~= "" and key(parent(fwd(fp))) == key(dir) then
      local e = ext(fp)
      local b = (AUDIO[e] and music) or (IMAGE[e] and assets) or foot
      if b then if mp:MoveClips({ c }, binPath(mp, { b })) then n = n + 1 end end
    end
  end
  return n
end

------------------------------------------------------------------ projects list
local found = {}

local function roots()
  local r = { { kind = WIN and "PC" or "Mac", path = cfg.mac, ok = isDir(cfg.mac) } }
  if extOn() then table.insert(r, { kind = "Drive", path = cfg.ext, ok = extReady() and isDir(cfg.ext) }) end
  return r
end

local function scan()
  found = {}
  for _, r in ipairs(roots()) do
    if not r.ok then
      table.insert(found, { kind = r.kind, missing = true, path = r.path })
    else
      for _, e in ipairs(list(r.path)) do
        if e.IsDir and string.sub(e.Name, 1, 1) ~= "_" then
          table.insert(found, { kind = r.kind, name = e.Name, dir = r.path .. "/" .. e.Name, ready = projectExists(e.Name) })
        end
      end
    end
  end
end

local function currentName()
  local p = pm:GetCurrentProject()
  return p and p:GetName() or ""
end

local function dirOfCurrent()
  local name = currentName()
  for _, f in ipairs(found) do if f.name == name and not f.missing then return f.dir end end
  return nil
end

------------------------------------------------------------------ actions
local function setup(dir, name)
  makeStd(dir)
  writeFile(dir .. "/_Cache/edit-deck-resolve.txt", "project=" .. name .. "\n")
  if projectExists(name) then return false, name .. " already exists in Resolve — use Open." end
  pm:SaveProject()
  local project = pm:CreateProject(name)
  if not project then return false, "Resolve couldn't create the project " .. name end
  local cache = pointCache(project, dir)
  local files, folders = scanMedia(dir)
  local n = importNew(project, files, folders)
  local tl = makeTimelines(project)
  pm:SaveProject()
  return true, "Created " .. name .. " · " .. n .. " file(s) imported · cache paths set: " .. cache .. (tl ~= "" and (" · " .. tl) or "")
end

local function sync()
  local project = pm:GetCurrentProject()
  local dir = dirOfCurrent()
  if not project or not dir then return false, "Open an Edit Deck project first (its folder must be in a Bin)." end
  makeStd(dir)
  local files, folders = scanMedia(dir)
  local n = importNew(project, files, folders)
  local t = tidy(project, dir)
  local tl = makeTimelines(project)
  pm:SaveProject()
  if n == 0 and t == 0 and tl == "" then return true, "Already in sync — no new files" end
  return true, "Synced · " .. n .. " new file(s)" .. (t > 0 and (" · " .. t .. " clip(s) tidied") or "") .. (tl ~= "" and (" · " .. tl) or "")
end

local function backup()
  local name, dir = currentName(), dirOfCurrent()
  if not dir then return false, "Open an Edit Deck project first." end
  pm:SaveProject()
  local out = dir .. "/" .. name .. ".drp"
  if pm:ExportProject(name, out) then return true, "Saved " .. base(out) .. " in the project folder" end
  return false, "Resolve couldn't export the project."
end

------------------------------------------------------------------ settings window
local function drives()
  local out = {}
  if WIN then
    for c in string.gmatch("DEFGHIJKLMNOPQRSTUVWXYZ", ".") do
      if c ~= SYS_DRIVE and bmd.direxists(c .. ":/") then table.insert(out, c .. ":") end
    end
    return out
  end
  for _, e in ipairs(list("/Volumes")) do
    if e.IsDir and e.Name ~= "Macintosh HD" then table.insert(out, "/Volumes/" .. e.Name) end
  end
  return out
end

local function settingsWindow(onSaved)
  local sw = disp:AddWindow({ ID = "EDSet", WindowTitle = "Edit Deck · Settings", Geometry = { 200, 160, 560, 420 },
    ui:VGroup{
      ui:Label{ Text = "<b>Bin folder on " .. THIS_PC .. "</b> (each folder inside = one project)", Weight = 0 },
      ui:HGroup{ Weight = 0, ui:LineEdit{ ID = "mac", Text = cfg.mac }, ui:Button{ ID = "macPick", Text = "Choose…" } },
      ui:CheckBox{ ID = "extOn", Text = "Use an external drive too", Checked = cfg.extOn == "1", Weight = 0 },
      ui:HGroup{ Weight = 0, ui:ComboBox{ ID = "drive" }, ui:Button{ ID = "driveBin", Text = "Use Bin on this drive" } },
      ui:HGroup{ Weight = 0, ui:LineEdit{ ID = "ext", Text = cfg.ext, PlaceholderText = WIN and "E:/Bin" or "/Volumes/<drive>/Bin" }, ui:Button{ ID = "extPick", Text = "Choose…" } },
      ui:Label{ Text = "Folders made in every project (each becomes a bin)", Weight = 0 },
      ui:LineEdit{ ID = "folders", Text = cfg.folders, Weight = 0 },
      ui:Label{ Text = "Timelines made automatically", Weight = 0 },
      ui:LineEdit{ ID = "timelines", Text = cfg.timelines, Weight = 0 },
      ui:Label{ Text = "Timeline size · frame rate (match = from the footage)", Weight = 0 },
      ui:HGroup{ Weight = 0, ui:LineEdit{ ID = "size", Text = cfg.size }, ui:LineEdit{ ID = "fps", Text = cfg.fps } },
      ui:HGroup{ Weight = 0, ui:Button{ ID = "reset", Text = "Reset folders & timelines" }, ui:Button{ ID = "save", Text = "Save" } },
    } })
  local it = sw:GetItems()
  local dl = drives()
  if #dl == 0 then it.drive:AddItem("No external drive connected") else for _, d in ipairs(dl) do it.drive:AddItem(driveName(d)) end end
  local function close() sw:Hide() end
  function sw.On.EDSet.Close(ev) close() end
  function sw.On.macPick.Clicked(ev) local p = fusion:RequestDir(it.mac.Text); if p then it.mac.Text = (string.gsub(fwd(p), "/$", "")) end end
  function sw.On.extPick.Clicked(ev) local p = fusion:RequestDir(it.ext.Text ~= "" and it.ext.Text or (WIN and "" or "/Volumes/")); if p then it.ext.Text = (string.gsub(fwd(p), "/$", "")); it.extOn.Checked = true end end
  function sw.On.driveBin.Clicked(ev)
    if #dl == 0 then return end
    local bin = dl[it.drive.CurrentIndex + 1] .. "/Bin"
    mkdirs(bin); it.ext.Text = bin; it.extOn.Checked = true
  end
  function sw.On.reset.Clicked(ev) it.folders.Text = DEF.folders; it.timelines.Text = DEF.timelines; it.size.Text = "match"; it.fps.Text = "match" end
  function sw.On.save.Clicked(ev)
    cfg.mac = fwd(trim(it.mac.Text)); cfg.ext = fwd(trim(it.ext.Text)); cfg.extOn = it.extOn.Checked and "1" or "0"
    cfg.folders = it.folders.Text; cfg.timelines = it.timelines.Text; cfg.size = trim(it.size.Text); cfg.fps = trim(it.fps.Text)
    if cfg.extOn ~= "1" then cfg.where = "mac" end
    saveConf(); close(); onSaved()
  end
  sw:Show()
end

------------------------------------------------------------------ main window
loadConf()
mkdirs(cfg.mac)

local win = disp:AddWindow({ ID = "EDWin", WindowTitle = "Edit Deck " .. VERSION .. " · DaVinci Resolve", Geometry = { 120, 120, 560, 560 },
  ui:VGroup{
    ui:HGroup{ Weight = 0,
      ui:LineEdit{ ID = "name", PlaceholderText = "New project — e.g. Nilesh Gym Edit" },
      ui:ComboBox{ ID = "where" },
      ui:Button{ ID = "create", Text = "Create project" } },
    ui:Tree{ ID = "list", SortingEnabled = false, Events = { ItemDoubleClicked = true } },
    ui:HGroup{ Weight = 0,
      ui:Button{ ID = "go", Text = "Set up / Open" },
      ui:Button{ ID = "sync", Text = "Sync bins" },
      ui:Button{ ID = "drp", Text = "Save .drp" } },
    ui:HGroup{ Weight = 0,
      ui:Button{ ID = "refresh", Text = "Refresh" },
      ui:Button{ ID = "openBin", Text = "Open Bin folder" },
      ui:Button{ ID = "settings", Text = "Settings" } },
    ui:Label{ ID = "status", Text = "Ready", WordWrap = true, Weight = 0 },
  } })
local itm = win:GetItems()
itm.list.ColumnCount = 3
itm.list:SetHeaderLabels({ "Project", "Where", "Status" })
itm.list.ColumnWidth[0] = 300

local function status(s) itm.status.Text = s end

local function draw()
  scan()
  itm.where:Clear()
  itm.where:AddItem("On " .. THIS_PC)
  if extOn() then itm.where:AddItem("On external drive"); if cfg.where == "ext" then itm.where.CurrentIndex = 1 end end
  itm.list:Clear()
  local cur, fresh = currentName(), 0
  for i, f in ipairs(found) do
    local row = itm.list:NewItem()
    if f.missing then
      row.Text[0] = driveName(f.path) .. " not connected"; row.Text[1] = f.kind; row.Text[2] = "—"
    else
      row.Text[0] = f.name; row.Text[1] = f.kind
      row.Text[2] = (f.name == cur and "open") or (f.ready and "ready — Open") or "new — Set up"
      if not f.ready then fresh = fresh + 1 end
    end
    row:SetData(0, "UserRole", i)
    itm.list:AddTopLevelItem(row)
  end
  if fresh > 0 then status(fresh .. " new folder(s) found — select one and click Set up / Open.") end
end

local function selected()
  local row = itm.list:CurrentItem()
  if not row then return nil end
  return found[tonumber(row:GetData(0, "UserRole"))]
end

local function goSelected()
  local f = selected()
  if not f or f.missing then status("Select a project in the list."); return end
  if f.ready then
    pm:SaveProject()
    if pm:LoadProject(f.name) then status("Opened " .. f.name) else status("Resolve couldn't open " .. f.name) end
  else
    status("Setting up " .. f.name .. "…")
    local _, msg = setup(f.dir, f.name); status(msg)
  end
  draw()
end

function win.On.EDWin.Close(ev) disp:ExitLoop() end
function win.On.list.ItemDoubleClicked(ev) goSelected() end
function win.On.go.Clicked(ev) goSelected() end
function win.On.create.Clicked(ev)
  local name = trim(string.gsub(itm.name.Text or "", '[/:*?"<>|]', ""))
  if name == "" then status("Type a project name."); return end
  local onDrive = extOn() and itm.where.CurrentIndex == 1
  if onDrive and not extReady() then status("External drive " .. driveName(cfg.ext) .. " isn't connected."); return end
  cfg.where = onDrive and "ext" or "mac"; saveConf()
  local dir = (onDrive and cfg.ext or cfg.mac) .. "/" .. name
  mkdirs(dir)
  status("Creating " .. name .. "…")
  local _, msg = setup(dir, name)
  itm.name.Text = ""
  status(msg); draw()
end
function win.On.sync.Clicked(ev) scan(); local _, msg = sync(); status(msg); draw() end
function win.On.drp.Clicked(ev) scan(); local _, msg = backup(); status(msg) end
function win.On.refresh.Clicked(ev) draw(); status("Refreshed") end
function win.On.openBin.Clicked(ev)
  local f = selected()
  local p = (f and not f.missing and f.dir) or cfg.mac
  bmd.openfileexternal("Open", WIN and (string.gsub(p, "/", "\\")) or p)
end
function win.On.settings.Clicked(ev) settingsWindow(function() draw(); status("Settings saved") end) end

draw()
win:Show()
disp:RunLoop()
win:Hide()
