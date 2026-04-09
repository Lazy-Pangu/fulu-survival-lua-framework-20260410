local CJ = require "jass.common" -- 引入Jass通用接口库，提供单位、触发器、计时器等原生函数
local japi -- 声明japi变量，承载扩展Jass接口（如DzAPI/XAPI），根据环境可选加载
pcall(function() japi = require "jass.japi" end) -- 安全加载japi库（可能在非Dz环境不可用，使用pcall避免错误）
print("[ATTR] japi加载状态:", japi and "OK" or "nil") -- 打印扩展库加载状态，便于确认高级接口是否可用

local function fourcc(s) -- 定义工具函数：将4字符字符串转换为FourCC整数编码
    return string.byte(s,1) * 256^3 + string.byte(s,2) * 256^2 + string.byte(s,3) * 256 + string.byte(s,4) -- 逐字符读取ASCII并按位权相加得到唯一整数ID
end -- 结束fourcc函数定义

local M = {} -- 模块主表：用于对外暴露属性系统接口（初始化、设置/读取属性等）

local rec = {} -- 单位记录表：为每个单位维护由本系统管理的属性值（避免与其他系统冲突，便于计算增量）

local function uid(u) -- 获取单位的唯一句柄ID，用作本模块的键
    return CJ.GetHandleId(u) -- 直接返回原生接口的句柄ID（整数）
end -- 结束uid函数定义

local function get_rec(u) -- 获取（或创建）某单位的属性记录
    local id = uid(u) -- 读取单位句柄ID
    local r = rec[id] -- 尝试从记录表中取出该单位的记录
    if not r then -- 若不存在记录
        r = {} -- 创建一个新的空记录表
        rec[id] = r -- 保存到全局记录表
    end -- 结束不存在记录分支
    r.unit = u -- 更新单位引用，供GC使用
    return r -- 返回单位的记录表
end -- 结束get_rec函数定义

local function ensure_sources(u) -- 定义工具函数：确保“按来源叠加表”存在（为各属性提供来源级叠加能力）
    local r = get_rec(u) -- 获取单位记录表
    r.sources = r.sources or {} -- 若不存在sources表则创建一个空表
    r.sources.attack = r.sources.attack or {} -- 创建攻击加成来源表（key为来源名，value为数值）
    r.sources.armor  = r.sources.armor  or {} -- 创建护甲加成来源表（key为来源名，value为数值）
    r.sources.str    = r.sources.str    or {} -- 创建力量加成来源表（key为来源名，value为数值）
    r.sources.agi    = r.sources.agi    or {} -- 创建敏捷加成来源表（key为来源名，value为数值）
    r.sources.int    = r.sources.int    or {} -- 创建智力加成来源表（key为来源名，value为数值）
    r.sources.crit   = r.sources.crit   or {} -- 创建暴击率来源表（key为来源名，value为百分比）
    r.sources.as     = r.sources.as     or {} -- 创建攻速来源表（key为来源名，value为百分比）
    r.sources.ls     = r.sources.ls     or {} -- 创建吸血比例来源表（key为来源名，value为百分比整数）
    r.sources.ms     = r.sources.ms     or {} -- 创建移速“点数增量”来源表（key为来源名，value为点数）
    r.sources.life   = r.sources.life   or {} -- 创建“最大生命值点数增量”来源表（key为来源名，value为点数）
    r.sources.mana   = r.sources.mana   or {} -- 创建“最大魔法值点数增量”来源表（key为来源名，value为点数）
    r.sources.mr     = r.sources.mr     or {} -- 创建“每秒回蓝（魔法恢复）来源表”（key为来源名，value为每秒恢复点数）
    r.sources.hr     = r.sources.hr     or {} -- 创建“每秒回血（生命恢复）来源表”（key为来源名，value为每秒恢复点数）
    r.sources.drp    = r.sources.drp    or {} -- 创建“伤害减免百分比来源表”（key为来源名，value为百分比整数0~100）
    r.sources.drf    = r.sources.drf    or {} -- 创建“固定减伤来源表”（key为来源名，value为固定扣减点数）
    r.sources.thorns = r.sources.thorns or {} -- 创建“受击反伤百分比来源表”（key为来源名，value为百分比整数0~100）
    r.sources.hitmp  = r.sources.hitmp  or {} -- 创建“命中回蓝来源表”（key为来源名，value为每次命中回蓝点数）
    r.sources.killmp = r.sources.killmp or {} -- 创建“击杀回蓝来源表”（key为来源名，value为每次击杀回蓝点数）
    r.sources.range  = r.sources.range  or {} -- 创建“攻击距离点数增量来源表”（key为来源名，value为攻击距离点数增量）
    r.sources.dodge  = r.sources.dodge  or {} -- 创建“闪避几率来源表”（key为来源名，value为百分比整数）
    r.sources.cdm    = r.sources.cdm    or {} -- 创建“暴击伤害额外加成（百分比）来源表”（key为来源名，value为百分比整数；表示在基础倍数上额外增加的百分比）
    return r -- 返回单位记录表（含sources）
end -- 结束ensure_sources函数定义

local function sum_sources(src_tbl) -- 定义工具函数：对某属性的“来源表”进行求和（忽略非法值）
    local s = 0 -- 初始化求和结果为0
    if not src_tbl then return s end -- 空表直接返回0
    local keys = {} -- 初始化用于排序的键列表（确保跨端一致性）
    for k in pairs(src_tbl) do table.insert(keys, k) end -- 收集所有来源键
    table.sort(keys) -- 排序键（确保叠加顺序固定）
    for _, k in ipairs(keys) do -- 按顺序遍历来源键
        local v = src_tbl[k] -- 取出该来源的数值
        local n = tonumber(v) or 0 -- 将值解析为数字（非法值按0处理）
        s = s + n -- 将数值累加到总和
    end -- 结束遍历
    return s -- 返回求和结果
end -- 结束sum_sources函数定义

-- 预构建各属性对应的技能ID列表（按幂次排列），以及其能力类型（三级/一级）
-- 约定：三级能力（levels=3）使用等级3表示“正加成”，等级2表示“负加成”，等级1或未添加表示0；一级能力使用“位集合”表示数值，最后一个位为“符号位”（负数标记）

local SERIES_THREE = { -- 三等级系列：最大生命、最大魔法（暴击/吸血/攻速改为一级位集合）
    life  = { prefix = 'YDl', count = 16 }, -- 最大生命（AIlz）：YDl0~YDlf，共16位，支持±(2^16-1)的组合调整（以差值应用）
    mana  = { prefix = 'YDm', count = 16 }, -- 最大魔法（AImz）：YDm0~YDmf，结构同上
} -- 结束SERIES_THREE定义

local SERIES_ONE = { -- 一级系列：攻击力加成、护甲加成、三维加成、暴击/吸血/攻速（使用二进制位集合表示，最高位为负号位）
    attack = { prefix = 'YDb', count = 24 }, -- 攻击（AItx）：YDb0~YDbn（n表示第24位），最后一位为负数位
    armor  = { prefix = 'YDc', count = 13 }, -- 护甲（AId0）：YDc0~YDcc（c表示第13位），最后一位为-4096
    str    = { prefix = 'YSt', count = 16 }, -- 力量（AIs1）：YSt0~YStf，最后一位为负号位（-2^15）
    agi    = { prefix = 'YAg', count = 16 }, -- 敏捷（AIa1）：YAg0~YAgg，最后一位为负号位（-2^15）
    int    = { prefix = 'YIn', count = 16 }, -- 智力（AIi1）：YIn0~YInf，最后一位为负号位（-2^15）
    crit   = { prefix = 'YCr', count = 16 }, -- 暴击几率（AIcs）：YCr0~YCrf，最后一位为负号位（-2^15）
    ls     = { prefix = 'YVx', count = 16 }, -- 吸血比例（AIva）：YVx0~YVxf，最后一位为负号位（-2^15）
    as     = { prefix = 'YSx', count = 16 }, -- 攻击速度（AIsx）：YSx0~YSxf，最后一位为负号位（-2^15）
} -- 结束SERIES_ONE定义

local function build_ids(prefix, count) -- 根据前缀与数量构建技能ID数组（按位序排列）
    local t = {} -- 初始化空数组
    for i = 0, count - 1 do -- 从0位到count-1位依次构建
        local ch -- 当前位的字符（0-9,a-f,后续按字母继续）
        if i <= 9 then ch = string.char(string.byte('0') + i) -- 0..9位使用数字字符
        else ch = string.char(string.byte('a') + (i - 10)) end -- 10..位使用字母字符（a,b,c,...）
        t[i + 1] = fourcc(prefix .. ch) -- 将拼接好的四字符编码转换为FourCC整数并存入数组
    end -- 结束循环
    return t -- 返回构建好的ID数组
end -- 结束build_ids函数定义

local IDS_THREE = {} -- 三级系列的ID列表缓存（按属性键存储）
local keys_three = {} -- 辅助：记录三级系列键并排序
for k in pairs(SERIES_THREE) do table.insert(keys_three, k) end -- 收集键
table.sort(keys_three) -- 排序键，确保跨端一致
for _, k in ipairs(keys_three) do -- 遍历每个三级系列定义（排序）
    local v = SERIES_THREE[k] -- 读取系列定义
    IDS_THREE[k] = build_ids(v.prefix, v.count) -- 为该系列构建ID数组并保存
end -- 结束生成三级系列ID列表

local IDS_ONE = {} -- 一级系列的ID列表缓存（按属性键存储）
local keys_one = {} -- 辅助：记录一级系列键并排序
for k in pairs(SERIES_ONE) do table.insert(keys_one, k) end -- 收集键
table.sort(keys_one) -- 排序键，确保跨端一致
for _, k in ipairs(keys_one) do -- 遍历每个一级系列定义（排序）
    local v = SERIES_ONE[k] -- 读取系列定义
    IDS_ONE[k] = build_ids(v.prefix, v.count) -- 为该系列构建ID数组并保存
