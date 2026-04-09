local jass = require 'jass.common' -- 引入JASS通用库（原生接口）
local japi = require 'jass.japi' -- 引入JAPI扩展库（旧版接口兼容）
local Database = require 'talisman_system.database' -- 引入符箓模板数据库（匹配结果取基数/词条）
local Brush = require 'talisman_system.brush' -- 引入符笔模块（读取完美度加成等）
local ItemRuntime = require 'item_runtime' -- 引入物品运行时数据模块（名称/说明动态生成）
local PaperConfig = require 'talisman_system.paper_config' -- 引入符纸配置模块（承载与灵力上限）
local CinnabarConfig = require 'talisman_system.cinnabar_config' -- 引入朱砂配置模块（满值与威力增幅系数）
local SaveRuntime = require 'save_runtime' -- 引入存档运行时（用于读取图鉴解锁集合）
local EffectLib = require 'talisman_system.magic_effect_lib'

local M = {}
local DEFAULT_ACTIVE_CD = 3.0

local function has_active_affix(affixes)
    for i = 1, #(affixes or {}) do
        local def = EffectLib.get(affixes[i])
        if def and def.type == 'ACTIVE' then
            return true
        end
    end
    return false
end

local function id2int(str) -- 定义工具函数：四字符ID转整数（FourCC）
    if type(str) ~= 'string' or #str ~= 4 then return 0 end -- 防御：入参必须为4字符字符串
    local b1, b2, b3, b4 = string.byte(str, 1, 4) -- 读取四个字符的ASCII码
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4 -- 合成为32位整数（高位在前）
end -- 结束id2int工具函数定义

local function find_hero(player) -- 定义内部函数：查找该玩家的一个携带者（优先英雄）
    local g = jass.CreateGroup() -- 创建单位组用于枚举玩家单位
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家所有单位加入组
    local hero = nil -- 初始化“英雄单位”句柄为nil
    local anyAlive = nil -- 记录任意一个存活单位作为回退携带者
    while true do -- 开始遍历单位组
        local u = jass.FirstOfGroup(g) -- 读取组内第一个单位
        if not u then break end -- 若为空则结束遍历
        if jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 判断单位是否存活
            if not anyAlive then anyAlive = u end -- 记录首个存活单位作为回退
            if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) then -- 判断是否为英雄单位
                hero = u -- 记录为英雄单位
                break -- 找到英雄后结束遍历
            end -- 结束英雄判断分支
        end -- 结束存活判断分支
        jass.GroupRemoveUnit(g, u) -- 将该单位从组移除，避免死循环
    end -- 结束遍历循环
    jass.DestroyGroup(g) -- 销毁单位组句柄，释放原生资源
    return hero or anyAlive -- 优先返回英雄，若不存在则返回任意存活单位作为携带者
end -- 结束find_hero定义

local function paper_mana_max(tier) -- 定义内部函数：根据阶位获取符纸灵力上限
    local conf = PaperConfig.get(tier) -- 读取符纸配置（数据驱动）
    return conf.maxMana -- 返回该阶位的灵力上限
end -- 结束paper_mana_max定义

local function cinnabar_amp(tier) -- 定义内部函数：根据阶位获取朱砂威力增幅系数
    local mul = CinnabarConfig.getPowerMul(tier) -- 读取朱砂配置的增幅系数
    return tonumber(string.format('%.1f', mul)) -- 规范为一位小数的字符串再转数值，确保显示一致
end -- 结束cinnabar_amp定义

