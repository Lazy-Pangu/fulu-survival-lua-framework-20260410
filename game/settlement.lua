-- 结算系统模块
-- Settlement System
-- Author: Trae AI
-- Date: 2026-03-13

local jass = require 'jass.common'
local Valuation = require 'game.valuation'
local SaveRuntime = require 'save_runtime'
local SaveSystem = require 'save_system'
local MallGrant = require "mall.grant_service"
local PointRank = require "game.point_rank"
local Telemetry = require "platform.telemetry"
local Core = require 'ui.core'
local japi = nil
pcall(function()
    japi = require 'jass.japi'
end)

local Settlement = {}
local function fourcc(s)
    if jass.FourCC then
        return jass.FourCC(s)
    end
    local b1, b2, b3, b4 = string.byte(s, 1, 4)
    if not b1 or not b2 or not b3 or not b4 then
        return 0
    end
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
end

local GHOST_UNIT_ID = fourcc('h002')
local GHOST_KILL_GOLD = 50

local function FindHero(player)
    local g = jass.CreateGroup()
    jass.GroupEnumUnitsOfPlayer(g, player, nil)
    local hero = nil
    while true do
        local u = jass.FirstOfGroup(g)
        if not u then
            break
        end
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then
            hero = u
            break
        end
        jass.GroupRemoveUnit(g, u)
    end
    jass.DestroyGroup(g)
    return hero
end

local function GetCarryItemPenalty(player)
    local hero = FindHero(player)
    if not hero then
        return 0
    end
    local total = 0
    local size = jass.UnitInventorySize(hero)
    for i = 0, size - 1 do
        local item = jass.UnitItemInSlot(hero, i)
        if item and item ~= 0 and jass.GetWidgetLife(item) > 0 then
            total = total + math.max(0, tonumber(Valuation.Evaluate(item)) or 0)
        end
    end
    return math.floor(total)
end

-- ============================================================================
-- 数据结构
-- ============================================================================
local Runtime = {
    Players = {},
    UI = {
        created = false,
        root = nil,
        title = nil,
        status = nil,
        lines = {},
        anim_timer = nil
    }
}

-- 获取玩家数据
local function GetPlayerData(player)
    local id = jass.GetPlayerId(player) + 1
    if not Runtime.Players[id] then
        Runtime.Players[id] = {
            kills = 0,             -- 击杀数
            kill_score = 0,        -- 击杀得分 (基于怪物HP)
            draw_count = 0,        -- 绘制符箓数
            draw_score = 0,        -- 绘制得分 (基于符箓价值)
            pickups = {},          -- 拾取记录 (HandleID -> boolean)
            material_stats = {},   -- 材料统计 (TypeID -> {name, count})
            pickup_score = 0,      -- 拾取物品估值总和
            total_earnings = 0,    -- 当前总收益 (实时更新)
            is_settled = false,    -- 是否已结算
        }
    end
    return Runtime.Players[id]
end

-- 更新多面板
local function UpdateScoreboard(player)
    local data = GetPlayerData(player)
    local earnings = math.floor(data.total_earnings)
    
    -- 通过事件通知UI更新 (或者直接调用 scoreboard 模块如果它暴露了接口)
    -- 这里我们发送一个自定义事件，Scoreboard 模块需要监听这个事件
    -- 或者我们直接修改 Scoreboard 模块来轮询这个值。
    -- 由于 Scoreboard 是轮询更新的 (每秒)，我们只需要确保数据是最新的即可。
    -- Scoreboard 模块需要修改为读取这个 total_earnings。
end

local function BuildMaterialList(data)
    local list = {}
    for _, rec in pairs(data.material_stats) do
        list[#list + 1] = {
            name = rec.name,
            count = rec.count
        }
    end
    table.sort(list, function(a, b)
        if a.count == b.count then
            return tostring(a.name) < tostring(b.name)
        end
        return a.count > b.count
    end)
    return list
end

local function StopAnimTimer()
    if Runtime.UI.anim_timer then
        jass.DestroyTimer(Runtime.UI.anim_timer)
        Runtime.UI.anim_timer = nil
    end
end

