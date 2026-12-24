#!/usr/bin/env python3
"""Op files (stimulus) and checks for sim/tb_f18a.sv: the F18A behind its bridge against the machine's TMS9918A, and the unlocked F18A.
  python3 f18a_bench.py gen <dir>            write the op files <dir>/<scenario>.ops
  python3 f18a_bench.py check <dir> <name>   check the output of the bench for one scenario (<dir>/<name>.log, .f18a, .tms)
  python3 f18a_bench.py list                 the scenarios run by default (x_* are for hand use)
Made-up patterns only."""
import sys, os, re

class Stim:
    def __init__(s): s.o = []; s.exp = []
    def op(s, t): s.o.append(t)
    def w(s, m, v): s.o.append("W %d %02x" % (m, v & 255))
    def reg(s, r, v): s.w(1, v); s.w(1, 0x80 | (r & 63))
    def waddr(s, a): s.w(1, a & 255); s.w(1, 0x40 | ((a >> 8) & 63))
    def raddr(s, a): s.w(1, a & 255); s.w(1, (a >> 8) & 63)
    def data(s, bs):
        for b in bs: s.w(0, b)
    def fill(s, a, n, v):
        s.waddr(a); s.o.append("WRN 0 %02x %d" % (v & 255, n))
    def vram(s, a, bs): s.waddr(a); s.data(bs)
    def rd(s, m=0, want=None, mask=0xFF):      # want = the byte the F18A must return (None = not checked), under mask
        s.o.append("R %d" % m); s.exp.append((want, mask))
    def dump(s, n): s.o.append("DUMP " + n)
    def text(s): return "\n".join(s.o) + "\n"

def lcg(seed):
    x = seed
    while True:
        x = (x * 1103515245 + 12345) & 0x7fffffff
        yield (x >> 8) & 255

def clear_vram(s):
    s.op("GAP 30"); s.fill(0, 16384, 0)

SCEN = {}
CHK = {}          # scenario name -> checker(dir, name, stim) -> [(ok, text)]; a scenario without one is the lock comparison against the TMS9918A
def scen(f): SCEN[f.__name__] = f; return f
def check(name):
    def d(f): CHK[name] = f; return f
    return d


def rnd(seed, n, mask=255, lo=0):
    r = lcg(seed); return [(next(r) & mask) | lo for _ in range(n)]

def colours(seed, n):   # colour bytes: foreground and background nibbles from 1..15 (never transparent, so the backdrop does not decide)
    r = lcg(seed); return [(1 + next(r) % 15) * 16 + 1 + next(r) % 15 for _ in range(n)]

def common(s, r0, r1, r2, r3, r4, r5, r6, r7):
    clear_vram(s)
    s.r1 = r1
    for i, v in enumerate((r0, r1 & ~0x40, r2, r3, r4, r5, r6, r7)): s.reg(i, v)       # display off while the tables are loaded
    s.vram(0x1B00, [0xD0])                                          # no sprites unless a scenario writes some

def shots(s, name, status=True):
    s.reg(1, s.r1)                    # display on
    s.dump(name + "_a")
    if status:
        s.rd(1)                       # clears what the power-on screen and the load left in the status register
    s.dump(name)
    if status:
        s.rd(1)                       # the flags of the frame just drawn: frame, fifth sprite (and its number), coincidence

@scen
def x_st0(s):   # status register right after reset, a few frames, with nothing written
    s.op("WAITUS 40000"); s.rd(1); s.rd(1)
    s.reg(1, 0xC0); s.op("WAITUS 40000"); s.rd(1)
    s.reg(5, 0x36); s.vram(0x1B00, [0xD0]); s.op("WAITUS 40000"); s.rd(1)

@scen
def x_dbg1(s):
    common(s, 0x00, 0xC0, 0x05, 0x80, 0x01, 0x36, 0x03, 0x07)
    s.raddr(0x1B00); s.rd(0); s.rd(0)
    s.raddr(0x1AFF); s.rd(0); s.rd(0); s.rd(0)
    s.reg(1, 0xC0); s.op("WAITUS 40000"); s.rd(1); s.rd(1)

@scen
def text(s):
    common(s, 0x00, 0xD0, 0x00, 0x00, 0x01, 0x00, 0x00, 0xF4)
    s.vram(0x0800, rnd(1, 2048, 0xFC)); s.vram(0, [i % 256 for i in range(960)])
    shots(s, "text")

@scen
def graphics1(s):
    common(s, 0x00, 0xC0, 0x05, 0x80, 0x01, 0x36, 0x03, 0x07)
    s.vram(0x0800, rnd(2, 2048)); s.vram(0x2000, colours(3, 32)); s.vram(0x1400, [(i * 7) % 256 for i in range(768)])
    shots(s, "graphics1")

@scen
def graphics2(s):
    common(s, 0x02, 0xC0, 0x06, 0xFF, 0x03, 0x36, 0x07, 0x05)
    s.vram(0x0000, rnd(4, 6144)); s.vram(0x2000, colours(5, 6144)); s.vram(0x1800, [i % 256 for i in range(768)])
    shots(s, "graphics2")

