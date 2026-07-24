-- @description Arrange drag tools + envelope lane tools
-- @version 1.20.0
-- @author OpenAI

local r = reaper

--------------------------------------------------
-- requirements
--------------------------------------------------
if not r.JS_Mouse_GetState then
  r.MB("This script requires js_ReaScriptAPI.", "Error", 0)
  return
end

if not r.BR_PositionAtMouseCursor or not r.BR_GetMouseCursorContext then
  r.MB("This script requires SWS extension.", "Error", 0)
  return
end

--------------------------------------------------
-- bindings
--------------------------------------------------
-- ARRANGE / TRACK
-- Ctrl + LMB             = paint
-- Alt + LMB              = erase
-- Ctrl + Alt + LMB       = mute item toggle
--
-- ENVELOPE LANE
-- Alt + drag             = delete crossed points
-- Ctrl + click/drag      = passthrough (do nothing, let native MM work)
-- Ctrl + Alt + drag      = toggle mute crossed automation items (via action)

--------------------------------------------------
-- config
--------------------------------------------------
local STEP_PX = 4
local MAINTENANCE_INTERVAL = 0.30
local EDGE_TOL_PX = 6
local PRE_ITEM_SAFE_PX = 6

-- REAPER action: Options: Toggle snapping
local SNAP_TOGGLE_CMD = 1157

-- IMPORTANT:
-- put here the action ID that toggles mute for SELECTED automation items
-- if left = 0, Ctrl+Alt+drag in envelope lane will do nothing
local ENV_AI_MUTE_ACTION_ID = 0

--------------------------------------------------
-- masks
--------------------------------------------------
local MASK_LMB   = 1
local MASK_CTRL  = 4
local MASK_SHIFT = 8
local MASK_ALT   = 16

local MASK_PAINT = MASK_LMB | MASK_CTRL
local MASK_ERASE = MASK_LMB | MASK_ALT
local MASK_MUTE  = MASK_LMB | MASK_CTRL | MASK_ALT

--------------------------------------------------
-- temporary snap override on Alt
--------------------------------------------------
local alt_snap_override_active = false
local alt_snap_restore_on_release = false

--------------------------------------------------
-- persistent arrange gesture state
--------------------------------------------------
local gesture_active = false
local gesture_mode = nil -- "paint" / "erase" / "mute"
local undo_open = false

local prev_x, prev_y = nil, nil
local prev_time = nil
local prev_item = nil
local prev_has_item = false
local armed = false

local touched_items = {}
local current_project = nil
local current_project_name = ""

--------------------------------------------------
-- envelope-lane gesture state
--------------------------------------------------
local env_gesture_active = false
local env_gesture_mode = nil -- "env_delete_points" / "env_toggle_ai_mute"
local env_gesture_env = nil
local env_prev_time = nil
local env_undo_open = false
local env_crossed_ai = {}

--------------------------------------------------
-- ctrl-session state for paint
--------------------------------------------------
local ctrl_session_active = false
local ctrl_session_painted_cells = {}
local ctrl_session_last_selected_by_track = {}
local ctrl_session_selected_count_by_track = {}
local ctrl_session_source_by_track = {}
local ctrl_session_last_added_by_track = {}

--------------------------------------------------
-- caches
--------------------------------------------------
local last_selected_by_track = {}
local current_selected_count_by_track = {}
local most_common_by_track = {}
local track_inventory = {}
local dirty_tracks = {}
local last_maintenance_time = 0

--------------------------------------------------
-- helpers
--------------------------------------------------
local function round(n)
  return math.floor(n + 0.5)
end

local function time_key(t)
  return string.format("%.10f", t)
end

local function validate_item(item)
  return item and r.ValidatePtr2(0, item, "MediaItem*")
end

local function validate_track(track)
  return track and r.ValidatePtr2(0, track, "MediaTrack*")
end

local function validate_env(env)
  return env and r.ValidatePtr2(0, env, "TrackEnvelope*")
end

