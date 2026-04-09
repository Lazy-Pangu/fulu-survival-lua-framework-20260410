
-- 符箓生存地图lua框架/ui/components/backpack.lua
-- 背包与堆叠系统移植 (1:1 JASS还原)

local Core = require "ui.core"
local Event = require "ui.event"
local jass = require "jass.common"
local japi = require "jass.japi"
local ItemRuntime = require "item_runtime"
local utils = require "ui.utils"
local Tooltip = require "ui.components.tooltip"
local Valuation = require "game.valuation"

-- Native Mappings
local GetLocalPlayer = jass.GetLocalPlayer
local GetPlayerId = jass.GetPlayerId
local CreateGroup = jass.CreateGroup
local CreateTrigger = jass.CreateTrigger
local TriggerAddAction = jass.TriggerAddAction
local GetManipulatingUnit = jass.GetManipulatingUnit
local GetManipulatedItem = jass.GetManipulatedItem
local IsUnitInGroup = jass.IsUnitInGroup
local GetOwningPlayer = jass.GetOwningPlayer
local GetItemType = jass.GetItemType
local GetItemTypeId = jass.GetItemTypeId
local GetItemCharges = jass.GetItemCharges
local SetItemCharges = jass.SetItemCharges
local RemoveItem = jass.RemoveItem
local UnitItemInSlot = jass.UnitItemInSlot
local SetItemPosition = jass.SetItemPosition
local SetItemVisible = jass.SetItemVisible
local GetWidgetLife = jass.GetWidgetLife
local DisplayTextToPlayer = jass.DisplayTextToPlayer
local Player = jass.Player
local TriggerRegisterPlayerUnitEvent = jass.TriggerRegisterPlayerUnitEvent
local FourCC = jass.FourCC or function(s)
    local b1 = string.byte(s,1)
    local b2 = string.byte(s,2)
    local b3 = string.byte(s,3)
    local b4 = string.byte(s,4)
    return b1*16777216 + b2*65536 + b3*256 + b4
end
local ForGroup = jass.ForGroup
local GetEnumUnit = jass.GetEnumUnit
local GetUnitX = jass.GetUnitX
local GetUnitY = jass.GetUnitY
local UnitAddItem = jass.UnitAddItem
local GetHandleId = jass.GetHandleId

local DzFrameSetText = japi.DzFrameSetText
local DzFrameShow = japi.DzFrameShow
local DzFrameSetTexture = japi.DzFrameSetTexture
local DzSyncData = japi.DzSyncData
local DzTriggerRegisterSyncData = japi.DzTriggerRegisterSyncData
local DzGetTriggerSyncData = japi.DzGetTriggerSyncData
local DzGetTriggerSyncPrefix = japi.DzGetTriggerSyncPrefix
local DzGetTriggerSyncPlayer = japi.DzGetTriggerSyncPlayer

local ITEM_TYPE_CHARGED = jass.ITEM_TYPE_CHARGED
local ITEM_TYPE_PERMANENT = jass.ITEM_TYPE_PERMANENT
local EVENT_PLAYER_UNIT_PICKUP_ITEM = jass.EVENT_PLAYER_UNIT_PICKUP_ITEM

local Backpack = {}
local SuppressNativeTooltip

-- ===========================================================================
-- 全局变量定义 (对应JASS中的全局变量)
-- ===========================================================================
IsOpenBag = {}          -- [player_id] -> boolean (背包是否打开)
N_back = 0              -- 整数 (背包最大页数，JASS中默认为0，逻辑中似乎动态增加或无限制)
suoyouren = nil         -- 单位组 (物品栏主/所有能捡东西的人)
UI_BACK = {}            -- Frame数组 (UI控件)
UI_x = {}               -- 实数数组 (背包位置X)
UI_y = {}               -- 实数数组 (背包位置Y)
wp = nil                -- 物品 (空物品栏占位/临时变量)
YR_yingxiong = {}       -- 单位数组 (英雄)

-- 说明面板悬停状态（仅本地表现，避免不同步）
Backpack.CurrentHoverItem = nil -- 当前鼠标悬停的物品句柄（用于在服务器扣材后刷新说明文本）
Backpack.CurrentHoverPosType = nil -- 当前说明面板位置类型（2=背包，3=物品栏，nil/0=跟随鼠标）

-- ===========================================================================
-- 内部数据存储 (替代YDWE哈希表)
-- Structure: BackpackData[player_id][category][page][slot] = item_handle
-- Category: 1=装备(Equip), 2=材料(Material), 3=消耗品(Consumable)
-- ===========================================================================
local BackpackData = {}

-- 玩家当前查看的页数
local PlayerCurrentPage = {} -- [player_id] -> int
-- 玩家当前查看的分类
local PlayerCurrentCategory = {} -- [player_id] -> int (1, 2, 3)

-- 常量
local MAX_SLOTS_PER_PAGE = 16
local ITEM_TYPE_EQUIPMENT = 1 -- 对应 "装备"
local ITEM_TYPE_MATERIAL = 2  -- 对应 "材料"
local ITEM_TYPE_CONSUMABLE = 3 -- 对应 "消耗品/堆叠物"（多数符纸/朱砂为带次数物品）

local function GetItemIconPath(itemTypeId)
    return utils.getItemIcon(itemTypeId)
end

local PlayerMainUnit = {}

-- 物品栏6格冷却遮罩UI帧与状态（仅本地表现）
local ItemBarCD = { frames = {}, timers = {}, running = {} } -- 存储每个格位的遮罩Frame、计时器与运行标记
local CDTexturesLoaded = false -- 标记：是否已尝试加载cd贴图的toc（避免重复加载）


-- 屏幕居中冷却遮罩UI帧与状态（仅本地表现）
local CenterCD = { frame = 0, text = 0, timer = nil, running = false } -- 定义中心冷却遮罩的句柄与运行状态（frame/text/timer/running）

local function EnsureItemBarCooldownFrame(slot)
    local key = tonumber(slot) or 0
    if ItemBarCD.frames[key] and ItemBarCD.frames[key].frame and ItemBarCD.frames[key].frame ~= 0 then
        return ItemBarCD.frames[key]
    end
    local btn = (japi and japi.DzFrameGetItemBarButton) and japi.DzFrameGetItemBarButton(key) or 0
    if not btn or btn == 0 then
        return nil
    end
    local root = (japi and japi.DzGetGameUI) and japi.DzGetGameUI() or 0
    local frame = japi.DzCreateFrameByTagName("BACKDROP", "ItemBarCDBackdrop" .. tostring(key), root, "template", 0)
    japi.DzFrameSetAllPoints(frame, btn)
    japi.DzFrameSetPriority(frame, 9999)
    japi.DzFrameShow(frame, false)
    local text = japi.DzCreateFrameByTagName("TEXT", "ItemBarCDText" .. tostring(key), frame, "template", 0)
    japi.DzFrameSetAllPoints(text, frame)
    japi.DzFrameSetText(text, "")
    pcall(function() japi.DzFrameSetFont(text, "war3mapImported\\fonts.ttf", 0.011, 0) end)
    ItemBarCD.frames[key] = { frame = frame, text = text }
    return ItemBarCD.frames[key]
end

local function StartItemBarCooldownLocal(seconds, slot)
    local key = math.max(0, math.min(5, tonumber(slot) or 0))
    local dur = math.max(0.0, tonumber(seconds) or 0.0)
    if dur <= 0.0 then
        return
    end
    local rec = EnsureItemBarCooldownFrame(key)
    if not rec or not rec.frame or rec.frame == 0 then
        return
    end
    if ItemBarCD.running[key] and ItemBarCD.timers[key] then
        jass.PauseTimer(ItemBarCD.timers[key])
        ItemBarCD.running[key] = false
    end
    local steps = 60
    local interval = math.max(0.01, dur / steps)
    local idx = 0
    japi.DzFrameShow(rec.frame, true)
    japi.DzFrameSetTexture(rec.frame, string.format("cd\\%02d.blp", idx), 0)
    if rec.text and rec.text ~= 0 then
        japi.DzFrameSetText(rec.text, tostring(math.ceil(dur)))
    end
    local t = jass.CreateTimer()
    ItemBarCD.timers[key] = t
    ItemBarCD.running[key] = true
    jass.TimerStart(t, interval, true, function()
        idx = idx + 1
        local remain = math.max(0, math.ceil(dur - idx * interval))
        if rec.text and rec.text ~= 0 then
            japi.DzFrameSetText(rec.text, remain > 0 and tostring(remain) or "")
        end
        if idx >= steps then
            jass.PauseTimer(t)
            ItemBarCD.running[key] = false
            japi.DzFrameShow(rec.frame, false)
            if rec.text and rec.text ~= 0 then
                japi.DzFrameSetText(rec.text, "")
            end
            return
        end
        japi.DzFrameSetTexture(rec.frame, string.format("cd\\%02d.blp", idx), 0)
    end)
end

-- 创建或获取“屏幕正中间”的冷却遮罩与数字文本（覆盖到指定区域）
local function EnsureCenterCooldownFrame()
    if CenterCD.frame and CenterCD.frame ~= 0 then return CenterCD.frame end -- 若已存在遮罩Frame则直接返回（避免重复创建）
    local root = (japi and japi.DzGetGameUI) and japi.DzGetGameUI() or 0 -- 读取游戏UI根节点（失败则使用0作为父级）
    local f = japi.DzCreateFrameByTagName("BACKDROP", "CenterCDBackdrop", root, "template", 0) -- 创建居中遮罩的背景贴图控件（BACKDROP）
    japi.DzFrameSetSize(f, 0.03, 0.03) -- 设置遮罩尺寸为0.20x0.20（可根据美术需求调整大小）
    japi.DzFrameSetAbsolutePoint(f, Core.POINT_CENTER, 0.40, 0.30) -- 将遮罩定位到屏幕正中间（坐标0.40,0.30）
    japi.DzFrameSetPriority(f, 9999) -- 设置较高的显示优先级，避免被其他UI覆盖
    japi.DzFrameShow(f, false) -- 初始隐藏遮罩（播放时再显示）
    local t = japi.DzCreateFrameByTagName("TEXT", "CenterCDText", f, "template", 0) -- 创建居中显示的数字文本控件（TEXT）
    japi.DzFrameSetAllPoints(t, f) -- 将文本控件锚定到遮罩背景的所有点（完全覆盖）
    japi.DzFrameSetText(t, "") -- 初始文本为空（播放时更新为剩余秒数）
    pcall(function() japi.DzFrameSetFont(t, "Fonts\\ARKai_C.ttf", 0.024, 0) end) -- 尝试设置中文字体与字号（容错防止接口不存在）
    CenterCD.frame = f -- 记录遮罩背景的Frame句柄（便于后续复用）
    CenterCD.text = t -- 记录数字文本的Frame句柄（用于更新倒计时数字）
    return f -- 返回创建的遮罩背景句柄（供调用方使用）
end

-- 启动“屏幕中心”的本地冷却遮罩动画（播放cd贴图并显示倒计时数字）
local function StartCenterCooldownLocal(seconds, slot)
    local dur = math.max(0.0, tonumber(seconds) or 0.0)
    if dur <= 0.0 then return end
    local frame = EnsureCenterCooldownFrame()
    if not frame or frame == 0 then return end
    local btn = (japi and japi.DzFrameGetItemBarButton) and japi.DzFrameGetItemBarButton(tonumber(slot) or 0) or 0
    if btn and btn ~= 0 then
        pcall(japi.DzOriginalUIAutoResetPoint, false)
        pcall(japi.DzFrameClearAllPoints, frame)
        Core.setPoint(frame, Core.POINT_CENTER, btn, Core.POINT_CENTER, 0.0, 0.0)
        japi.DzFrameSetSize(frame, 0.0327, 0.0342)
    else
        japi.DzFrameSetAbsolutePoint(frame, Core.POINT_CENTER, 0.40, 0.30)
        japi.DzFrameSetSize(frame, 0.06, 0.06)
    end
    if CenterCD.running and CenterCD.timer then jass.PauseTimer(CenterCD.timer) CenterCD.running = false end
    local steps = 60
    local interval = math.max(0.01, dur / steps)
    local idx = 0
    japi.DzFrameShow(frame, true)
    japi.DzFrameSetTexture(frame, string.format("cd\\%02d.blp", idx), 0)
    if CenterCD.text and CenterCD.text ~= 0 then japi.DzFrameSetText(CenterCD.text, tostring(math.ceil(dur))) end
    local t = jass.CreateTimer()
    CenterCD.timer = t
    CenterCD.running = true
    jass.TimerStart(t, interval, true, function()
        idx = idx + 1
        local remain = math.max(0, math.ceil(dur - idx * interval))
        if CenterCD.text and CenterCD.text ~= 0 then japi.DzFrameSetText(CenterCD.text, tostring(remain)) end
        if idx >= steps then
            jass.PauseTimer(t)
            CenterCD.running = false
            japi.DzFrameShow(frame, false)
            if CenterCD.text and CenterCD.text ~= 0 then japi.DzFrameSetText(CenterCD.text, "") end
            return
        end
        japi.DzFrameSetTexture(frame, string.format("cd\\%02d.blp", idx), 0)
    end)
end

-- 导出：启动屏幕中心冷却遮罩（供外部模块调用，纯本地表现）
function Backpack.StartCenterCooldown(seconds, slot)
    StartCenterCooldownLocal(seconds, slot)
end

-- ===========================================================================
-- 工具函数
-- ===========================================================================

