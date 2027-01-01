!~
 ~  runtime/bprintf.b: the printf runtime, written in blang.
 ~
 ~  This was lib/bprintf.lib, machine code that blibobj4.cpp emitted. `printf`
 ~  parses the format string here and calls the matching typed `_printf_*` piece.
 ~
 ~  Build: blang.exe runtime/bprintf.b '-CMP,--no-runtime' -system kernel32 -o bin/libbprintf.dll
 ~  Nothing from the other runtime is used here: every piece is written with
 ~  WriteFile, and a number becomes text through the conversion the compiler emits
 ~  into this image itself. That keeps this DLL dependent on nothing but kernel32.
 ~
 ~  Contract, from the native version:
 ~    _printf_s(str)               a NUL-terminated string
 ~    _printf_n(str, off, n)       n bytes of it from off (the literal runs)
 ~    _printf_d(int)               a decimal integer
 ~    _printf_l(longlong)          a decimal 64-bit integer
 ~    _printf_c(char)              one character
 ~    _printf_f(float, prec)       `prec` digits after the point
 ~    _printf_p(@void, prec)       "0x" and `prec` uppercase hex digits
 ~    printf(str, ...)             parse the format and dispatch to the pieces
 ~!

#to type=dll

local int DllMain {
    return 1;
}

!~ ---------- writing ---------- ~!

!!! `n` bytes of `s`, with no terminator needed: WriteFile takes the length.
local void _put -> str s, int n {
    @void out = GetStdHandle(-11);
    @int written;
    WriteFile(out, s, n, @written, null);
}

local void _puts -> str s {
    _put(s, lstrlenA(s));
}

!!! One character, taken from the byte the value sits in.
local void _putc -> char c {
    @char p = @c;
    _put((str)p, 1);
}

local void _put_hex_digit -> int nib {
    int code = nib + 48;
    if nib > 9 {
        code = nib + 55;
    }
    _putc((char)code);
}

!~ ---------- typed output pieces ---------- ~!
!~ Each value arrives as an `any` slot. `(str)`/`(int)`/`(char)` on an `any`
!~ reinterpret that slot, which is what the native code did by reading it as
!~ whatever the verb said. ~!

void _printf_s -> any s {
    _puts((str)s);
}

void _printf_n -> any s, int off, int n {
    @char p = (@char)(str)s;
    _put((str)(p + off), n);
}

void _printf_c -> any c {
    _putc((char)c);
}

void _printf_d -> any n {
    _puts((str)(int)n);
}

!!! The 64-bit decimal: `%l`, and the C spellings `%ld` / `%lld` reach it too.
!!! `%d` stays the 32-bit one, so a format written for an int keeps printing the
!!! int it was written for.
void _printf_l -> any n {
    _puts((str)(longlong)n);
}

!~ ---------- the unsigned verbs %u, %lu and %llu ---------- ~!
!~ A negative slot is the value 2^32 (or 2^64) more than it looks, which is what
!~ the unsigned verb prints. The division the hardware does is the signed one, so
!~ the 64-bit quotient is walked out bit by bit; the same routine lives in the
!~ runtime, which this DLL cannot call: a runtime DLL is built with no runtime
!~ behind it. ~!

local bool _uge64 -> longlong a, longlong b {
    if a < 0 {
        if b < 0 {
            return a >= b;
        }
        return true;
    }
    if b < 0 {
        return false;
    }
    return a >= b;
}

local longlong _udiv64 -> longlong a, longlong b {
    if b == 0 {
        return 0;
    }
    longlong one = 1;
    longlong q = 0;
    longlong r = 0;
    int i = 63;
    while i >= 0 {
        r = (r << 1) | ((a >> i) & 1);
        if _uge64(r, b) {
            r = r - b;
            q = q | (one << i);
        }
        i = i - 1;
    }
    return q;
}

local int _umod64 -> longlong v, int d {
    return (int)(v - _udiv64(v, d) * d);
}

!!! One unsigned decimal, most significant digit first: every digit but the last
!!! is written by the call that divided once more.
local void _put_unsigned -> longlong v {
    if _uge64(v, 10) {
        _put_unsigned(_udiv64(v, 10));
    }
    _putc((char)(_umod64(v, 10) + 48));
}

!!! `%u`: a 32-bit slot read as unsigned.
void _printf_u -> any n {
    longlong v = (longlong)(int)n;
    if v < 0 {
        v = v + 4294967296;
    }
    _put_unsigned(v);
}

