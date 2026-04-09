local CJ = require 'jass.common' -- 引入JASS通用接口库（提供单位坐标/朝向/分组等原生函数）
local japi = nil -- 声明JAPI变量（扩展接口可选加载，避免在非Dz环境报错）
pcall(function() japi = require 'jass.japi' end) -- 安全尝试加载JAPI（若不可用则保持nil）
local Damage -- 声明伤害系统模块变量（稍后按路径尝试加载，失败则提供降级实现）
local Attr = nil -- 声明属性系统模块变量（用于实现被动词条的属性加成与撤销）
do -- 使用局部作用域块实现“多路径require与降级回退”逻辑
    local ok1, mod1 = pcall(require, 'damage_system') -- 优先尝试在根路径加载damage_system.lua（与attribute_system同级）
    if ok1 and mod1 then -- 若加载成功
        Damage = mod1 -- 记录为伤害系统模块
    else -- 若首选加载失败
        local ok2, mod2 = pcall(require, '符箓生存地图lua框架.damage_system') -- 回退尝试带目录前缀的路径（兼容不同工作目录）
        if ok2 and mod2 then -- 若回退加载成功
            Damage = mod2 -- 记录为伤害系统模块
        else -- 若两次加载均失败
            Damage = { -- 提供一个最小可用的降级实现，避免因缺库导致整局崩溃
                Deal = function(caster, target, base_damage, opts) -- 定义降级伤害接口，仅施加一次魔法伤害
                    if not caster or CJ.GetUnitTypeId(caster) == 0 then return false end -- 防御：施法者有效
                    if not target or CJ.GetUnitTypeId(target) == 0 then return false end -- 防御：目标有效
                    local dmg = tonumber(base_damage) or 0 -- 解析基础伤害为数值
                    if dmg <= 0 then return false end -- 非正伤害直接返回
                    CJ.UnitDamageTarget(caster, target, dmg, false, false, CJ.ATTACK_TYPE_MAGIC, CJ.DAMAGE_TYPE_MAGIC, CJ.WEAPON_TYPE_WHOKNOWS) -- 直接以“非攻击”魔法伤害施加到目标（避免与普攻叠加）
                    return true -- 返回执行成功
                end -- 结束降级Deal函数定义
            } -- 结束降级伤害系统表定义
        end -- 结束二次加载失败分支
    end -- 结束多路径require与降级回退作用域块
end -- 结束多路径require与降级回退作用域块

do -- 使用局部作用域块加载属性系统模块（带防御性回退）
    local okA, modA = pcall(require, 'attribute_system') -- 尝试在根路径加载属性系统模块
    if okA and modA then -- 若加载成功
        Attr = modA -- 记录为属性系统模块
    else -- 若首选加载失败
        local okB, modB = pcall(require, '符箓生存地图lua框架.attribute_system') -- 回退尝试带目录前缀路径
        if okB and modB then -- 若回退加载成功
            Attr = modB -- 记录为属性系统模块
        else -- 若两次加载均失败
            Attr = nil -- 保持为空（稍后在被动词条钩子中进行防御性判定）
        end -- 结束二次加载失败分支
    end -- 结束首选加载失败分支
end -- 结束属性系统加载作用域块

local M = {} -- 定义模块导出表（魔法效果库主表）

local Effects = {} -- 定义内部效果字典（key为效果ID字符串，value为效果定义表）

function M.register(def) -- 定义注册函数：用于登记一个效果定义（供工厂与技能系统读取）
    if not def or type(def) ~= 'table' then return end -- 防御性校验：入参必须为表
    if not def.id or def.id == '' then return end -- 防御性校验：效果定义必须提供唯一ID
    Effects[def.id] = def -- 将效果定义写入内部字典（ID -> 定义表）
end -- 结束注册函数定义

function M.get(id) -- 定义读取函数：按ID获取已注册的效果定义
    return id and Effects[id] or nil -- 若ID有效则返回对应定义，否则返回nil
end -- 结束读取函数定义

