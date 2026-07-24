-- @description Detect tempo from selected item snap offset to edit cursor, normalize BPM, smart-round, then anchor snap offset to nearest bar start
-- @version 2.1

local DETECT_TEMPO_ACTION = 41597
local RESTORE_PREVIOUS_TIME_SELECTION = true

-------------------------------------------------------
-- helpers
-------------------------------------------------------

local function Msg(s)
  reaper.ShowMessageBox(tostring(s), "Detect tempo", 0)
end

local function Clamp(x, a, b)
  if x < a then return a end
  if x > b then return b end
  return x
end

local function RoundTo(x, decimals)
  local mult = 10 ^ (decimals or 0)
  return math.floor(x * mult + 0.5) / mult
end

local function NormalizeTempoRange(bpm)
  while bpm < 90 do bpm = bpm * 2 end
  while bpm > 180 do bpm = bpm / 2 end
  return bpm
end

local function RoundTempoSmart(bpm)
  bpm = NormalizeTempoRange(bpm)

  if bpm < 100 then
    return math.floor(bpm * 2 + 0.5) / 2
  else
    return math.floor(bpm + 0.5)
  end
end

local function ShowTooltip(text)
  local x, y = reaper.GetMousePosition()
  reaper.TrackCtl_SetToolTip(text, x + 16, y + 20, true)
end

-------------------------------------------------------
-- selected item snap offset point
-------------------------------------------------------

local function GetSelectedItemSnapOffsetPoint()
  local count = reaper.CountSelectedMediaItems(0)
  if count == 0 then return nil end

  local cursor = reaper.GetCursorPosition()

  local best = nil
  local best_dist = math.huge

  for i = 0, count - 1 do
    local item = reaper.GetSelectedMediaItem(0, i)

    local pos  = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local snap = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")

    local snap_abs = pos + snap
    local dist = math.abs(cursor - snap_abs)

    if snap_abs < cursor and dist < best_dist then
      best = {
        item = item,
        snap_abs = snap_abs
      }

      best_dist = dist
    end
  end

  if not best then
    local item = reaper.GetSelectedMediaItem(0, 0)

    local pos  = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local snap = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")

    best = {
      item = item,
      snap_abs = pos + snap
    }
  end

  return best
end

-------------------------------------------------------
-- previous time selection
-------------------------------------------------------

local function SavePreviousTimeSelection()
  local ts_start, ts_end =
    reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)

  return {
    start_time = ts_start,
    end_time = ts_end,
    valid = ts_start and ts_end and ts_start ~= ts_end
  }
end

local function RestorePreviousTimeSelection(state)
  if not RESTORE_PREVIOUS_TIME_SELECTION then return end
  if not state then return end

  if state.valid then
    reaper.GetSet_LoopTimeRange(
      true,
      false,
      state.start_time,
      state.end_time,
      false
    )
  else
    reaper.GetSet_LoopTimeRange(
      true,
      false,
      0,
      0,
      false
    )
  end
end

-------------------------------------------------------
-- temporary detect range
-------------------------------------------------------

local function SetTemporaryDetectRange(start_time, end_time)
  if end_time < start_time then
    start_time, end_time = end_time, start_time
  end

  reaper.GetSet_LoopTimeRange(
    true,
    false,
    start_time,
    end_time,
    false
  )
end

-------------------------------------------------------
-- visual state from 2 points
-------------------------------------------------------

local function SaveVisualStateFromPoints(start_time, end_time)
  local view_start, view_end =
    reaper.GetSet_ArrangeView2(0, false, 0, 0)

  local view_span = view_end - view_start
  if view_span <= 0 then return nil end

  return {
    start_ratio = (start_time - view_start) / view_span,
    end_ratio = (end_time - view_start) / view_span,
    old_view_span = view_span
  }
end