!!! `%lu` / `%llu`: a 64-bit slot read as unsigned.
void _printf_ul -> any n {
    _put_unsigned((longlong)n);
}

void _printf_f -> float v, int prec {
    float f = v;
    if f < 0.0 {
        _puts("-");
        f = 0.0 - f;
    }
    int scale = 1;
    int i = 0;
    while i < prec {
        scale = scale * 10;
        i = i + 1;
    }
    !!! Rounding at the last wanted digit, then splitting the scaled value is
    !!! what gives exactly `prec` digits after the point.
    float scaled = f * (float)scale + 0.5;
    int all = (int)scaled;
    int whole = all / scale;
    int frac = all - whole * scale;
    _puts((str)whole);
    if prec > 0 {
        _puts(".");
        int div = scale / 10;
        i = 0;
        while i < prec {
            int d = frac / div;
            frac = frac - d * div;
            div = div / 10;
            _putc((char)(d + 48));
            i = i + 1;
        }
    }
}

void _printf_p -> any p, int prec {
    _puts("0x");
    !!! The pointer value read as two halves. `(int)p` reinterprets, it does not
    !!! touch memory, and storing it in an int keeps its low 32 bits; shifting it
    !!! is a 64-bit shift, so the high half comes out of the same value.
    int low = (int)p;
    int high = ((int)p) >> 32;
    int i = prec - 1;
    while i >= 0 {
        int nib = 0;
        if i < 8 {
            nib = (low >> (i * 4)) & 15;
        } else {
            nib = (high >> ((i - 8) * 4)) & 15;
        }
        _put_hex_digit(nib);
        i = i - 1;
    }
}

!!! Parse a printf format string and dispatch each conversion to its typed writer.
!!! The variadic pack is the ordinary B `any` slot array; strings and signed
!!! integers already have useful raw layouts, while a float is loaded from its
!!! raw slot through a pointer so it keeps the IEEE bits the caller passed.
void printf -> str fmt, any args... {
    int p = 0;
    int ai = 0;
    int lit_start = 0;
    bool in_lit = false;
    while fmt[p] != (char)0 {
        if fmt[p] == '%' {
            if in_lit {
                _printf_n(fmt, lit_start, p - lit_start);
                in_lit = false;
            }
            if fmt[p + 1] == '%' {
                _printf_n(fmt, p, 1);
                p = p + 2;
            } else {
                char spec = fmt[p + 1];
                p = p + 2;
                int prec = 6;
                if spec == 'p' {
                    prec = 16;
                }
                if (spec == 'f' || spec == 'p') && fmt[p] == '.' {
                    p = p + 1;
                    prec = 0;
                    while fmt[p] >= '0' && fmt[p] <= '9' {
                        prec = prec * 10 + ((int)fmt[p] - 48);
                        p = p + 1;
                    }
                }
                if spec == 'd' {
                    _printf_d(args[ai]);
                    ai = ai + 1;
                } else if spec == 'u' {
                    _printf_u(args[ai]);
                    ai = ai + 1;
                } else if spec == 'l' {
                    bool is_unsigned = false;
                    if fmt[p] == 'u' {
                        is_unsigned = true;
                    }
                    while fmt[p] == 'l' {
                        if fmt[p + 1] == 'u' {
                            is_unsigned = true;
                        }
                        p = p + 1;
                    }
                    if is_unsigned {
                        _printf_ul(args[ai]);
                    } else {
                        _printf_l(args[ai]);
                    }
                    ai = ai + 1;
                    while fmt[p] == 'l' || fmt[p] == 'd' || fmt[p] == 'u' {
                        p = p + 1;
                    }
                } else if spec == 's' {
                    _printf_s(args[ai]);
                    ai = ai + 1;
                } else if spec == 'c' {
                    _printf_c(args[ai]);
                    ai = ai + 1;
                } else if spec == 'b' {
                    if (int)args[ai] == 0 {
                        _printf_s("false");
                    } else {
                        _printf_s("true");
                    }
                    ai = ai + 1;
                } else if spec == 'f' {
                    any cell = args[ai];
                    @float fp = (@float)@cell;
                    _printf_f(fp[0], prec);
                    ai = ai + 1;
                } else if spec == 'p' {
                    _printf_p(args[ai], prec);
                    ai = ai + 1;
                }
            }
        } else {
            if !in_lit {
                in_lit = true;
                lit_start = p;
            }
            p = p + 1;
        }
    }
    if in_lit {
        _printf_n(fmt, lit_start, p - lit_start);
    }
}
