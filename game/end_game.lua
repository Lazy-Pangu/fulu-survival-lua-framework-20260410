local jass = require "jass.common"
local code = require "jass.code"

local M = {}

local STATE = {
    started = false,
    result = nil,
    timer = nil,
}

local function each_user_player(fn)
    for i = 0, 11 do
        local p = jass.Player(i)
        if jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING
            and jass.GetPlayerController(p) == jass.MAP_CONTROL_USER then
            fn(p)
        end
    end
end

local function execute_jass_func(name)
    local ok = false
    if jass.ExecuteFunc then
        ok = pcall(jass.ExecuteFunc, tostring(name))
        if ok then
            return true
        end
    end
    local fn = code[tostring(name)]
    if type(fn) == "function" then
        local ok2 = pcall(fn)
        return ok2
    end
    return false
end

function M.Init()
    code.KKWE_GameVictory = function()
        each_user_player(function(p)
            code.CustomVictoryBJ(p, true, true)
        end)
    end
    code.KKWE_GameDefeat = function()
        each_user_player(function(p)
            code.CustomDefeatBJ(p, "任务失败") -- 任务失败，自动结束游戏
            -- code.CustomVictoryBJ(p, true, true) -- 任务失败，自动结束游戏
        end)
    end
end

function M.Start(is_victory)
    if STATE.started then
        return
    end
    STATE.started = true
    STATE.result = is_victory and "victory" or "defeat"
    local remain = 10
    local function broadcast(sec)
        local msg
        if STATE.result == "victory" then
            msg = string.format("|cff00ff00[系统]|r %d秒后自动结束游戏。", sec)
        else
            msg = string.format("|cffff0000[系统]|r %d秒后自动结束游戏。", sec)
        end
        each_user_player(function(p)
            jass.DisplayTimedTextToPlayer(p, 0, 0, 1.2, msg)
        end)
    end
    broadcast(remain)
    STATE.timer = jass.CreateTimer()
    jass.TimerStart(STATE.timer, 1.0, true, function()
        remain = remain - 1
        if remain > 0 then
            broadcast(remain)
            return
        end
        jass.DestroyTimer(STATE.timer)
        STATE.timer = nil
        if STATE.result == "victory" then
            execute_jass_func("KKWE_GameVictory")
        else
            execute_jass_func("KKWE_GameDefeat")
        end
    end)
end

return M
