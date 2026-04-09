-- 撤离系统模块
-- Evacuation System
-- Author: Trae AI
-- Date: 2026-03-13

local jass = require 'jass.common'
local japi = require 'jass.japi'
local Settlement = require 'game.settlement'
local EndGame = require 'game.end_game'
local RandomEnv = require 'world.random_env'


local Evacuation = {}

local function SendPlayerMessage(player, msg, duration)
    jass.DisplayTimedTextToPlayer(player, 0, 0, duration or 4.0, tostring(msg or ""))
end

local function BroadcastMessage(msg, duration)
    for i = 0, 11 do
        local p = jass.Player(i)
        if jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING and
            jass.GetPlayerController(p) == jass.MAP_CONTROL_USER then
            SendPlayerMessage(p, msg, duration)
        end
    end
end

local function FourCC(s)
    if jass.FourCC then
        return jass.FourCC(s)
    end
    if jass.string2id then
        return jass.string2id(s)
    end
    local b1, b2, b3, b4 = string.byte(s, 1, 4)
    if not b1 or not b2 or not b3 or not b4 then
        return 0
    end
    return b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
end

-- ============================================================================
-- 配置
-- ============================================================================
local CONFIG = {
    TIME_SPAWN = 15 * 60, -- 15分钟出现撤离点
    TIME_FAIL = 30 * 60,  -- 30分钟游戏失败
    
    EVAC_DIAMETER = 300.0,
    EVAC_RADIUS = 150.0, -- 撤离区域半径
    EVAC_TIME = 5,       -- 撤离倒计时 (秒)
    CHECK_INTERVAL = 0.2,
    
    -- 特效
    EFFECT_PATH = "Abilities\\Spells\\Human\\MassTeleport\\MassTeleportTarget.mdl",
    EFFECT_PATH_AREA = "effect\\Confirmation_ByEpsilon.mdl",
    
    -- 撤离点数量
    POINT_COUNT = 2,
    MIN_SPAWN_DISTANCE = 1800.0,
    MIN_POINT_GAP = 600.0,
    KK_GROUP_KEY = "evacuation_point",
    KK_KEY_PREFIX = "EVAC_PT",
    KK_WAIT_TIMEOUT = 2.2,
    
}

-- ============================================================================
-- 状态
-- ============================================================================
local State = {
    points = {}, -- { {x=, y=, rect=, effect=} }
    timer_spawn = nil,
    timer_spawn_wait = nil,
    timer_fail = nil,
    timer_check = nil,
    timer_rand_wait = nil,
    rand_trigger = nil,
    rand_pending = nil,
    rand_seq = 0,
    
    player_evac_states = {},
}

-- ============================================================================
-- 逻辑
-- ============================================================================

-- 查找有效的撤离点 (随机空格子)
local function IsHost()
    return jass.GetPlayerId(jass.GetLocalPlayer()) == 0
end

local function GetSpawnCenter()
    if RandomEnv.spawn_point and RandomEnv.spawn_point.x and RandomEnv.spawn_point.y then
        return RandomEnv.spawn_point.x, RandomEnv.spawn_point.y
    end
    return 82.3, -6281.0
end

local function IsFarFromSpawn(x, y)
    local sx, sy = GetSpawnCenter()
    local dx = x - sx
    local dy = y - sy
    return (dx * dx + dy * dy) >= (CONFIG.MIN_SPAWN_DISTANCE * CONFIG.MIN_SPAWN_DISTANCE)
end

local function IsFarFromExistingPoints(x, y, points)
    local src = points or State.points
    local min_d2 = CONFIG.MIN_POINT_GAP * CONFIG.MIN_POINT_GAP
    for i = 1, #src do
        local p = src[i]
        if p and p.x and p.y then
            local dx = x - p.x
            local dy = y - p.y
            if (dx * dx + dy * dy) < min_d2 then
                return false
            end
        end
    end
    return true
end

local function FindValidPoint(points)
    for i = 1, 120 do
        local x, y = RandomEnv.SampleRoadPoint(16, 64)
        if x and y and not jass.IsTerrainPathable(x, y, jass.PATHING_TYPE_WALKABILITY)
            and IsFarFromSpawn(x, y)
            and IsFarFromExistingPoints(x, y, points) then
            return x, y
        end
    end
    return 0, 0
end

