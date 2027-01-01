!~
 ~  runtime/bmath.b: the math runtime, written in blang.
 ~
 ~  This was lib/bmath.lib, machine code that blibobj2.cpp emitted. `includes/bl/bmath`
 ~  reaches it through `__bcall`.
 ~
 ~  Build: blang.exe runtime/bmath.b '-CMP,--no-runtime' -system kernel32 -o bin/libbmath.dll
 ~  Nothing outside the language is used, so this DLL depends on nothing else.
 ~
 ~  Contract, from the native version:
 ~    _pow(float x, float y) -> float      x raised to y
 ~    _sqrt(float x) -> float              square root, NaN when x < 0
 ~    _cbrt(float x) -> float              cube root, NaN when x < 0
 ~    _amrt(float x, float y) -> float     the y-th root of x
 ~    _ceil(float x) -> int                up
 ~    _floor(float x) -> int               down
 ~    _round(float x) -> int               halves away from zero
 ~    _abs(float x) -> float
 ~    _mod(float x, float y) -> float      C _fmod, the sign follows x
 ~    _num(float x) -> int                 truncated toward zero
 ~    _prec(float x, int y) -> float       x rounded to y decimal places
 ~
 ~  The native library computed the powers and roots on the x87 unit with
 ~  fyl2x / f2xm1 / fscale, which the language cannot reach. The same values are
 ~  reached here with the two series below, ln and _exp_val, plus Newton for the
 ~  square root, and the whole powers are exact by squaring.
 ~
 ~  Every local below carries its function's initials. The front end keeps one
 ~  table of names for the whole file, so a plain `t` declared as float in one
 ~  function turns a later `int t` in another into a float, and the mismatches
 ~  that follow are reported in the second function. Unique names avoid it.
 ~
 ~  One native bug is deliberately not copied. Its `_ceil` jumped two bytes
 ~  instead of three to skip its own `inc rax`, landing inside that instruction
 ~  and running off into `_floor` whenever _trunc(x) >= x, which is every whole
 ~  number and every negative x. blibobj2.cpp carries the fix, and here the
 ~  function is simply correct.
 ~!

#to type=dll

local int DllMain {
    return 1;
}

!~ ---------- helpers ---------- ~!

!!! A quiet NaN, for the arguments the x87 unit used to reject.
local float _nan {
    float nz = 0.0;
    return nz / nz;
}

!!! A power of two by repeated doubling/halving. Defined early because `_exp`
!!! uses `_bm_inf` for overflow.
local float _bm_pow2 -> int e {
    float p2_r = 1.0;
    int p2_i = 0;
    if e >= 0 {
        while p2_i < e {
            p2_r = p2_r * 2.0;
            p2_i = p2_i + 1;
        }
    } else {
        while p2_i < 0 - e {
            p2_r = p2_r * 0.5;
            p2_i = p2_i + 1;
        }
    }
    return p2_r;
}

local float _bm_inf {
    return _bm_pow2(1024);
}

!!! Whether `x` holds a whole number, which is what makes an exact power
!!! possible.
local int _whole -> float x {
    float wf = (float)((int)x);
    if wf == x {
        return 1;
    }
    return 0;
}

!!! Natural logarithm: scale x into [1,2) by powers of two, then the _atanh
!!! series ln(t) = 2 * (z + z^3/3 + z^5/5 + ...) with z = (t-1)/(t+1).
local float _ln -> float x {
    if x != x {
        return x;
    }
    if x <= 0.0 {
        return _nan();
    }
    if x - x != 0.0 {
        return x;
    }
    int ln_k = 0;
    float ln_t = x;
    while ln_t >= 2.0 {
        ln_t = ln_t / 2.0;
        ln_k = ln_k + 1;
    }
    while ln_t < 1.0 {
        ln_t = ln_t * 2.0;
        ln_k = ln_k - 1;
    }
    float ln_z = (ln_t - 1.0) / (ln_t + 1.0);
    float ln_zz = ln_z * ln_z;
    float ln_sum = 0.0;
    float ln_term = ln_z;
    int ln_n = 1;
    while ln_n <= 41 {
        ln_sum = ln_sum + ln_term / (float)ln_n;
        ln_term = ln_term * ln_zz;
        ln_n = ln_n + 2;
    }
    return 2.0 * ln_sum + (float)ln_k * 0.6931471805599453;
}

