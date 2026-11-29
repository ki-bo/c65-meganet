; -----------------------------------------------------------------------------
; Drop-downs (kind 12), edit areas (kind 13), the drop-down's pop-up list and the toast.
; -----------------------------------------------------------------------------

WIN_POPUP = $f2                 ; window id of the pop-up list

; ---- drop-down --------------------------------------------------------------------------------
; Sunken white, the selected row's text, an arrow box 11 wide at the right. Focused: the text
; area navy with white text. A click (or SPACE) opens the pop-up list; UP / DOWN pick the
; row above / below at once.
; gd_dropdown: draw drop-down gi (R = its rectangle, clip set by caller): frame, text, arrow box.
gd_dropdown
        lda #C_BLACK            ; frame: black top/left, white bottom/right (sunken)
        ldx #C_WHITE
        jsr r_frame
        jsr r_inset             ; R = inner rectangle
        jsr r_save              ; inner
        jsr sb_rect             ; the arrow box
        lda #G_DOWN
        jsr sb_box              ; draw the box with the down arrow
        jsr r_restore           ; back to the inner rectangle
        sec                     ; the text area: inner minus the box
        lda rw
        sbc #11
        sta rw
        bcs +
        dec rw+1
+       lda #C_WHITE            ; normal colours: black on white
        sta bgc
        lda #C_BLACK
        sta fgc
        ldx gi                  ; X = this drop-down
        cpx focus_g             ; focused?
        bne +
        lda #C_NAVY             ; focused: white on navy
        sta bgc
        lda #C_WHITE
        sta fgc
+       lda bgc
        jsr r_fill              ; clear the text area
        jsr clip_to_r           ; clip to it
        bcs ddr_out             ; nothing visible
        ldx gi                  ; the selected row
        lda g_vh,x              ; row number is a word: high byte set = none selected
        bne ddr_out
        ldy g_st,x              ; Y = the store of the drop-down
        cpy #$ff                ; no store
        beq ddr_out
        lda g_vl,x              ; selected row
        cmp st_count,y          ; beyond the rows of the store?
        bcs ddr_out
        phy                     ; X = store (via the stack)
        plx
        jsr st_get              ; the row's text to LBUF (length byte first)
        clc                     ; text at x = inner x + 2
        lda rx
        adc #2
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry                  ; y = inner y + 1
        inc
        sta ty
        lda #<(LBUF+1)          ; sptr = the characters after the length byte
        sta sptr
        lda #>(LBUF+1)
        sta sptr+1
        lda LBUF
        sta tlen
        lda #0
        sta tflags              ; not bold
        jsr draw_text
ddr_out jmp gd_out              ; done (common exit of the gadget drawers)

; dd_key: A = key for the focused drop-down gi. C = 1 if used.
; SPACE opens the list; UP / DOWN pick the row above / below at once.
dd_key
        cmp #' '
        bne +
        jsr popup_open
        sec                     ; used
        rts
+       cmp #K_UP
        beq +
        cmp #K_DOWN
        beq +
        clc                     ; not a drop-down key
        rts
+       sta u2                  ; u2 = the key
        ldx gi
        ldy g_st,x              ; Y = store
        cpy #$ff
        beq ddk_yes             ; no store, or no rows: key used, nothing to do
        lda st_count,y
        beq ddk_yes
        sta u3                  ; u3 = number of rows
        lda g_vh,x              ; none yet: the first row
        beq +
        lda #0                  ; row 0
        bra ddk_set
+       lda u2                  ; UP: one row above (not before the first)
        cmp #K_UP
        bne +
        lda g_vl,x
        beq ddk_yes             ; already the first
        dec
        bra ddk_set
+       lda g_vl,x              ; DOWN: one row below (not past the last)
        inc
        cmp u3
        bcs ddk_yes             ; already the last
ddk_set jsr dd_pick             ; select and send it
ddk_yes sec                     ; used
        rts

