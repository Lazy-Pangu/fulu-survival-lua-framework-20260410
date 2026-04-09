
// ===========================================================================
// JAPI / YDWE Compatibility Header
// Injected by TraeAI to resolve missing dependencies
// ===========================================================================


// Native Declarations (JAPI)
native DzGetTriggerUIEventFrame takes nothing returns integer
native DzF2I takes integer frame returns integer
native DzFrameSetScriptByCode takes integer frame, integer eventId, code func, boolean sync returns nothing
native DzTriggerRegisterSyncData takes trigger trig, string prefix, boolean server returns nothing
native DzFrameSetText takes integer frame, string text returns nothing
native DzFrameShow takes integer frame, boolean show returns nothing
native DzFrameSetTexture takes integer frame, string texture, integer flag returns nothing
native DzCreateFrameByTagName takes string frameType, string name, integer parent, string template, integer id returns integer
native DzTriggerRegisterKeyEventTrg takes trigger trig, integer key, integer status returns nothing
native DzGetTriggerKeyPlayer takes nothing returns player
native DzGetTriggerKey takes nothing returns integer
native DzIsKeyDown takes integer key returns boolean
native DzGetMouseFocus takes nothing returns integer
native DzGetTriggerUIEventPlayer takes nothing returns player

// YDWE Base Helpers


// Integer


// Real


// String


// Boolean


// Unit


// Item


// Trigger


// Location


// Group


// Operators
function YDWEOperatorString3 takes string s1, string s2, string s3 returns string
    return s1 + s2 + s3
endfunction

function OperatorIntegerSubtract takes integer a, integer b returns integer
    return a - b
endfunction

function OperatorIntegerAdd takes integer a, integer b returns integer
    return a + b
endfunction

// ===========================================================================
// End of Header
// ===========================================================================

//===========================================================================
// Trigger: UI4/*背包初始化*/ 复制
//===========================================================================
function Trig_LuaBag_Func022Func001Func008FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func022Func001Func008", "物品id", YDWEGetIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( DzGetTriggerUIEventFrame()))))
	call YDWESaveIntegerByString("Trig_LuaBag_Func022Func001Func008", "玩家id", GetConvertedPlayerId( GetLocalPlayer()))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "物品id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func022Func001Func008", "物品id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "物品id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func022Func001Func008", "物品id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "物品id10"))))))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func022Func001Func008", "玩家id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func022Func001Func008", "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id10"))))))
	call DzSyncData( "WPQH", ((YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id10") + YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id1")) + (YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "物品id10") + YDWEGetStringByString("Trig_LuaBag_Func022Func001Func008", "物品id1"))))
endfunction

function Trig_LuaBag_Func022Func007FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func022Func007", "玩家id", GetConvertedPlayerId( GetLocalPlayer()))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func007", "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func022Func007", "玩家id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func007", "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func022Func007", "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func022Func007", "玩家id10"))))))
	call DzSyncData( "WPZL", (YDWEGetStringByString("Trig_LuaBag_Func022Func007", "玩家id10") + YDWEGetStringByString("Trig_LuaBag_Func022Func007", "玩家id1")))
endfunction

function Trig_LuaBag_Func022Func008Conditions takes nothing returns nothing
	local integer ydul_A
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( DzGetTriggerSyncData()))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		set ydul_A = "0"
		loop
			exitwhen ydul_A > 5
			call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
			call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", UnitItemInSlot( udg_YR_yingxiong[OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 1)], ydul_A))
			if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
				call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
				call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), udg_YR_yingxiong[OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 1)])
			else
			endif
			set ydul_A = ydul_A + 1
		endloop
	else
	endif
endfunction

function Trig_LuaBag_Func022Func009Conditions takes nothing returns nothing
	local integer ydul_C
	local integer ydul_A
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( SubStringBJ( DzGetTriggerSyncData(), 1, 2)))
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "类型id", S2I( SubStringBJ( DzGetTriggerSyncData(), 3, 4)))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		call YDWESaveIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前物品栏", YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "类型id"))
		call YDWESaveIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前页码", 1)
		if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == GetLocalPlayer())) then
			call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl", YDWEGetIntegerByString( GetPlayerName( GetLocalPlayer()), "当前物品栏"))
			call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", 1)
			call DzFrameSetText( udg_UI_BACK/*UI背包*/[801], YDWEOperatorString3( I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码")), "-", I2S( udg_N_back/*背包最多几页*/)))
			if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 1)) then
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "装备")
			else
				if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 2)) then
					call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "材料")
				else
					call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "任务")
				endif
			endif
			call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))))
			call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + "-"))
			set ydul_C = "1"
			loop
				exitwhen ydul_C > 3
				if ((ydul_C == YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl"))) then
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 502, ydul_C)], true)
				else
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 502, ydul_C)], false)
				endif
				set ydul_C = ydul_C + 1
			endloop
			set ydul_A = "1"
			loop
				exitwhen ydul_A > 16
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetLocalPlayer()), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( OperatorIntegerSubtract( ydul_A, 0)))))
				call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[ydul_A], YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")), 1), 0)
				if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") != udg_wp/*空物品栏*/)) then
					if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")) == ITEM_TYPE_CHARGED)) then
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", GetItemCharges( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")))
					else
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", 1)
					endif
					call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量")))
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], true)
				else
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], false)
				endif
				set ydul_A = ydul_A + 1
			endloop
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Func023Func007FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func023Func007", "玩家id", GetConvertedPlayerId( GetLocalPlayer()))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func007", "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func023Func007", "玩家id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func007", "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func023Func007", "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func023Func007", "玩家id10"))))))
	call DzSyncData( "WPLFY", (YDWEGetStringByString("Trig_LuaBag_Func023Func007", "玩家id10") + (YDWEGetStringByString("Trig_LuaBag_Func023Func007", "玩家id1") + "0")))
