local CJ = require "jass.common" -- 引入JASS通用库，提供聊天事件与触发器接口（用于注册调试命令）
local japi = require "jass.japi" -- 引入JAPI扩展库，提供界面控件创建与操作（用于绘制网格）
local Core = require "ui.core" -- 引入UI核心模块，提供锚点常量与GameUI根节点（便于设置控件位置）
local Damage = require "damage_system" -- 引入伤害系统模块，用于调试命令对附近敌人造成“代码伤害”（统一走伤害接口）
local M = {} -- 定义模块导出表M（UI调试模块），提供初始化与命令处理能力
local __registered = false -- 定义模块级注册标记，避免重复为所有玩家注册聊天触发器

local __GRID_ENABLED = false -- 定义“网格模式”启用标记（true=显示网格，false=隐藏网格）
local __grid_root = nil -- 定义网格根容器控件（作为所有网格线与坐标文本的父级）
local __grid_v = {} -- 定义垂直线控件列表（按索引存储，便于显示/隐藏）
local __grid_h = {} -- 定义水平线控件列表（按索引存储，便于显示/隐藏）
local __grid_labels = {} -- 定义坐标文本控件列表（按索引存储，便于显示/隐藏）
local __grid_mouse_label = nil -- 定义右上角“鼠标坐标”显示文本控件（网格模式专用）
local __grid_timer = nil -- 定义网格模式下用于更新鼠标坐标的计时器（纯本地）