; dd_pick: row A of drop-down gi: shown, SELECT sent. Uses everything.
dd_pick
        ldx gi
        sta g_vl,x              ; selected row (word)
        sta u0                  ; u1:u0 = the row for the event
        lda #0
        sta g_vh,x
        sta u1
        jsr g_redraw            ; draw the new text
        jmp ev_select_u         ; send the SELECT event

; ---- the pop-up list -------------------------------------------------------------------------
; A client window ($F2) right under the drop-down with a list box that shows the drop-down's
; store (up to 10 rows, the scroll bar for more). A click on a row picks it; UP / DOWN move,
; RETURN picks, ESC or a press outside closes it.
pp_dd    !byte $ff              ; the drop-down it belongs to

popup_open
        ldx gi
        ldy g_st,x
        cpy #$ff                ; no store: nothing to show
        bne +
        rts
+       lda st_count,y          ; no rows: nothing to show
        bne +
        rts
+       stx pp_dd               ; remember the drop-down and its store
        sty pp_st
        cmp #10                 ; rows shown: at most 10
        bcc +
        lda #10
+       asl                     ; h = rows * 8 + 6
        asl
        asl
        clc
        adc #6
        sta p_h                 ; p_h = window height
        jsr g_rect              ; the drop-down on the screen
        clc                     ; w = drop-down w + 16, at least 64
        lda rw
        adc #16
        sta p_w
        lda rw+1
        adc #0
        sta p_w+1
        bne +
        lda p_w
        cmp #64
        bcs +
        lda #64
        sta p_w
+       sec                     ; x = drop-down x - 4, kept on the screen
        lda rx
        sbc #4
        sta p_x
        lda rx+1
        sbc #0
        sta p_x+1
        bcs +
        lda #0
        sta p_x
        sta p_x+1
+       clc                     ; right edge past SCR_W - 8?
        lda p_x
        adc p_w
        sta u0                  ; u1:u0 = x + w
        lda p_x+1
        adc p_w+1
        sta u1
        lda u0
        cmp #<(SCR_W - 8 + 1)
        lda u1
        sbc #>(SCR_W - 8 + 1)
        bcc +                   ; fits
        sec
        lda #<(SCR_W - 8)       ; then x = SCR_W - 8 - w
        sbc p_w
        sta p_x
        lda #>(SCR_W - 8)
        sbc p_w+1
        sta p_x+1
+       lda ry                  ; y = under the drop-down, or above it if it does not fit
        clc
        adc rh
        sta p_y
        clc
        adc p_h
        adc #4                  ; (the bare window's frame)
        bcs pp_up               ; (past 255)
        cmp #SCR_H+1
        bcc pp_ok               ; fits below
pp_up   lda ry                  ; above: y = ry - h - 4
        sec
        sbc p_h
        bcc pp_top
        sec
        sbc #4
        bcc pp_top
        cmp #MENU_H
        bcs +
pp_top  lda #MENU_H             ; (at most up to the bar)
+       sta p_y
pp_ok   lda #WIN_POPUP          ; new bare window with the pop-up's id
        sta p_id
        lda #WF_BARE            ; no title bar: the rows right under the frame
        sta p_fl
        jsr win_new
        bcc +
        rts                     ; no free window
+       jsr w_title_ptr         ; no title
        ldy #0
        tya                     ; A = 0
        sta (gptr),y
        lda #1                  ; the list box inside: id 1, at 0,0 of the window client
        sta p_id
        lda #K_LISTBOX
        sta p_kind
        lda #0
        sta p_x
        sta p_x+1
        sta p_y
        sta p_fl
        jsr gad_new
        bcs +                   ; no free gadget
        lda pp_st               ; the drop-down's store, not owned
        sta g_st,x
        ldy pp_dd               ; take over its selected row
        lda g_vl,y
        sta g_vl,x
        lda g_vh,y
        sta g_vh,x
        jsr list_show_sel       ; scroll the selection into view
        lda #WIN_POPUP
        jsr win_find
        stx wi
        jsr win_show            ; draw the window
        lda #WIN_POPUP          ; the focus on its list
        jsr win_find
        stx wi
        jsr focus_top
