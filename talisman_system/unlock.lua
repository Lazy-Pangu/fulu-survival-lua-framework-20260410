-- 符箓解锁模块（使用“符箓残页”道具进行解锁）
-- 每行中文注释，严格遵循同步与模块化原则
-- 设计要点：
-- 1) 监听“单位使用物品”事件，识别被使用的残页对应的符箓ID（从物编图标路径提取 FIRE_BALL_... 标识）
-- 2) 主机侧执行解锁（写入存档PublicArchive），并消耗残页（优先扣除叠加次数，归零则移除）
-- 3) 未解锁的符箓可被绘制，但名称追加“（临摹版）”且效果削弱40%（在工厂内已实现）

local jass = require 'jass.common'                     -- 引入JASS原生库（触发器/单位/物品等）
local japi = require 'jass.japi'                       -- 引入JAPI扩展库（UI/EX取物编数据）
local slk  = require 'jass.slk'                        -- 引入SLK访问库（读取物编项的图标路径）
local SaveRuntime = require 'save_runtime'             -- 引入存档运行时模块（提供图鉴解锁读写）

local Unlock = {}                                      -- 定义导出表（模块对象）

-- 工具：整数类型ID转四字符字符串（如 1227899705 -> "I001"）
local function int2id(id)                              -- 定义函数int2id：将整数ID转四字符ID字符串
    local s = ''                                       -- 初始化空字符串用于累积字符
    for i = 1, 4 do                                    -- 循环4次处理4个字节
        local c = id % 256                             -- 取最低8位字节值
        s = string.char(c) .. s                        -- 将该字节转换为字符并拼接到前部
        id = math.floor(id / 256)                      -- 右移8位准备下一个字节
    end                                                -- 结束字节处理循环
    return s                                           -- 返回四字符ID字符串
end                                                   -- 结束int2id定义

-- 工具：从物编的图标路径中解析符箓模板ID（格式如 "fulutujian\\FIRE_BALL_1772613450.tga" -> "FIRE_BALL_1772613450"）
local function parse_talisman_id_from_art(art)         -- 定义函数parse_talisman_id_from_art：从图标路径提符箓ID
    art = tostring(art or '')                          -- 将图标路径转为字符串（防御nil）
    local fname = art:match("([^\\/]+)$") or art       -- 截取路径末尾的文件名部分（兼容反斜杠与斜杠）
    local token = fname:match("^([A-Za-z0-9_]+)%.")    -- 去掉扩展名，提取主体（允许字母/数字/下划线）
    return token                                       -- 返回提取到的符箓ID（可能为nil）
end                                                   -- 结束parse_talisman_id_from_art定义

-- 处理：单位使用物品事件（识别残页并执行解锁）
local function on_use_item()                           -- 定义事件回调on_use_item：在单位使用物品时触发
    local unit = jass.GetTriggerUnit()                 -- 读取触发单位（使用者）
    local item = jass.GetManipulatedItem()             -- 读取被使用的物品实例
    if not unit or not item or item == 0 then return end -- 防御：句柄必须有效
    local player = jass.GetOwningPlayer(unit)          -- 读取该单位所属玩家
    local pid = jass.GetPlayerId(player)               -- 解析玩家ID（0基）
    -- 解析该物品的类型ID与四字符ID（用于索引SLK项）
    local typeId = jass.GetItemTypeId(item)            -- 读取物品类型整数ID
    local typeStr = int2id(typeId)                     -- 转换为四字符ID字符串
    -- 读取物编图标路径（优先走SLK，其次回退EX读取）
    local art = nil                                    -- 初始化图标路径变量
    if slk and slk.item and slk.item[typeStr] then     -- 若SLK可用且存在该物品条目
        art = slk.item[typeStr].Art                    -- 直接读取Art字段（图标路径）
    end                                                -- 结束SLK读取分支
    if (not art or art == '') and japi.EXGetItemDataString then -- 若SLK读取失败则回退EX接口
        local ok, val = pcall(japi.EXGetItemDataString, typeId, 1) -- 读取物编数据索引1（通常为图标）
        if ok and val then art = val end              -- 写入回退读取结果
    end                                               -- 结束EX回退分支
    local talismanId = parse_talisman_id_from_art(art) -- 按规则解析符箓模板ID（FIRE_BALL_...）
    if not talismanId or talismanId == '' then return end -- 若未解析到符箓ID则不处理
    -- 主机侧执行解锁逻辑（写入PublicArchive）
    if jass.GetPlayerId(jass.GetLocalPlayer()) == 0 then -- 仅房主机执行全局存档变更
        local ok = SaveRuntime.UnlockCompendium(player, talismanId) -- 调用存档接口解锁图鉴条目
        if ok then                                          -- 若解锁成功
            jass.DisplayTimedTextToPlayer(player, 0, 0, 4.0, "|cffffcc00图鉴解锁：|r" .. tostring(talismanId)) -- 提示玩家解锁
        end                                                 -- 结束成功提示分支
    end                                                     -- 结束房主机分支
    -- 消耗残页：优先扣减叠加次数；归零则删除该实例（同步逻辑，避免不同步）
    local charges = jass.GetItemCharges(item) or 0         -- 读取物品次数（叠加物）
    if charges > 1 then                                     -- 若次数大于1
        jass.SetItemCharges(item, charges - 1)              -- 扣除1次
    else                                                    -- 否则次数<=1
        jass.RemoveItem(item)                               -- 删除该物品实例（消耗完毕）
    end                                                     -- 结束消耗分支
end                                                        -- 结束事件回调on_use_item定义

-- 初始化：注册“单位使用物品”事件监听（全玩家）
function Unlock.Init()                                     -- 定义模块初始化函数：注册触发器监听
    local t = jass.CreateTrigger()                         -- 创建触发器句柄
    for i = 0, 11 do                                       -- 遍历最多12位玩家（0~11）
        jass.TriggerRegisterPlayerUnitEvent(t, jass.Player(i), jass.EVENT_PLAYER_UNIT_USE_ITEM, nil) -- 为每位玩家注册“使用物品”事件
    end                                                    -- 结束玩家遍历
    jass.TriggerAddAction(t, on_use_item)                  -- 绑定事件回调到触发器
    print("|cff00ccff[Talisman.Unlock]|r 解锁监听已注册（使用残页解锁图鉴）") -- 控制台提示：模块已初始化
end                                                       -- 结束Unlock.Init定义

return Unlock                                             -- 返回模块导出表

