local CJ = require "jass.common" -- 引入Jass通用接口库，提供单位/触发器/定时器/文本标签等原生函数
local japi -- 声明japi变量（扩展接口：EXSetEventDamage等），根据环境可选加载
pcall(function() japi = require "jass.japi" end) -- 安全加载japi（Dz环境可用，普通War3可能不可用，使用pcall避免奔溃）
local Attr = require "attribute_system" -- 引入属性系统（仅用于读取暴击/闪避/吸血等数值，不再接管事件）

local M = {} -- 模块主表：对外暴露统一伤害系统接口（接管事件、统一结算、浮字广播）

local listeners = { damaging = {}, damaged = {} } -- 事件监听表：保存用户注册的“前置/后置”监听器函数列表
local dmg_trig = nil -- 全局伤害事件触发器句柄（单例）
local apply_queue = {} -- 生命值修正队列：在事件结束后统一扣血，避免在事件内直接改血引发顺序问题
local apply_timer = nil -- 生命值修正定时器：0秒一次性回调，批量执行生命修正

local function is_unit_valid(u) -- 工具函数：判定单位是否有效且存活（防御性编程）
    if not u then return false end -- 单位为空直接返回false
    if CJ.GetUnitTypeId(u) == 0 then return false end -- 单位类型ID为0表示句柄失效/已移除
    local life = CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0 -- 读取单位当前生命值
    return life > 0.405 -- 生命值大于死亡阈值则视为存活
end -- 结束is_unit_valid函数定义

local function emit(key, payload) -- 事件派发器：依次调用注册的监听器（稳定顺序）
    local list = listeners[key] -- 读取该事件对应的监听器列表
    if not list then return end -- 若不存在列表则直接返回
    for i = 1, #list do -- 按注册顺序遍历监听器
        local fn = list[i] -- 读取监听器函数
        if type(fn) == "function" then -- 若为函数类型
            pcall(fn, payload) -- 安全调用监听器（防止异常中断整条管线）
        end -- 结束函数判定分支
    end -- 结束监听器遍历
end -- 结束emit函数定义

function M.on(key, fn) -- 对外接口：注册伤害系统事件监听器（"damaging"/"damaged"）
    local list = listeners[key] -- 读取事件对应列表
    if list and type(fn) == "function" then -- 若存在列表且传入为函数
        table.insert(list, fn) -- 将监听器加入列表尾部（保持先后顺序）
    end -- 结束注册分支
end -- 结束on接口

local function choose_types(kind) -- 工具函数：根据伤害种类选择attacktype/damagetype/weapontype（用于Deal接口降级路径）
    local atk = CJ.ATTACK_TYPE_NORMAL -- 默认攻击类型为普通
    local dmg = CJ.DAMAGE_TYPE_NORMAL -- 默认伤害类型为普通
    local wp  = CJ.WEAPON_TYPE_WHOKNOWS -- 默认武器类型（无指定）
    if kind == "magic" then atk = CJ.ATTACK_TYPE_MAGIC; dmg = CJ.DAMAGE_TYPE_MAGIC -- 魔法：attack/damage均设为魔法
    elseif kind == "pure" then atk = CJ.ATTACK_TYPE_HERO; dmg = CJ.DAMAGE_TYPE_UNIVERSAL -- 纯粹：穿透类（常用于无视抗性）
    elseif kind == "physical" then atk = CJ.ATTACK_TYPE_NORMAL; dmg = CJ.DAMAGE_TYPE_NORMAL -- 物理：普通攻击类型
    end -- 结束种类判断分支
    return atk, dmg, wp -- 返回选择的各类型常量
end -- 结束choose_types函数定义

local function rand_ratio_hit(ratio) -- 工具函数：比例命中判定（使用原生同步随机数，避免math.random不同步）
    local thr = math.floor(math.max(0.0, math.min(1.0, ratio)) * 10000 + 0.5) -- 将比例裁剪到[0,1]并转换为整数阈值0..10000
    if thr <= 0 then return false end -- 阈值为0时直接返回未命中
    local roll = CJ.GetRandomInt(1, 10000) -- 使用原生同步随机（全局一致）
    return roll <= thr -- 掷点小于等于阈值则命中
end -- 结束rand_ratio_hit函数定义

