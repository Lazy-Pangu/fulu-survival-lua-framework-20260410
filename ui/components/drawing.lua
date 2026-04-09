local CJ = require "jass.common" -- 引入JASS通用库（用于玩家/单位/物品等原生接口）
local japi = require "jass.japi" -- 引入japi扩展库（用于UI控件创建与属性设置）
local Core = require "ui.core" -- 引入UI核心封装（创建/尺寸/锚点/文本等）
local Event = require "ui.event" -- 引入事件总线模块（UI交互到系统事件桥接）
local Utils = require "ui.utils" -- 引入UI工具模块（快捷槽位创建等）
local State = require "ui.state" -- 引入状态模块（响应式/共享状态工具）
local BrushData = require "talisman_system.brush_data" -- 引入符笔/材料数据模块（用于ID与属性映射）
local Brush = require "talisman_system.brush" -- 引入符笔逻辑模块（读取已装备符笔属性）
local Backpack = require "ui.components.backpack" -- 引入背包组件模块（读取持有物与同步装备）
local ItemState = require "talisman_system.item_state" -- 引入道具状态模块（本地阶段性消耗与剩余查询）
local TalismanDraw = require "talisman_draw" -- 引入绘制系统模块（用于查询当前笔画以进行阶位比对）
local SaveRuntime = require "save_runtime" -- 引入存档运行时模块（用于读取本地玩家已解锁的图鉴）
local Database = require "talisman_system.database" -- 引入符箓模板数据库（用于渲染可临摹模板列表）

local M = {}

local mainFrame = nil -- 主面板句柄（用于承载绘符台UI的背景与控件）
local hitMain = nil   -- 主面板透明命中层（GLUETEXTBUTTON，用于可靠捕获鼠标事件，防止穿透）
local brushSlot = nil -- 符笔槽结构体（包含btn/icon/text）
local paperSlot = nil -- 符纸槽结构体（包含btn/icon）
local cinnabarSlot = nil -- 朱砂槽结构体（包含btn/icon）
local endBtn = nil -- 结束绘制按钮句柄
local endBtnText = nil -- 结束按钮文本句柄
local resultFrame = nil -- 结果展示面板句柄（用于显示识别结果）
local hitResult = nil   -- 结果面板透明命中层（GLUETEXTBUTTON，防止穿透并捕获悬停）
local isVisible = false -- 当前主面板可见性标记

-- 小列表容器与条目句柄（用于符笔/符纸/朱砂选择）
local brushListFrame = nil -- 符笔小列表容器（BACKDROP）
local brushListItems = {} -- 符笔小列表条目按钮数组（每项包含{btn,label,data}）
local paperListFrame = nil -- 符纸小列表容器（BACKDROP）
local paperListItems = {} -- 符纸小列表条目按钮数组（每项包含{btn,label,data}）
local cinnabarListFrame = nil -- 朱砂小列表容器（BACKDROP）
local cinnabarListItems = {} -- 朱砂小列表条目按钮数组（每项包含{btn,label,data}）

-- 当前填入的材料（本地预览，仅影响本地UI显示；实际消耗在主机逻辑中执行）
local currentPaper = nil -- 当前选择的“符纸”条目（表：{id,name,tier,icon,count}）
local currentCinnabar = nil -- 当前选择的“朱砂”条目（表：{id,name,tier,icon,count}）
local currentBrushEntry = nil -- 当前展示的“符笔”条目（表：{id,name,tier,icon,source,page,slot}）

-- 临摹模式常量与运行时状态（全部为本地纯表现，不直接改动同步判定）
local TRACE_POWER_RATE = 0.6 -- 临摹模式凝符效果系数（与临摹版符箓一致，为60%）
local TRACE_PAGE_SIZE = 12 -- 模板选择页每页显示12个图标（4列x3行，兼顾屏幕空间与可读性）
local traceToggleBtn = nil -- 右上角“选择模板/退出临摹”原生按钮
local traceToggleText = nil -- 右上角按钮文本句柄
local traceHintLabel = nil -- 顶部提示文本句柄（显示“临摹仅能发挥符箓6成”）
local traceMaskFrame = nil -- 全屏50%黑遮罩（模板选择弹层）
local tracePanel = nil -- 模板选择居中面板
local traceEmptyLabel = nil -- 无可用模板时的空态文本
local tracePageLabel = nil -- 页码文本句柄
local tracePrevBtn = nil -- 上一页按钮
local traceNextBtn = nil -- 下一页按钮
local traceTemplateItems = {} -- 模板按钮数组（每项包含root/icon,hl,btn,label,data）
local tracePreviewFrame = nil -- 临摹预览图框（20%透明显示，且不绑定命中层以允许鼠标穿透）
local traceState = { -- 临摹UI本地状态
    chooserVisible = false, -- 当前是否显示模板选择弹层
    active = false, -- 当前是否已经选中模板并进入临摹状态
    page = 1, -- 模板选择当前页码
    selectedTemplateId = nil, -- 当前选中的模板ID
}

-- 工具：统一控制主面板底层文字（“选择符纸/选择朱砂/朱砂剩余”）的显隐
local function setBaseLabelsVisible(vis) -- 定义函数setBaseLabelsVisible：根据传入布尔值控制底层标签是否可见
    -- 由于paperLbl、cinLbl在M.init内部定义为局部变量，这里通过闭包访问它们（在下面声明后即可生效）
    if _G.__DrawPaperLbl then Core.show(_G.__DrawPaperLbl, vis) end -- 若全局缓存存在“选择符纸”文本句柄，则设置其显隐
    if _G.__DrawCinLbl then Core.show(_G.__DrawCinLbl, vis) end -- 若全局缓存存在“选择朱砂”文本句柄，则设置其显隐
    if M.cinRemain then Core.show(M.cinRemain, vis) end -- 设置“朱砂剩余”文本的显隐（存在性防御）
end -- 结束setBaseLabelsVisible函数定义

-- 工具：创建一个纯色占位的列表容器（带美术资源说明），并在其上创建N个按钮条目
local function createList(name, parent, rows, width, height, offsetX, offsetY)
    local owner = (japi.DzFrameGetParent and japi.DzFrameGetParent(parent)) or Core.getGameUI() -- 读取参照控件的父级（通常为绘符台主面板）；回退至GameUI
    local frame = Core.createFrameByTag("BACKDROP", name, owner, "StandardBackground", 0) -- 在主面板父级下创建列表背景控件，确保与面板子控件同层域参与排序
    japi.DzFrameSetTexture(frame, "ui\\liebiao.blp", 0) -- 设置列表背景纹理（美术资源：列表底板）
    Core.setSize(frame, width, height) -- 设置列表容器尺寸（宽度与高度由入参决定）
    Core.setPoint(frame, Core.POINT_LEFT, parent, Core.POINT_RIGHT, offsetX, offsetY) -- 位置仍相对传入的参照控件（如槽位按钮），保证贴边效果
    Core.show(frame, false) -- 初始隐藏列表容器（仅在触发显示时显露）
    Core.setPriority(frame, 900) -- 设置列表容器层级为900（显著高于面板80/文字90，确保不被遮挡）

    local items = {}
    local rowHeight = height / rows
    for i = 1, rows do -- 按行数创建条目控件
        local btn = Core.createFrameByTag("GLUETEXTBUTTON", name.."_Btn_"..i, frame, "GlueTextButton", 0) -- 在列表容器下创建透明按钮（承载交互）
        Core.setSize(btn, width - 0.01, rowHeight - 0.002) -- 设置条目按钮尺寸（留出内边距）
        Core.setPoint(btn, Core.POINT_TOPLEFT, frame, Core.POINT_TOPLEFT, 0.006, -0.028 - (i-1)*rowHeight) -- 将条目按钮按行向下排列
        Core.setPriority(btn, 900) -- 条目按钮层级提升至900（保证在主面板子控件之上）
        
        local icon = Core.createFrameByTag("BACKDROP", name.."_Icon_"..i, btn, "StandardBackground", 0) -- 在条目按钮内创建图标（展示物品）
        Core.setSize(icon, rowHeight - 0.004, rowHeight - 0.004) -- 设置图标尺寸（方形，略留边距）
        Core.setPoint(icon, Core.POINT_LEFT, btn, Core.POINT_LEFT, 0.002, 0) -- 将图标贴在条目左侧内边距
        Core.setPriority(icon, 900) -- 图标层级设为900（与按钮一致，避免被覆盖）
        
        local label = Core.createFrameByTag("TEXT", name.."_Txt_"..i, btn, "", 0) -- 在条目按钮内创建文本（显示名称与数量）
        Core.setPoint(label, Core.POINT_LEFT, icon, Core.POINT_RIGHT, 0.005, -0.006) -- 将文本放在图标右侧，稍微下移居中
        Core.setSize(label, width - 0.02 - (rowHeight - 0.004), rowHeight - 0.004) -- 设置文本区域尺寸（填满剩余宽度）
        japi.DzFrameSetFont(label, "war3mapImported\\fonts.ttf", 0.010, 0) -- 设置字体与字号（保证可读性）
        japi.DzFrameSetEnable(label, false) -- 禁用文本事件（避免阻挡按钮交互）
        Core.setPriority(label, 901) -- 文本层级设为901（略高于按钮与图标，确保文本渲染在前）

        -- 绑定悬停事件
        Core.bindScript(btn, Core.EVENT_MOUSE_ENTER, function()
            Event.emit("UI_MOUSE_OVER", true)
        end, true)
        Core.bindScript(btn, Core.EVENT_MOUSE_LEAVE, function()
            Event.emit("UI_MOUSE_OVER", false)
        end, true)

        items[i] = { btn = btn, label = label, icon = icon, data = nil }
    end
    return frame, items