-- 说明面板位置配置 (X, Y 为屏幕绝对坐标，左下角为0,0，范围0.0~0.8/0.6)
-- 请根据实际游戏画面调整这些坐标
Backpack.POS_DRAWING  = { x = 0.19, y = 0.50, point = Core.POINT_TOPLEFT } -- 绘符台唤起位置
Backpack.POS_BACKPACK = { x = 0.665, y = 0.560, point = Core.POINT_TOPLEFT } -- 背包唤起位置 (X=0.665紧贴背包右侧，Y上移以容纳长文本)
Backpack.POS_ITEMBAR  = { x = 0.590, y = 0.170, point = Core.POINT_BOTTOMLEFT } -- 物品栏唤起位置 (X保持0.590，改为底部锚点向上生长)

-- 获取玩家ID (1-based for Lua tables)
local function GetPID(player)
    return GetPlayerId(player) + 1
end

-- 获取物品数据 (模拟 YDWEGetItemByString)
local function GetBackpackItem(player, category, page, slot)
    local pid = GetPID(player)
    if not BackpackData[pid] then BackpackData[pid] = {} end
    if not BackpackData[pid][category] then BackpackData[pid][category] = {} end
    if not BackpackData[pid][category][page] then BackpackData[pid][category][page] = {} end
    return BackpackData[pid][category][page][slot]
end

-- 保存物品数据 (模拟 YDWESaveItemByString)
local function SetBackpackItem(player, category, page, slot, item)
    local pid = GetPID(player)
    if not BackpackData[pid] then BackpackData[pid] = {} end
    if not BackpackData[pid][category] then BackpackData[pid][category] = {} end
    if not BackpackData[pid][category][page] then BackpackData[pid][category][page] = {} end
    BackpackData[pid][category][page][slot] = item
end

-- 初始化玩家数据
local function InitPlayerData(player)
    local pid = GetPID(player)
    if not PlayerCurrentPage[pid] then PlayerCurrentPage[pid] = 1 end
    if not PlayerCurrentCategory[pid] then PlayerCurrentCategory[pid] = 1 end
    if IsOpenBag[pid] == nil then IsOpenBag[pid] = false end
end

local function NormalizePage(page)
    local maxPage = math.max(1, tonumber(N_back) or 1)
    page = tonumber(page) or 1
    if page < 1 then
        return maxPage
    end
    if page > maxPage then
        return 1
    end
    return page
end

-- 刷新UI (对应 Trig_LuaBag_Func022Func009Conditions)
local function UpdateBackpackUI(player)
    if GetLocalPlayer() ~= player then return end
    
    local pid = GetPID(player)
    local page = PlayerCurrentPage[pid] or 1
    local category = PlayerCurrentCategory[pid] or 1
    
    -- 更新页数显示
    -- DzFrameSetText(udg_UI_BACK[801], page .. "-" .. N_back)
    -- 注意：JASS中使用了 801 作为页码显示的索引，这里假设 UI_BACK 已经被正确初始化
    if UI_BACK[801] then
        DzFrameSetText(UI_BACK[801], page .. "-" .. N_back)
    end

    -- 更新分类按钮高亮 (对应 ydul_C loop)
    for i = 1, 3 do
        if UI_BACK[502 + i] then
            DzFrameShow(UI_BACK[502 + i], i == category)
        end
    end

    -- 更新16个格子
    for i = 1, 16 do
        local item = GetBackpackItem(player, category, page, i)
        local frameIdx = i -- 假设格子索引是 1-16
        
        if UI_BACK[frameIdx] then
            if item and item ~= 0 and GetWidgetLife(item) > 0 then 
                local typeId = GetItemTypeId(item)
                -- 设置图标
                local icon = GetItemIconPath(typeId) 
                DzFrameSetTexture(UI_BACK[frameIdx], icon, 0)
                DzFrameShow(UI_BACK[frameIdx], true) -- 显示图标
                
                -- 更新叠加数量
                if UI_BACK[300 + frameIdx] then
                    if GetItemType(item) == ITEM_TYPE_CHARGED then
                        local charges = GetItemCharges(item)
                        DzFrameSetText(UI_BACK[300 + frameIdx], tostring(charges))
                        DzFrameShow(UI_BACK[300 + frameIdx], true)
                    else
                        DzFrameShow(UI_BACK[300 + frameIdx], false)
                    end
                end
            else
                local art = japi.EXGetItemDataString and japi.EXGetItemDataString(GetItemTypeId(wp or 0), 1) or "ReplaceableTextures\\CommandButtons\\BTNSelectHeroOn.blp"
                DzFrameSetTexture(UI_BACK[frameIdx], art, 0)
                DzFrameShow(UI_BACK[frameIdx], true)
                if UI_BACK[300 + frameIdx] then
                    DzFrameShow(UI_BACK[300 + frameIdx], false)
                end
            end
        end
    end
end

-- ===========================================================================
-- 核心逻辑: 物品堆叠 (duidie.j)
-- ===========================================================================
local function StackItem(unit, item)
    -- 注意：GetItemType 返回的是 handle (itemtype)，需要正确比较
    -- ITEM_TYPE_CHARGED 是 jass.common.ITEM_TYPE_CHARGED
    if GetItemType(item) ~= ITEM_TYPE_CHARGED then 
        -- print("[Backpack] Not a charged item")
        return false 
    end
    
    local typeId = GetItemTypeId(item)
    -- print("[Backpack] Stacking check for typeId: " .. typeId)
    
    for i = 0, 5 do
        local slotItem = UnitItemInSlot(unit, i)
        if slotItem ~= item and slotItem ~= nil and slotItem ~= 0 and GetItemTypeId(slotItem) == typeId then
            local newCharges = GetItemCharges(item) + GetItemCharges(slotItem)
            SetItemCharges(slotItem, newCharges)
            print("【背包】已合并叠加次数：" .. newCharges)
            RemoveItem(item)
            return true -- Stacked and removed
        end
    end
    return false
end

-- ===========================================================================
-- 核心逻辑: 拾取物品进背包 (beibao.j - Trig_LuaBag_Func026Conditions)
-- ===========================================================================
local function PickupItem(unit, item)
    if not IsUnitInGroup(unit, suoyouren) then return end
    
    local player = GetOwningPlayer(unit)
    local pid = GetPID(player)
    
    -- 尝试堆叠
    if StackItem(unit, item) then return end
    
    -- 判断是否应该自动进入背包
    -- JASS逻辑: 如果物品是 PERMANENT 或者 背包已打开? 
    -- JASS逻辑似乎是: 如果物品是某种类型，或者背包满了，或者...
    -- 让我们仔细看JASS:
    -- if ItemType == PERMANENT then loop 1-16 check if slot empty...
    
    -- 简化逻辑 (1:1 还原意图):
    -- 如果身上满了，或者物品是特定类型，放入背包
    
    -- 这里我们假设所有捡起的物品，如果身上放不下，或者属于"材料"，就进背包
    -- 但JASS代码显示它会遍历背包页
    
    local itemType = GetItemType(item) -- 读取物品类型枚举（Charged/永久等）
    local category = 1 -- 默认装备（后续根据类型与ID前缀调整）
    
    -- 根据JASS逻辑推断分类
    -- "wpl" == 2 implies Material. 
    -- 简单的分类规则:
    if itemType == ITEM_TYPE_CHARGED then
        category = 3 -- 消耗品/堆叠物
    elseif itemType == ITEM_TYPE_PERMANENT then
        category = 1 -- 装备
    else
        category = 2 -- 材料?
    end
    -- 特例：符箓(Ifm1-6)必须归类为“装备”，即使物编类型为Charged
    do
        local itemTypeId = GetItemTypeId(item) -- 读取物品类型ID（用于前缀判定）
        local sid = (function(id) -- 局部：整数ID转四字符字符串（高字节在前）
            local s = '' -- 初始化结果字符串
            for i = 1, 4 do -- 循环四次拼接字符
                local c = id % 256 -- 取最低8位
                s = string.char(c) .. s -- 追加到前部（确保高字节在前）
                id = math.floor(id / 256) -- 右移8位
            end -- 结束循环
            return s -- 返回四字符字符串
        end)(itemTypeId) -- 调用转换函数
        if sid:match('^Ifm%d') then -- 若为符箓ID前缀
            category = ITEM_TYPE_EQUIPMENT -- 强制归入“装备”页（满足“装备栏生效”的设计）
        end
    end
    
    -- JASS中似乎对 Charged 物品有特殊的堆叠进背包逻辑
    -- 这里实现: 寻找背包中的空位或堆叠位
    
    -- 查找背包中的堆叠位 (仅限Charged)
    if itemType == ITEM_TYPE_CHARGED then
        -- 遍历所有页? JASS限制了只在当前页或特定范围?
        -- JASS循环: 101-116 (Page + offset?)
        -- 我们遍历当前分类的所有页
        local page = PlayerCurrentPage[pid] or 1
        
        -- 先尝试堆叠进背包
        for p = 1, N_back + 1 do -- 假设最多 N_back 页
            for i = 1, 16 do
                local slotItem = GetBackpackItem(player, category, p, i)
                if slotItem and GetItemTypeId(slotItem) == GetItemTypeId(item) then
                    -- 堆叠
                    local charges = GetItemCharges(item) + GetItemCharges(slotItem)
                    SetItemCharges(slotItem, charges)
                    RemoveItem(item) -- 移除地面/身上的物品
                    UpdateBackpackUI(player)
                    return
                end
            end
        end
    end
    
    -- 如果没堆叠，找空位
    for p = 1, N_back + 1 do
        for i = 1, 16 do
            local slotItem = GetBackpackItem(player, category, p, i)
            -- 检查 slotItem 是否为 nil 或 0 或 已经移除
            if not slotItem or slotItem == 0 or GetWidgetLife(slotItem) <= 0 then -- 空位
                print("【背包】找到空位：页" .. p .. " 格" .. i)
                -- 放入背包
                SetBackpackItem(player, category, p, i, item)
                SetItemPosition(item, 0, 0)
                SetItemVisible(item, false)
                
                UpdateBackpackUI(player)
                return
            end
        end
    end
    
    -- 背包满了
    DisplayTextToPlayer(player, 0, 0, "背包已满！")
end

