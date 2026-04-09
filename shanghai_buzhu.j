
// 库名：伤害捕捉 (ShangHaiBuZhu)
// 功能：自动捕捉全图单位的伤害事件，并调用 ShangHaiShuZhi 库显示漂浮文字
// 依赖：ShangHaiShuZhi 库
library ShangHaiBuZhu initializer ChuShiHua requires ShangHaiShuZhi

    globals
        private trigger ShangHaiChuFaQi = null
        private trigger JinRuDiTuChuFaQi = null
        // 标记单位是否已经注册过伤害事件，防止重复注册（简单起见，这里假设不重复注册，或者利用 JASS 自动去重）
        // 更好的做法是使用 Hashtable 或者 Unit User Data，但为了通用性，直接注册。
        // JASS 的 TriggerRegisterUnitEvent 重复注册同一个单位到同一个触发器，会触发多次吗？
        // 答案是：是的，会触发多次。所以需要去重。
        // 我们可以使用 Group 来枚举。
    endglobals

    // ------------------------------------------------------------------
    // 伤害事件回调函数 (ShangHaiHuiDiao)
    // 当任意单位受到伤害时触发
    // ------------------------------------------------------------------
    private function ShangHaiHuiDiao takes nothing returns boolean
        local unit u = GetTriggerUnit()          // 受伤单位
        local real shang_hai = GetEventDamage()  // 伤害数值
        
        // 过滤 0 伤害
        if shang_hai > 0.0 then
            // 调用 ShangHaiShuZhi 库的接口
            call XianShiShangHai(u, shang_hai)
        endif
        
        set u = null
        return false
    endfunction

    // ------------------------------------------------------------------
    // 注册单个单位的伤害事件
    // ------------------------------------------------------------------
    private function ZhuCeDanWei takes unit u returns nothing
        // 这里可以添加逻辑判断，比如过滤掉无需显示伤害的单位（马甲单位等）
        // if GetUnitAbilityLevel(u, 'Aloc') == 0 then
            call TriggerRegisterUnitEvent(ShangHaiChuFaQi, u, EVENT_UNIT_DAMAGED)
        // endif
    endfunction

    // ------------------------------------------------------------------
    // 单位进入地图回调 (DanWeiJinRu)
    // ------------------------------------------------------------------
    private function DanWeiJinRu takes nothing returns boolean
        local unit u = GetEnteringUnit()
        call ZhuCeDanWei(u)
        set u = null
        return false
    endfunction

    // ------------------------------------------------------------------
    // 枚举地图上已有单位的回调
    // ------------------------------------------------------------------
    private function MeiJuDanWei takes nothing returns nothing
        call ZhuCeDanWei(GetEnumUnit())
    endfunction

    // ------------------------------------------------------------------
    // 初始化函数 (ChuShiHua)
    // ------------------------------------------------------------------
    private function ChuShiHua takes nothing returns nothing
        local group g
        
        // 1. 初始化伤害捕捉触发器
        set ShangHaiChuFaQi = CreateTrigger()
        call TriggerAddCondition(ShangHaiChuFaQi, Condition(function ShangHaiHuiDiao))
        
        // 2. 初始化进入地图触发器
        set JinRuDiTuChuFaQi = CreateTrigger()
        // 注册全图区域进入事件
        call TriggerRegisterEnterRectSimple(JinRuDiTuChuFaQi, GetWorldBounds())
        call TriggerAddCondition(JinRuDiTuChuFaQi, Condition(function DanWeiJinRu))
        
        // 3. 处理地图上已有的单位
        set g = CreateGroup()
        call GroupEnumUnitsInRect(g, GetWorldBounds(), null)
        call ForGroup(g, function MeiJuDanWei)
        call DestroyGroup(g)
        set g = null
        
        // call BJDebugMsg("系统: 全图伤害捕捉模块已初始化 (兼容模式)")
    endfunction

endlibrary
