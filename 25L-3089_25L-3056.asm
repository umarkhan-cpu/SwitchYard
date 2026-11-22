[org 0x0100]
    jmp start

; ==================== DATA ====================

; ---------- interrupt and keyboard data ----------

oldtimer:           dd 0 ; space for saving old timer isr
oldkb:              dd 0 ; space for saving old keyboard isr
ticks:              dw 0 ; timer ticks counted since the hook
lastseen:           dw 0 ; ticks already processed by the game
lastkey:            db 0 ; scan code of the last key pressed
keyheld:            db 0 ; scan code of the key currently held down

; ---------- game state and settings ----------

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

; ---------- track node tables ----------

; node tables: every cell of the track is a node
; kind: 0 track, 1 switch, 2 station
; data: switch number for a switch, station letter for a station
; node numbers are bytes, so the track can have at most 255 nodes
MAXNODES            equ 256
nodeRow:            times MAXNODES db 0
nodeCol:            times MAXNODES db 0
nodeNext0:          times MAXNODES db 0 ; next node (route 0 for a switch)
nodeNext1:          times MAXNODES db 0 ; route 1 of a switch
nodeKind:           times MAXNODES db 0
nodeData:           times MAXNODES db 0
nodeChar:           times MAXNODES db 0
nodeCount:          dw 0
switchNode:         db 8, 110, 75, 89 ; node of switch 1 to 4
entranceNode:       db 0, 102 ; node of entrance 1 and 2

; straight runs of the track, in the same layout as the project diagram
; each run: row, column, row step, column step, number of cells, character
; the last cell of a run leads to the first cell of the next run
trackRuns:
    db 5, 6, 0, 1, 9, '-'       ; nodes   0-8   entry 1 up to switch 1
    db 4, 14, -1, 0, 2, '|'     ; nodes   9-10  switch 1 route 0 goes up
    db 3, 15, 0, 1, 44, '-'     ; nodes  11-54  direct route to A
    db 6, 14, 1, 0, 2, '|'      ; nodes  55-56  switch 1 route 1 goes down
    db 8, 14, 0, 1, 45, '-'     ; nodes  57-101 shared track, switch 3, 4, C
    db 12, 6, 0, 1, 9, '-'      ; nodes 102-110 entry 2 up to switch 2
    db 13, 14, 1, 0, 2, '|'     ; nodes 111-112 switch 2 route 0 goes down
    db 14, 15, 0, 1, 44, '-'    ; nodes 113-156 direct route to D
    db 11, 14, -1, 0, 3, '|'    ; nodes 157-159 switch 2 route 1 goes up
    db 7, 32, -1, 0, 3, '|'     ; nodes 160-162 switch 3 route 1 goes up
    db 5, 33, 0, 1, 26, '-'     ; nodes 163-188 exit to B
    db 9, 46, 1, 0, 3, '|'      ; nodes 189-191 switch 4 route 1 goes down
    db 11, 47, 0, 1, 12, '-'    ; nodes 192-203 exit to the second D
TRACKRUNS           equ 13

; ---------- switch data ----------

switchState:        db 0, 0, 0, 0 ; selected route (0 or 1) of switch 1 to 4

; ---------- train data ----------

; at most 8 trains at once
; the five train arrays and the three occupancy arrays are kept
; next to each other so that ResetTrains can clear them in one go
tActive:            times 8 db 0 ; 1 if the train is on the track
tNode:              times 8 db 0 ; node the train stands on
tDest:              times 8 db 0 ; destination station letter
tInterval:          times 8 db 0 ; ticks between two moves of this train
tCount:             times 8 db 0 ; ticks left until the next move
occ:                times MAXNODES db 0 ; node is occupied now
oldocc:             times MAXNODES db 0 ; node was occupied at start of the update
claimed:            times MAXNODES db 0 ; node claimed by a train in this update
reach1:             db 'A', 'B', 'C', 'D' ; stations reachable from entry 1
reach2:             db 'B', 'C', 'D' ; stations reachable from entry 2
rndseed:            dw 1 ; seed of the random number generator

