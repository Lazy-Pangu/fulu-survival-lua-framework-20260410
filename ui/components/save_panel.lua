local Core = require "ui.core" -- 引入UI核心封装
local Event = require "ui.event" -- 引入事件总线
local jass = require "jass.common" -- 引入JASS通用库
local japi = require "jass.japi" -- 引入JAPI扩展库
local SaveRuntime = require "save_runtime" -- 引入存档实现层
local TDB = require "talisman_system.database" -- 引入符箓数据库
local Backpack = require "ui.components.backpack" -- 引入背包组件（复用Tooltip）
local ProductDefs = require "mall.product_defs"

local M = {} -- 模块导出表

-- 资源路径
local TEX_BG = "cundang\\cundang.tga" -- 面板主背景

-- 左侧标签初始配置
local DEFAULT_TABS = {
    { id = "compendium", name = "符箓图鉴" },
    { id = "mall",       name = "灵石商城" },
    { id = "achv",       name = "成就解锁" },
    { id = "stash",      name = "存档道具" },
}

-- 内部状态
local __created = false
local __root = nil
local __left = nil
local __right = nil
-- local __title = nil -- [移除] 顶部标题
local __previewRoot = nil
local __previewImg = nil
local __previewBtn = nil
local __tabs = {}
local __tab_map = {}
local __active_id = nil
local __page = 1
local __pageText = nil
local __btnPrev = nil
local __btnNext = nil
local __cells = {} -- 右侧格子控件缓存

-- 常量：布局尺寸
local WIDTH = 0.45  
local HEIGHT = 0.31
local LEFT_W = 0.08
local RIGHT_W = WIDTH - LEFT_W - 0.02
local CELL = 0.032
local CELL_COLS = 6
local CELL_ROWS = 3
local CELL_GAP = 0.0065
local ITEMS_PER_PAGE = CELL_COLS * CELL_ROWS

-- 图鉴/商城资源与占位
local ICON_DEFAULT = "ReplaceableTextures\\CommandButtons\\BTNSelectHeroOn.blp"
local ICON_LOCKED  = "ui\\black.blp"
local ICON_COMP_LOCKED = "js\\js.tga"
local ICON_ACHV_LOCKED = "cundang\\chengjiu2.tga"

local function tier_color_text(tier, text)
    local t = math.floor(tonumber(tier) or 0)
    local color = "|cffffffff"
    if t <= 0 then
        color = "|cff9d9d9d"
    elseif t == 1 then
        color = "|cffffffff"
    elseif t == 2 then
        color = "|cff1eff00"
    elseif t == 3 then
        color = "|cff0070dd"
    else
        color = "|cffff8000"
    end
    return color .. tostring(text or "") .. "|r"
end

-- 商城（平台）配置
local MALL_ITEMS = ProductDefs.GetPlatformProducts() or {}

-- 工具函数：根据ID获取图标
local function small_icon_for(tid)
    return string.format("fulutujian\\%s.tga", tostring(tid or ""))
end

local function big_icon_for(tid)
    return string.format("fulutujian\\%s.tga", tostring(tid or ""))
end

local function open_preview(texPath)
    if not (__previewRoot and __previewImg and __previewBtn) then return end
    japi.DzFrameSetTexture(__previewImg, texPath or ICON_DEFAULT, 0)
    Core.show(__previewRoot, true)
end

local function close_preview()
    if __previewRoot then Core.show(__previewRoot, false) end
end

-- 前向声明
local render_placeholder

-- 工具：清空右侧内容
local function clear_right()
    for i = 1, #__cells do
        local c = __cells[i]
        if c and c.root then
            japi.DzFrameShow(c.root, false)
        end
    end
end

