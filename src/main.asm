; ============================================================================
;  2048 for Sega Mega Drive / Genesis
;  68000 assembly, Motorola syntax, assembler: vasm (vasmm68k_mot)
;
;  Controls: D-Pad = slide tiles, START = new game
;  Video   : H32 (256x224), plane B = tile colours, plane A = numbers/text
; ============================================================================

; ---------------------------------------------------------------------------
; Hardware addresses
; ---------------------------------------------------------------------------
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
PSG_PORT        equ     $C00011
IO_VERSION      equ     $A10001
IO_DATA1        equ     $A10003
IO_CTRL1        equ     $A10009
TMSS_PORT       equ     $A14000

PLANE_A         equ     $C000
PLANE_B         equ     $E000

BOARD_COL       equ     1               ; board origin (tiles)
BOARD_ROW       equ     4

; ---------------------------------------------------------------------------
; RAM variables (68000 RAM = $FF0000-$FFFFFF)
; ---------------------------------------------------------------------------
Board           equ     $FF0000         ; 16 bytes, each = exponent (0 = empty)
Tmp             equ     $FF0010         ; 4 bytes
Out             equ     $FF0014         ; 4 bytes
CellBuf         equ     $FF0018         ; 5 words
DigBuf          equ     $FF0024         ; 8 bytes
Score           equ     $FF0030         ; long
Best            equ     $FF0034         ; long
Seed            equ     $FF0038         ; word
PadPrev         equ     $FF003A         ; byte
Moved           equ     $FF003B         ; byte
LineAdv         equ     $FF003C         ; byte
Won             equ     $FF003D         ; byte
WinNew          equ     $FF003E         ; byte
State           equ     $FF003F         ; byte: 0 title, 1 playing, 2 game over
VBlankFlag      equ     $FF0040         ; byte

; ---------------------------------------------------------------------------
; Vector table ($000-$0FF)
; ---------------------------------------------------------------------------
        dc.l    $00FFFE00               ; 0  initial SP
        dc.l    Start                   ; 1  initial PC
        dc.l    Exc,Exc                 ; 2  bus error, 3 address error
        dc.l    Exc,Exc,Exc,Exc         ; 4-7 illegal, div0, chk, trapv
        dc.l    Exc,Exc                 ; 8  privilege, 9 trace
        dc.l    Exc,Exc                 ; 10 line A, 11 line F
        dcb.l   12,Exc                  ; 12-23 reserved
        dc.l    Exc                     ; 24 spurious
        dc.l    Null,Null               ; 25 lvl1, 26 lvl2
        dc.l    Null                    ; 27 lvl3
        dc.l    Null                    ; 28 lvl4 (HBlank)
        dc.l    Null                    ; 29 lvl5
        dc.l    VInt                    ; 30 lvl6 (VBlank)
        dc.l    Null                    ; 31 lvl7
        dcb.l   16,Exc                  ; 32-47 TRAP #0-15
        dcb.l   16,Exc                  ; 48-63 reserved

; ---------------------------------------------------------------------------
; ROM header ($100-$1FF)
; ---------------------------------------------------------------------------
        dc.b    'SEGA MEGA DRIVE '              ; 16
        dc.b    '(C)HOME 2026.DEC'              ; 16
HdrName1:
        dc.b    '2048'
HdrName1E:
        dcb.b   48-(HdrName1E-HdrName1),' '     ; 48
HdrName2:
        dc.b    '2048'
HdrName2E:
        dcb.b   48-(HdrName2E-HdrName2),' '     ; 48
        dc.b    'GM 00002048-00'                ; 14
        dc.w    $0000                           ; checksum (not checked)
        dc.b    'J'
        dcb.b   15,' '                          ; 16 devices
        dc.l    $00000000                       ; ROM start
        dc.l    $0001FFFF                       ; ROM end (128 KB)
        dc.l    $00FF0000                       ; RAM start
        dc.l    $00FFFFFF                       ; RAM end
        dcb.b   12,' '                          ; SRAM info (none)
        dcb.b   12,' '                          ; modem
        dcb.b   40,' '                          ; notes
        dc.b    'JUE'
        dcb.b   13,' '                          ; region

