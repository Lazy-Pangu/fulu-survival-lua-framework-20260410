local CJ = require "jass.common" -- 引入JASS通用接口
local BJ = require "blizzard" -- 引入简化的BJ封装
local japi = require "jass.japi" -- 引入JAPI扩展库（用于设置单位模型/名称等）

local M = {} -- 模块导出表
-- ============================================================================
-- 工具函数 (Utilities)
-- ============================================================================
local function fourcc(s)
    if type(s) == "number" then return s end
    if type(s) ~= "string" or #s < 4 then return 0 end -- 防御性：非字符串或长度不足返回0
    if CJ.FourCC and type(CJ.FourCC) == "function" then return CJ.FourCC(s) end
    local b1, b2, b3, b4 = string.byte(s, 1, 4)
    if not b1 or not b2 or not b3 or not b4 then return 0 end
    return (b1 << 24) + (b2 << 16) + (b3 << 8) + b4
end

local function clamp(v, a, b) -- 定义clamp函数：将数值v限制在[a, b]范围内，避免越界
    if v < a then return a end -- 如果v小于下界a，则返回a，确保不低于最小值
    if v > b then return b end -- 如果v大于上界b，则返回b，确保不超过最大值
    return v -- 否则返回原值v，表示已在合法范围内
end

-- ============================================================================
-- 配置区 (Configuration)
-- ============================================================================
local ASYNC_OPS_PER_TICK = 300 -- 每帧处理的操作数（防止掉帧）
local WATER_TILE = fourcc('D000') -- 真实水面地形ID（D000）
-- 区域密度控制：减小区域尺寸，避免空旷。
-- 原：clamp(math.floor(W / 2800), 2, 6) -> 区域大
-- 新：clamp(math.floor(W / 1600), 4, 12) -> 区域更小更密（根据反馈调整至1600）
local REGION_SIZE_HINT = 1600 
local ROAD_TILE = fourcc('Agrs') -- 白杨谷草地纹理 (Ashenvale Grass/Lordaeron Summer Grass)
local MIN_CELL_AREA = 400000 -- 最小刷怪格子面积阈值（过小格子不参与刷怪）
local SPAWN_MARGIN  = 160     -- 刷怪点采样边缘留白（避免贴边/贴门）

local DEFAULT_CAMERA_BOUNDS = { -- 默认相机边界（回退用）
    -14195.00, -14195.00,
    -14195.00,   1400.00,
     14209.00,   1400.00,
     14209.00, -14209.00,
}

-- ============================================================
-- 噪声与生物群落分配 (Noise & Biome Assignment)
-- ============================================================

local function _hash2(x, y, salt) -- 定义二维哈希函数：根据整数坐标与盐值生成0~1的伪随机数（可重复、可同步）
    local s = salt or 0 -- 若未提供盐值则使用0，保证函数可用
    local n = (x * 374761393 + y * 668265263 + s * 1440666761) % 2147483647 -- 计算混合哈希，使用大素数减少模式性
    return n / 2147483647 -- 将结果归一化至0~1，便于作为噪声值使用
end

local function _lerp(a, b, t) -- 定义线性插值函数：根据比例t在a与b之间插值
    return a + (b - a) * t -- 返回插值结果，t在0~1内时为a到b的线性过渡
end

local function _value_noise(x, y, scale, salt) -- 定义值噪声函数：在整数网格上进行双线性插值，生成平滑随机场
    local gx = math.floor(x / scale) -- 计算x方向所在的噪声网格整数坐标gx
    local gy = math.floor(y / scale) -- 计算y方向所在的噪声网格整数坐标gy
    local fx = (x / scale) - gx -- 计算x方向的小数部分fx，用于插值权重
    local fy = (y / scale) - gy -- 计算y方向的小数部分fy，用于插值权重
    local v00 = _hash2(gx,     gy,     salt) -- 取左下角网格点的哈希值v00
    local v10 = _hash2(gx + 1, gy,     salt) -- 取右下角网格点的哈希值v10
    local v01 = _hash2(gx,     gy + 1, salt) -- 取左上角网格点的哈希值v01
    local v11 = _hash2(gx + 1, gy + 1, salt) -- 取右上角网格点的哈希值v11
    local ix1 = _lerp(v00, v10, fx) -- 对下边两点按fx进行插值，得到ix1
    local ix2 = _lerp(v01, v11, fx) -- 对上边两点按fx进行插值，得到ix2
    return _lerp(ix1, ix2, fy) -- 对ix1与ix2按fy进行插值，得到最终噪声值
end

local function _biome_at(rx, ry, W, H) -- 定义生物群落判定函数：基于温度与湿度噪声决定区域的主题
    local t = _value_noise(rx, ry, 1024, 11) -- 生成温度噪声t，尺度为1024，盐值11使得分布稳定
    local m = _value_noise(rx, ry, 768, 29) -- 生成湿度噪声m，尺度为768，盐值29使得分布与温度不同步
    local dx = math.min(rx, W - rx) / W -- 计算到左右边界的归一化距离dx，用于模拟边缘湿度增大
    local dy = math.min(ry, H - ry) / H -- 计算到上下边界的归一化距离dy，用于模拟边缘湿度增大
    local edge = math.min(dx, dy) -- 取最小的边缘距离作为潮湿度提升因子，靠近边界更湿
    m = clamp(m + (0.20 - edge), 0, 1) -- 调整湿度m，边缘更湿润，同时限制在0~1范围内
    if t < 0.25 and m > 0.65 then return "frostwood" end -- 低温高湿：判定为冻木林主题
    if t < 0.35 and m > 0.60 then return "winter" end -- 低温高湿：判定为冬季冰雪主题
    if t > 0.75 and m < 0.30 then return "desert" end -- 高温低湿：判定为沙漠主题
    if t > 0.70 and m < 0.35 then return "barren" end -- 高温低湿：判定为贫瘠荒地主题
    if t > 0.60 and m > 0.60 then return "volcanic" end -- 高温高湿：判定为火山岩浆主题（高风险区）
    if m > 0.75 and t < 0.55 then return "swamp" end -- 高湿中低温：判定为沼泽主题
    if m > 0.70 then return "summer" end -- 极高湿：判定为夏季雨林主题（繁茂植物）
    if t < 0.40 then return "dark" end -- 低温中湿：判定为暗黑阴森主题
    if m > 0.50 and t > 0.45 and t < 0.65 then return "meadow" end -- 中温中湿：判定为草甸主题
    return "ruins" -- 其余情况：默认判定为遗迹主题，兼容广泛装饰
end

local function pick_theme_by_noise(cx, cy, minx, miny, W, H) -- 定义主题选择函数：根据区域中心坐标的噪声判定主题
    local rx = cx - minx -- 将中心x坐标转换为相对坐标rx（相对可玩区域左下）
    local ry = cy - miny -- 将中心y坐标转换为相对坐标ry（相对可玩区域左下）
    local key = _biome_at(rx, ry, W, H) -- 调用生物群落判定函数，得到主题键值key
    return THEMES[key] or THEMES.summer -- 返回对应的主题表，若缺失则回退至summer主题
end


-- 安全获取可玩区域
local function get_playable_rect()
    local r = nil
    if CJ.GetPlayableMapRect then
        local ok, val = pcall(CJ.GetPlayableMapRect)
        if ok and val and val ~= 0 then
            r = val
            return r, CJ.GetRectMinX(r), CJ.GetRectMinY(r), CJ.GetRectMaxX(r), CJ.GetRectMaxY(r)
        end
    end
    local b = _G.DEFAULT_CAMERA_BOUNDS or DEFAULT_CAMERA_BOUNDS
    local minx = math.min(b[1], b[3], b[5], b[7])
    local maxx = math.max(b[1], b[3], b[5], b[7])
    local miny = math.min(b[2], b[4], b[6], b[8])
    local maxy = math.max(b[2], b[4], b[6], b[8])
    r = CJ.Rect(minx, miny, maxx, maxy)
    return r, minx, miny, maxx, maxy
end

-- 同步随机包装
local function rand_int(a, b)
    if CJ.GetRandomInt then return CJ.GetRandomInt(a, b) end
    return a -- 回退
end

local function rand_float(a, b)
    return rand_int(math.floor(a * 100), math.floor(b * 100)) / 100.0
end

local function rand_angle()
    return rand_int(0, 360)
end

-- ============================================================================
-- 数据定义 (Data Definitions)
-- ============================================================================
-- 根据用户提供的列表整理的丰富装饰物
local DECO_SETS = {
    small_plants = { -- 矮树丛、花草、蘑菇
        fourcc('APbs'), fourcc('YPbs'), fourcc('CPbs'), fourcc('OPop'), fourcc('NPth'), fourcc('APtv'), 
        fourcc('ZFsh'), fourcc('LFrs'), fourcc('GFsh'), fourcc('CFms'), fourcc('AFms'), fourcc('ZFms'),
        fourcc('YFpp'), fourcc('ZFvp'), fourcc('LFlp'), fourcc('ZFlp'), fourcc('CPlp'), fourcc('ZFfw'),
        fourcc('YPfa'), fourcc('YPfs'), fourcc('ZCv1'), fourcc('ZCv2')
    },
    rocks = { -- 岩石、石笋、弹坑
        fourcc('BRcr'), fourcc('IRrs'), fourcc('BRgs'), fourcc('CRfs'), fourcc('BRfs'), fourcc('NRfs'),
        fourcc('ORfk'), fourcc('GRst'), fourcc('DRst'), fourcc('ORrr'), fourcc('ZRsp'), fourcc('BRsp'),
        fourcc('BRrk'), fourcc('LRrk'), fourcc('IRrk'), fourcc('NRrk'), fourcc('CRrk'), fourcc('GRrk'),
        fourcc('ORrk'), fourcc('DRrk'), fourcc('ARrk'), fourcc('ZRrk'), fourcc('CRrs'), fourcc('BRrs'),
        fourcc('ORrs'), fourcc('ZRrs'), fourcc('BRrp'), fourcc('ZRbd'), fourcc('ZRbs')
    },
    special = { -- 冰河、水晶、岩浆、废墟
        fourcc('IRgc'), fourcc('IRic'), fourcc('NRic'), fourcc('ZPtw'), fourcc('GRfc'), fourcc('DRfc'),
        fourcc('NRwr'), fourcc('ZOsh'), fourcc('IRcy'), fourcc('ORmk')
    },
    water_plants = { -- 香蒲、睡莲
        fourcc('LFrs'), fourcc('LFlp'), fourcc('ZFlp'), fourcc('CPlp'), fourcc('ZRru'), fourcc('CPct'), fourcc('APct')
    },
    farm = { -- 农作物
        fourcc('LPwb'), fourcc('LPcw'), fourcc('LFwh'), fourcc('LPcr')
    },
    dry = { -- 枯木、圆木、仙人掌
        fourcc('AOhs'), fourcc('COhs'), fourcc('BPtw'), fourcc('BPca'), fourcc('COla'), fourcc('AOla'),
        fourcc('COlg'), fourcc('AOlg')
    }
}

