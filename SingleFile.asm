[org 0x0100]
    jmp start

; ==================== DATA ====================

; ---------- interrupt and keyboard data ----------

oldtimer:           dd 0
oldkb:              dd 0
ticks:              dw 0
lastseen:           dw 0 ; ticks already processed by the game
lastkey:            db 0
keyheld:            db 0 ; key currently held down

; ---------- game state and settings ----------

gameMode:           db 1 ; 1 single player, 2 two player co-op
score:              dw 0
mistakes:           dw 0
elapsedTime:        dw 0
secondTicks:        db 0
moveInterval:       db 6
moveCount:          db 6
spawnInterval:      db 50
spawnCount:         db 1
boostDone:          db 0
winTarget:          dw 10
boostTarget:        dw 6
gameResult:         db 0 ; 0 running, 1 win, 2 lose

; ---------- track node tables ----------

; kind: 0 track, 1 switch, 2 station
; data: switch number for a switch, station letter for a station
nodeRow:            times 256 db 0
nodeCol:            times 256 db 0
nodeNext0:          times 256 db 0
nodeNext1:          times 256 db 0
nodeKind:           times 256 db 0
nodeData:           times 256 db 0
nodeChar:           times 256 db 0
nodeCount:          dw 0

switchNode:         db 8, 110, 75, 89
entranceNode:       db 0, 102

; track runs: row, column, direction (0 right, 1 up, 2 down), cells
trackRuns:
    db 5, 6, 0, 9
    db 4, 14, 1, 2
    db 3, 15, 0, 44
    db 6, 14, 2, 2
    db 8, 14, 0, 45
    db 12, 6, 0, 9
    db 13, 14, 2, 2
    db 14, 15, 0, 44
    db 11, 14, 1, 3
    db 7, 32, 1, 3
    db 5, 33, 0, 26
    db 9, 46, 2, 3
    db 11, 47, 0, 12

; ---------- switch data ----------

switchState:        db 0, 0, 0, 0

; ---------- train data ----------

tActive:            times 8 db 0
tNode:              times 8 db 0
tDest:              times 8 db 0

occ:                times 256 db 0
oldocc:             times 256 db 0 ; occ at the start of a move update
claimed:            times 256 db 0 ; node entered in this update

reach1:             db 'A', 'B', 'C', 'D'
reach2:             db 'B', 'C', 'D'
rndseed:            dw 1

letterColour:       db 0x1F, 0x2F, 0x3F, 0x4F ; A blue, B green, C cyan, D red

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

clrscr:
    push es
    push ax
    push di
    mov ax, 0xb800
    mov es, ax
    mov di, 0
clrnext:
    mov word [es:di], 0x0720
    add di, 2
    cmp di, 4000
    jne clrnext
    pop di
    pop ax
    pop es
    ret

; input: dh=row, dl=column, al=char, ah=attribute
PutChar:
    push es
    push bx
    push di
    push ax
    mov al, 80
    mul dh ; ax = row * 80
    mov bl, dl
    mov bh, 0
    add ax, bx
    shl ax, 1 ; two bytes per cell
    mov di, ax
    mov ax, 0xb800
    mov es, ax
    pop ax
    mov [es:di], ax
    pop di
    pop bx
    pop es
    ret

; input: dh=row, dl=column, ah=attribute, si=string ending with 0
PrintStr:
    push ax
    push dx
    push si
printnext:
    mov al, [si]
    cmp al, 0
    je printend
    call PutChar
    inc si
    inc dl
    jmp printnext
printend:
    pop si
    pop dx
    pop ax
    ret

; input: dh=row, dl=column, ax=number, cx=digits
PrintNum:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov di, dx
    mov si, cx
    mov bx, 10
nextdigit:
    mov dx, 0
    div bx
    add dl, 0x30
    push dx
    loop nextdigit
    mov cx, si
    mov dx, di
nextpos:
    pop ax
    mov ah, 0x0F
    call PutChar
    inc dl
    loop nextpos
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; input: al=letter  output: ah=attribute
LetterAttr:
    push bx
    mov bl, al
    sub bl, 'A'
    mov bh, 0
    mov ah, [letterColour+bx]
    pop bx
    ret

; ---------- interrupts and keyboard ----------

; timer isr: counts a tick, then chains to the old isr
timer:
    inc word [cs:ticks]
    jmp far [cs:oldtimer]

; keyboard isr: passes new key presses to the game, ignores repeats
kbisr:
    push ax
    in al, 0x60
    test al, 0x80 ; is it a release code
    jnz kbrelease
    cmp al, [cs:keyheld]
    je kbexit ; yes, ignore the repeat
    mov [cs:keyheld], al
    mov [cs:lastkey], al
    jmp kbexit
kbrelease:
    and al, 0x7F
    cmp al, [cs:keyheld]
    jne kbexit
    mov byte [cs:keyheld], 0
kbexit:
    mov al, 0x20
    out 0x20, al ; send EOI to PIC
    pop ax
    iret

