-- ============================================================================
-- 符箓系统 - 数据库
-- Talisman System - Database
-- Author: Trae AI
-- Date: 2026-01-28
-- ============================================================================

local Database = {}

-- 存储所有的符箓模板
-- 格式:
-- {
--     id = "FIRE_BALL",
--     name = "火球术",
--     points = { ... }, -- 归一化点集
--     threshold = 0.75, -- 匹配阈值 (可选)
-- }
Database.Templates = {}

function Database.Add(template)
    if not template.id then
        print("[符箓数据库] 错误：模板缺少ID") -- 中文化提示：模板未提供ID
        return
    end
    -- 兼容：支持在模板上配置冷却字段（单位：秒）；若未提供则默认0（无CD）
    if template.cd and template.cd_sec == nil then -- 若存在旧键cd且未提供cd_sec
        template.cd_sec = tonumber(template.cd) or 0 -- 将旧键cd转换为数值秒
    end
    if template.cd_sec == nil then template.cd_sec = 0 end -- 若仍未定义则使用0
    Database.Templates[template.id] = template
    print("[符箓数据库] 已注册：" .. template.name .. " (" .. template.id .. ")") -- 中文化提示：模板注册完成
end

function Database.Get(id)
    return Database.Templates[id]
end

return Database