-- ===========================================================================
-- UI 创建逻辑
-- ===========================================================================
local function CreateUI()
    if not Core.isJapiAvailable() then 
        print("【背包】未检测到JAPI，跳过UI创建")
        return 
    end
    local root = Core.getGameUI()
    print("【背包】正在创建UI...")

    UI_BACK[0] = japi.DzCreateFrameByTagName("BACKDROP", "HEROBEIJING", root, "template", 0)
    japi.DzFrameSetAbsolutePoint(UI_BACK[0], Core.POINT_BOTTOMLEFT, UI_x[1] or 0.51, UI_y[1] or 0.25)
    japi.DzFrameSetSize(UI_BACK[0], 0.15, 0.21)
    japi.DzFrameSetTexture(UI_BACK[0], "war3mapImported\\beibao.tga", 0)
    japi.DzFrameShow(UI_BACK[0], false)

    -- [修复] 创建背包背景的透明命中层，防止绘制穿透
    local backHit = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "BackpackHit", UI_BACK[0], "template", 0)
    japi.DzFrameSetAllPoints(backHit, UI_BACK[0])
    -- 绑定鼠标进出事件
    Core.bindScript(backHit, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(backHit, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)

    UI_BACK[801] = japi.DzCreateFrameByTagName("TEXT", "HEROBEIJING", UI_BACK[0], "template", 0)
    japi.DzFrameSetSize(UI_BACK[801], 0.01, 0.01)
    japi.DzFrameSetPoint(UI_BACK[801], Core.POINT_BOTTOMLEFT, UI_BACK[0], Core.POINT_BOTTOMLEFT, 0.1206, 0.1925)
    japi.DzFrameSetFont(UI_BACK[801], "war3mapImported\\fonts.ttf", 0.01, 0)
    japi.DzFrameSetText(UI_BACK[801], tostring((PlayerCurrentPage[1] or 1)) .. "-" .. tostring(N_back))

    -- [移除] 初始创建说明面板的代码，改为由 RebuildTooltipFrames 统一管理
    -- UI_BACK[51] = japi.DzCreateFrameByTagName("BACKDROP", "HEROBEIJING", root, "template", 0)
    -- ... (UI_BACK[52] 等)
    
    for A = 0, 3 do
        for B = 1, 4 do
            local idx = B + A * 4
            UI_BACK[idx] = japi.DzCreateFrameByTagName("BACKDROP", "HEROBEIJING", UI_BACK[0], "template", 0)
            japi.DzFrameSetSize(UI_BACK[idx], 0.0327, 0.0342)
            local ox = (-0.029 + 0.0358 * B)
            local oy = (0.1531 - 0.0400 * A)
            japi.DzFrameSetPoint(UI_BACK[idx], Core.POINT_BOTTOMLEFT, UI_BACK[0], Core.POINT_BOTTOMLEFT, ox, oy)
            local art = japi.EXGetItemDataString and japi.EXGetItemDataString(GetItemTypeId(wp or 0), 1) or "ReplaceableTextures\\CommandButtons\\BTNSelectHeroOn.blp"
            japi.DzFrameSetTexture(UI_BACK[idx], art, 0)

            UI_BACK[300 + idx] = japi.DzCreateFrameByTagName("TEXT", "HEROBEIJING", UI_BACK[idx], "template", 0)
            japi.DzFrameSetSize(UI_BACK[300 + idx], 0.01, 0.01)
            japi.DzFrameSetPoint(UI_BACK[300 + idx], Core.POINT_BOTTOMRIGHT, UI_BACK[idx], Core.POINT_BOTTOMRIGHT, 0.00, 0.00)
            japi.DzFrameSetFont(UI_BACK[300 + idx], "war3mapImported\\fonts.ttf", 0.01, 0)
            japi.DzFrameSetText(UI_BACK[300 + idx], "1")
            japi.DzFrameShow(UI_BACK[300 + idx], false)
        end
    end

    for i = 0, 2 do
        UI_BACK[500 + i] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "HEROBEIJING", UI_BACK[0], "template", 0)
        japi.DzFrameSetPoint(UI_BACK[500 + i], Core.POINT_BOTTOMLEFT, UI_BACK[0], Core.POINT_BOTTOMLEFT, (0.0027 + 0.032 * i), 0.0049)
        japi.DzFrameSetSize(UI_BACK[500 + i], 0.0303, 0.018)

        UI_BACK[503 + i] = japi.DzCreateFrameByTagName("SPRITE", "HEROBEIJING", UI_BACK[0], "template", 0)
        japi.DzFrameSetModel(UI_BACK[503 + i], "shandong.mdx", 0, 0)
        japi.DzFrameSetAllPoints(UI_BACK[503 + i], UI_BACK[500 + i])

        Core.bindScript(UI_BACK[500 + i], Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
        Core.bindScript(UI_BACK[500 + i], Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)

        Core.bindScript(UI_BACK[500 + i], Core.EVENT_CLICK, function()
            local player = GetLocalPlayer()
            local pid = GetPID(player)
            local cat = i + 1
            PlayerCurrentCategory[pid] = cat
            PlayerCurrentPage[pid] = 1
            UpdateBackpackUI(player)
        end, false)
    end

    japi.DzFrameShow(UI_BACK[504], false)
    japi.DzFrameShow(UI_BACK[505], false)

    UI_BACK[806] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "HEROBEIJING", UI_BACK[0], "template", 0)
    japi.DzFrameSetPoint(UI_BACK[806], Core.POINT_BOTTOMLEFT, UI_BACK[0], Core.POINT_BOTTOMLEFT, 0.1046, 0.0049)
    japi.DzFrameSetSize(UI_BACK[806], 0.0303, 0.018)
    Core.bindScript(UI_BACK[806], Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(UI_BACK[806], Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)
    Core.bindScript(UI_BACK[806], Core.EVENT_CLICK, function()
        Backpack.Toggle(GetLocalPlayer())
    end, false)

    UI_BACK[802] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "HEROBEIJING", UI_BACK[0], "template", 0)
    japi.DzFrameSetSize(UI_BACK[802], 0.01, 0.01)
    japi.DzFrameSetPoint(UI_BACK[802], Core.POINT_BOTTOMLEFT, UI_BACK[801], Core.POINT_BOTTOMLEFT, -0.0073, 0.00)
    Core.bindScript(UI_BACK[802], Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(UI_BACK[802], Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)
    Core.bindScript(UI_BACK[802], Core.EVENT_CLICK, function()
        local player = GetLocalPlayer()
        local pid = GetPID(player)
        PlayerCurrentPage[pid] = NormalizePage((PlayerCurrentPage[pid] or 1) - 1)
        UpdateBackpackUI(player)
    end, false)

    UI_BACK[803] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "HEROBEIJING", UI_BACK[0], "template", 0)
    japi.DzFrameSetSize(UI_BACK[803], 0.01, 0.01)
    japi.DzFrameSetPoint(UI_BACK[803], Core.POINT_BOTTOMLEFT, UI_BACK[801], Core.POINT_BOTTOMLEFT, 0.0087, 0.00)
    Core.bindScript(UI_BACK[803], Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(UI_BACK[803], Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)
    Core.bindScript(UI_BACK[803], Core.EVENT_CLICK, function()
        local player = GetLocalPlayer()
        local pid = GetPID(player)
        PlayerCurrentPage[pid] = NormalizePage((PlayerCurrentPage[pid] or 1) + 1)
        UpdateBackpackUI(player)
    end, false)

    Backpack.MainPanel = UI_BACK[0]

    for i = 1, 16 do
        UI_BACK[100 + i] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "HEROBEIJING", UI_BACK[0], "template", 0)
        japi.DzFrameSetSize(UI_BACK[100 + i], 0.0327, 0.0342)
        japi.DzFrameSetAllPoints(UI_BACK[100 + i], UI_BACK[i])

        Core.bindScript(UI_BACK[100 + i], Core.EVENT_MOUSE_ENTER, function()
            Event.emit("UI_MOUSE_OVER", true)
            SuppressNativeTooltip()
            local p = GetLocalPlayer()
            local pid = GetPID(p)
            local page = PlayerCurrentPage[pid] or 1
            local category = PlayerCurrentCategory[pid] or 1
            local it = GetBackpackItem(p, category, page, i)
            if it and it ~= 0 and GetWidgetLife(it) > 0 then
                Backpack.CurrentHoverItem = it -- 记录当前悬停物品句柄（用于后续说明刷新）
                Backpack.CurrentHoverPosType = 2 -- 记录说明面板位置类型为背包页
                local itemId = GetItemTypeId(it)
                local name = ""
                local desc = ""
                
                -- 尝试获取动态Tooltip
                local dName, dDesc = ItemRuntime.GetTooltip(it)
                if dName then name = dName end
                if dDesc then desc = dDesc end
                
                if (name == "" or desc == "") and japi.EXGetItemDataString then
                    local ok1, val1 = pcall(japi.EXGetItemDataString, itemId, 4)
                    if ok1 and val1 and name == "" then name = val1 end
                    local ok2, val2 = pcall(japi.EXGetItemDataString, itemId, 3)
                    if ok2 and val2 and desc == "" then desc = val2 end
                end
                local charges = (GetItemType(it) == ITEM_TYPE_CHARGED) and GetItemCharges(it) or 1
                
                -- 使用统一的 ShowTooltipPanel 接口，并指定位置类型为 2 (背包)
                local fullDesc = (desc or "")
                if charges > 1 then
                    name = (name or "") .. "\n数量:" .. tostring(charges)
                end
                
                -- 增加估价信息
                local valDesc = Valuation.GetDescription(it)
                fullDesc = fullDesc .. "\n" .. valDesc
                
                Backpack.ShowTooltipPanel(name, fullDesc, 2)
            else
                Backpack.HideTooltipPanel()
            end
        end, true)

        Core.bindScript(UI_BACK[100 + i], Core.EVENT_MOUSE_LEAVE, function()
            Event.emit("UI_MOUSE_OVER", false)
            Backpack.CurrentHoverItem = nil -- 鼠标移出时清空当前悬停物品句柄（防止后续误刷新）
            Backpack.CurrentHoverPosType = nil -- 清空说明面板位置类型（回到默认）
            Backpack.HideTooltipPanel()
        end, true)

        Core.bindScript(UI_BACK[100 + i], Core.EVENT_CLICK, function()
            local player = GetLocalPlayer()
            local pid = GetPID(player)
            local category = PlayerCurrentCategory[pid] or 1
            local page = NormalizePage(PlayerCurrentPage[pid] or 1)
            DzSyncData("WPXZ", string.format("%d|%d|%d", category, page, i))
        end, false)
    end
end

-- 切换背包显示状态
function Backpack.Toggle(player)
    print("【背包】收到开关请求，玩家：" .. tostring(player))
    if GetLocalPlayer() ~= player then return end
    
    local pid = GetPID(player)
    IsOpenBag[pid] = not IsOpenBag[pid]
    print("【背包】新状态 玩家" .. pid .. "：" .. tostring(IsOpenBag[pid]))
    
    if Backpack.MainPanel then
        DzFrameShow(Backpack.MainPanel, IsOpenBag[pid])
        print("【背包】主面板显示状态：" .. tostring(IsOpenBag[pid]))
    else
        print("【背包】错误：主面板为空！")
    end
    
    if IsOpenBag[pid] then
        UpdateBackpackUI(player)
    end
    
    Event.emit("BACKPACK_STATE", IsOpenBag[pid])
end