local function __ensure_grid_created() -- 定义内部函数：确保网格控件已创建（若未创建则进行一次性创建）
    if not Core.isJapiAvailable or not Core.isJapiAvailable() then return end -- 防御性：若JAPI不可用则直接返回（避免崩溃）
    if __grid_root and __grid_root ~= 0 then return end -- 若根容器已存在则无需重复创建（提升效率）
    local root = Core.getGameUI() -- 读取GameUI根容器（作为网格根的父节点）
    __grid_root = japi.DzCreateFrameByTagName("BACKDROP", "UIDebugGridRoot", root, "template", 0) -- 创建一个BACKDROP作为网格根容器（承载所有子控件）
    japi.DzFrameSetTexture(__grid_root, "Textures\\white.blp", 0) -- 为根容器设置纯白纹理（后续将完全透明，不影响显示）
    japi.DzFrameSetAlpha(__grid_root, 0) -- 将根容器完全透明（仅作为父级，不参与可视渲染）
    japi.DzFrameSetAbsolutePoint(__grid_root, Core.POINT_BOTTOMLEFT, 0.0, 0.0) -- 将根容器锚定到屏幕左下角（坐标0,0）
    japi.DzFrameSetSize(__grid_root, 0.8, 0.6) -- 设置根容器大小为标准UI空间（宽0.8，高0.6）
    japi.DzFrameSetPriority(__grid_root, 1000) -- 设置网格根容器层级为1000（确保覆盖绝大多数UI，便于调试可见）

    local step = 0.05 -- 定义网格间隔步长（屏幕坐标单位0.05）
    local thin = 0.0006 -- 定义网格线条的极细厚度（尽量不遮挡画面）

    local vi = 1 -- 初始化垂直线索引计数（从1开始）
    local x = 0.0 -- 初始化X坐标为0（左边界）
    while x <= 0.8001 do -- 循环创建垂直线，覆盖0.0~0.8范围（含右边界）
        local line = japi.DzCreateFrameByTagName("BACKDROP", "UIDebugGridV" .. tostring(vi), __grid_root, "template", 0) -- 创建一个BACKDROP用于显示垂直线
        japi.DzFrameSetTexture(line, "Textures\\white.blp", 0) -- 设置线条纹理为纯白（便于着色与统一显示）
        japi.DzFrameSetVertexColor(line, 0xFFAAAAAA) -- 设置线条顶点颜色为浅灰（不刺眼，适合调试）
        japi.DzFrameSetAlpha(line, 220) -- 设置线条透明度（220/255，清晰但不过分抢眼）
        japi.DzFrameSetAbsolutePoint(line, Core.POINT_BOTTOMLEFT, x, 0.0) -- 将线条锚定到对应的X坐标与底部Y=0
        japi.DzFrameSetSize(line, thin, 0.6) -- 设置线条宽度为极细、高度覆盖整屏UI高度0.6
        japi.DzFrameSetPriority(line, 1000) -- 设置垂直线层级为1000（与根容器一致，确保不被其他UI遮挡）
        __grid_v[vi] = line -- 将该线条控件记录到垂直线列表中（便于后续显示/隐藏）
        vi = vi + 1 -- 垂直线索引加一（准备下一条线）
        x = x + step -- X坐标递增步长（继续创建下一条线）
    end -- 结束垂直线创建循环

    local hi = 1 -- 初始化水平线索引计数（从1开始）
    local y = 0.0 -- 初始化Y坐标为0（下边界）
    while y <= 0.6001 do -- 循环创建水平线，覆盖0.0~0.6范围（含上边界）
        local line = japi.DzCreateFrameByTagName("BACKDROP", "UIDebugGridH" .. tostring(hi), __grid_root, "template", 0) -- 创建一个BACKDROP用于显示水平线
        japi.DzFrameSetTexture(line, "Textures\\white.blp", 0) -- 设置线条纹理为纯白（便于着色与统一显示）
        japi.DzFrameSetVertexColor(line, 0xFFAAAAAA) -- 设置线条顶点颜色为浅灰（不刺眼，适合调试）
        japi.DzFrameSetAlpha(line, 220) -- 设置线条透明度（220/255，清晰但不过分抢眼）
        japi.DzFrameSetAbsolutePoint(line, Core.POINT_BOTTOMLEFT, 0.0, y) -- 将线条锚定到对应的Y坐标与左侧X=0
        japi.DzFrameSetSize(line, 0.8, thin) -- 设置线条宽度覆盖整屏UI宽度0.8、高度为极细
        japi.DzFrameSetPriority(line, 1000) -- 设置水平线层级为1000（与根容器一致，确保不被其他UI遮挡）
        __grid_h[hi] = line -- 将该线条控件记录到水平线列表中（便于后续显示/隐藏）
        hi = hi + 1 -- 水平线索引加一（准备下一条线）
        y = y + step -- Y坐标递增步长（继续创建下一条线）
    end -- 结束水平线创建循环

    local li = 1 -- 初始化坐标文本索引计数（从1开始）
    local yy = 0.0 -- 初始化交叉点Y坐标为0
    while yy <= 0.6001 do -- 外层循环：遍历所有Y层（含上边界）
        local xx = 0.0 -- 初始化交叉点X坐标为0
        while xx <= 0.8001 do -- 内层循环：遍历所有X列（含右边界）
            local label = japi.DzCreateFrameByTagName("TEXT", "UIDebugGridLabel" .. tostring(li), __grid_root, "template", 0) -- 创建一个TEXT用于显示坐标文本
            japi.DzFrameSetFont(label, "war3mapImported\\fonts.ttf", 0.006, 0) -- 设置字体为导入字体、字号极小（便于密集显示）
            japi.DzFrameSetText(label, string.format("%.2f,%.2f", xx, yy)) -- 设置文本内容为交叉点坐标（保留两位小数）
            japi.DzFrameSetAbsolutePoint(label, Core.POINT_TOPLEFT, xx + 0.001, yy + 0.001) -- 将文本锚定在交叉点略偏右上（避免与线条重叠）
            japi.DzFrameSetPriority(label, 1001) -- 设置坐标文本层级为1001（略高于网格线，保证文本位于线之上）
            __grid_labels[li] = label -- 将该文本控件记录到坐标列表中（便于后续显示/隐藏）
            li = li + 1 -- 坐标文本索引加一（准备下一个交叉点）
            xx = xx + step -- X坐标递增步长（进入下一列）
        end -- 结束X列循环
        yy = yy + step -- Y坐标递增步长（进入下一层）
    end -- 结束Y层循环

    __grid_mouse_label = japi.DzCreateFrameByTagName("TEXT", "UIDebugMouseCoord", __grid_root, "template", 0) -- 创建右上角坐标文本控件（用于实时显示鼠标坐标）
    japi.DzFrameSetFont(__grid_mouse_label, "war3mapImported\\fonts.ttf", 0.012, 0) -- 设置字体文件与字号（适度偏大，便于观察）
    japi.DzFrameSetText(__grid_mouse_label, "Mouse 0.00,0.00") -- 初始化显示文本内容（占位）
    japi.DzFrameSetAbsolutePoint(__grid_mouse_label, Core.POINT_TOPRIGHT, 0.7, 0.5) -- 设置文本控件位置为屏幕右上角，略留边距（便于阅读）
    japi.DzFrameSetPriority(__grid_mouse_label, 1002) -- 设置“鼠标坐标”文本层级为1002（最高于网格线与坐标文本）
