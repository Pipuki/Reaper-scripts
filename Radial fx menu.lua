-- @description Radial fx menu
-- @author Codex
-- @version 0.1
-- @about
--   ReaImGui radial-style browser for REAPER FX folders.
--   Reads reaper-fxfolders.ini from the active resource path and inserts FX on the selected track.

local SCRIPT_NAME = "Radial fx menu"

local function msg(text)
  reaper.ShowMessageBox(tostring(text), SCRIPT_NAME, 0)
end

if not reaper.ImGui_CreateContext then
  msg("ReaImGui is required for this script.")
  return
end

local ctx = reaper.ImGui_CreateContext(SCRIPT_NAME)
local resource_path = reaper.GetResourcePath()
local sep = package.config:sub(1, 1)
local fxfolders_path = resource_path .. sep .. "reaper-fxfolders.ini"
local vstplugins64_path = resource_path .. sep .. "reaper-vstplugins64.ini"
local vstrenames64_path = resource_path .. sep .. "reaper-vstrenames64.ini"
local debug_export_path = resource_path .. sep .. "Scripts" .. sep .. "User" .. sep .. "Radial fx menu debug.tsv"

local state = {
  folders = {},
  selected_folder = 1,
  filter = "",
  status = "",
  request_close = false,
  center_x = 0,
  center_y = 0,
  first_frame = true,
}

local plugin_names = {}
local plugin_available = {}
local debug_rows = {}

local function trim(s)
  return (s or ""):match("^%s*(.-)%s*$")
end

local function clean_display_name(name)
  local cleaned = trim(name)
  if cleaned == "" or cleaned == "<SHELL>" then return nil end

  cleaned = cleaned:gsub("!!!VSTi", "")
  cleaned = cleaned:gsub("!!!VST3i", "")
  cleaned = cleaned:gsub("!!!VST3", "")
  cleaned = cleaned:gsub("!!!VST", "")
  cleaned = cleaned:gsub("%s+", " ")

  return trim(cleaned)
end

local function normalize_key(s)
  local key = tostring(s or ""):lower()
  key = key:gsub("!!!vst3i", "")
  key = key:gsub("!!!vsti", "")
  key = key:gsub("!!!vst3", "")
  key = key:gsub("!!!vst", "")
  key = key:gsub("%.dll", "")
  key = key:gsub("%.vst3", "")
  key = key:gsub("%.jsfx", "")
  key = key:gsub("[^%w<]+", "")
  return key
end

local function plugin_key(path, keep_subplugin_id)
  local clean = tostring(path or "")
  if not keep_subplugin_id then
    clean = clean:gsub("<.*$", "")
  end
  clean = clean:gsub("[/\\]+$", "")
  clean = clean:match("([^/\\]+)$") or clean
  return clean
end

local function clean_fx_path(raw)
  return tostring(raw or ""):gsub("<.*$", "")
end

local function path_exists(path)
  local file = io.open(path, "rb")
  if file then
    file:close()
    return true
  end

  local ok, _, code = os.rename(path, path)
  return ok or code == 13
end

local function is_available_item(raw)
  local path = clean_fx_path(raw)

  if path:match("^%a:[/\\]") then
    local key = plugin_key(raw, true)
    return path_exists(path) or plugin_available[key:lower()] or plugin_available[normalize_key(key)]
  end

  return true
end

local function item_debug_info(raw)
  local path = clean_fx_path(raw)
  local full_key = plugin_key(raw, true)
  local base_key = plugin_key(raw, false)
  local exists = path:match("^%a:[/\\]") and path_exists(path) or false
  local registry = plugin_available[full_key:lower()]
    or plugin_available[normalize_key(full_key)]
    or plugin_available[base_key:lower()]
    or plugin_available[normalize_key(base_key)]
    or false

  local available = true
  local reason = "non-file entry"

  if path:match("^%a:[/\\]") then
    available = exists or registry
    if exists then
      reason = "path exists"
    elseif registry then
      reason = "registry match"
    else
      reason = "missing path and registry"
    end
  end

  return {
    path = path,
    full_key = full_key,
    base_key = base_key,
    exists = exists,
    registry = registry and true or false,
    available = available,
    reason = reason,
  }
