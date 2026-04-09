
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
// Trigger: xhpdj/*可充物品叠加*/ 复制
//===========================================================================
function Trig_LuaStack_Conditions takes nothing returns boolean
	return ((GetItemType( GetManipulatedItem()) == ITEM_TYPE_CHARGED))
endfunction

function Trig_LuaStack_Actions takes nothing returns nothing
	set bj_forLoopAIndex = 0
	set bj_forLoopAIndexEnd = 5
	loop
		exitwhen bj_forLoopAIndex > bj_forLoopAIndexEnd
		if (((UnitItemInSlot( GetTriggerUnit(), bj_forLoopAIndex) != GetManipulatedItem()) and (GetItemTypeId( UnitItemInSlot( GetTriggerUnit(), bj_forLoopAIndex)) == GetItemTypeId( GetManipulatedItem())))) then
			call SetItemCharges( UnitItemInSlot( GetTriggerUnit(), bj_forLoopAIndex), OperatorIntegerAdd( GetItemCharges( GetManipulatedItem()), GetItemCharges( UnitItemInSlot( GetTriggerUnit(), bj_forLoopAIndex))))
			call RemoveItem( GetManipulatedItem())
		else
		endif
		set bj_forLoopAIndex = bj_forLoopAIndex + 1
	endloop
endfunction

//===========================================================================
function InitTrig_LuaStack_ takes nothing returns nothing
	local trigger trg = CreateTrigger()
#ifdef DEBUG
	call YDWESaveTriggerName(trg,"xhpdj/*可充物品叠加*/ 复制")
#endif
	call TriggerRegisterAnyUnitEventBJ(trg, EVENT_PLAYER_UNIT_PICKUP_ITEM)
	call TriggerAddCondition(trg, Condition(function Trig_LuaStack_Conditions))
	call TriggerAddAction(trg, function Trig_LuaStack_Actions)
endfunction

