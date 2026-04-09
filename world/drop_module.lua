local CJ = require "jass.common" -- 引入JASS通用接口库（用于单位/物品创建与事件注册）
local BJ = require "blizzard" -- 引入Blizzard封装库（用于快捷事件注册）

local M = {} -- 定义模块导出表（掉落模块对外提供函数）

local function fourcc(s) -- 将四字符ID转换为整数（FourCC），用于CreateItem/CreateUnit等原生接口
    if type(s) == "number" then return s end -- 若已为整数则直接返回
    local b1, b2, b3, b4 = string.byte(s, 1, 4) -- 读取四字符的字节值（按顺序）
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4 -- 组合为整数返回
end -- 结束FourCC工具函数

local CURRENT_DIFFICULTY = 1 -- 当前难度（1~6），用于木材生成概率等系统（默认1）

function M.SetDifficulty(level) -- 设置当前难度（供外部在难度选择后调用）
    if type(level) == "number" then -- 防御性：必须为数字
        CURRENT_DIFFICULTY = math.max(1, math.min(6, math.floor(level))) -- 夹取到1~6的整数
    end -- 结束数值校验
end -- 结束难度设置函数

local BOSS_DROP = { -- 妖兽Boss掉落表（按单位原始ID映射至掉落物与数量）
    [fourcc('Umo1')] = { item = fourcc('Ixe1'), count = 3 }, -- 一阶：一阶兽血×3
    [fourcc('Umo2')] = { item = fourcc('Ixe2'), count = 3 }, -- 二阶：二阶灵兽血×3
    [fourcc('Umo3')] = { item = fourcc('Ixe3'), count = 3 }, -- 三阶：三阶妖血×3
    [fourcc('Umo4')] = { item = fourcc('Ixe4'), count = 3 }, -- 四阶：四阶大妖精血×3
    [fourcc('Umo5')] = { item = fourcc('Ixe5'), count = 3 }, -- 五阶：五阶神兽精血×3
    [fourcc('Umo6')] = { item = fourcc('Ixe6'), count = 3 }, -- 六阶：六阶本命精血×3
} -- 结束Boss掉落配置

local WOOD_DROP = { -- 神木单位掉落表（按单位原始ID映射至对应木材×1）
    [fourcc('Uwd1')] = { item = fourcc('Ipm1'), count = 1 }, -- 一阶：梧桐木×1
    [fourcc('Uwd2')] = { item = fourcc('Ipm2'), count = 1 }, -- 二阶：沉阴木×1
    [fourcc('Uwd3')] = { item = fourcc('Ipm3'), count = 1 }, -- 三阶：雷击木×1
    [fourcc('Uwd4')] = { item = fourcc('Ipm4'), count = 1 }, -- 四阶：养魂木×1
    [fourcc('Uwd5')] = { item = fourcc('Ipm5'), count = 1 }, -- 五阶：建木×1
    [fourcc('Uwd6')] = { item = fourcc('Ipm6'), count = 1 }, -- 六阶：扶桑木×1
} -- 结束神木掉落配置

local ORE_BASE = { -- 朱砂矿基础与额外掉落规则（按簇类型）
    [fourcc('Uor1')] = { base = 10, min_mul = 1.0, max_mul = 2.0 }, -- 微末：基础10，生命倍率1.0~2.0
    [fourcc('Uor2')] = { base = 10, min_mul = 2.1, max_mul = 3.0 }, -- 初成：基础10，生命倍率2.1~3.0
    [fourcc('Uor3')] = { base = 10, min_mul = 3.1, max_mul = 4.0 }, -- 成熟：基础10，生命倍率3.1~4.0
    [fourcc('Uor4')] = { base = 10, min_mul = 4.1, max_mul = 5.0 }, -- 丰饶：基础10，生命倍率4.1~5.0
    [fourcc('Uor5')] = { base = 10, min_mul = 5.1, max_mul = 6.0 }, -- 天蕴：基础10，生命倍率5.1~6.0
} -- 结束矿簇掉落配置

local ITEM_ZUSHA_FEN = fourcc('Izsf') -- 朱砂粉物品类型ID（已在物品.txt中定义）

