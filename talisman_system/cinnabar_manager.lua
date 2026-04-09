local jass = require 'jass.common' -- 引入JASS通用库（用于玩家/单位/物品操作）
local japi = require 'jass.japi' -- 引入JAPI扩展库（用于读取物编字段）
local CinnabarConfig = require 'talisman_system.cinnabar_config' -- 引入朱砂配置模块（提供满值与增幅）

local M = {} -- 定义模块导出表

local function id2str(id) -- 定义辅助函数：整数ID转四字符字符串
    local s = '' -- 初始化结果字符串为空
    for i = 1, 4 do -- 循环四次分别处理四字节
        local c = id % 256 -- 取低8位作为当前字符编码
        s = string.char(c) .. s -- 将该字符拼接到结果字符串前部
        id = math.floor(id / 256) -- 整数右移8位（除以256）
    end -- 结束循环
    return s -- 返回转换后的四字符字符串
end -- 结束辅助函数定义

local function is_cinnabar_type(typeId) -- 定义辅助函数：判定类型ID是否为朱砂
    local sid = id2str(typeId) -- 将类型ID转换为四字符字符串
    return sid:match('^Izs%d') ~= nil -- 使用模式匹配判断前缀Izs+数字（1~6阶）
end -- 结束类型判定函数定义

local function ensure_runtime(item) -- 定义辅助函数：为朱砂实例建立运行时数据（含总量/余量/增幅）
    local typeId = jass.GetItemTypeId(item) -- 读取物品类型ID（整数FourCC）
    if not is_cinnabar_type(typeId) then return nil end -- 若非朱砂则直接返回nil
    local tier = tonumber(id2str(typeId):match('^Izs(%d)')) or 1 -- 基于ID前缀提取阶位数字（默认1阶）
    local cfgMax = CinnabarConfig.getMaxGrams(tier) -- 读取满值克数（配置驱动）
    local cfgAmp = CinnabarConfig.getPowerMul(tier) -- 读取增幅系数（配置驱动）
    local ok, ItemRuntime = pcall(require, 'item_runtime') -- 尝试引入物品运行时模块（存储键值）
    if not ok or not ItemRuntime then return { grams_total = cfgMax, grams_left = cfgMax, amp = cfgAmp, tier = tier } end -- 若无法引入运行时模块，则返回基于配置的默认结构
    ItemRuntime.Init(item) -- 调用初始化以确保分类子表与旧键兼容字段存在
    local ct = ItemRuntime.GetCinnabarTable(item) -- 读取朱砂分类子表（优先新结构）
    if ct then -- 若分类子表存在
        if not ct.grams_total then ct.grams_total = ct.grams_max or cfgMax end -- 确保总量字段存在（优先使用grams_max）
        if not ct.grams_left then ct.grams_left = ct.grams_total end -- 若缺失余量则回填为总量（防御初始化缺失）
        if not ct.amplify then ct.amplify = cfgAmp end -- 若缺失增幅则回填配置值
        return { grams_total = ct.grams_total, grams_left = ct.grams_left, amp = ct.amplify, tier = ct.tier or tier } -- 返回标准化结构
    end -- 结束子表存在分支
    local left = ItemRuntime.Get(item, 'grams_left') or cfgMax -- 从旧键或配置读取余量
    local total = ItemRuntime.Get(item, 'grams_total') or cfgMax -- 从旧键或配置读取总量
    local amp = ItemRuntime.Get(item, 'amplify') or cfgAmp -- 从旧键或配置读取增幅
    return { grams_total = total, grams_left = left, amp = amp, tier = tier } -- 返回标准结构（兼容旧键）
end -- 结束运行时确保函数定义

function M.get_runtime(item) -- 定义接口：读取朱砂实例的运行时数据（总量/余量/增幅/阶位）
    return ensure_runtime(item) -- 调用内部函数并返回标准化结构
end -- 结束get_runtime接口定义

local function update_runtime(item, runtime) -- 定义辅助函数：将运行时数据写回实例（不修改物编，只写入Lua侧）
    local ok, ItemRuntime = pcall(require, 'item_runtime') -- 尝试引入物品运行时模块
    if not ok or not ItemRuntime then return end -- 若不可用则直接返回
    ItemRuntime.Init(item) -- 确保运行时表存在
    ItemRuntime.Set(item, 'grams_left', runtime.grams_left) -- 写回“当前剩余克数”
    ItemRuntime.Set(item, 'grams_total', runtime.grams_total) -- 写回“总克数”
    ItemRuntime.Set(item, 'amplify', runtime.amp) -- 写回“增幅系数”（供显示与计算）
end -- 结束写回函数定义