-- 重新混合主题，利用新素材
THEMES = {
    summer = {
        ground = fourcc('Adrg'),
        trees = { fourcc('LTlt'), fourcc('ZFsh') },
        deco  = { table.unpack(DECO_SETS.small_plants) }, -- 繁茂的花草
        water_deco = { table.unpack(DECO_SETS.water_plants) },
    },
    autumn = {
        ground = fourcc('Ydtr'),
        trees = { fourcc('FTtw') },
        deco  = { table.unpack(DECO_SETS.farm) }, -- 农田风光
        water_deco = { table.unpack(DECO_SETS.water_plants) },
    },
    winter = {
        ground = fourcc('Agrs'),
        trees = { fourcc('WTtw'), fourcc('WTst') },
        deco  = { fourcc('IRic'), fourcc('NRic'), fourcc('IRrs'), fourcc('IRcy'), fourcc('IRgc') }, -- 冰雪岩石
        water_deco = { fourcc('n00H'), fourcc('n00I') },
    },
    dark = {
        ground = fourcc('Xblm'),
        trees = { fourcc('NTtw'), fourcc('NTtc'), fourcc('ZPtw') },
        deco  = { fourcc('NRwr'), fourcc('GFsh'), fourcc('NRfs') }, -- 蛛网、发光蘑菇、裂缝
        water_deco = { table.unpack(DECO_SETS.water_plants) },
    },
    barren = { -- 贫瘠/荒地
        ground = fourcc('Adrd'),
        trees = { fourcc('BTtw'), fourcc('BTtc'), fourcc('BPtw'), fourcc('BPca') },
        deco  = { table.unpack(DECO_SETS.dry) }, -- 枯木、仙人掌
        water_deco = { table.unpack(DECO_SETS.water_plants) },
    },
    volcanic = { -- 火山/岩浆
        ground = fourcc('Yblm'),
        trees = { fourcc('ZTtw') },
        deco  = { fourcc('GRfc'), fourcc('DRfc'), fourcc('ORmk'), fourcc('GRst'), fourcc('DRst') }, -- 弹坑、岩浆、石笋
        water_deco = { 'n00N' },
    },
    ruins = {
        ground = fourcc('Xhdg'),
        trees = { fourcc('ZTtw'), fourcc('ZTtc') },
        deco  = { table.unpack(DECO_SETS.rocks) }, -- 大量岩石遗迹
        water_deco = { table.unpack(DECO_SETS.water_plants) },
    },
    swamp = { -- 新增：沼泽（高湿低温）
        ground = fourcc('Adrg'), -- 使用湿润草地底色，贴合沼泽
        trees = { fourcc('LTlt') }, -- 使用轻型树与水草组合
        deco  = { table.unpack(DECO_SETS.water_plants) }, -- 以水生植物为主的装饰
        water_deco = { table.unpack(DECO_SETS.water_plants) }, -- 延续水生装饰
    },
    meadow = { -- 新增：草甸（中温中湿）
        ground = fourcc('Agrs'), -- 使用草地为底
        trees = { fourcc('LTlt') }, -- 少量轻型树点缀
        deco  = { table.unpack(DECO_SETS.small_plants) }, -- 以低矮植被为主，保持开阔
        water_deco = { table.unpack(DECO_SETS.water_plants) }, -- 草甸靠近水域的过渡
    },
    frostwood = { -- 新增：冻木林（低温高湿）
        ground = fourcc('Agrs'), -- 冰雪下的草地表现
        trees = { fourcc('WTtw'), fourcc('WTst') }, -- 冬季树种
        deco  = { fourcc('IRic'), fourcc('NRic'), fourcc('IRrs') }, -- 冰块与寒冷岩石
        water_deco = { table.unpack(DECO_SETS.water_plants) }, -- 冰面边缘的稀疏水生装饰
    },
    desert = { -- 新增：沙漠（高温低湿）
        ground = fourcc('Adrd'), -- 贫瘠底色
        trees = { fourcc('BTtc') }, -- 稀疏灌木
        deco  = { table.unpack(DECO_SETS.dry) }, -- 干枯与仙人掌类
        water_deco = { table.unpack(DECO_SETS.water_plants) }, -- 绿洲过渡用
    },
}
local THEME_KEYS = { "summer", "autumn", "winter", "dark", "barren", "volcanic", "ruins", "swamp", "meadow", "frostwood", "desert" }

