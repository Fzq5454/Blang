# The b Language — Syntax Reference

The syntax of the **b** language: source text, declarations, statements and
expressions, as a language. It says nothing about the compiler, its flags, its
intermediate `.r` text or its metadata files — those are toolchain matters.

A program is one file plus the files it pulls in with `#head` / `#import`. Execution
starts at `int main { ... }`, and the value `main` returns is the process exit code.

This reference describes the syntax implemented by `blang` 0.8.0. Current
implementation limits are marked as such rather than presented as intended
semantics.

---

## 1. Source text and comments

* A source file is UTF-8 text; statements are laid out over lines.
* A **block comment** is `!~ ... ~!` and may span lines.
* A **line comment** is `!!!` and runs to the end of the line.
* Comments are removed by the preprocessing: they never reach the grammar, and the
  line they were written on is kept.

```blang
!~ A block comment
   over two lines. ~!
!!! A line comment.
```

---

## 2. Lexical elements

**Identifiers**: a letter or `_`, then letters, digits or `_`.

**Keywords** (reserved):

```
int str float bool char longlong        true false null any void func type
kind size count
if else elif while repeat do switch case unmatch
skip continue return end back
try exception throw
local stub reload operator               ref const static utype
package use attribute rule introduce      TYPENAME TEMPLATE ARGS
rcode asm etc
```

Anything else — `public`, `private`, `protected`, `self`, `super`, `init`,
`destruct`, `is`, `main`, the names of the standard headers — is an ordinary
identifier that means something only where the grammar gives it that meaning.

**Integer literals**: decimal (`42`) and hexadecimal (`0x2A`); a leading `-` is the
operator, not part of the literal. A constant that does not fit in 32 bits is a
64-bit one.

**Float literals**: `1.5`, `0.25`, `3.0`. The digits are read as the `float` nearest to
the decimal they spell - halves to the even mantissa - however many digits stand in it,
and the point is the only place the point may be written: an exponent such as `1.0e19`
is not part of the syntax. `0.0000001` is the `float` nearest to one ten-millionth.

**Character literals**: `'a'`, `'\n'`, `'\\'`, `'\''`.

**String literals**: `"text"`, `"line\n"`, `"\""`. The escapes are `\n`, `\t`, `\r`,
`\\`, `\"`, `\'`, `\0`, a hexadecimal byte as `\xHH`, and an octal byte as one to
three octal digits (`\033` is the escape character, `\101` is `A`). A Unicode
code point written as exactly four hexadecimal digits follows `\uXXXX` (for
example `\u65f6` is `时`); a UTF-16 surrogate pair is decoded as one code point
outside the BMP. A string is a block of bytes, `str`, so any byte may be written.

**Boolean and null literals**: `true`, `false`, `null`.

**Operators and punctuation**

```
+  -  *  /  %                 arithmetic
++ --                         increment, decrement (prefix and postfix)
== != < <= > >=               comparison
&& || !                       logical
& | ^ ~ << >>                 bitwise
=                             assignment (an expression, see §11)
? :                           conditional
.                             member access, and the owner in `Type.method`
::                            package member
( )                           grouping, calls, casts, lambda parameter list
[ ]                           indexing, and a lambda parameter list
{ }                           blocks, type bodies, initialiser lists
@ $                           "pointer to", "the object this pointer names"
->                            the parameter list of a declaration
=>                            the immediate call of a lambda
...                           a template pack
; ,                           statement end, separator
```

There are **no compound assignments**: `+=`, `-=`, `<<=` and the like are not part of
the language (`a = a + 1` is how that is written). They are still *tokenised*, so the
compiler can point at the operator and go on checking the rest of the file.

**Precedence**, loosest first:

| Level | Operators |
| --- | --- |
| 1 | `\|\|` |
| 2 | `&&` |
| 3 | `\|` |
| 4 | `^` |
| 5 | `&` |
| 6 | `==` `!=` `<` `>` `<=` `>=` |
| 7 | `+` `-` |
| 8 | `<<` `>>` |
| 9 | `*` `/` `%` |
| 10 | unary `!` `~` |

All six comparisons share one level, and `+`/`-` bind tighter than the shifts. `? :`
and `=` sit below the levels above.

**Member and method names may not be keywords**: a field called `size`, a method
called `count`, a type member named `back` are all rejected, because those words are
operators.

---

## 3. Preprocessor directives

A directive stands at the beginning of a line (`#to` may also stand, indented, inside
a body). A directive is consumed by the preprocessing: it leaves its line empty in the
preprocessed text and nothing in the program. A word after the `#` that is not one of
the directives below is an error, and the nearest directive is named with it, because a
typo used to reach the parser as a stray `#` and be reported three messages away from the
mistake:

```
crash.b:1:1: error: unknown preprocessor directive '#haed' (did you mean '#head'?)
```

| Directive | Meaning |
| --- | --- |
| `#head "name"` | pull in a standard header: `stdsrt`, `long`, `vector`, `fileio`, `bprintf`, `bmath`, `bwin`, `bstr`, ... |
| `#import [*a, *b]` | take the named blocks other files published | 
| `#export *name` ... `#export *name` | publish the lines between the two directives under `name`; `#export name` on a line of its own publishes that one line |
| `#once` | the file is read the first time only |
| `#if <expr>` / `#ifdef NAME` / `#ifndef NAME` / `#elif` / `#else` / `#endif` | conditional compilation |
| `#replace FROM TO` | a textual macro: every whole `FROM` becomes `TO` |
| `#def NAME` | define `NAME` with no replacement text, for `defined(NAME)` checks |
| `#var NAME` | declare a compile-time variable, an integer, starting at 0 (§3.1) |
| `#var_set NAME <expr>` | store the value of the whole rest of the line in a compile-time variable (§3.1) |
| `#repeat_when <expr>` ... `#end_repeat` | repeat the body while `<expr>` is non-zero (§3.1) |
| `#gen` ... `#end_gen` | copy the body out verbatim, replacing only the markers (§3.1) |
| `#require <version>` | the compiler version this source needs: `0.8`, `0.8.0` or the packed number (`800`); an older compiler reports an error |
| `#newline` and `"#newline"` | a line break where one cannot be written (a line of its own, or inside a line); `##newline` is the escape for the word itself |
| `#error "msg"` | report an error |
| `#warning "msg"` | report a warning and continue |
| `#to <flags>` | flags handed to the step that turns the program into an executable, for example `#to type=dll` |

`#if` takes an integer expression made of decimal or hexadecimal literals,
parentheses, unary `! ~ - +`, arithmetic `* / %` and `+ -`, shifts `<< >>`,
comparisons `< <= > >= == !=`, bitwise `& ^ |`, and logical `&& ||`. `&&` and
`||` short-circuit, so `defined(NAME) && NAME == 7` is safe when `NAME` is not
defined. The complete set of condition forms beyond plain integer arithmetic is:

| Form | Result |
| --- | --- |
| `defined(NAME)` | 1 when `NAME` was given with `-D`, a `#replace` macro, or a `#def` name, otherwise 0 |
| `built_in(NAME)` | the integer value of a compiler/target condition listed below |
| `linked(name)` | 1 when the named DLL is linked by this compile |
| `str_eq(A, B)` / `str_ne(A, B)` | 1/0 from comparing two texts; each side is a string literal, a `-D` value, a `#replace` body or a name holding one |

`defined(NAME)` does not test compiler facts: `defined(ARCH_X64)` is diagnosed;
write `built_in(ARCH_X64)`. `#ifdef` and `#ifndef` name a macro as well, not a
built-in condition. The built-in condition names are:

| Category | Names |
| --- | --- |
| Compiler and version | `COMPILER_BLANG`, `COMPILER_VERSION`, `COMPILER_VERSION_MAJOR`, `COMPILER_VERSION_MINOR`, `COMPILER_VERSION_PATCH` |
| Requested build mode | `DEBUG`, `META_MODE`, `PREPROCESS_ONLY`, `EMIT_R`, `RUNTIME_STATIC`, `DLLS_STATIC`, `OUT_DLL`, `SUBSYSTEM_GUI`, `SUBSYSTEM_CUI` |
| Target | `ARCH_X64`, `ARCH_X86`, `ARCH_ARM64`, `PTR_SIZE`, `ENDIAN_LITTLE`, `ENDIAN_BIG`, `OS_WINDOWS`, `ABI_WIN64` |

`COMPILER_VERSION` is packed as `major * 10000 + minor * 100 + patch`; for the
current `blang` 0.8.0 it is 800. Run `blang.exe --builtins` to see the complete
table with the values for the current command line.

There is no `#elifdef` or `#elifndef` directive in this implementation. Write
`#elif defined(NAME)` or `#elif !defined(NAME)` instead.

`#require` asks for a compiler at least as new as the version it names, so a source
that uses a feature of a later version says so and is not read by an older one. It
stands inside the conditional family: a `#require` in a branch that was not taken is
never looked at.

```blang
#head "stdsrt"
#if built_in(PTR_SIZE) == 8
#head "long"
#endif
#replace MAXN 64
#replace TRACE system.out("trace\n")
#to type=dll
```

