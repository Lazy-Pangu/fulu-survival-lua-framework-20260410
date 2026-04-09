local CJ = require "jass.common" -- 引入JASS通用接口库
local BJ = require "blizzard" -- 引入Blizzard封装库
local attr = require "attribute_system" -- 引入属性系统模块
local japi = require "jass.japi" -- 引入JAPI扩展库
local Env = require "world.random_env" -- 引入世界生成模块
local Drops = require "world.drop_module" -- 引入掉落模块（用于难度映射与统一掉落处理）
local Telemetry = require "platform.telemetry"

local M = {} -- 定义本模块导出表

--============================
-- 基础工具与同步随机包装
--============================

local function fourcc(s) -- 定义FourCC工具函数
    if type(s) == "number" then return s end
    if type(s) ~= "string" or #s < 4 then return 0 end
    if CJ.FourCC then return CJ.FourCC(s) end
    local b1, b2, b3, b4 = string.byte(s, 1, 4)
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
end

local function clamp(v, a, b) -- 定义数值夹取函数
    if v < a then return a end
    if v > b then return b end
    return v
end

local function rand_int(a, b) -- 定义同步随机整数包装
    return CJ.GetRandomInt(a, b)
end

local function rand_choice(t) -- 从列表中随机选一个
    if not t or #t == 0 then return nil end
    return t[rand_int(1, #t)]
end

--============================
-- 配置：群落类型与名称库
--============================

local ENEMY_PLAYER = CJ.Player(11) -- 敌对单位归属玩家
local DIFFICULTY = 1.0 -- 难度系数
local GHOST_UNIT_ID = fourcc('h002')
local GHOST_NAME = "|cffd8d8ff幽灵鬼|r"
local GHOST_SPAWN_EFFECT = "Abilities\\Spells\\Undead\\AnimateDead\\AnimateDeadTarget.mdl" -- 幽灵鬼生成特效
local GHOST_WAVE_FIRST_DELAY = 20.0  -- 第一波生成延迟（秒）
local GHOST_WAVE_INTERVAL = 120.0  -- 每波生成间隔（秒）
local GHOST_WAVE_COUNT = 5  -- 总波数  
local GHOST_BATCH_COUNT = 1  -- 每波生成单位数量
local GHOST_BATCH_INTERVAL = 0.50  -- 每波生成单位间隔（秒）
local GHOST_SAFE_RADIUS = 1800.0  -- 安全半径（单位）
local GHOST_PURSUIT_RANGE = 99999.0  -- 追逐范围（单位）
local GHOST_DISABLE_CREEP_GUARD = true  -- 是否禁用 creep 保护
local GHOST_GROWTH_RATE = 1.20  -- 增长率
local GHOST_BASE_HP = 200  -- 基础生命值
local GHOST_BASE_ATK = 20  -- 基础攻击值20点
local GHOST_SPAWN_DELAY = 0.35  -- 生成延迟（秒）
local GHOST_AI_CHECK_INTERVAL = 0.35  -- AI检查间隔（秒）：缩短重下令间隔，减少“发现-折返-再发现”的来回抖动
local GHOST_AI_SEARCH_RANGE = 99999.0  -- AI搜索范围（单位）：全图搜索，避免因局部范围不足导致丢失目标后回家
local ORDER_ATTACK = 851983  -- 命令攻击（原始码851983）
local WaveState = {
    started = false,
    current_wave = 0,
    wave_timer = nil,
    ghost_ai_timer = nil,
}
local InitState = {
    started = false,
    wait_timer = nil,
}
local _ghost_spawn_fail_warned = false
local CLEANED_SPAWN_AREAS = {} -- 记录已清理过的刷怪坐标，避免同点重复清障造成额外卡顿

-- 怪物类型定义
local BOSS_UNITS = { -- 妖兽Boss马甲映射（按阶位选择单位原始ID）
    [1] = fourcc('Umo1'), -- 一阶・青纹妖兽
    [2] = fourcc('Umo2'), -- 二阶・赤爪灵兽
    [3] = fourcc('Umo3'), -- 三阶・玄鳞妖物
    [4] = fourcc('Umo4'), -- 四阶・幽冥大妖
    [5] = fourcc('Umo5'), -- 五阶・洪荒神兽
    [6] = fourcc('Umo6'), -- 六阶・太古凶兽
}
local BOSS_NAMES = { -- 妖兽Boss显示名称（与物编一致，带颜色）
    [1] = "|cffffffff一阶・青纹妖兽|r",
    [2] = "|cff00ff00二阶・赤爪灵兽|r",
    [3] = "|cff00ccff三阶・玄鳞妖物|r",
    [4] = "|cffa020f0四阶・幽冥大妖|r",
    [5] = "|cffffa500五阶・洪荒神兽|r",
    [6] = "|cffff0000六阶・太古凶兽|r",
}
local WOOD_NAMES = { -- 神木显示名称（与物编一致，带颜色）
    [1] = "|cffffffff梧桐神木・一阶|r",
    [2] = "|cff00ff00沉阴神木・二阶|r",
    [3] = "|cff00ccff雷击神木・三阶|r",
    [4] = "|cffa020f0养魂神木・四阶|r",
    [5] = "|cffffa500建木神树・五阶|r",
    [6] = "|cffff0000扶桑神树・六阶|r",
}
local ORE_NAMES = { -- 朱砂矿簇显示名称（与物编一致）
    Uor1 = "朱砂矿簇・微末",
    Uor2 = "朱砂矿簇・初成",
    Uor3 = "朱砂矿簇・成熟",
    Uor4 = "朱砂矿簇・丰饶",
    Uor5 = "朱砂矿簇・天蕴",
}

-- 单位模型配置（可在此表中按原始码覆盖模型路径；为空则沿用物编）
local UNIT_MODELS = {
    --妖兽模型配置
    -- Umo1 = "boss\\1.mdx'",  -- 一阶・青纹妖兽  
    -- Umo2 = "boss\\2.mdx'",  -- 二阶・赤爪灵兽
    -- Umo3 = "boss\\3.mdx'",  -- 三阶・玄鳞妖物   
    -- Umo4 = "boss\\4.mdx'",  -- 四阶・幽冥大妖
    -- Umo5 = "boss\\5.mdx'",  -- 五阶・洪荒神兽
    -- Umo6 = "boss\\6.mdx'",  -- 六阶・太古凶兽
    -- 神木模型统一为 Tree of Life
    Uwd1 = "shumu\\1997.mdx",
    Uwd2 = "shumu\\1997.mdx",
    Uwd3 = "shumu\\1997.mdx",
    Uwd4 = "shumu\\1997.mdx",
    Uwd5 = "shumu\\1997.mdx",
    Uwd6 = "shumu\\1997.mdx",
    -- 朱砂矿簇模型统一为 RockChunks_Portrait
    Uor1 = "Doodads\\Terrain\\Portraits\\RockChunks_Portrait\\RockChunks_Portrait.mdl",
    Uor2 = "Doodads\\Terrain\\Portraits\\RockChunks_Portrait\\RockChunks_Portrait.mdl",
    Uor3 = "Doodads\\Terrain\\Portraits\\RockChunks_Portrait\\RockChunks_Portrait.mdl",
    Uor4 = "Doodads\\Terrain\\Portraits\\RockChunks_Portrait\\RockChunks_Portrait.mdl",
    Uor5 = "Doodads\\Terrain\\Portraits\\RockChunks_Portrait\\RockChunks_Portrait.mdl",
}

-- 按阶位进行体型缩放（1.0~3.0）
local SCALE_BY_TIER = {
    [1] = 1.0,
    [2] = 1.3,
    [3] = 1.6,
    [4] = 1.5,
    [5] = 1.5,
    [6] = 0.5,
}

-- 按阶位设置“移动高度/悬浮高度”（单位码）                           -- 新增配置表：指定阶位对应的飞行高度（用于视觉悬浮）
local HEIGHT_BY_TIER = {                                       -- 定义按阶位的移动高度映射表（仅配置需要改变的阶位）
    [1] = 230,                                                 -- 一阶单位的移动高度设为230
    [3] = 230,                                                 -- 三阶单位的移动高度设为230
}                                                              -- 结束高度映射表定义

-- 资源统一底座与分阶光团特效
local FX_RED   = "effect\\Ember Red.mdx"
local FX_COLOR = {
    [1] = "effect\\Ember Blue.mdx",
    [2] = "effect\\Ember Green.mdx",
    [3] = "effect\\Ember Purple.mdx",
    [4] = "effect\\Ember Red.mdx",
    [5] = "effect\\Ember Teal.mdx",
    [6] = "effect\\Ember Yellow.mdx",
}

local BASE_HP  = 200
local BASE_ATK = 12

--============================
-- 玩家人数统计
--============================

local function get_player_count()
    local cnt = 0
    for i = 0, 15 do
        local p = CJ.Player(i)
        local is_playing = CJ.GetPlayerSlotState(p) == CJ.PLAYER_SLOT_STATE_PLAYING
        local is_user    = CJ.GetPlayerController(p) == CJ.MAP_CONTROL_USER
        if is_playing and is_user then cnt = cnt + 1 end
    end
    if cnt < 1 then cnt = 1 end
    return cnt
end


--============================
-- 属性设置与模型/名称应用
--============================

local function apply_stats(u, hp, atk)
    if not u then return end
    local target_hp = math.floor(hp or BASE_HP)
    local target_atk = math.floor(atk or BASE_ATK)
    attr.set_max_life(u, target_hp)
    attr.set_attack_bonus(u, target_atk)
    local t0 = CJ.CreateTimer()
    CJ.TimerStart(t0, 0.00, false, function()
        attr.set_life_current(u, target_hp)
        CJ.DestroyTimer(t0)
    end)
end

local function apply_visuals(u, scale) -- 精简外观应用：仅允许体型缩放（名称与模型由物编马甲决定）
    if not u then return end -- 防御性：单位句柄必须有效
    CJ.SetUnitScale(u, scale or 1.0, scale or 1.0, scale or 1.0) -- 设置单位体型缩放（默认1.0）
end -- 结束精简外观应用

local function apply_movement_height(u, height)                 -- 定义函数：应用单位的移动高度（使用乌鸦形态技巧临时开启飞行高度）
    if not u or not height then return end                      -- 防御性：单位有效且高度数值存在
    local abil = fourcc('Amrf')                                 -- 读取乌鸦形态技能的FourCC（用于开启高度修改）
    if CJ.UnitAddAbility then                                   -- 防御性：接口存在才调用（兼容性考虑）
        CJ.UnitAddAbility(u, abil)                              -- 临时添加乌鸦形态（允许修改飞行高度）
    end                                                         -- 结束接口存在分支
    CJ.SetUnitFlyHeight(u, height, 0.00)                        -- 设置单位飞行高度为指定值，速度0表示瞬间生效
    if CJ.UnitRemoveAbility then                                -- 防御性：接口存在才调用（兼容性考虑）
        CJ.UnitRemoveAbility(u, abil)                           -- 立刻移除乌鸦形态（保留已设置的高度，同时恢复原本移动类型）
    end                                                         -- 结束接口存在分支
end                                                             -- 结束apply_movement_height定义

local function set_unit_name(u, name) -- 显式设置单位显示名称（修复“Default string”问题）
    if not u or not name or name == "" then return end -- 防御性：单位与名称有效
    if japi and japi.DzSetUnitName then 
        japi.DzSetUnitName(u, name) -- 即刻设置一次（创建当帧）
        local t0 = CJ.CreateTimer() -- 立即后的一次重试（0.00秒，保证引擎创建完成）
        CJ.TimerStart(t0, 0.00, false, function()
            japi.DzSetUnitName(u, name) -- 再次设置（确保渲染层拿到正确文本）
            CJ.DestroyTimer(t0) -- 销毁计时器句柄
        end)
        local t1 = CJ.CreateTimer() -- 延迟重试（0.10秒，兜底）
        CJ.TimerStart(t1, 0.10, false, function()
            japi.DzSetUnitName(u, name) -- 第三次兜底设置
            CJ.DestroyTimer(t1) -- 销毁计时器句柄
        end)
    end -- 使用平台API设置单位名称
end -- 结束名称设置函数

local function set_unit_proper_name_if_hero(u, proper) -- 若单位为英雄则设置“英雄称谓”（解决顶部显示Default string）
    if not u or not proper or proper == "" then return end -- 防御性：单位与称谓有效
    if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) and japi and japi.DzSetUnitProperName then -- 仅对英雄单位生效
        japi.DzSetUnitProperName(u, proper) -- 立即设置称谓（顶部显示行）
        local t0 = CJ.CreateTimer() -- 立即后重试一次（0.00秒）
        CJ.TimerStart(t0, 0.00, false, function()
            japi.DzSetUnitProperName(u, proper) -- 再次设置，确保UI框架刷新后取到正确文本
            CJ.DestroyTimer(t0) -- 销毁计时器
        end)
        local t1 = CJ.CreateTimer() -- 延迟兜底（0.10秒）
        CJ.TimerStart(t1, 0.10, false, function()
            japi.DzSetUnitProperName(u, proper) -- 第三次兜底设置
            CJ.DestroyTimer(t1) -- 销毁计时器
        end)
    end -- 结束英雄与API判断
end -- 结束设置英雄称谓函数

local META = setmetatable({}, { __mode = "k" }) -- 存储单位元信息（弱引用：单位死亡后自动回收）

local function get_monster_coef()
    local players = get_player_count()
    return DIFFICULTY * math.max(1, players)
end

local function get_ghost_growth(wave)
    local idx = math.max(1, math.floor(tonumber(wave) or 1))
    return GHOST_GROWTH_RATE ^ (idx - 1)
end

local function get_ghost_stats(wave)
    local coef = get_monster_coef() * get_ghost_growth(wave)
    return GHOST_BASE_HP * coef, GHOST_BASE_ATK * coef
end

local ensure_ghost_attack_command

local function sample_road_spawn_point()
    local spx, spy = 0, 0
    if Env.spawn_point then
        spx = Env.spawn_point.x or 0
        spy = Env.spawn_point.y or 0
    end
    for _ = 1, 72 do
        local x, y = nil, nil
        if Env.SampleRoadPoint then
            x, y = Env.SampleRoadPoint(48, 32)
        end
        if x and y and Env.IsNearRoad and not Env.IsNearRoad(x, y, 32) then
            x, y = nil, nil
        end
        if x and y and CJ.IsTerrainPathable and CJ.IsTerrainPathable(x, y, CJ.PATHING_TYPE_WALKABILITY) then
            x, y = nil, nil
        end
        if x and y and ((x - spx) * (x - spx) + (y - spy) * (y - spy) >= GHOST_SAFE_RADIUS * GHOST_SAFE_RADIUS) then
            return x, y
        end
    end
    return nil, nil
end

local function spawn_ghost_at(x, y, wave)
    if not x or not y then return nil end
    local hp, atk = get_ghost_stats(wave)
    local u = CJ.CreateUnit(ENEMY_PLAYER, GHOST_UNIT_ID, x, y, rand_int(0, 360))
    if (not u) or (CJ.GetUnitTypeId and CJ.GetUnitTypeId(u) == 0) then
        if not _ghost_spawn_fail_warned then
            _ghost_spawn_fail_warned = true
            print(string.format("[幽灵鬼] CreateUnit失败：请检查单位原始码是否存在：%s", tostring(GHOST_UNIT_ID)))
        end
        return nil
    end
    if CJ.SetUnitAcquireRange then
        CJ.SetUnitAcquireRange(u, GHOST_PURSUIT_RANGE)
    end
    if GHOST_DISABLE_CREEP_GUARD and CJ.SetUnitCreepGuard then
        CJ.SetUnitCreepGuard(u, false)
    end
    apply_stats(u, hp, atk)
    apply_visuals(u, 1.0)
    set_unit_name(u, GHOST_NAME)
    set_unit_proper_name_if_hero(u, GHOST_NAME)
    META[u] = { kind = "ghost", wave = wave }
    ensure_ghost_attack_command(u, META[u])
    return u
end

local function schedule_ghost_spawn(x, y, wave)
    if not x or not y then return end
    local fx = nil
    if CJ.AddSpecialEffect then
        fx = CJ.AddSpecialEffect(GHOST_SPAWN_EFFECT, x, y)
    end
    local t = CJ.CreateTimer()
    CJ.TimerStart(t, GHOST_SPAWN_DELAY, false, function()
        if fx then
            CJ.DestroyEffect(fx)
        end
        spawn_ghost_at(x, y, wave)
        CJ.DestroyTimer(t)
    end)
end

local function find_nearest_enemy_unit(u, range)
    if not u then return nil end
    local ux = CJ.GetUnitX(u)
    local uy = CJ.GetUnitY(u)
    local owner = CJ.GetOwningPlayer(u)
    local g = CJ.CreateGroup()
    CJ.GroupEnumUnitsInRange(g, ux, uy, range or GHOST_AI_SEARCH_RANGE, nil)
    local best = nil
    local best_d2 = 9e18
    while true do
        local v = CJ.FirstOfGroup(g)
        if not v then
            break
        end
        CJ.GroupRemoveUnit(g, v)
        if v ~= u and CJ.IsUnitEnemy(v, owner) and (CJ.GetUnitState(v, CJ.UNIT_STATE_LIFE) or 0) > 0.405 then
            local dx = CJ.GetUnitX(v) - ux
            local dy = CJ.GetUnitY(v) - uy
            local d2 = dx * dx + dy * dy
            if d2 < best_d2 then
                best = v
                best_d2 = d2
            end
        end
    end
    CJ.DestroyGroup(g)
    return best
end

local function is_valid_enemy_target(u, target)
    if not u or not target or u == target then return false end
    if (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) <= 0.405 then return false end
    if (CJ.GetUnitState(target, CJ.UNIT_STATE_LIFE) or 0) <= 0.405 then return false end
    if CJ.IsUnitType and CJ.IsUnitType(target, CJ.UNIT_TYPE_DEAD) then return false end
    return CJ.IsUnitEnemy(target, CJ.GetOwningPlayer(u))
end

ensure_ghost_attack_command = function(u, info)
    if not u then return end
    if (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) <= 0.405 then return end
    if CJ.IsUnitType and CJ.IsUnitType(u, CJ.UNIT_TYPE_DEAD) then return end
    info = info or META[u]
    local target = info and info.ai_target or nil
    if not is_valid_enemy_target(u, target) then
        target = find_nearest_enemy_unit(u, GHOST_AI_SEARCH_RANGE)
        if info then
            info.ai_target = target
        end
    end
    if not target then
        -- 若当前无可攻击目标，则主动朝玩家出生点执行“attack-move”，防止单位进入默认回巢行为反复折返
        local sp = Env and Env.spawn_point or nil -- 读取玩家出生点（刷怪系统已有稳定中心点）
        if sp and sp.x and sp.y and CJ.IssuePointOrder then
            CJ.IssuePointOrder(u, "attack", sp.x, sp.y) -- 使用 attack-move 持续压向玩家侧
        end
        return
    end
    local current_order = CJ.GetUnitCurrentOrder and CJ.GetUnitCurrentOrder(u) or 0
    if current_order == ORDER_ATTACK then
        return
    end
    if CJ.IssueTargetOrder then
        CJ.IssueTargetOrder(u, "attack", target)
    end
end

local function start_ghost_ai_guard()
    if WaveState.ghost_ai_timer then
        return
    end
    WaveState.ghost_ai_timer = CJ.CreateTimer()
    CJ.TimerStart(WaveState.ghost_ai_timer, GHOST_AI_CHECK_INTERVAL, true, function()
        for u, info in pairs(META) do
            if info and info.kind == "ghost" then
                ensure_ghost_attack_command(u, info)
            end
        end
    end)
end

local function start_ghost_wave_once()
    if not (Env.IsReady and Env.IsReady()) then return end
    WaveState.current_wave = WaveState.current_wave + 1
    local wave = WaveState.current_wave
    local spawned = 0
    local rounds = 0
    print(string.format("|cffc0c0ff[系统] 第%d波幽灵鬼正在逼近！|r", wave))
    local batch_timer = CJ.CreateTimer()
    CJ.TimerStart(batch_timer, GHOST_BATCH_INTERVAL, true, function()
        rounds = rounds + 1
        for _ = 1, GHOST_BATCH_COUNT do
            if spawned >= GHOST_WAVE_COUNT then
                break
            end
            local x, y = sample_road_spawn_point()
            if x and y then
                schedule_ghost_spawn(x, y, wave)
                spawned = spawned + 1
            end
        end
        if spawned >= GHOST_WAVE_COUNT or rounds >= 16 then
            CJ.DestroyTimer(batch_timer)
        end
    end)
end

local function start_ghost_wave_system()
    if WaveState.started then
        return
    end
    WaveState.started = true
    local first_timer = CJ.CreateTimer()
    WaveState.wave_timer = first_timer
    CJ.TimerStart(first_timer, GHOST_WAVE_FIRST_DELAY, false, function()
        start_ghost_wave_once()
        CJ.DestroyTimer(first_timer)
        local loop_timer = CJ.CreateTimer()
        WaveState.wave_timer = loop_timer
        CJ.TimerStart(loop_timer, GHOST_WAVE_INTERVAL, true, start_ghost_wave_once)
    end)
    start_ghost_ai_guard()
end


--============================
-- 刷前清障：清理刷兵区域

local function get_clean_area_key(x, y, radius) -- 将坐标量化成稳定键，确保相同刷点只清一次
    local qx = math.floor((x or 0) / 32 + 0.5)
    local qy = math.floor((y or 0) / 32 + 0.5)
    local qr = math.floor((radius or 0) / 32 + 0.5)
    return tostring(qx) .. ":" .. tostring(qy) .. ":" .. tostring(qr)
end

local function clean_spawn_area(x, y, radius) -- 定义辅助函数：在半径radius范围内清除可破坏物并开放行走性
    local r = radius or 240 -- 缺省半径240码（覆盖群落散布）
    local clean_key = get_clean_area_key(x, y, r)
    if CLEANED_SPAWN_AREAS[clean_key] then
        return -- 同一刷点此前已清理过，直接复用结果，避免重复枚举障碍物
    end
    CLEANED_SPAWN_AREAS[clean_key] = true
    local r2 = r * r
    for gx = -r, r, 32 do -- 循环在区域内网格化开放行走性（步长32）
        local gx2 = gx * gx
        for gy = -r, r, 32 do -- 垂直方向遍历
            if gx2 + gy * gy <= r2 then -- 仅处理圆形覆盖区，减少无效的方形角落开销
                CJ.SetTerrainPathable(x + gx, y + gy, CJ.PATHING_TYPE_WALKABILITY, true) -- 将地形设置为可走
            end
        end -- 结束垂直遍历
    end -- 结束水平遍历
    local rect = CJ.Rect(x - r, y - r, x + r, y + r) -- 创建一个矩形区域用于枚举清理
    if CJ.EnumDestructablesInRect then -- 防御性：接口存在才调用
        CJ.EnumDestructablesInRect(rect, nil, function() -- 在矩形内枚举可破坏物
            local d = CJ.GetEnumDestructable() -- 读取当前枚举到的可破坏物句柄
            if d then CJ.RemoveDestructable(d) end -- 删除该可破坏物（清障）
        end) -- 结束枚举回调
    end -- 结束接口存在判断
    CJ.RemoveRect(rect) -- 释放矩形句柄，避免句柄泄漏
end -- 结束清障函数定义

--============================
-- 刷群落：弱/普通/强/极强
--============================

local function id2string(id)
    local b1 = (id >> 24) & 0xFF
    local b2 = (id >> 16) & 0xFF
    local b3 = (id >> 8) & 0xFF
    local b4 = id & 0xFF
    return string.char(b1, b2, b3, b4)
end

local function spawn_group_at(x, y, strength_or_tier) -- 刷群落：支持传入强度字符串或直接阶位数字
    if not x or not y then return end
    local players = get_player_count()
    local coef_base = DIFFICULTY * math.max(1, players)
    
    local tier = 1
    if type(strength_or_tier) == "number" then
        tier = clamp(math.floor(strength_or_tier), 1, 6)
    else
        local map = { weak=1, normal=2, strong=3, elite=4 }
        tier = map[strength_or_tier or "strong"] or 3
    end

    clean_spawn_area(x, y, 260)
    local raw = BOSS_UNITS[tier]
    local u = CJ.CreateUnit(ENEMY_PLAYER, raw, x, y, rand_int(0, 360))
    -- print("[SpawnGroup] Created unit: " .. (id2string(raw) or "unknown") .. " at (" .. math.floor(x) .. "," .. math.floor(y) .. ")")
    
    local hp_tbl = {5000, 8000, 11000, 14000, 17000, 20000} -- 扩展至6阶
    local atk_tbl = {200, 350, 500, 650, 800, 950}
    local base_hp = hp_tbl[tier] or 11000
    local base_atk = atk_tbl[tier] or 500
    local hp = base_hp * (0.6 + 0.1 * tier) * coef_base
    local atk = base_atk * (0.6 + 0.1 * tier) * coef_base
    
    apply_stats(u, hp, atk)
    local scl = clamp(1.0 + 0.4 * (tier - 1), 1.0, 3.0)
    apply_visuals(u, scl)
    local h = HEIGHT_BY_TIER[tier]                              -- 读取该阶位是否配置了移动高度
    if h then                                                   -- 若存在配置
        apply_movement_height(u, h)                             -- 应用对应的移动高度（使用临时乌鸦形态设置）
    end                                                         -- 结束高度应用分支
    
    local rawStr = id2string(raw)
    local mdl = UNIT_MODELS[rawStr]
    if mdl and japi and japi.DzSetUnitModel then japi.DzSetUnitModel(u, mdl) end
    
    set_unit_name(u, BOSS_NAMES[tier] or "妖兽")
    set_unit_proper_name_if_hero(u, BOSS_NAMES[tier] or "妖兽")
    
    META[u] = { kind = "group", tier = tier }
end -- 结束刷群落函数

--============================
-- 特殊群落：村庄
--============================

local function spawn_wood_in_region(x, y) -- 在指定格点尝试生成“神木单位”（按当前难度概率）
    local probs = Drops.GetWoodProbabilities() -- 读取当前难度对应概率分布
    local total = 0 -- 初始化权重总和
    for i = 1, 6 do total = total + (probs[i] or 0) end -- 计算总权重
    if total <= 0 then return end -- 若总权重为0则不生成
    local roll = rand_int(1, total) -- 在总权重范围内抽取一次
    local acc = 0 -- 初始化累加权重
    local tier = 1 -- 默认一阶
    for i = 1, 6 do -- 遍历六阶
        acc = acc + (probs[i] or 0) -- 累加权重
        if roll <= acc then tier = i; break end -- 命中则选取该阶位
    end -- 结束遍历
    local raw = fourcc('Uwd' .. tostring(tier)) -- 读取对应神木单位原始ID
    clean_spawn_area(x, y, 240) -- 刷前清障（避免树木碰撞）
    local u = CJ.CreateUnit(CJ.Player(15), raw, x, y, rand_int(0, 360)) -- 以中立被动阵营创建神木
    print("[SpawnWood] Created unit: " .. (id2string(raw) or "unknown") .. " at (" .. math.floor(x) .. "," .. math.floor(y) .. ")") -- 打印调试信息
    CJ.SetUnitPathing(u, false) -- 取消碰撞（更贴近“资源点”表现）
    CJ.SetUnitInvulnerable(u, false) -- 保持可击杀（符合“砍伐获得材料”的要求）
    -- 模型统一覆盖
    local mdl = UNIT_MODELS['Uwd' .. tostring(tier)]
    if mdl and japi and japi.DzSetUnitModel then japi.DzSetUnitModel(u, mdl) end
    -- 生命与缩放（500~3000 -> 0.8~2.0）
    local minLife, maxLife = 500, 3000
    local baseLife = minLife + (tier - 1) * ((maxLife - minLife) / 5)
    apply_stats(u, baseLife, 0)
    local life = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_LIFE) or baseLife
    local tnorm = (life - minLife) / math.max(1, (maxLife - minLife))
    local scale = clamp(0.8 + tnorm * (2.0 - 0.8), 0.8, 2.0)
    apply_visuals(u, scale)
    -- 显式名称
    set_unit_name(u, WOOD_NAMES[tier] or "神木")
    set_unit_proper_name_if_hero(u, WOOD_NAMES[tier] or "神木")
    -- 附着特效：统一红色+阶位色
    if CJ.AddSpecialEffectTarget then
        CJ.AddSpecialEffectTarget(FX_RED, u, "origin")
        local fx = FX_COLOR[tier]
        if fx then
            local e = CJ.AddSpecialEffectTarget(fx, u, "overhead")
            if not e or e == 0 then
                CJ.AddSpecialEffectTarget(fx, u, "origin")
            end
        end
    end
