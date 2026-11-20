; trains.asm - train arrays, spawning, movement and drawing
; at most 8 trains at once

; the five train arrays and the three occupancy arrays are kept
; next to each other so that ResetTrains can clear them in one go
tActive:            times 8 db 0 ; 1 if the train is on the track
tNode:              times 8 db 0 ; node the train stands on
tDest:              times 8 db 0 ; destination station letter
tInterval:          times 8 db 0 ; ticks between two moves of this train
tCount:             times 8 db 0 ; ticks left until the next move
occ:                times 128 db 0 ; node is occupied now
oldocc:             times 128 db 0 ; node was occupied at start of the update
claimed:            times 128 db 0 ; node claimed by a train in this update
reach1:             db 'A', 'B', 'C', 'D' ; stations reachable from entry 1
reach2:             db 'B', 'C', 'D' ; stations reachable from entry 2
rndseed:            dw 1 ; seed of the random number generator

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
    mov cx, 384 ; three arrays of 128 bytes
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
    mov cx, 128
    rep movsb ; remember occupancy at start of update
    mov di, claimed
    xor al, al
    mov cx, 128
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

; subroutine to draw every train as its destination letter
DrawTrains:
    push ax
    push bx
    push dx
    push si
    xor si, si
drawtrain:
    cmp byte [tActive+si], 0
    je drawtrainnext
    mov bl, [tNode+si]
    xor bh, bh
    mov dh, [nodeRow+bx]
    mov dl, [nodeCol+bx]
    mov al, [tDest+si]
    call LetterAttr
    call PutChar
drawtrainnext:
    inc si
    cmp si, 8
    jne drawtrain
    pop si
    pop dx
    pop bx
    pop ax
    ret