end -- 结束生成一级系列ID列表

local function build_powers(count) -- 构建幂次数组：{1,2,4,...,2^(count-1)}
    local t = {} -- 初始化空数组
    local p = 1 -- 初始幂次为1（2^0）
    for i = 1, count do -- 循环count次，生成对应位的幂值
        t[i] = p -- 写入当前幂值
        p = p * 2 -- 将幂值翻倍（下一位幂次）
    end -- 结束循环
    return t -- 返回幂次数组
end -- 结束build_powers函数定义

local POWERS_16 = build_powers(16) -- 幂次数组缓存：16位（最大生命/最大魔法/三围/暴击/吸血/攻速等）
local POWERS_24 = build_powers(24) -- 幂次数组缓存：24位（攻击力位集合）
local POWERS_13 = build_powers(13) -- 幂次数组缓存：13位（护甲位集合）

local function apply_three_delta(u, ids, powers, delta, tag) -- 三级能力通用应用：按“差值”一次性组合生效
    if delta == 0 then return end -- 若差值为0则无需任何操作
    local lvl = delta > 0 and 3 or 2 -- 根据差值正负选择技能等级：3=增加，2=减少
    local v = math.abs(delta) -- 取差值的绝对值，用于位拆分
    for i = #powers, 1, -1 do -- 从最大幂次位开始贪心选择（减少技能次数）
        local p = powers[i] -- 读取当前位对应的幂值
        if v >= p then -- 若剩余值大于等于该幂值，则使用该位技能
            local abil = ids[i] -- 获取该位对应的技能ID
            CJ.UnitAddAbility(u, abil) -- 为单位添加该技能（临时）
            CJ.SetUnitAbilityLevel(u, abil, lvl) -- 设置技能等级以决定“加/减”效果
            CJ.UnitRemoveAbility(u, abil) -- 立即移除技能（效果已生效，避免技能残留）
            v = v - p -- 扣减已应用的幂值（继续拆分剩余部分）
        end -- 结束当前位判断
        if v <= 0 then break end -- 若已完成拆分（剩余为0），提前结束循环
    end -- 结束幂次位遍历
end -- 结束apply_three_delta函数定义

local function apply_one_set(u, ids, powers, value, tag) -- 一级能力通用应用：按“目标值”重建位集合（包含负号位）
    local n = #powers -- 读取位数n（幂次数组长度）
    local max = powers[n] - 1 -- 可表示的最大正数（不含负号位）：2^(n-1) - 1
    if value > max then value = max end -- 上限裁剪：避免越界
    if value < -powers[n] then value = -powers[n] end -- 下限裁剪：避免越界（最小为 -2^(n-1)）
    for i = 1, n do -- 遍历所有位对应的技能ID
        CJ.UnitRemoveAbility(u, ids[i]) -- 移除单位上的该位技能（若不存在则无效果）
    end -- 结束清空旧位集合
    if value == 0 then return end -- 目标为0则无需添加任何位
    if value < 0 then -- 负数处理：使用“符号位+补码”表示
        CJ.UnitAddAbility(u, ids[n]) -- 添加最后一位（负号位，值为 -2^(n-1)）
        CJ.SetUnitAbilityLevel(u, ids[n], 1) -- 一级能力仅1级，设置为1以生效
        value = max + value + 1 -- 转换为正数的补码表示：2^(n-1)-1 + value + 1
    end -- 结束负数分支
    local v = value -- 剩余未表示的正数值
    for i = n - 1, 1, -1 do -- 从最高正位开始到最低位依次判断
        local p = powers[i] -- 当前位的幂值
        if v >= p then -- 若剩余值够用该位
            local abil = ids[i] -- 获取该位技能ID
            CJ.UnitAddAbility(u, abil) -- 添加该位技能
            CJ.SetUnitAbilityLevel(u, abil, 1) -- 一级能力固定等级1
            v = v - p -- 扣减已表示的幂值
        end -- 结束当前位判断
        if v <= 0 then break end -- 已表示完全则提前结束
    end -- 结束位集合重建遍历
end -- 结束apply_one_set函数定义

local function sum_powers(powers) -- 计算所有幂值之和（用于三级持久组合的最大可表示范围）
    local s = 0 -- 初始化累加和为0
    for i = 1, #powers do -- 遍历幂次数组
        s = s + powers[i] -- 累加每一位的幂值
    end -- 结束遍历
    return s -- 返回总和（如16位时为65535）
end -- 结束sum_powers函数定义

local function rebuild_three_persistent(u, ids, powers, target, key, tag) -- 三级能力“持久型”重建：不移除技能，改为永久保留位组合
    if not u then return end -- 入参校验：单位为空直接返回
    local r = get_rec(u) -- 获取单位记录表
    local max_abs = sum_powers(powers) -- 计算最大绝对表示范围（如65535）
    if target > max_abs then target = max_abs end -- 上限裁剪，避免越界
    if target < -max_abs then target = -max_abs end -- 下限裁剪，避免越界
    for i = 1, #powers do -- 遍历所有位对应的技能
        CJ.UnitRemoveAbility(u, ids[i]) -- 移除技能（无则忽略），确保后续重建从空状态开始
    end -- 结束清空旧组合
    if target == 0 then -- 目标为0时无需重建（保持无任何加成）
        r[key] = 0 -- 记录当前持久加成为0
        return -- 直接返回
    end -- 结束目标为0分支
    local lvl -- 需要设置的技能等级（2表示+v，3表示-v；与物编中的三级定义一致）
    local v -- 剩余待表示的绝对值
    if target > 0 then -- 正值：使用等级2组合正向加成
        lvl = 2 -- 等级2对应+v
        v = target -- 取绝对值
    else -- 负值：使用等级3组合负向加成
        lvl = 3 -- 等级3对应-v
        v = -target -- 取绝对值
    end -- 结束正负分支
    for i = #powers, 1, -1 do -- 从最大幂位开始贪心组合，减少技能数量
        local p = powers[i] -- 当前位的幂值
        if v >= p then -- 若剩余值足以使用该位
            local abil = ids[i] -- 获取该位技能ID
            CJ.UnitAddAbility(u, abil) -- 添加该位技能
            CJ.UnitMakeAbilityPermanent(u, true, abil) -- 设为永久能力，避免被系统回收或重置
            CJ.SetUnitAbilityLevel(u, abil, lvl) -- 设置能力等级（决定是加还是减）
            v = v - p -- 扣除已表示的幂值
        end -- 结束当前位判断
        if v <= 0 then break end -- 已完全表示目标值则提前结束
    end -- 结束位组合重建
    r[key] = target -- 记录当前持久加成的目标值，便于后续“增量/绝对设定”计算
end -- 结束rebuild_three_persistent函数定义

function M.set_max_life(u, target) -- 公开接口：最大生命值（绝对设置）
    if not u or not target then return end -- 入参校验：单位或目标值缺失时直接返回
    local cur = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_LIFE) -- 读取当前最大生命值
    local delta = math.floor((target or 0) - (cur or 0)) -- 计算差值（向下取整，确保整数位拆分）
    apply_three_delta(u, IDS_THREE.life, POWERS_16, delta, "MAX_LIFE") -- 按差值应用三级能力组合
end -- 结束set_max_life接口

function M.set_max_life_by_source(u, source, delta) -- 公开接口（按来源叠加）：最大生命值点数增量（绝对设置）
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键为字符串
    local old_sum = sum_sources(r.sources.life) -- 计算当前“最大生命增量”的旧总和（用于恢复基线）
    r.sources.life[key] = math.floor(delta or 0) -- 写入该来源的最大生命点数增量（向下取整为整数）
    local new_sum = sum_sources(r.sources.life) -- 计算写入后的“最大生命增量”新总和
    local cur_max = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_LIFE) or 0 -- 读取当前最大生命（包含其他系统的修改）
    local base = math.floor(cur_max - old_sum) -- 计算“恢复后的基线最大生命”：当前值减去旧总和，保留其他系统的增益
    M.set_max_life(u, math.floor(base + new_sum)) -- 将目标最大生命设置为“基线+新总和”，实现按来源叠加与撤销
end -- 结束set_max_life_by_source接口

function M.set_max_mana(u, target) -- 公开接口：最大魔法值（绝对设置）
    if not u or not target then return end -- 入参校验
    local cur = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_MANA) -- 读取当前最大魔法值
    local delta = math.floor((target or 0) - (cur or 0)) -- 计算差值并取整
    apply_three_delta(u, IDS_THREE.mana, POWERS_16, delta, "MAX_MANA") -- 应用三级能力组合实现目标值
end -- 结束set_max_mana接口

function M.set_max_mana_by_source(u, source, delta) -- 公开接口（按来源叠加）：最大魔法值点数增量（绝对叠加语义）
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键为字符串
    local old_sum = sum_sources(r.sources.mana) -- 计算当前“最大魔法增量”的旧总和（用于恢复基线）
    r.sources.mana[key] = math.floor(delta or 0) -- 写入该来源的最大魔法点数增量（向下取整为整数）
    local new_sum = sum_sources(r.sources.mana) -- 计算写入后的“最大魔法增量”新总和
    local cur_max = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_MANA) or 0 -- 读取当前最大魔法（包含其他系统的修改）
    local base = math.floor(cur_max - old_sum) -- 计算“恢复后的基线最大魔法”：当前值减去旧总和，保留其他系统的增益
    M.set_max_mana(u, math.floor(base + new_sum)) -- 将目标最大魔法设置为“基线+新总和”，实现按来源叠加与撤销
