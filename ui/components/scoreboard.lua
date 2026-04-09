local M = {}                                                -- 定义模块导出表（计分板组件）
local CJ = require "jass.common"                            -- 引入JASS通用库（提供多面板/计时器/玩家等原生接口）
local SaveRuntime = require "save_runtime"                  -- 引入存档运行时模块（用于读取玩家灵石余额）
local Settlement = require "game.settlement"                -- 引入结算模块

local board = nil                                           -- 保存多面板句柄（全局唯一）
local updateTimer = nil                                     -- 保存周期更新计时器句柄（用于定时刷新显示）

local COLS = 4                                              -- 列数：玩家名、灵石、积分、本局收益
local ROWS = 13                                             -- 行数：标题行+最多12名玩家（0~11）

local function isPlayingUser(p)                             -- 定义工具函数：判断玩家是否为“正在游戏的人类玩家”
    return CJ.GetPlayerSlotState(p) == CJ.PLAYER_SLOT_STATE_PLAYING -- 判断玩家槽位是否处于“进行中”状态
        and CJ.GetPlayerController(p) == CJ.MAP_CONTROL_USER        -- 判断玩家控制者是否为“用户”而非电脑/中立
end                                                         -- 结束工具函数定义

local function update_board()                               -- 定义内部函数：刷新整张计分板的显示内容
    if not board then return end                            -- 若多面板尚未创建，则直接返回避免空句柄操作
    local row = 1                                           -- 数据行从1开始（第0行为标题行）
    for i = 0, 11 do                                        -- 遍历最多12个玩家槽位（0~11）
        if row >= ROWS then break end                       -- 若行数已填满，则提前结束循环
        local p = CJ.Player(i)                              -- 获取第i个玩家的句柄
        if isPlayingUser(p) then                            -- 仅显示“正在游戏的人类玩家”
            local name = CJ.GetPlayerName(p) or ("玩家" .. (i + 1)) -- 读取玩家名（兜底为“玩家N”）
            local stones = SaveRuntime.GetStone(p)          -- 调用存档模块读取该玩家的灵石余额（整数）
            local item = CJ.MultiboardGetItem(board, row, 0) -- 取得当前行第1列（玩家名）条目句柄
            CJ.MultiboardSetItemValue(item, name)           -- 设置玩家名文本
            CJ.MultiboardSetItemStyle(item, true, false)    -- 显示文本，隐藏图标
            CJ.MultiboardReleaseItem(item)                  -- 释放条目句柄（避免泄漏）
            item = CJ.MultiboardGetItem(board, row, 1)      -- 取得当前行第2列（灵石）条目句柄
            CJ.MultiboardSetItemValue(item, tostring(stones)) -- 设置灵石数文本（转为字符串）
            CJ.MultiboardSetItemStyle(item, true, false)    -- 显示文本，隐藏图标
            CJ.MultiboardReleaseItem(item)                  -- 释放条目句柄（避免泄漏）

            local points = SaveRuntime.GetPoints(p)
            item = CJ.MultiboardGetItem(board, row, 2)
            CJ.MultiboardSetItemValue(item, tostring(points))
            CJ.MultiboardSetItemStyle(item, true, false)
            CJ.MultiboardReleaseItem(item)

            local earnings = Settlement.GetCurrentEarnings(p) -- 获取本局收益
            item = CJ.MultiboardGetItem(board, row, 3)      -- 取得当前行第4列（本局收益）条目句柄
            CJ.MultiboardSetItemValue(item, tostring(earnings)) -- 设置本局收益文本
            CJ.MultiboardSetItemStyle(item, true, false)    -- 显示文本，隐藏图标
            CJ.MultiboardReleaseItem(item)                  -- 释放条目句柄（避免泄漏）
            
            row = row + 1                                   -- 行号递增，准备填写下一名玩家
        end                                                 -- 结束“在玩的人类玩家”判断分支
    end                                                     -- 结束玩家遍历
end                                                         -- 结束更新函数定义

