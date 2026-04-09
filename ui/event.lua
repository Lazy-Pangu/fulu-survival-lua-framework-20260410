local CJ = require "jass.common" -- 引入JASS通用库，用于创建触发器与获取玩家等原生操作
local japi -- 声明japi扩展库变量，用于调用DzSync相关同步接口与UI事件注册
pcall(function() japi = require "jass.japi" end) -- 安全加载japi，避免在不支持环境下崩溃（失败则japi为nil）

local Core = require "ui.core" -- 引入UI.Core底层封装模块，用于safeCall与根UI等通用能力

local M = {} -- 定义模块导出表M（UI.Event）：提供全局事件总线与同步事件注册能力

local localHandlers = {} -- 定义本地事件处理器表：key为事件名，value为监听列表（数组形式）
local handlerIndex   = 0 -- 定义监听器自增长ID计数器，用于唯一标识与解绑
local idMap          = {} -- 定义ID到监听器记录的映射表（便于off解绑）

local syncTriggers   = {} -- 定义同步前缀到触发器映射表：key为prefix，value为触发器句柄
local syncHandlers   = {} -- 定义同步前缀到回调映射表：key为prefix，value为处理函数

-- 工具：获取本地玩家ID（0基或1基均可，此处采用原生GetPlayerId返回的0基整数）
local function getLocalPid() -- 定义函数getLocalPid：返回当前本地玩家的索引ID（0基）
    return CJ.GetPlayerId(CJ.GetLocalPlayer()) -- 调用原生接口获取本地玩家ID（确保跨端一致）
end -- 结束getLocalPid函数定义