end

local function basename(path)
  local clean = plugin_key(path)
  clean = clean:gsub("%.vst3$", "")
  clean = clean:gsub("%.dll$", "")
  clean = clean:gsub("%.jsfx$", "")
  clean = clean:gsub("%.RfxChain$", "")
  clean = clean:gsub("%(x64%)", "")
  clean = clean:gsub("_x64$", "")
  clean = clean:gsub("%-64bit$", "")
  clean = clean:gsub("_64$", "")
  return trim(clean)
end

local function add_name_alias(map, key, value)
  value = clean_display_name(value)
  if not key or not value or value == "" then return end
  map[key:lower()] = value
  map[normalize_key(key)] = value
end

local function add_available_alias(map, key)
  if not key or key == "" then return end
  map[key:lower()] = true
  map[normalize_key(key)] = true
end

local function load_plugin_names()
  local names = {}
  local available = {}

  local function load_renames(path)
    local file = io.open(path, "r")
    if not file then return end

    for line in file:lines() do
      local key, value = line:match("^%s*([^=]+)=(.+)$")
      if key and value then
        add_name_alias(names, trim(key), trim(value))
        add_available_alias(available, trim(key))
      end
    end

    file:close()
  end

  local function load_vst_names(path)
    local file = io.open(path, "r")
    if not file then return end

    for line in file:lines() do
      local key, value = line:match("^%s*([^=]+)=(.+)$")
      if key and value then
        add_available_alias(available, trim(key))
        local friendly = value:match(",([^,]+)$")
        if friendly and friendly:match("%S") then
          add_name_alias(names, trim(key), trim(friendly))
        end
      end
    end

    file:close()
  end

  load_vst_names(vstplugins64_path)
  load_renames(vstrenames64_path)
  return names, available
end

plugin_names, plugin_available = load_plugin_names()

local function friendly_name(raw)
  local full_key = plugin_key(raw, true)
  local base_key = plugin_key(raw, false)
  return plugin_names[full_key:lower()]
    or plugin_names[normalize_key(full_key)]
    or plugin_names[base_key:lower()]
    or plugin_names[normalize_key(base_key)]
    or clean_display_name(basename(raw))
    or basename(raw)
end

local function read_ini_sections(path)
  local file = io.open(path, "r")
  if not file then return nil end

  local sections = {}
  local section

  for line in file:lines() do
    local name = line:match("^%s*%[([^%]]+)%]")
    if name then
      section = {}
      sections[name] = section
    elseif section then
      local key, value = line:match("^%s*([^=]+)=(.*)$")
      if key then
        section[trim(key)] = trim(value)
      end
    end
  end

  file:close()
  return sections
end

local function sort_by_label(items)
  table.sort(items, function(a, b)
    return a.label:lower() < b.label:lower()
  end)
end