end -- 结束set_max_mana_by_source接口

local _mr_units = {} -- 内部状态：按来源“每秒回蓝”注册的单位集合（key为单位句柄ID，value为单位本身以便遍历）
local _hr_units = {} -- 内部状态：按来源“每秒回血”注册的单位集合（key为单位句柄ID，value为单位本身以便遍历）

local function _refresh_mr_unit(u) -- 工具函数：更新某单位在“回蓝集合”中的注册状态（当总回蓝<=0则移除，>0则加入）
    if not u then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录
    local sum = sum_sources(r.sources.mr) -- 计算该单位的“每秒回蓝”总和
    local id = uid(u) -- 计算单位句柄ID作为键
    if sum > 0 then -- 当总回蓝为正时
        _mr_units[id] = u -- 加入/更新集合
    else -- 当总回蓝不大于0时
        _mr_units[id] = nil -- 从集合移除该单位
    end -- 结束总和判断分支
end -- 结束_refresh_mr_unit函数定义

local function _refresh_hr_unit(u) -- 工具函数：更新某单位在“回血集合”中的注册状态（当总回血<=0则移除，>0则加入）
    if not u then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录
    local sum = sum_sources(r.sources.hr) -- 计算该单位的“每秒回血”总和
    local id = uid(u) -- 计算单位句柄ID作为键
    if sum > 0 then -- 当总回血为正时
        _hr_units[id] = u -- 加入/更新集合
    else -- 当总回血不大于0时
        _hr_units[id] = nil -- 从集合移除该单位
    end -- 结束总和判断分支
end -- 结束_refresh_hr_unit函数定义

function M.set_mana_regen_by_source(u, source, per_sec) -- 公开接口（按来源叠加）：每秒魔法恢复（回蓝）
    if not u or source == nil or per_sec == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.mr[key] = math.floor(per_sec or 0) -- 写入该来源的每秒回蓝点数（整数）
    _refresh_mr_unit(u) -- 刷新该单位在回蓝集合中的注册状态
end -- 结束set_mana_regen_by_source接口

function M.set_life_regen_by_source(u, source, per_sec) -- 公开接口（按来源叠加）：每秒生命恢复（回血）
    if not u or source == nil or per_sec == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.hr[key] = math.floor(per_sec or 0) -- 写入该来源的每秒回血点数（整数）
    _refresh_hr_unit(u) -- 刷新该单位在回血集合中的注册状态
end -- 结束set_life_regen_by_source接口

function M.set_damage_reduce_percent_by_source(u, source, percent) -- 公开接口（按来源叠加）：伤害减免（百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local p = math.max(0, math.min(100, math.floor(percent or 0))) -- 将百分比裁剪到0~100并取整
    r.sources.drp[key] = p -- 写入该来源的“伤害减免%”
    r.damage_reduce_percent = math.max(0, math.min(100, sum_sources(r.sources.drp))) -- 更新记录中的“总减免%”（裁剪0~100）
end -- 结束set_damage_reduce_percent_by_source接口

function M.set_damage_reduce_flat_by_source(u, source, value) -- 公开接口（按来源叠加）：固定减伤（点数）
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.drf[key] = math.floor(value or 0) -- 写入该来源的“固定减伤点数”（整数，可为负实现“易伤”）
    r.damage_reduce_flat = sum_sources(r.sources.drf) -- 更新记录中的“总固定减伤点数”（可为负）
end -- 结束set_damage_reduce_flat_by_source接口

function M.set_thorns_percent_by_source(u, source, percent) -- 公开接口（按来源叠加）：受击反伤（百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local p = math.max(0, math.min(100, math.floor(percent or 0))) -- 百分比裁剪到0~100并取整
    r.sources.thorns[key] = p -- 写入该来源的反伤百分比
    r.thorns_percent = math.max(0, math.min(100, sum_sources(r.sources.thorns))) -- 更新记录中的“总反伤%”（裁剪0~100）
end -- 结束set_thorns_percent_by_source接口

function M.set_onhit_mana_by_source(u, source, value) -- 公开接口（按来源叠加）：命中回蓝（每次命中回蓝点数）
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.hitmp[key] = math.floor(value or 0) -- 写入该来源的“命中回蓝点数”（整数）
    r.onhit_mana = sum_sources(r.sources.hitmp) -- 更新记录中的“总命中回蓝点数”
end -- 结束set_onhit_mana_by_source接口

function M.set_kill_mana_by_source(u, source, value) -- 公开接口（按来源叠加）：击杀回蓝（每次击杀回蓝点数）
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.killmp[key] = math.floor(value or 0) -- 写入该来源的“击杀回蓝点数”（整数）
    r.kill_mana = sum_sources(r.sources.killmp) -- 更新记录中的“总击杀回蓝点数”
end -- 结束set_kill_mana_by_source接口

function M.set_attack_bonus_by_source(u, source, value) -- 公开接口（按来源叠加）：攻击力加成（绝对设置，单位：点数）
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 确保并获取单位的“按来源叠加表”记录
    local key = tostring(source) -- 规范化来源键为字符串
    r.sources.attack[key] = math.floor(value or 0) -- 将该来源的攻击加成写入为整数值
    local total = sum_sources(r.sources.attack) -- 计算所有来源的攻击加成总和
    apply_one_set(u, IDS_ONE.attack, POWERS_24, total, "ATTACK") -- 使用一级位集合按总和重建显示与效果
    r.attack_bonus = total -- 在单位记录中保存当前“攻击加成总和”，用于查询与其他接口兼容
end -- 结束set_attack_bonus_by_source接口

function M.add_attack_bonus_by_source(u, source, delta) -- 公开接口：为某来源的“攻击加成”进行增量调整（正负皆可）
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local old = math.floor(r.sources.attack[key] or 0) -- 读取该来源此前的攻击值（默认0）
    local now = old + math.floor(delta or 0) -- 计算增量后的新值（统一取整）
    r.sources.attack[key] = now -- 写回该来源的新值
    local total = sum_sources(r.sources.attack) -- 计算总和
    apply_one_set(u, IDS_ONE.attack, POWERS_24, total, "ATTACK") -- 重建总和显示与效果
    r.attack_bonus = total -- 更新记录中的“攻击总和”
end -- 结束add_attack_bonus_by_source接口

function M.clear_attack_bonus_by_source(u, source) -- 公开接口：清除某来源的“攻击力加成”（将其视为0）
    if not u or source == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.attack[key] = nil -- 移除该来源的数值条目
    local total = sum_sources(r.sources.attack) -- 计算剩余来源的总和
    apply_one_set(u, IDS_ONE.attack, POWERS_24, total, "ATTACK") -- 重建总和显示与效果
    r.attack_bonus = total -- 更新记录中的“攻击总和”
end -- 结束clear_attack_bonus_by_source接口

function M.set_attack_bonus(u, value) -- 兼容旧接口：绝对设置攻击加成（重定向到来源“legacy”）
    if not u or value == nil then return end -- 入参校验
    M.set_attack_bonus_by_source(u, "legacy", value) -- 调用按来源接口，将旧调用归入“legacy”来源
end -- 结束set_attack_bonus接口

function M.add_attack_bonus(u, delta) -- 兼容旧接口：增量设置攻击加成（重定向到来源“legacy”）
    if not u or delta == nil then return end -- 入参校验
    M.add_attack_bonus_by_source(u, "legacy", delta) -- 调用按来源增量接口，叠加到“legacy”来源
end -- 结束add_attack_bonus接口

function M.get_attack_bonus(u) -- 公开接口：读取当前“攻击力加成总和”（绿字），用于外部查询
    if not u then return 0 end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local total = math.floor(sum_sources(r.sources.attack) or 0) -- 计算攻击来源总和并向下取整
    r.attack_bonus = total -- 将当前总和写回记录
    return total -- 返回攻击加成总和（整数）
end -- 结束get_attack_bonus接口

function M.set_armor_bonus_by_source(u, source, value) -- 公开接口：护甲加成（绝对设置，单位：点数）
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.armor[key] = math.floor(value or 0) -- 写入该来源护甲值（整数）
    local total = sum_sources(r.sources.armor) -- 计算所有来源护甲总和
    apply_one_set(u, IDS_ONE.armor, POWERS_13, total, "ARMOR") -- 重建总和显示与效果
    r.armor_bonus = total -- 更新记录中的“护甲总和”
end -- 结束set_armor_bonus_by_source接口

function M.set_armor_bonus(u, value) -- 兼容旧接口：绝对设置护甲加成（重定向到来源“legacy”）
    if not u or value == nil then return end -- 入参校验
    M.set_armor_bonus_by_source(u, "legacy", value) -- 使用按来源接口进行重算叠加
end -- 结束set_armor_bonus接口

function M.set_attack_speed_bonus_by_source(u, source, percent) -- 公开接口：攻速加成（绝对设置，单位：百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.as[key] = math.floor(percent or 0) -- 写入该来源攻速百分比（整数）
    local total = sum_sources(r.sources.as) -- 计算所有来源的攻速总和
    apply_one_set(u, IDS_ONE.as, POWERS_16, total, "ASPD%") -- 重建总和显示与效果
    r.attack_speed_bonus = total -- 更新记录中的“攻速总和”
end -- 结束set_attack_speed_bonus_by_source接口

function M.set_attack_speed_bonus(u, percent) -- 兼容旧接口：绝对设置攻速%（重定向到来源“legacy”）
    if not u or percent == nil then return end -- 入参校验
    M.set_attack_speed_bonus_by_source(u, "legacy", percent) -- 使用按来源接口进行叠加重算
end -- 结束set_attack_speed_bonus接口