InstallInterrupts:
    push ax
    push es
    mov ax, 0
    mov es, ax
    mov ax, [es:8*4]
    mov [oldtimer], ax
    mov ax, [es:8*4+2]
    mov [oldtimer+2], ax
    mov ax, [es:9*4]
    mov [oldkb], ax
    mov ax, [es:9*4+2]
    mov [oldkb+2], ax
    cli
    mov word [es:8*4], timer
    mov [es:8*4+2], cs
    mov word [es:9*4], kbisr
    mov [es:9*4+2], cs
    sti
    pop es
    pop ax
    ret

RestoreInterrupts:
    push ax
    push es
    mov ax, 0
    mov es, ax
    cli
    mov ax, [oldtimer]
    mov [es:8*4], ax
    mov ax, [oldtimer+2]
    mov [es:8*4+2], ax
    mov ax, [oldkb]
    mov [es:9*4], ax
    mov ax, [oldkb+2]
    mov [es:9*4+2], ax
    sti
    pop es
    pop ax
    ret

; output: al=last key pressed, 0 if none
GetKey:
    cli
    mov al, [lastkey]
    mov byte [lastkey], 0
    sti
    ret

; ---------- track building ----------

; input: dh=row, dl=column, bl=direction (0 right, 1 up, 2 down), cx=cells
AddRun:
    push ax
    push cx
    push dx
    push si
    mov si, [nodeCount]
addnode:
    mov [nodeRow+si], dh
    mov [nodeCol+si], dl
    mov ax, si
    inc ax
    mov [nodeNext0+si], al
    cmp bl, 0
    jne vertical
    mov byte [nodeChar+si], '-'
    inc dl
    jmp nodedone
vertical:
    mov byte [nodeChar+si], '|'
    cmp bl, 1
    jne godown
    dec dh
    jmp nodedone
godown:
    inc dh
nodedone:
    inc si
    loop addnode
    mov [nodeCount], si
    pop si
    pop dx
    pop cx
    pop ax
    ret

; input: bx=node, al=switch number, dl=first node of route 1
MarkSwitch:
    mov byte [nodeKind+bx], 1
    mov [nodeData+bx], al
    mov [nodeNext1+bx], dl
    ret

; input: bx=node, al=station letter
MarkStation:
    mov byte [nodeKind+bx], 2
    mov [nodeData+bx], al
    ret

InitTrack:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov word [nodeCount], 0
    mov si, trackRuns
    mov di, 13
nextrun:
    mov dh, [si]
    mov dl, [si+1]
    mov bl, [si+2]
    mov cl, [si+3]
    mov ch, 0
    call AddRun
    add si, 4
    dec di
    jnz nextrun
    ; switch 2 branch joins the shared track
    mov byte [nodeNext0+159], 57
    mov byte [nodeChar+10], '+'
    mov byte [nodeChar+57], '+'
    mov byte [nodeChar+112], '+'
    mov byte [nodeChar+162], '+'
    mov byte [nodeChar+191], '+'
    mov bx, 8
    mov al, 0
    mov dl, 55
    call MarkSwitch
    mov bx, 110
    mov al, 1
    mov dl, 157
    call MarkSwitch
    mov bx, 75
    mov al, 2
    mov dl, 160
    call MarkSwitch
    mov bx, 89
    mov al, 3
    mov dl, 189
    call MarkSwitch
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

InitSwitches:
    mov byte [switchState], 0
    mov byte [switchState+1], 0
    mov byte [switchState+2], 0
    mov byte [switchState+3], 0
    ret

; input: al=scan code (single: 1-4, co-op: 1, 2, J, K)
HandleInput:
    push bx
    mov bx, 0
    cmp al, 0x02
    je toggle
    mov bx, 1
    cmp al, 0x03
    je toggle
    cmp byte [gameMode], 2
    je coopkeys
    mov bx, 2
    cmp al, 0x04
    je toggle
    mov bx, 3
    cmp al, 0x05
    je toggle
    jmp inputend
coopkeys:
    mov bx, 2
    cmp al, 0x24
    je toggle
    mov bx, 3
    cmp al, 0x25
    je toggle
    jmp inputend
toggle:
    xor byte [switchState+bx], 1 ; flip 0 and 1
inputend:
    pop bx
    ret

; ---------- trains ----------

; input: cx=limit  output: ax=random number from 0 to cx-1
RandomMod:
    push bx
    push dx
    mov ax, [rndseed]
    mov bx, 25173
    mul bx
    add ax, 13849
    mov [rndseed], ax
    mov al, ah ; upper byte, low bits repeat too soon
    mov ah, 0
    mov dx, 0
    div cx
    mov ax, dx
    pop dx
    pop bx
    ret

ResetTrains:
    push si
    mov si, 0
cleartrain:
    mov byte [tActive+si], 0
    mov byte [tNode+si], 0
    mov byte [tDest+si], 0
    inc si
    cmp si, 8
    jne cleartrain
    mov si, 0
clearnode:
    mov byte [occ+si], 0
    mov byte [oldocc+si], 0
    mov byte [claimed+si], 0
    inc si
    cmp si, 256
    jne clearnode
    pop si
    ret