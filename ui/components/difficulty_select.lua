local Core = require "ui.core"
local Event = require "ui.event"
local japi = require "jass.japi"
local CJ = require "jass.common"
local MonsterSpawner = require "world.monster_spawner"

local M = {}
local FRAME_TAG = "DIFFICULTY_SELECT"

-- 资源路径
local TEX_BG = "nandu\\beijing.tga"
local TEX_N1 = "nandu\\n1.tga"
local TEX_N2 = "nandu\\n2.tga"
local TEX_N3 = "nandu\\n3.tga"
local TEX_N4 = "nandu\\n4.tga"
local TEX_N5 = "nandu\\n5.tga"
local TEX_N6 = "nandu\\n6.tga"

-- 难度配置表
local DIFF_CONFIG = {
    { tex = TEX_N1, val = 1, desc = "难度一：初入仙途" },
    { tex = TEX_N2, val = 2, desc = "难度二：小试牛刀" },
    { tex = TEX_N3, val = 3, desc = "难度三：妖兽横行" },
    { tex = TEX_N4, val = 4, desc = "难度四：魔气滔天" },
    { tex = TEX_N5, val = 5, desc = "难度五：九死一生" },
    { tex = TEX_N6, val = 6, desc = "难度六：大道争锋" },
}

local mainFrame = nil
local isVisible = false
local selectionLocked = false
local submitLocked = false
local syncTrig = nil

-- 广播消息辅助函数
local function broadcast(msg, dur)
    for i = 0, 15 do
        local p = CJ.Player(i)
        if CJ.GetPlayerController(p) == CJ.MAP_CONTROL_USER and 
           CJ.GetPlayerSlotState(p) == CJ.PLAYER_SLOT_STATE_PLAYING then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, dur or 5.0, msg)
        end
    end
end

-- 检查是否为房主（玩家0）
local function isHost()
    return CJ.GetPlayerId(CJ.GetLocalPlayer()) == 0
end

local function isValidDifficulty(val)
    val = tonumber(val)
    return val and val >= 1 and val <= 6
end

function M.submitChoice(val)
    val = tonumber(val)
    if not isValidDifficulty(val) then
        return false
    end
    if not isHost() then
        CJ.DisplayTimedTextToPlayer(CJ.GetLocalPlayer(), 0, 0, 3.0, "|cffff0000仅房主可选择难度|r")
        return false
    end
    if selectionLocked or submitLocked or not japi or not japi.DzSyncData then
        return false
    end
    submitLocked = true
    japi.DzSyncData("DiffSel", tostring(val))
    M.hide()
    return true
end

-- 隐藏界面
function M.hide()
    if mainFrame then
        Core.show(mainFrame, false)
        isVisible = false
        japi.DzFrameShow(mainFrame, false)
    end
end

-- 销毁界面
function M.destroy()
    if syncTrig then
        CJ.DestroyTrigger(syncTrig)
        syncTrig = nil
    end
    if mainFrame then
        japi.DzDestroyFrame(mainFrame)
        mainFrame = nil
    end
end

-- 初始化UI
function M.init()
    if not Core.isJapiAvailable() then return end
    if mainFrame then return end -- 避免重复创建

    local root = Core.getGameUI()
    
    -- 创建主容器（背景）
    mainFrame = Core.createFrameByTag("BACKDROP", "DiffSelect_BG", root, "", 0)
    Core.setSize(mainFrame, 0.26, 0.55) -- 调整尺寸适配6个按钮
    Core.setPoint(mainFrame, Core.POINT_CENTER, root, Core.POINT_CENTER, 0, 0.05)
    Core.setTexture(mainFrame, TEX_BG, 0)
    
    -- 标题
    local title = Core.createFrameByTag("TEXT", "DiffSelect_Title", mainFrame, "", 0)
    Core.setPoint(title, Core.POINT_TOP, mainFrame, Core.POINT_TOP, 0, -0.03)
    Core.setText(title, "|cffffcc00请选择游戏难度|r")
    
    -- 创建6个难度按钮
    local startY = -0.08
    local gapY = 0.070
    
    for i, cfg in ipairs(DIFF_CONFIG) do
        -- 按钮背景（图片）
        local btnIcon = Core.createFrameByTag("BACKDROP", "DiffBtn_Icon_"..i, mainFrame, "", 0)
        Core.setSize(btnIcon, 0.18, 0.060)
        Core.setPoint(btnIcon, Core.POINT_TOP, mainFrame, Core.POINT_TOP, 0, startY - (i-1)*gapY)
        Core.setTexture(btnIcon, cfg.tex, 0)
        
        -- 透明按钮（交互）
        local btn = Core.createFrameByTag("GLUETEXTBUTTON", "DiffBtn_"..i, btnIcon, "", 0)
        japi.DzFrameSetAllPoints(btn, btnIcon)
        
        -- 悬停高亮（利用 Highlight 贴图或缩放/变色）
        -- 这里简单实现：悬停时放大
        Core.bindScript(btn, Core.EVENT_MOUSE_ENTER, function()
            japi.DzFrameSetScale(btnIcon, 1.02)
        end, true)
        
        Core.bindScript(btn, Core.EVENT_MOUSE_LEAVE, function()
            japi.DzFrameSetScale(btnIcon, 1.0)
        end, true)
        
        -- 点击事件
        Core.bindScript(btn, Core.EVENT_CLICK, function()
            M.submitChoice(cfg.val)
        end, false)
    end
    
    -- 仅房主显示，其他玩家隐藏
    if isHost() and not selectionLocked then
        Core.show(mainFrame, true)
        isVisible = true
    else
        Core.show(mainFrame, false)
        isVisible = false
    end
end

-- 注册同步监听（在 main.lua 或 manager.lua 中调用，或在此处自注册）
-- 由于 TriggerRegisterSyncDataEvent 是 JASS 侧的，Lua 需通过 JAPI 或 触发器 注册
function M.registerSyncHandler()
    if syncTrig then
        return
    end
    syncTrig = CJ.CreateTrigger()
    if japi.DzTriggerRegisterSyncData then
        japi.DzTriggerRegisterSyncData(syncTrig, "DiffSel", false)
    end
    
    CJ.TriggerAddAction(syncTrig, function()
        local val = tonumber(japi.DzGetTriggerSyncData())
        if isValidDifficulty(val) and not selectionLocked then
            selectionLocked = true
            submitLocked = true
            -- 执行难度设置逻辑
            MonsterSpawner.SetDifficulty(val)
            -- 难度选择完成后，执行刷怪逻辑
            MonsterSpawner.InitSync()
            MonsterSpawner.SpawnAllTierBossesTwo()
            
            broadcast(string.format("|cffffcc00房主已选择难度：|r%d", val), 5.0)
            
            -- 关闭界面（所有玩家）
            M.hide()
            
            -- 触发下一步：显示英雄选择（需调用 HeroSelect 模块）
            local HeroSelect = require "ui.components.hero_select"
            if HeroSelect then HeroSelect.show() end
        end
    end)
end

return M
