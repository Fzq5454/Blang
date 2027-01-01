!~
 ~  runtime/brtm.b: the blang runtime, written in blang.
 ~
 ~  This is the library the code the compiler generates calls into: joining and
 ~  releasing strings, indexing one, the heap the arrays are built on, the
 ~  printing behind `system.out`, and the console encoding behind
 ~  `system.setEncoding`. It used to be machine code that blibobj.cpp
 ~  emitted into lib/brtm.lib; here it is ordinary blang, compiled into
 ~  bin/libbrtm.dll and linked dynamically with `-dbrtm`.
 ~
 ~  Build: blang.exe runtime/brtm.b '-CMP,--no-runtime' -system kernel32 -o bin/libbrtm.dll
 ~  `-CMP,--no-runtime` matters: without it this DLL would import the very runtime
 ~  it is defining. A program imports libbrtm.dll by default, and -static-runtime
 ~  places this DLL's code into the program instead: that reads the side file
 ~  meta/libbrtm.dll.bst, which this build writes beside the .bmeta.
 ~
 ~  What it may not use is exactly what it provides: `system.out`, `+` on two
 ~  strings, `s[i]`. `(str)int` and `(str)float` are fine, because the compiler
 ~  writes those conversions into every image itself.
 ~
 ~  The calling conventions are the Windows ones: the compiler reaches a symbol
 ~  the generated code calls either directly or through a small thunk, and both
 ~  end up as rcx/rdx/r8/r9 (and the stack) like any other DLL function.
 ~!

#to type=dll

#head "limits"

local int DllMain {
    return 1;
}

!~ ---------- _memory ---------- ~!

!!! The arrays keep their metadata just below the data pointer: the capacity at
!!! [ptr-16] and the element size at [ptr-12], both 32-bit. `addr` is the data
!!! pointer, so -4 and -3 ints back from it are those two fields.
int _memory -> @void addr {
    @int base = (@int)addr;
    @int cap = base - 4;
    @int esz = base - 3;
    return $cap * $esz;
}

!!! ---- the heap the compiler allocates from ----
!!!
!!! VirtualAlloc per allocation is a kernel call and a whole page for a record of
!!! thirty-two bytes. A self-hosted compile makes millions of those and frees
!!! almost none of them, so the allocator was most of the run. A block is asked
!!! for rarely here - a megabyte at a time - and a slice comes out of it with a
!!! pointer bump. Nothing is given back inside a block: the port frees almost
!!! nothing, and a block goes back to the system when the process ends.
!!!
!!! A request larger than a block gets a block of its own, so a machine-sized
!!! buffer (the .r text of a large file runs to megabytes) still works.

!!! The block in use and how much of it is left.
@char _pool_cur;
int _pool_left;

!!! How big the blocks are. A megabyte holds about thirty thousand records of the
!!! size the front end asks for, so the kernel is called once per thirty thousand
!!! allocations instead of once per allocation.
int _POOL_BLOCK = 1048576;

!!! A slice of the current block, or of a fresh one. Slices start on a 16-byte
!!! boundary: the records hold pointers and ints, and an aligned start keeps every
!!! one of them aligned.
local @void _pool_take -> int bytes {
    !!! Rounded up to a 16-byte boundary, and the rounding is a pair of shifts: the
    !!! `/ 16` this used to be is an idiv, which every array allocation paid for.
    int want = ((bytes + 15) >> 4) << 4;
    if want <= 0 {
        want = 16;
    }
    if _pool_left < want {
        int block = _POOL_BLOCK;
        if block < want {
            block = want;
        }
        @void fresh = VirtualAlloc(null, (longlong)block, 12288, 4);
        if fresh == null {
            return null;
        }
        _pool_cur = (@char)fresh;
        _pool_left = block;
    }
    @char p = _pool_cur;
    _pool_cur = _pool_cur + want;
    _pool_left = _pool_left - want;
    return (@void)p;
}

!!! `addr` is a cell that receives the address, `bytes` how many to reserve.
bool _malloc -> @void addr, int bytes {
    @void p = _pool_take(bytes);
    $addr = p;
    return p != null;
}