end -- 结束神木生成

local function spawn_ore_one(center_x, center_y)
    local tiers = { 'Uor1', 'Uor2', 'Uor3', 'Uor4', 'Uor5' }
    local ang = rand_int(0, 359)
    local dist = rand_int(80, 180)
    local x = center_x + dist * math.cos(math.rad(ang))
    local y = center_y + dist * math.sin(math.rad(ang))
    local pick = tiers[rand_int(1, #tiers)]
    local raw = fourcc(pick)
    clean_spawn_area(x, y, 128)
    local u = CJ.CreateUnit(CJ.Player(15), raw, x, y, rand_int(0, 360))
    CJ.SetUnitPathing(u, false)
    local base = 1000
    local mul = (rand_int(10, 60)) * 0.1
    local life = math.floor(base * mul)
    apply_stats(u, life, 0)
    local mdl = UNIT_MODELS[pick]
    if mdl and japi and japi.DzSetUnitModel then japi.DzSetUnitModel(u, mdl) end
    local minLife, maxLife = 1000, 6000
    local tnorm = (life - minLife) / (maxLife - minLife)
    local scale_mul = clamp(0.8 + tnorm * (2.0 - 0.8), 0.8, 2.0)
    apply_visuals(u, scale_mul)
    set_unit_name(u, ORE_NAMES[pick] or "朱砂矿簇")
    set_unit_proper_name_if_hero(u, ORE_NAMES[pick] or "朱砂矿簇")
    if CJ.AddSpecialEffectTarget then
        CJ.AddSpecialEffectTarget(FX_RED, u, "origin")
    end
end

--============================
-- 初始化
--============================

function M.SetDifficulty(level)
    if type(level) == "number" then
        if level >= 0.5 and level <= 6.0 then
            DIFFICULTY = level
        else
            DIFFICULTY = clamp(level, 1, 6) * 0.30 + 0.70
        end
        Drops.SetDifficulty(clamp(level, 1, 6)) -- 同步设置掉落模块的难度（用于神木概率等）
        Telemetry.ReportDifficulty(level)
    end
end

function M.InitSync()
    if InitState.started then
        return
    end
    if not (Env.IsReady and Env.IsReady()) then
        if not InitState.wait_timer then
            InitState.wait_timer = CJ.CreateTimer()
            CJ.TimerStart(InitState.wait_timer, 0.50, true, function()
                if Env.IsReady and Env.IsReady() then
                    CJ.DestroyTimer(InitState.wait_timer)
                    InitState.wait_timer = nil
                    M.InitSync()
                end
            end)
        end
        return
    end
    InitState.started = true
    if Env.ForceClearRoadsAsync then Env.ForceClearRoadsAsync(40) elseif Env.ForceClearRoads then Env.ForceClearRoads() end
    local regions = Env.GetRegions and Env.GetRegions() or nil
    if not regions then return end
    local spx, spy = 0, 0
    if Env.spawn_point then spx, spy = Env.spawn_point.x or 0, Env.spawn_point.y or 0 end
    local SAFE_RADIUS = 2000
    local function get_tier_by_diff()
        local r = rand_int(1, 100)
        local d = math.floor(DIFFICULTY)
        if d <= 1 then
            if r <= 50 then return 1 elseif r <= 80 then return 2 else return 3 end
        elseif d <= 2 then
            if r <= 40 then return 1 elseif r <= 70 then return 2 else return 3 end
        elseif d <= 3 then
            if r <= 30 then return 2 elseif r <= 70 then return 3 else return 4 end
        elseif d <= 4 then
            if r <= 30 then return 3 elseif r <= 70 then return 4 else return 5 end
        elseif d <= 5 then
            if r <= 20 then return 3 elseif r <= 60 then return 4 else return 5 end
        else
            if r <= 30 then return 4 elseif r <= 70 then return 5 else return 6 end
        end
        return 1
    end
    -- 队列：生产者（构建器）写入、消费者（刷怪器）读取
    local q, q_head, q_tail = {}, 1, 0
    local function q_push(op) q_tail = q_tail + 1; q[q_tail] = op end
    local function q_pop()
        if q_head > q_tail then return nil end
        local op = q[q_head]
        q[q_head] = nil
        q_head = q_head + 1
        return op
    end
    -- 在计算期结束后再启动刷怪消费者，保证“先计算3秒，再逐步生成”
    local function start_spawn_consumer()
        local t_spawn = CJ.CreateTimer()
        CJ.TimerStart(t_spawn, 0.10, true, function()
            local op = q_pop()
            if not op then return end
            if op.t == "wood" then
                spawn_wood_in_region(op.x, op.y)
            elseif op.t == "group" then
                spawn_group_at(op.x, op.y, op.tier)
            elseif op.t == "ore_one" then
                spawn_ore_one(op.x, op.y)
            end
        end)
    end
    -- 构建器：按行列稳定顺序逐步入队；同时用蓄水池抽样挑选矿物中心
    local rows, cols = nil, nil
    if Env.GetGridSize then rows, cols = Env.GetGridSize() end
    local br, bc = 0, 0
    local done = false
    local ore_seen = 0
    local ore_reservoir = {}
    local function consider_ore(p)
        ore_seen = ore_seen + 1
        if #ore_reservoir < 5 then
            ore_reservoir[#ore_reservoir+1] = {x = p.x, y = p.y}
        else
            local r = rand_int(1, ore_seen)
            if r <= 5 then ore_reservoir[r] = {x = p.x, y = p.y} end
        end
    end
    -- 先延迟少许再启动构建，避免“选难度”同帧触发大量逻辑
    local function start_builder()
        local t_build = CJ.CreateTimer()
        CJ.TimerStart(t_build, 0.03, true, function()
            local budget = 30 -- 降低每tick考察格数，进一步平滑
            if not rows or not cols then
                for _, row in pairs(regions) do
                    for _, reg in pairs(row) do
                        if budget <= 0 then break end
                        budget = budget - 1
                        if reg.spawn and #reg.spawn > 0 then
                            local p = reg.spawn[rand_int(1, #reg.spawn)]
                            if (p.x - spx)^2 + (p.y - spy)^2 > SAFE_RADIUS * SAFE_RADIUS then
                                local roll = rand_int(1, 100)
                                if roll <= 10 then
                                    q_push({t="wood", x=p.x, y=p.y})
                                else
                                    q_push({t="group", x=p.x, y=p.y, tier=get_tier_by_diff()})
                                end
                                consider_ore(p)
                            end
                        end
                    end
                    if budget <= 0 then break end
                end
                rows, cols = 0, 0
            else
                while budget > 0 and br < rows do
                    if cols > 0 and bc >= cols then br = br + 1; bc = 0 end
                    if br >= rows then break end
                    local reg = regions[br] and regions[br][bc] or nil
                    if reg and reg.spawn and #reg.spawn > 0 then
                        local p = reg.spawn[rand_int(1, #reg.spawn)]
                        if (p.x - spx)^2 + (p.y - spy)^2 > SAFE_RADIUS * SAFE_RADIUS then
                            local roll = rand_int(1, 100)
                            if roll <= 10 then
                                q_push({t="wood", x=p.x, y=p.y})
                            else
                                q_push({t="group", x=p.x, y=p.y, tier=get_tier_by_diff()})
                            end
                            consider_ore(p)
                        end
                    end
                    bc = bc + 1
                    budget = budget - 1
                end
            end
            if (rows and cols and br >= rows) or (rows == 0 and cols == 0) then
                if not done then
                    for i = 1, #ore_reservoir do
                        local p = ore_reservoir[i]
                        q_push({t="ore_one", x=p.x, y=p.y})
                        q_push({t="ore_one", x=p.x, y=p.y})
                        q_push({t="ore_one", x=p.x, y=p.y})
                        q_push({t="ore_one", x=p.x, y=p.y})
                        q_push({t="ore_one", x=p.x, y=p.y})
                    end
                    done = true
                end
                CJ.DestroyTimer(t_build)
            end
        end)
    end
    -- 三秒计算期：到点后再启动消费生成
    local t_gate = CJ.CreateTimer()
    CJ.TimerStart(t_gate, 3.00, false, function()
        CJ.DestroyTimer(t_gate)
        start_spawn_consumer()
    end)
    -- 在下一帧启动构建器，避免与“选难度”同帧叠加
    local t_start_build = CJ.CreateTimer()
    CJ.TimerStart(t_start_build, 0.10, false, function()
        CJ.DestroyTimer(t_start_build)
        start_builder()
    end)
    start_ghost_wave_system()
end

--============================
-- 守护Boss（供矿区等特殊区域调用，当前不在初始化中使用）
--============================

function M.SpawnGuardianBoss(x, y, tier) -- 在坐标(x,y)刷一只守护Boss（按阶位1~6）
    if not x or not y then return end -- 防御性检查：必须提供坐标
    tier = math.max(1, math.min(6, math.floor(tonumber(tier) or 1))) -- 夹取阶位到1~6
    local players = get_player_count() -- 读取玩家人数（用于数值缩放）
    local coef_base = DIFFICULTY * math.max(1, players) -- 基础系数
    clean_spawn_area(x, y, 260) -- 刷前清障：保证可行走
    local raw = BOSS_UNITS[tier] -- 读取马甲原始ID
    local u = CJ.CreateUnit(ENEMY_PLAYER, raw, x, y, rand_int(0, 360)) -- 创建Boss单位（使用独立马甲）
    --print("[SpawnBoss] Created unit: " .. (id2string(raw) or "unknown") .. " at (" .. math.floor(x) .. "," .. math.floor(y) .. ")") -- 打印调试信息
    local hp_tbl = {5000, 8000, 11000, 14000, 17000, 20000} -- 策划指定生命表
    local atk_tbl = {200, 350, 500, 650, 800, 950} -- 策划指定攻击表
    local hp = (hp_tbl[tier] or 12000) * coef_base -- 按难度×人数缩放
    local atk = (atk_tbl[tier] or 700) * coef_base -- 按难度×人数缩放
    apply_stats(u, hp, atk) -- 应用属性（数值）
    local scl = SCALE_BY_TIER[tier] or 1.0
    apply_visuals(u, scl) -- 按阶位缩放体型
    local rawStr = id2string(raw)
    local mdl = UNIT_MODELS[rawStr]
    if mdl and japi and japi.DzSetUnitModel then japi.DzSetUnitModel(u, mdl) end -- 按配置覆盖模型
    set_unit_name(u, BOSS_NAMES[tier] or "妖兽Boss") -- 显式设置名称（带颜色）
    set_unit_proper_name_if_hero(u, BOSS_NAMES[tier] or "妖兽Boss") -- 若为英雄单位则同步设置称谓
    META[u] = { kind = "boss", tier = tier } -- 记录单位元信息（Boss）
    return u -- 返回单位句柄（供外部联动）
end -- 结束守护Boss导出函数

function M.SpawnAllTierBossesTwo() -- 在全图随机位置各刷2只1~6阶妖兽Boss
    if not (Env.GetRegions and Env.GetRegions()) then return end -- 防御性：需有世界网格
    local regions = Env.GetRegions() -- 获取网格
    local spx, spy = 0, 0
    if Env.spawn_point then spx, spy = Env.spawn_point.x or 0, Env.spawn_point.y or 0 end
    local SAFE_RADIUS = 2000
    local rows, cols = nil, nil
    if Env.GetGridSize then rows, cols = Env.GetGridSize() end

    -- 采用蓄水池抽样，避免先全量收集所有候选点再一次性刷Boss导致选难度瞬间卡顿。
    local pts = {}
    local seen = 0
    local function consider_point(p)
        if not p then return end
        if (p.x - spx)^2 + (p.y - spy)^2 <= SAFE_RADIUS * SAFE_RADIUS then
            return -- 靠近出生点的区域跳过，保持开局安全区稳定
        end
        seen = seen + 1
        if #pts < 24 then
            pts[#pts + 1] = { x = p.x, y = p.y }
        else
            local pick = rand_int(1, seen)
            if pick <= 24 then
                pts[pick] = { x = p.x, y = p.y }
            end
        end
    end

    local function start_spawn_queue()
        if #pts == 0 then
            return -- 若无可用刷点，则直接终止
        end
        local plan = {}
        for tier = 1, 6 do -- 保持原有“每阶两只”的生成规则不变
            for n = 1, 2 do
                plan[#plan + 1] = tier
            end
        end
        local index = 1
        local t_spawn = CJ.CreateTimer()
        CJ.TimerStart(t_spawn, 0.12, true, function()
            local tier = plan[index]
            if not tier then
                CJ.DestroyTimer(t_spawn)
                return
            end
            local p = pts[rand_int(1, #pts)] -- 同步随机挑一个安全点，维持原先随机分布
            M.SpawnGuardianBoss(p.x, p.y, tier) -- 分帧刷出Boss，避免同帧创建12只产生明显卡顿
            index = index + 1
        end)
    end

    if rows and cols then
        local br, bc = 0, 0
        local t_scan = CJ.CreateTimer()
        CJ.TimerStart(t_scan, 0.03, true, function()
            local budget = 36 -- 每帧只扫描有限格子，把候选点搜索成本摊平
            while budget > 0 and br < rows do
                if cols > 0 and bc >= cols then
                    br = br + 1
                    bc = 0
                end
                if br >= rows then
                    break
                end
                local reg = regions[br] and regions[br][bc] or nil
                if reg and reg.spawn and #reg.spawn > 0 then
                    consider_point(reg.spawn[rand_int(1, #reg.spawn)])
                end
                bc = bc + 1
                budget = budget - 1
            end
            if br >= rows then
                CJ.DestroyTimer(t_scan)
                start_spawn_queue()
            end
        end)
        return
    end

    for _, row in pairs(regions) do -- 若无网格尺寸接口，则退回旧逻辑同步扫描
        for _, reg in pairs(row) do
            if reg.spawn and #reg.spawn > 0 then
                consider_point(reg.spawn[rand_int(1, #reg.spawn)])
            end
        end
    end
    start_spawn_queue()
end -- 结束批量Boss生成

-- 根据当前难度系数，重新应用所有已刷出的妖兽单位（群落头目+Boss）的生命与攻击
-- [优化] 引入分帧处理，避免瞬间遍历大量单位导致卡顿（0.5秒以上）
function M.ApplyDifficultyToExistingMonsters()
    local players = get_player_count() -- 读取玩家人数
    local coef_base = DIFFICULTY * math.max(1, players) -- 基础系数（难度×人数）
    local hp_tbl = {5000, 8000, 11000, 14000, 17000, 20000} -- Boss基准生命
    local atk_tbl = {200, 350, 500, 650, 800, 950} -- Boss基准攻击

    -- 收集所有存活单位到列表，便于分片处理
    local pending_units = {}
    for u, info in pairs(META) do
        if u and CJ.GetWidgetLife(u) > 0 and info and info.tier then
            pending_units[#pending_units + 1] = {u = u, info = info}
        end
    end

    -- 若无单位则直接返回
    if #pending_units == 0 then return end

    -- 分帧处理器
    local total = #pending_units
    local index = 1
    local batch_size = 20 -- 每帧处理20个单位（根据实际测试可微调）
    
    local t_apply = CJ.CreateTimer()
    CJ.TimerStart(t_apply, 0.03, true, function() -- 每0.03秒执行一次
        local count = 0
        while count < batch_size and index <= total do
            local item = pending_units[index]
            local u, info = item.u, item.info
            
            -- 再次检查存活（防止排队期间死亡）
            if u and CJ.GetWidgetLife(u) > 0 then
                local tier = info.tier
                local base_hp = hp_tbl[tier] or 12000
                local base_atk = atk_tbl[tier] or 700
                local hp, atk
                if info.kind == "group" then
                    local m = 0.6 + 0.1 * tier
                    hp = base_hp * m * coef_base
                    atk = base_atk * m * coef_base
                elseif info.kind == "ghost" then
                    hp, atk = get_ghost_stats(info.wave)
                else
                    hp = base_hp * coef_base
                    atk = base_atk * coef_base
                end
                apply_stats(u, hp, atk)
            end
            
            index = index + 1
            count = count + 1
        end
        
        -- 全部处理完毕后销毁计时器
        if index > total then
            CJ.DestroyTimer(t_apply)
            -- print("[MonsterSpawner] 难度数值更新完毕")
        end
    end)
end

return M
