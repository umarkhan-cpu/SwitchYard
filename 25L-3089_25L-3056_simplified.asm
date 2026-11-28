; SwitchYard - a train switching game for DOS
; assemble with: nasm 25L-3089_25L-3056.asm -o runner.com
;
; How the program works, in short:
;   1. The timer interrupt (INT 8) and keyboard interrupt (INT 9) are hooked.
;      The timer routine only counts ticks, the keyboard routine only
;      remembers the last key pressed.
;   2. The track is stored as a list of cells called nodes. Every node knows
;      its screen row and column, and which node comes after it.
;   3. The main loop reads keys to flip switches. Every time the tick count
;      changes it runs one game tick (clock, spawn, move, check) and redraws.
;   4. Before returning to DOS the old interrupt vectors are put back.

[org 0x0100]
                jmp start

; ======================================================================
;                               DATA
; ======================================================================

; ---------------- interrupts and keyboard ----------------
oldtimer:       dd 0                ; old timer isr (offset, segment)
oldkb:          dd 0                ; old keyboard isr (offset, segment)
ticks:          dw 0                ; timer ticks counted by our timer isr
lastseen:       dw 0                ; ticks already handled by the game
lastkey:        db 0                ; scan code of the last key pressed (0 = none)
keyheld:        db 0                ; scan code of the key that is held down

; ---------------- game state ----------------
gameMode:       db 1                ; 1 = single player, 2 = two player co-op
score:          dw 0                ; correct deliveries
mistakes:       dw 0                ; wrong deliveries
elapsedTime:    dw 0                ; seconds since the game started
secondTicks:    db 0                ; ticks counted towards the next second
moveInterval:   db 6                ; ticks between two train moves (shared by all trains)
moveCount:      db 6                ; ticks left until the next train move
spawnInterval:  db 50               ; ticks between two spawn attempts
spawnCount:     db 1                ; ticks left until the next spawn attempt
boostDone:      db 0                ; 1 after the speed increase has been applied
winTarget:      dw 10               ; deliveries needed to win
boostTarget:    dw 6                ; deliveries that give the speed increase
gameResult:     db 0                ; 0 = running, 1 = win, 2 = lose

; ---------------- track ----------------
; Every cell of the track is a node with a number from 0 to 203.
; The information about node n is stored at index n of each table.
;   nodeKind: 0 = plain track, 1 = switch, 2 = station
;   nodeData: switch number (0-3) for a switch, letter for a station
nodeRow:        times 256 db 0      ; screen row of the node
nodeCol:        times 256 db 0      ; screen column of the node
nodeNext0:      times 256 db 0      ; next node (route 0 of a switch)
nodeNext1:      times 256 db 0      ; route 1 of a switch
nodeKind:       times 256 db 0      ; plain track, switch or station
nodeData:       times 256 db 0      ; switch number or station letter
nodeChar:       times 256 db 0      ; character drawn for plain track
nodeCount:      dw 0                ; number of nodes built

switchNode:     db 8, 110, 75, 89   ; node of switch 1, 2, 3, 4
entranceNode:   db 0, 102           ; node of entrance 1 and entrance 2

; The track is made of 13 straight runs. Each run is 4 bytes:
;   row, column, direction, number of cells
;   direction: 0 = right, 1 = up, 2 = down
; The runs are listed in travel order, so the last cell of a run
; leads to the first cell of the next run.
trackRuns:      db  5,  6, 0,  9    ; nodes   0-8   entrance 1 to switch 1
                db  4, 14, 1,  2    ; nodes   9-10  switch 1 route 0 goes up
                db  3, 15, 0, 44    ; nodes  11-54  direct route to A
                db  6, 14, 2,  2    ; nodes  55-56  switch 1 route 1 goes down
                db  8, 14, 0, 45    ; nodes  57-101 shared track, switch 3, 4, C
                db 12,  6, 0,  9    ; nodes 102-110 entrance 2 to switch 2
                db 13, 14, 2,  2    ; nodes 111-112 switch 2 route 0 goes down
                db 14, 15, 0, 44    ; nodes 113-156 direct route to D
                db 11, 14, 1,  3    ; nodes 157-159 switch 2 route 1 goes up
                db  7, 32, 1,  3    ; nodes 160-162 switch 3 route 1 goes up
                db  5, 33, 0, 26    ; nodes 163-188 route to B
                db  9, 46, 2,  3    ; nodes 189-191 switch 4 route 1 goes down
                db 11, 47, 0, 12    ; nodes 192-203 route to the second D

