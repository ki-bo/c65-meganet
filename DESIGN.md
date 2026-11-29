# C65 MegaNet chat client: design

A C65 program that joins the chat of a MegaNet server (xlar54/meganet, Python server, TCP port 6400)
through the C65's UART and a virtual Hayes modem in the C65 Remote app.

    C65 program --4510 UART--> user-port bridge --TCP tunnel 6510--> Mac app (virtual modem) --TCP--> server

## Scope

Only sign-on and chat: the server's sign-on result, menu bar (to reach Areas > Chat Rooms), the Chat Rooms
window (room list, Go), a chat room window (text view of lines, people list, text box, Send, Rooms..., Leave),
alerts, and closing windows. Everything else the server sends is skipped by its frame length (games, file
library, pictures, desk icons, ticker, badges, sounds, skins). No meganet code is used anywhere (the repo has no
licence); everything is written from the protocol description (the MegaNet repository's docs/DESIGN.md and
server-src/meganet/protocol.py, read as documentation).

## The C65 program (this folder)

- ACME, 4510, a PRG started with `c65 run`. ROM-free: it banks the ROM out, has its own IRQ, keyboard scan
  (CIA-A matrix incl. the C65 extra keys) and drivers. It may copy the character set out of the ROM at start
  (it is on the machine, not shipped).
- Screen: VIC-III bitplane mode 640x200, 2 bitplanes (4 colours from the programmable palette; a third plane only
  if needed). Server coordinates are pixels on 640x200, so they map 1:1. 8x8 font.
- Mouse: 1351 in proportional mode as BASIC's MOUSE ON reads it (SID POT registers, port chosen by CIA-A), with a
  hardware sprite pointer; the port is a setting (port 1 on the R3A unit). Keyboard works too: TAB between gadgets,
  RETURN activates, typing into the focused text box.
- UART: 4510 UART at $D600, receive by interrupt into a ring buffer; RTS (CIA-B PB1) dropped when the ring is
  nearly full, CTS (PB6) honoured before sending (all lines high = on). Rate 19200 8N1.
- Connection: the program talks Hayes to the modem: `ATZ`, `ATD127.0.0.1:6400` (host and port configurable on
  the connect screen), waits for `CONNECT`, then speaks the MegaNet protocol (frames: u16 LE length incl. type,
  u8 type, payload; strings u8 length + bytes; the sender cuts every string it sends to 124 characters, so a frame
  (at most 254 bytes) always fits its 256-byte buffer; edit area texts are streamed, not buffered). HELLO with protocol 1, build 8, caps 0, name
  "C65 MegaNet". Build 8 is the build number of the MegaNet client release (2.6) whose protocol this client
  follows: the server decides by it what it sends (status dots, link, bold and button marks, POINTER, SKIN, FONT,
  DESK_CLOCK, text view lines up to 79 characters, text views that stay at their top, buttons that close their
  window at once), so a lower number gets the older forms (no marks, headings in capitals), a higher one must
  not be sent before the client follows that release too. Hang up: `+++` (guard times) and `ATH`, or DTR low.

## Program as built (start-up, drawing, input, dialling, phone book, protocol, chat and the other areas)

- Sources in `src/` (`main.asm` start-up and main loop, `gfx` planes/clip/fill/text, `font`, `irq` keyboard,
  mouse and UART receive, `uart`, `modem`, `gui` windows and gadgets, `app` connect window, phone book, alerts
  and hooks, `store` list, drop-down and edit rows, `net` deframer, sender and server messages, `menu` menu bar,
  `widgets` drop-downs, edit areas, pop-up list and toast, `rows` drawing and scrolling of list boxes, text views
  and edit areas with the cheap redraw, `ring` the text views' packed line rings and the RAM expansion, `init`
  the one-time set-up routines of the start-up overlay).
  `make` builds `build/meganet.prg` (BASIC line `BANK 0 : SYS 8214`), `make run` = `c65 run build/meganet.prg`.
- Start-up overlay: the code that runs once (`entry`, the font build, the palette and sprite images, the
  row table, the UART, the RAM probe, the mouse table build) is the first part of the program, from $2016 to
  `init_end`. Once `ent2` runs it is dead, and its space holds the work buffers (`BUFS` to `BUFS_END` in
  main.asm: the frame being built, ring records, string and line buffers, clip, rectangle and occlusion
  stacks, keyboard matrix, store tables), which `ent2` clears (the stores' owner tables and the expansion
  slot table to $FF). The build refuses a buffer set larger than the overlay. Nothing at start-up may use
  a buffer, and nothing may call the overlay routines later. The reset vector is not set (a hardware reset
  goes to the ROM; the overlay no longer holds the entry code).
