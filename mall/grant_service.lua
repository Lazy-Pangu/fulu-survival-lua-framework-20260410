local CJ = require "jass.common"
local japi = require "jass.japi"
local SaveSystem = require "save_system"
local SaveRuntime = require "save_runtime"
local Attr = require "attribute_system"
local Backpack = require "ui.components.backpack"
local ItemRuntime = require "item_runtime"
local ItemFactory = require "talisman_system.item_factory"
local TDB = require "talisman_system.database"
local ProductDefs = require "mall.product_defs"
local Telemetry = require "platform.telemetry"

local M = {}

local _granted = {}
local _skill_bonus = {}
local _settle_bonus = {}
local _misc_state = {}
local _round_used = {}
local _inited = false

local function yellow_tip(player, msg)
    if japi and japi.DzSimpleMessageFrameAddMessage and japi.DzFrameGetWorldFrameMessage and japi.DzGetColor then
        japi.DzSimpleMessageFrameAddMessage(japi.DzFrameGetWorldFrameMessage(), msg, japi.DzGetColor(255, 255, 220, 0), 5.0, false)
        return
    end
    CJ.DisplayTimedTextToPlayer(player, 0, 0, 5.0, msg)
end

local function pid(p)
    return (CJ.GetPlayerId(p) or 0) + 1
end

local function sorted_keys_num(mp)
    local keys = {}
    for k in pairs(mp or {}) do
        keys[#keys + 1] = tonumber(k) or 0
    end
    table.sort(keys, function(a, b) return a < b end)
    return keys
end

local function find_hero(player)
    local g = CJ.CreateGroup()
    CJ.GroupEnumUnitsOfPlayer(g, player, nil)
    local hero = nil
    while true do
        local u = CJ.FirstOfGroup(g)
        if not u then break end
        if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) and (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) > 0 then
            hero = u
            break
        end
        CJ.GroupRemoveUnit(g, u)
    end
    CJ.DestroyGroup(g)
    return hero
end

local function get_skill_rec(player)
    local id = pid(player)
    if not _skill_bonus[id] then
        _skill_bonus[id] = {
            spell_crit_pct = 0,
            active_cd_reduce_pct = 0,
            talisman_final_pct = 0,
            talisman_mana_regen = 0,
        }
    end
    return _skill_bonus[id]
end

local function get_settle_rec(player)
    local id = pid(player)
    if not _settle_bonus[id] then
        _settle_bonus[id] = {
            settlement_stone_pct = 0,
            kill_stone_flat = 0,
        }
    end
    return _settle_bonus[id]
end

local function get_misc_rec(player)
    local id = pid(player)
    if not _misc_state[id] then
        _misc_state[id] = {
            revive_coin = 0,
            revive_times = 0,
        }
    end
    return _misc_state[id]
end

local function get_round_rec(player)
    local id = pid(player)
    if not _round_used[id] then
        _round_used[id] = {}
    end
    return _round_used[id]
end

local function get_grant_mode(cfg)
    local mode = tostring(cfg and cfg.grant_mode or "")
    if mode ~= "" then
        return mode
    end
    if cfg and (cfg.show_count or cfg.count_mode) then
        return "count"
    end
    return "duration"
end

local function product_is_archive_stone_only(cfg)
    local effects = cfg and cfg.effects or nil
    if type(effects) ~= "table" or #effects <= 0 then
        return false
    end
    for i = 1, #effects do
        if tostring(effects[i] and effects[i].type or "") ~= "grant_save_stone" then
            return false
        end
    end
    return true
end

local function get_custom_owned_count(player, key)
    if not SaveRuntime.GetMallOwnedCount then
        return 0
    end
    return math.max(0, math.floor(tonumber(SaveRuntime.GetMallOwnedCount(player, tostring(key))) or 0))
end

local function get_platform_owned(player, key)
    if get_custom_owned_count(player, key) > 0 then
        return true
    end
    if japi.DzAPI_Map_HasMallItem then
        return not not japi.DzAPI_Map_HasMallItem(player, tostring(key))
    end
    return false
end

local function get_platform_count(player, key)
    local total = get_custom_owned_count(player, key)
    if japi.DzAPI_Map_GetMallItemCount then
        total = total + math.max(0, math.floor(tonumber(japi.DzAPI_Map_GetMallItemCount(player, tostring(key))) or 0))
    end
    return total
end

local function consume_platform_count(player, key, count)
    local need = math.max(0, math.floor(tonumber(count) or 0))
    if need <= 0 then
        return false
    end
    if japi.DzAPI_Map_ConsumeMallItem then
        return not not japi.DzAPI_Map_ConsumeMallItem(player, tostring(key), need)
    end
    return true
end

