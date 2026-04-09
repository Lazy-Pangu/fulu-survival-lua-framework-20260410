local jass = require 'jass.common' -- 引入JASS通用库（原生接口）
local japi = require 'jass.japi' -- 引入JAPI扩展库（用于物编读取与显示）
local PaperConfig = require 'talisman_system.paper_config' -- 引入符纸配置模块（灵力上限与承载）
local CinnabarConfig = require 'talisman_system.cinnabar_config' -- 引入朱砂配置模块（满值与增幅）

local M = {}

-- 弱引用表存储物品数据: handle -> table
local ItemData = setmetatable({}, { __mode = "k" })

-- 辅助：整数ID转字符串
local function id2str(id)
    local s = ""
    for i = 1, 4 do
        local char = id % 256
        s = string.char(char) .. s
        id = math.floor(id / 256)
    end
    return s
end

-- 获取数据
function M.Get(item, key)
    local h = jass.GetHandleId(item)
    return ItemData[h] and ItemData[h][key]
end

-- 设置数据
function M.Set(item, key, val)
    local h = jass.GetHandleId(item)
    if not ItemData[h] then ItemData[h] = {} end
    ItemData[h][key] = val
end

-- 统一：获取或创建该物品的运行时总表（便于挂载分类子表）
local function get_or_create_item_table(item) -- 定义内部函数：获取或创建物品运行时总表（按句柄ID索引）
    local h = jass.GetHandleId(item) -- 读取物品的句柄ID（作为Lua侧键）
    if not ItemData[h] then ItemData[h] = {} end -- 若该句柄尚无表，则创建一个空表
    return ItemData[h] -- 返回该句柄对应的运行时总表
end -- 结束内部函数get_or_create_item_table定义

-- 辅助：判定物品类别（朱砂/符箓/符笔），返回字符串或nil
local function get_category(item) -- 定义内部函数：判定物品类别（基于类型ID的四字符前缀）
    local id = jass.GetItemTypeId(item) -- 读取物品类型ID（整数）
    local s = "" -- 初始化四字符字符串为空
    for i = 1, 4 do -- 循环4次逐字节构造四字符字符串
        local c = id % 256 -- 取最低8位作为当前字符编码
        s = string.char(c) .. s -- 将该字符拼接到字符串前部（高位在前）
        id = math.floor(id / 256) -- 整数右移8位（除以256）
    end -- 结束四字节循环
    if s:match('^Izs%d') then return 'CINNABAR' end -- 若匹配朱砂前缀Izs，返回类别CINNABAR
    if s:match('^Ifm%d') then return 'TALISMAN' end -- 若匹配符箓前缀Ifm，返回类别TALISMAN
    if s:match('^Ifb%d') then return 'BRUSH' end -- 若匹配符笔前缀Ifb，返回类别BRUSH
    return nil -- 未识别则返回nil
end -- 结束内部函数get_category定义

-- 分类子表：朱砂（cinnabar）
function M.GetCinnabarTable(item) -- 定义接口：获取朱砂分类子表（若不存在则初始化默认字段）
    local tbl = get_or_create_item_table(item) -- 获取或创建运行时总表
    if not tbl.cinnabar then -- 若朱砂子表尚未创建
        local typeId = jass.GetItemTypeId(item) -- 读取类型ID（用于计算阶位与满值）
        local sId = (function(id) -- 内联函数：整数ID转四字符字符串
            local s = "" -- 初始化字符串
            for i = 1, 4 do -- 循环4次处理四字节
                local char = id % 256 -- 取最低8位
                s = string.char(char) .. s -- 拼接到前部
                id = math.floor(id / 256) -- 右移8位
            end -- 结束循环
            return s -- 返回四字符字符串
        end)(typeId) -- 立即调用内联函数并传入类型ID
        local tier = tonumber(sId:match('^Izs(%d)')) or 1 -- 基于ID前缀提取朱砂阶位，默认1阶
        local grams_max = CinnabarConfig.getMaxGrams(tier) -- 依据配置计算朱砂满值克数
        local amplify = tonumber(string.format('%.1f', CinnabarConfig.getPowerMul(tier))) -- 依据配置计算朱砂增幅系数（用于显示与数值计算）
        tbl.cinnabar = { -- 创建朱砂分类子表并挂载到总表
            type_id = typeId, -- 记录类型ID（便于序列化与云端存储）
            tier = tier, -- 记录朱砂阶位（1~6）
            grams_max = grams_max, -- 记录满值克数（上限）
            grams_total = grams_max, -- 记录总克数（别名，便于持久化统一字段名）
            grams_left = grams_max, -- 记录当前剩余克数（初始满值）
            amplify = amplify -- 记录朱砂增幅系数（显示为“朱砂加成：1+系数倍”）
        } -- 结束子表初始化
    end -- 结束创建分支
    return tbl.cinnabar -- 返回朱砂分类子表引用
