-- 模块：道具状态集中管理（朱砂/符纸消耗的暂存与查询）
-- 设计目标：
-- 1) 仅管理“本地阶段性消耗”（未凝符可返还），不直接改动全局物品句柄（避免不同步）。
-- 2) 凝符时由主机在同步事件中统一扣除并删除（全局状态变更仅主机执行）。
-- 3) 提供“剩余朱砂：当前/总”的查询接口供UI实时显示。

local jass = require 'jass.common' -- 引入JASS通用库（用于玩家/时间等原生接口）
local Brush = require 'talisman_system.brush' -- 引入符笔模块（用于读取“朱砂节约效率”）
local BrushData = require 'talisman_system.brush_data' -- 引入材料数据模块（用于读取朱砂阶位与上限）
local MaterialSystem = require 'talisman_system.material_system' -- 引入材料系统模块（用于查找实际朱砂实例）
local ItemRuntime = require 'item_runtime' -- 引入物品运行时模块（用于读取实例剩余克数）

local ItemState = {} -- 定义模块导出表

local STATE = {} -- 全局状态表：key为玩家ID(1基)，value为该玩家的道具状态对象

-- 初始化模块（供热更新与系统启动时调用）
function ItemState.Init()
    -- 打印调试信息，确认模块已加载（纯表现，不影响同步）
    print("|cff00ff00[ItemState]|r 模块已初始化")
end

-- 内部工具：将Player句柄转换为1基玩家ID
local function PID(player)
    -- JASS中的GetPlayerId返回0基，这里统一转为Lua侧的1基索引
    return jass.GetPlayerId(player) + 1
end

-- 进入绘制模式时重置阶段性消耗（本地状态）
function ItemState.EnterMode(player)
    -- 解析玩家ID（1基）
    local pid = PID(player)
    -- 若该玩家尚无状态对象，则创建一个默认状态对象
    if not STATE[pid] then                                                        -- 若玩家状态不存在则初始化
        STATE[pid] = {                                                            -- 创建该玩家的状态对象
            cinnabar = { id = nil, total = 0, handle_id = nil },                  -- 当前选择的朱砂（包含物品ID/实例总克数/句柄ID）
            paper = { id = nil, tier = nil },                                     -- 当前选择的符纸（记录物品ID与阶位，纯本地状态）
            brush = { id = nil },                                                 -- 当前选择的符笔（记录类型ID，纯本地状态用于同步负载）
            currentCinnabarTier = nil,                                            -- 当前消耗的朱砂阶位（用于后续阶位比对）
            staged100 = 0,                                                        -- 阶段性消耗累计（以100为单位存储，100代表1克，便于整数计算）
            accTime = 0.0,                                                        -- 自上次扣除以来累计的绘制时间（秒）
            totalDraw = 0.0,                                                      -- 本次绘制模式的总绘制时长（秒）
            strokeStartStaged100 = nil,                                           -- 当前一笔开始时记录的staged100快照（用于按笔返还）
            strokeConsumes = {}                                                   -- 每一笔的阶段性消耗栈（用于撤回返还）
        }
    else                                                                         -- 若已有状态则复位部分累计
        STATE[pid].staged100 = 0                                                  -- 清零阶段性累计（新一次绘制重新计算）
        STATE[pid].accTime = 0.0                                                  -- 清零累计时间（避免跨局累加）
        STATE[pid].totalDraw = 0.0                                                -- 清零总绘制时长（供主机扣材）
        STATE[pid].strokeStartStaged100 = nil                                     -- 清除当前笔的快照（避免脏数据）
        STATE[pid].strokeConsumes = {}                                            -- 清空按笔消耗栈（进入模式重新计算）
    end
    -- 新要求：进入绘符台必须重新选择朱砂（不保留上次选择，避免误消耗）
    STATE[pid].cinnabar.id = nil                                                  -- 清除已选择朱砂的类型ID（强制重新选择）
    STATE[pid].cinnabar.total = 0                                                 -- 重置朱砂总量为0（UI将显示“请放置朱砂”）
    STATE[pid].cinnabar.handle_id = nil                                           -- 清除已记录的实例句柄ID（避免错误绑定）
    STATE[pid].currentCinnabarTier = nil                                          -- 清除当前朱砂阶位记录（等待重新选择）
    STATE[pid].paper = STATE[pid].paper or { id = nil, tier = nil }               -- 防御：确保符纸子表存在
    STATE[pid].paper.id = nil                                                     -- 清除已选择符纸的类型ID（强制重新选择）
    STATE[pid].paper.tier = nil                                                   -- 清除已选择符纸的阶位记录
