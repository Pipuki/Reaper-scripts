-- @description Media Explorer sample to HISE instrument
-- @author Codex
-- @version 0.1
-- @about
--   Creates a new track, inserts HISE, and writes the last previewed Media Explorer
--   sample path to Scripts/User/HISE Sampler Import/last_import.json.
--   The HISE instrument can read this JSON later to load/analyze/map the sample.

local r = reaper

local SCRIPT_NAME = "Media Explorer sample to HISE instrument"
local FX_CANDIDATES = {
  "VSTi: HISE",
  "VST: HISE",
  "HISE",
  "VSTi: HISE_x64",
  "VST: HISE_x64",
  "HISE_x64",
}

local AUDIO_EXTENSIONS = {
  wav = true,
  wave = true,
  aif = true,
  aiff = true,
  flac = true,
  ogg = true,
  mp3 = true,
}

local function sep()
  return package.config:sub(1, 1)
end

local function basename(path)
  return tostring(path or ""):match("([^/\\]+)$") or tostring(path or "")
end

local function strip_extension(name)
  return tostring(name or ""):gsub("%.[^%.]+$", "")
end

local function is_audio_file(path)
  local ext = tostring(path or ""):match("%.([^%.\\/]+)$")
  return ext and AUDIO_EXTENSIONS[ext:lower()] == true
end

local function file_exists(path)
  local f = io.open(path, "rb")
  if f then
    f:close()
    return true
  end
  return false
end

local function json_escape(value)
  local s = tostring(value or "")
  s = s:gsub("\\", "\\\\")
  s = s:gsub('"', '\\"')
  s = s:gsub("\b", "\\b")
  s = s:gsub("\f", "\\f")
  s = s:gsub("\n", "\\n")
  s = s:gsub("\r", "\\r")
  s = s:gsub("\t", "\\t")
  return s
end

local function json_value(value)
  if type(value) == "number" then
    return tostring(value)
  end
  if type(value) == "boolean" then
    return value and "true" or "false"
  end
  if value == nil then
    return "null"
  end
  return '"' .. json_escape(value) .. '"'
end