local function drop_item_multi(item_id, x, y, count) -- 在坐标(x,y)掉落指定物品若干个（逐一创建，支持叠加物品另行处理）
    for i = 1, math.max(1, count or 1) do -- 循环创建指定数量的物品实例（最少1个）
        CJ.CreateItem(item_id, x, y) -- 原地创建物品（由引擎负责地面堆叠显示）
    end -- 结束循环
end -- 结束多物品掉落函数

function M.HandleDrop(u) -- 掉落处理：根据单位原始ID匹配掉落规则
    if not u or CJ.GetWidgetLife(u) > 0 then return end -- 防御性：单位存在且已死亡
    local tid = CJ.GetUnitTypeId(u) -- 读取单位类型ID（整数FourCC）
    local x = CJ.GetUnitX(u) -- 读取单位X坐标
    local y = CJ.GetUnitY(u) -- 读取单位Y坐标
    local boss = BOSS_DROP[tid] -- 查询是否为Boss掉落
    if boss then -- 若匹配Boss掉落规则
        drop_item_multi(boss.item, x, y, boss.count) -- 按数量掉落指定血材
        return -- 结束Boss掉落处理
    end -- 结束Boss分支
    local wood = WOOD_DROP[tid] -- 查询是否为神木掉落
    if wood then -- 若匹配神木掉落规则
        drop_item_multi(wood.item, x, y, wood.count) -- 掉落对应木材×1
        return -- 结束神木掉落处理
    end -- 结束神木分支
    local ore = ORE_BASE[tid] -- 查询是否为朱砂矿簇
    if ore then -- 若匹配矿簇规则
        local max_life = CJ.GetUnitState(u, CJ.UNIT_STATE_MAX_LIFE) or 1000 -- 读取最大生命（默认1000）
        local extra = math.floor((max_life or 1000) / 100) -- 计算额外掉落（每100生命+1）
        local total = (ore.base or 10) + extra -- 合计掉落数量（基础+额外）
        drop_item_multi(ITEM_ZUSHA_FEN, x, y, total) -- 掉落朱砂粉合计数量
        return -- 结束矿簇掉落处理
    end -- 结束矿簇分支
end -- 结束统一掉落处理函数

local death_trig = CJ.CreateTrigger() -- 创建死亡事件触发器（全局，仅注册一次）
BJ.TriggerRegisterAnyUnitEventBJ(death_trig, CJ.EVENT_PLAYER_UNIT_DEATH) -- 注册“任意单位死亡”事件
CJ.TriggerAddAction(death_trig, function() -- 绑定死亡事件回调（匿名函数定义）
    local u = CJ.GetTriggerUnit() -- 读取事件触发单位（死亡单位）
    M.HandleDrop(u) -- 调用统一掉落处理逻辑（按单位类型识别对应掉落）
end) -- 结束事件绑定

function M.GetWoodProbabilities() -- 返回各难度对应的神木生成概率建议（供刷新模块参考）
    local probs = { -- 定义建议概率表（按你的策划要求配置）
        [1] = { [1]=8,  [2]=2,  [3]=1,  [4]=0,  [5]=0,  [6]=0 }, -- 难度1：一阶8%，二阶2%，其余稀少/不出现
        [2] = { [1]=6,  [2]=3,  [3]=2,  [4]=1,  [5]=0,  [6]=0 }, -- 难度2：略提升三/四阶出现
        [3] = { [1]=4,  [2]=4,  [3]=3,  [4]=2,  [5]=1,  [6]=0 }, -- 难度3：均衡向中阶过渡
        [4] = { [1]=2,  [2]=3,  [3]=4,  [4]=4,  [5]=3,  [6]=1 }, -- 难度4：四/五阶权重显著提高
        [5] = { [1]=1,  [2]=2,  [3]=3,  [4]=5,  [5]=4,  [6]=3 }, -- 难度5：五阶为主，兼顾四/六阶
        [6] = { [1]=1,  [2]=2,  [3]=5,  [4]=15, [5]=30, [6]=20 }, -- 难度6：高阶集中爆发（与策划给出的权重一致）
    } -- 结束概率表定义
    return probs[CURRENT_DIFFICULTY] or probs[1] -- 返回当前难度下的概率分布（未设置则回退难度1）
end -- 结束概率查询函数

return M -- 返回模块导出表（供其他模块require并调用）