!!! The block the generated code needs for an object of its own: the copy of a
!!! struct returned by value, a capture cell, a closure object, a variadic
!!! argument pack. The compiler used to write a `VirtualAlloc` for each of those,
!!! and VirtualAlloc answers whole pages: an eight-byte capture cell cost four
!!! kilobytes, and a self-hosted compile makes millions of them - the pages, and
!!! faulting them in, were half the run. The pool hands out slices of a megabyte
!!! block instead, so one of these costs the bytes it asks for.
!!!
!!! The size arrives in rcx and the block leaves in rax: the call site is an
!!! expression the compiler writes itself and the values are already in the
!!! registers the Windows x64 convention wants, which is the same shape the
!!! VirtualAlloc call had (the size went in rdx there, because the first three
!!! arguments are the address, the flags and the protection).
!!!
!!! The block is cleared before it is handed out. VirtualAlloc answered zeroed
!!! pages and the call sites are written for that: an array declaration whose
!!! initializer names fewer elements than the array holds leaves the rest at zero,
!!! and a struct return copies only the fields the struct has. A slice of a pool
!!! block holds whatever the object before it left there, so the same promise has
!!! to be kept here.
@void _alloc_small -> int bytes {
    !!! The bump is done here instead of through _malloc and _pool_take: those are
    !!! two calls with their arguments pushed on the stack, and they stood between
    !!! every capture cell, closure object and struct copy a program makes and the
    !!! pool. The rounding is a pair of shifts rather than the idiv `/ 16` was.
    int want = ((bytes + 15) >> 4) << 4;
    if want <= 0 {
        want = 16;
    }
    @char cur = _pool_cur;
    int left = _pool_left;
    if left < want {
        int block = _POOL_BLOCK;
        if block < want {
            block = want;
        }
        @void fresh = VirtualAlloc(null, (longlong)block, 12288, 4);
        if fresh == null {
            return null;
        }
        cur = (@char)fresh;
        left = block;
    }
    _pool_cur = cur + want;
    _pool_left = left - want;
    @char p = cur;
    int i = 0;
    while i + 8 <= bytes {
        @longlong w = (@longlong)(p + i);
        $w = 0;
        i = i + 8;
    }
    while i < bytes {
        p[i] = (char)0;
        i = i + 1;
    }
    return (@void)cur;
}

!!! A slice of a block is not given back on its own - the block is released when
!!! the process ends - so this does nothing. It is kept because every caller that
!!! frees a buffer reads the same, and because the A pair below is the one that
!!! hands _memory to the system allocator and takes it back.
void _unlink -> @void addr {
}

!!! The A pair is the same idea on the process heap, which the system allocator
!!! can hand back out. A block from one pair has to go back through the other.
bool _mallocA -> @void addr, int bytes {
    @void h = GetProcessHeap();
    @void p = HeapAlloc(h, 0, (longlong)bytes);
    $addr = p;
    return p != null;
}

void _unlinkA -> @void addr {
    @void h = GetProcessHeap();
    @void p = (@void)$addr;
    HeapFree(h, 0, p);
}

!~ ---------- strings ---------- ~!

!!! Copy `n` bytes from `src` to `dst`. Internal: `local` keeps it out of the
!!! export table, which holds only what the compiler calls.
!!!
!!! Eight bytes at a time, with the tail a byte at a time. The byte loop this used
!!! to be is the copy under every string join and every _str_concat, and a
!!! self-hosted compile copies megabytes through it.
local void _copy -> @char dst, @char src, int n {
    @char d = dst;
    @char s = src;
    int left = n;
    while left >= 8 {
        @longlong w = (@longlong)s;
        @longlong t = (@longlong)d;
        $t = $w;
        d = d + 8;
        s = s + 8;
        left = left - 8;
    }
    while left > 0 {
        $d = $s;
        d = d + 1;
        s = s + 1;
        left = left - 1;
    }
}


!!! A new string with `a` and `b` joined. The heap block is what the caller owns
!!! from then on, and _str_free gives it back.
str _str_concat -> str a, str b {
    int la = lstrlenA(a);
    int lb = lstrlenA(b);
    @void cell;
    _malloc(@cell, la + lb + 1);
    @char p = (@char)cell;
    _copy(p, (@char)a, la);
    _copy(p + la, (@char)b, lb);
    @char last = p + la + lb;
    $last = (char)0;
    return (str)cell;
}

!!! Content equality of two NUL-terminated strings. The compiler calls this for
!!! `str == str` and `str != str`; pointer equality is only an accident of
!!! interned literals. Two null string pointers are equal, a null is not equal
!!! to a non-null string.
int _str_eq -> str a, str b {
    if a == null {
        if b == null {
            return 1;
        }
        return 0;
    }
    if b == null {
        return 0;
    }
    @char pa = (@char)a;
    @char pb = (@char)b;
    while $pa == $pb {
        if $pa == (char)0 {
            return 1;
        }
        pa = pa + 1;
        pb = pb + 1;
    }
    return 0;
}