local function write_json(path, fields)
  local order = {
    "schema",
    "samplePath",
    "sampleName",
    "source",
    "mediaExplorerFileMode",
    "mediaExplorerSelectionStart",
    "mediaExplorerSelectionEnd",
    "mediaExplorerPitchShift",
    "mediaExplorerVolumeAdjust",
    "mediaExplorerRateAdjust",
    "mediaExplorerSourceBpm",
    "instrumentMode",
    "maxVoices",
    "portamentoEnabled",
    "portamentoMs",
    "autoDetectRootNote",
    "autoDetectLoop",
    "loopSnapToZeroCrossings",
    "loopCrossfadeMs",
  }

  local lines = {"{"}
  for i = 1, #order do
    local key = order[i]
    local comma = i < #order and "," or ""
    lines[#lines + 1] = '  "' .. key .. '": ' .. json_value(fields[key]) .. comma
  end
  lines[#lines + 1] = "}"

  local f, err = io.open(path, "wb")
  if not f then
    return false, err
  end
  f:write(table.concat(lines, "\n"))
  f:close()
  return true
end

local function get_selected_item_source()
  local item = r.GetSelectedMediaItem(0, 0)
  if not item then return nil end

  local take = r.GetActiveTake(item)
  if not take then return nil end

  local source = r.GetMediaItemTake_Source(take)
  if not source then return nil end

  local path = r.GetMediaSourceFileName(source, "")
  if path and path ~= "" and is_audio_file(path) and file_exists(path) then
    return path
  end

  return nil
end

local function choose_sample()
  if r.MediaExplorerGetLastPlayedFileInfo then
    local ok, filename, filemode, selstart, selend, pitchshift, voladj, rateadj, srcbpm =
      r.MediaExplorerGetLastPlayedFileInfo()

    if ok and filename and filename ~= "" and is_audio_file(filename) and file_exists(filename) then
      return {
        path = filename,
        source = "media_explorer_last_previewed",
        filemode = filemode or 0,
        selstart = selstart or 0,
        selend = selend or 1,
        pitchshift = pitchshift or 0,
        voladj = voladj or 0,
        rateadj = rateadj or 1,
        srcbpm = srcbpm or 0,
      }
    end
  end

  local selected_item_path = get_selected_item_source()
  if selected_item_path then
    return {
      path = selected_item_path,
      source = "selected_item",
      filemode = 0,
      selstart = 0,
      selend = 1,
      pitchshift = 0,
      voladj = 0,
      rateadj = 1,
      srcbpm = 0,
    }
  end

  local ok, filename = r.GetUserFileNameForRead("", "Choose sample for HISE", "wav;flac;aif;aiff;mp3;ogg")
  if ok and filename and filename ~= "" and is_audio_file(filename) and file_exists(filename) then
    return {
      path = filename,
      source = "file_dialog",
      filemode = 0,
      selstart = 0,
      selend = 1,
      pitchshift = 0,
      voladj = 0,
      rateadj = 1,
      srcbpm = 0,
    }
  end

  return nil
end

local function find_or_add_fx(track)
  for i = 1, #FX_CANDIDATES do
    local fx = r.TrackFX_AddByName(track, FX_CANDIDATES[i], false, 0)
    if fx >= 0 then return fx, FX_CANDIDATES[i], "found" end
  end

  for i = 1, #FX_CANDIDATES do
    local fx = r.TrackFX_AddByName(track, FX_CANDIDATES[i], false, -1)
    if fx >= 0 then return fx, FX_CANDIDATES[i], "inserted" end
  end

  return -1, nil, nil
end

local function create_import_json(sample)
  local root = r.GetResourcePath()
  local dir = root .. sep() .. "Scripts" .. sep() .. "User" .. sep() .. "HISE Sampler Import"
  r.RecursiveCreateDirectory(dir, 0)

  local json_path = dir .. sep() .. "last_import.json"
  local ok, err = write_json(json_path, {
    schema = "codex.hise_sampler_import.v1",
    samplePath = sample.path,
    sampleName = basename(sample.path),
    source = sample.source,
    mediaExplorerFileMode = sample.filemode,
    mediaExplorerSelectionStart = sample.selstart,
    mediaExplorerSelectionEnd = sample.selend,
    mediaExplorerPitchShift = sample.pitchshift,
    mediaExplorerVolumeAdjust = sample.voladj,
    mediaExplorerRateAdjust = sample.rateadj,
    mediaExplorerSourceBpm = sample.srcbpm,
    instrumentMode = "one_shot_loop",
    maxVoices = 32,
    portamentoEnabled = true,
    portamentoMs = 35,
    autoDetectRootNote = true,
    autoDetectLoop = true,
    loopSnapToZeroCrossings = true,
    loopCrossfadeMs = 20,
  })

  if not ok then
    return nil, err
  end

  return json_path
end

local sample = choose_sample()
if not sample then
  r.MB(
    "Не знайшов аудіофайл.\n\n" ..
    "Спочатку програй семпл у Media Explorer або вибери audio item у проєкті.",
    SCRIPT_NAME,
    0
  )
  return
end

local json_path, json_err = create_import_json(sample)
if not json_path then
  r.MB("Не вдалося записати JSON для HISE:\n\n" .. tostring(json_err), SCRIPT_NAME, 0)
  return
end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

local idx = r.CountTracks(0)
local selected_track = r.GetSelectedTrack(0, 0)
if selected_track then
  idx = math.floor(r.GetMediaTrackInfo_Value(selected_track, "IP_TRACKNUMBER"))
end

r.InsertTrackAtIndex(idx, true)
local track = r.GetTrack(0, idx)

local fx, used_name, mode = find_or_add_fx(track)
if fx < 0 then
  r.DeleteTrack(track)
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create HISE sampler instrument", -1)
  r.MB(
    "REAPER не знайшов HISE VSTi.\n\n" ..
    "Перевір FX Browser і назву плагіна. У цьому portable install очікується HISE!!!VSTi.",
    SCRIPT_NAME,
    0
  )
  return
end

local track_name = "HISE - " .. strip_extension(basename(sample.path))
r.GetSetMediaTrackInfo_String(track, "P_NAME", track_name, true)
r.SetOnlyTrackSelected(track)
r.TrackFX_SetOpen(track, fx, true)

r.SetExtState("CodexHiseSamplerImport", "last_json", json_path, true)
r.SetExtState("CodexHiseSamplerImport", "last_sample", sample.path, true)

if r.CF_SetClipboard then
  r.CF_SetClipboard(sample.path)
end

r.PreventUIRefresh(-1)
r.TrackList_AdjustWindows(false)
r.UpdateArrange()
r.Undo_EndBlock("Create HISE sampler instrument", -1)

r.MB(
  "Готово.\n\n" ..
  "Sample:\n" .. sample.path .. "\n\n" ..
  "HISE bridge JSON:\n" .. json_path .. "\n\n" ..
  "FX: " .. tostring(used_name) .. " (" .. tostring(mode) .. ")",
  SCRIPT_NAME,
  0
)