end -- 结束接口GetCinnabarTable定义

-- 分类子表：符箓（talisman）
function M.GetTalismanTable(item) -- 定义接口：获取符箓分类子表（若不存在则初始化默认字段）
    local tbl = get_or_create_item_table(item) -- 获取或创建运行时总表
    if not tbl.talisman then -- 若符箓子表尚未创建
        local typeId = jass.GetItemTypeId(item) -- 读取类型ID（用于计算阶位）
        local sId = (function(id) -- 内联：整数ID转四字符字符串
            local s = "" -- 初始化字符串
            for i = 1, 4 do -- 循环4次
                local char = id % 256 -- 取低8位
                s = string.char(char) .. s -- 拼接字符
                id = math.floor(id / 256) -- 右移8位
            end -- 结束循环
            return s -- 返回字符串
        end)(typeId) -- 调用并传入类型ID
        local tier = tonumber(sId:match('^Ifm(%d)')) or 1 -- 基于ID前缀提取符箓阶位，默认1阶
        local mana_max = PaperConfig.get(tier).maxMana -- 依据配置计算灵力上限（随阶提升）
        tbl.talisman = { -- 创建符箓分类子表
            type_id = typeId, -- 记录类型ID（便于序列化）
            tier = tier, -- 记录符箓阶位（1~6）
            perfection = 0, -- 初始完美度（百分比）
            mana_cur = mana_max, -- 当前灵气（初始满值）
            mana_max = mana_max, -- 灵气上限（显示与约束）
            affixes = {}, -- 已激活词条ID列表（由工厂填充）
            affixes_all = {}, -- 全部词条ID列表（由工厂填充，用于灰色显示未激活）
            affix_active_map = {}, -- 词条激活状态映射（eid->true）
            power_value = 0 -- 词条威力基准值（由工厂/生成逻辑填充）
        } -- 结束子表初始化
    end -- 结束创建分支
    return tbl.talisman -- 返回符箓分类子表引用
end -- 结束接口GetTalismanTable定义

