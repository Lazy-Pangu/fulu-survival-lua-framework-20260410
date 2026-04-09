local M = {} -- 定义导出表（符纸配置模块）

M.tiers = { -- 定义各阶位符纸的配置表（数据驱动）
    [1] = { maxMana = 100, maxAffix = 1 }, -- 1阶符纸：灵力上限100，最大词条1
    [2] = { maxMana = 300, maxAffix = 2 }, -- 2阶符纸：灵力上限300，最大词条2
    [3] = { maxMana = 500, maxAffix = 3 }, -- 3阶符纸：灵力上限500，最大词条3
    [4] = { maxMana = 700, maxAffix = 4 }, -- 4阶符纸：灵力上限700，最大词条4
    [5] = { maxMana = 900, maxAffix = 5 }, -- 5阶符纸：灵力上限900，最大词条5
    [6] = { maxMana = 1100, maxAffix = 6 }, -- 6阶符纸：灵力上限1100，最大词条6
} -- 结束tiers表定义

function M.get(tier) -- 定义接口：根据阶位返回符纸配置（若越界则回退1阶）
    tier = tonumber(tier) or 1 -- 将入参转为数值，默认1阶
    local conf = M.tiers[tier] -- 读取对应阶位的配置表
    if conf then return conf end -- 若存在则返回该配置
    return M.tiers[1] -- 若不存在则回退至1阶配置
end -- 结束get接口定义

return M -- 返回模块导出表