end

-- 离开绘制模式时保留“未凝符可返还”的阶段性消耗，但不做任何全局扣除
function ItemState.ExitMode(player)
    -- 该函数目前仅为占位，后续可在取消凝符时清零staged100以实现“返还”效果
    -- 为了更明确的控制，返还逻辑放在调用方根据流程决定（成功/失败时由主机扣除，否则清零）
end

-- 设置当前选择的朱砂（UI点击列表时调用，纯本地状态，不改变全局物品）
function ItemState.SetSelectedCinnabar(player, cinnabarId, totalCount) -- 设置当前选择的朱砂（UI点击时调用）
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then -- 确保状态对象存在
        STATE[pid] = { cinnabar = { id = nil, total = 0 }, brush = { id = nil }, currentCinnabarTier = nil, staged100 = 0, accTime = 0.0, totalDraw = 0.0, strokeStartStaged100 = nil, strokeConsumes = {} }
    end
    STATE[pid].cinnabar.id = cinnabarId -- 记录朱砂物品ID（整数FourCC）
    print(string.format("|cffFFD700[CINNABAR]|r 选择朱砂 pid=%d id=%d", pid, tonumber(cinnabarId) or -1)) -- 控制台打印：记录本次选择的朱砂类型ID与玩家ID
    local typ, info = BrushData.getMaterialInfo(cinnabarId) -- 读取材料定义（用于获取阶位与上限）
    if typ == "CINNABAR" and info then -- 若识别为朱砂且定义存在
        STATE[pid].currentCinnabarTier = info.tier -- 记录当前朱砂阶位（便于后续比对）
        print(string.format("|cffFFD700[CINNABAR]|r 阶位信息 pid=%d tier=%d", pid, tonumber(info.tier) or -1)) -- 控制台打印：输出当前朱砂阶位
        -- 优先读取实际实例的剩余克数（若英雄物品栏存在该类型的朱砂）
        local it = MaterialSystem.FindCinnabarItem(player, cinnabarId) -- 在英雄物品栏查找该类型朱砂实例
        if it and it ~= 0 then -- 若找到实际实例
            local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一读取运行时数据）
            local rt = CM.get_runtime(it) -- 读取朱砂运行时结构（总量/余量/增幅）
            STATE[pid].cinnabar.total = math.max(0, tonumber(rt.grams_left) or 0) -- 以实例剩余作为本次绘制的总量基线（未凝符可返还）
            STATE[pid].cinnabar.handle_id = jass.GetHandleId(it) -- 记录实例句柄ID，便于凝符时主机侧精确扣除
            print(string.format("|cffFFD700[CINNABAR]|r 绑定实例 pid=%d handleId=%d 剩余=%d", pid, STATE[pid].cinnabar.handle_id or 0, STATE[pid].cinnabar.total)) -- 控制台打印：输出绑定的实例句柄与读取到的剩余克数
        else
            -- 若未找到实例（例如仅存在于背包页），则回退为满值配置
            local ok, Backpack = pcall(require, 'ui.components.backpack') -- 尝试引入背包模块（用于扫描自定义背包页）
            if ok and Backpack and Backpack.FindItemHandleByTypeId then -- 防御：模块与接口必须存在
                local it2 = Backpack.FindItemHandleByTypeId(player, cinnabarId) -- 在背包“材料/消耗品”页中查找该类型ID的物品句柄
                if it2 and it2 ~= 0 then -- 若找到背包页中的实例
                    local CM = require 'talisman_system.cinnabar_manager' -- 引入朱砂管理模块（统一读取运行时数据）
                    local rt2 = CM.get_runtime(it2) -- 读取朱砂运行时结构（背包页实例）
                    STATE[pid].cinnabar.total = math.max(0, tonumber(rt2.grams_left) or 0) -- 以背包页实例的剩余作为基线
                    STATE[pid].cinnabar.handle_id = jass.GetHandleId(it2) -- 记录背包页实例的句柄ID（确保后续主机扣材能命中）
                    print(string.format("|cff80FFFF[CINNABAR]|r 绑定背包页实例 pid=%d handleId=%d 剩余=%d", pid, STATE[pid].cinnabar.handle_id or 0, STATE[pid].cinnabar.total)) -- 控制台打印：输出命中背包页实例的绑定信息
                else
                    local maxAmt = tonumber(info.max_amt or 0) -- 读取朱砂上限（单位克）
                    if maxAmt <= 0 then -- 若定义未提供上限
                        local tier = tonumber(info.tier or 1) -- 读取阶位
                        maxAmt = 100 + (tier - 1) * 200 -- 按规则计算上限（1阶100g，每阶+200g）
                    end
                    STATE[pid].cinnabar.total = math.max(0, maxAmt) -- 以满值作为基线（仅用于本地显示），实际扣除在主机侧执行
                    STATE[pid].cinnabar.handle_id = nil -- 未绑定实例句柄
                    print(string.format("|cffcccc00[CINNABAR]|r 未定位实例 pid=%d 使用满值显示 total=%d", pid, STATE[pid].cinnabar.total)) -- 控制台打印：未找到物品实例，使用满值作为显示基线
                end
            else
                local maxAmt = tonumber(info.max_amt or 0) -- 读取朱砂上限（单位克）
                if maxAmt <= 0 then -- 若定义未提供上限
                    local tier = tonumber(info.tier or 1) -- 读取阶位
                    maxAmt = 100 + (tier - 1) * 200 -- 按规则计算上限（1阶100g，每阶+200g）
                end
                STATE[pid].cinnabar.total = math.max(0, maxAmt) -- 以满值作为基线（仅用于本地显示），实际扣除在主机侧执行
                STATE[pid].cinnabar.handle_id = nil -- 未绑定实例句柄
                print(string.format("|cffcccc00[CINNABAR]|r 未定位实例 pid=%d 使用满值显示 total=%d", pid, STATE[pid].cinnabar.total)) -- 控制台打印：未找到物品实例，使用满值作为显示基线
            end
        end
    else -- 若未识别为朱砂（极少数情况）
        STATE[pid].cinnabar.total = math.max(0, tonumber(totalCount) or 0) -- 回退使用传入的数量
        print(string.format("|cffff0000[CINNABAR]|r 未识别为朱砂 pid=%d id=%d total=%d", pid, tonumber(cinnabarId) or -1, STATE[pid].cinnabar.total)) -- 控制台打印：告警，传入ID未识别为朱砂
    end
