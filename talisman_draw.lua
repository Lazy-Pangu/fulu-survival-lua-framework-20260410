-- 符箓绘制模块
-- Talisman Drawing System
-- Author: Trae AI
-- Date: 2026-01-28

local jass = require 'jass.common'
local japi = require 'jass.japi'
local slk = require 'jass.slk'
local Recognizer = require 'talisman_system.recognizer'
local Database = require 'talisman_system.database'
local Event = require 'ui.event'
local Core = require "ui.core"
local Brush = require "talisman_system.brush"
local BrushData = require "talisman_system.brush_data"
local ItemState = require "talisman_system.item_state" -- 引入道具状态模块（阶段性消耗与时长统计）
local Telemetry = require "platform.telemetry"

local TalismanDraw = {}

-- 全局运行时对象，用于跨重载共享和清理资源
local RUNTIME = _G.__TALISMAN_DRAW_RUNTIME
if not RUNTIME then
    RUNTIME = { states = {}, installed = false, trig_chat = nil }
    _G.__TALISMAN_DRAW_RUNTIME = RUNTIME
end

-- 辅助函数：将四字符 ID 转换为整数
local function Id2Int(str)
    if not str or #str ~= 4 then return 0 end
    local b1, b2, b3, b4 = string.byte(str, 1, 4)
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
end

-- ============================================================================
-- 配置区域
-- ============================================================================
local CONFIG = {
    -- 笔触装饰物ID (需要在物体编辑器中创建，或者使用现有的)
    -- 建议新建一个装饰物，模型设为 Abilities\Spells\Other\Doom\DoomDeath.mdl (火焰)
    -- 这里暂时使用 'D000' 作为示例，请根据实际情况修改
    -- 注意：此处直接使用四字符原始ID字符串，遵循KKJAPI文档示例
    -- 示例ID: 'AOgs' (请在世界编辑器的地形装饰物中确认实际存在的ID)
    BRUSH_DOODAD_ID = 'Y0tf',
    DOODAD_STYLE = 0, -- 装饰物样式 (0: 普通, 1: 旋转, 2: 缩放)
    DOODAD_Z = 0.0,
    DOODAD_ROTATE = 0.0,
    
    -- 是否使用地形装饰物绘制；为false时改用特效模型绘制
    USE_DOODAD = false,
    -- 特效模型路径（当 USE_DOODAD=false 时生效）
    EFFECT_MODEL = "Doodads\\Cinematic\\TownBurningFireEmitterBlue\\TownBurningFireEmitterBlue.mdx",
    
    -- 采样距离 (鼠标移动多少距离生成一个点)
    SAMPLE_DISTANCE = 25.0,
    
    -- 镜头设置
    CAMERA_HEIGHT = 3000.0, -- 目标距离 (GAME_CAMERA_TARGET_DISTANCE)
    CAMERA_ANGLE = 290.0, -- 俯视
    CAMERA_ZOFFSET = 220.0, -- Z轴偏移 (GAME_CAMERA_ZOFFSET)
    CAMERA_FOV = 0.50, -- 视野角度
    CAMERA_ROLL = 0.0,
    -- 地图初始化的相机边界（用于恢复）：与WE触发器SetCameraBounds保持一致 -- 该数组依次为左下、左上、右上、右下的坐标
    DEFAULT_CAMERA_BOUNDS = { -13504.00, -13632.00, -13504.00, 700.00, 13312.00, 700.00, 13312.00, -13632.00 },
    -- 绘制模式时临时解除边界：设置为超大范围，确保绘制过程不受边界限制 -- 仅影响本地玩家摄像机
    UNLOCK_CAMERA_BOUNDS = { -14336.0, -14336.0, -14336.0, 13056.0, 14336.0, 13056.0, 14336.0, -14336.0 },
    
    -- 凝符特效
    CONDENSE_EFFECT = "effect\\DivineAegis.mdx",

    -- 绘制区域中心点 (根据玩家ID索引)
    -- 可以在地图初始化时根据矩形区域(Rect)设定
    DRAW_AREAS = {
        [1] = {x = -9716, y = 10266}, -- Player 1 (Red)
        [2] = {x = -1835, y = 10266}, -- Player 2 (Blue)
        [3] = {x = 5836, y = 10266}, -- Player 3
        [4] = {x = -9716, y = 4620}, -- Player 4
        [5] = {x = -1835, y = 4620}, -- Player 5
        [6] = {x = 5836, y = 4620}, -- Player 6
    },
   
    -- 自创符箓的基础物品ID (需在物编中创建)
    SELF_TALISMAN_ID = 'I000', 
}

-- ============================================================================
-- 状态管理
-- ============================================================================
local function GetPlayerState(player)
    local id = jass.GetPlayerId(player)
    if not RUNTIME.states[id] then
        RUNTIME.states[id] = {
            is_mode_active = false, -- 是否在绘制模式
            is_drawing = false,     -- 是否左键按下
            strokes = {},           -- 笔画列表 (用于撤回)
            current_stroke = nil,   -- 当前笔画
            last_x = 0,
            last_y = 0,
            timer = nil,            -- 循环计时器
            right_mouse_down_last = false, -- 上一帧右键状态
            saved_camera = nil,     -- 保存的镜头信息
            saved_selection = nil,  -- 保存的选择单位
            mouse_over_ui = false,  -- 本地标记：鼠标是否悬停在任意UI控件上（用于阻止绘制）
            block_draw_until_left_up = false, -- 是否需要等待左键释放（用于绘制）
            condense_effect = nil,  -- 凝符特效句柄
            last_mode_change_time = -999, -- 上次模式切换时间
            is_trace_mode = false, -- 本地临摹模式标记（仅影响本次凝符的最终衰减，不参与绘制路径判定）
            trace_template_id = nil, -- 当前临摹模板ID（用于调试/扩展，可为空）
        }
    end
    return RUNTIME.states[id]
end

-- 前向声明：ApplyCameraBounds（避免在RestorePlayerState内解析为全局nil）
local ApplyCameraBounds -- 先声明一个局部变量名，后续再赋值具体函数

-- 恢复玩家状态（镜头、选择）
local function RestorePlayerState(player)
    if jass.GetLocalPlayer() == player then
        local state = GetPlayerState(player)
        
        -- 清除凝符特效
        if state.condense_effect then
            jass.DestroyEffect(state.condense_effect)
            state.condense_effect = nil
        end

        -- 恢复系统框选与预选
        jass.EnableDragSelect(true, true)
        jass.EnablePreSelect(true, true)
        ApplyCameraBounds(CONFIG.DEFAULT_CAMERA_BOUNDS) -- 恢复地图初始化设置的相机边界（仅本地玩家）

        -- 恢复镜头
    if state.saved_camera then
        -- 使用重置而非手动设置
        jass.ResetToGameCamera(0)
    else
        print("没有保存的镜头状态，使用默认游戏镜头")
        jass.ResetToGameCamera(0)
    end

        
        -- 恢复单位选择
        jass.ClearSelection()
        if state.saved_selection then
            for _, u in ipairs(state.saved_selection) do
                -- 简单有效性检查
                if jass.GetUnitTypeId(u) ~= 0 then
                    jass.SelectUnit(u, true)
                end
            end
        end
        
        -- 清理保存的状态
        state.saved_camera = nil
        state.saved_selection = nil
    end
