local CJ = require "jass.common" -- 引入Jass通用库：单位坐标/特效/计时器/位置对象等原生接口
local japi -- 声明japi扩展库变量（DzAPI/XAPI），用于设置特效Z高度等扩展能力
pcall(function() japi = require "jass.japi" end) -- 安全尝试加载japi（若不可用则保持nil，避免报错）
local DamageSystem = require "damage_system" -- 引入伤害系统（订阅统一“受伤事件”，驱动伤害漂浮）

local M = {} -- 模块导出表：提供初始化入口（注册事件、创建伤害数字特效）

-- 配置常量（与JASS版本保持一致）
local DIGIT_SPACING   = 25.0 -- 数字之间的水平间距
local RANDOM_OFFSET_X = 30.0 -- 随机横向偏移范围（避免重叠）
local RANDOM_OFFSET_Y = 20.0 -- 随机纵向偏移范围（自然细微抖动）
local START_HEIGHT_Z  = 115.0 -- 初始Z高度（相对地面）
local LIFETIME        = 1.50 -- 漂浮存在时间（秒），应与模型动画匹配
local TICK            = 0.10 -- 生命周期检查频率（秒）

-- 全局更新状态
local FLOATS = {} -- 活跃的数字漂浮实例列表（数组：{effects= {effect,...}, life = 秒}）
local FLOAT_TIMER = nil -- 生命周期检查定时器句柄（为空表示未运行）

local function destroy_float(idx) -- 工具：销毁一个漂浮实例（释放特效并从数组移除）
    local inst = FLOATS[idx] -- 读取实例对象
    if not inst then return end -- 空则返回
    local effs = inst.effects -- 读取特效数组
    for i = 1, #effs do -- 遍历销毁所有特效
        local e = effs[i] -- 读取特效句柄
        if e then CJ.DestroyEffect(e) end -- 若有效则销毁特效
        effs[i] = nil -- 释放Lua侧引用
    end -- 结束特效销毁循环
    FLOATS[idx] = FLOATS[#FLOATS] -- 将最后一个实例移到当前索引（O(1)移除）
    FLOATS[#FLOATS] = nil -- 移除数组最后一个元素
end -- 结束destroy_float工具函数

local function tick_update() -- 定时器回调：更新所有实例生命周期并在到期时销毁
    for i = #FLOATS, 1, -1 do -- 逆序遍历（便于O(1)移除而不影响未遍历元素）
        local inst = FLOATS[i] -- 读取实例
        inst.life = inst.life - TICK -- 生命周期递减
        if inst.life <= 0.0 then -- 到期则销毁
            destroy_float(i) -- 销毁该实例
        end -- 结束到期判定分支
    end -- 结束实例遍历
    if #FLOATS == 0 and FLOAT_TIMER then -- 若已无实例且定时器存在
        CJ.PauseTimer = CJ.PauseTimer or function() end -- 兼容：若环境无PauseTimer则静默
        CJ.PauseTimer(FLOAT_TIMER) -- 尝试暂停定时器（若不可用将无效果）
        CJ.DestroyTimer(FLOAT_TIMER) -- 销毁定时器释放原生资源
        FLOAT_TIMER = nil -- 清空定时器句柄
    end -- 结束空列表时的定时器清理分支
end -- 结束tick_update函数定义

local function ensure_timer() -- 工具：确保生命周期定时器已启动
    if FLOAT_TIMER then return end -- 已存在则返回
    FLOAT_TIMER = CJ.CreateTimer() -- 创建一次性定时器
    CJ.TimerStart(FLOAT_TIMER, TICK, true, tick_update) -- 启动循环定时（每TICK秒更新一次）
end -- 结束ensure_timer工具函数

local function create_digit_effects(u, value_int) -- 工具：为单位创建“特效数字拼接”的伤害漂浮
    if not u or value_int == nil then return end -- 入参校验
    if value_int < 0 then value_int = -value_int end -- 负数取绝对值（显示正数）
    local s = tostring(math.floor(value_int)) -- 转为整数并格式化为字符串
    local l = #s -- 位数
    local ux = CJ.GetUnitX(u) -- 单位X坐标
    local uy = CJ.GetUnitY(u) -- 单位Y坐标
    local loc = CJ.Location(ux, uy) -- 创建位置对象用于读取地面高度
    local gz  = CJ.GetLocationZ(loc) -- 地面Z高度
    CJ.RemoveLocation(loc) -- 释放位置对象
    loc = nil -- 清空Lua引用

    local start_x = ux - ((l - 1) * DIGIT_SPACING) / 2.0 -- 以单位为中心计算起始X（整体居中）
    start_x = start_x + CJ.GetRandomReal(-RANDOM_OFFSET_X, RANDOM_OFFSET_X) -- 随机横向偏移
    uy = uy + CJ.GetRandomReal(-RANDOM_OFFSET_Y, RANDOM_OFFSET_Y) -- 轻微纵向偏移

    local effs = {} -- 本次实例的特效句柄数组
    for i = 1, l do -- 逐位创建特效
        local ch = string.sub(s, i, i) -- 读取第i位字符
        local model = "sh" .. ch .. ".mdx" -- 拼接模型路径（sh0.mdx ~ sh9.mdx）
        local e = CJ.AddSpecialEffect(model, start_x + (i - 1) * DIGIT_SPACING, uy) -- 创建特效
        effs[i] = e -- 记录特效句柄
        if e and japi and japi.EXSetEffectZ then -- 若支持设置特效Z高度
            japi.EXSetEffectZ(e, gz + START_HEIGHT_Z) -- 设置初始Z高度（地面Z + 常量）
        end -- 结束Z高度设置分支
    end -- 结束逐位创建循环

    FLOATS[#FLOATS + 1] = { effects = effs, life = LIFETIME } -- 将实例加入活跃列表
    ensure_timer() -- 确保生命周期定时器已启动
end -- 结束create_digit_effects工具函数

local function on_damaged(ev) -- 事件回调：在伤害系统派发“后置事件”时创建“特效数字”漂浮
    local tgt = ev and ev.target -- 读取受伤单位
    local final = ev and ev.final or 0.0 -- 读取最终伤害
    if not tgt or final <= 0.0 then return end -- 无目标或无伤害时不创建
    create_digit_effects(tgt, math.floor(final)) -- 为该单位创建一次“特效数字”伤害漂浮（整数化显示）
end -- 结束on_damaged事件回调

function M.init() -- 模块初始化入口：注册伤害系统事件监听器
    DamageSystem.Init() -- 确保伤害系统已初始化并接管全局事件
    DamageSystem.on("damaged", on_damaged) -- 注册“后置事件”监听，创建伤害数字特效
end -- 结束init接口

return M -- 返回模块导出表（供UI.Manager初始化调用）