; ---------------------------------------------------------------------------
; Entry point ($200)
; ---------------------------------------------------------------------------
Start:
        move.w  #$2700,sr
        move.b  IO_VERSION,d0
        andi.b  #$0F,d0
        beq.s   .nt
        move.l  #$53454741,TMSS_PORT    ; 'SEGA'
.nt:
        lea     VDP_DATA,a5
        lea     VDP_CTRL,a6
        move.w  (a6),d0                 ; read status once

        ; ---- VDP registers ----
        lea     VdpRegs(pc),a0
        move.w  #$8000,d1
        moveq   #23,d2
.vr:    move.b  (a0)+,d1
        move.w  d1,(a6)
        addi.w  #$100,d1
        dbra    d2,.vr

        ; ---- clear VRAM ----
        move.l  #$40000000,(a6)
        moveq   #0,d0
        move.w  #$7FFF,d1
.cv:    move.w  d0,(a5)
        dbra    d1,.cv

        ; ---- clear VSRAM (vertical scroll = 0) ----
        move.l  #$40000010,(a6)
        move.l  d0,(a5)
        move.l  d0,(a5)

        ; ---- palettes ----
        move.l  #$C0000000,(a6)
        lea     Palette(pc),a0
        moveq   #63,d0
.cr:    move.w  (a0)+,(a5)
        dbra    d0,.cr

        ; ---- tiles ----
        move.l  #$40000000,(a6)         ; VRAM address 0
        moveq   #0,d0
        moveq   #7,d1
.t0:    move.l  d0,(a5)                 ; tile 0 = blank
        dbra    d1,.t0
        move.l  #$11111111,d2
        move.l  d2,d0
        moveq   #14,d3
.sol:   moveq   #7,d1                   ; tiles 1..15 = solid colour 1..15
.s1:    move.l  d0,(a5)
        dbra    d1,.s1
        add.l   d2,d0
        dbra    d3,.sol

        lea     FontData(pc),a0         ; tiles 16.. = 0-9, A-Z (1bpp -> 4bpp)
        moveq   #35,d3
.gl:    moveq   #7,d2
.fr:    move.b  (a0)+,d0
        moveq   #0,d1
        moveq   #7,d4
.fb:    lsl.l   #4,d1
        add.b   d0,d0
        bcc.s   .fz
        addq.l  #1,d1
.fz:    dbra    d4,.fb
        move.l  d1,(a5)
        dbra    d2,.fr
        dbra    d3,.gl

        ; ---- joypad 1 ----
        move.b  #$40,IO_CTRL1
        move.b  #$40,IO_DATA1

        ; ---- silence PSG ----
        lea     PSG_PORT,a0
        move.b  #$9F,(a0)
        move.b  #$BF,(a0)
        move.b  #$DF,(a0)
        move.b  #$FF,(a0)

        ; ---- clear variables ----
        lea     $FF0000,a0
        moveq   #0,d0
        move.w  #$3F,d1
.cm:    move.l  d0,(a0)+
        dbra    d1,.cm
        move.w  #$ACE1,Seed

        ; ---- first screen ----
        bsr     DrawStatic
        bsr     DrawBoard
        bsr     DrawScore
        lea     StrPress(pc),a0
        bsr     ShowMsg

        move.w  #$8164,(a6)             ; reg 1: display on, VInt on, Mode 5
        move.w  #$2000,sr               ; enable interrupts

; ---------------------------------------------------------------------------
; Main loop
; ---------------------------------------------------------------------------
MainLoop:
        bsr     WaitVBlank
        bsr     ReadPadNew
        move.b  d0,d7
        bsr     Random                  ; keep the RNG moving
        btst    #7,d7                   ; START
        beq.s   .nostart
        bsr     NewGame
        bra     MainLoop
.nostart:
        cmpi.b  #1,State
        bne     MainLoop
        btst    #2,d7                   ; left
        beq.s   .l1
        moveq   #0,d0
        bra.s   .go
