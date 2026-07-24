-- @description Set track volume under mouse cursor
-- @version 10.3 - cached lock check + 0.25 dB quantize

local r = reaper

local STEP_DB = 0.3
local DB_MIN = -150
local DB_MAX = 6

local STATE_SECTION = "VOL_HUD_TCP_V10"
local LOCK_CACHE_SECTION = "VOL_TRACK_LOCK_CACHE_V1"

local LOCK_CACHE_TIME = 2.0 -- секунд. Менше = частіше перевіряє lock, більше = швидше wheel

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

local function quantize_db(db)
  return math.floor((db / STEP_DB) + 0.5) * STEP_DB
end

local function get_wheel_direction()
  local _, _, _, _, _, _, val = r.get_action_context()
  if not val then return 0 end
  if val > 0 then return 1 end
  if val < 0 then return -1 end
  return 0
end

local function get_track_guid(track)
  local ok, guid = r.GetSetMediaTrackInfo_String(track, "GUID", "", false)
  return ok and guid or ""
end

local function read_lock_from_chunk(track)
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

  local cached_guid = r.GetExtState(LOCK_CACHE_SECTION, "guid")
  local cached_locked = r.GetExtState(LOCK_CACHE_SECTION, "locked")
  local cached_ts = tonumber(r.GetExtState(LOCK_CACHE_SECTION, "ts") or "")

  if cached_guid == guid and cached_locked ~= "" and cached_ts and (now - cached_ts) <= LOCK_CACHE_TIME then
    return cached_locked == "1"
  end

  local locked = read_lock_from_chunk(track)

  r.SetExtState(LOCK_CACHE_SECTION, "guid", guid, false)
  r.SetExtState(LOCK_CACHE_SECTION, "locked", locked and "1" or "0", false)
  r.SetExtState(LOCK_CACHE_SECTION, "ts", string.format("%.6f", now), false)

  return locked
end

local dir = get_wheel_direction()
if dir == 0 then return end

-- Track: Select track under mouse
r.Main_OnCommand(41110, 0)

local track = r.GetSelectedTrack(0, 0)
if not track then return end

if is_track_controls_locked_cached(track) then
  return
end

local old_vol = r.GetMediaTrackInfo_Value(track, "D_VOL")
local old_db = amp_to_db(old_vol)

-- Спочатку прив’язуємо поточне значення до 0.25 dB,
-- потім робимо наступний крок.
local new_db = old_db + (STEP_DB * dir)
new_db = clamp(new_db, DB_MIN, DB_MAX)

r.SetMediaTrackInfo_Value(track, "D_VOL", db_to_amp(new_db))

local now = r.time_precise()
local track_id = r.CSurf_TrackToID(track, false)

r.SetExtState(STATE_SECTION, "db", string.format("%.2f", new_db), false)
r.SetExtState(STATE_SECTION, "ts", string.format("%.6f", now), false)
r.SetExtState(STATE_SECTION, "track_id", tostring(track_id), false)