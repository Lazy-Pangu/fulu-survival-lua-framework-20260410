local CJ = require "jass.common"

local japi = nil
pcall(function()
    japi = require "jass.japi"
end)

local M = {}

M.KEYS = {
    game_start = "game_start",
    play_1m = "play_1m",
    play_10m = "play_10m",
    play_20m = "play_20m",
    evac_win = "evac_win",
    evac_fail = "evac_fail",
    death_fail = "death_fail",
    player_drop = "player_d",
    multi_async = "m_async",
    lua_error = "lua_error",
    hero_melee = "hero_melee",
    hero_range = "hero_range",
    diff_easy = "diff_easy",
    diff_mid = "diff_mid",
    diff_hard = "diff_hard",
    draw_success = "draw_succe",
    draw_fail = "draw_fail",
    synth_success = "synth_s",
    stone_grant = "stone_grant",
    gift_open = "gift_open",
}

local STATE = {
    inited = false,
    once_match = {},
    once_player = {},
    multiplayer = false,
}

local function pid(player)
    return (CJ.GetPlayerId(player) or 0) + 1
end

local function player_once(player)
    local id = pid(player)
    local rec = STATE.once_player[id]
    if not rec then
        rec = {}
        STATE.once_player[id] = rec
    end
    return rec
end

local function is_user_playing(player)
    return player
        and CJ.GetPlayerController(player) == CJ.MAP_CONTROL_USER
        and CJ.GetPlayerSlotState(player) == CJ.PLAYER_SLOT_STATE_PLAYING
end

local function get_report_player()
    local p0 = CJ.Player(0)
    if is_user_playing(p0) then
        return p0
    end
    for i = 0, 15 do
        local p = CJ.Player(i)
        if is_user_playing(p) then
            return p
        end
    end
    return nil
end

local function get_active_players()
    local list = {}
    for i = 0, 15 do
        local p = CJ.Player(i)
        if is_user_playing(p) then
            list[#list + 1] = p
        end
    end
    return list
end

local function stat_send(player, key, value)
    if not (player and japi) then
        return false
    end
    local v = math.max(1, math.floor(tonumber(value) or 1))
    if japi.RequestExtraBooleanData then
        local ok = pcall(japi.RequestExtraBooleanData, 34, player, tostring(key), "", tostring(v), false, false, false)
        return ok
    end
    if japi.DzAPI_Map_Statistics then
        local ok = pcall(japi.DzAPI_Map_Statistics, player, tostring(key), "", v)
        return ok
    end
    return false
end

function M.Report(player, key, value)
    if not (player and key and is_user_playing(player)) then
        return false
    end
    return stat_send(player, key, value)
end

function M.ReportAll(key, value)
    local players = get_active_players()
    for i = 1, #players do
        M.Report(players[i], key, value)
    end
end

function M.ReportOncePlayer(player, key, value)
    if not (player and key and is_user_playing(player)) then
        return false
    end
    local rec = player_once(player)
    if rec[key] then
        return false
    end
    rec[key] = true
    return M.Report(player, key, value)
end

function M.ReportOnceMatch(key, value)
    if not key or STATE.once_match[key] then
        return false
    end
    local player = get_report_player()
    if not player then
        return false
    end
    STATE.once_match[key] = true
    return stat_send(player, key, value)
end

function M.ReportDifficulty(level)
    local n = math.max(1, math.floor(tonumber(level) or 1))
    if n <= 2 then
        return M.ReportOnceMatch(M.KEYS.diff_easy, 1)
    end
    if n <= 4 then
        return M.ReportOnceMatch(M.KEYS.diff_mid, 1)
    end
    return M.ReportOnceMatch(M.KEYS.diff_hard, 1)
end

function M.ReportHeroPick(player, is_melee)
    if is_melee then
        return M.ReportOncePlayer(player, M.KEYS.hero_melee, 1)
    end
    return M.ReportOncePlayer(player, M.KEYS.hero_range, 1)
end

function M.ReportEvacuation(player, is_success)
    if is_success then
        return M.ReportOncePlayer(player, M.KEYS.evac_win, 1)
    end
    return M.ReportOncePlayer(player, M.KEYS.evac_fail, 1)
end

function M.ReportDeathFail(player)
    return M.ReportOncePlayer(player, M.KEYS.death_fail, 1)
end

function M.ReportDrawSuccess(player)
    return M.Report(player, M.KEYS.draw_success, 1)
end

function M.ReportDrawFail(player)
    return M.Report(player, M.KEYS.draw_fail, 1)
end

function M.ReportSynthesis(player)
    return M.Report(player, M.KEYS.synth_success, 1)
end

function M.ReportStoneGrant(player)
    return M.Report(player, M.KEYS.stone_grant, 1)
end

function M.ReportGiftOpen(player)
    return M.ReportOncePlayer(player, M.KEYS.gift_open, 1)
end

function M.ReportLuaError()
    local player = CJ.GetLocalPlayer and CJ.GetLocalPlayer() or nil
    if player then
        return M.ReportOncePlayer(player, M.KEYS.lua_error, 1)
    end
    return false
end

function M.Init()
    if STATE.inited then
        return
    end
    STATE.inited = true
    local players = get_active_players()
    STATE.multiplayer = #players >= 2
    M.ReportAll(M.KEYS.game_start, 1)
    local function start_timer(timeout, fn)
        local tm = CJ.CreateTimer()
        CJ.TimerStart(tm, timeout, false, function()
            CJ.DestroyTimer(tm)
            fn()
        end)
    end
    start_timer(60.0, function()
        M.ReportAll(M.KEYS.play_1m, 1)
    end)
    start_timer(600.0, function()
        M.ReportAll(M.KEYS.play_10m, 1)
    end)
    start_timer(1200.0, function()
        M.ReportAll(M.KEYS.play_20m, 1)
    end)
    local leave_trig = CJ.CreateTrigger()
    for i = 0, 15 do
        CJ.TriggerRegisterPlayerEvent(leave_trig, CJ.Player(i), CJ.EVENT_PLAYER_LEAVE)
    end
    CJ.TriggerAddAction(leave_trig, function()
        local player = CJ.GetTriggerPlayer()
        if is_user_playing(player) then
            M.Report(player, M.KEYS.player_drop, 1)
        end
        if STATE.multiplayer then
            M.ReportOnceMatch(M.KEYS.multi_async, 1)
        end
    end)
end

return M