endfunction

function Trig_LuaBag_Func023Func008FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func023Func008", "玩家id", GetConvertedPlayerId( GetLocalPlayer()))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func008", "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func023Func008", "玩家id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func008", "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func023Func008", "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func023Func008", "玩家id10"))))))
	call DzSyncData( "WPLFY", (YDWEGetStringByString("Trig_LuaBag_Func023Func008", "玩家id10") + (YDWEGetStringByString("Trig_LuaBag_Func023Func008", "玩家id1") + "2")))
endfunction

function Trig_LuaBag_Func023Func009Conditions takes nothing returns nothing
	local integer ydul_A
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( SubStringBJ( DzGetTriggerSyncData(), 1, 2)))
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "页码id", S2I( SubStringBJ( DzGetTriggerSyncData(), 3, 3)))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", YDWEGetIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前页码"))
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", YDWEOperatorInt3( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"), -, 1, +, YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "页码id")))
		if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码") > udg_N_back/*背包最多几页*/)) then
			call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", 1)
		else
			if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码") <= 0)) then
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", 1)
			else
			endif
		endif
		call YDWESaveIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前页码", YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl", YDWEGetIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前物品栏"))
		if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 1)) then
			call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "装备")
		else
			if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 2)) then
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "材料")
			else
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "任务")
			endif
		endif
		call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))))
		call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + "-"))
		if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == GetLocalPlayer())) then
			call DzFrameSetText( udg_UI_BACK/*UI背包*/[801], YDWEOperatorString3( I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码")), "-", I2S( udg_N_back/*背包最多几页*/)))
			set ydul_A = "1"
			loop
				exitwhen ydul_A > 16
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetLocalPlayer()), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( OperatorIntegerSubtract( ydul_A, 0)))))
				call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[ydul_A], YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")), 1), 0)
				if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") != udg_wp/*空物品栏*/)) then
					if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")) == ITEM_TYPE_CHARGED)) then
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", GetItemCharges( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")))
					else
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", 1)
					endif
					call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量")))
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], true)
				else
					call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], false)
				endif
				set ydul_A = ydul_A + 1
			endloop
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Func026Func003Func003Func001Func002Func003Func002Func002Func003T takes nothing returns nothing
	call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetExpiredTimer())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetExpiredTimer())), "dw"))
	call YDLocal3Release()
	call DestroyTimer(GetExpiredTimer())
endfunction

function Trig_LuaBag_Func026Func003Func003Func001Func004Func003Func002Func001Func008Func002Func003T takes nothing returns nothing
	call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetExpiredTimer())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetExpiredTimer())), "dw"))
	call YDLocal3Release()
	call DestroyTimer(GetExpiredTimer())
endfunction

function Trig_LuaBag_Func026Func003Func003Func003Func003Func003Func002Func003T takes nothing returns nothing
	call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetExpiredTimer())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetExpiredTimer())), "dw"))
	call YDLocal3Release()
	call DestroyTimer(GetExpiredTimer())
endfunction

