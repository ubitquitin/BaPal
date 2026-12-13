
local M = {}
local constants = require("constants")

function M.vp(id)
    local ok, value = pcall(function()
        local config = var.VarPlayer.FromID(id)
        return config and config.value or nil
    end)
    return ok and value or nil
end

function M.vc(id)
    local ok, value = pcall(function()
        local config = var.VarClient.FromID(id)
        return config and config.value or nil
    end)
    return ok and value or nil
end

function M.formatTime(ticks)
    if ticks == nil then
        return "--:--"
    end

    local totalSeconds = ticks * constants.SECONDS_PER_GAME_TICK
    local minutes = math.floor(totalSeconds / 60)
    local seconds = totalSeconds % 60

    return string.format("%d:%04.1f", minutes, seconds)
end

function M.getMode()
    local mode = M.vp(constants.VAR.MODE)

    if mode == 0 then
        return "normal"
    elseif mode == 1 then
        return "hard"
    end

    return nil
end

function M.getWave()
    local mode = M.getMode()

    if mode == "normal" then
        return M.vp(constants.VAR.NM_WAVE)
    elseif mode == "hard" then
        return M.vp(constants.VAR.HM_WAVE)
    end

    return nil
end

return M