void _str_free -> str p {
    !!! A string is a slice of a block like every other allocation, so there is
    !!! nothing to give back here; see the heap above.
}

!!! One character of a string.
char _str_idx -> str s, int i {
    @char p = (@char)s;
    p = p + i;
    return $p;
}

!~ ---------- printing ---------- ~!

local void _write_text -> @void h, str s {
    @int written;
    WriteFile(h, s, lstrlenA(s), @written, null);
}

!!! The tag says what the value is: 0 int, 1 str, 2 float, 3 bool, 4 char, 15
!!! longlong. It is the type tag the compiler attaches to an `any` argument, so
!!! the value itself is one raw 8-byte slot that only the tag says how to read.
local void _out_value -> @void h, any v, int tag {
    str s = (str)v;
    if tag == 2 {
        @float fp = (@float)(@v);
        float f = $fp;
        s = (str)f;
    } else if tag == 3 {
        bool b = (bool)v;
        s = (str)b;
    } else if tag == 4 {
        char c = (char)v;
        @char ch = @c;
        @int written;
        WriteFile(h, (str)ch, 1, @written, null);
        end;
    } else if tag == 15 {
        longlong n = (longlong)v;
        s = (str)n;
    } else if tag == 0 {
        int i = (int)v;
        s = (str)i;
    }
    _write_text(h, s);
}

void _system_out -> any args {
    @void out = GetStdHandle(-11);
    @int ip = (@int)args;
    @longlong lp = (@longlong)args;
    int n = ip[-2];
    int i = 0;
    while i < n {
        longlong bits = lp[i * 2];
        int tag = ip[i * 4 + 2];
        _out_value(out, bits, tag);
        i = i + 1;
    }
}

!!! The process's standard output: what a tool prints goes to the output of the
!!! process itself, so a redirection or a pipe of the program carries it. It is
!!! its own export - and writes through the handle itself rather than calling
!!! _system_out - because the two are different promises: `system.out` is the
!!! output of the program, which the runtime is free to route elsewhere (a window
!!! runtime could capture it), while this one stays the standard output whatever
!!! happens to that. The value is formatted by the same helper, so a value printed
!!! either way reads the same.
void _system_std_out -> any args {
    @void out = GetStdHandle(-11);
    @int ip = (@int)args;
    @longlong lp = (@longlong)args;
    int n = ip[-2];
    int i = 0;
    while i < n {
        longlong bits = lp[i * 2];
        int tag = ip[i * 4 + 2];
        _out_value(out, bits, tag);
        i = i + 1;
    }
}

void _system_err -> any args {
    @void err = GetStdHandle(-12);
    @int ip = (@int)args;
    @longlong lp = (@longlong)args;
    int n = ip[-2];
    int i = 0;
    while i < n {
        longlong bits = lp[i * 2];
        int tag = ip[i * 4 + 2];
        _out_value(err, bits, tag);
        i = i + 1;
    }
}

!!! Print the prompt, then read one token. Space, tab, LF and CR end it; leading
!!! separators are skipped and the separator after the token is consumed.
str _system_in -> str prt {
    @void out = GetStdHandle(-11);
    _write_text(out, prt);
    @void in = GetStdHandle(-10);
    @void cell;
    _malloc(@cell, 512);
    @char p = (@char)cell;
    @char q = p;
    @int got;
    int n = 0;
    int done = 0;
    while done == 0 {
        int ok = ReadFile(in, (str)q, 1, @got, null);
        if ok == 0 {
            done = 1;
        } else {
            if (int)got <= 0 {
                done = 1;
            } else {
                int ch = (int)$q;
                if ch == 32 || ch == 9 || ch == 10 || ch == 13 {
                    if n > 0 {
                        done = 1;
                    }
                } else {
                    q = q + 1;
                    n = n + 1;
                    if n >= 511 {
                        done = 1;
                    }
                }
            }
        }
    }
    $q = (char)0;
    return (str)cell;
}

!~ ---------- console encoding ---------- ~!

