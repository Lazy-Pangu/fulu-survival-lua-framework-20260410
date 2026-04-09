-- ============================================================================
-- 符箓系统 - 录入模块 (Recorder)
-- Talisman System - Recorder
-- Author: Trae AI
-- Date: 2026-01-28
-- 
-- 功能：
-- 1. 响应 -cj (采集) 命令，进入绘制模式。
-- 2. 响应 -ov (结束/保存) 命令，获取绘制数据。
-- 3. 调用 Recognizer 对数据进行预处理（重采样、归一化）。
-- 4. 生成标准化的 Lua 配置代码。
-- 5. 将配置追加写入到 talisman_system/data_auto.lua 文件中。
-- ============================================================================

local jass = require 'jass.common'
local TalismanDraw = require 'talisman_draw'
local Recognizer = require 'talisman_system.recognizer'
local Database = require 'talisman_system.database'
local Vector2 = require 'talisman_system.vector'

local Recorder = {}

Recorder.IsRecording = false
Recorder.SessionData = {} -- 存储本局录入的所有符箓代码
Recorder.NameForPlayer = {} -- 记录每个玩家通过“-cj <名字>”输入的符箓名称，键为玩家ID，值为字符串

-- 生成用于保存的 Lua 代码字符串
local function GenerateCode(id, name, points, rawStrokes)
    local lines = {}
    table.insert(lines, "")
    table.insert(lines, "-- Talisman: " .. name)
    table.insert(lines, "Database.Add({")
    table.insert(lines, "    id = \"" .. id .. "\",")
    table.insert(lines, "    name = \"" .. name .. "\",")
    table.insert(lines, "    intro = \"这是一个自动录入的符箓模板\",")
    table.insert(lines, "    base_value = 10,")
    table.insert(lines, "    skills = {}, -- 关联技能ID列表")
    table.insert(lines, "    points = {")
    
    -- 优化：每行打印 4 个点，避免单行过长
    for i = 1, #points, 4 do
        local parts = {}
        for j = 0, 3 do
            if points[i+j] then
                local p = points[i+j]
                table.insert(parts, string.format("Vector2.new(%.4f, %.4f)", p.x, p.y))
            end
        end
        table.insert(lines, "        " .. table.concat(parts, ", ") .. ",")
    end
    
    table.insert(lines, "    },")
    
    -- 保存原始笔画数据 (用于 Web 工具图标生成)
    if rawStrokes and #rawStrokes > 0 then
        table.insert(lines, "    strokes = {")
        for _, stroke in ipairs(rawStrokes) do
            table.insert(lines, "        {")
            local parts = {}
            -- 采样：为了减小文件体积，每隔 2-3 个点存一个，或者存全部
            -- 既然是原始数据，还是存全部比较好，但要注意长度
            -- 这里简化，每 5 个点换行
            for i, p in ipairs(stroke) do
                table.insert(parts, string.format("{x=%.1f,y=%.1f}", p.x, p.y))
                if #parts >= 5 then
                    table.insert(lines, "            " .. table.concat(parts, ", ") .. ",")
                    parts = {}
                end
            end
            if #parts > 0 then
                table.insert(lines, "            " .. table.concat(parts, ", ") .. ",")
            end
            table.insert(lines, "        },")
        end
        table.insert(lines, "    },")
    end

    table.insert(lines, "})")
    
    return table.concat(lines, "\n")
end

-- ASCII 艺术可视化 (调试用)
local function VisualizeAscii(points)
    local grid = {}
    local SIZE = 20
    for y = 1, SIZE do
        grid[y] = {}
        for x = 1, SIZE do grid[y][x] = "·" end
    end
    
    -- 假设 points 都在 -500 到 500 (SQUARE_SIZE=1000)
    -- 映射到 1-20
    for _, p in ipairs(points) do
        -- 归一化坐标通常在 -500..500 (如果 centered at 0, size 1000)
        -- 或者 0..1000? Recognizer.ScaleAndTranslate 产生的是 centered points
        -- 范围大约是 -500 到 500
        local x = math.floor((p.x + 500) / 1000 * (SIZE - 1)) + 1
        local y = math.floor((p.y + 500) / 1000 * (SIZE - 1)) + 1
        -- Y 轴翻转 (屏幕坐标 y 向下? War3 y 向上)
        -- War3 中 y 是向上增加的。打印时 line 1 是最上面。
        -- 所以 y 越大，行号越小。
        local row = SIZE - y + 1
        
        if row >= 1 and row <= SIZE and x >= 1 and x <= SIZE then
            grid[row][x] = "@"
        end
    end
    
    print("\n--- 符箓预览 ---") -- 中文化提示：打印符箓ASCII预览
    for y = 1, SIZE do
        print(table.concat(grid[y], " "))
    end
    print("------------------------\n")
end