.l1:    btst    #3,d7                   ; right
        beq.s   .l2
        moveq   #1,d0
        bra.s   .go
.l2:    btst    #0,d7                   ; up
        beq.s   .l3
        moveq   #2,d0
        bra.s   .go
.l3:    btst    #1,d7                   ; down
        beq     MainLoop
        moveq   #3,d0
.go:    bsr     MoveBoard
        tst.b   Moved
        beq     MainLoop
        bsr     SpawnTile
        move.l  Score,d0
        cmp.l   Best,d0
        bls.s   .nb
        move.l  d0,Best
.nb:    bsr     DrawBoard
        bsr     DrawScore
        tst.b   WinNew
        beq.s   .nw
        clr.b   WinNew
        lea     StrWin(pc),a0
        bsr     ShowMsg
.nw:    bsr     CanMove
        tst.w   d0
        bne     MainLoop
        move.b  #2,State
        lea     StrOver(pc),a0
        bsr     ShowMsg
        bra     MainLoop

; ---------------------------------------------------------------------------
; Interrupts / exceptions
; ---------------------------------------------------------------------------
VInt:
        move.b  #1,VBlankFlag
Null:
        rte

Exc:
        bra.s   Exc

WaitVBlank:
        clr.b   VBlankFlag
.w:     tst.b   VBlankFlag
        beq.s   .w
        rts

; ---------------------------------------------------------------------------
; Joypad: d0.b = pressed buttons (active high): bit0 U,1 D,2 L,3 R,4 B,5 C,6 A,7 START
; ---------------------------------------------------------------------------
ReadPad:
        move.b  #$40,IO_DATA1
        nop
        nop
        move.b  IO_DATA1,d0
        andi.b  #$3F,d0
        move.b  #$00,IO_DATA1
        nop
        nop
        move.b  IO_DATA1,d1
        andi.b  #$30,d1
        lsl.b   #2,d1
        or.b    d1,d0
        not.b   d0
        rts

; d0.b = buttons newly pressed this frame
ReadPadNew:
        bsr     ReadPad
        move.b  PadPrev,d1
        move.b  d0,PadPrev
        not.b   d1
        and.b   d1,d0
        rts

; ---------------------------------------------------------------------------
; Random: d0.w = pseudo random 16 bit (use high bits via mulu+swap)
; ---------------------------------------------------------------------------
Random:
        move.w  Seed,d0
        mulu.w  #25173,d0
        addi.w  #13849,d0
        move.w  d0,Seed
        rts

; ---------------------------------------------------------------------------
; Game logic
; ---------------------------------------------------------------------------
NewGame:
        lea     Board,a0
        moveq   #3,d0
.c:     clr.l   (a0)+
        dbra    d0,.c
        clr.l   Score
        clr.b   Won
        clr.b   WinNew
        move.b  #1,State
        bsr     SpawnTile
        bsr     SpawnTile
        bsr     ClearMsg
        bsr     DrawBoard
        bsr     DrawScore
        rts

; Put a 2 (90%) or 4 (10%) on a random empty cell
SpawnTile:
        lea     Board,a0
        moveq   #0,d1
        moveq   #15,d0
.cnt:   tst.b   0(a0,d0.w)
        bne.s   .nx
        addq.w  #1,d1
.nx:    dbra    d0,.cnt
        tst.w   d1
        beq.s   .done
        bsr     Random
        mulu.w  d1,d0
        swap    d0
        move.w  d0,d2                   ; pick-th empty cell
        moveq   #0,d3
.find:  tst.b   0(a0,d3.w)
        bne.s   .fn
        tst.w   d2
        beq.s   .place
        subq.w  #1,d2
.fn:    addq.w  #1,d3
        bra.s   .find
.place: bsr     Random
        mulu.w  #10,d0
        swap    d0
        moveq   #1,d4
        tst.w   d0
        bne.s   .set
        moveq   #2,d4
.set:   move.b  d4,0(a0,d3.w)
.done:  rts