!!! The code page that belongs to one `Encoding` index, in the order the kind in
!!! stdsrt lists them. The native runtime carried the same 94 entries as a table
!!! beside its code (blibobj.cpp, build_system_set_encoding), and this switch is
!!! that table written out. 0 means the index names no encoding, which sets
!!! nothing.
local int _encoding_page -> int index {
	switch (index) {

		!!! ---- CP1250 to CP1258 ----
		case 0: return 1250;
		case 1: return 1251;
		case 2: return 1252;
		case 3: return 1253;
		case 4: return 1254;
		case 5: return 1255;
		case 6: return 1256;
		case 7: return 1257;
		case 8: return 1258;

		!!! ---- CP936 to CP850 ----
		case 9: return 936;
		case 10: return 949;
		case 11: return 950;
		case 12: return 932;
		case 13: return 874;
		case 14: return 20866;
		case 15: return 21866;
		case 16: return 437;
		case 17: return 737;
		case 18: return 775;
		case 19: return 850;

		!!! ---- CP852 to CP869 ----
		case 20: return 852;
		case 21: return 855;
		case 22: return 857;
		case 23: return 858;
		case 24: return 860;
		case 25: return 861;
		case 26: return 862;
		case 27: return 863;
		case 28: return 864;
		case 29: return 865;
		case 30: return 866;
		case 31: return 869;

		!!! ---- UTF-8, UTF-16, UTF-32, UCS-2 ----
		case 32: return 65001;
		case 33: return 1200;
		case 34: return 1200;
		case 35: return 1201;
		case 36: return 12000;
		case 37: return 12000;
		case 38: return 12001;
		case 39: return 1200;

		!!! ---- ISO-8859-1 to ISO-8859-9 ----
		case 40: return 28591;
		case 41: return 28592;
		case 42: return 28593;
		case 43: return 28594;
		case 44: return 28595;
		case 45: return 28596;
		case 46: return 28597;
		case 47: return 28598;
		case 48: return 28599;

		!!! ---- ISO-8859-10 to ISO-8859-16 (there is no 12) ----
		case 49: return 28600;
		case 50: return 28601;
		case 51: return 28603;
		case 52: return 28604;
		case 53: return 28605;
		case 54: return 28606;

		!!! ---- CP10000 to CP10082 ----
		case 55: return 10000;
		case 56: return 10004;
		case 57: return 10006;
		case 58: return 10007;
		case 59: return 10010;
		case 60: return 10017;
		case 61: return 10029;
		case 62: return 10079;
		case 63: return 10081;
		case 64: return 10082;

		!!! ---- CP037 to CP880 ----
		case 65: return 37;
		case 66: return 273;
		case 67: return 277;
		case 68: return 278;
		case 69: return 280;
		case 70: return 284;
		case 71: return 285;
		case 72: return 297;
		case 73: return 420;
		case 74: return 423;
		case 75: return 424;
		case 76: return 500;
		case 77: return 871;
		case 78: return 875;
		case 79: return 880;

		!!! ---- CP905 to CP1047 ----
		case 80: return 905;
		case 81: return 924;
		case 82: return 1026;
		case 83: return 1047;

		!!! ---- CP1140 to CP1149 ----
		case 84: return 1140;
		case 85: return 1141;
		case 86: return 1142;
		case 87: return 1143;
		case 88: return 1144;
		case 89: return 1145;
		case 90: return 1146;
		case 91: return 1147;
		case 92: return 1148;
		case 93: return 1149;

		unmatch: return 0;
	}
	return 0;
}

!!! system.setEncoding: a console reads and writes in one code page, so both
!!! halves are given the same one. An index past the end of the list leaves the
!!! console as it was, which is what the native runtime did.
void _system_set_encoding -> int index {
	int page = _encoding_page(index);
	if page != 0 {
		SetConsoleCP(page);
		SetConsoleOutputCP(page);
	}
}

!~ ---------- unsigned values ---------- ~!

!!! The operations of a `utype T` value whose machine instruction is the signed
!!! one, so the compiler hands them to these instead: `/`, `%`, `>>` and the four
!!! order comparisons. A 32-bit unsigned value is widened first - a negative int is
!!! 2^32 more than it looks - and then the signed instruction does the unsigned
!!! thing. A 64-bit one cannot be widened, so the comparisons look at the sign bits
!!! and the division walks the bits one at a time.

!!! The 32-bit value as a 64-bit number: what the sign bit was hiding is added back.
longlong _uwiden -> int v {
	longlong x = (longlong)v;
	if x < 0 {
		x = x + 4294967296;
	}
	return x;
}

bool _ult -> int a, int b {
	return _uwiden(a) < _uwiden(b);
}

bool _ule -> int a, int b {
	return _uwiden(a) <= _uwiden(b);
}

