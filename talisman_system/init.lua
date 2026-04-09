-- ============================================================================
-- 符箓系统 - 模块入口
-- Talisman System - Module Entry
-- ============================================================================

local TalismanSystem = {}

function TalismanSystem.Init()
    -- 加载核心组件
    require 'talisman_system.vector'
    require 'talisman_system.database'
    require 'talisman_system.recognizer'
    local ItemState = require 'talisman_system.item_state' -- 引入道具状态模块
    
    -- 加载自动录入的数据
    -- 使用 pcall 防止文件不存在或语法错误导致中断
    local status, err = pcall(require, 'talisman_system.data_auto')
    if not status then
        print("|cffff0000[Talisman]|r 警告：加载 data_auto.lua 失败：" .. tostring(err)) -- 中文化提示：自动数据加载失败
    end
    
    -- 初始化录制器
    local Recorder = require 'talisman_system.recorder'
    Recorder.Init()
    ItemState.Init() -- 初始化道具状态模块（热更/状态清理）
    local SkillSystem = require 'talisman_system.skill_system'
    SkillSystem.Init()
    
    -- 初始化UI组件（已移除背包相关UI）
    require('ui.components.drawing').init()
    require('ui.components.hud').init()
    
    print("|cff00ff00[Talisman]|r 系统加载完成") -- 中文化提示：符箓系统加载完成
end

return TalismanSystem
