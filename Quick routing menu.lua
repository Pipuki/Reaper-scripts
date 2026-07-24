-- Smart Routing Menu
-- Vladislav routing concept

------------------------------------------------
-- popup menu
------------------------------------------------

local function showMenu(content)

  local title = "Hidden gfx window for routing menu"
  gfx.init(title,0,0,0,30,20)

  local hwnd = reaper.JS_Window_Find(title,true)

  local offset = 0

  if hwnd then
    offset = 7000
    reaper.JS_Window_Move(hwnd,-offset,-offset)
  end

  offset = reaper.GetOS():find("OSX") and 0 or offset

  gfx.x = gfx.mouse_x + offset
  gfx.y = gfx.mouse_y + offset

  local choice = gfx.showmenu(content)

  gfx.quit()

  return choice
end

------------------------------------------------
-- selected tracks
------------------------------------------------

local function getSelectedTracks()

  local t = {}

  for i=0,reaper.CountSelectedTracks(0)-1 do
    t[#t+1] = reaper.GetSelectedTrack(0,i)
  end

  return t
end

------------------------------------------------
-- track under mouse
------------------------------------------------

local function getTrackUnderMouse()

  local x,y = reaper.GetMousePosition()
  local track = reaper.GetTrackFromPoint(x,y)

  return track
end

------------------------------------------------
-- track name
------------------------------------------------

local function getTrackName(track)

  local _,name = reaper.GetTrackName(track)

  if name == "" then
    name = "this track"
  end

  return name
end

------------------------------------------------
-- keyword search
------------------------------------------------

local function findTracks(keywords)

  local tracks = {}
  local count = reaper.CountTracks(0)

  for i=0,count-1 do

    local track = reaper.GetTrack(0,i)

    local _,name = reaper.GetTrackName(track)

    local lname = name:lower()

    for _,word in ipairs(keywords) do

      if lname:find(word) then
        tracks[#tracks+1] = track
        break
      end

    end

  end

  return tracks
end

------------------------------------------------
-- ensure channel count
------------------------------------------------

local function ensureChannels(track,ch)

  local current = reaper.GetMediaTrackInfo_Value(track,"I_NCHAN")

  if current < ch then
    reaper.SetMediaTrackInfo_Value(track,"I_NCHAN",ch)
  end

end

------------------------------------------------
-- create send
------------------------------------------------

-- Перевірка, чи існує send між src і dst з конкретними каналами
local function hasSendToTrack(src,dst,src_ch,dst_ch)
    local count = reaper.GetTrackNumSends(src,0) -- 0 = sends
    for i=0,count-1 do
        local send_dst = reaper.GetTrackSendInfo_Value(src,0,i,"P_DESTTRACK")
        local send_src_ch = reaper.GetTrackSendInfo_Value(src,0,i,"I_SRCCHAN")
        local send_dst_ch = reaper.GetTrackSendInfo_Value(src,0,i,"I_DSTCHAN")
        if send_dst == dst and send_src_ch == src_ch and send_dst_ch == dst_ch then
            return true
        end
    end
    return false
end

-- Створення send тільки якщо його немає
local function createSendUnique(src,dst,src_ch,dst_ch)
    if hasSendToTrack(src,dst,src_ch,dst_ch) then return false end
    local send = reaper.CreateTrackSend(src,dst)
    reaper.SetTrackSendInfo_Value(src,0,send,"I_SRCCHAN",src_ch)
    reaper.SetTrackSendInfo_Value(src,0,send,"I_DSTCHAN",dst_ch)
    reaper.SetTrackSendInfo_Value(src,0,send,"D_VOL",1)
    reaper.SetTrackSendInfo_Value(src,0,send,"I_SENDMODE",0)
    return true
end

------------------------------------------------
-- PRO-C3 DETECTION
------------------------------------------------

local function hasProC_SC(track)
  local fxCount = reaper.TrackFX_GetCount(track)
  for i=0,fxCount-1 do
    local retval, name = reaper.TrackFX_GetFXName(track,i,"")
    name = name:lower()
    if name:find("pro%-c") and name:find("%(sc%)") then
      return true
    end
  end
  return false
end

------------------------------------------------
-- ENSURE PRO-C3
------------------------------------------------

local pasteFX = reaper.NamedCommandLookup("_S&M_PASTE_TRACKFXCHAIN120")

local function ensureProC_SC(track)
  if hasProC_SC(track) then return end
  reaper.SetOnlyTrackSelected(track)
  reaper.Main_OnCommand(pasteFX,0)
end

------------------------------------------------
-- KEYWORDS
------------------------------------------------

local send_keywords = {
"send",
"reverb",
"delay",
"compressor"
}

local side_keywords = {
"receive",
"side chain",
"s ch",
"sc",
"kick",
"snare"
}

------------------------------------------------
-- context
------------------------------------------------

local selected = getSelectedTracks()

if #selected == 0 then return end

local mouseTrack = getTrackUnderMouse()

if not mouseTrack then return end

local sendTracks = findTracks(send_keywords)
local sideTracks = findTracks(side_keywords)

------------------------------------------------
-- build menu
------------------------------------------------

local menu = ""

local mouseName = getTrackName(mouseTrack)

menu = menu.."🔺 Send to ("..mouseName..")|"

for i,track in ipairs(sendTracks) do
  menu = menu..getTrackName(track).."|"
end

menu = menu.."|"

menu = menu.."🔻 Side chaine from ("..mouseName..")|"

for i,track in ipairs(sideTracks) do
  menu = menu..getTrackName(track).."|"
end

------------------------------------------------
-- show menu
------------------------------------------------

local choice = showMenu(menu)

if choice == 0 then return end

------------------------------------------------
-- routing
------------------------------------------------

reaper.Undo_BeginBlock()

local sendCount = #sendTracks
local sideStart = sendCount + 2

------------------------------------------------
-- SEND to mouse track
------------------------------------------------

if choice == 1 then

  for _,src in ipairs(selected) do
    createSendUnique(src,mouseTrack,0,0)
  end

end

------------------------------------------------
-- SEND to bus tracks
------------------------------------------------

if choice > 1 and choice <= sendCount+1 then

  local dst = sendTracks[choice-1]

  for _,src in ipairs(selected) do
    createSendUnique(src,dst,0,0)
  end

end

------------------------------------------------
-- SIDECHAIN from mouse track
------------------------------------------------

if choice == sideStart then

  for _,dst in ipairs(selected) do

    ensureChannels(dst,4)

    ensureProC_SC(dst)

    createSendUnique(mouseTrack,dst,0,2)

  end

end

------------------------------------------------
-- SIDECHAIN from keyword tracks
------------------------------------------------

if choice > sideStart then

  local index = choice - sideStart
  local src = sideTracks[index]

  for _,dst in ipairs(selected) do

    ensureChannels(dst,4)

    ensureProC_SC(dst)

    createSendUnique(src,dst,0,2)

  end

end

reaper.Undo_EndBlock("Smart routing",-1)