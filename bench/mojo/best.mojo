# The fastest Mojo versions found for these workloads, for bench/mojo/best.sh. Unlike kernels.mojo
# they are not ports: log10, Adler-32 and edit distance use different methods from Fire's sources.
# Needs a CPU with AVX2.
from std.bit import count_leading_zeros
from std.math import sqrt
from std.memory import Pointer
from std.ffi import external_call
from std.sys.intrinsics import llvm_intrinsic

comptime U8 = Pointer[UInt8, MutAnyOrigin]
comptime U64 = Pointer[UInt64, MutAnyOrigin]

# ---- log10: a bit count and a table. All 32 cases are listed so that no range check remains;
# only indices 0 to 19 are reached.
def _pow32(k: UInt64) -> UInt64:
    if k == 0:
        return 1
    if k == 1:
        return 10
    if k == 2:
        return 100
    if k == 3:
        return 1000
    if k == 4:
        return 10000
    if k == 5:
        return 100000
    if k == 6:
        return 1000000
    if k == 7:
        return 10000000
    if k == 8:
        return 100000000
    if k == 9:
        return 1000000000
    if k == 10:
        return 10000000000
    if k == 11:
        return 100000000000
    if k == 12:
        return 1000000000000
    if k == 13:
        return 10000000000000
    if k == 14:
        return 100000000000000
    if k == 15:
        return 1000000000000000
    if k == 16:
        return 10000000000000000
    if k == 17:
        return 100000000000000000
    if k == 18:
        return 1000000000000000000
    if k == 19:
        return 10000000000000000000
    if k == 20:
        return 3167613
    if k == 21:
        return 3492292
    if k == 22:
        return 3832809
    if k == 23:
        return 4189164
    if k == 24:
        return 4561357
    if k == 25:
        return 4949388
    if k == 26:
        return 5353257
    if k == 27:
        return 5772964
    if k == 28:
        return 6208509
    if k == 29:
        return 6659892
    if k == 30:
        return 7127113
    return 999983

@export
def best_log(x: UInt64) abi("C") -> UInt64:
    var k = ((64 - count_leading_zeros(x)) * 1233) >> 12
    return k - UInt64(x < _pow32(k & 31))

# ---- Adler-32 with AVX2's sum-of-bytes and multiply-add instructions
@export
def best_adler(state: UInt64, p: U8, length: UInt64) abi("C") -> UInt64:
    var a0 = state % 65536
    var b0 = state // 65536
    var done = 0
    var n = Int(length)
    var weights = SIMD[DType.int8, 32](0)
    for i in range(32):
        weights[i] = Int8(32 - i)
    var ones = SIMD[DType.int16, 16](1)
    var zero = SIMD[DType.uint8, 32](0)
    while done < n:
        var chunk = min(n - done, 65536)
        var k = chunk // 32
        var s1 = SIMD[DType.uint64, 4](0)
        var ps = SIMD[DType.uint64, 4](0)
        var s2 = SIMD[DType.int32, 8](0)
        for m in range(k):
            var v = p.unsafe_offset(done + m * 32).unsafe_load[width=32]()
            ps += s1
            s1 += llvm_intrinsic["llvm.x86.avx2.psad.bw", SIMD[DType.uint64, 4]](v, zero)
            var pairs = llvm_intrinsic["llvm.x86.avx2.pmadd.ub.sw", SIMD[DType.int16, 16]](v, weights)
            s2 += llvm_intrinsic["llvm.x86.avx2.pmadd.wd", SIMD[DType.int32, 8]](pairs, ones)
        var a = a0 + s1.reduce_add()
        var b = b0 + UInt64(k * 32) * a0 + 32 * ps.reduce_add() + UInt64(s2.reduce_add())
        for i in range(k * 32, chunk):
            a += UInt64(p[unsafe_offset=done + i])
            b += a
        a0 = a % 65521
        b0 = b % 65521
        done += chunk
    return a0 + b0 * 65536

# ---- edit distance: Myers bit vectors, W texts against one pattern at a time
def _four(t: U64, at: U64) -> SIMD[DType.uint64, 4]:
    return SIMD[DType.uint64, 4](
        t[unsafe_offset=Int(at[unsafe_offset=0])],
        t[unsafe_offset=Int(at[unsafe_offset=1])],
        t[unsafe_offset=Int(at[unsafe_offset=2])],
        t[unsafe_offset=Int(at[unsafe_offset=3])],
    )

