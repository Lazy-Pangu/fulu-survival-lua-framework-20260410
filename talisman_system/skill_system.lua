local jass = require 'jass.common' -- 引入JASS通用库（原生接口）
local japi = require 'jass.japi' -- 引入JAPI扩展库（用于UI与事件）
local ItemRuntime = require 'item_runtime' -- 引入物品运行时数据模块（读取与写入灵力/词条）
local ItemFactory = require 'talisman_system.item_factory' -- 引入物品工厂模块（统一刷新说明接口）
local EffectLib = require 'talisman_system.magic_effect_lib' -- 引入魔法效果库（词条定义与脚本）
local MallGrant = require "mall.grant_service"

local SkillSystem = {}
local INTERNAL_EFFECT_DELAY = 0.50 -- 每个词条的内部触发间隔（秒）（避免瞬发造成卡顿与表现拥挤）
local DEFAULT_ACTIVE_CD = 3.0
local trigger_active_effects_sequential -- 前置声明：按内部间隔顺序触发主动效果脚本（供handle_attack闭包引用）

-- 全局秒制时钟（仅用于CD与动画进度，主机同步触发器维护，避免使用本地时间造成不同步）
SkillSystem._clock = 0.0 -- 当前秒制时钟值（累计）
SkillSystem._clock_timer = nil -- 时钟计时器句柄（循环更新）

local function start_clock_timer() -- 启动全局时钟计时器（1/32秒间隔）
    if SkillSystem._clock_timer then return end -- 防御：避免重复启动
    local t = jass.CreateTimer() -- 创建计时器句柄
    SkillSystem._clock_timer = t -- 保存计时器到模块表
    jass.TimerStart(t, 0.03125, true, function() -- 每1/32秒累加一次（与引擎帧刻对齐）
        SkillSystem._clock = SkillSystem._clock + 0.03125 -- 累加时钟值（秒）
    end) -- 结束计时器回调绑定
end -- 结束start_clock_timer函数定义

local function find_item_slot(unit, item) -- 查找该物品在单位物品栏中的格位索引（0~5，找不到返回-1）
    if not unit or not item or item == 0 then return -1 end -- 防御性校验
    local size = jass.UnitInventorySize(unit) or 6 -- 读取物品栏大小
    for i = 0, size - 1 do -- 遍历格位
        local it = jass.UnitItemInSlot(unit, i) -- 读取该格位物品
        if it and it == item then return i end -- 匹配实例句柄则返回该索引
    end -- 结束遍历
    return -1 -- 未找到返回-1
end -- 结束find_item_slot函数定义

local function is_talisman(item)
    local id = jass.GetItemTypeId(item)
    local s = ''
    for i=1,4 do local c = id % 256; s = string.char(c) .. s; id = math.floor(id/256) end
    return s:match('^Ifm%d') ~= nil
end

local function has_active_affix(affixes)
    for _, eid in ipairs(affixes or {}) do
        local def = EffectLib.get(eid)
        if def and def.type == 'ACTIVE' then
            return true
        end
    end
    return false
end

local function resolve_cd_seconds(item, affixes, owner)
    local cd_sec = tonumber(ItemRuntime.Get(item, 'cd_sec')) or 0
    if has_active_affix(affixes) and cd_sec < DEFAULT_ACTIVE_CD then
        cd_sec = DEFAULT_ACTIVE_CD
        ItemRuntime.Set(item, 'cd_sec', cd_sec)
        local TT = ItemRuntime.GetTalismanTable(item)
        if TT then
            TT.cd_sec = cd_sec
        end
    end
    local bonus = owner and MallGrant.GetSkillBonus(jass.GetOwningPlayer(owner)) or nil
    local reduce_pct = bonus and (tonumber(bonus.active_cd_reduce_pct) or 0) or 0
    if reduce_pct > 0 then
        if reduce_pct > 90 then reduce_pct = 90 end
        cd_sec = cd_sec * (1.0 - reduce_pct / 100.0)
    end
    return cd_sec
end