function M.set_critical_chance_by_source(u, source, percent) -- 公开接口：暴击几率（绝对设置，单位：百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.crit[key] = math.floor(percent or 0) -- 写入该来源暴击百分比（整数）
    local total = sum_sources(r.sources.crit) -- 计算所有来源的暴击总和
    local now = math.max(0, math.min(100, math.floor(total))) -- 将总和裁剪到0~100范围
    apply_one_set(u, IDS_ONE.crit, POWERS_16, now, "CRIT%") -- 重建总和显示与效果
    r.crit_chance = now -- 更新记录中的“暴击总和（裁剪后）”
    r.crit_ratio = (now or 0) / 100.0 -- 记录“暴击比例（0~1）”，供事件系统使用
end -- 结束set_critical_chance_by_source接口

function M.set_critical_chance(u, percent) -- 兼容旧接口：绝对设置暴击%（重定向到来源“legacy”）
    if not u or percent == nil then return end -- 入参校验
    M.set_critical_chance_by_source(u, "legacy", percent) -- 使用按来源接口进行叠加重算
end -- 结束set_critical_chance接口

-- 公开接口：法术暴击几率（绝对设置，单位：百分比），仅用于“代码产生的技能伤害”判定
function M.set_spell_crit_chance_by_source(u, source, percent) -- 将某来源的“法术暴击%”设为指定值（叠加到总和并裁剪0~100）
    if not u or source == nil or percent == nil then return end -- 入参校验：单位/来源/值缺失时直接返回
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.mcrit = r.sources.mcrit or {} -- 初始化“法术暴击来源表”（百分比整数）
    r.sources.mcrit[key] = math.floor(percent or 0) -- 写入该来源法术暴击百分比（整数）
    local total = sum_sources(r.sources.mcrit) -- 计算所有来源的法术暴击总和
    local now = math.max(0, math.min(100, math.floor(total))) -- 将总和裁剪到0~100范围
    r.spell_crit_chance = now -- 更新记录中的“法术暴击总和（裁剪后）”
    r.spell_crit_ratio = (now or 0) / 100.0 -- 记录“法术暴击比例（0~1）”，供伤害系统使用
end -- 结束set_spell_crit_chance_by_source接口

function M.set_spell_crit_chance(u, percent) -- 兼容接口：绝对设置法术暴击%（重定向到来源“legacy”）
    if not u or percent == nil then return end -- 入参校验
    M.set_spell_crit_chance_by_source(u, "legacy", percent) -- 使用按来源接口进行叠加重算
end -- 结束set_spell_crit_chance接口

function M.get_spell_crit_ratio(u) -- 读取单位当前“法术暴击比例（0~1）”
    if not u then return 0.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.spell_crit_ratio or 0.0 -- 返回记录中的比例（默认0）
end -- 结束get_spell_crit_ratio接口

function M.set_spell_crit_multiplier(u, mult) -- 设置单位“法术暴击伤害倍数”（默认2.0）
    if not u or mult == nil then return end -- 入参校验
    local m = tonumber(mult) or 2.0 -- 解析倍数
    if m < 1.0 then m = 1.0 end -- 下限保护：至少1.0（不低于普通伤害）
    if m > 10.0 then m = 10.0 end -- 上限保护：最多10.0，避免溢出
    get_rec(u).spell_crit_mult = m -- 写入记录的“法术暴击倍数”
end -- 结束set_spell_crit_multiplier接口

function M.get_spell_crit_multiplier(u) -- 读取单位“法术暴击伤害倍数”（默认2.0）
    if not u then return 2.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.spell_crit_mult or 2.0 -- 返回当前倍数（默认2.0）
end -- 结束get_spell_crit_multiplier接口

function M.set_lifesteal_by_source(u, source, ratio) -- 公开接口：吸血比例（绝对设置，单位：0.0~1.0）
    if not u or source == nil or ratio == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local per = math.max(0, math.min(100, math.floor((ratio or 0.0) * 100.0))) -- 将比例转换为百分比整数并裁剪范围
    r.sources.ls[key] = per -- 写入该来源的“吸血%”值
    local totalp = sum_sources(r.sources.ls) -- 计算所有来源的“吸血%”总和
    if totalp > 100 then totalp = 100 end -- 将总和裁剪到最大100%
    apply_one_set(u, IDS_ONE.ls, POWERS_16, totalp, "LIFESTEAL%") -- 使用一级位集合按总和重建显示与效果
    r.lifesteal_percent = (totalp or 0) / 100.0 -- 在记录中保存当前“吸血比例（0~1）”用于事件回血
end -- 结束set_lifesteal_by_source接口

function M.set_lifesteal(u, ratio) -- 兼容旧接口：绝对设置吸血比例（重定向到来源“legacy”）
    if not u or ratio == nil then return end -- 入参校验
    M.set_lifesteal_by_source(u, "legacy", ratio) -- 使用按来源接口进行叠加重算
end -- 结束set_lifesteal接口

function M.clear_lifesteal(u) -- 公开接口：清除单位的吸血比例（恢复为0）
    if not u then return end -- 入参校验
    M.set_lifesteal_by_source(u, "legacy", 0.0) -- 将“legacy来源”的吸血比例清零（其他来源不受影响）
end -- 结束clear_lifesteal接口

function M.get_lifesteal(u) -- 公开接口：读取单位当前吸血比例（0.0~1.0），供UI展示使用
    if not u then return 0.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.lifesteal_percent or 0.0 -- 返回记录中的比例，若未设置则为0
end -- 结束get_lifesteal接口

function M.set_strength_by_source(u, source, value) -- 公开接口：三围加成（力量）按来源绝对设置
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.str[key] = math.floor(value or 0) -- 写入该来源力量值（整数）
    local total = sum_sources(r.sources.str) -- 计算所有来源力量总和
    apply_one_set(u, IDS_ONE.str, POWERS_16, total, "STR_BONUS") -- 重建总和显示与效果
    r.str_bonus = total -- 更新记录中的“力量总和”
end -- 结束set_strength_by_source接口

function M.set_strength(u, value) -- 兼容旧接口：绝对设置力量加成（重定向到来源“legacy”）
    if not u or value == nil then return end -- 入参校验
    M.set_strength_by_source(u, "legacy", value) -- 使用按来源接口进行重算叠加
end -- 结束set_strength接口

function M.add_strength_by_source(u, source, delta) -- 公开接口：力量加成按来源增量调整
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local old = math.floor(r.sources.str[key] or 0) -- 读取该来源旧值
    local now = old + math.floor(delta or 0) -- 计算新值
    r.sources.str[key] = now -- 写回该来源新值
    local total = sum_sources(r.sources.str) -- 计算所有来源总和
    apply_one_set(u, IDS_ONE.str, POWERS_16, total, "STR_BONUS") -- 重建总和显示与效果
    r.str_bonus = total -- 更新记录中的“力量总和”
end -- 结束add_strength_by_source接口

function M.add_strength(u, delta) -- 兼容旧接口：增量设置力量加成（重定向到来源“legacy”）
    if not u or delta == nil then return end -- 入参校验
    M.add_strength_by_source(u, "legacy", delta) -- 使用按来源接口进行叠加重算
end -- 结束add_strength接口

function M.set_agility_by_source(u, source, value) -- 公开接口：敏捷加成按来源绝对设置
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.agi[key] = math.floor(value or 0) -- 写入该来源敏捷值（整数）
    local total = sum_sources(r.sources.agi) -- 计算所有来源敏捷总和
    apply_one_set(u, IDS_ONE.agi, POWERS_16, total, "AGI_BONUS") -- 重建总和显示与效果
    r.agi_bonus = total -- 更新记录中的“敏捷总和”
end -- 结束set_agility_by_source接口

function M.set_agility(u, value) -- 兼容旧接口：绝对设置敏捷加成（重定向到来源“legacy”）
    if not u or value == nil then return end -- 入参校验
    M.set_agility_by_source(u, "legacy", value) -- 使用按来源接口进行重算叠加
end -- 结束set_agility接口

function M.add_agility_by_source(u, source, delta) -- 公开接口：敏捷加成按来源增量调整
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local old = math.floor(r.sources.agi[key] or 0) -- 读取该来源旧值
    local now = old + math.floor(delta or 0) -- 计算新值
    r.sources.agi[key] = now -- 写回该来源新值
    local total = sum_sources(r.sources.agi) -- 计算所有来源总和
    apply_one_set(u, IDS_ONE.agi, POWERS_16, total, "AGI_BONUS") -- 重建总和显示与效果
    r.agi_bonus = total -- 更新记录中的“敏捷总和”
end -- 结束add_agility_by_source接口

function M.add_agility(u, delta) -- 兼容旧接口：增量设置敏捷加成（重定向到来源“legacy”）
    if not u or delta == nil then return end -- 入参校验
    M.add_agility_by_source(u, "legacy", delta) -- 使用按来源接口进行叠加重算
end -- 结束add_agility接口

function M.set_intelligence_by_source(u, source, value) -- 公开接口：智力加成按来源绝对设置
    if not u or source == nil or value == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.int[key] = math.floor(value or 0) -- 写入该来源智力值（整数）
    local total = sum_sources(r.sources.int) -- 计算所有来源智力总和
    apply_one_set(u, IDS_ONE.int, POWERS_16, total, "INT_BONUS") -- 重建总和显示与效果
    r.int_bonus = total -- 更新记录中的“智力总和”
end -- 结束set_intelligence_by_source接口

function M.set_intelligence(u, value) -- 兼容旧接口：绝对设置智力加成（重定向到来源“legacy”）
    if not u or value == nil then return end -- 入参校验
    M.set_intelligence_by_source(u, "legacy", value) -- 使用按来源接口进行重算叠加