def _gather[W: Int](t: U64, at: U64) -> SIMD[DType.uint64, W]:
    var out = SIMD[DType.uint64, W](0)
    comptime for q in range(W // 4):
        out = out.insert[offset=q * 4](_four(t, at.unsafe_offset(q * 4)))
    return out

def _lev[W: Int](words: U64, count: UInt64, ordered: UInt64) -> U64:
    var n = Int(count)
    var out = external_call["malloc", U64](n * (n - 1) * 8)
    var peq = external_call["calloc", U64](256 * 12, 8)
    var pv = external_call["calloc", U64](12 * W, 8)
    var mv = external_call["calloc", U64](12 * W, 8)
    var order = external_call["malloc", U64](n * 8)  # text index
    var slot = external_call["malloc", U64](n * 8)  # where its answer goes
    var rows = external_call["malloc", U64](751 * W * 8)
    var base = 0
    for i in range(n):
        var a = U8(unsafe_from_address=Int(words[unsafe_offset=i * 2]))
        var m = Int(words[unsafe_offset=i * 2 + 1])
        var total = 0
        # this pattern's texts, sorted by length so a group runs about equally long
        for j in range(0 if ordered != 0 else i + 1, n):
            if i == j:
                continue
            var len_j = words[unsafe_offset=j * 2 + 1]
            var at = total
            while at > 0 and words[unsafe_offset=Int(order[unsafe_offset=at - 1]) * 2 + 1] > len_j:
                order[unsafe_offset=at] = order[unsafe_offset=at - 1]
                slot[unsafe_offset=at] = slot[unsafe_offset=at - 1]
                at -= 1
            order[unsafe_offset=at] = UInt64(j)
            slot[unsafe_offset=at] = UInt64(base + total)
            total += 1
        base += total
        if m == 0:
            for t in range(total):
                out[unsafe_offset=Int(slot[unsafe_offset=t])] = words[unsafe_offset=Int(order[unsafe_offset=t]) * 2 + 1]
            continue
        var blocks = (m + 63) >> 6
        var last = UInt64((m - 1) & 63)
        for q in range(m):
            var at = Int(a[unsafe_offset=q]) * 12 + (q >> 6)
            peq[unsafe_offset=at] = peq[unsafe_offset=at] | (UInt64(1) << UInt64(q & 63))
        for g in range(0, total, W):
            var lanes = min(W, total - g)
            var text = SIMD[DType.uint64, W](0)
            var length = SIMD[DType.int64, W](0)
            var longest = 0
            for t in range(lanes):
                var j = Int(order[unsafe_offset=g + t])
                text[t] = words[unsafe_offset=j * 2]
                length[t] = Int64(words[unsafe_offset=j * 2 + 1])
                longest = max(longest, Int(length[t]))
            for w in range(blocks):
                pv.unsafe_offset(w * W).unsafe_store(SIMD[DType.uint64, W](~UInt64(0)))
                mv.unsafe_offset(w * W).unsafe_store(SIMD[DType.uint64, W](0))
            var score = SIMD[DType.int64, W](m)
            for t in range(W):
                var chars = U8(unsafe_from_address=Int(text[t]))
                for c in range(longest):
                    rows[unsafe_offset=c * W + t] = UInt64(Int(chars[unsafe_offset=c]) * 12) if Int64(c) < length[t] else 0
            for c in range(longest):
                var active = length.gt(SIMD[DType.int64, W](c))
                var at = rows.unsafe_offset(c * W)
                var hp = SIMD[DType.uint64, W](1)
                var hm = SIMD[DType.uint64, W](0)
                for w in range(blocks):
                    var eq = _gather[W](peq.unsafe_offset(w), at)
                    var p = pv.unsafe_offset(w * W).unsafe_load[width=W]()
                    var mm = mv.unsafe_offset(w * W).unsafe_load[width=W]()
                    var xv = eq | mm
                    eq |= hm
                    var xh = (((eq & p) + p) ^ p) | eq
                    var ph = mm | ~(xh | p)
                    var mh = p & xh
                    if w == blocks - 1:
                        var d = ((ph >> last) & 1).cast[DType.int64]() - ((mh >> last) & 1).cast[DType.int64]()
                        score += d * active.cast[DType.int64]()
                    var op = ph >> 63
                    var om = mh >> 63
                    ph = (ph << 1) | hp
                    mh = (mh << 1) | hm
                    pv.unsafe_offset(w * W).unsafe_store(mh | ~(xv | ph))
                    mv.unsafe_offset(w * W).unsafe_store(ph & xv)
                    hp = op
                    hm = om
            for t in range(lanes):
                out[unsafe_offset=Int(slot[unsafe_offset=g + t])] = UInt64(score[t])
        for q in range(m):
            peq[unsafe_offset=Int(a[unsafe_offset=q]) * 12 + (q >> 6)] = 0
    external_call["free", NoneType](peq)
    external_call["free", NoneType](pv)
    external_call["free", NoneType](mv)
    external_call["free", NoneType](order)
    external_call["free", NoneType](rows)
    external_call["free", NoneType](slot)
    return out

@export
def best_lev(words: U64, count: UInt64, ordered: UInt64) abi("C") -> U64:
    return _lev[4](words, count, ordered)


# ---- square root: the hardware instruction, corrected for rounding
@export
def best_sqrt(x: UInt64) abi("C") -> UInt64:
    var y = UInt64(sqrt(Float64(x)))
    if y > 4294967295:
        y = 4294967295
    return y - UInt64(y * y > x)
