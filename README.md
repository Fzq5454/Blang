# blang

A compiler and runtime for the **b** language on 64-bit Windows.

blang turns a `.b` source file into a native Windows `.exe` or `.dll`. The front end parses the source into intermediate text (`.r`), and the back end writes the x64 machine code and the PE image itself.

```text
.b source -> b front end -> .r intermediate -> x64 code + PE image -> .exe / .dll
```

The compiler in this repository is the self-hosted implementation under `bootstrap/`, written in b.

* Version: 0.8.0
* Platform: Windows 10/11, x64
* License: MIT (see `LICENSE`)

## Building it

No compiler binary is committed. Obtain a seed of a release containing `blang.exe`, `gn.exe`, `cmp.exe` and the runtime DLLs, and put them in `bin\` (create the directory if needed):

```text
bin\blang.exe                                      the seed compiler
bin\gn.exe, bin\cmp.exe                            the other two toolchain programs
bin\libbrtm.dll, libbprintf.dll, libbfile.dll,
bin\libbmath.dll, libbwin.dll, libbstr.dll        the runtime
```

Then run from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\bootstrap\build.ps1
```

`bootstrap\build.ps1` uses `bin\blang.exe` as stage 0 to build the self-hosted toolchain into `bootstrap\bin\`:

* `bootstrap\bin\blang.exe` - the compiler driver
* `bootstrap\bin\gn.exe` - the front-end driver
* `bootstrap\bin\cmp.exe` - the back end
* `bootstrap\bin\bdb.exe` - the debugger/reader

It also copies the runtime DLLs into `bootstrap\bin\` and copies the generated metadata from `meta\` to `bootstrap\meta\`.

Requirements: Windows 10/11 x64, PowerShell 5.1 or later, and a seed toolchain in `bin\`.

## Using it

Save a program as `hello.b`:

```blang
#head "stdsrt"

type Person {
    str name;

    init Person {
        name = "world";
    }

    destruct Person {
        system.out(name, " is gone\n");
    }

    void greet {
        system.out("hello, ", name, "\n");
    }
};

int main {
    Person p;
    p.greet();
    return 0;
}
```

Compile and run it with the toolchain just built:

```powershell
.\bootstrap\bin\blang.exe hello.b -o hello.exe
.\hello.exe
```

Output:

```text
hello, world
world is gone
```

Without `-o`, the output is `a.exe`.

`blang.exe` is the compiler driver, `gn.exe` is the front end it calls, and `cmp.exe` is the back end that writes the image.

```text
blang.exe hello.b                 compile and link
blang.exe -R -o hello.r hello.b   stop after the intermediate code
blang.exe -I hello.b              print the preprocessed source
blang.exe -m hello.b              write meta\hello.bmeta (signatures only)
blang.exe hello.r                 a .r input goes straight to the back end
blang.exe -stdin b -              read the program from standard input
blang.exe -o hello.exe hello.b    choose the output name
blang.exe -v, --version           the version of the toolchain
blang.exe --help                  every option

cmp.exe -o hello.exe hello.r      the back end on its own
cmp.exe --type=dll -o mydll.dll mydll.r
cmp.exe -v, --version
cmp.exe --help
```

Linking and placement are chosen with `-link <dll>` (a b DLL), `-system <dll>` (a system DLL), `-l<name>` (`lib\<name>.lib`), `-d<name>` (`lib<name>.dll`), `-static-runtime` and `-static`. A source may also declare what it needs with `#head`, `#import` and `#to`; for example, `#to type=dll` builds a DLL instead of an executable.

## DLL reference

