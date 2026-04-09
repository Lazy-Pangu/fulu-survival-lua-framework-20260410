local CJ = require "jass.common" -- 引入JASS通用库，提供玩家相关接口（用于获取本地玩家ID等）
local japi -- 声明japi扩展库变量（DzAPI），用于同步状态到服务器（当需要一致性时）
pcall(function() japi = require "jass.japi" end) -- 安全加载japi扩展库（失败则为nil，以便降级处理）

local Core  = require "ui.core" -- 引入UI.Core底层封装模块（safeCall等通用工具）
local Event = require "ui.event" -- 引入UI.Event事件总线模块（本地事件与同步发送能力）

local M = {} -- 定义模块导出表M（UI.State）：提供响应式状态与监听能力（每玩家独立）

local stateIndex = 0 -- 定义状态对象自增长ID计数器（用于唯一标识与可选同步编码）

-- 工具：获取本地玩家ID（0基整数），用于区分各玩家的本地状态上下文
local function getLocalPid() -- 定义函数getLocalPid：返回本地玩家的索引ID
    return CJ.GetPlayerId(CJ.GetLocalPlayer()) -- 调用原生接口获取本地玩家索引（0基）
end -- 结束getLocalPid函数定义

-- 构造：创建一个响应式状态对象（初始值与可选绑定的玩家ID，默认绑定本地玩家）
function M.create(initialValue, playerId) -- 定义函数create：生成响应式状态对象并返回
    stateIndex = stateIndex + 1 -- 自增长状态ID计数器+1（确保唯一）
    local sid = stateIndex -- 读取当前状态对象的唯一ID（便于日志与同步编码）
    local pid = (playerId ~= nil) and tonumber(playerId) or getLocalPid() -- 解析绑定的玩家ID，默认本地玩家
    local watchers = {} -- 定义监听器表：key为监听ID，value为回调函数（便于解绑）
    local watchIndex = 0 -- 定义监听器自增长ID计数器（该状态对象内部独立计数）
    local value = initialValue -- 定义当前状态值为初始值（可为任意Lua值）

    -- 方法：获取当前状态值（仅本地读取，不触发任何更新）
    local function get() -- 定义函数get：返回当前状态值
        return value -- 返回当前状态值（保持原样）
    end -- 结束get函数定义

    -- 方法：设置状态值（本地更新），并通知所有监听器；仅表现层使用，不改变全局状态
    local function set(newValue) -- 定义函数set：为当前状态设置新值并触发监听回调
        value = newValue -- 更新内部状态值为传入的新值（本地上下文）
        for id, fn in pairs(watchers) do -- 遍历所有监听器回调
            Core.safeCall(fn, value, sid, pid) -- 通过safeCall调用监听器，传递新值与状态ID/玩家ID（避免崩溃）
        end -- 结束监听通知循环
        return true -- 返回true表示本地更新与通知完成
    end -- 结束set函数定义

    -- 方法：设置状态值并发起同步（需要一致性时使用），由服务器端处理后再通知各端更新
    local function setSync(newValue, prefix) -- 定义函数setSync：通过DzSyncData将状态更新请求发送至服务器
        if not Core.isJapiAvailable() then return false end -- 若japi不可用则返回false（无法同步）
        local pf = tostring(prefix or "UI_STATE") -- 解析同步前缀，默认UI_STATE（可按业务覆盖）
        local payload = string.format("sid=%d;pid=%d;val=%s", sid, pid, tostring(newValue)) -- 组装数据载荷（字符串编码）
        return Event.emitSync(pf, payload) -- 调用UI.Event的emitSync发送同步数据（请求服务器处理）
    end -- 结束setSync函数定义

    -- 方法：绑定监听器（回调接收参数：新值、状态ID、玩家ID），返回监听ID用于解绑
    local function watch(callback) -- 定义函数watch：为当前状态绑定监听回调
        if type(callback) ~= "function" then return nil end -- 防御性校验：回调必须为函数
        watchIndex = watchIndex + 1 -- 监听器ID自增+1（确保唯一）
        watchers[watchIndex] = callback -- 将回调函数存入监听器表（以ID为键）
        return watchIndex -- 返回监听器ID（供调用方解绑使用）
    end -- 结束watch函数定义

    -- 方法：解绑监听器（通过监听ID移除），返回boolean表示是否成功
    local function unwatch(id) -- 定义函数unwatch：解绑指定ID的监听器
        local idx = tonumber(id) -- 解析监听ID为数字
        if not idx or not watchers[idx] then return false end -- 若ID非法或不存在回调则返回false
        watchers[idx] = nil -- 将监听器位置置nil（移除回调引用）
        return true -- 返回true表示解绑成功
    end -- 结束unwatch函数定义

    -- 方法：销毁状态对象（清理监听器与内部引用），返回boolean表示是否成功
    local function destroy() -- 定义函数destroy：销毁当前状态对象以释放资源
        watchers = {} -- 将监听器表重置为空（移除回调引用）
        value = nil -- 将状态值置nil（释放引用）
        return true -- 返回true表示已清理完成
    end -- 结束destroy函数定义

    -- 返回状态对象：包含查询/更新/同步/监听/解绑/销毁等方法
    return { -- 返回一个表表示状态对象（面向过程风格，便于使用）
        id = sid, -- 暴露状态对象ID（用于日志与同步编码）
        pid = pid, -- 暴露绑定的玩家ID（用于区分本地上下文）
        get = get, -- 暴露get方法（读取当前状态值）
        set = set, -- 暴露set方法（本地更新并通知监听）
        setSync = setSync, -- 暴露setSync方法（通过同步请求服务器更新）
        watch = watch, -- 暴露watch方法（绑定监听器）
        unwatch = unwatch, -- 暴露unwatch方法（解绑监听器）
        destroy = destroy, -- 暴露destroy方法（销毁状态对象）
    } -- 结束返回状态对象表定义
end -- 结束create函数定义

-- 初始化：状态模块无需全局初始化，保留提示便于调试
function M.Init() -- 定义函数Init：模块初始化入口（打印提示）
    print("[UI.State] 响应式状态就绪") -- 打印中文提示说明状态模块已就绪（仅调试）
end -- 结束Init函数定义

-- 销毁：当前模块为轻量工具，无全局资源需要清理，保留提示
function M.Destroy() -- 定义函数Destroy：模块卸载入口（打印提示）
    print("[UI.State] 无需清理的资源") -- 打印中文提示（与Init配套，便于热更观察）
end -- 结束Destroy函数定义

-- 热更新钩子：执行Destroy后再Init，保证打印顺序清晰（状态对象由调用方自行管理）
function M.OnReload() -- 定义函数OnReload：热更回调入口
    M.Destroy() -- 调用Destroy（无全局资源，但形成统一流程）
    M.Init() -- 调用Init以打印就绪提示
end -- 结束OnReload函数定义

return M -- 返回模块导出表M（供其它模块require使用响应式状态能力）