!!! e raised to x: reduce x to a _remainder of at most half of ln 2, sum the
!!! Taylor series there, then scale by 2^k by squaring.
local float _exp -> float x {
    if x != x {
        return x;
    }
    if x > 709.782712893384 {
        return _bm_inf();
    }
    if x < 0.0 - 745.1332191019411 {
        return 0.0;
    }
    float ex_ln2 = 0.6931471805599453;
    float ex_half = 0.34657359027997264;
    int ex_k = 0;
    float ex_r = x;
    while ex_r > ex_half {
        ex_r = ex_r - ex_ln2;
        ex_k = ex_k + 1;
    }
    while ex_r < -ex_half {
        ex_r = ex_r + ex_ln2;
        ex_k = ex_k - 1;
    }
    float ex_term = 1.0;
    float ex_sum = 1.0;
    int ex_n = 1;
    while ex_n <= 20 {
        ex_term = ex_term * ex_r / (float)ex_n;
        ex_sum = ex_sum + ex_term;
        ex_n = ex_n + 1;
    }
    float ex_scale = 1.0;
    float ex_base = 2.0;
    int ex_e = ex_k;
    if ex_e < 0 {
        ex_e = -ex_e;
        ex_base = 0.5;
    }
    while ex_e > 0 {
        if (ex_e & 1) == 1 {
            ex_scale = ex_scale * ex_base;
        }
        ex_base = ex_base * ex_base;
        ex_e = ex_e >> 1;
    }
    return ex_sum * ex_scale;
}

!!! The power of ten that a number of decimal places stands for.
local float _pow10 -> int digits {
    float p10_s = 1.0;
    int p10_i = 0;
    if digits >= 0 {
        while p10_i < digits {
            p10_s = p10_s * 10.0;
            p10_i = p10_i + 1;
        }
    } else {
        while p10_i < -digits {
            p10_s = p10_s / 10.0;
            p10_i = p10_i + 1;
        }
    }
    return p10_s;
}

local int _bm_isfinite -> float x {
    float ifv_d = x - x;
    if ifv_d == 0.0 {
        return 1;
    }
    return 0;
}

local int _bm_isinf -> float x {
    if x != x {
        return 0;
    }
    float inv_d = x - x;
    if inv_d == 0.0 {
        return 0;
    }
    return 1;
}

local int _bm_isnan -> float x {
    if x != x {
        return 1;
    }
    return 0;
}

local float _bm_fabs -> float x {
    if x < 0.0 {
        return 0.0 - x;
    }
    return x;
}

local int _bm_signbit -> float x {
    if x < 0.0 {
        return 1;
    }
    if x > 0.0 {
        return 0;
    }
    if x == 0.0 {
        float sb_r = 1.0 / x;
        if sb_r < 0.0 {
            return 1;
        }
        return 0;
    }
    return 0;
}

local int _bm_isnormal -> float x {
    if _bm_isfinite(x) == 0 {
        return 0;
    }
    if x == 0.0 {
        return 0;
    }
    if _bm_fabs(x) >= _bm_pow2(-1022) {
        return 1;
    }
    return 0;
}

local int _bm_is_odd_int -> float y {
    if y < -2147483648.0 {
        return 0;
    }
    if y > 2147483647.0 {
        return 0;
    }
    int odd_i = (int)y;
    float odd_f = (float)odd_i;
    if odd_f != y {
        return 0;
    }
    if (odd_i & 1) != 0 {
        return 1;
    }
    return 0;
}