-- ===========================================================================
-- 初始化
-- ===========================================================================
function Backpack.init()
    wp = jass.CreateItem(FourCC('I000'), 0, 0)
    if wp and wp ~= 0 then SetItemVisible(wp, false) end

    N_back = 99
    for pid = 1, 12 do
        UI_x[pid] = 0.51
        UI_y[pid] = 0.25
        PlayerCurrentPage[pid] = 1
        PlayerCurrentCategory[pid] = 1
    end

    CreateUI()
    suoyouren = CreateGroup()
    
    -- 注册拾取事件
    local trig = CreateTrigger()
    Backpack.PickupTrig = trig
    -- TriggerRegisterAnyUnitEventBJ(trg, EVENT_PLAYER_UNIT_PICKUP_ITEM) -- BJ func
    for i = 0, 15 do
        TriggerRegisterPlayerUnitEvent(trig, Player(i), EVENT_PLAYER_UNIT_PICKUP_ITEM, nil)
    end
    TriggerAddAction(trig, function()
        local unit = GetManipulatingUnit()
        local item = GetManipulatedItem()
        local itemId = GetItemTypeId(item)
        
        print("【背包】拾取事件触发 物品:" .. tostring(item) .. " 单位:" .. tostring(unit))

        -- 自动将英雄加入背包有效组 (确保逻辑对所有英雄生效)
        if jass.IsUnitType(unit, jass.UNIT_TYPE_HERO) and not IsUnitInGroup(unit, suoyouren) then
            print("【背包】检测到英雄，已加入拾取有效组")
            jass.GroupAddUnit(suoyouren, unit)
        end

        -- 先执行堆叠 (duidie.j)
        -- 注意：如果StackItem返回true，物品已被移除，不需要后续背包逻辑
        if StackItem(unit, item) then 
            print("【背包】物品已叠加")
            return 
        end
        
        -- 执行背包逻辑 (beibao.j)
        -- PickupItem(unit, item) 
        -- 注意：根据JASS，只有在 suoyouren 组里的单位才触发背包逻辑
        if IsUnitInGroup(unit, suoyouren) then
            print("【背包】处理进背包逻辑")
            PickupItem(unit, item)
        else
            print("【背包】单位不在拾取有效组")
        end
    end)
    -- 注册同步事件 (Sync Data)
    -- WPLFY: 翻页
    local syncTrig = CreateTrigger()
    DzTriggerRegisterSyncData(syncTrig, "WPZL", false)
    DzTriggerRegisterSyncData(syncTrig, "WPXZ", false) -- 注册同步事件前缀“WPXZ”（从背包取出一个格子物品到英雄）
    DzTriggerRegisterSyncData(syncTrig, "WPEQ", false) -- 注册同步事件前缀“WPEQ”（按页/槽位同步装备“符笔”到英雄）
    DzTriggerRegisterSyncData(syncTrig, "ITCD", false) -- 注册同步事件前缀“ITCD”（物品栏格位冷却遮罩显示）
    do -- 额外注册：朱砂扣材后的客户端显示刷新（服务器广播CIN_REFRESH）
        local trgCIN = CreateTrigger() -- 创建一个同步事件触发器用于接收服务器广播
        DzTriggerRegisterSyncData(trgCIN, "CIN_REFRESH", false) -- 在客户端注册前缀“CIN_REFRESH”（server=false表示来源于本局游戏）
        TriggerAddAction(trgCIN, function() -- 绑定触发动作：解析载荷并刷新UI显示
            local p = DzGetTriggerSyncPlayer() -- 读取当前接收该同步的本地玩家句柄
            local pidLocal = GetPID(p) -- 解析本地玩家ID（1基）
            local data = DzGetTriggerSyncData() -- 读取同步数据载荷字符串
            -- 解析格式：pid|handleId|gramsLeft|gramsTotal|amp|tier
            local parts = {} -- 构造解析数组
            for part in string.gmatch((data or "") .. "|", "(.-)|") do -- 逐段解析，末尾追加分隔符以捕获最后字段
                parts[#parts + 1] = part -- 写入解析到的字段
            end -- 结束解析循环
            local tgtPid = tonumber(parts[1]) or -1 -- 目标玩家ID（1基）
            if tgtPid ~= pidLocal then return end -- 过滤：仅更新本地玩家自身的显示
            local handleId = tonumber(parts[2]) or 0 -- 目标物品句柄ID
            local gramsLeft = tonumber(parts[3]) or nil -- 扣后剩余克数（可空）
            local gramsTotal = tonumber(parts[4]) or nil -- 总克数（可空）
            local amp = tonumber(parts[5]) or nil -- 增幅系数（可空）
            local tier = tonumber(parts[6]) or nil -- 阶位（可空）
            if handleId == 0 then return end -- 若句柄ID无效则不处理
            -- 1) 在英雄物品栏优先定位该句柄
            local it = nil -- 初始化定位到的物品句柄
            do -- 局部作用域：查找英雄背包中的物品
                local hero = nil -- 初始化英雄句柄
                local g = CreateGroup() -- 创建单位组用于枚举本地玩家单位
                jass.GroupEnumUnitsOfPlayer(g, p, nil) -- 将该玩家单位枚举加入组
                while true do -- 遍历单位组
                    local u = jass.FirstOfGroup(g) -- 取出组内第一个单位
                    if not u then break end -- 若为空则结束
                    if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 若为存活英雄
                        hero = u -- 记录英雄句柄
                        break -- 退出遍历
                    end -- 结束英雄判定分支
                    jass.GroupRemoveUnit(g, u) -- 从组中移除该单位（避免死循环）
                end -- 结束单位组遍历
                jass.DestroyGroup(g) -- 销毁单位组句柄
                if hero then -- 若成功找到英雄
                    local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量
                    for i = 0, size - 1 do -- 遍历英雄背包格位
                        local it0 = UnitItemInSlot(hero, i) -- 读取指定格位物品
                        if it0 and it0 ~= 0 and GetHandleId(it0) == handleId then -- 若句柄ID匹配
                            it = it0 -- 记录命中物品句柄
                            break -- 跳出遍历
                        end -- 结束句柄匹配分支
                    end -- 结束英雄背包遍历
                end -- 结束英雄存在判断
            end -- 结束英雄查找作用域
            -- 2) 若英雄未命中，则在背包页中按句柄定位
            if not it then -- 若尚未命中
                it = Backpack.FindItemHandleByHandleId(p, handleId) -- 在背包页中定位该句柄对应的物品
            end -- 结束背包查找分支
            if not it or it == 0 then return end -- 若仍未定位到物品，则直接返回
            -- 3) 写回运行时数据（仅本地显示用，不影响服务器逻辑）
            ItemRuntime.Init(it) -- 确保运行时子表存在
            if gramsLeft ~= nil then 
                ItemRuntime.Set(it, 'grams_left', gramsLeft) -- 写回扣后剩余克数（旧键兼容）
                local ct = ItemRuntime.GetCinnabarTable(it) -- 获取朱砂分类子表（优先更新此表供cinnabar_manager使用）
                if ct then ct.grams_left = gramsLeft end -- 明确更新子表中的余量
            end 
            if gramsTotal ~= nil then 
                ItemRuntime.Set(it, 'grams_total', gramsTotal) -- 写回总克数（旧键兼容）
                local ct = ItemRuntime.GetCinnabarTable(it)
                if ct then ct.grams_total = gramsTotal end
            end 
            if amp ~= nil then ItemRuntime.Set(it, 'amplify', amp) end -- 写回增幅系数
            
            -- 3.1) 同步更新 ItemState 中的状态（若该物品是绘符台当前选中），并刷新绘符台HUD
            if gramsLeft ~= nil then
                local okIS, ItemState = pcall(require, 'talisman_system.item_state')
                if okIS and ItemState then
                    ItemState.UpdateCinnabarState(p, handleId, gramsLeft) -- 更新ItemState中的基线
                end
                local okDraw, Drawing = pcall(require, 'ui.components.drawing')
                if okDraw and Drawing and Drawing.UpdateCinnabarHUD then
                    Drawing.UpdateCinnabarHUD(p) -- 刷新绘符台HUD显示
                end
            end
            
            -- 4) 若当前说明面板正在显示该物品，则立即刷新说明文本
            if Backpack.CurrentHoverItem and GetHandleId(Backpack.CurrentHoverItem) == handleId then -- 判断当前悬停是否命中该句柄
                local name, desc = "", "" -- 初始化说明文本
                local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一生成显示文本）
                local dName, dDesc = CM.get_tooltip(it) -- 读取朱砂的名称与说明文本
                if dName then name = dName end -- 写入名称
                if dDesc then desc = dDesc end -- 写入说明
                Backpack.ShowTooltipPanel(name, desc, Backpack.CurrentHoverPosType) -- 以当前位置类型刷新说明面板内容
            end -- 结束悬停刷新分支
            -- 5) 刷新背包UI（仅本地玩家）
            if GetLocalPlayer() == p then -- 本地端刷新显示
                UpdateBackpackUI(p) -- 刷新背包网格与文本显示
            end -- 结束本地刷新分支
        end) -- 结束触发动作绑定
    end -- 结束CIN_REFRESH注册作用域
    TriggerAddAction(syncTrig, function()
        local data = DzGetTriggerSyncData()
        local prefix = DzGetTriggerSyncPrefix()
        local player = DzGetTriggerSyncPlayer()
        local pid = GetPID(player)
        
        print("【背包】收到同步数据 前缀:" .. tostring(prefix) .. " 内容:" .. tostring(data))
        
        InitPlayerData(player)
        
        if prefix == "WPZL" then
            -- 整理 (Sort)
            -- 实现简单的整理逻辑：移除空位，堆叠所有可堆叠物品
            -- TODO: Implement Sort
            UpdateBackpackUI(player)
            
        elseif prefix == "WPXZ" then -- 同步事件：从当前分类与页的指定槽位取出物品并加入英雄背包
            local categoryStr, pageStr, slotStr = string.match(data or "", "^(%d+)|(%d+)|(%d+)$")
            local slot = math.max(1, math.min(MAX_SLOTS_PER_PAGE, tonumber(slotStr) or 0))
            local category = math.max(1, math.min(3, tonumber(categoryStr) or 1))
            local page = NormalizePage(tonumber(pageStr) or 1)
            local item = GetBackpackItem(player, category, page, slot)
            if item and item ~= 0 and GetWidgetLife(item) > 0 then
                local g = CreateGroup()
                local hero = nil
                ForGroup(g, function()
                    local u = GetEnumUnit()
                    if not hero and jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetOwningPlayer(u) == player then
                        hero = u
                    end
                end)
                jass.DestroyGroup(g)
                if not hero then
                    local gg = CreateGroup()
                    jass.GroupEnumUnitsOfPlayer(gg, player, nil)
                    while true do
                        local u = jass.FirstOfGroup(gg)
                        if not u then break end
                        jass.GroupRemoveUnit(gg, u)
                        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then
                            hero = u
                            break
                        end
                    end
                    jass.DestroyGroup(gg)
                end
                if hero then
                    local cnt = 0
                    for i = 0, 5 do
                        local si = UnitItemInSlot(hero, i)
                        if si and si ~= 0 then cnt = cnt + 1 end
                    end
                    if cnt >= 6 then
                        DisplayTextToPlayer(player, 0, 0, "物品栏已满")
                    else
                        if Backpack.PickupTrig then jass.DisableTrigger(Backpack.PickupTrig) end
                        SetItemPosition(item, 0, 0)
                        SetItemVisible(item, true)
                        if jass.UnitAddItemSwapped then
                            jass.UnitAddItemSwapped(item, hero)
                        else
                            UnitAddItem(hero, item)
                        end
                        SetBackpackItem(player, category, page, slot, nil)
                        if Backpack.PickupTrig then jass.EnableTrigger(Backpack.PickupTrig) end
                    end
                end
            end
            UpdateBackpackUI(player)
        elseif prefix == "WPEQ" then -- 同步事件：根据传入页/槽位在“装备”分类中装备符笔（用于绘符UI替换逻辑）
            local page = tonumber(string.sub(data, 1, 2)) or 1 -- 解析前两位为页码（01~99）
            local slot = tonumber(string.sub(data, 3, 4)) or 1 -- 解析后两位为槽位（01~16）
            local category = ITEM_TYPE_EQUIPMENT -- 固定使用“装备”分类页（符笔属于装备类）
            local item = GetBackpackItem(player, category, page, slot) -- 读取指定页/槽的物品句柄
            if item and item ~= 0 and GetWidgetLife(item) > 0 then -- 防御性校验：物品有效存在
                local g = CreateGroup() -- 创建一个单位组用于查找英雄
                local hero = nil -- 英雄句柄初始化为nil（待查）
                ForGroup(g, function() -- 遍历当前玩家单位组
                    local u = GetEnumUnit() -- 读取枚举到的单位
                    if not hero and jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetOwningPlayer(u) == player then -- 若该单位为该玩家的英雄
                        hero = u -- 记录英雄句柄
                    end -- 结束英雄判定分支
                end)
                jass.DestroyGroup(g) -- 销毁单位组句柄（防止句柄泄漏）
                if not hero then -- 若未在当前组中找到英雄（兜底方案）
                    local gg = CreateGroup() -- 新建一个单位组
                    jass.GroupEnumUnitsOfPlayer(gg, player, nil) -- 将该玩家所有单位枚举加入组
                    while true do -- 循环遍历组内单位
                        local u = jass.FirstOfGroup(gg) -- 取出一个单位
                        if not u then break end -- 若为空则退出
                        jass.GroupRemoveUnit(gg, u) -- 从组中移除该单位（避免死循环）
                        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 若为存活英雄
                            hero = u -- 记录英雄句柄
                            break -- 跳出循环
                        end -- 结束英雄判定分支
                    end -- 结束遍历循环
                    jass.DestroyGroup(gg) -- 销毁单位组句柄（释放原生资源）
                end -- 结束兜底查找英雄分支
                if hero then -- 若成功找到英雄
                    local cnt = 0 -- 初始化英雄背包现有物品计数
                    for i = 0, 5 do -- 遍历英雄背包的6个格位
                        local si = UnitItemInSlot(hero, i) -- 读取格位物品
                        if si and si ~= 0 then cnt = cnt + 1 end -- 若存在则计数+1
                    end -- 结束背包遍历
                    if cnt >= 6 then -- 若英雄背包已满
                        DisplayTextToPlayer(player, 0, 0, "物品栏已满") -- 提示玩家背包满
                    else -- 否则可以加入物品
                        if Backpack.PickupTrig then jass.DisableTrigger(Backpack.PickupTrig) end -- 暂时禁用拾取触发器（避免递归）
                        SetItemPosition(item, 0, 0) -- 将物品位置重置到(0,0)（便于添加）
                        SetItemVisible(item, true) -- 确保物品可见
                        if jass.UnitAddItemSwapped then -- 若提供高层接口UnitAddItemSwapped
                            jass.UnitAddItemSwapped(item, hero) -- 使用安全添加方式加入英雄背包
                        else -- 否则回退到原生UnitAddItem
                            UnitAddItem(hero, item) -- 加入英雄背包
                        end -- 结束添加分支
                        SetBackpackItem(player, category, page, slot, nil) -- 将该背包格位置为nil（移除）
                        if Backpack.PickupTrig then jass.EnableTrigger(Backpack.PickupTrig) end -- 重新启用拾取触发器
                    end -- 结束背包满判断
                end -- 结束英雄存在判断
            end -- 结束有效物品校验
            UpdateBackpackUI(player) -- 刷新背包UI显示
        elseif prefix == "ITCD" then -- 物品栏格位冷却遮罩显示
            print(string.format("[Backpack] Sync ITCD received: %s", data))
            -- 数据编码：前两位玩家ID(01~12)，中两位格位(00~05)，后三位时长(百毫秒)
            local pid_str = string.sub(data, 1, 2)
            local slot_str = string.sub(data, 3, 4)
            local dur_str = string.sub(data, 5, 7)
            local pid_target = tonumber(pid_str) or 0
            local slot = tonumber(slot_str) or 0
            local dur100ms = tonumber(dur_str) or 0
            local seconds = dur100ms * 0.1 -- 转换为秒
            local local_pid = GetPlayerId(GetLocalPlayer()) + 1 -- 计算本地玩家ID（1基）
            if pid_target == local_pid then
                pcall(StartItemBarCooldownLocal, seconds, slot)
            end
        end
    end)
    
    -- 初始化变量
    N_back = 5 -- 默认5页
    -- 假设 IsOpenBag 默认为 false
    
    -- [新增] 延迟重建说明面板，确保其层级高于存档面板等其他UI
    if jass.CreateTimer and jass.TimerStart then
        local t = jass.CreateTimer()
        jass.TimerStart(t, 1.0, false, function() -- 延迟1秒执行（确保所有模块初始化完毕）
            jass.DestroyTimer(t)
            print("【背包】延迟重建说明面板UI...")
            pcall(Backpack.RebuildTooltipFrames)
            pcall(Backpack.DisableItemBarTooltipPermanent)
        end)
    end
end

-- [新增] 重建说明面板UI（可被外部调用，用于解决层级遮挡）
function Backpack.RebuildTooltipFrames()
    local root = Core.getGameUI()                                                -- 读取游戏UI根节点（作为说明面板的父级）
    -- 销毁旧控件（如果存在）
    if UI_BACK[51] and UI_BACK[51] ~= 0 then                                     -- 若旧的说明面板容器存在
        pcall(japi.DzDestroyFrame, UI_BACK[51])                                  -- 安全销毁旧容器（避免层级残留）
        UI_BACK[51] = nil                                                        -- 清空容器句柄
        UI_BACK[52] = nil                                                        -- 清空文本句柄
        UI_BACK[153] = nil                                                       -- 清空背景句柄（若存在）
    end                                                                          -- 结束旧控件销毁分支
    
    -- 重建“顶层容器”（使用GLUE层按钮，保证层级高于普通面板）
    UI_BACK[51] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "TooltipOverlay", root, "GlueTextButton", 0) -- 创建GLUE层容器（优先级高）
    japi.DzFrameSetPoint(UI_BACK[51], Core.POINT_BOTTOMLEFT, UI_BACK[0], Core.POINT_BOTTOMLEFT, 0.1509, 0.00) -- 将容器定位到靠近背包的默认位置
    japi.DzFrameSetSize(UI_BACK[51], 0.11, 0.21)                                 -- 设置容器尺寸（宽0.11，高0.21）
    japi.DzFrameShow(UI_BACK[51], false)                                         -- 初始隐藏（按需显示）
    
    -- 在容器内重建“背景框”（BACKDROP用于贴纹理）
    UI_BACK[153] = japi.DzCreateFrameByTagName("BACKDROP", "TooltipBackdrop", UI_BACK[51], "template", 0) -- 在顶层容器内创建背景框
    japi.DzFrameSetAllPoints(UI_BACK[153], UI_BACK[51])                          -- 将背景框与容器完全对齐（大小/位置同步）
    japi.DzFrameSetTexture(UI_BACK[153], "war3mapImported\\shuoming.tga", 0)     -- 设置背景纹理（说明面板底图）
    
    -- 容器内创建透明命中层（用于捕获鼠标，防止穿透）
    local tooltipHit = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "BackpackTooltipHit", UI_BACK[51], "GlueTextButton", 0) -- 创建透明命中层
    japi.DzFrameSetAllPoints(tooltipHit, UI_BACK[51])                             -- 覆盖容器全部区域
    Core.bindScript(tooltipHit, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)  -- 悬停进入：标记UI占用
    Core.bindScript(tooltipHit, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true) -- 悬停离开：解除UI占用
    
    -- 重建文本（位于容器内，层级随容器提升）
    UI_BACK[52] = japi.DzCreateFrameByTagName("TEXT", "TooltipText", UI_BACK[51], "template", 0) -- 创建文本控件
    japi.DzFrameSetPoint(UI_BACK[52], Core.POINT_BOTTOMLEFT, UI_BACK[51], Core.POINT_BOTTOMLEFT, 0.0074, 0.0165) -- 文本位置（靠左下）
    japi.DzFrameSetSize(UI_BACK[52], 0.09, 0.18)                                  -- 文本尺寸（宽0.09，高0.18）
    japi.DzFrameSetFont(UI_BACK[52], "war3mapImported\\fonts.ttf", 0.01, 0)       -- 设置字体与字号
    japi.DzFrameSetEnable(UI_BACK[52], false)                                     -- 禁用文本事件（避免阻挡鼠标）
    
    -- 设置极高优先级（容器/背景/文本均提升，确保覆盖绘符台）
    local p = 99999                                                                -- 设定更高的优先级（大于普通面板与列表）
    japi.DzFrameSetPriority(UI_BACK[51], p)                                       -- 顶层容器优先级
    japi.DzFrameSetPriority(UI_BACK[153], p)                                      -- 背景框优先级
    japi.DzFrameSetPriority(UI_BACK[52], p)                                       -- 文本优先级
    
    -- 额外：创建一个“空白Tooltip”框架，用于绑定到物品栏按钮以彻底屏蔽原生Tooltip（避免与自定义说明叠加）
    if not UI_BACK[154] or UI_BACK[154] == 0 then                                  -- 若尚未创建空白Tooltip框架
        UI_BACK[154] = japi.DzCreateFrameByTagName("GLUETEXTBUTTON", "BlankTooltip", root, "GlueTextButton", 0) -- 创建一个GLUE层空白按钮作为伪Tooltip
        japi.DzFrameSetSize(UI_BACK[154], 0.001, 0.001)                            -- 设置极小尺寸（几乎不可见）
        japi.DzFrameSetAbsolutePoint(UI_BACK[154], Core.POINT_TOPLEFT, -1.00, -1.00) -- 将其移到屏幕外侧（确保不可见）
        japi.DzFrameShow(UI_BACK[154], false)                                      -- 初始隐藏（仅用于绑定屏蔽）
        japi.DzFrameSetPriority(UI_BACK[154], p)                                   -- 设置同样的高优先级（不影响显示，保险）
    end                                                                            -- 结束空白Tooltip创建分支
    
    print("【背包】说明面板重建完成 (GLUE层, Priority="..p..")")                  -- 打印提示：说明面板重建完成并处于GLUE层