`#replace` has no parameters: it is a whole-word textual substitution over the file.
A source that wants a line of its own written by a macro uses `"#newline"`. The name is
replaced where it stands, and the text it is replaced by is not read for further names,
so a macro is not written in terms of another. The standard header `limits` is written
entirely in them: `#head "limits"` gives `INT_MAX`, `INT_MIN` and the like (§14).

### 3.1 Compile-time variables and code generation

`#replace` writes the same text every time it is used. The five directives below write
*different* text on each pass: a variable holds one integer, a loop repeats a body while
a condition holds, and `#gen` copies its body out with the markers replaced. They are
how a source that needs ten similar functions writes them once.

```
#var NAME                     declare NAME, an integer, value 0
#var_set NAME <expr>          NAME = the value of the rest of the line
#repeat_when <expr>           the body repeats WHILE <expr> is non-zero
#end_repeat                   end of that body
#gen ... #end_gen             the body is copied out, markers replaced
```

A variable is an integer and nothing else. It lives for one compilation and is shared by
the whole file, including everything the file pulls in with `#head`: a name declared in
one file is not the next file's. Declaring a name that already exists sets it back to 0.

`#var_set` and `#repeat_when` read the **whole rest of the line** as one constant
expression, so spaces are free. The expression language is small and integer-only:

| Form | Meaning |
| --- | --- |
| `123`, `0x7F` | a decimal or hexadecimal literal |
| `NAME` | the value of a compile-time variable |
| `getVar(NAME)` | the same, written out: it is what makes the read obvious inside a longer expression |
| `( )` | grouping |
| `! - +` | unary, right to left |
| `* / %` | left to right; `/` and `%` by zero are reported |
| `+ -` | left to right |
| `< <= > >= == !=` | comparison, result 0 or 1 |
| `&&` / `\|\|` | logical, no short-circuit, result 0 or 1 |

The whole line has to be the expression: text left over after it is an error, so a
mistyped directive cannot quietly evaluate to something.

`#gen` writes its body out **byte for byte** - braces, quotes, format strings,
indentation and blank lines included - and replaces only what stands between two markers:

| Marker | Meaning |
| --- | --- |
| `%expr%` | the value of `expr`; **no spaces** inside the markers |
| `%~ expr ~%` | the same, with spaces allowed |
| `%%` | one literal percent sign |

Everything else is left alone, which is why a generated format string is written with
`%%` where a percent sign is wanted, exactly as `printf` wants it. Text written on the
`#gen` line itself is the first line of the template, so the opening line of a generated
block does not need a line of its own. Only what stands between markers is ever read:
`int`, `{`, `}`, `"..."` and `!~ ... ~!` are copied, not interpreted, so a body that
generates code with comments in it needs no escaping.

```blang
#head "stdsrt"

#var a
#var_set a 1
#repeat_when a <= 10
    #gen int get_%a% {
        return %a%;
    }
    #end_gen
    #var_set a getVar(a) + 1
#end_repeat

int main {
    system.out(get_1());
    return 0;
}
```

The source above declares ten functions, `get_1` to `get_10`, each returning its own
number, and prints `1`. `#repeat_when` is tested before the body is read the first time,
so `a <= 10` with `a` starting at 1 gives ten passes and not eleven; a condition that is
false at the start reads the body zero times.

A marker inside `#gen` is a compile-time expression, so a name that was never declared is
reported rather than copied through:

```
test.b:4:6: error: unknown compile-time variable 'zz'
```

The C++ compiler prefixes the same message with its column and length - `4:1:8: ...` -
the way every diagnostic of the two carries `line:col[:len]:`.

Errors of the four directives, in the shape every preprocessor error has:

| Situation | Message |
| --- | --- |
| no closing line | `#repeat_when has no #end_repeat`, `#gen has no #end_gen` |
| a closing line with no opening one | `#end_repeat without #repeat_when`, `#end_gen without #gen` |
| no expression where one is needed | `#var_set needs a value`, `#repeat_when needs a condition`, `#var needs a variable name` |
| a marker that is not an expression | `in #gen: unknown compile-time variable 'zz'`, `in #gen: expected a value` |
| spaces between two `%` | `'a + 1' has spaces: write %~a + 1~%, or '%%' for a literal percent` |
| a marker left open | `unclosed '%~' in #gen`, `unclosed '%' in #gen: a literal percent is written '%%'` |
| a loop that never ends | `#repeat_when has gone round 100000 times: the condition never becomes false` |

A diagnostic inside generated code points at the template line it came from, not at the
line number of the expanded text, so the caret lands on the `#gen` body the compiler was
reading.