switchState:    db 0, 0, 0, 0       ; selected route (0 or 1) of switch 1-4

; ---------------- trains ----------------
; at most 8 trains, train number t uses index t of each table
tActive:        times 8 db 0        ; 1 if the train is on the track
tNode:          times 8 db 0        ; node the train stands on
tDest:          times 8 db 0        ; destination letter of the train

; occupancy tables, one byte per node
occ:            times 256 db 0      ; 1 if a train stands on the node now
oldocc:         times 256 db 0      ; copy of occ made at the start of a move update
claimed:        times 256 db 0      ; 1 if a train moved into the node in this update

reach1:         db 'A', 'B', 'C', 'D'   ; stations reachable from entrance 1
reach2:         db 'B', 'C', 'D'        ; stations reachable from entrance 2
rndseed:        dw 1                    ; seed of the random number generator

; colour of each station letter: white letter on a coloured background
letterColour:   db 0x1F, 0x2F, 0x3F, 0x4F   ; A blue, B green, C cyan, D red

; ---------------- strings ----------------
strTitle:       db 'SWITCHYARD', 0
strIn1:         db 'IN1', 0
strIn2:         db 'IN2', 0
strScore:       db 'Score:', 0
strMistakes:    db 'Mistakes:', 0
strTime:        db 'Time:', 0
strHelp1:       db 'Keys 1-4 toggle switches 1-4.  Esc quits.', 0
strHelp2:       db 'Player 1: keys 1, 2.  Player 2: keys J, K.  Esc quits.', 0
strHelp3:       db 'A train shows its destination letter. Green route is selected.', 0
strMenu1:       db '1 - Single player', 0
strMenu2:       db '2 - Two player co-op', 0
strMenu3:       db 'Esc - Exit', 0
strWin:         db 'YOU WIN!', 0
strLose:        db 'GAME OVER', 0
strReplay:      db 'R - Replay      Esc - Exit', 0

; ======================================================================
;                          SCREEN SUBROUTINES
; ======================================================================

; subroutine to clear the screen
clrscr:         push es
                push ax
                push di

                mov ax, 0xb800
                mov es, ax              ; point es to video base
                mov di, 0               ; point di to top left column

clrnext:        mov word [es:di], 0x0720 ; clear next char on screen
                add di, 2               ; move to next screen location
                cmp di, 4000            ; has the whole screen cleared
                jne clrnext             ; if no clear next position

                pop di
                pop ax
                pop es
                ret

; subroutine to print one character at a screen location
; input: dh = row, dl = column, al = character, ah = attribute
PutChar:        push es
                push bx
                push di
                push ax                 ; save character and attribute

                mov al, 80              ; columns per row
                mul dh                  ; ax = row * 80
                mov bl, dl
                mov bh, 0               ; bx = column
                add ax, bx              ; ax = row * 80 + column
                shl ax, 1               ; two bytes per screen cell
                mov di, ax              ; di = location in video memory

                mov ax, 0xb800
                mov es, ax              ; point es to video base
                pop ax                  ; get back character and attribute
                mov [es:di], ax         ; show it on the screen

                pop di
                pop bx
                pop es
                ret

; subroutine to print a string that ends with a zero byte
; input: dh = row, dl = column, ah = attribute, si = address of string
PrintStr:       push ax
                push dx
                push si

printnext:      mov al, [si]            ; load next char of the string
                cmp al, 0               ; is it the end of the string
                je printend             ; yes, stop
                call PutChar            ; print the char (ah holds attribute)
                inc si                  ; next char of the string
                inc dl                  ; next column on the screen
                jmp printnext

printend:       pop si
                pop dx
                pop ax
                ret

; subroutine to print a number with a fixed number of digits (e.g. 007)
; input: dh = row, dl = column, ax = number, cx = number of digits
PrintNum:       push ax
                push bx
                push cx
                push dx
                push si
                push di

                mov di, dx              ; save row and column in di
                mov si, cx              ; save digit count in si
                mov bx, 10              ; use base 10 for division

nextdigit:      mov dx, 0               ; zero upper half of dividend
                div bx                  ; divide by 10, remainder in dx
                add dl, 0x30            ; convert digit into ascii value
                push dx                 ; save ascii value on stack
                loop nextdigit          ; repeat for all digits

                mov cx, si              ; digit count again
                mov dx, di              ; row and column again