; d0.w = direction (0 left, 1 right, 2 up, 3 down)
; sets Moved, updates Score / Won / WinNew
MoveBoard:
        clr.b   Moved
        lea     Board,a0
        lea     DirTab(pc),a1
        lsl.w   #2,d0
        moveq   #0,d3
        move.b  0(a1,d0.w),d3           ; first cell of line 0
        move.b  1(a1,d0.w),LineAdv      ; distance between lines
        move.b  2(a1,d0.w),d4
        ext.w   d4                      ; step inside a line (signed)
        moveq   #3,d2
.line:  lea     Tmp,a2
        lea     Out,a3
        clr.l   (a3)
        moveq   #0,d1
        move.w  d3,d6
        moveq   #3,d0
.g:     move.b  0(a0,d6.w),d7           ; gather non-zero cells
        beq.s   .gs
        move.b  d7,0(a2,d1.w)
        addq.w  #1,d1
.gs:    add.w   d4,d6
        dbra    d0,.g

        moveq   #0,d0                   ; i
        moveq   #0,d6                   ; o
.m:     cmp.b   d1,d0
        bge.s   .md
        moveq   #0,d7
        move.b  0(a2,d0.w),d7
        addq.w  #1,d0
        cmp.b   d1,d0
        bge.s   .st
        cmp.b   0(a2,d0.w),d7
        bne.s   .st
        addq.b  #1,d7                   ; merge
        addq.w  #1,d0
        cmpi.b  #11,d7
        bne.s   .nw
        tst.b   Won
        bne.s   .nw
        move.b  #1,Won
        move.b  #1,WinNew
.nw:    moveq   #1,d5
        lsl.l   d7,d5
        add.l   d5,Score
.st:    move.b  d7,0(a3,d6.w)
        addq.w  #1,d6
        bra.s   .m
.md:
        move.w  d3,d6                   ; write back
        moveq   #3,d0
        lea     Out,a3
.wb:    move.b  (a3)+,d7
        cmp.b   0(a0,d6.w),d7
        beq.s   .same
        move.b  #1,Moved
        move.b  d7,0(a0,d6.w)
.same:  add.w   d4,d6
        dbra    d0,.wb

        moveq   #0,d5
        move.b  LineAdv,d5
        add.w   d5,d3
        dbra    d2,.line
        rts

; d0.w = 1 if any move is possible, else 0
CanMove:
        lea     Board,a0
        moveq   #15,d1
.l:     move.b  0(a0,d1.w),d2
        beq.s   .yes                    ; empty cell
        move.w  d1,d3
        andi.w  #3,d3
        cmpi.w  #3,d3
        beq.s   .noR
        cmp.b   1(a0,d1.w),d2
        beq.s   .yes
.noR:   cmpi.w  #12,d1
        bge.s   .noD
        cmp.b   4(a0,d1.w),d2
        beq.s   .yes
.noD:   dbra    d1,.l
        moveq   #0,d0
        rts
.yes:   moveq   #1,d0
        rts

; ---------------------------------------------------------------------------
; VDP helpers
; ---------------------------------------------------------------------------
; d0.w = VRAM address -> issues VRAM write command. Clobbers d0,d1
SetWriteAddr:
        move.w  d0,d1
        andi.w  #$3FFF,d0
        ori.w   #$4000,d0
        swap    d0
        move.w  d1,d0
        rol.w   #2,d0
        andi.w  #3,d0
        move.l  d0,(a6)
        rts

; d2 = column, d3 = row  ->  d0.w = (row*32+col)*2   (preserves d2,d3)
CalcOff:
        move.w  d3,d0
        lsl.w   #5,d0
        add.w   d2,d0
        add.w   d0,d0
        rts

; char (d0.b) -> tile index (d0.w)
CharToTile:
        cmpi.b  #' ',d0
        beq.s   .sp
        cmpi.b  #'A',d0
        bhs.s   .let
        subi.b  #'0',d0
        addi.w  #16,d0
        rts
.let:   subi.b  #'A',d0
        addi.w  #26,d0
        rts
.sp:    moveq   #0,d0
        rts

