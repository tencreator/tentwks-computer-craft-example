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
  version = "",
  picked = nil,
  cursor = 1,
}

local function colour()
  return term.isColor and term.isColor()
end

local function C(name)
  if not colour() then
    if name == "bg" or name == "panel" or name == "header" then return colours.black end
    if name == "button" or name == "row" or name == "input" then return colours.black end
    if name == "buttonText" or name == "muted" then return colours.white end
    if name == "select" or name == "playing" then return colours.white end
    if name == "selectText" then return colours.black end
    return colours.white
  end
  local map = {
    bg = colours.black,
    panel = colours.grey,
    fg = colours.white,
    header = colours.blue,
    accent = colours.cyan,
    playing = colours.lime,
    muted = colours.lightGrey,
    button = colours.grey,
    buttonText = colours.white,
    danger = colours.red,
    warn = colours.orange,
    select = colours.cyan,
    selectText = colours.black,
    row = colours.grey,
    input = colours.grey,
    idle = colours.lightGrey,
  }
  return map[name] or colours.white
end

local function clip(s, w)
  s = tostring(s or "")
  if w <= 0 then return "" end
  if #s <= w then return s end
  if w <= 1 then return s:sub(1, w) end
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
  if w <= 0 or h <= 0 then return end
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

local function bar(value, width)
  width = math.max(4, width)
  value = math.max(0, math.min(1, tonumber(value) or 0))
  local filled = math.floor(value * width + 0.5)
  return string.rep("#", filled) .. string.rep("-", width - filled)
end

