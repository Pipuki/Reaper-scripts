--[[
  REAPER Lua Script
  Move edit cursor to original source time of selected item

  Формат:
  Minutes = 1
  Seconds = 32

  Це означає 1:32 відносно оригінального source item,
  з компенсацією обрізки спереду через D_STARTOFFS.
]]

local SCRIPT_NAME = "Move edit cursor to item original source time"
local EXT_SECTION = "MoveCursorToItemOriginalTime"

local function msg(text)
  reaper.MB(text, SCRIPT_NAME, 0)
end

local function trim(str)
  return tostring(str or ""):match("^%s*(.-)%s*$")
end

local function format_time(seconds)
  local sign = ""

  if seconds < 0 then
    sign = "-"
    seconds = math.abs(seconds)
  end

  local h = math.floor(seconds / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local s = seconds - h * 3600 - m * 60

  if h > 0 then
    return string.format("%s%d:%02d:%06.3f", sign, h, m, s)
  else
    return string.format("%s%d:%06.3f", sign, m, s)
  end
end

local function split_csv_2(csv)
  local a, b = tostring(csv or ""):match("^([^,]*),(.*)$")
  return a or "", b or ""
end

local function get_selected_item_and_take()
  local item = reaper.GetSelectedMediaItem(0, 0)

  if not item then
    return nil, nil, "Спочатку оберіть item."
  end

  local take = reaper.GetActiveTake(item)

  if not take then
    return nil, nil, "В обраному item немає active take."
  end

  return item, take, nil
end

local item, take, err = get_selected_item_and_take()

if err then
  msg(err)
  return
end

local item_pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
local item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")

local start_offset = reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
local playrate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")

if not playrate or playrate == 0 then
  msg("Некоректний playrate item.")
  return
end

local rate = math.abs(playrate)

local visible_source_start = start_offset
local visible_source_end = start_offset + item_len * rate

local last_min = reaper.GetExtState(EXT_SECTION, "minutes")
local last_sec = reaper.GetExtState(EXT_SECTION, "seconds")

if last_min == "" then last_min = "0" end
if last_sec == "" then last_sec = "0" end

local title = string.format(
  "Source start %s | visible end %s",
  format_time(visible_source_start),
  format_time(visible_source_end)
)

local minutes = nil
local seconds = nil
local min_text = nil
local sec_text = nil

while true do
  local ok, retvals = reaper.GetUserInputs(
    title,
    2,
    "Minutes,Seconds",
    last_min .. "," .. last_sec
  )

  if not ok then
    return
  end

  min_text, sec_text = split_csv_2(retvals)

  min_text = trim(min_text)
  sec_text = trim(sec_text)

  if min_text == "" then min_text = "0" end
  if sec_text == "" then sec_text = "0" end

  -- У seconds для мілісекунд використовуй крапку: 32.500
  sec_text = sec_text:gsub(",", ".")

  if not min_text:match("^%d+$") then
    msg("У полі Minutes потрібно ввести тільки ціле число.")
  elseif not sec_text:match("^%d+%.?%d*$") then
    msg("У полі Seconds потрібно ввести число. Для мілісекунд використовуй крапку, наприклад 32.500.")
  else
    minutes = tonumber(min_text)
    seconds = tonumber(sec_text)

    if not minutes or not seconds then
      msg("Не вдалося прочитати введений час.")
    elseif seconds >= 60 then
      msg("Seconds має бути менше 60.")
    else
      break
    end
  end
end

reaper.SetExtState(EXT_SECTION, "minutes", min_text, false)
reaper.SetExtState(EXT_SECTION, "seconds", sec_text, false)

local target_source_time = minutes * 60 + seconds

-- Головна формула:
-- item_pos = поточний початок видимого item
-- start_offset = скільки source вже обрізано спереду
-- target_source_time = час, який вводимо відносно оригінального source
--
-- Наприклад:
-- item обрізаний спереду на 10 сек
-- вводимо 1:32 = 92 сек
-- cursor = item_pos + (92 - 10)
local target_project_pos = item_pos + ((target_source_time - start_offset) / rate)

reaper.Undo_BeginBlock()

reaper.SetEditCurPos2(0, target_project_pos, true, false)
reaper.UpdateArrange()

reaper.Undo_EndBlock("Move edit cursor to item original source time", -1)