local function FindValidPointByRandomInt(rand_int, points)
    local rect = jass.GetPlayableMapRect()
    if not rect then
        return FindValidPoint(points)
    end
    local minx = jass.GetRectMinX(rect)
    local miny = jass.GetRectMinY(rect)
    local maxx = jass.GetRectMaxX(rect)
    local maxy = jass.GetRectMaxY(rect)
    local w = math.max(1, math.floor(maxx - minx))
    local h = math.max(1, math.floor(maxy - miny))
    local seed = math.floor(math.abs(tonumber(rand_int) or 0)) % 2147483646 + 1
    for i = 1, 160 do
        seed = (seed * 1103515245 + 12345 + i * 17) % 2147483647
        local x = minx + (seed % w)
        seed = (seed * 1103515245 + 12345 + i * 97) % 2147483647
        local y = miny + (seed % h)
        if RandomEnv.IsNearRoad(x, y, 160)
            and not jass.IsTerrainPathable(x, y, jass.PATHING_TYPE_WALKABILITY)
            and IsFarFromSpawn(x, y)
            and IsFarFromExistingPoints(x, y, points) then
            return x, y
        end
    end
    return FindValidPoint(points)
end

local function CleanupEvacuationPoints()
    for _, point in ipairs(State.points) do
        if point.marker_unit then
            jass.RemoveUnit(point.marker_unit)
        end
        if point.rect then
            jass.RemoveRect(point.rect)
        end
    end
    State.points = {}
end

local function StopCheckTimer()
    if State.timer_check then
        jass.DestroyTimer(State.timer_check)
        State.timer_check = nil
    end
end

local function StopFailTimerDialog()
    if State.dialog_fail then
        jass.DestroyTimerDialog(State.dialog_fail)
        State.dialog_fail = nil
    end
    if State.timer_fail then
        jass.DestroyTimer(State.timer_fail)
        State.timer_fail = nil
    end
end

local function StopSpawnWaitTimer()
    if State.timer_spawn_wait then
        jass.DestroyTimer(State.timer_spawn_wait)
        State.timer_spawn_wait = nil
    end
end

local function StopRandWaitTimer()
    if State.timer_rand_wait then
        jass.DestroyTimer(State.timer_rand_wait)
        State.timer_rand_wait = nil
    end
end

local function CreateMarkerUnit(x, y)
    local marker = jass.CreateUnit(jass.Player(15), FourCC('h001'), x, y, 0) -- 创建撤离点标记单位
    jass.SetUnitInvulnerable(marker, true)  -- 不可攻击
    jass.PauseUnit(marker, true)  -- 暂停单位
    if marker then
        jass.SetUnitInvulnerable(marker, true)
        jass.PauseUnit(marker, true)
    end
    return marker
end

local function FindPlayerHero(player, pState)
    if pState.hero and jass.IsUnitType(pState.hero, jass.UNIT_TYPE_HERO) and jass.GetOwningPlayer(pState.hero) == player and jass.GetUnitState(pState.hero, jass.UNIT_STATE_LIFE) > 0 then
        return pState.hero
    end
    pState.hero = nil
    local g = jass.CreateGroup()
    jass.GroupEnumUnitsOfPlayer(g, player, nil)
    while true do
        local u = jass.FirstOfGroup(g)
        if not u then
            break
        end
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then
            pState.hero = u
            break
        end
        jass.GroupRemoveUnit(g, u)
    end
    jass.DestroyGroup(g)
    return pState.hero
end

local function IsAllPlayersSettled()
    for i = 0, 11 do
        local p = jass.Player(i)
        if jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING and
           jass.GetPlayerController(p) == jass.MAP_CONTROL_USER then
            local pid = i + 1
            local pState = State.player_evac_states[pid]
            if not pState or not pState.is_settled then
                return false
            end
        end
    end
    return true
end

local function HandlePlayerSettle(player, pState, is_success)
    if not pState or pState.is_settled then
        return
    end
    pState.is_settled = true
    pState.last_countdown = 0
    pState.time_in_zone = 0
    local hero = FindPlayerHero(player, pState)
    if hero then
        jass.PauseUnit(hero, true)
        jass.SetUnitInvulnerable(hero, true)
        jass.ShowUnit(hero, false)
    end
    Settlement.Settle(player, is_success)
end

local function FinalizeMatch(is_success)
    StopSpawnWaitTimer()
    StopRandWaitTimer()
    StopCheckTimer()
    StopFailTimerDialog()
    CleanupEvacuationPoints()
    EndGame.Start(is_success)
end

local function EnsurePlayerState(player)
    local pid = jass.GetPlayerId(player) + 1
    if not State.player_evac_states[pid] then
        State.player_evac_states[pid] = {
            time_in_zone = 0,
            in_zone = false,
            last_countdown = 0,
            is_settled = false,
            hero = nil
        }
    end
    return State.player_evac_states[pid]
end

