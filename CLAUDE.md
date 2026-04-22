# ALIAZ1 — reverse-engineering notes

A disassembly-to-source project for `АЛМАЗ1`, a 1989 Soviet arcade-puzzle
game by А. Бытко (Riga). The goal is a compilable, human-readable
`aliaz1.asm` that assembles byte-exact back to `tape/ALIAZ1.RK`.

## Target machine: Mikrosha, not RK-86

The binary is a **Mikrosha (Микроша)** program, not a native RK-86 one.
Mikrosha and RK-86 share the F800h monitor jump-table (the `getc`/`putc`/
`puts`/… BIOS ABI is identical) so the binary boots on stock RK-86, but the
hardware-specific pieces all poke Mikrosha peripherals:

| Addr       | Mikrosha role                                              |
|------------|------------------------------------------------------------|
| `C000-C7FF`| Keyboard interface (used via `mik_kbd = C7FF`)             |
| `CFFFh`    | "Интерфейс-1" external-device status (bit-5 polled at init) |
| `D800h`    | КР580ВИ53 timer — counter 0 (`mik_timer0`)                  |
| `D801h`    | counter 1 (`mik_timer1`)                                   |
| `D802h`    | counter 2 (`mik_timer2`)                                   |
| `D902h`    | timer mirror used for square-wave beep (`mik_beep`)         |
| `DB08h`    | another mirrored timer register (`mik_timer_ctl`)           |

On stock RK-86 these hit unmapped bus: the writes silently no-op, so the
game plays **mute**, and the top-left "putc-hook" status marker never
refreshes. The "V-32 Кбайт" splash banner is the Mikrosha 32K RAM config
tag, not a version string.

Reference:
<https://webhamster.ru/mytetrashare/index/mtb0/16008697332ybhnbc5gj>

## Tape-file format quirk

`tape/ALIAZ1.RK` is 17552 bytes: `4-byte header + 17544-byte payload +
1 padding byte + 3-byte trailer`. The single pad byte before the
`E6 cs_hi cs_lo` trailer is NOT standard and requires
`--trailer-padding 1` when reassembling.

Payload: `start = 0000h`, `end = 4487h` (inclusive).

## Build

`just ci` must stay byte-exact:

```
bunx asm8080 --split -l --format rk --trailer-padding 1 aliaz1.asm
xxd -g 1 tape/ALIAZ1.RK >ALIAZ1-tape.hex
xxd -g 1 aliaz1.rk       >aliaz1.hex
diff ALIAZ1-tape.hex aliaz1.hex        # must produce zero output
```

## Code/data region map

(Payload loaded at `0000h`, last byte at `4487h`.)

| Range       | Kind | Contents |
|-------------|------|----------|
| `0000-001F` | CODE | `entry`: init, splash copy, getc, tune, jmp main |
| `0020-00A8` | DATA | Startup strings + packed RAM vars (see "RAM vars") |
| `00A9-023E` | CODE | Main game loop + input/movement dispatch |
| `023F-0249` | DATA | Direction-vector micro-table |
| `024A-030E` | CODE | Cursor-key handlers, tile-effect dispatcher |
| `030F-033B` | DATA | Four tune tables (`tune_a`/`tune_b`/`tune_intro`/`tune_d`) |
| `033C-055A` | CODE | `delay_bc`, screen helpers, `play_tune`, `reset_game`, `handle_esc`, `wipe_block`, `L04E2` init, `copy_splash`, `draw_level`, misc |
| `055B-091C` | DATA | `splash_data` — 1954 B of block-graphic chars |
| `091D-0CFC` | DATA | Zero pad / unused |
| `0CFD-43B0` | DATA | Seven levels (1954 B each): `level_1..level_7` |
| `43B1-43FE` | CODE | `init_mikrosha`: program КР580ВИ53, install putc hook at 763A |
| `43FF-4456` | CODE | `kbd_hook` (reached via `JMP 763Ah` the init wrote) |
| `4457-445C` | DATA | 6 B of RAM slots used by the hook |
| `445D-446B` | CODE | `cursor_advance5` |
| `4470-4487` | CODE | `mikrosha_beep` |

## Entry points for recursive descent