function Trig_LuaBag_Func026Conditions takes nothing returns nothing
	local integer ydul_A
	local timer ydl_timer
	call YDWESaveUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw", GetManipulatingUnit())
	call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", GetManipulatedItem())
	if ((IsUnitInGroup( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"), udg_suoyouren/*物品栏主人*/) == true)) then
		//材料、装备还是任务
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", YDWEGetIntegerByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), "当前页码"))
		if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")) == ITEM_TYPE_PERMANENT)) then
			call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", 0)
			set ydul_A = "1"
			loop
				exitwhen ydul_A > 16
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("装备" + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))) + ("-" + I2S( ydul_A)))))
				if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") == udg_wp/*空物品栏*/)) then
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
						call YDWESaveItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("装备" + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))) + ("-" + I2S( OperatorIntegerSubtract( ydul_A, 0)))), YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
						call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
						call SetItemVisibleBJ( false, YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
						call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
					else
					endif
				else
					call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i"), 1))
					if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i") == 16)) then
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"), 1))
						if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码") > udg_N_back/*背包最多几页*/)) then
							call DisplayTextToPlayer( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")), 0, 0, "TRIGSTR_037")
						else
							call YDWESaveIntegerByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), "当前页码", YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))
							call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
							set ydl_timer = CreateTimer()
							call YDWESaveUnitByString(I2S(YDWEH2I(ydl_timer)), "dw", YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
							call YDWESaveItemByString(I2S(YDWEH2I(ydl_timer)), "wp", YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
							call TimerStart(ydl_timer, "0.50", false, function Trig_LuaBag_Func026Func003Func003Func003Func003Func003Func002Func003T)
						endif
					else
					endif
				endif
				set ydul_A = ydul_A + 1
			endloop
		else
			if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")) == ITEM_TYPE_CHARGED)) then
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", 0)
				set ydul_A = "101"
				loop
					exitwhen ydul_A > 116
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("材料" + (I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码")) + "-")) + I2S( OperatorIntegerSubtract( ydul_A, 100)))))
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") == udg_wp/*空物品栏*/)) then
						if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
							call YDWESaveItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("材料" + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))) + ("-" + I2S( OperatorIntegerSubtract( ydul_A, 100)))), YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
							call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
							call SetItemVisibleBJ( false, YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
							call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
						else
						endif
					else
						if ((GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")) == GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")))) then
							if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
								call DisableTrigger( YDWEGetTriggerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wphq/*物品获取*/"))
								call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
								call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/"), YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
								call EnableTrigger( YDWEGetTriggerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wphq/*物品获取*/"))
								call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
								call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
								call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
							else
								call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i"), 1))
								if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i") == 16)) then
									call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"), 1))
									if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码") > udg_N_back/*背包最多几页*/)) then
										call DisplayTextToPlayer( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")), 0, 0, "TRIGSTR_036")
									else
										call YDWESaveIntegerByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), "当前页码", YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))
										call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
										set ydl_timer = CreateTimer()
										call YDWESaveUnitByString(I2S(YDWEH2I(ydl_timer)), "dw", YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
										call YDWESaveItemByString(I2S(YDWEH2I(ydl_timer)), "wp", YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
										call TimerStart(ydl_timer, "0.50", false, function Trig_LuaBag_Func026Func003Func003Func001Func004Func003Func002Func001Func008Func002Func003T)
									endif
								else
								endif
							endif
						else
						endif
					endif
					set ydul_A = ydul_A + 1
				endloop
			else
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", 0)
				set ydul_A = "201"
				loop
					exitwhen ydul_A > 216
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("任务" + (I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码")) + "-")) + I2S( OperatorIntegerSubtract( ydul_A, 200)))))
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") == udg_wp/*空物品栏*/)) then
						if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
							call YDWESaveItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (("任务" + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))) + ("-" + I2S( OperatorIntegerSubtract( ydul_A, 200)))), YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
							call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
							call SetItemVisibleBJ( false, YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
							call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
						else
						endif
					else
						call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i"), 1))
						if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i") == 16)) then
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"), 1))
							if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码") > udg_N_back/*背包最多几页*/)) then
								call DisplayTextToPlayer( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")), 0, 0, "TRIGSTR_035")
							else
								call YDWESaveIntegerByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), "当前页码", YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))
								call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
								set ydl_timer = CreateTimer()
								call YDWESaveUnitByString(I2S(YDWEH2I(ydl_timer)), "dw", YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
								call YDWESaveItemByString(I2S(YDWEH2I(ydl_timer)), "wp", YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"))
								call TimerStart(ydl_timer, "0.50", false, function Trig_LuaBag_Func026Func003Func003Func001Func002Func003Func002Func002Func003T)
							endif
						else
						endif
					endif
					set ydul_A = ydul_A + 1
				endloop
			endif
		endif
		if ((udg_IsOpenBag[GetConvertedPlayerId( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")))] == true)) then
			if ((GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")) == GetLocalPlayer())) then
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl", YDWEGetIntegerByString( GetPlayerName( GetLocalPlayer()), "当前物品栏"))
				call DzFrameSetText( udg_UI_BACK/*UI背包*/[801], YDWEOperatorString3( I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码")), "-", I2S( udg_N_back/*背包最多几页*/)))
				if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 1)) then
					call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "装备")
				else
					if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 2)) then
						call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "材料")
					else
						call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "任务")
					endif
				endif
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))))
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + "-"))
				set ydul_A = "1"
				loop
					exitwhen ydul_A > 16
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( OperatorIntegerSubtract( ydul_A, 0)))))
					call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[ydul_A], YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")), 1), 0)
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") != udg_wp/*空物品栏*/)) then
						if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")) == ITEM_TYPE_CHARGED)) then
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", GetItemCharges( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")))
						else
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", 1)
						endif
						call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量")))
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], true)
					else
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], false)
					endif
					set ydul_A = ydul_A + 1
				endloop
			else
			endif
		else
		endif
	else
	endif
	set ydl_timer = null
endfunction

