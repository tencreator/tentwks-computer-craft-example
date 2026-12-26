-- Adaptive jukebox UI for computers, pockets, and monitors.

local speakers = require("sdjuke.speakers")

local M = {}

local ui = {
  role = "controller",
  page = "home",
  selected = "*",
  zones = {},
  hits = {},
  displays = {},
  search = "",
  results = {},
  searchError = nil,
  typing = false,
  message = "",
  scroll = 0,
  resultScroll = 0,
  catalog = nil,
  canControl = true,
}

local function colour()
  return term.isColor and term.isColor()
end

local function C(name)
  if not colour() then
    if name == "bg" then return colours.black end
    if name == "header" then return colours.black end
    if name == "button" then return colours.white end
    if name == "buttonText" then return colours.black end
    if name == "muted" then return colours.white end
    return colours.white
  end
  local map = {
    bg = colours.black,
    fg = colours.white,
    header = colours.blue,
    accent = colours.cyan,
    playing = colours.lime,
    muted = colours.grey,
    button = colours.grey,
    buttonText = colours.white,
    danger = colours.red,
    warn = colours.orange,
    select = colours.cyan,
    selectText = colours.black,
  }
  return map[name] or colours.white
end

local function clip(s, w)
  s = tostring(s or "")
  if #s <= w then
    return s
  end
  if w <= 1 then
    return s:sub(1, w)
  end
  return s:sub(1, w - 1) .. "."
end