nextpos:        pop ax                  ; remove a digit from the stack
                mov ah, 0x0F            ; bright white attribute
                call PutChar            ; print the digit
                inc dl                  ; next column
                loop nextpos            ; repeat for all digits

                pop di
                pop si
                pop dx
                pop cx
                pop bx
                pop ax
                ret

; subroutine to get the colour of a station letter
; input: al = letter 'A' to 'D'   output: ah = attribute
LetterAttr:     push bx

                mov bl, al
                sub bl, 'A'             ; A = 0, B = 1, C = 2, D = 3
                mov bh, 0
                mov ah, [letterColour+bx] ; read colour from the table

                pop bx
                ret

; ======================================================================
;                     INTERRUPTS AND KEYBOARD
; ======================================================================

; timer interrupt service routine
; counts one tick, then jumps to the original timer routine
; (the original routine sends the EOI and does the IRET)
timer:          inc word [cs:ticks]     ; one more tick
                jmp far [cs:oldtimer]   ; call the original isr

; keyboard interrupt service routine
; a press code is passed to the game in lastkey
; while a key is held down the keyboard repeats its press code;
; keyheld is used to ignore these repeats
kbisr:          push ax

                in al, 0x60             ; read scan code from keyboard port
                test al, 0x80           ; is the release bit set
                jnz kbrelease           ; yes, a key was released

                cmp al, [cs:keyheld]    ; is this key already held down
                je kbexit               ; yes, it is a repeat, ignore it
                mov [cs:keyheld], al    ; remember the held key
                mov [cs:lastkey], al    ; give the key to the game
                jmp kbexit

kbrelease:      and al, 0x7F            ; remove release bit to get the key
                cmp al, [cs:keyheld]    ; is the held key released
                jne kbexit              ; no, leave the isr
                mov byte [cs:keyheld], 0 ; no key is held now

kbexit:         mov al, 0x20
                out 0x20, al            ; send EOI to PIC
                pop ax
                iret                    ; return from interrupt

; subroutine to hook the timer and keyboard interrupts
InstallInterrupts:
                push ax
                push es

                mov ax, 0
                mov es, ax              ; point es to IVT base
                mov ax, [es:8*4]
                mov [oldtimer], ax      ; save offset of old timer isr
                mov ax, [es:8*4+2]
                mov [oldtimer+2], ax    ; save segment of old timer isr
                mov ax, [es:9*4]
                mov [oldkb], ax         ; save offset of old keyboard isr
                mov ax, [es:9*4+2]
                mov [oldkb+2], ax       ; save segment of old keyboard isr

                cli                     ; disable interrupts
                mov word [es:8*4], timer ; store offset at n*4
                mov [es:8*4+2], cs      ; store segment at n*4+2
                mov word [es:9*4], kbisr ; store offset at n*4
                mov [es:9*4+2], cs      ; store segment at n*4+2
                sti                     ; enable interrupts

                pop es
                pop ax
                ret

; subroutine to put back the original timer and keyboard isrs
RestoreInterrupts:
                push ax
                push es

                mov ax, 0
                mov es, ax              ; point es to IVT base
                cli                     ; disable interrupts
                mov ax, [oldtimer]
                mov [es:8*4], ax        ; restore old timer offset
                mov ax, [oldtimer+2]
                mov [es:8*4+2], ax      ; restore old timer segment
                mov ax, [oldkb]
                mov [es:9*4], ax        ; restore old keyboard offset
                mov ax, [oldkb+2]
                mov [es:9*4+2], ax      ; restore old keyboard segment
                sti                     ; enable interrupts

                pop es
                pop ax
                ret

; subroutine to take the last key pressed
; output: al = scan code, 0 if no key was pressed
; interrupts are disabled so that a key cannot arrive between
; reading lastkey and clearing it
GetKey:         cli                     ; disable interrupts
                mov al, [lastkey]       ; read the key
                mov byte [lastkey], 0   ; the key is now used
                sti                     ; enable interrupts
                ret

; ======================================================================
;                            TRACK BUILDING
; ======================================================================