end -- 结束set_intelligence接口

function M.add_intelligence_by_source(u, source, delta) -- 公开接口：智力加成按来源增量调整
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    local old = math.floor(r.sources.int[key] or 0) -- 读取该来源旧值
    local now = old + math.floor(delta or 0) -- 计算新值
    r.sources.int[key] = now -- 写回该来源新值
    local total = sum_sources(r.sources.int) -- 计算所有来源总和
    apply_one_set(u, IDS_ONE.int, POWERS_16, total, "INT_BONUS") -- 重建总和显示与效果
    r.int_bonus = total -- 更新记录中的“智力总和”
end -- 结束add_intelligence_by_source接口

function M.add_intelligence(u, delta) -- 兼容旧接口：增量设置智力加成（重定向到来源“legacy”）
    if not u or delta == nil then return end -- 入参校验
    M.add_intelligence_by_source(u, "legacy", delta) -- 使用按来源接口进行叠加重算
end -- 结束add_intelligence接口

function M.set_strength_white(u, target) -- 公开接口（白字通道）：设置英雄基础力量（白字）
    if not u or target == nil then return end -- 入参校验
    target = math.floor(target or 0) -- 将目标值统一向下取整
    local base = CJ.GetHeroStr(u, false) or 0 -- 读取当前英雄的基础力量（白字）
    local delta = target - base -- 计算需要调整的差值
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_STR and CJ.bj_MODIFYMETHOD_ADD then -- 若支持ModifyHeroStat接口
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_STR, u, CJ.bj_MODIFYMETHOD_ADD, delta) -- 按差值进行增量调整
    else -- 若环境不支持ModifyHeroStat
        CJ.SetHeroStr(u, target, false) -- 直接设置基础值为目标值
    end -- 结束接口选择分支
    get_rec(u).str_white = CJ.GetHeroStr(u, false) or target -- 更新记录中的当前基础力量（白字）
end -- 结束set_strength_white接口

function M.add_strength_white(u, delta) -- 公开接口（白字通道）：基础力量增量调整
    if not u or delta == nil then return end -- 入参校验
    local dv = math.floor(delta or 0) -- 统一取整增量
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_STR and CJ.bj_MODIFYMETHOD_ADD then -- 使用ModifyHeroStat执行白字增量
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_STR, u, CJ.bj_MODIFYMETHOD_ADD, dv) -- 对基础力量进行增量修改
    else -- 环境不支持则回退到读取+设置基础值的方式
        local base = CJ.GetHeroStr(u, false) or 0 -- 读取当前基础力量（白字）
        CJ.SetHeroStr(u, base + dv, false) -- 将基础值设为当前基础+增量
    end -- 结束分支
    get_rec(u).str_white = CJ.GetHeroStr(u, false) or (get_rec(u).str_white or 0) + dv -- 更新记录中的基础力量（白字）
end -- 结束add_strength_white接口

function M.set_agility_white(u, target) -- 公开接口（白字通道）：设置英雄基础敏捷（白字）
    if not u or target == nil then return end -- 入参校验
    target = math.floor(target or 0) -- 统一向下取整
    local base = CJ.GetHeroAgi(u, false) or 0 -- 读取当前英雄基础敏捷（白字）
    local delta = target - base -- 计算差值
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_AGI and CJ.bj_MODIFYMETHOD_ADD then -- 支持ModifyHeroStat时按差值调整
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_AGI, u, CJ.bj_MODIFYMETHOD_ADD, delta) -- 调整基础敏捷（白字）
    else -- 回退方案
        CJ.SetHeroAgi(u, target, false) -- 直接设定英雄基础敏捷为目标值
    end -- 结束分支
    get_rec(u).agi_white = CJ.GetHeroAgi(u, false) or target -- 更新记录中的基础敏捷（白字）
end -- 结束set_agility_white接口

function M.add_agility_white(u, delta) -- 公开接口（白字通道）：基础敏捷增量调整
    if not u or delta == nil then return end -- 入参校验
    local dv = math.floor(delta or 0) -- 统一取整增量
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_AGI and CJ.bj_MODIFYMETHOD_ADD then -- 使用ModifyHeroStat进行增量修改
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_AGI, u, CJ.bj_MODIFYMETHOD_ADD, dv) -- 增量修改基础敏捷
    else -- 回退方案
        local base = CJ.GetHeroAgi(u, false) or 0 -- 读取基础敏捷
        CJ.SetHeroAgi(u, base + dv, false) -- 设置为基础+增量
    end -- 结束分支
    get_rec(u).agi_white = CJ.GetHeroAgi(u, false) or (get_rec(u).agi_white or 0) + dv -- 更新记录中的基础敏捷（白字）
end -- 结束add_agility_white接口

function M.set_intelligence_white(u, target) -- 公开接口（白字通道）：设置英雄基础智力（白字）
    if not u or target == nil then return end -- 入参校验
    target = math.floor(target or 0) -- 统一向下取整
    local base = CJ.GetHeroInt(u, false) or 0 -- 读取当前英雄基础智力（白字）
    local delta = target - base -- 计算差值
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_INT and CJ.bj_MODIFYMETHOD_ADD then -- 支持ModifyHeroStat时按差值调整
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_INT, u, CJ.bj_MODIFYMETHOD_ADD, delta) -- 调整基础智力（白字）
    else -- 回退方案
        CJ.SetHeroInt(u, target, false) -- 直接设定英雄基础智力为目标值
    end -- 结束分支
    get_rec(u).int_white = CJ.GetHeroInt(u, false) or target -- 更新记录中的基础智力（白字）
end -- 结束set_intelligence_white接口

function M.add_intelligence_white(u, delta) -- 公开接口（白字通道）：基础智力增量调整
    if not u or delta == nil then return end -- 入参校验
    local dv = math.floor(delta or 0) -- 统一取整增量
    if CJ.ModifyHeroStat and CJ.bj_HEROSTAT_INT and CJ.bj_MODIFYMETHOD_ADD then -- 使用ModifyHeroStat进行增量修改
        CJ.ModifyHeroStat(CJ.bj_HEROSTAT_INT, u, CJ.bj_MODIFYMETHOD_ADD, dv) -- 增量修改基础智力
    else -- 回退方案
        local base = CJ.GetHeroInt(u, false) or 0 -- 读取基础智力
        CJ.SetHeroInt(u, base + dv, false) -- 设置为基础+增量
    end -- 结束分支
    get_rec(u).int_white = CJ.GetHeroInt(u, false) or (get_rec(u).int_white or 0) + dv -- 更新记录中的基础智力（白字）
end -- 结束add_intelligence_white接口

function M.set_attack_speed_white(u, percent) -- 公开接口：攻速（白字通道，一级位集合重建）
    if not u or percent == nil then return end -- 入参校验
    local p = math.floor(percent or 0) -- 统一取整
    apply_one_set(u, IDS_ONE.as, POWERS_16, p, "ASPD_WHITE%") -- 使用一级位集合重建
    get_rec(u).attack_speed_white = p -- 记录当前白字攻速目标
end -- 结束set_attack_speed_white接口

function M.set_attack_speed_green(u, percent) -- 公开接口：攻速（绿字通道，一级位集合重建）
    if not u or percent == nil then return end -- 入参校验
    local now = math.floor(percent or 0) -- 统一取整
    apply_one_set(u, IDS_ONE.as, POWERS_16, now, "ASPD_GREEN%") -- 使用一级位集合重建
    get_rec(u).attack_speed_green = now -- 记录当前绿字攻速目标
end -- 结束set_attack_speed_green接口

local function recalc_attack_interval(u) -- 内部函数：根据记录的各来源系数重算并应用攻速（绿字）
    if not u then return end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    r.as_factors = r.as_factors or {} -- 初始化“各来源间隔系数”表
    local combined = 1.0 -- 初始组合系数为1（无变化）
    local keys = {} -- 收集键用于排序（保证多端一致）
    for k in pairs(r.as_factors) do table.insert(keys, k) end -- 收集所有来源键
    table.sort(keys) -- 排序来源键
    for _, k in ipairs(keys) do -- 遍历所有来源的系数（排序）
        local f = r.as_factors[k] -- 读取该来源的系数
        combined = combined * (tonumber(f) or 1.0) -- 乘法叠加（非法值按1处理）
    end -- 结束遍历
    r.as_factor_combined = combined -- 保存组合系数到记录
    local percent = math.floor(((1.0 / combined) - 1.0) * 100.0 + 0.00001) -- 由组合系数换算成攻速百分比（向下取整）
    apply_one_set(u, IDS_ONE.as, POWERS_16, percent, "ASPD_GREEN%") -- 应用为“绿字攻速%”（临时属性）
    r.attack_speed_green = percent -- 记录当前绿字攻速百分比
end -- 结束recalc_attack_interval函数定义

function M.set_attack_interval_factor(u, src, factor) -- 公开接口：设置某来源的“攻击间隔系数”，并重算组合结果
    if not u then return end -- 入参校验
    src = tostring(src or "default") -- 规范化来源键
    local f = tonumber(factor) or 1.0 -- 解析传入系数
    if f <= 0.0 then f = 0.05 end -- 下限保护：避免0或负数（最小0.05）
    if f > 5.0 then f = 5.0 end -- 上限保护：避免过大（最大5.0）
    local r = get_rec(u) -- 获取单位记录
    r.as_factors = r.as_factors or {} -- 初始化来源表
    r.as_factors[src] = f -- 写入/更新来源对应的系数
    recalc_attack_interval(u) -- 重算并应用到单位
end -- 结束set_attack_interval_factor接口