The runtime DLLs are supplied with the seed toolchain in `bin\` and copied beside the self-hosted toolchain by `bootstrap\build.ps1`. Their sources are in `runtime\`; compiled DLLs are build outputs and are not committed.

| DLL | Source | Purpose |
| --- | --- | --- |
| `libbrtm.dll` | `runtime/brtm.b` | Core runtime: memory, strings, process entry/exit, console and low-level runtime services. |
| `libbprintf.dll` | `runtime/bprintf.b` | `printf`-style formatting and formatted output helpers. |
| `libbfile.dll` | `runtime/bfile.b` | File handles and file read/write operations. |
| `libbmath.dll` | `runtime/bmath.b` | Floating-point and mathematical functions. |
| `libbwin.dll` | `runtime/bwin.b` | Win32 window, message and GDI bindings; it also links `user32` and `gdi32`. |
| `libbstr.dll` | `runtime/bstr.b` | String, encoding, text-buffer and diagnostic-formatting utilities. |

The import libraries in `lib\` are `brtm.lib`, `bprintf.lib`, `bfile.lib`, `bmath.lib` and `bwin.lib`. The `native\` directory contains 82 `.dll.b` signature files, one for each supported Windows system DLL.

## Repository layout

| Path | What it holds |
| --- | --- |
| `.gitattributes` | Keeps source files byte-for-byte as checked in, without line-ending conversion. |
| `.gitignore` | Excludes compiler/runtime build outputs, generated metadata and editor files. |
| `LICENSE` | MIT license. |
| `README.md` | This overview, build instructions, DLL list and repository layout. |
| `b_language_syntax.md` | The b language reference. |
| `bootstrap/` | The self-hosted compiler in b: `blang.b`, `gn.b`, `cmp.b`, `bdb.b`, `bdebug_read.b` and `build.ps1`. |
| `bootstrap/frontend/` | Self-hosted front end modules: preprocessor, lexer, parser, AST, `.r` generation, builtins, rules and diagnostics. |
| `bootstrap/backend/` | Self-hosted `.r` reader, x64 code generator and PE writer. |
| `bootstrap/includes/bl/` | The 33 `.bh` standard headers used while building the compiler itself. |
| `runtime/` | b sources for the six runtime DLLs listed above. |
| `lib/` | Import libraries for `-l<name>`: `bfile.lib`, `bmath.lib`, `bprintf.lib`, `brtm.lib`, `bwin.lib`. |
| `native/` | Signature-only declarations (`*.dll.b`) for Windows system DLLs; `-m` creates `meta/*.bmeta` from them. |
| `vsex/blang/` | VS Code language support: extension manifest, language configuration, TextMate grammar and icon. |

`bin\`, `bootstrap\bin\`, `bootstrap\meta\`, `meta\`, `obj\`, `out\` and files such as `*.exe`, `*.dll`, `*.dll.a`, `*.r` and `*.bmeta` are generated locally and are not part of the repository.

### `bootstrap/includes/bl/` contents

The compiler build headers are `.bh` files selected by `#head "<name>"`. All 33 headers in the repository are:

| Header | Contents |
| --- | --- |
| `autotype.bh` | Deprecated program-type compatibility header. |
| `bmath.bh` | Floating-point mathematical functions. |
| `bounds.bh` | Range checks, clamping and checked scalar conversions. |
| `checkedint.bh` | Overflow-checked `int` and `longlong` arithmetic. |
| `complex.bh` | Double-precision complex numbers. |
| `dir.bh` | Directory listing and basic file-system changes. |
| `exception.bh` | Names and helpers for exception codes. |
| `fileio.bh` | Minimal file handles and whole-file text/byte I/O. |
| `filemeta.bh` | Placeholder (currently empty). |
| `fixedarray.bh` | Fixed-size contiguous array wrapper. |
| `format.bh` | `printf`-style formatted output through `libbprintf.dll`. |
| `hash.bh` | Default 64-bit hash functions for hash containers. |
| `hashmap.bh` | Hash-based key/value associative container. |
| `hashset.bh` | Hash-based set of unique keys. |
| `iter.bh` | Basic iterator protocol for contiguous ranges. |
| `limits.bh` | Range and width constants of the builtin number types. |
| `long.bh` | Signed 64-bit integer value type with operators. |
| `mathconst.bh` | Mathematical constants for floating-point expressions. |
| `ordermap.bh` | Ordered key/value associative container. |
| `orderset.bh` | Ordered set of unique keys. |
| `path.bh` | Textual file-system path manipulation. |
| `random.bh` | Pseudo-random engines, entropy and distributions. |
| `rex.bh` | Compact byte-oriented regular expressions. |
| `rwstr.bh` | Raw-string and text-escaping helpers. |
| `shared.bh` | Reference-counted shared smart pointer. |
| `spcast.bh` | Parsing numbers from decimal and base-N text. |
| `stdsrt.bh` | Core runtime services: memory, console and encoding. |
| `strbuf.bh` | Growable mutable byte string. |
| `thread.bh` | Thread lifecycle and basic mutex. |
| `time.bh` | Durations, instants, civil date/time, time zones and clocks. |
| `unique.bh` | Sole-ownership smart pointer. |
| `vector.bh` | Growable array with one instantiation per element type. |
| `window.bh` | Lightweight Win32 window and message-box bindings. |

## Documentation

The language reference is `b_language_syntax.md`. It covers comments, keywords, literals (including `\uXXXX` escapes), operators, preprocessor directives, types, declarations, functions, closures, structs, packages, generics, statements, expressions, `attribute` / `rule` and the runtime interface.

## License

MIT. See `LICENSE`.

Copyright (c) 2026 Fzq5454