- `0x0000` — primary `entry`
- `0x43FF` — `kbd_hook`, reached only via the `JMP 763Ah` the init writes
- `0x444C` — `helper_hook_cont`, reached via `lxi d, 444Ch; push d; … ret` trampoline inside the hook

## Named routines

| Addr   | Name             | Notes |
|--------|------------------|-------|
| `0000` | `entry`          | `nop nop call init_mikrosha … jmp L00A9` |
| `0446` | `reset_game`     | Clears inventory, sets `level_ptr = level_1`, `player_pos = (6,10)` |
| `0483` | `draw_level`      | Streams from `level_ptr` → `video_memory+(5,8)` via `copy_splash`, advances `level_ptr` |
| `048A` | `copy_splash`    | `ldax d; mov m, a; inx d; inx h; mov a, h; cpi 80h; jnz ^` — stops when dest crosses `8000h`. Saves post-copy DE into `level_ptr`. |
| `049C` | `handle_esc`     | ESC handler: every 7 calls resets `level_ptr` back to `level_1` |
| `04D7` | `wipe_block`     | Calls `mikrosha_beep` in a B=15h, C=caller-C loop |
| `04E2` | (unlabeled init) | Restores SP from `saved_sp`, scans video for `'0'` cells |
| `02FE` | `play_tune`      | Iterates (B=period, C=duration) byte-pairs, FFh-terminated. Each pair → `mikrosha_beep`, then `delay_bc`. |
| `033C` | `delay_bc`       | Nested-loop delay. Outer ← `delay_outer` (`009Eh`), inner ← caller's C |
| `02CF` | (score helper)   | `inr/daa` on `diamonds_lo`, carries into `diamonds_hi` |
| `43B1` | `init_mikrosha`  | Programs Mikrosha timer, polls `mik_intf1` bit 5, installs JMP hook at `763Ah` |
| `43FF` | `kbd_hook`       | Intercepts every putc. Handles `<esc>/<cls>/<home>` and end-of-`ESC Y` |
| `444C` | `helper_hook_cont` | Trampoline continuation: `cursor += 5`, paint `8Ch` at `76D5h` |
| `445D` | `cursor_advance5`| `cursor_addr += 5` |
| `4470` | `mikrosha_beep`  | Toggles `mik_beep = D902h` between 00/FF to produce square-wave |

## Named data tables

| Addr   | Name            | Notes |
|--------|-----------------|-------|
| `055B` | `splash_data`   | 1954 B intro screen (see `splash.txt`) |
| `0CFD` | `level_1`       | First playable level |
| `149F` | `level_2`       | "2-АЯ КОМНАТА…ДОВОЛЬНО-ТАКИ ТРУДНАЯ" |
| `1C41` | `level_3`       | "3-Я КОМНАТА…СЛОЖНАЯ" |
| `23E3` | `level_4`       | "ВЫХОД ИЗ ДОМА…С ЭЛЕМЕНТАМИ ФАНТАСТИКИ" |
| `2B85` | `level_5`       | "ЗДЕСЬ ВСЕ - ОБМАН" |
| `3327` | `level_6`       | "КОПИ ЦАРЯ СОЛОМОНА" |
| `3AC9` | `level_7`       | "ЭТО ПОСЛЕДНЯЯ КОМНАТА, ЗА НЕЙ ИДЕТ ПЕРВАЯ…" |
| `030F` | `tune_a`        | Played on `'L'`/`'*'` pickup |
| `031A` | `tune_b`        | |
| `0323` | `tune_intro`    | Played at startup after splash |
| `0331` | `tune_d`        | Played on `'J'` pickup |

Rendered text dumps of all screens are in `splash.txt` and `rooms/level_*.txt`.

## Named RAM variables (packed in image)

**Rule of the codebase:** RAM state is embedded inside the ROM image so it
gets zero/initial-valued at tape-load time. Several vars sit immediately
before a string so `lxi h, var+1; puts` prints the message past the var
byte. `3Bh`+`3Ch` and `4Bh`+`4Ch` are the canonical examples.

### Game state (0020–00A8)