; subroutine to add one straight run of nodes to the node tables
; input: dh = row, dl = column, bl = direction (0 right, 1 up, 2 down),
;        cx = number of cells
AddRun:         push ax
                push cx
                push dx
                push si

                mov si, [nodeCount]     ; number of the first new node

addnode:        mov [nodeRow+si], dh    ; store row of this node
                mov [nodeCol+si], dl    ; store column of this node
                mov ax, si
                inc ax
                mov [nodeNext0+si], al  ; next node is the following one

                cmp bl, 0               ; is the run going right
                jne vertical            ; no, it is going up or down
                mov byte [nodeChar+si], '-'
                inc dl                  ; next column
                jmp nodedone

vertical:       mov byte [nodeChar+si], '|'
                cmp bl, 1               ; is the run going up
                jne godown              ; no, it is going down
                dec dh                  ; previous row
                jmp nodedone
godown:         inc dh                  ; next row

nodedone:       inc si                  ; next node number
                loop addnode            ; repeat for all cells of the run

                mov [nodeCount], si     ; remember how many nodes exist

                pop si
                pop dx
                pop cx
                pop ax
                ret

; subroutine to make a node a switch
; input: bx = node, al = switch number (0-3), dl = first node of route 1
MarkSwitch:     mov byte [nodeKind+bx], 1   ; this node is a switch
                mov [nodeData+bx], al       ; store switch number
                mov [nodeNext1+bx], dl      ; store route 1
                ret

; subroutine to make a node a station
; input: bx = node, al = station letter
MarkStation:    mov byte [nodeKind+bx], 2   ; this node is a station
                mov [nodeData+bx], al       ; store station letter
                ret

; subroutine to build the whole track (called once at start)
InitTrack:      push ax
                push bx
                push cx
                push dx
                push si
                push di

                mov word [nodeCount], 0
                mov si, trackRuns       ; point si to the first run
                mov di, 13              ; number of runs

nextrun:        mov dh, [si]            ; row
                mov dl, [si+1]          ; column
                mov bl, [si+2]          ; direction
                mov cl, [si+3]          ; number of cells
                mov ch, 0
                call AddRun
                add si, 4               ; next run (4 bytes each)
                dec di                  ; one run less to do
                jnz nextrun             ; repeat for all runs

                ; the branch going up from switch 2 joins the shared track
                mov byte [nodeNext0+159], 57

                ; corners are drawn with a '+'
                mov byte [nodeChar+10], '+'
                mov byte [nodeChar+57], '+'
                mov byte [nodeChar+112], '+'
                mov byte [nodeChar+162], '+'
                mov byte [nodeChar+191], '+'

                ; switches: node, switch number, first node of route 1
                mov bx, 8
                mov al, 0
                mov dl, 55
                call MarkSwitch         ; switch 1: route 0 to A, route 1 to shared track
                mov bx, 110
                mov al, 1
                mov dl, 157
                call MarkSwitch         ; switch 2: route 0 to D, route 1 to shared track
                mov bx, 75
                mov al, 2
                mov dl, 160
                call MarkSwitch         ; switch 3: route 0 to switch 4, route 1 to B
                mov bx, 89
                mov al, 3
                mov dl, 189
                call MarkSwitch         ; switch 4: route 0 to C, route 1 to D

                ; stations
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

; ======================================================================
;                              SWITCHES
; ======================================================================

; subroutine to set every switch to route 0
InitSwitches:   mov byte [switchState], 0
                mov byte [switchState+1], 0
                mov byte [switchState+2], 0
                mov byte [switchState+3], 0
                ret

; subroutine to flip a switch if a switch key was pressed
; input: al = scan code (0 means no key)
; single player: keys 1, 2, 3, 4 -> switches 1, 2, 3, 4
; co-op:         keys 1, 2, J, K -> switches 1, 2, 3, 4
HandleInput:    push bx

                mov bx, 0               ; switch 1
                cmp al, 0x02            ; key 1
                je toggle
                mov bx, 1               ; switch 2
                cmp al, 0x03            ; key 2
                je toggle

                cmp byte [gameMode], 2  ; is it co-op
                je coopkeys             ; yes, switches 3 and 4 use J and K

                mov bx, 2               ; switch 3
                cmp al, 0x04            ; key 3
                je toggle
                mov bx, 3               ; switch 4
                cmp al, 0x05            ; key 4
                je toggle
                jmp inputend            ; not a switch key