local function get_current_project()
  local proj, fn = r.EnumProjects(-1, "")
  return proj, fn or ""
end

local function get_mouse_state()
  return r.JS_Mouse_GetState(0xFF)
end

local function is_snap_enabled()
  return r.GetToggleCommandStateEx(0, SNAP_TOGGLE_CMD) == 1
end

local function toggle_snap()
  r.Main_OnCommand(SNAP_TOGGLE_CMD, 0)
end

local function update_alt_snap_override(alt_now)
  if alt_now and not alt_snap_override_active then
    alt_snap_override_active = true
    alt_snap_restore_on_release = is_snap_enabled()

    if alt_snap_restore_on_release then
      toggle_snap()
    end

  elseif (not alt_now) and alt_snap_override_active then
    if alt_snap_restore_on_release and not is_snap_enabled() then
      toggle_snap()
    end

    alt_snap_override_active = false
    alt_snap_restore_on_release = false
  end
end

local function restore_snap_on_exit()
  if alt_snap_override_active and alt_snap_restore_on_release and not is_snap_enabled() then
    toggle_snap()
  end
end

local function paint_combo_held(s)
  return ((s & MASK_PAINT) == MASK_PAINT)
     and ((s & MASK_ALT) == 0)
     and ((s & MASK_SHIFT) == 0)
end

local function erase_combo_held(s)
  return ((s & MASK_ERASE) == MASK_ERASE)
     and ((s & MASK_CTRL) == 0)
     and ((s & MASK_SHIFT) == 0)
end

local function mute_combo_held(s)
  return ((s & MASK_MUTE) == MASK_MUTE)
     and ((s & MASK_SHIFT) == 0)
end

local function ctrl_only_held(s)
  return ((s & MASK_CTRL) == MASK_CTRL)
     and ((s & MASK_ALT) == 0)
     and ((s & MASK_SHIFT) == 0)
end

local function env_delete_combo_held(s)
  return ((s & MASK_LMB) == MASK_LMB)
     and ((s & MASK_ALT) == MASK_ALT)
     and ((s & MASK_CTRL) == 0)
     and ((s & MASK_SHIFT) == 0)
end

local function env_ai_mute_combo_held(s)
  return ((s & MASK_LMB) == MASK_LMB)
     and ((s & MASK_ALT) == MASK_ALT)
     and ((s & MASK_CTRL) == MASK_CTRL)
     and ((s & MASK_SHIFT) == 0)
end

local function get_track_guid(track)
  local _, guid = r.GetSetMediaTrackInfo_String(track, "GUID", "", false)
  return guid
end

local function get_item_guid(item)
  local _, guid = r.GetSetMediaItemInfo_String(item, "GUID", "", false)
  return guid
end

local function get_item_at_point(x, y)
  return r.GetItemFromPoint(x, y, false)
end

local function get_track_at_point(x, y)
  return r.GetTrackFromPoint(x, y)
end

local function get_mouse_time()
  local pos = r.BR_PositionAtMouseCursor(false)
  if pos == nil or pos == -1 then return nil end
  return pos
end

local function quantize_to_grid(time)
  return r.SnapToGrid(0, time)
end

local function reset_gesture_touched()
  touched_items = {}
end

local function reset_env_gesture()
  env_gesture_active = false
  env_gesture_mode = nil
  env_gesture_env = nil
  env_prev_time = nil
  env_undo_open = false
  env_crossed_ai = {}
end

local function mark_track_dirty(track)
  if not validate_track(track) then return end
  dirty_tracks[get_track_guid(track)] = true
end

local function get_env_context()
  local window, segment, details = r.BR_GetMouseCursorContext()
  local env = nil

  if r.BR_GetMouseCursorContext_Envelope then
    env = r.BR_GetMouseCursorContext_Envelope()
    if not validate_env(env) then env = nil end
  end

  local is_env_lane = false

  if window == "arrange" then
    if env then
      is_env_lane = true
    elseif segment == "envelope" then
      is_env_lane = true
    elseif details and tostring(details):lower():find("env", 1, true) then
      is_env_lane = true
    end
  end

  return is_env_lane, env, window, segment, details