| Addr   | Name             | Size | Init | Role |
|--------|------------------|------|------|------|
| `003B` | `time_byte`      | 1    | 09h  | BCD time counter, displayed by `hexb` after `msg_vremya` |
| `004B` | `attempts_left`  | 1    | 05h  | ПОПЫТКИ counter (0..9). Reaching 0 → `msg_game_over` |
| `0060` | `keys_l`         | 1    | 00h  | Held 'L' keys (0..3). Opens `◀` doors |
| `0061` | `keys_j`         | 1    | 00h  | Held 'J' keys (0..3). Opens `#` doors |
| `006F` | `diamonds_hi`    | 1    | 00h  | BCD hi byte of diamonds score |
| `0070` | `diamonds_lo`    | 1    | 00h  | BCD lo byte of diamonds score |
| `0097` | `player_pos`     | 2    | 78AFh| Player video-RAM address. `reset_game` sets `=video_memory+6*78+10 (78AE)` |
| `0099` | `last_key`       | 1    | 08h  | Last cursor-key code (08/18/19/1A) |
| `009A` | `saved_addr`     | 2    | 7D62h| Saved video address for the "bird" / temporary sprite |
| `009C` | `saved_state`    | 1    | 00h  | Companion flag to `saved_addr` |
| `009D` | `tick_sub`       | 1    | 03h  | Sub-tick counter; rolls over to advance `time_byte` |
| `009E` | `delay_outer`    | 1    | 10h  | Outer count of `delay_bc` |
| `009F` | `level_ptr`       | 2    | 149Fh| Points to the source bytes of the next level to draw. `reset_game` → `level_1` (0CFD) |
| `00A1` | `step_mod7`      | 1    | 00h  | `handle_esc` turn counter mod 7; wraps → `level_ptr = level_1` |
| `00A2` | `bonus_used`     | 1    | 00h  | FFh once the '?' bonus has been used |
| `00A3` | `flag_a3`        | 1    | 00h  | Cleared alongside `bonus_used` by L0237 |
| `00A4` | `saved_sp`       | 2    | 75F7h| Restored into SP via `lhld; sphl` at L04E2 |
| `00A6` | `tick_slow`      | 1    | 07h  | Second tick counter, tested against 0Fh in the main loop |
| `00A7` | `tile_under`     | 1    | 00h  | Character under the player; checked against 'H', 'L', etc. |
| `00A8` | `saved_bc_count` | 1    | 02h  | Byte-count snapshot used at L04E2 |

### Hook state (4457–445C)

| Addr   | Name              | Size | Role |
|--------|-------------------|------|------|
| `4457` | `hook_countdown`  | 1    | On `<esc>` set to 3 → next 3 bytes of `ESC Y y x` slide past untouched; the 1→0 transition triggers the trampoline |
| `4458` | `hook_saved_a`    | 1    | Caller's A across the hook |
| `4459` | `hook_saved_de`   | 2    | DE across the trampoline |
| `445B` | `hook_saved_hl`   | 2    | HL across the trampoline |

## putc hook behaviour

`init_mikrosha` writes `JMP kbd_hook` at `763Ah` (named `mik_putc_hook`).
The Mikrosha monitor's `putc` implementation does `CALL 763Ah` for every
character, so the hook runs on every output byte. (Not from independent
documentation — proven by the init routine's `call putc` immediately
after installation, which visibly drives the hook.) On stock RK-86 the
same address falls inside the documented `kbd_buf`, nothing calls it,
and the hook silently does nothing. What it does:

1. On `<esc>` (1Bh): arm `hook_countdown = 3` so the next three bytes
   (the `Y`, `y`, `x` of `ESC Y y x`) pass through unchanged. When the
   countdown steps from 1 to 0 (the 4th byte of the sequence), run the
   trampoline.
2. On `<cls>` (1Fh) or `<home>` (0Ch): run the trampoline directly.
3. Trampoline (`L4428 → helper_hook_cont`): advance `cursor_addr` by 5,
   paint inverse-video block `8Ch` at fixed `video_memory+5` (row 0,
   col 5). This is the "top-left UI marker" that survives clear/home.

The trampoline reroutes the stack (`push helper_hook_cont; push
original_return; ret`) so the original caller's own `ret` later lands
in `helper_hook_cont` — a neat trick that avoids the hook needing to know
who called it.