; a0 = zero terminated string, d2 = col, d3 = row (plane A)
PrintStr:
        bsr     CalcOff
        addi.w  #PLANE_A,d0
        bsr     SetWriteAddr
.c:     moveq   #0,d0
        move.b  (a0)+,d0
        beq.s   .done
        bsr     CharToTile
        move.w  d0,(a5)
        bra.s   .c
.done:  rts

; d0.l value -> DigBuf (least significant digit first), d1.w = digit count
ToDigits:
        movem.l d2-d4,-(sp)
        lea     DigBuf,a1
        moveq   #0,d4
.l:     bsr     Div10
        move.b  d1,(a1)+
        addq.w  #1,d4
        tst.l   d0
        bne.s   .l
        move.w  d4,d1
        movem.l (sp)+,d2-d4
        rts

; d0.l = d0.l / 10, d1.w = remainder (clobbers d2,d3)
Div10:
        move.l  d0,d2
        clr.w   d2
        swap    d2                      ; high word
        divu.w  #10,d2                  ; d2.w = qh, d2.hi = rh
        move.w  d2,d3                   ; d3.w = qh
        move.w  d0,d2                   ; d2 = (rh << 16) | low word
        divu.w  #10,d2                  ; d2.w = ql, d2.hi = remainder
        swap    d2
        move.w  d2,d1                   ; remainder
        swap    d2                      ; low word = ql
        move.w  d3,d0
        swap    d0                      ; high = qh
        move.w  d2,d0                   ; low = ql
        rts

; d0.l = value, d2 = col, d3 = row. Clears 7 tiles then prints number
PrintNumber:
        move.l  d0,-(sp)
        bsr     CalcOff
        addi.w  #PLANE_A,d0
        bsr     SetWriteAddr
        moveq   #6,d0
.cl:    move.w  #0,(a5)
        dbra    d0,.cl
        move.l  (sp)+,d0
        bsr     ToDigits
        move.w  d1,d4
        bsr     CalcOff
        addi.w  #PLANE_A,d0
        bsr     SetWriteAddr
        lea     DigBuf,a1
        adda.w  d4,a1
        subq.w  #1,d4
.pd:    moveq   #0,d0
        move.b  -(a1),d0
        addi.w  #16,d0
        move.w  d0,(a5)
        dbra    d4,.pd
        rts

; ---------------------------------------------------------------------------
; Drawing
; ---------------------------------------------------------------------------
DrawStatic:
        lea     StrTitle(pc),a0
        moveq   #1,d2
        moveq   #1,d3
        bsr     PrintStr
        lea     StrScore(pc),a0
        moveq   #25,d2
        moveq   #4,d3
        bsr     PrintStr
        lea     StrBest(pc),a0
        moveq   #25,d2
        moveq   #7,d3
        bsr     PrintStr
        lea     StrHelp(pc),a0
        moveq   #1,d2
        moveq   #26,d3
        bsr     PrintStr
        rts

DrawScore:
        move.l  Score,d0
        moveq   #25,d2
        moveq   #5,d3
        bsr     PrintNumber
        move.l  Best,d0
        moveq   #25,d2
        moveq   #8,d3
        bsr     PrintNumber
        rts

ClearMsg:
        moveq   #1,d2
        moveq   #2,d3
        bsr     CalcOff
        addi.w  #PLANE_A,d0
        bsr     SetWriteAddr
        moveq   #29,d0
.l:     move.w  #0,(a5)
        dbra    d0,.l
        rts

; a0 = message string
ShowMsg:
        bsr     ClearMsg
        moveq   #1,d2
        moveq   #2,d3
        bra     PrintStr

; Draw all 16 cells: plane B = coloured block (5x4 tiles), plane A = number
DrawBoard:
        lea     Board,a2
        moveq   #0,d6
.cell:  moveq   #0,d5
        move.b  0(a2,d6.w),d5           ; exponent
        moveq   #1,d4                   ; colour index
        tst.b   d5
        beq.s   .k
        move.w  d5,d4
        addq.w  #1,d4
        cmpi.w  #15,d4
        ble.s   .k
        moveq   #15,d4
