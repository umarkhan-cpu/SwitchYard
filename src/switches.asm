; switches.asm - switch states, switch keys and switch drawing

switchState:        db 0, 0, 0, 0 ; selected route (0 or 1) of switch 1 to 4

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

; subroutine to show the selected route of every switch
; the first cell of the selected route is green, the other one red
DrawSwitches:
    push ax
    push bx
    push dx
    push si
    push di
    xor si, si ; switch index
drawswitch:
    mov bl, [switchNode+si]
    xor bh, bh
    mov di, bx ; di = node of the switch
    mov bl, [nodeNext0+di] ; first cell of route 0
    xor bh, bh
    mov ah, 0x04 ; red
    cmp byte [switchState+si], 0
    jne route0
    mov ah, 0x0A ; green
route0:
    mov dh, [nodeRow+bx]
    mov dl, [nodeCol+bx]
    mov al, [nodeChar+bx]
    call PutChar
    mov bl, [nodeNext1+di] ; first cell of route 1
    xor bh, bh
    mov ah, 0x04
    cmp byte [switchState+si], 1
    jne route1
    mov ah, 0x0A
route1:
    mov dh, [nodeRow+bx]
    mov dl, [nodeCol+bx]
    mov al, [nodeChar+bx]
    call PutChar
    inc si
    cmp si, 4
    jne drawswitch
    pop di
    pop si
    pop dx
    pop bx
    pop ax
    ret