end -- 结束__ensure_grid_created函数定义

local function __update_mouse_label() -- 定义内部函数：实时更新右上角“鼠标坐标”文本（仅在网格模式启用时运行）
    if not __grid_mouse_label or __grid_mouse_label == 0 then return end -- 防御性判断：若文本控件未创建则直接返回
    if not (japi and japi.DzGetMouseX) then return end -- 防御性判断：若缺少鼠标位置接口则直接返回
    local mx = japi.DzGetMouseX() -- 读取当前鼠标X坐标（像素）
    local my = (japi.DzGetMouseY and japi.DzGetMouseY()) or 0 -- 读取当前鼠标Y坐标（像素，若接口不存在则0）
    local ww = (japi.DzGetWindowWidth and japi.DzGetWindowWidth()) or (japi.DzGetClientWidth and japi.DzGetClientWidth()) or 0 -- 读取窗口宽度（像素）
    local wh = (japi.DzGetWindowHeight and japi.DzGetWindowHeight()) or (japi.DzGetClientHeight and japi.DzGetClientHeight()) or 0 -- 读取窗口高度（像素）
    if ww == 0 or wh == 0 then return end -- 若窗口尺寸不可用则直接返回（避免除零）
    local ui_w = 0.8 -- 定义UI空间宽度（标准4:3：0.8）
    local ui_h = 0.6 -- 定义UI空间高度（标准4:3：0.6）
    local rx = (mx / ww) * ui_w -- 将像素X坐标归一化到UI空间（0.0~0.8）
    local ry = ((wh - my) / wh) * ui_h -- 将像素Y坐标归一化到UI空间（0.0~0.6，底部为0）
    japi.DzFrameSetText(__grid_mouse_label, string.format("Mouse %.3f,%.3f", rx, ry)) -- 写入格式化坐标文本（保留三位小数）
end -- 结束__update_mouse_label函数定义

