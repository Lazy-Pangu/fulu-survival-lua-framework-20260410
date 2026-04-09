local CJ = require "jass.common" -- 引入JASS通用接口库，提供单位、物品、触发器、玩家资源操作等原生函数（所有影响全局状态的操作必须通过主机同步执行）
local japi = nil -- 声明japi变量用于承载扩展接口（如DzAPI/XAPI），有些环境可能不可用，故使用pcall安全加载
pcall(function() japi = require "jass.japi" end) -- 尝试安全加载japi扩展库（可能在非Dz平台不可用），失败时保持nil以避免运行时错误
local Telemetry = require "platform.telemetry"

local M = {} -- 定义模块导出表M（商店合成模块），用于统一初始化与对外接口（模块化封装，便于热更新）

-- 工具：FourCC字符串转整数（兼容多环境，优先使用CJ.FourCC，回退纯Lua实现）
local function id(s) -- 定义id工具函数：将四字符原始码字符串转换为整数类型ID（如"I201" -> 12298619249按位组合）
    if CJ.FourCC and type(CJ.FourCC) == "function" then -- 若jass.common提供FourCC函数（YDWE/Dz环境常见）
        return CJ.FourCC(s) -- 直接调用原生FourCC进行转换（跨端一致）
    end -- 结束原生FourCC分支
    -- 纯Lua回退：逐字节按位权合成32位整数（高位在前）
    return string.byte(s,1) * 256^3 + string.byte(s,2) * 256^2 + string.byte(s,3) * 256 + string.byte(s,4) -- 组合四个字节为唯一整数ID（确保在缺失FourCC时仍可用）
end -- 结束id工具函数定义

-- 工具：整数ID转四字符字符串（用于日志与匹配校验，保证跨端可读性）
local function id_str(n) -- 定义id_str工具函数：将整数类型ID还原为四字符原始码字符串（如12298619249 -> "I201"）
    local b1 = math.floor(n / 16777216) % 256 -- 计算第1字节（高位）
    local b2 = math.floor(n / 65536)   % 256 -- 计算第2字节
    local b3 = math.floor(n / 256)     % 256 -- 计算第3字节
    local b4 = n % 256                        -- 计算第4字节（低位）
    return string.char(b1, b2, b3, b4)        -- 组合为四字符字符串并返回（便于打印与调试）
end -- 结束id_str工具函数定义

-- 提示工具：向物品使用者所属玩家显示短消息（仅该玩家可见，纯表现异步但调用在主机侧触发器中执行）
local function notify_owner(unit, msg, dur) -- 定义notify_owner工具函数：在屏幕左下角显示消息dur秒（默认4秒）
    dur = dur or 4.0 -- 若未传入时长则默认4秒（避免过长占屏）
    local p = CJ.GetOwningPlayer(unit) -- 读取单位所属玩家句柄（用于消息定向）
    if p and CJ.DisplayTimedTextToPlayer then -- 若玩家有效且支持文字显示接口
        CJ.DisplayTimedTextToPlayer(p, 0.0, 0.0, dur, tostring(msg or "")) -- 在该玩家屏幕左下角显示消息文本（不改变游戏逻辑状态）
    end -- 结束玩家有效性判断
end -- 结束notify_owner工具函数定义

-- 费用配置：与物编保持一致（1~3阶消耗金币，4~6阶消耗木头；由主机统一扣除与返还，避免不同步）
local GOLD_COSTS   = { 1000, 5000, 10000, 20000, 40000, 80000 } -- 定义金币消耗数组：索引1~6对应阶位1~6（符纸/朱砂制作一致）
local LUMBER_COSTS = { 3, 6, 9, 12, 15, 20 }                    -- 定义木头消耗数组：索引1~6对应阶位1~6（符纸/朱砂制作一致）
local CINNABAR_POWDER_NEED = { 99, 199, 299, 499, 699, 999 } -- 定义朱砂粉消耗克数数组：制作1~6阶朱砂分别需要的粉末数量