end

 -- ==========================================================================
 -- 扩展查询接口：供其他模块读取玩家“材料/符笔”拥有情况（只读、本地调用）
 -- ==========================================================================

-- 获取当前玩家拥有的材料（符纸/朱砂），返回按阶位从高到低排序的列表
function Backpack.GetOwnedMaterials(player) -- 定义接口GetOwnedMaterials：查询玩家拥有的符纸与朱砂（聚合，含英雄物品栏与背包所有相关分类）
    local pid = GetPID(player) -- 解析玩家ID（1基）
    local res = { PAPER = {}, CINNABAR = {} } -- 构造返回结构：符纸/朱砂列表
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE } -- 同时扫描“材料”和“消耗品”分类页（朱砂/符纸多为带次数物品）
    local maxPages = (N_back or 0) + 1 -- 计算遍历页数上限
    local counts = {} -- 临时计数字典：key=itemTypeId -> 累计数量（含Charges）

    -- 先扫描英雄当前背包（6格），保证材料聚合同时覆盖英雄物品栏（数据互通）
    local hero = nil -- 初始化英雄句柄
    local g = CreateGroup() -- 创建单位组用于遍历玩家单位
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 枚举该玩家的所有单位到组
    while true do -- 循环遍历单位组
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位
        if not u then break end -- 若为空则退出循环
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then hero = u end -- 若为英雄则记录
        jass.GroupRemoveUnit(g, u) -- 从组中移除该单位（避免死循环）
    end -- 结束单位组遍历
    jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
    if hero then -- 若成功找到英雄
        local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量
        for i = 0, size - 1 do -- 遍历英雄背包格位
            local it = UnitItemInSlot(hero, i) -- 读取指定格位物品
            if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 有效物品校验
                local itemId = GetItemTypeId(it) -- 读取物品类型ID
                local BD = require("talisman_system.brush_data") -- 引入材料数据模块
                local typ, info = BD.getMaterialInfo(itemId) -- 判断是否为“符纸/朱砂”
                if typ and info then -- 若识别为材料
                    if typ == "CINNABAR" then -- 朱砂按“克数”汇总
                        ItemRuntime.Init(it) -- 确保运行时子表存在
                        local ct = ItemRuntime.GetCinnabarTable(it) -- 读取朱砂分类子表
                        local grams = ct and ct.grams_left or (ItemRuntime.Get(it, 'grams_left') or 0) -- 读取剩余克数（兼容旧键）
                        counts[itemId] = (counts[itemId] or 0) + math.max(0, grams) -- 累加克数
                    else -- 符纸等仍按“数量/次数”汇总
                        local isCharged = (GetItemType(it) == ITEM_TYPE_CHARGED) -- 判断是否为叠加物
                        local c = isCharged and (GetItemCharges(it) or 1) or 1 -- 叠加物按次数统计，否则按1
                        counts[itemId] = (counts[itemId] or 0) + c -- 累加数量
                    end
                end -- 结束材料识别分支
            end -- 结束有效物品校验分支
        end -- 结束英雄背包遍历
    end -- 结束英雄存在判断

    -- 再扫描背包“材料/消耗品”分类页，聚合所有材料数量（按ID）
    for _, cat in ipairs(categories) do -- 遍历两类分类页（材料/消耗品）
        for p = 1, maxPages do -- 遍历所有页
            for i = 1, MAX_SLOTS_PER_PAGE do -- 遍历每页16个格子
                local it = GetBackpackItem(player, cat, p, i) -- 读取背包指定分类/页/格的物品句柄
                if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 防御性校验：物品存在且未被移除
                    local itemId = GetItemTypeId(it) -- 读取物品类型ID（用于匹配材料定义）
                    local BD = require("talisman_system.brush_data") -- 引入材料/符笔数据模块（数据驱动）
                    local typ, info = BD.getMaterialInfo(itemId) -- 判断该ID是否属于符纸或朱砂，并返回定义信息
                    if typ and info then -- 若识别为已定义材料
                        if typ == "CINNABAR" then -- 朱砂按“克数”汇总
                            local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一读取运行时数据）
                            local rt = CM.get_runtime(it) -- 读取朱砂运行时结构（含总量/余量/增幅）
                            local grams = math.max(0, tonumber(rt.grams_left) or 0) -- 规范为非负整数的剩余克数
                            counts[itemId] = (counts[itemId] or 0) + grams -- 累加该物品ID的剩余克数
                        else -- 其他材料（如符纸）按数量/次数汇总
                            local isCharged = (GetItemType(it) == ITEM_TYPE_CHARGED) -- 判断是否为“可叠加/带次数”的物品类型
                            local c = isCharged and (GetItemCharges(it) or 1) or 1 -- 叠加物按次数统计，否则按1计数
                            counts[itemId] = (counts[itemId] or 0) + c -- 将该物品ID的数量累加到字典中
                        end
                    end -- 结束材料识别分支
                end -- 结束有效物品校验分支
            end -- 结束格子遍历
        end -- 结束页遍历
    end -- 结束分类遍历

    local BD = require("talisman_system.brush_data") -- 再次读取数据模块（便于拉平counts为有序列表）
    for _, def in ipairs(BD.MATERIALS.PAPER) do -- 遍历“符纸”定义列表
        local cnt = counts[def.id] or 0 -- 读取该定义ID的累计数量（默认0）
        if cnt > 0 then -- 若玩家拥有该材料
            table.insert(res.PAPER, { id = def.id, name = def.name, tier = def.tier, icon = def.icon, count = cnt }) -- 记录条目（包含名称、阶位、图标与数量）
        end -- 结束拥有判断
    end -- 结束符纸定义遍历
    table.sort(res.PAPER, function(a, b) return a.tier > b.tier end) -- 将符纸条目按阶位从高到低排序（满足UI需求）

    for _, def in ipairs(BD.MATERIALS.CINNABAR) do -- 遍历“朱砂”定义列表
        local cnt = counts[def.id] or 0 -- 读取该定义ID的累计数量（默认0）
        if cnt > 0 then -- 若玩家拥有该材料
            table.insert(res.CINNABAR, { id = def.id, name = def.name, tier = def.tier, icon = def.icon, count = cnt }) -- 记录条目（包含名称、阶位、图标与数量）
        end -- 结束拥有判断
    end -- 结束朱砂定义遍历
    table.sort(res.CINNABAR, function(a, b) return a.tier > b.tier end) -- 将朱砂条目按阶位从高到低排序（满足UI需求）

    -- 调试打印：输出聚合后的“朱砂克数”摘要（分玩家），用于比对绘符台显示与背包显示是否一致
    do -- 使用局部作用域避免污染上层变量
        local pid = GetPID(player) -- 读取玩家ID（Lua侧1基）
        local summary = {} -- 构建摘要字符串数组（每种朱砂一个条目）
        for _, entry in ipairs(res.CINNABAR) do -- 遍历已拥有的朱砂条目
            summary[#summary + 1] = string.format("%s(%d阶)=%dg", entry.name or ("ID"..tostring(entry.id)), tonumber(entry.tier) or 0, tonumber(entry.count) or 0) -- 记录名称/阶位/克数
        end
        print(string.format("|cff80FFFF[BACKPACK]|r pid=%d 朱砂摘要: %s", pid, table.concat(summary, ", "))) -- 控制台打印：背包朱砂摘要（便于与绘符台剩余对照）
    end -- 结束摘要打印作用域

    return res -- 返回聚合后的材料列表（已按阶位排序）
end -- 结束GetOwnedMaterials接口

-- 扩展查询：按类型ID在“英雄背包 + 背包页（材料/消耗品）”中查找并返回一个物品句柄（用于主机扣除定位）
function Backpack.FindItemHandleByTypeId(player, itemTypeId) -- 定义接口FindItemHandleByTypeId：按类型ID查找物品句柄（优先英雄，其次背包页）
    local pid = GetPID(player) -- 解析玩家ID（1基）
    -- 1) 先扫描英雄当前背包（保证优先命中正在使用的实例）
    local hero = nil -- 初始化英雄句柄为nil（尚未找到）
    local g = CreateGroup() -- 创建单位组用于遍历该玩家单位（原生句柄，需销毁）
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家的单位枚举加入组（nil过滤器表示全部单位）
    while true do -- 开始遍历单位组（FirstOfGroup逐个取出）
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位句柄（若为空则遍历结束）
        if not u then break end -- 若为nil则结束遍历循环
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then hero = u end -- 若该单位为英雄则记录其句柄
        jass.GroupRemoveUnit(g, u) -- 将该单位从组中移除，避免死循环（配合FirstOfGroup遍历）
    end -- 结束单位组遍历
    jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，防止句柄泄漏）
    if hero then -- 若找到英雄单位
        local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量（通常为6格）
        for i = 0, size - 1 do -- 遍历英雄背包每一个格位（索引0~size-1）
            local it = UnitItemInSlot(hero, i) -- 读取该格位的物品句柄（整数句柄或nil/0）
            if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 防御：句柄有效且物品未被移除（生命值>0）
                if GetItemTypeId(it) == itemTypeId then -- 若类型ID匹配目标类型ID
                    return it -- 直接返回该物品句柄（优先使用英雄背包中的实例）
                end -- 结束类型匹配分支
            end -- 结束有效物品校验分支
        end -- 结束英雄背包遍历
    end -- 结束英雄存在判断
    -- 2) 再扫描背包“材料/消耗品”分类页（朱砂/符纸通常存放于此）
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE } -- 构造需要扫描的分类集合（材料、消耗品）
    local maxPages = (N_back or 0) + 1 -- 计算需要遍历的页数上限（N_back为背包页数-1）
    for _, cat in ipairs(categories) do -- 遍历两类分类（材料/消耗品）
        for p = 1, maxPages do -- 遍历每一页（从1开始至上限）
            for i = 1, MAX_SLOTS_PER_PAGE do -- 遍历该页的16个格位（自定义背包每页16格）
                local it = GetBackpackItem(player, cat, p, i) -- 读取该页该格位存放的物品句柄（背包页内存储的是实际句柄）
                if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 防御：句柄有效且物品未被移除
                    if GetItemTypeId(it) == itemTypeId then -- 若类型ID匹配目标类型ID
                        return it -- 返回该物品句柄（命中背包页中的实例）
                    end -- 结束类型匹配分支
                end -- 结束有效物品校验分支
            end -- 结束格位遍历
        end -- 结束页遍历
    end -- 结束分类遍历
    return nil -- 若未在英雄或背包页中找到匹配实例，则返回nil（由调用方决定回退策略）
end -- 结束FindItemHandleByTypeId接口定义