function M.clear_attack_interval_factor(u, src) -- 公开接口：清除某来源（或全部）的“攻击间隔系数”，并重算
    if not u then return end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    if not r.as_factors then r.as_factors = {} end -- 若未初始化则创建空表
    if src == nil then -- 未指定来源：清空所有来源
        r.as_factors = {} -- 直接清空表
    else -- 指定来源：移除该来源
        src = tostring(src) -- 规范化来源键
        r.as_factors[src] = nil -- 删除该键
    end -- 结束来源清理分支
    recalc_attack_interval(u) -- 重算并应用到单位（若全部清空则恢复到0%攻速加成）
end -- 结束clear_attack_interval_factor接口

function M.get_attack_interval_factor(u) -- 公开接口：读取当前“组合攻击间隔系数”
    if not u then return 1.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.as_factor_combined or 1.0 -- 返回组合系数（默认1.0）
end -- 结束get_attack_interval_factor接口

local damage_fixup_queue = {} -- 伤害事件：用于按“吸血比例”在单位造成伤害时回血（需要队列修正）
local damage_fixup_timer = nil -- 伤害修正定时器句柄（用于统一处理生命值回补）

local function process_damage_fixups() -- 处理生命值修正队列（统一在下一帧执行，避免创建大量定时器）
    CJ.DestroyTimer(damage_fixup_timer) -- 销毁定时器
    damage_fixup_timer = nil -- 重置句柄
    for _, fixup in ipairs(damage_fixup_queue) do -- 遍历队列
        local u = fixup.u -- 读取待修正单位
        local hp = fixup.hp -- 读取目标生命值
        if u and CJ.GetUnitTypeId(u) ~= 0 and (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) > 0.405 then -- 单位有效且存活才处理
            CJ.SetUnitState(u, CJ.UNIT_STATE_LIFE, hp) -- 设置单位当前生命，实现回补效果
        end -- 结束单位有效性分支
    end -- 结束队列遍历
    damage_fixup_queue = {} -- 清空队列
end -- 结束process_damage_fixups函数定义

local function register_damage_event() -- 注册“任意单位受伤害”事件，并在事件中处理暴击/闪避/吸血
    if M._dmg_trig then return end -- 若已注册过则直接返回（单例）
    local trig = CJ.CreateTrigger() -- 创建伤害事件触发器
    if CJ.YDWESyStemAnyUnitDamagedRegistTrigger then -- 若环境提供YDWE的伤害事件注册函数
        CJ.YDWESyStemAnyUnitDamagedRegistTrigger(trig) -- 直接注册全局伤害事件（效率更高、信息更完整）
    else -- 否则回退到原生“单位受伤害”事件（对每个玩家注册）
        for i = 0, 15 do -- 遍历0~15号玩家
            CJ.TriggerRegisterPlayerUnitEvent(trig, CJ.Player(i), CJ.EVENT_PLAYER_UNIT_DAMAGED, nil) -- 注册该玩家的受伤害事件
        end -- 结束玩家遍历
    end -- 结束注册方式分支
    CJ.TriggerAddAction(trig, function() -- 为伤害事件添加处理逻辑
        -- 若为“代码伤害系统”施加的伤害：屏蔽事件并改为生命值直接扣减（防止JASS引擎二次处理导致翻倍）
        if _G.DamageSystem_DealingCodeDamage then -- 判断全局标记：伤害来源为Lua代码接口（DamageSystem）
            local tgt = CJ.GetTriggerUnit and CJ.GetTriggerUnit() or nil -- 读取受伤单位（被攻击者），用于后续直接扣血
            local dmg = CJ.GetEventDamage and CJ.GetEventDamage() or 0.0 -- 读取当前事件伤害（由UnitDamageTarget传入的最终值）
            if tgt and dmg > 0.0 then -- 仅在存在有效目标且伤害为正时执行屏蔽与扣血
                if japi and japi.EXSetEventDamage then -- 若支持扩展接口：直接将事件伤害改为0，避免后续JASS系引擎拦截重算
                    japi.EXSetEventDamage(0.0) -- 将本次事件伤害置零（原伤害不再由事件生效）
                end -- 若无扩展接口则保持事件伤害原值，改用“下一帧扣血”回补覆盖

                -- 使用“0秒定时器队列”在事件结束后统一扣除等额生命（避免在事件内直接改血引发顺序问题）
                local cur = CJ.GetUnitState(tgt, CJ.UNIT_STATE_LIFE) or 0.0 -- 读取当前生命值
                local to  = cur - dmg -- 计算扣除后的目标生命
                if to < 0.0 then to = 0.0 end -- 下限保护：不低于0
                table.insert(damage_fixup_queue, { u = tgt, hp = to }) -- 将目标生命写入修正队列（事件后统一应用）
                if not damage_fixup_timer then -- 若修正定时器未启动则创建并启动
                    damage_fixup_timer = CJ.CreateTimer() -- 创建一次性定时器
                    CJ.TimerStart(damage_fixup_timer, 0.00, false, process_damage_fixups) -- 0秒后回调，批量执行生命修正
                end -- 结束定时器启动分支
            end -- 结束有效目标与正伤害分支
            return -- 直接返回：不再进行暴击/闪避/吸血等属性系统运算（调试/纯代码伤害不参与）
        end

        local src = CJ.GetEventDamageSource and CJ.GetEventDamageSource() or nil -- 读取伤害来源（攻击者）
        local tgt = CJ.GetTriggerUnit and CJ.GetTriggerUnit() or nil -- 读取受伤害单位（被攻击者）
        if not src or not tgt then return end -- 无攻击者或受击者时直接退出
        local dmg = CJ.GetEventDamage and CJ.GetEventDamage() or 0.0 -- 读取本次伤害数值（原始）
        
        -- 打印调试信息，追踪伤害处理流程
        -- print(string.format("【属性系统】捕获伤害：来源=%s 目标=%s 原始伤害=%.1f", tostring(src), tostring(tgt), dmg))

        if dmg <= 0.0 then return end -- 非正伤害无需处理
        local dodge_ratio = M.get_dodge_ratio(tgt) -- 读取目标的“闪避比例（0~1）”
        local dodged = false -- 初始化“是否闪避”标记
        if dodge_ratio > 0.0 then -- 存在闪避概率才进行判定
            local roll = (CJ.GetRandomInt and (CJ.GetRandomInt(1, 10000) / 10000.0)) or math.random() -- 使用同步随机（GetRandomInt），不可用时回退math.random
            if roll < dodge_ratio then -- 若随机数落入概率区间，则判定为闪避成功
                dodged = true -- 标记闪避成功
            end -- 结束概率判断
        end -- 结束闪避分支
        local final_damage = dmg -- 初始化最终伤害为原始伤害
        local crit_ratio = M.get_critical_ratio(src) -- 读取攻击者的“暴击比例（0~1）”
        local crit_mult = M.get_critical_multiplier(src) -- 读取攻击者的“暴击倍数”（默认2.0）
        local did_crit = false -- 初始化“是否暴击”标记
        if not dodged and crit_ratio > 0.0 and crit_mult > 1.0 then -- 仅当未闪避且存在暴击概率与有效倍数时进行判定
            local rollc = (CJ.GetRandomInt and (CJ.GetRandomInt(1, 10000) / 10000.0)) or math.random() -- 使用同步随机（GetRandomInt），不可用时回退math.random
            if rollc < crit_ratio then -- 命中暴击概率
                did_crit = true -- 标记暴击发生
                final_damage = dmg * crit_mult -- 计算暴击后的最终伤害
            end -- 结束暴击判定
        end -- 结束暴击分支
        do -- 伤害减免（百分比/固定值）应用块
            local rt = ensure_sources(tgt) -- 获取受击者记录（读取减伤来源）
            local p = math.max(0, math.min(100, sum_sources(rt.sources.drp))) -- 计算受击者“伤害减免%”（裁剪0~100）
            if p > 0 then final_damage = final_damage * (1.0 - p / 100.0) end -- 应用百分比减免
            local f = sum_sources(rt.sources.drf) -- 计算受击者“固定减伤点数”（可为负）
            if f ~= 0 then final_damage = final_damage - f end -- 应用固定扣减（允许负值表现易伤）
            if final_damage < 0.0 then final_damage = 0.0 end -- 下限保护：不低于0
        end -- 结束减伤应用块
        if japi and japi.EXSetEventDamage then -- 若支持EXSetEventDamage则直接修改事件伤害
            if dodged then -- 闪避成功
                japi.EXSetEventDamage(0.0) -- 将事件伤害改为0
            else -- 非闪避
                japi.EXSetEventDamage(final_damage) -- 设置为计算后的最终伤害（含暴击）
            end -- 结束闪避分支
        else -- 回退方案：通过0秒定时器在事件后修正生命值（避免与事件前后顺序冲突）
            local fixup_hp = nil -- 初始化待修正生命值
            if dodged then -- 闪避成功：回补被扣的伤害使其等效为0
                local curT = CJ.GetUnitState(tgt, CJ.UNIT_STATE_LIFE) -- 读取受击者当前生命
                local toT  = curT + dmg -- 计算回补后的生命（加回原伤害）
                local maxT = CJ.GetUnitState(tgt, CJ.UNIT_STATE_MAX_LIFE) -- 读取受击者最大生命
                if toT > maxT then toT = maxT end -- 限制不超过最大生命
                fixup_hp = toT -- 写入修正值
            elseif did_crit then -- 暴击且无japi：额外扣除“暴击额外伤害”
                local extra = final_damage - dmg -- 计算需要额外施加的伤害量
                if extra > 0.0 then -- 仅当存在正额外伤害时执行
                    local curT = CJ.GetUnitState(tgt, CJ.UNIT_STATE_LIFE) -- 读取受击者当前生命
                    local toT  = curT - extra -- 计算扣除后的生命
                    if toT < 0.0 then toT = 0.0 end -- 下限保护：不低于0
                    fixup_hp = toT -- 写入修正值
                end -- 结束额外伤害分支
            end -- 结束回退分支
            if fixup_hp then -- 若存在修正值
                table.insert(damage_fixup_queue, {u = tgt, hp = fixup_hp}) -- 加入修正队列
                if not damage_fixup_timer then -- 若定时器未启动则启动
                    damage_fixup_timer = CJ.CreateTimer() -- 创建定时器
                    CJ.TimerStart(damage_fixup_timer, 0.00, false, process_damage_fixups) -- 0秒回调，统一处理修正
                end -- 结束定时器启动分支
            end -- 结束修正队列加入分支
        end -- 结束事件伤害修改分支
        do -- 命中回蓝与受击反伤应用块（在最终伤害确定后执行）
            local rs = ensure_sources(src) -- 获取攻击者记录（读取命中回蓝来源）
            local hit_mp = sum_sources(rs.sources.hitmp) -- 计算攻击者“命中回蓝”总和
            if hit_mp and hit_mp > 0 and not dodged and final_damage > 0.0 then -- 仅在命中且最终伤害为正时回蓝
                local curM = CJ.GetUnitState(src, CJ.UNIT_STATE_MANA) or 0.0 -- 读取攻击者当前魔法
                local maxM = CJ.GetUnitState(src, CJ.UNIT_STATE_MAX_MANA) or 0.0 -- 读取攻击者最大魔法
                local toM = curM + hit_mp -- 计算回蓝后的魔法值
                if toM > maxM then toM = maxM end -- 不超过最大魔法
                CJ.SetUnitState(src, CJ.UNIT_STATE_MANA, toM) -- 应用回蓝
            end -- 结束命中回蓝分支
            local rt = ensure_sources(tgt) -- 获取受击者记录（读取反伤来源）
            local thp = math.max(0, math.min(100, sum_sources(rt.sources.thorns))) -- 计算受击者“反伤%”（裁剪0~100）
            if thp and thp > 0 and not dodged and final_damage > 0.0 then -- 仅在命中且最终伤害为正时反伤
                local thorn = final_damage * (thp / 100.0) -- 计算反伤伤害值
                local curS = CJ.GetUnitState(src, CJ.UNIT_STATE_LIFE) or 0.0 -- 读取攻击者当前生命
                local toS = curS - thorn -- 计算反伤后的生命值
                if toS < 0.0 then toS = 0.0 end -- 下限保护：不低于0
                CJ.SetUnitState(src, CJ.UNIT_STATE_LIFE, toS) -- 应用反伤扣血（直接改生命，避免递归伤害事件）
            end -- 结束反伤分支
        end -- 结束命中回蓝与反伤块
        local ratio = M.get_lifesteal(src) -- 查询攻击者的吸血比例（0~1）
        if ratio > 0.0 then -- 仅当存在吸血比例时执行
            local curS = CJ.GetUnitState(src, CJ.UNIT_STATE_LIFE) -- 读取攻击者当前生命
            local maxS = CJ.GetUnitState(src, CJ.UNIT_STATE_MAX_LIFE) -- 读取攻击者最大生命
            local healS = (dodged and 0.0 or final_damage) * ratio -- 计算应回复的生命（闪避则为0）
            local toS = curS + healS -- 计算回复后的生命
            if toS > maxS then toS = maxS end -- 限制不超过最大生命
            CJ.SetUnitState(src, CJ.UNIT_STATE_LIFE, toS) -- 设置攻击者当前生命，实现吸血效果
        end -- 结束吸血分支
    end) -- 结束伤害事件处理函数绑定
    M._dmg_trig = trig -- 保存触发器句柄到模块表，标记注册完成
