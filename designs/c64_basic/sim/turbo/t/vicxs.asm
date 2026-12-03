; SPDX-License-Identifier: GPL-3.0-or-later
; VIC-X's ports in a stream, for run.py's vicxmode test, which changes the speed all the time while this runs: 2048 bytes
; (the low byte of their number) go out through port 0, then come back through port 1 and are compared. An access strobed
; twice or not at all moves every later byte by one. $C300/1 port 0's address after the writes ($0A00), $C302/3 port 1's
; after the reads, $C310/1 the number of wrong bytes, $C100 = 1 when done.
*=$C000
        sei
        lda #0
        sta $C100
        sta $C310
        sta $C311
        lda #$56
        sta $D06F
        lda #$58
        sta $D06F
        lda #$21
        sta $D06F
        lda #$00
        sta $D04C               ; port 0 at $00200, step 1
        lda #$02
        sta $D04D
        lda #$08
        sta $D04E
        ldy #8
        ldx #0
w1      stx $D04F
        inx
        bne w1
        dey
        bne w1
        lda $D04C
        sta $C300
        lda $D04D
        sta $C301
        lda #$00
        sta $D050               ; port 1 at $00200, step 1
        lda #$02
        sta $D051
        lda #$08
        sta $D052
        ldy #8
        ldx #0
r1      cpx $D053               ; one read of the port
        beq ok
        inc $C310
        bne ok
        inc $C311
ok      inx
        bne r1
        dey
        bne r1
        lda $D050
        sta $C302
        lda $D051
        sta $C303
        lda #$00
        sta $D06F
        lda #1
        sta $C100
        cli
        rts