end

--------------------------------------------------
-- arrange edge / safe zones
--------------------------------------------------
local function get_arrange_view()
  local start_time, end_time = r.GetSet_ArrangeView2(0, false, 0, 0, 0, 0)
  return start_time, end_time
end

local function get_time_per_pixel()
  local start_time, end_time = get_arrange_view()
  local hwnd = r.GetMainHwnd()
  local arrange = r.JS_Window_FindChildByID(hwnd, 0x3E8)
  if not arrange then
    local span = end_time - start_time
    return span / 1000.0
  end

  local _, left, _, right, _ = r.JS_Window_GetRect(arrange)
  local w = math.max(1, right - left)
  local span = end_time - start_time
  return span / w
end

local function is_near_item_edge(track, time_pos, tol_time)
  if not validate_track(track) or not time_pos then return false end

  local cnt = r.CountTrackMediaItems(track)
  for i = 0, cnt - 1 do
    local item = r.GetTrackMediaItem(track, i)
    if validate_item(item) then
      local pos = r.GetMediaItemInfo_Value(item, "D_POSITION")
      local len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
      local item_end = pos + len

      if math.abs(time_pos - pos) <= tol_time or math.abs(time_pos - item_end) <= tol_time then
        return true
      end
    end
  end

  return false
end

local function is_in_pre_item_safe_zone_for_item(item, time_pos, safe_px)
  if not validate_item(item) or not time_pos then return false end

  local tol_time = get_time_per_pixel() * safe_px
  local pos = r.GetMediaItemInfo_Value(item, "D_POSITION")
  local len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
  local item_end = pos + len

  return (math.abs(time_pos - pos) <= tol_time) or (math.abs(time_pos - item_end) <= tol_time)
end

local function paint_start_allowed(x, y, mouse_time, has_item)
  if has_item then return false end
  if not mouse_time then return false end

  local track = get_track_at_point(x, y)
  if not validate_track(track) then return false end

  local ctx_ok = true
  if r.BR_GetMouseCursorContext then
    local window, segment, details = r.BR_GetMouseCursorContext()
    if window ~= "arrange" then
      ctx_ok = false
    end
    if segment == "item" or segment == "item_edge" then
      ctx_ok = false
    end
    if details == "item_edge" then
      ctx_ok = false
    end
  end
  if not ctx_ok then return false end

  local tol_time = get_time_per_pixel() * EDGE_TOL_PX
  if is_near_item_edge(track, mouse_time, tol_time) then
    return false
  end

  return true
end

--------------------------------------------------
-- source key for "most common"
--------------------------------------------------
local function get_source_key(item)
  if not validate_item(item) then return nil end

  local take = r.GetActiveTake(item)
  local item_len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
  local startoffs = take and r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS") or 0
  local playrate = take and r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE") or 1
  local pitch = take and r.GetMediaItemTakeInfo_Value(take, "D_PITCH") or 0

  local src_name = "NO_TAKE"
  if take then
    if r.TakeIsMIDI(take) then
      local _, tk_name = r.GetSetMediaItemTakeInfo_String(take, "P_NAME", "", false)
      src_name = "MIDI:" .. (tk_name or "")
    else
      local src = r.GetMediaItemTake_Source(take)
      if src then
        local fn = r.GetMediaSourceFileName(src, "")
        src_name = "AUDIO:" .. (fn or "")
      end
    end
  end

  return table.concat({
    src_name,
    string.format("%.8f", startoffs),
    string.format("%.8f", playrate),
    string.format("%.8f", pitch),
    string.format("%.8f", item_len),
  }, "|")
end