local function button(disp, x, y, w, label, action, data, active)
  if w <= 0 then return end
  local bg = active and C("select") or C("button")
  local fg = active and C("selectText") or C("buttonText")
  if not colour() then
    bg = active and colours.white or colours.black
    fg = active and colours.black or colours.white
  end
  local text = clip(label, w)
  local left = math.floor((w - #text) / 2)
  fill(x, y, w, 1, bg)
  writeAt(x + left, y, text, fg, bg)
  addHit(disp, x, y, x + w - 1, y, action, data)
end

local function buttonRow(disp, y, w, labels)
  local n = #labels
  if n == 0 then return end
  local gap = w >= 30 and 1 or 0
  local usable = w - gap * (n - 1)
  local bw = math.max(3, math.floor(usable / n))
  local x = 1
  for i = 1, n do
    local width = (i == n) and (w - x + 1) or bw
    button(disp, x, y, width, labels[i][1], labels[i][2], labels[i][3], labels[i][4])
    x = x + width + gap
  end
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
        -- Default 1x1 monitors are only 7x5, which cannot fit this UI.
        if mon.getSize and mon.setTextScale then
          local mw, mh = mon.getSize()
          if mw < 26 or mh < 14 then
            mon.setTextScale(0.5)
          end
        end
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

local function playingCount()
  local n = 0
  for i = 1, #ui.zones do
    if ui.zones[i].playing then n = n + 1 end
  end
  return n
end

local function nowPlayingInfo()
  if ui.selected == "*" then
    return {
      title = playingCount() .. " zone(s) playing",
      artist = "Target: all zones",
      volume = ui.zones[1] and ui.zones[1].volume or 0.8,
      range = ui.zones[1] and ui.zones[1].range or 16,
      playing = playingCount() > 0,
    }
  end
  local z = selectedZone()
  if not z then
    return { title = "No zones yet", artist = "Waiting for speakers", volume = 0.8, range = 16, playing = false }
  end
  if z.playing and z.song then
    return {
      title = z.song.title or ("Song #" .. tostring(z.song.id)),
      artist = z.song.artist or "",
      volume = z.volume or 0.8,
      range = z.range or 16,
      playing = true,
    }
  end
  return {
    title = "Idle",
    artist = z.name,
    volume = z.volume or 0.8,
    range = z.range or 16,
    playing = false,
  }
end

local function zoneStatus(z)
  if not z.online then return "offline", C("danger") end
  if z.playing and z.song then return clip(z.song.title or "playing", 14), C("playing") end
  return "idle", C("idle")
end

local function drawHeader(disp, w, title)
  fill(1, 1, w, 1, C("header"))
  local right = ui.version ~= "" and ("v" .. ui.version) or ""
  local left = " " .. title
  if right ~= "" and #left + #right + 2 <= w then
    writeAt(1, 1, left, C("fg"), C("header"))
    writeAt(w - #right, 1, right .. " ", C("fg"), C("header"))
  else
    writeAt(1, 1, pad(left, w), C("fg"), C("header"))
  end
end

local function drawFooter(disp, w, h, compact)
  fill(1, h, w, 1, C("bg"))
  local msg = ui.message
  if ui.typing then
    msg = "Search: " .. ui.search .. "_"
  elseif msg == "" then
    msg = compact and "1 home  2 find  3 queue" or "Arrows move   Enter play   / search   Space stop"
  end
  writeAt(1, h, pad(" " .. msg, w), C("muted"), C("bg"))
end

local function drawNav(disp, w, y)
  buttonRow(disp, y, w, {
    { "Home", "page", "home", ui.page == "home" },
    { "Find", "page", "find", ui.page == "find" },
    { "Queue", "page", "queue", ui.page == "queue" },
  })
end

local function homeMetrics(w, h)
  local buttons = math.max(4, h - 2)
  local showCard = h >= 11
  local showVol = h >= 13
  local cardH = 0
  if showCard then
    cardH = showVol and 4 or 3
  end
  local cardTop = 3
  local zonesLabel = showCard and (cardTop + cardH) or 4
  local listTop = zonesLabel + 1
  local listBot = buttons - 1
  if listBot < listTop then
    listBot = listTop
  end
  return {
    compact = w < 32 or h < 14,
    showCard = showCard,
    showVol = showVol,
    cardTop = cardTop,
    cardH = cardH,
    zonesLabel = zonesLabel,
    listTop = listTop,
    listBot = listBot,
    buttons = buttons,
  }
end

local function drawHome(disp, w, h, compact)
  local info = nowPlayingInfo()
  local m = homeMetrics(w, h)
  local cardBg = colour() and colours.grey or colours.black
  if m.showCard then
    fill(1, m.cardTop, w, m.cardH, cardBg)
    writeAt(2, m.cardTop, clip(info.playing and "NOW PLAYING" or "READY", w - 2), C("accent"), cardBg)
    writeAt(2, m.cardTop + 1, clip(info.title, w - 2), info.playing and C("playing") or C("fg"), cardBg)
    writeAt(2, m.cardTop + 2, clip(info.artist, w - 2), C("muted"), cardBg)
    if m.showVol then
      local volPct = math.floor((info.volume or 0) * 100 + 0.5)
      local barW = math.max(6, math.min(12, w - 22))
      writeAt(2, m.cardTop + 3, clip("Vol " .. bar(info.volume, barW) .. " " .. volPct .. "%  Rng " .. tostring(info.range), w - 2), C("fg"), cardBg)
    end
  else
    writeAt(1, 3, pad(" " .. clip(info.title, w - 2), w), info.playing and C("playing") or C("fg"), C("bg"))
  end

  local listTop = m.listTop
  local listBot = m.listBot
  if m.showCard or h >= 8 then
    writeAt(2, m.zonesLabel, "Zones", C("accent"), C("bg"))
  end

  local rows = { { name = "*", online = true, playing = false } }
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
      local bg = selected and C("select") or C("bg")
      local fg = selected and C("selectText") or C("fg")
      local name = z.name == "*" and "all zones" or z.name
      local status, statusColour = " ", C("muted")
      if z.name ~= "*" then
        status, statusColour = zoneStatus(z)
      else
        status = playingCount() .. " playing"
      end
      fill(1, y, w, 1, bg)
      writeAt(1, y, pad((selected and " > " or "   ") .. name, math.max(8, w - #status - 2)), fg, bg)
      writeAt(math.max(1, w - #status), y, status, selected and fg or statusColour, bg)
      addHit(disp, 1, y, w, y, "select", z.name)
    else
      fill(1, y, w, 1, C("bg"))
    end
  end

  local labels = {
    { "Play", "play" },
    { "Stop", "stop" },
    { "Skip", "skip" },
    { "Vol-", "vol", -0.1 },
    { "Vol+", "vol", 0.1 },
  }
  if w >= 36 then
    labels[#labels + 1] = { "Rng-", "range", -4 }
    labels[#labels + 1] = { "Rng+", "range", 4 }
  end
  buttonRow(disp, m.buttons, w, labels)
end

local function drawFind(disp, w, h, compact)
  local box = ui.typing and (ui.search .. "_") or (ui.search ~= "" and ui.search or "tap to search")
  fill(1, 3, w, 1, C("input"))
  writeAt(1, 3, pad(" " .. box, w), ui.search == "" and not ui.typing and C("muted") or C("fg"), C("input"))
  addHit(disp, 1, 3, w, 3, "type", true)

  button(disp, 1, 4, math.min(10, w), "Search", "search", true, false)
  if ui.searchError then
    writeAt(12, 4, clip(ui.searchError, math.max(1, w - 12)), C("danger"), C("bg"))
  elseif ui.picked then
    writeAt(12, 4, clip("Selected: " .. (ui.picked.title or "song"), math.max(1, w - 12)), C("playing"), C("bg"))
  else
    writeAt(12, 4, clip("Tap a song to select", math.max(1, w - 12)), C("muted"), C("bg"))
  end

  local top = 6
  local bot = h - 4
  local visible = math.max(1, bot - top + 1)
  if ui.resultScroll > math.max(0, #ui.results - visible) then
    ui.resultScroll = math.max(0, #ui.results - visible)
  end
  for i = 1, visible do
    local song = ui.results[i + ui.resultScroll]
    local y = top + i - 1
    if song then
      local picked = (ui.picked and ui.picked.id == song.id) or (ui.cursor == i + ui.resultScroll)
      local bg = picked and C("select") or C("bg")
      local fg = picked and C("selectText") or C("fg")
      local line = clip((song.title or "?") .. "  " .. (song.artist or ""), w - 2)
      fill(1, y, w, 1, bg)
      writeAt(1, y, pad(" " .. line, w), fg, bg)
      addHit(disp, 1, y, w, y, "pick", song)
    else
      fill(1, y, w, 1, C("bg"))
    end
  end
  buttonRow(disp, h - 2, w, {
    { "Play", "play_pick", nil, ui.picked ~= nil },
    { "Queue", "queue_pick", nil, false },
  })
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
  local heading = z and ("Queue  " .. z.name) or "Queue  pick a zone"
  writeAt(2, 3, clip(heading, w - 2), C("accent"), C("bg"))
  local top = 5
  local bot = h - 4
  if not z then
    writeAt(2, 5, "Select a zone on Home.", C("muted"), C("bg"))
  elseif #queue == 0 then
    writeAt(2, 5, "Queue is empty.", C("muted"), C("bg"))
  else
    for i = 1, math.max(1, bot - top + 1) do
      local song = queue[i]
      local y = top + i - 1
      if song then
        local line = i .. ". " .. (song.title or "?") .. "  " .. (song.artist or "")
        writeAt(1, y, pad(" " .. clip(line, w - 2), w), C("fg"), C("bg"))
      end
    end
  end
  buttonRow(disp, h - 2, w, {
    { "Skip", "skip" },
    { "Clear", "clear_queue" },
  })
end

local function drawNode(disp, w, h)
  local st = ui.nodeStatus or {}
  drawHeader(disp, w, "Zone " .. tostring(st.zone or "?"))
  local cardBg = colour() and colours.grey or colours.black
  fill(1, 3, w, 5, cardBg)
  writeAt(2, 3, "NODE", C("accent"), cardBg)
  writeAt(2, 4, "Controller  " .. (ui.controllerId and ("#" .. ui.controllerId) or "searching"), C("muted"), cardBg)
  writeAt(2, 5, "Speakers    " .. tostring(st.speakers or 0), C("fg"), cardBg)
  if st.playing and st.song then
    writeAt(2, 6, clip(st.song.title or "Playing", w - 2), C("playing"), cardBg)
    writeAt(2, 7, clip(st.song.artist or "", w - 2), C("muted"), cardBg)
  else
    writeAt(2, 6, "Idle", C("muted"), cardBg)
    writeAt(2, 7, "Waiting for controller", C("muted"), cardBg)
  end
  writeAt(2, 9, "Queue  " .. tostring(st.queue and #st.queue or 0), C("fg"), C("bg"))
  writeAt(1, h, pad(" Follows the controller", w), C("muted"), C("bg"))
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
    drawHeader(disp, w, "Jukebox  " .. ui.role)
    drawNav(disp, w, 2)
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

function M.start(role, version)
  ui.role = role
  ui.page = "home"
  ui.canControl = role ~= "node"
  ui.version = version or ""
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
    ui.cursor = 1
    ui.message = #ui.results .. " result(s)  |  tap to select"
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
          ui.cursor = math.max(1, (ui.cursor or 1) - 1)
          if ui.cursor <= ui.resultScroll then
            ui.resultScroll = math.max(0, ui.cursor - 1)
          end
          if ui.results[ui.cursor] then
            action, data = "pick", ui.results[ui.cursor]
          end
        else
          ui.scroll = math.max(0, ui.scroll - 1)
        end
      elseif a == keys.down then
        if ui.page == "find" then
          ui.cursor = math.min(#ui.results, (ui.cursor or 1) + 1)
          if ui.results[ui.cursor] then
            action, data = "pick", ui.results[ui.cursor]
          end
        else
          ui.scroll = ui.scroll + 1
        end
      elseif a == keys.enter and ui.page == "find" then
        if ui.picked then
          action = "play_pick"
        elseif ui.results[ui.cursor or 1] then
          action, data = "pick", ui.results[ui.cursor or 1]
        end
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
    for i = 1, #ui.results do
      if ui.results[i].id == data.id then
        ui.cursor = i
        break
      end
    end
    ui.message = "Selected " .. (data.title or "song") .. "  |  Play or Queue"
    return nil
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
      ui.message = "Playing " .. (ui.picked.title or "song")
      return { action = "play", zones = targetZones(), songId = ui.picked.id }
    end
    ui.message = "Select a song first"
    return nil
  elseif action == "queue_pick" then
    if ui.picked then
      ui.message = "Queued " .. (ui.picked.title or "song")
      return { action = "enqueue", zones = targetZones(), songId = ui.picked.id }
    end
    ui.message = "Select a song first"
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