coopkeys:       mov bx, 2               ; switch 3
                cmp al, 0x24            ; key J
                je toggle
                mov bx, 3               ; switch 4
                cmp al, 0x25            ; key K
                je toggle
                jmp inputend            ; not a switch key

toggle:         xor byte [switchState+bx], 1 ; flip 0 <-> 1

inputend:       pop bx
                ret

; ======================================================================
;                               TRAINS
; ======================================================================

; subroutine to get a random number
; input: cx = limit   output: ax = random number from 0 to cx-1
; seed = seed * 25173 + 13849 (a linear congruential generator)
; the upper byte of the seed is used because the lower bits
; repeat in a very short pattern
RandomMod:      push bx
                push dx

                mov ax, [rndseed]
                mov bx, 25173
                mul bx                  ; dx:ax = seed * 25173 (dx is ignored)
                add ax, 13849
                mov [rndseed], ax       ; save the new seed

                mov al, ah              ; take the upper byte (0 - 255)
                mov ah, 0
                mov dx, 0               ; zero upper half of dividend
                div cx                  ; remainder in dx is 0 to cx-1
                mov ax, dx

                pop dx
                pop bx
                ret

; subroutine to remove all trains and clear the occupancy tables
ResetTrains:    push si

                mov si, 0
cleartrain:     mov byte [tActive+si], 0
                mov byte [tNode+si], 0
                mov byte [tDest+si], 0
                inc si
                cmp si, 8               ; all 8 trains done
                jne cleartrain

                mov si, 0
clearnode:      mov byte [occ+si], 0
                mov byte [oldocc+si], 0
                mov byte [claimed+si], 0
                inc si
                cmp si, 256             ; all 256 nodes done
                jne clearnode

                pop si
                ret

; subroutine to place a new train at a free entrance
; does nothing if all 8 trains are in use or both entrances are occupied
SpawnTrain:     push ax
                push bx
                push cx
                push si
                push di

                ; find a free train number in si
                mov si, 0
findslot:       cmp byte [tActive+si], 0 ; is this train free
                je gotslot               ; yes, use it
                inc si
                cmp si, 8
                jne findslot
                jmp spawnend             ; all 8 trains are in use

                ; choose entrance 0 or 1 at random
gotslot:        mov cx, 2
                call RandomMod
                mov di, ax               ; di = chosen entrance (0 or 1)
                mov bl, [entranceNode+di]
                mov bh, 0                ; bx = node of the entrance
                cmp byte [occ+bx], 0     ; is the entrance free
                je entranceok            ; yes, use it

                xor di, 1                ; no, try the other entrance
                mov bl, [entranceNode+di]
                mov bh, 0
                cmp byte [occ+bx], 0     ; is the other entrance free
                jne spawnend             ; no, both are occupied

entranceok:     mov [tNode+si], bl       ; put the train on the entrance
                mov byte [occ+bx], 1     ; entrance is now occupied

                ; choose a destination reachable from that entrance
                cmp di, 0                ; is it entrance 1
                jne entrance2
                mov cx, 4
                call RandomMod           ; ax = 0 to 3
                mov bx, ax
                mov al, [reach1+bx]      ; A, B, C or D
                jmp setdest
entrance2:      mov cx, 3
                call RandomMod           ; ax = 0 to 2
                mov bx, ax
                mov al, [reach2+bx]      ; B, C or D

setdest:        mov [tDest+si], al
                mov byte [tActive+si], 1 ; the train is now on the track

spawnend:       pop di
                pop si
                pop cx
                pop bx
                pop ax
                ret

; subroutine to try to move one train forward by one cell
; input: si = train number
; the train enters the next cell only if that cell was empty at the
; start of this update (oldocc) and no other train claimed it (claimed)
TryMove:        push ax
                push bx
                push di

                mov bl, [tNode+si]
                mov bh, 0                ; bx = node the train stands on

                ; find the next node
                mov al, [nodeNext0+bx]   ; normal next node
                cmp byte [nodeKind+bx], 1 ; is the train on a switch
                jne gotnext              ; no, use the normal next node
                mov al, [nodeData+bx]    ; switch number
                mov ah, 0
                mov di, ax
                mov al, [nodeNext0+bx]   ; route 0
                cmp byte [switchState+di], 0 ; is route 0 selected
                je gotnext               ; yes
                mov al, [nodeNext1+bx]   ; no, take route 1

