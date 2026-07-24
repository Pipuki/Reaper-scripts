-- @description Folder/Master volume + inverse direct children compensation under mouse
-- @version 1.3

local r = reaper

local STEP_DB = 0.25
local DB_MIN = -150
local DB_MAX = 12

local ACTION_SELECT_TRACK_UNDER_MOUSE = 41110

local LOCK_CACHE_SECTION = "VOL_LOCK_CACHE_GROUP_COMP_V2"
local LOCK_CACHE_TIME = 2.0

------------------------------------------------------------
-- helpers
------------------------------------------------------------

local function clamp(v, a, b)
  if v < a then return a end
  if v > b then return b end
  return v
end

local function amp_to_db(v)
  if not v or v <= 0 then return -150.0 end
  return 20.0 * math.log(v, 10)
end

local function db_to_amp(db)
  return 10 ^ (db / 20)
end

local function get_wheel_direction()
  local _, _, _, _, _, _, val = r.get_action_context()
  if not val then return 0 end
  if val > 0 then return 1 end
  if val < 0 then return -1 end
  return 0
end

local function get_track_guid(track)
  if track == r.GetMasterTrack(0) then
    return "__MASTER__"
  end

  local ok, guid = r.GetSetMediaTrackInfo_String(track, "GUID", "", false)
  return ok and guid or ""
end

local function read_lock_from_chunk(track)
  -- Master track lock-control через chunk може не мати того ж формату.
  -- Якщо потрібно блокувати master окремо — можна доробити forensic.
  if track == r.GetMasterTrack(0) then
    return false
  end

  local ok, chunk = r.GetTrackStateChunk(track, "", false)
  if not ok or not chunk then return false end

  local lock = chunk:match("\nLOCK%s+(%d+)")
  return tonumber(lock) == 1
end

local function is_track_controls_locked_cached(track)
  local guid = get_track_guid(track)
  if guid == "" then
    return read_lock_from_chunk(track)
  end

  local now = r.time_precise()
  local key_locked = guid .. "_locked"
  local key_ts = guid .. "_ts"

  local cached_locked = r.GetExtState(LOCK_CACHE_SECTION, key_locked)
  local cached_ts = tonumber(r.GetExtState(LOCK_CACHE_SECTION, key_ts) or "")

  if cached_locked ~= "" and cached_ts and (now - cached_ts) <= LOCK_CACHE_TIME then
    return cached_locked == "1"
  end

  local locked = read_lock_from_chunk(track)

  r.SetExtState(LOCK_CACHE_SECTION, key_locked, locked and "1" or "0", false)
  r.SetExtState(LOCK_CACHE_SECTION, key_ts, string.format("%.6f", now), false)

  return locked
end

local function add_db_to_track(track, delta_db)
  if is_track_controls_locked_cached(track) then
    return false
  end

  local vol = r.GetMediaTrackInfo_Value(track, "D_VOL")
  local db = amp_to_db(vol)
  local new_db = clamp(db + delta_db, DB_MIN, DB_MAX)

  r.SetMediaTrackInfo_Value(track, "D_VOL", db_to_amp(new_db))
  return true
end

------------------------------------------------------------
-- folder direct children only
------------------------------------------------------------

local function get_direct_children(folder_track)
  local children = {}

  local folder_idx = r.GetMediaTrackInfo_Value(folder_track, "IP_TRACKNUMBER") - 1
  local folder_depth = r.GetMediaTrackInfo_Value(folder_track, "I_FOLDERDEPTH")

  if folder_depth <= 0 then
    return children
  end

  local track_count = r.CountTracks(0)
  local level = 1

  for i = folder_idx + 1, track_count - 1 do
    local tr = r.GetTrack(0, i)
    if not tr then break end

    local depth = r.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH")

    if level == 1 then
      table.insert(children, tr)
    end

    level = level + depth
    if level <= 0 then break end
  end

  return children
end

------------------------------------------------------------
-- master direct children / top-level tracks only
------------------------------------------------------------

local function get_master_direct_children()
  local children = {}
  local track_count = r.CountTracks(0)
  local level = 0

  for i = 0, track_count - 1 do
    local tr = r.GetTrack(0, i)
    local depth = r.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH")

    -- level == 0 означає трек першого рівня під Master
    if level == 0 then
      table.insert(children, tr)
    end

    level = level + depth
    if level < 0 then level = 0 end
  end

  return children
end

local function is_mouse_over_master_track()
  local x, y = r.GetMousePosition()
  local tr = r.GetTrackFromPoint(x, y)

  -- У деяких контекстах GetTrackFromPoint повертає master,
  -- у деяких — nil. Тому перший варіант ловимо напряму.
  return tr == r.GetMasterTrack(0)
end

------------------------------------------------------------
-- main
------------------------------------------------------------

local dir = get_wheel_direction()
if dir == 0 then return end

local parent_delta = STEP_DB * dir
local child_delta  = -parent_delta

local target = nil
local children = {}

-- 1) Master mode
if is_mouse_over_master_track() then
  target = r.GetMasterTrack(0)
  children = get_master_direct_children()
else
  -- 2) Folder mode
  r.Main_OnCommand(ACTION_SELECT_TRACK_UNDER_MOUSE, 0)

  target = r.GetSelectedTrack(0, 0)
  if not target then return end

  if is_track_controls_locked_cached(target) then
    return
  end

  children = get_direct_children(target)
end

if not target or #children == 0 then return end

-- Якщо master/folder locked — не міняємо target.
-- Для master зараз lock завжди false, див. read_lock_from_chunk().
if is_track_controls_locked_cached(target) then
  return
end

add_db_to_track(target, parent_delta)

for _, child in ipairs(children) do
  add_db_to_track(child, child_delta)
end