local float _bm_fmod -> float x, float y {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if _bm_isnan(y) == 1 {
        return y;
    }
    if y == 0.0 {
        return _nan();
    }
    if _bm_isinf(x) == 1 {
        return _nan();
    }
    if _bm_isinf(y) == 1 {
        return x;
    }
    float fm_ax = _bm_fabs(x);
    float fm_ay = _bm_fabs(y);
    if fm_ax < fm_ay {
        return x;
    }
    float fm_r = fm_ax;
    float fm_d = fm_ay;
    while fm_d <= fm_r / 2.0 {
        fm_d = fm_d * 2.0;
    }
    while fm_d >= fm_ay {
        if fm_r >= fm_d {
            fm_r = fm_r - fm_d;
        }
        fm_d = fm_d / 2.0;
    }
    if x < 0.0 {
        return 0.0 - fm_r;
    }
    return fm_r;
}

local float _bm_trunc -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if _bm_isfinite(x) == 0 {
        return x;
    }
    if x >= 4503599627370496.0 {
        return x;
    }
    if x <= 0.0 - 4503599627370496.0 {
        return x;
    }
    longlong tr_li = (longlong)x;
    return (float)tr_li;
}

local float _bm_ceil -> float x {
    float cef_t = _bm_trunc(x);
    if cef_t < x {
        return cef_t + 1.0;
    }
    return cef_t;
}

local float _bm_floor -> float x {
    float flf_t = _bm_trunc(x);
    if flf_t > x {
        return flf_t - 1.0;
    }
    return flf_t;
}

local float _bm_round -> float x {
    float rd_t = _bm_trunc(x);
    if x >= 0.0 {
        if x - rd_t >= 0.5 {
            return rd_t + 1.0;
        }
        return rd_t;
    }
    if rd_t - x >= 0.5 {
        return rd_t - 1.0;
    }
    return rd_t;
}

local float _bm_ldexp -> float x, int e {
    float ld_r = x;
    int ld_i = 0;
    if e > 4096 {
        return _bm_inf();
    }
    if e < -4096 {
        return 0.0;
    }
    if e >= 0 {
        while ld_i < e {
            ld_r = ld_r * 2.0;
            ld_i = ld_i + 1;
        }
    } else {
        while ld_i < 0 - e {
            ld_r = ld_r * 0.5;
            ld_i = ld_i + 1;
        }
    }
    return ld_r;
}

local float _bm_reduce_pi -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if _bm_isinf(x) == 1 {
        return _nan();
    }
    float rp_two = 6.2831853071795864769;
    float rp_pi = 3.14159265358979323846;
    float rp_r = _bm_fmod(x, rp_two);
    while rp_r > rp_pi {
        rp_r = rp_r - rp_two;
    }
    while rp_r < 0.0 - rp_pi {
        rp_r = rp_r + rp_two;
    }
    return rp_r;
}

local float _bm_sin -> float x {
    float sn_x = _bm_reduce_pi(x);
    float sn_x2 = sn_x * sn_x;
    float sn_term = sn_x;
    float sn_sum = sn_x;
    int sn_n = 1;
    while sn_n <= 24 {
        sn_term = 0.0 - sn_term * sn_x2 / (float)((2 * sn_n) * (2 * sn_n + 1));
        sn_sum = sn_sum + sn_term;
        sn_n = sn_n + 1;
    }
    return sn_sum;
}

local float _bm_cos -> float x {
    float cs_x = _bm_reduce_pi(x);
    float cs_x2 = cs_x * cs_x;
    float cs_term = 1.0;
    float cs_sum = 1.0;
    int cs_n = 1;
    while cs_n <= 24 {
        cs_term = 0.0 - cs_term * cs_x2 / (float)((2 * cs_n - 1) * (2 * cs_n));
        cs_sum = cs_sum + cs_term;
        cs_n = cs_n + 1;
    }
    return cs_sum;
}

local float _bm_atan -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    float at_x = x;
    int at_neg = 0;
    if at_x < 0.0 {
        at_neg = 1;
        at_x = 0.0 - at_x;
    }
    float at_off = 0.0;
    if at_x > 1.0 {
        at_x = 1.0 / at_x;
        at_off = 1.57079632679489661923;
    }
    if at_x > 0.41421356237309504880 {
        float at_t = (at_x - 1.0) / (at_x + 1.0);
        at_off = at_off + 0.78539816339744830962;
        at_x = at_t;
    }
    float at_x2 = at_x * at_x;
    float at_term = at_x;
    float at_sum = at_x;
    int at_n = 1;
    while at_n <= 32 {
        at_term = 0.0 - at_term * at_x2;
        at_sum = at_sum + at_term / (float)(2 * at_n + 1);
        at_n = at_n + 1;
    }
    float at_res = at_off + at_sum;
    if at_neg == 1 {
        return 0.0 - at_res;
    }
    return at_res;
}