- Memory (bank 0): base page and stack, row table $0200, font $0800 (128 glyphs by ASCII code, copied from the
  ROM's lower-case set at $2D800 through a temporary MAP; missing ASCII glyphs and GUI symbols drawn in
  `font.asm`), LBUF $0C00, the rows gadgets' drawn state $0C80-$0DF9 and $0F06-$0FC2 (per gadget: top row high
  byte, drawn top, rows, selection, thumb, changed rows), pointer sprites $0E00 (pointers $0FF8, matrix $0800),
  debug mailbox $0F00-$0F05 (cleared at the start), receive ring $1000-$1FFF, program $2001-$7FFF (it ends at
  $7EDA: 294 bytes free; the start of it is the start-up overlay, below), the mouse step table $0080-$00FF
  (built at the start), menu labels $0400, window tables $C000 (with the windows waiting to be drawn $C060
  and the occlusion pieces $C068; the next list at $0E80), window titles $C100, gadget tables $C300 (63 bytes
  each, every $40), menu tables $C700 (40 bytes each), frame buffer $C800 (2 KB), gadget texts $E000
  (63 x 128), the text marks' buffer MK_C $FF80-$FFCF (`mk_conv`). The build checks that no table runs into the next (main.asm). Bank 1: eleven 4 KB row stores, eight at $10000-$17FFF and
  three at $1C000-$1EFFF (above plane 1, below the colour RAM): a list box 64 rows of 63 characters (128 with a second store: rows 64-127 lie in the store below its own, found by
  `st_row_ptr` / `st_mapx`; a LIST_ROWS with a total above 64 takes that store if it is free, `st_second`; freeing the
  list frees both), a drop-down
  128 rows of 31, an edit area 32 lines of 63 (mapped at $8000 while used), a text view its packed line ring.
- Text view lines: a packed ring per view, reached by DMA only (`ring.asm`): a table of N line offsets (3 bytes
  each) and a text area holding the lines one after the other as a length byte plus the text, wrapping at its
  end. Line numbers count up from the oldest kept; line L's offset is entry L mod N, so stepping back or jumping
  to any line is one 3-byte read. When the text or the table is full, the oldest lines go. In the view's 4 KB
  store: N = 256 and 3328 bytes of text, about 158 lines of typical chat (a spacer line and a line of about 40
  characters a message, about 21 bytes a line), at most 255. With the RAM expansion: one of four 256 KB slots at
  $400000 + k * $40000, N = 8192 (a 24 KB table) and 237568 bytes of text, at most 8191 lines (about 4000
  messages); a fifth text view at once uses its store. The view's top row is 16 bits (g_scr, g_scrh).
- RAM expansion: probed at the start. $D0A0 written 0 must read back with bit 7 clear (without the controller it
  reads $FF); then a pattern written by DMA to $400C00 must read back from there and must not show up at $0C00
  (without the RAM, $40xxxx mirrors internal RAM by A16); nothing else is written there before. The connect window
  shows "RAM expansion: 1 MB" or "none".
- Planes: plane 0 at $08000, plane 1 at $18000 ($D033/$D034 = $88), both seen by the CPU at $8000-$BFFF: plane 0
  unmapped, plane 1 with blocks 4-5 mapped (offset $10000); the drawing code switches per plane. B = 0 and Z = 0
  in the main program. Palette 0-3 in RAM ($D030 PAL): black, white, grey, navy. Desktop black with the
  "C65 MegaNet" logo until sign-on.
- Fills: a rectangle's full bytes go to the DMAgic, one FILL job per plane in XY mode (CMD_HI $0C, location 4,
  H640; at most 256 bytes a job so a UART byte is never kept waiting); the partial edge bytes are read, masked and
  written through the VIC-III DAT ports ($D03C/$D03D, $D040/$D041), so the planes need no MAP switch. A plane mask
  (`fplanes`) leaves plane 1 out where it is known to be 0 (fills and glyphs black or white on white). Frames,
  separators, scroll bars and window backgrounds all go through this fill. Text goes through a line buffer
  (below). Expected gain for a window background (400 x 150 pixels, about 15 KB over both planes): about 120 000 CPU cycles before, about
  15 000 DMA cycles plus 60 list fetches now, so several times faster even with the bitplane fetches taking bus
  cycles.