local function pad(s, w)
  s = clip(s, w)
  return s .. string.rep(" ", math.max(0, w - #s))
end

local function addHit(disp, x1, y1, x2, y2, action, data)
  local list = ui.hits[disp.id]
  list[#list + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, action = action, data = data }
end

local function fill(x, y, w, h, bg)
  term.setBackgroundColour(bg)
  for row = 0, h - 1 do
    term.setCursorPos(x, y + row)
    term.write(string.rep(" ", w))
  end
end

local function writeAt(x, y, text, fg, bg)
  if bg then term.setBackgroundColour(bg) end
  if fg then term.setTextColour(fg) end
  term.setCursorPos(x, y)
  term.write(text)
end

local function button(disp, x, y, w, label, action, data, active)
  local bg = active and C("select") or C("button")
  local fg = active and C("selectText") or C("buttonText")
  if not colour() then
    bg = active and colours.white or colours.black
    fg = active and colours.black or colours.white
  end
  fill(x, y, w, 1, bg)
  writeAt(x, y, pad(" " .. label, w), fg, bg)
  addHit(disp, x, y, x + w - 1, y, action, data)
end

function M.refreshDisplays()
  ui.displays = {
    { id = "term", term = term.native and term.native() or term, kind = "term" },
  }
  local names = peripheral.getNames()
  table.sort(names)
  for i = 1, #names do
    local name = names[i]
    if peripheral.getType(name) == "monitor" then
      local mon = peripheral.wrap(name)
      if mon then
        ui.displays[#ui.displays + 1] = { id = name, term = mon, kind = "monitor" }
      end
    end
  end
end

local function selectedZone()
  if ui.selected == "*" then
    return nil
  end
  for i = 1, #ui.zones do
    if ui.zones[i].name == ui.selected then
      return ui.zones[i]
    end
  end
  return ui.zones[1]
end

local function nowPlayingText()
  if ui.selected == "*" then
    local playing = 0
    for i = 1, #ui.zones do
      if ui.zones[i].playing then
        playing = playing + 1
      end
    end
    return playing .. " zone(s) playing", "Target: all zones"
  end
  local z = selectedZone()
  if not z then
    return "No zones yet", "Waiting for speakers"
  end
  if z.playing and z.song then
    return z.song.title or ("Song #" .. tostring(z.song.id)), z.song.artist or ""
  end
  return "Idle", z.name
end

local function zoneSummary(z)
  if not z.online then
    return "offline"
  end
  if z.playing and z.song then
    return clip(z.song.title or "playing", 12)
  end
  return "idle"
end

local function drawHeader(disp, w, title)
  fill(1, 1, w, 1, C("header"))
  writeAt(1, 1, pad(" " .. title, w), C("fg"), C("header"))
end

local function drawFooter(disp, w, h, compact)
  local y = h
  fill(1, y, w, 1, C("bg"))
  local msg = ui.message
  if ui.typing then
    msg = "Search: " .. ui.search .. "_"
  elseif msg == "" then
    msg = compact and "1 home 2 find 3 queue" or "Arrows move  Enter play  / search  S stop"
  end
  writeAt(1, y, pad(msg, w), C("muted"), C("bg"))
end

local function drawNav(disp, w, y, compact)
  local labels = {
    { "Home", "page", "home" },
    { "Find", "page", "find" },
    { "Queue", "page", "queue" },
  }
  local bw = math.max(6, math.floor(w / 3))
  for i = 1, #labels do
    local x = 1 + (i - 1) * bw
    local width = (i == #labels) and (w - x + 1) or bw
    button(disp, x, y, width, labels[i][1], labels[i][2], labels[i][3], ui.page == labels[i][3])
  end
end

local function drawHome(disp, w, h, compact)
  local title, subtitle = nowPlayingText()
  writeAt(2, 3, clip(title, w - 2), C("playing"), C("bg"))
  writeAt(2, 4, clip(subtitle, w - 2), C("muted"), C("bg"))

  local listTop = 6
  local listBot = compact and (h - 5) or (h - 6)
  writeAt(2, 5, "Zones", C("accent"), C("bg"))

  local rows = { { name = "*", label = "all zones", online = true, playing = false } }
  for i = 1, #ui.zones do
    rows[#rows + 1] = ui.zones[i]
  end
  local visible = math.max(1, listBot - listTop + 1)
  if ui.scroll > math.max(0, #rows - visible) then
    ui.scroll = math.max(0, #rows - visible)
  end
  for i = 1, visible do
    local z = rows[i + ui.scroll]
    local y = listTop + i - 1
    if z then
      local selected = ui.selected == z.name
      local mark = selected and ">" or " "
      local status = z.name == "*" and "" or zoneSummary(z)
      local line = mark .. pad(z.name == "*" and "all" or z.name, compact and 8 or 12) .. " " .. status
      local fg = selected and C("select") or (z.online == false and C("danger") or C("fg"))
      writeAt(1, y, pad(line, w), fg, C("bg"))
      addHit(disp, 1, y, w, y, "select", z.name)
    else
      writeAt(1, y, string.rep(" ", w), C("fg"), C("bg"))
    end
  end

  local by = h - 3
  if compact then
    by = h - 3
  end
  local labels = {
    { "Play", "play" },
    { "Stop", "stop" },
    { "Skip", "skip" },
    { "Vol-", "vol", -0.1 },
    { "Vol+", "vol", 0.1 },
  }
  if not compact then
    labels[#labels + 1] = { "Rng-", "range", -4 }
    labels[#labels + 1] = { "Rng+", "range", 4 }
  end
  local bw = math.max(4, math.floor(w / #labels))
  for i = 1, #labels do
    local x = 1 + (i - 1) * bw
    local width = (i == #labels) and (w - x + 1) or bw
    button(disp, x, by, width, labels[i][1], labels[i][2], labels[i][3], false)
  end
end

local function drawFind(disp, w, h, compact)
  writeAt(2, 3, clip("Find  " .. (ui.typing and (ui.search .. "_") or (ui.search ~= "" and ui.search or "tap here to type")), w - 2), C("accent"), C("bg"))
  addHit(disp, 1, 3, w, 3, "type", true)
  button(disp, 1, 4, math.min(10, w), "Search", "search", true, false)
  if ui.searchError then
    writeAt(12, 4, clip(ui.searchError, w - 12), C("danger"), C("bg"))
  end
  local top = 6
  local bot = h - 3
  local visible = math.max(1, bot - top + 1)
  if ui.resultScroll > math.max(0, #ui.results - visible) then
    ui.resultScroll = math.max(0, #ui.results - visible)
  end
  for i = 1, visible do
    local song = ui.results[i + ui.resultScroll]
    local y = top + i - 1
    if song then
      local line = clip((song.title or "?") .. " - " .. (song.artist or ""), w - 1)
      writeAt(1, y, pad(" " .. line, w), C("fg"), C("bg"))
      addHit(disp, 1, y, w, y, "pick", song)
    else
      writeAt(1, y, string.rep(" ", w), C("fg"), C("bg"))
    end
  end
  button(disp, 1, h - 2, math.floor(w / 2), "Play sel", "play_pick", false, false)
  button(disp, math.floor(w / 2) + 1, h - 2, w - math.floor(w / 2), "Queue sel", "queue_pick", false, false)
end

local function currentQueue()
  local z = selectedZone()
  if z then
    return z.queue or {}, z
  end
  return {}, nil
end

local function drawQueue(disp, w, h, compact)
  local queue, z = currentQueue()
  local heading = z and ("Queue: " .. z.name) or "Queue: pick a zone"
  writeAt(2, 3, clip(heading, w - 2), C("accent"), C("bg"))
  local top = 5
  local bot = h - 3
  if not z then
    writeAt(2, 5, "Select a zone on Home.", C("muted"), C("bg"))
  elseif #queue == 0 then
    writeAt(2, 5, "Queue is empty.", C("muted"), C("bg"))
  else
    for i = 1, math.max(1, bot - top + 1) do
      local song = queue[i]
      local y = top + i - 1
      if song then
        writeAt(1, y, pad(" " .. i .. ". " .. clip((song.title or "?") .. " - " .. (song.artist or ""), w - 5), w), C("fg"), C("bg"))
      end
    end
  end
  button(disp, 1, h - 2, math.floor(w / 2), "Skip", "skip", nil, false)
  button(disp, math.floor(w / 2) + 1, h - 2, w - math.floor(w / 2), "Clear", "clear_queue", nil, false)
end

local function drawNode(disp, w, h)
  local st = ui.nodeStatus or {}
  drawHeader(disp, w, "Zone " .. tostring(st.zone or "?"))
  writeAt(2, 3, "Controller: " .. (ui.controllerId and ("#" .. ui.controllerId) or "searching"), C("muted"), C("bg"))
  writeAt(2, 4, "Speakers: " .. tostring(st.speakers or 0), C("fg"), C("bg"))
  if st.playing and st.song then
    writeAt(2, 6, clip(st.song.title or "Playing", w - 2), C("playing"), C("bg"))
    writeAt(2, 7, clip(st.song.artist or "", w - 2), C("muted"), C("bg"))
  else
    writeAt(2, 6, "Idle", C("muted"), C("bg"))
  end
  writeAt(2, 9, "Queue: " .. tostring(st.queue and #st.queue or 0), C("fg"), C("bg"))
  writeAt(2, h, pad("Node follows the controller", w), C("muted"), C("bg"))
end

local function drawOne(disp)
  local prev = term.redirect(disp.term)
  local w, h = term.getSize()
  ui.hits[disp.id] = {}
  term.setBackgroundColour(C("bg"))
  term.setTextColour(C("fg"))
  term.clear()

  local compact = w < 40 or h < 16
  if ui.role == "node" then
    drawNode(disp, w, h)
  else
    local roleLabel = ui.role
    drawHeader(disp, w, "Soundtrack  " .. roleLabel)
    drawNav(disp, w, 2, compact)
    if ui.page == "find" then
      drawFind(disp, w, h, compact)
    elseif ui.page == "queue" then
      drawQueue(disp, w, h, compact)
    else
      drawHome(disp, w, h, compact)
    end
    drawFooter(disp, w, h, compact)
  end
  term.redirect(prev)
end

function M.draw()
  if #ui.displays == 0 then
    M.refreshDisplays()
  end
  for i = 1, #ui.displays do
    drawOne(ui.displays[i])
  end
end

function M.setState(snapshot)
  ui.zones = (snapshot and snapshot.zones) or {}
  if ui.selected ~= "*" then
    local found = false
    for i = 1, #ui.zones do
      if ui.zones[i].name == ui.selected then
        found = true
        break
      end
    end
    if not found then
      ui.selected = ui.zones[1] and ui.zones[1].name or "*"
    end
  end
end

function M.setNodeStatus(st, controllerId)
  ui.nodeStatus = st
  ui.controllerId = controllerId
end

function M.setMessage(msg)
  ui.message = msg or ""
end

function M.start(role)
  ui.role = role
  ui.page = "home"
  ui.canControl = role ~= "node"
  M.refreshDisplays()
  local info = speakers.catalogInfo()
  ui.catalog = info
  if info and info.success then
    ui.message = tostring(info.songCount or 0) .. " songs"
  elseif info and info.error then
    ui.message = info.error
  end
end

local function hitTest(dispId, x, y)
  local list = ui.hits[dispId]
  if not list then
    return nil
  end
  for i = 1, #list do
    local h = list[i]
    if x >= h.x1 and x <= h.x2 and y >= h.y1 and y <= h.y2 then
      return h
    end
  end
  return nil
end

local function runSearch()
  local ok, songsOrErr = speakers.search(ui.search, 40)
  if ok then
    ui.results = songsOrErr
    ui.searchError = nil
    ui.resultScroll = 0
    ui.message = #ui.results .. " result(s)"
  else
    ui.results = {}
    ui.searchError = songsOrErr
    ui.message = songsOrErr
  end
  ui.typing = false
end

local function targetZones()
  return ui.selected or "*"
end

function M.handle(ev, a, b, c)
  local action, data
  if ev == "monitor_touch" then
    local hit = hitTest(a, b, c)
    if hit then
      action, data = hit.action, hit.data
    end
  elseif ev == "mouse_click" then
    local hit = hitTest("term", b, c)
    if hit then
      action, data = hit.action, hit.data
    end
  elseif ev == "mouse_scroll" and ui.page == "home" then
    ui.scroll = math.max(0, ui.scroll + a)
  elseif ev == "mouse_scroll" and ui.page == "find" then
    ui.resultScroll = math.max(0, ui.resultScroll + a)
  elseif ev == "char" and ui.typing then
    ui.search = ui.search .. a
  elseif ev == "key" then
    if ui.typing then
      if a == keys.backspace then
        ui.search = ui.search:sub(1, -2)
      elseif a == keys.enter then
        runSearch()
      elseif a == keys.escape then
        ui.typing = false
      end
    else
      if a == keys.slash then
        ui.page = "find"
        ui.typing = true
      elseif a == keys.one then
        ui.page = "home"
      elseif a == keys.two then
        ui.page = "find"
      elseif a == keys.three then
        ui.page = "queue"
      elseif a == keys.up then
        if ui.page == "find" then
          ui.resultScroll = math.max(0, ui.resultScroll - 1)
        else
          ui.scroll = math.max(0, ui.scroll - 1)
        end
      elseif a == keys.down then
        if ui.page == "find" then
          ui.resultScroll = ui.resultScroll + 1
        else
          ui.scroll = ui.scroll + 1
        end
      elseif a == keys.enter and ui.page == "find" and ui.results[1 + ui.resultScroll] then
        action, data = "pick", ui.results[1 + ui.resultScroll]
      elseif a == keys.space then
        action = "stop"
      end
    end
  elseif ev == "peripheral" or ev == "peripheral_detach" or ev == "monitor_resize" then
    M.refreshDisplays()
  end

  if not action then
    return nil
  end

  if action == "page" then
    ui.page = data
    if data == "find" and #ui.results == 0 then
      runSearch()
    end
    return nil
  elseif action == "select" then
    ui.selected = data
    return nil
  elseif action == "type" then
    ui.page = "find"
    ui.typing = true
    return nil
  elseif action == "search" then
    if ui.search == "" then
      ui.typing = true
    else
      runSearch()
    end
    return nil
  elseif action == "pick" then
    ui.picked = data
    ui.message = "Selected " .. (data.title or "song")
    return { action = "play", zones = targetZones(), songId = data.id }
  elseif action == "play" then
    if ui.picked then
      return { action = "play", zones = targetZones(), songId = ui.picked.id }
    end
    ui.page = "find"
    ui.typing = true
    ui.message = "Pick a song"
    return nil
  elseif action == "play_pick" then
    if ui.picked then
      return { action = "play", zones = targetZones(), songId = ui.picked.id }
    end
    return nil
  elseif action == "queue_pick" then
    if ui.picked then
      return { action = "enqueue", zones = targetZones(), songId = ui.picked.id }
    end
    return nil
  elseif action == "stop" then
    return { action = "stop", zones = targetZones() }
  elseif action == "skip" then
    return { action = "skip", zones = targetZones() }
  elseif action == "clear_queue" then
    return { action = "clear_queue", zones = targetZones() }
  elseif action == "vol" then
    local z = selectedZone()
    local current = (z and z.volume) or 0.8
    if ui.selected == "*" then
      current = 0.8
      if ui.zones[1] then current = ui.zones[1].volume or 0.8 end
    end
    local nextVol = math.max(0, math.min(1, current + (data or 0)))
    return { action = "volume", zones = targetZones(), volume = nextVol }
  elseif action == "range" then
    local z = selectedZone()
    local current = (z and z.range) or 16
    if ui.selected == "*" and ui.zones[1] then
      current = ui.zones[1].range or 16
    end
    local nextRange = math.max(1, math.min(64, current + (data or 0)))
    return { action = "range", zones = targetZones(), range = nextRange }
  end
  return nil
end

return M