Both compilers read these directives: `frontend/preprocessor.h` in the C++ one and
`bootstrap/frontend/preprocessor.b` with `bootstrap/frontend/ppgen.b` in the one written
in blang. A source that uses them builds the same way under either.

---

## 4. Types

**Builtin types**

| Type | Meaning |
| --- | --- |
| `int` | 32-bit signed |
| `longlong` | 64-bit signed |
| `float` | floating point |
| `char` | one byte |
| `bool` | a truth value |
| `str` | a block of bytes |
| `void` | no value |
| `any` | a value whose type is only known at run time |
| `func` | a function value, a closure (§6, §11) |

**Pointers**: `@T` is a pointer to `T` — `@int`, `@char`, `@void`, `@Point`. `@char`
over a block of bytes is what a string is made of.

**Arrays**: `int a[4];` declares four `int`s; the length is written once, at the
declaration, and `count a` (§11) reads it back. An array used as a value is the
address of its first element, and an array parameter is passed that way.

**Struct types**: declared with `type` (§7).

**Enumerations**: `kind` declares named integer constants:

```blang
kind Color {
    RED,
    GREEN = 5,
    BLUE
};                       !~ the ';' is accepted and may be left out ~!
```

The members are used by their **bare name** (`RED`, `BLUE`), and the type name `Color`
may be used wherever a type may stand.

**`utype`**: `utype int`, `utype longlong`, `utype char` are the unsigned readings of
those widths. The reading holds everywhere the value leaves its own width: `(longlong)u`
of a `utype int` and a `utype int` assigned or passed to a `longlong` keep the low 32
bits without a sign (`utype int u = 4294967249;` gives 4294967249 and not -47), and
`(float)u` converts that same value. A `utype longlong` converted to a `float` reads
its whole 64 bits without a sign too (`utype longlong ul = 18446744073709551615;` gives
2^64 and not -1). Printing is unsigned as well (`(str)u` spells 4294967249).

---

## 5. Variables

```blang
int a = 5;
int b;                                 !~ uninitialised: it holds the slot's old bits ~!
@int p = null;
@char data = "hello";                  !~ the bytes of the string ~!
int grid[4] = { 1, 2, 3, 4 };          !~ an initialiser list ~!
Point origin;                          !~ the object itself; its constructor runs ~!
@Point r = malloc(null, size Point);   !~ storage without a lifetime ~!
any v = a;                             !~ a value of any type ~!
```

Qualifiers stand in front of the type:

| Qualifier | Meaning |
| --- | --- |
| `ref T x` | a second name for the same storage (a parameter, or a local binding) |
| `const T x` | written once, where it is declared, and never again |
| `static T x` | the storage exists for the whole program; inside a function it keeps its value between calls and its initialiser runs once |
| `utype int x` | the value is read and printed as unsigned |
| `local` | the declaration is private to its file (functions, §6) |

---

## 6. Functions

A function writes its return type, its name, then `->` and its parameters, each as
`type name`, then its body. **There are no parentheses around the parameter list.**

```blang
void hello {
    system.out("hello\n");
}

int add -> int a, int b {
    return a + b;
}

void set -> ref int target, int value {
    target = value;
}

int sum -> int values[4] {          !~ an array parameter arrives as an address ~!
    int t = 0;
    int i = 0;
    while i < count values {
        t = t + values[i];
        i = i + 1;
    }
    return t;
}

int with_default -> int a, int b = 10 {   !~ trailing parameters may have defaults ~!
    return a + b;
}
```

* `void` for "no value"; inside such a function `end;` returns early, and
  `return <expr>;` hands a value back from a function that has one.
* A parameter is visible only inside its own body, and two functions may reuse a name.
* An `any` parameter takes a value of any type.

**`stub`** declares a name and its signature with no body; the body is written
elsewhere — another module, or a linked library:

```blang
stub int foreign -> int x;
```

**`reload`** declares one more version of an existing prototype, so a name may have
several versions picked by argument types; it also does this for a method inside a
type (§7).

**`local`** keeps a function (or a type) to the file it is written in.

**Function values and lambdas.** `func` is a value that holds a function or a
closure. A lambda is written `[parameters] { body }`, its parameters are `type name`
pairs separated by commas, and `back <expr>;` is how a lambda hands a value back
(§10):

```blang
func twice = [int x] { back x * 2; };
int y = twice(21);

int z = [int x] { back x + 1; } => (41);   !~ written and called at once ~!
```

A lambda captures the variables of the scope it is written in; a variable the lambda
writes to is captured by reference, so the write is seen outside it.

