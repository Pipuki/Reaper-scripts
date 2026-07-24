-- Remove all track envelopes on selected tracks (no confirmation)

reaper.Undo_BeginBlock()

local function RemoveTrackEnvelopes(track)

    local ok, chunk = reaper.GetTrackStateChunk(track, "", false)
    if not ok then return end

    -- видаляємо всі типи envelopes
    chunk = chunk:gsub("<VOLENV.-\n>", "")
    chunk = chunk:gsub("<PANENV.-\n>", "")
    chunk = chunk:gsub("<WIDTHENV.-\n>", "")
    chunk = chunk:gsub("<MUTEENV.-\n>", "")
    chunk = chunk:gsub("<AUXENV.-\n>", "")
    chunk = chunk:gsub("<PARMENV.-\n>", "")

    reaper.SetTrackStateChunk(track, chunk, false)
end

local count = reaper.CountSelectedTracks(0)

for i = 0, count-1 do
    local track = reaper.GetSelectedTrack(0, i)
    RemoveTrackEnvelopes(track)
end

reaper.TrackList_AdjustWindows(false)
reaper.UpdateArrange()

reaper.Undo_EndBlock("Remove all track envelopes (no confirmation)", -1)