local function find_in_hero_by_handle(player, handleId) -- 定义辅助函数：在英雄背包中按句柄ID定位实例
    if not handleId or handleId == 0 then return nil end -- 防御：句柄ID必须有效
    local hero = nil -- 初始化英雄句柄
    local g = jass.CreateGroup() -- 创建单位组用于枚举该玩家单位
    jass.GroupEnumUnitsOfPlayer(g, player, nil) -- 将该玩家单位枚举加入组
    while true do -- 开始遍历单位组
        local u = jass.FirstOfGroup(g) -- 取出组内第一个单位句柄
        if not u then break end -- 若为空则结束遍历
        if jass.IsUnitType(u, jass.UNIT_TYPE_HERO) and jass.GetUnitState(u, jass.UNIT_STATE_LIFE) > 0 then hero = u break end -- 若为存活英雄则记录并结束遍历
        jass.GroupRemoveUnit(g, u) -- 将该单位从组中移除（避免死循环）
    end -- 结束单位组遍历
    jass.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源）
    if not hero then return nil end -- 若未找到英雄则直接返回nil
    local size = jass.UnitInventorySize(hero) -- 读取英雄背包容量（通常为6格）
    for i = 0, size - 1 do -- 遍历英雄背包所有格位
        local it = jass.UnitItemInSlot(hero, i) -- 读取该格位的物品句柄
        if it and it ~= 0 and jass.GetHandleId(it) == handleId then return it end -- 若句柄ID匹配则返回该实例
    end -- 结束格位遍历
    return nil -- 未在英雄背包命中则返回nil
end -- 结束英雄查找函数定义

local function find_in_backpack_by_handle(player, handleId) -- 定义辅助函数：在自定义背包页中按句柄ID定位实例
    local ok, Backpack = pcall(require, 'ui.components.backpack') -- 尝试引入背包模块
    if not ok or not Backpack or type(Backpack.FindItemHandleByHandleId) ~= 'function' then return nil end -- 防御：接口必须存在
    return Backpack.FindItemHandleByHandleId(player, handleId) -- 调用背包模块接口进行定位并返回句柄
end -- 结束背包查找函数定义