end

-- 记录当前选择的符笔（UI点击列表时调用，纯本地状态，用于在凝符负载中携带到主机）
function ItemState.SetSelectedBrush(player, brushId) -- 设置当前选择的符笔类型ID
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then -- 若状态不存在则初始化一个最小结构
        STATE[pid] = { cinnabar = { id = nil, total = 0 }, brush = { id = nil }, currentCinnabarTier = nil, staged100 = 0, accTime = 0.0, totalDraw = 0.0, strokeStartStaged100 = nil, strokeConsumes = {} } -- 初始化基础字段
    end
    STATE[pid].brush = STATE[pid].brush or { id = nil } -- 防御：确保brush子表存在
    STATE[pid].brush.id = tonumber(brushId) or nil -- 写入符笔类型ID（FourCC整数），无效值写入nil
    print(string.format("|cffFFD700[BRUSH]|r 选择符笔 pid=%d id=%d", pid, tonumber(brushId) or -1)) -- 控制台打印：记录本次选择的符笔类型ID与玩家ID
end

-- 读取当前选择的符笔类型ID（供凝符同步负载携带）
function ItemState.GetSelectedBrushId(player) -- 返回该玩家当前选择的符笔类型ID（若绑定则为整数，否则为nil）
    local pid = PID(player) -- 解析玩家ID（1基）
    local br = STATE[pid] and STATE[pid].brush or nil -- 读取符笔选择状态子表
    return br and br.id or nil -- 返回类型ID或nil