function Trig_LuaBag_Func027Conditions takes nothing returns nothing
	call YDWESaveUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw", GetManipulatingUnit())
	call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", GetManipulatedItem())
	if ((IsUnitInGroup( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"), udg_suoyouren/*物品栏主人*/) == true)) then
		if ((GetOwningPlayer( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw")) == GetLocalPlayer())) then
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Func029Func005FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "i", YDWEGetIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( DzGetTriggerUIEventFrame()))))
	call YDWESaveItemByString("Trig_LuaBag_Func029Func005", "wp", udg_wp/*空物品栏*/)
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "wpl", YDWEGetIntegerByString( GetPlayerName( GetLocalPlayer()), "当前物品栏"))
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "当前页码", YDWEGetIntegerByString( GetPlayerName( GetLocalPlayer()), "当前页码"))
	if ((YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "wpl") == 1)) then
		call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", "装备")
	else
		if ((YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "wpl") == 2)) then
			call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", "材料")
		else
			call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", "任务")
		endif
	endif
	call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", (YDWEGetStringByString("Trig_LuaBag_Func029Func005", "物品类型") + I2S( YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "当前页码"))))
	call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", (YDWEGetStringByString("Trig_LuaBag_Func029Func005", "物品类型") + "-"))
	call YDWESaveItemByString("Trig_LuaBag_Func029Func005", "wp", YDWEGetItemByString( GetPlayerName( GetLocalPlayer()), (YDWEGetStringByString("Trig_LuaBag_Func029Func005", "物品类型") + I2S( YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "i")))))
	if ((YDWEGetItemByString("Trig_LuaBag_Func029Func005", "wp") != udg_wp/*空物品栏*/)) then
		if ((GetItemType( YDWEGetItemByString("Trig_LuaBag_Func029Func005", "wp")) == ITEM_TYPE_CHARGED)) then
			call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "数量", GetItemCharges( YDWEGetItemByString("Trig_LuaBag_Func029Func005", "wp")))
		else
			call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "数量", 1)
		endif
		call DzFrameSetText( udg_UI_BACK/*UI背包*/[52], YDWEOperatorString3( YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString("Trig_LuaBag_Func029Func005", "wp")), 4), YDWEOperatorString3( "|n数量：", I2S( YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "数量")), "|n"), YDWEOperatorString3( " ", "|n", YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString("Trig_LuaBag_Func029Func005", "wp")), 3))))
		call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "i"))], I2S( YDWEGetIntegerByString("Trig_LuaBag_Func029Func005", "数量")))
		call DzFrameShow( udg_UI_BACK/*UI背包*/[51], true)
	else
	endif
endfunction

function Trig_LuaBag_Func029Func006FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func006", "i", YDWEGetIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( DzGetTriggerUIEventFrame()))))
	call DzFrameShow( udg_UI_BACK/*UI背包*/[51], false)
endfunction

function Trig_LuaBag_Func029Func007FT takes nothing returns nothing
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func007", "物品id", YDWEGetIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( DzGetTriggerUIEventFrame()))))
	call YDWESaveIntegerByString("Trig_LuaBag_Func029Func007", "玩家id", GetConvertedPlayerId( GetLocalPlayer()))
	call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func029Func007", "玩家id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func029Func007", "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func029Func007", "玩家id10"))))))
	call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "物品id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString("Trig_LuaBag_Func029Func007", "物品id"), 10)))
	call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "物品id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString("Trig_LuaBag_Func029Func007", "物品id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString("Trig_LuaBag_Func029Func007", "物品id10"))))))
	call DzSyncData( "WPXZ", ((YDWEGetStringByString("Trig_LuaBag_Func029Func007", "玩家id10") + YDWEGetStringByString("Trig_LuaBag_Func029Func007", "玩家id1")) + (YDWEGetStringByString("Trig_LuaBag_Func029Func007", "物品id10") + YDWEGetStringByString("Trig_LuaBag_Func029Func007", "物品id1"))))
endfunction