-- 扩展查询：按句柄ID在“背包页（材料/消耗品）”中定位具体物品实例（用于主机扣除精准命中）
function Backpack.FindItemHandleByHandleId(player, handleId) -- 定义接口FindItemHandleByHandleId：按句柄ID查找背包页中的物品实例
    handleId = tonumber(handleId) or 0 -- 将传入句柄ID转换为数值（防御性处理nil）
    if handleId == 0 then return nil end -- 若句柄ID无效（0），直接返回nil（避免无效遍历）
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE } -- 构造需要扫描的分类集合（材料、消耗品）
    local maxPages = (N_back or 0) + 1 -- 计算需要遍历的页数上限（N_back为背包页数-1）
    for _, cat in ipairs(categories) do -- 遍历两类分类（材料/消耗品）
        for p = 1, maxPages do -- 遍历每一页（从1开始至上限）
            for i = 1, MAX_SLOTS_PER_PAGE do -- 遍历该页的16个格位（自定义背包每页16格）
                local it = GetBackpackItem(player, cat, p, i) -- 读取该页该格位存放的物品句柄（背包页内存储的是实际句柄）
                if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 防御：句柄有效且物品未被移除
                    if GetHandleId(it) == handleId then -- 若该句柄ID匹配目标句柄ID
                        return it -- 返回该物品句柄（精准命中用户选择的实例）
                    end -- 结束句柄匹配分支
                end -- 结束有效物品校验分支
            end -- 结束格位遍历
        end -- 结束页遍历
    end -- 结束分类遍历
    return nil -- 若未在背包页中定位到该句柄ID，返回nil（由调用方决定回退）
end -- 结束FindItemHandleByHandleId接口定义

-- 扩展操作：按句柄ID在背包页中删除物品并清空映射（供材料系统在余量为0时调用）
function Backpack.RemoveItemFromBackpackByHandle(player, handleId) -- 定义接口RemoveItemFromBackpackByHandle：删除指定句柄对应的背包项
    handleId = tonumber(handleId) or 0 -- 将传入句柄ID转换为数值（防御性处理nil）
    if handleId == 0 then return false end -- 若句柄ID无效（0），返回false表示未处理
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE, ITEM_TYPE_EQUIPMENT } -- 同时扫描材料/消耗品/装备三类页
    local maxPages = (N_back or 0) + 1 -- 计算遍历页数上限
    for _, cat in ipairs(categories) do -- 遍历分类
        for p = 1, maxPages do -- 遍历页
            for s = 1, MAX_SLOTS_PER_PAGE do -- 遍历格位（1~16）
                local it = GetBackpackItem(player, cat, p, s) -- 读取当前格位的物品句柄
                if it and it ~= 0 and GetWidgetLife(it) > 0 and GetHandleId(it) == handleId then -- 若命中该句柄
                    if Backpack.CurrentHoverItem and GetHandleId(Backpack.CurrentHoverItem) == handleId then -- 若当前说明面板正在显示该物品
                        Backpack.CurrentHoverItem = nil -- 清空悬停记录（避免后续刷新使用无效句柄）
                        Backpack.CurrentHoverPosType = nil -- 清空位置类型记录
                        Backpack.HideTooltipPanel() -- 隐藏说明面板（防止因句柄失效导致崩溃）
                    end -- 结束当前悬停清理分支
                    RemoveItem(it) -- 删除该物品实例（同步变更）
                    SetBackpackItem(player, cat, p, s, nil) -- 清空背包映射（保证内存一致）
                    UpdateBackpackUI(player) -- 刷新背包显示（本地端自动过滤）
                    return true -- 返回true表示已删除并清空映射
                end -- 结束句柄命中分支
            end -- 结束格位遍历
        end -- 结束页遍历
    end -- 结束分类遍历
    return false -- 未命中任何背包项，返回false
end -- 结束RemoveItemFromBackpackByHandle接口定义

-- 扩展枚举：遍历该玩家的所有自定义背包物品并回调处理（提供给存档模块进行编码）
function Backpack.EnumAllItems(player, callback) -- 定义接口EnumAllItems：枚举背包页中的所有物品并调用回调
    if type(callback) ~= 'function' then return end -- 防御：必须提供函数类型的回调
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE, ITEM_TYPE_EQUIPMENT } -- 需要扫描的分类集合
    local maxPages = (N_back or 0) + 1 -- 计算遍历页数上限
    for _, cat in ipairs(categories) do -- 遍历分类
        for p = 1, maxPages do -- 遍历页
            for s = 1, MAX_SLOTS_PER_PAGE do -- 遍历格位（1~16）
                local it = GetBackpackItem(player, cat, p, s) -- 读取当前格位的物品句柄
                if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 句柄有效且未被移除
                    local ok, err = pcall(callback, it, cat, p, s) -- 安全调用回调函数（传入物品句柄与位置）
                    if not ok then print("[Backpack.EnumAllItems] 回调异常: " .. tostring(err)) end -- 若回调异常，打印错误以便调试
                end -- 结束有效性分支
            end -- 结束格位遍历
        end -- 结束页遍历
    end -- 结束分类遍历
end -- 结束EnumAllItems接口定义

-- 扩展操作：将一个新创建的物品句柄自动放入自定义背包（优先尝试堆叠，其次找空位，最后回退加到英雄背包）
function Backpack.PlaceItemToBackpack(player, item) -- 定义接口PlaceItemToBackpack：自动将物品安置到背包页（用于读档恢复）
    if not item or item == 0 or GetWidgetLife(item) <= 0 then return false end -- 防御：物品句柄必须有效且未被移除
    local itemTypeId = GetItemTypeId(item) -- 读取物品类型ID（用于匹配堆叠目标）
    local isCharged = (GetItemType(item) == ITEM_TYPE_CHARGED) -- 判断该物品是否为“叠加物”（带Charges）
    local maxPages = (N_back or 0) + 1 -- 计算遍历页数上限（与内部逻辑一致）
    local preferEquipment = false
    do
        local okBD, BD = pcall(require, "talisman_system.brush_data")
        if okBD and BD and BD.getByItemId and BD.getByItemId(itemTypeId) then
            preferEquipment = true
        end
    end
    
    -- 1) 优先尝试在“材料/消耗品”分类中堆叠（仅对叠加物有效）
    if isCharged then -- 若为叠加物则尝试堆叠
        local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE } -- 在材料与消耗品分类内查找同类堆叠位
        for _, cat in ipairs(categories) do -- 遍历分类
            for p = 1, maxPages do -- 遍历页
                for s = 1, MAX_SLOTS_PER_PAGE do -- 遍历格位（1~16）
                    local it = GetBackpackItem(player, cat, p, s) -- 读取该格位的物品句柄
                    if it and it ~= 0 and GetWidgetLife(it) > 0 and GetItemTypeId(it) == itemTypeId then -- 若命中同类型物品
                        local charges = (GetItemCharges(item) or 0) + (GetItemCharges(it) or 0) -- 计算堆叠后的总次数
                        SetItemCharges(it, charges) -- 更新目标格位的叠加次数
                        RemoveItem(item) -- 删除新创建的物品实例（同步变更，避免句柄泄漏）
                        UpdateBackpackUI(player) -- 刷新背包显示（仅本地表现）
                        return true -- 返回true表示已完成堆叠与回收
                    end -- 结束命中同类型分支
                end -- 结束格位遍历
            end -- 结束页遍历
        end -- 结束分类遍历
    end -- 结束叠加物堆叠尝试

    -- 2) 若无法堆叠，则在“材料/消耗品/装备”分类中寻找第一个空位并放入
    do -- 使用局部作用域组织放置流程
        local categories = preferEquipment and { ITEM_TYPE_EQUIPMENT, ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE }
            or { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE, ITEM_TYPE_EQUIPMENT } -- 放置优先级：材料 -> 消耗品 -> 装备
        for _, cat in ipairs(categories) do -- 遍历分类
            for p = 1, maxPages do -- 遍历页
                for s = 1, MAX_SLOTS_PER_PAGE do -- 遍历格位（1~16）
                    local it = GetBackpackItem(player, cat, p, s) -- 读取该位置的物品句柄
                    if not it or it == 0 or GetWidgetLife(it) <= 0 then -- 若该格位为空或已移除
                        SetBackpackItem(player, cat, p, s, item) -- 将新物品句柄放入该格位
                        SetItemPosition(item, 0, 0) -- 重置物品位置到(0,0)，避免在地面残留
                        SetItemVisible(item, false) -- 隐藏物品（背包项不在场景可见）
                        UpdateBackpackUI(player) -- 刷新背包显示（仅本地表现）
                        return true -- 返回true表示已成功放入背包
                    end -- 结束空位分支
                end -- 结束格位遍历
            end -- 结束页遍历
        end -- 结束分类遍历
    end -- 结束放置流程作用域

    -- 3) 背包已满：回退尝试加入英雄背包；若英雄满，则在英雄脚下丢地上
    do -- 局部作用域：英雄与掉落回退
        local hero = nil -- 初始化英雄句柄
        local g = CreateGroup() -- 创建单位组用于扫描该玩家单位
        jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家单位加入组
        while true do -- 遍历单位组
            local u = jass.FirstOfGroup(g) -- 取出组内单位
            if not u then break end -- 结束条件
            if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 英雄且存活
                hero = u -- 记录英雄句柄
                break -- 命中后结束遍历
            end -- 结束英雄判定
            jass.GroupRemoveUnit(g, u) -- 移除当前单位避免死循环
        end -- 结束单位组遍历
        jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
        if hero then -- 若找到英雄
            local size = jass.UnitInventorySize(hero) -- 读取英雄物品栏容量
            local count = 0 -- 初始化现有物品计数
            for i = 0, size - 1 do -- 遍历6格
                local si = UnitItemInSlot(hero, i) -- 读取格位物品
                if si and si ~= 0 then count = count + 1 end -- 若存在则计数+1
            end -- 结束遍历
            if count < size then -- 若仍有空间
                SetItemPosition(item, 0, 0) -- 重置物品位置（避免场景残留）
                SetItemVisible(item, true) -- 确保可见以便添加
                if jass.UnitAddItemSwapped then -- 使用安全添加接口（若可用）
                    jass.UnitAddItemSwapped(item, hero) -- 加入英雄物品栏
                else -- 回退原生接口
                    UnitAddItem(hero, item) -- 加入英雄物品栏
                end -- 结束添加分支
                return true -- 返回true表示已回退加入英雄
            end -- 结束容量判断
            -- 英雄背包也满：在英雄当前位置丢地上
            local x = jass.GetUnitX(hero) -- 读取英雄X坐标
            local y = jass.GetUnitY(hero) -- 读取英雄Y坐标
            SetItemPosition(item, x, y) -- 将物品丢在英雄脚下
            SetItemVisible(item, true) -- 确保可见（地面掉落）
            DisplayTextToPlayer(player, 0, 0, "背包已满，物品已丢在脚下") -- 提示玩家（同步文本）
            return true -- 返回true表示已执行掉落回退
        end -- 结束英雄存在判断
    end -- 结束英雄与掉落回退作用域

    return false -- 未能安置该物品（极端异常），返回false
end -- 结束PlaceItemToBackpack接口定义

-- 获取当前玩家拥有的“符笔”列表（来自英雄背包与“装备”分类页），按阶位从高到低排序
function Backpack.GetOwnedBrushItems(player) -- 定义接口GetOwnedBrushItems：查询玩家拥有的符笔项（装备类）
    local res = {} -- 构造返回数组：每个元素包含{id,name,tier,icon,source,page,slot}
    local BD = require("talisman_system.brush_data") -- 引入符笔数据模块（用于识别ID与读取属性）

    -- 1) 扫描英雄当前背包（6格）
    local hero = nil -- 将找到的英雄单位句柄存入此变量
    local g = CreateGroup() -- 创建单位组以遍历玩家单位
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家的单位枚举加入组
    while true do -- 循环遍历组内单位（FirstOfGroup/GroupRemoveUnit）
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位句柄
        if not u then break end -- 若为空则结束循环
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then -- 判断该单位是否为英雄
            hero = u -- 记录英雄句柄
        end -- 结束英雄判断
        jass.GroupRemoveUnit(g, u) -- 将该单位从组中移除（避免死循环）
    end -- 结束单位组遍历
    jass.DestroyGroup(g) -- 销毁单位组句柄（避免句柄泄漏）

    if hero then -- 若成功找到英雄
        local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量（通常为6）
        for i = 0, size - 1 do -- 遍历英雄背包所有格位
            local it = UnitItemInSlot(hero, i) -- 读取指定格位的物品句柄
            if it and it ~= 0 and GetWidgetLife(it) > 0 then -- 有效物品校验
                local itemId = GetItemTypeId(it) -- 读取物品类型ID（整数）
                local data = BD.getByItemId(itemId) -- 判断该物品是否为“符笔”（按ID匹配符笔定义）
                if data then -- 若识别为符笔
                    table.insert(res, { id = itemId, name = data.name, tier = data.tier, icon = data.icon, source = "hero" }) -- 记录符笔条目（来源标注为英雄背包）
                end -- 结束符笔识别分支
            end -- 结束有效物品校验
        end -- 结束英雄背包遍历
    end -- 结束英雄存在判断

    -- 2) 扫描背包分类页
    local categories = { ITEM_TYPE_EQUIPMENT, ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE }
    local maxPages = (N_back or 0) + 1 -- 计算遍历页数上限（与内部逻辑保持一致）
    for _, category in ipairs(categories) do
        for p = 1, maxPages do
            for i = 1, MAX_SLOTS_PER_PAGE do
                local it = GetBackpackItem(player, category, p, i)
                if it and it ~= 0 and GetWidgetLife(it) > 0 then
                    local itemId = GetItemTypeId(it)
                    local data = BD.getByItemId(itemId)
                    if data then
                        table.insert(res, { id = itemId, name = data.name, tier = data.tier, icon = data.icon, source = "backpack", page = p, slot = i })
                    end
                end
            end
        end
    end

    table.sort(res, function(a, b) return a.tier > b.tier end) -- 将符笔条目按阶位从高到低排序（满足UI需求）
    return res -- 返回排序后的符笔列表
end -- 结束GetOwnedBrushItems接口

