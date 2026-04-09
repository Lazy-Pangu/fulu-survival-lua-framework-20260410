local CJ = require "jass.common" -- 引入JASS通用库，提供触发器、玩家与单位等基础原生接口
local japi -- 声明japi扩展库变量，用于调用DzAPI/XAPI的UI与同步相关接口（在不同环境可能不可用）
pcall(function() japi = require "jass.japi" end) -- 使用pcall安全加载japi库，避免在不支持环境下直接报错（失败则japi为nil）

local M = {} -- 定义模块导出表M，用于封装底层UI能力并向外提供统一接口（便于模块化与热更新）

local __text_raw = setmetatable({}, {__mode = "k"}) -- 定义弱键表__text_raw：按控件句柄记录最近一次设置的“原始文本”（用于后续着色重设）
local __font_info = setmetatable({}, {__mode = "k"}) -- 定义弱键表__font_info：按控件句柄记录最近一次设置的字体信息{path,size,flags}

-- 常量：锚点枚举（与DzFrameSetPoint一致），供调用方直观使用
M.POINT_TOPLEFT    = 0 -- 顶部左侧锚点（用于将控件放置在父控件的左上角）
M.POINT_TOP        = 1 -- 顶部居中锚点（用于水平居中于顶部位置）
M.POINT_TOPRIGHT   = 2 -- 顶部右侧锚点（用于将控件放置在父控件的右上角）
M.POINT_LEFT       = 3 -- 左侧居中锚点（用于垂直居中于左侧位置）
M.POINT_CENTER     = 4 -- 居中锚点（用于将控件居中摆放，这是最常用的锚点）
M.POINT_RIGHT      = 5 -- 右侧居中锚点（用于垂直居中于右侧位置）
M.POINT_BOTTOMLEFT = 6 -- 底部左侧锚点（用于将控件放置在父控件的左下角）
M.POINT_BOTTOM     = 7 -- 底部居中锚点（用于水平居中于底部位置）
M.POINT_BOTTOMRIGHT= 8 -- 底部右侧锚点（用于将控件放置在父控件的右下角）

-- 事件ID常量 (DzAPI标准)
M.EVENT_CLICK       = 1 -- 点击事件 (FRAMEEVENT_CONTROL_CLICK)
M.EVENT_MOUSE_ENTER = 2 -- 鼠标移入 (FRAMEEVENT_MOUSE_ENTER)
M.EVENT_MOUSE_LEAVE = 3 -- 鼠标移出 (FRAMEEVENT_MOUSE_LEAVE)
M.EVENT_MOUSE_UP    = 4 -- 鼠标抬起 (FRAMEEVENT_MOUSE_UP)
M.EVENT_MOUSE_DOWN  = 5 -- 鼠标按下 (FRAMEEVENT_MOUSE_DOWN)
M.EVENT_MOUSE_WHEEL = 6 -- 鼠标滚轮 (FRAMEEVENT_MOUSE_WHEEL)

-- 工具：判定UI扩展库是否可用（japi非nil即视为可用），便于调用方降级处理
function M.isJapiAvailable() -- 定义函数isJapiAvailable：返回当前环境是否支持japi扩展库
    return japi ~= nil -- 若japi成功加载则返回true，否则返回false（用于兼容无UI扩展环境）
end -- 结束isJapiAvailable函数定义

-- 工具：统一安全调用封装，所有DzFrame接口均建议通过此函数执行，避免崩溃并提供错误日志
function M.safeCall(fn, ...) -- 定义函数safeCall：对传入的函数fn进行pcall安全执行，传递可变参数
    if type(fn) ~= "function" then return nil, "fn not function" end -- 入参校验：若fn不是函数则直接返回错误信息
    local ok, res1, res2, res3 = pcall(fn, ...) -- 使用pcall执行fn并捕获可能的运行时错误（返回ok与最多三个结果）
    if not ok then -- 若执行失败（发生错误）
        print("[UI.Core] safeCall error: " .. tostring(res1)) -- 打印错误信息（中文前缀，便于定位问题来源）
        return nil, res1 -- 返回nil与错误内容，供调用方判断是否降级
    end -- 结束错误分支
    return res1, res2, res3 -- 返回成功执行的结果（最多三个，多余的调用方可忽略）
end -- 结束safeCall函数定义

-- 工具：获取游戏根UI句柄（GameUI），失败时返回nil；建议所有控件使用此作为父级
function M.getGameUI() -- 定义函数getGameUI：返回当前游戏UI根框架句柄
    if not M.isJapiAvailable() then return nil end -- 若japi不可用则返回nil（避免空调用造成崩溃）
    return japi.DzGetGameUI() -- 调用DzAPI获取根UI框架句柄并返回