local function add_debug_row(row)
  debug_rows[#debug_rows + 1] = row
end

local function yesno(value)
  return value and "yes" or "no"
end

local function tsv(value)
  return tostring(value or ""):gsub("\t", " "):gsub("[\r\n]+", " ")
end

local function export_debug()
  local file = io.open(debug_export_path, "w")
  if not file then
    state.status = "Cannot write debug export"
    return
  end

  file:write(table.concat({
    "folder",
    "folder_id",
    "item_index",
    "shown",
    "reason",
    "label",
    "exists",
    "registry",
    "duplicate",
    "missing_x86",
    "type",
    "full_key",
    "base_key",
    "raw",
  }, "\t") .. "\n")

  for _, row in ipairs(debug_rows) do
    file:write(table.concat({
      tsv(row.folder),
      tsv(row.folder_id),
      tsv(row.item_index),
      yesno(row.shown),
      tsv(row.reason),
      tsv(row.label),
      yesno(row.exists),
      yesno(row.registry),
      yesno(row.duplicate),
      yesno(row.missing_x86),
      tsv(row.type_id),
      tsv(row.full_key),
      tsv(row.base_key),
      tsv(row.raw),
    }, "\t") .. "\n")
  end

  file:close()
  state.status = "Debug exported: " .. debug_export_path
end

local function load_folders()
  plugin_names, plugin_available = load_plugin_names()
  debug_rows = {}

  local sections = read_ini_sections(fxfolders_path)
  if not sections or not sections.Folders then
    state.folders = {}
    state.status = "Cannot read " .. fxfolders_path
    return
  end

  local folders = {}
  local folder_list = sections.Folders
  local count = tonumber(folder_list.NbFolders) or 0

  for i = 0, count - 1 do
    local id = tonumber(folder_list["Id" .. i])
    local name = folder_list["Name" .. i]

    if id and name and name:match("%S") and not name:match("^%-+$") then
      local section = sections["Folder" .. id]
      local items = {}

      if section then
        local item_count = tonumber(section.Nb) or 0
        local seen_items = {}

        for item_i = 0, item_count - 1 do
          local raw = section["Item" .. item_i]
          local type_id = tonumber(section["Type" .. item_i]) or 0

          if raw and raw:match("%S") then
            local label = friendly_name(raw)
            local seen_key = normalize_key(label)
            local info = item_debug_info(raw)
            local is_missing_x86 = raw:match("^%a:[/\\]")
              and not path_exists(clean_fx_path(raw))
              and label:lower():find("x86", 1, true)
            local duplicate = seen_items[seen_key] and true or false
            local shown = info.available and not is_missing_x86 and not duplicate
            local reason = info.reason

            if is_missing_x86 then
              reason = "missing x86"
            elseif duplicate then
              reason = "duplicate label"
            elseif shown then
              reason = "shown: " .. reason
            end

            add_debug_row({
              folder = name,
              folder_id = id,
              item_index = item_i,
              shown = shown,
              reason = reason,
              label = label,
              exists = info.exists,
              registry = info.registry,
              duplicate = duplicate,
              missing_x86 = is_missing_x86 and true or false,
              type_id = type_id,
              full_key = info.full_key,
              base_key = info.base_key,
              raw = raw,
            })

            if shown then
              seen_items[seen_key] = true

              items[#items + 1] = {
                label = label,
                raw = raw,
                type_id = type_id,
              }
            end
          end
        end
      end

      sort_by_label(items)
      folders[#folders + 1] = {
        id = id,
        name = name,
        items = items,
      }
    end
  end

  state.folders = folders
  if state.selected_folder > #folders then state.selected_folder = 1 end
  state.status = "Synced " .. #folders .. " folders"
end

local function get_target_track()
  local track = reaper.GetSelectedTrack(0, 0)
  if track then return track end

  local count = reaper.CountTracks(0)
  if count == 0 then
    reaper.InsertTrackAtIndex(0, true)
    return reaper.GetTrack(0, 0)
  end

  return reaper.GetTrack(0, 0)
end

local function move_fx_window_to_mouse(track, fx_index, tries)
  tries = tries or 12

  if not reaper.TrackFX_GetFloatingWindow then return end

  local hwnd = reaper.TrackFX_GetFloatingWindow(track, fx_index)
  if hwnd then
    local mouse_x, mouse_y = reaper.GetMousePosition()

    if reaper.JS_Window_GetRect and reaper.JS_Window_Move then
      local ok, left, top, right, bottom = reaper.JS_Window_GetRect(hwnd)
      if ok then
        local width = math.max(120, right - left)
        local height = math.max(80, bottom - top)
        reaper.JS_Window_Move(hwnd, math.floor(mouse_x - width * 0.5), math.floor(mouse_y - height * 0.5))
      end
    end

    return
  end

  if tries > 0 then
    reaper.defer(function()
      move_fx_window_to_mouse(track, fx_index, tries - 1)
    end)
  end
end

local function add_fx(item)
  local track = get_target_track()
  if not track then
    state.status = "No track available"
    return
  end

  reaper.Undo_BeginBlock()
  local fx_index = reaper.TrackFX_AddByName(track, item.raw, false, -1)
  reaper.Undo_EndBlock("Add FX: " .. item.label, -1)

  if fx_index >= 0 then
    reaper.TrackFX_Show(track, fx_index, 3)
    move_fx_window_to_mouse(track, fx_index)
    state.status = "Added " .. item.label
    state.request_close = true
  else
    state.status = "Could not add " .. item.label
  end
end

local function filtered_items(folder)
  if not folder then return {} end
  local q = state.filter:lower()
  if q == "" then return folder.items end

  local result = {}
  for _, item in ipairs(folder.items) do
    if item.label:lower():find(q, 1, true) or item.raw:lower():find(q, 1, true) then
      result[#result + 1] = item
    end
  end
  return result
end

local function text_size(text)
  local ok, w, h = pcall(reaper.ImGui_CalcTextSize, ctx, text)
  if ok then return w, h end
  return 80, 18
end

local function draw_folder_tiles()
  local avail_x = reaper.ImGui_GetContentRegionAvail(ctx)
  local gap = 8
  local min_tile_w = 132
  local columns = math.max(2, math.floor((avail_x + gap) / (min_tile_w + gap)))
  local tile_w = math.floor((avail_x - gap * (columns - 1)) / columns)
  local tile_h = 54

  reaper.ImGui_Text(ctx, "Folders")
  reaper.ImGui_Separator(ctx)

  for i, folder in ipairs(state.folders) do
    local label = folder.name .. " (" .. #folder.items .. ")"
    if i == state.selected_folder then
      label = "> " .. label
    end

    if reaper.ImGui_Button(ctx, label .. "##folder_" .. i, tile_w, tile_h) then
      state.selected_folder = i
    end

    if i % columns ~= 0 and i < #state.folders then
      reaper.ImGui_SameLine(ctx)
    end
  end

  reaper.ImGui_Spacing(ctx)
end

local function draw_item_list()
  local folder = state.folders[state.selected_folder]
  if not folder then
    reaper.ImGui_Text(ctx, "No folders found")
    return
  end

  local items = filtered_items(folder)
  reaper.ImGui_Text(ctx, folder.name .. " (" .. #items .. ")")
  reaper.ImGui_Separator(ctx)

  if #items == 0 then
    reaper.ImGui_TextDisabled(ctx, "No FX in this folder")
    return
  end

  local avail_x = reaper.ImGui_GetContentRegionAvail(ctx)
  local button_w = math.max(180, math.min(260, (avail_x - 18) / 3))
  local button_h = 28
  local columns = math.max(1, math.floor(avail_x / (button_w + 8)))

  for i, item in ipairs(items) do
    local label = item.label
    if #label > 32 then label = label:sub(1, 31) .. "." end

    if reaper.ImGui_Button(ctx, label .. "##fx_" .. i, button_w, button_h) then
      add_fx(item)
    end

    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, item.raw)
    end

    if i % columns ~= 0 and i < #items then
      reaper.ImGui_SameLine(ctx)
    end
  end
end

local function frame()
  reaper.ImGui_SetNextWindowSize(ctx, 920, 680, reaper.ImGui_Cond_FirstUseEver())

  if state.first_frame then
    local mouse_x, mouse_y = reaper.GetMousePosition()
    reaper.ImGui_SetNextWindowPos(ctx, mouse_x - 460, mouse_y - 340, reaper.ImGui_Cond_FirstUseEver())
    state.first_frame = false
  end

  local visible, open = reaper.ImGui_Begin(ctx, SCRIPT_NAME, true)
  if visible then
    if reaper.ImGui_Button(ctx, "Rescan") then
      load_folders()
    end

    reaper.ImGui_SameLine(ctx)
    if reaper.ImGui_Button(ctx, "Debug export") then
      export_debug()
    end

    reaper.ImGui_SameLine(ctx)
    reaper.ImGui_SetNextItemWidth(ctx, 260)
    local changed, new_filter = reaper.ImGui_InputText(ctx, "Filter", state.filter)
    if changed then state.filter = new_filter end

    reaper.ImGui_SameLine(ctx)
    if reaper.ImGui_Button(ctx, "Clear") then state.filter = "" end

    reaper.ImGui_SameLine(ctx)
    reaper.ImGui_TextDisabled(ctx, state.status)

    reaper.ImGui_Spacing(ctx)
    draw_folder_tiles()
    draw_item_list()

    reaper.ImGui_End(ctx)
  end

  if open and not state.request_close then
    reaper.defer(frame)
  else
    if reaper.ImGui_DestroyContext then
      reaper.ImGui_DestroyContext(ctx)
    end
  end
end

load_folders()
frame()
