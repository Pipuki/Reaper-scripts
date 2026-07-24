local itemCount = reaper.CountSelectedMediaItems(0)
if itemCount == 0 then return end

local SNAP_CMD = 1157 -- Options: Toggle snapping
local snap_state = reaper.GetToggleCommandStateEx(0, SNAP_CMD)
local snap_was_off = snap_state ~= 1

if snap_was_off then
  reaper.Main_OnCommand(SNAP_CMD, 0)
end

reaper.Undo_BeginBlock()
reaper.PreventUIRefresh(1)

local EPS = 1e-9

local function QuantizeToGrid(time)
  return reaper.SnapToGrid(0, time)
end

local function GetStraightGridRight(time)
  local _, gridQN = reaper.GetSetProjectGrid(0, false)
  gridQN = tonumber(gridQN) or 0
  if gridQN <= 0 then return nil end

  local qn = reaper.TimeMap2_timeToQN(0, time)
  return reaper.TimeMap2_QNToTime(0, qn + gridQN)
end

local function GetNextGridRight(time)
  if reaper.BR_GetNextGridDivision then
    local next_grid = reaper.BR_GetNextGridDivision(time)

    if not next_grid or next_grid <= time + EPS then
	 next_grid = reaper.BR_GetNextGridDivision(time + 0.000001)
    end

    if next_grid and next_grid > time + EPS then
	 return next_grid
    end
  end

  return GetStraightGridRight(time)
end

for i = 0, itemCount - 1 do

  local item = reaper.GetSelectedMediaItem(0, i)
  local take = reaper.GetActiveTake(item)

  --------------------------------------------------
  -- MIDI ITEMS
  --------------------------------------------------

  if take and reaper.TakeIsMIDI(take) then

    local item_pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")

    local new_pos = QuantizeToGrid(item_pos)

    local item_end = item_pos + item_len
    local new_end = QuantizeToGrid(item_end)

    if new_end <= new_pos + EPS then
	 new_end = GetNextGridRight(new_pos) or new_end
    end

    reaper.SetMediaItemInfo_Value(item, "D_POSITION", new_pos)
    reaper.SetMediaItemInfo_Value(item, "D_LENGTH", new_end - new_pos)

    local _, noteCount, _, _ = reaper.MIDI_CountEvts(take)

    for n = 0, noteCount - 1 do

	 local ok, sel, muted, startppq, endppq, chan, pitch, vel =
	   reaper.MIDI_GetNote(take, n)

	 if ok then
	   local start_time = reaper.MIDI_GetProjTimeFromPPQPos(take, startppq)
	   local end_time   = reaper.MIDI_GetProjTimeFromPPQPos(take, endppq)

	   local new_start = QuantizeToGrid(start_time)
	   local new_end_note = QuantizeToGrid(end_time)

	   local min_end = GetNextGridRight(new_start)

	   -- Minimum note length is one actual grid step, including swing.
	   if min_end and new_end_note < min_end - EPS then
		new_end_note = min_end
	   end

	   local new_start_ppq =
		reaper.MIDI_GetPPQPosFromProjTime(take, new_start)

	   local new_end_ppq =
		reaper.MIDI_GetPPQPosFromProjTime(take, new_end_note)

	   reaper.MIDI_SetNote(
		take,
		n,
		sel,
		muted,
		new_start_ppq,
		new_end_ppq,
		chan,
		pitch,
		vel,
		true
	   )
	 end

    end

    reaper.MIDI_Sort(take)

  --------------------------------------------------
  -- AUDIO ITEMS
  --------------------------------------------------

  else

    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local snapOffset = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")
    local snapPos = pos + snapOffset

    local snapped = QuantizeToGrid(snapPos)
    local shift = snapped - snapPos

    reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos + shift)

  end

end

reaper.PreventUIRefresh(-1)

if snap_was_off then
  reaper.Main_OnCommand(SNAP_CMD, 0)
end

reaper.UpdateArrange()
reaper.Undo_EndBlock("Quantize MIDI notes / Audio items to arrangement grid", -1)
