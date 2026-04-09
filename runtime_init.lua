local console = require "jass.console"

-- 全局配置开关
-- ============================================================================
local CONFIG = {
    ENABLE_CONSOLE = false     -- 是否开启控制台窗口    -- 是否允许全局 print 打印日志
}

_G.RUNTIME_CONFIG = CONFIG
_G.ENABLE_DEV_TOOLS = CONFIG.ENABLE_CONSOLE

-- 根据配置决定是否开启控制台
console.enable = CONFIG.ENABLE_CONSOLE

-- 重写全局 print 函数，受 CONFIG.ENABLE_PRINT 控制
local original_print = print
_G.print = function(...)
    if not CONFIG.ENABLE_CONSOLE then return end
    
    local args = {...}
    local parts = {}
    for i = 1, select('#', ...) do
        parts[i] = tostring(args[i])
    end
    original_print(table.concat(parts, "\t"))
end

-- 确保 package.path 包含当前目录和子目录，以便正确加载模块
-- 注意：在 War3 中，路径分隔符通常是 / 或 \，视环境而定
-- 添加 ?.lua 和 ?/init.lua 以支持标准模块加载
local root = ""
if package.path then
    -- 移除多余的路径，避免生成 talisman_system/talisman_system...
    -- 只要保留标准的 ?.lua 即可，require 'talisman_system.xxx' 会自动转换为 talisman_system\xxx.lua
    package.path = package.path .. ";?.lua;?/init.lua"
else
    package.path = "?.lua;?/init.lua"
end

local runtime = require "jass.runtime"
local Telemetry = nil
pcall(function()
    Telemetry = require "platform.telemetry"
end)

-- 注册错误回调函数，当执行lua发生错误时，会调用此函数。
-- 注：注册此函数会略微增加运行时消耗（即使没有发生错误）。
function runtime.error_handle(msg)
    if Telemetry and Telemetry.ReportLuaError then
        pcall(Telemetry.ReportLuaError)
    end
    print("---------------------------------------") -- 分隔线：错误信息开始
    print("               LUA 错误               ") -- 中文化提示：Lua错误标题
    print("---------------------------------------") -- 分隔线：标题边框
    print(tostring(msg) .. "\n") -- 打印错误消息内容
    print(debug.traceback()) -- 打印错误堆栈跟踪
    print("---------------------------------------") -- 分隔线：错误信息结束
end

--
-- 设定调用cj函数返回的handle的type。(默认值为2)
-- 安全性依次递增，同时效率也会依次下降。
-- 0： 返回number。
---- 没有任何额外的安全性控制。
--
-- 1： 返回lightuserdata。
---- 只能判断是否相等，无法比较大小，并且不能隐式转换为整数。这和jass内的行为保持一致。
---- 但支持tostring，可以用于debug。
--
-- 2： 返回userdata。
---- lua持有handle时会增加handle的引用计数，并在__gc元方法中释放handle。
---- 0不再能被隐式转换为nil，对应jass里的null请使用nil。
--
runtime.handle_level = 2

-- 开启此项(默认开启)，调用jass.xxx/japi.xxx发生崩溃时，会生产一个lua错误，并忽略这个崩溃。
-- 你可以注册jass_ext.runtime.error_handle，来获得这个错误。
-- 注：开启此项会略微增加运行时消耗（即使没有发生错误）。
runtime.catch_crash = true

-- 此项默认为开启。common.j中包含sleep操作的函数有4个，TriggerSleepAction/TriggerSyncReady
-- /TriggerWaitForSound/SyncSelections。当此项为false时，lua引擎会忽略这4个函数的调用，并给
-- 予运行时警告。当此项为true时，这4个函数将会得到正确的执行。
-- 注：开启此项会增加运行时消耗，即使你没有使用这4个函数。
runtime.sleep = true
