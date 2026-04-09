local jass = require 'jass.common' -- 引入JASS通用库（原生接口）
local ItemRuntime = require 'item_runtime' -- 引入物品运行时数据模块（用于存储与读取余量）
local CinnabarConfig = require 'talisman_system.cinnabar_config' -- 引入朱砂配置模块（数据驱动：满值与增幅）

local M = {} -- 定义导出表（材料系统模块）

local function id2str(id) -- 定义辅助函数：整数ID转四字符字符串
    local s = '' -- 初始化结果字符串为空
    for i = 1, 4 do -- 循环四次处理四个字节
        local c = id % 256 -- 取低8位作为当前字符编码
        s = string.char(c) .. s -- 将该字符拼接到结果字符串前部
        id = math.floor(id / 256) -- 整数右移8位（除以256）
    end -- 结束字节循环
    return s -- 返回转换后的四字符字符串
end -- 结束辅助函数id2str定义

function M.GetCinnabarTierByTypeId(itemTypeId) -- 定义函数：根据类型ID获取朱砂阶位
    local sid = id2str(itemTypeId) -- 将类型ID转为四字符字符串
    local t = sid:match('^Izs(%d)') -- 使用模式匹配提取阶位数字
    return t and tonumber(t) or nil -- 若匹配成功则返回数值阶位，否则返回nil
end -- 结束函数定义

function M.GetCinnabarMaxByTier(tier) -- 定义函数：根据阶位计算朱砂最大克数（数据驱动）
    return CinnabarConfig.getMaxGrams(tier) -- 调用配置模块返回满值克数
end -- 结束函数定义

local function find_hero(player) -- 定义内部函数：查找玩家的一个存活英雄单位
    local g = jass.CreateGroup() -- 创建单位组用于枚举
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 枚举该玩家的单位加入组
    local hero = nil -- 初始化英雄句柄为nil
    while true do -- 开始循环遍历单位组
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位
        if not u then break end -- 若为空则结束循环
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then -- 判断是否为存活英雄
            hero = u -- 记录该单位为英雄
            break -- 找到英雄后结束遍历
        end -- 结束类型与生命判断
        jass.GroupRemoveUnit(g, u) -- 从单位组移除该单位（避免死循环）
    end -- 结束遍历循环
    jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
    return hero -- 返回英雄句柄（若找不到则为nil）
end -- 结束内部函数定义

function M.FindCinnabarItem(player, itemTypeId) -- 定义函数：按类型ID在英雄背包中查找朱砂物品
    local hero = find_hero(player) -- 查找玩家英雄
    if not hero then return nil end -- 若未找到英雄则返回nil
    local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量
    for i = 0, size - 1 do -- 遍历背包格位
        local it = jass.UnitItemInSlot(hero, i) -- 读取指定格位物品
        if it and it ~= 0 and jass.GetItemTypeId(it) == itemTypeId then -- 校验并匹配类型ID
            return it -- 返回该物品实例句柄
        end -- 结束匹配分支
    end -- 结束背包遍历
    return nil -- 未找到则返回nil
end -- 结束函数定义

-- 内部辅助：按句柄ID在英雄背包中定位具体物品实例（若未找到返回nil）
local function find_item_by_handle(player, handleId)
    if not handleId or handleId == 0 then return nil end -- 防御性：句柄ID必须有效
    local hero = find_hero(player) -- 查找玩家英雄
    if not hero then return nil end -- 若未找到英雄则返回nil
    local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量
    for i = 0, size - 1 do -- 遍历背包格位
        local it = jass.UnitItemInSlot(hero, i) -- 读取指定格位物品
        if it and it ~= 0 and jass.GetHandleId(it) == handleId then -- 匹配句柄ID定位具体实例
            return it -- 返回该物品实例句柄
        end
    end
    return nil -- 未找到则返回nil
end

function M.DeductCinnabar(player, itemTypeId, grams, handleId) -- 定义函数：按句柄ID扣除朱砂余量（桥接到朱砂管理模块）
    local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一扣除逻辑）
    return CM.deduct_by_handle(player, itemTypeId, grams, handleId) -- 调用管理模块执行扣除并返回未扣量
end -- 结束函数定义

return M -- 返回导出表（供外部模块调用）