**Templates** are written with `introduce` (§9) and may take packs:
`introduce TYPENAME Y, ARGS A... { int f -> (Y etc) (A etc) { ... } }` builds one
parameter per element of the pack.

---

## 7. Structs

```blang
type Point {
    int x;                     !~ fields ~!
    int y;

    int sum {                  !~ a method, written inside the type ~!
        return x + y;          !~ a bare name is a field of the object ~!
    }

    void move -> int dx, int dy {
        self.x = self.x + dx;  !~ `self` is the object; both spellings are the same ~!
        self.y = self.y + dy;
    }

    stub void reset;           !~ declared here, defined outside ~!

    init Point {               !~ the constructor without parameters ~!
        x = 0;
        y = 0;
    }

    destruct Point {           !~ the destructor ~!
        ...                    !~ runs when a declared object goes out of scope ~!
    }
};

void Point.reset {             !~ the definition of a stub method, outside the type ~!
    self.x = 0;
    self.y = 0;
}

Point origin;                  !~ a global object: its constructor runs at startup ~!
```

* The type declaration ends with `};`; the semicolon is required.
* **Fields** are the object's storage: a scalar, a nested struct, an array or a
  pointer.
* **Methods** are functions whose first, hidden parameter is the object. Inside a
  method a bare field name means a field of that object, and `self` is the object
  itself.
* **`stub` methods** are declared in the type and defined outside it as
  `Type.method`. The definition has to match the declaration — return type, number
  of parameters, and the type of each. A declared method with no definition is an
  unresolved name, reported where it is called.
* **Access**: `public`, `private` and `protected` may stand before a member, or
  before a `{ ... }` block whose members take that level. Outside the type only the
  public members may be used. Sections do not nest: a section's `}` returns to
  public. A member written before any of the three is public.
* **`init T { ... }`** is the constructor without parameters; it runs on every
  declared object of the type before it is first used. **`init T -> params { ... }`**
  is a *converting* constructor: a value of the parameter's type may be written where
  the struct is expected, as if the constructor had been called.
* **`destruct T { ... }`** runs when a declared object goes out of scope. Storage that
  came from `malloc` has no lifetime, so it has no destructor.
* **Operator overloading**: the method's name is `operator` and the symbol follows,
  with the return type written in front like any other method. `int operator ==;`
  compares every field. `int operator [] -> int i { ... }` and
  `operator []= -> int i, int v { ... }` give a type a subscript, and
  `str operator str;` (or `int`, `float`, `bool`, `char`) gives it a conversion.
  `==` and `!=` return `int` or `bool`.
* **`reload` on a method** declares one more version of a method or operator that the
  type already has.
* **Inheritance**: `type Derived : Base { ... }` puts the base at offset 0; several
  bases may be listed, separated by commas. `super.method(...)` reaches a method of
  the base, and `is super` asks for the base's version in the same call.

```blang
type Shape {
    int x;
    int area { return 0; }
};

type Box : Shape {
    int w;
    int h;
    int area { return w * h; }
};
```

---

## 8. Packages

A package groups names under a prefix, and its members are reached with `::`:

```blang
package math {
    int abs -> int v {
        if v < 0 { return -v; }
        return v;
    }
}

int main {
    return math::abs(-3);
}
```

**`use`** brings a package's names — or one of them — into the file, so they may be
written without the prefix:

```blang
use math;          !~ every member of math ~!
use math::abs;     !~ just abs ~!
```

---

## 9. Generics

`introduce` opens a template. The parameter list holds:

| Written | Meaning |
| --- | --- |
| `TYPENAME T` | a type parameter |
| `int N` (also `bool`, `char`, `float`, `str`) | a value parameter, an ordinary constant of the body |
| `TEMPLATE C` | a template parameter |
| `T...`, `C...`, `int N...` | a pack: the parameter takes a list instead of one |
| `ARGS A...` | the argument pack a template function's parameter list is built from |

```blang
introduce TYPENAME T {
    type Box {
        T value;

        T get { return value; }
        void set -> T v { value = v; }
    }
}

introduce TYPENAME T, int N {
    int capacity -> T items[N] { return count items; }
}

introduce TYPENAME Y { ... -> (Y etc) (A etc) { ... } }   !~ one parameter per argument ~!
```

An instance is written by giving the arguments in parentheses after the name:
`Box(int) b;` is a `Box` whose `T` is `int`, and a template function is called the
same way. A value argument must be a constant.

---

## 10. Statements