local function calc_final_damage(src, tgt, base, ctx) -- 工具函数：结算最终伤害（闪避/暴击）
    local b = tonumber(base) or 0.0 -- 解析基础伤害
    if b <= 0.0 then return 0.0, false, false end -- 非正伤害直接返回0
    local is_attack = ctx and ctx.is_attack or false -- 读取是否为“普攻事件”
    local allow_crit = ctx and (ctx.allow_crit ~= false) or true -- 是否允许暴击（默认允许）
    local allow_dodge = ctx and (ctx.allow_dodge ~= false) or true -- 是否允许闪避（默认允许）
    local did_dodge = false -- 初始化闪避标记
    local did_crit = false -- 初始化暴击标记
    if allow_dodge then -- 若允许闪避
        local dodge_ratio = Attr.get_dodge_ratio(tgt) -- 读取目标闪避比例（0~1）
        if dodge_ratio > 0.0 and rand_ratio_hit(dodge_ratio) then -- 命中闪避几率则视为闪避成功
            did_dodge = true -- 标记闪避成功
        end -- 结束闪避判定分支
    end -- 结束闪避开关分支
    local final = b -- 初始化最终伤害为基础伤害
    if not did_dodge and allow_crit then -- 仅当未闪避且允许暴击时进行暴击判定
        local crit_ratio = Attr.get_critical_ratio(src) -- 读取攻击者暴击比例（0~1）
        local crit_mult  = Attr.get_critical_multiplier(src) -- 读取攻击者暴击倍数（默认2.0）
        if crit_ratio > 0.0 and crit_mult > 1.0 and rand_ratio_hit(crit_ratio) then -- 命中暴击几率
            did_crit = true -- 标记暴击发生
            final = final * crit_mult -- 应用暴击倍数
        end -- 结束暴击判定分支
    end -- 结束暴击开关分支
    return did_dodge and 0.0 or final, did_crit, did_dodge -- 返回最终伤害与暴击/闪避标记
end -- 结束calc_final_damage函数定义