.k:     ori.w   #$2000,d4               ; palette line 1
        move.w  d6,d3
        lsr.w   #2,d3
        mulu.w  #5,d3
        addi.w  #BOARD_ROW,d3           ; tile row of cell
        move.w  d6,d2
        andi.w  #3,d2
        mulu.w  #6,d2
        addi.w  #BOARD_COL,d2           ; tile col of cell
        moveq   #3,d7
.row:   bsr     CalcOff
        addi.w  #PLANE_B,d0
        bsr     SetWriteAddr
        rept    5
        move.w  d4,(a5)
        endr
        addq.w  #1,d3
        dbra    d7,.row
        subq.w  #3,d3                   ; number row = cell row + 1

        lea     CellBuf,a3
        clr.l   (a3)
        clr.l   4(a3)
        clr.w   8(a3)
        tst.b   d5
        beq.s   .wr
        moveq   #1,d0
        lsl.l   d5,d0                   ; value = 1 << exponent
        bsr     ToDigits                ; d1 = digit count
        cmpi.w  #5,d1
        ble.s   .ok5
        moveq   #5,d1
.ok5:   move.w  #0,d4                   ; white text
        cmpi.b  #2,d5
        bhi.s   .wp
        move.w  #$4000,d4               ; dark text (palette line 2) on 2 and 4
.wp:    moveq   #5,d0
        sub.w   d1,d0
        lsr.w   #1,d0
        add.w   d1,d0
        subq.w  #1,d0
        add.w   d0,d0                   ; byte offset of least significant digit
        lea     DigBuf,a1
        subq.w  #1,d1
.dg:    moveq   #0,d5
        move.b  (a1)+,d5
        add.w   d4,d5
        addi.w  #16,d5
        move.w  d5,0(a3,d0.w)
        subq.w  #2,d0
        dbra    d1,.dg
.wr:    bsr     CalcOff
        addi.w  #PLANE_A,d0
        bsr     SetWriteAddr
        lea     CellBuf,a3
        rept    5
        move.w  (a3)+,(a5)
        endr
        addq.w  #1,d6
        cmpi.w  #16,d6
        blt     .cell
        rts

; ---------------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------------
VdpRegs:
        dc.b    $04                     ; 0
        dc.b    $04                     ; 1  display off, Mode 5
        dc.b    $30                     ; 2  plane A = $C000
        dc.b    $2C                     ; 3  window  = $B000
        dc.b    $07                     ; 4  plane B = $E000
        dc.b    $6C                     ; 5  sprites = $D800
        dc.b    $00                     ; 6
        dc.b    $00                     ; 7  backdrop = palette 0 colour 0
        dc.b    $00                     ; 8
        dc.b    $00                     ; 9
        dc.b    $FF                     ; 10
        dc.b    $00                     ; 11
        dc.b    $00                     ; 12 H32
        dc.b    $37                     ; 13 hscroll = $DC00
        dc.b    $00                     ; 14
        dc.b    $02                     ; 15 auto increment 2
        dc.b    $00                     ; 16 plane size 32x32
        dc.b    $00                     ; 17
        dc.b    $00                     ; 18
        dc.b    $00                     ; 19
        dc.b    $00                     ; 20
        dc.b    $00                     ; 21
        dc.b    $00                     ; 22
        dc.b    $00                     ; 23

Palette:                                ; format $0BGR
        ; line 0: background, white text, yellow
        dc.w    $0422,$0EEE,$00EE
        dcb.w   13,0
        ; line 1: tile colours (index 1 = empty cell, 2 = "2", 3 = "4", ...)
        dc.w    $0000,$0644,$0CEE,$08CE,$06AE,$068E,$046E,$026E
        dc.w    $06CE,$04CE,$02CE,$00CE,$00EE,$0E24,$0E64,$0EA8
        ; line 2: dark text
        dc.w    $0000,$0224
        dcb.w   14,0
        ; line 3: unused
        dcb.w   16,0

