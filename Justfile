# tape/ALIAZ1.RK is a tape byte copy with a 4-byte prefix (AA AA BB BB)
# where AAAA=start address, BBBB=end address, and a 3-byte trailer (E6 XX YY)
# where XXYY=checksum.

ci: build test

build:
    bunx asm8080 --split -l --format rk --trailer-padding 1 aliaz1.asm

test:
    xxd -g 1 tape/ALIAZ1.RK >ALIAZ1-tape.hex
    xxd -g 1 aliaz1.rk >aliaz1.hex
    diff ALIAZ1-tape.hex aliaz1.hex
