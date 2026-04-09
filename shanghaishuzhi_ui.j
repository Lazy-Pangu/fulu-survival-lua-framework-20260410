
// 库名：伤害数值 (ShangHaiShuZhi)
// 功能：在单位头顶显示伤害数值漂浮效果（使用带动画的模型）
// 依赖：需要开启 JAPI 环境 (YDWE/KKWE 增强模式)

// ------------------------------------------------------------------
// JAPI 函数声明
// 防止编译器报错 "Undeclared function"
// ------------------------------------------------------------------
library ShangHaiShuZhi initializer ChuShiHua requires optional JAPI

    globals
        // ------------------------------------------------------------------
        // 配置区域
        // ------------------------------------------------------------------
        
        // 数字模型之间的间距
        private constant real ZI_TI_JIAN_JU = 25.0 
        
        // 随机偏移范围（横向）
        private constant real SUI_JI_PIAN_YI = 30.0
        
        // 初始高度（单位脚底算起）
        private constant real QI_SHI_GAO_DU = 115.0
        
        // 刷新频率（秒）- 仅用于检查销毁，不需要太频繁
        private constant real SHUA_XIN_PIN_LV = 0.10
        
        // 存在时间（秒）- 应与模型动画长度匹配
        private constant real CUN_ZAI_SHI_JIAN = 1.5
        
        // ------------------------------------------------------------------
        // 系统变量
        // ------------------------------------------------------------------
        
        // 全局计时器，用于驱动所有漂浮效果的生命周期检查
        private timer ZongJiShiQi = null
        
        // 漂浮实例数组
        private integer PiaoFuShuLiang = 0
        private integer array PiaoFuShiLi // 存储 struct 实例的整数索引
    endglobals

    // 声明 JAPI，如果环境没有内置，则使用此声明
    native EXSetEffectZ takes effect e, real z returns nothing
    
    // ------------------------------------------------------------------
    // 结构体：漂浮 (PiaoFu)
    // 用于管理单次伤害显示的多个数字特效
    // ------------------------------------------------------------------
    struct PiaoFu
        // 保存每一位数字的特效
        effect array te_xiao[20]
        // 数字的位数
        integer wei_shu
        // 剩余存在时间
        real sheng_yu_shi_jian
        
        // ------------------------------------------------------------------
        // 方法：销毁 (XiaoHui)
        // 清理特效和结构体实例
        // ------------------------------------------------------------------
        method XiaoHui takes nothing returns nothing
            local integer i = 0
            
            // 循环删除所有特效
            loop
                exitwhen i >= .wei_shu
                call DestroyEffect(.te_xiao[i])
                set .te_xiao[i] = null
                set i = i + 1
            endloop
            
            // 销毁结构体
            call .destroy()
        endmethod

        // ------------------------------------------------------------------
        // 静态方法：更新 (GengXin)
        // 计时器回调函数，仅负责生命周期管理（模型自带动画，无需代码移动）
        // ------------------------------------------------------------------
        static method GengXin takes nothing returns nothing
            local integer i = 0
            local PiaoFu pf
            
            // 遍历所有活跃的漂浮实例
            loop
                exitwhen i >= PiaoFuShuLiang
                set pf = PiaoFu(PiaoFuShiLi[i])
                
                // 减少生命周期
                set pf.sheng_yu_shi_jian = pf.sheng_yu_shi_jian - SHUA_XIN_PIN_LV
                
                // 检查生命周期
                if pf.sheng_yu_shi_jian <= 0 then
                    // 生命周期结束，销毁
                    call pf.XiaoHui()
                    
                    // 从数组中移除（将最后一个移到当前位置）
                    set PiaoFuShuLiang = PiaoFuShuLiang - 1
                    set PiaoFuShiLi[i] = PiaoFuShiLi[PiaoFuShuLiang]
                    
                    // 索引回退
                    set i = i - 1
                    
                    // 如果没有实例了，暂停计时器节省资源
                    if PiaoFuShuLiang == 0 then
                        call PauseTimer(ZongJiShiQi)
                    endif
                endif
                
                set i = i + 1
            endloop
        endmethod

        // ------------------------------------------------------------------
        // 方法：创建 (ChuangJian)
        // 参数：
        //   u: 受伤单位
        //   shu_zhi: 伤害数值
        // ------------------------------------------------------------------
        static method ChuangJian takes unit u, integer shu_zhi returns PiaoFu
            local PiaoFu this = PiaoFu.allocate()
            local string s
            local integer l
            local integer i = 0
            local real u_x
            local real u_y
            local string char
            local string model_path
            local real start_x
            local location loc
            local real di_mian_gao_du
            
            // 如果数值小于0，取绝对值
            if shu_zhi < 0 then
                set shu_zhi = 0 - shu_zhi
            endif
            
            set s = I2S(shu_zhi)
            set l = StringLength(s)
            
            // 获取单位坐标
            set u_x = GetUnitX(u)
            set u_y = GetUnitY(u)
            
            // 获取地面高度 Z
            set loc = Location(u_x, u_y)
            set di_mian_gao_du = GetLocationZ(loc)
            call RemoveLocation(loc)
            set loc = null
            
            // 初始化属性
            set this.wei_shu = l
            set this.sheng_yu_shi_jian = CUN_ZAI_SHI_JIAN
            
            // 计算起始 X 坐标，让数字整体居中
            // 公式：中心点 - (总宽度 / 2) + (单个宽度 / 2)
            // 简化：中心点 - ((位数 - 1) * 间距) / 2
            set start_x = u_x - (R2I(l - 1) * ZI_TI_JIAN_JU) / 2.0
            
            // 增加随机横向偏移，避免数值重叠
            set start_x = start_x + GetRandomReal(-SUI_JI_PIAN_YI, SUI_JI_PIAN_YI)
            // 稍微增加一点随机 Y 偏移，效果更自然
            set u_y = u_y + GetRandomReal(-20.0, 20.0)
            
            // 调试输出：打印创建信息
            // call BJDebugMsg("系统: 创建伤害漂浮 (动画版) - 数值: " + s + "，位置: (" + R2S(u_x) + ", " + R2S(u_y) + ")")
            
            // 循环创建每一位的特效
            loop
                exitwhen i >= l
                // 获取第 i 位的字符
                set char = SubString(s, i, i + 1)
                
                // 拼接模型路径：
                // 用户更新文件名：sh0.mdx 到 sh9.mdx
                // 字符 '0' 到 '9'，我们需要前面补 'sh'
                set model_path = "sh" + char + ".mdx"
                
                // 在指定位置创建特效
                set this.te_xiao[i] = AddSpecialEffect(model_path, start_x + i * ZI_TI_JIAN_JU, u_y)
                
                // 设置特效初始高度
                // 即使是自带动画的模型，也需要设置一个初始的 Z 轴高度，否则可能会在脚底
                if this.te_xiao[i] != null then
                    call EXSetEffectZ(this.te_xiao[i], di_mian_gao_du + QI_SHI_GAO_DU)
                endif
                
                set i = i + 1
            endloop
            
            // 将当前实例加入到全局更新列表
            if PiaoFuShuLiang == 0 then
                // 如果是第一个实例，启动计时器
                // 使用 thistype.GengXin 引用静态方法
                call TimerStart(ZongJiShiQi, SHUA_XIN_PIN_LV, true, function thistype.GengXin)
            endif
            set PiaoFuShiLi[PiaoFuShuLiang] = this
            set PiaoFuShuLiang = PiaoFuShuLiang + 1
            
            return this
        endmethod
    endstruct

    // ------------------------------------------------------------------
    // 公共接口：显示伤害 (XianShiShangHai)
    // 供外部调用的主函数
    // ------------------------------------------------------------------
    function XianShiShangHai takes unit u, real shang_hai returns nothing
        // 调试输出：接收到显示请求
        // call BJDebugMsg("接口调用: XianShiShangHai - 单位: " + GetUnitName(u) + "，数值: " + R2S(shang_hai))
        
        // 创建漂浮对象
        call PiaoFu.ChuangJian(u, R2I(shang_hai))
    endfunction
    
    // ------------------------------------------------------------------
    // 初始化函数 (ChuShiHua)
    // ------------------------------------------------------------------
    private function ChuShiHua takes nothing returns nothing
        set ZongJiShiQi = CreateTimer()
        // call BJDebugMsg("系统: 伤害数值漂浮模块 (动画版) 已初始化")
    endfunction

endlibrary
