local CJ = require "jass.common" -- 引入JASS通用库，提供触发器/计时器/玩家等原生接口（用于生命周期管理）
local japi -- 声明japi扩展库变量（DzAPI/XAPI），用于UI创建与同步（在不同环境下可能不可用）
pcall(function() japi = require "jass.japi" end) -- 安全加载japi扩展库，失败则为nil（便于兼容降级）

local Core  = require "ui.core" -- 引入UI.Core模块（底层UI封装：创建/锚点/尺寸/安全调用）
local Event = require "ui.event" -- 引入UI.Event模块（事件总线与同步注册）
local State = require "ui.state" -- 引入UI.State模块（响应式状态工具）

-- 组件模块
local DrawingUI  = require "ui.components.drawing"
local HUDUI      = require "ui.components.hud"
local BackpackUI = require "ui.components.backpack"
local DamageFloat = require "ui.components.damage_float"
local SavePanel = require "ui.components.save_panel"
local DifficultyUI = require "ui.components.difficulty_select" -- 难度选择
local HeroSelectUI = require "ui.components.hero_select" -- 英雄选择
local Scoreboard = require "ui.components.scoreboard" -- 计分板（玩家名/灵石）

local M = {} -- 定义模块导出表M（UI.Manager）：负责UI系统生命周期与集中管理

local __inited = false -- 定义模块级初始化标记（避免重复Init导致资源重复创建与事件重复绑定）
local __reloading = false -- 定义模块级重载锁（避免重载过程中被再次重载导致递归与重复日志）
local frames   = {} -- 定义全局控件注册表（数组形式），用于批量销毁（避免句柄泄漏）
local timers   = {} -- 定义全局计时器注册表（数组形式），用于统一销毁（避免句柄泄漏）

