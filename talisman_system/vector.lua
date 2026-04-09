-- ============================================================================
-- 符箓系统核心数学库 - 向量 (Vector2)
-- Talisman System Core Math Library
-- Author: Trae AI
-- Date: 2026-01-28
-- ============================================================================

local Vector2 = {}
Vector2.__index = Vector2

-- 构造函数
function Vector2.new(x, y)
    local v = { x = x or 0, y = y or 0 }
    setmetatable(v, Vector2)
    return v
end

-- 克隆
function Vector2:Clone()
    return Vector2.new(self.x, self.y)
end

-- 加法
function Vector2:Add(v)
    return Vector2.new(self.x + v.x, self.y + v.y)
end

-- 减法
function Vector2:Sub(v)
    return Vector2.new(self.x - v.x, self.y - v.y)
end

-- 乘法 (标量)
function Vector2:Mul(s)
    return Vector2.new(self.x * s, self.y * s)
end

-- 除法 (标量)
function Vector2:Div(s)
    if s == 0 then return Vector2.new(0, 0) end
    return Vector2.new(self.x / s, self.y / s)
end

-- 长度 (模)
function Vector2:Len()
    return math.sqrt(self.x * self.x + self.y * self.y)
end

-- 长度平方 (用于比较，避开开方)
function Vector2:LenSq()
    return self.x * self.x + self.y * self.y
end

-- 归一化
function Vector2:Normalize()
    local len = self:Len()
    if len > 0 then
        return Vector2.new(self.x / len, self.y / len)
    else
        return Vector2.new(0, 0)
    end
end

-- 距离
function Vector2:Distance(v)
    local dx = self.x - v.x
    local dy = self.y - v.y
    return math.sqrt(dx * dx + dy * dy)
end

-- 点积
function Vector2:Dot(v)
    return self.x * v.x + self.y * v.y
end

-- 格式化输出
function Vector2:__tostring()
    return string.format("(%.2f, %.2f)", self.x, self.y)
end

return Vector2