-- 提供一个本地接口：请求同步从背包指定页/槽位装备“符笔”（由主机执行具体搬运，保障同步）
function Backpack.EquipBrushFromBackpack(player, page, slot) -- 定义接口EquipBrushFromBackpack：按页/槽位同步装备符笔
    if GetLocalPlayer() ~= player then return end -- 仅本地玩家发起同步请求（避免他人误触）
    page = math.max(1, math.min(99, tonumber(page) or 1)) -- 安全页码（01~99）
    slot = math.max(1, math.min(16, tonumber(slot) or 1)) -- 安全槽位（01~16）
    local data = string.format("%02d%02d", page, slot) -- 组装同步数据：前两位页码、后两位槽位
    DzSyncData("WPEQ", data) -- 发送同步数据到主机，由背包模块按页/槽位搬运物品到英雄
end -- 结束接口EquipBrushFromBackpack定义

-- ==========================================================================
-- 导出说明面板控制接口
-- ==========================================================================

-- 本地配置：抑制原生Tooltip的策略（1=直接隐藏，2=移出屏幕）
-- [REMOVED] __SUPPRESS_TOOLTIP_MODE - replaced by position-based approach -- 默认使用更保险的“移出屏幕”策略，避免引擎在鼠标再次移入时自动刷回

-- Cache native tooltip handle (avoid repeated DzFrameGetTooltip calls in hot paths)
local _cachedTooltipHandle = nil
local function GetNativeTooltip()
    if _cachedTooltipHandle then return _cachedTooltipHandle end
    if not (japi and japi.DzFrameGetTooltip) then return nil end
    local h = japi.DzFrameGetTooltip()
    if h and h ~= 0 then _cachedTooltipHandle = h end
    return _cachedTooltipHandle
end

-- Suppress native tooltip: make it invisible via alpha=0 + move off-screen
-- Alpha approach prevents flash (tooltip is transparent before engine renders it)
-- No DzFrameClearAllPoints (unsafe during rapid events), just SetAbsolutePoint
SuppressNativeTooltip = function()
    local tip = GetNativeTooltip()
    if not tip then return end
    pcall(japi.DzFrameShow, tip, false)
    pcall(japi.DzFrameSetAlpha, tip, 0)
    -- 设置所有常用锚点到屏幕外，防止因保留原锚点导致边框拉伸留在屏幕内（黄线问题）
    pcall(japi.DzFrameSetAbsolutePoint, tip, Core.POINT_TOPLEFT, -1.0, -1.0)
    pcall(japi.DzFrameSetAbsolutePoint, tip, Core.POINT_BOTTOMRIGHT, -1.0, -1.0)
    pcall(japi.DzFrameSetAbsolutePoint, tip, Core.POINT_TOPRIGHT, -1.0, -1.0)
    pcall(japi.DzFrameSetAbsolutePoint, tip, Core.POINT_BOTTOMLEFT, -1.0, -1.0)
end

-- Restore native tooltip: make visible again + restore position
-- Ref JASS: ClearAllPoints then SetPoint(BOTTOMRIGHT, GameUI, BOTTOMRIGHT, 0, 0.16)
local function RestoreNativeTooltip()
    local tip = GetNativeTooltip()
    if not tip then return end
    pcall(japi.DzFrameSetAlpha, tip, 255)
    local gameUI = japi.DzGetGameUI and japi.DzGetGameUI()
    if gameUI and gameUI ~= 0 then
        pcall(japi.DzFrameClearAllPoints, tip)
        pcall(japi.DzFrameSetPoint, tip, Core.POINT_BOTTOMRIGHT, gameUI, Core.POINT_BOTTOMRIGHT, 0, 0.16)
    end
end

-- [DISABLED] DzFrameSetTooltip causes ACCESS_VIOLATION - engine treats non-tooltip frame type as tooltip
-- Now use alpha-based suppression instead (SuppressNativeTooltip sets alpha=0)
function Backpack.DisableItemBarTooltipPermanent()
    RestoreNativeTooltip()
end

-- 工具函数：尝试隐藏原生“底部信息面板”的若干常见子框架（不同版本名称可能差异，容错处理）
local function TryHideDefaultInfoPanel() -- 定义本地函数：按名称查找并隐藏常见信息面板子框架
    if not (japi and japi.DzFrameFindByName and japi.DzFrameShow) then return end -- 防御性：接口必须可用
    local candidates = { -- 常见的面板或子框架名称集合（按经验列举，可能因版本不同而部分无效）
        "SimpleInfoPanelItem",
        "ItemInfoPanel",
        "SimpleItemInfoPanel",
        "InfoPanelIconBackdrop",
        "InfoPanelUnitDetail",
    }
    for i = 1, #candidates do -- 遍历候选名称
        local f = japi.DzFrameFindByName(candidates[i], 0) -- 按名称与编号0查找框架
        if f and f ~= 0 then -- 若找到有效框架
            pcall(japi.DzFrameShow, f, false) -- 尝试隐藏该框架（避免与自定义Tooltip叠加）
        end -- 结束有效性分支
    end -- 结束候选名称遍历
end -- 结束TryHideDefaultInfoPanel函数定义

-- 提示框更新定时器
local TooltipTimer = jass.CreateTimer() -- 创建一个定时器用于持续更新说明面板位置（本地表现）
local CurrentTooltipPosType = nil -- 存储当前说明面板的位置类型（nil/0=跟随鼠标，1=绘符台，2=背包，3=物品栏）
local CurrentTooltipHeight = 0.21 -- 记录当前说明面板背景框的高度（默认0.21，对应UI_BACK[51]初始高度）

-- 更新说明面板位置
local function UpdateTooltipPosition() -- 定义本地函数：根据鼠标或固定位置类型实时更新说明面板位置
    if not (UI_BACK[51] and japi.DzGetMouseX and japi.DzGetWindowWidth) then return end -- 防御：必须存在背景框和JAPI坐标接口
    
    -- 若指定了位置类型为 1 (绘符台)，则使用固定位置（位于绘符台右侧），避免遮挡
    if CurrentTooltipPosType == 1 then
        -- 绘符台位于 0.05, 0.05，宽 0.14
        -- 说明面板宽度 0.11
        -- 固定显示在 x=0.20, y=0.40 (略高于绘符台中心)
        japi.DzFrameSetAbsolutePoint(UI_BACK[51], Core.POINT_TOPLEFT, 0.20, 0.40)
        return
    end
    
    -- 否则跟随鼠标 (原有逻辑)
    local mx = japi.DzGetMouseX()
    local my = japi.DzGetMouseY()
    local ww = japi.DzGetWindowWidth()
    local wh = japi.DzGetWindowHeight()
    
    if ww == 0 or wh == 0 then return end
    
    -- 屏幕坐标转换 (假设标准4:3 UI空间 0.8 x 0.6)
    local ui_w = 0.8
    local ui_h = 0.6
    
    -- X轴归一化
    local rx = (mx / ww) * ui_w
    -- Y轴归一化 (注意：Windows鼠标坐标Y=0在顶部，War3 UI坐标Y=0在底部)
    local ry = ((wh - my) / wh) * ui_h 
    
    -- Tooltip尺寸（宽度固定，高度取当前动态高度）
    local tt_w = 0.11 -- 背景框宽度与UI_BACK[51]一致
    local tt_h = CurrentTooltipHeight -- 背景框高度使用最近一次计算的动态值（随词条增多而增大）
    
    -- 目标位置 (鼠标右下侧)
    local tx = rx + 0.015
    local ty = ry - 0.01
    
    -- 边界限制
    -- 1. 底部不能超过屏幕边缘 (Y < 0)
    -- Tooltip底部坐标 = ty - tt_h
    if (ty - tt_h) < 0.01 then -- 留0.01边距
        ty = tt_h + 0.01
    end
    
    -- 2. 右侧不能超过屏幕边缘 (X > 0.8)
    if (tx + tt_w) > 0.79 then -- 留0.01边距
        tx = 0.79 - tt_w
    end
    
    -- 应用位置 (设置为TOPLEFT锚点)
    japi.DzFrameSetAbsolutePoint(UI_BACK[51], Core.POINT_TOPLEFT, tx, ty) -- 应用最终位置到说明面板背景框（左上角锚点）
end

-- 显示说明面板（供外部模块调用，如绘符台）
-- @param posType: nil/0=跟随鼠标, 1=绘符台, 2=背包, 3=物品栏
function Backpack.ShowTooltipPanel(name, desc, posType) -- 定义接口：显示说明面板并按内容自适应尺寸（支持固定位置类型）
    SuppressNativeTooltip() -- 首先抑制原生Tooltip，避免与自定义说明面板叠加造成闪烁或被刷回（纯本地表现）
    CurrentTooltipPosType = (posType == nil) and 0 or posType -- 记录说明面板位置类型（用于 UpdateTooltipPosition 决定是否跟随鼠标）
    -- TryHideDefaultInfoPanel removed from hot path (DzFrameFindByName unsafe during rapid events)

    -- 拼接显示文本：名称两行间隔后接说明正文（保持与原有风格一致）
    local text = ((name or "") .. "\n\n" .. (desc or "")) -- 构造完整文本（避免nil）
    
    -- 写入文本到UI控件
    if UI_BACK[52] then -- 若说明文本控件存在
        japi.DzFrameSetText(UI_BACK[52], text) -- 设置说明文本控件内容（包含名称与正文）
    end -- 结束文本控件存在分支

    -- 动态高度自适应：根据文本中的行数计算背景框与文本控件的高度
    do -- 开启局部作用域，避免局部变量泄漏到外层
        -- 估算行数函数
        local function estimate_lines(str)
            local lines = 0
            local width_limit = 23 -- 估算每行容纳的半角字符数（从18回调至23，避免过度高估行数导致面板过长）
            for line in string.gmatch(str.."\n", "(.-)\n") do
                local len = 0
                local i = 1
                while i <= #line do
                    local b = string.byte(line, i)
                    if b > 127 then -- 中文字符
                        len = len + 2
                        i = i + 3 -- UTF-8 3字节
                    else
                        len = len + 1
                        i = i + 1
                    end
                end
                lines = lines + math.max(1, math.ceil(len / width_limit))
            end
            return lines
        end

        local lineCount = estimate_lines(text)
        local basePaddingTop = 0.035 -- 顶部留白高度（稍微减小）
        local perLineH = 0.008 -- 每行文本高度经验值（稍微减小，更紧凑）
        local bottomPadding = 0.015 -- 底部留白高度（减小）
        -- 移除最大高度限制，仅保留最小高度
        local textH = math.max(0.10, lineCount * perLineH) 
        local frameH = basePaddingTop + textH + bottomPadding -- 背景框总高度=顶部留白+文本高度+底部留白
        
        CurrentTooltipHeight = frameH -- 记录当前背景框高度供位置更新逻辑使用（避免越界）
        if UI_BACK[52] then -- 若说明文本控件存在
            japi.DzFrameSetSize(UI_BACK[52], 0.09, textH) -- 设置说明文本控件尺寸（宽固定0.09，高度按行数动态）
        end -- 结束文本控件存在分支
        if UI_BACK[51] then -- 若背景框控件存在
            japi.DzFrameSetSize(UI_BACK[51], 0.11, frameH) -- 设置背景框尺寸（宽固定0.11，高度按文本与留白动态）
        end -- 结束背景框控件存在分支
    end -- 结束自适应尺寸计算作用域

    -- 显示背景框并设置优先级，确保不被其他面板遮挡
    if UI_BACK[51] then -- 若背景框有效
        japi.DzFrameClearAllPoints(UI_BACK[51]) -- 清除原有锚点（避免旧位置残留影响）
        japi.DzFrameShow(UI_BACK[51], true) -- 显示说明面板背景框
        
        -- 必须同时设置父控件和子控件优先级，防止被其他窗口遮挡
        local p = 99999 -- 设定更高的优先级（同屏窗口中靠前显示）
        japi.DzFrameSetPriority(UI_BACK[51], p) -- 设置背景框优先级
        if UI_BACK[153] then japi.DzFrameSetPriority(UI_BACK[153], p) end -- 设置背景纹理优先级
        if UI_BACK[52] then -- 若说明文本控件存在
            japi.DzFrameSetPriority(UI_BACK[52], p) -- 设置说明文本优先级与父一致
        end -- 结束文本控件存在分支

        -- 立即更新一次位置（固定位置类型或鼠标跟随）
        pcall(UpdateTooltipPosition) -- 使用pcall防御JAPI异常，避免崩溃

        -- 启动定时器：持续更新位置与优先级（0.03秒一跳，约每秒33次，性能可接受）
        jass.PauseTimer(TooltipTimer) -- 先暂停定时器，避免重复启动导致多个回调叠加
        jass.TimerStart(TooltipTimer, 0.03, true, function() -- 启动循环定时器（本地表现）
            SuppressNativeTooltip()
            pcall(UpdateTooltipPosition) -- 每跳更新说明面板位置（跟随鼠标或保持固定）
            -- 持续强制设置优先级，防止被动态修改或其他面板抢占层级
            if UI_BACK[51] then japi.DzFrameSetPriority(UI_BACK[51], 99999) end -- 顶层容器优先级维持为99999
            if UI_BACK[153] then japi.DzFrameSetPriority(UI_BACK[153], 99999) end -- 背景框优先级维持为99999
            if UI_BACK[52] then japi.DzFrameSetPriority(UI_BACK[52], 99999) end -- 文本控件优先级维持为99999
            -- 若当前记录的悬停物品句柄已无效（被删除或变更），立即隐藏说明面板并清空记录，避免调用原生接口导致崩溃
            if Backpack.CurrentHoverItem then -- 若存在当前悬停物品
                local okTypeId = 0 -- 初始化类型ID变量（用于有效性检测）
                local okLife = 1 -- 初始化生命变量（用于有效性检测）
                pcall(function() okTypeId = GetItemTypeId(Backpack.CurrentHoverItem) end) -- 安全读取类型ID（防御异常）
                pcall(function() okLife = GetWidgetLife(Backpack.CurrentHoverItem) end) -- 安全读取生命值（防御异常）
                if (okTypeId == 0) or (okLife <= 0) then -- 若类型ID为0或生命值<=0，说明句柄已失效
                    Backpack.CurrentHoverItem = nil -- 清空当前悬停物品记录（避免后续刷新错误）
                    Backpack.CurrentHoverPosType = nil -- 清空说明位置类型记录
                    Backpack.HideTooltipPanel() -- 隐藏说明面板（防止残留显示与崩溃）
                end -- 结束无效句柄判断
            end -- 结束存在悬停物品分支
        end) -- 结束定时器启动
    end -- 结束背景框存在分支