function M.list_ids(type_filter) -- 定义接口：枚举当前已注册的所有效果ID（可选按类型过滤）
    local out = {} -- 创建输出数组用于存放ID列表
    for eid, def in pairs(Effects) do -- 遍历内部效果字典（ID->定义表）
        if not type_filter or (def and def.type == type_filter) then -- 若未提供过滤或类型匹配则加入
            out[#out+1] = eid -- 追加该效果ID到输出数组尾部
        end -- 结束类型过滤分支
    end -- 结束字典遍历
    return out -- 返回ID数组（供工厂随机补词条使用）
end -- 结束list_ids接口定义

--============================================================
-- 被动效果工具：读取该效果在物品中的位置与对应的显示数值
--============================================================
local function _get_affix_index(item, eid) -- 定义内部函数：查找指定效果ID在物品“词条列表”中的位置索引
    local ItemRuntime = require 'item_runtime' -- 引入物品运行时数据模块（用于读取词条与显示数值）
    local affixes = ItemRuntime.Get(item, 'affixes') or {} -- 读取已激活的词条ID列表（一个词条即一个效果）
    for i = 1, #affixes do -- 遍历词条ID列表
        if affixes[i] == eid then -- 若该位置的效果ID与目标ID匹配
            return i -- 返回该位置索引（1基）
        end -- 结束匹配分支
    end -- 结束遍历
    return nil -- 未找到则返回nil（用于防御）
end -- 结束_get_affix_index函数定义

local function _get_affix_value(item, eid) -- 定义内部函数：读取该效果在物品上的“显示数值”（用于被动强度）
    local ItemRuntime = require 'item_runtime' -- 引入物品运行时数据模块（读取“按位置”的显示数值）
    local pvals = ItemRuntime.Get(item, 'power_values') or {} -- 读取“按位置”的独立显示数值列表（由工厂生成）
    local idx = _get_affix_index(item, eid) -- 查找该效果在词条列表中的位置索引
    local pv = (idx and pvals[idx]) or (ItemRuntime.Get(item, 'power_value') or 0) -- 读取该位置显示数值，若缺失则退回威力基准
    return math.floor(tonumber(pv) or 0) -- 返回向下取整的数值（防御性处理）
end -- 结束_get_affix_value函数定义

local function _source_key(item, eid) -- 定义内部函数：构造“来源键”（按物品实例与效果ID唯一标识）
    local hid = CJ.GetHandleId(item) -- 读取物品实例句柄ID（稳定一致）
    return string.format('talisman:%d:%s', hid, tostring(eid)) -- 构造来源字符串（talisman:句柄ID:效果ID）
end -- 结束_source_key函数定义

-- 为FourCC提供稳健的回退实现：优先使用CJ.UnitId；其次CJ.FourCC/_G.FourCC；最后用字节计算
local function _fourcc(s) -- 定义内部函数：解析四字符物编ID为整数（强健回退，避免返回0）
    if type(s) ~= 'string' or #s ~= 4 then return 0 end -- 防御：必须为长度4的字符串
    local b1, b2, b3, b4 = s:byte(1, 4) -- 读取四个字符的字节码（大端序）
    local id = b1 * 16777216 + b2 * 65536 + b3 * 256 + b4 -- 计算整数ID（按FourCC大端序）
    if id and id > 0 then return id end -- 若计算得到有效ID则直接返回
    local u = (CJ.UnitId and CJ.UnitId(s)) or 0 -- 尝试CJ.UnitId作为回退
    if u and u > 0 then return u end -- 若回退得到有效ID则返回
    local f1 = (type(CJ.FourCC) == 'function') and CJ.FourCC(s) or 0 -- 尝试CJ.FourCC
    if f1 and f1 > 0 then return f1 end -- 若有效则返回
    local f2 = (type(_G.FourCC) == 'function') and _G.FourCC(s) or 0 -- 尝试全局FourCC
    if f2 and f2 > 0 then return f2 end -- 若有效则返回
    return 0 -- 全部失败则返回0
end -- 结束_fourcc函数定义

local MJ01_ID = _fourcc('MJ01') -- 读取马甲单位的FourCC整数ID（物编ID“MJ01”，用于创建特效载体；带多级回退确保稳定）

local function calc_varied_damage(base) -- 定义工具函数：计算伤害值（移除波动，保持同步）
    local b = tonumber(base) or 0 -- 将入参基础伤害解析为数字（非法按0）
    return math.floor(b) -- 直接返回基础伤害（移除20%波动，确保稳定）
end -- 结束calc_varied_damage工具函数

local function spawn_dummy(owner, x, y) -- 定义工具函数：在坐标处创建马甲单位用于承载特效表现
    if MJ01_ID == 0 then return nil end -- 若无法解析到马甲ID则直接返回nil（兼容环境）
    local p = owner or CJ.Player(CJ.PLAYER_NEUTRAL_PASSIVE) -- 选择单位所属玩家（默认中立被动）
    local u = CJ.CreateUnit(p, MJ01_ID, x, y, 0) -- 在指定坐标创建马甲单位（朝向0度）
    if u and CJ.GetUnitTypeId(u) ~= 0 then -- 若创建成功且单位有效
        CJ.SetUnitOwner(u, CJ.Player(CJ.PLAYER_NEUTRAL_PASSIVE), true) -- 将马甲归属到中立被动（确保不参与战斗与控制）
        CJ.PauseUnit(u, true) -- 暂停马甲单位（防止AI或移动）
        CJ.SetUnitScale(u, 0.01, 0.01, 0.01) -- 将马甲单位缩放到极小（近似不可见），避免原生模型遮挡弹道特效
        CJ.SetUnitVertexColor(u, 255, 255, 255, 0) -- 将马甲单位顶点颜色的Alpha设为0（完全透明），进一步隐藏单位外观
        CJ.SetUnitPathing(u, false) -- 关闭单位寻路（避免弹道承载体与地形/碰撞产生不必要的移动偏差）
        return u -- 返回创建的马甲单位句柄（用于绑定特效）
    end -- 结束有效性分支
    return nil -- 创建失败或单位无效则返回nil（防御性回退）
end -- 结束spawn_dummy工具函数

--============================================================
-- 同步弹道系统：创建MJ01马甲承载特效，沿向量匀速飞行，命中后结算
--============================================================
local FRAME_PERIOD = 0.03125 -- 定义弹道计时器帧周期（秒），与引擎刻对齐，保证所有客户端一致执行
local DEFAULT_SPEED = 1000.0 -- 定义默认弹道速度（坐标/秒），在计时器中匀速推进，避免不同步
local DEFAULT_HIT_RADIUS = 64.0 -- 定义默认命中半径（坐标单位），当距离小于该值判定为命中

local function _atan2(y, x) -- 定义内部函数：兼容实现atan2（Lua 5.1无math.atan2，5.3的math.atan支持两参）
    if type(math.atan2) == 'function' then return math.atan2(y, x) end -- 若运行环境提供math.atan2则直接使用
    if type(math.atan) == 'function' then -- 若提供math.atan（可能支持两参数）
        local ok, res = pcall(math.atan, y, x) -- 安全尝试两参数调用（Lua 5.3可用）
        if ok and type(res) == 'number' then return res end -- 若调用成功返回结果
        if x == 0 then -- 若x为0避免除零
            return (y >= 0) and (math.pi / 2) or (-math.pi / 2) -- y>=0返回+90度弧度，否则-90度弧度
        end -- 结束x为0分支
        local a = math.atan(y / x) -- 计算基础角度（单参数版本）
        if x > 0 then return a end -- x>0时，a即为正确角度
        return (y >= 0) and (a + math.pi) or (a - math.pi) -- x<0时，根据y符号修正到正确象限
    end -- 结束math.atan存在分支
    return 0.0 -- 非预期环境回退返回0弧度
end -- 结束_atan2函数定义

local function _select_primary_target(caster, victim, forward_dist, search_radius) -- 定义内部函数：选择主要目标（受击优先，其次前方搜索）
    if not caster or CJ.GetUnitTypeId(caster) == 0 then return nil end -- 防御：施法者有效
    local owner = CJ.GetOwningPlayer(caster) -- 读取施法者所属玩家（用于敌我判定）
    if victim and CJ.GetUnitTypeId(victim) ~= 0 then -- 若传入了受击单位且有效
        local alive = (CJ.GetUnitState(victim, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 判定受击单位是否存活（生命值阈值）
        local enemy = CJ.IsUnitEnemy(victim, owner) -- 判定是否为敌对单位（联盟关系）
        local pid  = CJ.GetPlayerId(CJ.GetOwningPlayer(victim)) -- 读取受击单位所属玩家ID（识别中立阵营）
        local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 合并条件：敌对或中立阵营（覆盖中立被动等）
        if alive and hostile_or_neutral then return victim end -- 若满足条件则直接返回受击单位为主要目标
    end -- 结束“受击单位优先”分支
    local x = CJ.GetUnitX(caster) -- 读取施法者当前X坐标（用于计算前方搜索中心）
    local y = CJ.GetUnitY(caster) -- 读取施法者当前Y坐标（用于计算前方搜索中心）
    local facing = CJ.GetUnitFacing(caster) -- 读取施法者朝向（角度制，0~360）
    local rad = math.rad(facing) -- 将角度制转换为弧度制（便于cos/sin计算方向向量）
    local dx = math.cos(rad) -- 计算朝向的X分量（单位向量）
    local dy = math.sin(rad) -- 计算朝向的Y分量（单位向量）
    local cx = x + dx * (forward_dist or 700.0) -- 计算前方搜索中心X（默认700距离）
    local cy = y + dy * (forward_dist or 700.0) -- 计算前方搜索中心Y（默认700距离）
    local g = CJ.CreateGroup() -- 创建单位组句柄（用于在搜索圆内枚举候选单位）
    CJ.GroupEnumUnitsInRange(g, cx, cy, search_radius or 300.0, nil) -- 在搜索圆内枚举单位（不过滤，后续逐个判定）
    local target = nil -- 初始化返回的主要目标单位为nil
    while true do -- 开始遍历单位组（直到组为空）
        local u = CJ.FirstOfGroup(g) -- 读取单位组中的第一个单位（枚举指针）
        if not u then break end -- 若为空则结束遍历（枚举完成）
        CJ.GroupRemoveUnit(g, u) -- 将该单位从组中移除（推进枚举）
        local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 判定单位是否存活（生命值阈值）
        local enemy = CJ.IsUnitEnemy(u, owner) -- 判定该单位是否为施法者的敌对单位（联盟关系）
        local pid  = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 读取该单位所属玩家ID（用于识别中立阵营）
        local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 合并条件：敌对或中立阵营（覆盖中立被动等）
        if alive and hostile_or_neutral then target = u; break end -- 若满足条件则选为主要目标并跳出循环
    end -- 结束单位组遍历
    CJ.DestroyGroup(g) -- 销毁单位组句柄（释放原生资源，防止句柄泄漏）
    return target -- 返回选择到的主要目标（可能为nil）
end -- 结束_select_primary_target函数定义

local EFFECT_MODELS = { -- 定义主动效果到“弹道/尾迹/命中”模型的映射（使用特效路径列表.txt中的华丽模型）
    FIREBALL = { missile = 'effect\\Fireball Major.mdx', trail = 'effect\\BurningMandala.mdx', impact = 'effect\\ExplosionBig.mdx' }, -- 火球术：烈焰火球+燃烧曼陀罗尾迹+大爆炸命中
    THUNDER_STRIKE = { missile = 'effect\\LightningBallTail.mdx', trail = 'effect\\LightningWave.mdx', impact = 'effect\\LightningBoom.mdx' }, -- 雷击术：球形闪电+雷电波纹+雷鸣爆裂
    FROST_SPIKE = { missile = 'effect\\IceboundSting.mdx', trail = 'effect\\FrostAura.mdx', impact = 'effect\\IceSlam.mdx' }, -- 寒霜冰矛：冰刺+冰霜光环+冰霜重击
    POISON_DART = { missile = 'effect\\PoisonStream.mdx', trail = 'effect\\VenomousGaleV2.mdx', impact = 'effect\\PoisonSpit.mdx' }, -- 毒镖：剧毒流+毒风尾迹+毒液溅射
    ACID_SPRAY = { missile = 'effect\\BreathOfAcidMissile.mdx', trail = 'effect\\CloudOfFog.mdx', impact = 'effect\\HydraCorrosiveGroundEffectV054.mdx' }, -- 酸液喷射：酸性吐息+毒雾+酸性腐蚀
    ARCANE_NOVA = { missile = 'effect\\ArcaneGlaive_2.mdx', trail = 'effect\\ArcaneAura.mdx', impact = 'effect\\Arcane Nova.mdx' }, -- 奥术新星：奥术战刃+奥术光环+奥术新星爆发
    SHADOW_SLASH = { missile = 'effect\\Shadow_Strikes_State_Hand.mdx', trail = 'effect\\SinisterAura.mdx', impact = 'effect\\ShadowAssault.mdx' }, -- 暗影斩：暗影突袭手+邪恶光环+暗影冲击
    HOLY_SMITE = { missile = 'effect\\HolyStoneMissile.mdx', trail = 'effect\\HolyAurora.mdx', impact = 'effect\\HolyHit.mdx' }, -- 神圣惩击：神圣之石+神圣极光+神圣打击
    WIND_CUTTER = { missile = 'effect\\WindMissle.mdx', trail = 'effect\\BlazingWind.mdx', impact = 'effect\\Hurricanwave.mdx' }, -- 风切：风之矢+烈风+飓风波
    EARTH_SHOCK = { missile = 'effect\\MoltenBoulderV4.MDX', trail = 'effect\\EarthTornado.mdx', impact = 'effect\\EarthDetonation.mdx' }, -- 地震冲击：熔岩巨石+大地龙卷+大地震颤
    MAGMA_ERUPTION = { missile = 'effect\\FireStone.mdx', trail = 'effect\\FlameBomb.mdx', impact = 'effect\\VolcanoShieldTarget.mdx' }, -- 熔岩喷涌：火焰石+烈焰炸弹+火山护盾
    ICE_RING = { missile = 'effect\\FrostArrowDefrosted.mdx', trail = 'effect\\FreezingRing.mdx', impact = 'effect\\IceNova.mdx' }, -- 寒冰光环：解冻霜箭+冰冻之环+冰霜新星
    CHAIN_LIGHTNING = { missile = 'effect\\GreatLightning.mdx', trail = 'effect\\OrbOfLightning.mdx', impact = 'effect\\LightningWrath.mdx' }, -- 连锁闪电：强力闪电+闪电球+闪电之怒
    CELESTIAL_RAY = { missile = 'effect\\LaserCannon.mdx', trail = 'effect\\StarAura.mdx', impact = 'effect\\StarBurst.mdx' }, -- 天光：激光加农+星光光环+星辰爆裂
    DARK_BOLT = { missile = 'effect\\Voidbolt Major.mdx', trail = 'effect\\DarknessAura.mdx', impact = 'effect\\DarkNova.mdx' }, -- 暗黑魔弹：虚空魔弹+黑暗光环+黑暗新星
    STORM_CUT = { missile = 'effect\\Bladestorm_SwordEffect.mdx', trail = 'effect\\CycloneShield.mdx', impact = 'effect\\BladeShockwave.mdx' }, -- 风暴斩：剑刃风暴+旋风盾+剑刃冲击
    SPIRIT_FLAME = { missile = 'effect\\Spirit Orb.mdx', trail = 'effect\\IgnisAura.mdx', impact = 'effect\\Holy_Fire_Slam.mdx' }, -- 灵焰：灵魂法球+火焰光环+圣火重击
    METEOR_DROP = { missile = 'effect\\MeteorStrike.mdx', trail = 'effect\\FireTornado.mdx', impact = 'effect\\MeteorTarget.mdx' }, -- 陨石术：陨石冲击+火焰龙卷+陨石落点
    VOID_PULSE = { missile = 'effect\\Void Crescent Tailed.mdx', trail = 'effect\\Voidwalker_Aura.mdx', impact = 'effect\\Voidball Major.mdx' }, -- 虚空脉冲：虚空新月+虚空行者光环+虚空法球
    PHOENIX_FIRE = { missile = 'effect\\PhoenixAttack.mdx', trail = 'effect\\Incendiary Bullet Red.mdx', impact = 'effect\\Fire Crescent Tailed.mdx' }, -- 凤凰火：凤凰攻击+赤红燃烧弹+火焰新月
} -- 结束EFFECT_MODELS映射表定义

local function launch_projectile(caster, item, eid, target, power, cfg) -- 定义核心函数：创建弹道并在命中后执行伤害与附加逻辑
    if not caster or CJ.GetUnitTypeId(caster) == 0 then return false end -- 防御：施法者必须有效
    if not target or CJ.GetUnitTypeId(target) == 0 then return false end -- 防御：目标必须有效
    local sx, sy = CJ.GetUnitX(caster), CJ.GetUnitY(caster) -- 读取弹道起点（施法者当前位置）
    local owner = CJ.GetOwningPlayer(caster) -- 读取施法者所属玩家（用于马甲归属）
    local dummy = spawn_dummy(owner, sx, sy) -- 在起点创建MJ01马甲单位承载弹道特效（同步创建）
    if not dummy or CJ.GetUnitTypeId(dummy) == 0 then -- 若创建失败或单位无效
        print(string.format("【弹道】MJ01创建失败，raw='%s' id=%d", tostring(eid), tonumber(MJ01_ID or 0))) -- 中文调试：提示马甲创建失败
        return false -- 直接返回失败
    end -- 结束防御分支
    local speed = tonumber(cfg and cfg.speed) or DEFAULT_SPEED -- 解析弹道速度（若未提供则使用默认值）
    local hit_r = tonumber(cfg and cfg.hit_radius) or DEFAULT_HIT_RADIUS -- 解析命中半径（若未提供则使用默认值）
    local model = cfg and cfg.model or (EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile) or 'effect\\Fireball Major.mdx' -- 解析弹道模型路径（优先映射表）
    local trail = cfg and cfg.trail_model or (EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail) or nil -- 解析尾迹模型路径（可选）
    local impact = cfg and cfg.impact_model or (EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact) or nil -- 解析命中模型路径（可选）
    local fx_missile = CJ.AddSpecialEffectTarget(model, dummy, 'origin') -- 在马甲单位上绑定弹道特效（全员可见，同步创建）
    local fx_trail = trail and CJ.AddSpecialEffectTarget(trail, dummy, 'origin') or nil -- 若配置了尾迹则在马甲单位上绑定尾迹特效
    local time_elapsed = 0.0 -- 初始化弹道累计时间（秒），用于灵动飞行的正弦偏移与加速/减速插值
    local itx, ity = CJ.GetUnitX(target), CJ.GetUnitY(target) -- 读取目标初始坐标（用于估算初始距离）
    local idx, idy = itx - sx, ity - sy -- 计算起点到目标的初始位移向量
    local init_dist = math.sqrt(math.max(1e-6, idx * idx + idy * idy)) -- 计算初始距离（用于插值与衰减）
    local t = CJ.CreateTimer() -- 创建循环计时器用于推进弹道（同步计时器）
    CJ.TimerStart(t, FRAME_PERIOD, true, function() -- 启动循环计时器（每帧推进一次）
        if not target or CJ.GetUnitTypeId(target) == 0 then -- 若目标失效（死亡或移除）
            if fx_missile then CJ.DestroyEffect(fx_missile) end -- 销毁弹道特效句柄（释放资源）
            if fx_trail then CJ.DestroyEffect(fx_trail) end -- 销毁尾迹特效句柄（释放资源）
            CJ.RemoveUnit(dummy) -- 移除马甲单位（释放原生句柄）
            CJ.DestroyTimer(t) -- 销毁计时器（结束推进）
            return -- 退出计时器回调
        end -- 结束目标有效性分支
        local cx, cy = CJ.GetUnitX(dummy), CJ.GetUnitY(dummy) -- 读取当前弹道载体坐标（马甲单位位置）
        local tx, ty = CJ.GetUnitX(target), CJ.GetUnitY(target) -- 读取目标当前坐标（追踪移动目标）
        local vx, vy = tx - cx, ty - cy -- 计算指向目标的位移向量（当前帧）
        local dist = math.sqrt(math.max(1e-6, vx * vx + vy * vy)) -- 计算当前距离（避免除零）
        if dist <= hit_r then -- 若当前距离小于命中半径，则判定为命中
            if impact then -- 若设置了命中表现模型
                local hfx = CJ.AddSpecialEffectTarget(impact, target, 'origin') -- 在目标单位处播放命中表现特效（绑定到原点）
                CJ.DestroyEffect(hfx) -- 销毁命中表现特效句柄（引擎显示后自动回收）
            end -- 结束命中表现分支
            if type(cfg and cfg.on_arrive) == 'function' then -- 若提供了命中回调函数
                pcall(cfg.on_arrive, caster, item, power, target) -- 安全调用命中回调（执行伤害与附加逻辑），保持同步路径
                print(string.format("【弹道】命中已结算：eid=%s 目标句柄=%d", tostring(eid), CJ.GetHandleId(target))) -- 中文调试：命中已结算
            end -- 结束命中回调分支
            if fx_missile then CJ.DestroyEffect(fx_missile) end -- 销毁弹道特效句柄（释放资源）
            if fx_trail then CJ.DestroyEffect(fx_trail) end -- 销毁尾迹特效句柄（释放资源）
            CJ.RemoveUnit(dummy) -- 移除马甲单位（释放原生句柄）
            CJ.DestroyTimer(t) -- 销毁计时器（结束推进）
            return -- 退出计时器回调
        end -- 结束命中判定分支
        time_elapsed = time_elapsed + FRAME_PERIOD -- 累加弹道累计时间（秒），用于灵动飞行的正弦偏移与插值
        local progress = 1.0 - math.min(1.0, dist / init_dist) -- 估算推进进度（0=刚起飞，1=接近命中），基于当前距离与初始距离
        local ease_in = tonumber(cfg and cfg.ease_in) or 0.20 -- 设定“加速起步区间”占比（默认20%全程）
        local ease_out = tonumber(cfg and cfg.ease_out) or 0.25 -- 设定“减速收尾区间”占比（默认25%全程）
        local ease_factor = 1.0 -- 初始化速度插值因子（1.0=匀速）
        if progress < ease_in then -- 若处于起步阶段，则缓慢加速
            local k = progress / math.max(1e-6, ease_in) -- 计算起步阶段归一化进度k∈[0,1]
            ease_factor = 0.35 + 0.65 * k -- 插值速度因子（从0.35线性增至1.0）
        elseif progress > 1.0 - ease_out then -- 若处于收尾阶段，则逐步减速
            local k = (1.0 - progress) / math.max(1e-6, ease_out) -- 计算收尾阶段归一化进度k∈[0,1]
            ease_factor = 0.35 + 0.65 * k -- 插值速度因子（从1.0线性降至0.35）
        end -- 结束插值速度分支
        local step = speed * ease_factor * FRAME_PERIOD -- 计算当前帧位移步长（应用加速/减速插值）
        local nx = cx + vx / dist * step -- 计算下一帧基础X坐标（沿单位向量推进）
        local ny = cy + vy / dist * step -- 计算下一帧基础Y坐标（沿单位向量推进）
        local osc_amp = tonumber(cfg and cfg.osc_amp) or 48.0 -- 设定横向“灵动偏移”的振幅（默认48坐标单位）
        local osc_freq = tonumber(cfg and cfg.osc_freq) or 7.0 -- 设定“灵动偏移”的振荡频率（默认7Hz）
        local osc_decay = tonumber(cfg and cfg.osc_decay) or 0.80 -- 设定“灵动偏移”的衰减因子（默认0.80，随进度衰减）
        local nxn, nyn = vx / dist, vy / dist -- 计算当前指向的单位向量（用于求垂直向量）
        local px, py = -nyn, nxn -- 计算与指向向量垂直的单位向量（用于横向偏移）
        local osc = osc_amp * math.sin(time_elapsed * osc_freq * 6.283185307179586) * (osc_decay ^ (progress * 5.0)) -- 计算横向正弦偏移量（含随进度的指数衰减）
        nx = nx + px * osc -- 在X坐标上叠加横向灵动偏移
        ny = ny + py * osc -- 在Y坐标上叠加横向灵动偏移
        CJ.SetUnitX(dummy, nx) -- 设置马甲单位的X坐标为下一帧位置（推进弹道）
        CJ.SetUnitY(dummy, ny) -- 设置马甲单位的Y坐标为下一帧位置（推进弹道）
        local deg = math.deg(_atan2(vy, vx)) -- 计算弹道朝向角度（兼容环境，弧度转度）
        if deg < 0 then deg = deg + 360 end -- 将角度标准化到非负区间
        deg = deg % 360 -- 角度取模到[0,360)
        CJ.SetUnitFacing(dummy, deg) -- 设置马甲单位朝向（使弹道特效指向飞行方向）
    end) -- 结束计时器回调绑定
    return true -- 返回启动成功（供调用者判断）
end -- 结束launch_projectile函数定义


local StatusTimers = {} -- 定义状态定时器运行时表（key="来源键:目标句柄"，value=计时器），用于非叠加状态的续期管理

local function _status_key(item, eid, target) -- 定义工具函数：构造“状态键”（区分同一效果在不同目标上的应用）
    return string.format('%s:%d', _source_key(item, eid), CJ.GetHandleId(target)) -- 组合“来源键+目标句柄ID”作为唯一键
end -- 结束_status_key工具函数

local function apply_slow_nonstack(attacker, item, eid, target, percent, duration_sec) -- 定义工具函数：应用“非叠加减速”，仅刷新持续时间
    if not Attr or not target or CJ.GetUnitTypeId(target) == 0 then return end -- 防御：属性系统与目标有效
    local base = Attr.get_default_move_speed(target) -- 读取目标默认移速作为基准（同步一致）
    local delta = -math.floor(base * (math.max(0, math.min(100, tonumber(percent) or 0)) / 100.0)) -- 计算负向移速增量（裁剪0~100%并向下取整）
    local key = _status_key(item, eid, target) -- 构造唯一状态键（来源+目标）
    Attr.set_move_speed_delta_by_source(target, key, delta) -- 按来源写入移速增量（非叠加，重复调用将覆盖同一来源值）
    local fx = CJ.AddSpecialEffectTarget('Abilities\\Spells\\Orc\\Purge\\PurgeBuffTarget.mdl', target, 'origin') -- 在目标处添加“净化特效”以模拟麻痹表现
    CJ.DestroyEffect(fx) -- 立即销毁特效句柄（引擎保留短暂显示）
    local old = StatusTimers[key] -- 读取此前为该状态键注册的计时器（若存在）
    if old then CJ.DestroyTimer(old) end -- 若有旧计时器则销毁（避免旧计时器先结束导致提前移除减速）
    local t = CJ.CreateTimer() -- 创建一次性计时器用于在持续时间结束后撤销减速
    StatusTimers[key] = t -- 将计时器写入运行时表（便于重入时刷新）
    CJ.TimerStart(t, duration_sec, false, function() -- 启动一次性计时器（false=非循环）
        Attr.set_move_speed_delta_by_source(target, key, 0) -- 在持续时间结束时将该来源的移速增量置零（撤销减速）
        StatusTimers[key] = nil -- 从运行时表移除该计时器记录（清理状态）
        CJ.DestroyTimer(t) -- 销毁计时器句柄（释放原生资源）
    end) -- 结束计时器启动
end -- 结束apply_slow_nonstack工具函数

local function apply_dot_nonstack(attacker, item, eid, target, tick_amount, period_sec, duration_sec, buff_model) -- 定义工具函数：应用“非叠加持续伤害”，仅刷新持续时间与重新计时
    if not target or CJ.GetUnitTypeId(target) == 0 then return end -- 防御：目标必须有效
    local amount = math.max(0, math.floor(tonumber(tick_amount) or 0)) -- 解析每跳伤害为非负整数
    local period = math.max(0.10, tonumber(period_sec) or 1.0) -- 解析跳间隔秒数（下限0.10秒，避免过密）
    local dur = math.max(period, tonumber(duration_sec) or period) -- 解析总持续秒数（至少一个周期）
    local key = _status_key(item, eid, target) -- 构造唯一状态键（来源+目标）
    local old = StatusTimers[key] -- 读取旧计时器（若存在）
    if old then CJ.DestroyTimer(old) end -- 若存在则销毁旧计时器（实现“非叠加但续期”）
    if buff_model and buff_model ~= '' then -- 若提供了表现模型路径
        local fx = CJ.AddSpecialEffectTarget(buff_model, target, 'origin') -- 在目标处播放一次表现特效（提示中毒/灼烧）
        CJ.DestroyEffect(fx) -- 立即销毁特效句柄（引擎显示后自动回收）
    end -- 结束表现分支
    local t = CJ.CreateTimer() -- 创建循环计时器（用于按周期施加持续伤害）
    StatusTimers[key] = t -- 写入运行时表（用于后续刷新与撤销）
    local max_ticks = math.max(1, math.floor(dur / period + 0.5)) -- 计算最大跳数（四舍五入）
    local count = 0 -- 初始化已执行跳数
    CJ.TimerStart(t, period, true, function() -- 启动循环计时器（true=循环）
        count = count + 1 -- 累加跳数
        Damage.Deal(attacker, target, amount, { kind = 'magic', mult = 1.0 }) -- 每跳造成一次魔法伤害（统一走伤害系统）
        if count >= max_ticks then -- 若达到最大跳数
            StatusTimers[key] = nil -- 从运行时表移除计时器记录
            CJ.DestroyTimer(t) -- 销毁计时器句柄（释放原生资源）
        end -- 结束最大跳数判断
    end) -- 结束循环计时器启动
end -- 结束apply_dot_nonstack工具函数

--============================================================
-- 主动效果：统一“弹道命中后伤害”版本实现（不改变注册ID与消耗逻辑）
--============================================================

local function script_fireball_proj(caster, item, power, victim) -- 定义弹道版“火球术”：飞向目标后在其周围造成范围伤害
    local eid = 'FIREBALL' -- 效果ID：火球术
    local target = _select_primary_target(caster, victim, 700.0, 300.0) -- 选择主要目标：优先受击者，否则前方搜索（700距离/300半径）
    if not target then return false end -- 防御：无目标直接失败
    local hit_aoe = 250.0 -- 命中后范围伤害半径：250
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：大型火球+风焰尾迹+爆燃命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型路径
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型路径
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型路径
        hit_radius = 64.0, -- 命中判定半径
        speed = 1000.0, -- 弹道速度
        on_arrive = function(c, it, p, tgt) -- 命中回调：范围伤害与命中特效
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取目标坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact or 'effect\\FlameBomb.mdx', x, y) -- 在命中点播放爆燃特效
            CJ.DestroyEffect(eff) -- 销毁命中特效句柄
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, hit_aoe, nil) -- 枚举范围内单位
            local owner = CJ.GetOwningPlayer(c) -- 读取施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 读取首个单位
                if not u then break end -- 枚举结束
                CJ.GroupRemoveUnit(g, u) -- 移除当前单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活判定
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对判定
                local pid  = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌对或中立
                if alive and hostile_or_neutral then -- 满足条件则结算伤害
                    local dmg = calc_varied_damage(tonumber(p) or 0) -- 计算伤害（±20%波动）
                    Damage.Deal(c, u, dmg, { kind = 'magic', mult = 1.0 }) -- 施加魔法伤害
                    local hit2 = CJ.AddSpecialEffectTarget('Abilities\\Spells\\Human\\FlameStrike\\FlameStrikeEmbers.mdl', u, 'origin') -- 播放命中特效（飞屑）
                    CJ.DestroyEffect(hit2) -- 销毁命中特效句柄
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_fireball_proj函数定义

local function script_thunder_strike_proj(caster, item, power, victim) -- 定义弹道版“雷击”：飞向目标后单体伤害并减速
    local eid = 'THUNDER_STRIKE' -- 效果ID：雷击
    local target = _select_primary_target(caster, victim, 700.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：巨大雷光+蓝色波纹尾迹+电爆命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型路径
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型路径
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型路径
        hit_radius = 72.0, -- 命中判定半径：略宽
        speed = 1100.0, -- 弹道速度：偏快
        on_arrive = function(c, it, p, tgt) -- 命中回调：单体伤害与非叠加减速
            local dmg = calc_varied_damage(tonumber(p) or 0) -- 计算伤害（±20%波动）
            Damage.Deal(c, tgt, dmg, { kind = 'magic', mult = 1.0 }) -- 施加魔法伤害
            apply_slow_nonstack(c, it, eid, tgt, 25, 3.0) -- 应用减速：25% 持续3秒（非叠加，只续期）
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_thunder_strike_proj函数定义

local function script_frost_spike_proj(caster, item, power, victim) -- 定义弹道版“寒霜冰矛”：命中后伤害并强力减速
    local eid = 'FROST_SPIKE' -- 效果ID：寒霜冰矛
    local target = _select_primary_target(caster, victim, 500.0, 250.0) -- 选择主要目标：短距偏窄搜索
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：冰矛+冰环尾迹+冰爆命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型路径
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型路径
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型路径
        hit_radius = 64.0, -- 命中判定半径
        speed = 950.0, -- 弹道速度：略慢以体现冰重感
        on_arrive = function(c, it, p, tgt) -- 命中回调：单体伤害与强力减速
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加魔法伤害
            apply_slow_nonstack(c, it, eid, tgt, 35, 2.5) -- 应用减速：35% 持续2.5秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_frost_spike_proj函数定义

local function script_poison_dart_proj(caster, item, power, victim) -- 定义弹道版“剧毒镖”：命中后直伤+中毒DOT
    local eid = 'POISON_DART' -- 效果ID：剧毒镖
    local target = _select_primary_target(caster, victim, 550.0, 300.0) -- 选择主要目标：中距搜索
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：酸息弹道+绿环尾迹+腐蚀命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型路径
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型路径
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型路径
        hit_radius = 48.0, -- 命中判定半径：更精确
        speed = 1000.0, -- 弹道速度
        on_arrive = function(c, it, p, tgt) -- 命中回调：直伤+DOT
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加一次魔法伤害
            local tick = math.max(1, math.floor((tonumber(p) or 0) * 0.25)) -- 计算每秒持续伤害（25%）
            apply_dot_nonstack(c, it, eid, tgt, tick, 1.0, 4.0, EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact) -- 应用中毒持续伤害：4秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_poison_dart_proj函数定义

local function script_acid_spray_proj(caster, item, power, victim) -- 定义弹道版“酸液喷洒”：命中后直伤+护甲降低
    local eid = 'ACID_SPRAY' -- 效果ID：酸液喷洒
    local target = _select_primary_target(caster, victim, 500.0, 250.0) -- 选择主要目标：短距搜索
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：九头蛇酸喷+绿环尾迹+地面腐蚀
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型路径
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型路径
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型路径
        hit_radius = 56.0, -- 命中判定半径
        speed = 900.0, -- 弹道速度：略慢
        on_arrive = function(c, it, p, tgt) -- 命中回调：直伤+护甲降低
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
            apply_armor_down_nonstack(c, it, eid, tgt, 3, 6.0) -- 护甲降低：-3点 持续6秒（非叠加）
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_acid_spray_proj函数定义

local function script_arcane_nova_proj(caster, item, power, victim) -- 定义弹道版“奥术新星”：命中后以目标为中心的范围伤害
    local eid = 'ARCANE_NOVA' -- 效果ID：奥术新星
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    local r = 300.0 -- 新星爆发半径
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：奥术飞刃+光环尾迹+新星命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：范围伤害
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取目标坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 播放新星中心特效
            CJ.DestroyEffect(eff) -- 销毁特效句柄
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, r, nil) -- 枚举范围内单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                if alive and hostile_or_neutral then -- 满足条件则结算
                    Damage.Deal(c, u, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
                    local h = CJ.AddSpecialEffectTarget(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, u, 'origin') -- 每个命中目标播放环辉特效
                    CJ.DestroyEffect(h) -- 销毁特效句柄
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_arcane_nova_proj函数定义

local function script_shadow_slash_proj(caster, item, power, victim) -- 定义弹道版“暗影斩”：命中后直伤+短缓速
    local eid = 'SHADOW_SLASH' -- 效果ID：暗影斩
    local target = _select_primary_target(caster, victim, 500.0, 250.0) -- 选择主要目标：近前搜索
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：暗影漩涡+暗黑光环尾迹+暗爆命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1050.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：伤害+短缓速
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
            apply_slow_nonstack(c, it, eid, tgt, 20, 2.0) -- 应用减速：20% 持续2秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_shadow_slash_proj函数定义

local function script_holy_smite_proj(caster, item, power, victim) -- 定义弹道版“圣光制裁”：命中后直伤
    local eid = 'HOLY_SMITE' -- 效果ID：圣光制裁
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：圣石+圣光尾迹+圣击命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：直伤
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_holy_smite_proj函数定义

local function script_wind_cutter_proj(caster, item, power, victim) -- 定义弹道版“风刃”：命中后直伤+概率二段斩
    local eid = 'WIND_CUTTER' -- 效果ID：风刃
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：刀锋冲击波+剑风尾迹+刀浪命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1050.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：伤害并判定二段斩
            local dmg = calc_varied_damage(p) -- 计算首段伤害
            Damage.Deal(c, tgt, dmg, { kind = 'magic', mult = 1.0 }) -- 施加首段伤害
            local roll = CJ.GetRandomInt and CJ.GetRandomInt(1, 100) or 50 -- 同步掷点（1~100）
            if roll <= 30 then -- 30%概率触发二段斩
                local extra = math.floor((tonumber(p) or 0) * 0.5) -- 二段伤害：50%
                Damage.Deal(c, tgt, extra, { kind = 'magic', mult = 1.0 }) -- 施加二段伤害
                local fx2 = CJ.AddSpecialEffectTarget(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, tgt, 'origin') -- 播放二段命中特效
                CJ.DestroyEffect(fx2) -- 销毁特效句柄
            end -- 结束二段分支
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_wind_cutter_proj函数定义

local function script_earth_shock_proj(caster, item, power, victim) -- 定义弹道版“地震冲击”：命中后以目标为中心小范围伤害+短缓速
    local eid = 'EARTH_SHOCK' -- 效果ID：地震冲击
    local target = _select_primary_target(caster, victim, 500.0, 280.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    local r = 250.0 -- 小范围半径
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：大地龙卷+兽人光环尾迹+地震新星命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 950.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：范围伤害+短缓速
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取目标坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 播放地震涟漪特效
            CJ.DestroyEffect(eff) -- 销毁特效
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, r, nil) -- 枚举单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                if alive and hostile_or_neutral then -- 满足条件则结算
                    Damage.Deal(c, u, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
                    apply_slow_nonstack(c, it, eid, u, 15, 1.5) -- 应用短缓速：15% 持续1.5秒
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_earth_shock_proj函数定义

local function script_magma_eruption_proj(caster, item, power, victim) -- 定义弹道版“熔岩喷涌”：命中后直伤+短周期DOT
    local eid = 'MAGMA_ERUPTION' -- 效果ID：熔岩喷涌
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：火焰炸弹+火浪尾迹+火踏命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：直伤+DOT
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加首段伤害
            local tick = math.max(1, math.floor((tonumber(p) or 0) * 0.30)) -- 计算每跳伤害：30%
            apply_dot_nonstack(c, it, eid, tgt, tick, 0.5, 3.0, EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact) -- 应用持续跳伤：0.5秒一跳 持续3秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_magma_eruption_proj函数定义

local function script_ice_ring_proj(caster, item, power, victim) -- 定义弹道版“寒冰光环”：命中后以目标为中心范围伤害+减速
    local eid = 'ICE_RING' -- 效果ID：寒冰光环
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    local r = 400.0 -- 范围半径
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：霜箭+冰环尾迹+冰环命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 950.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：范围伤害+减速
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取目标坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 播放冰环特效
            CJ.DestroyEffect(eff) -- 销毁特效
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, r, nil) -- 枚举单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                if alive and hostile_or_neutral then -- 满足条件结算
                    Damage.Deal(c, u, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
                    apply_slow_nonstack(c, it, eid, u, 25, 2.0) -- 应用减速：25% 持续2秒
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_ice_ring_proj函数定义

local function script_chain_lightning_proj(caster, item, power, victim) -- 定义弹道版“闪电链”：命中后启动连跳伤害
    local eid = 'CHAIN_LIGHTNING' -- 效果ID：闪电链
    local first = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择首个受击者
    if not first then return false end -- 无首个受击者则失败
    local max_bounce = 3 -- 最大跳跃次数
    local decay = 0.80 -- 每次跳跃伤害衰减比例
    local bounce_range = 500.0 -- 跳跃搜索半径
    local delay = 0.20 -- 每次跳跃内部延迟（秒）
    return launch_projectile(caster, item, eid, first, power, { -- 启动弹道：蓝色激光+能量火花尾迹+巨大雷光命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1100.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：启动连跳
            local function do_bounce(cur_target, amount, left) -- 定义内部递归函数：对当前目标结算伤害并计划下一跳
                local hitfx = CJ.AddSpecialEffectTarget(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, cur_target, 'origin') -- 播放闪电命中特效
                CJ.DestroyEffect(hitfx) -- 销毁特效句柄
                Damage.Deal(c, cur_target, math.floor(amount), { kind = 'magic', mult = 1.0 }) -- 对当前目标施加伤害
                if left <= 1 then return end -- 无剩余跳跃则结束
                local x, y = CJ.GetUnitX(cur_target), CJ.GetUnitY(cur_target) -- 读取当前目标坐标
                local g = CJ.CreateGroup() -- 创建单位组
                CJ.GroupEnumUnitsInRange(g, x, y, bounce_range, nil) -- 在半径内枚举单位
                local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
                local next_target = nil -- 初始化下一跳目标
                while true do -- 遍历单位组
                    local u = CJ.FirstOfGroup(g) -- 读取首个单位
                    if not u then break end -- 结束遍历
                    CJ.GroupRemoveUnit(g, u) -- 移除当前单位
                    local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活判定
                    local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对判定
                    local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                    local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                    if alive and hostile_or_neutral and u ~= cur_target then next_target = u; break end -- 选择下一个有效单位（排除当前目标）
                end -- 结束遍历
                CJ.DestroyGroup(g) -- 销毁单位组
                if next_target then -- 若找到下一跳目标
                    local tt = CJ.CreateTimer() -- 创建一次性计时器
                    CJ.TimerStart(tt, delay, false, function() -- 启动延时计时器
                        do_bounce(next_target, amount * decay, left - 1) -- 递归执行下一跳伤害（按衰减比例）
                        CJ.DestroyTimer(tt) -- 销毁计时器句柄
                    end) -- 结束计时器启动
                end -- 结束下一跳分支
            end -- 结束do_bounce内部函数
            do_bounce(tgt, calc_varied_damage(p), max_bounce) -- 启动首跳（伤害含±20%波动）
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_chain_lightning_proj函数定义

local function script_celestial_ray_proj(caster, item, power, victim) -- 定义弹道版“天光束”：命中后直伤
    local eid = 'CELESTIAL_RAY' -- 效果ID：天光束
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：离子炮光束+圣力尾迹+圣击命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1150.0, -- 速度：更快
        on_arrive = function(c, it, p, tgt) -- 命中后：直伤
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_celestial_ray_proj函数定义

local function script_dark_bolt_proj(caster, item, power, victim) -- 定义弹道版“暗影箭”：命中后直伤+轻微减速
    local eid = 'DARK_BOLT' -- 效果ID：暗影箭
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：死亡缠绕+暗黑光环尾迹+暗爆命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：直伤+减速
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
            apply_slow_nonstack(c, it, eid, tgt, 10, 2.0) -- 应用减速：10% 持续2秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_dark_bolt_proj函数定义

local function script_storm_cut_proj(caster, item, power, victim) -- 定义弹道版“风暴切”：命中后以目标为中心AOE
    local eid = 'STORM_CUT' -- 效果ID：风暴切
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：蓝色刀光+剑舞尾迹+刀锋冲击命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1300.0, -- 速度：风系极快
        on_arrive = function(c, it, p, tgt) -- 命中后：直接伤害+AOE
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取命中点坐标
            
            -- 1. 华丽视觉增强：多重特效叠加
            local eff1 = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 原有命中
            CJ.DestroyEffect(eff1)
            local eff2 = CJ.AddSpecialEffect('Abilities\\Spells\\Human\\ThunderClap\\ThunderClapCaster.mdl', x, y) -- 雷霆震击（增强打击感）
            CJ.DestroyEffect(eff2)
            local eff3 = CJ.AddSpecialEffect('Abilities\\Spells\\NightElf\\Blink\\BlinkCaster.mdl', x, y) -- 闪烁光晕（增加灵动感）
            CJ.DestroyEffect(eff3)
            
            -- 2. 计算伤害
            local dmg = calc_varied_damage(p)
            print(string.format("【STORM_CUT】伤害结算：p=%s dmg=%d", tostring(p), dmg)) -- 调试伤害值

            -- 3. 主目标伤害
            Damage.Deal(c, tgt, dmg, { kind = 'magic', mult = 1.0 })

            -- 4. 范围AOE伤害
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, 300.0, nil) -- 枚举单位（扩大范围）
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                if u ~= tgt then -- 避免对主目标重复造成全额AOE
                    local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                    local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                    local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                    local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                    if alive and hostile_or_neutral then -- 满足条件
                         -- 造成60%溅射伤害
                        Damage.Deal(c, u, math.floor(dmg * 0.6), { kind = 'magic', mult = 1.0 }) 
                        local hit_fx = CJ.AddSpecialEffectTarget('Abilities\\Spells\\Other\\Stampede\\StampedeMissileDeath.mdl', u, 'chest') -- 溅射命中特效
                        CJ.DestroyEffect(hit_fx)
                    end 
                end
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_storm_cut_proj函数定义

local function script_spirit_flame_proj(caster, item, power, victim) -- 定义弹道版“灵焰”：命中后以目标为中心小范围伤害+短灼烧
    local eid = 'SPIRIT_FLAME' -- 效果ID：灵焰
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    local r = 275.0 -- 小范围半径
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：火浪+火焰光环尾迹+爆燃命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：范围伤害+灼烧
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 播放命中特效
            CJ.DestroyEffect(eff) -- 销毁特效
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, r, nil) -- 枚举单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                if alive and hostile_or_neutral then -- 满足条件则结算
                    Damage.Deal(c, u, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
                    local tick = math.max(1, math.floor((tonumber(p) or 0) * 0.20)) -- 计算灼烧每秒伤害（20%）
                    apply_dot_nonstack(c, it, eid, u, tick, 1.0, 2.0, EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact) -- 应用灼烧：2秒
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_spirit_flame_proj函数定义

local function script_meteor_drop_proj(caster, item, power, victim) -- 定义弹道版“陨石坠落”：命中后主目标重击+周围溅射
    local eid = 'METEOR_DROP' -- 效果ID：陨石坠落
    local target = _select_primary_target(caster, victim, 650.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：黑暗陨石+暗影尾迹+大型爆炸命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 72.0, -- 命中半径：偏宽
        speed = 900.0, -- 速度：沉重感
        on_arrive = function(c, it, p, tgt) -- 命中后：主目标重击+溅射
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取受击者坐标
            local main = math.floor((tonumber(p) or 0) * 1.2) -- 主目标伤害：+20%
            Damage.Deal(c, tgt, main, { kind = 'magic', mult = 1.0 }) -- 对主目标施加伤害
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, 250.0, nil) -- 枚举小范围单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                if u ~= tgt then -- 排除主目标
                    local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                    local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                    local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                    local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                    if alive and hostile_or_neutral then -- 满足条件则结算
                        local splash = math.floor((tonumber(p) or 0) * 0.6) -- 溅射伤害：60%
                        Damage.Deal(c, u, splash, { kind = 'magic', mult = 1.0 }) -- 施加溅射伤害
                        local fx = CJ.AddSpecialEffectTarget(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, u, 'origin') -- 溅射命中特效
                        CJ.DestroyEffect(fx) -- 销毁特效
                    end -- 结束结算分支
                end -- 排除主目标分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_meteor_drop_proj函数定义

local function script_void_pulse_proj(caster, item, power, victim) -- 定义弹道版“虚空脉冲”：命中后以目标为中心的大范围伤害
    local eid = 'VOID_PULSE' -- 效果ID：虚空脉冲
    local target = _select_primary_target(caster, victim, 650.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    local r = 500.0 -- 脉冲半径
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：黑洞+暗黑光环尾迹+虚空爆裂命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 72.0, -- 命中半径
        speed = 900.0, -- 速度：沉稳
        on_arrive = function(c, it, p, tgt) -- 命中后：范围伤害
            local x, y = CJ.GetUnitX(tgt), CJ.GetUnitY(tgt) -- 读取坐标
            local eff = CJ.AddSpecialEffect(EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, x, y) -- 播放中心特效
            CJ.DestroyEffect(eff) -- 销毁特效
            local g = CJ.CreateGroup() -- 创建单位组
            CJ.GroupEnumUnitsInRange(g, x, y, r, nil) -- 枚举单位
            local owner = CJ.GetOwningPlayer(c) -- 施法者所属玩家
            while true do -- 遍历单位组
                local u = CJ.FirstOfGroup(g) -- 首个单位
                if not u then break end -- 结束
                CJ.GroupRemoveUnit(g, u) -- 移除单位
                local alive = (CJ.GetUnitState(u, CJ.UNIT_STATE_LIFE) or 0.0) > 0.405 -- 存活
                local enemy = CJ.IsUnitEnemy(u, owner) -- 敌对
                local pid = CJ.GetPlayerId(CJ.GetOwningPlayer(u)) -- 玩家ID
                local hostile_or_neutral = enemy or (pid == 12 or pid == 13 or pid == 14 or pid == 15) -- 敌或中立
                if alive and hostile_or_neutral then -- 满足条件则结算
                    Damage.Deal(c, u, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加伤害
                end -- 结束命中分支
            end -- 结束遍历
            CJ.DestroyGroup(g) -- 销毁单位组
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_void_pulse_proj函数定义

local function script_phoenix_fire_proj(caster, item, power, victim) -- 定义弹道版“不死鸟火”：命中后直伤+燃烧DOT
    local eid = 'PHOENIX_FIRE' -- 效果ID：不死鸟火
    local target = _select_primary_target(caster, victim, 600.0, 300.0) -- 选择主要目标
    if not target then return false end -- 防御：无目标失败
    return launch_projectile(caster, item, eid, target, power, { -- 启动弹道：酿酒火弹+红色余烬尾迹+大型火球命中
        model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].missile, -- 弹道模型
        trail_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].trail, -- 尾迹模型
        impact_model = EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact, -- 命中模型
        hit_radius = 64.0, -- 命中半径
        speed = 1000.0, -- 速度
        on_arrive = function(c, it, p, tgt) -- 命中后：伤害+DOT
            Damage.Deal(c, tgt, calc_varied_damage(p), { kind = 'magic', mult = 1.0 }) -- 施加首段伤害
            local tick = math.max(1, math.floor((tonumber(p) or 0) * 0.20)) -- 燃烧每秒伤害（20%）
            apply_dot_nonstack(c, it, eid, tgt, tick, 1.0, 3.0, EFFECT_MODELS[eid] and EFFECT_MODELS[eid].impact) -- 应用燃烧：3秒
        end -- 命中回调结束
    }) -- 弹道启动结束
end -- 结束script_phoenix_fire_proj函数定义


--=======================
-- 注册上述主动效果定义
--=======================

M.register({ -- 注册“火球术”效果定义（主动）
    id = 'FIREBALL', -- 效果唯一ID：火球术
    name = '火球术', -- 显示名称：火球术
    intro = '火球符：凝聚真火，对敌人造成{value}点灼烧伤害，焚尽世间污秽。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：10点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_fireball_proj(caster, item, power, victim) -- 调用弹道版火球术（创建MJ01弹道，命中后结算）
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“雷击”效果定义（主动）
    id = 'THUNDER_STRIKE', -- 效果唯一ID：雷击
    name = '雷击', -- 显示名称：雷击
    intro = '雷符：引动天雷轰击目标，造成{value}点雷电伤害并麻痹敌人。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_thunder_strike_proj(caster, item, power, victim) -- 调用弹道版雷击（创建MJ01弹道，命中后结算）
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“寒霜冰矛”效果定义（主动）
    id = 'FROST_SPIKE', -- 效果唯一ID
    name = '寒霜冰矛', -- 显示名称
    intro = '冰魄符：凝水成冰，化作利矛穿透敌人，造成{value}点寒冰伤害并冻结其行动。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_frost_spike_proj(caster, item, power, victim) -- 调用弹道版寒霜冰矛
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“剧毒镖”效果定义（主动）
    id = 'POISON_DART', -- 效果唯一ID
    name = '剧毒镖', -- 显示名称
    intro = '绝毒符：射出淬毒暗器，造成{value}点毒素伤害，并使敌人中毒持续流血。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_poison_dart_proj(caster, item, power, victim) -- 调用弹道版剧毒镖
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“酸液喷洒”效果定义（主动）
    id = 'ACID_SPRAY', -- 效果唯一ID
    name = '酸液喷洒', -- 显示名称
    intro = '腐蚀符：喷射强酸，对敌人造成{value}点酸蚀伤害，并大幅削弱其护甲。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_acid_spray_proj(caster, item, power, victim) -- 调用弹道版酸液喷洒
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“奥术新星”效果定义（主动）
    id = 'ARCANE_NOVA', -- 效果唯一ID
    name = '奥术新星', -- 显示名称
    intro = '星罗符：引动星辰之力，以自身为中心爆发，对周围邪祟造成{value}点星能冲击。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战（贴身范围）
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_arcane_nova_proj(caster, item, power, victim) -- 调用弹道版奥术新星
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“暗影斩”效果定义（主动）
    id = 'SHADOW_SLASH', -- 效果唯一ID
    name = '暗影斩', -- 显示名称
    intro = '影杀符：化影为刃，斩击目标造成{value}点暗蚀伤害，并以暗影之力迟滞其行动。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_shadow_slash_proj(caster, item, power, victim) -- 调用弹道版暗影斩
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“圣光制裁”效果定义（主动）
    id = 'HOLY_SMITE', -- 效果唯一ID
    name = '圣光制裁', -- 显示名称
    intro = '天诛符：召唤九天圣光，对目标降下{value}点神圣裁决，净化罪业。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_holy_smite_proj(caster, item, power, victim) -- 调用弹道版圣光制裁
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“风刃”效果定义（主动）
    id = 'WIND_CUTTER', -- 效果唯一ID
    name = '风刃', -- 显示名称
    intro = '风切符：聚气成刃，斩出真空波造成{value}点风灵伤害，并有几率触发二段斩击。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_wind_cutter_proj(caster, item, power, victim) -- 调用弹道版风刃
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“地震冲击”效果定义（主动）
    id = 'EARTH_SHOCK', -- 效果唯一ID
    name = '地震冲击', -- 显示名称
    intro = '地动符：撼动地脉，以目标为中心引发震荡，造成{value}点土灵伤害并迟缓敌人。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_earth_shock_proj(caster, item, power, victim) -- 调用弹道版地震冲击
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“熔岩喷涌”效果定义（主动）
    id = 'MAGMA_ERUPTION', -- 效果唯一ID
    name = '熔岩喷涌', -- 显示名称
    intro = '地火符：引动地心毒火，喷涌而出造成{value}点熔岩伤害，并附带持续灼烧。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_magma_eruption_proj(caster, item, power, victim) -- 调用弹道版熔岩喷涌
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“寒冰光环”效果定义（主动）
    id = 'ICE_RING', -- 效果唯一ID
    name = '寒冰光环', -- 显示名称
    intro = '冰环符：释放极寒冻气，冻结周围三尺之地，造成{value}点冰霜伤害并大幅减速。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战（贴身范围）
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_ice_ring_proj(caster, item, power, victim) -- 调用弹道版寒冰光环
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“闪电链”效果定义（主动）
    id = 'CHAIN_LIGHTNING', -- 效果唯一ID
    name = '闪电链', -- 显示名称
    intro = '雷链符：施放连锁闪电，在敌人间跳跃传递，首个目标承受{value}点雷击伤害。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_chain_lightning_proj(caster, item, power, victim) -- 调用弹道版闪电链
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“天光束”效果定义（主动）
    id = 'CELESTIAL_RAY', -- 效果唯一ID
    name = '天光束', -- 显示名称
    intro = '贯日符：凝聚纯阳之力化为光束，贯穿目标造成{value}点无视防御的纯净伤害。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_celestial_ray_proj(caster, item, power, victim) -- 调用弹道版天光束
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“暗影箭”效果定义（主动）
    id = 'DARK_BOLT', -- 效果唯一ID
    name = '暗影箭', -- 显示名称
    intro = '蚀魂符：射出暗影魔弹，侵蚀目标灵魂造成{value}点暗影伤害，并削弱其行动力。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_dark_bolt_proj(caster, item, power, victim) -- 调用弹道版暗影箭
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“风暴切”效果定义（主动）
    id = 'STORM_CUT', -- 效果唯一ID
    name = '风暴切', -- 显示名称
    intro = '风暴符：挥出狂暴风压，对前方敌人造成{value}点风暴撕裂伤害。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_storm_cut_proj(caster, item, power, victim) -- 调用弹道版风暴切
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“灵焰”效果定义（主动）
    id = 'SPIRIT_FLAME', -- 效果唯一ID
    name = '灵焰', -- 显示名称
    intro = '灵火符：燃起不灭灵火，灼烧目标及其周围，造成{value}点灵焰伤害并持续焚烧。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_spirit_flame_proj(caster, item, power, victim) -- 调用弹道版灵焰
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“陨石坠落”效果定义（主动）
    id = 'METEOR_DROP', -- 效果唯一ID
    name = '陨石坠落', -- 显示名称
    intro = '天星符：召唤天外陨星坠落，对目标造成{value}点毁灭重击并波及四周。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_meteor_drop_proj(caster, item, power, victim) -- 调用弹道版陨石坠落
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“虚空脉冲”效果定义（主动）
    id = 'VOID_PULSE', -- 效果唯一ID
    name = '虚空脉冲', -- 显示名称
    intro = '虚空符：撕裂空间屏障，释放虚空脉冲，对大范围敌人造成{value}点湮灭伤害。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'MELEE', -- 分类：近战（贴身释放）
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_void_pulse_proj(caster, item, power, victim) -- 调用弹道版虚空脉冲
    end -- 入口结束
}) -- 注册完成

M.register({ -- 注册“不死鸟火”效果定义（主动）
    id = 'PHOENIX_FIRE', -- 效果唯一ID
    name = '不死鸟火', -- 显示名称
    intro = '凤炎符：召唤不死鸟之火，焚烧目标造成{value}点烈焰伤害，火势蔓延持续灼烧。', -- 简介文本
    type = 'ACTIVE', -- 主动效果
    cost_per_use = 1, -- 灵力消耗：1点
    class = 'RANGED', -- 分类：远程
    script = function(caster, item, power, victim) -- 脚本入口（改用弹道版实现）
        return script_phoenix_fire_proj(caster, item, power, victim) -- 调用弹道版不死鸟火
    end -- 入口结束
}) -- 注册完成

--============================================================
-- 被动效果定义（按来源叠加，走属性系统）：攻击/防御/攻速/移速/生命/魔法/回蓝/回血/攻击距离/反伤/暴击/暴击伤害/吸血/减伤%/减伤点/命中回蓝/击杀回蓝
--============================================================

M.register({ -- 注册“攻击力”被动效果定义
    id = "ATTACK_BONUS", -- 效果唯一ID（攻击力）
    name = "攻击力", -- 显示名称：攻击力
    intro = "锋锐：注入金锐之气，使持有者的攻击力提升{value}点，无坚不摧。", -- 简介文本：使用{value}占位显示实际加成点数
    type = "PASSIVE", -- 效果类型：被动
    cost_per_sec = 0.01, -- 每秒消耗灵力：固定1（后续可数据驱动）
    on_equip = function(unit, item) -- 装备钩子：进入物品栏时生效
        if not Attr or not unit or not item then return end -- 防御：属性系统/句柄有效
        local val = _get_affix_value(item, "ATTACK_BONUS") -- 读取该词条在该物品上的显示数值（作为加成）
        Attr.set_attack_bonus_by_source(unit, _source_key(item, "ATTACK_BONUS"), val) -- 按来源写入“攻击力加成”
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子：离开物品栏时撤销
        if not Attr or not unit or not item then return end -- 防御：属性系统/句柄有效
        Attr.set_attack_bonus_by_source(unit, _source_key(item, "ATTACK_BONUS"), 0) -- 将该来源的加成清零（保留来源键）
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“防御力（护甲）”被动效果定义
    id = "ARMOR_BONUS", -- 效果唯一ID（防御/护甲）
    name = "防御", -- 显示名称：防御
    intro = "护体：凝聚土灵护盾，使持有者的护甲提升{value}点，坚如磐石。", -- 简介文本：提升护甲点数
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1（后续可数据驱动）
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "ARMOR_BONUS") -- 读取显示数值
        Attr.set_armor_bonus_by_source(unit, _source_key(item, "ARMOR_BONUS"), val) -- 写入护甲加成
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_armor_bonus_by_source(unit, _source_key(item, "ARMOR_BONUS"), 0) -- 清零该来源的护甲加成
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“攻击速度%”被动效果定义
    id = "ATTACK_SPEED_PERCENT", -- 效果唯一ID（攻速%）
    name = "攻击速度", -- 显示名称：攻击速度
    intro = "疾风：风灵加持双臂，使攻击速度提升{value}%，快如闪电。", -- 简介文本：提升攻速百分比
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1（后续可数据驱动）
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "ATTACK_SPEED_PERCENT") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围（防御）
        Attr.set_attack_speed_bonus_by_source(unit, _source_key(item, "ATTACK_SPEED_PERCENT"), p) -- 写入攻速%加成
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_attack_speed_bonus_by_source(unit, _source_key(item, "ATTACK_SPEED_PERCENT"), 0) -- 清零该来源的攻速加成
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“移动速度点数”被动效果定义
    id = "MOVE_SPEED", -- 效果唯一ID（移速点数）
    name = "移动速度", -- 显示名称：移动速度
    intro = "神行：缩地成寸之术，使移动速度提升{value}点，身法飘渺。", -- 简介文本：提升移速点数
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MOVE_SPEED") -- 读取显示数值
        Attr.set_move_speed_delta_by_source(unit, _source_key(item, "MOVE_SPEED"), val) -- 写入移速点数增量
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_move_speed_delta_by_source(unit, _source_key(item, "MOVE_SPEED"), 0) -- 清零该来源的移速增量
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“最大生命值点数”被动效果定义
    id = "MAX_LIFE", -- 效果唯一ID（最大生命）
    name = "最大生命", -- 显示名称：最大生命
    intro = "长生：炼化草木精魄，使最大生命提升{value}点，生机勃勃。", -- 简介文本：提升最大生命点数
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MAX_LIFE") -- 读取显示数值
        Attr.set_max_life_by_source(unit, _source_key(item, "MAX_LIFE"), val) -- 写入最大生命增量
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_max_life_by_source(unit, _source_key(item, "MAX_LIFE"), 0) -- 清零该来源的最大生命增量
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“最大魔法值点数”被动效果定义
    id = "MAX_MANA", -- 效果唯一ID（最大魔法）
    name = "最大魔法", -- 显示名称：最大魔法
    intro = "浩瀚：拓宽灵台识海，使最大魔法提升{value}点，灵力充沛。", -- 简介文本：提升最大魔法点数
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MAX_MANA") -- 读取显示数值
        Attr.set_max_mana_by_source(unit, _source_key(item, "MAX_MANA"), val) -- 写入最大魔法增量
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_max_mana_by_source(unit, _source_key(item, "MAX_MANA"), 0) -- 清零该来源的最大魔法增量
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“每秒回蓝”被动效果定义
    id = "MANA_REGEN", -- 效果唯一ID（每秒回蓝）
    name = "回蓝", -- 显示名称：回蓝
    intro = "聚灵：自动汲取天地灵气，每秒恢复{value}点魔法，生生不息。", -- 简介文本：每秒恢复魔法值
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MANA_REGEN") -- 读取显示数值
        Attr.set_mana_regen_by_source(unit, _source_key(item, "MANA_REGEN"), val) -- 写入每秒回蓝点数
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_mana_regen_by_source(unit, _source_key(item, "MANA_REGEN"), 0) -- 清零该来源的回蓝点数
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“每秒回血”被动效果定义
    id = "LIFE_REGEN", -- 效果唯一ID（每秒回血）
    name = "回血", -- 显示名称：回血
    intro = "回春：激发肉身潜能，每秒恢复{value}点生命，伤势自愈。", -- 简介文本：每秒恢复生命值
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "LIFE_REGEN") -- 读取显示数值
        Attr.set_life_regen_by_source(unit, _source_key(item, "LIFE_REGEN"), val) -- 写入每秒回血点数
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_life_regen_by_source(unit, _source_key(item, "LIFE_REGEN"), 0) -- 清零该来源的回血点数
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“攻击距离点数”被动效果定义
    id = "ATTACK_RANGE", -- 效果唯一ID（攻击距离）
    name = "攻击距离", -- 显示名称：攻击距离
    intro = "远目：天眼通加持，使攻击距离提升{value}点，决胜千里。", -- 简介文本：提升攻击距离点数

    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "ATTACK_RANGE") -- 读取显示数值
        Attr.set_attack_range_delta_by_source(unit, _source_key(item, "ATTACK_RANGE"), val) -- 写入攻击距离点数增量
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_attack_range_delta_by_source(unit, _source_key(item, "ATTACK_RANGE"), 0) -- 清零该来源的攻击距离增量
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“受击反伤%”被动效果定义
    id = "THORNS", -- 效果唯一ID（反伤%）
    name = "受击反伤", -- 显示名称：受击反伤
    intro = "荆棘：反震护体罡气，将受到伤害的{value}%反弹给攻击者。", -- 简介文本：按百分比反弹伤害
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "THORNS") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围
        Attr.set_thorns_percent_by_source(unit, _source_key(item, "THORNS"), p) -- 写入反伤百分比
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_thorns_percent_by_source(unit, _source_key(item, "THORNS"), 0) -- 清零该来源的反伤百分比
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“暴击几率%”被动效果定义
    id = "CRIT_CHANCE", -- 效果唯一ID（暴击几率%）
    name = "暴击几率", -- 显示名称：暴击几率
    intro = "会心：洞察弱点，使暴击几率提升{value}%，一击必杀。", -- 简介文本：提升暴击几率百分比
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "CRIT_CHANCE") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围
        Attr.set_critical_chance_by_source(unit, _source_key(item, "CRIT_CHANCE"), p) -- 写入暴击几率%
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_critical_chance_by_source(unit, _source_key(item, "CRIT_CHANCE"), 0) -- 清零该来源的暴击几率%
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“暴击伤害%（额外）”被动效果定义
    id = "CRIT_DAMAGE", -- 效果唯一ID（暴击伤害额外%）
    name = "暴击伤害", -- 显示名称：暴击伤害
    intro = "重创：运劲如雷，使暴击伤害额外提升{value}%，摧枯拉朽。", -- 简介文本：在基础倍数上叠加的额外百分比
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "CRIT_DAMAGE") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围
        Attr.set_critical_damage_percent_by_source(unit, _source_key(item, "CRIT_DAMAGE"), p) -- 写入“暴击伤害额外%”（按来源）
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_critical_damage_percent_by_source(unit, _source_key(item, "CRIT_DAMAGE"), 0) -- 清零该来源的“暴击伤害额外%”
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“全能吸血%”被动效果定义
    id = "LIFESTEAL", -- 效果唯一ID（吸血%）
    name = "全能吸血", -- 显示名称：全能吸血
    intro = "噬魂：攻击附带噬魂效果，造成伤害时回复{value}%等额生命。", -- 简介文本：按百分比从造成伤害中吸取生命
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "LIFESTEAL") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围
        Attr.set_lifesteal_by_source(unit, _source_key(item, "LIFESTEAL"), p / 100.0) -- 写入“吸血比例”（0~1）
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_lifesteal_by_source(unit, _source_key(item, "LIFESTEAL"), 0.0) -- 清零该来源的“吸血比例”
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“伤害减免%”被动效果定义
    id = "DMG_REDUCE_PERCENT", -- 效果唯一ID（伤害减免%）
    name = "伤害减免%", -- 显示名称：伤害减免（百分比）
    intro = "金刚：金刚不坏之身，降低{value}%受到的所有伤害。", -- 简介文本：按百分比降低最终受到的伤害
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local v = _get_affix_value(item, "DMG_REDUCE_PERCENT") -- 读取显示数值（作为百分比）
        local p = math.max(0, math.min(100, v)) -- 裁剪到0~100范围
        Attr.set_damage_reduce_percent_by_source(unit, _source_key(item, "DMG_REDUCE_PERCENT"), p) -- 写入“伤害减免%”
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_damage_reduce_percent_by_source(unit, _source_key(item, "DMG_REDUCE_PERCENT"), 0) -- 清零该来源的“伤害减免%”
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“固定减伤点数”被动效果定义
    id = "DMG_REDUCE_FLAT", -- 效果唯一ID（固定减伤）
    name = "固定减伤", -- 显示名称：固定减伤
    intro = "御劲：化解外力，每次受伤固定抵消{value}点伤害。", -- 简介文本：降低固定点数伤害
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "DMG_REDUCE_FLAT") -- 读取显示数值（作为点数）
        Attr.set_damage_reduce_flat_by_source(unit, _source_key(item, "DMG_REDUCE_FLAT"), val) -- 写入“固定减伤点数”（可为负实现易伤）
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_damage_reduce_flat_by_source(unit, _source_key(item, "DMG_REDUCE_FLAT"), 0) -- 清零该来源的“固定减伤点数”
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“命中回蓝点数/次”被动效果定义
    id = "MANA_ON_HIT", -- 效果唯一ID（命中回蓝）
    name = "命中回蓝", -- 显示名称：命中回蓝
    intro = "汲灵：攻击时掠夺灵气，每次命中回复{value}点魔法。", -- 简介文本：每次命中时恢复定额魔法值
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MANA_ON_HIT") -- 读取显示数值（作为点数）
        Attr.set_onhit_mana_by_source(unit, _source_key(item, "MANA_ON_HIT"), val) -- 写入“命中回蓝点数”
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_onhit_mana_by_source(unit, _source_key(item, "MANA_ON_HIT"), 0) -- 清零该来源的“命中回蓝点数”
    end -- 结束on_unequip
}) -- 注册完成

M.register({ -- 注册“击杀回蓝点数/次”被动效果定义
    id = "MANA_ON_KILL", -- 效果唯一ID（击杀回蓝）
    name = "击杀回蓝", -- 显示名称：击杀回蓝
    intro = "夺元：击杀敌人吞噬元神，每次击杀回复{value}点魔法。", -- 简介文本：每次击杀时恢复定额魔法值
    type = "PASSIVE", -- 类型：被动
    cost_per_sec = 0.01, -- 每秒消耗：固定1
    on_equip = function(unit, item) -- 装备钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        local val = _get_affix_value(item, "MANA_ON_KILL") -- 读取显示数值（作为点数）
        Attr.set_kill_mana_by_source(unit, _source_key(item, "MANA_ON_KILL"), val) -- 写入“击杀回蓝点数”
    end, -- 结束on_equip
    on_unequip = function(unit, item) -- 卸下钩子
        if not Attr or not unit or not item then return end -- 防御：有效性检查
        Attr.set_kill_mana_by_source(unit, _source_key(item, "MANA_ON_KILL"), 0) -- 清零该来源的“击杀回蓝点数”
    end -- 结束on_unequip
}) -- 注册完成

return M -- 返回模块导出表（供外部require使用）
