local M = {} -- 定义导出表（朱砂配置模块）

M.tiers = { -- 定义各阶位朱砂的配置表（数据驱动）
    [1] = { maxGrams = 100, powerMul = 0.5 }, -- 1阶朱砂：满值100g，增幅系数0.5（最终倍率=1+系数）
    [2] = { maxGrams = 300, powerMul = 1.7 }, -- 2阶朱砂：满值300g，增幅系数1.7
    [3] = { maxGrams = 500, powerMul = 2.9 }, -- 3阶朱砂：满值500g，增幅系数2.9
    [4] = { maxGrams = 700, powerMul = 4.1 }, -- 4阶朱砂：满值700g，增幅系数4.1
    [5] = { maxGrams = 900, powerMul = 5.3 }, -- 5阶朱砂：满值900g，增幅系数5.3
    [6] = { maxGrams = 1100, powerMul = 6.5 }, -- 6阶朱砂：满值1100g，增幅系数6.5
} -- 结束tiers表定义

function M.get(tier) -- 定义接口：根据阶位返回朱砂配置（若越界则回退1阶）
    tier = tonumber(tier) or 1 -- 将入参转为数值，默认1阶
    local conf = M.tiers[tier] -- 读取对应阶位的配置表
    if conf then return conf end -- 若存在则返回该配置
    return M.tiers[1] -- 若不存在则回退至1阶配置
end -- 结束get接口定义

function M.getMaxGrams(tier) -- 定义接口：根据阶位返回朱砂最大克数
    local conf = M.get(tier) -- 读取阶位配置
    return conf.maxGrams -- 返回满值克数
end -- 结束getMaxGrams接口定义

function M.getPowerMul(tier) -- 定义接口：根据阶位返回威力增幅系数
    local conf = M.get(tier) -- 读取阶位配置
    return conf.powerMul -- 返回增幅系数（最终倍率=1+系数）
end -- 结束getPowerMul接口定义

return M -- 返回模块导出表