local float _bm_log -> float x {
    return _ln(x);
}

!~ ---------- powers and roots ---------- ~!

float _pow -> float x, float y {
    if y == 0.0 {
        return 1.0;
    }
    if x != x || y != y {
        return _nan();
    }
    if x == 1.0 {
        return 1.0;
    }
    if y == 1.0 {
        return x;
    }
    if x == 0.0 {
        if y > 0.0 {
            return 0.0;
        }
        return _bm_inf();
    }
    float pw_x = x;
    int pw_neg = 0;
    if x < 0.0 {
        if y < -2147483648.0 || y > 2147483647.0 {
            return _nan();
        }
        int pw_chk = (int)y;
        float pw_chkf = (float)pw_chk;
        if pw_chkf != y {
            return _nan();
        }
        if (pw_chk & 1) != 0 {
            pw_neg = 1;
        }
        pw_x = 0.0 - x;
    }
    float pw_res = 0.0;
    if y >= -4096.0 && y <= 4096.0 {
        int pw_e = (int)y;
        float pw_f = (float)pw_e;
        if pw_f == y {
            float pw_base = pw_x;
            float pw_acc = 1.0;
            int pw_n = pw_e;
            if pw_n < 0 {
                pw_n = -pw_n;
            }
            while pw_n > 0 {
                if (pw_n & 1) == 1 {
                    pw_acc = pw_acc * pw_base;
                }
                pw_base = pw_base * pw_base;
                pw_n = pw_n >> 1;
            }
            if pw_e < 0 {
                pw_res = 1.0 / pw_acc;
            } else {
                pw_res = pw_acc;
            }
        } else {
            pw_res = _exp(y * _ln(pw_x));
        }
    } else {
        pw_res = _exp(y * _ln(pw_x));
    }
    if pw_neg == 1 {
        return 0.0 - pw_res;
    }
    return pw_res;
}

float _sqrt -> float x {
    if x != x {
        return x;
    }
    if x < 0.0 {
        return _nan();
    }
    if x == 0.0 {
        return 0.0;
    }
    if x - x != 0.0 {
        return x;
    }
    float sq_g = _exp(_ln(x) * 0.5);
    int sq_i = 0;
    while sq_i < 6 {
        sq_g = (sq_g + x / sq_g) / 2.0;
        sq_i = sq_i + 1;
    }
    return sq_g;
}

float _cbrt -> float x {
    if x != x {
        return x;
    }
    if x < 0.0 {
        return 0.0 - _cbrt(0.0 - x);
    }
    if x == 0.0 {
        return 0.0;
    }
    if x - x != 0.0 {
        return x;
    }
    !!! x^(1/3) from the series, then one Newton step to square the error away
    float cb_g = _exp(_ln(x) / 3.0);
    int cb_i = 0;
    while cb_i < 3 {
        float cb_g2 = cb_g * cb_g;
        cb_g = (2.0 * cb_g + x / cb_g2) / 3.0;
        cb_i = cb_i + 1;
    }
    return cb_g;
}

float _amrt -> float x, float y {
    if y == 0.0 {
        return _nan();
    }
    if x < 0.0 {
        if _bm_is_odd_int(y) == 1 {
            return 0.0 - _amrt(0.0 - x, y);
        }
        return _nan();
    }
    return _pow(x, 1.0 / y);
}

!~ ---------- rounding ---------- ~!

int _ceil -> float x {
    int ce_t = (int)x;
    float ce_f = (float)((ce_t));
    if ce_f < x {
        ce_t = ce_t + 1;
    }
    return ce_t;
}