end

-- 每帧更新（由绘制系统的OnUpdate在本地调用）
-- 参数：delta为本帧时间步长（秒），isDrawing为是否处于“左键按下绘制”状态
function ItemState.Tick(player, delta, isDrawing)
    -- 获取玩家ID（1基）
    local pid = PID(player)
    -- 若尚未选择朱砂或总量为0，则跳过阶段性消耗
    if not STATE[pid] or not STATE[pid].cinnabar.id or STATE[pid].cinnabar.total <= 0 then
        return
    end
    -- 记录总绘制时长（仅在按住左键时累加）
    if isDrawing then -- 仅在绘制中累加消耗（左键按住）
        STATE[pid].totalDraw = STATE[pid].totalDraw + delta
        STATE[pid].accTime = STATE[pid].accTime + delta
        -- 计算应该执行的“0.1秒刻”次数（整数），将accTime扣除相应的时间
        local ticks = math.floor(STATE[pid].accTime / 0.1) -- 计算本帧应结算的“0.1秒刻”次数（整数）
        if ticks > 0 then
            STATE[pid].accTime = STATE[pid].accTime - ticks * 0.1
            -- 读取符笔“朱砂节约效率”（0.0~1.0），并按100基数转为整数扣除量
            local stats = Brush.getPlayerBrushStats(player)
            local save = tonumber(stats.save_rate) or 0.0
            if save < 0.0 then save = 0.0 end
            if save > 0.95 then save = 0.95 end -- 上限保护，避免极端导致0消耗
            local perTick100 = math.floor(100 * (1.0 - save)) -- 每个刻的整数基数消耗（100代表1克）
            -- 累计阶段性消耗：本地暂存，不影响全局物品
            STATE[pid].staged100 = STATE[pid].staged100 + ticks * perTick100
            print(string.format("|cffFFD700[CINNABAR]|r 阶段性扣除 pid=%d ticks=%d perTick100=%d staged100=%d", pid, ticks, perTick100, STATE[pid].staged100)) -- 控制台打印：输出本次结算的刻数、每刻消耗与累计100基数
            -- 若阶段性消耗已达到或超过总量（转为克数比较），则在UI层提示，但不删除物品
            local stagedGrams = math.floor(STATE[pid].staged100 / 100)
            local remain = math.max(0, STATE[pid].cinnabar.total - stagedGrams)
            print(string.format("|cffFFD700[CINNABAR]|r 阶段性剩余 pid=%d remain=%d/%d", pid, remain, STATE[pid].cinnabar.total)) -- 控制台打印：输出当前剩余（阶段性视角）与总量基线
            if remain <= 0 then -- 若剩余<=0，仅本地表现提示由调用方处理（避免每帧刷屏）
                -- 留空：在绘制逻辑中判断并显示黄色提示，避免此处重复输出
            end
        end
    end
end

-- 查询当前“剩余朱砂：当前/总”（供UI显示）
function ItemState.GetCinnabarRemaining(player)
    -- 解析玩家ID
    local pid = PID(player)
    -- 若状态不存在或未选择朱砂，则返回0/0
    if not STATE[pid] or not STATE[pid].cinnabar.id then
        return 0, 0
    end
    -- 计算阶段性消耗的整数克数
    local stagedGrams = math.floor(STATE[pid].staged100 / 100)
    -- 当前剩余量 = 总量 - 阶段性消耗（未凝符可返还）
    local current = math.max(0, STATE[pid].cinnabar.total - stagedGrams)
    -- 返回“当前/总”
    return current, STATE[pid].cinnabar.total