-- 配方定义：将“制作符纸/制作朱砂”的道具ID映射为具体的材料扣除与产出逻辑（严格数据驱动，避免硬编码散落）
local RECIPES = { -- 定义配方表：key=制作配方道具类型ID，value=配方细节（材料/返还/产出）
    -- 符纸（I201~I206）：消耗对应木材×1，产出对应阶符纸×5（设置为一次性使用消耗品）
    [id('I201')] = { tier=1, cost_gold=GOLD_COSTS[1], cost_lumber=LUMBER_COSTS[1], need_items={{id('Ipm1'),1}}, give_item=id('Ifz1'), give_charges=5 }, -- 制作1阶符纸：梧桐木×1 -> 1阶符纸×5
    [id('I202')] = { tier=2, cost_gold=GOLD_COSTS[2], cost_lumber=LUMBER_COSTS[2], need_items={{id('Ipm2'),1}}, give_item=id('Ifz2'), give_charges=5 }, -- 制作2阶符纸：沉阴木×1 -> 2阶符纸×5
    [id('I203')] = { tier=3, cost_gold=GOLD_COSTS[3], cost_lumber=LUMBER_COSTS[3], need_items={{id('Ipm3'),1}}, give_item=id('Ifz3'), give_charges=5 }, -- 制作3阶符纸：雷击木×1 -> 3阶符纸×5
    [id('I204')] = { tier=4, cost_gold=GOLD_COSTS[4], cost_lumber=LUMBER_COSTS[4], need_items={{id('Ipm4'),1}}, give_item=id('Ifz4'), give_charges=5 }, -- 制作4阶符纸：养魂木×1 -> 4阶符纸×5
    [id('I205')] = { tier=5, cost_gold=GOLD_COSTS[5], cost_lumber=LUMBER_COSTS[5], need_items={{id('Ipm5'),1}}, give_item=id('Ifz5'), give_charges=5 }, -- 制作5阶符纸：建木×1   -> 5阶符纸×5
    [id('I206')] = { tier=6, cost_gold=GOLD_COSTS[6], cost_lumber=LUMBER_COSTS[6], need_items={{id('Ipm6'),1}}, give_item=id('Ifz6'), give_charges=5 }, -- 制作6阶符纸：扶桑木×1 -> 6阶符纸×5
    -- 朱砂（I207~I212）：消耗对应阶兽血×1与朱砂粉×N，产出对应阶朱砂×1（Izs1~Izs6）
    [id('I207')] = { tier=1, cost_gold=GOLD_COSTS[1], cost_lumber=LUMBER_COSTS[1], need_items={{id('Ixe1'),1}}, need_powder=CINNABAR_POWDER_NEED[1], give_item=id('Izs1'), give_charges=nil }, -- 制作1阶朱砂：一阶兽血×1 + 朱砂粉99 -> 1阶朱砂×1
    [id('I208')] = { tier=2, cost_gold=GOLD_COSTS[2], cost_lumber=LUMBER_COSTS[2], need_items={{id('Ixe2'),1}}, need_powder=CINNABAR_POWDER_NEED[2], give_item=id('Izs2'), give_charges=nil }, -- 制作2阶朱砂：二阶兽血×1 + 朱砂粉199 -> 2阶朱砂×1
    [id('I209')] = { tier=3, cost_gold=GOLD_COSTS[3], cost_lumber=LUMBER_COSTS[3], need_items={{id('Ixe3'),1}}, need_powder=CINNABAR_POWDER_NEED[3], give_item=id('Izs3'), give_charges=nil }, -- 制作3阶朱砂：三阶兽血×1 + 朱砂粉299 -> 3阶朱砂×1
    [id('I210')] = { tier=4, cost_gold=GOLD_COSTS[4], cost_lumber=LUMBER_COSTS[4], need_items={{id('Ixe4'),1}}, need_powder=CINNABAR_POWDER_NEED[4], give_item=id('Izs4'), give_charges=nil }, -- 制作4阶朱砂：四阶兽血×1 + 朱砂粉499 -> 4阶朱砂×1
    [id('I211')] = { tier=5, cost_gold=GOLD_COSTS[5], cost_lumber=LUMBER_COSTS[5], need_items={{id('Ixe5'),1}}, need_powder=CINNABAR_POWDER_NEED[5], give_item=id('Izs5'), give_charges=nil }, -- 制作5阶朱砂：五阶兽血×1 + 朱砂粉699 -> 5阶朱砂×1
    [id('I212')] = { tier=6, cost_gold=GOLD_COSTS[6], cost_lumber=LUMBER_COSTS[6], need_items={{id('Ixe6'),1}}, need_powder=CINNABAR_POWDER_NEED[6], give_item=id('Izs6'), give_charges=nil }, -- 制作6阶朱砂：六阶兽血×1 + 朱砂粉999 -> 6阶朱砂×1
} -- 结束配方表定义

