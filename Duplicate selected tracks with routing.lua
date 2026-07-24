--[[
  Duplicate selected tracks with receives, sends and automation
  Author: ChatGPT

  Що робить:
  - дублює виділені треки стандартною командою REAPER;
  - залишає items / FX / track envelopes / automation;
  - перебудовує sends/receives, які торкаються виділених треків;
  - внутрішні sends між виділеними треками переводить на дублікати;
  - дублікати залишає виділеними.

  Важливо:
  - Track automation копіюється штатним Duplicate tracks.
  - Send automation скрипт намагається перенести через envelope chunks,
    якщо REAPER повертає envelope pointer для send-envelope.
--]]

local PROJECT = 0
local CMD_DUPLICATE_TRACKS = 40062 -- Track: Duplicate tracks

------------------------------------------------------------
-- params
------------------------------------------------------------

local SEND_PARAMS = {
  "B_MUTE",
  "B_PHASE",
  "B_MONO",
  "D_VOL",
  "D_PAN",
  "D_PANLAW",
  "I_SENDMODE",
  "I_AUTOMODE",
  "I_SRCCHAN",
  "I_DSTCHAN",
  "I_MIDIFLAGS",
}

-- Send envelope chunk names:
-- AUXVOLENV / AUXPANENV / AUXMUTEENV
local SEND_ENV_NAMES = {
  "<AUXVOLENV",
  "<AUXPANENV",
  "<AUXMUTEENV",
}

------------------------------------------------------------
-- helpers
------------------------------------------------------------

local function msg(text)
  reaper.ShowMessageBox(tostring(text), "Duplicate tracks with routing", 0)
end

local function is_valid_track(tr)
  return tr and reaper.ValidatePtr2(PROJECT, tr, "MediaTrack*")
end

local function is_valid_env(env)
  return env and env ~= 0 and reaper.ValidatePtr2(PROJECT, env, "TrackEnvelope*")
end

local function guid(tr)
  if not is_valid_track(tr) then return nil end
  return reaper.GetTrackGUID(tr)
end

local function track_index(tr)
  return reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER")
end