end

-- 导出：获取本次绘制模式的总绘制时长（供主机在凝符时计算最终扣除量）
function ItemState.GetTotalDrawDuration(player)
    -- 解析玩家ID
    local pid = PID(player)
    -- 若状态不存在则返回0
    if not STATE[pid] then return 0.0 end
    -- 返回累计时长（秒）
    return STATE[pid].totalDraw
end

-- 记录当前选择的符纸（UI点击列表时调用，纯本地状态，不改变全局物品）
function ItemState.SetSelectedPaper(player, paperId, tier) -- 设置当前选择的符纸（UI点击时调用）
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then -- 若状态不存在则初始化一个最小结构
        STATE[pid] = { cinnabar = { id = nil, total = 0, handle_id = nil }, paper = { id = nil, tier = nil }, brush = { id = nil }, currentCinnabarTier = nil, staged100 = 0, accTime = 0.0, totalDraw = 0.0, strokeStartStaged100 = nil, strokeConsumes = {} }
    end
    STATE[pid].paper = STATE[pid].paper or { id = nil, tier = nil } -- 防御：确保符纸子表存在
    STATE[pid].paper.id = tonumber(paperId) or nil -- 写入符纸物品ID（FourCC整数），无效值写入nil
    STATE[pid].paper.tier = tonumber(tier) or nil -- 写入符纸阶位（1~6），无效值写入nil
    print(string.format("|cffFFD700[PAPER]|r 选择符纸 pid=%d id=%d tier=%s", pid, tonumber(paperId) or -1, tostring(STATE[pid].paper.tier or 'nil'))) -- 控制台打印：记录本次选择的符纸类型ID与阶位
end

-- 读取当前选择的符纸类型ID（供绘制前置校验使用）
function ItemState.GetSelectedPaperId(player) -- 返回该玩家当前选择的符纸类型ID（若绑定则为整数，否则为nil）
    local pid = PID(player) -- 解析玩家ID（1基）
    local pb = STATE[pid] and STATE[pid].paper or nil -- 读取符纸选择状态子表
    return pb and pb.id or nil -- 返回类型ID或nil
end

-- 读取当前选择的符纸阶位（供Tooltip前缀颜色/词缀显示使用）
function ItemState.GetSelectedPaperTier(player) -- 返回该玩家当前选择的符纸阶位（1~6，若无则nil）
    local pid = PID(player) -- 解析玩家ID（1基）
    local pb = STATE[pid] and STATE[pid].paper or nil -- 读取符纸选择状态子表
    return pb and pb.tier or nil -- 返回阶位或nil
end

-- 导出：更新当前绑定朱砂的剩余量（用于响应服务器CIN_REFRESH同步）
function ItemState.UpdateCinnabarState(player, handleId, gramsLeft) -- 定义接口：更新朱砂状态
    local pid = PID(player) -- 解析玩家ID
    if not STATE[pid] or not STATE[pid].cinnabar.handle_id then return end -- 若状态或句柄记录不存在则不操作
    if STATE[pid].cinnabar.handle_id == handleId then -- 若句柄匹配当前选择的朱砂
        STATE[pid].cinnabar.total = gramsLeft -- 更新总量基线为最新剩余量
        -- 不清空staged100，因为这是扣除后的新状态，staged100在EnterMode时已重置或在下一笔重新计算
        -- 若是在绘制中途收到更新（极少见），staged100应继续累积，或者如果此次更新反映了之前的消耗，则需清零staged100
        -- 假设CIN_REFRESH是在凝符（绘制结束）时触发的，此时staged100不再有效（已结算），所以此处只需更新total即可
        print(string.format("|cff80FFFF[ITEM_STATE]|r 同步更新朱砂剩余 pid=%d handleId=%d newTotal=%d", pid, handleId, gramsLeft))
    end