end -- 结束工具函数createList定义

-- 工具：根据模板ID拼接图鉴图标路径（与图鉴面板保持一致）
local function traceIconPath(templateId)
    return string.format("fulutujian\\%s.tga", tostring(templateId or "")) -- 直接复用现有图鉴资源命名规则
end

-- 工具：收集本地玩家已解锁的全部符箓模板，供“选择模板”面板分页显示
local function collectUnlockedTraceTemplates()
    local player = CJ.GetLocalPlayer() -- 仅本地读取图鉴状态（纯客户端表现，不影响同步逻辑）
    local unlocked = SaveRuntime.GetCompendiumSet(player) or {} -- 读取本地玩家图鉴解锁集合
    local list = {} -- 构造有序列表供UI分页
    for templateId, template in pairs(Database.Templates or {}) do -- 遍历模板数据库
        if unlocked[templateId] == true then -- 仅显示已解锁模板，符合“解锁的符箓图标”需求
            list[#list + 1] = {
                id = templateId, -- 保存模板ID（供后续临摹状态记录）
                name = tostring(template.name or templateId), -- 保存模板名称（用于按钮下方文本）
                icon = traceIconPath(templateId), -- 保存图标路径（供按钮与预览复用）
            }
        end
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end) -- 固定排序，确保每次打开顺序可预测
    return list
end

-- 工具：刷新右上角按钮与顶部提示文本
local function refreshTraceButtonState()
    if traceToggleText then -- 防御：按钮文本句柄存在时再更新
        Core.setText(traceToggleText, traceState.active and "退出临摹" or "选择模板") -- 根据当前状态切换文案
    end
    if traceHintLabel then -- 顶部提示仅在“已进入临摹”时显示
        Core.show(traceHintLabel, traceState.active)
        if traceState.active then
            Core.setText(traceHintLabel, string.format("|cffffcc00临摹仅能发挥符箓%d成|r", math.floor(TRACE_POWER_RATE * 10))) -- 显示“6成”提示，保持与设计一致
        end
    end
end

-- 工具：关闭模板选择弹层（不改变已进入的临摹状态）
local function hideTraceChooser()
    traceState.chooserVisible = false -- 记录弹层已关闭
    if traceMaskFrame then Core.show(traceMaskFrame, false) end -- 隐藏全屏遮罩
    if tracePanel then Core.show(tracePanel, false) end -- 隐藏居中面板
    Event.emit("UI_MOUSE_OVER", false) -- 弹层关闭后恢复允许绘制（其余UI的悬停逻辑由各自控件继续接管）
end

-- 工具：真正进入临摹状态（展示透明预览图，且通知绘制系统附加60%效果限制）
local function enterTraceMode(templateData)
    if not templateData or not templateData.id then return end -- 防御：必须提供有效模板数据
    traceState.active = true -- 标记已进入临摹状态
    traceState.selectedTemplateId = templateData.id -- 记录当前模板ID（便于结束绘制时随负载携带）
    if tracePreviewFrame then -- 若预览图框已创建，则更新贴图并显示
        japi.DzFrameSetTexture(tracePreviewFrame, templateData.icon or traceIconPath(templateData.id), 0) -- 设置预览贴图为所选模板图标
        Core.show(tracePreviewFrame, true) -- 显示20%透明度的模板预览图（不绑定按钮，允许鼠标穿透绘制）
    end
    hideTraceChooser() -- 选择完成后自动关闭模板列表
    refreshTraceButtonState() -- 刷新按钮与顶部提示
    Event.emit("DRAW_TRACE_MODE", { active = true, templateId = templateData.id }) -- 通知绘制系统：当前凝符需应用临摹模式衰减
end

-- 工具：退出临摹状态；clearDrawStrokes=true 时额外清空当前笔画与阶段性消耗
local function exitTraceMode(clearDrawStrokes)
    local wasActive = (traceState.active == true) -- 记录退出前是否真的处于临摹状态
    traceState.active = false -- 清空临摹状态标记
    traceState.selectedTemplateId = nil -- 清空模板ID，避免后续误判为临摹产物
    traceState.page = 1 -- 页码复位，便于下次从第一页开始选择
    if tracePreviewFrame then Core.show(tracePreviewFrame, false) end -- 隐藏屏幕中央透明预览图
    hideTraceChooser() -- 同步关闭模板选择弹层（若当前正打开）
    refreshTraceButtonState() -- 恢复按钮为“选择模板”，并隐藏顶部提示
    Event.emit("DRAW_TRACE_MODE", { active = false, templateId = nil }) -- 通知绘制系统清除本地临摹标记
    if wasActive and clearDrawStrokes then -- 仅在“手动退出临摹”时清笔，避免正常凝符时误清掉识别数据
        Event.emit("DRAW_TRACE_EXIT") -- 通知绘制系统立即清除已画笔画与阶段性消耗
    end
end

-- 工具：渲染当前页的“已解锁模板”按钮
local function renderTraceTemplatePage()
    local templates = collectUnlockedTraceTemplates() -- 读取本地已解锁模板列表（每次打开实时刷新，保证图鉴变化后立即生效）
    local total = #templates -- 本地可选模板总数
    local pageCount = math.max(1, math.ceil(total / TRACE_PAGE_SIZE)) -- 计算总页数（至少为1，便于统一逻辑）
    if traceState.page < 1 then traceState.page = 1 end -- 下限保护
    if traceState.page > pageCount then traceState.page = pageCount end -- 上限保护
    local startIndex = (traceState.page - 1) * TRACE_PAGE_SIZE + 1 -- 当前页首个模板索引
    if tracePageLabel then -- 刷新页码文案
        Core.setText(tracePageLabel, string.format("%d / %d", traceState.page, pageCount))
    end
    if tracePrevBtn then Core.show(tracePrevBtn, total > TRACE_PAGE_SIZE) end -- 仅在多页时显示翻页按钮
    if traceNextBtn then Core.show(traceNextBtn, total > TRACE_PAGE_SIZE) end
    if traceEmptyLabel then -- 无模板时显示空态提示
        Core.show(traceEmptyLabel, total == 0)
        if total == 0 then
            Core.setText(traceEmptyLabel, "|cffc0c0c0暂无已解锁符箓，无法开启临摹|r") -- 给出明确原因，避免玩家误会按钮失效
        end
    end
    for i = 1, #traceTemplateItems do -- 逐个刷新固定槽位
        local rec = traceTemplateItems[i]
        local data = templates[startIndex + i - 1]
        rec.data = data -- 写入当前槽位绑定的数据，供点击回调读取
        if data then
            japi.DzFrameSetTexture(rec.icon, data.icon or traceIconPath(data.id), 0) -- 设置槽位图标
            Core.setText(rec.label, data.name or data.id) -- 设置模板名称
            Core.show(rec.root, true) -- 显示槽位
            Core.show(rec.hl, false) -- 默认关闭高亮，悬停时再启用
        else
            Core.setText(rec.label, "") -- 空槽清空文本
            Core.show(rec.root, false) -- 隐藏无数据槽位，避免出现空白按钮
            Core.show(rec.hl, false) -- 同步关闭高亮
        end
    end
end

-- 工具：显示模板选择弹层（全屏50%黑 + 居中图标列表）
local function showTraceChooser()
    traceState.page = 1 -- 每次打开默认回到第一页，降低玩家寻找成本
    if traceMaskFrame then Core.show(traceMaskFrame, true) end -- 显示全屏遮罩
    if tracePanel then Core.show(tracePanel, true) end -- 显示居中面板
    traceState.chooserVisible = true -- 标记弹层已打开
    Event.emit("UI_MOUSE_OVER", true) -- 弹层打开期间阻止绘制，避免在选择模板时落笔
    renderTraceTemplatePage() -- 刷新当前可选模板
end

