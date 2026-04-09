local CJ   = require "jass.common" -- 引入JASS通用库（提供玩家/资源/触发器等原生接口）
local japi = require "jass.japi"   -- 引入JAPI扩展库（提供平台存档/同步/框架接口）
local Event = require "ui.event"    -- 引入事件总线模块（提供同步消息注册与发送能力）

local M = {} -- 定义模块导出表（存档系统的“实现层/处理层”）

-- ============================================================================
-- 存档键名规范（小写/大写仅为区分，最终统一按字符串处理）
-- ============================================================================
local KEY_STONE        = "IStone"            -- 灵石数量（整数，以字符串保存到服务器值）
local KEY_POINTS       = "Archive_Points"    -- 积分（仅增长，用于排名）
local KEY_COMPENDIUM   = "Archive_Comp"      -- 符箓图鉴（长字符串，存到PublicArchive）
local KEY_ACHIEVEMENT  = "Archive_Achv"      -- 成就解锁（长字符串，存到PublicArchive）
local KEY_SHOP_OWNED   = "Archive_Shop"      -- 自定义商城道具持有清单（长字符串，存到PublicArchive）
local KEY_MALL_OWNED   = "Archive_Mall"      -- 灵石购买商城道具持有清单（长字符串，存到PublicArchive）

-- ============================================================================
-- 内部工具：主机鉴权/字符串编解码/安全写入
-- ============================================================================
local function is_host(p) -- 定义函数is_host：判断入参玩家是否为“房主”（以槽位0判定）
    return CJ.GetPlayerId(p or CJ.GetLocalPlayer()) == 0 -- 返回布尔值：玩家ID是否为0
end -- 结束is_host定义

local function parse_set(str) -- 定义函数parse_set：解析“;”分隔的token集合为{[token]=true}
    local t = {} -- 初始化结果表
    if type(str) ~= "string" or #str == 0 then return t end -- 空串直接返回空表
    for token in string.gmatch(str, "[^;,%s]+") do -- 以“; , 空白”作为分隔符抓取token（兼容旧格式）
        t[tostring(token)] = true -- 将该token标记为已包含（统一转为字符串键）
    end -- 结束抓取循环
    return t -- 返回集合表
end -- 结束parse_set定义