```blang
if a < b {
    ...
} elif a == b {
    ...
} else {
    ...
}

while i < n {
    i = i + 1;
}

repeat int i = 0, i < n, i++ {
    ...
}

do {
    i = i + 1;
} while i < n

switch x {
    case 1:
        ...
    case 2:
        ...
    unmatch:
        ...
}

skip;              !~ leave the innermost loop, or the arm of a switch ~!
continue;          !~ next turn of the innermost loop ~!
return v;          !~ hand a value back from the function ~!
end;               !~ early return from a void function ~!
back v;            !~ hand a value back from a lambda ~!

throw code;        !~ raise an exception ~!

try {
    ...
} exception (e) {
    system.out("code ", (str)e, "\n");
}

rcode "TEXT"       !~ raw intermediate text, written where the statement stands ~!

asm "TEXT"         !~ assembly, assembled and written where the statement stands ~!
```

* The body of an `if`, `elif`, `else`, `while`, `do` and `try` is a `{ ... }` block.
  `while` and `if` take their condition with no parentheses.
* `repeat <declaration>, <condition>, <step> { ... }` is a C-style loop. Each of
  the three comma-separated parts may be omitted. The first part is one local
  declaration whose name is visible in the condition, step and body and expires
  after the closing `}`. An empty condition is always true. The third part is one
  statement run after each completed body and before the next condition; a
  `continue;` also runs the step before checking the condition. `skip;` still
  leaves the loop immediately. For example:

  ```blang
  repeat int i = 0, i < 10, i++ { ... }
  repeat int i, i < 10, { ... }       !~ uninitialised i, no step ~!
  repeat int i, , i++ { ... }         !~ no condition: repeat until skip ~!
  repeat , , { ... }                  !~ both fields used inside the body ~!
  ```

* `do { ... } while <cond>` runs the body first and asks afterwards; the `;` after
  it is optional.
* `switch <expr> { ... }` holds `case <expr>` arms and at most one `unmatch` arm; the
  `:` after a `case` (or after `unmatch`) is optional. An arm runs from its label to
  the next label, and `unmatch` runs when no case matched.
  An arm that is finished **falls through into the next one**, so a case that
  is meant to stand alone ends with `skip;` — that is the way to write it, and
  the usual accident in this language is a case that forgot to.
* `skip;` is valid inside a loop and inside a `switch` arm: in a loop it leaves the
  loop, in an arm it ends the arm and jumps past the whole `switch` (which is
  what an arm needs, because arms fall through). Anywhere else it is an error:
  `'skip' outside of a loop or a switch`.
* `return <expr>;` returns from a function, `end;` returns from a void function, and
  `back <expr>;` returns from a lambda.
* `throw <code>;` raises the code — an `int`-like value the runtime compares, such as
  a constant of a `kind` — and everything after it in the `try` body is abandoned.
* `try { ... } exception (e) { ... }` catches it: `e` is an `int` holding the code,
  and the parameter list is optional (`exception ()`, or a bare `exception { ... }`
  when the code is not needed). A `try` has exactly one handler.
* `use pkg;`, `use pkg::name;`, `attribute ...`, `rule ...` and every declaration are
  statements as well, so they may stand where a statement may.
* The declaration in the first section of `repeat` belongs to that statement and
  expires after its closing `}`. Ordinary `if`, `while`, `do`, `switch` and `try`
  bodies in the current 0.8.0 implementation still share the enclosing function's
  symbol table; a local declared in one of those bodies remains visible until the
  function ends. That is a known implementation limitation, not the intended
  block-scoping rule.
