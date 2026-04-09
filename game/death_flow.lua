local jass = require "jass.common"
local MallGrant = require "mall.grant_service"
local Evacuation = require "game.evacuation"
local Telemetry = require "platform.telemetry"

local M = {}

local _pending = {}
local _btn_handlers = {}
local _btn_trigger = nil

local function pid(player)
    return (jass.GetPlayerId(player) or 0) + 1
end

local function yellow_tip(player, msg)
    jass.DisplayTimedTextToPlayer(player, 0.50, 0.55, 5.0, msg)
end

local function cleanup_ctx(player)
    local id = pid(player)
    local ctx = _pending[id]
    if not ctx then
        return
    end
    if ctx.dialog then
        jass.DialogClear(ctx.dialog)
        jass.DialogDestroy(ctx.dialog)
    end
    if ctx.timer then
        jass.DestroyTimer(ctx.timer)
    end
    _pending[id] = nil
end

local function settle_fail(player)
    cleanup_ctx(player)
    if Evacuation.IsPlayerSettled(player) then
        return
    end
    Telemetry.ReportDeathFail(player)
    Evacuation.FailPlayer(player)
end

local function revive_hero(player, hero, x, y)
    if not hero or hero == 0 then
        settle_fail(player)
        return
    end
    if not jass.ReviveHero(hero, x, y, true) then
        settle_fail(player)
        return
    end
    local life_max = jass.GetUnitState(hero, jass.UNIT_STATE_MAX_LIFE) or 100
    jass.SetUnitState(hero, jass.UNIT_STATE_LIFE, math.max(1.0, life_max * 0.60))
    jass.SetUnitInvulnerable(hero, true)
    local t = jass.CreateTimer()
    jass.TimerStart(t, 2.0, false, function()
        jass.SetUnitInvulnerable(hero, false)
        jass.DestroyTimer(t)
    end)
end

local function consume_and_revive_with_coin(player, hero, x, y)
    if not MallGrant.ConsumeReviveCoin(player, 1) then
        settle_fail(player)
        return
    end
    cleanup_ctx(player)
    yellow_tip(player, "|cffffff00[复活]|r 已消耗复活币 x1，立即复活。")
    revive_hero(player, hero, x, y)
end

local function show_coin_dialog(player, hero, x, y)
    local id = pid(player)
    cleanup_ctx(player)
    local dlg = jass.DialogCreate()
    jass.DialogSetMessage(dlg, "你已阵亡，是否消耗1枚复活币立即复活？")
    local btn_yes = jass.DialogAddButton(dlg, "消耗复活币复活", 0)
    local btn_no = jass.DialogAddButton(dlg, "放弃并进入失败结算", 0)
    local h_yes = jass.GetHandleId(btn_yes)
    local h_no = jass.GetHandleId(btn_no)
    _btn_handlers[h_yes] = function()
        consume_and_revive_with_coin(player, hero, x, y)
    end
    _btn_handlers[h_no] = function()
        settle_fail(player)
    end
    jass.TriggerRegisterDialogButtonEvent(_btn_trigger, btn_yes)
    jass.TriggerRegisterDialogButtonEvent(_btn_trigger, btn_no)
    jass.DialogDisplay(player, dlg, true)
    local t = jass.CreateTimer()
    _pending[id] = { dialog = dlg, timer = t }
    jass.TimerStart(t, 8.0, false, function()
        if _pending[id] then
            settle_fail(player)
        end
    end)
end

local function on_hero_death()
    local hero = jass.GetTriggerUnit()
    if not hero or hero == 0 then
        return
    end
    if not jass.IsUnitType(hero, jass.UNIT_TYPE_HERO) then
        return
    end
    local player = jass.GetOwningPlayer(hero)
    if jass.GetPlayerController(player) ~= jass.MAP_CONTROL_USER then
        return
    end
    if Evacuation.IsPlayerSettled(player) then
        return
    end
    local id = pid(player)
    if _pending[id] then
        return
    end
    local x = jass.GetUnitX(hero)
    local y = jass.GetUnitY(hero)
    local revive_times = tonumber(MallGrant.GetReviveTimes(player)) or 0
    if revive_times > 0 then
        MallGrant.ConsumeReviveTimes(player, 1)
        yellow_tip(player, "|cffffff00[复活]|r 已消耗复活次数 x1，立即复活。")
        revive_hero(player, hero, x, y)
        return
    end
    local coin = tonumber(MallGrant.GetReviveCoinCount(player)) or 0
    if coin > 0 then
        show_coin_dialog(player, hero, x, y)
        return
    end
    settle_fail(player)
end

function M.Init()
    if _G.__DEATH_FLOW_INIT then
        return
    end
    _G.__DEATH_FLOW_INIT = true
    _btn_trigger = jass.CreateTrigger()
    jass.TriggerAddAction(_btn_trigger, function()
        local btn = jass.GetClickedButton()
        local h = btn and jass.GetHandleId(btn) or 0
        local fn = _btn_handlers[h]
        if fn then
            _btn_handlers[h] = nil
            fn()
        end
    end)
    local t = jass.CreateTrigger()
    for i = 0, 15 do
        jass.TriggerRegisterPlayerUnitEvent(t, jass.Player(i), jass.EVENT_PLAYER_UNIT_DEATH, nil)
    end
    jass.TriggerAddAction(t, on_hero_death)
end

return M