-- 工具：确保格子存在
local function ensure_cell(index)
    local rec = __cells[index]
    if rec then return rec end
    -- 创建格子根容器
    local root = Core.createFrameByTag("FRAME", "SaveCell"..index, __right, "", 0)
    Core.setSize(root, CELL, CELL + 0.036)
    -- 图标
    local icon = Core.createFrameByTag("BACKDROP", "SaveCellIcon"..index, root, "", 0)
    Core.setSize(icon, CELL, CELL)
    Core.setPoint(icon, Core.POINT_TOPLEFT, root, Core.POINT_TOPLEFT, 0, 0)
    japi.DzFrameSetTexture(icon, ICON_DEFAULT, 0)
    -- 按钮
    local btn = Core.createFrameByTag("GLUETEXTBUTTON", "SaveCellBtn"..index, root, "", 0)
    japi.DzFrameSetAllPoints(btn, icon)
    local label = Core.createFrameByTag("TEXT", "SaveCellLabel"..index, root, "", 0)
    Core.setPoint(label, Core.POINT_TOP, icon, Core.POINT_BOTTOM, 0, -0.0035)
    japi.DzFrameSetFont(label, "war3mapImported\\fonts.ttf", 0.0058, 0)
    Core.setText(label, "")
    japi.DzFrameSetEnable(label, false)
    local priceLabel = Core.createFrameByTag("TEXT", "SaveCellPrice"..index, root, "", 0)
    Core.setPoint(priceLabel, Core.POINT_TOP, label, Core.POINT_BOTTOM, 0, -0.0015)
    Core.setFont(priceLabel, "zt\\fzkt.ttf", 0.006, 0)
    Core.setText(priceLabel, "")
    japi.DzFrameSetEnable(priceLabel, false)
    local stoneLabel = Core.createFrameByTag("TEXT", "SaveCellStone"..index, root, "", 0)
    Core.setPoint(stoneLabel, Core.POINT_TOP, priceLabel, Core.POINT_BOTTOM, 0, -0.0015)
    Core.setFont(stoneLabel, "zt\\fzkt.ttf", 0.0055, 0)
    Core.setText(stoneLabel, "")
    japi.DzFrameSetEnable(stoneLabel, false)
    local lockText = Core.createFrameByTag("TEXT", "SaveCellLockText"..index, root, "", 0)
    Core.setPoint(lockText, Core.POINT_CENTER, icon, Core.POINT_CENTER, 0, 0)
    Core.setFont(lockText, "zt\\fzkt.ttf", 0.0075, 0)
    Core.setText(lockText, "")
    japi.DzFrameSetEnable(lockText, false)
    japi.DzFrameShow(lockText, false)
    
    rec = { root = root, icon = icon, btn = btn, label = label, priceLabel = priceLabel, stoneLabel = stoneLabel, lockText = lockText }
    __cells[index] = rec
    return rec
end

-- 工具：布局右侧格子
local function layout_cells()
    local startX = 0.020
    local startY = -0.044
    
    for r = 1, CELL_ROWS do
        for c = 1, CELL_COLS do
            local idx = (r - 1) * CELL_COLS + c
            local rec = ensure_cell(idx)
            local ox = startX + (c - 1) * (CELL + CELL_GAP)
            local oy = startY - (r - 1) * (CELL + 0.020)
            Core.setPoint(rec.root, Core.POINT_TOPLEFT, __right, Core.POINT_TOPLEFT, ox, oy)
        end
    end
end

-- ============================================================================
-- 符箓图鉴渲染
-- ============================================================================
local function collect_all_talismans()
    local list = {}
    if not TDB or not TDB.Templates then return list end
    for id, tpl in pairs(TDB.Templates) do
        list[#list + 1] = { id = id, name = tpl.name or id, desc = tpl.desc }
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return list
end

local __cache_talisman_list

local function render_compendium()
    clear_right()
    if not __cache_talisman_list or #__cache_talisman_list == 0 then
        __cache_talisman_list = collect_all_talismans()
    end
    local list = __cache_talisman_list or {}
    local total = #list
    
    if total == 0 then
        render_placeholder("图鉴")
        return 
    end

    local p = jass.GetLocalPlayer()
    local unlocked = SaveRuntime.GetCompendiumSet(p) or {}
    
    layout_cells()
    
    local startIndex = ( __page - 1 ) * ITEMS_PER_PAGE + 1
    local endIndex   = math.min(total, startIndex + ITEMS_PER_PAGE - 1)
    local cellIdx = 0
    
    for i = startIndex, endIndex do
        local tpl = list[i]
        cellIdx = cellIdx + 1
        local rec = ensure_cell(cellIdx)
        
        local tid = tpl.id
        local isUnlocked = unlocked[tid] == true
        local iconPath = isUnlocked and small_icon_for(tid) or ICON_COMP_LOCKED
        local nameText = isUnlocked and (tpl.name or tid) or "？？？"
        local descText = isUnlocked and (tpl.desc or "已解锁符箓") or "该符箓尚未解锁"
        
        Core.setText(rec.label, nameText)
        japi.DzFrameSetTexture(rec.icon, iconPath, 0)
        if rec.lockText then
            Core.setText(rec.lockText, isUnlocked and "" or "未解锁")
            japi.DzFrameShow(rec.lockText, not isUnlocked)
        end
        japi.DzFrameShow(rec.root, true)
        
        local bigTex = big_icon_for(tid)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_ENTER, function()
            Event.emit("UI_MOUSE_OVER", true)
            Backpack.ShowTooltipPanel(nameText, descText, nil)
        end, true)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_LEAVE, function()
            Event.emit("UI_MOUSE_OVER", false)
            Backpack.HideTooltipPanel()
        end, true)
        
        Core.bindScript(rec.btn, Core.EVENT_CLICK, function()
            if isUnlocked then
                open_preview(bigTex)
            end
        end, false)
    end
    
    if __pageText then japi.DzFrameSetText(__pageText, tostring(__page)) end
