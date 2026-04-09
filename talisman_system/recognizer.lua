-- ============================================================================
-- 符箓系统 - 核心识别算法模块
-- Talisman System - Pattern Recognition Algorithm
-- Author: Trae AI
-- Date: 2026-01-28
-- 
-- 算法原理：
-- 本模块采用基于点云匹配的几何识别算法 (类似于 $P Recognizer)。
-- 核心步骤如下：
-- 1. 重采样 (Resampling): 将原始笔触点集转换为固定数量(N=64)的等距点，消除绘制速度差异。
-- 2. 归一化 (Normalization): 
--    a. 缩放 (Scale): 将图形缩放到标准尺寸 (如 1.0 x 1.0)，消除大小差异。
--    b. 平移 (Translate): 将图形质心移动到原点 (0,0)，消除位置差异。
-- 3. 特征提取 (Feature Extraction): 生成特征向量（点云坐标序列）。
-- 4. 匹配 (Matching): 计算输入图形与模板库中所有图形的几何距离，寻找最小距离者。
-- 
-- 设计目标：
-- - 鲁棒性：对抖动、绘制速度、大小缩放具有高容错性。
-- - 扩展性：支持动态添加新符箓模板。
-- - 性能：Lua层纯数学计算，在War3中需注意计算量，N取64是一个平衡点。
-- ============================================================================

local Vector2 = require 'talisman_system.vector'

local Recognizer = {}

-- ============================================================================
-- 配置参数
-- ============================================================================
Recognizer.CONFIG = {
    NUM_POINTS = 64,        -- 重采样点数 (越高越精确，但计算越慢)
    SQUARE_SIZE = 1000.0,   -- 归一化后的标准尺寸
    MATCH_THRESHOLD = 0.5, -- 匹配通过的最低相似度 (0.0 - 1.0)
    USE_ROTATION_INVARIANT = false, -- 是否忽略旋转 (符箓通常讲究方向，建议false)
}

-- ============================================================================
-- 内部算法函数
-- ============================================================================

-- 1. 计算总路径长度
local function PathLength(points)
    local d = 0
    for i = 2, #points do
        d = d + points[i-1]:Distance(points[i])
    end
    return d
end