-- 分类子表：符笔（brush）
function M.GetBrushTable(item) -- 定义接口：获取符笔分类子表（若不存在则初始化默认字段）
    local tbl = get_or_create_item_table(item) -- 获取或创建运行时总表
    if not tbl.brush then -- 若符笔子表尚未创建
        local typeId = jass.GetItemTypeId(item) -- 读取类型ID
        local sId = (function(id) -- 内联：整数ID转四字符字符串
            local s = "" -- 初始化字符串
            for i = 1, 4 do -- 循环4次
                local char = id % 256 -- 取低8位
                s = string.char(char) .. s -- 拼接字符
                id = math.floor(id / 256) -- 右移8位
            end -- 结束循环
            return s -- 返回字符串
        end)(typeId) -- 调用并传入类型ID
        local tier = tonumber(sId:match('^Ifb(%d)')) or 0 -- 基于ID前缀提取符笔阶位，默认0（无）
        local BrushData = require 'talisman_system.brush_data' -- 引入符笔与材料定义模块（读取静态属性）
        local def = BrushData.getByItemId(typeId) -- 根据类型ID获取符笔定义（若存在）
        tbl.brush = { -- 创建符笔分类子表
            type_id = typeId, -- 记录类型ID（便于序列化）
            tier = tier, -- 记录符笔阶位（1~6）
            save_rate = def and def.save_rate or 0.0, -- 朱砂节约率（0.0~1.0）
            extra_rate = def and def.extra_rate or 0.0, -- 额外词条概率（0.0~1.0）
            perfect_rate = def and def.perfect_rate or 0.0, -- 完美度加成率（0.0~1.0）
            stats = def and def.stats or 0, -- 三维加成（整数）
            name = def and def.name or '无', -- 符笔名称（用于显示）
            icon = def and def.icon or '', -- 图标路径（用于显示）
            durability = 100, -- 耐久度（占位，后续成长/损耗可接入）
            exp = 0 -- 经验值（占位，后续成长系统可接入）
        } -- 结束子表初始化
    end -- 结束创建分支
    return tbl.brush -- 返回符笔分类子表引用
end -- 结束接口GetBrushTable定义

-- 初始化物品数据（如果需要）
function M.Init(item)
    local typeId = jass.GetItemTypeId(item)
    local sId = id2str(typeId)
    
    -- 朱砂：初始化阶位、最大克数与余量
    if sId:match("^Izs(%d)") then
        local ct = M.GetCinnabarTable(item) -- 通过分类接口确保朱砂子表存在（并完成默认初始化）
        if M.Get(item, "cinnabar_tier") == nil then M.Set(item, "cinnabar_tier", ct.tier) end -- 兼容旧键：写入cinnabar_tier
        if M.Get(item, "grams_max") == nil then M.Set(item, "grams_max", ct.grams_max) end -- 兼容旧键：写入grams_max
        if M.Get(item, "grams_left") == nil then M.Set(item, "grams_left", ct.grams_left) end -- 兼容旧键：写入grams_left
        if M.Get(item, "grams_total") == nil then M.Set(item, "grams_total", ct.grams_total or ct.grams_max) end -- 兼容新键：写入grams_total（若不存在则等于grams_max）
        if M.Get(item, "amplify") == nil then M.Set(item, "amplify", ct.amplify) end -- 兼容旧键：写入amplify
    end
    
    -- 符箓：默认0
    if sId:match("^Ifm(%d)") then
        local tt = M.GetTalismanTable(item) -- 通过分类接口确保符箓子表存在（并完成默认初始化）
        if M.Get(item, "perfection") == nil then M.Set(item, "perfection", tt.perfection) end -- 兼容旧键：写入perfection
        if M.Get(item, "mana") == nil then M.Set(item, "mana", tt.mana_cur) end -- 兼容旧键：写入mana（当前灵气）
    end
    
    -- 符笔：确保分类子表存在（方便后续云端存储/成长接入）
    if sId:match('^Ifb(%d)') then -- 若为符笔
        M.GetBrushTable(item) -- 调用接口以创建并填充符笔子表（不做额外赋值）
    end
end