--------------------------------------------------
-- track scan
--------------------------------------------------
local function scan_track(track)
  if not validate_track(track) then return end

  local guid = get_track_guid(track)
  local item_count = r.CountTrackMediaItems(track)

  local histogram = {}
  local anchors = {}

  for i = 0, item_count - 1 do
    local item = r.GetTrackMediaItem(track, i)
    if validate_item(item) then
      local skey = get_source_key(item)
      if skey then
        local h = histogram[skey]
        if h then
          h.count = h.count + 1
        else
          histogram[skey] = {
            count = 1,
            exemplar_item = item,
            source_key = skey,
          }
        end
      end

      local pos = r.GetMediaItemInfo_Value(item, "D_POSITION")
      local snapoff = r.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")
      local anchor = quantize_to_grid(pos + snapoff)
      anchors[time_key(anchor)] = true
    end
  end

  local best = nil
  for _, v in pairs(histogram) do
    if (not best) or (v.count > best.count) then
      best = v
    end
  end

  if best then
    most_common_by_track[guid] = {
      item = best.exemplar_item,
      source_key = best.source_key,
      count = best.count,
    }
  else
    most_common_by_track[guid] = nil
  end

  track_inventory[guid] = {
    track = track,
    item_count = item_count,
    histogram = histogram,
    anchors = anchors,
  }

  dirty_tracks[guid] = nil
end

local function full_rescan_project()
  last_selected_by_track = {}
  current_selected_count_by_track = {}
  most_common_by_track = {}
  track_inventory = {}
  dirty_tracks = {}

  local track_count = r.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = r.GetTrack(0, i)
    scan_track(track)
  end
end

--------------------------------------------------
-- selection watcher
--------------------------------------------------
local function update_selection_cache()
  current_selected_count_by_track = {}

  local sel_count = r.CountSelectedMediaItems(0)
  for i = 0, sel_count - 1 do
    local item = r.GetSelectedMediaItem(0, i)
    if validate_item(item) then
      local track = r.GetMediaItemTrack(item)
      if validate_track(track) then
        local guid = get_track_guid(track)
        current_selected_count_by_track[guid] = (current_selected_count_by_track[guid] or 0) + 1
        last_selected_by_track[guid] = item
      end
    end
  end
end

--------------------------------------------------
-- ctrl-session management
--------------------------------------------------
local function reset_ctrl_session()
  ctrl_session_painted_cells = {}
  ctrl_session_last_selected_by_track = {}
  ctrl_session_selected_count_by_track = {}
  ctrl_session_source_by_track = {}
  ctrl_session_last_added_by_track = {}
end

local function snapshot_ctrl_session_sources()
  reset_ctrl_session()

  local sel_count = r.CountSelectedMediaItems(0)
  for i = 0, sel_count - 1 do
    local item = r.GetSelectedMediaItem(0, i)
    if validate_item(item) then
      local track = r.GetMediaItemTrack(item)
      if validate_track(track) then
        local guid = get_track_guid(track)
        ctrl_session_selected_count_by_track[guid] = (ctrl_session_selected_count_by_track[guid] or 0) + 1
        ctrl_session_last_selected_by_track[guid] = item
      end
    end
  end
end

local function ctrl_session_start()
  ctrl_session_active = true
  snapshot_ctrl_session_sources()
end

local function ctrl_session_end()
  ctrl_session_active = false
  reset_ctrl_session()
end

--------------------------------------------------
-- source resolution for paint
--------------------------------------------------
local function resolve_paint_source_item(track)
  if not validate_track(track) then return nil end
  local guid = get_track_guid(track)

  local frozen = ctrl_session_source_by_track[guid]
  if frozen and validate_item(frozen) then
    return frozen
  end

  local item = nil
  local sel_count = ctrl_session_selected_count_by_track[guid] or 0

  if sel_count == 1 then
    local candidate = ctrl_session_last_selected_by_track[guid]
    if validate_item(candidate) then
      item = candidate
    end
  elseif sel_count == 0 then
    local last_added = ctrl_session_last_added_by_track[guid]
    if validate_item(last_added) then
      item = last_added
    end
  end

  if not item then
    local mc = most_common_by_track[guid]
    if mc and validate_item(mc.item) then
      item = mc.item
    end
  end

  if validate_item(item) then
    ctrl_session_source_by_track[guid] = item
    return item
  end

  return nil
