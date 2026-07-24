-- @description Load selected item into Codex Loop Sampler
-- @author Codex
-- @version 0.1.0
-- @about
--   Writes the selected REAPER media item and current time selection to a JSON
--   handoff file read by the Codex Loop Sampler VST3. Assign this script to a
--   shortcut in REAPER's Action List.

local r = reaper

local SCRIPT_NAME = "Load selected item into Codex Loop Sampler"
local FOLDER_NAME = "Codex Loop Sampler"
local FILE_NAME = "last_selection.json"

local FX_CANDIDATES = {
  "VST3i: Codex Loop Sampler (Codex)",
  "VST3: Codex Loop Sampler (Codex)",
  "VSTi: Codex Loop Sampler",
  "Codex Loop Sampler",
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

local function msg(text)
  r.ShowMessageBox(tostring(text), SCRIPT_NAME, 0)
end

local function basename(path)
  return tostring(path or ""):match("([^/\\]+)$") or tostring(path or "")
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
    return string.format("%.12g", value)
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
    "createdAt",
    "projectPath",
    "trackName",
    "samplePath",
    "sampleName",
    "sourceLengthSeconds",
    "itemPositionSeconds",
    "itemLengthSeconds",
    "takeStartOffsetSeconds",
    "takePlayrate",
    "sampleStartSeconds",
    "sampleEndSeconds",
    "hasLoop",
    "loopStartSeconds",
    "loopEndSeconds",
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

local function appdata_handoff_path()
  local appdata = os.getenv("APPDATA")
  if not appdata or appdata == "" then return nil end
  return appdata .. sep() .. "REAPER" .. sep() .. "Scripts" .. sep() .. "User" .. sep() .. FOLDER_NAME .. sep() .. FILE_NAME
end

local function resource_handoff_path()
  return r.GetResourcePath() .. sep() .. "Scripts" .. sep() .. "User" .. sep() .. FOLDER_NAME .. sep() .. FILE_NAME
end

local function ensure_parent(path)
  local parent = tostring(path):match("^(.*)[/\\][^/\\]+$")
  if parent and parent ~= "" then
    r.RecursiveCreateDirectory(parent, 0)
  end
end

local function find_or_add_fx(track)
  for i = 1, #FX_CANDIDATES do
    local fx = r.TrackFX_AddByName(track, FX_CANDIDATES[i], false, 0)
    if fx >= 0 then
      return fx
    end
  end

  for i = 1, #FX_CANDIDATES do
    local fx = r.TrackFX_AddByName(track, FX_CANDIDATES[i], false, -1)
    if fx >= 0 then
      return fx
    end
  end

  return -1
end

local function clamp(value, low, high)
  if value < low then return low end
  if value > high then return high end
  return value
end

local function selected_item_payload()
  local item = r.GetSelectedMediaItem(0, 0)
  if not item then
    return nil, "Select one audio item first."
  end

  local take = r.GetActiveTake(item)
  if not take or r.TakeIsMIDI(take) then
    return nil, "Selected item needs an active audio take."
  end

  local source = r.GetMediaItemTake_Source(take)
  if not source then
    return nil, "Could not read the active take source."
  end

  local sample_path = r.GetMediaSourceFileName(source, "")
  if not sample_path or sample_path == "" or not is_audio_file(sample_path) or not file_exists(sample_path) then
    return nil, "The active take source is not a readable audio file."
  end

  local source_length, length_is_qn = r.GetMediaSourceLength(source)
  if length_is_qn then source_length = 0 end

  local item_position = r.GetMediaItemInfo_Value(item, "D_POSITION")
  local item_length = r.GetMediaItemInfo_Value(item, "D_LENGTH")
  local take_start = r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
  local playrate = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
  if playrate <= 0 then playrate = 1 end

  local sample_start = take_start
  local sample_end = take_start + item_length * playrate

  if source_length and source_length > 0 then
    sample_start = clamp(sample_start, 0, source_length)
    sample_end = clamp(sample_end, sample_start, source_length)
  end

  local loop_start, loop_end = 0, 0
  local has_loop = false
  local ts_start, ts_end = r.GetSet_LoopTimeRange(false, false, 0, 0, false)
  if ts_end and ts_start and ts_end > ts_start then
    local overlap_start = math.max(ts_start, item_position)
    local overlap_end = math.min(ts_end, item_position + item_length)
    if overlap_end > overlap_start then
      loop_start = take_start + (overlap_start - item_position) * playrate
      loop_end = take_start + (overlap_end - item_position) * playrate
      loop_start = clamp(loop_start, sample_start, sample_end)
      loop_end = clamp(loop_end, loop_start, sample_end)
      has_loop = loop_end > loop_start
    end
  end

  if not has_loop then
    loop_start = sample_start
    loop_end = sample_end
  end

  local track = r.GetMediaItemTrack(item)
  local ok, track_name = r.GetTrackName(track)
  if not ok then track_name = "" end

  local _, project_path = r.EnumProjects(-1, "")

  return {
    track = track,
    fields = {
      schema = "codex.loop_sampler.selection.v1",
      createdAt = os.time(),
      projectPath = project_path or "",
      trackName = track_name or "",
      samplePath = sample_path,
      sampleName = basename(sample_path),
      sourceLengthSeconds = source_length or 0,
      itemPositionSeconds = item_position,
      itemLengthSeconds = item_length,
      takeStartOffsetSeconds = take_start,
      takePlayrate = playrate,
      sampleStartSeconds = sample_start,
      sampleEndSeconds = sample_end,
      hasLoop = has_loop,
      loopStartSeconds = loop_start,
      loopEndSeconds = loop_end,
    }
  }
end

local function main()
  local payload, err = selected_item_payload()
  if not payload then
    msg(err)
    return
  end

  local paths = { resource_handoff_path() }
  local appdata_path = appdata_handoff_path()
  if appdata_path and appdata_path ~= paths[1] then
    paths[#paths + 1] = appdata_path
  end

  for i = 1, #paths do
    ensure_parent(paths[i])
    local ok, write_err = write_json(paths[i], payload.fields)
    if not ok then
      msg("Could not write handoff JSON:\n" .. tostring(paths[i]) .. "\n\n" .. tostring(write_err))
      return
    end
  end

  local fx = find_or_add_fx(payload.track)
  if fx >= 0 then
    r.TrackFX_Show(payload.track, fx, 3)
  end

  r.Undo_OnStateChangeEx(SCRIPT_NAME, -1, -1)
end

main()