end

-- ============================================================================
-- 存档道具渲染
-- ============================================================================
local function mall_mode(cfg)
    local mode = tostring(cfg and cfg.grant_mode or "")
    if mode ~= "" then
        return mode
    end
    if cfg and (cfg.show_count or cfg.count_mode) then
        return "count"
    end
    return "duration"
end

local function update_page_text(total)
    local pages = math.max(1, math.ceil(math.max(0, total or 0) / ITEMS_PER_PAGE))
    if __page > pages then
        __page = pages
    end
    if __pageText then
        japi.DzFrameSetText(__pageText, string.format("%d / %d", __page, pages))
    end
end

local function collect_mall_items_for_view(player)
    local list = {}
    for i = 1, #MALL_ITEMS do
        local cfg = MALL_ITEMS[i]
        local owned = false
        local owned_count = 0
        local mode = mall_mode(cfg)
        if japi.DzAPI_Map_HasMallItem then
            owned = japi.DzAPI_Map_HasMallItem(player, tostring(cfg.key))
        end
        if owned and (mode == "count" or mode == "round") and japi.DzAPI_Map_GetMallItemCount then
            owned_count = tonumber(japi.DzAPI_Map_GetMallItemCount(player, tostring(cfg.key))) or 0
        end
        list[#list + 1] = { cfg = cfg, owned = owned, count = owned_count, mode = mode }
    end
    return list
end

local function collect_stash_items_for_view(player)
    local list = {}
    for i = 1, #MALL_ITEMS do
        local cfg = MALL_ITEMS[i]
        local mode = mall_mode(cfg)
        local owned = false
        local owned_count = 0
        if japi.DzAPI_Map_HasMallItem then
            owned = japi.DzAPI_Map_HasMallItem(player, tostring(cfg.key))
        end
        if SaveRuntime.GetMallOwnedCount then
            owned_count = owned_count + (tonumber(SaveRuntime.GetMallOwnedCount(player, tostring(cfg.key))) or 0)
        end
        if owned and (mode == "count" or mode == "round") and japi.DzAPI_Map_GetMallItemCount then
            owned_count = owned_count + (tonumber(japi.DzAPI_Map_GetMallItemCount(player, tostring(cfg.key))) or 0)
        elseif owned and owned_count <= 0 then
            owned_count = 1
        end
        if owned or owned_count > 0 then
            list[#list + 1] = { cfg = cfg, count = owned_count, mode = mode, kind = "mall" }
        end
    end
    local owned_map = SaveRuntime.GetShopOwnedMap(player) or {}
    for sid, ct in pairs(owned_map) do
        local count = tonumber(ct) or 0
        local def = ProductDefs.GetSaveItemDef(sid)
        if def and count > 0 then
            list[#list + 1] = { cfg = def, count = count, mode = "count", kind = "save" }
        end
    end
    table.sort(list, function(a, b)
        local ak = tostring((a.cfg and (a.cfg.key or a.cfg.id)) or "")
        local bk = tostring((b.cfg and (b.cfg.key or b.cfg.id)) or "")
        return ak < bk
    end)
    return list
end

local function render_mall_all()
    clear_right()
    layout_cells()
    local p = jass.GetLocalPlayer()
    local mall_list = collect_mall_items_for_view(p)
    update_page_text(#mall_list)
    local startIndex = ( __page - 1 ) * ITEMS_PER_PAGE + 1
    local endIndex   = math.min(#mall_list, startIndex + ITEMS_PER_PAGE - 1)
    local cellIdx = 0
    
    for i = startIndex, endIndex do
        local node = mall_list[i]
        local cfg = node.cfg
        cellIdx = cellIdx + 1
        local rec = ensure_cell(cellIdx)
        local rmb_price = tonumber(cfg.price) or 0
        local stone_price = rmb_price * 1000
        local titleText = tostring(cfg.name or cfg.key)
        local labelText = tier_color_text(cfg.tier, titleText)
        local priceText = ""
        local stoneText = ""
        local descText = string.format("%s\n【平台购买】%d U币\n【灵石购买】%d 灵石", tostring(cfg.detail or "点击后选择购买方式"), rmb_price, stone_price)
        if node.owned then
            descText = descText .. "\n【当前状态】平台已拥有"
        end
        Core.setText(rec.label, labelText)
        japi.DzFrameSetFont(rec.label, "war3mapImported\\fonts.ttf", 0.0062, 0)
        Core.setText(rec.priceLabel, priceText)
        Core.setText(rec.stoneLabel, stoneText)
        japi.DzFrameSetTexture(rec.icon, cfg.icon or ICON_DEFAULT, 0)
        if rec.lockText then
            Core.setText(rec.lockText, "")
            japi.DzFrameShow(rec.lockText, false)
        end
        japi.DzFrameShow(rec.root, true)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_ENTER, function() 
            Event.emit("UI_MOUSE_OVER", true) 
            Backpack.ShowTooltipPanel(titleText, descText, nil)
        end, true)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_LEAVE, function() 
            Event.emit("UI_MOUSE_OVER", false) 
            Backpack.HideTooltipPanel()
        end, true)
        
        Core.bindScript(rec.btn, Core.EVENT_CLICK, function()
            if not M._purchase_dialog then
                M._build_purchase_dialog()
            end
            M._show_purchase_dialog(cfg, stone_price)
        end, false)
    end
end

local function render_stash_owned()
    clear_right()
    layout_cells()
    local p = jass.GetLocalPlayer()
    local stash_list = collect_stash_items_for_view(p)
    update_page_text(#stash_list)
    local startIndex = ( __page - 1 ) * ITEMS_PER_PAGE + 1
    local endIndex   = math.min(#stash_list, startIndex + ITEMS_PER_PAGE - 1)
    local cellIdx = 0
    for i = startIndex, endIndex do
        local node = stash_list[i]
        local cfg = node.cfg
        local rec = ensure_cell(cellIdx + 1)
        cellIdx = cellIdx + 1
        local count = tonumber(node.count) or 0
        local titleText = tostring(cfg.name or cfg.key or cfg.id)
        local labelText = tier_color_text(cfg.tier, titleText)
        local priceText = ""
        local stoneText = ""
        if node.mode == "round" then
            priceText = tostring(math.max(0, count)) .. "局"
        elseif node.mode == "count" then
            priceText = "x" .. tostring(math.max(1, count))
        else
            priceText = "已激活"
        end
        Core.setText(rec.label, labelText)
        japi.DzFrameSetFont(rec.label, "war3mapImported\\fonts.ttf", 0.0058, 0)
        Core.setText(rec.priceLabel, priceText)
        Core.setText(rec.stoneLabel, stoneText)
        japi.DzFrameSetTexture(rec.icon, cfg.icon or ICON_DEFAULT, 0)
        if rec.lockText then
            Core.setText(rec.lockText, "")
            japi.DzFrameShow(rec.lockText, false)
        end
        japi.DzFrameShow(rec.root, true)
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_ENTER, function()
            Event.emit("UI_MOUSE_OVER", true)
            Backpack.ShowTooltipPanel(titleText, tostring(cfg.detail or ""), nil)
        end, true)
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_LEAVE, function()
            Event.emit("UI_MOUSE_OVER", false)
            Backpack.HideTooltipPanel()
        end, true)
        Core.bindScript(rec.btn, Core.EVENT_CLICK, function() end, false)
    end
end

-- ============================================================================
-- 购买弹窗
-- ============================================================================
function M._build_purchase_dialog()
    local root = Core.getGameUI()
    
    local dlg = Core.createFrameByTag("BACKDROP", "SavePurchaseDlg", root, "", 0)
    Core.setSize(dlg, 0.320, 0.200)
    Core.setPoint(dlg, Core.POINT_CENTER, root, Core.POINT_CENTER, 0, 0)
    -- 使用更好的提示框背景
    Core.setTexture(dlg, "UI\\Widgets\\ToolTips\\Human\\human-tooltip-background.blp", 0)
    Core.setPriority(dlg, 30)
    
    -- X按钮 (使用系统标准模板)
    local closeBtn = Core.createFrameByTag("GLUETEXTBUTTON", "SavePurchaseCloseBtn", dlg, "ScriptDialogButton", 0)
    Core.setSize(closeBtn, 0.030, 0.030)
    Core.setPoint(closeBtn, Core.POINT_TOPRIGHT, dlg, Core.POINT_TOPRIGHT, -0.010, -0.010)
    Core.setText(closeBtn, "X")
    Core.bindScript(closeBtn, Core.EVENT_CLICK, function()
        japi.DzFrameShow(dlg, false)
    end, false)

    -- 商品图标
    local icon = Core.createFrameByTag("BACKDROP", "SavePurchaseIcon", dlg, "", 0)
    Core.setSize(icon, 0.040, 0.040)
    Core.setPoint(icon, Core.POINT_TOPLEFT, dlg, Core.POINT_TOPLEFT, 0.020, -0.020)
    japi.DzFrameSetTexture(icon, ICON_DEFAULT, 0)
    
    -- 商品名称
    local nameTxt = Core.createFrameByTag("TEXT", "SavePurchaseNameTxt", dlg, "", 0)
    Core.setPoint(nameTxt, Core.POINT_TOPLEFT, icon, Core.POINT_TOPRIGHT, 0.015, -0.005)
    Core.setFont(nameTxt, "war3mapImported\\fonts.ttf", 0.010, 0)
    
    -- 分割线
    local line = Core.createFrameByTag("BACKDROP", "SavePurchaseLine", dlg, "", 0)
    Core.setSize(line, 0.280, 0.002)
    Core.setPoint(line, Core.POINT_TOPLEFT, icon, Core.POINT_BOTTOMLEFT, 0, -0.010)
    Core.setTexture(line, "UI\\Widgets\\ToolTips\\Human\\human-tooltip-divider.blp", 0)
    
    -- 商品详情 (使用背包一样的字体)
    local descTxt = Core.createFrameByTag("TEXT", "SavePurchaseDescTxt", dlg, "", 0)
    Core.setSize(descTxt, 0.280, 0.060)
    Core.setPoint(descTxt, Core.POINT_TOPLEFT, line, Core.POINT_BOTTOMLEFT, 0, -0.010)
    japi.DzFrameSetFont(descTxt, "war3mapImported\\fonts.ttf", 0.011, 0)
    
    -- 平台购买按钮
    local btnPlat = Core.createFrameByTag("GLUETEXTBUTTON", "SavePurchasePlatBtn", dlg, "ScriptDialogButton", 0)
    Core.setSize(btnPlat, 0.130, 0.035)
    Core.setPoint(btnPlat, Core.POINT_BOTTOMRIGHT, dlg, Core.POINT_BOTTOM, -0.005, 0.015)
    Core.setText(btnPlat, "平台购买")
    
    -- 灵石购买按钮
    local btnStone = Core.createFrameByTag("GLUETEXTBUTTON", "SavePurchaseStoneBtn", dlg, "ScriptDialogButton", 0)
    Core.setSize(btnStone, 0.130, 0.035)
    Core.setPoint(btnStone, Core.POINT_BOTTOMLEFT, dlg, Core.POINT_BOTTOM, 0.005, 0.015)
    Core.setText(btnStone, "灵石购买")
    
    M._purchase_dialog = dlg
    M._purchase_icon = icon
    M._purchase_name = nameTxt
    M._purchase_desc = descTxt
    M._purchase_btn_plat = btnPlat
    M._purchase_btn_stone = btnStone
    
    Core.bindScript(btnPlat, Core.EVENT_CLICK, function()
        print("[SavePanel] 平台购买点击触发")
        local cfg = M._purchase_cfg
        local p = jass.GetLocalPlayer()
        if not cfg then return end
        if japi.RequestExtraBooleanData then
            japi.RequestExtraBooleanData(66, p, tostring(cfg.key), nil, false, 0, 0, 0)
            jass.DisplayTimedTextToPlayer(p, 0, 0, 5, "|cff00ff00[商城] 正在拉起平台购买...|r")
        else
            jass.DisplayTimedTextToPlayer(p, 0, 0, 5, "|cffff0000[商城] 平台购买服务暂不可用。|r")
        end
        -- 不关闭弹窗，等待平台回调或玩家手动关闭
    end, false)
    
    Core.bindScript(btnStone, Core.EVENT_CLICK, function()
        print("[SavePanel] 灵石购买点击触发")
        local cfg = M._purchase_cfg
        local stone_price = tonumber(M._purchase_stone_price) or 0
        local p = jass.GetLocalPlayer()
        if not cfg or stone_price <= 0 then return end
        
        -- 判断灵石是否足够
        local current_stone = 0
        if SaveRuntime.GetStone then
            current_stone = SaveRuntime.GetStone(p) or 0
        end
        
        if current_stone < stone_price then
            jass.DisplayTimedTextToPlayer(p, 0, 0, 5, string.format("|cffff0000[商城] 您的灵石不足！需要 %d 灵石，当前拥有 %d 灵石。|r", stone_price, current_stone))
            -- 灵石不足不关闭弹窗
            return
        end
        
        -- 发送同步事件
        Event.emitSync("ARCH", string.format("BUY_STONE,%s,%d", tostring(cfg.key), stone_price))
        jass.DisplayTimedTextToPlayer(p, 0, 0, 5, "|cff00ff00[商城] 购买请求已发送...|r")
        japi.DzFrameShow(dlg, false) -- 满足条件发送请求后关闭弹窗
    end, false)
    
    japi.DzFrameShow(dlg, false)
end

function M._show_purchase_dialog(cfg, stone_price)
    M._purchase_cfg = cfg
    M._purchase_stone_price = stone_price
    
    local rmb_price = tonumber(cfg.price) or 0
    local titleText = tostring(cfg.name or cfg.key)
    local labelText = tier_color_text(cfg.tier, titleText)
    local descText = string.format("%s\n\n【平台售价】|cffffcc00%d U币|r\n【灵石售价】|cff00ffff%d 灵石|r", tostring(cfg.detail or "无描述信息"), rmb_price, stone_price)
    
    japi.DzFrameSetTexture(M._purchase_icon, cfg.icon or ICON_DEFAULT, 0)
    Core.setText(M._purchase_name, labelText)
    japi.DzFrameSetFont(M._purchase_name, "war3mapImported\\fonts.ttf", 0.010, 0)
    Core.setText(M._purchase_desc, descText)
    Core.setText(M._purchase_btn_plat, string.format("平台购买 (%d U币)", rmb_price))
    Core.setText(M._purchase_btn_stone, string.format("灵石购买 (%d)", stone_price))
    
    japi.DzFrameShow(M._purchase_dialog, true)
end

-- ============================================================================
-- 占位渲染
-- ============================================================================
function render_placeholder(kind)
    clear_right()
    layout_cells()
    local is_achv = tostring(kind or ""):find("成就", 1, true) ~= nil
    local icon_path = is_achv and ICON_ACHV_LOCKED or ICON_COMP_LOCKED
    local title = "？？？"
    local desc = is_achv and "成就未解锁" or "该内容尚未解锁"
    
    for i = 1, ITEMS_PER_PAGE do
        local rec = ensure_cell(i)
        Core.setText(rec.label, title)
        Core.setText(rec.priceLabel, "")
        Core.setText(rec.stoneLabel, "")
        japi.DzFrameSetTexture(rec.icon, icon_path, 0)
        if rec.lockText then
            Core.setText(rec.lockText, "未解锁")
            japi.DzFrameShow(rec.lockText, true)
        end
        japi.DzFrameShow(rec.root, true)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_ENTER, function() 
            Event.emit("UI_MOUSE_OVER", true) 
            Backpack.ShowTooltipPanel(title, desc, nil)
        end, true)
        
        Core.bindScript(rec.btn, Core.EVENT_MOUSE_LEAVE, function() 
            Event.emit("UI_MOUSE_OVER", false) 
            Backpack.HideTooltipPanel()
        end, true)
        Core.bindScript(rec.btn, Core.EVENT_CLICK, function() end, true)
    end
    
    if __pageText then japi.DzFrameSetText(__pageText, tostring(__page)) end
end

-- ============================================================================
-- 页签控制
-- ============================================================================
local function activate_tab(id)
    if not id or id == "" then return end
    local changed = (__active_id ~= id)
    __active_id = id
    if changed then
        __page = 1
    end
    
    if changed then
        for _, rec in ipairs(__tabs) do
            local on = (rec.id == id)
            if rec.hl then japi.DzFrameShow(rec.hl, on) end
        end
    end
    
    local rec = __tab_map[id]
    if rec and rec.render then
        local ok, err = pcall(rec.render)
        if not ok then
            print("[SavePanel] Render Error:", err)
            render_placeholder("Error")
        end
    else
        render_placeholder(id)
    end
end

function M.registerTab(id, name, renderer)
    if not id or id == "" then return false end
    if __tab_map[id] then
        __tab_map[id].name = name or __tab_map[id].name
        __tab_map[id].render = renderer or __tab_map[id].render
        return true
    end
    __tabs[#__tabs + 1] = { id = id, name = name, render = renderer }
    __tab_map[id] = __tabs[#__tabs]
    return true
end

-- 左侧按钮
local function build_left_buttons()
    local startY = -0.0090
    local gapY = 0.022
    for i, rec in ipairs(__tabs) do
        local btnBG = Core.createFrameByTag("BACKDROP", "SaveTabBG"..i, __left, "", 0)
        Core.setSize(btnBG, LEFT_W - 0.010, 0.018)
        Core.setPoint(btnBG, Core.POINT_TOPLEFT, __left, Core.POINT_TOPLEFT, 0.010, startY - (i - 1) * gapY)
        japi.DzFrameSetTexture(btnBG, "Textures\\Black32.blp", 0)
        japi.DzFrameSetAlpha(btnBG, 125)
        
        local hl = Core.createFrameByTag("BACKDROP", "SaveTabHL"..i, btnBG, "", 0)
        Core.setAllPoints(hl, btnBG)
        japi.DzFrameSetTexture(hl, "UI\\Glues\\SinglePlayer\\HumanCampaign3D\\human-edging.blp", 0)
        japi.DzFrameShow(hl, false)
        
        local txt = Core.createFrameByTag("TEXT", "SaveTabTXT"..i, btnBG, "", 0)
        Core.setAllPoints(txt, btnBG)
        Core.setFont(txt, "zt\\fzkt.ttf", 0.016, 0)
        Core.setText(txt, rec.name or rec.id)
        
        local btn = Core.createFrameByTag("GLUETEXTBUTTON", "SaveTabBTN"..i, btnBG, "", 0)
        japi.DzFrameSetAllPoints(btn, btnBG)
        
        rec.btn = btn
        rec.hl = hl
        
        Core.bindScript(btn, Core.EVENT_MOUSE_ENTER, function() Event.emit("UI_MOUSE_OVER", true) end, true)
        Core.bindScript(btn, Core.EVENT_MOUSE_LEAVE, function() Event.emit("UI_MOUSE_OVER", false) end, true)
        Core.bindScript(btn, Core.EVENT_CLICK, function() activate_tab(rec.id) end, true)
    end
end

-- 分页器
local function build_pager()
    local base = Core.createFrameByTag("FRAME", "SavePager", __right, "", 0)
    Core.setSize(base, 0.20, 0.040)
    -- [修改] 调整到右侧容器底部居中偏上一点
    Core.setPoint(base, Core.POINT_BOTTOM, __right, Core.POINT_BOTTOM, -0.050, 0.000)
    
    __pageText = Core.createFrameByTag("TEXT", "SavePageText", base, "", 0)
    Core.setPoint(__pageText, Core.POINT_CENTER, base, Core.POINT_CENTER, 0, 0)
    Core.setFont(__pageText, "zt\\fzkt.ttf", 0.014, 0)
    Core.setText(__pageText, "1")
    
    -- [修复] 使用普通GLUETEXTBUTTON并强制设置文本，若符号不支持则换为汉字或图片
    -- 左侧按钮
    __btnPrev = Core.createFrameByTag("GLUETEXTBUTTON", "SavePagePrev", base, "ScoreScreenTabButtonTemplate", 0)
    Core.setPoint(__btnPrev, Core.POINT_RIGHT, __pageText, Core.POINT_LEFT, -0.010, 0)
    Core.setSize(__btnPrev, 0.050, 0.022)
    Core.setText(__btnPrev, "上一页")
    
    -- 右侧按钮
    __btnNext = Core.createFrameByTag("GLUETEXTBUTTON", "SavePageNext", base, "ScoreScreenTabButtonTemplate", 0)
    Core.setPoint(__btnNext, Core.POINT_LEFT, __pageText, Core.POINT_RIGHT, 0.010, 0)
    Core.setSize(__btnNext, 0.050, 0.022)
    Core.setText(__btnNext, "下一页")
    
    Core.bindScript(__btnPrev, Core.EVENT_CLICK, function()
        __page = math.max(1, __page - 1)
        if __active_id then activate_tab(__active_id) end
    end, true)
    Core.bindScript(__btnNext, Core.EVENT_CLICK, function()
        __page = __page + 1
        if __active_id then activate_tab(__active_id) end
    end, true)
end

-- ============================================================================
-- 初始化
-- ============================================================================
function M.init()
    if __created then return end
    if not Core.isJapiAvailable() then return end
    __created = true
    
    local root = Core.getGameUI()
    
    -- 主背景
    __root = Core.createFrameByTag("BACKDROP", "SavePanel_BG", root, "", 0)
    Core.setSize(__root, WIDTH, HEIGHT)
    Core.setPoint(__root, Core.POINT_CENTER, root, Core.POINT_CENTER, 0.00, 0.0650)
    Core.setTexture(__root, TEX_BG, 0)
    Core.show(__root, false)
    
    -- 左栏
    __left = Core.createFrameByTag("FRAME", "SavePanel_Left", __root, "", 0)
    Core.setSize(__left, LEFT_W, HEIGHT - 0.040)
    Core.setPoint(__left, Core.POINT_TOPLEFT, __root, Core.POINT_TOPLEFT, 0.0430, -0.0700)
    
    -- 右栏
    __right = Core.createFrameByTag("FRAME", "SavePanel_Right", __root, "", 0)
    Core.setSize(__right, RIGHT_W, HEIGHT - 0.060)
    Core.setPoint(__right, Core.POINT_TOPLEFT, __root, Core.POINT_TOPLEFT, LEFT_W + 0.063, -0.033)

    -- 右上角关闭按钮
    local closeBtn = Core.createFrameByTag("GLUETEXTBUTTON", "SavePanel_CloseBtn", __root, "ScriptDialogButton", 0)
    Core.setSize(closeBtn, 0.024, 0.024)
    Core.setPoint(closeBtn, Core.POINT_TOPRIGHT, __root, Core.POINT_TOPRIGHT, -0.020, -0.020)
    Core.setText(closeBtn, "X")
    Core.bindScript(closeBtn, Core.EVENT_CLICK, function() M.show(false) end, true)
    
    for _, t in ipairs(DEFAULT_TABS) do
        if t.id == "compendium" then
            M.registerTab(t.id, t.name, render_compendium)
        elseif t.id == "mall" then
            M.registerTab(t.id, t.name, render_mall_all)
        elseif t.id == "stash" then
            M.registerTab(t.id, t.name, render_stash_owned)
        else
            M.registerTab(t.id, t.name, function() render_placeholder(t.name or t.id) end)
        end
    end
    
    build_left_buttons()
    build_pager()
    
    -- 预览层
    __previewRoot = Core.createFrameByTag("FRAME", "SavePreviewRoot", root, "", 0)
    Core.setAllPoints(__previewRoot, root)
    Core.show(__previewRoot, false)
    __previewImg = Core.createFrameByTag("BACKDROP", "SavePreviewImg", __previewRoot, "", 0)
    Core.setSize(__previewImg, 0.30, 0.30)
    Core.setPoint(__previewImg, Core.POINT_CENTER, __previewRoot, Core.POINT_CENTER, 0, 0)
    japi.DzFrameSetTexture(__previewImg, ICON_DEFAULT, 0)
    __previewBtn = Core.createFrameByTag("GLUETEXTBUTTON", "SavePreviewBtn", __previewRoot, "", 0)
    japi.DzFrameSetAllPoints(__previewBtn, __previewRoot)
    Core.bindScript(__previewBtn, Core.EVENT_CLICK, function() close_preview() end, false)
    
    -- 默认激活第一个
    if __tabs[1] then 
        activate_tab(__tabs[1].id) 
    end
end

function M.show(enable)
    if not __root then pcall(M.init) end
    if not __root then return end
    Core.show(__root, enable ~= false)
    -- [新增] 每次显示时刷新当前页签，确保内容最新且修复可能的初始化显示问题
    if enable ~= false and __active_id then
        local id = __active_id
        __active_id = nil -- 强制触发刷新
        activate_tab(id)
    end
end

function M.switchTo(id)
    if not __root then return end
    activate_tab(id)
    M.show(true)
end

function M.destroy()
    if M._purchase_dialog then
        japi.DzDestroyFrame(M._purchase_dialog)
        M._purchase_dialog = nil
        M._purchase_icon = nil
        M._purchase_name = nil
        M._purchase_desc = nil
        M._purchase_btn_plat = nil
        M._purchase_btn_stone = nil
        M._purchase_cfg = nil
        M._purchase_stone_price = nil
    end
    if not __root then return end
    japi.DzDestroyFrame(__root)
    __root, __left, __right = nil, nil, nil
    -- __title = nil
    __tabs, __tab_map = {}, {}
    __cells = {}
    __created = false
end

function M.OnReload()
    M.destroy()
    M.init()
end

return M