-- 背包扫描：在单位的6个物品格中查找“指定类型ID”的物品实例（返回句柄或nil）
local function find_item_in_inventory(unit, type_id) -- 定义find_item_in_inventory：按类型ID查找单位背包中的物品（6格）
    for slot = 0, 5 do -- 遍历英雄背包6格（索引0~5）
        local it = CJ.UnitItemInSlot(unit, slot) -- 读取该格位的物品句柄（可能为nil）
        if it ~= nil and CJ.GetItemTypeId(it) == type_id then -- 若存在物品且类型ID匹配
            return it -- 返回该物品句柄（找到第一个即可）
        end -- 结束匹配分支
    end -- 结束背包遍历
    return nil -- 未找到则返回nil（防御性）
end -- 结束find_item_in_inventory定义

-- 扣除“非叠加材料物品”：移除一件指定类型ID的物品（成功返回true，失败返回false）
local function try_consume_item(unit, type_id, amount) -- 定义try_consume_item：从单位背包中移除指定类型的物品amount件
    amount = amount or 1 -- 若未指定数量则默认为1件
    for i = 1, amount do -- 循环执行amount次（逐件移除）
        local it = find_item_in_inventory(unit, type_id) -- 查找一件该类型的物品
        if not it then -- 若未找到该类型物品
            return false -- 返回失败（材料不足）
        end -- 结束未找到分支
        CJ.UnitRemoveItem(unit, it) -- 从单位背包中移除该物品（同步改变全局状态）
    end -- 结束逐件移除循环
    return true -- 全部移除成功则返回true
end -- 结束try_consume_item定义

-- 扣除“叠加类材料”：对指定类型的“充能物品”扣除charges（不足返回false，扣至0时移除实例）
local function try_consume_charges(unit, type_id, need) -- 定义try_consume_charges：从单位背包中扣除指定类型物品的充能次数need
    if need <= 0 then return true end -- 若需求为0或负则直接视为成功（无需扣除）
    local it = find_item_in_inventory(unit, type_id) -- 查找该类型的充能物品（如朱砂粉Izsf）
    if not it then return false end -- 若未找到则失败（材料不足）
    local cur = CJ.GetItemCharges(it) or 0 -- 读取当前充能次数（堆叠数量）
    if cur <= 0 or cur < need then -- 若当前充能不足以满足需求
        return false -- 返回失败（材料不足）
    end -- 结束不足分支
    CJ.SetItemCharges(it, cur - need) -- 扣除需求数量（同步改变全局状态）
    if CJ.GetItemCharges(it) <= 0 then -- 若扣除后充能为0
        CJ.UnitRemoveItem(unit, it) -- 从单位背包中移除该物品实例（避免空充能残留）
    end -- 结束充能为0移除分支
    return true -- 扣除成功返回true
end -- 结束try_consume_charges定义

-- 资源返还：向单位所属玩家返还金币与木头（按当前配方的购买费用返还）
local function refund_costs(unit, gold, lumber) -- 定义refund_costs：为单位所属玩家返还金币与木头资源
    local p = CJ.GetOwningPlayer(unit) -- 读取单位所属玩家句柄
    if not p then return end -- 若玩家无效则直接返回（防御性）
    if (gold or 0) > 0 then -- 若存在金币返还值
        local cur = CJ.GetPlayerState(p, CJ.PLAYER_STATE_RESOURCE_GOLD) -- 读取当前金币
        CJ.SetPlayerState(p, CJ.PLAYER_STATE_RESOURCE_GOLD, cur + gold) -- 将金币设置为“当前+返还值”（同步改变全局状态）
    end -- 结束金币返还分支
    if (lumber or 0) > 0 then -- 若存在木头返还值
        local curw = CJ.GetPlayerState(p, CJ.PLAYER_STATE_RESOURCE_LUMBER) -- 读取当前木头资源
        CJ.SetPlayerState(p, CJ.PLAYER_STATE_RESOURCE_LUMBER, curw + lumber) -- 将木头设置为“当前+返还值”（同步改变全局状态）
    end -- 结束木头返还分支
