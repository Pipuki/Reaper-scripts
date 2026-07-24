-- @description Open All Sounds database and randomize Media Explorer
-- @author Codex
-- @version 0.1.0
-- @about
--   Opens Media Explorer, selects the "All Sounds" shortcut/database, then runs
--   Media Explorer action 42122: Randomize file list.
--   Requires js_ReaScriptAPI for JS_Window_OnCommand.

local r = reaper

local SCRIPT_NAME = "Open All Sounds database and randomize Media Explorer"
local TARGET_DATABASE = "All Sounds"
local SHORTCUT_NUMBER_OVERRIDE = nil

local MEDIA_EXPLORER_RANDOMIZE_FILE_LIST = 42122
local MEDIA_EXPLORER_GO_TO_SHORTCUT_1 = 42098
local MAX_GO_TO_SHORTCUT_ACTIONS = 20
local WAIT_AFTER_SELECT_SECONDS = 0.25

local function msg(text)
  r.ShowMessageBox(tostring(text), SCRIPT_NAME, 0)
end

local function trim(value)
  return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function basename(path)
  return tostring(path or ""):match("([^/\\]+)$") or tostring(path or "")
end

local function normalize_name(value)
  local name = trim(value)
  name = basename(name)
  name = name:gsub("%.ReaperFileList$", "")
  name = name:gsub("%.reaperfilelist$", "")
  name = name:gsub("^DB:%s*", "")
  name = name:gsub("^db:%s*", "")
  name = name:gsub("%s+", " ")
  return name:lower()
end

local function shortcut_key_kind(key)
  local idx = key:match("^ShortcutTID(%d+)$")
  if idx then return "title", tonumber(idx) end

  idx = key:match("^ShortcutT(%d+)$")
  if idx then return "title", tonumber(idx) end

  idx = key:match("^ShortcutID(%d+)$")
  if idx then return "id", tonumber(idx) end

  idx = key:match("^Shortcut(%d+)$")
  if idx then return "path", tonumber(idx) end

  return nil, nil
end

local function record_matches(record, target)
  local target_key = normalize_name(target)
  local candidates = {
    record.title,
    record.id,
    record.path,
  }

  for i = 1, #candidates do
    local value = candidates[i]
    if value and normalize_name(value) == target_key then
      return true
    end
  end

  return false
end

local function display_name(record)
  return record.title or record.id or record.path or ("shortcut index " .. tostring(record.raw_index))
end

local function read_media_explorer_sections()
  local ini_path = r.get_ini_file()
  local file, err = io.open(ini_path, "r")
  if not file then
    return nil, "Could not read reaper.ini:\n" .. tostring(ini_path) .. "\n\n" .. tostring(err)
  end

  local sections = {}
  local current = nil

  for line in file:lines() do
    local section_name = line:match("^%s*%[([^%]]+)%]")
    if section_name then
      if section_name:lower():find("reaper_explorer", 1, true) then
        current = {
          name = section_name,
          records = {},
        }
        sections[#sections + 1] = current
      else
        current = nil
      end
    elseif current then
      local key, value = line:match("^%s*([^=]+)%s*=%s*(.-)%s*$")
      if key and value then
        local kind, raw_index = shortcut_key_kind(trim(key))
        if kind and raw_index then
          local record = current.records[raw_index]
          if not record then
            record = { raw_index = raw_index }
            current.records[raw_index] = record
          end
          record[kind] = trim(value)
        end
      end
    end
  end

  file:close()
  return sections, nil, ini_path
end

local function ordered_records(records)
  local indices = {}
  for raw_index in pairs(records) do
    indices[#indices + 1] = raw_index
  end

  table.sort(indices)

  local ordered = {}
  for i = 1, #indices do
    local record = records[indices[i]]
    record.shortcut_number = i
    ordered[#ordered + 1] = record
  end

  return ordered
end

local function describe_found_shortcuts(sections)
  local names = {}

  for _, section in ipairs(sections or {}) do
    local records = ordered_records(section.records)
    for _, record in ipairs(records) do
      names[#names + 1] = tostring(record.shortcut_number) .. ": " .. display_name(record)
      if #names >= 30 then
        names[#names + 1] = "..."
        return table.concat(names, "\n")
      end
    end
  end

  if #names == 0 then
    return "(no Media Explorer shortcuts found in reaper.ini)"
  end

  return table.concat(names, "\n")
end

local function find_shortcut_number(target)
  local sections, err, ini_path = read_media_explorer_sections()
  if not sections then
    return nil, err
  end

  for _, section in ipairs(sections) do
    local records = ordered_records(section.records)
    for _, record in ipairs(records) do
      if record_matches(record, target) then
        return record.shortcut_number, nil, record, ini_path
      end
    end
  end

  return nil,
    "Could not find Media Explorer database/shortcut named \"" .. target .. "\" in reaper.ini.\n\n" ..
    "Found shortcuts:\n" .. describe_found_shortcuts(sections)
end

local function run_after(seconds, fn)
  local deadline = r.time_precise() + seconds

  local function tick()
    if r.time_precise() >= deadline then
      fn()
    else
      r.defer(tick)
    end
  end

  r.defer(tick)
end

local function run_media_explorer_action(hwnd, command_id)
  if r.JS_Window_SetFocus then
    r.JS_Window_SetFocus(hwnd)
  end
  r.JS_Window_OnCommand(hwnd, command_id)
end

local function main()
  if not r.JS_Window_OnCommand then
    msg("This script requires js_ReaScriptAPI.\n\nInstall it from ReaPack, then restart REAPER and run the script again.")
    return
  end

  local shortcut_number = SHORTCUT_NUMBER_OVERRIDE
  local err = nil

  if not shortcut_number then
    shortcut_number, err = find_shortcut_number(TARGET_DATABASE)
    if not shortcut_number then
      msg(err)
      return
    end
  end

  if shortcut_number < 1 or shortcut_number > MAX_GO_TO_SHORTCUT_ACTIONS then
    msg(
      "Found \"" .. TARGET_DATABASE .. "\" at Media Explorer shortcut #" .. tostring(shortcut_number) .. ".\n\n" ..
      "REAPER exposes direct Go to shortcut actions only for shortcuts 1-" ..
      tostring(MAX_GO_TO_SHORTCUT_ACTIONS) .. ". Move the database into the first " ..
      tostring(MAX_GO_TO_SHORTCUT_ACTIONS) .. " shortcuts, or set SHORTCUT_NUMBER_OVERRIDE at the top of this script."
    )
    return
  end

  local explorer = r.OpenMediaExplorer("", false)
  if not explorer then
    msg("Could not open Media Explorer.")
    return
  end

  local go_to_shortcut_action = MEDIA_EXPLORER_GO_TO_SHORTCUT_1 + shortcut_number - 1
  run_media_explorer_action(explorer, go_to_shortcut_action)

  run_after(WAIT_AFTER_SELECT_SECONDS, function()
    run_media_explorer_action(explorer, MEDIA_EXPLORER_RANDOMIZE_FILE_LIST)
  end)
end

main()