function Trig_LuaBag_Func031Conditions takes nothing returns nothing
	local integer ydul_C
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( SubStringBJ( DzGetTriggerSyncData(), 1, 2)))
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id", S2I( SubStringBJ( DzGetTriggerSyncData(), 3, 4)))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl", YDWEGetIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前物品栏"))
		call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", YDWEGetIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前页码"))
		if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 1)) then
			call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "装备")
		else
			if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 2)) then
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "材料")
			else
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "任务")
			endif
		endif
		call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))))
		call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + "-"))
		call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", YDWEGetItemByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id")))))
		if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
			call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", 0)
			set ydul_C = "0"
			loop
				exitwhen ydul_C > 5
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp1", udg_wp/*空物品栏*/)
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp1", UnitItemInSlot( udg_YR_yingxiong[OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 1)], ydul_C))
				if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp1") != udg_wp/*空物品栏*/)) then
					call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i", OperatorIntegerAdd( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i"), 1))
				else
				endif
				set ydul_C = ydul_C + 1
			endloop
			if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "i") >= 6)) then
				call DisplayTextToPlayer( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")), 0, 0, "TRIGSTR_038")
			else
				call DisableTrigger( YDWEGetTriggerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wphq/*物品获取*/"))
				call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), udg_YR_yingxiong[OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 1)])
				call YDWESaveItemByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id"))), udg_wp/*空物品栏*/)
				call EnableTrigger( YDWEGetTriggerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wphq/*物品获取*/"))
				call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
				if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == GetLocalPlayer())) then
					call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id")], YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")), 1), 0)
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
						if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")) == ITEM_TYPE_CHARGED)) then
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", GetItemCharges( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp")))
						else
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", 1)
						endif
						call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id"))], I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量")))
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id"))], true)
					else
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id"))], false)
					endif
				else
				endif
			endif
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Func034Conditions takes nothing returns nothing
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( SubStringBJ( DzGetTriggerSyncData(), 1, 2)))
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id", S2I( SubStringBJ( DzGetTriggerSyncData(), 3, 4)))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", udg_wp/*空物品栏*/)
		call YDWESaveUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw", udg_YR_yingxiong[OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 1)])
		call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp", UnitItemInSlot( YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"), YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品id")))
		if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp") != udg_wp/*空物品栏*/)) then
			call SetItemPosition( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), 0, 0)
			call UnitAddItemSwapped( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wp"), YDWEGetUnitByString(I2S(YDWEH2I(GetTriggeringTrigger())), "dw"))
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Func035Conditions takes nothing returns nothing
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", GetConvertedPlayerId( DzGetTriggerKeyPlayer()))
	call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id10", I2S( OperatorIntegerDivide( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), 10)))
	call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id1", I2S( OperatorIntegerSubtract( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"), OperatorIntegerMultiply( 10, S2I( YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id10"))))))
	call DzSyncData( "BBKG", ((YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id10") + YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id1")) + "1"))
endfunction

function Trig_LuaBag_Func036Conditions takes nothing returns nothing
	local integer ydul_A
	call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id", S2I( SubStringBJ( DzGetTriggerSyncData(), 1, 2)))
	if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == DzGetTriggerSyncPlayer())) then
		if ((udg_IsOpenBag[YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")] == true)) then
			set udg_IsOpenBag[YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")] = false
		else
			set udg_IsOpenBag[YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")] = true
		endif
		if ((ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")) == GetLocalPlayer())) then
			if ((udg_IsOpenBag[YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id")] == true)) then
				call DzFrameShow( udg_UI_BACK/*UI背包*/[0], true)
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl", YDWEGetIntegerByString( GetPlayerName( GetLocalPlayer()), "当前物品栏"))
				call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码", YDWEGetIntegerByString( GetPlayerName( ConvertedPlayer( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "玩家id"))), "当前页码"))
				if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 1)) then
					call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "装备")
				else
					if ((YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl") == 2)) then
						call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "材料")
					else
						call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", "任务")
					endif
				endif
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "当前页码"))))
				call YDWESaveStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型", (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + "-"))
				set ydul_A = "1"
				loop
					exitwhen ydul_A > 16
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", udg_wp/*空物品栏*/)
					call YDWESaveItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/", YDWEGetItemByString( GetPlayerName( GetLocalPlayer()), (YDWEGetStringByString(I2S(YDWEH2I(GetTriggeringTrigger())), "物品类型") + I2S( OperatorIntegerSubtract( ydul_A, 0)))))
					call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[ydul_A], YDWEGetItemDataString( GetItemTypeId( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")), 1), 0)
					if ((YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/") != udg_wp/*空物品栏*/)) then
						if ((GetItemType( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")) == ITEM_TYPE_CHARGED)) then
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", GetItemCharges( YDWEGetItemByString(I2S(YDWEH2I(GetTriggeringTrigger())), "wpl/*物品栏物品*/")))
						else
							call YDWESaveIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量", 1)
						endif
						call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], I2S( YDWEGetIntegerByString(I2S(YDWEH2I(GetTriggeringTrigger())), "数量")))
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], true)
					else
						call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, ydul_A)], false)
					endif
					set ydul_A = ydul_A + 1
				endloop
			else
				call DzFrameShow( udg_UI_BACK/*UI背包*/[0], false)
			endif
		else
		endif
	else
	endif
endfunction

function Trig_LuaBag_Actions takes nothing returns nothing
	local integer ydul_A
	local integer ydul_B
	local trigger ydl_trigger
	YDLocalInitialize()
	set udg_wp/*空物品栏*/ = CreateItem( 'I000', 0, 0)
	call SetItemVisibleBJ( false, udg_wp/*空物品栏*/)
	set udg_YR_yingxiong[0] = gg_unit_Hamg_0000
	call GroupAddUnitSimple( udg_YR_yingxiong[0], udg_suoyouren/*物品栏主人*/)
	set udg_N_back/*背包最多几页*/ = 99
	//物品栏总框架定位，可修改
	set ydul_A = "1"
	loop
		exitwhen ydul_A > 12
		set udg_UI_x/*背包位置*/[ydul_A] = 0.51
		set udg_UI_y/*背包位置*/[ydul_A] = 0.25
		call YDWESaveIntegerByString( GetPlayerName( ConvertedPlayer( ydul_A)), "当前物品栏", 1)
		call YDWESaveIntegerByString( GetPlayerName( ConvertedPlayer( ydul_A)), "当前页码", 1)
		set ydul_A = ydul_A + 1
	endloop
	set udg_UI_BACK/*UI背包*/[0] = DzCreateFrameByTagName( "BACKDROP", "HEROBEIJING", DzGetGameUI(), "template", 0)
	call DzFrameSetAbsolutePoint( udg_UI_BACK/*UI背包*/[0], 6, udg_UI_x/*背包位置*/[1], udg_UI_y/*背包位置*/[1])
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[0], 0.15, 0.21)
	call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[0], "war3mapImported\\beibao.tga", 0)
	call DzFrameShow( udg_UI_BACK/*UI背包*/[0], false)
	set udg_UI_BACK/*UI背包*/[801] = DzCreateFrameByTagName( "TEXT", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[801], 0.01, 0.01)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[801], 6, udg_UI_BACK/*UI背包*/[0], 6, "0.1206", "0.1925")
	call DzFrameSetFont( udg_UI_BACK/*UI背包*/[801], "war3mapImported\\fonts.ttf", 0.01, 0)
	call DzFrameSetText( udg_UI_BACK/*UI背包*/[801], YDWEOperatorString3( "1", "-", I2S( udg_N_back/*背包最多几页*/)))
	set udg_UI_BACK/*UI背包*/[51] = DzCreateFrameByTagName( "BACKDROP", "HEROBEIJING", DzGetGameUI(), "template", 0)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[51], 6, udg_UI_BACK/*UI背包*/[0], 6, "0.1509", 0.00)
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[51], 0.11, 0.21)
	call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[51], "war3mapImported\\shuoming.tga", 0)
	call DzFrameShow( udg_UI_BACK/*UI背包*/[51], false)
	set udg_UI_BACK/*UI背包*/[52] = DzCreateFrameByTagName( "TEXT", "HEROBEIJING", udg_UI_BACK/*UI背包*/[51], "template", 0)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[52], 6, udg_UI_BACK/*UI背包*/[51], 6, "0.0074", "0.0165")
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[52], 0.09, 0.18)
	call DzFrameSetFont( udg_UI_BACK/*UI背包*/[52], "war3mapImported\\fonts.ttf", 0.01, 0)
	//物品栏格子图片及文本定位
	set ydul_A = "0"
	loop
		exitwhen ydul_A > 3
		set ydul_B = "1"
		loop
			exitwhen ydul_B > 4
			set udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( ydul_A, 4))] = DzCreateFrameByTagName( "BACKDROP", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
			call DzFrameSetSize( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A))], "0.0327", "0.0342")
			call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A))], 6, udg_UI_BACK/*UI背包*/[0], 6, YDWEOperatorReal3( "-0.029", +, "0.0358", *, I2R( ydul_B)), YDWEOperatorReal3( "0.1531", -, "0.0400", *, I2R( ydul_A)))
			call DzFrameSetTexture( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A))], YDWEGetItemDataString( GetItemTypeId( udg_wp/*空物品栏*/), 1), 0)
			set udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( OperatorIntegerAdd( 300, ydul_B), OperatorIntegerMultiply( ydul_A, 4))] = DzCreateFrameByTagName( "TEXT", "HEROBEIJING", udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A))], "template", 0)
			call DzFrameSetSize( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( OperatorIntegerAdd( 300, ydul_B), OperatorIntegerMultiply( 4, ydul_A))], "0.01", "0.01")
			call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( OperatorIntegerAdd( 300, ydul_B), OperatorIntegerMultiply( 4, ydul_A))], 8, udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 0, OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A)))], 8, 0.00, 0.00)
			call DzFrameSetFont( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, OperatorIntegerAdd( OperatorIntegerMultiply( 4, ydul_A), ydul_B))], "war3mapImported\\fonts.ttf", 0.01, 0)
			call DzFrameSetText( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A)))], "1")
			call DzFrameShow( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 300, OperatorIntegerAdd( ydul_B, OperatorIntegerMultiply( 4, ydul_A)))], false)
			set ydul_B = ydul_B + 1
		endloop
		set ydul_A = ydul_A + 1
	endloop
	set ydul_A = "0"
	loop
		exitwhen ydul_A > 2
		set udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)] = DzCreateFrameByTagName( "GLUETEXTBUTTON", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
		call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)], 6, udg_UI_BACK/*UI背包*/[0], 6, OperatorRealAdd( "0.0027", OperatorRealMultiply( "0.032", I2R( ydul_A))), "0.0049")
		call DzFrameSetSize( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)], "0.0303", "0.018")
		set udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 503, ydul_A)] = DzCreateFrameByTagName( "SPRITE", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
		call DzFrameSetModel( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 503, ydul_A)], "shandong.mdx", 0, 0)
		call DzFrameSetAllPoints( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 503, ydul_A)], udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)])
		call YDWESaveIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)])), OperatorIntegerAdd( ydul_A, 1))
		call YDWESaveIntegerByString("Trig_LuaBag_Func022Func001Func008", "物品id", YDWEGetIntegerByString("YDLocal1", "物品id"))
		call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "物品id1", YDWEGetStringByString("YDLocal1", "物品id1"))
		call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "物品id10", YDWEGetStringByString("YDLocal1", "物品id10"))
		call YDWESaveIntegerByString("Trig_LuaBag_Func022Func001Func008", "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
		call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
		call YDWESaveStringByString("Trig_LuaBag_Func022Func001Func008", "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
		if GetLocalPlayer() == GetLocalPlayer() then
			call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 500, ydul_A)], 1, function Trig_LuaBag_Func022Func001Func008FT, false)
		endif
		set ydul_A = ydul_A + 1
	endloop
	call DzFrameShow( udg_UI_BACK/*UI背包*/[504], false)
	call DzFrameShow( udg_UI_BACK/*UI背包*/[505], false)
	set udg_UI_BACK/*UI背包*/[806] = DzCreateFrameByTagName( "GLUETEXTBUTTON", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[806], 6, udg_UI_BACK/*UI背包*/[0], 6, "0.1046", "0.0049")
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[806], "0.0303", "0.018")
	call YDWESaveIntegerByString("Trig_LuaBag_Func022Func007", "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func007", "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
	call YDWESaveStringByString("Trig_LuaBag_Func022Func007", "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
	if GetLocalPlayer() == GetLocalPlayer() then
		call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[806], 1, function Trig_LuaBag_Func022Func007FT, false)
	endif
	set ydl_trigger = CreateTrigger()
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wp", YDWEGetItemByString("YDLocal1", "wp"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "WPZL", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func022Func008Conditions))
	set ydl_trigger = CreateTrigger()
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wpl/*物品栏物品*/", YDWEGetItemByString("YDLocal1", "wpl/*物品栏物品*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "类型id", YDWEGetIntegerByString("YDLocal1", "类型id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "WPQH", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func022Func009Conditions))
	set udg_UI_BACK/*UI背包*/[802] = DzCreateFrameByTagName( "GLUETEXTBUTTON", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[802], 0.01, 0.01)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[802], 6, udg_UI_BACK/*UI背包*/[801], 6, "-0.0073", 0.00)
	set udg_UI_BACK/*UI背包*/[803] = DzCreateFrameByTagName( "GLUETEXTBUTTON", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
	call DzFrameSetSize( udg_UI_BACK/*UI背包*/[803], 0.01, 0.01)
	call DzFrameSetPoint( udg_UI_BACK/*UI背包*/[803], 6, udg_UI_BACK/*UI背包*/[801], 6, "0.0087", 0.00)
	call YDWESaveIntegerByString("Trig_LuaBag_Func023Func007", "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func007", "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func007", "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
	if GetLocalPlayer() == GetLocalPlayer() then
		call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[802], 1, function Trig_LuaBag_Func023Func007FT, false)
	endif
	call YDWESaveIntegerByString("Trig_LuaBag_Func023Func008", "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func008", "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
	call YDWESaveStringByString("Trig_LuaBag_Func023Func008", "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
	if GetLocalPlayer() == GetLocalPlayer() then
		call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[803], 1, function Trig_LuaBag_Func023Func008FT, false)
	endif
	set ydl_trigger = CreateTrigger()
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wpl/*物品栏物品*/", YDWEGetItemByString("YDLocal1", "wpl/*物品栏物品*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "页码id", YDWEGetIntegerByString("YDLocal1", "页码id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "WPLFY", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func023Func009Conditions))
	//所有玩家的单位优先使用本背包
	call YDWESaveTriggerByString("YDLocal1", "wphq/*物品获取*/", CreateTrigger())
	set ydl_trigger = YDWEGetTriggerByString("YDLocal1", "wphq/*物品获取*/")
	call YDWESaveUnitByString(I2S(YDWEH2I(ydl_trigger)), "dw", YDWEGetUnitByString("YDLocal1", "dw"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "i", YDWEGetIntegerByString("YDLocal1", "i"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wp", YDWEGetItemByString("YDLocal1", "wp"))
	call YDWESaveTriggerByString(I2S(YDWEH2I(ydl_trigger)), "wphq/*物品获取*/", YDWEGetTriggerByString("YDLocal1", "wphq/*物品获取*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wpl/*物品栏物品*/", YDWEGetItemByString("YDLocal1", "wpl/*物品栏物品*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页面", YDWEGetIntegerByString("YDLocal1", "当前页面"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
	call TriggerRegisterAnyUnitEventBJ(ydl_trigger, EVENT_PLAYER_UNIT_PICKUP_ITEM)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func026Conditions))
	set ydl_trigger = CreateTrigger()
	call YDWESaveUnitByString(I2S(YDWEH2I(ydl_trigger)), "dw", YDWEGetUnitByString("YDLocal1", "dw"))
	call TriggerRegisterAnyUnitEventBJ(ydl_trigger, EVENT_PLAYER_UNIT_DROP_ITEM)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func027Conditions))
	//注册鼠标靠近物品栏属性显示事件
	set ydul_A = "1"
	loop
		exitwhen ydul_A > 16
		set udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 100, ydul_A)] = DzCreateFrameByTagName( "GLUETEXTBUTTON", "HEROBEIJING", udg_UI_BACK/*UI背包*/[0], "template", 0)
		call DzFrameSetSize( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_A, 100)], "0.0327", "0.0342")
		call DzFrameSetAllPoints( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( ydul_A, 100)], udg_UI_BACK/*UI背包*/[ydul_A])
		call YDWESaveIntegerByString( "wpl/*物品栏按钮*/", I2S( DzF2I( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 100, ydul_A)])), ydul_A)
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "i", YDWEGetIntegerByString("YDLocal1", "i"))
		call YDWESaveItemByString("Trig_LuaBag_Func029Func005", "wp", YDWEGetItemByString("YDLocal1", "wp"))
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func005", "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
		call YDWESaveStringByString("Trig_LuaBag_Func029Func005", "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
		if GetLocalPlayer() == GetLocalPlayer() then
			call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 100, ydul_A)], 2, function Trig_LuaBag_Func029Func005FT, false)
		endif
		if GetLocalPlayer() == GetLocalPlayer() then
			call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 100, ydul_A)], 3, function Trig_LuaBag_Func029Func006FT, false)
		endif
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func007", "物品id", YDWEGetIntegerByString("YDLocal1", "物品id"))
		call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "物品id1", YDWEGetStringByString("YDLocal1", "物品id1"))
		call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "物品id10", YDWEGetStringByString("YDLocal1", "物品id10"))
		call YDWESaveIntegerByString("Trig_LuaBag_Func029Func007", "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
		call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
		call YDWESaveStringByString("Trig_LuaBag_Func029Func007", "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
		if GetLocalPlayer() == GetLocalPlayer() then
			call DzFrameSetScriptByCode( udg_UI_BACK/*UI背包*/[OperatorIntegerAdd( 100, ydul_A)], 12, function Trig_LuaBag_Func029Func007FT, false)
		endif
		set ydul_A = ydul_A + 1
	endloop
	//同步物品被双击事件
	set ydl_trigger = CreateTrigger()
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "i", YDWEGetIntegerByString("YDLocal1", "i"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wp", YDWEGetItemByString("YDLocal1", "wp"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wp1", YDWEGetItemByString("YDLocal1", "wp1"))
	call YDWESaveTriggerByString(I2S(YDWEH2I(ydl_trigger)), "wphq/*物品获取*/", YDWEGetTriggerByString("YDLocal1", "wphq/*物品获取*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "物品id", YDWEGetIntegerByString("YDLocal1", "物品id"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "WPXZ", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func031Conditions))
	//注册并同步物品栏物品被双击事件
	set ydl_trigger = CreateTrigger()
	call YDWESaveUnitByString(I2S(YDWEH2I(ydl_trigger)), "dw", YDWEGetUnitByString("YDLocal1", "dw"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wp", YDWEGetItemByString("YDLocal1", "wp"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "物品id", YDWEGetIntegerByString("YDLocal1", "物品id"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "WPJB", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func034Conditions))
	set ydl_trigger = CreateTrigger()
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "玩家id1", YDWEGetStringByString("YDLocal1", "玩家id1"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "玩家id10", YDWEGetStringByString("YDLocal1", "玩家id10"))
	call DzTriggerRegisterKeyEventTrg(ydl_trigger, 1, 'B')
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func035Conditions))
	set ydl_trigger = CreateTrigger()
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "wpl", YDWEGetIntegerByString("YDLocal1", "wpl"))
	call YDWESaveItemByString(I2S(YDWEH2I(ydl_trigger)), "wpl/*物品栏物品*/", YDWEGetItemByString("YDLocal1", "wpl/*物品栏物品*/"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "当前页码", YDWEGetIntegerByString("YDLocal1", "当前页码"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "数量", YDWEGetIntegerByString("YDLocal1", "数量"))
	call YDWESaveStringByString(I2S(YDWEH2I(ydl_trigger)), "物品类型", YDWEGetStringByString("YDLocal1", "物品类型"))
	call YDWESaveIntegerByString(I2S(YDWEH2I(ydl_trigger)), "玩家id", YDWEGetIntegerByString("YDLocal1", "玩家id"))
	call DzTriggerRegisterSyncData(ydl_trigger, "BBKG", false)
	call TriggerAddCondition( ydl_trigger, Condition(function Trig_LuaBag_Func036Conditions))
	call FlushChildHashtable(YDHT, StringHash("YDLocal1"))
	set ydl_trigger = null
endfunction

//===========================================================================
function InitTrig_LuaBag_ takes nothing returns nothing
	local trigger trg = CreateTrigger()
#ifdef DEBUG
	call YDWESaveTriggerName(trg,"UI4/*背包初始化*/ 复制")
#endif
	call TriggerRegisterTimerEventSingle(trg, 0.01)
	call TriggerAddAction(trg, function Trig_LuaBag_Actions)
endfunction