@scen
def multicolor(s):
    common(s, 0x00, 0xC8, 0x05, 0x00, 0x01, 0x36, 0x03, 0x0A)
    s.vram(0x0800, [ (1 + a % 15) * 16 + 1 + b % 15 for a, b in zip(rnd(6, 1536), rnd(7, 1536))]); s.vram(0x1400, [ (i // 32) * 32 + (i % 32) for i in range(768)])
    shots(s, "multicolor")

def limit4(s):   # the F18A's default is 32 sprites on a line; the lock comparison is against a TMS9918A, so VR30 = 4 and then locked again. The TMS9918A takes the writes as VR1 and VR6: before common()
    unlock(s); s.reg(30, 4); s.reg(57, 0)

def sprites(s, name, r1, count, seed, ys=None):
    limit4(s)
    common(s, 0x00, r1, 0x05, 0x80, 0x01, 0x36, 0x03, 0x04)
    s.vram(0x0800, rnd(8, 2048)); s.vram(0x2000, colours(9, 32)); s.vram(0x1400, [(i * 5) % 256 for i in range(768)])
    s.vram(0x1800, rnd(seed, 2048))                                  # sprite patterns
    r = lcg(seed + 100); sat = []
    for i in range(count):
        y = ys[i] if ys else next(r) % 170
        sat += [y, 20 + next(r) % 200, next(r) % 64 * 4 if r1 & 2 else next(r), 1 + next(r) % 15]
    sat.append(0xD0)
    s.vram(0x1B00, sat)
    shots(s, name)

@scen
def sprites8(s): sprites(s, "sprites8", 0xC0, 12, 11)
@scen
def sprites8m(s): sprites(s, "sprites8m", 0xC1, 12, 12)
@scen
def sprites16(s): sprites(s, "sprites16", 0xC2, 12, 13)
@scen
def sprites16m(s): sprites(s, "sprites16m", 0xC3, 12, 14)
@scen
def fifth(s):   # six sprites on one line: the fifth is lost, the status says which; the same line twice later (a second pass for the latched number)
    sprites(s, "fifth", 0xC0, 8, 15, ys=[60, 60, 60, 60, 60, 60, 100, 100])
@scen
def coincide(s):   # two overlapping sprites of solid patterns: the coincidence flag
    common(s, 0x00, 0xC0, 0x05, 0x80, 0x01, 0x36, 0x03, 0x04)
    s.vram(0x0800, rnd(8, 2048)); s.vram(0x2000, colours(9, 32)); s.vram(0x1400, [(i * 5) % 256 for i in range(768)])
    s.vram(0x1800, [0xFF] * 16)
    s.vram(0x1B00, [50, 100, 0, 5, 54, 104, 1, 9, 0xD0])
    shots(s, "coincide")

PAL0 = [0x000, 0x000, 0x2C3, 0x5D6, 0x54F, 0x76F, 0xD54, 0x4EF, 0xF54, 0xF76, 0xDC3, 0xED6, 0x2B2, 0xC5C, 0xCCC, 0xFFF]   # f18a_color.vhd, palette 0

def load_f18a(p):
    f = open(p).read().split("\n"); w, h = map(int, f[0].split())
    return [[int(f[1 + y][3 * x:3 * x + 3], 16) for x in range(w)] for y in range(h)]

def load_tms(p):
    f = open(p).read().split("\n"); w, h = map(int, f[0].split())
    return [[int(f[1 + y][x], 16) for x in range(w)] for y in range(h)]

# geometry (measured with smoke): the TMS9918A's active area is 284 x 243 (image 256 x 192 at column 13, line 27); the F18A shows each pixel 2 x 2, the 256 x 192 image at (64, 48)
TX0, TY0, FX0, FY0 = 13, 27, 65, 48

def compare_lock(name, d, shift=0, quiet=False):
    """the TMS picture against the F18A's over their whole overlap (border included), every TMS pixel as 2 x 2 F18A pixels; shift = F18A source pixels to the right
    (the 40 column text mode is one source pixel off, see the report); returns (mismatches, pixels)"""
    F = load_f18a(os.path.join(d, name + ".f18a")); T = load_tms(os.path.join(d, name + ".tms"))
    bad = []; n = 0
    for ty in range(3, len(T)):
        for tx in range(0, len(T[0])):
            fx = FX0 + 2 * (tx - TX0 + shift); fy = FY0 + 2 * (ty - TY0)
            if fx < 0 or fx + 1 >= 640 or fy < 0 or fy + 1 >= 480: continue
            want = PAL0[T[ty][tx]]
            for dy in (0, 1):
                for dx in (0, 1):
                    n += 1
                    got = F[fy + dy][fx + dx]
                    if got != want: bad.append((tx, ty, dx, dy, T[ty][tx], got, want))
    if bad and not quiet:
        print("  first mismatches (tx,ty,dx,dy,tms idx,f18a,want):", bad[:5])
    return len(bad), n

# ======================================================================================================= the bridge and the unlocked F18A
# Expected values come from the F18A's documented behaviour (register list, status registers, GPU instruction set = TMS9900's), never from its VHDL. Reads are
# checked against the byte the F18A returned (the TMS9918A column of the log is meaningless here: it gets the same accesses, the F18A's registers are not its own).

def unlock(s): s.reg(57, 0x1C); s.reg(57, 0x1C)

def rd_log(d, name):
    """the RD lines of the bench log: [(mode, f18a byte, ipend)]"""
    out = []
    for l in open(os.path.join(d, name + ".log")):
        m = re.match(r"RD m=(\d) f18a=(\w+) tms=(\w+) ipend=(\d)", l)
        if m: out.append((int(m.group(1)), int(m.group(2), 16), int(m.group(4))))
    return out

def log_lines(d, name, pre): return [l.strip() for l in open(os.path.join(d, name + ".log")) if l.startswith(pre)]

def check_reads(d, name, s):
    got = rd_log(d, name)
    if len(got) != len(s.exp): return [(False, "%s: %d reads in the log, %d in the op file" % (name, len(got), len(s.exp)))]
    bad = [(i, g[1], e) for i, (g, e) in enumerate(zip(got, s.exp)) if e[0] is not None and (g[1] & e[1]) != (e[0] & e[1])]
    n = sum(1 for e in s.exp if e[0] is not None)
    return [(not bad, "%s: %d of %d checked reads wrong%s" % (name, len(bad), n, (" (first: read %d got %02x want %02x under %02x)" % (bad[0][0], bad[0][1], bad[0][2][0], bad[0][2][1])) if bad else ""))]

def common_checks(d, name, s):
    r = check_reads(d, name, s)
    log = open(os.path.join(d, name + ".log")).read()
    r.append(("FAIL" not in log and "DONE" in log, "%s: no hung access, bench ran to DONE" % name))
    return r

def chk_reads(d, name, s): return common_checks(d, name, s)

def ints_of(d, name): return [int(re.search(r"f18a=(\d)", l).group(1)) for l in log_lines(d, name, "INTLINE")]

@scen
def b_regs(s):      # status registers and the lock
    s.op("GAP 40"); s.op("WAITUS 3000")
    unlock(s)
    s.reg(15, 1); s.rd(1, 0xE0, 0xE0)              # SR1 id bits
    s.reg(15, 14); s.rd(1, 0x19)                   # SR14: version
    s.reg(15, 12); s.rd(1, 0x00)                   # SR12, SR13: 0
    s.reg(15, 13); s.rd(1, 0x00)
    s.reg(15, 2); s.rd(1, 0x00, 0x80)              # SR2: GPU not running
    s.reg(15, 0); s.rd(1)
CHK["b_regs"] = chk_reads

@scen
def b_vram(s):      # VRAM data port: autoincrement on write and on read, address wrap
    s.op("GAP 40"); unlock(s)
    data = [(i * 37 + 5) & 255 for i in range(40)]
    s.waddr(0x0100); s.data(data)
    s.raddr(0x0100)
    for i in range(40): s.rd(0, data[i])
    s.raddr(0x0110)
    for i in range(8): s.rd(0, data[16 + i])
    s.waddr(0x0108); s.data([0xEE])
    s.raddr(0x0107); s.rd(0, data[7]); s.rd(0, 0xEE); s.rd(0, data[9])
    s.waddr(0x3FFE); s.data([0x11, 0x22, 0x33])       # 16 KB wrap: the third byte lands at 0
    s.raddr(0x3FFE); s.rd(0, 0x11); s.rd(0, 0x22); s.rd(0, 0x33)
    s.raddr(0x0000); s.rd(0, 0x33)
CHK["b_vram"] = chk_reads

@scen
def b_vinc(s):      # VR48 VRAM address increment, signed (the F18A's VRAM is not empty after power-on: cleared first)
    s.op("GAP 40"); unlock(s)
    s.fill(0x0200, 64, 0)
    s.reg(48, 2); s.waddr(0x0200); s.data([1, 2, 3, 4])
    s.reg(48, 1)
    s.raddr(0x0200); s.rd(0, 1); s.rd(0, 0); s.rd(0, 2); s.rd(0, 0); s.rd(0, 3)
    s.reg(48, 0xFF)
    s.waddr(0x0210); s.data([9, 8, 7])
    s.reg(48, 1); s.raddr(0x020E); s.rd(0, 7); s.rd(0, 8); s.rd(0, 9)
    s.reg(48, 3); s.raddr(0x0200); s.rd(0, 1); s.rd(0, 0); s.rd(0, 4)      # the read address steps by the register as well
CHK["b_vinc"] = chk_reads

@scen
def b_irq(s):       # frame interrupt: set by the frame, cleared by reading SR0; line interrupt flag in SR1
    s.op("GAP 40"); unlock(s)
    s.reg(7, 0x04)
    s.reg(1, 0xE0)
    s.op("WAITINT 40000"); s.op("SHOWINT")
    s.rd(1, 0x80, 0x80); s.op("SHOWINT")
    s.rd(1, 0x00, 0x80)
    s.reg(1, 0xC0); s.op("WAITUS 40000"); s.op("SHOWINT")   # frame interrupt disabled: the flag sets, the line stays down
    s.rd(1, 0x80, 0x80)
    s.reg(19, 100); s.reg(0, 0x10); s.reg(15, 1)
    s.op("WAITINT 40000"); s.op("SHOWINT")
    s.rd(1, 0x01, 0x01); s.op("SHOWINT")
    s.reg(0, 0x00)
@check("b_irq")
def chk_irq(d, name, s):
    r = common_checks(d, name, s)
    got = ints_of(d, name); want = [1, 0, 0, 1, 0]
    r.append((got == want, "%s: interrupt line after wait / after SR0 read / frame IE off / line interrupt / after SR1 read = %s, want %s" % (name, got, want)))
    return r

@scen
def b_burst(s):     # back to back at the CPU's full speed: no gap between accesses, 600 bytes in, 600 out
    s.op("GAP 40"); unlock(s)
    data = [(i * 7 + (i >> 3)) & 255 for i in range(600)]
    s.op("GAP 0"); s.waddr(0x0400); s.data(data); s.raddr(0x0400)
    for i in range(600): s.rd(0, data[i])
    s.op("GAP 40")
CHK["b_burst"] = chk_reads

# --- GPU programs: TMS9900 encodings (the GPU runs the 9900's instruction set; deviations per the F18A docs: no BLWP/LWPI/..., R0..R15 are a register file)
def li(r, v): return [0x0200 | r, v & 0xFFFF]
def movb_r_abs(r, a): return [0xD800 | r, a]          # MOVB Rr,@a
def mov_r_abs(r, a): return [0xC800 | r, a]
def idle(): return [0x0340]
def words_to_bytes(w): return [b for x in w for b in (x >> 8, x & 255)]
def gpu_start(s, a): s.reg(54, a >> 8); s.reg(55, a & 255)      # VR55 resets, loads and triggers the GPU

GPU1 = (li(0, 0x5A00) + movb_r_abs(0, 0x0040) + li(1, 0x1234) + [0xA041] + mov_r_abs(1, 0x0042) +
        li(3, 5) + [0x04C4, 0xA103, 0x0603, 0x16FD] + mov_r_abs(4, 0x0044) + li(6, 0x4200) + movb_r_abs(6, 0xB000) + idle())
@scen
def g_prog(s):      # a program loaded through the data port, started with VR54/VR55: ADD, DEC/JNE loop, MOV/MOVB to VRAM, status byte, IDLE
    s.op("GAP 40"); unlock(s)
    s.fill(0x0040, 8, 0)
    s.vram(0x0100, words_to_bytes(GPU1))
    gpu_start(s, 0x0100); s.op("WAITUS 300")
    s.raddr(0x0040); s.rd(0, 0x5A); s.rd(0, 0); s.rd(0, 0x24); s.rd(0, 0x68); s.rd(0, 0x00); s.rd(0, 0x0F)
    s.reg(15, 2); s.rd(1, 0x42, 0xFF)
CHK["g_prog"] = chk_reads

GPU_LOOP = li(0, 0) + [0x0580, 0x10FE]       # LI R0,0; L: INC R0; JMP L
@scen
def g_busy(s):      # the host reads and writes VRAM and a status register while the GPU loops: every access completes, the data is intact, SR2 shows running
    s.op("GAP 40"); unlock(s)
    s.vram(0x0100, words_to_bytes(GPU_LOOP)); gpu_start(s, 0x0100); s.op("WAITUS 50")
    s.reg(15, 2); s.rd(1, 0x80, 0x80)
    data = [(i * 13 + 1) & 255 for i in range(200)]
    s.op("GAP 0"); s.waddr(0x1000); s.data(data); s.raddr(0x1000)
    for i in range(200): s.rd(0, data[i])
    s.op("GAP 40"); s.reg(15, 2); s.rd(1, 0x80, 0x80)
CHK["g_busy"] = chk_reads

@scen
def g_busy_irq(s):  # a status read and the frame interrupt while the GPU runs
    s.op("GAP 40"); unlock(s)
    s.vram(0x0100, words_to_bytes(GPU_LOOP)); gpu_start(s, 0x0100)
    s.reg(7, 0x04); s.reg(1, 0xE0); s.op("WAITINT 40000"); s.op("SHOWINT")
    s.reg(15, 0); s.rd(1, 0x80, 0x80); s.op("SHOWINT")
@check("g_busy_irq")
def chk_busy_irq(d, name, s):
    r = common_checks(d, name, s); got = ints_of(d, name)
    r.append((got == [1, 0], "%s: interrupt line before / after the SR0 read while the GPU runs = %s, want [1, 0]" % (name, got)))
    return r

def reset_scen(n):
    def f(s):
        s.op("GAP 40"); unlock(s)
        s.vram(0x0300, [0x11, 0x22, 0x33])
        s.op("RESETMID %d" % n)
        s.op("GAP 40"); unlock(s)
        s.waddr(0x0310); s.data([0xA5, 0x5A]); s.raddr(0x0310); s.rd(0, 0xA5); s.rd(0, 0x5A)
        s.reg(15, 14); s.rd(1, 0x19)
    f.__name__ = "b_reset%d" % n
    scen(f)
    def c(d, name, s):
        r = common_checks(d, name, s); ln = log_lines(d, name, "RESETMID")
        r.append((bool(ln) and "ready=1" in ln[0], "%s: a reset %d sys_clk cycles into a write: the bridge is ready again (%s)" % (name, n, ln[0] if ln else "no line")))
        return r
    CHK[f.__name__] = c
for n in (1, 3, 5, 7, 12, 30): reset_scen(n)

@scen
def b_reset_sweep(s):   # a reset at every sys_clk cycle of a write (1 to 24 cycles in: before the request, while the strobe is low, at the end of the access, as the answer toggles): the next access of every run is
    # answered by the F18A, not by a toggle that outlived the reset (the read returns the byte written, not the one before)
    s.op("GAP 40"); unlock(s)
    for n in range(1, 25):
        s.op("RESETMID %d" % n)
        s.op("GAP 40"); unlock(s)
        v = (0x30 + n) & 255
        s.waddr(0x0310 + n); s.data([v, v ^ 0xFF]); s.raddr(0x0310 + n); s.rd(0, v); s.rd(0, v ^ 0xFF)
CHK["b_reset_sweep"] = chk_reads

@scen
def b_reset_acc(s):     # the reset at every cycle of a write (4 to 12 in, 2 cycles long) and a read k = 0 to 3 cycles after it: the bridge answers it only when the F18A has executed it (no answer from a
    # strobe or an answer toggle of the access before the reset), and answers at all
    s.op("GAP 40"); unlock(s)
    for n in range(4, 13):
        for k in range(0, 4): s.op("RESETACC %d %d" % (n, k)); s.op("GAP 40"); unlock(s)
@check("b_reset_acc")
def chk_reset_acc(d, name, s):
    r = common_checks(d, name, s); ln = log_lines(d, name, "RESETACC")
    early = [l for l in ln if "early=1" in l]; hang = [l for l in ln if "hang=1" in l]
    r.append((len(ln) == 36 and not early and not hang, "%s: %d resets with a read right after: %d answered before the F18A executed the read, %d never answered%s" % (name, len(ln), len(early), len(hang), (" (first: %s)" % (early + hang)[0]) if early or hang else "")))
    return r

@scen
def b_reset_gpu(s): # reset while the GPU runs, then a clean access
    s.op("GAP 40"); unlock(s)
    s.vram(0x0100, words_to_bytes(GPU_LOOP)); gpu_start(s, 0x0100); s.op("WAITUS 20")
    s.op("RESET"); s.op("GAP 40"); unlock(s)
    s.reg(15, 2); s.rd(1, 0x00, 0x80)
    s.waddr(0x0310); s.data([0xA5]); s.raddr(0x0310); s.rd(0, 0xA5)
CHK["b_reset_gpu"] = chk_reads

# ------------------------------------------------------------------------------------------------- pictures: a model of the F18A's tile layers from its documentation
def pal_unique(i): return ((i & 15) << 8) | (((i >> 4) + 1) << 4) | ((i * 3 + 2) & 15)   # 64 distinct colours (checked below)
assert len({pal_unique(i) for i in range(64)}) == 64
def set_palette(s, cols, first=0):      # VR47: data-port mode, auto increment; each colour is 0000RRRR, GGGGBBBB
    s.reg(47, 0xC0 | first)
    for c in cols: s.data([(c >> 8) & 15, c & 255])
    s.reg(47, 0x00)

def img_load(d, name):
    return load_f18a(os.path.join(d, name + ".f18a"))

def fit(F, M, sx, sy, oxs, oys):
    """M[y][x] = expected RGB444 or None (not checked); returns (mismatches, checked, (ox, oy)) of the best origin in the given ranges"""
    best = None
    pts = [(x, y) for y in range(len(M)) for x in range(len(M[0])) if M[y][x] is not None]
    for oy in oys:
        for ox in oxs:
            bad = 0
            for (x, y) in pts:
                if F[oy + sy * y][ox + sx * x] != M[y][x]:
                    bad += 1
                    if best and bad >= best[0]: break
            if best is None or bad < best[0]: best = (bad, len(pts), (ox, oy))
    return best

def rows_of(F): return len(F)

def gm1_model(v, names, pats, cols, rows, hs, vs, pal, trans_ok=False, w=256):
    """Graphics I, 32 columns of name table, rows 24 or 30 (the vertical scroll wraps there, measured: scroll 5 in 24 rows), scrolled by (hs, vs); returns the picture of rows*8 lines x 256 columns of RGB; pal[0..15]"""
    M = []
    for y in range(rows * 8):
        yy = (y + vs) % (rows * 8); r = yy >> 3; row = []   # the rows wrap at the page's height (24 or 30 rows), not at 256 lines
        for x in range(256):
            xx = (x + hs) & 255; c = xx >> 3
            n = v[names + r * 32 + c]; bits = v[pats + n * 8 + (yy & 7)]; col = v[cols + (n >> 3)]
            row.append(pal[(col >> 4) if (bits >> (7 - (xx & 7))) & 1 else (col & 15)])
        M.append(row)
    return M

class Mem:     # the VRAM image the stimulus builds (what the CPU wrote)
    def __init__(s): s.m = [0] * 16384
    def put(s, a, bs):
        for i, b in enumerate(bs): s.m[(a + i) & 16383] = b & 255
    def __getitem__(s, a): return s.m[a & 16383]

def pic_check(name, build, model, sx, sy, oxs, oys, label):
    def c(d, nm, st):
        res = common_checks(d, nm, st)
        F = img_load(d, nm); M = model()
        bad, n, o = fit(F, M, sx, sy, oxs, oys)
        res.append((bad == 0, "%s: %s: %d of %d pixels differ from the model (picture origin %s)" % (nm, label, bad, n, o)))
        return res
    CHK[name] = c

def scroll_scen(name, hs, vs, rows=24, r49=0x00):
    mem = Mem(); pal = PAL0
    names = rnd(21, 1024); pats = rnd(22, 2048); cols = colours(23, 32)
    mem.put(0x0000, names); mem.put(0x0800, pats); mem.put(0x2000, cols)
    def f(s):
        common(s, 0x00, 0xC0, 0x00, 0x80, 0x01, 0x70, 0x07, 0x04)
        unlock(s)
        s.vram(0x0000, names); s.vram(0x0800, pats); s.vram(0x2000, cols)
        s.vram(0x3800, [0xD0] if rows == 24 else [0xD0])
        s.reg(27, hs); s.reg(28, vs); s.reg(49, r49)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    pic_check(name, f, lambda: gm1_model(mem, 0, 0x0800, 0x2000, rows, hs, vs, pal), 2, 2, range(62, 68), (range(46, 51) if rows == 24 else range(0, 3)), "graphics I, scroll %d,%d, %d rows" % (hs, vs, rows))
scroll_scen("u_scroll0", 0, 0)
scroll_scen("u_scroll", 13, 5)
scroll_scen("u_scroll2", 255, 185)
scroll_scen("u_row30", 0, 0, 30, 0x40)
scroll_scen("u_row30s", 9, 17, 30, 0x40)

@scen
def u_pal(s):       # palette write port: two entries by auto increment, then the text colours of graphics I
    common(s, 0x00, 0xC0, 0x05, 0x80, 0x01, 0x70, 0x07, 0x09); unlock(s)
    set_palette(s, [0x123, 0xABC], first=3)          # entry 3, 4
    set_palette(s, [0x4D2], first=9)                 # entry 9: the backdrop below
    s.vram(0x0800, [0xF0] * 2048); s.vram(0x1400, [0] * 768); s.vram(0x2000, [0x34] * 32)
    shots(s, "u_pal", status=False)
def chk_pal(d, nm, st):
    res = common_checks(d, nm, st); F = img_load(d, nm)
    px = lambda x, y: F[48 + 2 * y][65 + 2 * x]
    want = {(0, 0): 0x123, (3, 0): 0x123, (4, 0): 0xABC, (7, 100): 0xABC, (255, 191): 0xABC}
    bad = [(k, hex(px(*k)), hex(v)) for k, v in want.items() if px(*k) != v]
    res.append((not bad, "u_pal: fg entry 3 = 123, bg entry 4 = ABC from a two-entry write, %d of %d probes wrong %s" % (len(bad), len(want), bad[:2])))
    res.append((F[10][10] == 0x4D2, "u_pal: backdrop entry 9 written alone = 4D2 (got %03x)" % F[10][10]))
    return res
CHK["u_pal"] = chk_pal

def ecm_scen(name, ecm, vr24=0):
    mem = Mem(); r = lcg(31 + ecm)
    names = [(i % 32 + (i // 32) * 32) & 255 for i in range(768)] + [0] * 256
    planes = [rnd(40 + ecm * 4 + k, 2048) for k in range(ecm)]
    attr = rnd(50 + ecm, 256)
    pal = [pal_unique(i) for i in range(64)]
    def f(s):
        common(s, 0x00, 0xC0, 0x00, 0x80, 0x01, 0x70, 0x07, 0x04); unlock(s)
        set_palette(s, pal)
        s.vram(0x0000, names)
        for k in range(ecm): s.vram(0x0800 + 0x800 * k, planes[k]) if k < 2 else s.vram(0x1800, planes[k])    # planes 2 KB apart (VR29 default), pattern base 0x0800
        s.vram(0x2000, attr); s.vram(0x3800, [0xD0])
        s.reg(24, vr24); s.reg(49, ecm << 4)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    def model():
        M = []
        for y in range(192):
            row = []
            for x in range(256):
                n = names[(y >> 3) * 32 + (x >> 3)]; a = attr[n]
                px, py = x & 7, y & 7
                if a & 0x40: px = 7 - px
                if a & 0x20: py = 7 - py
                v = 0
                for k in range(ecm): v |= ((planes[k][n * 8 + py] >> (7 - px)) & 1) << k
                ps = a & 15
                if ecm == 1: idx = ((vr24 >> 1) & 1) * 32 + ps * 2 + v
                elif ecm == 2: idx = ps * 4 + v
                else: idx = (ps >> 1) * 8 + v
                if (a & 0x10) and v == 0: row.append(pal[4])          # transparent: the backdrop (VR7 = 4) shows
                else: row.append(pal[idx])
            M.append(row)
        return M
    pic_check(name, f, model, 2, 2, range(62, 68), range(46, 51), "ECM%d tiles (planes %d, flip, transparent, palette select; VR24 %02x)" % (ecm, ecm, vr24))
ecm_scen("u_ecm1", 1); ecm_scen("u_ecm2", 2); ecm_scen("u_ecm3", 3)

class VM:       # the stimulus and the model's VRAM in one: what is written is what the model reads
    def __init__(v, s): v.s = s; v.m = [0] * 16384
    def put(v, a, bs):
        v.s.vram(a, bs)
        for i, b in enumerate(bs): v.m[(a + i) & 16383] = b & 255
    def __getitem__(v, a): return v.m[a & 16383]

def solid_tiles_hi(v, col):   # the same, out of the way of a sprite pattern table at 0: names 0x3000 (VR2 0x0C), colours 0x3400 (VR3 0xD0), patterns 0x3800 (VR4 7), SAT 0x3480 (VR5 0x69)
    v.put(0x3000, [0] * 1024); v.put(0x3800, [0] * 8); v.put(0x3400, [col] * 32)
def solid_tiles(v, col):      # graphics I, every tile pattern 0, colour byte col: the picture is the background colour's entry
    v.put(0x0000, [0] * 1024); v.put(0x0800, [0] * 2048); v.put(0x2000, [col] * 32)

@scen
def u_t80(s):       # 80 columns of text (M4 + M1), 6 pixels per cell, fg/bg from VR7
    common(s, 0x04, 0xD0, 0x00, 0x00, 0x01, 0x70, 0x07, 0xF4); unlock(s)
    v = VM(s); names = rnd(61, 1920); pats = rnd(62, 2048)
    v.put(0x0000, names); v.put(0x0800, pats); v.put(0x3800, [0xD0])
    s.reg(0, 0x04); s.reg(1, 0xD0)
    s.vm = v
    shots(s, "u_t80", status=False)
def t80_model():
    names = rnd(61, 1920); pats = rnd(62, 2048); M = []
    for y in range(192):
        row = []
        for x in range(480):
            n = names[(y >> 3) * 80 + x // 6]; b = pats[n * 8 + (y & 7)]
            row.append(PAL0[15] if (b >> (7 - x % 6)) & 1 else PAL0[4])
        M.append(row)
    return M
pic_check("u_t80", None, t80_model, 1, 2, range(70, 90), range(44, 52), "80 column text, 480 x 192 at 1 x 2")

@scen
def u_tl2(s):       # tile layer 2 over tile layer 1: TL2 colour 0 is transparent
    common(s, 0x00, 0xC0, 0x00, 0x80, 0x01, 0x70, 0x07, 0x04); unlock(s)
    v = VM(s)
    n1 = rnd(71, 1024); n2 = rnd(72, 1024); pt = rnd(73, 2048); c1 = colours(74, 32); c2 = [(2 + (b % 14)) * 16 for b in rnd(75, 32)]
    v.put(0x0000, n1); v.put(0x0800, pt); v.put(0x2000, c1); v.put(0x1000, n2[:768]); v.put(0x2400, c2); v.put(0x3800, [0xD0])
    s.reg(10, 0x04); s.reg(11, 0x90); s.reg(25, 7); s.reg(26, 3); s.reg(49, 0x80)
    shots(s, "u_tl2", status=False)
def tl2_model():
    n1 = rnd(71, 1024); n2 = rnd(72, 1024); pt = rnd(73, 2048); c1 = colours(74, 32); c2 = [(2 + (b % 14)) * 16 for b in rnd(75, 32)]
    n2 = n2[:768] + [0] * 256     # TL2's name table rows 24..31 are VRAM 0x1300..: not written by this scenario, so its rows 24+ are not part of the model (vscroll wraps at 24 rows)
    M = []
    for y in range(192):
        row = []
        for x in range(256):
            t1 = PAL0[c1[n1[(y >> 3) * 32 + (x >> 3)] >> 3] >> 4] if (pt[n1[(y >> 3) * 32 + (x >> 3)] * 8 + (y & 7)] >> (7 - (x & 7))) & 1 else PAL0[c1[n1[(y >> 3) * 32 + (x >> 3)] >> 3] & 15]
            yy = (y + 3) % 192; xx = (x + 7) & 255
            n = n2[(yy >> 3) * 32 + (xx >> 3)]
            if (pt[n * 8 + (yy & 7)] >> (7 - (xx & 7))) & 1: row.append(PAL0[c2[n >> 3] >> 4])
            else: row.append(t1)
        M.append(row)
    return M
pic_check("u_tl2", None, tl2_model, 2, 2, range(62, 68), range(46, 51), "tile layer 2 (scrolled 7,3, transparent background) over tile layer 1")

BMP_BASE, BMP_X, BMP_Y, BMP_W, BMP_H = 0x2800, 40, 30, 64, 32
def bmp_scen(name, vr31):
    def f(s):
        common(s, 0x00, 0xC0, 0x00, 0x80, 0x01, 0x70, 0x07, 0x04); unlock(s)
        v = VM(s); set_palette(s, [pal_unique(i) for i in range(64)])
        solid_tiles(v, 0x04); v.put(0x3800, [0xD0])
        v.put(BMP_BASE, rnd(81, BMP_H * BMP_W // 4))
        s.reg(32, BMP_BASE // 64); s.reg(33, BMP_X); s.reg(34, BMP_Y); s.reg(35, BMP_W); s.reg(36, BMP_H); s.reg(31, vr31)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    def model():
        data = rnd(81, BMP_H * BMP_W // 4); M = []
        for y in range(192):
            row = []
            for x in range(256):
                px = PAL0[0] if False else pal_unique(4)                       # tile layer: background colour entry 4
                bx, by = x - BMP_X, y - BMP_Y
                if 0 <= bx < BMP_W and 0 <= by < BMP_H:
                    vv = (data[by * (BMP_W // 4) + (bx >> 2)] >> (6 - 2 * (bx & 3))) & 3
                    if not (vv == 0 and (vr31 & 0x20)): px = pal_unique((vr31 & 15) * 4 + vv)
                row.append(px)
            M.append(row)
        return M
    pic_check(name, None, model, 2, 2, range(62, 68), range(46, 51), "bitmap layer %dx%d at (%d,%d), VR31 %02x, 2 bits per pixel, palette %d" % (BMP_W, BMP_H, BMP_X, BMP_Y, vr31, vr31 & 15))
bmp_scen("u_bmp", 0xC3); bmp_scen("u_bmp_t", 0xE5)

SPR_ECM_N = 8
def spr_ecm_scen(name, ecm, vr24=0):
    r = lcg(90 + ecm); sat = []
    for i in range(SPR_ECM_N):
        sat += [40 + 6 * i, 30 + 9 * i + next(r) % 5, i * 2, (next(r) & 0x60) | (1 + next(r) % 15)]       # tag: flip x/y, palette select; overlapping, lower number on top
    planes = [rnd(95 + ecm * 4 + k, 2048) for k in range(ecm)]
    def f(s):
        common(s, 0x00, 0xC0, 0x0C, 0xD0, 0x07, 0x69, 0x00, 0x04); unlock(s)
        v = VM(s); set_palette(s, [pal_unique(i) for i in range(64)])
        for k in range(ecm): v.put(0x0000 + 0x800 * k, planes[k])    # sprite patterns at 0 (VR6 = 0), planes 2 KB apart; the tile patterns above are 0 and are not read from here
        solid_tiles_hi(v, 0x04)
        v.put(0x3480, sat + [0xD0])
        s.reg(24, vr24); s.reg(30, 31); s.reg(49, ecm)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    def model():
        v = {}
        for k in range(ecm):
            for i, b in enumerate(planes[k]): v[(k, i)] = b
        M = [[pal_unique(4)] * 256 for _ in range(192)]
        for i in reversed(range(SPR_ECM_N)):       # draw the highest number first, lower numbers over it
            y0, x0, nm, tag = sat[4 * i:4 * i + 4]
            for py in range(8):
                for px in range(8):
                    sx, sy = (7 - px if tag & 0x40 else px), (7 - py if tag & 0x20 else py)
                    val = 0
                    for k in range(ecm): val |= ((v[(k, nm * 8 + sy)] >> (7 - sx)) & 1) << k
                    if val == 0: continue
                    col = tag & 15; ps = (vr24 >> 4) & 3
                    if ecm == 1: idx = (ps >> 1) * 32 + col * 2 + val
                    elif ecm == 2: idx = col * 4 + val
                    else: idx = (col >> 1) * 8 + val
                    X, Y = x0 + px, y0 + 1 + py
                    if 0 <= X < 256 and 0 <= Y < 192: M[Y][X] = pal_unique(idx)
        return M
    pic_check(name, None, model, 2, 2, range(62, 68), range(46, 51), "ECM%d sprites (planes %d, flips, palette select, overlap, 8 on screen, VR24 %02x)" % (ecm, ecm, vr24))
spr_ecm_scen("u_secm1", 1); spr_ecm_scen("u_secm1b", 1, 0x20); spr_ecm_scen("u_secm2", 2); spr_ecm_scen("u_secm3", 3)

def spr_max_scen(name, n, vr30):
    xs = [16 + 20 * i for i in range(n)]
    def f(s):
        common(s, 0x00, 0xC0, 0x0C, 0xD0, 0x07, 0x69, 0x00, 0x04); unlock(s)
        v = VM(s); solid_tiles_hi(v, 0x04); v.put(0x0000, [0xFF] * 8)
        sat = []
        for i in range(n): sat += [60, xs[i], 0, 2 + i % 14]
        v.put(0x3480, sat + [0xD0]); s.reg(30, vr30)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    def model():
        lim = n if vr30 == 31 else vr30
        M = [[PAL0[4]] * 256 for _ in range(192)]
        for i in range(min(n, lim)):
            for py in range(8):
                for px in range(8): M[61 + py][xs[i] + px] = PAL0[2 + i % 14]
        return M
    pic_check(name, None, model, 2, 2, range(62, 68), range(46, 51), "%d sprites on one line, VR30 = %d: the first %d drawn" % (n, vr30, min(n, vr30 if vr30 != 31 else n)))
spr_max_scen("u_smax8", 12, 8); spr_max_scen("u_smax32", 12, 31); spr_max_scen("u_smax4", 12, 4)

def spr_line(name, n, pre, label):       # n sprites on one line, no write to VR30: the power-on default (USR1 jumper on = 32) draws them all
    xs = [16 + 20 * i for i in range(n)]
    def f(s):
        if pre: pre(s)
        common(s, 0x00, 0xC0, 0x0C, 0xD0, 0x07, 0x69, 0x00, 0x04)
        v = VM(s); solid_tiles_hi(v, 0x04); v.put(0x0000, [0xFF] * 8)
        v.put(0x3480, [b for i in range(n) for b in (60, xs[i], 0, 2 + i % 14)] + [0xD0])
        s.reg(1, 0xC0); s.dump(name + "_a"); s.rd(1); s.dump(name)
        s.rd(1, 0xC4, 0xDF)                       # frame flag, and the fifth sprite is still reported (number 4) though it is drawn
    f.__name__ = name; scen(f)
    def model():
        M = [[PAL0[4]] * 256 for _ in range(192)]
        for i in range(n):
            for py in range(8):
                for px in range(8): M[61 + py][xs[i] + px] = PAL0[2 + i % 14]
        return M
    pic_check(name, None, model, 2, 2, range(62, 68), range(46, 51), label)
spr_line("u_sdef", 12, None, "12 sprites on one line, locked, VR30 never written: all drawn")
def _low(s): unlock(s); s.reg(30, 4); s.op("RESET")
spr_line("u_sdef_r", 12, _low, "12 sprites on one line after VR30 = 4 and a reset: all drawn")

# two sprite attribute tables, the GPU switches VR5 at line 96 from a handler that the line blank triggers (VR50 0x40), the CPU writes to the VRAM all the time: the way the
# F18A Zaxxon demo shows more than 32 sprites (issue #5). 2 x 32 sprites, 8 on a line, VR30 not written
SPLIT_GPU = (li(0, 0) + [0xD020, 0x7000, 0x0280, 0x6000, 0x1A03] + li(1, 0x6A00) + [0x1002] + li(1, 0x6900) + [0xD801, 0x6005] + idle() + [0x10F0])
def split_sat(k): return [b for i in range(32) for b in ((20 if k == 0 else 110) + 16 * (i // 8), 10 + 28 * (i % 8), 0, 2 + (i + k) % 14)]
@scen
def u_split(s):
    common(s, 0x00, 0xC0, 0x0C, 0xD0, 0x07, 0x69, 0x00, 0x04); unlock(s)
    v = VM(s); solid_tiles_hi(v, 0x04); v.put(0x0000, [0xFF] * 8)
    v.put(0x3480, split_sat(0)); v.put(0x3500, split_sat(1))
    v.put(0x0400, words_to_bytes(SPLIT_GPU)); gpu_start(s, 0x0400); s.reg(50, 0x40)
    s.waddr(0x0700); s.reg(48, 0); s.waddr(0x0700)
    s.reg(1, 0xC0); s.waddr(0x0700); s.op("DUMPT u_split")
def split_model():
    M = [[PAL0[4]] * 256 for _ in range(192)]
    for k in (0, 1):
        t = split_sat(k)
        for i in range(32):
            y, x, _, c = t[4 * i:4 * i + 4]
            for py in range(8):
                for px in range(8): M[y + 1 + py][x + px] = PAL0[c]
    return M
pic_check("u_split", None, split_model, 2, 2, range(62, 68), range(46, 51), "64 sprites from two attribute tables switched by the GPU at line 96, 8 on a line, the CPU writing")

# the palette after a reset (issue #4): every entry changed, a reset, then a picture of ECM3 tiles that shows all 64 entries: the power-on colours of f18a_color.vhd
PALDEF = PAL0 + [0x000, 0x2C3, 0x000, 0x54F, 0x000, 0xD54, 0x000, 0x4EF, 0x000, 0xCCC, 0x000, 0xDC3, 0x000, 0xC5C, 0x000, 0xFFF,
                 0x000, 0x00A, 0x0A0, 0x0AA, 0xA00, 0xA0A, 0xA50, 0xAAA, 0x555, 0x55F, 0x5F5, 0x5FF, 0xF55, 0xF5F, 0xFF5, 0xFFF,
                 0x000, 0x555, 0x000, 0x00A, 0x000, 0x0A0, 0x000, 0x0AA, 0x000, 0xA00, 0x000, 0xA0A, 0x000, 0xA50, 0x000, 0xFFF]
def pal_reset_scen(name, reset_op, label):
    names = [i & 7 for i in range(768)]        # tile n: colours 8n .. 8n + 7, one a column
    def f(s):
        s.op("GAP 40"); unlock(s); set_palette(s, [pal_unique(i) for i in range(64)])
        s.op(reset_op)
        common(s, 0x00, 0xC0, 0x00, 0x80, 0x01, 0x70, 0x07, 0x04); unlock(s)
        s.vram(0x0000, names); s.vram(0x3800, [0xD0])
        for k in range(3): s.vram(0x0800 + 0x800 * k, [sum(((x >> k) & 1) << (7 - x) for x in range(8))] * 64)
        s.vram(0x2000, [n << 1 for n in range(8)]); s.reg(49, 0x30)
        shots(s, name, status=False)
    f.__name__ = name; scen(f)
    pic_check(name, None, lambda: [[PALDEF[x & 63] for x in range(256)] for _ in range(192)], 2, 2, range(62, 68), range(46, 51), label)
pal_reset_scen("u_pal_rst", "RESET", "all 64 palette entries changed, then a reset: the power-on palette is back")
pal_reset_scen("u_pal_rstm", "RESETMID 3", "the same with the reset inside a write")

@scen
def u_cnt(s):       # SR3 scan line, the segmented time counters (VR15: 0x40 reset, 0x10 enable, 0x20 snapshot)
    s.op("GAP 40"); unlock(s)
    s.reg(15, 3); s.rd(1)                          # 0: SR3 first sample
    s.op("WAITUS 1000"); s.rd(1)                   # 1: SR3 about 1000 us (15.7 virtual lines) later
    s.reg(15, 0x40); s.reg(15, 0x10)               # counters reset, then enabled
    s.op("WAITUS 1000")
    s.reg(15, 0x30 | 8); s.rd(1)                   # 2: snapshot, SR8 = milliseconds
    s.reg(15, 0x30 | 7); s.rd(1)                   # 3: SR7 high bits of the microsecond counter (2 bits)
    s.reg(15, 0x30 | 6); s.rd(1)                   # 4: SR6 low byte
    s.reg(15, 0x30 | 0xA); s.rd(1)                 # 5: SR10 seconds, 0
def chk_cnt(d, nm, st):
    r = common_checks(d, nm, st); g = [x[1] for x in rd_log(d, nm)]
    dl = (g[1] - g[0]) % 256
    r.append((14 <= dl <= 18, "u_cnt: SR3 (virtual line, two VGA lines of 31.78 us each) advanced %d in 1000 us; 14..18 allowed" % dl))
    r.append((g[2] == 1, "u_cnt: SR8 (ms counter) = %d after 1000 us plus accesses, want 1" % g[2]))
    us = ((g[3] & 3) << 8) | g[4]
    r.append((0 <= us <= 60, "u_cnt: SR7:SR6 (us counter, 10 bit) = %d, want 0..60 (the accesses since the second tick)" % us))
    r.append((g[5] == 0, "u_cnt: SR10 (seconds) = %d, want 0" % g[5]))
    return r
CHK["u_cnt"] = chk_cnt

def main():
    cmd = sys.argv[1]
    if cmd == "check":
        d = sys.argv[2]
        for name in sys.argv[3:]:
            if name in CHK:
                st = Stim(); SCEN[name](st)
                for ok, txt in CHK[name](d, name, st): print(("PASS " if ok else "FAIL ") + txt)
                continue
            sh = 0
            bad, n = compare_lock(name, d, sh)
            print(("PASS" if bad == 0 else "FAIL") + " lock %s: %d of %d F18A pixels differ from the TMS9918A" % (name, bad, n))
            rds = [l for l in open(os.path.join(d, name + ".log")) if l.startswith("RD m=1")]
            if rds:
                m = re.match(r"RD m=1 f18a=(\w+) tms=(\w+)", rds[-1]); a, b = int(m.group(1), 16), int(m.group(2), 16)
                mask = 0xFF if (a & 0x40) or (b & 0x40) else 0xE0       # the 5th sprite number is only defined when the flag is set
                print(("PASS" if (a & mask) == (b & mask) else "FAIL") + " lock %s status: F18A %02x, TMS9918A %02x (compared under mask %02x)" % (name, a, b, mask))
    if cmd == "list":
        print(" ".join(n for n in SCEN if not n.startswith("x_")))
    if cmd == "gen":
        d = sys.argv[2]
        os.makedirs(d, exist_ok=True)
        for n, f in SCEN.items():
            s = Stim(); f(s)
            open(os.path.join(d, n + ".ops"), "w").write(s.text())
main()
