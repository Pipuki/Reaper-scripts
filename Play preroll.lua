local pre_roll_ms = 10
local epsilon = 0.0005

local function RestoreRepeatWhenStopped()
    if reaper.GetPlayState() == 0 then
        reaper.GetSetRepeat(1)
    else
        reaper.defer(RestoreRepeatWhenStopped)
    end
end

local function Main()

    local play_state = reaper.GetPlayState()

    if play_state == 0 then
        reaper.Main_OnCommand(reaper.NamedCommandLookup("_SWS_STOPPREVIEW"),0)
    end

    local current_pos = reaper.GetCursorPosition()

    local loop_start, loop_end = reaper.GetSet_LoopTimeRange(false,false,0,0,false)

    local pre_roll_sec = pre_roll_ms / 1000
    local has_loop = loop_end > loop_start + epsilon

    local in_loop_end_zone =
        has_loop and
        current_pos >= (loop_end - pre_roll_sec - epsilon) and
        current_pos <= (loop_end + epsilon)

    local repeat_state = reaper.GetSetRepeat(-1)
    local restore_repeat = false
    local start_pos

    if in_loop_end_zone then
        start_pos = current_pos + 0.000001
        if repeat_state == 1 then
            reaper.GetSetRepeat(0)
            restore_repeat = true
        end
    else
        start_pos = current_pos - pre_roll_sec
        if start_pos < 0 then start_pos = 0 end
    end

    reaper.PreventUIRefresh(1)

    reaper.SetEditCurPos(start_pos,false,false)
    reaper.Main_OnCommand(1007,0)
    reaper.SetEditCurPos(current_pos,false,false)

    reaper.PreventUIRefresh(-1)
    reaper.UpdateArrange()

    if restore_repeat then
        reaper.defer(RestoreRepeatWhenStopped)
    end

end

Main()