local function handle_use()
    local unit = jass.GetTriggerUnit()
    local item = jass.GetManipulatedItem()
    if not unit or not item or item == 0 then return end
    if not is_talisman(item) then return end
    local bonus = MallGrant.GetSkillBonus(jass.GetOwningPlayer(unit))
    local final_mul = 1.0 + ((tonumber(bonus.talisman_final_pct) or 0) / 100.0)
    local mana = ItemRuntime.Get(item, 'mana') or 0 -- 读取当前符箓灵力值（运行时动态）
    local affixes = ItemRuntime.Get(item, 'affixes') or {} -- 读取已激活的词条ID列表（一个词条即一个效果）
    local power = math.floor((ItemRuntime.Get(item, 'power_value') or 0) * final_mul) -- 读取威力基准（用于缺省退回）
    local pvals = ItemRuntime.Get(item, 'power_values') or {} -- 读取“按位置”的独立伤害显示值列表（用于按词条传参）
    local cost = 0
    for _, eid in ipairs(affixes) do
        local def = EffectLib.get(eid)
        if def and def.type == 'ACTIVE' then cost = cost + (def.cost_per_use or 0) end
    end
    if mana >= cost then -- 若当前灵力足以支付本次释放的总消耗，则执行释放流程
        ItemRuntime.Set(item, 'mana', mana - cost) -- 扣除符箓的当前灵力值（全局一致，影响说明与后续使用）
        for i, eid in ipairs(affixes) do -- 以位置索引遍历已激活词条（保证与显示顺序一致）
            local def = EffectLib.get(eid) -- 读取该词条对应的效果定义（包含类型与脚本）
            if def and def.type == 'ACTIVE' and type(def.script) == 'function' then -- 判断该效果为主动类型且包含可调用的脚本函数
                local pv = tonumber(pvals[i] or power) or 0 -- 读取该位置的独立伤害基值（若缺失则退回威力基准）
                pv = math.floor(pv * final_mul)
                pcall(def.script, unit, item, pv) -- 安全调用效果脚本：传入施法单位、符箓物品与“按位置”的伤害基值（与说明一致）
            end -- 结束主动效果与脚本有效性分支
        end -- 结束词条遍历
        ItemFactory.RefreshUbertip(item) -- 调用工厂统一刷新接口（按运行时数据更新实例名称与说明）
        jass.DisplayTextToPlayer(jass.GetOwningPlayer(unit), 0, 0, string.format('释放符箓，消耗灵力%d，威力%d', cost, power)) -- 向施法者所属玩家显示一次释放提示（纯表现）
    else
        jass.DisplayTextToPlayer(jass.GetOwningPlayer(unit), 0, 0, '灵力不足，无法释放符箓')
    end
end