local function __grid_show(tp, enable) -- 定义内部函数：显示/隐藏网格（仅对本地玩家执行）
    if CJ.GetLocalPlayer and CJ.GetLocalPlayer() ~= tp then return end -- 防御性：仅在触发玩家的本地机执行（纯表现，避免不同步）
    __ensure_grid_created() -- 调用确保网格已创建（若未创建则进行一次性创建）
    __GRID_ENABLED = not not enable -- 写入网格启用标记（true/false，保证为布尔类型）
    local vis = __GRID_ENABLED -- 读取当前显示标志到局部变量（便于统一调用）
    if __grid_root and __grid_root ~= 0 then japi.DzFrameShow(__grid_root, vis) end -- 显示/隐藏根容器（将同时影响子控件可见性）
    for i = 1, #__grid_v do -- 遍历所有垂直线控件
        local f = __grid_v[i] -- 读取当前索引对应的控件句柄
        if f and f ~= 0 then japi.DzFrameShow(f, vis) end -- 显示/隐藏该控件（与根容器可见性保持一致）
    end -- 结束垂直线遍历
    for i = 1, #__grid_h do -- 遍历所有水平线控件
        local f = __grid_h[i] -- 读取当前索引对应的控件句柄
        if f and f ~= 0 then japi.DzFrameShow(f, vis) end -- 显示/隐藏该控件（与根容器可见性保持一致）
    end -- 结束水平线遍历
    for i = 1, #__grid_labels do -- 遍历所有坐标文本控件
        local f = __grid_labels[i] -- 读取当前索引对应的控件句柄
        if f and f ~= 0 then japi.DzFrameShow(f, vis) end -- 显示/隐藏该控件（与根容器可见性保持一致）
    end -- 结束坐标文本遍历
    if __grid_mouse_label and __grid_mouse_label ~= 0 then japi.DzFrameShow(__grid_mouse_label, vis) end -- 显示/隐藏右上角“鼠标坐标”文本控件（与网格显示一致）
    if not __grid_timer then __grid_timer = CJ.CreateTimer() end -- 若计时器尚未创建则创建计时器（用于坐标实时刷新）
    CJ.PauseTimer(__grid_timer) -- 在切换前暂停计时器（避免重复启动）
    if vis then -- 若当前为显示状态
        __update_mouse_label() -- 立即刷新一次坐标文本（保证显示后即为最新值）
        CJ.TimerStart(__grid_timer, 0.03, true, function() -- 启动本地循环计时器（约每0.03秒更新一次）
            __update_mouse_label() -- 每次计时器触发时刷新坐标文本（与鼠标位置同步）
        end) -- 结束计时器启动块
        print("|cff00ccff[UI.Grid]|r 已开启网格模式（步长0.05，含坐标文本与右上角鼠标坐标）") -- 打印中文提示：网格已开启（包含坐标刷新说明）
    else -- 若当前为隐藏状态
        print("|cffffcc00[UI.Grid]|r 已关闭网格模式") -- 打印中文提示：网格已关闭
    end -- 结束显示/隐藏提示分支
end -- 结束__grid_show函数定义

-- 内部函数：切换UI调试模式（仅对本地玩家执行，确保逻辑同步安全）
local function toggle_ui_debug(tp) -- 定义函数toggle_ui_debug，入参tp为触发聊天的玩家句柄
    if CJ.GetLocalPlayer and CJ.GetLocalPlayer() ~= tp then return end -- 若当前机器不是触发玩家的本地机，则直接返回（只做本地表现）
    _G.__UI_DEBUG_MODE = not not (not _G.__UI_DEBUG_MODE and true or false) -- 写入/切换全局UI调试标记（true表示启用调试模式）
    if _G.__UI_DEBUG_MODE then -- 若启用调试模式
        local okHR, HotReload = pcall(require, "hot_reload") -- 安全加载热更新模块（若已在main.lua中启动则此处仅获取引用）
        if okHR and type(HotReload) == "table" and type(HotReload.Init) == "function" then -- 若模块有效且提供Init入口
            -- HotReload.Init() -- 可选：若未启动，可执行初始化；main.lua已启动则无需重复调用（避免重复计时器）
        end -- 结束热更新模块存在判断
        local okM, Manager = pcall(require, "ui.manager") -- 安全加载UI管理器模块（集中销毁与重建UI控件）
        if okM and type(Manager) == "table" and type(Manager.OnReload) == "function" then -- 若UI管理器提供重载入口
            pcall(Manager.OnReload) -- 安全调用重载流程（Destroy+Init），立即清除旧UI并重建新UI（便于观察修改效果）
        end -- 结束UI管理器重载调用块
        local okD, Drawing = pcall(require, "ui.components.drawing") -- 安全加载绘符台面板模块（用于强制显示面板以微调）
        if okD and type(Drawing) == "table" and type(Drawing.init) == "function" then -- 若绘符台模块可用且包含init入口
            pcall(Drawing.init) -- 确保绘符台已初始化（在重载后立即可见）
            if type(Drawing.show) == "function" then pcall(Drawing.show, true) end -- 强制显示绘符台主面板（方便微调位置与文字）
        end -- 结束绘符台显示调用块
        print("|cff00ccff[UI.Debug]|r 已进入UI调试模式：保存文件后将实时清除并重建UI") -- 中文输出：反馈已进入调试模式并说明效果
    else -- 若关闭调试模式
        local okD, Drawing = pcall(require, "ui.components.drawing") -- 安全加载绘符台模块以隐藏面板
        if okD and type(Drawing) == "table" and type(Drawing.show) == "function" then -- 若绘符台模块有效
            pcall(Drawing.show, false) -- 隐藏绘符台主面板（退出微调展示）
        end -- 结束隐藏调用块
        print("|cffffcc00[UI.Debug]|r 已退出UI调试模式") -- 中文输出：反馈已退出调试模式
    end -- 结束调试模式分支
