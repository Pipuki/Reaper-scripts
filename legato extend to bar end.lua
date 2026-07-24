local editor = reaper.MIDIEditor_GetActive()
if not editor then return end

local take = reaper.MIDIEditor_GetTake(editor)
if not take then return end


local CHORD_THRESHOLD = 0.05 -- секунди


local function get_bar_end_ppq(ppq)

    local time = reaper.MIDI_GetProjTimeFromPPQPos(take, ppq)

    local _, _, _, fullbeats = reaper.TimeMap2_timeToBeats(0, time)

    local num, denom = reaper.TimeMap_GetTimeSigAtTime(0, time)

    local measure_qn = num * (4/denom)

    local measure_start_qn = math.floor(fullbeats / measure_qn) * measure_qn

    local next_measure_qn = measure_start_qn + measure_qn

    local next_time = reaper.TimeMap2_beatsToTime(0, next_measure_qn)

    return reaper.MIDI_GetPPQPosFromProjTime(take, next_time)

end


reaper.Undo_BeginBlock()
reaper.MIDI_DisableSort(take)


local notes = {}
local _, noteCount = reaper.MIDI_CountEvts(take)

for i = 0, noteCount-1 do

    local retval, sel, muted, startppq, endppq, chan, pitch, vel =
        reaper.MIDI_GetNote(take, i)

    if sel then

        table.insert(notes,{
            index = i,
            start = startppq,
            start_time = reaper.MIDI_GetProjTimeFromPPQPos(take,startppq)
        })

    end
end


if #notes == 0 then return end


table.sort(notes,function(a,b)
    return a.start < b.start
end)


-- групування акордів
local groups = {}
local current = {notes={notes[1]}, start=notes[1].start, time=notes[1].start_time}

for i=2,#notes do

    if notes[i].start_time - current.time <= CHORD_THRESHOLD then
        table.insert(current.notes, notes[i])
    else
        table.insert(groups,current)
        current = {notes={notes[i]}, start=notes[i].start, time=notes[i].start_time}
    end

end

table.insert(groups,current)


-- legato між групами
for i=1,#groups-1 do

    local nextStart = groups[i+1].start

    for _,n in ipairs(groups[i].notes) do

        reaper.MIDI_SetNote(
            take,
            n.index,
            nil,nil,
            nil,
            nextStart,
            nil,nil,nil,
            true
        )

    end
end


-- остання група → кінець такту
local lastGroup = groups[#groups]

local barEnd = get_bar_end_ppq(lastGroup.start)

for _,n in ipairs(lastGroup.notes) do

    reaper.MIDI_SetNote(
        take,
        n.index,
        nil,nil,
        nil,
        barEnd,
        nil,nil,nil,
        true
    )

end


reaper.MIDI_Sort(take)

reaper.Undo_EndBlock("Legato extend to bar end (chord aware)", -1)
reaper.UpdateArrange()