-- 普攻触发：在“被攻击”事件开始时，尝试触发攻击者身上的符箓主动效果（受CD门控）
local function handle_attack() -- 定义普通攻击触发处理函数（在“单位被攻击”事件开始时执行）
    local target = jass.GetTriggerUnit() -- 读取受击单位句柄（用于日志与后续敌我判定）
    local attacker = jass.GetAttacker and jass.GetAttacker() or nil -- 读取攻击者单位句柄（可能为nil，需防御）
    if not attacker or jass.GetUnitTypeId(attacker) == 0 then return end -- 防御：攻击者必须有效（为0表示已被移除）
    if (jass.GetUnitState(attacker, jass.UNIT_STATE_LIFE) or 0) <= 0.405 then return end -- 防御：死亡或濒死单位不处理（避免无效触发）
    local size = jass.UnitInventorySize(attacker) or 6 -- 读取攻击者物品栏大小（通常为6格）
    local hasTalisman = false -- 标记：攻击者是否携带至少一张符箓（仅用于调试输出降噪）
    for i = 0, size - 1 do -- 预扫描一次物品栏，判断是否存在符箓
        local it0 = jass.UnitItemInSlot(attacker, i) -- 读取该格位的物品实例句柄
        if it0 and it0 ~= 0 and is_talisman(it0) then hasTalisman = true break end -- 若发现符箓则标记并退出预扫描
    end -- 结束预扫描
    if not hasTalisman then return end -- 若攻击者没有符箓，直接返回（避免无符单位刷屏日志）
    print(string.format("【技能系统】普攻触发：攻击者=%s 受击者=%s", tostring(attacker), tostring(target))) -- 中文调试：打印一次普攻触发的攻击者/受击者
    local triggered = false -- 标记：本次普攻是否已由某张符箓触发（限制“一次普攻只触发一张符箓”）
    for i = 0, size - 1 do -- 遍历攻击者身上所有格位
        local it = jass.UnitItemInSlot(attacker, i) -- 读取该格位物品实例句柄
        if it and it ~= 0 and is_talisman(it) and not triggered then -- 仅处理“该格位是符箓且尚未触发”的情况
            print(string.format("【技能系统】发现符箓：格位=%d 物品=%s", i, tostring(it))) -- 中文调试：打印发现的符箓信息
            local mana = ItemRuntime.Get(it, 'mana') or 0 -- 读取该符箓当前灵力值（运行时）
            local affixes = ItemRuntime.Get(it, 'affixes') or {} -- 读取该符箓已激活的词条ID列表
            local bonus = MallGrant.GetSkillBonus(jass.GetOwningPlayer(attacker))
            local final_mul = 1.0 + ((tonumber(bonus.talisman_final_pct) or 0) / 100.0)
            local power = math.floor((ItemRuntime.Get(it, 'power_value') or 0) * final_mul) -- 读取该符箓威力基准（模板基数*完美度*朱砂倍率）
            local pvals = ItemRuntime.Get(it, 'power_values') or {} -- 读取“按位置”的独立显示数值（与说明一致）
            local cd_sec = resolve_cd_seconds(it, affixes, attacker) -- 读取该符箓冷却秒数（主动符箓默认至少3秒）
            local cd_until = ItemRuntime.Get(it, 'cd_until') or 0 -- 读取该符箓冷却结束时间戳（与全局秒制时钟对比）
            print(string.format("【技能系统】冷却信息：冷却秒数=%s 结束时刻=%s 当前时钟=%s", tostring(cd_sec), tostring(cd_until), tostring(SkillSystem._clock))) -- 中文调试：打印冷却门控相关信息
            if cd_sec > 0 and SkillSystem._clock < cd_until then -- 冷却门控：设置了冷却且尚未结束
                print("【技能系统】跳过触发：该符箓处于冷却中") -- 中文调试：提示处于冷却
                goto CONTINUE_ITEM -- 跳过本符箓，继续检查下一个格位
            end -- 冷却门控结束
            local cost = 0 -- 初始化本次主动词条总消耗
            for _, eid in ipairs(affixes) do -- 遍历所有已激活词条
                local def = EffectLib.get(eid) -- 读取该词条对应的效果定义
                if def and def.type == 'ACTIVE' then cost = cost + (def.cost_per_use or 0) end -- 累加主动效果的消耗
            end -- 词条消耗累加结束
            if cost <= 0 then -- 无主动词条或总消耗为0
                print("【技能系统】跳过触发：没有可触发的主动效果") -- 中文调试：提示无主动效果
                goto CONTINUE_ITEM -- 跳过本符箓
            end -- 主动效果存在性检查结束
            if mana < cost then -- 灵力不足以支付本次触发的消耗
                print(string.format("【技能系统】跳过触发：灵力不足（当前=%s 需要=%s）", tostring(mana), tostring(cost))) -- 中文调试：提示灵力不足
                goto CONTINUE_ITEM -- 跳过本符箓
            end -- 灵力检查结束
            print(string.format("【技能系统】执行触发：扣除灵力=%s", tostring(cost))) -- 中文调试：提示即将扣除灵力并触发效果
            ItemRuntime.Set(it, 'mana', mana - cost) -- 扣除该符箓当前灵力值（同步逻辑，写入运行时键"mana"）
            local TT = ItemRuntime.GetTalismanTable(it) -- 读取该符箓分类子表（包含mana_cur等显示用字段）
            if TT then TT.mana_cur = mana - cost end -- 将分类子表的mana_cur同步为最新值（确保说明面板正确显示扣除后的灵力）
            trigger_active_effects_sequential(attacker, it, affixes, pvals, power, target, final_mul) -- 调用顺序触发工具，按内部CD依次触发主动效果
            ItemFactory.RefreshUbertip(it) -- 刷新实例说明（显示最新灵力与词条状态）
            if cd_sec > 0 then -- 若设置了冷却秒数则写入冷却并同步表现
                local until_t = SkillSystem._clock + cd_sec -- 计算冷却结束时间戳（与全局时钟同单位：秒）
                ItemRuntime.Set(it, 'cd_until', until_t) -- 写回运行时冷却结束时间戳（同步逻辑）
                local TT3 = ItemRuntime.GetTalismanTable(it)
                if TT3 then
                    TT3.cd_until = until_t
                end
                print(string.format("【技能系统】进入冷却：结束时刻=%s（持续=%ss）", tostring(until_t), tostring(cd_sec))) -- 中文调试：提示进入冷却
                local owner = jass.GetOwningPlayer(attacker) -- 读取攻击者所属玩家（用于同步表现到正确客户端）
                local pid = jass.GetPlayerId(owner) + 1 -- 计算1基玩家ID（UI层以1基约定）
                local slot = find_item_slot(attacker, it)
                if slot < 0 then slot = i end
                local data = string.format('%02d%02d%03d', pid, slot, math.floor(cd_sec * 10)) -- 编码同步数据：玩家/格位/时长(以0.1秒为单位；3秒=030)
                print(string.format("【技能系统】发送表现同步：ITCD=%s", data)) -- 中文调试：提示同步数据内容
                if jass.GetLocalPlayer and jass.GetLocalPlayer() == owner then -- 仅由拥有者客户端发送同步数据（表现异步）
                    pcall(japi.DzSyncData, 'ITCD', data) -- 发送ITCD同步数据到所有客户端（仅影响UI表现）
                end -- 本地拥有者分支结束
            end -- 冷却写入与表现同步结束
            triggered = true -- 标记：本次普攻已触发一张符箓（防止同次普攻重复触发）
        end -- 结束“该格位是符箓且尚未触发”的分支
        ::CONTINUE_ITEM:: -- 继续下一个物品格位（标签用于goto跳转）
        if triggered then break end -- 若已触发则退出循环（保证“一次普攻只触发一张符箓”）
    end -- 结束物品栏遍历