+       rts
pp_st    !byte 0                ; the drop-down's store

; popup_close: the pop-up goes, the focus back to its drop-down. Uses everything.
popup_close
        lda #WIN_POPUP
        jsr win_find
        bcs +
        rts                     ; not open
+       stx wi
        jsr win_close
        lda pp_dd
        cmp #$ff
        beq +                   ; no drop-down: focus whatever is on top
        sta gi
        lda #$ff                ; forget the link
        sta pp_dd
        ldx gi
        lda g_win,x             ; its window gone? then focus the top window
        cmp #$ff
        beq +
        jmp focus_set           ; focus the drop-down
+       jmp focus_top

; popup_select: lp_row picked in the pop-up's list (by mouse, or RETURN): to the drop-down.
popup_select
        lda pp_dd
        pha                     ; save the drop-down
        lda lp_row
        pha                     ; save the row
        jsr popup_close
        pla
        plx                     ; X = the drop-down
        cpx #$ff
        beq +
        stx gi
        jmp dd_pick
+       rts

; popup_outside: a press: if the pop-up is open and the pointer is not on it, it closes and
; the press is used up (C = 1). Uses everything.
popup_outside
        lda #WIN_POPUP
        jsr win_find
        bcs +
        rts                     ; (C = 0)
+       stx wi
        jsr w_rect              ; R = the pop-up's rectangle
        jsr in_r                ; pointer inside?
        bcc +
        clc                     ; inside: not used here
        rts
+       jsr popup_close         ; outside: close it
        sec                     ; press used up
        rts

; ---- edit areas -------------------------------------------------------------------------------
; Lines of (w - 17) / 8 columns (at most 63), at most 32, in the gadget's store (64 bytes a
; line). The caret: line g_vl, column g_car. Typing wraps at the last space (the word goes
; down onto a new line); RETURN splits the line; DEL at the start joins it to the line above
; when it fits.

; edit_cols: A = columns of edit gi. Uses A, X.
edit_cols
        jsr view_cols           ; columns by the width
        cmp #64                 ; at most 63
        bcc +
        lda #63
+       rts

; edit_append: the string at sptr as the next line of edit gi (initial contents).
edit_append
        ldx gi
        ldy g_st,x
        cpy #$ff                ; no store
        beq +
        lda st_count,y
        cmp #ELINES             ; full
        bcs +
        pha                     ; keep the old count = the new line's number
        inc
        sta st_count,y          ; one more line
        ldy #0
        lda (sptr),y            ; length byte
        sta wlen
        clc
        lda sptr
        adc #1                  ; wpiece = sptr + 1 (the characters)
        sta wpiece
        lda sptr+1
        adc #0
        sta wpiece+1
        ldx gi
        lda g_st,x              ; X = store
        tax
        pla                     ; A = line number
        jsr st_put              ; store the line
        ldx gi
        lda #1                  ; mark the gadget for redraw
        sta g_dirty,x
+       rts

; ed_get / ed_put: line A of edit gi <-> LBUF. Use A, X, Y.
ed_get
        ldx gi
        ldy g_st,x
        phy                     ; X = store (via the stack)
        plx
        jmp st_get              ; line A to LBUF
ed_put
        pha                     ; keep the line number
        lda #<(LBUF+1)          ; source = the characters after the length byte
        sta wpiece
        lda #>(LBUF+1)
        sta wpiece+1
        lda LBUF
        sta wlen
        ldx gi
        lda g_st,x
        tax
        pla
        jmp st_put              ; LBUF to line A

; ed_count: A = lines of edit gi (an empty edit counts as one empty line). Uses A, X, Y.
ed_count
        ldx gi
        ldy g_st,x
        lda st_count,y
        bne +
        lda #0                  ; a first, empty line
        sta LBUF
        jsr ed_put
        ldx gi
        ldy g_st,x
        lda #1
        sta st_count,y          ; one line