end

--------------------------------------------------
-- arrange operations
--------------------------------------------------
local function delete_item(item)
  if not validate_item(item) then return false end
  local track = r.GetMediaItemTrack(item)
  if not validate_track(track) then return false end

  local ok = r.DeleteTrackMediaItem(track, item)
  if ok then
    mark_track_dirty(track)
    r.UpdateArrange()
  end
  return ok
end

local function toggle_mute_item(item)
  if not validate_item(item) then return false end
  local mute = r.GetMediaItemInfo_Value(item, "B_MUTE")
  local new_mute = (mute > 0) and 0 or 1
  r.SetMediaItemInfo_Value(item, "B_MUTE", new_mute)
  r.UpdateItemInProject(item)
  r.UpdateArrange()
  return true
end

local function copy_item_via_chunk_to_track_at_snap(source_item, target_track, target_snap)
  if not validate_item(source_item) or not validate_track(target_track) then
    return nil
  end

  local ok, chunk = r.GetItemStateChunk(source_item, "", false)
  if not ok or not chunk or chunk == "" then
    return nil
  end

  local new_item = r.AddMediaItemToTrack(target_track)
  if not validate_item(new_item) then
    return nil
  end

  local set_ok = r.SetItemStateChunk(new_item, chunk, false)
  if not set_ok then
    return nil
  end

  local snapoff = r.GetMediaItemInfo_Value(new_item, "D_SNAPOFFSET")
  local new_pos = target_snap - snapoff
  r.SetMediaItemInfo_Value(new_item, "D_POSITION", new_pos)
  r.SetMediaItemSelected(new_item, false)

  r.UpdateItemInProject(new_item)
  r.UpdateArrange()

  return new_item
end

local function track_has_anchor(track_guid, snap_time)
  local inv = track_inventory[track_guid]
  if not inv or not inv.anchors then return false end
  return inv.anchors[time_key(snap_time)] == true
end

local function add_anchor(track_guid, snap_time)
  local inv = track_inventory[track_guid]
  if not inv then
    track_inventory[track_guid] = { anchors = {}, item_count = 0 }
    inv = track_inventory[track_guid]
  end
  inv.anchors = inv.anchors or {}
  inv.anchors[time_key(snap_time)] = true
end

--------------------------------------------------
-- envelope operations
--------------------------------------------------
local function delete_env_points_crossed(env, t1, t2)
  if not validate_env(env) or not t1 or not t2 then return false end
  if t1 == t2 then return false end

  local a = math.min(t1, t2)
  local b = math.max(t1, t2)

  local eps = math.max(1e-9, get_time_per_pixel() * 0.35)
  a = a - eps
  b = b + eps

  r.DeleteEnvelopePointRangeEx(env, -1, a, b)

  local ai_count = r.CountAutomationItems(env)
  for ai = 0, ai_count - 1 do
    local ai_pos = r.GetSetAutomationItemInfo(env, ai, "D_POSITION", 0, false)
    local ai_len = r.GetSetAutomationItemInfo(env, ai, "D_LENGTH", 0, false)
    local ai_end = ai_pos + ai_len

    if b >= ai_pos and a <= ai_end then
      r.DeleteEnvelopePointRangeEx(env, ai, a, b)
    end
  end

  r.Envelope_SortPointsEx(env, -1)
  for ai = 0, ai_count - 1 do
    r.Envelope_SortPointsEx(env, ai)
  end

  r.UpdateArrange()
  return true
end