* `asm "TEXT"` assembles `TEXT` and writes the bytes where the statement stands, so the
  code around it and the assembly share the one function. The text holds one or more
  instructions separated by `;` or a new line, `#` starts a comment that runs to the end
  of the line, and `name:` defines a label that `jmp`, `jcc` and `call` take as a target
  (labels live inside the one text). An operand is a register, an immediate (decimal, or
  hexadecimal behind `0x`) or a memory reference `[base + index*scale + disp]` /
  `[rip + disp]`, and a `byte`, `word`, `dword` or `qword` in front of it fixes a width no
  register gives. The mnemonics are the general purpose, system and SSE ones the back end
  itself emits and the ones a runtime needs beside them: `mov`, `lea`, `movzx`, `movsx`,
  `movsxd`, `add sub and or xor adc sbb cmp`, `test`, `inc dec not neg mul imul div idiv`,
  the shifts and rotates, `push pop`, `jmp` and every `jcc`, `setcc`, `xchg cmpxchg xadd
  bswap`, `in out`, `int`, `rdmsr wrmsr rdtsc rdpmc cpuid`, `lgdt lidt lldt ltr lmsw smsw
  invlpg`, `mov` to and from `cr` and `dr`, the moves and arithmetic around `xmm` and the
  zero-operand forms (`nop ret leave cli sti hlt cld std`, `syscall`, `pause`, the fences,
  the string moves), with the `lock`, `rep` and `repne` prefixes. Beside the instructions
  the text may hold the data directives: `db`, `dw`, `dd` and `dq` write their values
  (`db 1, 2, 3`, and a quoted text writes one byte per character, `db "hello", 0`), and
  `align <n>[, <fill>]` pads with zeros (or with `<fill>`) until the position is a
  multiple of `<n>` counted from the start of the function - which is how a boot sector
  puts `dw 0xAA55` at 510. `bits 16`, `bits 32` and `bits 64` choose the mode the text is
  encoded for, and the choice stays set for the texts that follow: in 16-bit code the
  operand size defaults to a word, the addressing is the 8086 one (`[bx+si+4]`, the base
  and index built from bx, bp, si and di) and a near jump is rel16, so `mov ax, 0x1234`
  is `B8 34 12` there and `66 B8 34 12` in 64-bit code. The segment registers
  (`mov ds, ax`, `push es`, `pop ds`), `ljmp <seg>, <off>` and `lcall <seg>, <off>` are
  there for the same reason: a boot sector needs them before it has a stack, and its far
  jump wants an offset inside the sector, which is what a label gives it. What is written
  is what the function gets: the assembler knows nothing about the registers and the
  stack the generator is using, so a block that clobbers them has to leave them as it
  found them.

---

## 11. Expressions

```blang
a + b * c                !~ * and / bind tighter than + and - ~!
a < b && c != d          !~ && and || are the loosest ~!
!ok
p1.x + p2.y              !~ member access ~!
arr[i]                   !~ indexing ~!
m[i][j]                  !~ a subscript of a subscript ~!
f(1, 2)                  !~ a call ~!
f(a = 1, b = 2)          !~ named arguments, in any order ~!
$p                       !~ the object the pointer p names ~!
@v                       !~ the address of v ~!
(int)x                   !~ a cast ~!
(@Point)p                !~ a cast that says what a pointer points at ~!
size Point               !~ the number of bytes one Point occupies ~!
size data                !~ the byte size of what data is ~!
count arr                !~ the number of elements of arr ~!
a > b ? a : b            !~ the conditional operator ~!
i = j = 0                !~ assignment is an expression and chains ~!
(a = 1) = 2              !~ the result of an assignment is the object it wrote ~!
```

`size` and `count` are written without parentheses and take a name.

Pointer arithmetic (`p + 1`, `p[i]`) steps by the size of the object the pointer
points at. `+` on two strings joins them. Comparing a pointer with `null` is how a
failed allocation is recognised.

**Conversions.** An `int`, `longlong`, `float`, `char` or `bool` value becomes a
struct with a converting constructor (`init T -> <type> { ... }`, §7) where the struct
is what the position expects. A pointer becomes another pointer type with `(@T)p`, and
`(@void)p` makes it a plain pointer. Casting a scalar to `str` uses the type's own
conversion when it has one.

**Function values.** A lambda or a function name may be stored in a `func` and called
through it; `f(...)` on a `func` value calls what the value holds.

**`self`.** Inside a method `self` is the object the method was called on, the same
object a bare field name refers to.

---

## 12. `attribute` and `rule`

These two statements tell the compiler something about the program, or ask it to check
something. They emit nothing, they may stand anywhere a statement may, and what they
name has to be declared **above** them.

**`attribute <object>: <NAME>[, <NAME>]...`** — the object is a plain name, a struct
member (`S.f`, `S.m`) or a package member (`pkg::f`). The `;` is optional. The
built-in names are:

| Name | Meaning |
| --- | --- |
| `USED` | the name counts as used, which silences the unused-name warning |
| `READ` | the value counts as read as well |
| `INIT` | the object counts as initialised |
| `EXTERN` | the body of this function is not checked here |
| `NORETURN` | the function never returns normally |
| `NOWARN`, `SILENT` | the warnings of that function's body are not reported |
| `NAKED` | no prologue and no epilogue: the body is `asm` only and the text owns the frame (an interrupt entry, a context switch, a firmware entry point) |
| `INT`, `LONG`, `LONGLONG`, `FLOAT`, `STR`, `CHAR`, `BOOL`, `VOID`, `ANY`, `FUNC`, the `AT_*` pointer spellings, and the `UTYPE_*` unsigned spellings | what the type of a declaration is, when the declaration does not say |