+       rts

; ed_ins_line: an empty line at A (the lines from A move down one). C = 1 if full.
ed_ins_line
        sta ed_at
        ldx gi
        ldy g_st,x
        lda st_count,y
        cmp #ELINES             ; full?
        bcc +
        rts                     ; full: C = 1
+       sta ed_i                ; from the last down to A: line i -> i + 1
        inc
        sta st_count,y          ; one more line
-       lda ed_i
        cmp ed_at
        beq +
        dec
        jsr ed_get
        lda ed_i
        jsr ed_put
        dec ed_i
        bra -
+       lda #0                  ; the new line at A is empty
        sta LBUF
        lda ed_at
        jsr ed_put
        clc                     ; C = 0: inserted
        rts

; ed_del_line: line A goes (the lines after it move up one).
ed_del_line
        sta ed_i
-       ldx gi
        ldy g_st,x
        lda ed_i
        inc
        cmp st_count,y          ; last line reached?
        bcs +
        jsr ed_get              ; line i + 1 -> line i
        lda ed_i
        jsr ed_put
        inc ed_i
        bra -
+       lda st_count,y          ; one line less
        dec
        sta st_count,y
        rts
ed_at   !byte 0                 ; line to insert at
ed_i    !byte 0                 ; line index
ed_keep !byte 0                 ; ek_wrap: characters kept on the line
ed_c    !byte 0                 ; the key
ed_cols !byte 0                 ; columns of the edit

; edit_key: A = key for the focused edit gi. C = 1 if used.
; Printable keys insert at the caret (wrapping at the width), RETURN splits the line, DEL deletes or joins,
; the arrows and HOME move the caret. Every path ends in ek_done (caret line in view, redraw, C = 1).
edit_key
        sta ed_c
        ldx gi
        ldy g_st,x
        cpy #$ff                ; no store: not used
        bne +
        clc
        rts
+       jsr edit_cols
        sta ed_cols
        jsr ed_count            ; make sure there is a line 0
        lda ed_c
        cmp #K_RET
        lbeq ek_ret
        cmp #K_DEL
        lbeq ek_del
        cmp #K_LEFT
        lbeq ek_left
        cmp #K_RIGHT
        lbeq ek_right
        cmp #K_UP
        lbeq ek_up
        cmp #K_DOWN
        lbeq ek_down
        cmp #K_HOME
        lbeq ek_home
        cmp #' '                ; printable ($20-$7e)?
        bcc ek_no
        cmp #$7f
        bcc ek_char
ek_no   clc                     ; not used
        rts

ek_char ldx gi                  ; insert at the caret
        lda g_vl,x              ; the caret's line
        jsr ed_get
        ldx gi
        lda LBUF                ; move car+1 .. len one on
        tay                     ; Y = length
-       tya
        cmp g_car,x
        beq +
        lda LBUF,y
        sta LBUF+1,y
        dey
        bra -
+       lda ed_c                ; the new character at the caret
        sta LBUF+1,y
        inc LBUF
        inc g_car,x             ; caret after it
        lda LBUF
        cmp ed_cols             ; longer than the width?
        beq +
        bcs ek_wrap
+       lda g_vl,x              ; fits: store the line
        jsr ed_put
        jmp ek_done
ek_wrap ldy ed_cols             ; too long: cut after the last space at or before the width
-       lda LBUF,y
        cmp #' '
        beq +
        dey
        bne -
        ldy ed_cols             ; no space: cut at the width
        sty ed_keep               ; ed_keep = characters kept
        bra ++
+       sty ed_keep               ; (the space stays at the end of the line)
++      ldx #0                  ; the tail to ed_tmp
        ldy ed_keep
-       cpy LBUF
        bcs +
        iny
        lda LBUF,y
        inx
        sta ed_tmp,x
        bra -
+       stx ed_tmp              ; tail length
        ldx gi                  ; a new line below for it, if there is room
        ldy g_st,x
        lda st_count,y
        cmp #ELINES
        bcc +
        lda LBUF                ; full: the character is not taken
        dec
        sta LBUF
        dec g_car,x
        jmp ek_done
+       lda ed_keep             ; the line keeps only its first part
        sta LBUF
        ldx gi
        lda g_vl,x
        jsr ed_put
        ldx gi
        lda g_vl,x
        inc
        jsr ed_ins_line         ; new empty line below
        ldx #0                  ; the tail into it
-       lda ed_tmp,x
        sta LBUF,x
        inx
        cpx #64
        bne -
        ldx gi
        lda g_vl,x
        inc
        jsr ed_put
        ldx gi                  ; the caret: past the cut -> on the new line
        lda g_car,x
        cmp ed_keep
        lbeq ek_done
        lbcc ek_done
        sec
        sbc ed_keep
        sta g_car,x
        inc g_vl,x
        jmp ek_done

ek_ret  ldx gi                  ; split the line at the caret
        lda g_vl,x
        jsr ed_get
        ldx gi
        ldy g_st,x
        lda st_count,y
        cmp #ELINES
        lbcs ek_done            ; no room for another line
        ldx #0                  ; the tail
        ldy gi
        lda g_car,y
        tay                     ; Y = caret column
-       cpy LBUF
        bcs +
        iny
        lda LBUF,y
        inx
        sta ed_tmp,x
        bra -
+       stx ed_tmp              ; tail length
        ldx gi
        lda g_car,x
        sta LBUF                ; the line ends at the caret
        lda g_vl,x
        jsr ed_put
        ldx gi
        lda g_vl,x
        inc
        jsr ed_ins_line
        ldx #0                  ; the tail into the new line
-       lda ed_tmp,x
        sta LBUF,x
        inx
        cpx #64
        bne -
        ldx gi
        lda g_vl,x
        inc
        jsr ed_put
        ldx gi
        inc g_vl,x              ; the caret to the start of the new line
        lda #0
        sta g_car,x
        jmp ek_done

ek_del  ldx gi
        lda g_car,x
        beq ek_join
        lda g_vl,x              ; delete left of the caret
        jsr ed_get
        ldx gi
        ldy g_car,x
-       cpy LBUF
        beq +
        lda LBUF+1,y
        sta LBUF,y
        iny
        bra -
+       dec LBUF
        dec g_car,x
        lda g_vl,x
        jsr ed_put
        jmp ek_done
ek_join lda g_vl,x              ; at the start: onto the line above, if it fits
        lbeq ek_done
        jsr ed_get              ; this line -> ed_tmp
        ldx #0
-       lda LBUF,x
        sta ed_tmp,x
        inx
        cpx #64
        bne -
        ldx gi
        lda g_vl,x
        dec
        jsr ed_get              ; the line above
        lda LBUF
        clc
        adc ed_tmp              ; combined length
        cmp ed_cols
        beq +
        lbcs ek_done            ; too long: nothing
+       ldx gi
        lda LBUF
        sta g_car,x             ; the caret at the join
        ldy LBUF                ; append
        ldx #0
-       cpx ed_tmp
        beq +
        lda ed_tmp+1,x
        sta LBUF+1,y
        iny
        inx
        bra -
+       sty LBUF                ; new length
        ldx gi
        lda g_vl,x
        dec
        jsr ed_put              ; store the joined line above
        ldx gi
        lda g_vl,x
        jsr ed_del_line         ; remove this line
        ldx gi
        dec g_vl,x              ; the caret's line is the one above
        lbra ek_done

ek_left ldx gi
        lda g_car,x
        beq +
        dec g_car,x
        lbra ek_done
+       lda g_vl,x              ; to the end of the line above
        lbeq ek_done
        dec g_vl,x
        bra ek_end
ek_right
        ldx gi
        lda g_vl,x
        jsr ed_get
        ldx gi
        lda g_car,x
        cmp LBUF                ; at the end of the line?
        bcs +
        inc g_car,x
        bra ek_done
+       ldy g_st,x              ; to the start of the next line
        lda g_vl,x
        inc
        cmp st_count,y
        bcs ek_done             ; no next line
        sta g_vl,x
        lda #0
        sta g_car,x
        bra ek_done
ek_up   ldx gi
        lda g_vl,x
        beq ek_done             ; already the first line
        dec g_vl,x
        bra ek_clamp
ek_down ldx gi
        ldy g_st,x
        lda g_vl,x
        inc
        cmp st_count,y
        bcs ek_done             ; already the last line
        sta g_vl,x
        bra ek_clamp
ek_home ldx gi
        lda #0
        sta g_car,x
        bra ek_done
ek_end  lda g_vl,x              ; caret to the end of its line
        jsr ed_get
        ldx gi
        lda LBUF
        sta g_car,x
        bra ek_done
ek_clamp
        lda g_vl,x              ; caret column at most the line's length
        jsr ed_get
        ldx gi
        lda g_car,x
        cmp LBUF
        bcc ek_done
        lda LBUF
        sta g_car,x
ek_done jsr ed_show             ; the caret's line in view, drawn
        jsr g_redraw
        sec                     ; key used
        rts

; ed_show: scroll edit gi so that the caret's line shows. Uses A, X, t4, u6.
ed_show
        jsr rows_vis
        sta u6                  ; u6 = rows visible
        ldx gi
        lda g_vl,x
        cmp g_scr,x             ; above the top row?
        bcs +
        sta g_scr,x             ; then the caret's line becomes the top row
        rts
+       sec
        sbc g_scr,x
        cmp u6                  ; below the last visible row?
        bcc +
        lda g_vl,x              ; then the top row = caret line - rows + 1
        sec
        sbc u6
        inc
        sta g_scr,x
+       rts

; edit_caret: inside gd_rows (clip = the text area, inner rectangle saved): the caret of a
; focused edit, a black bar 1 x 8.
edit_caret
        ldx gi
        cpx focus_g             ; only for the focused edit
        bne +
        lda g_vl,x
        sec
        sbc g_scr,x             ; row on screen = caret line - top row
        bcc +                   ; above the view
        cmp rv_vis
        bcs +                   ; below the view
        asl
        asl
        asl
        sta u0                  ; u0 = row * 8
        jsr r_restore_keep      ; R = the inner rectangle again
        lda ry
        clc
        adc #2
        adc u0
        sta ry                  ; y = inner y + 2 + row * 8
        lda #8
        sta rh
        ldx gi
        lda g_car,x             ; x = inner x + 1 + car * 8: the text starts at inner x + 2, the bar goes
                                ; one pixel left of the character (as in the text box)
        sta u0                  ; u1:u0 = caret column * 8
        lda #0
        sta u1
        asl u0
        rol u1
        asl u0
        rol u1
        asl u0
        rol u1
        clc
        lda rx
        adc u0                  ; x = inner x + caret column * 8 + 1
        sta rx
        lda rx+1
        adc u1
        sta rx+1
        clc
        lda rx
        adc #1
        sta rx
        bcc ++
        inc rx+1
++      lda #1
        sta rw
        lda #0
        sta rw+1
        lda #C_BLACK
        jsr r_fill
+       rts

; edit_click: a press on the text of edit gi (R = inner rectangle): the caret there.
edit_click
        jsr focus_set
        jsr ed_count
        lda mouse_y             ; line = top + (y - inner y - 2) / 8, at most the last
        sec
        sbc ry
        sec
        sbc #2
        bcs +
        lda #0
+       lsr
        lsr
        lsr
        ldx gi
        clc
        adc g_scr,x
        ldy g_st,x
        cmp st_count,y
        bcc +
        lda st_count,y          ; past the last line: the last line
        dec
+       sta g_vl,x              ; caret line
        sec                     ; column = (x - inner x - 2) / 8
        lda mouse_x
        sbc rx
        sta u0
        lda mouse_x+1
        sbc rx+1
        sta u1
        sec
        lda u0
        sbc #2
        sta u0
        bcs +
        dec u1
+       lda u1
        bpl +
        lda #0                  ; left of the text: column 0
        sta u0
        sta u1
+       lsr u1
        ror u0
        lsr u1
        ror u0
        lsr u1
        ror u0
        ldx gi
        lda u0
        sta g_car,x
        jmp ek_clamp            ; limit the column to the line's length and show it

; send_texts: a TEXT for every edit of window wi: u8 win, u8 gid, u8 n, n x str (trailing
; empty lines left out). Sent straight to the UART (a frame can be 2 KB). Uses everything.
send_texts
        lda #0
        sta st_g                ; st_g = gadget number
-       ldx st_g
        lda g_win,x
        cmp wi                  ; in the window wi?
        bne +
        lda g_kind,x
        cmp #K_EDIT             ; an edit?
        bne +
        stx gi
        jsr send_text
+       inc st_g
        lda st_g
        cmp #GMAX
        bne -
        rts
st_g    !byte 0

; send_text: the TEXT message for edit gi, if online. Uses everything.
send_text
        lda m_state
        cmp #M_ONLINE
        beq +
        rts                     ; not online
+       ldx gi
        ldy g_st,x
        cpy #$ff                ; no store
        bne +
        rts
+       lda st_count,y          ; n = lines, trailing empty ones dropped
        sta st_n
-       lda st_n
        beq +
        dec
        jsr ed_get              ; the last line
        lda LBUF
        bne +                   ; not empty: keep n
        dec st_n                ; empty: drop it
        bra -
+       lda #5                  ; length = type + win + gid + n + the strings + 1 (u16 part)
        sta st_len
        lda #0
        sta st_len+1
        sta st_i
-       lda st_i
        cmp st_n
        beq +
        jsr ed_get
        sec                     ; + 1 + length
        lda st_len
        adc LBUF
        sta st_len
        bcc ++
        inc st_len+1
++      inc st_i
        bra -
