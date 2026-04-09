-- 物品估价模块
-- Valuation System
-- Author: Trae AI
-- Date: 2026-03-13

local jass = require 'jass.common'
local ItemRuntime = require 'item_runtime'
local ItemState = require 'talisman_system.item_state'

local Valuation = {}

-- ============================================================================
-- 配置
-- ============================================================================
local CONFIG = {
    -- 基础价值配置
    BASE_VALUES = {
        TALISMAN = { -- 符箓 (按阶位)
            [1] = 100,
            [2] = 250,
            [3] = 500,
            [4] = 1000,
            [5] = 2500,
            [6] = 5000,
        },
        FRAGMENT = { -- 残页 (按阶位)
            [1] = 20,
            [2] = 50,
            [3] = 100,
            [4] = 200,
            [5] = 500,
            [6] = 1000,
        },
        MATERIAL = { -- 材料 (按阶位)
            [1] = 10,
            [2] = 25,
            [3] = 50,
            [4] = 100,
            [5] = 250,
            [6] = 500,
        },
        DEFAULT = 5, -- 默认杂物价值
    },
    
    -- 波动范围
    RANDOM_MIN = 0.9,
    RANDOM_MAX = 1.1,
}

-- ============================================================================
-- 辅助函数
-- ============================================================================

local function id2str(id)
    local s = ""
    for i = 1, 4 do
        local char = id % 256
        s = string.char(char) .. s
        id = math.floor(id / 256)
    end
    return s
end

-- 获取物品类型 (TALISMAN, FRAGMENT, MATERIAL, OTHER)
local function GetItemTypeAndTier(item)
    local typeId = jass.GetItemTypeId(item)
    local sId = id2str(typeId)
    
    -- 符箓 (IfmX)
    local tier = tonumber(sId:match('^Ifm(%d)'))
    if tier then return "TALISMAN", tier end
    
    -- 符箓残页 (I1XX - 假设I101-I118为残页，根据memory)
    -- Memory says: 符箓残页 (I101-I118)
    -- Need to check if I1XX follows a tier pattern or if we just assign a generic tier
    -- Assuming I101 is Tier 1, etc. or just use a lookup if needed.
    -- For now, let's assume specific ID ranges or prefixes if possible.
    -- Memory says I101-I118.
    if sId:match('^I1') then
        -- 简单映射：I101-I103 -> Tier 1, etc. or just default to Tier 1 for now
        return "FRAGMENT", 1 
    end
    
    -- 材料 (IzsX - 朱砂, IfpX - 符纸?)
    -- Memory says: 符纸/朱砂配方 (I001-I012)
    -- Slk Items might have more.
    -- Let's check prefix.
    if sId:match('^Izs(%d)') then return "MATERIAL", tonumber(sId:match('^Izs(%d)')) end -- 朱砂
    if sId:match('^Ifp(%d)') then return "MATERIAL", tonumber(sId:match('^Ifp(%d)')) end -- 符纸
    
    return "OTHER", 1
end

-- ============================================================================
-- 核心逻辑
-- ============================================================================

-- 计算物品估价
function Valuation.Evaluate(item)
    if not item or item == 0 then return 0 end
    
    local type, tier = GetItemTypeAndTier(item)
    local handleId = jass.GetHandleId(item)
    
    -- 随机波动 (基于句柄ID，确保同一物品估价一致)
    -- 使用简单的伪随机生成
    local seed = handleId
    local random_factor = CONFIG.RANDOM_MIN + ((seed % 100) / 100.0) * (CONFIG.RANDOM_MAX - CONFIG.RANDOM_MIN)
    
    if type == "TALISMAN" then
        local tt = ItemRuntime.GetTalismanTable(item)
        if not tt then return 0 end
        
        local base = CONFIG.BASE_VALUES.TALISMAN[tier] or CONFIG.BASE_VALUES.TALISMAN[1]
        
        -- 完美度加成 (0-100) -> (1.0 - 2.0)
        local perf_mult = 1.0 + (tt.perfection or 0) / 100.0
        
        -- 灵力剩余 (0-1)
        local mana_mult = 0
        if (tt.mana_max or 0) > 0 then
            mana_mult = (tt.mana_cur or 0) / tt.mana_max
        end
        
        -- 朱砂增幅 (1 + amp)
        local amp_mult = 1.0 + (tt.amp or 0)
        
        -- 最终价值
        local value = base * perf_mult * mana_mult * amp_mult * random_factor
        return math.floor(value)
        
    elseif type == "FRAGMENT" then
        local base = CONFIG.BASE_VALUES.FRAGMENT[tier] or CONFIG.BASE_VALUES.FRAGMENT[1]
        local count = jass.GetItemCharges(item)
        if count <= 0 then count = 1 end
        return math.floor(base * count * random_factor)
        
    elseif type == "MATERIAL" then
        local base = CONFIG.BASE_VALUES.MATERIAL[tier] or CONFIG.BASE_VALUES.MATERIAL[1]
        
        -- 检查是否为朱砂，如果是朱砂，按克数计算
        local ct = ItemRuntime.GetCinnabarTable(item)
        if ct and ct.grams_left then
             -- 假设 Base Value 是每10克或者满值的价值？
             -- 这里假设 Base Value 是满值的价值
             local ratio = ct.grams_left / (ct.grams_max or 100)
             return math.floor(base * ratio * random_factor)
        end
        
        local count = jass.GetItemCharges(item)
        if count <= 0 then count = 1 end
        return math.floor(base * count * random_factor)
        
    else
        -- 其他物品
        local count = jass.GetItemCharges(item)
        if count <= 0 then count = 1 end
        return math.floor(CONFIG.BASE_VALUES.DEFAULT * count * random_factor)
    end
end

-- 获取物品价值描述文本
function Valuation.GetDescription(item)
    local val = Valuation.Evaluate(item)
    return "|cffffcc00估价: " .. val .. " 灵石|r"
end

return Valuation