local function toggle_crossed_automation_items_via_action(env, t1, t2)
  if ENV_AI_MUTE_ACTION_ID == 0 then
    return false
  end

  if not validate_env(env) or not t1 or not t2 then
    return false
  end

  if t1 == t2 then
    return false
  end

  local a = math.min(t1, t2)
  local b = math.max(t1, t2)
  local ai_count = r.CountAutomationItems(env)
  local had_hit = false
  local old_sel = {}

  for ai = 0, ai_count - 1 do
    old_sel[ai] = r.GetSetAutomationItemInfo(env, ai, "D_UISEL", 0, false) > 0
    r.GetSetAutomationItemInfo(env, ai, "D_UISEL", 0, true)
  end

  for ai = 0, ai_count - 1 do
    local ai_pos = r.GetSetAutomationItemInfo(env, ai, "D_POSITION", 0, false)
    local ai_len = r.GetSetAutomationItemInfo(env, ai, "D_LENGTH", 0, false)
    local ai_end = ai_pos + ai_len

    if b >= ai_pos and a <= ai_end then
      local key = tostring(env) .. "|" .. ai
      if not env_crossed_ai[key] then
        env_crossed_ai[key] = true
        r.GetSetAutomationItemInfo(env, ai, "D_UISEL", 1, true)
        had_hit = true
      end
    end
  end

  if had_hit then
    r.Main_OnCommand(ENV_AI_MUTE_ACTION_ID, 0)
  end

  for ai = 0, ai_count - 1 do
    r.GetSetAutomationItemInfo(env, ai, "D_UISEL", old_sel[ai] and 1 or 0, true)
  end

  return had_hit
end

--------------------------------------------------
-- arrange path processing
--------------------------------------------------
local function process_erase_or_mute_path(x1, y1, t1, x2, y2, t2)
  local dx = x2 - x1
  local dy = y2 - y1
  local dt = (t1 and t2) and (t2 - t1) or 0
  local dist = math.sqrt(dx * dx + dy * dy)
  local steps = math.max(1, math.ceil(dist / STEP_PX))

  local line_prev_item = prev_item
  local line_prev_has_item = prev_has_item

  for i = 1, steps do
    local u = i / steps
    local sx = round(x1 + dx * u)
    local sy = round(y1 + dy * u)
    local st = t1 and (t1 + dt * u) or nil

    local item = get_item_at_point(sx, sy)
    local has_item = item ~= nil

    if gesture_mode == "erase" then
      if (not line_prev_has_item) and has_item then
        local blocked = false
        if st then
          blocked = is_in_pre_item_safe_zone_for_item(item, st, PRE_ITEM_SAFE_PX)
        end

        if blocked then
          line_prev_item = nil
          line_prev_has_item = false
        else
          local key = tostring(item)
          if not touched_items[key] then
            local ok = delete_item(item)
            if ok then
              touched_items[key] = true
              line_prev_item = nil
              line_prev_has_item = false
            else
              line_prev_item = item
              line_prev_has_item = has_item
            end
          else
            line_prev_item = item
            line_prev_has_item = has_item
          end
        end
      else
        line_prev_item = item
        line_prev_has_item = has_item
      end

    elseif gesture_mode == "mute" then
      if has_item then
        local entered_new_item = (line_prev_item ~= item)
        if entered_new_item then
          local blocked = false
          if st then
            blocked = is_in_pre_item_safe_zone_for_item(item, st, PRE_ITEM_SAFE_PX)
          end

          if blocked then
            line_prev_item = nil
            line_prev_has_item = false
          else
            local key = tostring(item)
            if not touched_items[key] then
              local ok = toggle_mute_item(item)
              if ok then
                touched_items[key] = true
              end
            end
            line_prev_item = item
            line_prev_has_item = has_item
          end
        else
          line_prev_item = item
          line_prev_has_item = has_item
        end
      else
        line_prev_item = item
        line_prev_has_item = has_item
      end
    end
  end

  prev_item = line_prev_item
  prev_has_item = line_prev_has_item
end