-- 处理保存命令
local function OnSaveCommand(player)
    if not Recorder.IsRecording then return end
    
    local strokes = TalismanDraw.GetStrokes(player)
    if not strokes or #strokes == 0 then
        print("|cffff0000[Recorder]|r 没有任何笔画！")
        return
    end
    
    -- 1. 处理数据
    print("|cff00ffff[Recorder]|r 正在处理数据...") -- 中文化提示：录入数据处理中
    
    -- 提取原始笔画坐标数据 (深拷贝，防止被 ExitMode 销毁)
    local rawStrokes = {}
    for _, stroke in ipairs(strokes) do
        local newStroke = {}
        for _, node in ipairs(stroke) do
            -- node 是 {handle=..., x=..., y=...}
            table.insert(newStroke, {x = node.x, y = node.y})
        end
        table.insert(rawStrokes, newStroke)
    end
    
    local normalizedPoints = Recognizer.ProcessStrokes(strokes)
    
    if not normalizedPoints then
        print("|cffff0000[Recorder]|r 数据无效 (点数过少)")
        return
    end
    
    -- 2. 可视化预览
    VisualizeAscii(normalizedPoints)
    
    -- 3. 生成 ID 和 Name (简单起见，使用随机或固定，实际应由参数传入)
    -- 这里为了演示，固定为 "FIRE_BALL" (如果这是第一次) 或者 "TALISMAN_"..time
    local id = "FIRE_BALL_" .. os.time() -- 生成一个基于当前时间戳的唯一ID，避免冲突
    local pid = jass.GetPlayerId(player) -- 读取触发该保存命令的玩家ID（0基）
    local name = Recorder.NameForPlayer[pid] or "新符箓(录入)" -- 若该玩家先前使用“-cj <名字>”，则采用该名字，否则使用默认占位名
    
    -- 4. 生成代码 (传入 rawStrokes)
    local code = GenerateCode(id, name, normalizedPoints, rawStrokes)
    
    -- 5. 输出代码到控制台（避免运行时磁盘写入导致卡死）
    if jass.GetLocalPlayer() == player then
        print("|cff00ff00[Recorder]|r 录入成功！以下是符箓数据，请复制：")
        print("--------------------------------------------------")
        
        -- 分段打印，防止字符串过长被截断
        -- 简单按行打印
        local lines = {}
        for line in code:gmatch("([^\n]*)\n?") do
            table.insert(lines, line)
        end
        
        for _, line in ipairs(lines) do
            if line and #line > 0 then
                print(line)
            end
        end
        
        print("--------------------------------------------------")
        print("标识ID：" .. id) -- 中文化提示：输出符箓唯一标识
    end
    
    -- 6. 立即注册到内存数据库 (在退出模式前注册，以便 ExitMode 能够立即识别)
    Database.Add({
        id = id,
        name = name,
        points = normalizedPoints
    })

    -- 7. 退出绘制模式 (传入 skipRecognition=true 以跳过消耗和游戏判定)
    TalismanDraw.ExitMode(player, true)
    Recorder.IsRecording = false
    Recorder.NameForPlayer[pid] = nil -- 清理该玩家的临时名称，防止影响后续录入
end

-- 聊天命令处理
local function OnChat()
    local player = jass.GetTriggerPlayer()
    local str = jass.GetEventPlayerChatString()
    local pid = jass.GetPlayerId(player) -- 读取触发玩家ID，用于记录该玩家自定义名称
    
    -- 优化：支持“-cj <名字>”形式，直接记录名字并进入录入模式
    local nameArg = str:match("^%-cj%s+(.+)$") -- 使用模式匹配解析命令与后续的名称（允许中文与空格）
    if nameArg and not Recorder.IsRecording then
        nameArg = nameArg:gsub("^%s+", ""):gsub("%s+$", "") -- 去除前后空白，得到干净的名称
        Recorder.NameForPlayer[pid] = nameArg -- 保存该玩家指定的符箓名称
        Recorder.IsRecording = true -- 标记进入录入状态（全局开关，简单实现）
        TalismanDraw.EnterMode(player) -- 进入绘制模式
        print(string.format("|cff00ff00[Recorder]|r 已进入录入模式，名称：%s", nameArg)) -- 反馈记录的名称
        print("绘制完成后输入 -ov 保存并输出代码") -- 提示保存命令
    elseif str == "-cj" then
        -- 未指定名称的采集模式，进入录制但不设置名称
        if not Recorder.IsRecording then
            Recorder.NameForPlayer[pid] = nil -- 清空该玩家的名称占位（若存在）
            Recorder.IsRecording = true -- 标记进入录入状态
            TalismanDraw.EnterMode(player) -- 进入绘制模式
            print("|cff00ff00[Recorder]|r 已进入录入模式") -- 提示进入录入
            print("绘制完成后输入 -ov 保存并输出代码") -- 提示保存命令
        end
    elseif str == "-ov" then
        -- 结束/保存
        OnSaveCommand(player)
    end
end

-- 初始化
function Recorder.Init()
    local trig = jass.CreateTrigger()
    for i = 0, 3 do
        jass.TriggerRegisterPlayerChatEvent(trig, jass.Player(i), "-", false)
    end
    jass.TriggerAddAction(trig, OnChat)
    print("符箓录入器已初始化") -- 中文化提示：录入器初始化完成
end

return Recorder