bool _ugt -> int a, int b {
	return _uwiden(a) > _uwiden(b);
}

bool _uge -> int a, int b {
	return _uwiden(a) >= _uwiden(b);
}

int _udiv -> int a, int b {
	if b == 0 {
		return 0;
	}
	return (int)(_uwiden(a) / _uwiden(b));
}

int _umod -> int a, int b {
	if b == 0 {
		return 0;
	}
	return (int)(_uwiden(a) % _uwiden(b));
}

int _ushr -> int a, int n {
	longlong x = _uwiden(a);
	int i = 0;
	while i < n {
		x = x / 2;
		i = i + 1;
	}
	return (int)x;
}

!!! Two unsigned 64-bit values compare as their sign bits say: the negative one is
!!! the larger, and two of the same sign compare the signed way.
bool _ultl -> longlong a, longlong b {
	if a < 0 {
		if b < 0 {
			return a < b;
		}
		return false;
	}
	if b < 0 {
		return true;
	}
	return a < b;
}

bool _ulel -> longlong a, longlong b {
	if a < 0 {
		if b < 0 {
			return a <= b;
		}
		return false;
	}
	if b < 0 {
		return true;
	}
	return a <= b;
}

bool _ugtl -> longlong a, longlong b {
	return _ultl(b, a);
}

bool _ugel -> longlong a, longlong b {
	return _ulel(b, a);
}

!!! The quotient of two unsigned 64-bit values: the hardware instruction divides
!!! signed, so the bits are walked from the top instead.
longlong _udivl -> longlong a, longlong b {
	if b == 0 {
		return 0;
	}
	longlong one = 1;
	longlong q = 0;
	longlong r = 0;
	int i = 63;
	while i >= 0 {
		r = (r << 1) | ((a >> i) & 1);
		if _ugel(r, b) {
			r = r - b;
			q = q | (one << i);
		}
		i = i - 1;
	}
	return q;
}

!!! The _remainder of two unsigned 64-bit values, from the quotient.
longlong _umodl -> longlong a, longlong b {
	if b == 0 {
		return 0;
	}
	return a - _udivl(a, b) * b;
}

!!! A logical right shift: the bits shifted in are zeros, not a copy of the sign.
longlong _ushrl -> longlong a, longlong n {
	if n <= 0 {
		return a;
	}
	if n >= 64 {
		return 0;
	}
	longlong one = 1;
	longlong m = (one << (64 - n)) - 1;
	return (a >> n) & m;
}

!!! The decimal text of an unsigned value. A 32-bit one is its widened form; a
!!! 64-bit one is written a digit at a time, because `(str)` of a negative longlong
!!! spells the signed number.
str _ustr -> int v {
	return (str)_uwiden(v);
}

str _ustrl -> longlong v {
	if v >= 0 {
		return (str)v;
	}
	!!! The digits come out from the least significant one, so each is put in front
	!!! of what is already there. _str_concat is the join the `+` operator reaches,
	!!! called directly so the digit conversion buffer cannot be joined instead.
	str out = "";
	int digits = 0;
	while v != 0 {
		str d = (str)(int)_umodl(v, 10);
		out = _str_concat(d, out);
		v = _udivl(v, 10);
		digits = digits + 1;
	}
	if digits == 0 {
		return "0";
	}
	return out;
}

!~ ---------- a decimal text -> the double nearest to it ---------- ~!
!!!
!!! _atod reads a decimal the way the C library's strtod does: the double nearest
!!! to the number it names, a halfway case going to the even mantissa, and the
!!! infinity or the zero a value past what a double holds rounds to.
!!!
!!! Reading the digits into a double and scaling them by a power of ten lands a bit
!!! beside the answer as soon as the number has more significant digits than a
!!! double holds: the digits _round once and the scaling rounds again, and
!!! 1180591620717411303424.0 came out one step below the double it names. So the
!!! digits are kept as a whole number of their own - base 2^32 limbs, the least
!!! significant first - and the decimal exponent is taken apart into the two things
!!! it really is, because 10^E is 2^E * 5^E. A positive exponent multiplies that
!!! whole number by 5^E and shifts it by E bits, and nothing about that rounds. A
!!! negative one divides by 5 in steps, each step keeping its _remainder as the
!!! sticky bit, after enough guard bits are shifted in that the leading bits cannot
!!! move. Either way the answer is rounded from the exact whole number: 53 bits
!!! counted from the leading one, the bit beside them as the guard, and the sticky
!!! bit deciding a halfway case toward the even mantissa. The double itself is then
!!! `mantissa * 2^lsb`, one multiplication by a power of two, which is exact.
!!!
!!! The reader lives here, in the runtime, because the front end and the back end
!!! both read numbers and must not read one of them differently: p_float_value in
!!! the front end and pe_atof in the back end both ask for this.