; ---------- strings ----------

strTitle:           db 'SWITCHYARD', 0
strIn1:             db 'IN1', 0
strIn2:             db 'IN2', 0
strScore:           db 'Score:', 0
strMistakes:        db 'Mistakes:', 0
strTime:            db 'Time:', 0
strHelp1:           db 'Keys 1-4 toggle switches 1-4.  Esc quits.', 0
strHelp2:           db 'Player 1: keys 1, 2.  Player 2: keys J, K.  Esc quits.', 0
strHelp3:           db 'A train shows its destination letter. Green route is selected.', 0
strMenu1:           db '1 - Single player', 0
strMenu2:           db '2 - Two player co-op', 0
strMenu3:           db 'Esc - Exit', 0
strWin:             db 'YOU WIN!', 0
strLose:            db 'GAME OVER', 0
strReplay:          db 'R - Replay      Esc - Exit', 0

; ==================== SUBROUTINES ====================

; ---------- screen helpers ----------

; subroutine to clear the screen
clrscr:
    push es
    push ax
    push cx
    push di
    mov ax, 0xb800
    mov es, ax ; point es to video base
    xor di, di ; point di to top left column
    mov ax, 0x0720 ; space char in normal attribute
    mov cx, 2000 ; number of screen locations
    cld ; auto increment mode
    rep stosw ; clear the whole screen
    pop di
    pop cx
    pop ax
    pop es
    ret

; subroutine to put one character on the screen
; input: dh=row dl=column al=character ah=attribute
PutChar:
    push es
    push di
    push ax
    push bx
    mov bx, ax ; save character and attribute
    mov al, 80 ; columns per row
    mul dh ; ax = row * 80
    mov di, ax
    mov al, dl
    xor ah, ah
    add di, ax ; add column
    shl di, 1 ; turn into byte offset
    mov ax, 0xb800
    mov es, ax ; point es to video base
    mov [es:di], bx ; write character and attribute
    pop bx
    pop ax
    pop di
    pop es
    ret

; subroutine to print a null terminated string
; input: dh=row dl=column ah=attribute si=address of string
PrintStr:
    push ax
    push bx
    push dx
    push si
    mov bl, ah ; keep the attribute in bl
printnext:
    mov al, [si] ; load next char of string
    cmp al, 0 ; is it the null
    je printend
    mov ah, bl
    call PutChar
    inc si ; next char
    inc dl ; next column
    jmp printnext
printend:
    pop si
    pop dx
    pop bx
    pop ax
    ret

; subroutine to print a decimal number with leading zeros
; input: dh=row dl=column ax=number cx=digits bl=attribute
PrintNum:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov si, dx ; save screen position
    mov di, 10 ; use base 10 for division
    mov bh, cl ; save digit count
nextdigit:
    xor dx, dx ; zero upper half of dividend
    div di ; divide by 10
    add dl, 0x30 ; convert digit into ascii value
    push dx ; save ascii value on stack
    loop nextdigit ; repeat for all digits
    mov cl, bh ; reload digit count
    mov dx, si ; reload screen position
nextpos:
    pop ax ; remove a digit from the stack
    mov ah, bl ; attach the attribute
    call PutChar
    inc dl ; next column
    loop nextpos
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; subroutine to find the attribute of a station letter
; input: al=letter  output: ah=attribute (colour depends on the letter)
LetterAttr:
    push cx
    mov ah, al
    sub ah, 0x40 ; A=1, B=2, C=3, D=4
    mov cl, 4
    shl ah, cl ; background colour
    or ah, 0x0F ; bright white letter
    pop cx
    ret

; ---------- interrupts and keyboard ----------

; timer interrupt service routine
; only counts ticks, then chains to the old isr
timer:
    inc word [cs:ticks] ; count one more tick
    jmp far [cs:oldtimer] ; old isr sends the EOI

