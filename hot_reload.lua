-- 热更新模块 (Hot Reload System)
-- Author: Trae AI
-- Date: 2026-01-28
-- 描述：每秒检测指定目录下的 Lua 文件变化，并自动重载。

local jass = require 'jass.common'
local HotReload = {}
local reloadTimer = nil
 
-- ============================================================================
-- 配置
-- ============================================================================
local CONFIG = {
    INTERVAL = 1.0, -- 检测间隔 (秒)
    ROOT_PATH = "e:\\KKWE - 副本\\example(演示地图)\\JAPI\\lua - 副本\\符箓生存地图lua框架\\", -- 监听的根目录 (请根据实际情况调整)
    -- 需要监听的文件列表 (相对路径或模块名)
    -- 注意：只能重载纯逻辑模块，如果有触发器注册逻辑，重载可能会导致重复注册！
    WATCH_LIST = {
        "talisman_draw", -- 绘制模块
        "talisman_system.vector",
        "talisman_system.recognizer",
        "talisman_system.database",
        "talisman_system.recorder",
        "talisman_system.data_auto",
        "talisman_system.init",
        "attribute_system",
        "ui.core", -- UI底层封装模块（创建/锚点/尺寸/事件绑定）
        "ui.event", -- UI事件总线模块（本地事件与同步事件）
        "ui.state", -- UI响应式状态模块（每玩家独立状态）
            "ui.manager", -- UI生命周期管理模块（集中管理与热更适配）
            "ui.debug", -- UI调试模块（命令入口与调试开关）
            "ui.utils",
            "ui.components.drawing",
            "ui.components.hud",
        "ui.components.tooltip",
        "ui.components.backpack",
        "ui.components.damage_float",
        "ui.components.save_panel",
        "ui.components.scoreboard",
        "save_runtime",
        "mall.product_defs",
        "mall.grant_service",
        "ui.components.difficulty_select",
        "ui.components.hero_select",
        "talisman_system.brush_data",
            "talisman_system.brush",
            "talisman_system.item_state",
            "talisman_system.item_factory",
            "talisman_system.paper_config",
            "talisman_system.cinnabar_config",
        "talisman_system.magic_effect_lib",
        "talisman_system.material_system",
        "talisman_system.skill_system",
        "talisman_system.magic_test",
        "talisman_system.unlock",
        "item_runtime",
        "save_system",
        "shop.synthesis",
        "world.random_env",
        "world.monster_spawner",
        "world.drop_module",
        "game.valuation",
        "game.settlement",
        "game.guide_flow",
        "game.death_flow",
        "game.evacuation",
    }
}

-- ============================================================================
-- 辅助函数
-- ============================================================================

local function get_user_player_count()
    local count = 0
    for i = 0, 15 do
        local p = jass.Player(i)
        if jass.GetPlayerController(p) == jass.MAP_CONTROL_USER and jass.GetPlayerSlotState(p) == jass.PLAYER_SLOT_STATE_PLAYING then
            count = count + 1
        end
    end
    return count
end

-- 计算简单的字符串哈希 (Adler-32 变体)，用于检测变化
local function CalculateHash(content)
    if not content then return 0 end
    local a = 1
    local b = 0
    local len = #content
    for i = 1, len do
        local byte = string.byte(content, i)
        a = (a + byte) % 65521
        b = (b + a) % 65521
    end
    return (b << 16) | a
end

-- 读取文件内容
local function ReadFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

-- 获取模块对应的文件路径
-- 将模块名中的点转换为目录分隔符
local function GetModulePath(module_name)
    local path = module_name:gsub("%.", "\\")
    return CONFIG.ROOT_PATH .. path .. ".lua"
end

-- ============================================================================
-- 状态
-- ============================================================================
local FileHashes = {} -- 存储文件的哈希值

-- ============================================================================
-- 核心逻辑
-- ============================================================================

-- 重载模块
local function ReloadModule(module_name)
    print("|cffffcc00[HotReload]|r 检测到变更：" .. module_name) -- 中文化提示：发现文件内容变动
    
    -- 清除 package.loaded 缓存
    package.loaded[module_name] = nil
    
    -- 重新 require 模块
    local status, result = pcall(require, module_name)
    if status then
        print("|cff00ff00[HotReload]|r 重载成功！") -- 中文化提示：模块重载完成
        
        -- 如果模块有 OnReload 方法，则调用它
        if type(result) == "table" and result.OnReload then
            print("|cff00ffff[HotReload]|r 触发 OnReload 回调...") -- 中文化提示：执行热更回调
            local status_cb, err_cb = pcall(result.OnReload)
            if not status_cb then
                print("|cffff0000[HotReload]|r OnReload 回调失败: " .. tostring(err_cb)) -- 中文化提示：回调执行出错
            end
        end
        
        -- 特殊处理：如果修改了UI子组件，自动通知UI管理器重载
        -- 避免手动去改 ui.manager 的时间戳
        if module_name:find("^ui%.components%.") or module_name == "ui.core" or module_name == "ui.event" then
            if package.loaded["ui.manager"] and package.loaded["ui.manager"].OnReload then
                package.loaded["ui.manager"].OnReload()
            end
        end

    else
        print("|cffff0000[HotReload]|r 重载失败: " .. tostring(result)) -- 中文化提示：模块加载出错
    end
end

-- 检查所有监听的文件
local function CheckFiles()
    for _, module_name in ipairs(CONFIG.WATCH_LIST) do
        local path = GetModulePath(module_name)
        local content = ReadFile(path)
        
        if content then
            local hash = CalculateHash(content)
            
            -- 如果是第一次检测，只记录哈希值
            if not FileHashes[module_name] then
                FileHashes[module_name] = hash
            else
                -- 如果哈希值变化，则重载模块
                if hash ~= FileHashes[module_name] then
                    FileHashes[module_name] = hash
                    ReloadModule(module_name)
                end
            end
        end
    end
end

-- ============================================================================
-- 初始化
-- ============================================================================
function HotReload.Init()
    if reloadTimer then
        return
    end
    if not _G.ENABLE_DEV_TOOLS then
        return
    end
    if get_user_player_count() > 1 then
        print("|cffff8800[HotReload]|r 检测到多人联机，已自动禁用热更新。")
        return
    end

    print("|cff00ccff[HotReload]|r 热更新系统已启动，每 " .. CONFIG.INTERVAL .. " 秒检测一次文件变更...") -- 中文化提示：启动成功

    -- 创建计时器定期检测
    reloadTimer = jass.CreateTimer()
    jass.TimerStart(reloadTimer, CONFIG.INTERVAL, true, CheckFiles)
end

return HotReload
