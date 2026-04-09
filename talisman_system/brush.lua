local CJ = require "jass.common"
local BrushData = require "talisman_system.brush_data"

local M = {}

-- 查找单位装备栏中的符笔
-- @param unit: 单位句柄
-- @return: brushData (table), itemHandle (userdata)
function M.getEquippedBrush(unit)
    if not unit or unit == 0 then return nil, nil end
    
    local size = CJ.UnitInventorySize(unit)
    for i = 0, size - 1 do
        local it = CJ.UnitItemInSlot(unit, i)
        if it and it ~= 0 then
            local id = CJ.GetItemTypeId(it)
            local data = BrushData.getByItemId(id)
            if data then
                return data, it
            end
        end
    end
    return nil, nil
end

-- 获取玩家当前的符笔属性
-- @param player: 玩家句柄
-- @return: table { save_rate, extra_rate, perfect_rate, stats, name, tier }
function M.getPlayerBrushStats(player)
    -- 假设玩家只有一个英雄，或者获取当前选中的单位
    -- 这里为了简化，假设遍历玩家单位找到英雄
    -- 更好的做法是在某处缓存玩家的主英雄
    local g = CJ.CreateGroup()
    CJ.GroupEnumUnitsOfPlayer(g, player, nil)
    
    local hero = nil
    while true do
        local u = CJ.FirstOfGroup(g)
        if not u then break end
        if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) then
            hero = u
            break
        end
        CJ.GroupRemoveUnit(g, u)
    end
    CJ.DestroyGroup(g)
    
    if not hero then
        -- 默认属性 (无符笔)
        return {
            save_rate = 0,
            extra_rate = 0,
            perfect_rate = 0,
            stats = 0,
            name = "无",
            tier = 0,
            exists = false
        }
    end
    
    local data, item = M.getEquippedBrush(hero)
    if data then
        local stats = {
            save_rate = data.save_rate,
            extra_rate = data.extra_rate,
            perfect_rate = data.perfect_rate,
            stats = data.stats,
            name = data.name,
            tier = data.tier,
            icon = data.icon,
            exists = true
        }
        return stats, hero, item
    else
        return {
            save_rate = 0,
            extra_rate = 0,
            perfect_rate = 0,
            stats = 0,
            name = "无",
            tier = 0,
            exists = false
        }, hero, nil
    end
end

return M