end -- 结束handle_attack定义

-- 装备被动：当英雄拾起符箓进入物品栏时，触发其PASSIVE效果的on_equip（若定义）
local function handle_pickup_equip()
    local unit = jass.GetManipulatingUnit() -- 读取操作单位（拾起者）
    local item = jass.GetManipulatedItem() -- 读取被拾起物品
    if not unit or not item or item == 0 then return end -- 防御：句柄有效
    if not is_talisman(item) then return end -- 非符箓不处理
    local affixes = ItemRuntime.Get(item, 'affixes') or {} -- 读取词条列表
    for _, eid in ipairs(affixes) do -- 遍历词条
        local def = EffectLib.get(eid)
        if def and def.type == 'PASSIVE' and type(def.on_equip) == 'function' then -- 若定义了on_equip
            pcall(def.on_equip, unit, item) -- 安全调用被动装备钩子（同步逻辑）
        end
    end
end

-- 卸下被动：当英雄放下/丢弃符箓时，触发其PASSIVE效果的on_unequip（若定义）
local function handle_drop_unequip()
    local unit = jass.GetManipulatingUnit() -- 读取操作单位（放下者）
    local item = jass.GetManipulatedItem() -- 读取被放下物品
    if not unit or not item or item == 0 then return end -- 防御：句柄有效
    if not is_talisman(item) then return end -- 非符箓不处理
    local affixes = ItemRuntime.Get(item, 'affixes') or {} -- 读取词条列表
    for _, eid in ipairs(affixes) do -- 遍历词条
        local def = EffectLib.get(eid)
        if def and def.type == 'PASSIVE' and type(def.on_unequip) == 'function' then -- 若定义了on_unequip
            pcall(def.on_unequip, unit, item) -- 安全调用被动卸下钩子（同步逻辑）
        end
    end
end

local function passive_tick()
    local tick = jass.CreateTimer()
    jass.TimerStart(tick, 1.0, true, function()
        for pid = 0, 11 do
            local p = jass.Player(pid)
            if p and jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING then
                local hero = nil
                local g = jass.CreateGroup()
                jass.GroupEnumUnitsOfPlayer(g, p, nil)
                while true do
                    local u = jass.FirstOfGroup(g)
                    if not u then break end
                    if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then hero = u end
                    jass.GroupRemoveUnit(g, u)
                end
                jass.DestroyGroup(g)
                if hero then
                    local size = jass.UnitInventorySize(hero)
                    for i = 0, size - 1 do
                        local it = jass.UnitItemInSlot(hero, i)
                        if it and it ~= 0 and is_talisman(it) then
                            local mana = ItemRuntime.Get(it, 'mana') or 0
                            local affixes = ItemRuntime.Get(it, 'affixes') or {}
                            local bonus = MallGrant.GetSkillBonus(p)
                            local mana_regen = tonumber(bonus.talisman_mana_regen) or 0
                            local cost = 0
                            for _, eid in ipairs(affixes) do
                                local def = EffectLib.get(eid)
                                if def and def.type == 'PASSIVE' then cost = cost + (def.cost_per_sec or 0) end
                            end
                            if cost > 0 or mana_regen > 0 then -- 若存在被动词条消耗且当前灵力>0
                                local newMana = math.max(0, mana - cost) -- 计算新灵力值（不低于0）
                                local TT2 = ItemRuntime.GetTalismanTable(it) -- 读取符箓分类子表（包含显示用mana_cur）
                                local mana_max = (TT2 and TT2.mana_max) or (TT2 and TT2.mana_cur) or newMana
                                newMana = math.min(mana_max, newMana + math.max(0, math.floor(mana_regen)))
                                ItemRuntime.Set(it, 'mana', newMana) -- 写回运行时灵力值（全局一致，键名"mana"）
                                if TT2 then TT2.mana_cur = newMana end -- 同步分类子表的mana_cur（确保说明面板显示与运行时一致）
                                ItemFactory.RefreshUbertip(it) -- 刷新实例说明（显示最新灵力与词条）
                            end -- 结束被动消耗分支
                        end
                    end
                end
            end
        end
    end)