!!! The length a whole-number helper left behind, and the sticky bit the value
!!! being read carries below its last limb.
int _bn;
int _atod_sticky;

!!! The limbs the reader works in: 256 of them, 8192 bits, which is past any
!!! decimal a literal can carry and still be a finite double (the digit count is
!!! held at 760, and 5^E is walked off by the exponent check before it is built).
int _atod_buf[256];

!!! ---- whole numbers ---- !!!

local void _bi_trim -> @int a, int n {
	while n > 0 && a[n - 1] == 0 {
		n = n - 1;
	}
	_bn = n;
}

!!! a *= k, for a k that fits in an int: 10 for a digit, 5 for a power of five.
local void _bi_mul -> @int a, int n, int k {
	longlong carry = 0;
	int i = 0;
	while i < n {
		longlong v = (longlong)((utype int)a[i] & UINT_MAX) * (longlong)k + carry;
		a[i] = (int)(v & UINT_MAX);
		carry = v >> 32;
		i = i + 1;
	}
	while carry > 0 {
		a[n] = (int)(carry & UINT_MAX);
		carry = carry >> 32;
		n = n + 1;
	}
	_bn = n;
}

!!! a += k, a digit at most.
local void _bi_add -> @int a, int n, int k {
	longlong carry = (longlong)k;
	int i = 0;
	while carry > 0 && i < n {
		longlong v = (longlong)((utype int)a[i] & UINT_MAX) + carry;
		a[i] = (int)(v & UINT_MAX);
		carry = v >> 32;
		i = i + 1;
	}
	while carry > 0 {
		a[n] = (int)(carry & UINT_MAX);
		carry = carry >> 32;
		n = n + 1;
	}
	_bn = n;
}

!!! a <<= bits.
local void _bi_shl -> @int a, int n, int bits {
	int words = bits / 32;
	int rem = bits - words * 32;
	if words > 0 {
		int i = n - 1;
		while i >= 0 {
			a[i + words] = a[i];
			i = i - 1;
		}
		i = 0;
		while i < words {
			a[i] = 0;
			i = i + 1;
		}
		n = n + words;
	}
	if rem > 0 {
		longlong carry = 0;
		int i = 0;
		while i < n {
			longlong v = ((longlong)((utype int)a[i] & UINT_MAX) << rem) | carry;
			a[i] = (int)(v & UINT_MAX);
			carry = v >> 32;
			i = i + 1;
		}
		if carry > 0 {
			a[n] = (int)carry;
			n = n + 1;
		}
	}
	_bn = n;
}

!!! a >>= bits, dropping what falls off the bottom: a caller that has to know about
!!! those bits asks _bi_any_below for them first. The bits walk from the top down,
!!! because the low bits of a limb are what the limb below it takes: shifting up
!!! needs the carry of the limb that was just done, shifting down the one after it.
local void _bi_shr -> @int a, int n, int bits {
	int words = bits / 32;
	int rem = bits - words * 32;
	if words > 0 {
		int i = 0;
		while i + words < n {
			a[i] = a[i + words];
			i = i + 1;
		}
		n = n - words;
	}
	if rem > 0 {
		longlong carry = 0;
		int i = n - 1;
		while i >= 0 {
			longlong v = (longlong)((utype int)a[i] & UINT_MAX);
			a[i] = (int)(((v >> rem) | carry) & UINT_MAX);
			carry = (v & ((1 << rem) - 1)) << (32 - rem);
			i = i - 1;
		}
	}
	if n < 1 {
		n = 1;
		a[0] = 0;
	}
	_bi_trim(a, n);
}

!!! a /= 5, answering the _remainder (0 to 4). The limbs are walked from the top so
!!! that what one of them leaves over becomes the top of the next.
local int _bi_div5 -> @int a, int n {
	longlong rem = 0;
	int i = n - 1;
	while i >= 0 {
		longlong v = (rem << 32) | (longlong)((utype int)a[i] & UINT_MAX);
		a[i] = (int)(v / 5);
		rem = v - (v / 5) * 5;
		i = i - 1;
	}
	_bi_trim(a, n);
	return (int)rem;
}