end -- 结束register_damage_event函数定义

function M.init() -- 属性系统初始化入口：注册必要事件与定时器
    register_damage_event() -- 注册伤害事件，使暴击/闪避/吸血逻辑生效
    if not M._mr_timer then -- 仅当尚未创建定时器时执行，避免重复注册
        local t = CJ.CreateTimer() -- 创建一个循环定时器
        M._mr_timer = t -- 保存定时器句柄到模块表
        CJ.TimerStart(t, 1.00, true, function() -- 每1秒触发一次（true=循环）
            local keys = {} -- 收集所有ID以便排序（保证多端执行顺序一致，防止异步）
            for id in pairs(_mr_units) do table.insert(keys, id) end -- 收集当前注册单位ID
            table.sort(keys) -- 排序（确定性遍历）
            local invalid_ids = {} -- 待清理的无效单位ID列表
            for _, id in ipairs(keys) do -- 确定性顺序遍历
                local u = _mr_units[id] -- 读取单位
                if not u or CJ.GetUnitTypeId(u) == 0 or (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) <= 0.405 then -- 单位失效或死亡
                    if not u or CJ.GetUnitTypeId(u) == 0 then -- 仅当单位彻底移除/失效时清理记录
                        table.insert(invalid_ids, id) -- 加入清理列表
                    end -- 结束移除判断
                else -- 单位有效且存活
                    local r = ensure_sources(u) -- 获取单位记录
                    local per_sec = sum_sources(r.sources.mr) -- 计算该单位的每秒回蓝总和
                    if per_sec and per_sec > 0 then -- 仅当总和为正时进行恢复
                        local cur = CJ.GetUnitState(u, CJ.UNIT_STATE_MANA) or 0.0 -- 当前魔法值
                        local max = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_MANA) or 0.0 -- 最大魔法值
                        local to = cur + per_sec -- 计算恢复后的目标魔法值
                        if to > max then to = max end -- 不超过最大魔法值
                        CJ.SetUnitState(u, CJ.UNIT_STATE_MANA, to) -- 应用恢复后的魔法值
                    end -- 结束回蓝应用分支
                end -- 结束单位有效性分支
            end -- 结束单位遍历
            for _, id in ipairs(invalid_ids) do -- 集中清理无效单位
                _mr_units[id] = nil -- 从集合移除单位
                if rec[id] then rec[id] = nil end -- 同时清理属性记录，防止内存泄漏
            end -- 结束清理遍历

            local hkeys = {} -- 收集“回血集合”ID以便排序（保证多端一致）
            for id in pairs(_hr_units) do table.insert(hkeys, id) end -- 收集当前注册单位ID（回血）
            table.sort(hkeys) -- 排序（确定性遍历）
            local invalid_hids = {} -- 待清理的无效单位ID列表（回血）
            for _, id in ipairs(hkeys) do -- 确定性顺序遍历（回血）
                local u = _hr_units[id] -- 读取单位（回血）
                if not u or CJ.GetUnitTypeId(u) == 0 or (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0) <= 0.405 then -- 单位失效或死亡
                    if not u or CJ.GetUnitTypeId(u) == 0 then -- 仅当单位彻底移除/失效时清理记录
                        table.insert(invalid_hids, id) -- 加入清理列表（回血）
                    end -- 结束移除判断
                else -- 单位有效且存活
                    local r = ensure_sources(u) -- 获取单位记录
                    local per_sec = sum_sources(r.sources.hr) -- 计算该单位的每秒回血总和
                    if per_sec and per_sec > 0 then -- 仅当总和为正时进行恢复
                        local cur = CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0 -- 当前生命值
                        local max = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_LIFE) or 0.0 -- 最大生命值
                        local to = cur + per_sec -- 计算恢复后的目标生命值
                        if to > max then to = max end -- 不超过最大生命值
                        CJ.SetUnitState(u, CJ.UNIT_STATE_LIFE, to) -- 应用恢复后的生命值
                    end -- 结束回血应用分支
                end -- 结束单位有效性分支
            end -- 结束单位遍历（回血）
            for _, id in ipairs(invalid_hids) do -- 集中清理无效单位（回血）
                _hr_units[id] = nil -- 从集合移除单位（回血）
            end -- 结束清理遍历（回血）
        end) -- 结束定时器启动
    end -- 结束定时器创建分支

    if not M._kill_trig then -- 若尚未注册击杀事件触发器
        local kt = CJ.CreateTrigger() -- 创建击杀事件触发器
        if require("blizzard") and require("blizzard").TriggerRegisterAnyUnitEventBJ then -- 若可用BJ封装的全局死亡注册
            require("blizzard").TriggerRegisterAnyUnitEventBJ(kt, CJ.EVENT_PLAYER_UNIT_DEATH) -- 为所有单位注册“死亡”事件（BJ）
        else -- 回退方案：为每个玩家分别注册死亡事件
            for i = 0, 15 do CJ.TriggerRegisterPlayerUnitEvent(kt, CJ.Player(i), CJ.EVENT_PLAYER_UNIT_DEATH, nil) end -- 为每个玩家注册
        end -- 结束注册分支
        CJ.TriggerAddAction(kt, function() -- 绑定死亡事件处理函数
            local killer = (CJ.GetKillingUnit and CJ.GetKillingUnit()) or nil -- 读取击杀单位（若接口不可用则nil）
            if not killer then return end -- 无击杀者直接返回
            local r = ensure_sources(killer) -- 获取击杀者记录
            local add = sum_sources(r.sources.killmp) -- 计算“击杀回蓝”总和
            if add and add > 0 then -- 仅当存在正回蓝时应用
                local cur = CJ.GetUnitState(killer, CJ.UNIT_STATE_MANA) or 0.0 -- 当前魔法值
                local max = CJ.GetUnitState(killer, CJ.UNIT_STATE_MAX_MANA) or 0.0 -- 最大魔法值
                local to = cur + add -- 计算回蓝后的魔法值
                if to > max then to = max end -- 不超过最大魔法
                CJ.SetUnitState(killer, CJ.UNIT_STATE_MANA, to) -- 应用回蓝
            end -- 结束击杀回蓝分支
        end) -- 结束事件绑定
        M._kill_trig = kt -- 保存触发器句柄到模块表
    end -- 结束击杀事件注册分支