local function consume_platform_round(player, key)
    if japi.DzAPI_Map_UseConsumablesItem then
        local ok = pcall(japi.DzAPI_Map_UseConsumablesItem, player, tostring(key))
        return ok
    end
    return true
end

local function consume_custom_count(player, key, count)
    if not SaveRuntime.ConsumeMallOwned then
        return false
    end
    return not not SaveRuntime.ConsumeMallOwned(player, tostring(key), count)
end

local function apply_attr(hero, source, attr_type, value)
    if not hero then return end
    if attr_type == "max_life" then
        Attr.set_max_life_by_source(hero, source, value)
    elseif attr_type == "move_speed" then
        Attr.set_move_speed_delta_by_source(hero, source, value)
    elseif attr_type == "spell_crit_pct" then
        Attr.set_spell_crit_chance_by_source(hero, source, value)
    end
end

local function give_item_to_backpack(player, item_type_id, count)
    count = math.max(0, math.floor(tonumber(count) or 0))
    if item_type_id == 0 or count <= 0 then
        return
    end
    for _ = 1, count do
        local it = CJ.CreateItem(item_type_id, 0, 0)
        if it and it ~= 0 then
            ItemRuntime.Init(it)
            if not Backpack.PlaceItemToBackpack(player, it) then
                local hero = find_hero(player)
                if hero then
                    if CJ.UnitAddItemSwapped then
                        CJ.UnitAddItemSwapped(it, hero)
                    else
                        CJ.UnitAddItem(hero, it)
                    end
                end
            end
        end
    end
end

local function grant_archive_stone_now(player, amount)
    local add = math.max(0, math.floor(tonumber(amount) or 0))
    if add <= 0 then
        return 0
    end
    local nv = SaveRuntime.AddStone(player, add)
    Telemetry.ReportStoneGrant(player)
    yellow_tip(player, "|cff00ff00[商城]|r 获得灵石: " .. tostring(add))
    return nv
end