end -- 结束refund_costs定义

-- 发放产出：在单位当前位置创建产出物品并加入背包（若背包已满则丢在地上），可选设置charges
local function grant_item(unit, type_id, charges) -- 定义grant_item：创建指定类型的物品并加入单位背包（支持设置充能次数）
    local x = CJ.GetUnitX(unit) -- 读取单位当前X坐标（用于创建物品位置）
    local y = CJ.GetUnitY(unit) -- 读取单位当前Y坐标（用于创建物品位置）
    local it = CJ.CreateItem(type_id, x, y) -- 在单位脚下创建该类型物品实例（同步改变全局状态）
    if charges and charges > 0 and CJ.SetItemCharges then -- 若配置了充能次数且支持设置充能接口
        CJ.SetItemCharges(it, charges) -- 设置物品的充能次数（如符纸×5）
    end -- 结束充能设置分支
    if CJ.UnitAddItemSwapped then -- 若提供安全添加接口（避免背包满导致失败）
        CJ.UnitAddItemSwapped(it, unit) -- 尝试将物品加入单位背包（失败则自动丢地）
    else -- 否则回退到原生添加
        CJ.UnitAddItem(unit, it) -- 将物品加入单位背包（可能因背包满而失败，保留地面实例）
    end -- 结束添加分支
end -- 结束grant_item定义