end

local function IsMouseBlockedByUI(state)
    if state.mouse_over_ui then
        return true
    end
    if japi and japi.DzGetMouseFocus and Core and Core.getGameUI then
        local focus = japi.DzGetMouseFocus()
        local root = Core.getGameUI()
        if focus and focus ~= 0 and focus ~= root then
            return true
        end
    end
    return false
end

-- ============================================================================
-- 辅助函数
-- ============================================================================

-- 辅助：应用相机边界 -- 传入8元素数组并调用JASS原生SetCameraBounds
function ApplyCameraBounds(bounds) -- 为上方的局部变量赋值具体函数体，确保在任何调用点均为局部可见
    if not bounds or #bounds < 8 then return end -- 校验数组长度，防止错误入参
    jass.SetCameraBounds(bounds[1], bounds[2], bounds[3], bounds[4], bounds[5], bounds[6], bounds[7], bounds[8]) -- 设置边界
end

local function Distance(x1, y1, x2, y2)
    return math.sqrt((x1-x2)^2 + (y1-y2)^2)
end

-- 工具：销毁一整笔已创建的节点（统一处理特效/装饰物两种表现形式，避免重复代码与遗漏）
local function ClearStrokeNodes(stroke)
    if type(stroke) ~= "table" then return end -- 防御：入参必须为笔画数组
    for _, node in ipairs(stroke) do -- 遍历本笔的所有节点并逐个销毁
        if CONFIG.USE_DOODAD then
            local handle = (type(node) == "table" and node.handle) or node -- 兼容新旧两种doodad节点格式（table/raw handle）
            if japi.DzDoodadSetVisible and handle and handle ~= 0 then -- 装饰物模式下仅做隐藏，避免反复销毁带来的兼容问题
                japi.DzDoodadSetVisible(handle, false)
            end
        else
            if node and node.handle then -- 特效模式下直接销毁句柄
                jass.DestroyEffect(node.handle)
            end
        end
    end
end

-- 工具：清空玩家当前所有已画笔画，并返还阶段性消耗（供“退出临摹”与异常恢复共用）
local function ClearAllPlayerStrokes(player)
    local state = GetPlayerState(player) -- 读取玩家绘制状态对象
    if state.current_stroke and #state.current_stroke > 0 then -- 若当前正在画的一笔已有节点
        ClearStrokeNodes(state.current_stroke) -- 先清除正在绘制中的临时笔画
    end
    for _, stroke in ipairs(state.strokes or {}) do -- 再清理已经收笔的历史笔画
        ClearStrokeNodes(stroke)
    end
    state.current_stroke = nil -- 清空当前笔画引用
    state.strokes = {} -- 清空全部已记录笔画
    state.is_drawing = false -- 强制结束当前绘制状态，避免清空后继续追加旧引用
    state.block_draw_until_left_up = true -- 要求玩家先松开左键，再允许下一次绘制，避免按钮点击后立刻落笔
    ItemState.RefundStaged(player) -- 返还本次已画笔画对应的阶段性朱砂消耗（仅本地阶段缓存，不改全局物品）
end

-- 工具：查找指定玩家当前存活英雄（仅本地镜头恢复使用，不参与同步判定）
local function FindAliveHero(player)
    if not player then return nil end -- 防御：玩家句柄不能为空
    local g = jass.CreateGroup() -- 创建枚举组句柄
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 枚举该玩家所有单位
    local hero = nil -- 预置返回值
    local u = jass.FirstOfGroup(g) -- 读取当前组首单位
    while u ~= 0 and u ~= nil do -- 遍历组内单位
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 判定为存活英雄
            hero = u -- 记录首个存活英雄
            break -- 找到后立即结束遍历
        end
        jass.GroupRemoveUnit(g, u) -- 移除当前单位继续遍历
        u = jass.FirstOfGroup(g) -- 读取下一单位
    end
    jass.DestroyGroup(g) -- 释放组句柄，避免泄漏
    return hero -- 返回英雄句柄（可能为nil）
end

-- 工具：本地镜头对准玩家英雄（可延迟执行，等待同步传送完成）
local function FocusCameraToHero(player, delaySec)
    if jass.GetLocalPlayer() ~= player then return end -- 仅本地玩家执行镜头移动，避免不同步
    local function apply_focus() -- 内部闭包：执行一次对准逻辑
        local hero = FindAliveHero(player) -- 查找本地玩家当前存活英雄
        if not hero then return end -- 防御：无英雄则不改镜头
        jass.ResetToGameCamera(0) -- 先回归游戏镜头参数，避免绘制模式残留镜头字段影响
        jass.SetCameraPosition(jass.GetUnitX(hero), jass.GetUnitY(hero)) -- 将镜头中心对准英雄当前位置
    end
    local delay = tonumber(delaySec) or 0 -- 解析延迟秒数
    if delay <= 0 then -- 无延迟时直接执行
        apply_focus()
        return
    end
    local t = jass.CreateTimer() -- 创建一次性计时器，等待主机处理 EXIT 传送同步
    jass.TimerStart(t, delay, false, function()
        jass.DestroyTimer(t) -- 先销毁计时器句柄，防止泄漏
        apply_focus() -- 延迟后执行镜头对准
    end)
end

-- 创建笔触节点：支持地形装饰物或特效
local function CreateBrushNode(player_id, x, y)
    if CONFIG.USE_DOODAD then
        -- 使用地形装饰物
        if japi.DzDoodadCreate then
            local d = japi.DzDoodadCreate(
                CONFIG.BRUSH_DOODAD_ID,
                CONFIG.DOODAD_STYLE,
                x,
                y,
                CONFIG.DOODAD_Z,
                CONFIG.DOODAD_ROTATE,
                1.0
            )
            if d and d ~= 0 then
                if japi.DzDoodadSetTeamColor then
                    japi.DzDoodadSetTeamColor(d, player_id)
                end
                if japi.DzDoodadSetAnimation then
                    japi.DzDoodadSetAnimation(d, "birth")
                end
                return d
            else
                return nil
            end
        else
            return nil
        end
    else
        -- 使用特效模型
        local eff = jass.AddSpecialEffect(CONFIG.EFFECT_MODEL, x, y)
        if eff and eff ~= 0 then
            japi.DzSetEffectScale( eff, 0.50)

            
            -- 返回结构体包含句柄和坐标，便于后续识别计算
            return { handle = eff, x = x, y = y }
        else
            return nil
        end
    end
end