!!! How many bits the number takes.
local int _bi_bitlen -> @int a, int n {
	_bi_trim(a, n);
	n = _bn;
	if n == 0 {
		return 0;
	}
	utype int top = (utype int)a[n - 1];
	int bits = 0;
	while top != 0 {
		top = top >> 1;
		bits = bits + 1;
	}
	return (n - 1) * 32 + bits;
}

!!! Bit `bit` of the number, counting from the least significant one at 0.
local int _bi_getbit -> @int a, int n, int bit {
	int w = bit / 32;
	if w < 0 || w >= n {
		return 0;
	}
	if ((a[w] >> (bit - w * 32)) & 1) != 0 {
		return 1;
	}
	return 0;
}

!!! Whether any bit below `bit` is set.
local int _bi_any_below -> @int a, int n, int bit {
	int w = bit / 32;
	int r = bit - w * 32;
	int i = 0;
	while i < w && i < n {
		if a[i] != 0 {
			return 1;
		}
		i = i + 1;
	}
	if r > 0 && i < n {
		if (a[i] & ((1 << r) - 1)) != 0 {
			return 1;
		}
	}
	return 0;
}

!!! The number itself, for a number of three limbs at most.
local longlong _bi_to_ll -> @int a, int n {
	longlong v = 0;
	int i = n - 1;
	while i >= 0 {
		v = (v << 32) | (longlong)((utype int)a[i] & UINT_MAX);
		i = i - 1;
	}
	return v;
}

!!! ---- powers of two ---- !!!

!!! 2^e as a double. Halving down to 2^-1074 is exact, and past 2^1023 the value
!!! arrives as the infinity it has to be, which is what the rounding wants there.
local float _pow2 -> int e {
	float r = 1.0;
	int k = 0;
	if e >= 0 {
		while k < e {
			r = r * 2.0;
			k = k + 1;
		}
		return r;
	}
	while k < 0 - e {
		r = r / 2.0;
		k = k + 1;
	}
	return r;
}

!!! The double nearest to A * 2^k, with _atod_sticky saying whether the number
!!! being read carried anything below A. The leading bit of the value stands at
!!! 2^(k + bitlen - 1); a double keeps 53 bits down from there, or fewer when the
!!! value is so small that the last bit it can hold at all is 2^-1074.
local float _atod_round -> @int a, int n, int k {
	_bi_trim(a, n);
	n = _bn;
	int top = k + _bi_bitlen(a, n) - 1;
	int lsb = top - 52;
	if lsb < 0 - 1074 {
		lsb = 0 - 1074;
	}
	int shift = lsb - k;
	int guard = 0;
	int sticky = _atod_sticky;
	if shift > 0 {
		!!! The bit just under the kept run is the guard, and anything below that
		!!! is the sticky bit.
		guard = _bi_getbit(a, n, shift - 1);
		if _bi_any_below(a, n, shift - 1) != 0 {
			sticky = 1;
		}
		_bi_shr(a, n, shift);
		n = _bn;
	} else if shift < 0 {
		_bi_shl(a, n, 0 - shift);
		n = _bn;
	}
	longlong m = _bi_to_ll(a, n);
	!!! Round to the nearest, a halfway case to the even one. m is below 2^53 here.
	if guard != 0 {
		if sticky != 0 || (m & 1) != 0 {
			m = m + 1;
		}
	}
	return (float)m * _pow2(lsb);
}

!!! A zero that carries the sign it was given: -0.0 is what strtod answers for "-0",
!!! and the sign of a zero is what multiplying one by minus one turns over.
local float _neg_zero {
	float z = 0.0;
	float minus = 0.0 - 1.0;
	return z * minus;
}