local function EnsurePanel()
    if Runtime.UI.created then
        return true
    end
    if not (japi and Core and Core.isJapiAvailable and Core.isJapiAvailable()) then
        return false
    end
    local gameui = Core.getGameUI()
    if not gameui then
        return false
    end
    local root = Core.createFrameByTag("BACKDROP", "SettlementPanelRoot", gameui, "", 0)
    Core.setSize(root, 0.32, 0.29)
    Core.setPoint(root, Core.POINT_CENTER, gameui, Core.POINT_CENTER, 0.00, 0.02) -- 调整结算面板整体位置：第一个数值是左右偏移(X)，第二个数值是上下偏移(Y)
    Core.setTexture(root, "nandu\\chelicg.tga", 0)
    local title = Core.createFrameByTag("TEXT", "SettlementPanelTitle", root, "", 0) -- 结算面板标题
    Core.setPoint(title, Core.POINT_TOP, root, Core.POINT_TOP, 0, -0.018) -- 结算面板标题位置：顶部下移量在这里改
    Core.setFont(title, "war3mapImported\\fonts.ttf", 0.014, 0) -- 结算面板标题字体：这里改字体路径和字号
    Core.setText(title, "结算报告")
    local status = Core.createFrameByTag("TEXT", "SettlementPanelStatus", root, "", 0)
    Core.setPoint(status, Core.POINT_BOTTOM, root, Core.POINT_BOTTOM, 0, 0.054) -- 成功/失败提示文字位置：底部上移量在这里改
    Core.setFont(status, "war3mapImported\\fonts.ttf", 0.012, 0) -- 成功/失败提示字体：与背包说明面板保持一致
    Core.setText(status, "")
    local lines = {}
    local prev_left = nil
    local prev_right = nil
    for i = 1, 12 do
        local line = Core.createFrameByTag("TEXT", "SettlementPanelLine" .. i, root, "", 0)
        if i <= 6 then
            if not prev_left then
                Core.setPoint(line, Core.POINT_TOPLEFT, root, Core.POINT_TOPLEFT, 0.055, -0.085) -- 结算明细第一行位置：顶部左移量在这里改
            else
                Core.setPoint(line, Core.POINT_TOPLEFT, prev_left, Core.POINT_BOTTOMLEFT, 0, -0.004) -- 结算明细其他行位置：底部左移量在这里改
            end
            prev_left = line
        else
            if not prev_right then
                Core.setPoint(line, Core.POINT_TOPLEFT, root, Core.POINT_TOPLEFT, 0.20, -0.085) -- 结算明细第一行位置：顶部左移量在这里改
            else
                Core.setPoint(line, Core.POINT_TOPLEFT, prev_right, Core.POINT_BOTTOMLEFT, 0, -0.004) -- 结算明细其他行位置：底部左移量在这里改
            end
            prev_right = line
        end
        Core.setFont(line, "war3mapImported\\fonts.ttf", 0.011, 0) -- 结算明细字体：这里改每行统计文本的字体与字号
        Core.setText(line, "")
        lines[i] = line
    end
    Runtime.UI.root = root
    Runtime.UI.title = title
    Runtime.UI.status = status
    Runtime.UI.lines = lines
    Runtime.UI.created = true
    Core.show(root, false)
    return true
end

local function SetLineText(index, text)
    local line = Runtime.UI.lines[index]
    if line then
        Core.setText(line, text)
    end
end

local function StartAnimatedSequence(items)
    StopAnimTimer()
    local state = {
        items = items,
        index = 1,
        value = 0,
        hold = 0
    }
    Runtime.UI.anim_timer = jass.CreateTimer()
    jass.TimerStart(Runtime.UI.anim_timer, 0.03, true, function()
        local item = state.items[state.index]
        if not item then
            StopAnimTimer()
            return
        end
        if item.mode == "static" then
            SetLineText(item.line, item.label)
            state.hold = state.hold + 1
            if state.hold >= 8 then
                state.index = state.index + 1
                state.hold = 0
                state.value = 0
            end
            return
        end
        local target = item.target or 0
        if state.value < target then
            local step = math.max(1, math.ceil((target - state.value) * 0.25))
            state.value = math.min(target, state.value + step)
            SetLineText(item.line, item.label .. tostring(state.value) .. (item.suffix or ""))
        else
            SetLineText(item.line, item.label .. tostring(target) .. (item.suffix or ""))
            state.hold = state.hold + 1
            if state.hold >= 12 then
                state.index = state.index + 1
                state.hold = 0
                state.value = 0
            end
        end
    end)
end