local function queue_apply_life(u, delta_minus) -- 工具函数：将“扣血修正”加入队列（事件后统一执行）
    if not is_unit_valid(u) then return end -- 无效单位不处理
    local cur = CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0 -- 读取当前生命值
    local to  = cur - math.max(0.0, delta_minus or 0.0) -- 计算目标生命值（扣除伤害）
    if to < 0.0 then to = 0.0 end -- 下限保护：不低于0
    table.insert(apply_queue, { u = u, hp = to }) -- 加入修正队列（事件后统一应用）
    if not apply_timer then -- 若定时器未启动则创建
        apply_timer = CJ.CreateTimer() -- 创建一次性定时器句柄
        CJ.TimerStart(apply_timer, 0.00, false, function() -- 启动0秒回调（确保在事件结束后执行）
            CJ.DestroyTimer(apply_timer) -- 销毁定时器句柄（释放原生资源）
            apply_timer = nil -- 清空定时器引用
            for i = 1, #apply_queue do -- 遍历队列内的所有修正项
                local it = apply_queue[i] -- 读取当前修正项
                local u = it.u -- 读取单位句柄
                local hp = it.hp -- 读取目标生命值
                if u and CJ.GetUnitTypeId(u) ~= 0 and (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 then -- 单位有效且存活
                    CJ.SetUnitState(u, CJ.UNIT_STATE_LIFE, hp) -- 应用生命值修正（实现扣血）
                end -- 结束单位有效性分支
            end -- 结束队列遍历
            apply_queue = {} -- 清空队列
        end) -- 结束定时器启动
    end -- 结束定时器创建分支
end -- 结束queue_apply_life函数定义

local function handle_damage_event() -- 内部函数：伤害事件处理（全局接管）
    local src = CJ.GetEventDamageSource and CJ.GetEventDamageSource() or nil -- 读取伤害来源（攻击者）
    local tgt = CJ.GetTriggerUnit and CJ.GetTriggerUnit() or nil -- 读取受伤害单位（被攻击者）
    local dmg = CJ.GetEventDamage and CJ.GetEventDamage() or 0.0 -- 读取事件伤害（原始）
    if not src or not tgt or dmg <= 0.0 then return end -- 无有效参与者或非正伤害则直接返回

    local ctx = { is_attack = false, allow_crit = true, allow_dodge = true } -- 初始化上下文（默认非普攻、允许暴击与闪避）
    if japi and japi.YDWEIsEventAttackDamage then -- 若支持YDWE事件数据接口（判定是否为“攻击伤害”）
        local ok, isAtk = pcall(japi.YDWEIsEventAttackDamage) -- 安全调用“是否为攻击伤害”接口（无参数版本）
        if ok then ctx.is_attack = (isAtk == true) end -- 调用成功则写入标记（布尔化）
    end -- 结束攻击伤害判定分支

    emit("damaging", { source = src, target = tgt, base = dmg, ctx = ctx }) -- 先派发“前置事件”（供其他系统做前置校正/记录）

    if japi and japi.EXSetEventDamage then -- 若支持扩展接口：直接将事件伤害置零（彻底接管）
        japi.EXSetEventDamage(0.0) -- 清除本次事件伤害（避免JASS系再次接管与重复扣血）
    end -- 结束事件清零分支

    local final, did_crit, did_dodge = calc_final_damage(src, tgt, dmg, ctx) -- 计算最终伤害与暴击/闪避标记
    if final > 0.0 then -- 仅当最终伤害为正时
        queue_apply_life(tgt, final) -- 将“扣血修正”入队（事件后一次性执行）
        local ls = Attr.get_lifesteal and Attr.get_lifesteal(src) or 0.0 -- 读取攻击者吸血比例（0~1），若接口不存在则视为0
        if ls and ls > 0.0 then -- 存在吸血则计算并应用
            local curS = CJ.GetUnitState(src, CJ.UNIT_STATE_LIFE) or 0.0 -- 读取攻击者当前生命
            local maxS = CJ.GetUnitState(src, CJ.UNIT_STATE_MAX_LIFE) or 0.0 -- 读取攻击者最大生命
            local healS = final * ls -- 计算应回复的生命值
            local toS = curS + healS -- 计算回复后的目标生命
            if toS > maxS then toS = maxS end -- 不超过最大生命值
            CJ.SetUnitState(src, CJ.UNIT_STATE_LIFE, toS) -- 应用回复（吸血效果）
        end -- 结束吸血分支
    end -- 结束最终伤害为正分支

    emit("damaged", { source = src, target = tgt, base = dmg, final = final, crit = did_crit, dodge = did_dodge, ctx = ctx }) -- 派发“后置事件”（供浮字/UI等使用）
end -- 结束handle_damage_event函数定义

local function ensure_event_registered() -- 内部函数：注册全局“单位受伤”事件（单例）
    if dmg_trig then return end -- 若已注册则直接返回
    dmg_trig = CJ.CreateTrigger() -- 创建触发器句柄
    if CJ.YDWESyStemAnyUnitDamagedRegistTrigger then -- 若支持YDWE的全局受伤事件注册
        CJ.YDWESyStemAnyUnitDamagedRegistTrigger(dmg_trig) -- 注册“任意单位受伤”事件（信息更完整）
    else -- 否则为每个玩家分别注册原生“受伤害”事件
        for i = 0, 15 do -- 遍历0~15号玩家
            CJ.TriggerRegisterPlayerUnitEvent(dmg_trig, CJ.Player(i), CJ.EVENT_PLAYER_UNIT_DAMAGED, nil) -- 为该玩家注册受伤事件
        end -- 结束玩家遍历
    end -- 结束注册方式分支
    CJ.TriggerAddAction(dmg_trig, handle_damage_event) -- 将事件处理函数绑定到触发器
end -- 结束ensure_event_registered函数定义

function M.Init() -- 对外接口：初始化伤害系统（注册事件、准备修正队列）
    ensure_event_registered() -- 注册全局受伤事件（首次调用时生效）
end -- 结束Init接口

function M.Deal(caster, target, base_damage, opts) -- 对外接口：直接对目标造成“代码伤害”（不依赖原生事件）
    if not is_unit_valid(target) or not is_unit_valid(caster) then return false end -- 入参校验：施法者或目标无效则终止
    local dmg0 = tonumber(base_damage) or 0.0 -- 解析基础伤害
    if dmg0 <= 0.0 then return false end -- 非正伤害无需处理
    opts = opts or {} -- 规范化参数表
    local ctx = { is_attack = false, allow_crit = (opts.can_crit ~= false), allow_dodge = (opts.allow_dodge ~= false) } -- 构造上下文（默认允许暴击与闪避）
    emit("damaging", { source = caster, target = target, base = dmg0, ctx = ctx, code = true }) -- 派发前置事件（标记code=true）
    local final, did_crit, did_dodge = calc_final_damage(caster, target, dmg0, ctx) -- 计算最终伤害
    if final > 0.0 then -- 仅当最终伤害为正时
        queue_apply_life(target, final) -- 将扣血修正入队
        local ls = Attr.get_lifesteal and Attr.get_lifesteal(caster) or 0.0 -- 读取吸血比例
        if ls and ls > 0.0 then -- 存在吸血则应用
            local curS = CJ.GetUnitState(caster, CJ.UNIT_STATE_LIFE) or 0.0 -- 当前生命
            local maxS = CJ.GetUnitState(caster, CJ.UNIT_STATE_MAX_LIFE) or 0.0 -- 最大生命
            local healS = final * ls -- 回复量
            local toS = curS + healS -- 目标生命
            if toS > maxS then toS = maxS end -- 上限保护
            CJ.SetUnitState(caster, CJ.UNIT_STATE_LIFE, toS) -- 应用回复
        end -- 结束吸血分支
    end -- 结束最终伤害为正分支
    emit("damaged", { source = caster, target = target, base = dmg0, final = final, crit = did_crit, dodge = did_dodge, ctx = ctx, code = true }) -- 派发后置事件（供浮字/UI使用）
    return true -- 返回执行成功
end -- 结束Deal接口

return M -- 返回模块主表，供外部脚本require后调用统一伤害系统接口