local function RestoreVisualStateFromCurrentTS(visual)
  if not visual then return end

  local ts_start, ts_end =
    reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)

  if not ts_start or not ts_end or ts_start == ts_end then return end

  local r1 = visual.start_ratio
  local r2 = visual.end_ratio

  local new_view_start, new_view_end

  if math.abs(r2 - r1) > 0.0000001 then
    local new_span = (ts_end - ts_start) / (r2 - r1)

    if new_span > 0 then
      new_view_start = ts_start - r1 * new_span
      new_view_end = new_view_start + new_span
    end
  end

  if not new_view_start
  or not new_view_end
  or new_view_end <= new_view_start then
    local center = (ts_start + ts_end) * 0.5
    local center_ratio = Clamp((r1 + r2) * 0.5, 0, 1)
    local span = visual.old_view_span

    new_view_start = center - span * center_ratio
    new_view_end = new_view_start + span
  end

  if new_view_start < 0 then
    local span = new_view_end - new_view_start
    new_view_start = 0
    new_view_end = span
  end

  reaper.GetSet_ArrangeView2(
    0,
    true,
    0,
    0,
    new_view_start,
    new_view_end
  )
end

-------------------------------------------------------
-- TS QN
-------------------------------------------------------

local function SaveCurrentTSAsQN()
  local ts_start, ts_end =
    reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)

  if not ts_start or not ts_end or ts_start == ts_end then
    return nil
  end

  return {
    start_time = ts_start,
    end_time = ts_end,
    start_qn = reaper.TimeMap2_timeToQN(0, ts_start),
    end_qn = reaper.TimeMap2_timeToQN(0, ts_end)
  }
end

local function RestoreTSFromQN(qn_state)
  if not qn_state then return end

  local ts_start = reaper.TimeMap2_QNToTime(0, qn_state.start_qn)
  local ts_end = reaper.TimeMap2_QNToTime(0, qn_state.end_qn)

  if ts_end < ts_start then
    ts_start, ts_end = ts_end, ts_start
  end

  reaper.GetSet_LoopTimeRange(
    true,
    false,
    ts_start,
    ts_end,
    false
  )
end

-------------------------------------------------------
-- nearest bar start
-------------------------------------------------------

local function GetNearestBarStart(timepos)
  local _, measures =
    reaper.TimeMap2_timeToBeats(0, timepos)

  measures = measures or 0

  local prev_bar = reaper.TimeMap2_beatsToTime(0, 0, math.max(0, measures - 1))
  local this_bar = reaper.TimeMap2_beatsToTime(0, 0, measures)
  local next_bar = reaper.TimeMap2_beatsToTime(0, 0, measures + 1)

  local nearest = this_bar
  local best_dist = math.abs(timepos - this_bar)

  local dist_prev = math.abs(timepos - prev_bar)
  if dist_prev < best_dist then
    nearest = prev_bar
    best_dist = dist_prev
  end

  local dist_next = math.abs(timepos - next_bar)
  if dist_next < best_dist then
    nearest = next_bar
  end

  return nearest
end

local function AnchorItemSnapOffsetToNearestBarStart(item)
  if not item then return nil end

  local pos  = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local snap = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")

  local snap_abs = pos + snap
  local nearest_bar = GetNearestBarStart(snap_abs)

  local new_pos = nearest_bar - snap

  reaper.SetMediaItemInfo_Value(item, "D_POSITION", new_pos)
  reaper.SetEditCurPos(nearest_bar, false, false)

  return nearest_bar
end

-------------------------------------------------------
-- time signature / bars
-------------------------------------------------------

local function GetTimeSigAtTime(timepos)
  local num, denom = 4, 4
  local idx = reaper.FindTempoTimeSigMarker(0, timepos)

  if idx and idx >= 0 then
    local ok, _, _, _, _, _, ts_num, ts_denom =
      reaper.GetTempoTimeSigMarker(0, idx)

    if ok then
      num = ts_num or 4
      denom = ts_denom or 4
    end
  end

  return num, denom
end