local function get_sorted_template_ids()
    local ids = {}
    local src = (TDB and TDB.Templates) or {}
    for id in pairs(src) do
        ids[#ids + 1] = tostring(id)
    end
    table.sort(ids, function(a, b) return a < b end)
    return ids
end

local function random_int(a, b)
    if CJ.GetRandomInt then
        return CJ.GetRandomInt(a, b)
    end
    return a
end

local function apply_effect(player, hero, source, effect, stack)
    local t = tostring(effect.type or "")
    local val = tonumber(effect.value) or 0
    stack = math.max(1, math.floor(tonumber(stack) or 1))
    if t == "max_life" or t == "move_speed" or t == "spell_crit_pct" then
        apply_attr(hero, source, t, math.floor(val * stack))
    elseif t == "active_cd_reduce_pct" then
        local rec = get_skill_rec(player)
        rec.active_cd_reduce_pct = rec.active_cd_reduce_pct + math.floor(val * stack)
    elseif t == "talisman_final_pct" then
        local rec = get_skill_rec(player)
        rec.talisman_final_pct = rec.talisman_final_pct + math.floor(val * stack)
    elseif t == "talisman_mana_regen" then
        local rec = get_skill_rec(player)
        rec.talisman_mana_regen = rec.talisman_mana_regen + math.floor(val * stack)
    elseif t == "settlement_stone_pct" then
        local rec = get_settle_rec(player)
        rec.settlement_stone_pct = rec.settlement_stone_pct + math.floor(val * stack)
    elseif t == "kill_stone_flat" then
        local rec = get_settle_rec(player)
        rec.kill_stone_flat = rec.kill_stone_flat + math.floor(val * stack)
    elseif t == "grant_item" then
        local type_id = tonumber(effect.item_type_id) or 0
        local ct = math.max(1, math.floor(tonumber(effect.count) or 1))
        give_item_to_backpack(player, type_id, ct * stack)
    elseif t == "grant_random_brush" then
        local min_tier = math.max(1, math.floor(tonumber(effect.min_tier) or 1))
        local max_tier = math.max(min_tier, math.floor(tonumber(effect.max_tier) or min_tier))
        local ct = math.max(1, math.floor(tonumber(effect.count) or 1))
        for _ = 1, ct * stack do
            local tier = random_int(min_tier, max_tier)
            local type_id = nil
            local token = "Ifb" .. tostring(tier)
            if CJ.FourCC then type_id = CJ.FourCC(token) end
            if type_id then
                give_item_to_backpack(player, type_id, 1)
            end
        end
    elseif t == "grant_random_talisman" then
        local min_tier = math.max(1, math.floor(tonumber(effect.min_tier) or 1))
        local max_tier = math.max(min_tier, math.floor(tonumber(effect.max_tier) or min_tier))
        local ct = math.max(1, math.floor(tonumber(effect.count) or 1))
        local tids = get_sorted_template_ids()
        if #tids <= 0 then return end
        for _ = 1, ct * stack do
            local idx = random_int(1, #tids)
            local tid = tids[idx]
            local tier = random_int(min_tier, max_tier)
            pcall(ItemFactory.CreateTalismanForPlayer, player, {
                templateId = tid,
                paperTier = tier,
                inkTier = tier,
                quality = 65,
            })
        end
    elseif t == "unlock_random_compendium" then
        local ct = math.max(1, math.floor(tonumber(effect.count) or 1))
        local tids = get_sorted_template_ids()
        if #tids > 0 then
            local set = SaveRuntime.GetCompendiumSet(player)
            local unowned = {}
            for i = 1, #tids do
                if not set[tids[i]] then
                    unowned[#unowned + 1] = tids[i]
                end
            end
            for _ = 1, ct * stack do
                if #unowned > 0 then
                    local idx = random_int(1, #unowned)
                    local tid = unowned[idx]
                    SaveRuntime.UnlockCompendium(player, tid)
                    yellow_tip(player, "|cff00ff00[图鉴]|r 已解锁符箓图鉴: " .. tostring(tid))
                    table.remove(unowned, idx)
                else
                    SaveRuntime.AddStone(player, 500)
                    yellow_tip(player, "|cff00ff00[图鉴]|r 图鉴已全收集，转化为 500 灵石补偿。")
                end
            end
        end
    elseif t == "grant_save_item" then
        local sid = tonumber(effect.save_item_id) or 0
        local ct = math.max(1, math.floor(tonumber(effect.count) or 1))
        SaveRuntime.AddShopOwned(player, sid, ct * stack)
    elseif t == "grant_save_stone" then
        local val = math.max(0, math.floor(tonumber(effect.value) or 0))
        grant_archive_stone_now(player, val * stack)
    elseif t == "grant_gold" then
        local add = math.max(0, math.floor(tonumber(effect.value) or 0))
        if add > 0 then
            local cur = CJ.GetPlayerState(player, CJ.PLAYER_STATE_RESOURCE_GOLD) or 0
            CJ.SetPlayerState(player, CJ.PLAYER_STATE_RESOURCE_GOLD, cur + add * stack)
            yellow_tip(player, "|cff00ff00[商城]|r 获得金币: " .. tostring(add * stack))
        end
    elseif t == "revive_coin" then
        local rec = get_misc_rec(player)
        rec.revive_coin = rec.revive_coin + math.max(0, math.floor((val > 0 and val or 1) * stack))
    elseif t == "revive_times" then
        local rec = get_misc_rec(player)
        rec.revive_times = rec.revive_times + math.max(0, math.floor((val > 0 and val or 1) * stack))
    end
end

local function apply_product(player, hero, product, stack)
    local source = "mall:" .. tostring(product.key or "unknown")
    local effects = product.effects or {}
    for i = 1, #effects do
        apply_effect(player, hero, source .. ":" .. tostring(i), effects[i], stack)
    end
end

function M.ApplyProductDirectly(player, cfg)
    local hero = find_hero(player)
    apply_product(player, hero, cfg, 1)
end

function M.OnStonePurchase(player, cfg)
    if not cfg or not cfg.key then
        return false, "|cffff0000[商城]|r 商品不存在"
    end
    local key = tostring(cfg.key)
    local mode = get_grant_mode(cfg)
    local hero = find_hero(player)
    if mode == "duration" then
        if get_platform_owned(player, key) then
            return false, "|cffff8080[商城]|r 该商品已拥有"
        end
        if SaveRuntime.AddMallOwned and SaveRuntime.AddMallOwned(player, key, 1) then
            apply_product(player, hero, cfg, 1)
            return true
        end
        return false, "|cffff0000[商城]|r 购买失败"
    end
    if mode == "count" or mode == "round" then
        if hero or product_is_archive_stone_only(cfg) then
            apply_product(player, hero, cfg, 1)
            return true
        end
        if SaveRuntime.AddMallOwned and SaveRuntime.AddMallOwned(player, key, 1) then
            return true
        end
        return false, "|cffff0000[商城]|r 购买失败"
    end
    return false, "|cffff0000[商城]|r 不支持的商品类型"
end

local function grant_platform_product(player, hero, cfg)
    local key = tostring(cfg.key or "")
    if key == "" or not get_platform_owned(player, key) then
        return
    end
    local mode = get_grant_mode(cfg)
    local custom_count = get_custom_owned_count(player, key)
    local platform_count = 0
    if japi.DzAPI_Map_GetMallItemCount then
        platform_count = math.max(0, math.floor(tonumber(japi.DzAPI_Map_GetMallItemCount(player, tostring(key))) or 0))
    elseif japi.DzAPI_Map_HasMallItem and japi.DzAPI_Map_HasMallItem(player, tostring(key)) then
        platform_count = 1
    end
    if mode == "count" then
        if platform_count <= 0 and custom_count <= 0 then
            return
        end
        if platform_count > 0 and consume_platform_count(player, key, platform_count) then
            apply_product(player, hero, cfg, platform_count)
            yellow_tip(player, string.format("|cffffcc00[商城]|r 已领取：%s x%d", tostring(cfg.name or key), platform_count))
        end
        if custom_count > 0 and consume_custom_count(player, key, custom_count) then
            apply_product(player, hero, cfg, custom_count)
            yellow_tip(player, string.format("|cffffcc00[灵石商城]|r 已领取：%s x%d", tostring(cfg.name or key), custom_count))
        end
        return
    end
    if mode == "round" then
        local round_rec = get_round_rec(player)
        if round_rec[key] then
            return
        end
        local count = platform_count + custom_count
        if count <= 0 then
            return
        end
        local ok = false
        if platform_count > 0 then
            ok = consume_platform_round(player, key)
        elseif custom_count > 0 then
            ok = consume_custom_count(player, key, 1)
        end
        if ok then
            round_rec[key] = true
            apply_product(player, hero, cfg, 1)
            yellow_tip(player, string.format("|cffffcc00[商城]|r 已激活：%s（剩余%d局）", tostring(cfg.name or key), math.max(0, count - 1)))
        end
        return
    end
    apply_product(player, hero, cfg, 1)
end

function M.GetPlatformProducts()
    return ProductDefs.GetPlatformProducts()
end

function M.GetSkillBonus(player)
    return get_skill_rec(player)
end

function M.GetSettlementBonus(player)
    return get_settle_rec(player)
end

function M.GetReviveCoinCount(player)
    return get_misc_rec(player).revive_coin or 0
end

function M.ConsumeReviveCoin(player, count)
    local rec = get_misc_rec(player)
    local need = math.max(1, math.floor(tonumber(count) or 1))
    if (rec.revive_coin or 0) < need then
        return false
    end
    rec.revive_coin = rec.revive_coin - need
    return true
end

function M.GetReviveTimes(player)
    return get_misc_rec(player).revive_times or 0
end

function M.ConsumeReviveTimes(player, count)
    local rec = get_misc_rec(player)
    local need = math.max(1, math.floor(tonumber(count) or 1))
    if (rec.revive_times or 0) < need then
        return false
    end
    rec.revive_times = rec.revive_times - need
    return true
end

function M.OnHeroSelected(player, hero)
    local id = pid(player)
    if _granted[id] then
        return
    end
    _granted[id] = true
    hero = hero or find_hero(player)
    if not hero then
        return
    end
    pcall(SaveSystem.LoadCarryItemArchive, player)
    yellow_tip(player, "|cffffcc00[存档道具]|r 带离物品已读取并开始发放。")
    local products = M.GetPlatformProducts()
    for i = 1, #products do
        grant_platform_product(player, hero, products[i])
    end
    local owned_map = SaveRuntime.GetShopOwnedMap(player)
    local keys = sorted_keys_num(owned_map)
    for i = 1, #keys do
        local sid = keys[i]
        local ct = tonumber(owned_map[sid]) or 0
        local def = ProductDefs.GetSaveItemDef(sid)
        if def and ct > 0 then
            apply_product(player, hero, def, ct)
            yellow_tip(player, string.format("|cffffcc00[存档道具]|r 已发放：%s x%d", tostring(def.name or sid), math.floor(ct)))
        end
    end
    CJ.DisplayTimedTextToPlayer(player, 0, 0, 3.0, "|cff80ffff[商城]|r 已自动发放带离物品与商城道具")
end

function M.Init()
    if _inited then
        return
    end
    _inited = true
    if not japi.DzTriggerRegisterMallItemSyncData then
        return
    end
    local trig = CJ.CreateTrigger()
    japi.DzTriggerRegisterMallItemSyncData(trig)
    CJ.TriggerAddAction(trig, function()
        local player = japi.DzGetTriggerMallItemPlayer and japi.DzGetTriggerMallItemPlayer() or nil
        local key = japi.DzGetTriggerMallItem and japi.DzGetTriggerMallItem() or ""
        if not player or key == "" then
            return
        end
        local id = pid(player)
        if not _granted[id] then
            return
        end
        local cfg = ProductDefs.GetPlatformProductByKey(key)
        if cfg then
            local hero = find_hero(player)
            if not hero and not product_is_archive_stone_only(cfg) then
                return
            end
            grant_platform_product(player, hero, cfg)
        end
    end)
end

function M.ResetPlayer(player)
    local id = pid(player)
    _granted[id] = nil
    _skill_bonus[id] = nil
    _settle_bonus[id] = nil
    _misc_state[id] = nil
    _round_used[id] = nil
end

return M