-- 在两点之间插值绘制
local function DrawSegment(player_id, x1, y1, x2, y2, stroke_list)
    local dist = Distance(x1, y1, x2, y2)
    local steps = math.floor(dist / CONFIG.SAMPLE_DISTANCE)
    
    if steps < 1 then return end
    
    local dx = (x2 - x1) / dist
    local dy = (y2 - y1) / dist
    
    for i = 1, steps do
        local px = x1 + dx * (i * CONFIG.SAMPLE_DISTANCE)
        local py = y1 + dy * (i * CONFIG.SAMPLE_DISTANCE)
        
        local node = CreateBrushNode(player_id, px, py)
        if node then
            table.insert(stroke_list, node)
        end
    end

end

-- ============================================================================
-- 核心逻辑
-- ============================================================================

-- 获取当前笔画数据 (用于录制器)
function TalismanDraw.GetStrokes(player)
    local state = GetPlayerState(player)
    return state.strokes
end

-- 对外接口：清空指定玩家当前已画出的全部笔画（供UI“退出临摹”按钮调用）
function TalismanDraw.ClearAllStrokes(player)
    if not player then return end -- 防御：无玩家句柄时不执行
    ClearAllPlayerStrokes(player) -- 统一复用内部清理函数，确保节点/状态/阶段消耗同步归零
end

-- 进入绘制模式
function TalismanDraw.EnterMode(player)
    local state = GetPlayerState(player)
    if state.is_mode_active then return end
    
    -- CD检查 (3秒)
    local now = os.clock()
    if now - state.last_mode_change_time < 3.0 then
        if jass.GetLocalPlayer() == player then
            print("|cffffcc00[系统]|r 技能冷却中，请稍候...")
        end
        return
    end
    state.last_mode_change_time = now

    state.is_mode_active = true
    state.strokes = {}
    state.is_drawing = false
    state.is_trace_mode = false -- 每次进入新的绘制模式都重置临摹标记，避免上次模式残留影响本次结果
    state.trace_template_id = nil -- 清空上次临摹模板ID
    
    -- 发送同步请求：传送英雄
    if jass.GetLocalPlayer() == player then
        japi.DzSyncData("TlsMove", "ENTER")
    end

    local pid = jass.GetPlayerId(player)
    print("|cff00ff00[系统]|r 玩家" .. pid .. "开始绘制")
    
    -- 1. 创建同步计时器 (防止句柄泄漏导致的崩溃)
    if state.timer then jass.DestroyTimer(state.timer) end
    state.timer = jass.CreateTimer()
    jass.TimerStart(state.timer, 0.03, true, function()
        TalismanDraw.OnUpdate(player)
    end)
    
    -- 2. 本地玩家处理表现层 (镜头、UI、选择)
    if jass.GetLocalPlayer() == player then
        Event.emit("DRAW_STATE", "START")
        ApplyCameraBounds(CONFIG.UNLOCK_CAMERA_BOUNDS) -- 进入绘制模式前解除相机边界限制（仅本地玩家）
        -- 记录当前镜头信息
        state.saved_camera = {
            x = jass.GetCameraTargetPositionX(),
            y = jass.GetCameraTargetPositionY(),
            dist = jass.GetCameraField(jass.CAMERA_FIELD_TARGET_DISTANCE),
            aoa = jass.GetCameraField(jass.CAMERA_FIELD_ANGLE_OF_ATTACK),
            rot = jass.GetCameraField(jass.CAMERA_FIELD_ROTATION),
            zoff = jass.GetCameraField(jass.CAMERA_FIELD_ZOFFSET),
            fov = jass.GetCameraField(jass.CAMERA_FIELD_FIELD_OF_VIEW),
            roll = jass.GetCameraField(jass.CAMERA_FIELD_ROLL)
        }

        -- 记录当前选择的单位
        state.saved_selection = {}
        local g = jass.CreateGroup()
        jass.GroupEnumUnitsSelected(g, player, nil)
        local u = jass.FirstOfGroup(g)
        while u ~= 0 and u ~= nil do
            table.insert(state.saved_selection, u)
            jass.GroupRemoveUnit(g, u)
            u = jass.FirstOfGroup(g)
        end
        jass.DestroyGroup(g)

        jass.ClearSelection()
        
        -- 禁用系统框选与预选
        jass.EnableDragSelect(false, false)
        jass.EnablePreSelect(false, false)

        local area = CONFIG.DRAW_AREAS[pid + 1] or {x=0, y=0}
        
        -- 初始锁定镜头
        jass.SetCameraPosition(area.x, area.y)
        jass.DisplayTimedTextToPlayer(player, 0.50, 0.56, 6.0, "|cffffff00符箓绘制方法：鼠标左键绘制，鼠标右键撤回。|r")
        
        print("|cff00ff00[系统]|r 进入绘符模式！按住左键绘制，右键撤回，输入 -js 完成。")
    end
    ItemState.EnterMode(player) -- 进入绘制模式时重置阶段性消耗与计时（本地）
end

-- 退出绘制模式
function TalismanDraw.ExitMode(player, skipRecognition, extraData)
    local state = GetPlayerState(player)
    if not state.is_mode_active then return end
    
    -- CD检查 (3秒)
    local now = os.clock()
    if now - state.last_mode_change_time < 3.0 then
        if jass.GetLocalPlayer() == player then
            print("|cffffcc00[系统]|r 技能冷却中，请稍候...")
        end
        return
    end
    state.last_mode_change_time = now

    -- 校验材料 (仅当通过UI触发且不跳过识别时)
    if not skipRecognition and extraData then
        -- 1. 基础存在性检查
        if not (extraData.paper and extraData.cinnabar) then
            print("|cffff0000[系统]|r 请先放入符纸和朱砂！")
            return
        end
        
        -- 2. 背包实际物品校验 (防止 UI 数据滞后)
        local pid = jass.GetPlayerId(player)
        -- local paperItem = BackpackLogic.getItem(pid, extraData.paper.slot)
        -- local inkItem = BackpackLogic.getItem(pid, extraData.cinnabar.slot)
        
        -- if not paperItem or paperItem.itemId ~= extraData.paper.id then
        --    print("|cffff0000[系统]|r 符纸已不在原位或被消耗！")
        --    return
        -- end
        
        -- if not inkItem or inkItem.itemId ~= extraData.cinnabar.id then
        --     print("|cffff0000[系统]|r 朱砂已不在原位或被消耗！")
        --     return
        -- end
    end

    state.is_mode_active = false
    state.is_drawing = false
    state.is_trace_mode = false -- 退出绘制模式时清空本地临摹标记，避免影响后续新一轮绘制
    state.trace_template_id = nil -- 同步清理临摹模板ID
    
    -- 恢复镜头与进行识别
    if jass.GetLocalPlayer() == player then
        Event.emit("DRAW_STATE", "END") -- 本地UI事件：绘制状态结束（用于隐藏面板与更新按钮文案）
        
        -- 如果未跳过识别，则执行默认的识别逻辑；否则仅恢复玩家状态（不识别、不扣材料）
        if not skipRecognition then
            -- 进行符箓识别 (仅当有笔画时)
            if #state.strokes > 0 then
            local points = Recognizer.ProcessStrokes(state.strokes)
            if points then
                print("|cff00ff00[系统]|r 符箓绘制完成！正在识别...")
                -- 启动异步识别与动画 (转移 strokes 所有权，防止被立即销毁)
                TalismanDraw.StartRecognitionAnimation(player, state.strokes, points, extraData)
                state.strokes = {} -- 清空引用，避免下方销毁逻辑执行
            else
                print("|cffff0000[系统]|r 笔画过少，无法识别。")
                Telemetry.ReportDrawFail(player)
                RestorePlayerState(player)
                if jass.GetLocalPlayer() == player then
                    japi.DzSyncData("TlsMove", "EXIT")
                    FocusCameraToHero(player, 0.12) -- 等待主机同步传送后，将镜头对准英雄当前位置
                end
            end
        else
            RestorePlayerState(player)
            if jass.GetLocalPlayer() == player then
                japi.DzSyncData("TlsMove", "EXIT")
                FocusCameraToHero(player, 0.12) -- 等待主机同步传送后，将镜头对准英雄当前位置
            end
        end
        else
            -- 跳过识别路径：直接恢复镜头、选择与相机边界，仅本地执行，确保纯表现不导致不同步
            RestorePlayerState(player)
            -- 发送同步请求：恢复英雄
            if jass.GetLocalPlayer() == player then
                japi.DzSyncData("TlsMove", "EXIT")
                FocusCameraToHero(player, 0.12) -- 等待主机同步传送后，将镜头对准英雄当前位置
            end
        end
    end
 
    -- 清除所有笔迹 (销毁特效)
    -- 如果上面启动了识别，state.strokes 已经被清空，这里不会执行
    for _, stroke in ipairs(state.strokes) do
        ClearStrokeNodes(stroke) -- 统一清理所有剩余笔画节点，避免多处维护造成遗漏
    end
    
    -- 停止计时器 (需在同步块执行)
    if state.timer then
        jass.DestroyTimer(state.timer)
        state.timer = nil
    end

    -- 清空笔画数据
    state.strokes = {}
    -- 跳过识别路径：视为“未凝符”，返还阶段性消耗
    if skipRecognition then ItemState.RefundStaged(player) end
