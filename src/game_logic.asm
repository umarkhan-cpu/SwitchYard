; game_logic.asm - mode, score, mistakes, timer, speed increase, win and lose

gameMode:           db 1 ; 1 single player, 2 two player co-op
score:              dw 0 ; correct deliveries
mistakes:           dw 0 ; wrong deliveries
elapsedTime:        dw 0 ; seconds since the game started
secondTicks:        db 0 ; ticks counted towards the next second
moveInterval:       db 6 ; ticks between moves of newly spawned trains
speedBoostApplied:  db 0 ; one-time speed increase done
spawnInterval:      db 50 ; ticks between two spawn attempts
spawnCount:         db 1 ; ticks left until the next spawn attempt
winTarget:          dw 10 ; deliveries needed to win
boostTarget:        dw 6 ; deliveries that trigger the speed increase
loseTarget:         dw 5 ; mistakes that lose the game
gameResult:         db 0 ; 0 running, 1 win, 2 lose

; subroutine to reset trains, switches, counters and timer
ResetGame:
    push ax
    call InitSwitches
    call ResetTrains
    mov word [score], 0
    mov word [mistakes], 0
    mov word [elapsedTime], 0
    mov byte [secondTicks], 0
    mov byte [moveInterval], 6
    mov byte [speedBoostApplied], 0
    mov byte [spawnCount], 1 ; first train comes at once
    mov byte [gameResult], 0
    mov word [winTarget], 10
    mov word [boostTarget], 6
    cmp byte [gameMode], 2
    jne resetmode
    mov word [winTarget], 20 ; co-op needs more deliveries
    mov word [boostTarget], 12
resetmode:
    mov ax, [ticks]
    mov [lastseen], ax ; ignore ticks counted so far
    or ax, 1
    mov [rndseed], ax ; seed the random numbers with the time
    pop ax
    ret

; subroutine to apply the one-time speed increase
ApplySpeedBoost:
    mov byte [speedBoostApplied], 1
    shr byte [moveInterval], 1 ; halve the interval for new trains
    jnz boostok
    mov byte [moveInterval], 1 ; minimum of one tick
boostok:
    call HalveTrainIntervals ; halve it for trains on the track
    ret

; subroutine called when a train reaches its matching station
AddScore:
    push ax
    inc word [score]
    cmp byte [speedBoostApplied], 0
    jne scoreend ; already done once
    mov ax, [score]
    cmp ax, [boostTarget]
    jb scoreend
    call ApplySpeedBoost
scoreend:
    pop ax
    ret

; subroutine called when a train reaches a wrong station
AddMistake:
    inc word [mistakes]
    ret

; subroutine to check the win and lose conditions
CheckGameOver:
    push ax
    mov ax, [score]
    cmp ax, [winTarget]
    jb checklose
    mov byte [gameResult], 1 ; win
    jmp checkend
checklose:
    mov ax, [mistakes]
    cmp ax, [loseTarget]
    jb checkend
    mov byte [gameResult], 2 ; lose
checkend:
    pop ax
    ret

; subroutine to run one timer tick of the game
GameTick:
    push ax
    inc byte [secondTicks]
    cmp byte [secondTicks], 18 ; about 18.2 ticks per second
    jne tickspawn
    mov byte [secondTicks], 0
    inc word [elapsedTime]
tickspawn:
    dec byte [spawnCount]
    jnz tickmove
    mov al, [spawnInterval]
    mov [spawnCount], al
    call SpawnTrain
tickmove:
    call MoveTrains
    call CheckGameOver
    pop ax
    ret

; subroutine to draw track, switches, trains and status
DrawGame:
    call DrawTrack
    call DrawSwitches
    call DrawTrains
    call DrawStatus
    ret