int _floor -> float x {
    int fl_t = (int)x;
    float fl_f = (float)((fl_t));
    if fl_f > x {
        fl_t = fl_t - 1;
    }
    return fl_t;
}

int _round -> float x {
    if x >= 0.0 {
        return (int)(x + 0.5);
    }
    return (int)(x - 0.5);
}

int _num -> float x {
    return (int)x;
}

float _abs -> float x {
    if x < 0.0 {
        return -x;
    }
    return x;
}

float _mod -> float x, float y {
    return _bm_fmod(x, y);
}

float _prec -> float x, int digits {
    float pr_s = _pow10(digits);
    float pr_t = x * pr_s;
    return _bm_round(pr_t) / pr_s;
}

!~ ---------- classification and basic functions ---------- ~!

int _isnan -> float x {
    return _bm_isnan(x);
}

int _isinf -> float x {
    return _bm_isinf(x);
}

int _isfinite -> float x {
    return _bm_isfinite(x);
}

int _isnormal -> float x {
    return _bm_isnormal(x);
}

int _signbit -> float x {
    return _bm_signbit(x);
}

float _fabs -> float x {
    return _bm_fabs(x);
}

float _copysign -> float x, float y {
    float cp_mag = _bm_fabs(x);
    if _bm_isnan(y) == 1 {
        if _bm_signbit(y) == 1 {
            return 0.0 - cp_mag;
        }
        return cp_mag;
    }
    if y < 0.0 {
        return 0.0 - cp_mag;
    }
    return cp_mag;
}

float _fmod -> float x, float y {
    return _bm_fmod(x, y);
}

float _remainder -> float x, float y {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if _bm_isnan(y) == 1 {
        return y;
    }
    if y == 0.0 || _bm_isinf(x) == 1 {
        return _nan();
    }
    if _bm_isinf(y) == 1 {
        return x;
    }
    float rm_q = x / y;
    return x - _bm_round(rm_q) * y;
}

float _fmax -> float x, float y {
    if _bm_isnan(x) == 1 {
        return y;
    }
    if _bm_isnan(y) == 1 {
        return x;
    }
    if x > y {
        return x;
    }
    return y;
}

float _fmin -> float x, float y {
    if _bm_isnan(x) == 1 {
        return y;
    }
    if _bm_isnan(y) == 1 {
        return x;
    }
    if x < y {
        return x;
    }
    return y;
}

float _hypot -> float x, float y {
    float hy_ax = _bm_fabs(x);
    float hy_ay = _bm_fabs(y);
    if _bm_isinf(hy_ax) == 1 || _bm_isinf(hy_ay) == 1 {
        return _bm_inf();
    }
    if _bm_isnan(hy_ax) == 1 || _bm_isnan(hy_ay) == 1 {
        return _nan();
    }
    float hy_m = hy_ax;
    if hy_ay > hy_m {
        hy_m = hy_ay;
    }
    if hy_m == 0.0 {
        return 0.0;
    }
    float hy_rx = hy_ax / hy_m;
    float hy_ry = hy_ay / hy_m;
    return hy_m * _sqrt(hy_rx * hy_rx + hy_ry * hy_ry);
}

float _fma -> float x, float y, float z {
    return x * y + z;
}

float _ceil_f -> float x {
    return _bm_ceil(x);
}

float _floor_f -> float x {
    return _bm_floor(x);
}

float _round_f -> float x {
    return _bm_round(x);
}

float _trunc -> float x {
    return _bm_trunc(x);
}

float _nearbyint -> float x {
    return _bm_round(x);
}

!~ ---------- exponential and logarithmic functions ---------- ~!

float _exp_val -> float x {
    return _exp(x);
}

float _exp2 -> float x {
    return _exp(x * 0.6931471805599453);
}

float _expm1 -> float x {
    return _exp(x) - 1.0;
}

float _log -> float x {
    return _ln(x);
}

float _log2 -> float x {
    return _ln(x) / 0.6931471805599453;
}

float _log10 -> float x {
    return _ln(x) / 2.30258509299404568402;
}

float _log1p -> float x {
    if x == 0.0 - 1.0 {
        return 0.0 - _bm_inf();
    }
    return _ln(1.0 + x);
}

float _ldexp -> float x, int e {
    return _bm_ldexp(x, e);
}

float _scalbn -> float x, int e {
    return _bm_ldexp(x, e);
}

float _frexp -> float x, @int e {
    if x == 0.0 || _bm_isfinite(x) == 0 {
        $e = 0;
        return x;
    }
    float fre_x = x;
    int fre_e = 0;
    while _bm_fabs(fre_x) >= 1.0 {
        fre_x = fre_x / 2.0;
        fre_e = fre_e + 1;
    }
    while _bm_fabs(fre_x) < 0.5 {
        fre_x = fre_x * 2.0;
        fre_e = fre_e - 1;
    }
    $e = fre_e;
    return fre_x;
}

float _modf -> float x, @float ipart {
    if _bm_isinf(x) == 1 {
        $ipart = x;
        return 0.0;
    }
    if _bm_isnan(x) == 1 {
        $ipart = x;
        return x;
    }
    float modf_t = _bm_trunc(x);
    $ipart = modf_t;
    return x - modf_t;
}

!~ ---------- trigonometric and hyperbolic functions ---------- ~!

float _sin -> float x {
    return _bm_sin(x);
}

float _cos -> float x {
    return _bm_cos(x);
}

float _tan -> float x {
    float tn_s = _bm_sin(x);
    float tn_c = _bm_cos(x);
    return tn_s / tn_c;
}

float _asin -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if x > 1.0 || x < 0.0 - 1.0 {
        return _nan();
    }
    if x == 1.0 {
        return 1.57079632679489661923;
    }
    if x == 0.0 - 1.0 {
        return 0.0 - 1.57079632679489661923;
    }
    float as_d = 1.0 - x * x;
    return _bm_atan(x / _sqrt(as_d));
}

float _acos -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if x > 1.0 || x < 0.0 - 1.0 {
        return _nan();
    }
    return 1.57079632679489661923 - _asin(x);
}

float _atan -> float x {
    return _bm_atan(x);
}

float _atan2 -> float y, float x {
    if _bm_isnan(y) == 1 || _bm_isnan(x) == 1 {
        return _nan();
    }
    if x > 0.0 {
        return _bm_atan(y / x);
    }
    if x < 0.0 {
        if y >= 0.0 {
            return _bm_atan(y / x) + 3.14159265358979323846;
        }
        return _bm_atan(y / x) - 3.14159265358979323846;
    }
    if y > 0.0 {
        return 1.57079632679489661923;
    }
    if y < 0.0 {
        return 0.0 - 1.57079632679489661923;
    }
    return 0.0;
}

float _sinh -> float x {
    if x == 0.0 {
        return x;
    }
    return (_exp(x) - _exp(0.0 - x)) / 2.0;
}

float _cosh -> float x {
    return (_exp(x) + _exp(0.0 - x)) / 2.0;
}

float _tanh -> float x {
    if x > 20.0 {
        return 1.0;
    }
    if x < 0.0 - 20.0 {
        return 0.0 - 1.0;
    }
    return _sinh(x) / _cosh(x);
}

float _asinh -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if x < 0.0 {
        return 0.0 - _asinh(0.0 - x);
    }
    if x > _pow10(150) {
        return _ln(x) + 0.6931471805599453;
    }
    return _ln(x + _sqrt(x * x + 1.0));
}

float _acosh -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if x < 1.0 {
        return _nan();
    }
    if x > _pow10(150) {
        return _ln(x) + 0.6931471805599453;
    }
    return _ln(x + _sqrt(x * x - 1.0));
}

float _atanh -> float x {
    if _bm_isnan(x) == 1 {
        return x;
    }
    if x > 1.0 || x < 0.0 - 1.0 {
        return _nan();
    }
    if x == 1.0 {
        return _bm_inf();
    }
    if x == 0.0 - 1.0 {
        return 0.0 - _bm_inf();
    }
    return 0.5 * _ln((1.0 + x) / (1.0 - x));
}