end -- 结束接口Backpack.ShowTooltipPanel定义

-- Hide custom tooltip panel and restore native tooltip to default position
function Backpack.HideTooltipPanel()
    if UI_BACK[51] then
        japi.DzFrameShow(UI_BACK[51], false)
    end
    jass.PauseTimer(TooltipTimer)
    
    -- 当自定义面板隐藏时，恢复原生Tooltip的显示与位置（供技能栏、左上角英雄头像等原生UI使用）
    RestoreNativeTooltip()
end




-- ==========================================================================
-- 主机侧材料扣除接口：根据物品类型ID扣除指定数量（支持叠加物与单件）
-- ==========================================================================

function Backpack.DeductItemById(player, itemTypeId, amount)
    -- 解析玩家ID（1基）
    local pid = GetPID(player)
    -- 防御性校验：金额必须为正整数
    local remain = math.max(0, tonumber(amount) or 0)
    if remain <= 0 then return 0 end
    -- 优先从英雄物品栏扣除（6格）：保证实时生效
    local hero = nil -- 初始化英雄句柄
    local g = CreateGroup() -- 创建单位组用于遍历玩家单位
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家的单位枚举加入组
    while true do -- 循环遍历单位组
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位
        if not u then break end -- 若为空则退出循环
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then hero = u end -- 若为英雄则记录
        jass.GroupRemoveUnit(g, u) -- 从组中移除该单位（避免死循环）
    end -- 结束单位组遍历
    jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
    if hero then -- 若成功找到英雄
        local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量
        for i = 0, size - 1 do -- 遍历英雄背包格位
            if remain <= 0 then break end -- 若已扣完则提前结束
            local it = UnitItemInSlot(hero, i) -- 读取指定格位物品
            if it and it ~= 0 and GetWidgetLife(it) > 0 and GetItemTypeId(it) == itemTypeId then -- 校验并匹配物品类型ID
                if GetItemType(it) == ITEM_TYPE_CHARGED then -- 若为叠加物
                    local c = GetItemCharges(it) or 0 -- 读取当前次数
                    local use = math.min(c, remain) -- 本次扣除量为当前次数与剩余需求的较小值
                    SetItemCharges(it, c - use) -- 更新物品次数为扣除后的剩余次数
                    remain = remain - use -- 更新剩余需求量
                    if (c - use) <= 0 then -- 若次数归零
                        RemoveItem(it) -- 删除该物品句柄（全局状态变更）
                    end -- 结束归零删除分支
                else -- 若为非叠加单件物品
                    RemoveItem(it) -- 删除该物品句柄（全局状态变更）
                    remain = remain - 1 -- 扣除一个单位
                end -- 结束叠加/非叠加分支
            end -- 结束匹配判断分支
        end -- 结束英雄背包遍历
    end -- 结束英雄存在判断
    -- 若英雄物品栏扣除后仍有剩余需求，则继续从背包“材料/消耗品”页扣除
    local categories = { ITEM_TYPE_MATERIAL, ITEM_TYPE_CONSUMABLE } -- 待扫描的分类页：材料与消耗品
    local maxPages = (N_back or 0) + 1 -- 遍历页数上限
    for _, cat in ipairs(categories) do -- 遍历分类
        if remain <= 0 then break end -- 若已扣完则提前结束
        for p = 1, maxPages do -- 遍历页
            if remain <= 0 then break end -- 若已扣完则提前结束
            for s = 1, MAX_SLOTS_PER_PAGE do -- 遍历格位（1~16）
                if remain <= 0 then break end -- 若已扣完则提前结束
                local it = GetBackpackItem(player, cat, p, s) -- 读取背包指定分类/页/格的物品句柄
                if it and it ~= 0 and GetWidgetLife(it) > 0 and GetItemTypeId(it) == itemTypeId then -- 校验并匹配类型ID
                    if GetItemType(it) == ITEM_TYPE_CHARGED then -- 若为叠加物
                        local c = GetItemCharges(it) or 0 -- 读取当前次数
                        local use = math.min(c, remain) -- 计算扣除量
                        SetItemCharges(it, c - use) -- 更新次数
                        remain = remain - use -- 更新剩余需求
                        if (c - use) <= 0 then -- 若次数归零
                            RemoveItem(it) -- 删除物品句柄（同步变更）
                            SetBackpackItem(player, cat, p, s, nil) -- 清空背包映射（保持内存表一致）
                        end -- 结束归零删除分支
                    else -- 若为非叠加单件
                        RemoveItem(it) -- 删除物品句柄（同步变更）
                        SetBackpackItem(player, cat, p, s, nil) -- 清空背包映射（保持内存表一致）
                        remain = remain - 1 -- 扣除一个单位
                    end -- 结束叠加/非叠加分支
                end -- 结束匹配判断分支
            end -- 结束格位遍历
        end -- 结束页遍历
    end -- 结束分类遍历
    -- 返回未能扣除的剩余需求量（若为0表示全部扣除成功）
    return remain
end

-- [新增] 捕获原生Tooltip文本
local function CaptureNativeTooltip()
    if not japi or not japi.DzFrameGetTooltip then return nil, nil end
    local tooltip = japi.DzFrameGetTooltip()
    if not tooltip or tooltip == 0 then return nil, nil end
    
    local function getText(frame)
        if not frame or frame == 0 then return "" end
        local ok, text = pcall(japi.DzFrameGetText, frame)
        if ok and text then return text end
        return ""
    end
    
    local title = ""
    local desc = ""
    
    -- 尝试遍历子控件获取文本
    -- 经验值：原生Tooltip通常有2-3个文本子控件
    -- Index 0: 标题? Index 1: 描述?
    -- 不同版本可能不同，这里收集前几个非空文本
    local lines = {}
    for i = 0, 5 do
        local child = japi.DzFrameGetChild(tooltip, i)
        if child and child ~= 0 then
            local t = getText(child)
            if t and t ~= "" then
                table.insert(lines, t)
            end
        end
    end
    
    if #lines > 0 then
        title = lines[1]
        if #lines > 1 then
            desc = table.concat(lines, "\n", 2) -- 其余行作为描述
        end
    end
    
    return title, desc
end

-- [新增] 初始化指令栏（技能/商店）的Tooltip接管
local function InitCommandBarTooltip()
    -- 移除此接管逻辑，允许技能栏原样显示原生Tooltip
end

    -- 挂接原生物品栏悬停到自定义说明面板（隐藏原生Tooltip并显示背包说明）
    do -- 使用 do-end 形成局部作用域，避免污染外层命名空间
        if japi and japi.DzFrameGetItemBarButton then -- 防御性判断：确保JAPI与获取物品栏按钮接口可用
            -- 取消对原生物品栏以外的全屏永久抑制，只在需要时抑制
            -- Backpack.DisableItemBarTooltipPermanent() 
            -- InitCommandBarTooltip() -- [移除] 移除指令栏接管，因为无法安全抓取文本且导致报错
            TryHideDefaultInfoPanel() -- 初始化时尝试隐藏底部信息面板的常见子框架（若存在）
            for slot = 0, 5 do -- 循环遍历原生物品栏的6个格位（索引0~5）
                local btn = japi.DzFrameGetItemBarButton(slot) -- 读取指定格位的按钮Frame句柄
                if btn and btn ~= 0 then -- 若句柄有效（非nil且非0）
                    Core.bindScript(btn, Core.EVENT_MOUSE_ENTER, function() -- 绑定“鼠标移入”事件到该按钮Frame
                        Event.emit("UI_MOUSE_OVER", true) -- 本地事件：告知绘制系统鼠标在UI内，阻止绘制穿透
                        -- [REMOVED] DzFrameSetTooltip(btn, 0) causes ACCESS_VIOLATION
                        SuppressNativeTooltip() -- 进一步隐藏或移位系统Tooltip（双重保险，规避Show被引擎刷回）
                        -- [REMOVED] TryHideDefaultInfoPanel from hot path (DzFrameFindByName unsafe during rapid events)
                        local player = GetLocalPlayer() -- 读取本地玩家句柄（仅在本地执行UI表现）
                        local hero = nil -- 初始化“携带者单位”引用（优先英雄，其次任意存活单位）
                        local g = CreateGroup() -- 创建单位组以枚举本地玩家的单位
                        jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家的单位枚举加入单位组
                        while true do -- 开始遍历单位组
                            local u = jass.FirstOfGroup(g) -- 取出组内第一个单位句柄
                            if not u then break end -- 若为空则结束遍历
                            if jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 判定单位是否存活（生命值>0）
                                if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then -- 若为英雄单位
                                    hero = u -- 记录为英雄
                                    break -- 找到英雄后即可结束遍历
                                end -- 结束英雄判定分支
                                if not hero then hero = u end -- 若尚未记录携带者，则记录当前存活单位作为回退
                            end -- 结束存活判定分支
                            jass.GroupRemoveUnit(g, u) -- 将该单位从组中移除（避免FirstOfGroup死循环）
                        end -- 结束单位组遍历循环
                        jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
                        local it = nil -- 初始化物品实例句柄为nil
                        if hero then it = UnitItemInSlot(hero, slot) end -- 若找到携带者，则读取其指定格位的物品
                        local okLife = 0; if it and it ~= 0 then pcall(function() okLife = GetWidgetLife(it) end) end; if it and it ~= 0 and okLife > 0 then
                            Backpack.CurrentHoverItem = it -- 记录当前悬停的物品句柄（用于后续说明刷新）
                            Backpack.CurrentHoverPosType = 3 -- 记录说明面板位置类型为物品栏
                            local itemId = 0; pcall(function() itemId = GetItemTypeId(it) end)
                            local name = "" -- 初始化显示名称为空字符串
                            local desc = "" -- 初始化显示描述为空字符串
                            local itemTypeId = 0; pcall(function() itemTypeId = GetItemTypeId(it) end)
                            local function id2str(id) -- 局部函数：整数ID转四字符字符串（高字节在前）
                                local s = '' -- 初始化结果字符串
                                for i = 1, 4 do -- 循环4次处理四字节
                                    local c = id % 256 -- 取最低8位
                                    s = string.char(c) .. s -- 拼接到前部（确保高字节在前）
                                    id = math.floor(id / 256) -- 右移8位
                                end -- 结束循环
                                return s -- 返回四字符字符串
                            end -- 结束id2str定义
                            local sid = id2str(itemTypeId) -- 转换类型ID为四字符字符串
                            if sid:match('^Izs%d') then -- 若为朱砂（前缀Izs）
                                local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一生成说明文本）
                                local dName, dDesc = CM.get_tooltip(it) -- 读取朱砂的名称与说明文本（仅用于UI显示）
                                if dName then name = dName end -- 若存在动态名称则使用之
                                if dDesc then desc = dDesc end -- 若存在动态描述则使用之
                            else -- 非朱砂项：回退原有运行时Tooltip生成
                                local dName, dDesc = ItemRuntime.GetTooltip(it) -- 读取符箓等的动态名称与说明
                                if dName then name = dName end -- 回填名称
                                if dDesc then desc = dDesc end -- 回填说明
                            end
                            if (name == "" or desc == "") and japi.EXGetItemDataString then -- 若仍有缺失且支持EXGetItemDataString回退
                                local ok1, val1 = pcall(japi.EXGetItemDataString, itemId, 4) -- 读取物编“Name”字段（索引4）
                                if ok1 and val1 and name == "" then name = val1 end -- 若成功且当前name为空，则回填名称
                                local ok2, val2 = pcall(japi.EXGetItemDataString, itemId, 3) -- 读取物编“Ubertip”字段（索引3）
                                if ok2 and val2 and desc == "" then desc = val2 end -- 若成功且当前desc为空，则回填描述
                            end -- 结束EX回退分支
                            Backpack.ShowTooltipPanel(name, desc, 3) -- 调用背包模块：显示说明面板并填充文本 (位置3: 物品栏)
                        else -- 若物品实例无效或为空
                            Backpack.HideTooltipPanel() -- 调用背包模块：隐藏说明面板（避免残留显示）
                        end -- 结束物品有效性分支
                    end, true) -- 事件绑定为“纯本地”（sync=true），保证仅影响本地表现避免不同步
                    Core.bindScript(btn, Core.EVENT_MOUSE_LEAVE, function() -- 绑定“鼠标移出”事件到该按钮Frame
                        Event.emit("UI_MOUSE_OVER", false) -- 本地事件：告知绘制系统鼠标离开UI，允许继续绘制
                        Backpack.CurrentHoverItem = nil -- 清空当前悬停物品句柄（离开时不再刷新说明）
                        Backpack.CurrentHoverPosType = nil -- 清空说明面板位置类型（回到默认）
                        Backpack.HideTooltipPanel() -- 隐藏背包说明面板（同步表现统一）
                    end, true) -- 事件绑定为纯本地（sync=true）
                end -- 结束句柄有效性分支
            end -- 结束格位遍历
        end -- 结束JAPI可用性分支
    end -- 结束局部作用域
return Backpack