; keyboard interrupt service routine
; remembers press codes, ignores the repeat of a held key
kbisr:
    push ax
    in al, 0x60 ; read scan code from keyboard port
    test al, 0x80 ; is it a release code
    jnz kbrelease ; yes, handle release
    cmp al, [cs:keyheld] ; is this key already held down
    je kbexit ; yes, ignore the repeat
    mov [cs:keyheld], al ; remember the held key
    mov [cs:lastkey], al ; pass the key to the game
    jmp kbexit
kbrelease:
    and al, 0x7F ; remove the release bit
    cmp al, [cs:keyheld] ; is it the held key
    jne kbexit ; no, leave it
    mov byte [cs:keyheld], 0 ; key is no longer held
kbexit:
    mov al, 0x20
    out 0x20, al ; send EOI to PIC
    pop ax
    iret

; subroutine to hook the timer and keyboard interrupts
InstallInterrupts:
    push ax
    push es
    xor ax, ax
    mov es, ax ; point es to IVT base
    mov ax, [es:8*4]
    mov [oldtimer], ax ; save offset of old timer routine
    mov ax, [es:8*4+2]
    mov [oldtimer+2], ax ; save segment of old timer routine
    mov ax, [es:9*4]
    mov [oldkb], ax ; save offset of old keyboard routine
    mov ax, [es:9*4+2]
    mov [oldkb+2], ax ; save segment of old keyboard routine
    cli ; disable interrupts
    mov word [es:8*4], timer ; store offset at n*4
    mov [es:8*4+2], cs ; store segment at n*4+2
    mov word [es:9*4], kbisr ; store offset at n*4
    mov [es:9*4+2], cs ; store segment at n*4+2
    sti ; enable interrupts
    pop es
    pop ax
    ret

; subroutine to restore the interrupt vectors saved at start
RestoreInterrupts:
    push ax
    push es
    xor ax, ax
    mov es, ax ; point es to IVT base
    cli ; disable interrupts
    mov ax, [oldtimer]
    mov [es:8*4], ax ; restore old timer offset
    mov ax, [oldtimer+2]
    mov [es:8*4+2], ax ; restore old timer segment
    mov ax, [oldkb]
    mov [es:9*4], ax ; restore old keyboard offset
    mov ax, [oldkb+2]
    mov [es:9*4+2], ax ; restore old keyboard segment
    sti ; enable interrupts
    pop es
    pop ax
    ret

; subroutine to read the last key pressed
; returns scan code in al, zero if no key was pressed
GetKey:
    xor al, al
    xchg al, [lastkey] ; read the key and clear it
    ret

; ---------- track building ----------

; subroutine to append a straight run of cells to the node tables
; input: dh=row dl=col ah=row step al=column step cx=count bl=character
; destroys ax
AddRun:
    push si
    push di
    push dx
    push cx
    mov si, [nodeCount] ; index of first new node
    mov di, ax ; keep the steps in di
addnode:
    mov [nodeRow+si], dh
    mov [nodeCol+si], dl
    mov [nodeChar+si], bl
    mov ax, si
    inc ax
    mov [nodeNext0+si], al ; next node is the following one
    mov byte [nodeNext1+si], 0xFF
    mov byte [nodeKind+si], 0
    mov byte [nodeData+si], 0
    mov ax, di
    add dh, ah ; move row
    add dl, al ; move column
    inc si
    loop addnode
    mov [nodeCount], si
    pop cx
    pop dx
    pop di
    pop si
    ret

; subroutine to mark a node as a switch
; input: bx=node al=switch number (0-3) dl=node of route 1
MarkSwitch:
    mov byte [nodeKind+bx], 1
    mov [nodeData+bx], al
    mov [nodeNext1+bx], dl
    ret

; subroutine to mark a node as a station
; input: bx=node al=station letter
MarkStation:
    mov byte [nodeKind+bx], 2
    mov [nodeData+bx], al
    ret