function M.init()                                           -- 定义模块初始化函数：创建计分板并启动定时刷新
    if board or updateTimer then                            -- 若已创建过计分板或定时器，避免重复初始化
        return                                              -- 直接返回（防重入）
    end                                                     -- 结束防重入判断
    local delay = CJ.CreateTimer()                          -- 创建一个一次性计时器用于延迟初始化
    CJ.TimerStart(delay, 1.0, false, function()             -- 启动计时器：延迟1秒执行创建逻辑（避免与地图加载期冲突）
        CJ.DestroyTimer(delay)                              -- 销毁一次性计时器（释放句柄）
        board = CJ.CreateMultiboard()                       -- 创建多面板（全局唯一）
        CJ.MultiboardSetRowCount(board, ROWS)               -- 设置多面板行数：标题+玩家行
        CJ.MultiboardSetColumnCount(board, COLS)            -- 设置多面板列数：玩家名/灵石
        CJ.MultiboardSetTitleText(board, "灵石积分面板")      -- 设置面板标题文本
        local widths = {0.12, 0.07, 0.07, 0.08}             -- 定义每列宽度占比（根据UI效果可微调）
        local headers = {"玩家", "灵石", "积分", "本局收益"} -- 定义表头文本：玩家名与灵石与积分与本局收益
        for c = 0, COLS - 1 do                              -- 遍历每一列，设置标题行内容与样式
            local item = CJ.MultiboardGetItem(board, 0, c)  -- 获取标题行第c列条目
            CJ.MultiboardSetItemValue(item, headers[c + 1]) -- 设置标题文本
            CJ.MultiboardSetItemStyle(item, true, false)    -- 显示文本，隐藏图标
            CJ.MultiboardSetItemWidth(item, widths[c + 1])  -- 设置该列显示宽度
            CJ.MultiboardReleaseItem(item)                  -- 释放条目句柄（避免泄漏）
        end                                                 -- 结束表头设置
        for r = 1, ROWS - 1 do                              -- 初始化所有数据行的样式（统一文本/宽度）
            for c = 0, COLS - 1 do                          -- 遍历每一列
                local item = CJ.MultiboardGetItem(board, r, c) -- 获取条目句柄
                CJ.MultiboardSetItemStyle(item, true, false) -- 显示文本，隐藏图标
                CJ.MultiboardSetItemWidth(item, widths[c + 1]) -- 设置列宽
                CJ.MultiboardSetItemValue(item, "")         -- 置空初始文本
                CJ.MultiboardReleaseItem(item)              -- 释放条目句柄（避免泄漏）
            end                                             -- 结束列遍历
        end                                                 -- 结束数据行初始化
        CJ.MultiboardDisplay(board, true)                   -- 显示多面板（全员可见）
        CJ.MultiboardMinimize(board, false)                 -- 展开多面板（不折叠）
        updateTimer = CJ.CreateTimer()                      -- 创建周期刷新计时器
        CJ.TimerStart(updateTimer, 1.0, true, update_board) -- 每秒刷新一次计分板内容（性能友好）
        update_board()                                      -- 立即执行一次刷新，保证首次显示有内容
        print("[Scoreboard] 计分板初始化完成（玩家名/灵石）") -- 打印中文提示：初始化成功
    end)                                                    -- 结束延迟Timer回调
end                                                         -- 结束init函数定义

function M.update_board()                                   -- 定义对外导出函数：允许外部主动触发一次刷新
    update_board()                                          -- 调用内部刷新实现
end                                                         -- 结束update_board定义

function M.destroy()                                        -- 定义销毁函数：释放计分板与计时器句柄（供热更/退出时调用）
    if updateTimer then                                     -- 若存在刷新计时器
        CJ.DestroyTimer(updateTimer)                        -- 销毁刷新计时器句柄
        updateTimer = nil                                   -- 清空Lua侧引用（便于GC）
    end                                                     -- 结束计时器销毁分支
    if board then                                           -- 若存在多面板句柄
        CJ.DestroyMultiboard(board)                         -- 销毁多面板句柄（释放JASS资源）
        board = nil                                         -- 清空Lua侧引用（便于GC）
    end                                                     -- 结束多面板销毁分支
end                                                         -- 结束destroy函数定义

return M                                                    -- 返回模块导出表（供UI管理器加载与调用）