-- 订阅：绑定本地事件监听（可选限定playerId，仅当本地玩家ID匹配时触发），返回监听ID
function M.on(eventName, callback, playerId) -- 定义函数on：订阅本地事件，返回监听器ID用于解绑
    local name = tostring(eventName or "") -- 将事件名规范为字符串，默认空
    if name == "" or type(callback) ~= "function" then return nil end -- 防御性校验：事件名与回调必须有效
    local list = localHandlers[name] -- 读取该事件名的监听列表
    if not list then list = {}; localHandlers[name] = list end -- 若不存在则创建新列表并回写
    handlerIndex = handlerIndex + 1 -- 监听器ID自增以保证唯一性
    local rec = { id = handlerIndex, fn = callback, pid = playerId } -- 组装记录：包含ID、回调与限定玩家ID（可nil）
    list[#list + 1] = rec -- 将记录追加到监听列表尾部（保证触发顺序稳定）
    idMap[handlerIndex] = { name = name, pos = #list } -- 建立ID到事件名与位置的索引（便于解绑）
    return handlerIndex -- 返回监听器ID，调用方可用于后续off解绑
end -- 结束on函数定义

-- 解绑：通过监听ID移除本地事件监听（若ID不存在则忽略），返回boolean表示是否成功
function M.off(id) -- 定义函数off：解绑指定监听ID的本地事件监听器
    local idx = tonumber(id) -- 将传入ID转为数字
    local map = idMap[idx] -- 读取ID映射记录
    if not map then return false end -- 若不存在映射记录则返回false（无事可做）
    local list = localHandlers[map.name] -- 获取该事件名的监听列表
    if not list or not list[map.pos] then -- 若列表或位置非法
        idMap[idx] = nil -- 清理ID映射，以免内存泄漏
        return false -- 返回false表示未解绑任何有效监听
    end -- 结束列表与位置校验
    list[map.pos] = nil -- 将该位置的监听记录置nil（不重排，保持触发索引稳定）
    idMap[idx] = nil -- 清理ID映射记录
    return true -- 返回true表示解绑成功
end -- 结束off函数定义

-- 触发：在本地触发事件（仅表现用），限定玩家ID不匹配时跳过；按监听器添加顺序调用
function M.emit(eventName, ...) -- 定义函数emit：触发本地事件，传递可变参数到监听回调
    local name = tostring(eventName or "") -- 解析事件名为字符串
    local list = localHandlers[name] -- 读取该事件的监听列表
    if not list then return false end -- 若不存在监听列表则返回false（无监听）
    local pid = getLocalPid() -- 读取当前本地玩家ID（用于限定触发）
    for i = 1, #list do -- 遍历监听列表
        local rec = list[i] -- 读取当前监听记录
        if rec and (rec.pid == nil or rec.pid == pid) then -- 若记录有效且玩家限制为空或匹配本地玩家ID
            Core.safeCall(rec.fn, ...) -- 通过UI.Core的safeCall安全调用回调函数（防止崩溃）
        end -- 结束匹配触发分支
    end -- 结束遍历循环
    return true -- 返回true表示已尝试触发所有本地监听
end -- 结束emit函数定义

-- 同步：向主机发送同步数据（前缀prefix与字符串data），用于请求执行会影响全局状态的操作
function M.emitSync(prefix, data) -- 定义函数emitSync：通过DzSyncData将数据发送给服务器端触发器
    if not (Core.isJapiAvailable() and prefix and data) then return false end -- 防御性校验：japi/前缀/数据均必须有效
    local pf = tostring(prefix) -- 解析前缀为字符串（Dz要求字符串前缀）
    local dt = tostring(data) -- 解析数据为字符串（Dz同步接口仅支持字符串）
    local fn = function() japi.DzSyncData(pf, dt) end -- 定义闭包：执行同步发送动作
    Core.safeCall(fn) -- 安全调用同步发送（避免异常崩溃）
    return true -- 返回true表示已发送同步数据
end -- 结束emitSync函数定义

-- 注册：在服务器端注册同步前缀监听，并绑定处理回调（回调入参：player与data字符串）
function M.registerSync(prefix, handler) -- 定义函数registerSync：注册服务器端同步前缀与处理逻辑
    if not (Core.isJapiAvailable() and type(handler) == "function" and prefix) then return false end -- 防御性校验
    local pf = tostring(prefix) -- 解析前缀为字符串（保证稳定）
    if syncTriggers[pf] then -- 若此前已注册该前缀
        syncHandlers[pf] = handler -- 更新处理回调（允许热更重绑）
        return true -- 返回true表示更新完成
    end -- 结束已注册分支
    local trg = CJ.CreateTrigger() -- 创建触发器句柄用于注册同步事件（服务器端）
    syncTriggers[pf] = trg -- 保存触发器到映射表中（按前缀索引）
    syncHandlers[pf] = handler -- 保存处理回调函数到映射表（按前缀索引）
    local fn_reg = function() japi.DzTriggerRegisterSyncData(trg, pf, true) end -- 定义闭包：注册同步前缀（server=true）
    Core.safeCall(fn_reg) -- 安全调用注册同步前缀
    CJ.TriggerAddCondition(trg, CJ.Condition(function() -- 绑定条件回调（Dz同步事件在条件阶段读取数据最稳定）
        local p = japi.DzGetTriggerSyncPlayer() -- 读取触发该同步的玩家句柄（用于鉴权或归属）
        local dt = japi.DzGetTriggerSyncData() -- 读取同步的数据字符串（格式自定义）
        local h = syncHandlers[pf] -- 根据前缀读取当前绑定的处理回调（允许热更期间更新）
        if h then Core.safeCall(h, p, dt) end -- 若存在处理回调则安全调用之（此处属于服务器端同步逻辑）
        return true -- 返回true以满足条件函数签名（不影响后续执行）
    end)) -- 结束条件注册并传入匿名函数（注意此逻辑为服务器端执行，允许改变全局状态）
    return true -- 返回true表示注册完成
end -- 结束registerSync函数定义

-- 初始化：当前模块为轻量事件总线，无需额外初始化，保留打印用于调试
function M.Init() -- 定义函数Init：模块初始化入口（打印提示）
    print("[UI.Event] 事件总线就绪") -- 打印中文提示，说明事件总线模块已就绪（仅调试）
end -- 结束Init函数定义

-- 卸载：清理同步触发器与本地监听（热更或退出时调用），避免句柄与内存泄漏
function M.Destroy() -- 定义函数Destroy：模块卸载入口（释放资源）
    for pf, trg in pairs(syncTriggers) do -- 遍历已注册的同步触发器映射表
        if trg then CJ.DestroyTrigger(trg) end -- 若触发器有效则销毁之（释放原生句柄）
        syncTriggers[pf] = nil -- 清理映射表中的触发器引用（避免悬挂）
        syncHandlers[pf] = nil -- 清理对应的处理回调引用（便于GC）
    end -- 结束同步触发器清理循环
    localHandlers = {} -- 重置本地事件处理器总表为空（移除所有监听）
    handlerIndex = 0 -- 重置监听器ID计数器为0（下次重新计数）
    idMap = {} -- 重置ID映射表为空（释放引用）
    print("[UI.Event] 事件总线资源已清理") -- 打印中文提示，说明已完成资源清理（仅调试）
end -- 结束Destroy函数定义

-- 热更新钩子：收到热更时，执行Destroy后再Init，确保触发器不重复注册且状态干净
function M.OnReload() -- 定义函数OnReload：热更回调入口（由热更系统调用）
    M.Destroy() -- 调用Destroy清理现有资源（触发器/监听器）
    M.Init() -- 调用Init重新初始化模块状态（打印提示）
end -- 结束OnReload函数定义

return M -- 返回模块导出表M（供其它模块require使用事件与同步能力）