gotnext:        mov ah, 0
                mov di, ax               ; di = next node

                cmp byte [nodeKind+di], 2 ; is the next node a station
                je arrive

                cmp byte [oldocc+di], 0  ; was it occupied at the start
                jne trydone              ; yes, wait for the next update
                cmp byte [claimed+di], 0 ; has another train claimed it
                jne trydone              ; yes, wait for the next update

                mov byte [claimed+di], 1 ; claim the cell
                mov byte [occ+bx], 0     ; leave the old cell
                mov byte [occ+di], 1     ; enter the new cell
                mov [tNode+si], al       ; the train now stands on the new node
                jmp trydone

arrive:         mov byte [occ+bx], 0     ; the train leaves the track
                mov byte [tActive+si], 0 ; and is removed
                mov al, [nodeData+di]    ; letter of the station reached
                cmp al, [tDest+si]       ; is it the destination
                jne wrongstation
                call AddScore            ; right station
                jmp trydone
wrongstation:   call AddMistake          ; wrong station

trydone:        pop di
                pop bx
                pop ax
                ret

; subroutine to run one movement update: every train tries to move once
MoveTrains:     push ax
                push si

                ; take a copy of the occupancy and clear the claims
                mov si, 0
copynode:       mov al, [occ+si]
                mov [oldocc+si], al      ; occupied at the start of the update
                mov byte [claimed+si], 0 ; nothing claimed yet
                inc si
                cmp si, 256
                jne copynode

                ; let every train on the track try to move
                mov si, 0
nexttrain:      cmp byte [tActive+si], 0 ; is this train on the track
                je trainskip             ; no, skip it
                call TryMove
trainskip:      inc si
                cmp si, 8
                jne nexttrain

                pop si
                pop ax
                ret

; ======================================================================
;                             GAME LOGIC
; ======================================================================

; subroutine to reset everything for a new game
ResetGame:      push ax

                call InitSwitches
                call ResetTrains
                mov word [score], 0
                mov word [mistakes], 0
                mov word [elapsedTime], 0
                mov byte [secondTicks], 0
                mov byte [moveInterval], 6  ; trains move every 6 ticks
                mov byte [moveCount], 6
                mov byte [spawnInterval], 50 ; a new train every 50 ticks
                mov byte [spawnCount], 1    ; first train on the first tick
                mov byte [boostDone], 0
                mov byte [gameResult], 0

                mov word [winTarget], 10    ; single player targets
                mov word [boostTarget], 6
                cmp byte [gameMode], 2      ; is it co-op
                jne resettime
                mov word [winTarget], 20    ; co-op targets
                mov word [boostTarget], 12

resettime:      mov ax, [ticks]
                mov [lastseen], ax          ; forget ticks counted before the game
                mov [rndseed], ax           ; start random numbers from the time

                pop ax
                ret

; subroutine to apply the one-time speed increase
; the movement interval is shared by all trains, so halving it
; speeds up the trains on screen and the trains spawned later
ApplySpeedBoost:
                push ax

                mov byte [boostDone], 1     ; only once

                mov al, [moveInterval]
                shr al, 1                   ; integer division by 2
                cmp al, 0                   ; is it below one tick
                jne boostok
                mov al, 1                   ; minimum is one tick
boostok:        mov [moveInterval], al      ; e.g. 6 becomes 3

                cmp [moveCount], al         ; is the countdown longer than the new interval
                jbe countok
                mov [moveCount], al         ; yes, shorten it
countok:
                ; spawn twice as often too, so that the faster trains
                ; still keep at least five trains on the screen
                mov al, [spawnInterval]
                shr al, 1                   ; 50 becomes 25
                mov [spawnInterval], al

                pop ax
                ret

; subroutine called when a train reaches its own station
AddScore:       push ax

                inc word [score]
                cmp byte [boostDone], 1     ; was the speed increase done
                je scoreend                 ; yes, nothing more to do
                mov ax, [score]
                cmp ax, [boostTarget]       ; has the score reached the target
                jb scoreend
                call ApplySpeedBoost

scoreend:       pop ax
                ret

; subroutine called when a train reaches a wrong station
AddMistake:     inc word [mistakes]
                ret

; subroutine to check for win or lose
CheckGameOver:  push ax

                mov ax, [score]
                cmp ax, [winTarget]         ; enough deliveries to win
                jb checklose
                mov byte [gameResult], 1    ; win
                jmp checkend