-- 2. 重采样 (Resample)
-- 将任意数量的点集转换为 N 个等距点
function Recognizer.Resample(points, n)
    if #points == 0 then return {} end
    if #points == 1 then 
        local res = {}
        for i=1, n do table.insert(res, points[1]:Clone()) end
        return res
    end

    local I = PathLength(points) / (n - 1)
    local D = 0
    local newPoints = { points[1]:Clone() }
    
    -- 深拷贝输入点集，避免修改原数据
    local rawPoints = {}
    for _, p in ipairs(points) do table.insert(rawPoints, p:Clone()) end
    
    local i = 2
    while i <= #rawPoints do
        local p1 = rawPoints[i-1]
        local p2 = rawPoints[i]
        local d = p1:Distance(p2)
        
        if (D + d) >= I then
            local qx = p1.x + ((I - D) / d) * (p2.x - p1.x)
            local qy = p1.y + ((I - D) / d) * (p2.y - p1.y)
            local q = Vector2.new(qx, qy)
            table.insert(newPoints, q)
            table.insert(rawPoints, i, q) -- 在i之前插入q
            D = 0
        else
            D = D + d
            i = i + 1
        end
    end
    
    -- 补齐点数 (因浮点误差可能少一个)
    while #newPoints < n do
        table.insert(newPoints, rawPoints[#rawPoints]:Clone())
    end
    
    return newPoints
end

-- 3. 计算质心 (Centroid)
local function Centroid(points)
    local x, y = 0, 0
    for _, p in ipairs(points) do
        x = x + p.x
        y = y + p.y
    end
    return Vector2.new(x / #points, y / #points)
end

-- 4. 旋转归一化 (RotateToZero) - 可选
-- 将第一个点旋转到 0 度角，实现旋转无关性
-- 符箓系统通常不需要这个，因为“倒着的火球术”可能无效
function Recognizer.RotateToZero(points)
    local c = Centroid(points)
    local first = points[1]
    local theta = math.atan(first.y - c.y, first.x - c.x)
    local newPoints = {}
    for _, p in ipairs(points) do
        local qx = (p.x - c.x) * math.cos(0 - theta) - (p.y - c.y) * math.sin(0 - theta) + c.x
        local qy = (p.x - c.x) * math.sin(0 - theta) + (p.y - c.y) * math.cos(0 - theta) + c.y
        table.insert(newPoints, Vector2.new(qx, qy))
    end
    return newPoints
end

-- 5. 缩放与平移 (ScaleToSquare & TranslateToOrigin)
-- 将图形缩放到标准盒子并移至原点
function Recognizer.ScaleAndTranslate(points, size)
    local minX, maxX = 999999, -999999
    local minY, maxY = 999999, -999999
    
    for _, p in ipairs(points) do
        if p.x < minX then minX = p.x end
        if p.x > maxX then maxX = p.x end
        if p.y < minY then minY = p.y end
        if p.y > maxY then maxY = p.y end
    end
    
    local width = maxX - minX
    local height = maxY - minY
    if width == 0 then width = 1 end -- 防止除零
    if height == 0 then height = 1 end
    
    local newPoints = {}
    for _, p in ipairs(points) do
        local qx = p.x * (size / width)
        local qy = p.y * (size / height)
        table.insert(newPoints, Vector2.new(qx, qy))
    end
    
    local c = Centroid(newPoints)
    local finalPoints = {}
    for _, p in ipairs(newPoints) do
        table.insert(finalPoints, Vector2.new(p.x - c.x, p.y - c.y))
    end
    
    return finalPoints
end

-- 6. 计算路径距离 (PathDistance)
-- 比较两个点集的平均距离
local function PathDistance(pts1, pts2)
    local d = 0
    local n = #pts1
    if #pts2 < n then n = #pts2 end -- 安全保护
    
    for i = 1, n do
        d = d + pts1[i]:Distance(pts2[i])
    end
    return d / n
end

-- ============================================================================
-- 公共 API
-- ============================================================================

-- 预处理输入笔触
-- @param strokes: 原始笔触列表 {{x,y}, {x,y}...}
-- @return: 归一化后的点云特征 (Point Cloud Feature)
function Recognizer.ProcessStrokes(strokes)
    -- 1. 展平所有笔画为一个点序列 (简单处理：按时间顺序连接)
    -- 这是一个简化策略，更高级的算法(Cloud Match)不依赖笔画顺序，
    -- 但对于符箓书写，假设玩家按一定顺序书写是合理的，或者我们仅关注最终几何形状。
    local points = {}
    for _, stroke in ipairs(strokes) do
        for _, node in ipairs(stroke) do
            -- 注意：这里输入的 node 是特效句柄或装饰物句柄
            -- 我们需要的是坐标。但在 talisman_draw 中，我们存储的是 handle。
            -- *必须修改 talisman_draw 以存储坐标*
            -- 暂时假设传入的是 {x=..., y=...} 格式的数据结构，需在 recorder 中转换
            if node.x and node.y then
                table.insert(points, Vector2.new(node.x, node.y))
            end
        end
    end
    
    if #points < 5 then return nil end -- 点太少无效

    -- 2. 执行流水线
    local resampled = Recognizer.Resample(points, Recognizer.CONFIG.NUM_POINTS)
    -- if Recognizer.CONFIG.USE_ROTATION_INVARIANT then
    --     resampled = Recognizer.RotateToZero(resampled)
    -- end
    local normalized = Recognizer.ScaleAndTranslate(resampled, Recognizer.CONFIG.SQUARE_SIZE)
    
    return normalized
end

-- 识别符箓
-- @param inputPoints: 经 ProcessStrokes 处理后的特征点集
-- @param templates: 模板数据库 (Table)
-- @return: bestMatchName, score (0.0 - 1.0)
function Recognizer.Recognize(inputPoints, templates)
    if not inputPoints then return nil, 0.0 end
    
    local bestDist = 99999999.0
    local bestTemplate = nil
    
    for _, tmpl in pairs(templates) do
        local dist = PathDistance(inputPoints, tmpl.points)
        if dist < bestDist then
            bestDist = dist
            bestTemplate = tmpl
        end
    end
    
    -- 将距离转换为相似度分数 (0~1)
    -- 距离越小分数越高。假设最大容忍距离为 SQUARE_SIZE * 0.5
    local maxDist = Recognizer.CONFIG.SQUARE_SIZE * 0.5
    local score = 1.0 - (bestDist / maxDist)
    if score < 0 then score = 0 end
    
    if score >= Recognizer.CONFIG.MATCH_THRESHOLD then
        return bestTemplate, score
    else
        return nil, score
    end
end

-- ============================================================================
-- 异步识别支持 (Async Recognition)
-- ============================================================================

-- 创建识别任务迭代器
-- @param inputPoints: 归一化输入点
-- @param templates: 模板库
-- @return: matcher state object
function Recognizer.CreateMatcher(inputPoints, templates)
    local keys = {}
    for id, _ in pairs(templates) do
        table.insert(keys, id)
    end
    
    return {
        inputPoints = inputPoints,
        templates = templates,
        keys = keys,
        total = #keys,
        current = 1,
        results = {}, -- { {template, score}, ... }
        is_done = false
    }
end

-- 执行一步识别
-- @param matcher: 由 CreateMatcher 返回的对象
-- @param steps: 本次执行多少个模板的比对
-- @return: is_finished (boolean)
function Recognizer.StepMatcher(matcher, steps)
    if matcher.is_done then return true end
    
    local maxDist = Recognizer.CONFIG.SQUARE_SIZE * 0.5
    local count = 0
    
    while count < steps and matcher.current <= matcher.total do
        local id = matcher.keys[matcher.current]
        local tmpl = matcher.templates[id]
        
        if tmpl and tmpl.points then
            local dist = PathDistance(matcher.inputPoints, tmpl.points)
            local score = 1.0 - (dist / maxDist)
            if score < 0 then score = 0 end
            
            -- 保存所有结果，后续排序
            table.insert(matcher.results, { template = tmpl, score = score })
        end
        
        matcher.current = matcher.current + 1
        count = count + 1
    end
    
    if matcher.current > matcher.total then
        matcher.is_done = true
        -- 排序结果 (分数高到低)
        table.sort(matcher.results, function(a, b) return a.score > b.score end)
        return true
    end
    
    return false
end

-- 获取最终结果 (前 N 个)
function Recognizer.GetResults(matcher, topN)
    local res = {}
    for i = 1, math.min(topN or 1, #matcher.results) do
        table.insert(res, matcher.results[i])
    end
    return res
end

-- 自创符箓生成（当识别未通过时使用）
-- 参数：strokes 为绘制过程的笔画数据列表，每个笔画是节点数组，节点含字段 x/y
-- 返回：包含 name（名称）、desc（描述）、quality（品质0~100）的表
function Recognizer.GenerateSelfCreatedTalisman(strokes)
    local total_points = 0 -- 记录总节点数（衡量绘制复杂度的一部分）
    local stroke_count = 0 -- 记录总笔画数（衡量绘制复杂度的另一部分）
    local minX, minY = 9999999.0, 9999999.0 -- 初始化包围盒最小坐标（用于计算覆盖面积）
    local maxX, maxY = -9999999.0, -9999999.0 -- 初始化包围盒最大坐标（用于计算覆盖面积）
    if type(strokes) == 'table' then -- 防御性校验：strokes 必须为表
        for _, stroke in ipairs(strokes) do -- 遍历每一笔
            stroke_count = stroke_count + 1 -- 累加笔画数量
            if type(stroke) == 'table' then -- 防御性校验：笔画必须为节点数组
                for _, node in ipairs(stroke) do -- 遍历笔画中的每个节点
                    if node and node.x and node.y then -- 防御性校验：节点需包含有效的x/y坐标
                        total_points = total_points + 1 -- 累加节点数量
                        if node.x < minX then minX = node.x end -- 更新包围盒最小X
                        if node.x > maxX then maxX = node.x end -- 更新包围盒最大X
                        if node.y < minY then minY = node.y end -- 更新包围盒最小Y
                        if node.y > maxY then maxY = node.y end -- 更新包围盒最大Y
                    end -- 结束节点有效性分支
                end -- 结束节点遍历
            end -- 结束笔画类型校验分支
        end -- 结束笔画遍历
    end -- 结束strokes类型校验分支
    local width = maxX - minX -- 计算横向覆盖范围
    local height = maxY - minY -- 计算纵向覆盖范围
    if width < 0 then width = 0 end -- 防御：宽度不为负
    if height < 0 then height = 0 end -- 防御：高度不为负
    local area = width * height -- 计算覆盖面积（用于衡量绘制规模）
    local complexity = total_points + stroke_count * 8 + math.sqrt(area) -- 复杂度度量：节点数 + 笔画权重 + 面积开方（平衡尺度）
    local quality = math.floor(50 + complexity / 20) -- 将复杂度映射到品质值（基础50，复杂度提升按比例折算）
    if quality < 50 then quality = 50 end -- 下限保护：最低50（避免画得很少品质过低影响体验）
    if quality > 95 then quality = 95 end -- 上限保护：最高95（保留极品空间给识别模板与符笔加成）
    return { -- 返回自创符箓的基本信息表
        name = "自创符箓", -- 名称字段：固定为“自创符箓”
        desc = "自创符箓：根据绘制复杂度估计品质，建议用于练习与试验", -- 描述字段：提示自创来源与品质估计方式
        quality = quality -- 品质字段：用于后续工厂计算完美度（再叠加符笔加成）
    } -- 结束返回表
end -- 结束GenerateSelfCreatedTalisman函数定义

return Recognizer