local function build_affixes(template, paperTier, extra_rate) -- 定义内部函数：根据符纸容量生成激活词条集合，并接入符笔“额外词条概率”
    local skills = (template and template.skills) or {} -- 读取模板内置的词条/效果ID列表
    local conf = PaperConfig.get(paperTier) -- 读取符纸配置（承载数量）
    local capacity = tonumber(conf.maxAffix) or 1 -- 使用配置中的最大词条承载数量
    local activated = {} -- 已激活的词条ID列表（用于实际释放与消耗计算）
    local active_map = {} -- 已激活词条的映射表（key=eid -> true，用于面板高亮）
    local total = #skills -- 模板默认词条总数（效果条目数）
    if total <= 0 then return activated, skills, active_map end -- 若模板无词条，直接返回空结构
    -- 修正方案：确保 allSkills 与 activated 的逻辑一致性
    -- 当 capacity <= total 时：allSkills 显示全部模板（灰色/绿色），activated 是子集
    -- 当 capacity > total 时：allSkills 应该完全等于 activated（全部激活且包含重复项）
    
    local allSkills = {} 
    local active_indices = {}

    if capacity <= total then -- 分支：可承载的词条数不超过模板自带数目
        -- 情况1：容量不足以覆盖所有模板词条
        -- 面板显示所有模板词条（灰色/绿色），激活其中 capacity 个
        for i = 1, total do
            allSkills[i] = skills[i]
        end
        
        -- 随机选择 capacity 个激活
        local indices = {}
        for i = 1, total do indices[i] = i end
        for i = 1, capacity do
            local k = jass.GetRandomInt(i, total)
            indices[i], indices[k] = indices[k], indices[i]
        end
        
        for i = 1, capacity do
            local idx = indices[i]
            local eid = skills[idx]
            activated[#activated+1] = eid
            active_map[eid] = true
            -- 记录在 allSkills 中的索引（即 idx）
            active_indices[#active_indices+1] = idx
        end
        
        -- 对 active_indices 进行排序，以便在面板上看起来比较整齐（可选，但通常按位置高亮更好）
        -- table.sort(active_indices) 
    else -- 分支：可承载的词条数超过模板数目，需要重复填充
        -- 情况2：容量超过模板词条数
        -- 需要重复填充。此时面板显示的每一个词条都应该是激活的。
        -- 先激活所有模板词条
        for i = 1, total do
            local eid = skills[i]
            activated[#activated+1] = eid
            active_map[eid] = true
        end
        -- 再随机补充剩余容量
        for i = total + 1, capacity do
            local pick = jass.GetRandomInt(1, total)
            local eid = skills[pick]
            activated[#activated+1] = eid
            active_map[eid] = true
        end
        
        -- 这种情况下，面板显示的列表就是激活列表
        for i = 1, capacity do
            allSkills[i] = activated[i]
            active_indices[i] = i -- 全部激活
        end
    end -- 结束容量分支处理

    -- 接入“额外词条概率”：有概率在现有集合基础上再追加1个词条（采用模板内现有词条池，确保全员一致与可预测）
    local extra = tonumber(extra_rate) or 0.0 -- 读取额外词条概率（0.0~1.0）
    if extra > 0.0 and total > 0 then -- 防御：概率为正且模板池非空
        local rollBase = math.max(1, math.floor(extra * 1000 + 0.5)) -- 将概率转换为千分位阈值（保留精度并避免0阈值）
        local roll = jass.GetRandomInt(1, 1000) -- 使用原生同步随机在[1,1000]取值（确保所有玩家一致）
        if roll <= rollBase then -- 若命中概率阈值
            local pick = jass.GetRandomInt(1, total) -- 在模板词条池中随机选择一个词条（稳定集合，避免非确定性遍历）
            local eid_extra = skills[pick] -- 读取被选择的额外词条ID
            activated[#activated+1] = eid_extra -- 将该词条追加到“已激活列表”末尾（参与释放与消耗）
            active_map[eid_extra] = true -- 在“激活映射”中标记为激活（面板高亮）
            local newIndex = (#allSkills + 1) -- 计算该额外词条在“全部词条”列表中的位置索引（追加前的末尾+1）
            -- 统一面板显示：将额外词条也追加到“全部词条列表”末尾，使“词条：”段落能正确显示新增词条
            -- 注意：当capacity<=total时，allSkills原本等于模板列表，此处追加会使显示长度多1条，符合“额外获得一条”的设计语义
            -- 当capacity>total时，allSkills本已等于activated，此处同样保持一致
            -- 由于active_indices仅用于面板辅助，追加索引记录为当前末尾位置即可
            -- 兼容：若allSkills为空或未构造（理论上不会发生），则建立空表再追加
            -- 保守：此处不引入“通用词条库”以避免lua表遍历顺序导致的非确定性，后续若库完善可切换至稳定排序的通用池
            -- 将额外词条追加到allSkills
            -- 为避免未定义变量，确保allSkills存在
            -- 注意：allSkills在上方已初始化为{}并填充，此处安全追加
            --
            -- 追加显示列表
            --
            -- 由于当前函数作用域内可访问allSkills与active_indices，直接追加即可
            --
            -- 执行追加
            --
            -- 追加到显示列表
            --
            -- 执行追加
            allSkills[#allSkills+1] = eid_extra -- 在“全部词条”显示列表末尾追加该额外词条
            active_indices[#active_indices+1] = newIndex -- 记录该额外词条的显示索引（用于高亮标注）
        end -- 结束概率命中分支
    end -- 结束“额外词条概率”接入

    return activated, allSkills, active_map, active_indices -- 返回四元结构
end

local function format_desc(name, intro, perfection, amp, mana_cur, mana_max, affixes, power_values, quality_base, brush_add_pct, base_val, base_after_perf) -- 定义内部函数：生成说明文本（扩展显示完美度构成与基础伤害）
    local LBL = "|cffffcc00"
    local VAL = "|cff00ff00"
    local DESC = "|cffacacac"
    local lines = {}
    -- [符箓名字]
    lines[#lines+1] = LBL .. "[" .. name .. "]|r"
    -- 完美度：基础% + 符笔加成%
    lines[#lines+1] = LBL .. "完美度：|r" .. VAL .. string.format("%d%%", tonumber(quality_base) or tonumber(perfection) or 0) .. "|r" .. " + " .. LBL .. "符笔加成：|r" .. VAL .. string.format("%.1f%%", tonumber(brush_add_pct) or 0) .. "|r"
    -- 基础伤害：完美度影响后的n/原始n（不含朱砂增幅）
    if base_val and base_val > 0 then
        local n1 = math.max(1, tonumber(base_after_perf) or 0)
        local n0 = math.max(1, tonumber(base_val) or 0)
        lines[#lines+1] = LBL .. "基础伤害：|r" .. VAL .. tostring(n1) .. "|r/" .. VAL .. tostring(n0) .. "|r"
    end
    -- 灵力：xx/xx
    lines[#lines+1] = LBL .. "灵力：|r" .. VAL .. string.format("%d/%d", mana_cur, mana_max) .. "|r"
    -- 朱砂加成：x.x倍（显示为乘倍数，使用(1+增幅)作为最终倍率）
    lines[#lines+1] = LBL .. "朱砂加成：|r" .. VAL .. string.format("%.1f倍", 1.0 + (tonumber(amp) or 0)) .. "|r"
    -- 在“朱砂加成”下方增加“符纸词条：x”展示当前符箓承载的词条总数（包含未激活的灰色词条），便于快速获知承载规模
    lines[#lines+1] = LBL .. "符纸词条：|r" .. VAL .. tostring(#(affixes or {})) .. "|r"
    lines[#lines+1] = ""
    -- 描述
    if intro and intro ~= "" then
        lines[#lines+1] = DESC .. tostring(intro) .. "|r"
    end
    lines[#lines+1] = ""
    -- 词条列表
    lines[#lines+1] = LBL .. "词条：|r"
    if affixes and #affixes > 0 then
        local ELib = require 'talisman_system.magic_effect_lib' -- 引入效果库（读取名称与简介）
        for i = 1, #affixes do -- 以位置索引遍历“全部词条”（确保重复效果也拥有独立显示数值）
            local eid = affixes[i] -- 读取该位置的效果ID
            local def = ELib.get(eid) -- 读取效果定义（包含名称与简介）
            if def then -- 防御：效果定义必须存在
                local label = def.name or tostring(eid) -- 词条标签（显示名称或ID）
                local introText = def.intro or label -- 词条简介文本（用于替换数值）
                local pv = (power_values and power_values[i]) or 0 -- 读取“按位置”的独立伤害显示值（若缺失则为0）
                introText = introText:gsub("{value}", VAL .. tostring(math.floor(pv)) .. "|r" .. DESC) -- 将{value}替换为绿色高亮的整数并恢复描述色
                lines[#lines+1] = DESC .. "- " .. introText .. "|r" -- 追加该词条的显示行（统一灰色前缀）
            end -- 结束定义存在分支
        end -- 结束位置遍历
    else
        lines[#lines+1] = DESC .. "- 无|r"
    end
    
    lines[#lines+1] = ""
    lines[#lines+1] = "|cff888888(放入装备栏生效)|r"
    
    return table.concat(lines, "\n") -- 返回拼接后的说明文本
end

function M.CreateTalismanForPlayer(player, opts)
    local paperTier = tonumber(opts.paperTier) or 1 -- 解析符纸阶位（默认1）
    local inkTier = tonumber(opts.inkTier) or 1 -- 解析朱砂阶位（默认1）
    local templateId = opts.templateId
    local selfName = opts.selfName
    local selfDesc = opts.selfDesc
    local quality = tonumber(opts.quality) or 0
    local traceMode = (opts.traceMode == true) -- 解析是否为临摹模式产物（与未解锁“临摹版”共用60%衰减规则）
    print("[Factory] CreateTalisman called for player " .. jass.GetPlayerId(player))

    local hero = find_hero(player) -- 查找英雄单位；若无英雄则回退为任意存活单位
    if not hero then 
        print("[Factory] No carrier unit found!")
        return nil 
    end -- 若玩家无任何存活单位，则放弃创建（避免漂浮在原点）
    print("[Factory] Carrier unit found: " .. tostring(hero))


    local typeStr = string.format("Ifm%d", paperTier) -- 构造符箓类型四字符ID（按符纸阶位）
    local typeId = id2int(typeStr) -- 转换为整数ID（FourCC）
    local it = jass.CreateItem(typeId, jass.GetUnitX(hero), jass.GetUnitY(hero)) -- 在携带者位置创建物品实例

    if not it or it == 0 then
        print("[Factory] Failed to create item: " .. typeStr)
        return nil
    end

    if jass.UnitAddItemSwapped then
        jass.UnitAddItemSwapped(it, hero)
    else
        jass.UnitAddItem(hero, it)
    end

    local stats
    if opts.brushId then -- 若调用方提供了客户端选择的符笔类型ID
        local BD = require 'talisman_system.brush_data' -- 引入符笔数据模块（按类型ID读取定义）
        stats = BD.getByItemId(opts.brushId) -- 按类型ID读取符笔定义以获得完美度加成
    else
        stats = Brush.getPlayerBrushStats(player) -- 回退：读取玩家已装备符笔的属性
    end
    local brush_add_pct = (stats and (stats.perfect_rate or 0) or 0) * 100 -- 计算符笔提供的完美度加成百分比（可能为负）
    local perfection = math.max(0, math.min(100, math.floor(quality + brush_add_pct))) -- 计算最终完美度百分比（基础品质 + 符笔加成）
    local manaMax = paper_mana_max(paperTier) -- 依据符纸配置获取灵力上限
    local amp = cinnabar_amp(inkTier) -- 依据朱砂配置获取威力增幅系数（最终倍率=1+系数）

    local tmpl = templateId and Database.Get(templateId) or nil -- 读取模板定义（若无则为nil）
    local extraRate = (stats and stats.extra_rate) or 0 -- 读取符笔的“额外词条概率”（若无则为0）
    local affixes, allSkills, activeMap = build_affixes(tmpl, paperTier, extraRate) -- 生成“已激活词条/全部词条/激活映射”，并接入“额外词条概率”

    -- 兼容扩展：支持模板提供 base_values（表/字符串“100,10,101”）或旧的单一 base_value
    local base_values = {}
    if tmpl then
        if type(tmpl.base_values) == "table" then
            for i, v in ipairs(tmpl.base_values) do
                base_values[i] = tonumber(v) or 0
            end
        elseif type(tmpl.base_values) == "string" then
            for num in tostring(tmpl.base_values):gmatch("[%-]?%d+%.?%d*") do
                base_values[#base_values + 1] = tonumber(num) or 0
            end
        elseif type(tmpl.base_value) == "string" and tmpl.base_value:find(",") then
            for num in tostring(tmpl.base_value):gmatch("[%-]?%d+%.?%d*") do
                base_values[#base_values + 1] = tonumber(num) or 0
            end
        elseif tmpl.base_value ~= nil then
            base_values[1] = tonumber(tmpl.base_value) or 0
        end
    end
    if #base_values == 0 then base_values[1] = 0 end -- 防御：至少保证一个基数

    -- 计算每个词条位置的最终显示值（按base_values逐一映射，超出长度则复用第1个）
    local power_values = {} -- 构造“按位置”的独立伤害显示值列表（支持为每个效果配置不同基数）
    local seed = jass.GetHandleId(it) -- 以物品实例句柄ID作为稳定种子（确保各机一致且不会随时间变化）
    for i = 1, #(allSkills or {}) do -- 按位置逐个生成独立显示值
        local slot = i -- 当前位置索引（1基）
        local baseVal_i = base_values[i] or base_values[1] or 0 -- 该位置对应的基础值（默认回退到第一个）
        local baseAfterPerf_i = math.floor(baseVal_i * (perfection / 100.0)) -- 完美度影响后的基础值（不含朱砂）
        local finalPower_i = math.floor(baseAfterPerf_i * (1.0 + amp)) -- 乘以朱砂倍率后的最终威力基准
        local swing = (((seed % 7919) + slot * 101) % 41) - 20 -- 计算[-20,20]范围内的整数摆动值（稳定、可复现）
        local mul = 1.0 + (swing * 0.01) -- 转换为倍率（0.8~1.2）
        local val = math.max(1, math.floor(finalPower_i * mul)) -- 计算最终显示伤害值（保底>=1）
        power_values[i] = val -- 写入该位置的显示数值
    end

    -- 兼容旧字段：选择第1个效果的最终威力作为总览的power_value/base_value展示
    local baseVal = base_values[1] or 0
    -- 调整公式：{value} = base_value * 完美度 * (1 + 朱砂增幅系数)
    local baseAfterPerf = math.floor(baseVal * (perfection / 100.0))
    local finalPower = math.floor(baseAfterPerf * (1.0 + amp))

    -- 解锁判定：若识别成功但未解锁该符箓图鉴，或本次来自“临摹模式”，则按“临摹版”规则处理
    local copied_power_rate = 1.0
    local is_copied_version = traceMode -- 临摹模式默认视为“临摹版”成品；若后续检测到未解锁，也沿用同一规则
    do
        local tid = templateId or (tmpl and tmpl.id) -- 解析模板ID（识别成功时传入；否则为nil）
        if tid and tid ~= "" then -- 仅对识别成功的模板进行解锁判定
            local set = SaveRuntime.GetCompendiumSet(player) -- 读取玩家图鉴解锁集合（PublicArchive）
            local unlocked = set[tid] or false -- 判断是否已解锁该模板ID
            if not unlocked then is_copied_version = true end -- 未解锁时同样视为临摹版
        end
        if is_copied_version then -- 临摹模式或未解锁图鉴：统一按60%威力处理
            copied_power_rate = 0.6
            finalPower = math.max(1, math.floor(finalPower * copied_power_rate)) -- 总览威力乘以0.6并保底>=1
            for i = 1, #(power_values or {}) do -- 遍历每个词条位置的显示值
                power_values[i] = math.max(1, math.floor((power_values[i] or 0) * copied_power_rate)) -- 逐个削弱并保底>=1
            end
        end
    end

    local shownName = tmpl and (tmpl.name or "符箓") or (selfName or "符箓") -- 选择显示名称：优先模板名，否则使用自创名称或默认“符箓”
    if is_copied_version then -- 仅修改本次实例显示名，避免直接污染模板数据库中的原始名称
        shownName = tostring(shownName) .. "（临摹版）"
    end
    local shownIntro = tmpl and tmpl.intro or (selfDesc or "") -- 选择显示描述：优先模板Intro，否则使用自创描述或空

    local newName = shownName .. (perfection > 90 and "|cffff0000(极品)|r" or "") -- 若完美度>90则在名称后标记“极品”红字
    local newDesc = format_desc(shownName, shownIntro, perfection, amp, manaMax, manaMax, allSkills, power_values, quality, brush_add_pct, baseVal, baseAfterPerf) -- 构造说明文本（扩展显示完美度构成与基础伤害）

    -- 不修改原生名称与扩展描述：统一由说明面板读取运行时元数据进行显示

    ItemRuntime.Set(it, 'perfection', perfection) -- 写入兼容旧键：完美度（百分比）
    ItemRuntime.Set(it, 'quality_base', quality) -- 写入新键：基础品质（用于说明展示“完美度：基础% + 符笔加成%”）
    ItemRuntime.Set(it, 'brush_add_pct', brush_add_pct) -- 写入新键：符笔完美度加成百分比（数值，可能为负）
    ItemRuntime.Set(it, 'mana', manaMax) -- 写入兼容旧键：当前灵力（初始满值）
    ItemRuntime.Set(it, 'tier', paperTier) -- 写入兼容旧键：符箓阶位
    ItemRuntime.Set(it, 'affixes', affixes) -- 写入兼容旧键：已激活词条ID列表
    ItemRuntime.Set(it, 'power_value', finalPower) -- 写入兼容旧键：词条威力基准（保留）
    ItemRuntime.Set(it, 'base_value', baseVal) -- 写入新键：模板基础值（用于说明展示基础伤害）
    ItemRuntime.Set(it, 'base_value_after_perf', baseAfterPerf) -- 写入新键：完美度影响后的基础伤害（不含朱砂增幅）
    if #base_values > 1 then
        ItemRuntime.Set(it, 'base_values', base_values) -- 写入可选键：每个效果的独立基础值列表（兼容显示/调试）
    end
    ItemRuntime.Set(it, 'power_values', power_values) -- 写入新键：按位置的独立伤害显示值列表（用于说明显示）
    ItemRuntime.Set(it, 'amp', amp) -- 写入兼容旧键：记录创建时的朱砂威力加成系数（用于面板显示）
    ItemRuntime.Set(it, 'copy_power_rate', copied_power_rate)
    -- 冷却字段初始化：统一使用模板字段 cd_sec（单位：秒），运行时 cd_until 初始化为0（未冷却）
    local cdsec = (tmpl and tonumber(tmpl.cd_sec)) or 3 -- 读取模板中的冷却秒数（缺省为0表示无冷却）
    if has_active_affix(affixes) and cdsec < DEFAULT_ACTIVE_CD then
        cdsec = DEFAULT_ACTIVE_CD
    end
    print(string.format("【工厂】创建符箓：冷却秒数=%s", tostring(cdsec))) -- 中文调试：输出模板冷却值
    ItemRuntime.Set(it, 'cd_sec', cdsec) -- 运行时写入冷却秒数字段（键名统一为cd_sec）
    ItemRuntime.Set(it, 'cd_until', 0) -- 运行时写入冷却结束时间戳（0表示未进入冷却）
    local TT = ItemRuntime.GetTalismanTable(it) -- 读取符箓分类子表（若不存在则创建并初始化）
    TT.perfection = perfection -- 在分类子表中记录完美度（便于云端存储与序列化）
    TT.mana_cur = manaMax -- 在分类子表中记录当前灵力（初始满值）
    TT.mana_max = manaMax -- 在分类子表中记录灵力上限（与当前保持一致）
    TT.tier = paperTier -- 在分类子表中记录符箓阶位
    TT.affixes = affixes -- 在分类子表中记录“已激活词条ID列表”（用于技能释放与消耗）
    TT.affixes_all = allSkills -- 在分类子表中记录“模板全部词条列表”（用于面板展示灰色未激活）
    TT.affix_active_map = activeMap -- 在分类子表中记录“已激活映射”（用于面板高亮/灰色）
    TT.cd_sec = cdsec -- 在分类子表中记录冷却秒数（显示与逻辑均读取同一值）
    TT.cd_until = 0 -- 在分类子表中记录冷却结束时间戳（便于序列化）
    TT.power_value = finalPower -- 在分类子表中记录威力基准（供效果库计算）
    TT.power_values = power_values -- 在分类子表中记录“按位置”的独立伤害显示值列表（供说明刷新显示）
    TT.amp = amp -- 在分类子表中记录朱砂增幅系数（用于说明面板的“朱砂加成”显示）
    TT.intro = shownIntro -- 在分类子表中记录模板Intro（用于说明面板的“描述”显示）
    TT.name_base = shownName -- 在分类子表中记录基础名称（避免重复追加“完美度”导致名称累积）
    TT.copy_power_rate = copied_power_rate
    -- 分类子表内同步冷却字段（保持与运行时一致）
    TT.cd_sec = cdsec -- 分类子表记录冷却秒数（统一来源cd_sec）
    TT.cd_until = 0 -- 分类子表记录冷却结束时间戳

    M.RefreshUbertip(it) -- 创建完成后刷新实例说明（显示全部词条并区分激活/灰色）

    -- 触发结算系统的绘制记录
    do
        local okSettle, Settlement = pcall(require, 'game.settlement')
        if okSettle and Settlement and Settlement.OnDrawSuccess then
            Settlement.OnDrawSuccess(player, it)
        end
    end

    return it -- 返回创建的物品实例句柄
end

function M.RefreshUbertip(item) -- 定义接口：刷新实例的说明面板数据（不改原生扩展描述）
    if not item or item == 0 then return end -- 防御：实例句柄必须有效
    ItemRuntime.Init(item) -- 确保运行时子表与兼容旧键已初始化
    -- 说明面板数据由 UI 组件在悬停时读取 ItemRuntime.GetTooltip(item) 并展示，此处不进行原生描述修改
end -- 结束RefreshUbertip接口定义

return M