- Text (`draw_text`, `gfx.asm`): a piece of up to 47 characters is first built unshifted in a line buffer in the
  bitplane layout (a character's 8 rows are 8 consecutive bytes, so a glyph is 8 plain byte stores from the font),
  already mixed to the plane's value: bg ^ (glyph & (fg ^ bg)), bold = the row ORed with itself one pixel on. The
  buffer is the 384 bytes at $BE80, right above plane 0's picture (the VIC never shows them; DMA reads them as XY
  line 200, column 0). The byte columns the text covers completely go to the plane by DMAgic COPY in XY mode,
  both sides XY (H640, location 4), the barrel shifter set to tx & 7, in jobs of at most 128 bytes (rows a job =
  128 / columns, so a UART byte is never kept waiting). The shifter puts zeros into the first byte of a row, so
  the first full byte is rewritten by the CPU from the two buffer cells it is made of, and the partial bytes at
  the text's start and end and at the clip's edges (only these) are merged by the CPU under their masks through
  the DAT port. Colour: the buffer is built and copied once per plane (once with `fplanes` = 1: black on white,
  list rows, text views); a constant plane is simply a buffer of $00 or $FF. Text longer than 47 characters is
  done in pieces (the seam byte is merged from both sides); cells left of the clip are skipped, a clip cutting
  a cell is exact. The text's background is part of the line, so a caller does not clear the row first: a row
  of a list box, text view or edit area (`row_draw`) fills only the 2 pixels left of its text and the rest of the
  band right of it, and the text replaces the old row in one go (no empty row is ever on the screen; the
  cheap redraw's `rf_row` fills a band only for a row without text). Password boxes pass tflags bit 1 (stars,
  no string). Cost of a 26-character list row: about 29 000 cycles (78 000 before); a 36-character label
  line about 12 000 (35 000 before), all pixels equal to the old drawing except where a clip cut through a
  character cell (the old code was wrong there).
- Text marks (`mk_conv`, `gfx.asm`): server text (labels, list rows, text view lines) may carry marks that
  take no room: 3 / 4 a link on / off, 5 / 6 bold on / off, 7 or 16 / 8 a button on / off (the browser's form
  and picture buttons). `draw_text` first copies a text that holds any of them into MK_C (80 cells at most) without
  the marks and with each cell's style in `mk_a` (bit 0 bold, bit 1 link, bit 2 button; tflags bit 2 says so);
  `dt_build` draws a bold cell thickened, a link's cell with its bottom row set (underlined: the text areas are
  black on white in plane 0 only, so no blue) and a button's cell inverted. Callers that measure a text first
  (`row_draw`'s strip right of the text, `gd_text`'s centring) call `mk_conv` themselves; a second call on MK_C
  keeps it. Codes 1 and 2 are the status dots, ordinary glyphs (a filled dot Available, a ring Away); the GUI's
  own symbols therefore use codes 24-30 (check, close, arrows, radio dot). Wrapping counts the marks as
  characters, as the server expects (it wraps its marked lines three characters short, so a client never wraps
  them again).
- Windows: frame and title bar as the protocol counts them (client area at x+4, y+14); z-order list, redraw of a
  rectangle = desktop and every window back to front clipped to it, each only where nothing drawn after it
  covers it (occlusion: its rectangle minus the windows above, the toast and the bar, at most 4 pieces per
  rectangle taken away, 16 pieces at most, else the whole rectangle), so no pixel is drawn twice; a gadget of
  the top window is drawn alone. A server window is shown at WIN_DONE (on top, taking input at once) but drawn
  at the next quiet moment, once the server has been silent for 2 frames (at most 16 frames after the first
  such window): a burst of windows is drawn once, in its final order, each with occlusion.
  Gadget texts are clipped to the gadget's rectangle. A window the server reopens in place (same id) while it is
  shown keeps its picture on the screen: its rectangle goes to a small ghost list (4 entries; full: erased at
  once) and at the quiet moment, after the new windows are drawn, only what no new window covers is redrawn
  (the ghost erase leaves out the waiting windows, so nothing is painted twice). Kinds: label, button, text box, password, check box, radio,
  group line, list box, text view, progress,
  drop-down, edit area; images are grey placeholders.
