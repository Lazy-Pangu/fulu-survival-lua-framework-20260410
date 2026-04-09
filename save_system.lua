local jass = require 'jass.common'
local japi = require 'jass.japi'
local ItemRuntime = require 'item_runtime'

local M = {}

local function find_hero(player)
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

local function id_to_rawcode(id)
    local chars = {}
    local value = math.floor(tonumber(id) or 0)
    for i = 4, 1, -1 do
        chars[i] = string.char(value % 256)
        value = math.floor(value / 256)
    end
    return table.concat(chars)
end

local function encode_item(it)
    if not it or it == 0 or jass.GetWidgetLife(it) <= 0 then
        return nil
    end
    local id = jass.GetItemTypeId(it)
    ItemRuntime.Init(it)
    local sId = id_to_rawcode(id)
    if sId:match('^Izs%d') then
        local ct = ItemRuntime.GetCinnabarTable(it)
        local gm = ct and (ct.grams_total or ct.grams_max) or (ItemRuntime.Get(it, 'grams_total') or ItemRuntime.Get(it, 'grams_max') or 0)
        local gl = ct and ct.grams_left or (ItemRuntime.Get(it, 'grams_left') or 0)
        local amp = ct and ct.amplify or (ItemRuntime.Get(it, 'amplify') or 1.0)
        return string.format('CIN,%d,%d,%d,%.2f|', id, gm, gl, amp)
    end
    if sId:match('^Ifm%d') then
        local tt = ItemRuntime.GetTalismanTable(it)
        local tier = tt and tt.tier or (ItemRuntime.Get(it, 'tier') or 0)
        local perf = tt and tt.perfection or (ItemRuntime.Get(it, 'perfection') or 0)
        local mana = tt and tt.mana_cur or (ItemRuntime.Get(it, 'mana') or 0)
        return string.format('TAL,%d,%d,%d,%d|', id, tier, perf, mana)
    end
    local ch = (jass.GetItemType(it) == jass.ITEM_TYPE_CHARGED) and (jass.GetItemCharges(it) or 1) or 1
    return string.format('OTH,%d,%d|', id, ch)
end