; subroutine to build the fixed track from the run table
InitTrack:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov word [nodeCount], 0
    mov si, trackRuns
    mov di, TRACKRUNS
nextrun:
    mov dh, [si] ; row
    mov dl, [si+1] ; column
    mov ah, [si+2] ; row step
    mov al, [si+3] ; column step
    mov cl, [si+4] ; number of cells
    xor ch, ch
    mov bl, [si+5] ; character
    call AddRun
    add si, 6 ; next run
    dec di
    jnz nextrun
    mov byte [nodeNext0+159], 57 ; branch of switch 2 joins shared track
    mov byte [nodeChar+10], '+' ; corners
    mov byte [nodeChar+57], '+'
    mov byte [nodeChar+112], '+'
    mov byte [nodeChar+162], '+'
    mov byte [nodeChar+191], '+'
    mov bx, 8
    mov al, 0
    mov dl, 55
    call MarkSwitch ; switch 1: A or shared track
    mov bx, 110
    mov al, 1
    mov dl, 157
    call MarkSwitch ; switch 2: D or shared track
    mov bx, 75
    mov al, 2
    mov dl, 160
    call MarkSwitch ; switch 3: continue or B
    mov bx, 89
    mov al, 3
    mov dl, 189
    call MarkSwitch ; switch 4: C or D
    mov bx, 54
    mov al, 'A'
    call MarkStation
    mov bx, 188
    mov al, 'B'
    call MarkStation
    mov bx, 101
    mov al, 'C'
    call MarkStation
    mov bx, 156
    mov al, 'D'
    call MarkStation
    mov bx, 203
    mov al, 'D'
    call MarkStation
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------- switches ----------

; subroutine to set every switch to route 0
InitSwitches:
    push ax
    xor al, al
    mov [switchState], al
    mov [switchState+1], al
    mov [switchState+2], al
    mov [switchState+3], al
    pop ax
    ret

; subroutine to toggle switches according to the key pressed
; input: al=scan code (zero means no key)
; single player: keys 1-4 -> switches 1-4
; co-op: keys 1, 2 -> switches 1, 2 and keys J, K -> switches 3, 4
HandleInput:
    push ax
    push bx
    cmp byte [gameMode], 2
    je coopkeys
    cmp al, 0x02 ; key 1
    jb inputend
    cmp al, 0x05 ; key 4
    ja inputend
    sub al, 0x02 ; switch index 0-3
    mov bl, al
    xor bh, bh
    jmp toggle
coopkeys:
    mov bx, 0
    cmp al, 0x02 ; key 1
    je toggle
    mov bx, 1
    cmp al, 0x03 ; key 2
    je toggle
    mov bx, 2
    cmp al, 0x24 ; key J
    je toggle
    mov bx, 3
    cmp al, 0x25 ; key K
    jne inputend
toggle:
    xor byte [switchState+bx], 1 ; flip the selected route
inputend:
    pop bx
    pop ax
    ret

; ---------- trains ----------

; subroutine to get a pseudo random number
; input: cx=limit  output: ax = number from 0 to cx-1
RandomMod:
    push bx
    push dx
    mov ax, [rndseed]
    mov bx, 25173
    mul bx
    add ax, 13849
    mov [rndseed], ax ; next seed
    mov al, ah ; use the better upper byte
    xor ah, ah
    xor dx, dx
    div cx ; remainder is the random number
    mov ax, dx
    pop dx
    pop bx
    ret

; subroutine to remove all trains
ResetTrains:
    push ax
    push cx
    push di
    push es
    push ds
    pop es ; es = ds for string instructions
    cld
    xor al, al
    mov di, tActive
    mov cx, 40 ; five arrays of eight bytes
    rep stosb
    mov di, occ
    mov cx, 3*MAXNODES ; three arrays of MAXNODES bytes
    rep stosb
    pop es
    pop di
    pop cx
    pop ax
    ret

; subroutine to spawn one train at a free entrance
; does nothing if all trains are in use or both entrances are occupied
SpawnTrain:
    push ax
    push bx
    push cx
    push si
    push di
    xor si, si ; look for a free train slot