local function paint_at_point(x, y, t)
  if not t then return end

  local item_under_mouse = get_item_at_point(x, y)
  if item_under_mouse then return end

  local track = get_track_at_point(x, y)
  if not validate_track(track) then return end

  local track_guid = get_track_guid(track)

  local tol_time = get_time_per_pixel() * EDGE_TOL_PX
  if is_near_item_edge(track, t, tol_time) then return end

  local source_item = resolve_paint_source_item(track)
  if not validate_item(source_item) then return end

  local source_guid = get_item_guid(source_item)
  local target_snap = quantize_to_grid(t)
  local cell_key = track_guid .. "|" .. source_guid .. "|" .. time_key(target_snap)

  if ctrl_session_painted_cells[cell_key] then return end
  ctrl_session_painted_cells[cell_key] = true

  if track_has_anchor(track_guid, target_snap) then return end

  local new_item = copy_item_via_chunk_to_track_at_snap(source_item, track, target_snap)
  if validate_item(new_item) then
    add_anchor(track_guid, target_snap)
    mark_track_dirty(track)
    ctrl_session_last_added_by_track[track_guid] = new_item
  end
end

local function process_paint_path(x1, y1, t1, x2, y2, t2)
  local dx = x2 - x1
  local dy = y2 - y1
  local dt = t2 - t1
  local dist = math.sqrt(dx * dx + dy * dy)
  local steps = math.max(1, math.ceil(dist / STEP_PX))

  for i = 1, steps do
    local u = i / steps
    local sx = round(x1 + dx * u)
    local sy = round(y1 + dy * u)
    local st = t1 + dt * u
    paint_at_point(sx, sy, st)
  end
end

--------------------------------------------------
-- maintenance
--------------------------------------------------
local function maintenance()
  local now = r.time_precise()
  if now - last_maintenance_time < MAINTENANCE_INTERVAL then return end
  last_maintenance_time = now

  local proj, fn = get_current_project()
  if proj ~= current_project or fn ~= current_project_name then
    current_project = proj
    current_project_name = fn
    full_rescan_project()

    gesture_active = false
    gesture_mode = nil
    undo_open = false
    prev_x, prev_y = nil, nil
    prev_time = nil
    prev_item = nil
    prev_has_item = false
    armed = false
    reset_gesture_touched()
    reset_env_gesture()

    if ctrl_session_active then
      ctrl_session_end()
    else
      reset_ctrl_session()
    end
  end

  update_selection_cache()

  local track_count = r.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = r.GetTrack(0, i)
    local guid = get_track_guid(track)
    local item_count = r.CountTrackMediaItems(track)

    if not track_inventory[guid] or track_inventory[guid].item_count ~= item_count or dirty_tracks[guid] then
      scan_track(track)
    end
  end
end