end -- 结束getGameUI函数定义

-- 创建：按类型创建UI框架（tag为类型，如TEXT/BUTTON/BACKDROP），提供模板与父级参数
function M.createFrameByTag(tag, name, parent, template, id) -- 定义函数createFrameByTag：创建指定类型的UI框架
    if not M.isJapiAvailable() then return nil end -- 若japi不可用则返回nil（禁止在无UI环境创建）
    tag      = tostring(tag or "TEXT") -- 将tag转为字符串，默认TEXT（文本控件）
    name     = tostring(name or (tag .. "_" .. tostring(math.random(1000000)))) -- 生成或使用传入的控件名称（便于查找）
    parent   = parent or M.getGameUI() -- 若未提供父级则使用根UI框架（保证控件可见）
    template = tostring(template or "") -- 将模板名称转为字符串，默认空模板（原生）
    id       = tonumber(id or 0) or 0 -- 将ID转为整数，默认0（适用于DzFrame的编号）
    local fn = function() return japi.DzCreateFrameByTagName(tag, name, parent, template, id) end -- 定义闭包：实际创建控件动作
    local frame = M.safeCall(fn) -- 使用safeCall执行创建动作，获得控件句柄（或nil）
    return frame -- 返回创建的控件句柄（供后续设置尺寸与位置）
end -- 结束createFrameByTag函数定义

-- 布局：设置控件尺寸（以屏幕比例计，w为宽、h为高；注意魔兽UI默认单位即百分比）
function M.setSize(frame, w, h) -- 定义函数setSize：为指定控件设置宽高（百分比）
    if not (frame and M.isJapiAvailable()) then return false end -- 若控件或japi不可用则直接返回false（防御性）
    w = tonumber(w or 0.10) or 0.10 -- 解析宽度数值，默认0.10（10%屏幕宽）
    h = tonumber(h or 0.03) or 0.03 -- 解析高度数值，默认0.03（3%屏幕高）
    local fn = function() japi.DzFrameSetSize(frame, w, h) end -- 定义闭包：执行设置尺寸动作
    M.safeCall(fn) -- 安全调用设置尺寸（避免UI环境异常导致崩溃）
    return true -- 返回true表示设置成功（无异常）
end -- 结束setSize函数定义

-- 布局：设置控件锚点（将frame锚定到relativeFrame的relativePoint位置，偏移x/y）
function M.setPoint(frame, point, relativeFrame, relativePoint, x, y) -- 定义函数setPoint：为控件设置锚点与偏移
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    point = tonumber(point or M.POINT_CENTER) or M.POINT_CENTER -- 解析自身锚点，默认居中（最常用）
    relativeFrame = relativeFrame or M.getGameUI() -- 若未提供参照框架则使用根UI（适配绝大多数场景）
    relativePoint = tonumber(relativePoint or point) or point -- 解析参照锚点，默认与自身相同（简化常见用法）
    x = tonumber(x or 0.0) or 0.0 -- 解析X偏移（单位为屏幕比例），默认0.0（不偏移）
    y = tonumber(y or 0.0) or 0.0 -- 解析Y偏移（单位为屏幕比例），默认0.0（不偏移）
    local fn = function() japi.DzFrameSetPoint(frame, point, relativeFrame, relativePoint, x, y) end -- 定义闭包：设置锚点
    M.safeCall(fn) -- 安全调用设置锚点（避免异常时崩溃）
    return true -- 返回true表示设置成功
end -- 结束setPoint函数定义

-- 显示：控制控件显隐（enable为布尔值true/false）
function M.show(frame, enable) -- 定义函数show：设置控件显示或隐藏
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local en = (enable ~= false) -- 将传入值规范化为布尔，默认显示（true）
    local fn = function() japi.DzFrameShow(frame, en) end -- 定义闭包：执行显示/隐藏操作
    M.safeCall(fn) -- 安全调用显示/隐藏
    return true -- 返回true表示调用成功
end -- 结束show函数定义

-- 文本：为文本控件设置文字内容（非TEXT控件调用也不会崩）
function M.setText(frame, text) -- 定义函数setText：设置控件文本内容
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    text = tostring(text or "") -- 解析文本为字符串，默认空字符串（避免nil）
    local fn = function() japi.DzFrameSetText(frame, text) end -- 定义闭包：执行设置文本动作
    M.safeCall(fn) -- 安全调用设置文本
    __text_raw[frame] = text -- 记录该控件的“原始文本”（不含颜色码），便于后续统一着色或恢复
    return true -- 返回true表示设置成功
end -- 结束setText函数定义

