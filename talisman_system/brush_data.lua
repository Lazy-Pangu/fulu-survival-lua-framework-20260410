local CJ = require "jass.common" -- 引入JASS通用库（用于FourCC转换）

local function fourcc(s) -- 定义FourCC工具函数：将4字符原始ID转换为整数（兼容缺省情况）
    if CJ.FourCC and type(CJ.FourCC) == "function" then -- 若环境提供原生FourCC函数
        return CJ.FourCC(s) -- 直接调用原生FourCC完成转换
    end -- 结束原生FourCC分支
    local b1, b2, b3, b4 = string.byte(s, 1, 4) -- 逐字节读取字符串的前四个字符（按ASCII码）
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4 -- 组合为32位整数（高位在前）
end -- 结束fourcc工具函数定义

local M = {} -- 定义导出表（包含符笔与材料数据）

-- 通过循环生成1-6阶符笔定义，严格对齐“物品.txt”的四字符ID命名规则（Ifb1~Ifb6）
for i = 1, 6 do -- 遍历阶位1到6
    local id = fourcc('Ifb' .. i) -- 将四字符ID转换为整数（例如 Ifb1 -> FourCC）
    local name = i .. "阶符笔" -- 构造符笔名称（与物编保持一致的阶位命名）
    local stats = ({5, 10, 20, 40, 80, 150})[i] -- 按阶位定义三维加成（与旧版数值对齐）
    local save_rate = ({0.05, 0.10, 0.15, 0.20, 0.25, 0.35})[i] -- 定义朱砂节约率（阶位提升）
    local extra_rate = ({0.02, 0.05, 0.08, 0.12, 0.18, 0.25})[i] -- 定义额外词条概率（阶位提升）
    local perfect_rate = ({-0.12, -0.04, 0.012, 0.20, 0.28, 0.36})[i] -- 定义完美度加成（阶位提升）
    local icon = "fubi\\" .. i .. ".blp" -- 使用物编约定的图标路径（fubi\i.blp）
    M[i] = { id = id, name = name, tier = i, stats = stats, save_rate = save_rate, extra_rate = extra_rate, perfect_rate = perfect_rate, icon = icon } -- 写入符笔定义表项
end -- 结束符笔定义循环

-- 消耗品定义（符纸/朱砂），对齐“物品.txt”四字符ID命名：符纸 Ifz1~Ifz6，朱砂 Izs1~Izs6
M.MATERIALS = { -- 定义材料总表（按种类分组）
    PAPER = {}, -- 定义“符纸”列表（将按循环填充）
    CINNABAR = {}, -- 定义“朱砂”列表（将按循环填充）
} -- 结束材料总表定义

for i = 1, 6 do -- 遍历阶位1到6以生成符纸条目
    local id = fourcc('Ifz' .. i) -- 将四字符符纸ID转换为整数（Ifz1~Ifz6）
    local name = i .. "阶符纸" -- 构造符纸名称（与物编一致）
    local quality = ({10, 20, 30, 50, 70, 100})[i] -- 质量/容量指标（示意）
    local icon = "cailiao\\f" .. i .. ".blp" -- 图标路径：cailiao\f1.blp ~ f6.blp（与物编一致）
    table.insert(M.MATERIALS.PAPER, { id = id, name = name, tier = i, quality = quality, icon = icon }) -- 追加符纸定义条目
end -- 结束符纸定义循环

for i = 1, 6 do -- 遍历阶位1到6以生成朱砂条目
    local id = fourcc('Izs' .. i) -- 将四字符朱砂ID转换为整数（Izs1~Izs6）
    local name = i .. "阶朱砂" -- 构造朱砂名称（与物编一致）
    local quality = ({10, 20, 30, 50, 70, 100})[i] -- 质量/倍率示意值（用于排序/显示）
    local max_amt = 100 + (i - 1) * 200 -- 朱砂满值上限（单位g）：1阶100g，后续每阶+200g（与物编描述保持一致）
    local icon = "cailiao\\s" .. i .. ".blp" -- 图标路径：cailiao\s1.blp ~ s6.blp（与物编一致）
    table.insert(M.MATERIALS.CINNABAR, { id = id, name = name, tier = i, quality = quality, max_amt = max_amt, icon = icon }) -- 追加朱砂定义条目（包含满值上限）
end -- 结束朱砂定义循环

function M.getMaterialInfo(itemId) -- 定义函数getMaterialInfo：根据物品ID判断材料类型并返回定义信息
    for _, p in ipairs(M.MATERIALS.PAPER) do -- 遍历符纸定义列表
        if p.id == itemId then return "PAPER", p end -- 若ID匹配则返回类型"PAPER"与定义信息
    end -- 结束符纸遍历
    for _, c in ipairs(M.MATERIALS.CINNABAR) do -- 遍历朱砂定义列表
        if c.id == itemId then return "CINNABAR", c end -- 若ID匹配则返回类型"CINNABAR"与定义信息
    end -- 结束朱砂遍历
    return nil, nil -- 未识别则返回nil
end -- 结束函数getMaterialInfo定义

function M.getData(tier) -- 定义函数getData：根据阶位获取符笔定义（1-6）
    return M[tier] -- 直接返回对应阶位的表项
end -- 结束函数getData定义

function M.getByItemId(itemId) -- 定义函数getByItemId：根据物品ID获取符笔定义
    for k, v in pairs(M) do -- 遍历M表的所有键值（包含1-6阶定义）
        if type(v) == "table" and v.id == itemId then -- 若该值为表且ID匹配
            return v -- 返回符笔定义表项
        end -- 结束匹配判断
    end -- 结束遍历
    return nil -- 未找到则返回nil
end -- 结束函数getByItemId定义

return M -- 返回导出表（供其他模块引用符笔与材料定义）
