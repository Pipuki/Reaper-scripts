-- @description Stretch selected items to project BPM by detected source BPM (metadata/name/filename)
-- @version 1.0
-- @author ChatGPT
-- @about
--   Detects BPM in this order:
--   1) media metadata
--   2) take name
--   3) source file name
--   Then sets take playrate so source BPM matches current project BPM.
--   No dialog windows.
--
--   Optional:
--   - preserve pitch
--   - enable item auto-stretch for future project tempo changes

local r = reaper

--------------------------------------------------
-- SETTINGS
--------------------------------------------------

local MIN_BPM = 50
local MAX_BPM = 220

local PRESERVE_PITCH = true
local ENABLE_AUTO_STRETCH = false -- true = item will keep following future project tempo changes

--------------------------------------------------
-- HELPERS
--------------------------------------------------

local function trim(s)
  return (s and s:match("^%s*(.-)%s*$")) or ""
end

local function tonumber_safe(v)
  if not v then return nil end
  v = tostring(v):gsub(",", ".")
  return tonumber(v)
end

local function bpm_in_range(v)
  return v and v >= MIN_BPM and v <= MAX_BPM
end

local function collect_numbers_from_text(text, out, preferTagged)
  if not text or text == "" then return end

  local lower = text:lower()

  -- 1) strongest priority: explicit BPM tags
  for num in lower:gmatch("(%d+[%,%.]?%d*)%s*bpm") do
    local v = tonumber_safe(num)
    if bpm_in_range(v) then
      out[#out+1] = {bpm = v, score = preferTagged and 100 or 80}
    end
  end

  for num in lower:gmatch("bpm%s*[:=%-_%s]*(%d+[%,%.]?%d*)") do
    local v = tonumber_safe(num)
    if bpm_in_range(v) then
      out[#out+1] = {bpm = v, score = preferTagged and 100 or 80}
    end
  end

  -- 2) more general tokens
  for num in lower:gmatch("(%d+[%,%.]?%d*)") do
    local v = tonumber_safe(num)
    if bpm_in_range(v) then
      out[#out+1] = {bpm = v, score = 10}
    end
  end
end

local function get_root_source(src)
  if not src then return nil end
  local parent = r.GetMediaSourceParent(src)
  while parent do
    src = parent
    parent = r.GetMediaSourceParent(src)
  end
  return src
end

local function get_source_filename(take)
  local src = r.GetMediaItemTake_Source(take)
  if not src then return "" end
  src = get_root_source(src)
  local _, fn = r.GetMediaSourceFileName(src, "")
  return fn or ""
end

local function get_take_name(take)
  local _, name = r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "", false)
  return name or ""
end

local function get_metadata_candidates(take)
  local out = {}
  local src = r.GetMediaItemTake_Source(take)
  if not src then return out end
  src = get_root_source(src)

  -- Common metadata IDs worth trying
  local ids = {
    "Generic:BPM",
    "BPM",
    "ACID:BPM",
    "ID3:TBPM",
    "IXML:BPM",
    "XMP:tempo",
    "INFO:TBPM",
  }

  for _, id in ipairs(ids) do
    local ok, val = r.GetMediaFileMetadata(src, id)
    if ok and val and val ~= "" and val ~= "[Binary data]" then
      collect_numbers_from_text(val, out, true)
    end
  end

  -- Also inspect metadata key list, then read any key containing BPM/TEMPO
  local ok, keylist = r.GetMediaFileMetadata(src, "")
  if ok and keylist and keylist ~= "" then
    for key in keylist:gmatch("[^\r\n]+") do
      local k = key:lower()
      if k:find("bpm", 1, true) or k:find("tempo", 1, true) then
        local ok2, val2 = r.GetMediaFileMetadata(src, key)
        if ok2 and val2 and val2 ~= "" and val2 ~= "[Binary data]" then
          collect_numbers_from_text(val2, out, true)
        end
      end
    end
  end

  return out
end

local function choose_best_bpm(candidates, project_bpm)
  if not candidates or #candidates == 0 then return nil end

  local best = nil
  local bestScore = -math.huge

  for _, c in ipairs(candidates) do
    local bpm = c.bpm
    local score = c.score or 0

    -- slight preference to values near current project tempo
    -- but strong metadata/tagged values still win
    local dist = math.abs(math.log(bpm / project_bpm))
    score = score - dist * 10

    if score > bestScore then
      bestScore = score
      best = bpm
    end
  end

  return best
end

local function detect_bpm_for_take(take, project_bpm)
  local candidates = {}

  -- 1) metadata
  local meta = get_metadata_candidates(take)
  for i = 1, #meta do
    candidates[#candidates+1] = meta[i]
  end

  -- 2) take name
  local take_name = get_take_name(take)
  collect_numbers_from_text(take_name, candidates, false)

  -- 3) file name
  local file_name = get_source_filename(take)
  local short_name = file_name:match("[^/\\]+$") or file_name
  collect_numbers_from_text(short_name, candidates, false)

  return choose_best_bpm(candidates, project_bpm)
end

local function stretch_item_to_project_bpm(item, take, source_bpm, project_bpm)
  if not item or not take then return false end
  if not source_bpm or source_bpm <= 0 then return false end
  if not project_bpm or project_bpm <= 0 then return false end

  local old_rate = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
  local old_len  = r.GetMediaItemInfo_Value(item, "D_LENGTH")
  if old_rate <= 0 or old_len <= 0 then return false end

  local new_rate = project_bpm / source_bpm
  if new_rate <= 0 then return false end

  -- Preserve same visible source span after rate change
  local new_len = old_len * old_rate / new_rate

  r.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", new_rate)
  r.SetMediaItemTakeInfo_Value(take, "B_PPITCH", PRESERVE_PITCH and 1 or 0)
  r.SetMediaItemInfo_Value(item, "D_LENGTH", new_len)

  if ENABLE_AUTO_STRETCH then
    r.SetMediaItemInfo_Value(item, "C_BEATATTACHMODE", 1) -- beats (position, length, rate)
    r.SetMediaItemInfo_Value(item, "C_AUTOSTRETCH", 1)
  end

  return true
end

--------------------------------------------------
-- MAIN
--------------------------------------------------

local item_count = r.CountSelectedMediaItems(0)
if item_count == 0 then return end

local project_bpm = ({r.GetProjectTimeSignature2(0)})[1]
if not project_bpm or project_bpm <= 0 then return end

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

local changed = 0
local skipped = 0

for i = 0, item_count - 1 do
  local item = r.GetSelectedMediaItem(0, i)
  local take = item and r.GetActiveTake(item)

  if take and not r.TakeIsMIDI(take) then
    local detected_bpm = detect_bpm_for_take(take, project_bpm)

    if detected_bpm then
      local ok = stretch_item_to_project_bpm(item, take, detected_bpm, project_bpm)
      if ok then
        changed = changed + 1
      else
        skipped = skipped + 1
      end
    else
      skipped = skipped + 1
    end
  else
    skipped = skipped + 1
  end
end

r.UpdateArrange()
r.PreventUIRefresh(-1)

r.Undo_EndBlock(
  "Stretch selected items to project BPM",
  -1
)
