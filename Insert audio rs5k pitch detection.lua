-- @description Add TAL-Sampler to new track and open UI
-- @version 1.1

local r = reaper

local CANDIDATES = {
  "VST3i: TAL-Sampler",
  "VST3: TAL-Sampler",
  "VSTi: TAL-Sampler",
  "VST: TAL-Sampler",
  "CLAPi: TAL-Sampler",
  "CLAP: TAL-Sampler",
  "TAL-Sampler"
}

local function find_or_add_fx(track)
  -- 0 = find only
  for i = 1, #CANDIDATES do
    local fx = r.TrackFX_AddByName(track, CANDIDATES[i], false, 0)
    if fx >= 0 then return fx, CANDIDATES[i], "found" end
  end

  -- -1 = insert if not found
  for i = 1, #CANDIDATES do
    local fx = r.TrackFX_AddByName(track, CANDIDATES[i], false, -1)
    if fx >= 0 then return fx, CANDIDATES[i], "inserted" end
  end

  return -1, nil, nil
end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

local idx = r.CountTracks(0)
local sel = r.GetSelectedTrack(0, 0)
if sel then
  idx = math.floor(r.GetMediaTrackInfo_Value(sel, "IP_TRACKNUMBER"))
end

r.InsertTrackAtIndex(idx, true)
local tr = r.GetTrack(0, idx)

local fx, used_name, mode = find_or_add_fx(tr)

if fx < 0 then
  r.DeleteTrack(tr)
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Add TAL-Sampler to new track", -1)
  r.MB(
    "REAPER не знайшов TAL-Sampler.\n\n" ..
    "Перевір FX Browser -> точну назву плагіна.\n" ..
    "Часто потрібно шукати не TAL-Sampler.vst3, а щось типу:\n" ..
    "VST3i: TAL-Sampler",
    "Error", 0
  )
  return
end

r.GetSetMediaTrackInfo_String(tr, "P_NAME", "TAL-Sampler", true)
r.SetOnlyTrackSelected(tr)
r.TrackFX_SetOpen(tr, fx, true)

r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Add TAL-Sampler to new track", -1)

r.MB("OK\nMode: " .. tostring(mode) .. "\nMatched as: " .. tostring(used_name), "Done", 0)