--------------------------------------------------
-- main
--------------------------------------------------
local function main()
  maintenance()

  local s = get_mouse_state()
  local alt_now = (s & MASK_ALT) == MASK_ALT
  update_alt_snap_override(alt_now)

  local x, y = r.GetMousePosition()
  local mouse_time = get_mouse_time()

  --------------------------------------------------
  -- envelope lane branch
  --------------------------------------------------
  local is_env_lane, env_under_mouse = get_env_context()
  local env_combo_delete = env_delete_combo_held(s)
  local env_combo_ai_mute = env_ai_mute_combo_held(s)
  local env_combo_any = env_combo_delete or env_combo_ai_mute

  if env_gesture_active or is_env_lane then
    if env_combo_any and not env_gesture_active then
      env_gesture_active = true
      env_gesture_env = validate_env(env_under_mouse) and env_under_mouse or nil
      env_gesture_mode = env_combo_ai_mute and "env_toggle_ai_mute" or "env_delete_points"
      env_prev_time = mouse_time
      env_crossed_ai = {}

      if validate_env(env_gesture_env) and mouse_time then
        r.Undo_BeginBlock()
        env_undo_open = true
      else
        env_undo_open = false
      end

    elseif env_combo_any and env_gesture_active then
      if validate_env(env_gesture_env) and env_prev_time and mouse_time then
        if env_gesture_mode == "env_delete_points" then
          delete_env_points_crossed(env_gesture_env, env_prev_time, mouse_time)

        elseif env_gesture_mode == "env_toggle_ai_mute" then
          toggle_crossed_automation_items_via_action(env_gesture_env, env_prev_time, mouse_time)
        end
      end

      env_prev_time = mouse_time

    elseif env_gesture_active and not env_combo_any then
      if env_undo_open then
        if env_gesture_mode == "env_delete_points" then
          r.Undo_EndBlock("Envelope lane: delete crossed points", -1)
        elseif env_gesture_mode == "env_toggle_ai_mute" then
          r.Undo_EndBlock("Envelope lane: toggle crossed automation items", -1)
        end
      end

      reset_env_gesture()
    end

    r.defer(main)
    return
  end

  --------------------------------------------------
  -- arrange / track branch
  --------------------------------------------------
  local combo_mute = mute_combo_held(s)
  local combo_erase = erase_combo_held(s)
  local combo_paint = paint_combo_held(s)
  local combo_any = combo_mute or combo_erase or combo_paint
  local ctrl_session_now = ctrl_only_held(s)

  if ctrl_session_now and not ctrl_session_active then
    ctrl_session_start()
  elseif (not ctrl_session_now) and ctrl_session_active then
    ctrl_session_end()
  end

  local wanted_mode = nil
  if combo_mute then
    wanted_mode = "mute"
  elseif combo_erase then
    wanted_mode = "erase"
  elseif combo_paint then
    wanted_mode = "paint"
  end

  local item = get_item_at_point(x, y)
  local has_item = item ~= nil

  if combo_any and (not gesture_active or gesture_mode ~= wanted_mode) then
    if undo_open then
      if gesture_mode == "paint" then
        r.Undo_EndBlock("Paint items on grid", -1)
      elseif gesture_mode == "erase" then
        r.Undo_EndBlock("Erase items under mouse", -1)
      elseif gesture_mode == "mute" then
        r.Undo_EndBlock("Toggle mute items under mouse", -1)
      end
      undo_open = false
    end

    gesture_active = true
    gesture_mode = wanted_mode
    prev_x, prev_y = x, y
    prev_time = mouse_time
    prev_item = item
    prev_has_item = has_item
    reset_gesture_touched()

    if gesture_mode == "paint" then
      armed = ctrl_session_active and paint_start_allowed(x, y, mouse_time, has_item)
    elseif gesture_mode == "erase" then
      armed = (not has_item)
    elseif gesture_mode == "mute" then
      armed = true
    end

    if armed then
      r.Undo_BeginBlock()
      undo_open = true

      if gesture_mode == "paint" and mouse_time then
        paint_at_point(x, y, mouse_time)
      end
    else
      undo_open = false
    end
  end

  if combo_any and gesture_active then
    if gesture_mode == "paint" then
      if armed and prev_x and prev_y and prev_time and mouse_time then
        process_paint_path(prev_x, prev_y, prev_time, x, y, mouse_time)
      end

    elseif gesture_mode == "erase" or gesture_mode == "mute" then
      if armed and prev_x and prev_y then
        process_erase_or_mute_path(prev_x, prev_y, prev_time, x, y, mouse_time)
      else
        prev_item = item
        prev_has_item = has_item
      end
    end

    prev_x, prev_y = x, y
    prev_time = mouse_time
  end

  if (not combo_any) and gesture_active then
    if undo_open then
      if gesture_mode == "paint" then
        r.Undo_EndBlock("Paint items on grid", -1)
      elseif gesture_mode == "erase" then
        r.Undo_EndBlock("Erase items under mouse", -1)
      elseif gesture_mode == "mute" then
        r.Undo_EndBlock("Toggle mute items under mouse", -1)
      end
      undo_open = false
    end

    gesture_active = false
    armed = false
    prev_x, prev_y = nil, nil
    prev_time = nil
    prev_item = nil
    prev_has_item = false
    reset_gesture_touched()
    gesture_mode = nil
  end

  r.defer(main)
end

--------------------------------------------------
-- init / exit
--------------------------------------------------
r.atexit(restore_snap_on_exit)

current_project, current_project_name = get_current_project()
full_rescan_project()
update_selection_cache()
last_maintenance_time = r.time_precise()

main()