DirTab:                                 ; first, line advance, step, pad
        dc.b    0,4,1,0                 ; left
        dc.b    3,4,-1,0                ; right
        dc.b    0,1,4,0                 ; up
        dc.b    12,1,-4,0               ; down

StrTitle:       dc.b    '2048',0
StrScore:       dc.b    'SCORE',0
StrBest:        dc.b    'BEST',0
StrHelp:        dc.b    'D PAD MOVE  START NEW GAME',0
StrPress:       dc.b    'PRESS START',0
StrWin:         dc.b    'YOU WIN KEEP GOING',0
StrOver:        dc.b    'GAME OVER PRESS START',0
        even

; 8x8 1bpp font: 0-9 then A-Z
FontData:
        dc.b    $3C,$66,$6E,$76,$66,$66,$3C,$00         ; 0
        dc.b    $18,$38,$18,$18,$18,$18,$7E,$00         ; 1
        dc.b    $3C,$66,$06,$0C,$18,$30,$7E,$00         ; 2
        dc.b    $3C,$66,$06,$1C,$06,$66,$3C,$00         ; 3
        dc.b    $0C,$1C,$3C,$6C,$7E,$0C,$0C,$00         ; 4
        dc.b    $7E,$60,$7C,$06,$06,$66,$3C,$00         ; 5
        dc.b    $3C,$60,$7C,$66,$66,$66,$3C,$00         ; 6
        dc.b    $7E,$06,$0C,$18,$30,$30,$30,$00         ; 7
        dc.b    $3C,$66,$66,$3C,$66,$66,$3C,$00         ; 8
        dc.b    $3C,$66,$66,$3E,$06,$0C,$38,$00         ; 9
        dc.b    $18,$3C,$66,$66,$7E,$66,$66,$00         ; A
        dc.b    $7C,$66,$66,$7C,$66,$66,$7C,$00         ; B
        dc.b    $3C,$66,$60,$60,$60,$66,$3C,$00         ; C
        dc.b    $78,$6C,$66,$66,$66,$6C,$78,$00         ; D
        dc.b    $7E,$60,$60,$7C,$60,$60,$7E,$00         ; E
        dc.b    $7E,$60,$60,$7C,$60,$60,$60,$00         ; F
        dc.b    $3C,$66,$60,$6E,$66,$66,$3C,$00         ; G
        dc.b    $66,$66,$66,$7E,$66,$66,$66,$00         ; H
        dc.b    $3C,$18,$18,$18,$18,$18,$3C,$00         ; I
        dc.b    $1E,$0C,$0C,$0C,$0C,$6C,$38,$00         ; J
        dc.b    $66,$6C,$78,$70,$78,$6C,$66,$00         ; K
        dc.b    $60,$60,$60,$60,$60,$60,$7E,$00         ; L
        dc.b    $63,$77,$7F,$6B,$63,$63,$63,$00         ; M
        dc.b    $66,$76,$7E,$7E,$6E,$66,$66,$00         ; N
        dc.b    $3C,$66,$66,$66,$66,$66,$3C,$00         ; O
        dc.b    $7C,$66,$66,$7C,$60,$60,$60,$00         ; P
        dc.b    $3C,$66,$66,$66,$66,$3C,$0E,$00         ; Q
        dc.b    $7C,$66,$66,$7C,$78,$6C,$66,$00         ; R
        dc.b    $3C,$66,$60,$3C,$06,$66,$3C,$00         ; S
        dc.b    $7E,$18,$18,$18,$18,$18,$18,$00         ; T
        dc.b    $66,$66,$66,$66,$66,$66,$3C,$00         ; U
        dc.b    $66,$66,$66,$66,$66,$3C,$18,$00         ; V
        dc.b    $63,$63,$63,$6B,$7F,$77,$63,$00         ; W
        dc.b    $66,$66,$3C,$18,$3C,$66,$66,$00         ; X
        dc.b    $66,$66,$66,$3C,$18,$18,$18,$00         ; Y
        dc.b    $7E,$06,$0C,$18,$30,$60,$7E,$00         ; Z

RomEnd:
