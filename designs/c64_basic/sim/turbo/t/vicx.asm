; SPDX-License-Identifier: GPL-3.0-or-later
; VIC-X's registers ($D040-$D06F) at the speed in force: unlock, ID, port 0 writes and port 1 reads of 16 bytes of
; VRAM (each access steps its port once), the port addresses after them, the VIC-II's own registers untouched, and
; the mirrors back after a relock. Results at $C300.., $C100 = 1 when done. run.py compares a run at 1 MHz with
; runs in turbo and checks the values.
*=$C000
        sei
        lda #0
        sta $C100
        lda #$A1
        sta $D000               ; VIC-II sprite 0 x: what $D040 mirrors while locked
        lda #$C3
        sta $D00C               ; what $D04C mirrors
        lda #$C5
        sta $D00F               ; what $D04F mirrors
        lda $D040
        sta $C300               ; locked: $A1
        lda #$56
        sta $D06F
        lda #$58
        sta $D06F
        lda #$21
        sta $D06F
        lda $D040
        sta $C301               ; $56
        lda $D041
        sta $C302               ; $58
        lda #$00
        sta $D04C               ; port 0 at $00100, step 1
        lda #$01
        sta $D04D
        lda #$08
        sta $D04E
        ldx #0
w1      txa
        asl
        asl
        asl
        adc #3                  ; 8x + 3 (carry clear: x < 32)
        sta $D04F
        inx
        cpx #16
        bne w1
        lda $D04C
        sta $C303               ; $10: sixteen steps, not thirty-two
        lda $D04D
        sta $C304               ; $01
        lda #$00
        sta $D050               ; port 1 at $00100, step 1 ($D051/$D052 share their low six bits with $D011/$D012)
        lda #$01
        sta $D051
        lda #$08
        sta $D052
        ldx #0
r1      lda $D053
        sta $C310,x             ; 8x + 3
        inx
        cpx #16
        bne r1
        lda $D050
        sta $C305               ; $10
        lda $D051
        sta $C306               ; $01
        lda $D052
        sta $C307               ; $08
        lda $D000
        sta $C308               ; $A1: no VIC-X write went to the VIC-II
        lda $D00C
        sta $C309               ; $C3
        lda $D00F
        sta $C30A               ; $C5
        lda #$00
        sta $D06F               ; relock
        lda $D040
        sta $C30B               ; $A1 again
        lda $D04C
        sta $C30C               ; $C3
        lda #1
        sta $C100
        cli
        rts
