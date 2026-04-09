local CJ = require 'jass.common' -- 引入JASS通用接口库（提供玩家/单位/触发器/计时器等原生函数，确保所有逻辑在主机同步执行）
local japi = require 'jass.japi' -- 引入JAPI扩展库（用于可选的本地表现与屏显提示，不参与核心逻辑）
local ItemFactory = require 'talisman_system.item_factory' -- 引入符箓工厂模块（用于创建与刷新测试用符箓实例）
local ItemRuntime = require 'item_runtime' -- 引入物品运行时模块（用于写入词条/灵力/威力等测试数据字段）
local EffectLib = require 'talisman_system.magic_effect_lib' -- 引入魔法效果库（用于枚举主动效果ID与读取消耗/脚本信息）

local M = {} -- 定义并导出模块表（魔法效果批量测试模块），包含Init与OnReload入口

local RUNTIME = _G.__MAGIC_EFFECT_TEST_RUNTIME -- 从全局环境读取“测试运行时”对象（跨热更保持状态与清理资源）
if not RUNTIME then -- 若全局尚未创建运行时对象
    RUNTIME = { runners = {}, trig_chat = nil } -- 创建运行时根对象（runners存每玩家的测试状态，trig_chat为聊天命令触发器）
    _G.__MAGIC_EFFECT_TEST_RUNTIME = RUNTIME -- 将运行时对象存回全局（便于热更后继续访问）
end -- 结束运行时对象初始化分支