findslot:
    cmp byte [tActive+si], 0
    je gotslot
    inc si
    cmp si, 8
    jne findslot
    jmp spawnend ; all trains are in use
gotslot:
    mov cx, 2
    call RandomMod ; choose entrance 0 or 1
    mov di, ax
    mov bl, [entranceNode+di]
    xor bh, bh
    cmp byte [occ+bx], 0 ; is the entrance free
    je entranceok
    xor di, 1 ; try the other entrance
    mov bl, [entranceNode+di]
    xor bh, bh
    cmp byte [occ+bx], 0
    jne spawnend ; both entrances are occupied
entranceok:
    mov [tNode+si], bl
    mov byte [occ+bx], 1
    cmp di, 0
    jne dest2
    mov cx, 4 ; entry 1 reaches A, B, C, D
    call RandomMod
    mov bx, ax
    mov al, [reach1+bx]
    jmp setdest
dest2:
    mov cx, 3 ; entry 2 reaches B, C, D
    call RandomMod
    mov bx, ax
    mov al, [reach2+bx]
setdest:
    mov [tDest+si], al
    mov al, [moveInterval]
    mov [tInterval+si], al
    mov [tCount+si], al
    mov byte [tActive+si], 1
spawnend:
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; subroutine to try to advance one train by one cell
; input: si=train index
; the cell must be empty at the start of the update and not claimed
TryMove:
    push ax
    push bx
    push dx
    push di
    mov bl, [tNode+si]
    xor bh, bh ; bx = current node
    mov al, [nodeNext0+bx] ; normal next node
    cmp byte [nodeKind+bx], 1
    jne gotnext
    mov dl, [nodeData+bx] ; on a switch: follow selected route
    xor dh, dh
    mov di, dx
    cmp byte [switchState+di], 0
    je gotnext
    mov al, [nodeNext1+bx]
gotnext:
    mov dl, al
    xor dh, dh
    mov di, dx ; di = next node
    cmp byte [nodeKind+di], 2
    je arrive ; next node is a station
    cmp byte [oldocc+di], 0
    jne trydone ; was occupied, wait
    cmp byte [claimed+di], 0
    jne trydone ; claimed by another train, wait
    mov byte [claimed+di], 1 ; claim the cell
    mov byte [occ+bx], 0 ; leave the old cell
    mov byte [occ+di], 1 ; enter the new cell
    mov [tNode+si], dl
    jmp trydone
arrive:
    mov byte [occ+bx], 0 ; train leaves the track
    mov byte [tActive+si], 0
    mov al, [nodeData+di] ; letter of the station reached
    cmp al, [tDest+si]
    jne wrongstation
    call AddScore ; matching station
    jmp trydone
wrongstation:
    call AddMistake
trydone:
    pop di
    pop dx
    pop bx
    pop ax
    ret

; subroutine to run one movement update for all trains
MoveTrains:
    push ax
    push cx
    push si
    push di
    push es
    push ds
    pop es ; es = ds for string instructions
    cld
    mov si, occ
    mov di, oldocc
    mov cx, MAXNODES
    rep movsb ; remember occupancy at start of update
    mov di, claimed
    xor al, al
    mov cx, MAXNODES
    rep stosb ; nothing is claimed yet
    xor si, si ; first train
nexttrain:
    cmp byte [tActive+si], 0
    je trainskip
    dec byte [tCount+si] ; one more tick passed
    jnz trainskip ; not its turn yet
    mov al, [tInterval+si]
    mov [tCount+si], al ; wait a full interval again
    call TryMove
trainskip:
    inc si
    cmp si, 8
    jne nexttrain
    pop es
    pop di
    pop si
    pop cx
    pop ax
    ret

; subroutine to halve the interval of every train on the track
; the interval never goes below one tick
HalveTrainIntervals:
    push ax
    push si
    xor si, si
