--------------------------------------------------
-- Floating point tolerance
--------------------------------------------------
local EPS = 0.0000001

--------------------------------------------------
-- Clone item via chunk
--------------------------------------------------
function clone_item(item, offset)

  if not item or not reaper.ValidatePtr2(0,item,"MediaItem*") then
    return nil
  end

  local track = reaper.GetMediaItem_Track(item)
  if not track then return nil end

  local ok, chunk = reaper.GetItemStateChunk(item,"",false)
  if not ok then return nil end

  local pos = reaper.GetMediaItemInfo_Value(item,"D_POSITION")
  local new_pos = pos + offset

  chunk = chunk:gsub(
    "POSITION%s+[%d%.%-]+",
    "POSITION "..tostring(new_pos),
    1
  )

  local new_item = reaper.AddMediaItemToTrack(track)
  reaper.SetItemStateChunk(new_item,chunk,false)

  reaper.UpdateItemInProject(new_item)

  return new_item
end

--------------------------------------------------
-- CALCULATE ITEM METRICS (snap, overlap, reverse)
--------------------------------------------------
function calc_item_metrics(item,start_t,end_t)

  local pos  = reaper.GetMediaItemInfo_Value(item,"D_POSITION")
  local len  = reaper.GetMediaItemInfo_Value(item,"D_LENGTH")
  local snap = reaper.GetMediaItemInfo_Value(item,"D_SNAPOFFSET")

  local take = reaper.GetActiveTake(item)
  local reversed = take and reaper.GetMediaItemTakeInfo_Value(take,"B_REVERSED")==1

  local snap_time

  if reversed then
    snap_time = pos + len - snap
  else
    snap_time = pos + snap
  end

  local item_end = pos + len

  local overlap_start = math.max(pos,start_t)
  local overlap_end   = math.min(item_end,end_t)

  local overlap = overlap_end - overlap_start

  local snap_inside =
      snap_time >= start_t - EPS and
      snap_time <= end_t + EPS

  local majority =
      overlap > 0 and
      overlap + EPS >= (len*0.5)

  return {
    pos=pos,
	len=len,
	snap=snap,
	snap_time=snap_time,
	reversed=reversed,
	overlap=overlap,
	majority=majority,
	snap_inside=snap_inside,
	start_t=start_t,
	end_t=end_t
  }

end

--------------------------------------------------
-- DUPLICATION RULE (EDIT ONLY THIS BLOCK)
--------------------------------------------------
function rule_should_duplicate(m)

  local start_t = m.start_t
  local end_t   = m.end_t

  local pos = m.pos
  local len = m.len
  local snap = m.snap
  local snap_time = m.snap_time

  local left  = snap
  local right = len - snap

  --------------------------------------------------
  -- SNAP INSIDE SELECTION (normal case)
  --------------------------------------------------

  if snap_time > start_t + EPS and snap_time < end_t - EPS then
    return true
  end


  --------------------------------------------------
  -- SNAP ON START EDGE
  --------------------------------------------------

  if math.abs(snap_time - start_t) <= EPS then

    -- належать items де права частина більша
    if right > left then
      return true
    end

    return false
  end


  --------------------------------------------------
  -- SNAP ON END EDGE
  --------------------------------------------------

  if math.abs(snap_time - end_t) <= EPS then

    -- належать items де ліва частина більша
    if left > right then
      return true
    end

    return false
  end


  --------------------------------------------------
  -- SNAP OUTSIDE SELECTION
  --------------------------------------------------

  return false

end
--------------------------------------------------
-- Wrapper
--------------------------------------------------
function should_duplicate(item,start_t,end_t)

  local m = calc_item_metrics(item,start_t,end_t)

  return rule_should_duplicate(m)

end

--------------------------------------------------
-- Razor Edits
--------------------------------------------------
function get_razor_edits()

  local razor = {}

  local track_count = reaper.CountTracks(0)

  for i=0,track_count-1 do

    local track = reaper.GetTrack(0,i)

    local retval,area =
      reaper.GetSetMediaTrackInfo_String(track,"P_RAZOREDITS","",false)

    if area~="" then

      for s,e in area:gmatch("([%d%.]+) ([%d%.]+) \"\"") do

        table.insert(razor,{
          track=track,
          start=tonumber(s),
          ending=tonumber(e)
        })

      end

    end
  end

  return razor
end

--------------------------------------------------
-- Clear target region
--------------------------------------------------
local function clear_range(track, start_time, end_time)

  local items_to_delete = {}

  local item_count = reaper.CountTrackMediaItems(track)

  for i = 0, item_count-1 do

    local it = reaper.GetTrackMediaItem(track, i)

    if should_duplicate(it, start_time, end_time) then
      table.insert(items_to_delete, it)
    end

  end

  for _,it in ipairs(items_to_delete) do
    reaper.DeleteTrackMediaItem(track, it)
  end

end

--------------------------------------------------
-- Duplicate Razor
--------------------------------------------------
function duplicate_razor(razor)

  if #razor==0 then return false end

  reaper.Main_OnCommand(40289,0)

  local items_to_duplicate={}

  for _,area in ipairs(razor) do

    local track = area.track
    local start_time = area.start
    local end_time   = area.ending

    local offset = end_time-start_time

    local item_count = reaper.CountTrackMediaItems(track)

    for i=0,item_count-1 do

      local item = reaper.GetTrackMediaItem(track,i)

      if item and should_duplicate(item,start_time,end_time) then

        table.insert(items_to_duplicate,{
          item=item,
          track=track,
          offset=offset
        })

      end
    end
  end

  for _,area in ipairs(razor) do

    local track = area.track

    local offset = area.ending-area.start

    clear_range(
      track,
      area.start+offset,
      area.ending+offset
    )

  end

  for _,d in ipairs(items_to_duplicate) do

    local new_item = clone_item(d.item,d.offset)

    if new_item then
      reaper.SetMediaItemSelected(new_item,true)
    end

  end

  for _,area in ipairs(razor) do

    local offset = area.ending-area.start

    local new_str =
      (area.start+offset).." "..(area.ending+offset).." \"\""

    reaper.GetSetMediaTrackInfo_String(
      area.track,
      "P_RAZOREDITS",
      new_str,
      true
    )

  end

end

--------------------------------------------------
-- MAIN
--------------------------------------------------
function main()

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  local razor = get_razor_edits()

if #razor > 0 then
    duplicate_razor(razor)

else
    -- отримуємо time selection
    local start_time, end_time = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)

    if start_time ~= end_time then
        local sel_len = end_time - start_time

        -- збираємо айтеми, що підпадають під дублювання
        local items = {}
        local count = reaper.CountSelectedMediaItems(0)

        for i = 0, count-1 do
            local it = reaper.GetSelectedMediaItem(0, i)
            if should_duplicate(it, start_time, end_time) then
                table.insert(items, it)
            end
        end

        -- знімаємо виділення
        reaper.Main_OnCommand(40289, 0)

        -- дублюємо айтеми
        for _, it in ipairs(items) do
            local new_item = clone_item(it, sel_len)
            if new_item then
                reaper.SetMediaItemSelected(new_item, true)
            end
        end

        -- переміщаємо time selection вперед на довжину selection
        reaper.GetSet_LoopTimeRange(true, false, start_time + sel_len, end_time + sel_len, false)
        -- reaper.SetEditCurPos(end_time + sel_len, false, false)
    end
end

  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()

  reaper.Undo_EndBlock(
    "Duplicate (snap-offset aware)",
    -1
  )

end

main()