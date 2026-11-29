# C65 MegaNet client

A client for the MegaNet BBS (https://github.com/xlar54/meganet) that runs on a Commodore 65, written in 4510
assembly. It draws the BBS's windows in 640x200 bitplane graphics, with a 1351 mouse pointer and the keyboard,
and talks to the server through the C65's serial port and a Hayes-compatible modem that dials TCP hosts.

Work in progress: sign-on, the menu bar, the chat rooms and the other text areas work, including the Internet
area's text web browser; links in chat and on web pages can be clicked. It speaks the protocol of the MegaNet 2.6
client. Pictures, sound, file downloads and games are not supported.

## Build and run

    make            # needs ACME; gives build/meganet.prg
    make run        # starts it with the `c65` tool (any other way to load a PRG works too)

The program runs without the ROM once started. `DESIGN.md` describes how it is built.

## The modem

The C65's UART runs at 19200 baud with RTS/CTS. Any modem that understands `ATZ` and `ATD host:port` and answers
`OK` / `CONNECT` / `NO CARRIER` will do. The server field on the connect window takes `host`, `host:port`,
`1.2.3.4:6400` or `[::1]:6400`.

The connect window lists the modem's phone book (if it keeps one) and, after its entries, a built-in entry
"MegaNet" for the official MegaNet server, 142.93.81.85 port 6400. A click puts it into the Server field, a
double click dials it. It is stored in the modem only if you pick it and click Save.

New User on the connect window dials like Connect and starts the server's sign-up for a new account.

## Tools

- `tools/probe.py`: a protocol probe that signs on to a MegaNet server and prints the frames.
- `tools/emu.py`: a rough desk check of the program's own logic. It needs a 65CE02 reference model
  (`$C65_REF_TOOLS`) and a C65 ROM image (`$C65_ROM`); neither is part of this repository.

## Licence

Copyright (C) 2026 Robert Steffens.
Written with genAI tools.

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
Public License version 3 or (at your option) any later version. It comes with no warranty. See `LICENSE`.
