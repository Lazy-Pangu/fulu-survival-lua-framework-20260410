function KKWE_GameVictory takes nothing returns nothing
    local integer i = 0
    local player p = null
    loop
        exitwhen i > 11
        set p = Player(i)
        if GetPlayerSlotState(p) == PLAYER_SLOT_STATE_PLAYING and GetPlayerController(p) == MAP_CONTROL_USER then
            call CustomVictoryBJ(p, true, true)
        endif
        set i = i + 1
    endloop
    set p = null
endfunction

function KKWE_GameDefeat takes nothing returns nothing
    local integer i = 0
    local player p = null
    loop
        exitwhen i > 11
        set p = Player(i)
        if GetPlayerSlotState(p) == PLAYER_SLOT_STATE_PLAYING and GetPlayerController(p) == MAP_CONTROL_USER then
            call CustomDefeatBJ(p, "任务失败")
        endif
        set i = i + 1
    endloop
    set p = null
endfunction