checklose:      cmp word [mistakes], 5      ; five mistakes lose
                jb checkend
                mov byte [gameResult], 2    ; lose

checkend:       pop ax
                ret

; subroutine to run one timer tick of the game
GameTick:       push ax

                ; clock: 18 ticks are about one second
                inc byte [secondTicks]
                cmp byte [secondTicks], 18
                jne tickspawn
                mov byte [secondTicks], 0
                inc word [elapsedTime]

                ; spawning: try to add a train every spawnInterval ticks
tickspawn:      dec byte [spawnCount]
                jnz tickmove
                mov al, [spawnInterval]
                mov [spawnCount], al        ; start counting again
                call SpawnTrain

                ; movement: all trains move every moveInterval ticks
tickmove:       dec byte [moveCount]
                jnz tickcheck
                mov al, [moveInterval]
                mov [moveCount], al         ; start counting again
                call MoveTrains

tickcheck:      call CheckGameOver

                pop ax
                ret

; ======================================================================
;                               DRAWING
; ======================================================================

; subroutine to find the train standing on a node
; input: si = node   output: al = letter of the train, 0 if no train
TrainLetter:    push bx
                push cx

                mov cx, si                  ; cl = node we are looking for
                mov bx, 0                   ; train number
findtrain:      cmp byte [tActive+bx], 0    ; is this train on the track
                je findnext
                cmp [tNode+bx], cl          ; does it stand on the node
                je foundtrain
findnext:       inc bx
                cmp bx, 8
                jne findtrain

                mov al, 0                   ; no train on this node
                jmp findend
foundtrain:     mov al, [tDest+bx]          ; letter of this train

findend:        pop cx
                pop bx
                ret

; subroutine to get the colour of a plain track node
; the first cell of each switch route is coloured:
; green if that route is selected, red if it is not
; input: si = node   output: ah = attribute
RouteAttr:      push bx
                push cx
                push dx
                push di

                mov ah, 0x07                ; normal grey colour
                mov cx, si                  ; cl = node we are looking for
                mov bx, 0                   ; switch number
routeloop:      mov dl, [switchNode+bx]
                mov dh, 0
                mov di, dx                  ; di = node of this switch

                cmp [nodeNext0+di], cl      ; first cell of route 0
                jne checkroute1
                mov ah, 0x04                ; red
                cmp byte [switchState+bx], 0 ; is route 0 selected
                jne routedone
                mov ah, 0x0A                ; green
                jmp routedone

checkroute1:    cmp [nodeNext1+di], cl      ; first cell of route 1
                jne routenext
                mov ah, 0x04                ; red
                cmp byte [switchState+bx], 1 ; is route 1 selected
                jne routedone
                mov ah, 0x0A                ; green
                jmp routedone

routenext:      inc bx
                cmp bx, 4
                jne routeloop

routedone:      pop di
                pop dx
                pop cx
                pop bx
                ret

; subroutine to draw all track nodes
; each cell is written only once per frame with its final character
; and colour, so nothing flickers on the screen
; order of importance: train, switch, station, plain track
DrawTrack:      push ax
                push dx
                push si

                mov si, 0                   ; start from node 0
drawnode:       cmp si, [nodeCount]         ; all nodes drawn
                je drawtrackend
                mov dh, [nodeRow+si]        ; row of the node
                mov dl, [nodeCol+si]        ; column of the node

                call TrainLetter            ; is there a train on it
                cmp al, 0
                je notrain
                call LetterAttr             ; colour of the train letter
                jmp putnode

notrain:        cmp byte [nodeKind+si], 1   ; is it a switch
                jne notswitch
                mov al, [nodeData+si]       ; switch number 0-3
                add al, '1'                 ; turn into '1' to '4'
                mov ah, 0x6F                ; white on brown
                jmp putnode

notswitch:      cmp byte [nodeKind+si], 2   ; is it a station
                jne plaintrack
                mov al, [nodeData+si]       ; station letter
                call LetterAttr
                jmp putnode

plaintrack:     mov al, [nodeChar+si]       ; '-', '|' or '+'
                call RouteAttr              ; green, red or grey

putnode:        call PutChar
                inc si                      ; next node
                jmp drawnode

drawtrackend:   pop si
                pop dx
                pop ax
                ret