```blang
void helper { ... }
int later_var;

attribute helper: USED
attribute helper: NORETURN, NOWARN
attribute later_var: INT
```

```blang
int isr_entry {
    asm "mov rax, 42";
    asm "ret";
}

attribute isr_entry: NAKED;     !~ the two instructions are the whole function ~!
```

A naked function is its text and nothing else: no `push rbp`, no frame, no parameter
slots, no epilogue, and a `return` is neither needed nor allowed inside it - the `asm`
text leaves the frame itself (`ret`, `iretq`, or whatever the entry needs). With
`-unwind` the image also carries the `.pdata`/`.xdata` table the x64 unwinder reads,
and a naked function's record says it has no unwind info.

A name the compiler does not know is reported, so a typo is not quietly ignored.

**`rule <NAME>(<arg>, ...)`** runs one of the built-in checks. Its arguments are
expressions: strings, names, and rule calls. Three rules exist:

| Rule | Written as |
| --- | --- |
| `pair` | `pair(not_pair(a, b, ...), "<level>", "<message>", <function>, <function>, ...)` |
| `msg_en_zh` | `msg_en_zh(<rule>, "<english>", "<chinese>")` |
| `warn` | `warn(<rule>)` |

* `pair` counts the calls of the first group of functions against the second group
  over the whole file, in source order and without caring about nesting: `a1 b1 a2 b2`
  and `a1 a2 b1 b2` are both paired, and a call left without a partner is reported at
  its own position, with the given level (`"error"`, `"warning"` or `"note"`) and
  message.
* `not_pair(...)` is what a `pair` statement hands its report through: it names the
  functions the report is about.
* `msg_en_zh` runs the check of the rule it names and reports it with the English
  message, or with the Chinese one when the compiler is asked for Chinese.
* `warn` runs the check of the rule it names as a `-W-userdef` warning: nothing is
  reported until that warning is switched on, and whatever level the inner rule wrote
  becomes a warning.

```blang
rule pair(not_pair(false_alloc, false_free), "error", "alloc and free are not match",
          false_alloc, false_free)

rule msg_en_zh(pair(not_pair(false_alloc, false_free), "error", "alloc and free are not match",
                    false_alloc, false_free),
               "alloc and free are not match", "alloc 和 free 不匹配")

rule warn(pair(not_pair(malloc, unlink), "warning", "malloc and free are not match",
               malloc, unlink))
```

---

## 13. Talking to the runtime

A standard header declares its own functions and types in b, so a call such as
`system.out(...)` or `malloc(null, size Point)` is an ordinary call to a function the
header declared:

| Header | What it gives |
| --- | --- |
| `stdsrt` | `system` (console in, out, err), `malloc` / `unlink`, strings and conversions |
| `long` | the 64-bit helper type and its operators |
| `vector` | the generic vector `NewVector(T)` |
| `fileio` | files |
| `bprintf` | formatted output |
| `bmath` | arithmetic helpers |
| `bwin` | windows |
| `bstr` | strings |
| `limits` | the range of every builtin number type: `INT_MIN` / `INT_MAX`, `LONGLONG_MIN` / `LONGLONG_MAX`, `CHAR_MIN` / `CHAR_MAX`, `FLOAT_MIN` / `FLOAT_MAX`, and the `utype` readings `UINT_MAX`, `ULONGLONG_MAX`, `UCHAR_MAX` |

`printf(fmt, ...)` parses `fmt` in `libbprintf.dll`. The conversions consume the
following arguments in order: `%%` writes a percent sign, `%d` an `int`, `%u` an
unsigned 32-bit value, `%l` (also `%ld`) a `longlong`, `%lu` / `%llu` an unsigned
64-bit value, `%s` a `str`, `%c` a `char`, `%b` a `bool`, `%f` a `float` and `%p`
a `@void` pointer. Float precision is written after the verb, as in `%f.2` (the
default is six digits); pointer precision is written the same way, as in `%p.8`
(the default is sixteen uppercase hexadecimal digits).

---

## 14. Not part of the language

Compiler flags (`-W-...`, `-I`, `-R`, `-o`, `-P`, `-link`, ...), the intermediate `.r`
text, the `.bmeta` side files, the module search path and the build scripts are
toolchain matters. What a source may say about the build is `#head`, `#import` /
`#export`, `#to` and `attribute`.

The compile-time layer of §3.1 is the source's own: `#var`, `#var_set`,
`#repeat_when` / `#end_repeat` and `#gen` / `#end_gen` are read before the tokenizer
sees a line and leave nothing of themselves in the program. They are not a template
language over types (§9) and they do not reach the runtime: what they generate is
ordinary source, compiled like any other.
