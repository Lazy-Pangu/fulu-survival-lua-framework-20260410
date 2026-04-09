local CJ = require "jass.common"
local japi = require "jass.japi"
local Core = require "ui.core"

local M = {}

-- 获取物品图标路径
-- 优先尝试Blz接口，失败则尝试EX接口，再失败返回默认问号
function M.getItemIcon(itemId)
    local icon
    -- 尝试 BlzGetItemIconPath
    if _G.BlzGetItemIconPath then
        local ok, res = pcall(_G.BlzGetItemIconPath, itemId)
        if ok and res and res ~= "" then return res end
    end
    -- 尝试 EXGetItemDataString (1 = Art)
    if japi.EXGetItemDataString then
        local ok, res = pcall(japi.EXGetItemDataString, itemId, 1)
        if ok and res and res ~= "" then return res end
    end
    -- 默认
    return "ReplaceableTextures\\CommandButtons\\BTNSelectHeroOn.blp"
end

-- 创建带背景的格子
-- parent: 父控件
-- size: 格子大小
-- iconPath: 默认图标（可选）
function M.createSlot(name, parent, size, iconPath)
    local btn = Core.createFrameByTag("BUTTON", name, parent, "ScoreScreenTabButtonTemplate", 0)
    Core.setSize(btn, size, size)
    
    local icon = Core.createFrameByTag("BACKDROP", name.."Icon", btn, "", 0)
    Core.setPoint(icon, Core.POINT_CENTER, btn, Core.POINT_CENTER, 0, 0)
    Core.setSize(icon, size * 0.85, size * 0.85)
    if iconPath then
        local fn = function() japi.DzFrameSetTexture(icon, iconPath, 0) end
        Core.safeCall(fn)
    end
    
    -- 边框/高亮可额外添加
    return { btn = btn, icon = icon }
end

return M