; subroutine to draw the score, mistakes and time on row 1
DrawStatus:     push ax
                push cx
                push dx
                push si

                mov ah, 0x0E                ; yellow
                mov dh, 1
                mov dl, 2
                mov si, strScore
                call PrintStr
                mov dl, 16
                mov si, strMistakes
                call PrintStr
                mov dl, 34
                mov si, strTime
                call PrintStr

                mov cx, 3                   ; 3 digits
                mov dl, 9
                mov ax, [score]
                call PrintNum
                mov dl, 26
                mov ax, [mistakes]
                call PrintNum
                mov cx, 4                   ; 4 digits
                mov dl, 40
                mov ax, [elapsedTime]
                call PrintNum

                pop si
                pop dx
                pop cx
                pop ax
                ret

; subroutine to draw the parts of the game screen that never change
DrawFrame:      push ax
                push dx
                push si

                call clrscr
                mov ah, 0x0E                ; yellow
                mov dh, 0
                mov dl, 34
                mov si, strTitle
                call PrintStr
                mov dh, 5                   ; next to entrance 1
                mov dl, 2
                mov si, strIn1
                call PrintStr
                mov dh, 12                  ; next to entrance 2
                mov si, strIn2
                call PrintStr

                mov ah, 0x07                ; grey
                mov dh, 21
                mov si, strHelp3
                call PrintStr
                mov dh, 23
                mov si, strHelp1            ; single player keys
                cmp byte [gameMode], 2
                jne drawhelp
                mov si, strHelp2            ; co-op keys
drawhelp:       call PrintStr

                pop si
                pop dx
                pop ax
                ret

; subroutine to draw the main menu
DrawMenu:       push ax
                push dx
                push si

                call clrscr
                mov ah, 0x0E                ; yellow
                mov dh, 8
                mov dl, 34
                mov si, strTitle
                call PrintStr
                mov ah, 0x07                ; grey
                mov dh, 11
                mov dl, 28
                mov si, strMenu1
                call PrintStr
                mov dh, 12
                mov si, strMenu2
                call PrintStr
                mov dh, 14
                mov si, strMenu3
                call PrintStr

                pop si
                pop dx
                pop ax
                ret

; subroutine to show the result and the replay / exit choice
DrawResult:     push ax
                push dx
                push si

                mov ah, 0x2F                ; white on green
                mov si, strWin
                cmp byte [gameResult], 1    ; did the player win
                je showresult
                mov ah, 0x4F                ; white on red
                mov si, strLose
showresult:     mov dh, 18
                mov dl, 32
                call PrintStr

                mov ah, 0x0F                ; bright white
                mov dh, 19
                mov dl, 24
                mov si, strReplay
                call PrintStr

                pop si
                pop dx
                pop ax
                ret

; ======================================================================
;                            MAIN PROGRAM
; ======================================================================

start:          call InstallInterrupts      ; hook timer and keyboard
                call InitTrack              ; build the track once

menu:           call DrawMenu
menuwait:       call GetKey
                cmp al, 0x01                ; Esc
                je quit
                cmp al, 0x02                ; key 1
                je single
                cmp al, 0x03                ; key 2
                jne menuwait                ; any other key: keep waiting
                mov byte [gameMode], 2      ; two player co-op
                jmp playgame
single:         mov byte [gameMode], 1      ; single player

playgame:       call ResetGame              ; trains, switches, counters, timer
                call DrawFrame              ; parts of the screen that never change

gameloop:       call GetKey
                cmp al, 0x01                ; Esc
                je quit
                call HandleInput            ; flip a switch if a switch key

                mov ax, [ticks]
                cmp ax, [lastseen]          ; has a new tick come
                je gameloop                 ; no, keep checking the keyboard
                inc word [lastseen]         ; handle one tick

                call GameTick               ; clock, spawn, move, check
                call DrawTrack              ; track, switches, stations, trains
                call DrawStatus             ; score, mistakes, time
                cmp byte [gameResult], 0    ; is the game over
                je gameloop                 ; no, continue

                call DrawResult             ; win or lose message
resultwait:     call GetKey
                cmp al, 0x01                ; Esc
                je quit
                cmp al, 0x13                ; R
                je playgame                 ; replay
                jmp resultwait

quit:           call RestoreInterrupts      ; give the vectors back to DOS
                call clrscr
                mov ax, 0x4c00              ; terminate program
                int 0x21
