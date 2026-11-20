; track.asm - screen helpers, track layout and interface drawing

; node tables: every cell of the track is a node
; kind: 0 track, 1 switch, 2 station
; data: switch number for a switch, station letter for a station
nodeRow:            times 128 db 0
nodeCol:            times 128 db 0
nodeNext0:          times 128 db 0 ; next node (route 0 for a switch)
nodeNext1:          times 128 db 0 ; route 1 of a switch
nodeKind:           times 128 db 0
nodeData:           times 128 db 0
nodeChar:           times 128 db 0
nodeCount:          dw 0
switchNode:         db 8, 38, 86, 96 ; node of switch 1 to 4
entranceNode:       db 0, 30 ; node of entrance 1 and 2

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

; subroutine to build the fixed track
; nodes 0-25 entry 1 to A, 26-29 branch of switch 1, 30-55 entry 2 to D,
; 56-59 branch of switch 2, 60-106 shared track, 107-111 to B, 112-116 to D
InitTrack:
    push ax
    push bx
    push cx
    push dx
    mov word [nodeCount], 0
    mov dx, 0x0506 ; row 5, column 6
    mov ax, 0x0001 ; move right
    mov cx, 26
    mov bl, '-'
    call AddRun ; entry 1, switch 1 and station A
    mov dx, 0x060E ; row 6, column 14
    mov ax, 0x0100 ; move down
    mov cx, 4
    mov bl, '|'
    call AddRun ; branch of switch 1
    mov dx, 0x0F06 ; row 15, column 6
    mov ax, 0x0001
    mov cx, 26
    mov bl, '-'
    call AddRun ; entry 2, switch 2 and station D
    mov dx, 0x0E0E ; row 14, column 14
    mov ax, 0xFF00 ; move up
    mov cx, 4
    mov bl, '|'
    call AddRun ; branch of switch 2
    mov dx, 0x0A0E ; row 10, column 14
    mov ax, 0x0001
    mov cx, 47
    mov bl, '-'
    call AddRun ; shared track, switch 3, switch 4, station C
    mov dx, 0x0928 ; row 9, column 40
    mov ax, 0xFF00
    mov cx, 5
    mov bl, '|'
    call AddRun ; branch of switch 3 up to station B
    mov dx, 0x0B32 ; row 11, column 50
    mov ax, 0x0100
    mov cx, 5
    mov bl, '|'
    call AddRun ; branch of switch 4 down to the second D
    mov byte [nodeNext0+29], 60 ; branch of switch 1 joins shared track
    mov byte [nodeNext0+59], 60 ; branch of switch 2 joins shared track
    mov bx, 8
    mov al, 0
    mov dl, 26
    call MarkSwitch ; switch 1: A or branch
    mov bx, 38
    mov al, 1
    mov dl, 56
    call MarkSwitch ; switch 2: D or branch
    mov bx, 86
    mov al, 2
    mov dl, 107
    call MarkSwitch ; switch 3: continue or B
    mov bx, 96
    mov al, 3
    mov dl, 112
    call MarkSwitch ; switch 4: C or D
    mov bx, 25
    mov al, 'A'
    call MarkStation
    mov bx, 111
    mov al, 'B'
    call MarkStation
    mov bx, 106
    mov al, 'C'
    call MarkStation
    mov bx, 55
    mov al, 'D'
    call MarkStation
    mov bx, 116
    mov al, 'D'
    call MarkStation
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; subroutine to draw every cell of the track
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
    mov al, [nodeChar+si]
    mov ah, 0x07 ; normal attribute
    cmp byte [nodeKind+si], 1
    jne notswitch
    mov al, [nodeData+si]
    add al, '1' ; switch number as a character
    mov ah, 0x6F ; white on brown box
    jmp putnode
notswitch:
    cmp byte [nodeKind+si], 2
    jne putnode
    mov al, [nodeData+si] ; station letter
    call LetterAttr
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
    mov dx, 0x0F02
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