function M.get_tooltip(item) -- 定义接口：生成朱砂的“名称/说明”文本（仅用于UI显示，不修改原生数据）
    local typeId = jass.GetItemTypeId(item) -- 读取物品类型ID
    if not is_cinnabar_type(typeId) then return nil, nil end -- 若非朱砂则返回nil
    local runtime = ensure_runtime(item) -- 确保并读取运行时数据（总量/余量/增幅）
    local name = '' -- 初始化名称为空字符串
    local desc = '' -- 初始化说明为空字符串
    local okn, varn = pcall(jass.GetItemName, item) -- 尝试读取实例名
    name = tostring((okn and varn) or '') -- 将读取结果转为字符串（失败则为空）
    if name == '' and japi and japi.EXGetItemDataString then -- 若实例名为空且支持EX接口
        local okk, vvk = pcall(japi.EXGetItemDataString, typeId, 4) -- 读取物编“Name”
        if okk and vvk then name = tostring(vvk) end -- 若成功则使用物编名
    end -- 结束名称回退分支
    local LBL = "|cffffcc00" -- 标签颜色（金黄）
    local VAL = "|cff00ff00" -- 数值颜色（绿色）
    local lines = {} -- 构造说明文本的行数组
    lines[#lines+1] = LBL .. "朱砂（" .. tostring(runtime.tier or 1) .. "阶）|r" -- 第一行：朱砂阶位（高亮标签）
    lines[#lines+1] = LBL .. "剩余：|r" .. VAL .. tostring(math.max(0, tonumber(runtime.grams_left) or 0)) .. "g|r" -- 第二行：剩余克数（高亮数值）
    lines[#lines+1] = LBL .. "总量：|r" .. VAL .. tostring(math.max(0, tonumber(runtime.grams_total) or 0)) .. "g|r" -- 第三行：总克数（高亮数值）
    lines[#lines+1] = LBL .. "朱砂加成：|r" .. VAL .. string.format("%.1f倍", 1.0 + (tonumber(runtime.amp) or 0)) .. "|r" -- 第四行：增幅倍率（1+系数）
    desc = table.concat(lines, "\n") -- 拼接为说明字符串
    return name, desc -- 返回名称与说明文本（供UI显示）
end -- 结束tooltip生成接口定义

function M.deduct_by_handle(player, itemTypeId, grams, handleId) -- 定义接口：按句柄ID扣除朱砂余量（仅主机执行全局变更）
    grams = math.max(0, tonumber(grams) or 0) -- 将扣除量规范为非负整数
    if grams <= 0 then return 0 end -- 若扣除量为0则直接返回0
    local pid = jass.GetPlayerId(player) + 1 -- 计算玩家ID（1基）
    local hId = tonumber(handleId) or 0 -- 规范句柄ID（nil回退为0）
    print(string.format("|cffFFD700[CINNABAR]|r 扣除开始 pid=%d typeId=%d handleId=%d grams=%d", pid, tonumber(itemTypeId) or -1, hId, grams)) -- 打印扣除起点日志
    local it = find_in_hero_by_handle(player, hId) -- 先在英雄背包定位句柄
    if not it or it == 0 then -- 若英雄未命中
        it = find_in_backpack_by_handle(player, hId) -- 回退到背包页定位句柄
        if it and it ~= 0 then print(string.format("|cff80FFFF[CINNABAR]|r 命中背包页句柄 pid=%d handleId=%d", pid, hId)) end -- 打印命中日志
    else -- 英雄命中
        print(string.format("|cff80FFFF[CINNABAR]|r 命中英雄背包句柄 pid=%d handleId=%d", pid, hId)) -- 打印命中日志
    end -- 结束句柄定位分支
    if not it or it == 0 then -- 若仍未找到实例
        print(string.format("|cffff0000[CINNABAR]|r 未找到绑定句柄的朱砂实例 pid=%d typeId=%d handleId=%d，未扣=%d", pid, tonumber(itemTypeId) or -1, hId, grams)) -- 打印未命中日志
        return grams -- 返回全部未扣量
    end -- 结束未命中分支
    local hitType = jass.GetItemTypeId(it) -- 读取命中实例的类型ID
    if hitType ~= itemTypeId then -- 若类型不匹配
        print(string.format("|cffff0000[CINNABAR]|r 句柄类型不匹配 pid=%d handleId=%d 命中Type=%d 欲扣Type=%d，未扣=%d", pid, hId, hitType or -1, tonumber(itemTypeId) or -1, grams)) -- 打印类型不匹配日志
        return grams -- 返回未扣量
    end -- 结束类型不匹配分支
    local rt = ensure_runtime(it) -- 读取运行时数据（总量/余量/增幅）
    print(string.format("|cffFFD700[CINNABAR]|r 扣除前状态 pid=%d 满值=%d 当前剩余=%d 欲扣=%d", pid, rt.grams_total or 0, rt.grams_left or 0, grams)) -- 打印扣前状态
    local leftBefore = math.max(0, tonumber(rt.grams_left) or 0) -- 规范扣前余量
    local newLeft = math.max(0, leftBefore - grams) -- 计算扣后余量（不小于0）
    rt.grams_left = newLeft -- 写入扣后余量
    update_runtime(it, rt) -- 将运行时数据写回实例（Lua侧）
    do -- 执行一次UI刷新同步（服务器向各客户端广播，仅用于本地显示，不改变全局状态）
        local okSync, _ = pcall(function() -- 使用pcall防御JAPI异常，防止崩溃
            if japi and japi.DzSyncData then -- 防御性判断：确保同步接口可用
                local payload = string.format("%d|%d|%d|%d|%s|%d", -- 组装同步载荷：pid|handleId|gramsLeft|gramsTotal|amp|tier
                    pid, -- 玩家ID（1基），用于客户端过滤仅更新本地玩家显示
                    jass.GetHandleId(it), -- 目标朱砂实例的句柄ID（用于客户端定位具体实例）
                    tonumber(rt.grams_left) or 0, -- 扣后剩余克数（整数）
                    tonumber(rt.grams_total) or 0, -- 总克数（整数）
                    tostring(rt.amp or 0), -- 增幅系数字符串（浮点以字符串传输更稳）
                    tonumber(rt.tier) or 1 -- 阶位（整数，便于UI显示）
                ) -- 结束string.format组装
                japi.DzSyncData("CIN_REFRESH", payload) -- 服务器端广播同步数据（前缀CIN_REFRESH）
            end -- 结束接口可用判断
        end) -- 结束pcall包裹
    end -- 结束UI刷新同步发送作用域
    local unDeduct = math.max(0, grams - (leftBefore - newLeft)) -- 计算未扣量（剩余不足时>0）
    print(string.format("|cffFFD700[CINNABAR]|r 扣除完成 pid=%d 扣后剩余=%d 未扣=%d", pid, newLeft, unDeduct)) -- 打印扣后状态
    if newLeft <= 0 then -- 若余量归零
        print(string.format("|cffff6666[CINNABAR]|r 余量为0，删除实例 pid=%d", pid)) -- 打印删除动作
        local okB, Backpack = pcall(require, 'ui.components.backpack') -- 尝试加载背包模块
        local hid = jass.GetHandleId(it) -- 读取该实例句柄ID
        if okB and Backpack and type(Backpack.RemoveItemFromBackpackByHandle) == 'function' then -- 若提供按句柄删除接口
            local removed = Backpack.RemoveItemFromBackpackByHandle(player, hid) -- 在背包页中删除并清空映射
            if not removed then jass.RemoveItem(it) end -- 若未命中背包页则直接删除实例
        else -- 背包接口不可用
            jass.RemoveItem(it) -- 直接删除实例（同步全局变更）
        end -- 结束删除分支
    end -- 结束归零删除判断
    return unDeduct -- 返回未扣量（通常为0）
end -- 结束扣除接口定义

return M -- 返回模块导出表
