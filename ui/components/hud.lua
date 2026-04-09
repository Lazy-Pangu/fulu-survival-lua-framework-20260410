local Core = require "ui.core" -- 引入UI底层封装（创建控件、绑定事件等）
local Event = require "ui.event" -- 引入事件总线（本地事件触发与监听）
local jass = require "jass.common"
local japi = require "jass.japi"

local M = {} -- 定义模块导出表
local isDrawing = false -- 本地标记：当前是否处于绘制模式（用于更新按钮文案与行为）

-- 图标资源路径
local ICON_DRAW_NORMAL = "ui\\2-futai.blp"
local ICON_DRAW_CLOSE  = "ui\\2-futai-gb.blp"
local ICON_BAG_NORMAL  = "ui\\2-beibao.blp"
local ICON_BAG_CLOSE   = "ui\\2-beibao-gb.blp"
local ICON_SAVE_NORMAL = "nandu\\sc.tga" -- 存档面板图标（参考难度资源中的“存档”贴图）

function M.init()
    if not Core.isJapiAvailable() then return end -- 若UI扩展不可用则直接返回
    
    local root = Core.getGameUI()
    
    -- 创建一个简单的菜单容器 (右下角)
    local menu = Core.createFrameByTag("FRAME", "TalismanHUD", root, "", 0) -- 创建HUD容器
    Core.setPoint(menu, Core.POINT_BOTTOMRIGHT, root, Core.POINT_BOTTOMRIGHT, -0.0, 0.17) -- 右下角位置
    Core.setSize(menu, 0.1, 0.05) -- 设置容器尺寸
    
    -- ========================================================================
    -- 绘符按钮
    -- ========================================================================
    -- 1. 创建背景图标 (显示层)
    local iconDraw = Core.createFrameByTag("BACKDROP", "HUD_DrawIcon", menu, "", 0)
    Core.setSize(iconDraw, 0.04, 0.04) -- 设置为方形 (4%)
    Core.setPoint(iconDraw, Core.POINT_RIGHT, menu, Core.POINT_RIGHT, -0.01, 0) -- 放置在容器右侧
    japi.DzFrameSetTexture(iconDraw, ICON_DRAW_NORMAL, 0)
    
    -- 2. 创建透明按钮 (交互层)
    local btnDraw = Core.createFrameByTag("GLUETEXTBUTTON", "HUD_DrawBtn", iconDraw, "", 0)
    japi.DzFrameSetAllPoints(btnDraw, iconDraw) -- 覆盖图标

    -- 点击事件
    Core.bindScript(btnDraw, Core.EVENT_CLICK, function() -- 绑定按钮点击事件（异步仅触发本地事件）
        Event.emit("TOGGLE_DRAWING") -- 触发绘制模式开关（进入或安全退出）
    end, false)

    -- 悬停防穿透
    Core.bindScript(btnDraw, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入按钮区域
        Event.emit("UI_MOUSE_OVER", true) -- 发出本地事件标记UI悬停为true
    end, true)
    Core.bindScript(btnDraw, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开按钮区域
        Event.emit("UI_MOUSE_OVER", false) -- 发出本地事件标记UI悬停为false
    end, true)

    -- 监听绘制开始/结束事件以切换图标
    Event.on("DRAW_STATE", function(state) -- 订阅绘制状态事件
        if state == "START" then -- 开始绘制
            isDrawing = true -- 标记处于绘制模式
            japi.DzFrameSetTexture(iconDraw, ICON_DRAW_CLOSE, 0)
        else -- 结束绘制
            isDrawing = false -- 清除标记
            japi.DzFrameSetTexture(iconDraw, ICON_DRAW_NORMAL, 0)
        end
    end)

    -- ========================================================================
    -- 背包按钮
    -- ========================================================================
    -- 1. 创建背景图标 (显示层)
    local iconBag = Core.createFrameByTag("BACKDROP", "HUD_BagIcon", menu, "", 0)
    Core.setSize(iconBag, 0.04, 0.04)
    Core.setPoint(iconBag, Core.POINT_RIGHT, iconDraw, Core.POINT_LEFT, -0.01, 0) -- 放在绘符按钮左侧
    japi.DzFrameSetTexture(iconBag, ICON_BAG_NORMAL, 0)
    
    -- 2. 创建透明按钮 (交互层)
    local btnBag = Core.createFrameByTag("GLUETEXTBUTTON", "HUD_BagBtn", iconBag, "", 0)
    japi.DzFrameSetAllPoints(btnBag, iconBag)

    -- 点击事件
    Core.bindScript(btnBag, Core.EVENT_CLICK, function()
        local Backpack = require "ui.components.backpack"
        Backpack.Toggle(jass.GetLocalPlayer())
    end, false)
    
    -- 悬停防穿透
    Core.bindScript(btnBag, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(btnBag, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)

    -- 监听背包开关事件以切换图标
    Event.on("BACKPACK_STATE", function(isOpen)
        if isOpen then
            japi.DzFrameSetTexture(iconBag, ICON_BAG_CLOSE, 0)
        else
            japi.DzFrameSetTexture(iconBag, ICON_BAG_NORMAL, 0)
        end
    end)

    -- ========================================================================
    -- 存档面板按钮（右上角）
    -- ========================================================================
    -- 1. 创建背景图标 (显示层)
    local iconSave = Core.createFrameByTag("BACKDROP", "HUD_SaveIcon", root, "", 0) -- 创建存档图标背景控件
    Core.setSize(iconSave, 0.040, 0.040) -- 设置图标为方形（4%）
    Core.setPoint(iconSave, Core.POINT_RIGHT, iconBag, Core.POINT_LEFT, -0.01, 0)
    japi.DzFrameSetTexture(iconSave, ICON_SAVE_NORMAL, 0) -- 设置贴图为“存档”图标
    
    -- 2. 创建透明按钮 (交互层)
    local btnSave = Core.createFrameByTag("GLUETEXTBUTTON", "HUD_SaveBtn", iconSave, "", 0) -- 创建透明按钮覆盖图标
    japi.DzFrameSetAllPoints(btnSave, iconSave) -- 使按钮与图标完全重合
    
    -- 3. 点击事件：唤起/关闭存档面板（纯表现，不同步）
    local saveOpen = false -- 本地标记：存档面板是否打开
    Core.bindScript(btnSave, Core.EVENT_CLICK, function() -- 绑定点击事件
        local SavePanel = require "ui.components.save_panel" -- 延迟加载存档面板模块
        saveOpen = not saveOpen -- 切换开关状态
        if saveOpen then -- 若切换为打开
            if SavePanel and SavePanel.show then SavePanel.show(true) end -- 显示存档面板
        else -- 若切换为关闭
            if SavePanel and SavePanel.show then SavePanel.show(false) end -- 隐藏存档面板
        end -- 结束显隐分支
    end, false) -- 使用异步回调（仅本地表现）
    
    -- 4. 悬停防穿透（仅本地表现）
    Core.bindScript(btnSave, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入
        Event.emit("UI_MOUSE_OVER", true) -- 通知UI层当前为悬停（防穿透地点击到场景）
    end, true)
    Core.bindScript(btnSave, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开
        Event.emit("UI_MOUSE_OVER", false) -- 悬停结束
    end, true)
end

-- ============================================================================
-- 热更新适配：修改此文件后自动重载 UI Manager
-- ============================================================================
if package.loaded["ui.manager"] then
    local Manager = require "ui.manager"
    -- 只有当 Manager 已经初始化过才执行重载，避免在系统启动时过早触发
    -- 注意：这里调用 Reload 会销毁所有 UI 并重建
    if Manager.OnReload then 
        print("|cff00ccff[HUD]|r 检测到变更，触发UI管理器重载...")
        Manager.OnReload() 
    end
end

return M