## String encoding — KOI-7 N2 Russian via Latin keycaps

Cyrillic uppercase lives at 60h-7Fh on both RK-86 and Mikrosha. Old
sources type Russian by striking Latin keys; the bytes decode via the
mapping below (see `RK86.md` for the full table):

```
` a b c d e f g h i j k l m n o p q r s t u v w x y z { | } ~
Ю А Б Ц Д Е Ф Г Х И Й К Л М Н О П Я Р С Т У Ж В Ь Ы З Ш Э Щ Ч
```

So `wremq` → `ВРЕМЯ`, `navmite l`bu` klawi{u` → `НАЖМИТЕ ЛЮБУЮ КЛАВИШУ`.
Uppercase Latin (0x40-0x5F) stays as-is on screen: `AlmAzy` renders
with Latin `A`s that look identical to Cyrillic `А`, so the word reads
as `АЛМАЗЫ`. The emitter prints a `; "…"` comment with the Cyrillic
decoding for every string.

## Common idioms

- Pad/skip-byte before string: `db 09h, wa{i popytki:\0` — the code
  reads `lda attempts_left` (byte 4Bh = 05h init) then `lxi h, 4Ch; puts`
  to show the rest of the line.
- `copy_splash`'s loop is reused by `draw_level` (L0483 jumps into L048A):
  same copy primitive reads different sources.
- Score as BCD pair: `inr a; daa; sta X`, carry-on-zero into the next
  digit pair. Displayed with `hexb` so the hex digits look decimal.
- Delay by BC = `lda delay_outer; mov b, a;` inner `dcr c / jnz;` outer
  `dcr b / jnz`. Caller controls C, the 009E variable controls coarse
  speed (init 10h).
- Trampoline via stack rewrite: `shld/xchg/shld` saves regs, `pop h` to
  get return addr, `lxi d, cont; push d; push h; ret`.

## Conventions for this disassembly

- Generic labels are `LXXXX:` where `XXXX` is the hex offset — no
  comment needed because the offset is in the name.
- Renamed labels always carry `; offset XXXX` in a comment, e.g.
  `reset_game:                                 ; offset 0446`.
- `cpi`, `mvi`, `adi`, `ani`, `ori`, `xri`, `sui`, `aci`, `sbi` with
  an immediate in `0x20-0x7E` get a trailing `; 'X'` comment showing
  the Latin/Cyrillic glyph (or `<esc>`, `<home>`, `<cls>` for control
  bytes).
- Strings get `; "Cyrillic here"` tails decoded via the KOI-7 N2 map.
- Addresses in the video-RAM range `76D0h-7FF4h` are rewritten as
  `video_memory + Y*78 + X` with a `; 76D5` hex-address comment.
- 16-bit RAM vars (`player_pos`, `level_ptr`, `saved_sp`, …) are emitted
  as `dw XXXXh`, not a pair of `db`s, with a video-expression comment
  if the init value falls in video range.

## Tooling

The repo ships only `disasm.py` (linear disassembler). The working
analyzer/emitter that produces the current `aliaz1.asm` is in `/tmp`
and is not committed:

- `/tmp/disasm.py`       — opcode table, linear disassembler
- `/tmp/analyze.py`      — recursive-descent code/data classifier
- `/tmp/gen_final.py`    — emitter with equates, string detection,
                           video-memory decoding, char hints, named
                           labels with `; offset`, BCD/word formatting
- `/tmp/render_splash.py`  — writes `splash.txt`
- `/tmp/render_rooms.py`   — writes `rooms/level_{1..7}.txt`

Regenerate `aliaz1.asm` with:
```
python3 /tmp/gen_final.py /tmp/aliaz1.bin > aliaz1.asm
just ci
```

The payload for the analyzer is extracted from the tape with:
```
dd if=tape/ALIAZ1.RK of=/tmp/aliaz1.bin bs=1 skip=4 count=17544
```

## Rendered artifacts

- `splash.txt`            — intro screen (logo + instructions + author credit)
- `rooms/level_1.txt` … `rooms/level_7.txt` — all seven game levels, decoded