halveloop:
    cmp byte [tActive+si], 0
    je halvenext
    shr byte [tInterval+si], 1
    jnz halveok
    mov byte [tInterval+si], 1
halveok:
    mov al, [tInterval+si]
    cmp [tCount+si], al
    jbe halvenext
    mov [tCount+si], al ; do not wait longer than the new interval
halvenext:
    inc si
    cmp si, 8
    jne halveloop
    pop si
    pop ax
    ret

; ---------- game logic ----------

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
    mov byte [spawnInterval], 50 ; normal spawn rate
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
    shr byte [spawnInterval], 1 ; spawn twice as often so that the
    jnz spawnok                 ; faster trains still fill the track
    mov byte [spawnInterval], 1
spawnok:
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

; ---------- drawing ----------

; subroutine to find the train standing on a node
; input: si=node  output: carry set and al=destination letter if a train is there
TrainLetter:
    push bx
    push cx
    mov cx, si ; cl = node to look for
    xor bx, bx ; train index
findtrain:
    cmp byte [tActive+bx], 0
    je findnext
    cmp [tNode+bx], cl
    je foundtrain
findnext:
    inc bx
    cmp bx, 8
    jne findtrain
    clc ; no train on this node
    jmp findend
foundtrain:
    mov al, [tDest+bx]
    stc ; train found
findend:
    pop cx
    pop bx
    ret

; subroutine to find the colour of a plain track cell
; the first cell of the selected route of a switch is green, of the other route red
; input: si=node  output: ah=attribute
RouteAttr:
    push bx
    push cx
    push di
    mov ah, 0x07 ; normal attribute
    mov cx, si ; cl = node to look for
    xor bx, bx ; switch index
routeloop:
    mov di, [switchNode+bx]
    and di, 0x00FF ; di = node of the switch
    cmp [nodeNext0+di], cl
    jne checkr1
    mov ah, 0x04 ; first cell of route 0: red
    cmp byte [switchState+bx], 0
    jne routedone
    mov ah, 0x0A ; green when route 0 is selected
    jmp routedone
checkr1:
    cmp [nodeNext1+di], cl
    jne routenext
    mov ah, 0x04 ; first cell of route 1: red
    cmp byte [switchState+bx], 1
    jne routedone
    mov ah, 0x0A ; green when route 1 is selected
    jmp routedone
routenext:
    inc bx
    cmp bx, 4
    jne routeloop
routedone:
    pop di
    pop cx
    pop bx
    ret

; subroutine to draw every cell of the track, switches and trains
; each cell is written once per frame with its final character and colour,
; so no cell shows a wrong colour for a moment (that caused flicker)
; priority: train, switch box, station letter, route colour, plain track
DrawTrack:
    push ax
    push dx
    push si
    xor si, si ; start from node 0
drawnode:
    cmp si, [nodeCount]
    je drawtrackend
    mov dh, [nodeRow+si]
    mov dl, [nodeCol+si]
    cmp byte [occ+si], 0
    je notrain
    call TrainLetter ; al = letter of the train on this cell
    jnc notrain
    call LetterAttr
    jmp putnode
notrain:
    cmp byte [nodeKind+si], 1
    jne notswitch
    mov al, [nodeData+si]
    add al, '1' ; switch number as a character
    mov ah, 0x6F ; white on brown box
    jmp putnode
notswitch:
    cmp byte [nodeKind+si], 2
    jne notstation
    mov al, [nodeData+si] ; station letter
    call LetterAttr
    jmp putnode
notstation:
    mov al, [nodeChar+si]
    call RouteAttr ; green, red or normal
putnode:
    call PutChar
    inc si
    jmp drawnode
drawtrackend:
    pop si
    pop dx
    pop ax
    ret