end -- 结束toggle_ui_debug函数定义

-- 内部函数：为指定玩家查找一个“存活的英雄单位”（用于定位调试命令的中心单位）
local function __find_player_hero(p) -- 定义函数__find_player_hero，入参p为玩家句柄（需为有效玩家）
    local g = CJ.CreateGroup() -- 创建单位组句柄，用于枚举该玩家的单位（原生句柄需销毁避免泄漏）
    CJ.GroupEnumUnitsOfPlayer(g, p, nil) -- 将该玩家所有单位枚举进单位组（不使用过滤器，后续自行判断）
    local hero = nil -- 初始化英雄变量为nil（尚未找到）
    while true do -- 开始循环遍历单位组中的单位（逐个取出）
        local u = CJ.FirstOfGroup(g) -- 读取单位组中的第一个单位句柄（若为空则表示枚举结束）
        if not u then break end -- 若无单位则跳出循环（结束枚举）
        CJ.GroupRemoveUnit(g, u) -- 将该单位从单位组中移除（避免下一次仍返回同一单位造成死循环）
        if CJ.IsUnitType(u, CJ.UNIT_TYPE_HERO) and (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 then -- 判断该单位是否为英雄且存活（生命高于死亡阈值）
            hero = u -- 记录该单位为英雄（作为返回值）
            break -- 已找到英雄，退出枚举循环（无须继续遍历）
        end -- 结束英雄与存活判断分支
    end -- 结束单位枚举循环
    CJ.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，遵循防泄漏原则）
    return hero -- 返回找到的英雄（若未找到则为nil）
end -- 结束__find_player_hero函数定义

-- 内部函数：在英雄周围1000码范围内，对敌方单位造成指定数值的“代码伤害”（用于排查伤害翻倍根因）
local function __apply_debug_damage(tp, amount) -- 定义函数__apply_debug_damage，入参tp为触发玩家，amount为伤害数值
    local hero = __find_player_hero(tp) -- 调用内部查找函数，为该玩家定位一个存活英雄（用于作为施法者/中心）
    if not hero then -- 若未找到英雄（如该玩家无英雄或全部已死亡）
        CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, "|cffff0000[调试伤害]|r 未找到存活英雄，命令无效（请确保有英雄在场）") -- 屏显红字提示：未找到英雄
        print("【调试伤害】未找到存活英雄，跳过执行") -- 打印调试信息：提醒未找到英雄
        return -- 结束处理：无法执行伤害
    end -- 结束未找到英雄分支
    local x = CJ.GetUnitX(hero) -- 读取英雄当前X坐标（作为枚举范围中心）
    local y = CJ.GetUnitY(hero) -- 读取英雄当前Y坐标（作为枚举范围中心）
    local owner = CJ.GetOwningPlayer(hero) -- 读取英雄所属玩家句柄（用于敌友判断）
    local g = CJ.CreateGroup() -- 创建单位组句柄，用于在范围内枚举单位（原生对象需释放）
    CJ.GroupEnumUnitsInRange(g, x, y, 1000.0, nil) -- 在以英雄为中心的1000码范围内枚举单位（不使用过滤器，后续再判定）
    local hit = 0 -- 初始化命中计数为0（用于统计被伤害单位数量）
    while true do -- 开始循环遍历范围内单位（逐个读取）
        local u = CJ.FirstOfGroup(g) -- 从单位组读取一个单位（若为空表示枚举结束）
        if not u then break end -- 若为空则退出循环（结束枚举）
        CJ.GroupRemoveUnit(g, u) -- 将该单位从单位组移除（避免重复返回导致死循环）
        local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 读取单位生命并判定其是否存活（高于死亡阈值）
        local enemy = CJ.IsUnitEnemy(u, owner) -- 判定该单位是否为英雄的敌对单位（仅对敌方造成伤害）
        if alive and enemy then -- 仅当目标存活且为敌方时执行伤害
            local ok = Damage.Deal(hero, u, amount, { kind = "magic", is_spell = true, can_crit = true }) -- 通过统一伤害接口对目标造成指定伤害（标记为技能伤害，可法暴）
            if ok then hit = hit + 1 end -- 若伤害调用返回成功则命中计数加一（统计有效目标）
        end -- 结束存活与敌方判定分支
    end -- 结束单位遍历循环
    CJ.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，防止句柄泄漏）
    CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, string.format("|cff00ff00[调试伤害]|r 英雄周围1000码，共对%d个敌人造成%.1f点伤害", hit, amount)) -- 屏显绿色提示：反馈命中数量与伤害数值（便于直观确认）
    print(string.format("【调试伤害】玩家=%d 英雄句柄=%d 范围=1000 命中=%d 伤害=%.1f", CJ.GetPlayerId(tp), CJ.GetHandleId(hero), hit, amount)) -- 打印详细日志：记录玩家ID、英雄句柄、命中数量与伤害数值