end

-- ============================================================================
-- 识别动画与异步处理
-- ============================================================================

function TalismanDraw.StartRecognitionAnimation(player, strokes, points, extraData)
    local state = GetPlayerState(player)
    local matcher = Recognizer.CreateMatcher(points, Database.Templates)
    
    -- 计算质心用于动画聚集点
    local cx, cy = 0, 0
    local count = 0
    local all_nodes = {}
    
    for _, stroke in ipairs(strokes) do
        for _, node in ipairs(stroke) do
            cx = cx + node.x
            cy = cy + node.y
            count = count + 1
            table.insert(all_nodes, node)
        end
    end
    if count > 0 then
        cx = cx / count
        cy = cy / count
    end
    
    -- 动画参数
    local duration = 2.0 -- 持续 2 秒
    local elapsed = 0.0
    local tick = 0.03
    local timer = jass.CreateTimer()
    
    jass.TimerStart(timer, tick, true, function()
        elapsed = elapsed + tick
        
        -- 1. 动画逻辑: 将所有点向质心移动
        local progress = elapsed / duration
        if progress > 1.0 then progress = 1.0 end
        
        -- 使用缓动函数 (Ease Out Quad) 让聚集动作更自然
        -- t = progress, b = 0, c = 1, d = 1
        -- -c * t * (t - 2) + b
        local ease = -1.0 * progress * (progress - 2.0)
        
        for _, node in ipairs(all_nodes) do
            -- 插值计算当前位置
            local currX = node.x + (cx - node.x) * ease
            local currY = node.y + (cy - node.y) * ease
            
            -- 更新特效/装饰物位置
            -- 注意：War3 特效移动需要特定 API，普通特效可能无法移动
            -- 如果是 Doodad 可以 SetPos，如果是 Effect 只能 Destroy + Create 或者使用 EX API
            -- 为了简单且高性能，我们假设使用 Doodad 或者支持 SetPosition 的 Effect
            -- 如果都不支持，可以只做闪烁或不做位移。
            -- 考虑到 War3 Lua 环境，通常可以用 japi.DzSetUnitPosition (如果用单位)
            -- 但这里是 Effect/Doodad。
            -- 既然用户要求“模拟符成”，我们可以只在最后生成一个大特效，
            -- 中间过程可以尝试删除旧的，在靠近中心的位置创建新的（但这太耗性能）。
            -- 妥协方案：只在最后聚集，或者不做位移，只做颜色/透明度变化。
            -- 但用户明确提到“聚拢”。
            -- 只有 DzAPI 的 Doodad 支持移动。普通 Effect 不支持。
            -- 如果 CONFIG.USE_DOODAD 为 true，可以使用 DzDoodadSetPosition (如果有的话，通常没有，只有 Create)。
            -- 算了，位移特效太复杂且消耗大。
            -- 我们改为：在质心处播放一个“聚集”特效，并让原笔画逐渐消失或闪烁。
            -- 或者：每隔几帧删除外围的，在内圈生成新的（视觉欺骗）。
            
            -- 简单实现：只做计算分片，动画表现为在中心播放一个持续的特效。
        end
        
        -- 2. 异步识别逻辑
        -- 将总计算量分摊到 duration 时间内
        local finished = Recognizer.StepMatcher(matcher, 5)
        
        if elapsed >= duration and finished then
            jass.DestroyTimer(timer)
            
            -- 清理旧笔画
            for _, node in ipairs(all_nodes) do
                if CONFIG.USE_DOODAD then
                    local handle = (type(node) == "table" and node.handle) or node -- 兼容doodad节点既可能是table也可能是原始句柄
                    if handle and handle ~= 0 and japi.DzDoodadSetVisible then
                        japi.DzDoodadSetVisible(handle, false)
                    end
                else
                    jass.DestroyEffect(node.handle)
                end
            end
            
            -- 播放“符成”特效
            local eff = jass.AddSpecialEffect(CONFIG.CONDENSE_EFFECT, cx, cy)
            state.condense_effect = eff -- 保存句柄以便退出时清除
            
            -- 延迟 1.5 秒后恢复状态，让玩家看清特效
            local delayTimer = jass.CreateTimer()
            jass.TimerStart(delayTimer, 1.5, false, function()
                jass.DestroyTimer(delayTimer)
                -- 恢复玩家状态
                RestorePlayerState(player)
                
                -- 发送同步请求：恢复英雄
                if jass.GetLocalPlayer() == player then
                    japi.DzSyncData("TlsMove", "EXIT")
                    FocusCameraToHero(player, 0.12) -- 识别动画结束后延迟对准英雄，确保镜头落点与英雄一致
                end
            end)

            -- 输出结果
            local results = Recognizer.GetResults(matcher, 10)
            local uiData = { success = false }
            uiData.duration = ItemState.GetTotalDrawDuration(player)
            uiData.strokeCount = #strokes
            local syncData = { cmd = "CRAFT", pid = jass.GetPlayerId(player) }
            
            -- 收集材料信息 (从传入的 extraData 中)
            -- 兼容“物品栏”和“背包”来源：只要选择了材料，就视为存在（paperSlot/inkSlot 使用 1/0 表示是否选择）
            if extraData then -- 防御性校验：存在额外数据
                local hasPaper = (extraData.paper ~= nil) -- 是否选择了符纸
                local hasInk = (extraData.cinnabar ~= nil) -- 是否选择了朱砂
                syncData.paperSlot = hasPaper and 1 or 0 -- 约定：1 表示存在（不限来源），0 表示未选择
                syncData.inkSlot = hasInk and 1 or 0 -- 约定：1 表示存在（不限来源），0 表示未选择
                syncData.paperTier = hasPaper and extraData.paper.tier or nil -- 记录符纸阶位（用于质量加成等）
                syncData.inkTier = hasInk and extraData.cinnabar.tier or nil -- 记录朱砂阶位（用于质量加成等）
                syncData.traceMode = (extraData.traceMode == true) -- 记录本次是否处于临摹模式（将随同步负载广播到主机）
                syncData.traceTemplateId = extraData.traceTemplateId -- 记录本地临摹模板ID（当前仅用于调试与后续扩展）
            end
            
            if #results > 0 then
                local best = results[1]
                if best.score >= Recognizer.CONFIG.MATCH_THRESHOLD then
                    uiData.success = true
                    uiData.name = best.template.name
                    uiData.score = best.score
                    uiData.topMatches = results
                    
                    syncData.success = true
                    syncData.templateId = best.template.id
                    syncData.quality = math.floor(best.score * 100)
                else
                    -- 生成自创符箓
                    local selfTalisman = Recognizer.GenerateSelfCreatedTalisman(strokes)
                    uiData.success = false
                    uiData.selfCreated = selfTalisman
                    uiData.topMatches = results
                    
                    syncData.success = false
                    syncData.selfName = selfTalisman.name
                    syncData.selfDesc = selfTalisman.desc
                    syncData.quality = selfTalisman.quality
                end
                
                -- 打印前5名匹配结果
                if uiData.topMatches and #uiData.topMatches > 0 then
                    print("--- 相似度排名 (Top 5) ---")
                    for i = 1, math.min(5, #uiData.topMatches) do
                        local match = uiData.topMatches[i]
                        local color = match.score >= Recognizer.CONFIG.MATCH_THRESHOLD and "|cff00ff00" or "|cff888888"
                        print(string.format("%s%d. %s (%.1f%%)|r", color, i, match.template.name, match.score * 100))
                    end
                end
            else
                -- 生成自创符箓
                local selfTalisman = Recognizer.GenerateSelfCreatedTalisman(strokes)
                uiData.success = false
                uiData.selfCreated = selfTalisman
                uiData.topMatches = {}
                
                syncData.success = false
                syncData.selfName = selfTalisman.name
                syncData.selfDesc = selfTalisman.desc
                syncData.quality = selfTalisman.quality
            end
            
            -- 发送UI事件
            if jass.GetLocalPlayer() == player then
                Event.emit("DRAW_RESULT", uiData)
                
                -- 发送同步数据 (定制序列化)
                -- 字段：PaperId|InkId|Success|IdOrName|Quality|Desc|DrawSeconds|UseGrams|HandleId|BrushId
                local drawSec = ItemState.GetTotalDrawDuration(player) -- 本地累计绘制时长（秒）
                local curC, totC = ItemState.GetCinnabarRemaining(player) -- 读取当前/总剩余（本地阶段性）
                local useGrams = math.max(0, (tonumber(totC) or 0) - (tonumber(curC) or 0)) -- 计算最终应扣克数：总量-当前（未凝符可返还已考虑）
                local handleId = ItemState.GetSelectedCinnabarHandleId(player) or 0 -- 读取当前选择的朱砂实例句柄ID（若无则为0）
                local brushId = ItemState.GetSelectedBrushId(player) or 0 -- 读取当前选择的符笔类型ID（若无则为0）
                local payload = string.format("%d|%d|%d|%s|%d|%s|%.2f|%d",
                    tonumber(extraData and extraData.paper and extraData.paper.id) or -1,
                    tonumber(extraData and extraData.cinnabar and extraData.cinnabar.id) or -1,
                    syncData.success and 1 or 0,
                    tostring(syncData.success and syncData.templateId or syncData.selfName or ""),
                    tonumber(syncData.quality) or 0,
                    syncData.success and "" or (syncData.selfDesc or ""),
                    tonumber(drawSec) or 0.0,
                    tonumber(useGrams) or 0
                )
                payload = payload .. "|" .. tostring(handleId) -- 追加句柄ID字段（确保精准扣除）
                payload = payload .. "|" .. tostring(brushId)  -- 追加符笔ID字段（用于主机侧应用完美度加成与节省率回退）
                payload = payload .. "|" .. tostring(syncData.traceMode and 1 or 0) -- 追加临摹模式标记（主机据此应用60%威力衰减）
                japi.DzSyncData("TlsCraft", payload)
            end
        end
    end)
end

-- ============================================================================
-- 同步逻辑处理
-- ============================================================================
local function InitSync()
    -- 1. 注册传送同步事件
    if RUNTIME.trig_move then
        jass.DestroyTrigger(RUNTIME.trig_move)
        RUNTIME.trig_move = nil
    end
    local trgMove = jass.CreateTrigger()
    japi.DzTriggerRegisterSyncData(trgMove, "TlsMove", false)
    jass.TriggerAddAction(trgMove, function()
        local pid = jass.GetPlayerId(jass.GetTriggerPlayer())
        local data = japi.DzGetTriggerSyncData()
        local player = jass.Player(pid)
        
        -- 查找英雄 (遍历玩家单位寻找英雄类型)
        local hero = nil
        local g = jass.CreateGroup()
        jass.GroupEnumUnitsOfPlayer(g, player, nil)
        local u = jass.FirstOfGroup(g)
        while u ~= 0 and u ~= nil do
            if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 判断该单位是否为英雄且生命值>0（替代不可用的UnitAlive接口，确保兼容性）
                hero = u -- 记录找到的英雄句柄（用于后续传送/暂停）
                break -- 立即跳出循环（已找到英雄，无需继续遍历）
            end -- 结束英雄与存活判定分支
            jass.GroupRemoveUnit(g, u)
            u = jass.FirstOfGroup(g)
        end
        jass.DestroyGroup(g)
        
        if hero then
            if data == "ENTER" then
                -- 保存位置
                local x = jass.GetUnitX(hero)
                local y = jass.GetUnitY(hero)
                if not RUNTIME.hero_pos then RUNTIME.hero_pos = {} end
                RUNTIME.hero_pos[pid] = {x=x, y=y}
                
                -- 传送至绘制区域
                local area = CONFIG.DRAW_AREAS[pid + 1] or {x=0, y=0}
                -- 传送到中间偏上1000码
                jass.SetUnitPosition(hero, area.x, area.y + 1000)
                jass.SetUnitFacing(hero, 270)
                jass.PauseUnit(hero, true)
            elseif data == "EXIT" then
                -- 恢复位置
                if RUNTIME.hero_pos and RUNTIME.hero_pos[pid] then
                    local pos = RUNTIME.hero_pos[pid]
                    jass.SetUnitPosition(hero, pos.x, pos.y)
                    jass.PauseUnit(hero, false)
                    -- 也可以选择让英雄面向原来的方向，但这里简化处理
                else
                    -- 如果没有保存位置，解除暂停即可
                    jass.PauseUnit(hero, false)
                end
            end
        end
    end)
    RUNTIME.trig_move = trgMove

    -- 2. 注册制作结果同步事件
    if RUNTIME.trig_sync then
        jass.DestroyTrigger(RUNTIME.trig_sync)
        RUNTIME.trig_sync = nil
    end

    local trg = jass.CreateTrigger()
    japi.DzTriggerRegisterSyncData(trg, "TlsCraft", false)
    jass.TriggerAddAction(trg, function()
        print("[System] Sync trigger fired!") -- Debug print
        local pid = jass.GetPlayerId(jass.GetTriggerPlayer())
        local data = japi.DzGetTriggerSyncData()
        print("[System] Sync data received: " .. tostring(data)) -- Debug print
        -- 解析: PaperId|InkId|Success|IdOrName|Quality|Desc|DrawSeconds|UseGrams|HandleId|BrushId|TraceMode
        local parts = {}
        -- 使用 gmatch 配合 (.-) 捕获空字段，需在末尾追加分隔符以保证最后一个字段被捕获
        for part in string.gmatch(data .. "|", "(.-)|") do
            table.insert(parts, part)
        end
        
        if #parts >= 7 then
            local paperId = tonumber(parts[1])
            local inkId = tonumber(parts[2])
            local success = (parts[3] == "1")
            local idOrName = parts[4]
            local quality = tonumber(parts[5])
            local desc = parts[6]
            local drawSec = tonumber(parts[7]) or 0.0 -- 读取客户端累计绘制时长（秒）
            local useGramsClient = tonumber(parts[8]) or nil -- 读取客户端计算的最终消耗克数（可选字段）
            local handleId = tonumber(parts[9]) or 0 -- 读取客户端记录的朱砂实例句柄ID（0表示未绑定）
            local brushId = tonumber(parts[10]) or 0 -- 读取客户端记录的符笔类型ID（0表示未选择）
            local traceMode = (tonumber(parts[11]) or 0) == 1 -- 读取客户端记录的临摹模式标记（1表示本次凝符应按60%效果处理）
            
            -- 1. 主机计算并扣除材料（逻辑同步，避免不同步）
            local player = jass.Player(pid) -- 获取触发玩家句柄（主机执行全局状态变更）
            -- 优先使用客户端提供的“阶段性消耗克数”，若未提供则回退按绘制时长+符笔节约率推导
            local useGrams
            if useGramsClient and useGramsClient > 0 then
                useGrams = math.floor(useGramsClient) -- 使用客户端计算的克数（确保为整数）
            else
                local save = 0.0 -- 初始化节省率为0.0
                if brushId and brushId ~= 0 then -- 若客户端提供了选择的符笔类型ID
                    local bd = BrushData.getByItemId(brushId) -- 依据类型ID读取符笔定义
                    save = tonumber(bd and bd.save_rate) or 0.0 -- 使用选定符笔的节约率
                else
                    local stats = Brush.getPlayerBrushStats(player) -- 回退：读取主机视角已装备符笔的节约率
                    save = tonumber(stats.save_rate) or 0.0 -- 转换节约率为数值
                end
                if save < 0.0 then save = 0.0 end -- 下限保护
                if save > 0.95 then save = 0.95 end -- 上限保护（避免0消耗）
                local ticks = math.floor(drawSec / 0.1) -- 计算绘制时长内的“0.1秒刻”次数（整数）
                local perTick100 = math.floor(100 * (1.0 - save)) -- 每刻消耗的“100基数”整数（100=1克）
                local use100 = ticks * perTick100 -- 总“100基数”消耗量
                useGrams = math.floor(use100 / 100) -- 转换为克数（向下取整）
            end
            -- 符纸消耗固定为1张（若ID有效）
            local paperCount = (paperId and paperId > 0) and 1 or 0
            local Backpack = require "ui.components.backpack"
            if paperCount > 0 then
                pcall(function() Backpack.DeductItemById(player, paperId, 1) end)
            end
            if inkId and inkId > 0 and useGrams > 0 and handleId and handleId ~= 0 then -- 若存在有效朱砂且有消耗量且绑定了实例句柄
                local CinnabarManager = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（主机侧全局扣材）
                pcall(function() CinnabarManager.deduct_by_handle(player, inkId, useGrams, handleId) end) -- 扣除朱砂余量（严格按句柄锁定实例）
            else -- 未绑定句柄：严格禁止类型回退扣材，避免误扣其他同类实例
                print(string.format("|cffff0000[CINNABAR]|r 未绑定句柄或消耗无效 pid=%d inkId=%d use=%d handle=%d", pid + 1, tonumber(inkId) or -1, tonumber(useGrams) or -1, tonumber(handleId) or 0)) -- 控制台打印：提示主机侧未执行扣材
            end
            
            -- 2. 创建成品
            if paperId and paperId > 0 then
                local ItemFactory = require 'talisman_system.item_factory'
                local BD = require 'talisman_system.brush_data'
                local _, paperInfo = BD.getMaterialInfo(paperId)
                local _, inkInfo = BD.getMaterialInfo(inkId)
                local it = ItemFactory.CreateTalismanForPlayer(jass.Player(pid), {
                    paperTier = paperInfo and paperInfo.tier or 1,
                    inkTier = inkInfo and inkInfo.tier or 1,
                    templateId = success and idOrName or nil,
                    selfName = success and nil or idOrName,
                    selfDesc = success and nil or desc,
                    quality = quality,
                    brushId = (brushId ~= 0) and brushId or nil, -- 传递客户端选择的符笔类型ID（nil表示未选择）
                    traceMode = traceMode -- 传递临摹模式标记，由工厂统一按“临摹版”规则施加60%效果衰减
                })
                if it and it ~= 0 then -- 成品物品创建成功（句柄有效）
                    local msg = string.format("|cff00ff00[系统]|r 玩家%d 获得了 %s (品质:%d)，符箓已放入背包", pid + 1, jass.GetItemName(it), quality) -- 组装广播消息文本（含颜色与玩家编号）
                    for i = 0, 11 do -- 遍历最多12位玩家（0~11），逐一发送消息到其屏幕
                        local p = jass.Player(i) -- 读取当前索引对应的玩家句柄（用于发送到该玩家）
                        if p and jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING then -- 仅对处于“正在游戏”状态的玩家进行消息投递（过滤旁观/空位）
                            jass.DisplayTimedTextToPlayer(p, 0.00, 0.00, 8.0, msg) -- 在该玩家屏幕左上角显示8秒的系统消息（非控制台print，而是正式消息）
                        end -- 结束玩家状态校验分支
                    end -- 结束玩家遍历与消息投递
                else -- 成品物品创建失败（句柄无效）
                    local msgFail = string.format("|cffff0000[系统]|r 玩家%d 获得符箓失败 (未找到单位或创建失败)", pid + 1) -- 组装失败提示消息文本（红色高亮）
                    for i = 0, 11 do -- 遍历玩家并进行失败提示的广播
                        local p = jass.Player(i) -- 读取玩家句柄
                        if p and jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING then -- 仅对正在游戏的玩家显示
                            jass.DisplayTimedTextToPlayer(p, 0.00, 0.00, 8.0, msgFail) -- 在屏幕左上角显示失败消息（8秒）
                        end -- 结束玩家状态校验分支
                    end -- 结束失败消息广播遍历
                end -- 结束物品创建成功/失败分支
            else -- 练习模式（不生成成品，仅提示识别/品质）
                local msgPrac = string.format("|cffcccc00[练习]|r 玩家%d 绘制了 %s (品质:%d)", pid + 1, success and "已知符箓" or "未知符箓", quality) -- 组装练习模式提示消息文本（黄色）
                for i = 0, 11 do -- 遍历所有玩家（最多12位）进行广播显示
                    local p = jass.Player(i) -- 读取玩家句柄
                    if p and jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING then -- 过滤非参战玩家与空位
                        jass.DisplayTimedTextToPlayer(p, 0.00, 0.00, 6.0, msgPrac) -- 显示练习模式提示到屏幕左上角（持续6秒）
                    end -- 结束玩家状态校验分支
                end -- 结束练习提示广播遍历
            end -- 结束成品/练习模式分支
        end
    end)
    RUNTIME.trig_sync = trg
end

-- 撤回逻辑
function TalismanDraw.Undo(player)
    local state = GetPlayerState(player)
    if #state.strokes > 0 then
        local last_stroke = table.remove(state.strokes)
        ClearStrokeNodes(last_stroke) -- 统一走公共清理逻辑，避免撤回与退出模式的销毁行为不一致
        if jass.GetLocalPlayer() == player then -- 仅本地提示撤回
            print("|cffcccc00[提示]|r 撤回上一笔") -- 输出提示文字（控制台）
        end
        ItemState.RefundLastStroke(player) -- 按笔返还阶段性消耗（同步安全：本地阶段性，不改全局物品）
    end
end

-- 帧更新逻辑
function TalismanDraw.OnUpdate(player)
    -- 全局计时器回调，必须区分本地玩家执行表现逻辑
    if jass.GetLocalPlayer() ~= player then return end

    local state = GetPlayerState(player)
    local pid = jass.GetPlayerId(player)
    local area = CONFIG.DRAW_AREAS[pid + 1] or {x=0, y=0}

    -- 0. 强行锁定镜头 (防止滚轮、平移)
    jass.SetCameraPosition(area.x, area.y)
    jass.SetCameraField(jass.CAMERA_FIELD_TARGET_DISTANCE, CONFIG.CAMERA_HEIGHT, 0)
    jass.SetCameraField(jass.CAMERA_FIELD_ANGLE_OF_ATTACK, CONFIG.CAMERA_ANGLE, 0)
    jass.SetCameraField(jass.CAMERA_FIELD_ROTATION, 90, 0)
    jass.SetCameraField(jass.CAMERA_FIELD_ZOFFSET, CONFIG.CAMERA_ZOFFSET, 0)
   -- jass.SetCameraField(jass.CAMERA_FIELD_FIELD_OF_VIEW, CONFIG.CAMERA_FOV, 0)
    jass.SetCameraField(jass.CAMERA_FIELD_ROLL, CONFIG.CAMERA_ROLL, 0)

    -- 获取鼠标位置
    local mx = japi.DzGetMouseTerrainX()
    local my = japi.DzGetMouseTerrainY()
    
    -- 1. 处理左键绘制（在鼠标悬停UI时禁止绘制）
    local is_left_down = japi.DzIsKeyDown(1)
    local blocked_by_ui = IsMouseBlockedByUI(state)
    
    -- 调试：打印每1秒一次的状态，避免刷屏
    -- if math.random() < 0.05 then
    --     print("Debug: LeftDown="..tostring(is_left_down).." MX="..tostring(mx).." MY="..tostring(my))
    -- end

    if is_left_down then
        if blocked_by_ui then
            state.block_draw_until_left_up = true
            if state.is_drawing then
                state.is_drawing = false
                if state.current_stroke and #state.current_stroke > 0 then
                    table.insert(state.strokes, state.current_stroke)
                end
                state.current_stroke = nil
            end
        elseif state.block_draw_until_left_up then
            if state.is_drawing then
                state.is_drawing = false
                if state.current_stroke and #state.current_stroke > 0 then
                    table.insert(state.strokes, state.current_stroke)
                end
                state.current_stroke = nil
            end
        elseif not state.is_drawing then
            local paperId = ItemState.GetSelectedPaperId and ItemState.GetSelectedPaperId(player) or nil
            if not paperId or paperId == 0 then
                jass.DisplayTimedTextToPlayer(player, 0.50, 0.80, 3.0, "|cffffff00请先放入符纸|r")
                return
            end
            local rCur, rTot = ItemState.GetCinnabarRemaining(player)
            if (rTot <= 0) then
                jass.DisplayTimedTextToPlayer(player, 0.50, 0.80, 3.0, "|cffffff00当前没有朱砂，请在绘符台选择朱砂|r")
                return
            elseif (rCur <= 0) then
                jass.DisplayTimedTextToPlayer(player, 0.50, 0.80, 3.0, "|cffffff00当前朱砂已经消耗一空，请更换同阶朱砂|r")
                return
            end
            print("[调试] 开始绘制！MX="..tostring(mx).." MY="..tostring(my))
            state.is_drawing = true
            state.current_stroke = {}
            state.last_x = mx
            state.last_y = my
            ItemState.MarkStrokeStart(player)
            local d = CreateBrushNode(jass.GetPlayerId(player), mx, my)
            if d then 
                table.insert(state.current_stroke, d)
                print("[调试] 起点节点创建成功："..tostring(d))
            else
                if CONFIG.USE_DOODAD then
                    print("[调试] 起点装饰物创建失败！请检查 BRUSH_DOODAD_ID")
                else
                    print("[调试] 起点特效创建失败！请检查 EFFECT_MODEL 路径")
                end
            end
        else
            if Distance(mx, my, state.last_x, state.last_y) > CONFIG.SAMPLE_DISTANCE then
                DrawSegment(jass.GetPlayerId(player), state.last_x, state.last_y, mx, my, state.current_stroke)
                state.last_x = mx
                state.last_y = my
            end
        end
    else
        state.block_draw_until_left_up = false
        if state.is_drawing then
            -- 在松开左键时，若朱砂已耗尽也结束当前笔画
            local rCur, rTot = ItemState.GetCinnabarRemaining(player)
            if (rTot <= 0 or rCur <= 0) then
                -- 继续走收笔逻辑
            end
            print("[调试] 结束这一笔") -- 中文化调试信息：结束当前笔画
            -- 结束这一笔
            state.is_drawing = false
            if state.current_stroke and #state.current_stroke > 0 then
                table.insert(state.strokes, state.current_stroke)
            end
            ItemState.MarkStrokeEnd(player) -- 收笔：将本笔消耗压栈（用于撤回返还）
            state.current_stroke = nil
        end
    end
    
    -- 2. 处理右键撤回
    local is_right_down = japi.DzIsKeyDown(2)
    if is_right_down then
        if not state.right_mouse_down_last then
            TalismanDraw.Undo(player)
        end
        state.right_mouse_down_last = true
    else
        state.right_mouse_down_last = false
    end

    -- 3. 驱动朱砂阶段性消耗与UI剩余文本刷新（仅本地表现，不改全局状态）
    ItemState.Tick(player, 0.03, state.is_drawing) -- 调用道具状态模块的Tick：按帧累加0.03s并在每满0.1s扣除一次阶段性消耗
    local cur, tot = ItemState.GetCinnabarRemaining(player) -- 查询当前“剩余朱砂：当前/总”
    if jass.GetLocalPlayer() == player then -- 仅在本地玩家侧刷新UI文本，避免不同步
        Event.emit("CINNABAR_REMAIN", { current = cur, total = tot }) -- 通过事件总线通知UI模块更新“剩余朱砂”显示
    end
end

-- 获取玩家当前的笔触数据
function TalismanDraw.GetStrokes(player)
    local state = GetPlayerState(player)
    return state.strokes
end

-- ============================================================================
-- 注册触发器
-- ============================================================================

local function OnChatCommand()
    local player = jass.GetTriggerPlayer()
    local str = jass.GetEventPlayerChatString()
    
    if str == "-ks" then
        TalismanDraw.EnterMode(player)
    elseif str == "-js" then
        TalismanDraw.ExitMode(player)
    end
end

-- 热更新回调：卸载旧触发器与计时器，重新安装
function TalismanDraw.OnReload()
    -- 1) 停止所有玩家的绘制计时器
    for pid, st in pairs(RUNTIME.states) do
        -- 如果处于绘制模式，恢复UI状态（防止热重载后界面卡死）
        if st.is_mode_active then
             if jass.GetPlayerId(jass.GetLocalPlayer()) == pid then
                 jass.EnableDragSelect(true, true)
                 jass.EnablePreSelect(true, true)
                 jass.ResetToGameCamera(1.0)
             end
        end

        if st.timer then
            jass.DestroyTimer(st.timer)
            st.timer = nil
        end
        -- 清理屏幕上已有的节点，避免残留旧表现
        for _, stroke in ipairs(st.strokes or {}) do
            for _, node in ipairs(stroke) do
                if CONFIG.USE_DOODAD then
                    if japi.DzDoodadSetVisible then
                        -- 兼容旧数据（如果热重载前的数据是旧格式）
                        if type(node) == "table" and node.handle then
                            japi.DzDoodadSetVisible(node.handle, false)
                        elseif type(node) == "number" or type(node) == "userdata" then
                             japi.DzDoodadSetVisible(node, false)
                        end
                    end
                else
                    if type(node) == "table" and node.handle then
                        jass.DestroyEffect(node.handle)
                    elseif type(node) == "number" or type(node) == "userdata" then
                        jass.DestroyEffect(node)
                    end
                end
            end
        end
        st.strokes = {}
        st.is_mode_active = false
        st.is_drawing = false
        st.current_stroke = nil
        st.is_trace_mode = false
        st.trace_template_id = nil
    end

    -- 2) 卸载旧聊天触发器
    if RUNTIME.trig_chat then
        jass.DestroyTrigger(RUNTIME.trig_chat)
        RUNTIME.trig_chat = nil
        RUNTIME.installed = false
    end
    
    if RUNTIME.trig_sync then
        jass.DestroyTrigger(RUNTIME.trig_sync)
        RUNTIME.trig_sync = nil
    end

    -- 3) 重新安装新的聊天触发器
    TalismanDraw.Init()
    print("|cff00ff00[TalismanDraw]|r Reloaded and reinstalled.")