; subroutine to draw the score, mistakes and time
DrawStatus:
    push ax
    push bx
    push cx
    push dx
    push si
    mov ah, 0x0E
    mov dx, 0x0102
    mov si, strScore
    call PrintStr
    mov dx, 0x0110
    mov si, strMistakes
    call PrintStr
    mov dx, 0x0122
    mov si, strTime
    call PrintStr
    mov bl, 0x0F
    mov cx, 3
    mov dx, 0x0109
    mov ax, [score]
    call PrintNum
    mov dx, 0x011A
    mov ax, [mistakes]
    call PrintNum
    mov cx, 4
    mov dx, 0x0128
    mov ax, [elapsedTime]
    call PrintNum
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; subroutine to draw the parts of the screen that never change
DrawFrame:
    push ax
    push dx
    push si
    call clrscr
    mov ah, 0x0E
    mov dx, 0x0022
    mov si, strTitle
    call PrintStr
    mov dx, 0x0502
    mov si, strIn1
    call PrintStr
    mov dx, 0x0C02 ; row 12, next to entrance 2
    mov si, strIn2
    call PrintStr
    mov ah, 0x07
    mov dx, 0x1502
    mov si, strHelp3
    call PrintStr
    mov dx, 0x1702
    mov si, strHelp1
    cmp byte [gameMode], 2
    jne drawhelp
    mov si, strHelp2
drawhelp:
    call PrintStr
    pop si
    pop dx
    pop ax
    ret

; subroutine to draw the main menu
DrawMenu:
    push ax
    push dx
    push si
    call clrscr
    mov ah, 0x0E
    mov dx, 0x0822
    mov si, strTitle
    call PrintStr
    mov ah, 0x07
    mov dx, 0x0B1C
    mov si, strMenu1
    call PrintStr
    mov dx, 0x0C1C
    mov si, strMenu2
    call PrintStr
    mov dx, 0x0E1C
    mov si, strMenu3
    call PrintStr
    pop si
    pop dx
    pop ax
    ret

; subroutine to show the result and the replay or exit choice
DrawResult:
    push ax
    push dx
    push si
    mov ah, 0x2F ; white on green
    mov si, strWin
    cmp byte [gameResult], 1
    je showresult
    mov ah, 0x4F ; white on red
    mov si, strLose
showresult:
    mov dx, 0x1220
    call PrintStr
    mov ah, 0x0F
    mov dx, 0x1318
    mov si, strReplay
    call PrintStr
    pop si
    pop dx
    pop ax
    ret

; subroutine to draw track, switches, trains and status
DrawGame:
    call DrawTrack ; track, switches, route colours and trains in one pass
    call DrawStatus
    ret

; ==================== MAIN PROGRAM ====================

start:
    call InstallInterrupts ; hook timer and keyboard
    call InitTrack ; build the track tables
menu:
    call DrawMenu ; show the main menu
menuwait:
    call GetKey
    cmp al, 0x01 ; is it Esc
    je quit
    cmp al, 0x02 ; is it key 1
    je single
    cmp al, 0x03 ; is it key 2
    jne menuwait ; no, wait for another key
    mov byte [gameMode], 2 ; two player co-op
    jmp playgame
single:
    mov byte [gameMode], 1 ; single player
playgame:
    call ResetGame ; reset trains, switches, counters
    call DrawFrame ; draw the fixed screen parts
gameloop:
    call GetKey
    cmp al, 0x01 ; is it Esc
    je quit
    call HandleInput ; toggle switches if a switch key
    mov ax, [ticks]
    cmp ax, [lastseen] ; has a new tick come
    je gameloop ; no, keep polling
    inc word [lastseen] ; this tick is being processed
    call GameTick ; time, spawning, movement, checks
    call DrawGame ; draw track, switches, trains, status
    cmp byte [gameResult], 0 ; is the game over
    je gameloop ; no, continue
    call DrawResult ; show win or lose message
resultwait:
    call GetKey
    cmp al, 0x01 ; is it Esc
    je quit
    cmp al, 0x13 ; is it R
    je playgame ; replay
    jmp resultwait
quit:
    call RestoreInterrupts ; give back the vectors to DOS
    call clrscr
    mov ax, 0x4c00 ; terminate program
    int 0x21