end -- 结束__apply_debug_damage函数定义

-- 初始化：为所有玩家注册“精确匹配 -t ui”的聊天命令，进入/退出UI调试模式
function M.Init() -- 定义函数Init：模块初始化入口，用于注册聊天事件
    if __registered then return end -- 若已注册过则直接返回（避免重复注册导致一次聊天触发两次）
    __registered = true -- 写入已注册标记（后续再次调用Init将被忽略）
    local trig = CJ.CreateTrigger() -- 创建聊天事件触发器句柄（用于绑定“-t ui”命令与扩展参数）
    for i = 0, 15 do -- 遍历最多16位玩家（0~15），为每位玩家注册聊天事件
        local p = CJ.Player(i) -- 读取当前索引对应的玩家句柄（用于注册到触发器）
        CJ.TriggerRegisterPlayerChatEvent(trig, p, "-t ui", false) -- 注册“前缀匹配 -t ui”聊天事件（false=允许跟随参数）
    end -- 结束玩家注册循环
    CJ.TriggerAddAction(trig, function() -- 绑定聊天事件动作函数（当任一玩家输入“-t ui ...”时执行）
        local tp = CJ.GetTriggerPlayer and CJ.GetTriggerPlayer() or CJ.Player(0) -- 读取触发该事件的玩家句柄（若接口不可用则回退玩家1）
        local s = CJ.GetEventPlayerChatString and CJ.GetEventPlayerChatString() or "" -- 读取聊天文本（若不可用则空字符串）
        local rest = s:match("^%-t ui%s*(.*)$") or "" -- 使用模式匹配解析参数部分（去除前缀与可选空格）
        if rest == "" then -- 若无参数（仅 -t ui）
            toggle_ui_debug(tp) -- 调用：切换UI调试模式（重载UI、显示绘符台）
            return -- 返回，结束处理
        end -- 结束无参数分支
        if rest:match("^g%s*$") then -- 若参数为“g”（切换网格模式）
            __grid_show(tp, not __GRID_ENABLED) -- 切换网格显示状态（当前取反）
            return -- 返回，结束处理
        end -- 结束仅g分支
        local mode, flag = rest:match("^g%s+(%a+)%s*(%a*)$") -- 尝试解析“g on/off”等形式（mode=on/off，flag可选）
        if mode == "on" then -- 若为“g on”（显式开启网格）
            __grid_show(tp, true) -- 显示网格（步长0.05、包含坐标文本）
            return -- 返回，结束处理
        elseif mode == "off" then -- 若为“g off”（显式关闭网格）
            __grid_show(tp, false) -- 隐藏网格（保持控件但不可见）
            return -- 返回，结束处理
        end -- 结束on/off分支
        -- 默认兜底：未识别参数时直接切换UI调试模式
        toggle_ui_debug(tp) -- 调用：切换UI调试模式（作为兜底行为）
    end) -- 结束绑定动作函数
    print("|cff00ccff[UI.Debug]|r 已注册聊天命令：-t ui（调试）、-t ui g/on/off（网格）") -- 中文输出：提示命令注册完成与扩展用法

    -- 新增注册：调试伤害命令“-d 数值”（例如：-d 100 → 英雄周围1000码的敌人各受100点伤害）
    local trig_d = CJ.CreateTrigger() -- 创建聊天事件触发器句柄（用于绑定“-d”命令与参数解析）
    for i = 0, 15 do -- 遍历最多16位玩家（0~15），为每位玩家注册“-d”聊天事件
        local p = CJ.Player(i) -- 读取当前索引对应的玩家句柄（用于注册到触发器）
        CJ.TriggerRegisterPlayerChatEvent(trig_d, p, "-d", false) -- 注册“前缀匹配 -d”聊天事件（false=允许跟随参数，如“-d 100”）
    end -- 结束玩家注册循环
    CJ.TriggerAddAction(trig_d, function() -- 绑定聊天事件动作函数（当任一玩家输入“-d ...”时执行）
        local tp = CJ.GetTriggerPlayer and CJ.GetTriggerPlayer() or CJ.Player(0) -- 读取触发该事件的玩家句柄（若接口不可用则回退玩家1）
        local s = CJ.GetEventPlayerChatString and CJ.GetEventPlayerChatString() or "" -- 读取聊天文本（若不可用则空字符串）
        local num = s:match("^%-d%s+(%d+%.?%d*)%s*$") -- 使用模式匹配解析伤害数值（支持整数/小数，忽略首尾空白）
        local amt = tonumber(num or "") -- 将解析到的字符串转换为数字（若失败则为nil）
        if not amt or amt <= 0.0 then -- 若未解析到有效正数值
            CJ.DisplayTimedTextToPlayer(tp, 0.0, 0.0, 3.0, "|cffffcc00[调试伤害]|r 用法：-d <伤害值> 例如 -d 100") -- 屏显黄字提示：输出命令用法示例
            print(string.format("【调试伤害】未解析到有效数值，输入文本=%s", s)) -- 打印调试日志：提示未解析到有效数值与原始文本
            return -- 返回，结束处理（避免执行错误伤害）
        end -- 结束数值有效性分支
        __apply_debug_damage(tp, amt) -- 调用内部函数：在英雄周围1000码范围内对敌人造成指定伤害（用于验证伤害系统与排查翻倍根因）
    end) -- 结束绑定“-d”命令动作函数
    print("|cff00ccff[UI.Debug]|r 已注册聊天命令：-d <数值>（范围1000码，对敌造成代码伤害）") -- 中文输出：提示新增调试伤害命令已注册
end -- 结束Init函数定义

-- 热更新钩子：当本模块被热更时，仅打印提示（无需重复注册）
function M.OnReload() -- 定义函数OnReload：热更回调入口（由热更系统调用）
    print("|cff00ccff[UI.Debug]|r 模块已重载（已保持聊天命令注册状态）") -- 中文输出：提示调试模块已重载
end -- 结束OnReload函数定义

return M -- 返回模块导出表M（供main.lua或其它模块require以注册命令）
