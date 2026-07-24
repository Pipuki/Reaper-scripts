reaper.Undo_BeginBlock()

local function msg(text)
  reaper.ShowMessageBox(text, "Media Explorer Replace", 0)
end

local ME_SECTION = 32063
local CMD_TEMPO_MATCH = 40023
local CMD_REPLACE = 42002
local CMD_REPLACE_STRETCH = 42003
local CMD_TOGGLE_TAKE_REVERSE = 41051

local function save_selected_items()
  local t = {}
  local cnt = reaper.CountSelectedMediaItems(0)
  for i = 0, cnt - 1 do
    t[#t + 1] = reaper.GetSelectedMediaItem(0, i)
  end
  return t
end

local function restore_selected_items(items)
  reaper.SelectAllMediaItems(0, false)
  for _, item in ipairs(items) do
    if reaper.ValidatePtr2(0, item, "MediaItem*") then
      reaper.SetMediaItemSelected(item, true)
    end
  end
end

local function force_ui_refresh(itemsData)
  for _, data in ipairs(itemsData) do
    if reaper.ValidatePtr2(0, data.item, "MediaItem*") then
      reaper.UpdateItemInProject(data.item)
    end
  end

  local curpos = reaper.GetCursorPosition()
  reaper.SetEditCurPos(curpos, false, false)
  reaper.UpdateTimeline()
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
end

local function is_take_reversed(take)
  local src = reaper.GetMediaItemTake_Source(take)
  if not src then return false end
  local ok, _, _, rev = reaper.PCM_Source_GetSectionInfo(src)
  return ok and rev == true
end

local function get_take_source_len(take)
  local src = reaper.GetMediaItemTake_Source(take)
  if not src then return 0 end
  local len = reaper.GetMediaSourceLength(src)
  return len or 0
end

local function calc_reverse_startoffs_from_end(item, take)
  local src_len = get_take_source_len(take)
  local item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  local rate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
  if rate == 0 then rate = 1 end

  local audible_src_len = item_len * math.abs(rate)
  local offs = src_len - audible_src_len
  if offs < 0 then offs = 0 end
  return offs
end

local item_count = reaper.CountSelectedMediaItems(0)
if item_count == 0 then
  reaper.Undo_EndBlock("Media Explorer Replace (no items selected)", -1)
  return
end

local hwnd = reaper.JS_Window_Find("Media Explorer", true)
if not hwnd then
  reaper.Undo_EndBlock("Media Explorer Replace (Media Explorer not found)", -1)
  msg("Media Explorer not found!")
  return
end

local originally_selected = save_selected_items()
local itemsData = {}

for i = 0, item_count - 1 do
  local item = reaper.GetSelectedMediaItem(0, i)
  local take = reaper.GetActiveTake(item)

  if take and not reaper.TakeIsMIDI(take) then
    itemsData[#itemsData + 1] = {
      item = item,

      -- item params
      item_pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION"),
      item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH"),
      item_vol = reaper.GetMediaItemInfo_Value(item, "D_VOL"),
      snapoffs = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET"),

      fadein_len = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN"),
      fadeout_len = reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN"),
      fadein_dir = reaper.GetMediaItemInfo_Value(item, "D_FADEINDIR"),
      fadeout_dir = reaper.GetMediaItemInfo_Value(item, "D_FADEOUTDIR"),
      fadein_shape = reaper.GetMediaItemInfo_Value(item, "C_FADEINSHAPE"),
      fadeout_shape = reaper.GetMediaItemInfo_Value(item, "C_FADEOUTSHAPE"),

      -- take params
      rate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE"),
      pitch = reaper.GetMediaItemTakeInfo_Value(take, "D_PITCH"),
      take_vol = reaper.GetMediaItemTakeInfo_Value(take, "D_VOL"),
      take_pan = reaper.GetMediaItemTakeInfo_Value(take, "D_PAN"),
      startoffs = reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS"),
      ppitch = reaper.GetMediaItemTakeInfo_Value(take, "B_PPITCH"),
      chanmode = reaper.GetMediaItemTakeInfo_Value(take, "I_CHANMODE"),
      pitchmode = reaper.GetMediaItemTakeInfo_Value(take, "I_PITCHMODE"),

      reversed = is_take_reversed(take)
    }
  end
end

if #itemsData == 0 then
  reaper.Undo_EndBlock("Media Explorer Replace (no valid audio items)", -1)
  msg("No selected audio items with active audio takes found.")
  return
end

local tempoMatch = reaper.GetToggleCommandStateEx(ME_SECTION, CMD_TEMPO_MATCH)

if tempoMatch == 1 then
  reaper.JS_WindowMessage_Send(hwnd, "WM_COMMAND", CMD_REPLACE_STRETCH, 0, 0, 0)
else
  reaper.JS_WindowMessage_Send(hwnd, "WM_COMMAND", CMD_REPLACE, 0, 0, 0)
end

local tries = 0
local max_tries = 10

local function restore()
  tries = tries + 1
  if tries < max_tries then
    reaper.defer(restore)
    return
  end

  local reversed_items = {}

  -- 1. restore normal params
  for _, data in ipairs(itemsData) do
    local item = data.item
    if reaper.ValidatePtr2(0, item, "MediaItem*") then
      local take = reaper.GetActiveTake(item)
      if take and not reaper.TakeIsMIDI(take) then
        reaper.SetMediaItemInfo_Value(item, "D_POSITION", data.item_pos)
        reaper.SetMediaItemInfo_Value(item, "D_VOL", data.item_vol)
        reaper.SetMediaItemInfo_Value(item, "D_SNAPOFFSET", data.snapoffs)

        reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN", data.fadein_len)
        reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", data.fadeout_len)
        reaper.SetMediaItemInfo_Value(item, "D_FADEINDIR", data.fadein_dir)
        reaper.SetMediaItemInfo_Value(item, "D_FADEOUTDIR", data.fadeout_dir)
        reaper.SetMediaItemInfo_Value(item, "C_FADEINSHAPE", data.fadein_shape)
        reaper.SetMediaItemInfo_Value(item, "C_FADEOUTSHAPE", data.fadeout_shape)

        reaper.SetMediaItemTakeInfo_Value(take, "D_PITCH", data.pitch)
        reaper.SetMediaItemTakeInfo_Value(take, "D_VOL", data.take_vol)
        reaper.SetMediaItemTakeInfo_Value(take, "D_PAN", data.take_pan)
        reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", data.ppitch)
        reaper.SetMediaItemTakeInfo_Value(take, "I_CHANMODE", data.chanmode)
        reaper.SetMediaItemTakeInfo_Value(take, "I_PITCHMODE", data.pitchmode)

        if tempoMatch ~= 1 then
          reaper.SetMediaItemInfo_Value(item, "D_LENGTH", data.item_len)
          reaper.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", data.rate)
        end

        -- forward items can safely restore original start offset
        if not data.reversed then
          if tempoMatch ~= 1 then
            reaper.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", data.startoffs)
          end
        else
          reversed_items[#reversed_items + 1] = item
        end
      end
    end
  end

  -- 2. reverse all reversed items in one action
  if #reversed_items > 0 then
    reaper.PreventUIRefresh(1)

    reaper.SelectAllMediaItems(0, false)
    for _, item in ipairs(reversed_items) do
      if reaper.ValidatePtr2(0, item, "MediaItem*") then
        reaper.SetMediaItemSelected(item, true)
      end
    end

    reaper.Main_OnCommand(CMD_TOGGLE_TAKE_REVERSE, 0)

    reaper.PreventUIRefresh(-1)
  end

  -- 3. after reverse, recalc start offset from END of new source
  for _, item in ipairs(reversed_items) do
    if reaper.ValidatePtr2(0, item, "MediaItem*") then
      local take = reaper.GetActiveTake(item)
      if take and not reaper.TakeIsMIDI(take) then
        local new_offs = calc_reverse_startoffs_from_end(item, take)

        reaper.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", new_offs)
        reaper.UpdateItemInProject(item)
      end
    end
  end

  restore_selected_items(originally_selected)
  force_ui_refresh(itemsData)
  reaper.Undo_EndBlock("Media Explorer Replace preserving parameters", -1)
end

reaper.defer(restore)