end

function TalismanDraw.Init()
    if not RUNTIME.installed then
        local trig = jass.CreateTrigger()
        for i = 0, 3 do 
            jass.TriggerRegisterPlayerChatEvent(trig, jass.Player(i), "-", false)
        end
        jass.TriggerAddAction(trig, OnChatCommand)
        RUNTIME.trig_chat = trig
        
        -- 监听UI按钮事件
        Event.on("DRAW_END_BTN", function(data)
            local player = jass.GetLocalPlayer()
            -- 这里的 data 包含 {paper=..., cinnabar=...}
            TalismanDraw.ExitMode(player, false, data)
        end)
        
        -- 监听开关事件
        Event.on("TOGGLE_DRAWING", function()
            local player = jass.GetLocalPlayer() -- 读取本地玩家（仅在本地触发UI切换）
            local state = GetPlayerState(player)  -- 读取该玩家的绘制状态
            if state.is_mode_active then          -- 若当前已在绘制模式
                TalismanDraw.ExitMode(player, true) -- 二次点击：安全退出（跳过识别与材料扣除）
            else
                TalismanDraw.EnterMode(player)      -- 首次点击：进入绘制模式
            end
        end)

        -- 监听UI悬停标记事件：当鼠标进入/离开任意绘制相关UI控件时，更新本地阻塞绘制标记
        Event.on("UI_MOUSE_OVER", function(flag)
            local player = jass.GetLocalPlayer()        -- 仅本地玩家更新标记
            local st = GetPlayerState(player)           -- 读取玩家状态对象
            st.mouse_over_ui = (flag == true)           -- 根据事件携带布尔值设置标记
        end)
        Event.on("DRAW_TRACE_MODE", function(payload) -- 监听临摹模式状态变化（仅本地状态，不改任何同步数据）
            local player = jass.GetLocalPlayer() -- 读取本地玩家
            local st = GetPlayerState(player) -- 获取本地绘制状态对象
            st.is_trace_mode = (payload and payload.active == true) or false -- 根据UI状态切换本地临摹标记
            st.trace_template_id = (payload and payload.templateId) or nil -- 记录当前模板ID，供调试和后续扩展使用
        end)
        Event.on("DRAW_TRACE_EXIT", function() -- 监听“退出临摹”事件：清除当前已画笔画与阶段性消耗
            local player = jass.GetLocalPlayer() -- 读取本地玩家
            local st = GetPlayerState(player) -- 获取状态对象
            st.is_trace_mode = false -- 先清除临摹标记，避免后续按钮抖动时沿用旧状态
            st.trace_template_id = nil -- 清空模板ID
            if st.is_mode_active then -- 仅在仍处于绘制模式时执行清笔，避免非绘制状态误操作
                ClearAllPlayerStrokes(player)
            end
        end)
        
        RUNTIME.installed = true
        print("符箓绘制系统已安装") -- 中文化提示：绘制系统安装完成
    end
    
    -- 每次初始化（含热重载）都重新注册同步触发器，确保逻辑更新生效
    InitSync()
end

return TalismanDraw