local function ShowSettlementPanel(player, data, is_success, final_stones, gained_points, total_points, rank)
    if jass.GetLocalPlayer() ~= player then
        return
    end
    if not EnsurePanel() then
        return
    end
    for i = 1, #Runtime.UI.lines do
        SetLineText(i, "")
    end
    if is_success then
        Core.setTexture(Runtime.UI.root, "nandu\\chelicg.tga", 0)
        Core.setText(Runtime.UI.status, "|cff00ff00撤离成功，10秒后自动结束游戏|r")
    else
        Core.setTexture(Runtime.UI.root, "nandu\\chelisb.tga", 0)
        Core.setText(Runtime.UI.status, "|cffff0000撤离失败，10秒后自动结束游戏|r")
    end
    Core.show(Runtime.UI.root, true)
    local material_list = BuildMaterialList(data)
    local items = {
        { line = 1, mode = "value", label = "击杀收益：", target = math.floor(data.kill_score), suffix = "" },
        { line = 2, mode = "value", label = "拾取收益：", target = math.floor(data.pickup_score), suffix = "" },
        { line = 3, mode = "value", label = "绘制收益：", target = math.floor(data.draw_score), suffix = "" },
        { line = 4, mode = "value", label = "获得灵石：", target = math.floor(final_stones), suffix = "" },
        { line = 5, mode = "value", label = "获得积分：", target = math.floor(gained_points or 0), suffix = "" },
        { line = 6, mode = "value", label = "总积分：", target = math.floor(total_points or 0), suffix = "" },
        { line = 7, mode = "static", label = "材料统计：" }
    }
    if is_success and (tonumber(rank) or 0) > 0 then
        items[#items + 1] = { line = 12, mode = "static", label = "平台排名：#" .. tostring(rank) }
    end
    local max_material_lines = 5
    if #material_list == 0 then
        items[#items + 1] = { line = 8, mode = "static", label = "- 无" }
    else
        local shown = math.min(#material_list, max_material_lines)
        for i = 1, shown do
            local rec = material_list[i]
            items[#items + 1] = {
                line = 7 + i,
                mode = "value",
                label = "- " .. tostring(rec.name) .. "：",
                target = rec.count,
                suffix = ""
            }
        end
        if #material_list > shown then
            local extra_count = 0
            for i = shown + 1, #material_list do
                extra_count = extra_count + material_list[i].count
            end
            items[#items + 1] = {
                line = 8 + shown,
                mode = "value",
                label = "- 其他材料：",
                target = extra_count,
                suffix = ""
            }
        end
    end
    StartAnimatedSequence(items)
end

-- ============================================================================
-- 事件处理
-- ============================================================================

-- 1. 击杀记录
local function OnUnitDeath()
    local killer = jass.GetKillingUnit()
    if not killer then return end
    
    local player = jass.GetOwningPlayer(killer)
    if jass.GetPlayerController(player) ~= jass.MAP_CONTROL_USER then return end
    
    local dying = jass.GetTriggerUnit()
    if dying and jass.GetUnitTypeId(dying) == GHOST_UNIT_ID then
        local cur_gold = jass.GetPlayerState(player, jass.PLAYER_STATE_RESOURCE_GOLD) or 0
        jass.SetPlayerState(player, jass.PLAYER_STATE_RESOURCE_GOLD, cur_gold + GHOST_KILL_GOLD)
        return
    end
    local hp_max = jass.GetUnitState(dying, jass.UNIT_STATE_MAX_LIFE)
    
    -- 简单的击杀分计算公式：HP / 10
    local score = math.floor(hp_max / 10)
    local bonus = MallGrant.GetSettlementBonus(player)
    score = score + math.max(0, math.floor(tonumber(bonus.kill_stone_flat) or 0))
    
    local data = GetPlayerData(player)
    data.kills = data.kills + 1
    data.kill_score = data.kill_score + score
    data.total_earnings = data.kill_score + data.draw_score + data.pickup_score
end

-- 2. 拾取记录
local function OnPickupItem()
    local unit = jass.GetManipulatingUnit()
    local item = jass.GetManipulatedItem()
    local player = jass.GetOwningPlayer(unit)
    
    if jass.GetPlayerController(player) ~= jass.MAP_CONTROL_USER then return end
    
    local data = GetPlayerData(player)
    local h = jass.GetHandleId(item)
    
    -- 同一个物品实例仅计算一次
    if data.pickups[h] then return end
    
    data.pickups[h] = true
    local type_id = jass.GetItemTypeId(item)
    local rec = data.material_stats[type_id]
    if not rec then
        rec = {
            name = jass.GetItemName(item) or tostring(type_id),
            count = 0
        }
        data.material_stats[type_id] = rec
    end
    rec.count = rec.count + 1
    
    -- 计算物品价值
    local value = Valuation.Evaluate(item)
    data.pickup_score = data.pickup_score + value
    data.total_earnings = data.kill_score + data.draw_score + data.pickup_score
end

-- 3. 绘制记录 (需要由 talisman_draw 模块触发)
function Settlement.OnDrawSuccess(player, item)
    local data = GetPlayerData(player)
    data.draw_count = data.draw_count + 1
    Telemetry.ReportDrawSuccess(player)
    
    -- 计算符箓价值
    local value = Valuation.Evaluate(item)
    data.draw_score = data.draw_score + value
    data.total_earnings = data.kill_score + data.draw_score + data.pickup_score
end

-- ============================================================================
-- 结算与存档
-- ============================================================================

function Settlement.Settle(player, is_success)
    local data = GetPlayerData(player)
    if data.is_settled then return end
    data.is_settled = true
    
    local final_stones = math.floor(data.total_earnings)
    local carry_penalty = 0
    if is_success then
        carry_penalty = GetCarryItemPenalty(player)
        final_stones = math.max(0, final_stones - carry_penalty)
        pcall(SaveSystem.SaveCarryItemArchive, player)
    else
        final_stones = 0
    end
    if final_stones > 0 then
        local bonus = MallGrant.GetSettlementBonus(player)
        local pct = math.max(0, math.floor(tonumber(bonus.settlement_stone_pct) or 0))
        if pct > 0 then
            final_stones = math.floor(final_stones * (1.0 + pct / 100.0))
        end
    end
    
    local gained_points = 0
    local total_points = SaveRuntime.GetPoints(player)
    local rank = 0

    if final_stones > 0 then
        SaveRuntime.AddStone(player, final_stones)
    end
    if is_success and final_stones > 0 then
        gained_points = final_stones
        total_points, rank = PointRank.ReportGain(player, gained_points)
    end
    Telemetry.ReportEvacuation(player, is_success)
    
    -- 显示结算面板
    if jass.GetLocalPlayer() == player then
        print("\n|cffffcc00========== 结算报告 ==========|r")
        print("|cffffffff击杀收益: |r" .. data.kill_score)
        print("|cffffffff拾取收益: |r" .. data.pickup_score)
        print("|cffffffff绘制收益: |r" .. data.draw_score)
        local material_list = BuildMaterialList(data)
        if #material_list > 0 then
            for i = 1, #material_list do
                local rec = material_list[i]
                print("|cffffffff材料: |r" .. rec.name .. " x" .. rec.count)
            end
        end
        print("------------------------------")
        if is_success then
            if carry_penalty > 0 then
                print("|cffffff80带离物品扣除: |r" .. carry_penalty)
            end
            print("|cff00ff00撤离成功！获得灵石: " .. final_stones .. "|r")
            print("|cff80ffff积分增加: " .. gained_points .. "，总积分: " .. total_points .. "|r")
            if rank > 0 then
                print("|cff80ffff平台排行榜名次: #" .. rank .. "|r")
            end
        else
            print("|cffff0000撤离失败！获得灵石: 0|r")
        end
        print("|cffffcc00==============================|r\n")
    end
    ShowSettlementPanel(player, data, is_success, final_stones, gained_points, total_points, rank)
end

-- 获取玩家当前收益 (供多面板使用)
function Settlement.GetCurrentEarnings(player)
    local data = GetPlayerData(player)
    return math.floor(data.total_earnings)
end

-- ============================================================================
-- 初始化
-- ============================================================================
function Settlement.Init()
    local t = jass.CreateTrigger()
    for i = 0, 15 do
        jass.TriggerRegisterPlayerUnitEvent(t, jass.Player(i), jass.EVENT_PLAYER_UNIT_DEATH, nil)
    end
    jass.TriggerAddAction(t, OnUnitDeath)
    
    local t2 = jass.CreateTrigger()
    for i = 0, 15 do
        jass.TriggerRegisterPlayerUnitEvent(t2, jass.Player(i), jass.EVENT_PLAYER_UNIT_PICKUP_ITEM, nil)
    end
    jass.TriggerAddAction(t2, OnPickupItem)
    
    print("[Settlement] 结算模块初始化完成")
end

return Settlement