!!! The double nearest to the decimal text, read the way strtod reads it.
float _atod -> str text {
	int ln = lstrlenA(text);
	@char cp = (@char)text;
	int i = 0;
	int neg = 0;
	if i < ln {
		char c = $cp;
		if c == '-' {
			neg = 1;
			cp = cp + 1;
			i = i + 1;
		} else if c == '+' {
			cp = cp + 1;
			i = i + 1;
		}
	}
	@int a = @_atod_buf;
	a[0] = 0;
	int an = 1;
	!!! How many digits were kept, where the point stands (e10 is the power of ten
	!!! of the last kept digit), and what the digits that did not fit leave behind:
	!!! they only matter as the sticky bit below the kept ones. Digits dropped from
	!!! the whole part make the number bigger by a power of ten and are counted in
	!!! `over`; ones dropped from the fraction make it smaller and are counted in
	!!! `fover`, so the two move the point opposite ways.
	int ndig = 0;
	int e10 = 0;
	int seen = 0;
	int over = 0;
	int fover = 0;
	int drop_sticky = 0;
	!!! The whole part.
	while i < ln && $cp >= '0' && $cp <= '9' {
		char c = $cp;
		if seen != 0 || c != '0' {
			seen = 1;
			if ndig < 760 {
				_bi_mul(a, an, 10);
				an = _bn;
				_bi_add(a, an, (int)c - 48);
				an = _bn;
				ndig = ndig + 1;
			} else {
				over = over + 1;
				if c != '0' {
					drop_sticky = 1;
				}
			}
		}
		cp = cp + 1;
		i = i + 1;
	}
	!!! The fraction.
	if i < ln && $cp == '.' {
		cp = cp + 1;
		i = i + 1;
		while i < ln && $cp >= '0' && $cp <= '9' {
			char c = $cp;
			if seen != 0 || c != '0' {
				seen = 1;
				if ndig < 760 {
					_bi_mul(a, an, 10);
					an = _bn;
					_bi_add(a, an, (int)c - 48);
					an = _bn;
					ndig = ndig + 1;
					e10 = e10 - 1;
				} else {
					fover = fover + 1;
					if c != '0' {
						drop_sticky = 1;
					}
				}
			} else {
				!!! A leading zero of the fraction: it puts no digit in the number,
				!!! but the point still moves past it.
				e10 = e10 - 1;
			}
			cp = cp + 1;
			i = i + 1;
		}
	}
	!!! The exponent.
	if i < ln && ($cp == 'e' || $cp == 'E') {
		cp = cp + 1;
		i = i + 1;
		int esign = 1;
		if i < ln && $cp == '-' {
			esign = 0 - 1;
			cp = cp + 1;
			i = i + 1;
		} else if i < ln && $cp == '+' {
			cp = cp + 1;
			i = i + 1;
		}
		int ex = 0;
		while i < ln && $cp >= '0' && $cp <= '9' {
			char c = $cp;
			if ex < 100000000 {
				ex = ex * 10 + ((int)c - 48);
			}
			cp = cp + 1;
			i = i + 1;
		}
		if esign < 0 {
			ex = 0 - ex;
		}
		e10 = e10 + ex;
	}
	e10 = e10 + over - fover;
	_bi_trim(a, an);
	an = _bn;
	if an == 0 {
		!!! No digits at all, or nothing but zeros.
		if neg != 0 {
			return _neg_zero();
		}
		return 0.0;
	}
	!!! The power of ten of the leading digit. Past 309 the value is past every
	!!! double and the answer is an infinity; at -325 and below it is below half of
	!!! the least double there is and the answer is a zero.
	int mag = ndig - 1 + e10;
	if mag >= 309 {
		float inf = _pow2(1024);
		if neg != 0 {
			return 0.0 - inf;
		}
		return inf;
	}
	if mag <= 0 - 325 {
		if neg != 0 {
			return _neg_zero();
		}
		return 0.0;
	}
	_atod_sticky = drop_sticky;
	float v = 0.0;
	if e10 >= 0 {
		!!! The value is D * 5^e10 * 2^e10, and D * 5^e10 is exact.
		int t = 0;
		while t < e10 {
			_bi_mul(a, an, 5);
			an = _bn;
			t = t + 1;
		}
		v = _atod_round(a, an, e10);
	} else {
		int n5 = 0 - e10;
		!!! Guard bits: 5^n5 is about 2^(2.32*n5), so shifting D up by that much and
		!!! then 72 bits more leaves the quotient about 72 bits long. Every division
		!!! by 5 can drop less than a unit of the bit it is working on, and each of
		!!! those units is smaller than the one before it by a factor of five, so
		!!! altogether they stay below a quarter of the quotient's last bit: the
		!!! leading bits are the exact quotient's, and any _remainder at all is the
		!!! sticky bit.
		int s = (int)(((longlong)n5 * 2321928) / 1000000) + 72 - _bi_bitlen(a, an);
		if s < 0 {
			s = 0;
		}
		_bi_shl(a, an, s);
		an = _bn;
		int t5 = 0;
		while t5 < n5 {
			if _bi_div5(a, an) != 0 {
				_atod_sticky = 1;
			}
			an = _bn;
			t5 = t5 + 1;
		}
		v = _atod_round(a, an, e10 - s);
	}
	if neg != 0 {
		v = 0.0 - v;
	}
	return v;
}