-- 文本：返回最近一次通过Core设置到该控件的“原始文本”（不含颜色码），若未知则返回nil
function M.getText(frame) -- 定义函数getText：获取Core曾记录的原始文本
    return __text_raw[frame] -- 直接从弱键表中读取并返回（若未设置过则为nil）
end -- 结束getText函数定义

-- 文本：将传入文本按RGBA着色后再设置到控件（内部自动拼接魔兽颜色码 |cAARRGGBB ... |r）
function M.setTextColored(frame, text, r, g, b, a) -- 定义函数setTextColored：着色设置文本
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local rr = tonumber(r or 255) or 255 -- 解析红色分量（0~255），默认255
    local gg = tonumber(g or 255) or 255 -- 解析绿色分量（0~255），默认255
    local bb = tonumber(b or 255) or 255 -- 解析蓝色分量（0~255），默认255
    local aa = tonumber(a or 255) or 255 -- 解析透明度分量（0~255），默认255（不透明）
    local colored = string.format("|c%02x%02x%02x%02x%s|r", aa, rr, gg, bb, tostring(text or "")) -- 拼接颜色码与文本
    __text_raw[frame] = tostring(text or "") -- 记录原始文本（不含颜色码）
    local fn = function() japi.DzFrameSetText(frame, colored) end -- 定义闭包：设置着色后的文本到控件
    M.safeCall(fn) -- 安全调用设置文本
    return true -- 返回true表示调用成功
end -- 结束setTextColored函数定义

-- 文本：仅改变当前控件文本的颜色（保留最近一次原始文本），若未知原始文本则返回false
function M.setTextColorRGB(frame, r, g, b, a) -- 定义函数setTextColorRGB：以RGBA分量重设颜色
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local base = __text_raw[frame] -- 读取最近一次记录的原始文本
    if base == nil then return false end -- 若未知原始文本，返回false（避免误覆盖已有富文本）
    return M.setTextColored(frame, base, r, g, b, a) -- 复用着色设置文本的实现
end -- 结束setTextColorRGB函数定义

-- 文本：按十六进制颜色字符串设置文本颜色（支持 "RRGGBB" 或 "AARRGGBB"），保留最近一次原始文本
function M.setTextColorHex(frame, hex) -- 定义函数setTextColorHex：以十六进制字符串设置颜色
    if type(hex) ~= "string" then return false end -- 入参校验：必须为字符串
    local h = hex:gsub("[^0-9a-fA-F]", "") -- 去除非十六进制字符（容错输入如含#）
    if #h ~= 6 and #h ~= 8 then return false end -- 长度必须为6或8（不含透明度或包含透明度）
    local idx = 1 -- 初始化解析起始位置索引
    local aa = 255 -- 默认不透明（255）
    if #h == 8 then -- 若包含透明度（AARRGGBB）
        aa = tonumber(h:sub(idx, idx+1), 16) or 255 -- 解析AA（透明度）
        idx = idx + 2 -- 索引向后移动两位
    end -- 结束透明度解析分支
    local rr = tonumber(h:sub(idx, idx+1), 16) or 255 -- 解析RR（红）
    local gg = tonumber(h:sub(idx+2, idx+3), 16) or 255 -- 解析GG（绿）
    local bb = tonumber(h:sub(idx+4, idx+5), 16) or 255 -- 解析BB（蓝）
    return M.setTextColorRGB(frame, rr, gg, bb, aa) -- 调用RGBA重设颜色函数
end -- 结束setTextColorHex函数定义

-- 字体：设置控件字体路径、字号与显示标志（flags通常为0；若未知字体路径请显式传入）
function M.setFont(frame, path, size, flags) -- 定义函数setFont：为控件设置字体
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local p = tostring(path or "") -- 解析字体路径字符串（允许空字符串表示默认字体）
    local s = tonumber(size or 0.012) or 0.012 -- 解析字号（以屏幕比例计），默认0.012（约12px）
    local f = tonumber(flags or 0) or 0 -- 解析显示标志（一般为0）
    __font_info[frame] = { path = p, size = s, flags = f } -- 记录最近一次字体设置信息
    local fn = function() japi.DzFrameSetFont(frame, p, s, f) end -- 定义闭包：执行设置字体动作
    M.safeCall(fn) -- 安全调用设置字体
    return true -- 返回true表示设置成功
end -- 结束setFont函数定义

-- 字体：仅调整字号，复用最近记录的字体路径与flags；若未知则返回false（要求先调用一次setFont）
function M.setFontSize(frame, size) -- 定义函数setFontSize：仅修改字号
    local info = __font_info[frame] -- 读取最近记录的字体信息
    if not info then return false end -- 若未知字体信息则返回false（避免错误调用）
    return M.setFont(frame, info.path, size, info.flags) -- 复用setFont以更新字号
end -- 结束setFontSize函数定义