local function encode_items(player, options)
    options = options or {}
    local include_hero = options.include_hero ~= false
    local include_backpack = options.include_backpack ~= false
    local parts = {}
    local function add(str)
        if str and str ~= '' then
            parts[#parts + 1] = str
        end
    end

    if include_hero then
        local hero = find_hero(player)
        if hero then
            add('H:')
            local size = jass.UnitInventorySize(hero)
            for i = 0, size - 1 do
                add(encode_item(jass.UnitItemInSlot(hero, i)))
            end
        end
    end

    if include_backpack then
        local okBP, Backpack = pcall(require, 'ui.components.backpack')
        if okBP and Backpack and type(Backpack.EnumAllItems) == 'function' then
            add('B:')
            Backpack.EnumAllItems(player, function(it)
                add(encode_item(it))
            end)
        end
    end

    return table.concat(parts)
end

local function save_public_items(player, itemsStr)
    local okBegin = japi.KKApiBeginBatchSaveArchive and japi.KKApiBeginBatchSaveArchive(player) or false
    if okBegin and japi.KKApiAddBatchSaveArchive and japi.KKApiEndBatchSaveArchive then
        japi.KKApiAddBatchSaveArchive(player, "SItems", itemsStr, false)
        japi.KKApiEndBatchSaveArchive(player, false)
    end
    if japi.DzAPI_Map_SavePublicArchive then
        japi.DzAPI_Map_SavePublicArchive(player, "Archive_Items", itemsStr)
    end
end

local function load_public_items(player)
    if japi.DzAPI_Map_GetPublicArchive then
        return japi.DzAPI_Map_GetPublicArchive(player, "Archive_Items") or ""
    end
    return ""
end

function M.SavePlayerArchive(player)
    local pid = jass.GetPlayerId(player) + 1
    local hero = find_hero(player)
    local level = hero and jass.GetHeroLevel(hero) or 1
    local xp = hero and jass.GetHeroXP(hero) or 0
    local gold = jass.GetPlayerState(player, jass.PLAYER_STATE_RESOURCE_GOLD)
    local lumber = jass.GetPlayerState(player, jass.PLAYER_STATE_RESOURCE_LUMBER)
    local itemsStr = encode_items(player)

    print(string.format("|cff80ffff[ARCHIVE]|r 保存 玩家=%d 等级=%d 经验=%d 金币=%d 木头=%d 字符串长度=%d", pid, level, xp, gold, lumber, #itemsStr))

    local okBegin = japi.KKApiBeginBatchSaveArchive and japi.KKApiBeginBatchSaveArchive(player) or false
    if okBegin and japi.KKApiAddBatchSaveArchive and japi.KKApiEndBatchSaveArchive then
        japi.KKApiAddBatchSaveArchive(player, "ILevel", tostring(level), false)
        japi.KKApiAddBatchSaveArchive(player, "IExp", tostring(xp), false)
        japi.KKApiAddBatchSaveArchive(player, "IGold", tostring(gold), false)
        japi.KKApiAddBatchSaveArchive(player, "ILumber", tostring(lumber), false)
        japi.KKApiAddBatchSaveArchive(player, "SItems", itemsStr, false)
        japi.KKApiEndBatchSaveArchive(player, false)
    else
        japi.DzAPI_Map_SaveServerValue(player, "ILevel", tostring(level))
        japi.DzAPI_Map_SaveServerValue(player, "IExp", tostring(xp))
        japi.DzAPI_Map_SaveServerValue(player, "IGold", tostring(gold))
        japi.DzAPI_Map_SaveServerValue(player, "ILumber", tostring(lumber))
    end
    if japi.DzAPI_Map_SavePublicArchive then
        japi.DzAPI_Map_SavePublicArchive(player, "Archive_Items", itemsStr)
    end
    return true
end

function M.SaveCarryItemArchive(player)
    local pid = jass.GetPlayerId(player) + 1
    local itemsStr = encode_items(player, { include_hero = true, include_backpack = false })
    print(string.format("|cff80ffff[ARCHIVE]|r 带离物品保存 玩家=%d 字符串长度=%d", pid, #itemsStr))
    save_public_items(player, itemsStr)
    return true
end

function M.LoadPlayerArchive(player)
    local pid = jass.GetPlayerId(player) + 1
    local sLevel = japi.DzAPI_Map_GetServerValue(player, "ILevel") or "0"
    local sExp = japi.DzAPI_Map_GetServerValue(player, "IExp") or "0"
    local sGold = japi.DzAPI_Map_GetServerValue(player, "IGold") or "0"
    local sLumber = japi.DzAPI_Map_GetServerValue(player, "ILumber") or "0"
    local itemsStr = load_public_items(player)

    local level = tonumber(sLevel) or 1
    local xp = tonumber(sExp) or 0
    local gold = tonumber(sGold) or 0
    local lumber = tonumber(sLumber) or 0

    print(string.format("|cff80ffff[ARCHIVE]|r 读取 玩家=%d 等级=%d 经验=%d 金币=%d 木头=%d 物品串len=%d", pid, level, xp, gold, lumber, #itemsStr))

    local hero = find_hero(player)
    if hero then
        jass.SetHeroLevel(hero, math.max(1, level), false)
        jass.SetHeroXP(hero, math.max(0, xp), false)
    end
    jass.SetPlayerState(player, jass.PLAYER_STATE_RESOURCE_GOLD, math.max(0, gold))
    jass.SetPlayerState(player, jass.PLAYER_STATE_RESOURCE_LUMBER, math.max(0, lumber))

    if type(itemsStr) == 'string' and #itemsStr > 0 then
        M.decode_and_restore_items(itemsStr, player)
    end
    return true
end

function M.LoadCarryItemArchive(player)
    local pid = jass.GetPlayerId(player) + 1
    local itemsStr = load_public_items(player)
    print(string.format("|cff80ffff[ARCHIVE]|r 带离物品读取 玩家=%d 物品串len=%d", pid, #itemsStr))
    if type(itemsStr) == 'string' and #itemsStr > 0 then
        M.decode_and_restore_items(itemsStr, player, { restore_hero = true, restore_backpack = false })
    end
    return true
end

function M.decode_and_restore_items(itemsStr, player, options)
    player = player or jass.Player(0)
    options = options or {}
    local restore_hero = options.restore_hero ~= false
    local restore_backpack = options.restore_backpack ~= false
    if type(itemsStr) ~= 'string' or #itemsStr == 0 then
        return false
    end

    local hero = find_hero(player)
    if not hero then
        return false
    end

    local idx = 1
    local seg = nil

    while idx <= #itemsStr do
        local marker = string.sub(itemsStr, idx, idx + 1)
        if marker == 'H:' then
            seg = 'H'
            idx = idx + 2
        elseif marker == 'B:' then
            seg = 'B'
            idx = idx + 2
        else
            local pos = string.find(itemsStr, '|', idx, true)
            if not pos then
                break
            end
            local entry = string.sub(itemsStr, idx, pos - 1)
            idx = pos + 1
            if entry ~= '' then
                local tag, rest = string.match(entry, '^(%u%u%u),(.*)$')
                if tag and rest then
                    local parts = {}
                    for v in string.gmatch(rest, '[^,]+') do
                        parts[#parts + 1] = v
                    end
                    local typeId = tonumber(parts[1] or '0') or 0
                    if typeId ~= 0 then
                        local it = jass.CreateItem(typeId, 0.0, 0.0)
                        if it and it ~= 0 then
                            if tag == 'CIN' then
                                local gm = tonumber(parts[2] or '0') or 0
                                local gl = tonumber(parts[3] or '0') or 0
                                local amp = tonumber(parts[4] or '1') or 1.0
                                ItemRuntime.Init(it)
                                local ct = ItemRuntime.GetCinnabarTable(it)
                                if ct then
                                    ct.grams_total = math.max(0, gm)
                                    ct.grams_left = math.max(0, gl)
                                    ct.amplify = amp
                                end
                                ItemRuntime.Set(it, 'grams_total', math.max(0, gm))
                                ItemRuntime.Set(it, 'grams_left', math.max(0, gl))
                                ItemRuntime.Set(it, 'amplify', amp)
                            elseif tag == 'TAL' then
                                local tier = tonumber(parts[2] or '1') or 1
                                local perf = tonumber(parts[3] or '0') or 0
                                local mana = tonumber(parts[4] or '0') or 0
                                ItemRuntime.Init(it)
                                local tt = ItemRuntime.GetTalismanTable(it)
                                if tt then
                                    tt.tier = tier
                                    tt.perfection = perf
                                    tt.mana_cur = mana
                                end
                                ItemRuntime.Set(it, 'perfection', perf)
                                ItemRuntime.Set(it, 'mana', mana)
                            elseif tag == 'OTH' then
                                local ch = tonumber(parts[2] or '1') or 1
                                if jass.GetItemType(it) == jass.ITEM_TYPE_CHARGED then
                                    jass.SetItemCharges(it, math.max(1, ch))
                                end
                            end

                            if seg == 'H' then
                                if restore_hero then
                                    if jass.UnitAddItemSwapped then
                                        jass.UnitAddItemSwapped(it, hero)
                                    else
                                        jass.UnitAddItem(hero, it)
                                    end
                                else
                                    jass.RemoveItem(it)
                                end
                            elseif seg == 'B' then
                                if restore_backpack then
                                    local okBP, Backpack = pcall(require, 'ui.components.backpack')
                                    if okBP and Backpack and type(Backpack.PlaceItemToBackpack) == 'function' then
                                        Backpack.PlaceItemToBackpack(player, it)
                                    else
                                        if jass.UnitAddItemSwapped then
                                            jass.UnitAddItemSwapped(it, hero)
                                        else
                                            jass.UnitAddItem(hero, it)
                                        end
                                    end
                                else
                                    jass.RemoveItem(it)
                                end
                            else
                                jass.RemoveItem(it)
                            end
                        end
                    end
                end
            end
        end
    end
    return true
end

return M