local function get_selected_tracks_sorted()
  local tracks = {}

  local count = reaper.CountSelectedTracks(PROJECT)
  for i = 0, count - 1 do
    local tr = reaper.GetSelectedTrack(PROJECT, i)
    if is_valid_track(tr) then
      tracks[#tracks + 1] = tr
    end
  end

  table.sort(tracks, function(a, b)
    return track_index(a) < track_index(b)
  end)

  return tracks
end

local function get_all_track_guids()
  local t = {}
  local count = reaper.CountTracks(PROJECT)

  for i = 0, count - 1 do
    local tr = reaper.GetTrack(PROJECT, i)
    t[guid(tr)] = true
  end

  return t
end

local function get_new_tracks_after_duplicate(before_guid_set)
  local new_tracks = {}
  local count = reaper.CountTracks(PROJECT)

  for i = 0, count - 1 do
    local tr = reaper.GetTrack(PROJECT, i)
    local g = guid(tr)

    if g and not before_guid_set[g] then
      new_tracks[#new_tracks + 1] = tr
    end
  end

  table.sort(new_tracks, function(a, b)
    return track_index(a) < track_index(b)
  end)

  return new_tracks
end

local function make_track_guid_set(tracks)
  local set = {}
  for _, tr in ipairs(tracks) do
    local g = guid(tr)
    if g then set[g] = true end
  end
  return set
end

local function capture_send_params(src_track, category, send_index)
  local params = {}

  for _, parm in ipairs(SEND_PARAMS) do
    params[parm] = reaper.GetTrackSendInfo_Value(src_track, category, send_index, parm)
  end

  return params
end

local function apply_send_params(src_track, category, send_index, params)
  if not params then return end

  for _, parm in ipairs(SEND_PARAMS) do
    local val = params[parm]
    if val ~= nil then
      reaper.SetTrackSendInfo_Value(src_track, category, send_index, parm, val)
    end
  end
end

local function replace_env_guid(chunk)
  if not chunk or chunk == "" then return chunk end

  local new_guid = reaper.genGuid("")
  if new_guid and new_guid ~= "" then
    chunk = chunk:gsub("EGUID%s+%b{}", "EGUID " .. new_guid, 1)
  end

  return chunk
end

local function capture_send_env_chunks(src_track, category, send_index)
  local chunks = {}

  for _, env_name in ipairs(SEND_ENV_NAMES) do
    local env = reaper.GetTrackSendInfo_Value(
      src_track,
      category,
      send_index,
      "P_ENV:" .. env_name
    )

    if is_valid_env(env) then
      local ok, chunk = reaper.GetEnvelopeStateChunk(env, "", false)
      if ok and chunk and chunk ~= "" then
        chunks[env_name] = chunk
      end
    end
  end

  return chunks
end

local function apply_send_env_chunks(src_track, category, send_index, chunks)
  if not chunks then return end

  for env_name, chunk in pairs(chunks) do
    local env = reaper.GetTrackSendInfo_Value(
      src_track,
      category,
      send_index,
      "P_ENV:" .. env_name
    )

    if is_valid_env(env) then
      local new_chunk = replace_env_guid(chunk)
      reaper.SetEnvelopeStateChunk(env, new_chunk, false)
    end
  end
end

------------------------------------------------------------
-- capture original routing
------------------------------------------------------------

local function capture_routes_touching_selected(selected_guid_set)
  local routes = {}
  local track_count = reaper.CountTracks(PROJECT)

  for i = 0, track_count - 1 do
    local src = reaper.GetTrack(PROJECT, i)
    local src_guid = guid(src)

    local send_count = reaper.GetTrackNumSends(src, 0)

    for s = 0, send_count - 1 do
      local dest = reaper.GetTrackSendInfo_Value(src, 0, s, "P_DESTTRACK")
      local dest_guid = guid(dest)

      local src_is_selected = selected_guid_set[src_guid] == true
      local dest_is_selected = dest_guid and selected_guid_set[dest_guid] == true

      if src_is_selected or dest_is_selected then
        routes[#routes + 1] = {
          src = src,
          dest = dest,
          src_guid = src_guid,
          dest_guid = dest_guid,
          params = capture_send_params(src, 0, s),
          env_chunks = capture_send_env_chunks(src, 0, s),
        }
      end
    end
  end

  return routes
end

local function capture_hw_outputs_for_selected(selected_tracks)
  local outputs = {}

  for _, src in ipairs(selected_tracks) do
    local src_guid = guid(src)
    local hw_count = reaper.GetTrackNumSends(src, 1)

    for h = 0, hw_count - 1 do
      outputs[#outputs + 1] = {
        src = src,
        src_guid = src_guid,
        params = capture_send_params(src, 1, h),
      }
    end
  end

  return outputs
end

------------------------------------------------------------
-- build desired routing for duplicated tracks
------------------------------------------------------------

local function build_original_to_duplicate_map(original_tracks, duplicate_tracks)
  local map = {}

  for i = 1, #original_tracks do
    local src_guid = guid(original_tracks[i])
    map[src_guid] = duplicate_tracks[i]
  end

  return map
end

local function map_route_to_duplicates(route, original_to_duplicate)
  local new_src = original_to_duplicate[route.src_guid] or route.src
  local new_dest = original_to_duplicate[route.dest_guid] or route.dest

  if not is_valid_track(new_src) or not is_valid_track(new_dest) then
    return nil
  end

  return {
    src = new_src,
    dest = new_dest,
    src_guid = guid(new_src),
    dest_guid = guid(new_dest),
    params = route.params,
    env_chunks = route.env_chunks,
    matched = false,
  }
end

local function build_desired_routes(original_routes, original_to_duplicate)
  local desired = {}

  for _, route in ipairs(original_routes) do
    local mapped = map_route_to_duplicates(route, original_to_duplicate)
    if mapped then
      desired[#desired + 1] = mapped
    end
  end

  return desired
end

local function build_desired_hw_outputs(original_hw, original_to_duplicate)
  local desired = {}

  for _, hw in ipairs(original_hw) do
    local new_src = original_to_duplicate[hw.src_guid]

    if is_valid_track(new_src) then
      desired[#desired + 1] = {
        src = new_src,
        src_guid = guid(new_src),
        params = hw.params,
        matched = false,
      }
    end
  end

  return desired
end

------------------------------------------------------------
-- current routing around duplicates
------------------------------------------------------------

local function collect_current_routes_touching_duplicates(duplicate_guid_set)
  local current = {}
  local track_count = reaper.CountTracks(PROJECT)

  for i = 0, track_count - 1 do
    local src = reaper.GetTrack(PROJECT, i)
    local src_guid = guid(src)

    local send_count = reaper.GetTrackNumSends(src, 0)

    for s = 0, send_count - 1 do
      local dest = reaper.GetTrackSendInfo_Value(src, 0, s, "P_DESTTRACK")
      local dest_guid = guid(dest)

      local touches_duplicate =
        duplicate_guid_set[src_guid] == true or
        (dest_guid and duplicate_guid_set[dest_guid] == true)

      if touches_duplicate then
        current[#current + 1] = {
          src = src,
          dest = dest,
          src_guid = src_guid,
          dest_guid = dest_guid,
          index = s,
          matched = false,
        }
      end
    end
  end

  return current
end

local function collect_current_hw_outputs_on_duplicates(duplicate_tracks)
  local current = {}

  for _, src in ipairs(duplicate_tracks) do
    local src_guid = guid(src)
    local hw_count = reaper.GetTrackNumSends(src, 1)

    for h = 0, hw_count - 1 do
      current[#current + 1] = {
        src = src,
        src_guid = src_guid,
        index = h,
        matched = false,
      }
    end
  end

  return current
end

------------------------------------------------------------
-- match, remove extras, create missing
------------------------------------------------------------

local function remove_unmatched_sends(current_routes)
  local by_src = {}

  for _, route in ipairs(current_routes) do
    if not route.matched then
      local g = route.src_guid
      by_src[g] = by_src[g] or {
        src = route.src,
        indexes = {},
      }

      table.insert(by_src[g].indexes, route.index)
    end
  end

  for _, pack in pairs(by_src) do
    table.sort(pack.indexes, function(a, b) return a > b end)

    for _, idx in ipairs(pack.indexes) do
      reaper.RemoveTrackSend(pack.src, 0, idx)
    end
  end
end

local function remove_unmatched_hw_outputs(current_hw)
  local by_src = {}

  for _, hw in ipairs(current_hw) do
    if not hw.matched then
      local g = hw.src_guid
      by_src[g] = by_src[g] or {
        src = hw.src,
        indexes = {},
      }

      table.insert(by_src[g].indexes, hw.index)
    end
  end

  for _, pack in pairs(by_src) do
    table.sort(pack.indexes, function(a, b) return a > b end)

    for _, idx in ipairs(pack.indexes) do
      reaper.RemoveTrackSend(pack.src, 1, idx)
    end
  end
end

local function repair_sends(desired_routes, duplicate_guid_set)
  local current_routes = collect_current_routes_touching_duplicates(duplicate_guid_set)

  -- Match existing routes first.
  -- This preserves routing that native Duplicate tracks already created.
  for _, cur in ipairs(current_routes) do
    for _, des in ipairs(desired_routes) do
      if not des.matched
        and cur.src_guid == des.src_guid
        and cur.dest_guid == des.dest_guid
      then
        cur.matched = true
        des.matched = true
        des.existing_src = cur.src
        des.existing_index = cur.index

        apply_send_params(cur.src, 0, cur.index, des.params)
        apply_send_env_chunks(cur.src, 0, cur.index, des.env_chunks)

        break
      end
    end
  end

  -- Remove wrong/excess routing created by native duplication.
  remove_unmatched_sends(current_routes)

  -- Create missing desired routes.
  for _, des in ipairs(desired_routes) do
    if not des.matched then
      local new_index = reaper.CreateTrackSend(des.src, des.dest)

      if new_index and new_index >= 0 then
        apply_send_params(des.src, 0, new_index, des.params)
        apply_send_env_chunks(des.src, 0, new_index, des.env_chunks)
      end
    end
  end
end

local function repair_hw_outputs(desired_hw, duplicate_tracks)
  local current_hw = collect_current_hw_outputs_on_duplicates(duplicate_tracks)

  -- Match by source and order.
  for _, cur in ipairs(current_hw) do
    for _, des in ipairs(desired_hw) do
      if not des.matched and cur.src_guid == des.src_guid then
        cur.matched = true
        des.matched = true

        apply_send_params(cur.src, 1, cur.index, des.params)

        break
      end
    end
  end

  remove_unmatched_hw_outputs(current_hw)

  for _, des in ipairs(desired_hw) do
    if not des.matched then
      local new_index = reaper.CreateTrackSend(des.src, nil)

      if new_index and new_index >= 0 then
        apply_send_params(des.src, 1, new_index, des.params)
      end
    end
  end
end

local function select_only_tracks(tracks)
  local count = reaper.CountTracks(PROJECT)

  for i = 0, count - 1 do
    reaper.SetTrackSelected(reaper.GetTrack(PROJECT, i), false)
  end

  for _, tr in ipairs(tracks) do
    if is_valid_track(tr) then
      reaper.SetTrackSelected(tr, true)
    end
  end
end

------------------------------------------------------------
-- main
------------------------------------------------------------

local function main()
  local original_tracks = get_selected_tracks_sorted()

  if #original_tracks == 0 then
    msg("Немає виділених треків.")
    return
  end

  local selected_guid_set = make_track_guid_set(original_tracks)

  local original_routes = capture_routes_touching_selected(selected_guid_set)
  local original_hw = capture_hw_outputs_for_selected(original_tracks)

  local before_guid_set = get_all_track_guids()
  local before_count = reaper.CountTracks(PROJECT)

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  -- Native duplicate keeps items / FX / envelopes / automation / track settings.
  reaper.Main_OnCommand(CMD_DUPLICATE_TRACKS, 0)

  local after_count = reaper.CountTracks(PROJECT)
  local duplicate_tracks = get_new_tracks_after_duplicate(before_guid_set)

  if after_count - before_count ~= #original_tracks or #duplicate_tracks ~= #original_tracks then
    reaper.PreventUIRefresh(-1)
    reaper.Undo_EndBlock("Duplicate selected tracks with routing - failed", -1)
    msg(
      "Не вдалося надійно визначити дублікати.\n\n" ..
      "Було виділено треків: " .. tostring(#original_tracks) .. "\n" ..
      "Нових треків знайдено: " .. tostring(#duplicate_tracks)
    )
    return
  end

  local original_to_duplicate = build_original_to_duplicate_map(original_tracks, duplicate_tracks)
  local duplicate_guid_set = make_track_guid_set(duplicate_tracks)

  local desired_routes = build_desired_routes(original_routes, original_to_duplicate)
  local desired_hw = build_desired_hw_outputs(original_hw, original_to_duplicate)

  repair_sends(desired_routes, duplicate_guid_set)
  repair_hw_outputs(desired_hw, duplicate_tracks)

  select_only_tracks(duplicate_tracks)

  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()

  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Duplicate selected tracks with receives, sends and automation", -1)
end

main()
