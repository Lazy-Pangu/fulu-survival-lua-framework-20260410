local Core = require "ui.core"
local japi = require "jass.japi"
local jass = require "jass.common"
local Valuation = require "game.valuation"

local M = {}

local tooltipFrame = nil
local nameText = nil
local descText = nil

-- 初始化 Tooltip UI
function M.init()
    if tooltipFrame then return end
    if not Core.isJapiAvailable() then return end

    local root = Core.getGameUI()
    
    -- 创建背景框
    tooltipFrame = Core.createFrameByTag("BACKDROP", "ItemTooltip", root, "StandardBackground", 0)
    Core.setSize(tooltipFrame, 0.25, 0.15)
    Core.show(tooltipFrame, false) -- 默认隐藏

    -- 物品名称
    nameText = Core.createFrameByTag("TEXT", "ItemTooltipName", tooltipFrame, "", 0)
    Core.setPoint(nameText, Core.POINT_TOPLEFT, tooltipFrame, Core.POINT_TOPLEFT, 0.01, -0.01)
    Core.setSize(nameText, 0.23, 0.02)
    japi.DzFrameSetTextAlignment(nameText, japi.TEXT_ALIGN_LEFT)
    
    -- 物品描述
    descText = Core.createFrameByTag("TEXT", "ItemTooltipDesc", tooltipFrame, "", 0)
    Core.setPoint(descText, Core.POINT_TOPLEFT, nameText, Core.POINT_BOTTOMLEFT, 0.0, -0.005)
    Core.setSize(descText, 0.23, 0.10)
    japi.DzFrameSetTextAlignment(descText, japi.TEXT_ALIGN_TOPLEFT)
end

-- 显示 Tooltip
-- @param data: { itemId = integer, name = string, desc = string, count = integer }
function M.show(data)
    if not tooltipFrame then M.init() end
    if not data then return end

    -- 获取鼠标位置
    -- 注意：JAPI 获取鼠标位置可能需要特定API，或者固定显示在鼠标旁
    -- 这里简单处理：显示在背包左侧或固定位置，或者跟随鼠标（如果有API）
    -- 假设固定在屏幕中央偏右，或者根据调用者传入位置
    -- 为了简单且稳定，我们暂时固定显示在背包面板的左侧
    -- 但为了更好的体验，应该尝试获取鼠标位置。
    -- DzGetMouseFocus? 不，那是获取焦点控件。
    -- 暂时固定位置: (0.5, 0.5) 居中? 不太好。
    -- 既然是背包的Tooltip，通常显示在背包旁边。
    -- 由于没有传入坐标，我们先固定显示在屏幕左侧中间。
    
    Core.setPoint(tooltipFrame, Core.POINT_LEFT, Core.getGameUI(), Core.POINT_LEFT, 0.1, 0.0)

    -- 设置内容
    local name = data.name or jass.GetObjectName(data.itemId)
    local desc = data.desc or jass.GetObjectDescription(data.itemId)
    
    if data.count and data.count > 1 then
        name = name .. " x" .. data.count
    end

    -- 增加估价信息
    local item = data.item -- 假设 Backpack 传递了 item 句柄
    if not item and data.itemId then
         -- 如果没有传递 item 句柄，尝试从 Backpack 查找？
         -- 这里为了简单，我们修改 Backpack 调用 show 的地方传入 item
    end
    
    if item then
        local valDesc = Valuation.GetDescription(item)
        desc = desc .. "\n" .. valDesc
    end

    Core.setText(nameText, "|cffffcc00" .. name .. "|r") -- 设置名称文本（金黄）
    Core.setText(descText, "|cffffffff" .. desc .. "|r") -- 设置描述文本（白色）

    -- 动态高度自适应：根据描述的行数调整 tooltip 高度，容纳更多词条而不截断
    local lineCount = 1 -- 初始化行数为1（至少一行）
    do
        local _, n = string.gsub(desc or "", "\n", "\n") -- 统计换行符数量（返回替换次数）
        lineCount = (n or 0) + 1 -- 行数=换行数+1
    end
    local baseNameH = 0.03 -- 名称区域高度（经验值）
    local perLineH = 0.012 -- 每行描述所需高度（经验值）
    local padding = 0.02 -- 上下边距（经验值）
    local descH = math.max(0.06, math.min(0.40, lineCount * perLineH)) -- 描述区域高度：限制在[0.06, 0.40]
    local frameH = baseNameH + descH + padding -- 框体总高度：名称+描述+边距
    Core.setSize(descText, 0.23, descH) -- 设置描述文本控件大小（宽固定，高动态）
    Core.setSize(tooltipFrame, 0.25, frameH) -- 设置整个Tooltip框体高度（宽固定，高动态）

    Core.show(tooltipFrame, true) -- 显示Tooltip框体
end

-- 隐藏 Tooltip
function M.hide()
    if tooltipFrame then
        Core.show(tooltipFrame, false)
    end
end

return M