-- 初始化：创建临摹模式相关UI（右上角按钮、顶部提示、选择弹层、透明预览图）
function M.initTraceFrames(root)
    if traceToggleBtn then return end -- 防御：只创建一次，避免热更前重复生成

    traceToggleBtn = Core.createFrameByTag("BUTTON", "DrawTraceToggleBtn", root, "ScriptDialogButton", 0) -- 创建右上角原生按钮
    Core.setSize(traceToggleBtn, 0.10, 0.032) -- 采用较扁平尺寸，避免遮挡原有HUD
    Core.setPoint(traceToggleBtn, Core.POINT_TOPRIGHT, root, Core.POINT_TOPRIGHT, -0.105, -0.065) -- 按需求微调：按钮向左且向下移动一点
    Core.setPriority(traceToggleBtn, 920) -- 层级高于主面板，避免被局部UI遮挡
    Core.show(traceToggleBtn, false) -- 仅在绘制模式下显示
    traceToggleText = Core.createFrameByTag("TEXT", "DrawTraceToggleTxt", traceToggleBtn, "", 0) -- 创建按钮文本
    Core.setPoint(traceToggleText, Core.POINT_CENTER, traceToggleBtn, Core.POINT_CENTER, 0, 0)
    Core.setText(traceToggleText, "选择模板")
    Core.setFont(traceToggleText, "war3mapImported\\fonts.ttf", 0.0105, 0)
    japi.DzFrameSetEnable(traceToggleText, false) -- 文本不接管鼠标事件，点击仍由按钮本体处理

    traceHintLabel = Core.createFrameByTag("TEXT", "DrawTraceHint", root, "", 0) -- 创建顶部常驻临摹提示
    Core.setPoint(traceHintLabel, Core.POINT_TOP, root, Core.POINT_TOP, 0.0, -0.06) -- 放置在屏幕上方偏中的位置
    Core.setSize(traceHintLabel, 0.24, 0.03)
    Core.setFont(traceHintLabel, "war3mapImported\\fonts.ttf", 0.012, 0)
    Core.setText(traceHintLabel, "|cffffcc00临摹仅能发挥符箓6成|r")
    Core.setPriority(traceHintLabel, 910)
    Core.show(traceHintLabel, false) -- 默认隐藏，仅在临摹状态下显示

    traceMaskFrame = Core.createFrameByTag("BACKDROP", "DrawTraceMask", root, "StandardBackground", 0) -- 创建全屏黑色遮罩
    Core.setAllPoints(traceMaskFrame, root) -- 遮罩覆盖整屏
    japi.DzFrameSetTexture(traceMaskFrame, "Textures\\black32.blp", 0) -- 使用纯黑底图，避免出现偏灰暗屏
    japi.DzFrameSetAlpha(traceMaskFrame, 1) -- 保持50%透明度（纯黑半透明遮罩）
    Core.setPriority(traceMaskFrame, 980) -- 纯黑遮罩仅用于压暗游戏背景，层级需低于模板面板以避免面板发黑
    Core.show(traceMaskFrame, false) -- 初始隐藏，按需打开

    tracePanel = Core.createFrameByTag("BACKDROP", "DrawTracePanel", root, "StandardBackground", 0) -- 创建居中模板面板
    Core.setSize(tracePanel, 0.42, 0.31) -- 面板尺寸兼顾图标展示与屏幕留白
    Core.setPoint(tracePanel, Core.POINT_CENTER, root, Core.POINT_CENTER, 0, -0.005)
    japi.DzFrameSetTexture(tracePanel, "ui\\liebiao.blp", 0) -- 复用现有列表底板作为选择面板
    Core.setPriority(tracePanel, 1300) -- 模板面板强制置于遮罩之上，确保面板本体不受暗化影响
    Core.show(tracePanel, false)

    local traceTitle = Core.createFrameByTag("TEXT", "DrawTraceTitle", tracePanel, "", 0) -- 创建面板标题
    Core.setPoint(traceTitle, Core.POINT_TOP, tracePanel, Core.POINT_TOP, 0, -0.018)
    Core.setSize(traceTitle, 0.26, 0.03)
    Core.setText(traceTitle, "选择临摹模板")
    Core.setFont(traceTitle, "ui\\shouxieziti.ttf", 0.014, 0)
    Core.setPriority(traceTitle, 1301)

    local traceSubtitle = Core.createFrameByTag("TEXT", "DrawTraceSubtitle", tracePanel, "", 0) -- 创建副标题提示
    Core.setPoint(traceSubtitle, Core.POINT_TOP, traceTitle, Core.POINT_BOTTOM, 0, -0.008)
    Core.setSize(traceSubtitle, 0.34, 0.03)
    Core.setText(traceSubtitle, "|cffffcc00临摹仅能发挥符箓6成|r")
    Core.setFont(traceSubtitle, "war3mapImported\\fonts.ttf", 0.010, 0)
    Core.setPriority(traceSubtitle, 1301)

    traceEmptyLabel = Core.createFrameByTag("TEXT", "DrawTraceEmpty", tracePanel, "", 0) -- 创建空态文本
    Core.setPoint(traceEmptyLabel, Core.POINT_CENTER, tracePanel, Core.POINT_CENTER, 0, 0)
    Core.setSize(traceEmptyLabel, 0.30, 0.04)
    Core.setText(traceEmptyLabel, "")
    Core.setFont(traceEmptyLabel, "war3mapImported\\fonts.ttf", 0.011, 0)
    Core.setPriority(traceEmptyLabel, 1301)
    Core.show(traceEmptyLabel, false)

    tracePageLabel = Core.createFrameByTag("TEXT", "DrawTracePage", tracePanel, "", 0) -- 创建页码文本
    Core.setPoint(tracePageLabel, Core.POINT_BOTTOM, tracePanel, Core.POINT_BOTTOM, 0, 0.020)
    Core.setSize(tracePageLabel, 0.08, 0.02)
    Core.setText(tracePageLabel, "1 / 1")
    Core.setFont(tracePageLabel, "war3mapImported\\fonts.ttf", 0.009, 0)
    Core.setPriority(tracePageLabel, 1301)

    tracePrevBtn = Core.createFrameByTag("BUTTON", "DrawTracePrevBtn", tracePanel, "ScriptDialogButton", 0) -- 创建上一页按钮
    Core.setSize(tracePrevBtn, 0.05, 0.025)
    Core.setPoint(tracePrevBtn, Core.POINT_BOTTOMLEFT, tracePanel, Core.POINT_BOTTOMLEFT, 0.05, 0.012)
    Core.setPriority(tracePrevBtn, 1301)
    local prevTxt = Core.createFrameByTag("TEXT", "DrawTracePrevTxt", tracePrevBtn, "", 0)
    Core.setPoint(prevTxt, Core.POINT_CENTER, tracePrevBtn, Core.POINT_CENTER, 0, 0)
    Core.setText(prevTxt, "上一页")
    Core.setFont(prevTxt, "war3mapImported\\fonts.ttf", 0.0085, 0)
    japi.DzFrameSetEnable(prevTxt, false)

    traceNextBtn = Core.createFrameByTag("BUTTON", "DrawTraceNextBtn", tracePanel, "ScriptDialogButton", 0) -- 创建下一页按钮
    Core.setSize(traceNextBtn, 0.05, 0.025)
    Core.setPoint(traceNextBtn, Core.POINT_BOTTOMRIGHT, tracePanel, Core.POINT_BOTTOMRIGHT, -0.05, 0.012)
    Core.setPriority(traceNextBtn, 1301)
    local nextTxt = Core.createFrameByTag("TEXT", "DrawTraceNextTxt", traceNextBtn, "", 0)
    Core.setPoint(nextTxt, Core.POINT_CENTER, traceNextBtn, Core.POINT_CENTER, 0, 0)
    Core.setText(nextTxt, "下一页")
    Core.setFont(nextTxt, "war3mapImported\\fonts.ttf", 0.0085, 0)
    japi.DzFrameSetEnable(nextTxt, false)

    local cellWidth = 0.072 -- 模板图标区域宽度
    local cellHeight = 0.085 -- 模板图标区域高度（含名称）
    local startX = 0.040 -- 第一列起点
    local startY = -0.070 -- 第一行起点
    for i = 1, TRACE_PAGE_SIZE do -- 创建固定数量的模板槽位，后续仅做数据刷新
        local col = (i - 1) % 4 -- 4列布局
        local row = math.floor((i - 1) / 4) -- 3行布局
        local cell = Core.createFrameByTag("FRAME", "DrawTraceCell_" .. i, tracePanel, "", 0) -- 创建槽位根容器
        Core.setSize(cell, cellWidth, cellHeight)
        Core.setPoint(cell, Core.POINT_TOPLEFT, tracePanel, Core.POINT_TOPLEFT, startX + col * 0.092, startY - row * 0.082)
        Core.setPriority(cell, 1301)

        local icon = Core.createFrameByTag("BACKDROP", "DrawTraceIcon_" .. i, cell, "StandardBackground", 0) -- 创建图标底板
        Core.setSize(icon, 0.055, 0.055)
        Core.setPoint(icon, Core.POINT_TOP, cell, Core.POINT_TOP, 0, 0)
        Core.setPriority(icon, 1301)

        local hl = Core.createFrameByTag("BACKDROP", "DrawTraceHL_" .. i, cell, "StandardBackground", 0) -- 创建悬停高亮层
        Core.setAllPoints(hl, icon)
        japi.DzFrameSetTexture(hl, "Textures\\white.blp", 0) -- 使用纯白贴图叠加实现高亮
        japi.DzFrameSetAlpha(hl, 90) -- 高亮强度控制在较柔和范围，避免遮盖图标细节
        Core.setPriority(hl, 1302)
        Core.show(hl, false)

        local btn = Core.createFrameByTag("GLUETEXTBUTTON", "DrawTraceBtn_" .. i, cell, "GlueTextButton", 0) -- 创建交互按钮
        Core.setAllPoints(btn, icon)
        Core.setPriority(btn, 1303)

        local label = Core.createFrameByTag("TEXT", "DrawTraceLabel_" .. i, cell, "", 0) -- 创建名称文本
        Core.setPoint(label, Core.POINT_TOP, icon, Core.POINT_BOTTOM, 0, -0.004)
        Core.setSize(label, 0.08, 0.02)
        Core.setText(label, "")
        Core.setFont(label, "war3mapImported\\fonts.ttf", 0.0082, 0)
        Core.setPriority(label, 1301)
        japi.DzFrameSetEnable(label, false)

        traceTemplateItems[i] = { root = cell, icon = icon, hl = hl, btn = btn, label = label, data = nil } -- 保存槽位结构体

        Core.bindScript(btn, Core.EVENT_MOUSE_ENTER, function() -- 悬停时显示高亮并阻止误绘制
            Core.show(hl, true)
            Event.emit("UI_MOUSE_OVER", true)
        end, true)
        Core.bindScript(btn, Core.EVENT_MOUSE_LEAVE, function() -- 离开时关闭高亮
            Core.show(hl, false)
            Event.emit("UI_MOUSE_OVER", traceState.chooserVisible == true) -- 修复：若弹层已关闭，必须恢复false，避免卡死无法绘制
        end, true)
        Core.bindScript(btn, Core.EVENT_CLICK, function() -- 点击图标：进入临摹并显示透明大图
            local data = traceTemplateItems[i] and traceTemplateItems[i].data or nil
            if not data then return end -- 防御：空槽位不响应
            enterTraceMode(data)
        end, false)
    end

    tracePreviewFrame = Core.createFrameByTag("BACKDROP", "DrawTracePreview", root, "StandardBackground", 0) -- 创建大图预览框（不添加命中层，保证可被鼠标穿透）
    Core.setSize(tracePreviewFrame, 0.34, 0.34) -- 以较大尺寸显示在屏幕中央，便于玩家对照临摹
    Core.setPoint(tracePreviewFrame, Core.POINT_CENTER, root, Core.POINT_CENTER, 0, 0.03) -- 按需求微调：20%透明预览图整体上移一点
    japi.DzFrameSetTexture(tracePreviewFrame, "ui\\black.blp", 0) -- 初始化为占位贴图，实际进入临摹时会被替换
    japi.DzFrameSetAlpha(tracePreviewFrame, 51) -- 设置为约20%透明度显示，既能看见轮廓，又尽量不遮挡绘制视野
    Core.setPriority(tracePreviewFrame, 40) -- 放在世界层之上、主面板之下，避免盖住操作面板
    Core.show(tracePreviewFrame, false)

    Core.bindScript(traceToggleBtn, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true) -- 右上角按钮悬停时阻止绘制
    Core.bindScript(traceToggleBtn, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)
    Core.bindScript(traceToggleBtn, Core.EVENT_CLICK, function() -- 右上角按钮点击：未临摹时打开选择，已临摹时退出并清笔
        if traceState.active then
            exitTraceMode(true) -- 主动退出临摹：清除预览、状态与当前已画笔画
        else
            if traceState.chooserVisible then
                hideTraceChooser() -- 再次点击可关闭当前选择弹层
            else
                showTraceChooser() -- 打开模板选择弹层
            end
        end
    end, false)

    Core.bindScript(tracePrevBtn, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(tracePrevBtn, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", traceState.chooserVisible == true) end, true)
    Core.bindScript(tracePrevBtn, Core.EVENT_CLICK, function() -- 上一页逻辑仅影响本地弹层展示
        traceState.page = math.max(1, (traceState.page or 1) - 1)
        renderTraceTemplatePage()
    end, false)
    Core.bindScript(traceNextBtn, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
    Core.bindScript(traceNextBtn, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", traceState.chooserVisible == true) end, true)
    Core.bindScript(traceNextBtn, Core.EVENT_CLICK, function() -- 下一页逻辑仅影响本地弹层展示
        traceState.page = (traceState.page or 1) + 1
        renderTraceTemplatePage()
    end, false)

    refreshTraceButtonState() -- 初始化文案与显隐状态
end

-- 初始化UI
function M.init()
    if mainFrame then return end -- 若主面板已存在则直接返回（避免重复创建）
    if not Core.isJapiAvailable() then return end -- 若UI扩展库不可用则跳过绘符面板创建（逻辑仍可运行）

    local root = Core.getGameUI()
    
    -- 主面板（纵向长方形）
    mainFrame = Core.createFrameByTag("BACKDROP", "DrawMain", root, "StandardBackground", 0) -- 创建背景面板（承载绘符台UI）
    japi.DzFrameSetTexture(mainFrame, "ui\\futai-mianban.blp", 0) -- 设置背景纹理为占位（美术需提供：木纹/石案、边框、主题色）
    Core.setSize(mainFrame, 0.14, 0.35) -- 设置主面板尺寸（宽14%屏幕，高35%屏幕）
    Core.setPoint(mainFrame, Core.POINT_LEFT, root, Core.POINT_LEFT, 0.05, 0.05) -- 将主面板锚定到屏幕左侧，右偏移5%
    Core.show(mainFrame, false) -- 初始隐藏主面板，等待进入绘制模式后显示

    -- 主面板透明命中层（防穿透）：使用FRAME覆盖主面板全域以可靠捕获鼠标进入/离开事件（不拦截点击）
    hitMain = Core.createFrameByTag("FRAME", "DrawMainHit", mainFrame, "", 0) -- 创建透明框架作为命中层（防穿透）
    if hitMain then -- 防御性校验
        japi.DzFrameSetAllPoints(hitMain, mainFrame) -- 将命中层覆盖主面板全部区域
        Core.show(hitMain, true) -- 显示命中层
        japi.DzFrameSetPriority(mainFrame, 80) -- 设置主面板层级
    end

    -- 标题
    local title = Core.createFrameByTag("TEXT", "DrawTitle", mainFrame, "", 0)
    Core.setPoint(title, Core.POINT_TOP, mainFrame, Core.POINT_TOP, 0.007, -0.009) -- 调整标题位置
    Core.setSize(title, 0.04, 0.04)
    Core.setText(title, "绘符台")
    Core.setFont(title, "ui\\shouxieziti.ttf", 0.130, 0) -- 采用Core封装设置字体与字号

    -- 符笔槽（展示）
    brushSlot = Utils.createSlot("DrawBrushSlot", mainFrame, 0.04, "ui\\black.blp") -- 创建“符笔”槽位（初始图标占位）
    Core.setPoint(brushSlot.btn, Core.POINT_TOP, mainFrame, Core.POINT_TOP, 0, -0.065)
    -- 符笔属性文本
    local brushText = Core.createFrameByTag("TEXT", "DrawBrushTxt", mainFrame, "", 0)
    Core.setPoint(brushText, Core.POINT_LEFT, brushSlot.btn, Core.POINT_RIGHT, -0.034, -0.063)
    Core.setText(brushText, "未装备符笔")
    Core.setSize(brushText, 0.08, 0.04)
    japi.DzFrameSetFont(brushText, "war3mapImported\\fonts.ttf", 0.010, 0) -- 自定义字体
    brushSlot.text = brushText

    -- 符纸槽
    paperSlot = Utils.createSlot("DrawPaperSlot", mainFrame, 0.04, "ui\\black.blp") -- 创建“符纸”槽位（初始图标占位）
    Core.setPoint(paperSlot.btn, Core.POINT_TOP, brushSlot.btn, Core.POINT_BOTTOM, -0.04, -0.07)
    local paperLbl = Core.createFrameByTag("TEXT", "DrawPaperLbl", mainFrame, "", 0)
    Core.setPoint(paperLbl, Core.POINT_RIGHT, paperSlot.btn, Core.POINT_LEFT, 0.088, -0.01)
    Core.setText(paperLbl, "选择符纸")
    japi.DzFrameSetFont(paperLbl, "war3mapImported\\fonts.ttf", 0.012, 0) -- 自定义字体
    japi.DzFrameSetPriority(paperLbl, 90)
    _G.__DrawPaperLbl = paperLbl -- 将“选择符纸”文本句柄缓存到全局表（供setBaseLabelsVisible访问）



    -- 朱砂槽
    cinnabarSlot = Utils.createSlot("DrawCinnabarSlot", mainFrame, 0.04, "ui\\black.blp") -- 创建“朱砂”槽位（初始图标占位）
    Core.setPoint(cinnabarSlot.btn, Core.POINT_TOP, paperSlot.btn, Core.POINT_BOTTOM, 0, -0.01)
    local cinLbl = Core.createFrameByTag("TEXT", "DrawCinLbl", mainFrame, "", 0)
    Core.setPoint(cinLbl, Core.POINT_RIGHT, cinnabarSlot.btn, Core.POINT_LEFT, 0.088, 0.007)
    Core.setText(cinLbl, "选择朱砂")
    japi.DzFrameSetFont(cinLbl, "war3mapImported\\fonts.ttf", 0.012, 0) -- 自定义字体
    _G.__DrawCinLbl = cinLbl -- 将“选择朱砂”文本句柄缓存到全局表（供setBaseLabelsVisible访问）
    local cinRemain = Core.createFrameByTag("TEXT", "DrawCinRemain", mainFrame, "", 0) -- 创建“剩余朱砂”文本控件
    Core.setPoint(cinRemain, Core.POINT_LEFT, cinnabarSlot.btn, Core.POINT_RIGHT, 0.04, -0.012) -- 初始定位在朱砂槽右侧，等待列表创建后再重定位到列表下方
    Core.setText(cinRemain, "请放置朱砂") -- 初始显示（未选择）
    japi.DzFrameSetFont(cinRemain, "war3mapImported\\fonts.ttf", 0.011, 0) -- 使用系统字体，字号与列表一致
    japi.DzFrameSetPriority(cinRemain, 90) -- 设置层级
    M.cinRemain = cinRemain -- 保存句柄以便后续更新

    -- 创建“符笔/符纸/朱砂”选择列表
    brushListFrame, brushListItems = createList("DrawBrushList", brushSlot.btn, 6, 0.1, 0.18, 0.03, -0.03) -- 创建“符笔”选择列表容器与条目
    paperListFrame, paperListItems = createList("DrawPaperList", paperSlot.btn, 6, 0.1, 0.18, 0.03, -0.05) -- 创建“符纸”选择列表容器与条目
    cinnabarListFrame, cinnabarListItems = createList("DrawCinList", cinnabarSlot.btn, 6, 0.1, 0.18, 0.03, -0.05) -- 创建“朱砂”选择列表容器与条目


    -- 结束绘制按钮
    endBtn = Core.createFrameByTag("BUTTON", "DrawEndBtn", mainFrame, "ScriptDialogButton", 0) -- 创建“结束绘制”按钮（进入凝符流程）
    Core.setSize(endBtn, 0.098, 0.0432)
    Core.setPoint(endBtn, Core.POINT_BOTTOM, mainFrame, Core.POINT_BOTTOM, 0, 0.024)
    endBtnText = Core.createFrameByTag("TEXT", "DrawEndBtnTxt", endBtn, "", 0)
    Core.setPoint(endBtnText, Core.POINT_CENTER, endBtn, Core.POINT_CENTER, 0, 0)
    Core.setText(endBtnText, "结束绘制")
    japi.DzFrameSetFont(endBtnText, "ui\\shouxieziti.ttf", 0.012, 0) -- 自定义字体
    japi.DzFrameSetEnable(endBtnText, false) -- 禁用文本事件，防止遮挡按钮点击

    -- 绑定结束事件
    Core.bindScript(endBtn, Core.EVENT_CLICK, function() -- 绑定结束绘制按钮点击事件
        M.showCondensing() -- 更新按钮文案为“正在凝符...”并弹出提示（纯表现）
        Event.emit("DRAW_END_BTN", { -- 向绘制系统发送“结束绘制”事件（携带已选择材料）
            paper = currentPaper, -- 传递当前选择的符纸（可能为nil，表示未使用）
            cinnabar = currentCinnabar, -- 传递当前选择的朱砂（可能为nil，表示未使用）
            traceMode = (traceState.active == true), -- 标记本次凝符是否处于临摹模式（影响同步后的实际效果）
            traceTemplateId = traceState.selectedTemplateId -- 额外携带本地选择的模板ID，便于后续扩展与调试
        }) -- 结束事件负载构造
    end, false) -- sync=false：按钮逻辑走统一系统，最终消耗在主机执行

    -- 鼠标进入/离开主面板（命中层）时，发出UI悬停事件以阻止绘制笔迹（使用命中层以避免BACKDROP穿透）
    local mainEnterTarget = hitMain or mainFrame -- 优先使用透明命中层；若失败则退回背景面板
    Core.bindScript(mainEnterTarget, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入主面板区域
        Event.emit("UI_MOUSE_OVER", true) -- 通知绘制系统：鼠标当前在UI内（阻止左键绘制）
    end, true) -- sync=true：纯本地表现不改变全局状态，避免不同步
    Core.bindScript(mainEnterTarget, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开主面板区域
        Event.emit("UI_MOUSE_OVER", false) -- 通知绘制系统：鼠标已离开UI（恢复允许绘制）
    end, true) -- sync=true：仅发本地事件
    Core.bindScript(endBtn, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入结束按钮
        Event.emit("UI_MOUSE_OVER", true) -- 阻止在按钮上按下时绘制
    end, true)
    Core.bindScript(endBtn, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开结束按钮
        Event.emit("UI_MOUSE_OVER", false) -- 恢复允许绘制
    end, true)
    
    -- 结果展示面板
    M.initResultFrame(root) -- 初始化识别结果面板（包含匹配列表与描述）
    M.initTraceFrames(root) -- 初始化临摹模式额外UI（右上角按钮、模板选择面板、透明预览图）


    -- 列表容器悬停标记（防误绘制）：进入/离开时发出本地阻塞事件
    Core.bindScript(brushListFrame, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true) -- 鼠标进入符笔列表容器
    Core.bindScript(brushListFrame, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true) -- 鼠标离开符笔列表容器
    Core.bindScript(paperListFrame, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true) -- 鼠标进入符纸列表容器
    Core.bindScript(paperListFrame, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true) -- 鼠标离开符纸列表容器
    Core.bindScript(cinnabarListFrame, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true) -- 鼠标进入朱砂列表容器
    Core.bindScript(cinnabarListFrame, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true) -- 鼠标离开朱砂列表容器
    
    -- 绑定符纸槽点击事件（点击弹出小列表选择，不自动填充）
    Core.bindScript(paperSlot.btn, Core.EVENT_CLICK, function() -- 左键点击符纸槽
        local player = CJ.GetLocalPlayer() -- 读取本地玩家（仅本地打开列表）
        local owned = Backpack.GetOwnedMaterials(player) -- 聚合当前玩家拥有的材料（含背包与英雄物品栏）
        local list = owned.PAPER or {} -- 读取“符纸”列表（已按阶位降序排序）
        Core.show(cinnabarListFrame, false) -- 隐藏其他列表（互斥）
        Core.show(brushListFrame, false) -- 隐藏其他列表（互斥）
        Core.show(paperListFrame, true) -- 显示符纸列表
        setBaseLabelsVisible(false) -- 隐藏主面板底层文字，避免与列表发生层级覆盖与视觉冲突
        for i = 1, #paperListItems do
            local entry = list[i]
            paperListItems[i].data = entry
            if entry then
                japi.DzFrameSetTexture(paperListItems[i].icon, entry.icon, 0)
                Core.show(paperListItems[i].icon, true)
                local text = string.format("%s x%d", entry.name, entry.count or 1)
                Core.setText(paperListItems[i].label, text)
                Core.show(paperListItems[i].btn, true)
                Core.bindScript(paperListItems[i].btn, Core.EVENT_CLICK, function()
                    currentPaper = entry
                    japi.DzFrameSetTexture(paperSlot.icon, entry.icon, 0)
                    Core.show(paperSlot.icon, true)
                    Core.show(paperListFrame, false)
                    setBaseLabelsVisible(true) -- 列表关闭后恢复底层文字显示（保证正常阅读）
                    -- 记录符纸选择到状态模块（用于绘制前置校验）：仅本地写入，不影响全局
                    local psel = CJ.GetLocalPlayer() -- 读取本地玩家（仅本地状态）
                    local okIS, ItemState = pcall(require, 'talisman_system.item_state') -- 安全引入状态模块
                    if okIS and ItemState and ItemState.SetSelectedPaper then -- 防御：接口存在
                        ItemState.SetSelectedPaper(psel, entry.id, entry.tier) -- 写入当前选择的符纸ID与阶位
                    end -- 结束防御分支
                end, false)
            else
                Core.setText(paperListItems[i].label, "")
                Core.show(paperListItems[i].icon, false)
                Core.show(paperListItems[i].btn, false)
            end
        end
    end, false) -- sync=false：打开小列表为纯客户端表现
    Core.bindScript(paperSlot.btn, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入符纸槽
        Event.emit("UI_MOUSE_OVER", true) -- 阻止绘制
        if currentPaper and currentPaper.id then
            local name = currentPaper.name
            local desc = nil
            if japi.EXGetItemDataString then
                local ok, res = pcall(japi.EXGetItemDataString, currentPaper.id, 3)
                if ok then desc = res end
                if not name then
                    local ok2, res2 = pcall(japi.EXGetItemDataString, currentPaper.id, 4)
                    if ok2 then name = res2 end
                end
            end
            Backpack.ShowTooltipPanel(name, desc, 1)
        end
    end, true)
    Core.bindScript(paperSlot.btn, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开符纸槽
        Event.emit("UI_MOUSE_OVER", false) -- 允许绘制
        Backpack.HideTooltipPanel()
    end, true)
    
    -- 绑定朱砂槽点击事件（点击弹出小列表选择，不自动填充）
    Core.bindScript(cinnabarSlot.btn, Core.EVENT_CLICK, function() -- 左键点击朱砂槽
        local player = CJ.GetLocalPlayer() -- 读取本地玩家（仅本地打开列表）
        local owned = Backpack.GetOwnedMaterials(player) -- 聚合当前玩家拥有的材料（含背包与英雄物品栏）
        local list = owned.CINNABAR or {} -- 读取“朱砂”列表（已按阶位降序排序）
        Core.show(paperListFrame, false) -- 隐藏其他列表（互斥）
        Core.show(brushListFrame, false) -- 隐藏其他列表（互斥）
        Core.show(cinnabarListFrame, true) -- 显示朱砂列表
        setBaseLabelsVisible(false) -- 隐藏主面板底层文字，避免与列表发生层级覆盖与视觉冲突
        for i = 1, #cinnabarListItems do
            local entry = list[i]
            cinnabarListItems[i].data = entry
            if entry then
                japi.DzFrameSetTexture(cinnabarListItems[i].icon, entry.icon, 0)
                Core.show(cinnabarListItems[i].icon, true)
                local text = string.format("%s %dg", entry.name, entry.count or 0)
                Core.setText(cinnabarListItems[i].label, text)
                Core.show(cinnabarListItems[i].btn, true)
                Core.bindScript(cinnabarListItems[i].btn, Core.EVENT_CLICK, function() -- 绑定朱砂条目点击事件（选择该朱砂）
                    local p = CJ.GetLocalPlayer() -- 读取本地玩家（仅本地进行选择与提示）
                    local strokes = TalismanDraw.GetStrokes(p) or {} -- 查询当前绘制的笔画列表（用于判断是否存在纹路）
                    local curTier = ItemState.GetCurrentCinnabarTier(p) -- 读取当前已记录的朱砂阶位（来自第一次选择或上次绘制）
                    local newTier = entry.tier -- 将要选择的朱砂阶位（来自条目数据）
                    if (strokes and #strokes > 0) and (curTier ~= nil) and (newTier ~= curTier) then -- 若存在纹路且阶位不匹配
                    CJ.DisplayTimedTextToPlayer(p, 0.50, 0.80, 3.0, "|cffffff00请更换同阶朱砂|r") -- 屏幕中上方黄色提示（提示阶位不匹配）
                    Core.show(cinnabarListFrame, false) -- 关闭列表（避免误触）
                    setBaseLabelsVisible(true) -- 修复：拦截选择后也要恢复“选择符纸/选择朱砂”底层标签
                    return -- 阻止选择不同阶位的朱砂
                end
                    currentCinnabar = entry -- 记录当前选择的朱砂条目到本地预览状态
                    japi.DzFrameSetTexture(cinnabarSlot.icon, entry.icon, 0) -- 更新朱砂槽图标为该朱砂图标
                    Core.show(cinnabarSlot.icon, true) -- 显示朱砂槽图标
                    Core.show(cinnabarListFrame, false) -- 关闭朱砂列表（完成选择）
                    print(string.format("|cffFFD700[CINNABAR]|r 本地选择朱砂 pid=%d id=%d count=%d", CJ.GetPlayerId(p) + 1, tonumber(entry.id) or -1, tonumber(entry.count) or 0)) -- 控制台打印：记录本地玩家选择的朱砂条目（用于对齐背包/绘符台显示）
                    ItemState.SetSelectedCinnabar(p, entry.id, entry.count or 0) -- 将选择写入道具状态模块（初始满值）
                    local cur, tot = ItemState.GetCinnabarRemaining(p) -- 查询当前/总剩余（绘符台状态）
                    Core.setText(M.cinRemain, string.format("朱砂：%d/%dg", cur, tot)) -- 更新“剩余朱砂”文本显示
                    setBaseLabelsVisible(true) -- 列表关闭后恢复底层文字显示（保证正常阅读）
                    -- 额外记录：将当前选择的朱砂阶位写入状态（已有），此处保持原逻辑
                end, false)
            else
                Core.setText(cinnabarListItems[i].label, "")
                Core.show(cinnabarListItems[i].icon, false)
                Core.show(cinnabarListItems[i].btn, false)
            end
        end
    end, false) -- sync=false：打开小列表为纯客户端表现
    Core.bindScript(cinnabarSlot.btn, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入朱砂槽
        Event.emit("UI_MOUSE_OVER", true) -- 阻止绘制
        if currentCinnabar and currentCinnabar.id then
            local name = currentCinnabar.name
            local desc = nil
            if japi.EXGetItemDataString then
                local ok, res = pcall(japi.EXGetItemDataString, currentCinnabar.id, 3)
                if ok then desc = res end
                if not name then
                    local ok2, res2 = pcall(japi.EXGetItemDataString, currentCinnabar.id, 4)
                    if ok2 then name = res2 end
                end
            end
            Backpack.ShowTooltipPanel(name, desc, 1)
        end
    end, true)
    Core.bindScript(cinnabarSlot.btn, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开朱砂槽
        Event.emit("UI_MOUSE_OVER", false) -- 允许绘制
        Backpack.HideTooltipPanel()
    end, true)

    -- 符笔槽悬停与点击交互（点击弹出小列表并支持“替换”至英雄物品栏）
    Core.bindScript(brushSlot.btn, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入符笔槽
        Event.emit("UI_MOUSE_OVER", true) -- 阻止绘制（悬停UI）
        
        local name, desc
        
        -- 优先显示预览的符笔
        if currentBrushEntry and currentBrushEntry.id then
            name = currentBrushEntry.name
            if japi.EXGetItemDataString then
                local ok, res = pcall(japi.EXGetItemDataString, currentBrushEntry.id, 3)
                if ok then desc = res end
                if not name then
                     local ok2, res2 = pcall(japi.EXGetItemDataString, currentBrushEntry.id, 4)
                     if ok2 then name = res2 end
                end
            end
        else
            -- 否则显示实际装备的符笔
            local p = CJ.GetLocalPlayer()
            local stats, hero, item = Brush.getPlayerBrushStats(p)
            if stats and stats.exists and item then
                local id = CJ.GetItemTypeId(item)
                name = stats.name
                if japi.EXGetItemDataString then
                    local ok, res = pcall(japi.EXGetItemDataString, id, 3)
                    if ok then desc = res end
                    if not name then
                        local ok2, res2 = pcall(japi.EXGetItemDataString, id, 4)
                        if ok2 then name = res2 end
                    end
                end
            end
        end
        
        if name then
            Backpack.ShowTooltipPanel(name, desc, 1)
        end
    end, true) -- sync=true：仅本地标记
    Core.bindScript(brushSlot.btn, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开符笔槽
        Event.emit("UI_MOUSE_OVER", false) -- 允许绘制（离开UI）
        Backpack.HideTooltipPanel()
    end, true) -- sync=true：仅本地标记
    Core.bindScript(brushSlot.btn, Core.EVENT_CLICK, function() -- 左键点击符笔槽（仅本地弹出列表，不改变物品位置）
        local player = CJ.GetLocalPlayer() -- 读取本地玩家（本地表现）
        local list = Backpack.GetOwnedBrushItems(player) -- 读取玩家拥有的符笔（英雄物品栏+背包“装备”页，已按阶位降序）
        Core.show(paperListFrame, false) -- 隐藏符纸列表（互斥）
        Core.show(cinnabarListFrame, false) -- 隐藏朱砂列表（互斥）
        Core.show(brushListFrame, true) -- 显示符笔列表（本地UI）
        setBaseLabelsVisible(false) -- 隐藏主面板底层文字，避免与列表发生层级覆盖与视觉冲突
        for i = 1, #brushListItems do
            local entry = list[i]
            brushListItems[i].data = entry
            if entry then
                japi.DzFrameSetTexture(brushListItems[i].icon, entry.icon, 0)
                Core.show(brushListItems[i].icon, true)
                local text = string.format("%s", entry.name)
                Core.setText(brushListItems[i].label, text)
                Core.show(brushListItems[i].btn, true)
                Core.bindScript(brushListItems[i].btn, Core.EVENT_CLICK, function() -- 点击列表条目选择符笔（不转移、不装备）
                    currentBrushEntry = entry -- 记录当前选择的符笔条目（仅本地预览）
                    japi.DzFrameSetTexture(brushSlot.icon, entry.icon, 0) -- 更新符笔槽图标为所选符笔图标（本地显示）
                    Core.show(brushSlot.icon, true) -- 显示符笔槽图标（确保可见）
                    local psel = CJ.GetLocalPlayer() -- 读取本地玩家（用于记录所选符笔到本地状态）
                    if ItemState and ItemState.SetSelectedBrush then -- 防御：状态模块与接口存在
                        ItemState.SetSelectedBrush(psel, entry.id) -- 将所选符笔类型ID写入道具状态模块（供凝符负载携带并在主机侧应用完美度加成）
                    end -- 结束接口存在分支
                    -- 不进行任何背包/物品栏搬运：保持原始位置，避免不同步与用户不期望的转移
                    local data = BrushData.getByItemId(entry.id) -- 根据物品ID读取符笔定义（用于属性预览）
                    if data then -- 若定义存在
                        local desc = string.format("%s\n三维+%d\n朱砂省:%.1f%%\n额外:%.1f%%\n完美:%.1f%%", 
                            data.name, data.stats, data.save_rate*100, data.extra_rate*100, data.perfect_rate*100) -- 构造属性描述文本（百分比保留1位小数以准确显示如1.2%）
                        Core.setText(brushSlot.text, desc) -- 更新属性文本（本地显示）
                    end -- 结束定义存在分支
                    Core.show(brushListFrame, false) -- 选择后隐藏列表（收起）
                    setBaseLabelsVisible(true) -- 列表关闭后恢复底层文字显示（保证正常阅读）
                end, false) -- sync=false：仅本地UI选择，不影响全局状态
            else
                Core.setText(brushListItems[i].label, "")
                Core.show(brushListItems[i].icon, false)
                Core.show(brushListItems[i].btn, false)
            end
        end
    end, false) -- sync=false：打开小列表为纯客户端表现

    -- 监听绘制开始/结束
    Event.on("DRAW_STATE", function(state) -- 监听绘制模式状态事件（开始/结束）
        if state == "START" then
            M.show(true)
        else
            M.show(false)
        end
    end)

    -- 监听绘制结果
    Event.on("DRAW_RESULT", function(data)
        M.showResult(data)
    end)
    Event.on("CINNABAR_REMAIN", function(payload)
        if M.cinRemain and payload and payload.current and payload.total then -- 防御性校验
            Core.setText(M.cinRemain, string.format("朱砂：%d/%dg", payload.current, payload.total)) -- 更新文本内容
        end
    end)
end

-- 初始化结果展示面板
function M.initResultFrame(root)
    resultFrame = Core.createFrameByTag("BACKDROP", "DrawResultFrame", root, "StandardBackground", 0) -- 创建结果面板背景（BACKDROP）
    japi.DzFrameSetTexture(resultFrame, "ui\\jieguo.blp",0)
    Core.setSize(resultFrame, 0.10, 0.17) -- 设置结果面板尺寸（宽20%，高35%）
    Core.setPoint(resultFrame, Core.POINT_LEFT, mainFrame, Core.POINT_RIGHT, 0.01, 0.0) -- 结果面板放置在主面板右侧，间隔1%
    Core.show(resultFrame, false) -- 初始隐藏结果面板
    japi.DzFrameSetPriority(resultFrame, 85) -- 设置结果面板层级

    -- 结果面板透明命中层（防穿透）：使用FRAME覆盖结果面板（不拦截点击）
    hitResult = Core.createFrameByTag("FRAME", "DrawResultHit", resultFrame, "", 0) -- 创建透明框架作为命中层
    if hitResult then -- 防御性校验：命中层句柄有效
        japi.DzFrameSetAllPoints(hitResult, resultFrame) -- 将命中层覆盖结果面板全部区域（可靠捕获鼠标事件）
        Core.show(hitResult, true) -- 显示命中层（仅事件接收，不改变视觉）
    end
    
    -- 标题
    local title = Core.createFrameByTag("TEXT", "DrawResultTitle", resultFrame, "", 0)
    Core.setPoint(title, Core.POINT_TOP, resultFrame, Core.POINT_TOP, 0, -0.010)
    Core.setText(title, "|cff000000绘符结果|r") -- 黑色标题
    Core.setSize(title, 0.04, 0.04)
    Core.setFont(title, "ui\\shouxieziti.ttf", 0.132, 0) -- 采用Core封装设置字体与字号
    
    -- 状态文本
    local status = Core.createFrameByTag("TEXT", "DrawResultStatus", resultFrame, "", 0)
    Core.setPoint(status, Core.POINT_TOP, title, Core.POINT_BOTTOM, 00.01, -0.01)
    Core.setSize(status, 0.10, 0.04)
    Core.setText(status, "")
    M.resultStatus = status
    
    -- 描述文本 (名称)
    local desc = Core.createFrameByTag("TEXT", "DrawResultDesc", resultFrame, "", 0)
    Core.setPoint(desc, Core.POINT_TOP, status, Core.POINT_BOTTOM, 0, -0.01)
    Core.setSize(desc, 0.08, 0.06)
    Core.setText(desc, "")
    M.resultDesc = desc

    -- 详细信息文本 (品质、耗时、笔画)
    local detail = Core.createFrameByTag("TEXT", "DrawResultDetail", resultFrame, "", 0)
    Core.setPoint(detail, Core.POINT_TOP, desc, Core.POINT_BOTTOM, 0, -0.01)
    Core.setSize(detail, 0.08, 0.06)
    Core.setText(detail, "")
    M.resultDetail = detail
    
    -- 列表容器 (仅显示前5名)
    M.matchLabels = {}
    for i = 1, 5 do
        local label = Core.createFrameByTag("TEXT", "DrawMatch_"..i, resultFrame, "", 0)
        Core.setPoint(label, Core.POINT_TOPLEFT, resultFrame, Core.POINT_TOPLEFT, 0.01, -0.12 - (i-1)*0.018)
        Core.setSize(label, 0.08, 0.04)
        Core.setText(label, "")
        M.matchLabels[i] = label
    end

    -- 结果面板也需要悬停标记，避免在浏览识别结果时误绘制（使用命中层防止BACKDROP穿透）
    local resultEnterTarget = hitResult or resultFrame -- 优先使用透明命中层；失败则退回背景面板
    Core.bindScript(resultEnterTarget, Core.EVENT_MOUSE_ENTER, function() -- 鼠标进入结果面板区域
        Event.emit("UI_MOUSE_OVER", true) -- 阻止绘制（鼠标悬停UI）
    end, true) -- sync=true：仅发本地事件，不改全局状态
    Core.bindScript(resultEnterTarget, Core.EVENT_MOUSE_LEAVE, function() -- 鼠标离开结果面板区域
        Event.emit("UI_MOUSE_OVER", false) -- 允许绘制（鼠标离开UI）
    end, true) -- sync=true：仅发本地事件
end

-- 显示“正在凝符”
function M.showCondensing() -- 定义函数showCondensing：更新按钮文案并弹提示（纯表现）
    if endBtnText then -- 若按钮文本句柄有效
        Core.setText(endBtnText, "正在凝符...") -- 设置“正在凝符...”文案
    end -- 结束句柄存在分支
    Event.emit("MSG", "正在凝符，请稍候...") -- 在屏幕中央显示提示（本地消息）
end -- 结束函数showCondensing定义

-- 显示结果
function M.showResult(data)
    if not resultFrame then return end
    Core.show(resultFrame, true)
    
    -- 恢复按钮文字
    if endBtnText then
        Core.setText(endBtnText, "结束绘制")
    end
    
    local duration = data.duration or 0
    local strokes = data.strokeCount or 0
    
    if data.success then
        Core.setText(M.resultStatus, "|cff006400绘制成功！|r") -- 深绿色
        Core.setText(M.resultDesc, "|cff000000" .. (data.name or "未知") .. "|r") -- 黑色
        
        -- 计算品质
        local score = data.score or 0
        local qualityStr = "|cff808080普通|r"
        if score >= 0.95 then qualityStr = "|cffFFD700完美|r"
        elseif score >= 0.85 then qualityStr = "|cffA020F0稀有|r"
        elseif score >= 0.75 then qualityStr = "|cff0000FF优秀|r"
        end
        
        local details = string.format("|cff333333相似度: %.1f%%|r\n品质: %s\n|cff333333耗时: %.1f秒  笔画: %d|r", 
            score * 100, qualityStr, duration, strokes)
        Core.setText(M.resultDetail, details)
        
        -- 清空列表
        for i = 1, 5 do Core.setText(M.matchLabels[i], "") end
        
        -- 显示大字提示
        Event.emit("MSG", "|cff00ff00绘制符箓成功: " .. (data.name or "未知") .. "|r")
    else
        Core.setText(M.resultStatus, "|cff8B0000未识别 - 自创符箓|r") -- 深红色
        if data.selfCreated then
            Core.setText(M.resultDesc, "|cff000000" .. (data.selfCreated.name or "无名") .. "|r") -- 黑色
            
            local qualityStr = "|cff808080普通|r"
            local q = data.selfCreated.quality or 1
            if q >= 4 then qualityStr = "|cffFFD700传说|r"
            elseif q >= 3 then qualityStr = "|cffA020F0史诗|r"
            elseif q >= 2 then qualityStr = "|cff0000FF精良|r"
            end

            local details = string.format("|cff333333%s|r\n品质: %s\n|cff333333耗时: %.1f秒  笔画: %d|r", 
                data.selfCreated.desc or "", qualityStr, duration, strokes)
            Core.setText(M.resultDetail, details)
            
            -- 显示大字提示
            Event.emit("MSG", "|cffffcc00自创符箓: " .. (data.selfCreated.name or "未知") .. "|r")
        end
        
        -- 显示前5个匹配
        if data.topMatches then
            for i = 1, 5 do
                local match = data.topMatches[i]
                if match then
                    local color = "|cff555555" -- 深灰色
                    if match.score > 0.6 then color = "|cff8B0000" -- 深红色
                    elseif match.score > 0.4 then color = "|cff00008B" -- 深蓝色
                    end
                    -- 黑色序号和名称，深色分数
                    local text = string.format("|cff000000%d.%s|r %s%.0f%%|r", i, match.template.name, color, match.score * 100)
                    Core.setText(M.matchLabels[i], text)
                else
                    Core.setText(M.matchLabels[i], "")
                end
            end
        end
    end
    if M._result_timer then CJ.DestroyTimer(M._result_timer) M._result_timer = nil end
    M._result_timer = CJ.CreateTimer()
    CJ.TimerStart(M._result_timer, 0.0, false, function() -- 延长显示时间到8秒，以便阅读更多信息
        Core.show(resultFrame, false)
        CJ.DestroyTimer(M._result_timer)
        M._result_timer = nil
    end)
end

function M.show(show) -- 定义函数show：控制绘符主面板显示与默认槽位刷新逻辑
    if not mainFrame then return end -- 若主面板未创建则返回
    isVisible = show -- 记录当前显示状态到模块级变量
    Core.show(mainFrame, show) -- 显示或隐藏主面板
    if traceToggleBtn then Core.show(traceToggleBtn, show) end -- 绘制模式开启时显示右上角临摹按钮，退出时隐藏
    if show then -- 若切换为显示
        setBaseLabelsVisible(true) -- 修复：每次进入绘制模式时强制恢复底层标签，避免上次列表状态残留导致文字消失
        hideTraceChooser() -- 每次进入绘制模式先关闭模板弹层，避免沿用旧的遮罩状态
        if tracePreviewFrame then Core.show(tracePreviewFrame, false) end -- 进入绘制模式时默认不显示旧的临摹大图，必须重新选择模板
        traceState.chooserVisible = false -- 清理弹层状态标记
        traceState.active = false -- 每次新进入绘制模式时重置临摹状态，避免跨次绘制残留
        traceState.selectedTemplateId = nil -- 清理上次选中的模板ID
        traceState.page = 1 -- 重置页码
        refreshTraceButtonState() -- 同步刷新按钮与顶部提示
        Event.emit("DRAW_TRACE_MODE", { active = false, templateId = nil }) -- 通知绘制系统重置本地临摹标记（纯本地状态清理）
        -- [新增] 强制刷新 UI 渲染队列，确保绘符台在最前
        -- 延迟一帧调用 RebuildTooltipFrames，确保它覆盖在绘符台之上
        local t = CJ.CreateTimer()
        CJ.TimerStart(t, 0.5, false, function()
            CJ.DestroyTimer(t)
            if Backpack and Backpack.RebuildTooltipFrames then
                print("【绘符台】面板显示后重建说明面板...")
                Backpack.RebuildTooltipFrames()
            end
        end)
        
        -- 重置本地选择状态（每次打开面板时清空，避免上次选择残留）

        local p = CJ.GetLocalPlayer() -- 读取本地玩家（仅本地更新UI）
        -- 1) 符笔槽：自动展示“最高阶位符笔”（来自英雄背包或背包“装备”页）
        local ownedBrushes = Backpack.GetOwnedBrushItems(p) -- 读取拥有的符笔列表（已按阶位降序）
        if ownedBrushes and #ownedBrushes > 0 then -- 若玩家拥有至少一个符笔
            local top = ownedBrushes[1] -- 取最高阶位符笔条目
            currentBrushEntry = top -- 记录当前展示的符笔条目
            japi.DzFrameSetTexture(brushSlot.icon, top.icon, 0) -- 更新符笔槽图标为该符笔图标
            Core.show(brushSlot.icon, true) -- 显示符笔槽图标
            local data = BrushData.getByItemId(top.id) -- 读取符笔定义以构造属性文本
            if data then -- 若定义有效
                local desc = string.format("|cffFFD700%s|r\n|cffFFFFFF三维|r+|cff00FF00%d|r\n|cffFFFFFF朱砂省:|r|cff00FF00%.1f%%|r\n|cffFFFFFF额外:|r|cff00FF00%.1f%%|r\n|cffFFFFFF完美:|r|cff00FF00%.1f%%|r", 
                    data.name, data.stats, data.save_rate*100, data.extra_rate*100, data.perfect_rate*100) -- 构造属性描述文本（百分比保留1位小数以与配置一致）
                Core.setText(brushSlot.text, desc) -- 设置符笔属性文本
                if ItemState and ItemState.SetSelectedBrush then -- 防御：状态模块与接口存在
                    ItemState.SetSelectedBrush(p, top.id) -- 默认将最高阶位符笔记录为“当前选择的符笔”（便于凝符时应用完美度加成）
                end -- 结束接口存在分支
            else -- 若未找到定义（极少数情况）
                Core.setText(brushSlot.text, top.name or "未知符笔") -- 回退显示名称
            end -- 结束定义存在分支
        else -- 若未持有任何符笔
            Core.show(brushSlot.icon, false) -- 隐藏符笔槽图标
            Core.setText(brushSlot.text, "|cff808080未装备符笔|r") -- 显示提示文本
        end -- 结束持有符笔判断

        -- 2) 材料槽：不自动填充，等待玩家点击后在小列表中选择
        currentPaper = nil -- 清空当前符纸选择
        currentCinnabar = nil -- 清空当前朱砂选择
        Core.show(paperSlot.icon, false) -- 隐藏符纸槽图标（未选择）
        Core.show(cinnabarSlot.icon, false) -- 隐藏朱砂槽图标（未选择）
        local cur, tot = ItemState.GetCinnabarRemaining(p) -- 读取当前“剩余朱砂：当前/总”
        if M.cinRemain then Core.setText(M.cinRemain, string.format("|cff00FF00%d|r/|cff00FF00%d|rg", cur, tot)) end -- 刷新文本显示
    else -- 若切换为隐藏
        hideTraceChooser() -- 退出绘制模式时关闭模板弹层（仅隐藏UI，不额外清理识别中的笔画）
        if tracePreviewFrame then Core.show(tracePreviewFrame, false) end -- 隐藏透明预览图，避免残留在普通游戏视图中
        traceState.chooserVisible = false -- 清理本地状态标记
        traceState.active = false -- 退出绘制模式时重置临摹状态（不触发清笔，避免干扰正常凝符流程）
        traceState.selectedTemplateId = nil -- 清理当前模板ID
        traceState.page = 1 -- 页码回到初始值
        refreshTraceButtonState() -- 恢复按钮文案与顶部提示
        Event.emit("DRAW_TRACE_MODE", { active = false, templateId = nil }) -- 确保绘制系统本地状态同步清空
        Core.show(brushListFrame, false) -- 隐藏符笔列表
        Core.show(paperListFrame, false) -- 隐藏符纸列表
        Core.show(cinnabarListFrame, false) -- 隐藏朱砂列表
        setBaseLabelsVisible(true) -- 退出绘制模式前恢复标签，确保下次进入时“选择符纸/选择朱砂”可见
    end -- 结束显示状态分支
end -- 结束函数show定义


 
-- ============================================================================
-- 热更新适配：模块被重载时触发UI管理器重建（避免mainFrame已存在导致init早退）
-- ============================================================================
-- 注意：UI模块的统一重载由全局热更新系统处理（hot_reload.lua）
-- 这里不再主动触发 UI Manager 重载，以避免递归重载与重复日志
-- 导出：更新“剩余朱砂”HUD（供外部模块在同步刷新时调用）
function M.UpdateCinnabarHUD(player)
    if not M.cinRemain then return end -- 防御：文本控件不存在
    if player ~= CJ.GetLocalPlayer() then return end -- 仅本地更新
    local ItemState = require "talisman_system.item_state" -- 引入状态模块
    local cur, tot = ItemState.GetCinnabarRemaining(player) -- 查询当前/总剩余
    Core.setText(M.cinRemain, string.format("朱砂：%d/%dg", cur, tot)) -- 更新文本
end

return M