-- POI 定义 (Interest Points)
local POIS = {
    { -- 巨石阵
        name = "StoneHenge",
        radius = 350,
        place = function(x, y, theme)
            for i=0, 360, 45 do
                local dx = x + 200 * math.cos(math.rad(i))
                local dy = y + 200 * math.sin(math.rad(i))
                CJ.CreateDestructable(DECO_SETS.rocks[rand_int(1, #DECO_SETS.rocks)], dx, dy, rand_angle(), rand_float(1.2, 1.5), 0)
            end
            CJ.CreateDestructable(fourcc('ZRbd'), x, y, rand_angle(), 1.5, 0) -- 中心大石头
        end
    },
    { -- 魔法花园
        name = "MagicGarden",
        radius = 300,
        place = function(x, y, theme)
            for i=1, 10 do
                local ox = rand_int(-250, 250)
                local oy = rand_int(-250, 250)
                CJ.CreateDestructable(fourcc('GFsh'), x+ox, y+oy, rand_angle(), rand_float(1.0, 1.5), 0) -- 蓝色蘑菇
            end
            for i=1, 5 do
                local ox = rand_int(-250, 250)
                local oy = rand_int(-250, 250)
                CJ.CreateDestructable(fourcc('IRcy'), x+ox, y+oy, rand_angle(), rand_float(0.8, 1.2), 0) -- 水晶
            end
        end
    },
    { -- 废弃营地
        name = "AbandonedCamp",
        radius = 300,
        place = function(x, y, theme)
             CJ.CreateDestructable(fourcc('COla'), x+50, y+50, rand_angle(), 1.0, 0)
             CJ.CreateDestructable(fourcc('AOla'), x-50, y-50, rand_angle(), 1.0, 0)
             CJ.CreateDestructable(fourcc('LPcr'), x+100, y-100, rand_angle(), 1.0, 0) -- 玉米
        end
    }
}

-- ============================================================================
-- 核心逻辑 (Core Logic)
-- ============================================================================

-- 设置地形
local function set_ground_tile(x, y, tile)
    if not tile or tile == 0 then return end
    CJ.SetTerrainType(x, y, tile, -1, 1, 0)
end

-- 放置可破坏物
local function place_destructable(id, x, y, inv)
    if not id or id == 0 then return end
    -- 防御性调用：确保坐标和ID有效
    if not x or not y then return end
    -- 尝试创建
    local ok, d = pcall(CJ.CreateDestructable, id, x, y, rand_angle(), rand_float(0.8, 1.2), 0)
    if ok and d then
        if inv then CJ.SetDestructableInvulnerable(d, true) end
        return d
    end
    return nil
end

-- 放置环境单位/对象
local function place_env_object(raw, x, y, inv)
    if raw == nil then return end
    if type(raw) == 'string' then
        local pid = CJ.PLAYER_NEUTRAL_PASSIVE or 15
        local u = CJ.CreateUnit(CJ.Player(pid), fourcc(raw), x, y, rand_angle())
        if inv then CJ.UnitAddAbility(u, fourcc('Aloc')) end
        if inv and CJ.SetUnitInvulnerable then CJ.SetUnitInvulnerable(u, true) end
        return u
    end
    return place_destructable(raw, x, y, inv)
end

-- 路径掩码：用于标记道路覆盖的栅格，后续装饰物避让道路区域
local ROAD_MASK = {} -- 记录道路所在的量化网格键，便于快速查询
local ROAD_MASK_STEP = 64 -- 道路掩码量化步长：按64码分箱，降低查询开销

local function _q(v) -- 对坐标v进行量化分箱，返回整数网格索引
    return math.floor(v / ROAD_MASK_STEP) -- 使用向下取整，将连续坐标映射为栅格索引
end

local function mark_road(x, y) -- 将点(x,y)标记为道路所在，写入掩码表
    local key = _q(x) .. "," .. _q(y) -- 生成唯一键：量化后的x与y以逗号连接，避免冲突
    ROAD_MASK[key] = true -- 将该键对应位置标记为true，表示此处有道路覆盖
end

local function near_road(x, y, radius) -- 判断点(x,y)在给定半径radius内是否靠近道路
    local r = math.floor((radius or 96) / ROAD_MASK_STEP) -- 将查询半径转换为掩码格数r，默认半径96码
    local qx, qy = _q(x), _q(y) -- 量化查询点坐标为掩码网格索引(qx,qy)，减少检索范围
    for dx = -r, r do -- 遍历以(qx,qy)为中心的方形邻域的横向偏移dx
        for dy = -r, r do -- 遍历纵向偏移dy，组成邻域内所有网格键
            if ROAD_MASK[(qx + dx) .. "," .. (qy + dy)] then return true end -- 若邻域内任一点标记为道路，则返回true
        end -- 结束纵向遍历
    end -- 结束横向遍历
    return false -- 若遍历完未命中道路标记，则返回false表示不靠近道路
end

-- 最终道路清障：强制将道路附近的行走性打开，并清除阻挡的可破坏物（防止“路被堵死”）
local function force_clear_roads()
    for key, _ in pairs(ROAD_MASK) do -- 遍历所有记录在掩码中的道路格子键
        local qx, qy = key:match("^(%-?%d+),(%-?%d+)$") -- 解析量化后的网格坐标
        if qx and qy then -- 若解析成功
            local cx = (tonumber(qx) + 0.5) * ROAD_MASK_STEP -- 反量化为道路格子中心x（取半格中心）
            local cy = (tonumber(qy) + 0.5) * ROAD_MASK_STEP -- 反量化为道路格子中心y（取半格中心）
            for gx = -128, 128, 32 do -- 在道路中心周围以固定步长打开行走性
                for gy = -128, 128, 32 do
                    CJ.SetTerrainPathable(cx + gx, cy + gy, CJ.PATHING_TYPE_WALKABILITY, true) -- 强制设为可走
                end
            end
            local loc = CJ.Location(cx, cy) -- 创建一个位置句柄用于枚举可破坏物
            local rect = CJ.Rect(cx - 180, cy - 180, cx + 180, cy + 180) -- 创建一个矩形区域替代圆形
            if CJ.EnumDestructablesInRect then
                CJ.EnumDestructablesInRect(rect, nil, function() -- 在矩形内枚举
                    local d = CJ.GetEnumDestructable() -- 读取被枚举到的可破坏物
                    if d then CJ.RemoveDestructable(d) end -- 清除之（避免树/岩石阻路）
                end)
            end
            CJ.RemoveRect(rect) -- 释放矩形句柄
            CJ.RemoveLocation(loc) -- 释放位置句柄，避免泄漏
        end
    end
end

-- 导出：判断点是否靠近道路（供刷怪模块调用，保持同步逻辑）
function M.IsNearRoad(x, y, radius) -- 定义导出函数：判断点(x,y)在给定半径内是否靠近道路（半径可选）
    return near_road(x, y, radius) -- 调用内部near_road函数进行判定并返回布尔结果
end -- 结束导出函数定义

-- 导出：采样一个靠近道路的坐标（有限次数重试，避免死循环）
function M.SampleRoadPoint(max_attempts, near_radius) -- 定义导出函数：采样一个靠近道路的点（靠近半径与最大重试次数可选）
    local rect, minx, miny, maxx, maxy = get_playable_rect() -- 安全获取可玩区域的矩形与边界坐标（用于采样范围）
    local W = maxx - minx -- 计算地图宽度W（用于生成随机坐标的范围上限）
    local H = maxy - miny -- 计算地图高度H（用于生成随机坐标的范围上限）
    local tries = 0 -- 初始化重试计数器tries为0（防御性上限控制）
    local limit = math.max(1, math.floor(max_attempts or 24)) -- 规范化最大重试次数limit，默认24次（避免长时间阻塞）
    local radius = near_radius or 160 -- 规范化靠近判定半径radius，默认160码（与装饰避让一致）
    while tries < limit do -- 在未达到重试上限时持续尝试采样
        local rx = rand_int(math.floor(minx), math.floor(maxx)) -- 在水平范围内生成一个同步随机x坐标rx（使用GetRandomInt保证同步）
        local ry = rand_int(math.floor(miny), math.floor(maxy)) -- 在竖直范围内生成一个同步随机y坐标ry（使用GetRandomInt保证同步）
        if near_road(rx, ry, radius) then -- 若该随机点靠近道路（半径radius内存在道路掩码）
            if rect then CJ.RemoveRect(rect) end -- 若矩形句柄有效则销毁，释放原生资源（防止句柄泄漏）
            return rx, ry -- 返回该道路邻近点坐标，供外部模块使用（刷怪在道路上）
        end -- 结束靠近道路判定分支
        tries = tries + 1 -- 累加重试次数（避免无限循环）
    end -- 结束采样重试循环
    if rect then CJ.RemoveRect(rect) end -- 采样失败或结束后销毁矩形句柄，释放原生资源（防止泄漏）
    return nil, nil -- 若在限定次数内未采样到道路邻近点，则返回nil（供调用方回退到区域内刷怪）
end -- 结束导出采样函数定义

-- 导出：返回当前生成好的区域格子列表（若尚未生成完成则返回nil）
function M.GetRegions() -- 定义导出函数：返回生成完成的区域网格列表（用于联动刷怪与路径规划）
    return M._regions -- 直接返回模块内部保存的区域列表引用（生成完成时赋值）
end -- 结束导出函数定义

function M.GetGridSize()
    return M._rows, M._cols
end

-- 导出：返回地图生成是否已就绪（true/false）
function M.IsReady() -- 定义导出函数：查询地图生成就绪状态（供外部轮询等待）
    return M._ready == true -- 若模块内部就绪标记为true则返回true，否则返回false（避免返回nil）
end -- 结束导出函数定义

-- 导出：强制清理道路障碍（供外部再次保障道路净空）
function M.ForceClearRoads() -- 定义导出函数：对所有道路栅格执行行走性开放与可破坏物清理
    force_clear_roads() -- 调用内部实现
end -- 结束导出函数定义

function M.ForceClearRoadsAsync(ops_per_tick)
    local step = math.max(1, math.floor(ops_per_tick or 60))
    local iter_k = nil
    local t = CJ.CreateTimer()
    CJ.TimerStart(t, 0.03, true, function()
        local count = 0
        while count < step do
            local k, _ = next(ROAD_MASK, iter_k)
            if not k then
                CJ.DestroyTimer(t)
                return
            end
            iter_k = k
            local qx, qy = k:match("^(%-?%d+),(%-?%d+)$")
            if qx and qy then
                local cx = (tonumber(qx) + 0.5) * ROAD_MASK_STEP
                local cy = (tonumber(qy) + 0.5) * ROAD_MASK_STEP
                for gx = -128, 128, 32 do
                    for gy = -128, 128, 32 do
                        CJ.SetTerrainPathable(cx + gx, cy + gy, CJ.PATHING_TYPE_WALKABILITY, true)
                    end
                end
                local rect = CJ.Rect(cx - 180, cy - 180, cx + 180, cy + 180)
                if CJ.EnumDestructablesInRect then
                    CJ.EnumDestructablesInRect(rect, nil, function()
                        local d = CJ.GetEnumDestructable()
                        if d then CJ.RemoveDestructable(d) end
                    end)
                end
                CJ.RemoveRect(rect)
            end
            count = count + 1
        end
    end)
end

-- 绘制河流（曲线贴图形式）
local RIVER_SEGMENTS = {} -- 定义RIVER_SEGMENTS表：记录所有河流段的矩形覆盖范围，用于道路交叉与桥梁判断

local function draw_river(x1, y1, x2, y2, width, amp, freq) -- 定义draw_river函数：从起点(x1,y1)到终点(x2,y2)绘制一条曲线河流并记录段信息
    if not WATER_TILE then return end -- 若未定义水面地形ID，则直接返回以避免空操作
    local dist = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) -- 计算起点到终点的直线距离dist，用于确定采样步数
    local steps = math.max(1, math.floor(dist / 64)) -- 将河流离散为若干步，步长约64，避免过密导致性能问题
    local dx = (x2 - x1) / steps -- 每步在x方向的增量dx，用于线性推进
    local dy = (y2 - y1) / steps -- 每步在y方向的增量dy，用于线性推进
    local nx = -dy -- 法向量x分量nx，用于生成曲线偏移（垂直方向）
    local ny = dx -- 法向量y分量ny，用于生成曲线偏移（垂直方向）
    local phase = rand_float(0, 3.14) -- 曲线相位phase，使用同步随机以形成不同河道形态
    local A = amp or 96 -- 曲线振幅A（默认96），决定河流弯曲程度
    local F = freq or 0.08 -- 曲线频率F（默认0.08），决定弯曲曲率
    local half = (width or 128) -- 河流半宽度half（默认128），决定水面覆盖范围
    for i = 0, steps do -- 循环遍历每个离散步，逐段绘制河道
        local bx = x1 + dx * i -- 计算当前步的基线点x坐标bx
        local by = y1 + dy * i -- 计算当前步的基线点y坐标by
        local offset = math.sin(i * F + phase) * A -- 计算当前步的曲线偏移量offset（正弦函数）
        local cx = bx + nx * offset -- 将偏移应用到x方向，得到曲线点x坐标cx
        local cy = by + ny * offset -- 将偏移应用到y方向，得到曲线点y坐标cy
        table.insert(RIVER_SEGMENTS, { -- 将当前段的覆盖矩形记录进RIVER_SEGMENTS，用于后续道路交叉判断
            minx = cx - half, -- 记录矩形左边界minx（曲线点减去半宽）
            miny = cy - half, -- 记录矩形下边界miny（曲线点减去半宽）
            maxx = cx + half, -- 记录矩形右边界maxx（曲线点加上半宽）
            maxy = cy + half  -- 记录矩形上边界maxy（曲线点加上半宽）
        }) -- 结束记录矩形段
        for gx = -half, half, 32 do -- 双重循环：遍历横向覆盖范围，以32为步长绘制水面贴图
            for gy = -half, half, 32 do -- 遍历纵向覆盖范围，以32为步长绘制水面贴图
                local px = cx + gx -- 当前绘制点的x坐标px（曲线点加横向偏移）
                local py = cy + gy -- 当前绘制点的y坐标py（曲线点加纵向偏移）
                CJ.SetTerrainPathable(px, py, CJ.PATHING_TYPE_WALKABILITY, true) -- 移除不可走标记，水域亦可通行
                set_ground_tile(px, py, WATER_TILE) -- 将该处地形设置为水面贴图，实现河道视觉效果
            end -- 结束纵向遍历
        end -- 结束横向遍历
    end -- 结束步进绘制
end -- 结束draw_river函数定义

local function _point_in_rect(x, y, rect) -- 定义_point_in_rect函数：判断点(x,y)是否在矩形rect内（用于道路与河段交叉检测）
    return x >= rect.minx and x <= rect.maxx and y >= rect.miny and y <= rect.maxy -- 返回布尔值：在矩形范围内为true，否则为false
end -- 结束_point_in_rect函数定义


-- 绘制曲线屏障
local function draw_curved_barrier(x1, y1, x2, y2, theme, kind, is_gate, width)
    local dist = math.sqrt((x2-x1)^2 + (y2-y1)^2)
    local steps = math.floor(dist / 48)
    local dx = (x2 - x1) / steps
    local dy = (y2 - y1) / steps
    local nx = -dy
    local ny = dx
    
    local freq = rand_float(0.05, 0.15)
    local amp = rand_float(30, 80)
    local phase = rand_float(0, 3.14)

    local gate_center_idx = math.floor(steps / 2)
    local gate_width_steps = math.floor((width or 256) / 48) + 2

    for i = 0, steps do
        local is_in_gate = false
        if is_gate then
            if math.abs(i - gate_center_idx) < gate_width_steps then
                is_in_gate = true
            end
        end

        if not is_in_gate then
            local bx = x1 + dx * i
            local by = y1 + dy * i
            local offset = math.sin(i * freq + phase) * amp
            local cx = bx + nx * offset
            local cy = by + ny * offset

            local density = rand_int(1, 2)
            for d = 1, density do -- 遍历当前步的投放密度，执行若干次随机偏移投放
                local ox = rand_int(-64, 64) -- 生成横向偏移ox（-64~64）
                local oy = rand_int(-64, 64) -- 生成纵向偏移oy（-64~64）
                local px, py = cx + ox, cy + oy -- 计算当前投放点坐标
                if not near_road(px, py, 128) then -- 若该点不靠近道路（半径128），允许投放屏障或水域
                    CJ.SetTerrainPathable(px, py, CJ.PATHING_TYPE_WALKABILITY, true) -- 移除不可走标记，不再用路径阻断
                    if kind == 'forest' then -- 屏障类型为森林
                        local list = theme.trees -- 读取区域主题的树木列表
                        place_destructable(list[rand_int(1, #list)], px, py, true) -- 投放树木屏障（无敌）
                    elseif kind == 'deep_water' then -- 屏障类型为深水
                        if WATER_TILE then -- 若水面地形贴图有效
                            set_ground_tile(px, py, WATER_TILE) -- 将该点地形设置为水面
                            -- 水里偶尔放点睡莲香蒲（保持原逻辑）
                            if rand_int(1, 100) <= 20 then -- 小概率投放水生装饰
                                local list = theme.water_deco -- 读取水生装饰列表
                                place_env_object(list[rand_int(1, #list)], px, py, true) -- 投放水生装饰（无敌）
                            end -- 结束概率投放
                        else -- 若水面贴图不可用，则使用装饰模拟
                            local list = theme.water_deco -- 读取水生装饰列表
                            place_env_object(list[rand_int(1, #list)], px, py, true) -- 投放水生装饰（无敌）
                            set_ground_tile(px, py, theme.ground) -- 回落到主题地面，避免裸露
                        end -- 结束水面贴图分支
                    end -- 结束屏障类型分支
                end -- 结束道路避让判断
            end -- 结束密度遍历
        else
            local bx = x1 + dx * i
            local by = y1 + dy * i
            for gx = -96, 96, 32 do
                for gy = -96, 96, 32 do
                        CJ.SetTerrainPathable(bx + gx, by + gy, CJ.PATHING_TYPE_WALKABILITY, true)
                end
            end
        end
    end
end

-- ============================================================================
-- 异步生成器 (Async Generator)
-- ============================================================================

local function creation_coroutine()
    local ops_count = 0
    local function yield_check()
        ops_count = ops_count + 1
        if ops_count >= ASYNC_OPS_PER_TICK then
            ops_count = 0
            coroutine.yield()
        end
    end

    local rect, minx, miny, maxx, maxy = get_playable_rect()
    local W = maxx - minx
    local H = maxy - miny
    -- 增加密度：除数从2800降为REGION_SIZE_HINT (1800)，区域变小，数量变多
    local cols = clamp(math.floor(W / REGION_SIZE_HINT), 4, 12)
    local rows = clamp(math.floor(H / REGION_SIZE_HINT), 4, 12)
    local cellW = W / cols
    local cellH = H / rows

    local regions = {}
    for r = 0, rows - 1 do -- 行循环：遍历每一行区域索引r
        regions[r] = {} -- 初始化该行的区域列表，准备填充列数据
        for c = 0, cols - 1 do -- 列循环：遍历每一列区域索引c
            local rx = minx + c * cellW -- 计算当前区域的左边界x坐标rx
            local ry = miny + r * cellH -- 计算当前区域的下边界y坐标ry
            local cx = rx + cellW * 0.5 -- 计算当前区域的中心点x坐标cx
            local cy = ry + cellH * 0.5 -- 计算当前区域的中心点y坐标cy
            local theme = pick_theme_by_noise(cx, cy, minx, miny, W, H) -- 通过噪声场选择该区域的主题，保证空间上的自然过渡
            regions[r][c] = { -- 创建区域结构体，记录该区域的基本信息与主题
                r = r, c = c, -- 行列索引，便于后续寻址
                x = rx, -- 记录区域左边界x坐标
                y = ry, -- 记录区域下边界y坐标
                w = cellW, -- 区域宽度（列宽）
                h = cellH, -- 区域高度（行高）
                theme = theme, -- 区域主题（根据噪声判定）
                id = r * cols + c -- 唯一ID（行列映射为整数）
            }
        end
        yield_check() -- 每生成一行区域后进行一次让渡，避免长帧卡顿
    end

    local edges = {}
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            if c < cols - 1 then
                table.insert(edges, { u = regions[r][c], v = regions[r][c+1], w = rand_int(1, 100), type = 'vertical' })
            end
            if r < rows - 1 then
                table.insert(edges, { u = regions[r][c], v = regions[r+1][c], w = rand_int(1, 100), type = 'horizontal' })
            end
        end
        yield_check()
    end

    table.sort(edges, function(a, b) return a.w < b.w end)

    local parent = {}
    local function find(i)
        if not parent[i] then parent[i] = i end
        if parent[i] == i then return i end
        parent[i] = find(parent[i])
        return parent[i]
    end
    local function union(i, j)
        local rootI = find(i)
        local rootJ = find(j)
        if rootI ~= rootJ then parent[rootI] = rootJ; return true end
        return false
    end

    for _, edge in ipairs(edges) do
        if union(edge.u.id, edge.v.id) then
            edge.is_gate = true
        elseif rand_int(1, 100) <= 20 then -- 稍微增加一点额外连通率 (15->20%)，因为区域变小了
            edge.is_gate = true
        else
            edge.is_gate = false
        end
        yield_check() -- 每绘制一条屏障后进行让渡，避免卡顿
    end

    -- 保障规则：每个格子至少拥有一个门，避免“孤岛”导致路线不可规划
    local gate_counts = {} -- 统计每个区域的门数量，用于后续补门
    for _, e in ipairs(edges) do -- 遍历所有边，统计两端区域的门数
        if e.is_gate then -- 若该边已被标记为门
            gate_counts[e.u.id] = (gate_counts[e.u.id] or 0) + 1 -- 增加u区域的门计数
            gate_counts[e.v.id] = (gate_counts[e.v.id] or 0) + 1 -- 增加v区域的门计数
        end -- 结束门判定
    end -- 结束统计遍历
    for r = 0, rows - 1 do -- 遍历每一行区域索引r
        for c = 0, cols - 1 do -- 遍历每一列区域索引c
            local id = regions[r][c].id -- 取当前区域的唯一IDid
            if (gate_counts[id] or 0) == 0 then -- 若该区域没有任何门（计数为0）
                local cand, best_w = nil, 1e9 -- 初始化候选边cand与最佳权值best_w为极大值
                for _, e in ipairs(edges) do -- 遍历所有边，寻找与该区域相邻且权值最小的边
                    if e.u.id == id or e.v.id == id then -- 若边e与当前区域相邻
                        if e.w < best_w then best_w, cand = e.w, e end -- 若该边权值更小则更新候选边
                    end -- 结束相邻判断
                end -- 结束边遍历
                if cand then cand.is_gate = true end -- 若找到候选边则强制打开为门，保障基本联通
            end -- 结束无门补开逻辑
        end -- 结束列遍历
        yield_check() -- 每处理完一行区域进行让渡，避免长帧
    end -- 结束行遍历

    -- 重新统计“最终门数量”，并写入到每个区域对象（供刷怪过滤可达格子）
    local final_gate_counts = {} -- 统计表：区域ID -> 门数量
    for _, e in ipairs(edges) do -- 遍历所有边
        if e.is_gate then -- 仅统计门边
            final_gate_counts[e.u.id] = (final_gate_counts[e.u.id] or 0) + 1 -- u端计数+1
            final_gate_counts[e.v.id] = (final_gate_counts[e.v.id] or 0) + 1 -- v端计数+1
        end
    end
    for r = 0, rows - 1 do -- 写回到区域对象
        for c = 0, cols - 1 do
            local reg = regions[r][c] -- 当前区域
            reg.doors = final_gate_counts[reg.id] or 0 -- 写入该区域的门数量（无则为0）
        end
        yield_check() -- 每行让渡一次
    end

    -- 构建连通图（仅包含可通行的门边）
    local adj = {} -- 定义adj表：存放每个区域ID的邻接列表，仅记录is_gate为true的边
    for _, e in ipairs(edges) do -- 遍历所有边，筛选可通行门的连通关系
        if e.is_gate then -- 若该边为门（可通行）
            local uid = e.u.id -- 取出区域u的唯一IDuid
            local vid = e.v.id -- 取出区域v的唯一IDvid
            adj[uid] = adj[uid] or {} -- 初始化u的邻接列表（若为空）
            adj[vid] = adj[vid] or {} -- 初始化v的邻接列表（若为空）
            table.insert(adj[uid], vid) -- 将v加入u的邻接列表，表示u与v相连
            table.insert(adj[vid], uid) -- 将u加入v的邻接列表，表示v与u相连
        end -- 结束门边判断
    end -- 结束连通图构建

    -- 计算“门”位置：对每条门边，记录两端格子各自的门中心点，供内路段连接
    local doors_by_reg = {} -- 以区域ID为键，存放该区域所有门的坐标列表
    for _, e in ipairs(edges) do -- 遍历所有边，筛选门边并计算门点
        if e.is_gate then -- 若该边为门（可通行）
            local door_u, door_v = nil, nil -- 初始化两端门点坐标door_u/door_v
            if e.type == 'vertical' then -- 竖向相邻：门在左右边中点
                door_u = { x = e.u.x + e.u.w,       y = e.u.y + e.u.h * 0.5 } -- u侧门点：右边界中点
                door_v = { x = e.v.x,               y = e.v.y + e.v.h * 0.5 } -- v侧门点：左边界中点
            else -- 横向相邻：门在上下边中点
                door_u = { x = e.u.x + e.u.w * 0.5, y = e.u.y + e.u.h       } -- u侧门点：上边界中点
                door_v = { x = e.v.x + e.v.w * 0.5, y = e.v.y               } -- v侧门点：下边界中点
            end -- 结束方向分支
            local uid, vid = e.u.id, e.v.id -- 读取两端区域IDuid/vid
            doors_by_reg[uid] = doors_by_reg[uid] or {} -- 初始化u区域的门列表
            doors_by_reg[vid] = doors_by_reg[vid] or {} -- 初始化v区域的门列表
            table.insert(doors_by_reg[uid], door_u) -- 将u侧门点加入其门列表
            table.insert(doors_by_reg[vid], door_v) -- 将v侧门点加入其门列表
        end -- 结束门判断
    end -- 结束门点构建

    local function _closest_to_center() -- 定义_closest_to_center函数：寻找最靠近地图中心的区域作为出生点/枢纽
        local mx = minx + W * 0.5 -- 计算地图中心点x坐标mx（可玩区域中心）
        local my = miny + H * 0.5 -- 计算地图中心点y坐标my（可玩区域中心）
        local best_id = nil -- 初始化最佳区域IDbest_id为nil
        local best_d = 1e9 -- 初始化最佳距离best_d为极大值，用于比较
        for r = 0, rows - 1 do -- 遍历所有行索引r
            for c = 0, cols - 1 do -- 遍历所有列索引c
                local reg = regions[r][c] -- 取出当前区域reg（通过行列索引访问）
                local cx = reg.x + reg.w * 0.5 -- 计算区域中心x坐标cx
                local cy = reg.y + reg.h * 0.5 -- 计算区域中心y坐标cy
                local d = (cx - mx) * (cx - mx) + (cy - my) * (cy - my) -- 计算中心到地图中心的平方距离d（避免开方提高性能）
                if d < best_d then best_d = d; best_id = reg.id end -- 若距离更小则更新最佳ID与距离
            end -- 结束列遍历
        end -- 结束行遍历
        return best_id -- 返回最靠近地图中心的区域唯一ID
    end -- 结束_closest_to_center函数定义

    local function _bfs_farthest(start_id) -- 定义_bfs_farthest函数：从起点start_id出发执行BFS，寻找最远可达区域与父指针表
        local q = {} -- 初始化队列q，用于BFS层序遍历
        local head = 1 -- 初始化队列头指针head为1（Lua从1计数）
        local tail = 1 -- 初始化队列尾指针tail为1
        local dist = {} -- 初始化距离表dist，记录每个区域到起点的步数
        local parent = {} -- 初始化父指针表parent，记录路径重建信息
        q[tail] = start_id -- 将起点加入队列尾部
        dist[start_id] = 0 -- 起点距离设为0步
        parent[start_id] = -1 -- 起点父指针设为-1表示无父
        while head <= tail do -- 当队列非空时持续遍历
            local u = q[head] -- 取出队首元素u（当前处理区域ID）
            head = head + 1 -- 队头指针前移（弹出）
            local list = adj[u] or {} -- 获取u的邻接列表list，若无则为空表
            for i = 1, #list do -- 遍历邻接列表中的每个邻居ID
                local v = list[i] -- 取出邻居区域IDv
                if dist[v] == nil then -- 若尚未访问过该邻居
                    dist[v] = dist[u] + 1 -- 将邻居距离设为当前距离加1步
                    parent[v] = u -- 记录邻居的父指针为u（用于路径重建）
                    tail = tail + 1 -- 队尾指针后移（入队）
                    q[tail] = v -- 将邻居v加入队列
                end -- 结束未访问判断
            end -- 结束邻接遍历
        end -- 结束BFS主循环
        local far_id = start_id -- 初始化最远IDfar_id为起点（默认）
        local far_dist = -1 -- 初始化最远距离far_dist为-1（表示未知）
        for id, d in pairs(dist) do -- 遍历所有已访问区域的距离记录
            if d > far_dist then far_dist = d; far_id = id end -- 若距离更大则更新最远ID与距离
        end -- 结束距离遍历
        return far_id, parent -- 返回最远可达区域ID与父指针表
    end -- 结束_bfs_farthest函数定义

    local function _reconstruct_path(parent, start_id, end_id) -- 定义_reconstruct_path函数：根据父指针表重建从start到end的路径ID序列
        local path = {} -- 初始化路径数组path，用于存放区域ID序列
        local cur = end_id -- 从终点ID开始回溯cur
        while cur ~= -1 and cur ~= nil do -- 当未回溯到起点父标记或未出现空指针时继续
            table.insert(path, 1, cur) -- 将当前ID插入到数组开头（形成正序路径）
            cur = parent[cur] -- 将当前指针移动到父节点继续回溯
        end -- 结束回溯循环
        return path -- 返回路径ID序列（从起点到终点）
    end -- 结束_reconstruct_path函数定义

    local function _catmull_rom(points, granularity) -- 定义_catmull_rom函数：对控制点序列进行Catmull-Rom样条平滑采样
        local g = granularity or 12 -- 设置采样粒度g，默认12，表示每段生成12个采样点
        local out = {} -- 初始化输出点序列out
        local function P(i) -- 定义内部函数P：安全获取第i个控制点坐标（包含边界展开）
            local idx = clamp(i, 1, #points) -- 将索引限制在合法范围，避免越界
            return points[idx].x, points[idx].y -- 返回该控制点的x与y坐标
        end -- 结束内部函数P定义
        for i = 1, #points - 1 do -- 遍历每一段控制点（相邻一对）
            local x0, y0 = P(i - 1) -- 获取前前一点(x0,y0)，用于样条计算
            local x1, y1 = P(i)     -- 获取当前起点(x1,y1)
            local x2, y2 = P(i + 1) -- 获取当前终点(x2,y2)
            local x3, y3 = P(i + 2) -- 获取后后一点(x3,y3)
            for step = 0, g do -- 以指定粒度g进行细分采样
                local t = step / g -- 计算当前采样参数t（0~1）
                local tt = t * t -- 计算t的平方tt，用于样条公式
                local ttt = tt * t -- 计算t的立方ttt，用于样条公式
                local ax = (-0.5)*x0 + (1.5)*x1 + (-1.5)*x2 + (0.5)*x3 -- 样条系数ax（x方向）
                local bx = x0 + (-2.5)*x1 + (2.0)*x2 + (-0.5)*x3 -- 样条系数bx（x方向）
                local cx = (-0.5)*x0 + (0.5)*x2 -- 样条系数cx（x方向）
                local dx0 = x1 -- 常数项dx0（x方向），避免与dx变量名冲突
                local ay = (-0.5)*y0 + (1.5)*y1 + (-1.5)*y2 + (0.5)*y3 -- 样条系数ay（y方向）
                local by = y0 + (-2.5)*y1 + (2.0)*y2 + (-0.5)*y3 -- 样条系数by（y方向）
                local cy = (-0.5)*y0 + (0.5)*y2 -- 样条系数cy（y方向）
                local dy0 = y1 -- 常数项dy0（y方向），避免与dy变量名冲突
                local sx = ax*ttt + bx*tt + cx*t + dx0 -- 计算当前采样点x坐标sx（样条公式）
                local sy = ay*ttt + by*tt + cy*t + dy0 -- 计算当前采样点y坐标sy（样条公式）
                table.insert(out, { x = sx, y = sy }) -- 将采样点加入输出序列out
            end -- 结束粒度采样循环
        end -- 结束段遍历
        return out -- 返回样条平滑后的采样点序列
    end -- 结束_catmull_rom函数定义

    local function _draw_road_polyline(points, width) -- 定义_draw_road_polyline函数：沿点列绘制道路贴图并设置可行走
        local w = width or 96 -- 设置道路半宽w，默认96，形成约2~3格宽的道路
        for i = 1, #points do -- 遍历所有采样点
            local rx = points[i].x -- 取出当前采样点的x坐标rx
            local ry = points[i].y -- 取出当前采样点的y坐标ry
            for gx = -w, w, 32 do -- 遍历横向宽度，以32为步长覆盖道路区域
                for gy = -w, w, 32 do -- 遍历纵向宽度，以32为步长覆盖道路区域
                    local px = rx + gx -- 计算道路覆盖点x坐标px
                    local py = ry + gy -- 计算道路覆盖点y坐标py
                    set_ground_tile(px, py, ROAD_TILE) -- 将该点设置为道路纹理，统一风格
                    CJ.SetTerrainPathable(px, py, CJ.PATHING_TYPE_WALKABILITY, true) -- 将该点设为可行走，确保道路畅通
                    mark_road(px, py) -- 将该道路点写入掩码，供后续装饰物避让与判定使用
                end -- 结束纵向覆盖
            end -- 结束横向覆盖
        end -- 结束点序列遍历
    end -- 结束_draw_road_polyline函数定义

    local function _draw_road_line(cx1, cy1, cx2, cy2, halfw) -- 定义_draw_road_line函数：按直线采样绘制两点间的道路
        local dist = math.sqrt((cx2 - cx1) ^ 2 + (cy2 - cy1) ^ 2) -- 计算两点间距离dist，用于确定采样步数
        local steps = math.max(1, math.floor(dist / 32)) -- 以32码为步长离散直线，得到步数steps（至少1）
        local dx = (cx2 - cx1) / steps -- 计算每步的x方向增量dx，用于推进直线采样
        local dy = (cy2 - cy1) / steps -- 计算每步的y方向增量dy，用于推进直线采样
        local w = halfw or 48 -- 设置道路半宽w，默认48码，形成清晰但不占边界的道路
        for i = 0, steps do -- 遍历每一个离散步i，从起点逐步推进到终点
            local rx = cx1 + dx * i -- 计算当前采样点x坐标rx（线性插值）
            local ry = cy1 + dy * i -- 计算当前采样点y坐标ry（线性插值）
            for gx = -w, w, 32 do -- 横向覆盖遍历，按32码步长填充道路宽度
                for gy = -w, w, 32 do -- 纵向覆盖遍历，按32码步长填充道路宽度
                    local px = rx + gx -- 当前道路覆盖点x坐标px
                    local py = ry + gy -- 当前道路覆盖点y坐标py
                    set_ground_tile(px, py, ROAD_TILE) -- 设置道路贴图为统一草地风格，提升可读性
                    CJ.SetTerrainPathable(px, py, CJ.PATHING_TYPE_WALKABILITY, true) -- 设置道路为可行走，保证路径畅通
                    mark_road(px, py) -- 标记当前点为道路，用于装饰避让与后续逻辑
                end -- 结束纵向宽度遍历
            end -- 结束横向宽度遍历
        end -- 结束直线采样遍历
    end -- 结束_draw_road_line函数定义

    local hub_id = _closest_to_center() -- 计算出生枢纽区域IDhub_id（地图中心附近）

    local function _bfs_all(start_id) -- 返回从起点出发到所有可达区域的距离与父指针表
        local q, head, tail = {}, 1, 1 -- 初始化队列与指针
        local dist, parent = {}, {} -- 距离与父指针表
        q[tail] = start_id -- 起点入队
        dist[start_id] = 0 -- 起点距离0
        parent[start_id] = -1 -- 起点父指针-1
        while head <= tail do -- 队列非空循环
            local u = q[head] -- 取队头元素
            head = head + 1 -- 队头前移
            local list = adj[u] or {} -- 读取邻接列表
            for i = 1, #list do -- 遍历所有邻居
                local v = list[i] -- 邻居ID
                if dist[v] == nil then -- 未访问邻居
                    dist[v] = dist[u] + 1 -- 设置距离为当前+1
                    parent[v] = u -- 设置父指针为当前u
                    tail = tail + 1 -- 队尾后移
                    q[tail] = v -- 邻居入队
                end -- 结束未访问判断
            end -- 结束邻接遍历
        end -- 结束主循环
        return dist, parent -- 返回距离与父指针
    end -- 结束_bfs_all

    local function _k_farthest(start_id, k) -- 从起点选取距离最远的k个区域ID
        local dist = _bfs_all(start_id) -- 获取距离表（忽略父指针）
        local pairs_list = {} -- 用于排序的数组
        for id, d in pairs(dist) do -- 转换表为数组
            table.insert(pairs_list, { id = id, d = d }) -- 插入(id,d)
        end -- 结束转换
        table.sort(pairs_list, function(a, b) return a.d > b.d end) -- 按距离降序排序
        local out = {} -- 输出列表
        for i = 1, math.min(k, #pairs_list) do -- 取前k个
            table.insert(out, pairs_list[i].id) -- 插入最远区域ID
        end -- 结束选取
        return out -- 返回最远ID列表
    end -- 结束_k_farthest

    local dist_all, parent_all = _bfs_all(hub_id) -- 计算从枢纽到所有区域的距离与父指针表
    local trunk_count = clamp(math.floor((cols + rows) / 10), 2, 3) -- 依据地图规模选取主干道数量（2~3条）
    local far_ids = _k_farthest(hub_id, trunk_count) -- 选取若干最远点作为主干终点
    for t = 1, #far_ids do -- 遍历每条主干道
        local fid = far_ids[t] -- 当前主干终点ID
        local path_ids = _reconstruct_path(parent_all, hub_id, fid) -- 重建从枢纽到终点的路径ID序列
        local controls = {} -- 样条控制点序列
        for i = 1, #path_ids do -- 收集路径上的区域中心点
            local pid = path_ids[i] -- 区域ID
            local r = math.floor(pid / cols) -- 恢复行索引
            local c = pid % cols -- 恢复列索引
            local reg = regions[r][c] -- 取区域对象
            local cx = reg.x + reg.w * 0.5 -- 区域中心x
            local cy = reg.y + reg.h * 0.5 -- 区域中心y
            table.insert(controls, { x = cx, y = cy }) -- 加入控制点
        end -- 结束路径控制点收集
        local smooth_points = _catmull_rom(controls, 10) -- 样条平滑采样
        _draw_road_polyline(smooth_points, 96) -- 绘制主干道路（半宽96）
        yield_check() -- 主干绘制后让渡
        -- 树状分支：从主干中间节点向相邻门邻居发散，最多两条，避免过密
        for i = 2, #path_ids - 1 do -- 避开首尾，选取中间节点
            local pid = path_ids[i] -- 主干节点ID
            local neighbors = adj[pid] or {} -- 读取门邻居
            local branches = 0 -- 当前节点已生成分支数
            for j = 1, #neighbors do -- 遍历所有邻居
                local nid = neighbors[j] -- 邻居ID
                if branches >= 2 then break end -- 限制最多两条分支
                local is_on_trunk = false -- 邻居是否在主干上
                for k = 1, #path_ids do if path_ids[k] == nid then is_on_trunk = true; break end end -- 检查邻居是否在主干序列
                if not is_on_trunk then -- 仅对不在主干上的邻居绘制分支
                    local r1, c1 = math.floor(pid / cols), pid % cols -- 当前节点行列索引
                    local r2, c2 = math.floor(nid / cols), nid % cols -- 邻居行列索引
                    local A = regions[r1][c1] -- 当前区域A
                    local B = regions[r2][c2] -- 邻居区域B
                    local ax, ay = A.x + A.w * 0.5, A.y + A.h * 0.5 -- A中心坐标
                    local bx, by = B.x + B.w * 0.5, B.y + B.h * 0.5 -- B中心坐标
                    _draw_road_line(ax, ay, bx, by, 48) -- 绘制一条窄道路连接A与B
                    branches = branches + 1 -- 分支计数+1
                end -- 结束分支绘制
            end -- 结束邻居遍历
            yield_check() -- 每个主干节点处理后让渡
        end -- 结束分支生成
    end -- 结束主干道绘制与扩展

    -- -- 生成全局河网（基于边界随机锚点）
    -- local river_count = clamp(math.floor((W + H) / 8192), 2, 6) -- 计算河流数量：与地图规模相关，范围2~6条
    -- for i = 1, river_count do -- 循环生成多条河流
    --     local horizontal = (rand_int(0, 1) == 1) -- 随机选择水平河或垂直河（同步随机）
    --     if horizontal then -- 若为水平河流
    --         local sy = rand_int(math.floor(miny + 256), math.floor(maxy - 256)) -- 在上下边界之间随机选择起始y坐标，避免贴边
    --         local sx = minx -- 起点x设为左边界minx
    --         local ex = maxx -- 终点x设为右边界maxx
    --         local ey = rand_int(math.floor(miny + 256), math.floor(maxy - 256)) -- 终点y略微偏移，形成自然倾斜
    --         draw_river(sx, sy, ex, ey, 128, 96, 0.08) -- 调用绘制函数：宽128、振幅96、频率0.08形成柔和弯曲
    --     else -- 若为垂直河流
    --         local sx = rand_int(math.floor(minx + 256), math.floor(maxx - 256)) -- 在左右边界之间随机选择起始x坐标，避免贴边
    --         local sy = miny -- 起点y设为下边界miny
    --         local ex = rand_int(math.floor(minx + 256), math.floor(maxx - 256)) -- 终点x略微偏移，形成自然倾斜
    --         local ey = maxy -- 终点y设为上边界maxy
    --         draw_river(sx, sy, ex, ey, 128, 96, 0.08) -- 调用绘制函数：宽128、振幅96、频率0.08形成柔和弯曲
    --     end -- 结束河流方向分支
    --     yield_check() -- 每生成一条河流后进行让渡，避免卡顿与长帧
    -- end -- 结束河流生成循环

    for _, edge in ipairs(edges) do
        local u, v = edge.u, edge.v
        local kind = (rand_int(1, 100) <= 40) and 'deep_water' or 'forest'
        local theme = u.theme
        
        local x1, y1, x2, y2
        if edge.type == 'vertical' then
            x1 = u.x + u.w; y1 = u.y
            x2 = x1; y2 = u.y + u.h
        else
            x1 = u.x; y1 = u.y + u.h
            x2 = u.x + u.w; y2 = y1
        end

        -- 道路连接纹理
        if edge.is_gate and ROAD_TILE then -- 若此边为门且道路贴图可用，则在两个区域中心之间绘制可通行道路
            local cx1, cy1 = u.x + u.w * 0.5, u.y + u.h * 0.5 -- 计算区域u的中心坐标
            local cx2, cy2 = v.x + v.w * 0.5, v.y + v.h * 0.5 -- 计算区域v的中心坐标
            _draw_road_line(cx1, cy1, cx2, cy2, 48) -- 使用直线采样绘制中心到中心的道路
        end

        draw_curved_barrier(x1, y1, x2, y2, theme, kind, edge.is_gate, 350) -- 调用曲线屏障绘制：门宽设定为≥350，保证通行舒适度
        
        if edge.u.theme ~= edge.v.theme then -- 若相邻区域主题不同，则在边界处做过渡混合装饰
            local mix_steps = math.floor(math.sqrt((x2 - x1)^2 + (y2 - y1)^2) / 96) -- 计算边界长度对应的装饰步数，约每96码投放一次
            local mx = (x2 - x1) / mix_steps -- 计算过渡步的x增量mx，用于沿边界均匀采样
            local my = (y2 - y1) / mix_steps -- 计算过渡步的y增量my，用于沿边界均匀采样
            for i = 0, mix_steps do -- 遍历每一个混合采样步
                local bx = x1 + mx * i -- 计算当前过渡点的x坐标bx
                local by = y1 + my * i -- 计算当前过渡点的y坐标by
                local ox = rand_int(-64, 64) -- 计算随机横向偏移ox，形成自然散布
                local oy = rand_int(-64, 64) -- 计算随机纵向偏移oy，形成自然散布
                local px = bx + ox -- 计算最终投放x坐标px（包含随机偏移）
                local py = by + oy -- 计算最终投放y坐标py（包含随机偏移）
                if not near_road(px, py, 128) then -- 若该过渡点不靠近道路，则允许投放装饰物
                    local roll = rand_int(1, 100) -- 生成一个随机掷值roll，用于选择投放种类
                    if roll <= 50 then -- 当掷值在50及以下时投放u主题的装饰物
                        local dlistA = u.theme.deco -- 取出u区域主题的装饰物列表dlistA
                        place_destructable(dlistA[rand_int(1, #dlistA)], px, py, false) -- 在过渡点投放u主题装饰物（非无敌）
                    else -- 否则投放v主题的装饰物
                        local dlistB = v.theme.deco -- 取出v区域主题的装饰物列表dlistB
                        place_destructable(dlistB[rand_int(1, #dlistB)], px, py, false) -- 在过渡点投放v主题装饰物（非无敌）
                    end -- 结束掷值选择分支
                end -- 结束道路避让判断
            end -- 结束混合装饰步进循环
            yield_check() -- 在完成一次边界混合后进行让渡，避免长帧卡顿
        end -- 结束主题差异混合判断
        yield_check()
    end

    -- 外围边界森林圈 (Outer Forest Boundary)
    -- 填充PlayableRect到CameraBounds之间的区域
    local b = _G.DEFAULT_CAMERA_BOUNDS or DEFAULT_CAMERA_BOUNDS
    local cam_minx = math.min(b[1], b[3], b[5], b[7])
    local cam_maxx = math.max(b[1], b[3], b[5], b[7])
    local cam_miny = math.min(b[2], b[4], b[6], b[8])
    local cam_maxy = math.max(b[2], b[4], b[6], b[8])

    -- 简单的外围填充逻辑：遍历外围区域并放置树木
    -- 为避免遍历整个地图，我们只处理Playable之外的边缘
    local border_step = 128
    local function fill_rect(r_minx, r_miny, r_maxx, r_maxy)
         for tx = r_minx, r_maxx, border_step do
             for ty = r_miny, r_maxy, border_step do
                 local is_playable = (tx > minx and tx < maxx and ty > miny and ty < maxy)
                 if not is_playable then
                     local tlist = THEMES.summer.trees -- 默认用夏天的树做边界
                     place_destructable(tlist[rand_int(1, #tlist)], tx, ty, true)
                 end
             end
         end
    end
    
    -- 分块填充，避免卡顿
    -- 上边框
    fill_rect(cam_minx, maxy, cam_maxx, cam_maxy)
    yield_check()
    -- 下边框
    fill_rect(cam_minx, cam_miny, cam_maxx, miny)
    yield_check()
    -- 左边框
    fill_rect(cam_minx, miny, minx, maxy)
    yield_check()
    -- 右边框
    fill_rect(maxx, miny, cam_maxx, maxy)
    yield_check()

    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local reg = regions[r][c]
            local cx = reg.x + reg.w * 0.5
            local cy = reg.y + reg.h * 0.5
            -- 将本格所有“门”与格子中心相连，确保路径贯通且内部不在边缘堆路
            local door_list = doors_by_reg[reg.id] or {} -- 获取当前格子的门列表（若无则为空）
            for i = 1, #door_list do -- 遍历本格的每一个门点
                local dpos = door_list[i] -- 读取门点对象
                _draw_road_line(cx, cy, dpos.x, dpos.y, 48) -- 绘制从中心到门点的窄道路
            end -- 结束门点遍历
            
            -- POI 概率（避让道路）：兴趣点仅在非道路区域生成，避免阻挡主干与支路
            if rand_int(1, 100) <= 50 then -- 以50%概率生成一个POI
                local poi = POIS[rand_int(1, #POIS)] -- 随机选择一个POI模板
                local ox = rand_int(-200, 200) -- 生成x方向偏移ox（-200~200）
                local oy = rand_int(-200, 200) -- 生成y方向偏移oy（-200~200）
                local px, py = cx + ox, cy + oy -- 计算POI的放置坐标(px,py)
                if not near_road(px, py, 180) then -- 若该位置不靠近道路（半径180），允许生成POI
                    poi.place(px, py, reg.theme) -- 调用POI模板的生成函数，投放兴趣点
                end -- 结束道路避让判断
            end -- 结束POI生成分支
            
            -- 在格子内侧边缘绘制树木包裹带：形成清晰边界与路径分隔
            local belt_offset = 96 -- 包裹带相对格子边缘的内收偏移量（单位码）
            local belt_step   = 128 -- 包裹带投放间距（单位码），控制密度与性能
            -- 顶边包裹带
            for tx = reg.x + belt_offset, reg.x + reg.w - belt_offset, belt_step do -- 沿顶边按间隔采样投放
                local px, py = tx, reg.y + reg.h - belt_offset -- 顶边包裹带投放点
                if not near_road(px, py, 160) then -- 避让道路
                    local tlist = reg.theme.trees -- 主题树列表
                    place_destructable(tlist[rand_int(1, #tlist)], px, py, true) -- 投放树木（无敌）
                end -- 道路避让
            end -- 顶边
            -- 底边包裹带
            for tx = reg.x + belt_offset, reg.x + reg.w - belt_offset, belt_step do -- 沿底边按间隔采样投放
                local px, py = tx, reg.y + belt_offset -- 底边包裹带投放点
                if not near_road(px, py, 160) then -- 避让道路
                    local tlist = reg.theme.trees -- 主题树列表
                    place_destructable(tlist[rand_int(1, #tlist)], px, py, true) -- 投放树木（无敌）
                end -- 道路避让
            end -- 底边
            -- 左边包裹带
            for ty = reg.y + belt_offset, reg.y + reg.h - belt_offset, belt_step do -- 沿左边按间隔采样投放
                local px, py = reg.x + belt_offset, ty -- 左边包裹带投放点
                if not near_road(px, py, 160) then -- 避让道路
                    local tlist = reg.theme.trees -- 主题树列表
                    place_destructable(tlist[rand_int(1, #tlist)], px, py, true) -- 投放树木（无敌）
                end -- 道路避让
            end -- 左边
            -- 右边包裹带
            for ty = reg.y + belt_offset, reg.y + reg.h - belt_offset, belt_step do -- 沿右边按间隔采样投放
                local px, py = reg.x + reg.w - belt_offset, ty -- 右边包裹带投放点
                if not near_road(px, py, 160) then -- 避让道路
                    local tlist = reg.theme.trees -- 主题树列表
                    place_destructable(tlist[rand_int(1, #tlist)], px, py, true) -- 投放树木（无敌）
                end -- 道路避让
            end -- 右边
            yield_check() -- 包裹带生成完毕让渡

            -- 增加填充密度并避让道路：在格子内部生成聚落但不覆盖道路与门口区域
            local clusters = rand_int(8, 14) -- 聚落数量（保持紧凑）
            for k = 1, clusters do -- 遍历每一个聚落
                local clx = rand_int(math.floor(reg.x + 120), math.floor(reg.x + reg.w - 120)) -- 聚落中心x（避边）
                local cly = rand_int(math.floor(reg.y + 120), math.floor(reg.y + reg.h - 120)) -- 聚落中心y（避边）
                local radius = rand_int(180, 420) -- 聚落半径（略缩小，增强聚拢）
                local count = rand_int(18, 32) -- 每个聚落的物体数量（不凌乱）
                for i = 1, count do -- 遍历聚落内的每一个投放对象
                    local ang = rand_angle() -- 随机角度
                    local dist = math.sqrt(rand_float(0, 1)) * radius -- sqrt分布使靠近中心更稠密
                    local dx = clx + dist * math.cos(math.rad(ang)) -- 极坐标转x
                    local dy = cly + dist * math.sin(math.rad(ang)) -- 极坐标转y
                    if dx > reg.x and dx < reg.x + reg.w and dy > reg.y and dy < reg.y + reg.h then -- 边界检查
                        if not near_road(dx, dy, 144) then -- 避让道路（半径144）
                            if rand_int(1, 100) <= 42 then -- 地面纹理铺设概率
                                set_ground_tile(dx, dy, reg.theme.ground) -- 设置主题地面
                            end -- 地面纹理分支
                            local roll = rand_int(1, 100) -- 掷值决定投放类型
                            if roll <= 46 then -- 树木比例提升，形成更强包裹
                                local tlist = reg.theme.trees -- 主题树列表
                                place_destructable(tlist[rand_int(1, #tlist)], dx, dy, false) -- 投放树木
                            else -- 投放装饰物
                                local dlist = reg.theme.deco -- 主题装饰列表
                                place_destructable(dlist[rand_int(1, #dlist)], dx, dy, false) -- 投放装饰
                            end -- 树木/装饰分支
                        end -- 道路避让
                    end -- 边界检查
                end -- 单聚落投放循环
                yield_check() -- 完成一个聚落后让渡
            end -- 聚落生成
        end
    end

    if rect then CJ.RemoveRect(rect) end
    -- 刷怪采样点收集：为每个“足够大且可达”的区域预采样3个可行走且不靠近道路的点
    for r = 0, rows - 1 do -- 遍历行
        for c = 0, cols - 1 do -- 遍历列
            local reg = regions[r][c] -- 当前区域
            reg.spawn = {} -- 初始化该区域的刷怪候选点列表
            local area = reg.w * reg.h -- 计算区域面积
            if area >= MIN_CELL_AREA and (reg.doors or 0) >= 1 then -- 过滤：面积足够且至少有一扇门（可达）
                local tries = 0 -- 初始化尝试计数
                while #reg.spawn < 3 and tries < 24 do -- 尝试采样至多24次，收集最多3个点
                    local px = rand_int(math.floor(reg.x + SPAWN_MARGIN), math.floor(reg.x + reg.w - SPAWN_MARGIN)) -- 在格子内随机x（留白）
                    local py = rand_int(math.floor(reg.y + SPAWN_MARGIN), math.floor(reg.y + reg.h - SPAWN_MARGIN)) -- 在格子内随机y（留白）
                    local near = near_road(px, py, 160) -- 判定是否靠近道路（半径160）
                    local blocked = CJ.IsTerrainPathable(px, py, CJ.PATHING_TYPE_WALKABILITY) -- 判定是否被行走性阻挡
                    if not near and not blocked then -- 同时满足“不靠近道路且可行走”
                        table.insert(reg.spawn, { x = px, y = py }) -- 记录为刷怪候选点
                    end
                    tries = tries + 1 -- 尝试计数+1
                end
            end
        end
        yield_check() -- 每行让渡
    end

    force_clear_roads() -- 最终清障：确保道路畅通（开放行走性并移除阻挡物）
    M.CreateSpawnArea(ROAD_TILE, 1536) -- 在可玩区域中心创建出生点方形地形与泉水（使用草地纹理）
    M._regions = regions -- 将生成完成的区域网格列表保存到模块字段，供外部查询与联动（刷怪模块）
    M._rows, M._cols = rows, cols -- 记录网格规模（供外部顺序稳定遍历使用）
    M._ready = true -- 标记地图生成已完成的就绪状态（供外部轮询等待）
    print("Map Generation Completed.")
end

-- ============================================================================
-- 模块接口
-- ============================================================================

function M.Init()
    local co = coroutine.create(creation_coroutine)
    local t = CJ.CreateTimer()
    CJ.TimerStart(t, 0.03, true, function()
        if coroutine.status(co) == "suspended" then
            local status, err = coroutine.resume(co)
            if not status then
                print("MapGen Error: " .. tostring(err))
                CJ.DestroyTimer(t)
            end
        else
            CJ.DestroyTimer(t)
        end
    end)
end

-- 同步初始化：在同一帧内完成生成（用于“进入游戏即见成品”的需求，可能导致长帧，请慎用）
function M.InitSync()
    local co = coroutine.create(creation_coroutine) -- 创建生成协程
    while coroutine.status(co) == "suspended" do -- 循环直到协程结束
        local ok, err = coroutine.resume(co) -- 推进一次协程
        if not ok then -- 若出错
            print("MapGen Error: " .. tostring(err)) -- 打印错误
            break -- 中止循环
        end
    end
end


-- 出生点：在可玩区域中心创建方形地形块并放置生命/魔法泉水
function M.CreateSpawnArea(tile, size) -- 定义导出函数：创建出生点区域（方形地形纹理+泉水）
    local rect, minx, miny, maxx, maxy = get_playable_rect() -- 读取可玩区域边界
    local W = maxx - minx -- 计算宽度
    local H = maxy - miny -- 计算高度
    local cx = minx + W * 0.5 -- 中心x
    local cy = miny + H * 0.5 -- 中心y
    local side = math.floor(size or 1536) -- 方形边长（默认1536码）
    local half = math.floor(side * 0.5) -- 半边长
    local t = tile or ROAD_TILE -- 使用草地纹理作为出生点底色（可传入覆盖）
    -- 铺设方形地形纹理
    for x = cx - half, cx + half, 32 do -- 横向步进32码进行铺设（加密以防止行走性漏网）
        for y = cy - half, cy + half, 32 do -- 纵向步进32码进行铺设
            CJ.SetTerrainType(x, y, t, -1, 1, 0) -- 设置地形为指定纹理
            CJ.SetTerrainPathable(x, y, CJ.PATHING_TYPE_WALKABILITY, true) -- 打开行走性：取消不可走标记
        end -- 结束纵向铺设
    end -- 结束横向铺设
    -- 清除出生点内的可破坏物，避免阻挡
    local r = CJ.Rect(cx - half, cy - half, cx + half, cy + half) -- 创建矩形区域用于枚举清理
    if CJ.EnumDestructablesInRect then -- 若支持枚举则执行
        CJ.EnumDestructablesInRect(r, nil, function() -- 在矩形内枚举
            local d = CJ.GetEnumDestructable() -- 读取被枚举到的可破坏物
            if d then CJ.RemoveDestructable(d) end -- 删除阻挡物
        end) -- 结束枚举
    end -- 结束接口存在判断
    CJ.RemoveRect(r) -- 释放矩形句柄
    -- 保留地形纹理，不放置泉水与其他装饰
    M.spawn_point = { x = cx, y = cy } -- 记录出生点中心，供外部调用
    local function carve(x1, y1, x2, y2)
        local xa = math.min(x1, x2)
        local xb = math.max(x1, x2)
        local ya = math.min(y1, y2)
        local yb = math.max(y1, y2)
            for x = xa, xb, 32 do
                for y = ya, yb, 32 do
                    CJ.SetTerrainType(x, y, t, -1, 1, 0)
                    CJ.SetTerrainPathable(x, y, CJ.PATHING_TYPE_WALKABILITY, true)
                end
            end
        local r2 = CJ.Rect(xa, ya, xb, yb)
        if CJ.EnumDestructablesInRect then
            CJ.EnumDestructablesInRect(r2, nil, function()
                local d2 = CJ.GetEnumDestructable()
                if d2 then CJ.RemoveDestructable(d2) end
            end)
        end
        CJ.RemoveRect(r2)
    end
    local gw = 256
    local len = 2048
    carve(cx - half - len, cy - gw, cx - half + gw, cy + gw)
    carve(cx + half - gw,  cy - gw, cx + half + len, cy + gw)
end -- 结束出生点创建函数

-- 朱砂矿区：为后续扩展预留接口（可放置矿脉与守护Boss）
function M.CreateZhushaMineArea(cx, cy, side, opts) -- 定义导出函数：创建朱砂矿区（方形地形+装饰），守护Boss后续调用
    local tile = (opts and opts.tile) or THEMES.volcanic.ground -- 默认使用火山/岩浆底色
    local size = math.floor(side or 1280) -- 方形边长（默认1280）
    local half = math.floor(size * 0.5) -- 半边长
    -- 铺设地形并清障
    for x = cx - half, cx + half, 64 do -- 横向铺设
        for y = cy - half, cy + half, 64 do -- 纵向铺设
            CJ.SetTerrainType(x, y, tile, -1, 1, 0) -- 设置矿区地形纹理
            CJ.SetTerrainPathable(x, y, CJ.PATHING_TYPE_WALKABILITY, true) -- 取消不可走标记，保持可行走
        end -- 结束纵向
    end -- 结束横向
    local r = CJ.Rect(cx - half, cy - half, cx + half, cy + half) -- 创建枚举矩形
    if CJ.EnumDestructablesInRect then -- 清障
        CJ.EnumDestructablesInRect(r, nil, function()
            local d = CJ.GetEnumDestructable()
            if d then CJ.RemoveDestructable(d) end
        end)
    end
    CJ.RemoveRect(r) -- 释放句柄
    -- 放置矿脉装饰（使用水晶与岩石）
    for i = 1, 18 do -- 放置18个矿物装饰
        local ox = rand_int(-half + 96, half - 96) -- x偏移
        local oy = rand_int(-half + 96, half - 96) -- y偏移
        local dx = cx + ox -- 目标x
        local dy = cy + oy -- 目标y
        local pick = (rand_int(1, 100) <= 60) and fourcc('IRcy') or fourcc('NRic') -- 选择冰晶/水晶可破坏物ID
        place_destructable(pick, dx, dy, false) -- 放置矿物装饰
    end -- 结束矿物放置
    -- 守护Boss留空：后续由怪物模块调用（MonsterSpawner.SpawnGuardianBoss）
end -- 结束矿区创建函数
return M