-- 获取动态Tooltip
-- 返回: name, desc (如果不需要修改则返回 nil)
function M.GetTooltip(item)
    local typeId = jass.GetItemTypeId(item)
    local sId = id2str(typeId)
    
    -- 1. 朱砂 (Izs1-6)
    if sId:match("^Izs%d") then -- 判定该物品是否为朱砂
        local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一生成说明文本）
        local n, d = CM.get_tooltip(item) -- 读取名称与说明（仅用于UI显示）
        return n, d -- 返回名称与说明
    end
    
    -- 2. 符箓 (Ifm1-6)
    if sId:match("^Ifm%d") then -- 判定该物品是否为符箓（ID前缀Ifm）
        local LBL = "|cffffcc00" -- 标签颜色（金黄，用于字段名）
        local VAL = "|cff00ff00" -- 数值颜色（绿色，高亮显示）
        local DESC = "|cffacacac" -- 描述颜色（灰色，用于正文）

        local tt = M.GetTalismanTable(item) -- 读取符箓分类子表（含完美度、灵力、词条与威力基准）
        local perfection = (tt and tt.perfection) or (M.Get(item, "perfection") or 0) -- 完美度百分比（0~100）
        local mana_cur = (tt and tt.mana_cur) or (M.Get(item, "mana") or 0) -- 当前灵力值（运行时动态扣除）
        local mana_max = (tt and tt.mana_max) or ((tt and tt.mana_cur) or (M.Get(item, "mana") or 0)) -- 灵力上限（若缺失则退回当前值）
        local affixes_all = (tt and tt.affixes_all) or (M.Get(item, "affixes_all") or {}) -- 全部词条ID列表（由工厂生成）
        local active_map = (tt and tt.affix_active_map) or (M.Get(item, "affix_active_map") or {}) -- 词条激活状态映射（由工厂生成）
        local power_value = (tt and tt.power_value) or (M.Get(item, "power_value") or 0) -- 威力基准（模板基数*完美度*朱砂倍率）
        local amp = (tt and tt.amp) or (M.Get(item, 'amp') or 1.0) -- 朱砂增幅系数（用于显示“朱砂加成：x.x倍”，实际显示为1+系数）
        local copy_power_rate = (tt and tt.copy_power_rate) or (M.Get(item, 'copy_power_rate') or 1.0)
        local base_intro = (tt and tt.intro) or "" -- 模板Intro描述（工厂写入）
        local tier = (tt and tt.tier) or 1 -- 读取符纸阶位（工厂在创建时写入到符箓子表）
        local cnTier = ({[1]="一",[2]="二",[3]="三",[4]="四",[5]="五",[6]="六"})[tier] or tostring(tier) -- 将阶位转换为中文数字，用于前缀显示
        local tierColor = ({[1]="|cffffffff",[2]="|cff00ff00",[3]="|cff33ccff",[4]="|cff9933ff",[5]="|cffffcc00",[6]="|cffff0000"})[tier] or "|cffffffff" -- 根据阶位选择颜色（白/绿/蓝/紫/金/红）
        
        -- 读取当前名称并去除历史追加的“完美度：X%”（防止重复叠加）
        local ok1, res1 = pcall(jass.GetItemName, item) -- 安全读取物品名称（实例级）
        local name = ok1 and res1 or "" -- 若读取失败则使用空字符串
        name = tostring(name)
        local base_name = (tt and tt.name_base) or name:gsub("%s*完美度：%d+%%", "") -- 基础名：优先使用工厂写入的name_base，否则剔除尾随“完美度”片段
        local newName = tierColor .. cnTier .. "阶·" .. "|r" .. base_name .. " 完美度：" .. tostring(perfection) .. "%" -- 动态名称：阶位前缀（彩色）+ 基础名 + 当前完美度百分比

        -- 构造描述面板文本（严格遵循统一格式）
        local lines = {} -- 初始化行数组用于拼接说明文本
        lines[#lines+1] = tierColor .. "[" .. cnTier .. "阶·" .. base_name .. "]|r" -- 第一行：符箓名字（带阶位彩色前缀）
        local qbase = (tt and tt.quality_base) or (M.Get(item, 'quality_base') or nil) -- 读取基础品质（工厂写入，可能为空）
        local badd = (tt and tt.brush_add_pct) or (M.Get(item, 'brush_add_pct') or 0) -- 读取符笔完美度加成百分比（数值，可能为负）
        local bval = (tt and tt.base_value) or (M.Get(item, 'base_value') or 0) -- 读取模板基础值（用于显示基础伤害）
        local bperf = (tt and tt.base_value_after_perf) or (M.Get(item, 'base_value_after_perf') or 0) -- 读取完美度影响后的基础伤害（不含朱砂增幅）
        lines[#lines+1] = LBL .. "完美度：|r" .. VAL .. tostring(qbase or perfection) .. "%|r" .. " + " .. LBL .. "符笔加成：|r" .. VAL .. string.format("%.1f%%", tonumber(badd) or 0) .. "|r" -- 第二行：完美度构成（基础% + 符笔加成%）
        if bval and bval > 0 then -- 若存在基础值则追加“基础伤害”行
            local n1 = math.max(1, tonumber(bperf) or 0)
            local n0 = math.max(1, tonumber(bval) or 0)
            lines[#lines+1] = LBL .. "基础伤害：|r" .. VAL .. tostring(n1) .. "|r/" .. VAL .. tostring(n0) .. "|r" -- 第三行：基础伤害（完美度后/原始）
        end
        lines[#lines+1] = LBL .. "灵力：|r" .. VAL .. string.format("%d/%d", mana_cur, mana_max) .. "|r" -- 下一行：灵力当前值/上限
        -- 统一显示语义：朱砂加成显示为乘倍数，使用(1+增幅)作为最终倍率
        lines[#lines+1] = LBL .. "朱砂加成：|r" .. VAL .. string.format("%.1f倍", 1.0 + (tonumber(amp) or 0)) .. "|r" -- 下一行：朱砂加成倍率
        lines[#lines+1] = LBL .. "符纸词条：|r" .. VAL .. tostring(#(affixes_all or {})) .. "|r" -- 新增一行：当前符箓承载的词条总数（包含未激活灰色词条）
        lines[#lines+1] = "" -- 空行分隔
        if base_intro ~= "" then lines[#lines+1] = DESC .. tostring(base_intro) .. "|r" end -- 追加模板Intro描述（若存在）
        lines[#lines+1] = "" -- 空行分隔
        lines[#lines+1] = LBL .. "词条：|r" -- 词条标题
        if affixes_all and #affixes_all > 0 then -- 若存在词条ID列表（全部词条，用于显示激活/未激活）
            local ELib = require 'talisman_system.magic_effect_lib' -- 引入魔法效果库（读取词条定义）
            local pvals = (tt and tt.power_values) or (M.Get(item, 'power_values') or {}) -- 读取“按位置”的独立伤害显示值列表（若缺失则为空）
            for i = 1, #affixes_all do -- 以位置索引遍历全部词条（保证重复效果显示不同数值）
                local eid = affixes_all[i] -- 读取该位置的效果ID
                local def = ELib.get(eid) -- 读取效果定义（含name与intro）
                if def then -- 防御性检查：定义存在
                    local introText = def.intro or (def.name or tostring(eid)) -- 取词条描述，退回名称或ID字符串
                    local text_color = active_map and active_map[eid] and VAL or DESC -- 选择颜色：激活绿色，未激活灰色
                    local pv = tonumber(pvals[i] or power_value or 0) -- 读取该位置的显示伤害值（若缺失则退回威力基准）
                    introText = introText:gsub("{value}", text_color .. tostring(math.floor(pv)) .. "|r" .. DESC) -- 将{value}替换为按位置的独立数值，并恢复描述色
                    lines[#lines+1] = DESC .. "- " .. introText .. "|r" -- 追加一行词条说明（前缀短横）
                end
            end
        else
            lines[#lines+1] = DESC .. "- 无|r" -- 无词条占位行
        end
        if tonumber(copy_power_rate) and tonumber(copy_power_rate) < 1.0 then
            lines[#lines+1] = ""
            lines[#lines+1] = "|cffffff00临摹版威力仅为" .. tostring(math.floor(copy_power_rate * 100)) .. "%|r"
        end
        local newDesc = table.concat(lines, "\n") -- 拼接所有行生成最终说明文本

        return newName, newDesc -- 返回动态名称与说明文本（供UI显示与实例更新）
    end
    
    return nil, nil
end

return M