+       sec                     ; (counted the length word's place once too many)
        lda st_len
        sbc #1
        sta st_len
        bcs +
        dec st_len+1
+       lda st_len              ; the frame: length word
        jsr uart_send
        lda st_len+1
        jsr uart_send
        lda #$8b                ; message type TEXT
        jsr uart_send
        ldx gi
        lda g_win,x
        tax
        lda w_id,x              ; the window's id
        jsr uart_send
        ldx gi
        lda g_id,x              ; the gadget's id
        jsr uart_send
        lda st_n                ; number of strings
        jsr uart_send
        lda #0
        sta st_i
-       lda st_i
        cmp st_n
        beq +
        jsr ed_get
        lda LBUF                ; the string: length, then the characters
        jsr uart_send
        ldy #0
--      cpy LBUF
        beq ++
        iny
        lda LBUF,y
        jsr uart_send
        bra --
++      inc st_i
        bra -
+       rts
st_n    !byte 0                 ; number of lines to send
st_i    !byte 0                 ; line being sent
st_len  !word 0                 ; frame length

; ---- toast ------------------------------------------------------------------------------------
; TOAST: u8 seconds, u8 slot, str text: a box at the bottom right over everything, no input.
toast_t   !word 0               ; frames left, 0 = none

; m_toast: server message TOAST: read seconds, slot and text; show the toast. A click on it takes it
; down and, if the slot is not $FF, sends NOTIFY_CLICK for it. m_bcast: BROADCAST (u8 seconds,
; str text) is shown the same way, with no slot. Uses everything.
toast_slot !byte $ff            ; the toast's notification slot, $FF none
m_bcast
        jsr rd8
        sta u0                  ; seconds
        lda #$ff                ; no slot
        bra mt_go
m_toast
        jsr rd8
        sta u0                  ; seconds * 50
        jsr rd8                 ; slot
mt_go   sta toast_slot
        jsr rd_ps               ; text to sptr
        lda u0                  ; (taking a toast down draws: keep the seconds and the text pointer)
        pha
        lda sptr
        pha
        lda sptr+1
        pha
        jsr toast_hide          ; a toast showing goes first
        pla
        sta sptr+1
        pla
        sta sptr
        pla
        sta u0
        ldy #0
        lda (sptr),y
        cmp #61
        bcc +
        lda #60                 ; at most 60 characters
+       sta toast_txt
        tay
        beq +
-       lda (sptr),y
        sta toast_txt,y
        dey
        bne -
+       lda u0
        bne +
        lda #5                  ; no time given: 5 seconds
+       ldx #50
        jsr mul8
        lda t0
        sta toast_t
        lda t1
        sta toast_t+1
        jsr clip_push
        jsr clip_full           ; paint over everything
        jsr toast_paint
        jmp clip_pop

; toast_rect: R = the toast's box. Uses A.
toast_rect
        lda toast_txt           ; w = len * 8 + 12
        sta rw
        lda #0
        sta rw+1
        asl rw
        rol rw+1
        asl rw
        rol rw+1
        asl rw
        rol rw+1
        clc
        lda rw
        adc #12
        sta rw
        bcc +
        inc rw+1
+       sec                     ; x = SCR_W - 4 - w (right aligned)
        lda #<(SCR_W - 4)
        sbc rw
        sta rx
        lda #>(SCR_W - 4)
        sbc rw+1
        sta rx+1
        lda #SCR_H - 18         ; y = 18 above the bottom, height 14
        sta ry
        lda #14
        sta rh
        rts

; toast_paint: draw the toast if one is up (inside the current clip).
toast_paint
        lda toast_t
        ora toast_t+1
        bne +
        rts                     ; none up
+       jsr toast_rect
        lda #C_BLACK            ; a black frame
        ldx #C_BLACK
        jsr r_frame
        jsr r_inset
        lda #C_WHITE            ; white inside
        jsr r_fill
        clc                     ; text at x + 5, y + 2
        lda rx
        adc #5
        sta tx
        lda rx+1
        adc #0
        sta tx+1
        lda ry
        clc
        adc #2
        sta ty
        lda #C_BLACK            ; black on white
        sta fgc
        lda #C_WHITE
        sta bgc
        lda #0
        sta tflags
        lda #<toast_txt
        sta sptr
        lda #>toast_txt
        sta sptr+1
        jmp text_ps

; toast_hide: take a toast down (what it covered drawn again).
toast_hide
        lda toast_t
        ora toast_t+1
        bne +
        rts                     ; none up
+       lda #0
        sta toast_t
        sta toast_t+1
        jsr toast_rect
        jmp redraw_r

; toast_tick: from the main loop once a frame: count down, take it down at 0.
toast_tick
        lda frames
        cmp tt_last
        bne +
        rts                     ; no new frame
+       sta tt_last
        lda toast_t
        ora toast_t+1
        bne +
        rts                     ; none up
+       lda toast_t
        bne +
        dec toast_t+1
+       dec toast_t             ; one frame less
        lda toast_t
        ora toast_t+1
        bne +
        lda #1                  ; (toast_hide needs it non-zero)
        sta toast_t
        jmp toast_hide          ; time is up: take it down
+       lda toast_t             ; every 8 frames drawn again (windows drawn since may cover it)
        and #7
        beq +
        rts
+       jsr clip_push
        jsr clip_full
        jsr toast_paint
        jmp clip_pop
tt_last !byte 0                 ; frame counter of the last tick

; toast_click: a press inside the toast takes it down (and sends its slot's NOTIFY_CLICK).
; C = 1 if the press was on the toast. Uses everything.
toast_click
        lda toast_t
        ora toast_t+1
        beq tc_no               ; none up
        jsr toast_rect
        jsr in_r
        bcc tc_no
        lda toast_slot
        pha
        jsr toast_hide          ; what it covered drawn again
        pla
        jsr ntf_send            ; the slot (if any)
        sec
        rts
tc_no   clc
        rts