end

-- 在触发“取消/跳过凝符”时，清空阶段性消耗以实现“未凝符可返还”
function ItemState.RefundStaged(player)
    -- 解析玩家ID
    local pid = PID(player)
    -- 若状态存在，则清零阶段性消耗与计时累计
    if STATE[pid] then
        STATE[pid].staged100 = 0
        STATE[pid].accTime = 0.0
    end
end

-- 标记“开始一笔”以记录本笔的起始消耗快照（供撤回返还）
function ItemState.MarkStrokeStart(player) -- 在起笔时调用（左键从未按下到按下的瞬间）
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then return end -- 防御性校验：状态必须存在
    STATE[pid].strokeStartStaged100 = STATE[pid].staged100 -- 记录当前累计消耗作为起笔快照
end

-- 标记“结束一笔”并将本笔的消耗量压栈（供撤回返还）
function ItemState.MarkStrokeEnd(player) -- 在收笔时调用（左键从按下到松开的瞬间）
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then return end -- 防御性校验：状态必须存在
    local startSnap = STATE[pid].strokeStartStaged100 or STATE[pid].staged100 -- 读取起笔快照（若缺失则视为本笔消耗为0）
    local used = STATE[pid].staged100 - startSnap -- 计算本笔产生的阶段性消耗（单位：100基数）
    if used < 0 then used = 0 end -- 防御：不允许负值
    STATE[pid].strokeConsumes[#STATE[pid].strokeConsumes + 1] = used -- 将本笔消耗压入栈
    STATE[pid].strokeStartStaged100 = nil -- 清空起笔快照（等待下一笔）
end

-- 撤回最后一笔：从阶段性消耗累计中返还该笔的消耗量
function ItemState.RefundLastStroke(player) -- 在右键撤回成功后调用
    local pid = PID(player) -- 解析玩家ID（1基）
    if not STATE[pid] then return end -- 防御性校验：状态必须存在
    local arr = STATE[pid].strokeConsumes -- 读取按笔消耗栈
    local last = arr[#arr] or 0 -- 读取最后一笔的消耗量（默认0）
    if #arr > 0 then arr[#arr] = nil end -- 出栈（移除最后一笔记录）
    local newVal = STATE[pid].staged100 - last -- 计算返还后的阶段性累计
    if newVal < 0 then newVal = 0 end -- 防御：不允许负值
    STATE[pid].staged100 = newVal -- 写回阶段性累计（实现返还）
end

-- 读取当前朱砂阶位（供UI选择时进行阶位比对）
function ItemState.GetCurrentCinnabarTier(player) -- 返回该玩家当前记录的朱砂阶位
    local pid = PID(player) -- 解析玩家ID（1基）
    return STATE[pid] and STATE[pid].currentCinnabarTier or nil -- 返回阶位或nil
end

-- 读取当前选择的朱砂物品类型ID（供Tooltip关联显示）
function ItemState.GetSelectedCinnabarId(player) -- 返回该玩家当前选择的朱砂类型ID
    local pid = PID(player) -- 解析玩家ID（1基）
    return STATE[pid] and STATE[pid].cinnabar and STATE[pid].cinnabar.id or nil -- 返回类型ID或nil
end

-- 读取当前选择的朱砂实例句柄ID（供凝符同步负载携带）
function ItemState.GetSelectedCinnabarHandleId(player) -- 返回该玩家当前选择的朱砂实例句柄ID（若绑定则为整数，否则为nil）
    local pid = PID(player) -- 解析玩家ID（1基）
    local cb = STATE[pid] and STATE[pid].cinnabar or nil -- 读取朱砂选择状态子表
    return cb and cb.handle_id or nil -- 返回句柄ID或nil
end

return ItemState -- 返回模块导出表