-- 生成撤离点
local function SpawnEvacuationPoints()
    if not RandomEnv.IsReady() then
        if not State.timer_spawn_wait then
            State.timer_spawn_wait = jass.CreateTimer()
            jass.TimerStart(State.timer_spawn_wait, 1.0, true, function()
                if RandomEnv.IsReady() then
                    StopSpawnWaitTimer()
                    SpawnEvacuationPoints()
                end
            end)
        end
        return
    end
    StopSpawnWaitTimer()
    BroadcastMessage("|cff00ff00[系统] 撤离点已出现！请查看小地图标记！|r", 6.0)
    japi.DzSyncData("Evac", "Spawn") -- 发送同步数据 (可选，用于UI提示)
    State.rand_seq = State.rand_seq + 1
    local pending = {
        seq = State.rand_seq,
        keys = {},
        key_to_idx = {},
        values = {},
        done = false
    }
    State.rand_pending = pending
    for i = 1, CONFIG.POINT_COUNT do
        local key = string.format("%s_%d_%d", CONFIG.KK_KEY_PREFIX, pending.seq, i)
        pending.keys[i] = key
        pending.key_to_idx[key] = i
    end
    if IsHost() and japi.KKApiRequestBackendLogic then
        for i = 1, CONFIG.POINT_COUNT do
            japi.KKApiRequestBackendLogic(jass.Player(0), pending.keys[i], CONFIG.KK_GROUP_KEY)
        end
    end
    StopRandWaitTimer()
    State.timer_rand_wait = jass.CreateTimer()
    jass.TimerStart(State.timer_rand_wait, CONFIG.KK_WAIT_TIMEOUT, false, function()
        if not State.rand_pending or State.rand_pending.done then
            StopRandWaitTimer()
            return
        end
        Evacuation.TryFinalizeRandomPoints()
    end)
end

function Evacuation.TryFinalizeRandomPoints()
    local pending = State.rand_pending
    if not pending or pending.done then
        return
    end
    pending.done = true
    StopRandWaitTimer()
    local temp_points = {}
    for i = 1, CONFIG.POINT_COUNT do
        local x, y = 0, 0
        local v = pending.values[i]
        if v ~= nil then
            x, y = FindValidPointByRandomInt(v, temp_points)
        else
            x, y = FindValidPoint(temp_points)
        end
        if x ~= 0 then
            local marker = CreateMarkerUnit(x, y)
            jass.PingMinimap(x, y, 1000.0)
            local rec = {
                x = x,
                y = y,
                marker_unit = marker,
                rect = jass.Rect(x - CONFIG.EVAC_RADIUS, y - CONFIG.EVAC_RADIUS, x + CONFIG.EVAC_RADIUS, y + CONFIG.EVAC_RADIUS)
            }
            table.insert(temp_points, rec)
            table.insert(State.points, rec)
            BroadcastMessage(string.format("[系统] 撤离点 %d 位于 (%.1f, %.1f)", i, x, y), 6.0)
        end
    end
    State.rand_pending = nil
    State.timer_check = jass.CreateTimer()
    jass.TimerStart(State.timer_check, CONFIG.CHECK_INTERVAL, true, Evacuation.OnCheckLoop)
end

-- 游戏失败
local function OnGameFail()
    BroadcastMessage("|cffff0000[系统] 撤离时间耗尽！任务失败！|r", 6.0)
    BroadcastMessage("|cffff0000[系统] 游戏失败，正在结算...|r", 6.0)
    -- 对所有未撤离的玩家执行失败结算
    for i = 0, 11 do
        local p = jass.Player(i)
        if jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING and 
           jass.GetPlayerController(p) == jass.MAP_CONTROL_USER then
           local pid = i + 1
           HandlePlayerSettle(p, EnsurePlayerState(p), false)
        end
    end
    FinalizeMatch(false)
end