end

function SkillSystem.Init()
    local trg = jass.CreateTrigger()
    for i = 0, 11 do jass.TriggerRegisterPlayerUnitEvent(trg, jass.Player(i), jass.EVENT_PLAYER_UNIT_USE_ITEM, nil) end
    jass.TriggerAddAction(trg, handle_use)
    -- 注册“单位被攻击”事件（普攻开始时机），用于触发符箓主动效果
    local ta = jass.CreateTrigger()
    for i = 0, 11 do jass.TriggerRegisterPlayerUnitEvent(ta, jass.Player(i), jass.EVENT_PLAYER_UNIT_ATTACKED, nil) end
    jass.TriggerAddAction(ta, handle_attack)
    -- 注册拾取与放下事件，用于触发被动效果的装备/卸下钩子（符箓仅在物品栏生效）
    local teq = jass.CreateTrigger()
    for i = 0, 11 do jass.TriggerRegisterPlayerUnitEvent(teq, jass.Player(i), jass.EVENT_PLAYER_UNIT_PICKUP_ITEM, nil) end
    jass.TriggerAddAction(teq, handle_pickup_equip)
    local tun = jass.CreateTrigger()
    for i = 0, 11 do jass.TriggerRegisterPlayerUnitEvent(tun, jass.Player(i), jass.EVENT_PLAYER_UNIT_DROP_ITEM, nil) end
    jass.TriggerAddAction(tun, handle_drop_unequip)
    start_clock_timer() -- 启动全局时钟（用于CD判断）
    passive_tick()
end

trigger_active_effects_sequential = function(attacker, item, affixes, pvals, power, victim, final_mul) -- 定义工具函数：按内部间隔顺序触发主动效果脚本
    local index = 0 -- 初始化触发序号（用于计算延迟）
    for idx, eid in ipairs(affixes) do -- 遍历已激活词条（按位置顺序）
        local def = EffectLib.get(eid) -- 读取词条效果定义
        if def and def.type == 'ACTIVE' and type(def.script) == 'function' then -- 仅处理主动类型且脚本有效的词条
            index = index + 1 -- 增加触发序号（用于累计延时）
            local delay = INTERNAL_EFFECT_DELAY * (index - 1) -- 计算该词条的触发延迟（第一个0秒，之后每个+0.5秒）
            local pv = tonumber(pvals[idx] or power) or 0 -- 读取该位置的独立伤害基值（无则退回威力基准）
            pv = math.floor(pv * (tonumber(final_mul) or 1.0))
            print(string.format("【技能系统】内部CD：%s 将在%.2fs后触发", tostring(eid), delay)) -- 中文调试：提示内部CD的触发计划
            local t = jass.CreateTimer() -- 创建一次性计时器用于延时触发该效果
            jass.TimerStart(t, delay, false, function() -- 启动一次性计时器（false表示非循环）
                pcall(def.script, attacker, item, pv, victim) -- 安全调用效果脚本（传入攻击者、符箓、该位置伤害值与受击单位）
                jass.DestroyTimer(t) -- 销毁计时器句柄（释放原生资源，避免句柄泄漏）
            end) -- 结束计时器启动
        end -- 结束主动效果与脚本有效性分支
    end -- 结束词条位置遍历
end -- 结束trigger_active_effects_sequential定义
return SkillSystem