local function encode_set(tbl) -- 定义函数encode_set：将{[token]=true}表编码为“token1;token2;token3”
    local parts = {} -- 片段数组
    for id, ok in pairs(tbl or {}) do if ok then parts[#parts + 1] = tostring(id) end end -- 将key入数组
    table.sort(parts, function(a,b) return tostring(a) < tostring(b) end) -- 按字典序排序以保持稳定
    return table.concat(parts, ";") -- 使用分号拼接返回
end -- 结束encode_set定义

local function parse_kv_list(str) -- 定义函数parse_kv_list：解析“id=count;id2=count2”格式到表{id=count}
    local t = {} -- 结果表
    if type(str) ~= "string" or #str == 0 then return t end -- 空串直接返回空表
    for pair in string.gmatch(str, "[^;]+") do -- 以“;”分割每对键值
        local id, ct = string.match(pair, "^(%d+)%=(%d+)$") -- 解析形如“数字=数字”
        if id and ct then t[tonumber(id)] = tonumber(ct) end -- 写入结果表
    end -- 结束分割循环
    return t -- 返回解析后的表
end -- 结束parse_kv_list定义

local function encode_kv_list(tbl) -- 定义函数encode_kv_list：将{id=count}表编码回“id=count;...”字符串
    local parts = {} -- 片段数组
    for id, ct in pairs(tbl or {}) do -- 遍历所有键值
        if ct and ct > 0 then parts[#parts + 1] = string.format("%d=%d", id, ct) end -- 仅记录正数
    end -- 结束遍历
    table.sort(parts, function(a,b) -- 排序以保持稳定
        local ai = tonumber(string.match(a, "^(%d+)=")) or 0
        local bi = tonumber(string.match(b, "^(%d+)=")) or 0
        return ai < bi
    end) -- 结束排序
    return table.concat(parts, ";") -- 以“;”连接返回
end -- 结束encode_kv_list定义

local function parse_key_count_list(str)
    local t = {}
    if type(str) ~= "string" or #str == 0 then return t end
    for pair in string.gmatch(str, "[^;]+") do
        local key, ct = string.match(pair, "^([^=;]+)%=(%d+)$")
        if key and ct then t[tostring(key)] = tonumber(ct) end
    end
    return t
end

local function encode_key_count_list(tbl)
    local parts = {}
    for key, ct in pairs(tbl or {}) do
        if type(key) == "string" and ct and ct > 0 then
            parts[#parts + 1] = string.format("%s=%d", key, ct)
        end
    end
    table.sort(parts, function(a, b) return tostring(a) < tostring(b) end)
    return table.concat(parts, ";")
end

local function save_public(p, key, value) -- 定义函数save_public：将长字符串存入PublicArchive
    japi.DzAPI_Map_SavePublicArchive(p, key, tostring(value or "")) -- 调用平台API保存长字符串
end -- 结束save_public定义

local function get_public(p, key) -- 定义函数get_public：读取PublicArchive的长字符串
    return japi.DzAPI_Map_GetPublicArchive(p, key) or "" -- 调用平台API读取长字符串（失败返回空串）
end -- 结束get_public定义

-- ============================================================================
-- 读接口（客户端/服务器皆可调用，不改全局状态）
-- ============================================================================
function M.GetStone(p) -- 定义函数GetStone：读取玩家灵石余额（整数）
    local s = japi.DzAPI_Map_GetServerValue(p, KEY_STONE) or "0" -- 从服务器值读取字符串
    return tonumber(s) or 0 -- 转为整数，失败返回0
end -- 结束GetStone定义

function M.GetPoints(p)
    local s = get_public(p, KEY_POINTS)
    return math.max(0, math.floor(tonumber(s) or 0))
end

function M.GetCompendiumSet(p) -- 定义函数GetCompendiumSet：读取图鉴解锁集合（返回{[id]=true}）
    return parse_set(get_public(p, KEY_COMPENDIUM)) -- 解析PublicArchive并返回集合表
end -- 结束GetCompendiumSet定义

function M.GetAchievementSet(p) -- 定义函数GetAchievementSet：读取成就解锁集合（返回{[id]=true}）
    return parse_set(get_public(p, KEY_ACHIEVEMENT)) -- 解析PublicArchive并返回集合表
end -- 结束GetAchievementSet定义

function M.GetShopOwnedMap(p) -- 定义函数GetShopOwnedMap：读取商城自定义道具清单（返回{id=count}）
    return parse_kv_list(get_public(p, KEY_SHOP_OWNED)) -- 解析PublicArchive并返回映射表
end -- 结束GetShopOwnedMap定义

function M.GetMallOwnedMap(p)
    return parse_key_count_list(get_public(p, KEY_MALL_OWNED))
end

function M.GetMallOwnedCount(p, key)
    local mp = M.GetMallOwnedMap(p)
    return tonumber(mp[tostring(key or "")]) or 0
end

-- ============================================================================
-- 写接口（仅主机在同步上下文调用；此处不做本地块）
-- ============================================================================
function M.SetStone(p, amount) -- 定义函数SetStone：设置灵石余额为指定值（主机调用）
    amount = math.max(0, math.floor(tonumber(amount) or 0)) -- 归一化为非负整数
    japi.DzAPI_Map_SaveServerValue(p, KEY_STONE, tostring(amount)) -- 保存到服务器值（字符串）
    return amount -- 返回新余额
end -- 结束SetStone定义

function M.AddStone(p, delta) -- 定义函数AddStone：增加（或减少）灵石余额（主机调用）
    local cur = M.GetStone(p) -- 读取当前余额
    local nv  = math.max(0, cur + math.floor(tonumber(delta) or 0)) -- 计算新值并确保非负
    japi.DzAPI_Map_SaveServerValue(p, KEY_STONE, tostring(nv)) -- 回写新值
    return nv -- 返回新余额
end -- 结束AddStone定义

function M.AddPoints(p, delta)
    local add = math.max(0, math.floor(tonumber(delta) or 0))
    local cur = M.GetPoints(p)
    local nv = cur + add
    save_public(p, KEY_POINTS, tostring(nv))
    return nv
end

function M.UnlockCompendium(p, talismanId) -- 定义函数UnlockCompendium：解锁指定符箓图鉴（主机调用）
    local set = M.GetCompendiumSet(p) -- 读取当前集合
    talismanId = tostring(talismanId or "") -- 解析ID为字符串（支持字母/数字/下划线）
    if talismanId == "" then return false end -- 非法ID直接返回
    if set[talismanId] then return true end -- 已解锁则直接返回true
    set[talismanId] = true -- 标记为已解锁
    save_public(p, KEY_COMPENDIUM, encode_set(set)) -- 回写PublicArchive
    return true -- 返回成功
end -- 结束UnlockCompendium定义

function M.UnlockAchievement(p, achvId) -- 定义函数UnlockAchievement：解锁指定成就（主机调用）
    local set = M.GetAchievementSet(p) -- 读取当前集合
    achvId = tonumber(achvId) or 0 -- 解析ID
    if achvId <= 0 then return false end -- 非法ID直接返回
    if set[achvId] then return true end -- 已解锁则直接返回true
    set[achvId] = true -- 标记为已解锁
    save_public(p, KEY_ACHIEVEMENT, encode_set(set)) -- 回写PublicArchive
    return true -- 返回成功
end -- 结束UnlockAchievement定义

function M.AddShopOwned(p, itemId, count) -- 定义函数AddShopOwned：增加自定义商城道具数量（主机调用）
    itemId = tonumber(itemId) or 0 -- 解析道具ID
    count  = math.floor(tonumber(count) or 0) -- 解析数量
    if itemId <= 0 or count == 0 then return false end -- 非法入参返回
    local mp = M.GetShopOwnedMap(p) -- 读取映射
    mp[itemId] = math.max(0, (mp[itemId] or 0) + count) -- 增加数量并确保非负
    save_public(p, KEY_SHOP_OWNED, encode_kv_list(mp)) -- 回写映射
    return true -- 返回成功
end -- 结束AddShopOwned定义

function M.ConsumeShopOwned(p, itemId, count) -- 定义函数ConsumeShopOwned：消耗自定义商城道具（主机调用）
    itemId = tonumber(itemId) or 0 -- 解析道具ID
    count  = math.floor(tonumber(count) or 1) -- 解析数量（默认1）
    if itemId <= 0 or count <= 0 then return false end -- 非法入参返回
    local mp = M.GetShopOwnedMap(p) -- 读取映射
    local cur = mp[itemId] or 0 -- 当前数量
    if cur < count then return false end -- 数量不足返回失败
    mp[itemId] = cur - count -- 扣减数量
    save_public(p, KEY_SHOP_OWNED, encode_kv_list(mp)) -- 回写映射
    return true -- 返回成功
end -- 结束ConsumeShopOwned定义

function M.AddMallOwned(p, key, count)
    key = tostring(key or "")
    count = math.floor(tonumber(count) or 0)
    if key == "" or count == 0 then return false end
    local mp = M.GetMallOwnedMap(p)
    mp[key] = math.max(0, (mp[key] or 0) + count)
    save_public(p, KEY_MALL_OWNED, encode_key_count_list(mp))
    return true
end

function M.ConsumeMallOwned(p, key, count)
    key = tostring(key or "")
    count = math.floor(tonumber(count) or 1)
    if key == "" or count <= 0 then return false end
    local mp = M.GetMallOwnedMap(p)
    local cur = mp[key] or 0
    if cur < count then return false end
    mp[key] = cur - count
    save_public(p, KEY_MALL_OWNED, encode_key_count_list(mp))
    return true
end

-- ============================================================================
-- 同步通道：UI通过 Event.emitSync("ARCH", "CMD,arg1,arg2") 请求主机操作
-- ============================================================================
local SYNC_PREFIX = "ARCH" -- 定义同步前缀字符串（大写短词，易于识别和过滤）

local function handle_sync(p, data) -- 定义函数handle_sync：处理收到的同步请求（仅在主机调用）
    if not is_host(CJ.GetLocalPlayer()) then return true end -- 若当前不是房主机则直接返回（只允许房主处理）
    data = tostring(data or "") -- 将入参数据转为字符串
    local cmd, a1, a2 = string.match(data, "^([A-Z_]+),?([^,]*),?([^,]*)$") -- 解析“CMD,arg1,arg2”三段
    if not cmd then return true end -- 未解析到命令直接返回
    local pid = CJ.GetPlayerId(p) + 1 -- 触发玩家ID（1基，用于日志）
    if cmd == "STONE_ADD" then -- 命令：增加灵石
        local delta = tonumber(a1) or 0 -- 解析增量
        local nv = M.AddStone(p, delta) -- 执行增加
        CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cff80ffff[存档]|r 灵石变更：%+d → 余额:%d"):format(delta, nv)) -- 提示玩家
    elseif cmd == "STONE_SET" then -- 命令：设置灵石
        local val = tonumber(a1) or 0 -- 解析目标值
        local nv = M.SetStone(p, val) -- 执行设置
        CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cff80ffff[存档]|r 灵石设为：%d"):format(nv)) -- 提示玩家
    elseif cmd == "COMP_UNLOCK" then -- 命令：解锁图鉴条目
        local tid = tonumber(a1) or 0 -- 解析符箓ID
        if M.UnlockCompendium(p, tid) then -- 执行解锁
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cffffff00图鉴解锁：|r%d"):format(tid)) -- 提示玩家
        end -- 结束成功分支
    elseif cmd == "ACHV_UNLOCK" then -- 命令：解锁成就
        local aid = tonumber(a1) or 0 -- 解析成就ID
        if M.UnlockAchievement(p, aid) then -- 执行解锁
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cffffcc00成就达成：|r%d"):format(aid)) -- 提示玩家
        end -- 结束成功分支
    elseif cmd == "SHOP_ADD" then -- 命令：发放商城道具（自定义）
        local iid = tonumber(a1) or 0 -- 解析道具ID
        local ct  = tonumber(a2) or 1 -- 解析数量
        if M.AddShopOwned(p, iid, ct) then -- 执行增加
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cffff99ff获得道具：|r%d × %d"):format(iid, ct)) -- 提示玩家
        end -- 结束成功分支
    elseif cmd == "SHOP_CONSUME" then -- 命令：消耗商城道具（自定义）
        local iid = tonumber(a1) or 0 -- 解析道具ID
        local ct  = tonumber(a2) or 1 -- 解析数量
        if M.ConsumeShopOwned(p, iid, ct) then -- 执行消耗
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cffff99ff消耗道具：|r%d × %d"):format(iid, ct)) -- 提示玩家
        else -- 失败提示
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, "|cffff0000道具数量不足|r") -- 提示失败
        end -- 结束分支
    elseif cmd == "BUY_STONE" then
        local key = tostring(a1 or "")
        local defs = require("mall.product_defs")
        local grant = require("mall.grant_service")
        local cfg = defs.GetPlatformProductByKey(key)
        if not cfg then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, "|cffff0000[商城]|r 商品不存在")
            return true
        end
        local stone_price = math.max(0, math.floor(tonumber(a2) or 0))
        local expect_price = math.max(0, math.floor((tonumber(cfg.price) or 0) * 1000))
        if stone_price ~= expect_price then
            stone_price = expect_price
        end
        local cur = M.GetStone(p)
        if cur < stone_price then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, "|cffff0000[商城]|r 灵石不足！")
            return true
        end
        local ok, err = grant.OnStonePurchase(p, cfg)
        if not ok then
            CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, tostring(err or "|cffff0000[商城]|r 购买失败"))
            return true
        end
        local nv = M.AddStone(p, -stone_price)
        CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, string.format("|cff00ff00[商城]|r 灵石购买成功，扣除 %d 灵石，余额 %d", stone_price, nv))
    else -- 未知命令
        CJ.DisplayTimedTextToPlayer(p, 0, 0, 2.0, ("|cffff0000未知存档命令：|r%s"):format(cmd)) -- 打印未知命令
    end -- 结束命令分派
    print(string.format("[ARCH] host-handle cmd=%s from pid=%d args=(%s,%s)", tostring(cmd), pid, tostring(a1), tostring(a2))) -- 打印日志
    return true -- 返回true结束处理
end -- 结束handle_sync定义

-- ============================================================================
-- 初始化/卸载/热更
-- ============================================================================
function M.InitSync() -- 定义函数InitSync：注册同步前缀与处理逻辑
    Event.registerSync(SYNC_PREFIX, handle_sync) -- 注册同步通道“ARCH”并绑定处理函数
    print("[ARCH] SaveRuntime 初始化完成：已注册同步通道 ARCH") -- 打印初始化日志
end -- 结束InitSync定义

function M.OnReload() -- 定义函数OnReload：热更新钩子（重新注册通道）
    M.InitSync() -- 再次注册同步（registerSync内部具备覆盖能力）
end -- 结束OnReload定义

return M -- 返回模块导出表