-- 检测循环
function Evacuation.OnCheckLoop()
    for i = 0, 11 do
        local p = jass.Player(i)
        if jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING and 
           jass.GetPlayerController(p) == jass.MAP_CONTROL_USER then
            
            local pid = i + 1
            local pState = EnsurePlayerState(p)
            if pState.is_settled then
                goto continue_player_loop
            end
            
            local hero = FindPlayerHero(p, pState)
            
            if hero then
                local hx = jass.GetUnitX(hero)
                local hy = jass.GetUnitY(hero)
                local in_zone = false
                
                for _, point in ipairs(State.points) do
                    local dx = hx - point.x
                    local dy = hy - point.y
                    if (dx*dx + dy*dy) <= (CONFIG.EVAC_RADIUS * CONFIG.EVAC_RADIUS) then
                        in_zone = true
                        break
                    end
                end
                
                if in_zone then
                    pState.time_in_zone = pState.time_in_zone + CONFIG.CHECK_INTERVAL
                    local remaining = CONFIG.EVAC_TIME - pState.time_in_zone
                    
                    if remaining > 0 then
                        local sec = math.ceil(remaining)
                        if pState.last_countdown ~= sec then
                            SendPlayerMessage(p, string.format("|cff00ffff撤离倒计时: %d...|r", sec), 1.2)
                        end
                        pState.last_countdown = sec
                    else
                        SendPlayerMessage(p, "|cff00ff00撤离成功！|r", 4.0)
                        SendPlayerMessage(p, "|cff00ff00游戏胜利，正在进入结算...|r", 4.0)
                        HandlePlayerSettle(p, pState, true)
                    end
                else
                    if pState.time_in_zone > 0 then
                        SendPlayerMessage(p, "|cffff6600已离开撤离区域，倒计时已重置|r", 2.0)
                    end
                    pState.time_in_zone = 0
                    pState.last_countdown = 0
                end
            else
                pState.time_in_zone = 0
                pState.last_countdown = 0
            end
            ::continue_player_loop::
        end
    end
    if IsAllPlayersSettled() then
        BroadcastMessage("|cff00ff00[系统] 全部玩家撤离完成，游戏胜利！|r", 6.0)
        FinalizeMatch(true)
    end
end

function Evacuation.FailPlayer(player)
    local pState = EnsurePlayerState(player)
    HandlePlayerSettle(player, pState, false)
    if IsAllPlayersSettled() then
        BroadcastMessage("|cffff0000[系统] 全部玩家结算完成，10秒后自动结束游戏。|r", 6.0)
        FinalizeMatch(false)
    end
end

function Evacuation.IsPlayerSettled(player)
    local pState = EnsurePlayerState(player)
    return pState.is_settled == true
end

-- ============================================================================
-- 初始化
-- ============================================================================
function Evacuation.Init()
    if japi and japi.DzTriggerRegisterSyncData and not State.rand_trigger then
        State.rand_trigger = jass.CreateTrigger()
        japi.DzTriggerRegisterSyncData(State.rand_trigger, "DZBLU", true) 
        jass.TriggerAddAction(State.rand_trigger, Evacuation.OnPlatformRandomSync)
    end
    -- 延迟10秒启动
    local delay = jass.CreateTimer()
    jass.TimerStart(delay, 10.0, false, function()
        jass.DestroyTimer(delay)
        Evacuation.StartTimers()
    end)
    
    BroadcastMessage("|系统| 撤离系统已就绪，10秒后启动计时", 5.0)
end

function Evacuation.StartTimers()
    -- 15分钟计时器
    State.timer_spawn = jass.CreateTimer()
    State.dialog_spawn = jass.CreateTimerDialog(State.timer_spawn)
    jass.TimerDialogSetTitle(State.dialog_spawn, "撤离点刷新") -- 
    jass.TimerStart(State.timer_spawn, CONFIG.TIME_SPAWN, false, function()
        jass.DestroyTimerDialog(State.dialog_spawn)
        jass.DestroyTimer(State.timer_spawn)
        SpawnEvacuationPoints()
    end)
    jass.TimerDialogDisplay(State.dialog_spawn, true)
    
    -- 30分钟计时器
    State.timer_fail = jass.CreateTimer()
    State.dialog_fail = jass.CreateTimerDialog(State.timer_fail)
    jass.TimerDialogSetTitle(State.dialog_fail, "撤离倒计时")
    jass.TimerStart(State.timer_fail, CONFIG.TIME_FAIL, false, function()
        jass.DestroyTimerDialog(State.dialog_fail)
        jass.DestroyTimer(State.timer_fail)
        OnGameFail()
    end)
    jass.TimerDialogDisplay(State.dialog_fail, true)
    
    BroadcastMessage("|系统| 撤离系统已启动 (15m出现, 30m截止)", 5.0)
end

function Evacuation.OnPlatformRandomSync()
    if not (State.rand_pending and japi and japi.DzGetTriggerSyncData and japi.DzGetTriggerSyncPlayer) then
        return
    end
    local key = tostring(japi.DzGetTriggerSyncData() or "")
    local idx = State.rand_pending.key_to_idx[key]
    if not idx then
        return
    end
    local which = japi.DzGetTriggerSyncPlayer()
    if japi.KKApiGetBackendLogicIntResult then
        State.rand_pending.values[idx] = japi.KKApiGetBackendLogicIntResult(which, key) or 0
    else
        State.rand_pending.values[idx] = 0
    end
    local complete = true
    for i = 1, CONFIG.POINT_COUNT do
        if State.rand_pending.values[i] == nil then
            complete = false
            break
        end
    end
    if complete then
        Evacuation.TryFinalizeRandomPoints()
    end
end

return Evacuation