local function DetectBarCountLabel(qn_state)
  if not qn_state then return nil end

  local qn_len = qn_state.end_qn - qn_state.start_qn
  if qn_len <= 0 then return nil end

  local ts_num, ts_denom = GetTimeSigAtTime(qn_state.start_time)
  local qn_per_bar = ts_num * (4 / ts_denom)
  if qn_per_bar <= 0 then return nil end

  local bars = qn_len / qn_per_bar
  local tol = 0.08

  if math.abs(bars - 1) <= tol then
    return "1 bar"
  elseif math.abs(bars - 2) <= tol then
    return "2 bars"
  elseif math.abs(bars - 4) <= tol then
    return "4 bars"
  end

  return tostring(RoundTo(bars, 2)) .. " bars"
end

-------------------------------------------------------
-- main
-------------------------------------------------------

local snap_info = GetSelectedItemSnapOffsetPoint()

if not snap_info then
  Msg("Спочатку виділи item зі snap offset.")
  reaper.defer(function() end)
  return
end

local snap_start = snap_info.snap_abs
local cursor_end = reaper.GetCursorPosition()

if math.abs(cursor_end - snap_start) < 0.000001 then
  Msg("Edit cursor не може бути в тій самій точці, що й snap offset.")
  reaper.defer(function() end)
  return
end

local detect_start = snap_start
local detect_end = cursor_end

if detect_end < detect_start then
  detect_start, detect_end = detect_end, detect_start
end

local previous_ts = SavePreviousTimeSelection()
local visual = SaveVisualStateFromPoints(detect_start, detect_end)

reaper.Undo_BeginBlock()
reaper.PreventUIRefresh(1)

-------------------------------------------------------
-- 1. тимчасово ставимо detect range
-------------------------------------------------------

SetTemporaryDetectRange(detect_start, detect_end)

-------------------------------------------------------
-- 2. штатний detect tempo
-------------------------------------------------------

reaper.Main_OnCommand(DETECT_TEMPO_ACTION, 0)

-------------------------------------------------------
-- 3. зберігаємо музичну довжину після detect
-------------------------------------------------------

local qn_state = SaveCurrentTSAsQN()

if not qn_state then
  RestorePreviousTimeSelection(previous_ts)

  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Detect tempo from snap offset to edit cursor", -1)
  reaper.defer(function() end)
  return
end

-------------------------------------------------------
-- 4. normalize + smart round BPM
-------------------------------------------------------

local detected_bpm = reaper.Master_GetTempo()
local applied_bpm = RoundTempoSmart(detected_bpm)

reaper.SetCurrentBPM(0, applied_bpm, true)

-------------------------------------------------------
-- 5. відновлюємо тимчасовий range по QN
-------------------------------------------------------

RestoreTSFromQN(qn_state)

-------------------------------------------------------
-- 6. повертаємо view так, щоб 2 точки лишились стабільні
-------------------------------------------------------

RestoreVisualStateFromCurrentTS(visual)

-------------------------------------------------------
-- 7. прив'язуємо snap offset до найближчого початку такту
--    і ставимо edit cursor туди ж
-------------------------------------------------------

local anchored_bar = AnchorItemSnapOffsetToNearestBarStart(snap_info.item)

-------------------------------------------------------
-- 8. повертаємо попередній time selection / або очищаємо
-------------------------------------------------------

RestorePreviousTimeSelection(previous_ts)

reaper.PreventUIRefresh(-1)

reaper.UpdateTimeline()
reaper.UpdateArrange()

-------------------------------------------------------
-- tooltip
-------------------------------------------------------

local tooltip =
  "Detected: " .. tostring(RoundTo(detected_bpm, 2)) ..
  "\nApplied: " .. tostring(applied_bpm)

local bars_label = DetectBarCountLabel(qn_state)

if bars_label then
  tooltip = tooltip .. "\n" .. bars_label
end

tooltip = tooltip .. "\nRange: snap offset → edit cursor"

if anchored_bar then
  tooltip = tooltip .. "\nSnap offset → nearest bar"
  tooltip = tooltip .. "\nCursor → nearest bar"
end

ShowTooltip(tooltip)

reaper.Undo_EndBlock(
  "Detect tempo from snap offset to edit cursor and anchor snap offset to nearest bar",
  -1
)

reaper.defer(function() end)