end -- 结束init接口

function M.set_move_speed(u, value) -- 公开接口：移动速度（绝对设置，单位：数值）
    if not u or value == nil then return end -- 入参校验
    local v = math.floor(value or 0) -- 将目标速度向下取整为整数
    if CJ.SetUnitMoveSpeed then -- 若支持原生设置移动速度接口
        CJ.SetUnitMoveSpeed(u, v) -- 调用原生接口直接设置单位当前移动速度为目标值
    end -- 若环境不支持则静默跳过（兼容）
    local r = get_rec(u) -- 获取单位记录表
    r.move_speed_now = v -- 在记录中写入当前移动速度（由本系统设置的值）
end -- 结束set_move_speed接口

function M.get_default_move_speed(u) -- 公开接口：读取单位默认移动速度（若接口不可用则返回常见默认270）
    if not u then return 270 end -- 入参校验
    if CJ.GetUnitDefaultMoveSpeed then -- 若支持读取默认移动速度接口
        local d = CJ.GetUnitDefaultMoveSpeed(u) -- 读取单位默认移动速度
        if type(d) == "number" and d > 0 then return math.floor(d) end -- 若读到有效正数则向下取整后返回
    end -- 结束接口存在分支
    return 270 -- 环境不支持或读到异常值时返回兜底270
end -- 结束get_default_move_speed接口

function M.add_move_speed_percent(u, percent) -- 公开接口：按百分比增加当前移动速度（不改默认值），立即生效
    if not u or percent == nil then return end -- 入参校验
    local base = CJ.GetUnitMoveSpeed and CJ.GetUnitMoveSpeed(u) or M.get_default_move_speed(u) -- 读取当前速度（若不可用则取默认值）
    local p = tonumber(percent) or 0 -- 解析传入的百分比
    local target = math.floor(base * (1.0 + p / 100.0)) -- 计算提升后的目标速度（向下取整）
    M.set_move_speed(u, target) -- 通过统一接口写入目标速度
end -- 结束add_move_speed_percent接口

function M.set_move_speed_delta_by_source(u, source, delta) -- 公开接口（按来源叠加）：设置“移速点数增量”
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.ms[key] = math.floor(delta or 0) -- 写入该来源的移速点数增量（整数）
    local sum_delta = sum_sources(r.sources.ms) -- 计算所有来源的移速点数总增量
    local base = M.get_default_move_speed(u) -- 读取单位默认移速作为基准
    M.set_move_speed(u, math.floor(base + sum_delta)) -- 将当前移速设置为“默认+总增量”（保持绝对设定语义）
end -- 结束set_move_speed_delta_by_source接口

function M.get_default_attack_range(u) -- 公开接口：读取单位默认攻击距离（若接口不可用则返回常见默认600）
    if not u then return 600 end -- 入参校验
    if CJ.GetUnitDefaultAcquireRange then -- 若支持读取默认攻击距离接口
        local d = CJ.GetUnitDefaultAcquireRange(u) -- 读取单位默认攻击距离
        if type(d) == "number" and d > 0 then return math.floor(d) end -- 若读到有效正数则向下取整后返回
    end -- 结束接口存在分支
    return 600 -- 环境不支持或读到异常值时返回兜底600
end -- 结束get_default_attack_range接口

function M.get_attack_range(u) -- 公开接口：读取单位当前攻击距离（若接口不可用则返回默认）
    if not u then return 600 end -- 入参校验
    if CJ.GetUnitAcquireRange then -- 若支持读取当前攻击距离接口
        local r = CJ.GetUnitAcquireRange(u) -- 读取单位当前攻击距离
        if type(r) == "number" and r > 0 then return math.floor(r) end -- 若读到有效正数则向下取整后返回
    end -- 结束接口存在分支
    return M.get_default_attack_range(u) -- 回退到默认攻击距离读取
end -- 结束get_attack_range接口

function M.set_attack_range(u, value) -- 公开接口：设置单位当前攻击距离（绝对设置：点数）
    if not u or value == nil then return end -- 入参校验
    local v = math.floor(value or 0) -- 将目标攻击距离向下取整
    if v < 100 then v = 100 end -- 下限保护：至少100（避免过近导致异常）
    if CJ.SetUnitAcquireRange then CJ.SetUnitAcquireRange(u, v) end -- 若支持原生接口则直接设置
    get_rec(u).attack_range_now = v -- 在记录中写入当前攻击距离（由本系统设置的值）
end -- 结束set_attack_range接口

function M.set_attack_range_delta_by_source(u, source, delta) -- 公开接口（按来源叠加）：设置“攻击距离点数增量”
    if not u or source == nil or delta == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.range[key] = math.floor(delta or 0) -- 写入该来源的攻击距离点数增量（整数）
    local sum_delta = sum_sources(r.sources.range) -- 计算所有来源的攻击距离点数总增量
    local base = M.get_default_attack_range(u) -- 读取单位默认攻击距离作为基准
    M.set_attack_range(u, math.floor(base + sum_delta)) -- 将当前攻击距离设置为“默认+总增量”（保持绝对设定语义）
end -- 结束set_attack_range_delta_by_source接口

function M.get_critical_ratio(u) -- 公开接口：读取单位当前“暴击比例（0~1）”
    if not u then return 0.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.crit_ratio or 0.0 -- 返回记录中的暴击比例（默认0）
end -- 结束get_critical_ratio接口

function M.set_critical_multiplier(u, mult) -- 公开接口：设置单位“暴击伤害倍数”（默认2.0）
    if not u or mult == nil then return end -- 入参校验
    local m = tonumber(mult) or 2.0 -- 解析倍数
    if m < 1.0 then m = 1.0 end -- 下限保护：至少1.0
    if m > 10.0 then m = 10.0 end -- 上限保护：最多10.0
    get_rec(u).crit_mult = m -- 写入记录的“暴击倍数”
end -- 结束set_critical_multiplier接口

function M.get_critical_multiplier(u) -- 公开接口：读取单位“暴击伤害倍数”（默认2.0）
    if not u then return 2.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.crit_mult or 2.0 -- 返回当前倍数（默认2.0）
end -- 结束get_critical_multiplier接口

function M.set_critical_damage_percent_by_source(u, source, percent) -- 公开接口（按来源叠加）：设置“暴击伤害额外加成%”（在基础倍数上增加的百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验：单位/来源/值缺失时直接返回
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在（其中包含“暴击伤害额外加成%”来源表）
    local key = tostring(source) -- 规范化来源键为字符串（避免表键混乱）
    local p = math.max(0, math.min(100, math.floor(percent or 0))) -- 将传入百分比裁剪到0~100并向下取整（防御性处理）
    r.sources.cdm[key] = p -- 写入该来源的“暴击伤害额外加成%”（整数）
    local totalp = sum_sources(r.sources.cdm) -- 计算所有来源的“暴击伤害额外加成%”总和（整数）
    local base_mult = 2.0 -- 定义基础暴击伤害倍数（默认2.0，即额外伤害+100%）
    local add_mult = (totalp or 0) / 100.0 -- 将“额外加成%”转换为“额外倍数”（如50% -> +0.5倍）
    local target_mult = base_mult + add_mult -- 计算目标暴击倍数：基础倍数 + 额外倍数
    if target_mult < 1.0 then target_mult = 1.0 end -- 下限保护：至少1.0倍（不低于普通伤害）
    if target_mult > 10.0 then target_mult = 10.0 end -- 上限保护：最多10.0倍（避免数值爆炸）
    M.set_critical_multiplier(u, target_mult) -- 应用目标暴击伤害倍数到单位（绝对设置）
end -- 结束set_critical_damage_percent_by_source接口

function M.set_dodge_chance_by_source(u, source, percent) -- 公开接口：闪避几率（绝对设置，单位：百分比）
    if not u or source == nil or percent == nil then return end -- 入参校验
    local r = ensure_sources(u) -- 获取单位记录并确保sources存在
    local key = tostring(source) -- 规范化来源键
    r.sources.dodge[key] = math.floor(percent or 0) -- 写入该来源闪避百分比（整数）
    local total = sum_sources(r.sources.dodge) -- 计算所有来源的闪避总和
    local now = math.max(0, math.min(100, math.floor(total))) -- 将总和裁剪到0~100范围
    r.dodge_chance = now -- 更新记录中的“闪避总和（裁剪后）”
    r.dodge_ratio = (now or 0) / 100.0 -- 记录“闪避比例（0~1）”，供事件系统使用
end -- 结束set_dodge_chance_by_source接口

function M.set_dodge_chance(u, percent) -- 兼容旧接口：绝对设置闪避%（重定向到来源“legacy”）
    if not u or percent == nil then return end -- 入参校验
    M.set_dodge_chance_by_source(u, "legacy", percent) -- 调用按来源接口
end -- 结束set_dodge_chance接口

function M.get_dodge_ratio(u) -- 公开接口：读取单位当前“闪避比例（0~1）”
    if not u then return 0.0 end -- 入参校验
    local r = get_rec(u) -- 获取单位记录
    return r.dodge_ratio or 0.0 -- 返回记录中的闪避比例（默认0）
end -- 结束get_dodge_ratio接口

function M.set_life_current(u, target) -- 公开接口：设置单位当前生命值（绝对设置）
    if not u or target == nil then return end
    CJ.SetUnitState(u, CJ.UNIT_STATE_LIFE, target)
end

return M -- 返回模块主表，供外部脚本require后调用属性系统接口