local function __find_player_hero(p) -- 定义内部函数：查找并返回该玩家的一个“存活英雄单位”（无英雄则返回nil）
    local g = CJ.CreateGroup() -- 创建单位组句柄（用于枚举该玩家的单位集合，原生句柄需显式销毁）
    CJ.GroupEnumUnitsOfPlayer(g, p, nil) -- 将该玩家旗下所有单位加入枚举组（过滤器留空，后续自行判断）
    local hero = nil -- 初始化返回值（英雄单位句柄）为nil（尚未找到）
    while true do -- 开始循环遍历单位组（逐个取出），直到耗尽
        local u = CJ.FirstOfGroup(g) -- 从单位组读取一个单位句柄（若为空表示枚举结束）
        if not u then break end -- 若无单位则退出循环（结束枚举）
        CJ.GroupRemoveUnit(g, u) -- 将该单位从单位组中移除（避免下一次仍返回同一单位导致死循环）
        if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) and (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 then -- 判断该单位是否为英雄且存活（生命值高于死亡阈值）
            hero = u -- 记录该单位为英雄（作为返回值）
            break -- 已找到英雄，提前退出循环（无需继续枚举）
        end -- 结束英雄与存活判断分支
    end -- 结束单位枚举循环
    CJ.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，避免句柄泄漏）
    return hero -- 返回找到的英雄单位（若未找到则为nil）
end -- 结束__find_player_hero函数定义

local function __find_nearest_enemy(center, range) -- 定义内部函数：在指定单位附近范围内（半径range）查找最近的敌方单位（返回其句柄或nil）
    if not center or CJ.GetUnitTypeId(center) == 0 then return nil end -- 防御性校验：中心单位必须有效（未被移除）
    local x = CJ.GetUnitX(center) -- 读取中心X坐标（用于枚举范围中心）
    local y = CJ.GetUnitY(center) -- 读取中心Y坐标（用于枚举范围中心）
    local owner = CJ.GetOwningPlayer(center) -- 读取中心单位所属玩家（用于敌友判定）
    local g = CJ.CreateGroup() -- 创建单位组句柄（用于范围枚举，需显式销毁）
    CJ.GroupEnumUnitsInRange(g, x, y, tonumber(range) or 1000.0, nil) -- 在以中心为圆心、半径range的范围内枚举单位（过滤器留空）
    local best = nil -- 初始化最近敌方单位句柄为nil（尚未找到）
    local bestDist2 = 1e18 -- 初始化最小距离平方为极大值（用于比较更新）
    while true do -- 遍历范围内单位集合（逐个读取）
        local u = CJ.FirstOfGroup(g) -- 从单位组读取一个单位句柄（若为空表示枚举结束）
        if not u then break end -- 若为空则退出循环（结束遍历）
        CJ.GroupRemoveUnit(g, u) -- 将该单位从单位组中移除（避免重复返回导致死循环）
        local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 判定该单位是否存活（生命值高于死亡阈值）
        local enemy = CJ.IsUnitEnemy(u, owner) -- 判定该单位是否为中心单位的敌对单位（联盟关系判定）
        if alive and enemy then -- 仅在目标存活且为敌方时执行距离计算与候选更新
            local dx = CJ.GetUnitX(u) - x -- 计算X方向偏移量（目标相对中心）
            local dy = CJ.GetUnitY(u) - y -- 计算Y方向偏移量（目标相对中心）
            local d2 = dx * dx + dy * dy -- 计算距离的平方（避免sqrt开销，比较即可）
            if d2 < bestDist2 then -- 若当前目标距离更近
                best = u -- 更新最近敌方单位句柄
                bestDist2 = d2 -- 更新最小距离平方值（用于后续比较）
            end -- 结束最近目标更新分支
        end -- 结束存活与敌方判定分支
    end -- 结束单位枚举循环
    CJ.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，避免句柄泄漏）
    return best -- 返回在范围内找到的最近敌方单位（若不存在则为nil）
end -- 结束__find_nearest_enemy函数定义

local function __ensure_test_item(player) -- 定义内部函数：为该玩家确保存在一个“测试用符箓”物品实例（不存在则创建并放入英雄背包）
    local pid = CJ.GetPlayerId(player) -- 读取玩家ID（0基）
    local st = RUNTIME.runners[pid] -- 读取该玩家的测试状态对象（若不存在将在调用处创建）
    if st and st.item and st.item ~= 0 and CJ.GetItemTypeId(st.item) ~= 0 then -- 若状态中已存在有效的测试物品句柄
        return st.item -- 直接返回该物品（避免重复创建导致背包污染）
    end -- 结束已有物品分支
    local it = ItemFactory.CreateTalismanForPlayer(player, { paperTier = 1, inkTier = 1, quality = 80 }) -- 调用工厂接口：为该玩家创建一张1阶符箓（用于测试，品质80%）
    if not it or it == 0 then return nil end -- 若创建失败则返回nil（避免后续写入无效句柄）
    ItemRuntime.Set(it, 'mana', 9999) -- 将该测试物品的当前灵力设置为极高值（9999），确保批量测试过程中不会因灵力不足而中断
    local TT = ItemRuntime.GetTalismanTable(it) -- 读取符箓分类子表（用于同步显示用字段）
    if TT then TT.mana_cur = 9999 TT.mana_max = math.max(TT.mana_max or 9999, 9999) end -- 同步分类子表的当前/上限灵力为9999（保证面板显示一致）
    ItemFactory.RefreshUbertip(it) -- 刷新实例名称与说明（显示最新灵力与词条占位）
    return it -- 返回创建的测试物品实例句柄
end -- 结束__ensure_test_item函数定义

local function __update_item_for_effect(item, eid, pv) -- 定义内部函数：将测试物品更新为“仅包含指定主动效果”的配置（含独立显示数值）
    if not item or item == 0 then return end -- 防御性校验：实例句柄必须有效
    local shownPower = math.max(1, math.floor(tonumber(pv) or 200)) -- 解析并规范测试伤害显示值（默认200，保底>=1）
    ItemRuntime.Set(item, 'affixes', { eid }) -- 写入运行时“已激活词条ID列表”为仅该效果（符箓系统将按此列表触发脚本）
    ItemRuntime.Set(item, 'power_value', shownPower) -- 写入运行时“威力基准”为测试显示值（用于缺省退回）
    ItemRuntime.Set(item, 'power_values', { shownPower }) -- 写入运行时“按位置”的独立显示数值列表为单元素（与说明一致）
    ItemRuntime.Set(item, 'cd_sec', 0) -- 写入运行时冷却秒数为0（测试场景不使用外部冷却，使用内部CD顺序触发）
    ItemRuntime.Set(item, 'cd_until', 0) -- 写入运行时冷却结束时间戳为0（未进入冷却）
    local TT = ItemRuntime.GetTalismanTable(item) -- 读取符箓分类子表（用于面板显示更新）
    if TT then -- 若存在分类子表（标准工厂创建的符箓均存在）
        TT.affixes = { eid } -- 在分类子表中记录“已激活词条列表”为仅该效果（用于说明“词条：”显示）
        TT.affixes_all = { eid } -- 在分类子表中记录“全部词条列表”为仅该效果（避免出现灰色占位）
        TT.affix_active_map = { [eid] = true } -- 在分类子表中标记该效果为激活（用于面板高亮）
        TT.power_value = shownPower -- 在分类子表中记录威力基准（供效果库计算与说明展示）
        TT.power_values = { shownPower } -- 在分类子表中记录“按位置”的独立显示数值（与运行时保持一致）
        TT.cd_sec = 0 TT.cd_until = 0 -- 在分类子表同步冷却字段（与运行时一致）
    end -- 结束分类子表写入分支
    ItemFactory.RefreshUbertip(item) -- 调用工厂统一刷新接口（按运行时与分类子表生成最新名称与说明）
end -- 结束__update_item_for_effect函数定义

local function __advance_step(pid, no_attack) -- 定义内部函数：推进该玩家测试到下一步（切换下一个主动效果；可选不立刻普攻）
    local st = RUNTIME.runners[pid] -- 读取该玩家的测试状态对象（必须存在）
    if not st then return end -- 若状态不存在则返回（防御，避免空调用）
    if st.index > #st.list then -- 若当前索引超过列表长度（已完成全部测试项）
        CJ.DisplayTimedTextToPlayer(st.player, 0.0, 0.0, 3.0, "|cff00ff00[测试]|r 魔法效果批量测试已完成") -- 屏显绿色提示：测试完成
        print(string.format("【魔法测试】玩家=%d 已完成，共测试%d项", pid, #st.list)) -- 打印日志：测试完成统计
        st.index = 1 -- 将索引重置为1（便于后续再次启动从头开始）
        return -- 返回，结束本次推进调用
    end -- 结束完成判断分支
    local eid = st.list[st.index] -- 读取当前要测试的效果ID（按索引顺序）
    __update_item_for_effect(st.item, eid, st.power) -- 将测试物品更新为仅包含该效果，并写入显示伤害值（统一为st.power）
    CJ.DisplayTimedTextToPlayer(st.player, 0.0, 0.0, 2.5, string.format("|cffffcc00[测试]|r 当前效果：|cff00ff00%s|r（第%d/%d项）", tostring(eid), st.index, #st.list)) -- 屏显提示：当前效果ID与进度位置
    local target = __find_nearest_enemy(st.hero, 1000.0) -- 在英雄周围1000码范围内查找最近敌方单位（由用户在附近设置靶子）
    if not target and not no_attack then -- 若未找到敌人且当前需要立刻普攻
        CJ.DisplayTimedTextToPlayer(st.player, 0.0, 0.0, 2.5, "|cffff0000[测试]|r 未找到1000码内的敌人，跳过该项") -- 屏显红字提示：未找到敌人
        st.index = st.index + 1 -- 将测试索引推进到下一项
        __advance_step(pid, false) -- 立即递归推进下一项（避免卡住）
        return -- 返回，结束本次推进
    end -- 结束“未找到敌人”分支
    st.await = eid -- 写入当前“等待的效果ID”（用于在被攻击事件中确认攻击者为该玩家英雄，并且这是当前步骤）
    if not st.trig_attack then -- 若尚未为该玩家创建“攻击事件监听触发器”（避免重复创建）
        local ta = CJ.CreateTrigger() -- 创建一次攻击事件触发器（监听“任意玩家单位被攻击”的事件）
        for i = 0, 15 do -- 为所有可能玩家索引注册“单位被攻击”事件（确保我们的英雄作为攻击者时也能在受击方玩家事件中捕捉到）
            CJ.TriggerRegisterPlayerUnitEvent(ta, CJ.Player(i), CJ.EVENT_PLAYER_UNIT_ATTACKED, nil) -- 针对玩家i的单位被攻击事件注册到该触发器（过滤器留空）
        end -- 结束全玩家注册循环
        CJ.TriggerAddAction(ta, function() -- 绑定事件回调（在任何该玩家单位被攻击时执行一次）
            local attacker = CJ.GetAttacker and CJ.GetAttacker() or nil -- 读取攻击者单位（发起普攻的单位）
            local victim = CJ.GetTriggerUnit() -- 读取受击单位（被攻击者）
            if not attacker or CJ.GetUnitTypeId(attacker) == 0 then return end -- 防御：攻击者必须有效
            if attacker ~= st.hero then return end -- 防御：仅当攻击者正是该玩家的英雄时才处理（避免误触发其它单位）
            if not st.await then return end -- 防御：仅在“等待当前步骤的攻击事件”时才推进（避免重复）
            print(string.format("【魔法测试】玩家=%d 攻击触发：效果=%s 受击者=%s", pid, tostring(st.await), tostring(victim))) -- 打印日志：确认攻击事件已触发并记录受击者
            st.await = nil -- 清空等待标记（避免重复推进）
            -- 分模式处理：auto=自动普攻推进；dyn=仅切换词条（不自动普攻）
            local t = CJ.CreateTimer() -- 创建一次性计时器用于延迟执行（确保技能系统已读取当前词条并完成释放）
            CJ.TimerStart(t, 0.10, false, function() -- 启动计时器：延迟0.10秒后执行（避免与技能系统在同一事件中抢序）
                CJ.DestroyTimer(t) -- 销毁该一次性计时器句柄（释放原生资源）
                if st.mode == 'auto' then -- 分支：自动推进模式（连续普攻测试）
                    st.index = st.index + 1 -- 将测试索引推进到下一项（准备下一轮）
                    __advance_step(pid, false) -- 调用推进函数，切换到下一效果并继续测试（会下达普攻指令）
                else -- 分支：动态切换模式（触发后仅切换词条，不自动普攻）
                    st.index = st.index + 1 -- 将测试索引推进到下一项（准备下一轮）
                    if st.index > #st.list then st.index = 1 end -- 若越界则回到列表首项（形成循环）
                    local next_eid = st.list[st.index] -- 读取下一项效果ID（目标词条）
                    __update_item_for_effect(st.item, next_eid, st.power) -- 将测试物品切换为下一词条（更新说明与显示值）
                    st.await = next_eid -- 写回“等待的效果ID”为新词条（下一次普攻时继续循环切换）
                    CJ.DisplayTimedTextToPlayer(st.player, 0.0, 0.0, 2.0, string.format("|cffffcc00[测试]|r 已切换到下一个词条：|cff00ff00%s|r（第%d/%d）", tostring(next_eid), st.index, #st.list)) -- 屏显提示：动态切换到下一词条
                end -- 结束模式分支
            end) -- 结束计时器启动块
        end) -- 结束绑定事件回调
        st.trig_attack = ta -- 将攻击事件触发器句柄写入状态（便于热更清理与重用）
    end -- 结束创建攻击事件触发器分支
    if not no_attack then CJ.IssueTargetOrder(st.hero, "attack", target) end -- 若允许立刻普攻，则向英雄单位下达“攻击”指令（目标为最近敌人）
end -- 结束__advance_step函数定义

local function __start_runner(tp, args) -- 定义内部函数：为该玩家启动批量测试运行器（按顺序遍历所有主动效果，并逐项触发普攻测试）
    local pid = CJ.GetPlayerId(tp) -- 读取玩家ID（0基，用作运行时表键）
    local hero = __find_player_hero(tp) -- 查找该玩家的存活英雄单位（作为攻击者）
    if not hero then -- 若未找到英雄单位
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, "|cffff0000[测试]|r 未找到存活英雄，无法启动魔法效果测试") -- 屏显红字提示：未找到英雄
        print(string.format("【魔法测试】玩家=%d 无英雄，启动失败", pid)) -- 打印日志：启动失败原因
        return -- 返回，结束启动流程
    end -- 结束未找到英雄分支
    local list = EffectLib.list_ids('ACTIVE') -- 枚举当前魔法效果库中所有“主动型”效果ID（含近战/远程类别）
    table.sort(list, function(a, b) return tostring(a) < tostring(b) end) -- 对效果ID列表进行字典序排序（保证测试顺序稳定可复现，避免因表迭代序导致不确定）
    if #list == 0 then -- 若当前无主动效果可测试（库为空）
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, "|cffff0000[测试]|r 效果库中无主动效果，无法执行批量测试") -- 屏显红字提示：库为空
        print("【魔法测试】效果库无主动效果，启动失败") -- 打印日志：启动失败原因（便于排查）
        return -- 返回，结束启动流程
    end -- 结束库为空分支
    local st = RUNTIME.runners[pid] -- 读取该玩家既有测试状态（若存在则复用触发器与物品）
    if not st then -- 若该玩家尚未创建测试状态对象
        st = { player = tp, hero = hero, item = nil, trig_attack = nil, index = 1, list = list, power = 200, await = nil } -- 初始化测试状态：记录玩家/英雄/索引/列表/默认测试伤害值
        RUNTIME.runners[pid] = st -- 将新的测试状态写入运行时表（挂接到该玩家ID项下）
    else -- 若状态已存在（可能是热更后保留或之前启动过）
        st.player = tp -- 更新玩家句柄（以防重载后句柄变化）
        st.hero = hero -- 更新英雄句柄（以防玩家切换/复活）
        st.list = list -- 更新效果列表（以库最新注册为准）
        st.index = 1 -- 重置测试索引为1（从头开始测试）
        st.power = 200 -- 重置默认测试伤害显示值为200（可选从聊天参数覆盖）
        st.await = nil -- 清空等待标记（避免旧步骤残留）
    end -- 结束状态初始化/更新分支
    if args and type(args) == 'string' then -- 若聊天命令包含参数字符串（如“-s mf dyn 250”/“-s mf auto 300”/“-s mf 250”）
        local mode_word = args:match("^(%a+)") -- 解析首个单词参数（纯字母，识别模式）
        local num_word = args:match("%s+(%d+)$") -- 解析末尾的纯数字（可选伤害显示值）
        if mode_word and (mode_word == 'dyn' or mode_word == 'auto') then -- 若提供了模式参数且合法
            st.mode = mode_word -- 写入模式：'dyn'=动态切换（触发后切词条）；'auto'=自动普攻推进（连续测试）
        else -- 若未提供模式参数，则保持默认（auto），兼容旧用法
            st.mode = st.mode or 'auto' -- 保持或默认设为'auto'（连续普攻测试）
        end -- 结束模式解析分支
        local num = tonumber(num_word or args:match("^(%d+)") or "") -- 优先取末尾数字，若无则尝试整串起始的数字（兼容旧用法）
        if num and num > 0 then st.power = math.floor(num) end -- 若解析到有效正数，则覆盖默认测试伤害显示值（向下取整）
    else
        st.mode = st.mode or 'auto' -- 若无参数字符串，则默认模式为'auto'（兼容原有行为）
    end -- 结束参数解析分支
    st.item = __ensure_test_item(tp) -- 为该玩家确保存在一个测试用符箓物品（若不存在则创建并放入英雄背包）
    if not st.item then -- 若物品创建失败或不存在
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, "|cffff0000[测试]|r 创建测试用符箓失败，无法执行批量测试") -- 屏显红字提示：无法创建测试物品
        print(string.format("【魔法测试】玩家=%d 创建测试物品失败", pid)) -- 打印日志：创建失败详情
        return -- 返回，结束启动流程
    end -- 结束创建失败分支
    CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, string.format("|cff00ccff[测试]|r 启动（模式=%s，总%d项），测试伤害显示值=%d", st.mode or 'auto', #list, st.power)) -- 屏显蓝字提示：启动测试并显示模式/项数/伤害值
    print(string.format("【魔法测试】玩家=%d 启动，模式=%s 项目=%d 伤害显示值=%d", pid, tostring(st.mode or 'auto'), #list, st.power)) -- 打印日志：记录启动参数（便于复现与排查）
    if (st.mode or 'auto') == 'auto' then -- 分支：自动推进模式（连续普攻测试）
        __advance_step(pid, false) -- 调用推进函数：切换到第1项效果并立刻发起一次普攻（后续由攻击事件推进）
    else -- 分支：动态切换模式（仅切换词条，不自动普攻）
        __advance_step(pid, true) -- 调用推进函数：切换到第1项效果并创建攻击事件监听（不立刻普攻）
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 2.5, "|cffffcc00[测试]|r 动态切换模式：每次普攻触发后自动切换到下一词条") -- 屏显提示：说明动态切换模式行为
    end -- 结束模式分支
end -- 结束__start_runner函数定义

local function __stop_runner(tp) -- 定义内部函数：停止并清理该玩家的测试运行器（注销触发器/计时器并保留物品）
    local pid = CJ.GetPlayerId(tp) -- 读取玩家ID（0基，用作运行时表键）
    local st = RUNTIME.runners[pid] -- 读取该玩家的测试状态对象（若存在）
    if not st then -- 若状态不存在（尚未启动过）
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 2.0, "|cffffcc00[测试]|r 尚未启动，无需停止") -- 屏显黄字提示：未启动无需停止
        return -- 返回，结束停止流程
    end -- 结束“未启动”分支
    if st.trig_attack then CJ.DestroyTrigger(st.trig_attack) st.trig_attack = nil end -- 若存在攻击事件触发器，销毁之并清空引用（释放原生资源）
    st.await = nil -- 清空等待标记（避免残留推进）
    CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 2.0, "|cff00ff00[测试]|r 已停止魔法效果批量测试（保留测试物品）") -- 屏显绿色提示：运行器已停止
    print(string.format("【魔法测试】玩家=%d 停止测试", pid)) -- 打印日志：记录停止事件
end -- 结束__stop_runner函数定义

function M.Init() -- 定义模块初始化入口：为所有玩家注册“-s mf”聊天命令（支持模式auto/dyn、可选伤害参数与stop子命令）
    if RUNTIME.trig_chat then return end -- 若聊天命令触发器已注册则直接返回（避免重复注册造成多次触发）
    local trig = CJ.CreateTrigger() -- 创建聊天事件触发器句柄（用于绑定“-s mf”命令与扩展参数）
    for i = 0, 15 do -- 遍历最多16位玩家（0~15索引），为每位玩家注册聊天事件监听
        local p = CJ.Player(i) -- 读取当前索引对应的玩家句柄（用于注册到触发器）
        CJ.TriggerRegisterPlayerChatEvent(trig, p, "-s mf", false) -- 注册“前缀匹配 -s mf”聊天事件（false=允许跟随参数，如“-s mf 250”或“-s mf stop”）
    end -- 结束玩家注册循环
    CJ.TriggerAddAction(trig, function() -- 绑定聊天事件动作函数（当任一玩家输入“-s mf ...”时执行一次）
        local tp = CJ.GetTriggerPlayer and CJ.GetTriggerPlayer() or CJ.Player(0) -- 读取触发该事件的玩家句柄（若接口不可用则回退玩家1）
        local s = CJ.GetEventPlayerChatString and CJ.GetEventPlayerChatString() or "" -- 读取聊天文本（若不可用则空字符串）
        local rest = s:match("^%-s mf%s*(.*)$") or "" -- 使用模式匹配解析参数部分（去除前缀并保留其后的任意字符）
        if rest ~= "" and rest:match("^stop%f[%A]") then -- 若参数以“stop”开头（单词边界）则视为停止命令
            __stop_runner(tp) -- 调用停止运行器（销毁攻击触发器并清空等待）
            return -- 返回，结束处理
        end -- 结束stop分支
        __start_runner(tp, rest) -- 启动该玩家的批量测试运行器（按顺序遍历所有主动效果并逐项发起普攻）
    end) -- 结束绑定动作函数
    RUNTIME.trig_chat = trig -- 将聊天命令触发器句柄记录到运行时（便于热更清理与避免重复注册）
    print("|cff00ccff[测试]|r 已注册：-s mf [auto|dyn] [伤害值]|stop（auto=连续普攻测试，dyn=触发后切词条）") -- 打印中文提示：命令注册完成与用法说明
end -- 结束Init函数定义

function M.OnReload() -- 定义热更回调入口：当模块被热更时，保持聊天命令触发器不变，仅打印提示（攻击触发器按玩家状态保留）
    print("|cff00ccff[测试]|r 魔法效果测试模块已重载（支持auto/dyn模式；聊天命令保持，攻击触发器按状态保留）") -- 打印中文提示：模块已重载（运行器状态保持）
end -- 结束OnReload函数定义

return M -- 返回模块主表（供main.lua或其它模块require以注册命令与运行测试）
