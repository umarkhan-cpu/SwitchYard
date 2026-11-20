; SwitchYard - main program: entry point, interrupts and game flow
[org 0x0100]
    jmp start

oldtimer:           dd 0 ; space for saving old timer isr
oldkb:              dd 0 ; space for saving old keyboard isr
ticks:              dw 0 ; timer ticks counted since the hook
lastseen:           dw 0 ; ticks already processed by the game
lastkey:            db 0 ; scan code of the last key pressed
keyheld:            db 0 ; scan code of the key currently held down

%include "src/track.asm"
%include "src/switches.asm"
%include "src/trains.asm"
%include "src/game_logic.asm"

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
