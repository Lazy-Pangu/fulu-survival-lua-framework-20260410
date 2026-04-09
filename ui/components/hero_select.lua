local Core = require "ui.core"
local japi = require "jass.japi"
local CJ = require "jass.common"
local Event = require "ui.event"
local MallGrant = require "mall.grant_service"
local GuideFlow = require "game.guide_flow"
local Telemetry = require "platform.telemetry"

local M = {}
local FRAME_TAG = "HERO_SELECT"
local mainFrame = nil
local isVisible = false
local SpawnedHero = {}
local HeroPickLocked = {}
local syncTrig = nil

-- 资源路径（假设，或复用难度UI背景）
local TEX_BG = "nandu\\xzyx.tga"
local TEX_BTN_MELEE = "ui\\icon_melee.blp" -- 需补
local TEX_BTN_RANGE = "ui\\icon_range.blp" -- 需补

-- 出生中心逻辑
local function getSpawnCenter()
    local RandomEnv = require "world.random_env"
    if RandomEnv.spawn_point then
        return RandomEnv.spawn_point.x, RandomEnv.spawn_point.y
    end
    -- 降级方案
    local rect = CJ.GetPlayableMapRect()
    if not rect then return 0, 0 end
    local minx = CJ.GetRectMinX(rect)
    local miny = CJ.GetRectMinY(rect)
    local maxx = CJ.GetRectMaxX(rect)
    local maxy = CJ.GetRectMaxY(rect)
    return minx + (maxx - minx) * 0.5, miny + (maxy - miny) * 0.5
end

local function focusHero(p, u)
    if CJ.GetLocalPlayer() == p then
        CJ.SelectUnit(u, true)
        if CJ.PanCameraToTimed then
            CJ.PanCameraToTimed(CJ.GetUnitX(u), CJ.GetUnitY(u), 0.00)
        end
    end
end

local function findExistingHero(p)
    local pid = (CJ.GetPlayerId(p) or 0) + 1
    local hero = SpawnedHero[pid]
    if hero and hero ~= 0 and CJ.GetWidgetLife(hero) > 0 then
        return hero
    end
    local g = CJ.CreateGroup()
    CJ.GroupEnumUnitsOfPlayer(g, p, nil)
    while true do
        local u = CJ.FirstOfGroup(g)
        if not u then
            break
        end
        CJ.GroupRemoveUnit(g, u)
        if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) and CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) > 0 then
            hero = u
            break
        end
    end
    CJ.DestroyGroup(g)
    SpawnedHero[pid] = hero
    return hero
end

-- 创建英雄逻辑
local function spawnHero(p, isMelee)
    local existing = findExistingHero(p)
    if existing then
        focusHero(p, existing)
        return existing
    end
    local base_x, base_y = getSpawnCenter()
    local pid = CJ.GetPlayerId(p)
    
    -- 原始码定义
    local raw = isMelee and (CJ.FourCC and CJ.FourCC('Hme1')) or (CJ.FourCC and CJ.FourCC('Hra1'))
    -- 备用方案（若 FourCC 不可用）
    if not raw then
        local base = isMelee and 'Hme1' or 'Hra1'
        local b1,b2,b3,b4 = string.byte(base,1,4)
        raw = (b1<<24) + (b2<<16) + (b3<<8) + b4
    end

    local col = pid % 4
    local row = math.floor(pid / 4)
    local x = base_x + (col - 1.5) * 160.0
    local y = base_y + (1.5 - row) * 160.0

    local u = CJ.CreateUnit(p, raw, x, y, 0)
    if u and u ~= 0 then
        SpawnedHero[pid + 1] = u
        focusHero(p, u)
        local msg = isMelee and "|cffffcc00近战英雄（风暴熊猫）已就绪|r" or "|cffffcc00远程英雄（火熊猫）已就绪|r"
        CJ.DisplayTimedTextToPlayer(p, 0, 0, 5.0, msg)
        Telemetry.ReportHeroPick(p, isMelee)
        GuideFlow.OnHeroSelected(p)
        MallGrant.OnHeroSelected(p, u)
    end
    return u
end

-- 隐藏界面
function M.hide()
    if mainFrame then
        Core.show(mainFrame, false)
        isVisible = false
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
    if mainFrame then return end

    local root = Core.getGameUI()
    
    -- 主背景
    mainFrame = Core.createFrameByTag("BACKDROP", "HeroSel_BG", root, "", 0)
    Core.setSize(mainFrame, 0.3, 0.2)
    Core.setPoint(mainFrame, Core.POINT_CENTER, root, Core.POINT_CENTER, 0, 0)
    Core.setTexture(mainFrame, TEX_BG, 0) -- 复用背景
    
    -- 标题
    -- local title = Core.createFrameByTag("TEXT", "HeroSel_Title", mainFrame, "", 0)
    -- Core.setPoint(title, Core.POINT_TOP, mainFrame, Core.POINT_TOP, 0, -0.02)
    -- Core.setText(title, "|cffffcc00请选择英雄类型|r")
    
    -- 近战按钮
    local btnMelee = Core.createFrameByTag("GLUETEXTBUTTON", "HeroSel_Melee", mainFrame, "ScriptDialogButton", 0)
    Core.setSize(btnMelee, 0.1, 0.04)
    Core.setPoint(btnMelee, Core.POINT_LEFT, mainFrame, Core.POINT_LEFT, 0.03, 0)
    Core.setText(btnMelee, "近战英雄")
    
    Core.bindScript(btnMelee, Core.EVENT_CLICK, function()
        -- 发送同步数据：选择近战
        japi.DzSyncData("HeroSel", "1")
        M.hide() -- 本地先隐藏
    end, false)
    
    -- 远程按钮
    local btnRange = Core.createFrameByTag("GLUETEXTBUTTON", "HeroSel_Range", mainFrame, "ScriptDialogButton", 0)
    Core.setSize(btnRange, 0.1, 0.04)
    Core.setPoint(btnRange, Core.POINT_RIGHT, mainFrame, Core.POINT_RIGHT, -0.03, 0)
    Core.setText(btnRange, "远程英雄")
    
    Core.bindScript(btnRange, Core.EVENT_CLICK, function()
        -- 发送同步数据：选择远程
        japi.DzSyncData("HeroSel", "2")
        M.hide() -- 本地先隐藏
    end, false)
    
    -- 显示界面
    Core.show(mainFrame, true)
    isVisible = true
end

-- 显示接口（供难度选择后调用）
function M.show()
    if not mainFrame then M.init() end
    Core.show(mainFrame, true)
    isVisible = true
end

-- 注册同步监听
function M.registerSyncHandler()
    if syncTrig then
        return
    end
    syncTrig = CJ.CreateTrigger()
    if japi.DzTriggerRegisterSyncData then
        japi.DzTriggerRegisterSyncData(syncTrig, "HeroSel", false)
    end
    
    CJ.TriggerAddAction(syncTrig, function()
        local p = japi.DzGetTriggerSyncPlayer()
        local data = japi.DzGetTriggerSyncData()
        local pid = (CJ.GetPlayerId(p) or 0) + 1
        
        if not HeroPickLocked[pid] then
            if data == "1" then
                if spawnHero(p, true) then
                    HeroPickLocked[pid] = true
                end
            elseif data == "2" then
                if spawnHero(p, false) then
                    HeroPickLocked[pid] = true
                end
            end
        end
        
        -- 本地玩家若未选则隐藏（防重复点击）
        if p == CJ.GetLocalPlayer() then
            M.hide()
        end
    end)
end

return M