-- 使用事件处理：当玩家使用“制作配方”物品时，执行材料检测→扣除→产出→消费；不足则返还费用与提示
local function on_use_recipe() -- 定义on_use_recipe事件处理函数：由触发器在主机侧同步调用（影响全局状态）
    local unit = CJ.GetManipulatingUnit() or CJ.GetTriggerUnit() -- 读取使用者单位（优先GetManipulatingUnit以适配物品事件）
    local item = CJ.GetManipulatedItem() -- 读取被使用的物品实例句柄（配方物品）
    if not unit or not item then return end -- 防御性：若单位或物品无效则返回
    local tid = CJ.GetItemTypeId(item) -- 读取该物品的类型ID（整数）
    local recipe = RECIPES[tid] -- 根据类型ID查找对应的配方定义（若无则为nil）
    if not recipe then -- 若不是我们定义的“制作配方”物品
        return -- 直接返回，不处理其它物品的使用逻辑（避免干扰其他系统）
    end -- 结束非配方分支

    -- 材料检测与扣除：逐项检查need_items是否满足，并扣除；朱砂粉按charges扣除（不足则失败）
    -- 注意：所有材料扣除属于逻辑同步操作（主机执行），杜绝本地玩家块越界导致不同步
    for _, pair in ipairs(recipe.need_items or {}) do -- 遍历“非叠加材料需求”列表（可能为空）
        local need_id, need_cnt = pair[1], pair[2] -- 读取该项需求的类型ID与数量
        if not try_consume_item(unit, need_id, need_cnt) then -- 尝试扣除该项材料（失败则进入返还流程）
            refund_costs(unit, recipe.cost_gold or 0, recipe.cost_lumber or 0) -- 返还本次购买该配方物品的金币与木头费用（防止玩家损失）
            notify_owner(unit, "|cffff0000材料不足：需要对应阶位木材/兽血！已返还购买费用。|r", 3.5) -- 向该玩家提示材料不足并已返还（简短）
            return -- 返回，终止本次制作流程（不消费配方物品以避免重复购买成本）
        end -- 结束材料不足分支
    end -- 结束逐项材料扣除

    -- 金币不足进行提示
    local p = CJ.GetOwningPlayer(unit)
    local curGold = CJ.GetPlayerState(p, CJ.PLAYER_STATE_RESOURCE_GOLD)
    if recipe.cost_gold > 0 and curGold < recipe.cost_gold then
        refund_costs(recipe.cost_gold or 0, recipe.cost_lumber or 0) -- 返还购买费用（保持公平）
        notify_owner(unit, string.format("|cffff0000金币不足：需要%d金币！已返还购买费用。|r", recipe.cost_gold or 0), 3.5) -- 提示金币不足并返还
        return -- 返回，终止本次制作
    end -- 结束金币不足分支

    -- 朱砂粉不足进行提示
    if recipe.need_powder and recipe.need_powder > 0 then -- 若该配方还需要朱砂粉（叠加材料）
        if not try_consume_charges(unit, id('Izsf'), recipe.need_powder) then -- 尝试扣除朱砂粉充能（不足则失败）
            refund_costs(unit, recipe.cost_gold or 0, recipe.cost_lumber or 0) -- 返还购买费用（保持公平）
            notify_owner(unit, "|cffff0000朱砂粉不足：需要足量朱砂粉以炼制对应阶朱砂！已返还购买费用。|r", 3.5) -- 提示粉末不足并返还
            return -- 返回，终止本次制作
        end -- 结束朱砂粉不足分支
    end -- 结束叠加材料扣除分支

    -- 发放产出：创建目标物品并加入背包（符纸设置为×5充能；朱砂为单件）
    grant_item(unit, recipe.give_item, recipe.give_charges) -- 调用产出发放工具（统一加入背包/落地处理）

    -- 消费“制作配方”物品本身：成功制作后移除该配方物品，避免无限使用（保持经济与可玩性平衡）
    CJ.UnitRemoveItem(unit, item) -- 从单位背包中移除本次使用的“制作配方”物品实例（同步改变全局状态）

    -- 成功提示：显示对应阶位的完成信息（统一文案）
    local msg = string.format("|cff00ff00制作成功：已获得%d阶%s|r", recipe.tier or 1, (recipe.give_charges and "符纸×"..tostring(recipe.give_charges) or "朱砂")) -- 构造提示文本（含阶位与数量/名称）
    Telemetry.ReportSynthesis(CJ.GetOwningPlayer(unit))
    notify_owner(unit, msg, 3.0) -- 显示成功提示给使用者所属玩家（简短）
end -- 结束on_use_recipe事件处理函数定义

-- 初始化：为全部玩家注册“使用物品事件”，将制作配方逻辑绑定到触发器（逻辑必须在主机侧同步执行）
function M.Init() -- 定义模块初始化入口：在main.lua中调用一次，注册全球触发器
    for i = 0, 11 do -- 遍历玩家0~11（标准最多12位玩家；多余槽位不注册）
        local p = CJ.Player(i) -- 读取该索引对应的玩家对象（可能为空位）
        local trig = CJ.CreateTrigger() -- 创建“使用物品事件”触发器句柄（原生）
        CJ.TriggerRegisterPlayerUnitEvent(trig, p, CJ.EVENT_PLAYER_UNIT_USE_ITEM, nil) -- 注册事件：单位使用物品（不加条件，统一交由处理函数内部识别）
        CJ.TriggerAddAction(trig, on_use_recipe) -- 绑定动作回调：调用上文定义的制作逻辑处理函数（影响全局状态，主机执行）
    end -- 结束玩家遍历注册
    print("[Shop.Synthesis] 已注册‘使用物品’触发：制作符纸/朱砂按材料与朱砂粉扣除后产出") -- 打印一次初始化完成日志（调试）
end -- 结束M.Init定义

-- 热更新钩子：允许在热更时重新注册或清理（当前仅打印提示，触发器复用不重复注册）
function M.OnReload() -- 定义热更新回调：由hot_reload在文件变更时调用
    print("[Shop.Synthesis] 热更新：模块代码已重新加载（触发器保持不变）") -- 打印提示信息（便于调试确认）
end -- 结束M.OnReload定义

return M -- 返回模块导出表M（供main.lua与hot_reload使用）