-- 工具：设置控件贴图（用于BACKDROP等），提供统一封装
function M.setTexture(frame, path, flag) -- 定义函数setTexture：设置控件贴图
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local p = tostring(path or "") -- 解析贴图路径字符串（允许空字符串）
    local fl = tonumber(flag or 0) or 0 -- 解析贴图标志（一般为0）
    local fn = function() japi.DzFrameSetTexture(frame, p, fl) end -- 定义闭包：执行设置贴图动作
    M.safeCall(fn) -- 安全调用设置贴图
    return true -- 返回true表示调用成功
end -- 结束setTexture函数定义

-- 层级：设置控件的绘制优先级（数值越大越靠前）
function M.setPriority(frame, prio)
    if not (frame and M.isJapiAvailable()) then return false end
    local p = tonumber(prio or 0) or 0
    local fn = function() japi.DzFrameSetPriority(frame, p) end
    M.safeCall(fn)
    return true
end

-- 父级：切换控件的父容器（不改变现有锚点关系）
function M.setParent(frame, parent)
    if not (frame and M.isJapiAvailable()) then return false end
    local par = parent or M.getGameUI()
    local fn = function() japi.DzFrameSetParent(frame, par) end
    M.safeCall(fn)
    return true
end

-- 工具：将控件覆盖到父级的全部区域（AllPoints），常用于“透明命中层”等
function M.setAllPoints(frame, parent) -- 定义函数setAllPoints：设置控件覆盖父级全部区域
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local par = parent or M.getGameUI() -- 若未提供父级，则默认根UI（容错）
    local fn = function() japi.DzFrameSetAllPoints(frame, par) end -- 定义闭包：执行设置AllPoints动作
    M.safeCall(fn) -- 安全调用设置AllPoints
    return true -- 返回true表示调用成功
end -- 结束setAllPoints函数定义

-- 销毁：销毁单个控件（防止句柄泄漏），销毁后不再使用其句柄
function M.destroyFrame(frame) -- 定义函数destroyFrame：销毁指定控件句柄
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local fn = function() japi.DzDestroyFrame(frame) end -- 定义闭包：执行销毁动作
    M.safeCall(fn) -- 安全调用销毁控件
    return true -- 返回true表示销毁成功
end -- 结束destroyFrame函数定义

-- 批量销毁：传入数组列表，逐个销毁（nil元素自动跳过），用于模块卸载/热更清理
function M.batchDestroy(list) -- 定义函数batchDestroy：批量销毁传入列表中的控件
    if type(list) ~= "table" then return false end -- 防御性校验：参数必须为表
    for i = 1, #list do -- 从1到列表长度遍历所有元素
        local f = list[i] -- 读取当前元素中的控件句柄
        if f then M.destroyFrame(f) end -- 若句柄非nil则执行销毁（避免泄漏）
        list[i] = nil -- 将列表中的元素置nil（解除Lua侧引用，便于GC回收）
    end -- 结束遍历销毁循环
    return true -- 返回true表示批量销毁流程完成
end -- 结束batchDestroy函数定义

-- 事件绑定：统一入口，包裹DzFrameSetScriptByCode并强调sync参数的使用规范（sync=true仅限纯表现）
function M.bindScript(frame, eventId, callback, sync) -- 定义函数bindScript：为控件绑定脚本回调
    if not (frame and M.isJapiAvailable()) then return false end -- 防御性校验：控件与japi必须有效
    local eid = tonumber(eventId or M.EVENT_MOUSE_DOWN) or M.EVENT_MOUSE_DOWN -- 解析事件ID，默认EVENT_MOUSE_DOWN
    local cb  = (type(callback) == "function") and callback or function() end -- 若回调非法则使用空函数占位
    local sy  = (sync == true) -- 将sync规范化为布尔（true表示同步UI事件，禁止改变全局状态）
    -- 同步事件规范：当sync为true时，仅允许执行本地显示/提示/音效等纯客户端表现，严禁改变任何游戏状态
    local fn = function() japi.DzFrameSetScriptByCode(frame, eid, cb, sy) end -- 定义闭包：设置脚本事件回调
    M.safeCall(fn) -- 安全调用事件绑定（避免异常导致崩溃）
    return true -- 返回true表示绑定成功
end -- 结束bindScript函数定义

-- 热更新钩子：当模块被热更加载时，按需执行初始化或提示（当前为轻量模块，无状态，仅提示）
function M.OnReload() -- 定义函数OnReload：供热更新系统调用的重载回调
    print("[UI.Core] OnReload: core module reloaded") -- 打印一次提示信息，说明core模块已重载（仅调试用途）
end -- 结束OnReload函数定义

return M -- 返回模块导出表M（供其它模块require使用底层封装）