- Drop-down: the selected row and an arrow box; a click or SPACE opens a pop-up list (client window $F2 under it,
  or as high as the bar; a bare window: a 2-pixel frame, no title bar, the rows right under the frame; up to 10 rows and a scroll bar) sharing the drop-down's store; a click on a row or
  RETURN picks it (SELECT at once), ESC or a press beside it closes it. UP / DOWN on the focused drop-down pick
  the row above / below directly.
- Edit area: up to 32 lines of (w - 17) / 8 columns (at most 63); typing wraps at the last space (the word goes
  onto a new line below), RETURN splits a line, DEL at a line's start joins it to the line above if it fits,
  arrows and HOME move the caret, a click places it. Before a CLICK the client sends a TEXT for every edit area of
  the window (after the VALUEs), trailing empty lines left out.
- Links in text views: a press on a text view's text (`view_click`, `rows.asm`) finds the cell under the pointer
  (marks take no room) and, if it lies inside a link, sends SELECT for the view with line * 128 + cell. The line
  is counted as the server counts it: from the first of the last 128 lines since the view was emptied (line
  numbers in the ring start at 0 at SET_TEXT, so line L of n is L - max(0, n - 128); a line older than that sends
  nothing). This needs the client's lines to be the server's, which holds where links occur: the server wraps
  those lines itself (chat, instant messages, posts, news, the browser's pages). The server opens the Web
  Browser at the link (chat, messages) or follows it (the browser's own page; a picture button gives an alert
  that this client cannot show pictures).
- Gadget flag bits by kind: on a text view bit 4 is TOP (`GF_TOP`: appended lines never scroll it, a page read
  from its top), on a label the same bit centres; on a button bit 6 is CLOSES (`GF_CLOSES`: after its CLICK the
  window closes on the client at once, the server's later WIN_CLOSE finds nothing), on a label the same bit is
  bold (only labels are drawn bold). SET_VALUE on a text view with a line past its end (a chat room opens with
  65535) shows the last page and follows from there.
- POINTER (u8 busy): the pointer's fill turns grey while the server works (a web page loading) and white again
  after; clicks and keys still work. A lost line turns it white too.
- TOAST: a box at the bottom right for the given seconds, over everything (text cut to 60 characters). A press on
  it takes it down and, if its slot is not $FF, sends NOTIFY_CLICK for the slot (an instant message's toast opens
  the conversation). BROADCAST (seconds, text) is shown the same way, with no slot. NOTIFY puts an icon of the
  menu bar's right part (x = 456, 12 pixels a slot, slots 0-7, left of the debug position text): page "!", mail
  "M", person "U", messages "I", news "N", status a dot (navy available, grey away, black offline), any other
  "?"; a press on it sends NOTIFY_CLICK for its slot; the icons are cleared at sign-on. The hint text is not
  shown. DESK_ICON / DESK_LINE / DESK_BADGE, TICKER, DESK_CLOCK, SKIN, FONT and the picture, sound and file
  messages are skipped. FONT is left out on purpose: the server sends the user's font at every sign-on, the
  default being the MEGA65 client's CGA font, so taking it would replace the C65's own ROM font on every
  connection (My Account still offers the Font drop-down; it has no effect here).
- List boxes, text views, edit areas (`rows.asm`): rows of 8 pixels from 3 pixels in, a scroll bar 11 wide: an
  arrow box at each end (held down: repeats after 25 frames every 3), the track (a press above or below the thumb:
  a page), the thumb (dragged: the top row follows the pointer). The text view word-wraps at (w - 17) / 8 columns
  and follows its last line unless scrolled up (then its lines stay in place while old ones go). Changes from the
  server mark gadgets dirty, 1 = whole, 2 = the cheap redraw may do; the main loop draws them when the receive
  ring is empty (or every 16 frames). NEEDTEXT buttons follow their text box.
- Cheap redraw (lists and text views): each keeps its drawn state (top row, rows with text, selection, thumb,
  changed list rows). A move by d rows (appends to a view that follows, arrows, held arrows, thumb drags, keys,
  SET_VALUE), with d below the visible rows, copies the text area's plane 0 up or down by d * 8 lines with DMAgic
  COPY in XY mode (only the rows that stay), then draws only the rows that became free and the thumb (its old
  place grey, the new box). Plane 0 only: inside the white text area black is 0 and white is 1, plane 1 is 0;
  glyphs on white go to plane 0 alone. A copy upwards runs top down; downwards it runs in pieces of at most the
  distance moved, from the bottom piece up, each top down, so no piece reads a line already written (no job
  counts down: a counting-down side in XY mode is not relied on). At most 128 bytes a COPY job
  (two bus cycles a byte, so a job takes about as long as a 256-byte FILL). The full byte columns go by DMA; the
  partial edge bytes at both ends go through the DAT port under their masks, so the frame, the scroll bar's arrows
  and thumb and anything beside the gadget stay. A list's navy selection bar (colour 3) is the only plane-1
  content there: it is never copied; its old and new rows are filled white or navy again and drawn. LIST_ROWS
  redraws only the rows it changed, a selection change only the old and the new row. A whole repaint comes for a
  jump of a page or more (or of 16 rows or more: the copy's line offset is a signed byte), a window that is not on top (another covers or clips it), an open menu, a toast over
  the gadget, or a change that is not a move (SET_TEXT, flags). A draw that was cut off keeps the drawn state only
  while it still matches the screen. Edit areas and drop-downs always repaint whole.
- Input: raster interrupt at line 252 scans the keyboard (C65 column 8 through port E, CAPS LOCK, repeat after
  25 frames every 3; a new key counts only when two scans in a row see it, and a scan in which the port-1 lines
  changed is not used), reads the 1351 (POTs in SLOW, port 1 by default, port 2 by the connect window's check box)
  and moves two sprites (white fill over black outline). The frame part re-enables interrupts so UART bytes are
  taken during it.
- 1351 reading (behaves like BASIC's MOUSE ON, own code): the port stays selected from the end of one frame's work to the
  next frame's POT read (the keyboard scan in between re-selects it at its end); one reading a frame in SLOW;
  movement from (new - old) mod 128 by a 128-byte table with MOUSE ON's steps (0..63 halved, -64..-3 to the half of the odd value beside it, -2..1 none), applied in full, no acceleration; one step
  = one sprite pixel (2 screen pixels) across, one line down. Pointer: sprites 0/1, X = 24 + x / 2 (320 grid),
  Y = 50 + y, the arrow's tip at sprite pixel 0,0.
- Debug mouse mailbox at $0F00 (bank 0), for `c65 poke`: +0/+1 x (0-639, little-endian), +2 y (0-199), +3 buttons
  (bit 0 left, bit 1 right), +4 go (1 = pointer to x/y, buttons as given until the next go; 2 = pointer to x/y and
  a left click of 6 frames, 3 = a double click: two such clicks 8 frames apart); the raster IRQ takes it and clears go. +5 non-zero (or F3) shows the pointer's x,y
  (and "*" while the left button is down) at the right end of the menu bar. The 1351 keeps working beside it.
- UART 19200 (count 22; the C65 UART sends 8N2). Handshake lines on CIA-B port B, high = on: RTS (PB1) dropped at 3.5 KB in the ring
  and raised below 2 KB, DTR (PB2) on, CTS (PB6) waited for before each byte; DCD is not relied on (CONNECT /
  NO CARRIER come from the result codes). CIA-B PA2 is kept high so TXD reaches the user port.
- Dialling: ring flushed, `ATZ` (again every 3 s until OK), `ATD` + the server field (or `ATDSn` when the field
  still holds the selected phone book entry's host), CONNECT within 60 s (the LF after its CR is dropped).
- Phone book (kept by the modem): at the start `ATZ`, after its OK `AT&Z?`; each answer line `n,NAME,HOST:PORT`
  becomes a row of the connect window's list ("NAME  HOST:PORT"; slot and host kept in hidden rows of the list's
  store), OK ends it; ERROR (a modem without a book) or no answer within 3 s leaves only the built-in entry, with
  a note. The built-in entry "MegaNet  142.93.81.85:6400" (the official server; its address from the official
  client disk, port 6400 as fixed in that client) is always the list's last row, after the modem's entries, also
  with a modem that has no book; it is not in the modem (its hidden slot is "-"). A click on a row puts its host
  into the Server field and its name into "Entry name", a double click connects (a modem entry by `ATDSn`, the
  built-in one by `ATD142.93.81.85:6400`). Save sends `AT&Zn=NAME,HOST` (the selected slot, else the first free
  one, also when the built-in entry is selected: that is how it gets into the modem; NAME 1-20 characters, no
  comma), Delete `AT&Zn=` for the selected slot (not for the built-in entry: a note); then `AT&Z?` again. Both
  only while the modem is idle (not online).
- Connect window (600 x 144 at 16,36): Server, Screen name, Password, the port-2 check box, New User / Connect /
  Hang up,
  status and RAM expansion lines on the left; the phone book list, Entry name, Save / Delete and the book's note on
  the right. Two help lines under Server say what the modem dials (host, host:port, [IPv6]:port, port 23 if none,
  a single digit 0-9 a book slot; it also skips spaces and a leading T or P), two under Save how saving works. Result lines skip non-ASCII bytes (the modem's RFC 2217 probe). Hang up / ESC:
  1.4 s silence, `+++`, 1.4 s, `ATH`, OK. While dialling, ESC sends CR (stops the modem) and returns to idle.
- Protocol: the deframer runs in the main loop on bytes from the ring; frames of the handled types (HELLO,
  LOGIN_RESULT, WIN_OPEN/GADGET/WIN_DONE/WIN_CLOSE, SET_TEXT, SET_VALUE, LIST_ROWS, APPEND, FOCUS, SET_FLAGS,
  ALERT, MENU, PONG, TOAST, NOTIFY, BROADCAST, POINTER) are collected (2 KB at most) and dispatched, all others skipped by length. After CONNECT the
  client sends HELLO, then LOGIN with the connect window's name and password; on success the connect window is
  hidden and the menu bar appears; a refusal stays on the status line with the line still open (Connect signs on
  again). New User dials the same way, then sends LOGIN with flags bit 0 and an empty name and password: the
  server runs its sign-up wizard as an ordinary modal window (window 20, six steps: text and password boxes,
  drop-downs, an edit area, a text view, a check box, Back / Next / Cancel / OK). Cancel or its close box (ESC)
  gives LOGIN_RESULT 0 "Sign-up cancelled." with the connection kept; OK gives LOGIN_RESULT 1 and the usual
  sign-on. A window is shown at WIN_DONE (drawn at the next quiet moment, see Windows). Clicks send the window's text boxes as VALUE,
  then CLICK; list rows SELECT (bit 15 for a double click within half a second); a link in a text view SELECT
  (line * 128 + cell, see Links); a close box WIN_CLOSED (the
  window closes at once); menu items MENU_PICK; PING after 30 s without data. NO CARRIER in the data or a hang-up
  ends the session: the server's windows go (also before sign-on, the wizard's), the connect window returns
  with the reason.
- Menu bar: the client's "MegaNet" title with "My Account..." (MENU_PICK $22) and "Hang up", then the server's
  MENU entries. File Library, Games, Art Gallery and SID Music ($13-$16) are not sent: an alert says this client
  cannot show them. Internet ($19) is sent: its Web Browser and News Feeds are text views, lists and forms (the
  browser's pictures are refused by the server with an alert). Without the RAM expansion a text view keeps about
  3.3 KB of text, less than a long page (the browser sends up to 120 lines a page): the page's first lines go
  while the rest arrives, so its top cannot be scrolled back to; with the expansion the whole page stays. Keys: F1 opens (or
  closes) the bar, LEFT / RIGHT change title, UP / DOWN item, RETURN picks, ESC closes.
  Mouse: a press on a title opens it; while a menu is open the item under the pointer is highlighted (only the
  old and new rows are redrawn), moving onto another title switches to it, and off the menu the highlight goes.
  The highlight follows the pointer only when it moves, so a still pointer leaves the keyboard's row alone. A press
  on an item picks it; press on a title, drag and release on an item picks it too.
- Keys outside the menu: TAB / SHIFT-TAB focus (list boxes and text views included), RETURN presses the default
  button, SPACE a focused button or check box, UP / DOWN / HOME move a focused list's selection. A focused text
  view: CRSR UP / DOWN a line, CTRL + CRSR UP / DOWN a page (the C65 has no page keys, and its CRSR UP is CRSR
  DOWN with RIGHT SHIFT, so SHIFT cannot make a page), HOME the first line, CLR (SHIFT HOME) the last. While a text
  box or button has the focus, line and page keys go to the window's first text view (the chat view), else UP /
  DOWN to its first list box, ESC closes the top window (alert, a server window
  with a close box; on the connect window while it is shown and not signed on: hang up; signed on with no server
  window: nothing), F5 brings the bottom window to the top, F7 hangs up.
  A gadget of a window that is not shown (the hidden connect window, a server window before WIN_DONE) takes no
  keys. When a server window is shown, typed-ahead keys are dropped and the keyboard is ignored until every key is up.
  Alerts are modal boxes with up to four wrapped lines and OK.
- `tools/emu.py`: a rough desk check of the program's own logic (CPU from a 65CE02 reference model, $C65_REF_TOOLS, MAP,
  planes, DAT, DMAgic FILL/COPY (bus cycles counted as on the F018B), raster IRQ, keyboard, 1351, UART with a fake
  modem that dials 127.0.0.1 and keeps a phone book, the RAM expansion at $D0A0 / $400000 (EMU_REC=0: none))
  writing screenshots, colour counts, frame and cycle counts and the cycles inside one routine (EMU_PROF); not
  evidence about the machine. Guards (EMU_GUARD): a write to the menu tables from outside menu.asm, any DMA or
  DAT write below the picture's last line, and a main-loop pass with the clip or rectangle stack not empty are
  reported with the PC. rxhold:1 / rxhold:0 holds the server's bytes back and lets them come as one burst.

## Areas surveyed (local server, bob and sysop)

Every window of these areas uses only labels, buttons, text boxes, list boxes, text views, check boxes, groups,
drop-downs (12) and edit areas (13), with WIN_OPEN/GADGET/WIN_DONE, SET_TEXT, SET_VALUE, LIST_ROWS, APPEND,
FOCUS, SET_FLAGS, ALERT, MENU and TOAST: News, Message Boards (forums, topics, New Topic with an edit area),
Private Messages (list, text view, New... with an edit area), Voting (two lists, a text view; results as
progress bars), Bank (ledger list, Gift / Loan dialogs, How to Earn text view), Who's Online, User Search, Help
(About is an ALERT, Getting Around a text view, Page Admin a Yes / No box), Status (a new MENU each time),
MegaNet > System Stats (text view) and My Account (text boxes, check boxes, three drop-downs, an edit area).
Instant messages arrive as TOAST. Limits: a list keeps 64 rows, or 128 when the store below its own is free (see Memory; User Search can send 100), a drop-down 128, a
text view about 158 wrapped lines (thousands with the RAM expansion), an edit area 32 lines; 63 gadgets and 8
windows at once.

The 2.6 server (build 8) adds, in the same gadgets: a chat room with its last 20 messages on entry (followed by
SET_VALUE 65535), names in bold, web addresses as links, "+mod *mute" and a status dot per name in the Here list,
Blank lines and Times (UTC) check boxes, Rooms... under the list; Status > Away Message... (a text box); the
Internet window (Web Browser: address box, Go, Back, a page text view with TOP, a Links list, Prev / Next Page,
Hide Links for a full-width view of 74 columns; News Feeds); descriptions under area lists with TOP. My Account
gains Look and Font drop-downs, which do nothing here.

## The virtual modem

Generic, not MegaNet-specific: Hayes AT command set; dials
`host[:port]` over TCP and forwards bytes. The user attaches it to the UART in the app (UI) and later from the
`c65` tool. It uses the app's existing UART connection (sealed when Link Encryption is on).

## Serial lines over the tunnel (core change, R6 build for the R5 board)

RFC 2217 (Telnet COM Port Control) inside the tunnel stream, switched on per connection:
- The app sends `IAC DO COM-PORT-OPTION` (FF FD 2C) at the start; the unit answers `IAC WILL COM-PORT-OPTION`
  (FF FB 2C) and from then on the stream is RFC 2217 both ways (FF doubled in data). A client that never sends
  it (nc, the console) gets the raw stream as today.
- Roles: the unit is the RFC 2217 *client* (it has the application side: DTR, RTS, rate), the app is the *access
  server* (it has the modem: DCD, RI, DSR, CTS). The unit sends SET-BAUDRATE / SET-DATASIZE / SET-PARITY /
  SET-STOPSIZE when the C65 programs the UART, SET-CONTROL for DTR and RTS changes; the app sends
  NOTIFY-MODEMSTATE for CD, RI, DSR, CTS.
- Flow: RTS from the C65 stops the bridge before the next start bit; the receive FIFO fills and the TCP window
  closes, so the modem side stalls without loss. CTS to the C65 = the app's CTS and room in the send FIFO.
- Without the mode (or with the old core) the lines stay as today: no CD, no flow control.