-- 工具：注册一个需要集中管理的控件句柄（供Init创建时记录，Destroy统一清理）
local function registerFrame(f) -- 定义函数registerFrame：将控件句柄记录到全局表中
    if not f then return end -- 若句柄为空则直接返回（防御性）
    frames[#frames + 1] = f -- 将控件句柄追加到frames末尾（便于后续批量销毁）
end -- 结束registerFrame函数定义

-- 工具：注册一个需要集中管理的计时器句柄（供Init创建时记录，Destroy统一清理）
local function registerTimer(t) -- 定义函数registerTimer：将计时器句柄记录到全局表中
    if not t then return end -- 若计时器为空则直接返回（防御性）
    timers[#timers + 1] = t -- 将计时器句柄追加到timers末尾（便于后续统一销毁）
end -- 结束registerTimer函数定义

-- 初始化：启动UI核心模块与事件模块，并创建一个简单的根文本用于确认加载（纯表现，异步）
function M.Init() -- 定义函数Init：UI系统初始化入口（在main.lua中调用一次）
    if __inited then return end -- 若已初始化则直接返回，避免重复执行
    __inited = true -- 标记初始化完成（后续调用将被忽略）
    Core.OnReload() -- 调用Core的热更提示（不改变状态，仅打印，便于调试确认加载顺序）
    Event.Init() -- 初始化事件总线模块（轻量，无状态，打印提示）
    State.Init() -- 初始化状态模块（轻量，无状态，打印提示）

    -- 重新require子组件模块以捕获热更新后的新代码（避免持有旧引用）
    DrawingUI  = require "ui.components.drawing" -- 重新加载绘制面板模块（返回最新模块表）
    HUDUI      = require "ui.components.hud"     -- 重新加载HUD模块（按钮/图标，位置/贴图随改随生效）
    BackpackUI = require "ui.components.backpack" -- 重新加载背包模块（控件/事件绑定刷新）
    SavePanel  = require "ui.components.save_panel" -- 重新加载存档面板模块（控件/事件绑定刷新）
    DifficultyUI = require "ui.components.difficulty_select"
    HeroSelectUI = require "ui.components.hero_select"
    
    -- 初始化业务逻辑与UI组件
    DrawingUI.init() -- 执行绘制面板初始化（使用最新模块内逻辑创建/更新控件）
    HUDUI.init() -- 执行HUD初始化（使用最新模块内逻辑创建/更新控件）
    BackpackUI.init() -- 执行背包初始化（使用最新模块内逻辑创建/更新控件）
    SavePanel.init() -- 执行存档面板初始化（仅创建，不默认显示）
    DamageFloat.init() -- 初始化伤害漂浮系统（订阅伤害事件并显示特效数字）
    Scoreboard.init() -- 初始化计分板（创建多面板并开始定时刷新玩家名/灵石）
    
    -- 注册难度与英雄选择的同步逻辑
    if DifficultyUI.registerSyncHandler then DifficultyUI.registerSyncHandler() end
    if HeroSelectUI.registerSyncHandler then HeroSelectUI.registerSyncHandler() end
    
    -- 启动难度选择UI（全员可见，但仅房主可操作）
    -- 由于是同步逻辑，所有客户端均执行 init -> 内部判断显示逻辑
    DifficultyUI.init()

    if Core.isJapiAvailable() then -- 若UI扩展库可用则创建一个提示文本控件（纯表现）
       print("[UI.Manager] japi可用，UI框架已加载（Core/Event/State/Manager）") -- 打印中文提示：UI框架四大模块已加载
    else -- 若UI扩展库不可用（例如原生或禁用环境）
        print("[UI.Manager] japi不可用，UI仅限逻辑与同步能力，跳过创建显示控件") -- 打印中文提示：仅加载逻辑模块
    end -- 结束UI扩展库可用性分支
    if _G.__UI_DEBUG_MODE then -- 若当前启用了UI调试模式（由聊天命令 -t ui 切换）
        local okD, Draw = pcall(require, "ui.components.drawing") -- 安全加载绘符台模块（用于强制显示面板）
        if okD and type(Draw) == "table" and type(Draw.show) == "function" then -- 若绘符台模块有效且包含show函数
            pcall(Draw.show, true) -- 强制显示绘符台主面板，确保重载后仍保持可见（便于持续微调）
        end -- 结束显示调用块
    end -- 结束UI调试模式显示块
    print("[UI.Manager] UI系统初始化完成") -- 打印中文提示：UI框架初始化流程结束
end -- 结束Init函数定义

-- 卸载：销毁集中管理的所有控件与计时器，并调用子模块的Destroy（热更或退出时执行）
function M.Destroy() -- 定义函数Destroy：UI系统卸载入口（释放所有资源）
    for i = 1, #frames do -- 遍历所有已注册的控件句柄
        local f = frames[i] -- 读取当前控件句柄
        if f then Core.destroyFrame(f) end -- 若有效则调用Core销毁控件（释放句柄）
        frames[i] = nil -- 置nil以释放Lua侧引用（便于GC）
    end -- 结束控件销毁循环
    for i = 1, #timers do -- 遍历所有已注册的计时器句柄
        local t = timers[i] -- 读取当前计时器句柄
        if t then CJ.DestroyTimer(t) end -- 若有效则销毁计时器（释放原生资源）
        timers[i] = nil -- 置nil以释放Lua侧引用（便于GC）
    end -- 结束计时器销毁循环
    Event.Destroy() -- 调用事件总线的Destroy以销毁同步触发器与本地监听（避免泄漏）
    State.Destroy() -- 调用状态模块的Destroy（当前无全局资源，形成统一流程）
    
    -- 销毁特定UI
    if DifficultyUI.destroy then DifficultyUI.destroy() end
    if HeroSelectUI.destroy then HeroSelectUI.destroy() end
    if SavePanel.destroy then SavePanel.destroy() end
    if Scoreboard.destroy then Scoreboard.destroy() end

    __inited = false -- 重置初始化标记为false（允许后续重新Init）
    print("[UI.Manager] UI系统资源已清理") -- 打印中文提示：UI框架卸载流程结束
end -- 结束Destroy函数定义

-- 热更新钩子：在模块被热更重载时，执行Destroy后再Init，避免重复注册与句柄泄漏
function M.OnReload() -- 定义函数OnReload：热更回调入口（由热更系统调用）
    if __reloading then return end -- 若当前已在重载流程中则直接返回（防止并发/递归触发）
    __reloading = true -- 写入“正在重载”锁定标记（开始重载流程）
    M.Destroy() -- 先执行Destroy以清理旧资源（控件/计时器/触发器）
    M.Init() -- 再执行Init以重建新资源（保证状态干净且稳定）
    __reloading = false -- 重载完成后释放锁（允许后续重载）
end -- 结束OnReload函数定义

return M -- 返回模块导出表M（供main.lua或其它模块require后调用Init/Destroy等接口）
