!~
 ~  bootstrap/cmp.b: the .r compiler of the self-hosted toolchain.
 ~
 ~  It stands where cmp.cc stands in the C++ toolchain: it reads a .r file, builds
 ~  the image the file describes and writes it out. The backend modules are the
 ~  port of backend/*.cpp, and this driver is the port of cmp.cc together with the
 ~  two entry points of cmpl64.cpp.
 ~
 ~  Build:
 ~    bin\blang.exe bootstrap/cmp.b -o bootstrap/bin/cmp.exe ^
 ~        -P bootstrap/backend -system kernel32 -dbrtm -dbfile -dbstr
 ~!

!!! The release this driver prints with `--version`: the number, the day it was
!!! built (YYYYMMDD) and the name it was built by, the same three the driver of
!!! the compiler substitutes. They stand together so that a release is bumped in
!!! the same three lines in both drivers; the cmp line prints the number and the
!!! name. `#replace` is how a driver of this toolchain holds them, and they are
!!! constants: the two toolchains have to print the same text.
#replace BLANG_VERSION "0.5.0"
#replace BLANG_BUILD_DATE "20261219"
#replace BLANG_BUILD_AUTHOR "Fzq5454"

#head "stdsrt"
#head "fileio"
#head "limits"
#head "cmp_types"
#head "cmp_arena"
#head "cmp_ir"
#head "cmp_text"
#head "cmp_index"
#head "cmp_file"
#head "emitter"
#head "disasm"
#head "asm"
#head "pe_writer"
#head "dyn_writer"
#head "cg_state"
#head "cg_tables"
#head "codegen_helpers"
#head "codegen_intern"
#head "codegen_diag"
#head "codegen_setters"
#head "codegen_mem"
#head "codegen_small"
#head "codegen_stack"
#head "codegen_emit_ref"
#head "codegen_loop"
#head "codegen_stmt"
#head "codegen_ret"
#head "codegen_public"
#head "codegen_resolve"
#head "codegen_declared"
#head "codegen_flow"
#head "codegen_binop"
#head "codegen_closure"
#head "codegen_bspread"
#head "codegen_args"
#head "codegen_call_gen"
#head "codegen_func_call"
#head "codegen_func"
#head "codegen_expr"
#head "codegen_cast"
#head "codegen_cast_expr"
#head "codegen_gen"
#head "codegen_dbg"
#head "codegen_blib"
#head "codegen_try"
#head "codegen_static"
#head "bmeta"
#head "tokenizer"
#head "parser"
#head "parser_type"
#head "parser_expr"
#head "parser_declared"
#head "parser_cast"
#head "parser_flow"
#head "parser_call"
#head "parser_func"
#head "vector"

!!! The arguments of the command line, the program name first, so the index of an
!!! argument is the `argv[]` index.
vector(str) g_args;

int cmd_len -> str s {
    int n = 0;
    @char p = (@char)s;
    while p[n] != (char)0 {
        n = n + 1;
    }
    return n;
}

!!! Split the command line into arguments, the way the C runtime does: whitespace
!!! separates them, a `"` quotes a run (so a path with spaces survives), and the
!!! program name comes first and is kept, so the indexes match argv[].
void split_cmd -> str cmd {
    g_args.release();
    int n = cmd_len(cmd);
    int i = 0;
    while i < n {
        while i < n && (cmd[i] == ' ' || cmd[i] == '\t') {
            i = i + 1;
        }
        if i >= n {
            skip;
        }
        @void cell;
        cg_balloc(@cell, n + 1);
        @char buf = (@char)cell;
        int o = 0;
        bool quoted = false;
        if cmd[i] == '"' {
            quoted = true;
            i = i + 1;
        }
        while i < n {
            if quoted {
                if cmd[i] == '"' {
                    i = i + 1;
                    skip;
                }
            } else if cmd[i] == ' ' || cmd[i] == '\t' {
                skip;
            }
            buf[o] = cmd[i];
            o = o + 1;
            i = i + 1;
        }
        buf[o] = (char)0;
        g_args.add((str)cell);
    }
}

!!! ---- BLANG_HOME ----

!!! The directory the running compiler stands in, which is what BLANG_HOME means to
!!! the C++ compiler (blang_home.h): the metadata and library side files are looked
!!! for under it first, so the driver has to publish it whatever the working
!!! directory is. The C++ sets it from the module path and leaves it in the
!!! environment for cmp.exe; the port does the same, so the two file helpers of
!!! cmp_file.b find the same files.
void cmp_setup_home {
    @void cell;
    cg_balloc(@cell, 1024);
    @char p = (@char)cell;
    int n = GetModuleFileNameA(null, (str)cell, 1024);
    if n > 0 && n < 1024 {
        int slash = -1;
        int i = 0;
        while i < n {
            if p[i] == '\\' || p[i] == '/' {
                slash = i;
            }
            i = i + 1;
        }
        if slash > 0 {
            SetEnvironmentVariableA("BLANG_HOME", pe_sub((str)cell, 0, slash));
        }
    }
}

!!! ---- the two names a DLL can be asked for by ----

!!! The name a system DLL is imported by: `-system kernel32` and
!!! `-system kernel32.dll` both mean kernel32.dll. A name whose last extension is
!!! not `dll` gets one, so a contract name like `api-ms-win-core-file-l1-1-0` works
!!! as well.
str cmp_lower -> str s {
    @void cell;
    cg_balloc(@cell, pe_len(s) + 1);
    @char d = (@char)cell;
    int i = 0;
    int n = pe_len(s);
    while i < n {
        char c = s[i];
        if c >= 'A' && c <= 'Z' {
            c = (char)((int)c + 32);
        }
        d[i] = c;
        i = i + 1;
    }
    d[n] = (char)0;
    return (str)cell;
}

str cmp_system_dll_name -> str name {
    int dot = -1;
    int i = 0;
    int n = pe_len(name);
    while i < n {
        if name[i] == '.' {
            dot = i;
        }
        i = i + 1;
    }
    str ext = "";
    if dot != -1 {
        ext = cmp_lower(pe_sub(name, dot + 1, n - dot - 1));
    }
    if !pe_eq(ext, "dll") {
        return name + ".dll";
    }
    return name;
}

!!! The DLL a `-d<name>` option names. The project marks its DLLs with a `lib`
!!! prefix - `libstr.dll` is the compiler's own - so `-dbrtm` is libbrtm.dll. A
!!! name that already carries the prefix or the extension is left alone.
str cmp_dyn_dll_name -> str name {
    str n = name;
    if pe_len(n) < 3 || !pe_eq(pe_sub(n, 0, 3), "lib") {
        n = "lib" + n;
    }
    int len = pe_len(n);
    if len < 4 || !pe_eq(pe_sub(n, len - 4, 4), ".dll") {
        n = n + ".dll";
    }
    return n;
}

!!! Whether `s` starts with `p`.
bool cmp_prefix -> str s, str p {
    int n = pe_len(p);
    if pe_len(s) < n {
        return false;
    }
    return pe_eq(pe_sub(s, 0, n), p);
}

!!! The rest of `s` after the first `n` characters.
str cmp_rest -> str s, int n {
    return pe_sub(s, n, pe_len(s) - n);
}

!!! ---- the options ----

str g_infile = "";
str g_outfile = "a.exe";
str g_user_libs = "";
str g_link_dlls = "";
str g_embed_dlls = "";
str g_system_dlls = "";
bool g_no_runtime = false;
bool g_static_runtime = false;
!!! -unwind: the prologue is described the way the x64 unwinder reads it.
bool g_unwind = false;
!!! --no-crt-stub: no entry stub, no call to main, no ExitProcess, no top-level code.
bool g_no_crt_stub = false;
!!! --no-imports: register no kernel32 entry, so the image imports nothing.
bool g_no_imports = false;
!!! --emit=bin: the code as raw bytes, and the RVA it starts at (0 = the entry).
bool g_emit_bin = false;
int g_bin_base = 0;
!!! --freestanding: the image has to be self-contained; the writer refuses one that
!!! still carries an import table.
bool g_freestanding = false;
!!! --emit=elf: an ELF64 image, the multiboot2 header, and the address it links at.
bool g_emit_elf = false;
!!! --emit=dyn: a `.d` dynamic library, and the name its NAME section carries.
bool g_emit_dyn = false;
str g_dyn_name = "";
bool g_multiboot2 = false;
!!! --multiboot: the v1 header, which QEMU's own -kernel loader reads.
bool g_multiboot = false;
int g_elf_base = 0;
int g_pe_type = 0;
int g_no_window_con = 0;
bool g_verbose = false;
bool g_debug_info = false;
!!! -dsrc: the debug block carries the source text of every file it names as well,
!!! so a program that is moved somewhere else still prints its own lines.
bool g_dsrc = false;

!!! What a failed compile reports.
str g_error = "";

!!! A space-separated list grows by one name.
str cmp_list_add -> str list, str item {
    if pe_eq(list, "") {
        return item;
    }
    return list + " " + item;
}

!!! `cmp.exe: error: <msg>`, the prefix every diagnostic of the driver carries.
void cmp_fail -> str msg {
    system.err("cmp.exe: ");
    ux_color("red");
    system.err("error: ");
    ux_color("reset");
    system.err(msg, "\n");
}

void cmp_help {
    system.out("Usage: cmp.exe [options] <input.r>\n");
    system.out("\n");
    system.out("Options:\n");
    system.out("  -o <file>         Write output to <file> (default: a.exe)\n");
    system.out("  -l<name>          Link lib/<name>.lib (may repeat)\n");
    system.out("  -d<name>          Dynamically link lib<name>.dll (may repeat)\n");
    system.out("                    e.g. -dbrtm is libbrtm.dll\n");
    system.out("  --embed=<dll>     Place the code of that DLL into the output instead of\n");
    system.out("                    importing it (may repeat). Needs meta/<dll>.bst, the\n");
    system.out("                    side file written when the DLL was built.\n");
    system.out("  --static-runtime  Place the runtime (libbrtm.dll) into the output.\n");
    system.out("  --type=<type>     Set PE type: console, dll, win (default: console)\n");
    system.out("                    type=<type> is the same thing, which is how a `#to` line\n");
    system.out("                    names it (the line's text is passed on as it was written)\n");
    system.out("                    native and efi write a Windows driver (subsystem 1) and\n");
    system.out("                    a firmware application (subsystem 10): both imply\n");
    system.out("                    --no-runtime --no-crt-stub --no-imports, and an efi\n");
    system.out("                    image gets the .reloc directory the firmware wants.\n");
    system.out("  -NO-WINDOW-CON    A window program (--type=win) is written as a GUI\n");
    system.out("                    program and gets no console window. Only valid with\n");
    system.out("                    --type=win: a console program cannot be built without\n");
    system.out("                    one, and saying this for anything else is an error.\n");
    system.out("  --link=<dll>      Link against a BLang DLL (may repeat)\n");
    system.out("  --system=<dll>    Import a system DLL, e.g. kernel32 (may repeat).\n");
    system.out("                    The .dll extension is added when it is missing.\n");
    system.out("  -system <dll>     Same as --system=<dll>\n");
    system.out("  --no-runtime      Link no runtime at all: what a runtime DLL's own build\n");
    system.out("                    needs. blang.exe no longer passes this; it is reached\n");
    system.out("                    through -CMP,--no-runtime.\n");
    system.out("  -nopt-reg         Do not use the register shortcuts: an operand that can\n");
    system.out("                    be read straight into the register an operation wants\n");
    system.out("                    goes through a temporary stack slot instead.\n");
    system.out("  -nopt-asm         Do not use the instruction-level shortcuts: a small\n");
    system.out("                    constant stays out of the instruction, a branch on a\n");
    system.out("                    comparison goes through 0/1, `s[i]` calls the runtime\n");
    system.out("                    and an allocation calls VirtualAlloc.\n");
    system.out("  -nopt             Both of the above. A program built this way behaves\n");
    system.out("                    the same; it is the code the back end writes before any\n");
    system.out("                    of those shortcuts, which is what a wrong result that\n");
    system.out("                    only appears with them is measured against.\n");
    system.out("  -p, -process      Show verbose compilation process\n");
    system.out("  -d, -debug        Embed debug info (.bdebug) into the output\n");
    system.out("  -dsrc             Keep the source text in that block (implies -d)\n");
    system.out("\n");
    system.out("The image:\n");
    system.out("  --subsystem=<s>   console, windows, native or efi, whatever --type would\n");
    system.out("                    have set. native is 1 and efi is 10.\n");
    system.out("  -unwind           Write a prologue the x64 unwinder can describe: nothing\n");
    system.out("                    in it realigns the stack at run time, because the frame\n");
    system.out("                    size already leaves rsp where the ABI wants it.\n");
    system.out("  --no-crt-stub     Write no entry stub: no call to main, no ExitProcess, and\n");
    system.out("                    the top-level statements do not run. The entry point is\n");
    system.out("                    the function --entry names, so this needs --entry.\n");
    system.out("  --no-imports      Register nothing from kernel32: an image that imports\n");
    system.out("                    nothing at all, which a driver has to be.\n");
    system.out("  --emit=bin        Write the sections as raw bytes instead of a PE image,\n");
    system.out("                    starting at --bin-base (the entry point by default): a\n");
    system.out("                    boot sector or a flat image. Needs --no-imports.\n");
    system.out("  --bin-base=<n>    The RVA the raw image starts at (--emit=bin)\n");
    system.out("  --emit=elf        Write an ELF64 image with program headers instead of a\n");
    system.out("                    PE image: what a multiboot2 bootloader loads. Needs\n");
    system.out("                    --no-imports.\n");
    system.out("  --multiboot2      Write the multiboot2 header a bootloader scans for (with\n");
    system.out("                    --emit=elf), in a segment just below --elf-base.\n");
    system.out("  --multiboot       Write the Multiboot 1 header instead: what QEMU's own\n");
    system.out("                    -kernel loader reads (GRUB reads both).\n");
    system.out("  --elf-base=<n>    The address the ELF image is linked at (0x100000)\n");
    system.out("  --freestanding    No runtime, no CRT stub and no imports in one flag, and\n");
    system.out("                    the image is checked to hold nothing from outside. Needs\n");
    system.out("                    --entry=<function>.\n");
    system.out("  --image-base=<n>  Preferred load address (default 0x140000000)\n");
    system.out("  --align=<n>       The alignment the image is laid out with (default\n");
    system.out("                    0x1000/0x200: section/file). It is manual: a section\n");
    system.out("                    alignment other than 0x1000 can make an image Windows\n");
    system.out("                    refuses to load, and --verify says so\n");
    system.out("  --section-align=<n>, --file-align=<n>   Set them one at a time\n");
    system.out("  --entry=<n|name>  Entry point: an RVA or a function of the program\n");
    system.out("  --dll-flags=<list>  +aslr, -nx, +high-entropy, +guard-cf, ...\n");
    system.out("  --section=<name>:<size>[:r|rw|rx|rwx]  Reserve a section at the end\n");
    system.out("\n");
    system.out("Links:\n");
    system.out("  --def=<file>      Export the names the file lists (one per line)\n");
    system.out("  --lib-search=<dir>  Also look for lib/<name>.lib in <dir> (may repeat)\n");
    system.out("  --imports-report=<file>  Every import, and whether the code calls it\n");
    system.out("  --no-unused-imports      Drop the imports no emitted call goes through\n");
    system.out("  --implib=<file>   Write the import library of the exports (BLIB)\n");
    system.out("  --c-dll-import=<file>  Write a GNU ld import library (.a) of the exports,\n");
    system.out("                    so a C or C++ program can link this DLL\n");
    system.out("\n");
    system.out("Resources (a `.rsrc` section, read by Explorer and by LoadIcon):\n");
    system.out("  --resource=<type>:<name>=<file>  One resource. A type or a name written\n");
    system.out("                    as a number is an id, anything else is a name\n");
    system.out("  --manifest=<file|embed>  RT_MANIFEST (type 24, name 1); `embed` is the\n");
    system.out("                    minimal manifest this compiler carries\n");
    system.out("  --icon=<file>     An .ico: every image in it becomes an RT_ICON and the\n");
    system.out("                    directory RT_GROUP_ICON (type 14, name 1)\n");
    system.out("\n");
    system.out("What the code generator knows (written beside the image):\n");
    system.out("  --frame-report=<file>  Every function: its range, its frame, its slots\n");
    system.out("  --calls-report=<file>  Every call: where, who calls, who is called\n");
    system.out("  --coverage=<file>      One counter per function, bumped at its entry\n");
    system.out("\n");
    system.out("Reading the image (these never change the bytes):\n");
    system.out("  --map=<file>      Sections, functions, imports, exports, call sites\n");
    system.out("  --dump-layout     Print the section layout the image was written with\n");
    system.out("  --reproducible    Name each source by its file name alone in the debug block\n");
    system.out("  -S, --emit-asm    Print the generated code as assembly, function by function\n");
    system.out("  --verify          Read the image back and check it, failing if it is wrong\n");
    system.out("  -v, --version     Show version information\n");
    system.out("  --help            Show this help message\n");
    !!! The C++ ends the help with `puts("\n")`, which writes two newlines: the blank
    !!! line after the last entry is the one the help ends with in both toolchains.
    system.out("\n\n");
}

!!! ---- registering the DLLs the program links against ----

!!! Every function the DLLs in `dlls` (a space-separated list) export is
!!! registered, so a call to one of them is emitted as an import. `system_names`
!!! adds the `.dll` fallback to each name, which is how a system DLL is named.
!!! `flag` is the option the list came from, so a failure says which one to look
!!! at. The signatures come from meta/<dll>.bmeta.
bool cmp_register_dlls -> str dlls, str flag, bool system_names {
    if pe_eq(dlls, "") {
        return true;
    }
    int p = 0;
    int n = pe_len(dlls);
    while p < n {
        while p < n && dlls[p] == ' ' {
            p = p + 1;
        }
        if p >= n {
            skip;
        }
        int start = p;
        while p < n && dlls[p] != ' ' {
            p = p + 1;
        }
        str dll = pe_sub(dlls, start, p - start);
        if system_names {
            dll = cmp_system_dll_name(dll);
        }
        @CgBmetaFunc bfs = cg_read_bmeta(dll);
        if bfs == null {
            g_error = dll + ": error: " + flag + ": cannot open 'meta/" +
                      cm_base_name(dll) + ".bmeta': .bmeta not found. Compile the DLL first with 'blang <src> -o <dll> [-m]'";
            return false;
        }
        @CgBmetaFunc bf = bfs;
        while bf != null {
            cg_register_dll_import(dll, bf.name, bf.param_types, bf.ret_type, bf.variadic);
            bf = bf.next;
        }
    }
    return true;
}

!!! The DLLs whose code this image carries instead of importing it
!!! (--embed / --static-runtime). Their signatures come from the same .bmeta a
!!! -link DLL uses; what is read here is the side file with the code, the imports
!!! and the .rdata.
bool cmp_load_embedded -> str dlls {
    if pe_eq(dlls, "") {
        return true;
    }
    int p = 0;
    int n = pe_len(dlls);
    while p < n {
        while p < n && dlls[p] == ' ' {
            p = p + 1;
        }
        if p >= n {
            skip;
        }
        int start = p;
        while p < n && dlls[p] != ' ' {
            p = p + 1;
        }
        str dll = pe_sub(dlls, start, p - start);
        if !cg_load_embedded_dll(dll) {
            g_error = dll + ": error: no static form of '" + dll + "': meta/" +
                      cm_base_name(dll) + ".bst not found. It is written when the DLL is built with this compiler";
            return false;
        }
    }
    return true;
}

!!! ---- the debug block ----
!!!
!!! The block a debugger reads (only with -d/-debug), the port of the one cmpl64.cpp
!!! builds into .rdata before the layout is planned:
!!!
!!!   header  'BDBG', version, flags, the offset and the count of the table of
!!!           contents, and the total size
!!!   ToC     one 16-byte entry per table: id, flags, offset, size, reserved
!!!   tables  FILES, FUNCS, LINES, VARS, SIGS and the pool of strings they point
!!!           into (ids 1, 2, 3, 4, 5 and 6)
!!!
!!! The LINES table is what turns an address back into file, line and column: it is
!!! sorted by address, holds no overlapping range (the innermost statement of a body
!!! wins) and joins the neighbours that share a position, so a lookup is a binary
!!! search. A table a reader does not know is skipped by its size, so more of them
!!! can be added without a new version.

void cmp_dbg_w16 -> @PEBuf b, int v {
    pb_push(b, v & CHAR_MAX);
    pb_push(b, (v >> 8) & CHAR_MAX);
}

void cmp_dbg_w32 -> @PEBuf b, int v {
    pb_push(b, v & CHAR_MAX);
    pb_push(b, (v >> 8) & CHAR_MAX);
    pb_push(b, (v >> 16) & CHAR_MAX);
    pb_push(b, (v >> 24) & CHAR_MAX);
}

!!! The pool of texts the tables point into: one entry per distinct text, in the
!!! order they are first asked for, so the same image is always written with the
!!! same bytes. A name in it is a text and the NUL that ends it.
@CgStrInt cmp_dbg_pool;
@PEBuf cmp_dbg_strings;

int cmp_dbg_str_off -> str s {
    @CgStrInt e = cg_strint_find(cmp_dbg_pool, s);
    if e != null {
        return e.v;
    }
    int off = cmp_dbg_strings.len;
    pb_add_raw(cmp_dbg_strings, (@char)s, pe_len(s));
    pb_push(cmp_dbg_strings, 0);
    cmp_dbg_pool = cg_strint_set(cmp_dbg_pool, s, off);
    return off;
}

!!! One table of the block: its table-of-contents entry, the table itself and the
!!! padding that keeps the next one four-byte aligned. `base` is where the tables
!!! start, after the header and the table of contents.
void cmp_dbg_tab -> @PEBuf toc, @PEBuf body, int id, @PEBuf data, int base {
    cmp_dbg_w16(toc, id);
    cmp_dbg_w16(toc, 0);
    cmp_dbg_w32(toc, base + body.len);
    cmp_dbg_w32(toc, data.len);
    !!! Reserved: an entry of the table of contents is 16 bytes.
    cmp_dbg_w32(toc, 0);
    pb_add_raw(body, data.data, data.len);
    while body.len % 4 != 0 {
        pb_push(body, 0);
    }
}

!!! The text of one source file, for -dsrc: the debug block carries the sources so
!!! a program prints its own lines wherever it is run. The answer is read the same
!!! way the debugger reads a file from disk, so both paths give the same text; an
!!! empty answer means the file could not be read, and the reader then falls back
!!! to the file on disk.
str cmp_dbg_read_source -> str path {
    @void f = getFile(path, "r");
    if f == null {
        return "";
    }
    return readFile(@f, -1, -1);
}

!!! The variable table of each function, grouped by function and by name: the C++
!!! copies the table into a `std::map`, so the functions come out in name order, and
!!! the variables of one function in the order they were written down. The port
!!! keeps its own table in the order the functions were generated, so the functions
!!! are put in name order here - the same bytes, whatever order the table itself is
!!! in.
@CgStrNameOffs cmp_dbg_funcs_by_name {
    @CgStrNameOffs sorted = null;
    @CgStrNameOffs fv = cg_func_vars;
    while fv != null {
        CgStrNameOffs proto;
        @CgStrNameOffs node;
        cg_balloc(@node, size proto);
        node.key = fv.key;
        node.v = fv.v;
        node.next = null;
        if sorted == null || pw_str_lt(fv.key, sorted.key) {
            node.next = sorted;
            sorted = node;
        } else {
            @CgStrNameOffs p = sorted;
            while p.next != null && !pw_str_lt(fv.key, p.next.key) {
                p = p.next;
            }
            node.next = p.next;
            p.next = node;
        }
        fv = fv.next;
    }
    return sorted;
}

void cmp_embed_bdbg {
    cmp_dbg_pool = null;
    cmp_dbg_strings = pw_new_buf();
    @PEBuf t_files = pw_new_buf();
    @PEBuf t_funcs = pw_new_buf();
    @PEBuf t_lines = pw_new_buf();
    @PEBuf t_vars = pw_new_buf();
    @PEBuf t_sigs = pw_new_buf();

    !!! FILES: the paths the .r named, in the id order its LINE lines used. An id the
    !!! .r skipped is an empty path and reads as `?`. The two source fields are for
    !!! -dsrc, which embeds the text of each file in the SOURCE table.
    @PEBuf t_src = pw_new_buf();
    cmp_dbg_w32(t_files, cn_str_n(cp_dbg_files));
    @CmpStrNode df = cp_dbg_files;
    while df != null {
        !!! --reproducible: the table names each file by its name alone, so a build is
        !!! the same wherever the sources stand. The text -dsrc embeds is still read
        !!! from the path the .r named, which is where the file actually is.
        str stored = df.s;
        if pw_reproducible {
            str name = df.s;
            int last = -1;
            int li = 0;
            while name[li] != (char)0 {
                if name[li] == '\\' || name[li] == '/' {
                    last = li;
                }
                li = li + 1;
            }
            if last >= 0 {
                stored = pe_sub_to_end(name, last + 1);
            }
        }
        cmp_dbg_w32(t_files, cmp_dbg_str_off(stored));
        int src_len = 0;
        int src_off = 0;
        if g_dsrc {
            str text = cmp_dbg_read_source(df.s);
            if !pe_eq(text, "") {
                src_off = t_src.len;
                src_len = pe_len(text);
                pb_add_raw(t_src, (@char)text, src_len);
                !!! A NUL ends each text: a reader takes it as a string and walks its
                !!! lines without carrying a length. The length is the text alone, so
                !!! the byte is not part of it.
                pb_push(t_src, 0);
            }
        }
        cmp_dbg_w32(t_files, src_len);
        cmp_dbg_w32(t_files, src_off);
        df = df.next;
    }

    !!! VARS: the locals of every function, an entry of eight bytes each and the
    !!! count of them first.
    @CgStrNameOffs by_name = cmp_dbg_funcs_by_name();
    int n_vars = 0;
    @CgStrNameOffs vf = by_name;
    while vf != null {
        @CgNameOff v = vf.v;
        while v != null {
            n_vars = n_vars + 1;
            v = v.next;
        }
        vf = vf.next;
    }
    cmp_dbg_w32(t_vars, n_vars);
    @CgStrInt var_first = null;
    @CgStrInt var_count = null;
    vf = by_name;
    while vf != null {
        !!! The count is the first four bytes of the table, and an entry is eight.
        int first = (t_vars.len - 4) / 8;
        int cnt = 0;
        @CgNameOff v = vf.v;
        while v != null {
            cnt = cnt + 1;
            v = v.next;
        }
        var_first = cg_strint_set(var_first, vf.key, first);
        var_count = cg_strint_set(var_count, vf.key, cnt);
        v = vf.v;
        while v != null {
            cmp_dbg_w32(t_vars, cmp_dbg_str_off(v.name));
            cmp_dbg_w32(t_vars, v.off);
            v = v.next;
        }
        vf = vf.next;
    }

    !!! SIGS: the return type and every parameter of every function, for a
    !!! decompiler. The type is the one byte the signature files use.
    int n_sigs = 0;
    @CgFuncSig sg = cg_func_signatures;
    while sg != null {
        n_sigs = n_sigs + 1;
        sg = sg.next;
    }
    cmp_dbg_w32(t_sigs, n_sigs);
    @CgStrInt sig_idx = null;
    int si = 0;
    sg = cg_func_signatures;
    while sg != null {
        cmp_dbg_w32(t_sigs, cmp_dbg_str_off(sg.name));
        pb_push(t_sigs, cg_vbmeta_type(sg.ret_type));
        cmp_dbg_w32(t_sigs, cn_str_n(sg.param_names));
        @CmpStrNode pn = sg.param_names;
        @CmpTypeNode pt = sg.param_types;
        while pn != null {
            cmp_dbg_w32(t_sigs, cmp_dbg_str_off(pn.s));
            if pt != null {
                pb_push(t_sigs, cg_vbmeta_type(pt.ty));
                pt = pt.next;
            } else {
                pb_push(t_sigs, 0);
            }
            pn = pn.next;
        }
        sig_idx = cg_strint_set(sig_idx, sg.name, si);
        si = si + 1;
        sg = sg.next;
    }

    !!! FUNCS: every function with the range of its body, where it was written, its
    !!! variables and its signature. Entry of 36 bytes: name, the two addresses, the
    !!! file, the line, the column, the first variable, how many of them, and the
    !!! signature (all ones when the function has none).
    cmp_dbg_w32(t_funcs, cg_dbg_funcs.len);
    int fi = 0;
    while fi < cg_dbg_funcs.len {
        CgDbgFunc fn = cg_dbg_funcs.get(fi);
        @CgStrInt vfirst = cg_strint_find(var_first, fn.name);
        @CgStrInt vcount = cg_strint_find(var_count, fn.name);
        @CgStrInt sidx = cg_strint_find(sig_idx, fn.name);
        cmp_dbg_w32(t_funcs, cmp_dbg_str_off(fn.name));
        cmp_dbg_w32(t_funcs, PEW_TEXT_RVA + fn.start);
        cmp_dbg_w32(t_funcs, PEW_TEXT_RVA + fn.stop);
        cmp_dbg_w32(t_funcs, fn.file);
        cmp_dbg_w32(t_funcs, fn.line);
        cmp_dbg_w32(t_funcs, fn.col);
        if vfirst != null {
            cmp_dbg_w32(t_funcs, vfirst.v);
        } else {
            cmp_dbg_w32(t_funcs, 0);
        }
        if vcount != null {
            cmp_dbg_w32(t_funcs, vcount.v);
        } else {
            cmp_dbg_w32(t_funcs, 0);
        }
        if sidx != null {
            cmp_dbg_w32(t_funcs, sidx.v);
        } else {
            !!! -1: no signature for this function, the four bytes all ones.
            cmp_dbg_w32(t_funcs, -1);
        }
        fi = fi + 1;
    }

    !!! LINES: address range -> file, line, column. Entry of 20 bytes.
    cg_dbg_lines_final();
    cmp_dbg_w32(t_lines, cg_dbg_lines_sorted.len);
    int li = 0;
    while li < cg_dbg_lines_sorted.len {
        CgDbgLine ln = cg_dbg_lines_sorted.get(li);
        cmp_dbg_w32(t_lines, PEW_TEXT_RVA + ln.start);
        cmp_dbg_w32(t_lines, PEW_TEXT_RVA + ln.stop);
        cmp_dbg_w32(t_lines, ln.file);
        cmp_dbg_w32(t_lines, ln.line);
        cmp_dbg_w32(t_lines, ln.col);
        li = li + 1;
    }

    !!! The header, the table of contents and the tables themselves. The SOURCE
    !!! table is only written when -dsrc embedded the sources: a reader that finds no
    !!! entry for it knows the texts are not there, and the block of an ordinary `-d`
    !!! build keeps the bytes it had.
    int toc_off = 24;
    int toc_n = 6;
    if g_dsrc {
        toc_n = 7;
    }
    int base = toc_off + toc_n * 16;
    @PEBuf toc = pw_new_buf();
    @PEBuf body = pw_new_buf();
    cmp_dbg_tab(toc, body, 1, t_files, base);
    cmp_dbg_tab(toc, body, 2, t_funcs, base);
    cmp_dbg_tab(toc, body, 3, t_lines, base);
    cmp_dbg_tab(toc, body, 4, t_vars, base);
    cmp_dbg_tab(toc, body, 5, t_sigs, base);
    cmp_dbg_tab(toc, body, 6, cmp_dbg_strings, base);
    if g_dsrc {
        cmp_dbg_tab(toc, body, 7, t_src, base);
    }

    @PEBuf dbg = pw_new_buf();
    pb_pushc(dbg, 'B');
    pb_pushc(dbg, 'D');
    pb_pushc(dbg, 'B');
    pb_pushc(dbg, 'G');
    cmp_dbg_w32(dbg, 1);
    !!! Flags: bit0 says the SOURCE table carries the text of every file.
    if g_dsrc {
        cmp_dbg_w32(dbg, 1);
    } else {
        cmp_dbg_w32(dbg, 0);
    }
    cmp_dbg_w32(dbg, toc_off);
    cmp_dbg_w32(dbg, toc_n);
    cmp_dbg_w32(dbg, base + body.len);
    pb_add_raw(dbg, toc.data, toc.len);
    pb_add_raw(dbg, body.data, body.len);
    !!! The block goes into its own `.bdebug` section, not into .rdata: it is read by
    !!! signature, and no address the code was patched with points into it, so adding
    !!! it as a section leaves every other RVA alone.
    pw_set_debug_bytes(dbg.data, dbg.len);
}

!!! ---- the compile ----

!!! An alignment the writer can lay the image out with: a power of two from 0x200
!!! (the smallest the format allows) up to 0x10000.
bool cmp_align_ok -> int a {
    if a < 0x200 || a > 0x10000 {
        return false;
    }
    return (a & (a - 1)) == 0;
}

!!! A number as the hex text a warning prints it with, with no leading zeros: the
!!! same text the C++ chain writes, so the two answer a command line identically.
str cmp_hex -> int v {
    str digits = "0123456789ABCDEF";
    str out = "";
    int started = 0;
    int i = 28;
    while i >= 0 {
        int nib = (v >> i) & 15;
        if nib != 0 || started != 0 || i == 0 {
            out = out + (str)digits[nib];
            started = 1;
        }
        i = i - 4;
    }
    return out;
}

!!! A copy of `s[from .. to)`: the name of one line of a --def file.
str cmp_text_slice -> str s, int from, int to {    @char cell;
    cg_balloc(@cell, to - from + 1);
    int i = from;
    while i < to {
        cell[i - from] = s[i];
        i = i + 1;
    }
    cell[to - from] = (char)0;
    return (str)cell;
}

!!! The function of that name, or 0 when the program has none. The table is the one
!!! the debug block and the DLL export list are built from.
int cmp_func_lookup -> str name {
    int kv = cg_func_first();
    while kv != 0 {
        if pe_eq(cg_func_name(kv), name) {
            return kv;
        }
        kv = cg_func_next(kv);
    }
    return 0;
}

!!! The two options that name a function rather than an address: --def=<file> adds
!!! the exports its lines name and --entry=<name> sets the entry point. Both are
!!! resolved against the function table, which is what ties a name to the offset the
!!! code was written at. A line may be blank, a `#` comment, or the word EXPORTS.
bool cmp_apply_names {
    if pe_len(pw_def_file) > 0 {
        @void f = getFile(pw_def_file, "rb");
        if f == null {
            g_error = g_infile + ": error: cannot read '" + pw_def_file + "'";
            return false;
        }
        str text = readFile(@f, -1, -1);
        int n = pe_len(text);
        int i = 0;
        int st = 0;
        while i <= n {
            char c = (char)0;
            if i < n {
                c = text[i];
            }
            if c == '\n' || i == n {
                int a = st;
                while a < i && (text[a] == ' ' || text[a] == '\t' || text[a] == 13) {
                    a = a + 1;
                }
                int z = a;
                while z < i && text[z] != ' ' && text[z] != '\t' && text[z] != ',' && text[z] != 13 {
                    z = z + 1;
                }
                if z > a {
                    str name = cmp_text_slice(text, a, z);
                    if name[0] != '#' && !pe_eq(name, "EXPORTS") {
                        int hit = cmp_func_lookup(name);
                        if hit == 0 {
                            g_error = g_infile + ": error: --def names '" + name +
                                      "', which is not a function of this program";
                            return false;
                        }
                        pw_add_export(name, PEW_TEXT_RVA + cg_func_off(hit));
                    }
                }
                st = i + 1;
            }
            i = i + 1;
        }
    }
    if pe_len(pw_entry_opt) > 0 {
        if pw_entry_opt[0] == '0' {
            pw_set_entry(pw_opt_num(pw_entry_opt));
        } else {
            int hit = cmp_func_lookup(pw_entry_opt);
            if hit == 0 {
                g_error = g_infile + ": error: --entry names '" + pw_entry_opt +
                          "', which is not a function of this program";
                return false;
            }
            pw_set_entry(PEW_TEXT_RVA + cg_func_off(hit));
        }
    }
    return true;
}

!!! ---- the reports built from the code generator's own tables ----
!!!
!!! --frame-report, --calls-report and --coverage answer questions only the code
!!! generator can: the frame of a function, the call sites it emitted and the
!!! counters it installed. The text is built here, once the code is generated and
!!! the layout is settled, and handed to the writer with pw_add_report; the writer
!!! knows where the counters landed and writes the files.

!!! A signed offset the way --frame-report prints it: the sign is always there, so a
!!! slot above rbp and one below it read apart at a glance.
str cmp_signed -> int v {
    if v < 0 {
        return "-" + (str)(0 - v);
    }
    return "+" + (str)v;
}

!!! The name of the function whose body starts at `off`, or an empty text.
str cmp_func_name_of_off -> int off {
    int id = cg_func_first();
    while id != 0 {
        if cg_func_off(id) == off {
            return cg_func_name(id);
        }
        id = cg_func_next(id);
    }
    return "";
}

!!! The path of file id `id` in the line table, or `?` when the table has no such
!!! entry. The FILES table is the same list both chains write.
str cp_dbg_file_at -> int id {
    if id < 0 {
        return "?";
    }
    @CmpStrNode f = cp_dbg_files;
    int i = 0;
    while f != null {
        if i == id {
            return f.s;
        }
        i = i + 1;
        f = f.next;
    }
    return "?";
}

!!! One line per function: its range, what its frame costs and its slots. The
!!! parameters come from the table the frame filled; the locals of a body are only
!!! recorded by a `-d` build, which is why that part of the line can be absent.
str cmp_frames_report {
    vector(int) ids;
    int id = cg_func_first();
    while id != 0 {
        ids.add(id);
        id = cg_func_next(id);
    }
    str out = "";
    int i = 0;
    while i < ids.len {
        int fid = ids.get(i);
        str nm = cg_func_name(fid);
        int start = PEW_TEXT_RVA + cg_func_off(fid);
        int stop = PEW_TEXT_RVA + cg_code_size();
        if i + 1 < ids.len {
            stop = PEW_TEXT_RVA + cg_func_off(ids.get(i + 1));
        }
        out = out + pw_hex8(start) + "  " + pw_hex8(stop) + "  " + nm +
              "  frame=" + (str)cg_func_frame_get(nm);
        @CgNameOff pi = null;
        @CgStrNameOffs ps = cg_strnameoffs_find(cg_func_params, nm);
        if ps != null {
            pi = ps.v;
        }
        if pi != null {
            out = out + "  params:";
            @CgNameOff p = pi;
            while p != null {
                out = out + " " + p.name + "=" + cmp_signed(p.off);
                p = p.next;
            }
        }
        @CgStrNameOffs vs = cg_strnameoffs_find(cg_func_vars, nm);
        if vs != null {
            str loc = "";
            @CgNameOff v = vs.v;
            while v != null {
                bool is_param = false;
                @CgNameOff p2 = pi;
                while p2 != null {
                    if pe_eq(p2.name, v.name) {
                        is_param = true;
                    }
                    p2 = p2.next;
                }
                if !is_param {
                    loc = loc + " " + v.name + "=" + cmp_signed(v.off);
                }
                v = v.next;
            }
            if !pe_eq(loc, "") {
                out = out + "  slots:" + loc;
            }
        }
        out = out + "\n";
        i = i + 1;
    }
    return out;
}

!!! One line per call site: where it stands, who calls and who is called. A call the
!!! emitter knew the symbol of says it; one it only knew the target of is named from
!!! the function table, or `sub_0x...` when the target is one of the compiler's own
!!! helpers, which belong to no function of the program.
str cmp_calls_report {
    str out = "";
    int i = 0;
    while i < cg_call_sites.len {
        CgCallSite s = cg_call_sites.get(i);
        str callee = s.callee;
        if pe_eq(callee, "") {
            str nm = cmp_func_name_of_off(s.target);
            if pe_eq(nm, "") {
                callee = "sub_" + pw_hex8(PEW_TEXT_RVA + s.target);
            } else {
                callee = nm;
            }
        }
        str caller = s.caller;
        if pe_eq(caller, "") {
            caller = "?";
        }
        out = out + pw_hex8(PEW_TEXT_RVA + s.at_off) + "  " + caller + "  ->  " + callee + "\n";
        i = i + 1;
    }
    return out;
}

!!! One line per counter: its index, the address it lives at and the function it
!!! counts, with where that function was written when the build carries a line
!!! table.
str cmp_coverage_report -> int base {
    str out = "";
    int i = 0;
    while i < cg_cov_sites.len {
        CgCovSite s = cg_cov_sites.get(i);
        str at = "";
        int k = 0;
        while k < cg_dbg_funcs.len {
            CgDbgFunc f = cg_dbg_funcs.get(k);
            if pe_eq(f.name, s.fname) {
                if f.file >= 0 {
                    at = "  " + cp_dbg_file_at(f.file) + ":" + (str)f.line;
                }
                k = cg_dbg_funcs.len;
            } else {
                k = k + 1;
            }
        }
        out = out + (str)i + "  " + pw_hex8(base + i * 8) + "  " + s.fname + at + "\n";
        i = i + 1;
    }
    return out;
}

!!! --coverage: one 8-byte counter per function, in a `.data` section of its own. The
!!! section has to be reserved before the layout is planned, because the code is
!!! patched against that plan; cmp_coverage_patch reads its RVA back after.
void cmp_coverage_section {
    if pe_eq(pw_coverage, "") {
        end;
    }
    int n = cg_cov_sites.len;
    if n == 0 {
        n = 1;
    }
    pw_add_section(".data:" + (str)(n * 8) + ":rw");
}

void cmp_coverage_patch {
    if pe_eq(pw_coverage, "") {
        end;
    }
    int base = pw_section_rva(".data");
    if base != 0 {
        cg_patch_coverage(base);
    }
}

!!! Hand the writer the reports that were asked for. Each walk is over a table of the
!!! code generator in the order it was filled, never over a hash order.
void cmp_build_reports {
    if !pe_eq(pw_frame_report, "") {
        pw_add_report("frames", cmp_frames_report());
    }
    if !pe_eq(pw_calls_report, "") {
        pw_add_report("calls", cmp_calls_report());
    }
    if !pe_eq(pw_coverage, "") {
        pw_add_report("coverage", cmp_coverage_report(pw_section_rva(".data")));
    }
}

!!! The two entry points of cmpl64.cpp, in one: read the .r, parse it, generate the
!!! code, settle the layout, patch the code against it and write the image.
bool cmp_compile {
    !!! The index the parser's keyword table lives in, and the tables of the code
    !!! generator, are started before anything reads them.
    ix_init();
    @void f = getFile(g_infile, "rb");
    if f == null {
        g_error = g_infile + ": error: no such file or directory";
        return false;
    }
    str src = readFile(@f, -1, -1);
    tk_start(src, g_infile);
    cp_keywords_init();
    cp_start(g_infile);
    if !cp_parse() {
        g_error = cp_get_error();
        return false;
    }
    if tk_has_error() {
        g_error = tk_get_error();
        return false;
    }

    pw_create();
    !!! --emit=bin and the RVA it starts at: the writer decides what to produce, so the
    !!! two settings travel with the writer's own state.
    pw_emit_bin = 0;
    if g_emit_bin {
        pw_emit_bin = 1;
    }
    pw_bin_base = g_bin_base;
    pw_emit_elf = 0;
    if g_emit_elf {
        pw_emit_elf = 1;
    }
    pw_multiboot2 = 0;
    if g_multiboot2 {
        pw_multiboot2 = 1;
    }
    pw_multiboot = 0;
    if g_multiboot {
        pw_multiboot = 1;
    }
    pw_elf_base = g_elf_base;
    pw_freestanding = 0;
    if g_freestanding {
        pw_freestanding = 1;
    }
    !!! The generator's own state and its code buffer. The C++ creates both with
    !!! the CodeGenerator (`CodeGenerator gen(pew, file)`); without this the
    !!! constants the code generator works with (the global bias, the temporary
    !!! allowance, the conversion ring) stay zero and the first instruction written
    !!! reads a buffer that was never allocated.
    cg_state_init(g_infile);
    em_buf_new();
    cg_set_no_runtime(g_no_runtime);
    cg_set_static_runtime(g_static_runtime);
    cg_set_unwind(g_unwind);
    cg_set_no_crt_stub(g_no_crt_stub);
    cg_set_no_imports(g_no_imports);
    cg_set_freestanding(g_freestanding);
    cg_set_user_libs(g_user_libs);
    cg_set_pe_type(g_pe_type);
    cg_set_debug_info(g_debug_info);

    !!! The linked DLLs: project ones from --link and system ones from --system,
    !!! then the ones whose code this image carries.
    if !cmp_register_dlls(g_link_dlls, "-link", false) {
        return false;
    }
    if !cmp_register_dlls(g_system_dlls, "-system", true) {
        return false;
    }
    if !cmp_load_embedded(g_embed_dlls) {
        return false;
    }

    cg_set_struct_types(cp_struct_types);
    !!! A `.d` library: a name the source does not define becomes an import the loader patches.
    !!! Set before the bodies are generated, because that is where calls are emitted.
    cg_emit_dyn = g_emit_dyn;
    if !cg_generate(cp_stmts) {
        g_error = cg_stmt_err;
        return false;
    }

    if g_verbose {
        system.out(cg_get_verbose_info());
    }

    !!! The import tables are built and the IAT RVAs assigned before the layout is
    !!! planned, because the code is patched against them.
    pw_finalize_imports();

    !!! The debug block goes into .rdata before the layout is planned: it adds bytes
    !!! to that section, and the planning has to see the final sizes.
    if cg_get_debug_info() {
        cmp_embed_bdbg();
    }

    !!! Settle where the sections land now that the code and every .rdata byte are in
    !!! place, and only then patch: every displacement the code carries points into
    !!! .rdata or .idata, so it has to be written against the final layout. The base
    !!! and the alignments --image-base / --align asked for are settled first, and
    !!! the sections --section reserved are placed with them.
    pw_apply_options();
    !!! The section the coverage counters live in is one more appended section, and
    !!! like the ones --section reserved it is placed before the layout is planned.
    cmp_coverage_section();
    pw_plan_layout(cg_code_size());
    cg_patch_calls();
    cg_patch_blib_imports();
    cg_patch_embedded();
    cmp_coverage_patch();
    cmp_build_reports();

    !!! -S / --emit-asm: the code the generator produced, function by function, one
    !!! instruction per line. The writer does not know the function names - only the
    !!! reports carry them - so the listing is built where the functions are: the
    !!! offsets are the same numbers the export table is built from and the bytes are
    !!! the generated code itself. The instructions are decoded from those bytes
    !!! (bootstrap/backend/disasm.b), so a byte the reader does not know shows as its
    !!! bytes rather than as a wrong mnemonic.
    if pw_emit_asm {
        @char lcode = cg_code_data();
        int ltotal = cg_code_size();
        int lkv = cg_func_first();
        while lkv != 0 {
            int loff = cg_func_off(lkv);
            int lstop = ltotal;
            int lother = cg_func_first();
            while lother != 0 {
                int lo2 = cg_func_off(lother);
                if lo2 > loff && lo2 < lstop {
                    lstop = lo2;
                }
                lother = cg_func_next(lother);
            }
            system.out(pw_hex64((utype longlong)(PEW_TEXT_RVA + loff)), " ",
                       cg_func_name(lkv), " ", (str)(lstop - loff), " bytes\n");
            xd_code = lcode;
            int lb = loff;
            while lb < lstop {
                str lline = xd_disasm(lb, lstop, (utype longlong)(PEW_TEXT_RVA + lb));
                int llen = xd_len;
                if llen <= 0 {
                    llen = 1;
                    lline = xd_byte_line((int)(utype char)lcode[lb] & CHAR_MAX);
                }
                !!! The bytes column: one ` XX` per byte, padded out to thirty
                !!! characters, which is the width the C++ `%-30s` gives it.
                str lbytes = "";
                int lk = lb;
                while lk < lb + llen {
                    str lh = pw_hex8((int)(utype char)lcode[lk] & CHAR_MAX);
                    lbytes = lbytes + " " + pe_sub_to_end(lh, pe_len(lh) - 2);
                    lk = lk + 1;
                }
                while pe_len(lbytes) < 30 {
                    lbytes = lbytes + " ";
                }
                system.out("  ", pw_hex64((utype longlong)(PEW_TEXT_RVA + lb)), ":",
                           lbytes, " ", lline, "\n");
                lb = lb + llen;
            }
            lkv = cg_func_next(lkv);
        }
    }

    !!! --emit=dyn: the import slots go at the end of the code, and nothing may be emitted after
    !!! them, so this is the last thing done to the code buffer.
    if g_emit_dyn {
        cg_dyn_finish();
    }
    pw_set_code(cg_code_data(), cg_code_size());
    pw_set_type(cg_get_pe_type());
    pw_set_no_window_con(g_no_window_con);
    !!! A DLL exports every function that is not local. The export table sorts the
    !!! names before it is written, so the order they are added in does not show.
    if cg_get_pe_type() == 1 {
        int kv = cg_func_first();
        while kv != 0 {
            str kname = cg_func_name(kv);
            if !cg_is_local(kname) {
                pw_add_export(kname, PEW_TEXT_RVA + cg_func_off(kv));
            }
            kv = cg_func_next(kv);
        }
    }
    !!! The exports a --def file names, and the entry point --entry names: both are
    !!! resolved against the functions the front end declared, which is the only
    !!! place a name is tied to an address. `--entry=0x...` is the address itself.
    if !cmp_apply_names() {
        return false;
    }
    !!! --emit=dyn: a `.d` library instead of an image. The functions are the generator's own
    !!! table, walked in the order the bodies were emitted, so the file this writes is the file
    !!! the C++ compiler writes for the same source.
    if g_emit_dyn {
        return pw_write_dyn(g_outfile, g_dyn_name) == 0;
    }    if pw_write(g_outfile) != 0 {
        g_error = g_infile + ": error: failed to write '" + g_outfile + "'";
        return false;
    }

    !!! A DLL also writes its signatures and the side file that lets another image
    !!! place its code into itself (--embed / --static-runtime).
    if cg_get_pe_type() == 1 {
        cg_write_bmeta(g_outfile);
        cg_write_static_dll(g_outfile);
    }
    return true;
}

int main {
    ux_color_init();
    cmp_setup_home();
    str cmd = GetCommandLineA();
    if cmd == null {
        cmp_fail("cannot read the command line");
        return 1;
    }
    split_cmd(cmd);
    int argc = g_args.len;
    int i = 1;
    while i < argc {
        str a = g_args.get(i);
        if pe_eq(a, "--version") || pe_eq(a, "-v") {
            !!! Plain text, no color: the back end is driven by blang.exe and its
            !!! output is read next to the driver's messages. The number and the
            !!! name are the `#replace` macros at the head of this file.
            system.out("cmp.exe " + BLANG_VERSION + " from " + BLANG_BUILD_AUTHOR + "\n");
            return 0;
        } else if pe_eq(a, "--help") {
            cmp_help();
            return 0;
        } else if pe_eq(a, "-o") && i + 1 < argc {
            i = i + 1;
            g_outfile = g_args.get(i);
        } else if pe_eq(a, "--no-runtime") {
            g_no_runtime = true;
        } else if pe_eq(a, "-nopt") {
            !!! Both kinds of shortcut off: the code the back end wrote before any of
            !!! them, for measuring a result that only appears with them.
            cg_nopt_reg = true;
            cg_nopt_asm = true;
        } else if pe_eq(a, "-nopt-reg") {
            cg_nopt_reg = true;
        } else if pe_eq(a, "-nopt-asm") {
            cg_nopt_asm = true;
        } else if pe_eq(a, "--static-runtime") {
            !!! The runtime is embedded by the code generator itself, once, so the
            !!! driver only records the flag: adding it to the embed list here would
            !!! place it before the DLLs --embed names.
            g_static_runtime = true;
        } else if cmp_prefix(a, "--embed=") {
            g_embed_dlls = cmp_list_add(g_embed_dlls, cmp_rest(a, 8));
        } else if cmp_prefix(a, "-l") {
            g_user_libs = cmp_list_add(g_user_libs, cmp_rest(a, 2));
        } else if cmp_prefix(a, "--type=") || cmp_prefix(a, "type=") {
            !!! `type=dll` is how a `#to` line names the placement, and the line is
            !!! handed to this program as it was written (see gn_stage.b): the bare
            !!! spelling and the `--type=` one ask for the same thing.
            int nskip = 5;
            if cmp_prefix(a, "--type=") {
                nskip = 7;
            }
            str t = cmp_rest(a, nskip);
            if pe_eq(t, "console") {
                g_pe_type = 0;
            } else if pe_eq(t, "dll") {
                g_pe_type = 1;
            } else if pe_eq(t, "win") {
                g_pe_type = 2;
            } else if pe_eq(t, "native") || pe_eq(t, "efi") {
                !!! An image that no console host starts: a Windows driver (subsystem
                !!! 1) or a firmware application (subsystem 10). Neither has a CRT, a
                !!! runtime or an entry stub, so those are turned off here rather than
                !!! left for the driver to remember.
                g_pe_type = 0;
                if t[0] == 'n' {
                    pw_subsystem = 1;
                } else {
                    pw_subsystem = 10;
                }
                g_no_crt_stub = true;
                g_no_imports = true;
                g_no_runtime = true;
                !!! A driver and a firmware application are the images the freestanding
                !!! promise is about, so the checks that go with it are on as well.
                g_freestanding = true;
            } else {
                cmp_fail("unknown type '" + t + "'");
                return 1;
            }
        } else if pe_eq(a, "-NO-WINDOW-CON") {
            g_no_window_con = 1;
        } else if pe_eq(a, "--unwind") || pe_eq(a, "-unwind") {
            !!! The prologue is written the way the x64 unwinder reads it.
            g_unwind = true;
        } else if pe_eq(a, "--no-crt-stub") {
            g_no_crt_stub = true;
        } else if pe_eq(a, "--no-imports") {
            g_no_imports = true;
        } else if pe_eq(a, "--freestanding") {
            !!! One flag for the whole set: no runtime, no CRT stub, no imports. What a
            !!! kernel or a firmware entry point is, and the writer checks that the image
            !!! that comes out really is self-contained.
            g_freestanding = true;
            g_no_runtime = true;
            g_no_crt_stub = true;
            g_no_imports = true;
        } else if pe_eq(a, "--emit=bin") {
            !!! The sections as raw bytes, no PE headers: a boot sector or a flat image.
            g_emit_bin = true;
        } else if pe_eq(a, "--emit=elf") {
            !!! An ELF64 image: what a multiboot2 bootloader loads.
            g_emit_elf = true;
        } else if pe_eq(a, "--emit=dyn") {
            !!! A `.d` dynamic library: the code generator's functions written into the framing
            !!! the system's loader reads, then encoded. No image to start and no imports.
            g_emit_dyn = true;
            g_no_imports = true;
            g_no_crt_stub = true;
            g_no_runtime = true;
        } else if cmp_prefix(a, "--dyn-name=") {
            g_dyn_name = cmp_rest(a, 11);
        } else if pe_eq(a, "--multiboot2") {
            !!! The header GRUB scans the first 32 KiB of the file for (--emit=elf).
            g_multiboot2 = true;
        } else if pe_eq(a, "--multiboot") {
            !!! The v1 header: what QEMU's own -kernel loader reads, and GRUB too.
            g_multiboot = true;
        } else if cmp_prefix(a, "--elf-base=") {
            g_elf_base = pw_opt_num(cmp_rest(a, 11));
        } else if cmp_prefix(a, "--bin-base=") {
            g_bin_base = pw_opt_num(cmp_rest(a, 11));
        } else if pe_eq(a, "--subsystem=console") {
            pw_subsystem = 0;
        } else if pe_eq(a, "--subsystem=native") {
            pw_subsystem = 1;
        } else if pe_eq(a, "--subsystem=efi") {
            pw_subsystem = 10;
        } else if pe_eq(a, "--subsystem=windows") || pe_eq(a, "--subsystem=gui") {
            pw_subsystem = 2;
        } else if cmp_prefix(a, "--subsystem=") {
            cmp_fail("unknown subsystem '" + cmp_rest(a, 12) + "'");
            return 1;
        } else if cmp_prefix(a, "--image-base=") {
            pw_image_base_opt = pw_opt_num64(cmp_rest(a, 13));
        } else if cmp_prefix(a, "--align=") {
            !!! The alignment the image is laid out with, for a tool that has a reason
            !!! of its own. A section alignment other than the 0x1000 the toolchain
            !!! assumes can make an image Windows refuses to load - the first section
            !!! sits at 0x1000 and every RVA the code was patched with assumes it - and
            !!! --verify says so; writing it anyway is what the option is for.
            int al = pw_opt_num(cmp_rest(a, 8));
            if !cmp_align_ok(al) {
                cmp_fail("--align must be a power of two of at least 0x200 (at most 0x10000)");
                return 1;
            }
            pw_sect_align_opt = al;
            pw_file_align_opt = al;
            if al != 0x1000 {
                system.err("cmp.exe: warning: the section alignment is 0x", cmp_hex(al), "; the first section\n");
                system.err("  sits at 0x1000, so the image may not load (ask --verify)\n");
            }
        } else if cmp_prefix(a, "--section-align=") {
            int al = pw_opt_num(cmp_rest(a, 16));
            if !cmp_align_ok(al) {
                cmp_fail("--section-align must be a power of two of at least 0x200 (at most 0x10000)");
                return 1;
            }
            pw_sect_align_opt = al;
            if al != 0x1000 {
                system.err("cmp.exe: warning: the section alignment is 0x", cmp_hex(al), "; the first section\n");
                system.err("  sits at 0x1000, so the image may not load (ask --verify)\n");
            }
        } else if cmp_prefix(a, "--file-align=") {
            int al = pw_opt_num(cmp_rest(a, 13));
            if !cmp_align_ok(al) {
                cmp_fail("--file-align must be a power of two of at least 0x200 (at most 0x10000)");
                return 1;
            }
            pw_file_align_opt = al;
        } else if pe_eq(a, "--no-unused-imports") {
            !!! Accepted, and answered by --imports-report: the entries nothing calls
            !!! are marked there. Nothing is dropped, in either chain - a shorter table
            !!! would move the IAT slots the code was already patched against (see
            !!! pw_finalize_imports).
        } else if cmp_prefix(a, "--map=") {
            pw_map_file = cmp_rest(a, 6);
        } else if cmp_prefix(a, "--imports-report=") {
            pw_imports_report = cmp_rest(a, 17);
        } else if cmp_prefix(a, "--implib=") {
            pw_implib = cmp_rest(a, 9);
        } else if cmp_prefix(a, "--c-dll-import=") {
            pw_c_dll_import = cmp_rest(a, 15);
        } else if cmp_prefix(a, "-c-dll-import=") {
            !!! The same option with one dash, which is how the debugger's options are
            !!! spelled and what a caller who knows only the name types.
            pw_c_dll_import = cmp_rest(a, 14);
        } else if pe_eq(a, "--stack-check") {
            pw_stack_check = 4096;
        } else if cmp_prefix(a, "--stack-check=") {
            pw_stack_check = pw_opt_num(cmp_rest(a, 14));
        } else if cmp_prefix(a, "--frame-report=") {
            pw_frame_report = cmp_rest(a, 15);
        } else if cmp_prefix(a, "--calls-report=") {
            pw_calls_report = cmp_rest(a, 15);
        } else if cmp_prefix(a, "--coverage=") {
            pw_coverage = cmp_rest(a, 11);
        } else if cmp_prefix(a, "--lib-search=") {
            pw_lib_search = cmp_list_add(pw_lib_search, cmp_rest(a, 13));
        } else if cmp_prefix(a, "--resource=") {
            pw_add_resource_opt(cmp_rest(a, 11));
        } else if cmp_prefix(a, "--manifest=") {
            pw_manifest = cmp_rest(a, 11);
        } else if cmp_prefix(a, "--icon=") {
            pw_icon = cmp_rest(a, 7);
        } else if cmp_prefix(a, "--trap=") {
            pw_trap = cmp_rest(a, 7);
        } else if pe_eq(a, "--verify") {
            pw_verify = true;
        } else if pe_eq(a, "--dump-layout") {
            pw_dump_layout = true;
        } else if cmp_prefix(a, "--entry=") {
            pw_entry_opt = cmp_rest(a, 8);
        } else if cmp_prefix(a, "--dll-flags=") {
            pw_dll_flags = cmp_rest(a, 12);
        } else if cmp_prefix(a, "--section=") {
            pw_add_section(cmp_rest(a, 10));
        } else if cmp_prefix(a, "--def=") {
            pw_def_file = cmp_rest(a, 6);
        } else if pe_eq(a, "--reproducible") {
            !!! The same sources built in another directory have to give the same image;
            !!! the debug block is the one place a directory was written into.
            pw_reproducible = true;
        } else if pe_eq(a, "-S") || pe_eq(a, "--emit-asm") {
            !!! The code the generator produced, printed function by function.
            pw_emit_asm = true;
        } else if pe_eq(a, "-p") || pe_eq(a, "-process") {
            g_verbose = true;
        } else if pe_eq(a, "-d") || pe_eq(a, "-debug") {
            g_debug_info = true;
        } else if pe_eq(a, "-dsrc") {
            !!! -dsrc keeps the source text in the debug block, so a program that is
            !!! moved somewhere else still prints its own lines. It is checked before
            !!! the -d<name> branch below, which every -d... option would fall into.
            g_debug_info = true;
            g_dsrc = true;
        } else if cmp_prefix(a, "-d") {
            !!! -d<name>: dynamically link lib<name>.dll. The same as
            !!! --link=lib<name>.dll, spelled the way the project names its DLLs.
            g_link_dlls = cmp_list_add(g_link_dlls, cmp_dyn_dll_name(cmp_rest(a, 2)));
        } else if cmp_prefix(a, "--link=") {
            g_link_dlls = cmp_list_add(g_link_dlls, cmp_rest(a, 7));
        } else if cmp_prefix(a, "--system=") {
            g_system_dlls = cmp_list_add(g_system_dlls, cmp_rest(a, 9));
        } else if pe_eq(a, "-system") && i + 1 < argc {
            i = i + 1;
            g_system_dlls = cmp_list_add(g_system_dlls, g_args.get(i));
        } else if pe_len(a) > 0 && a[0] == '-' {
            cmp_fail("unknown option '" + a + "'");
            return 1;
        } else {
            g_infile = a;
        }
        i = i + 1;
    }

    if pe_eq(g_infile, "") {
        cmp_fail("no input file");
        return 1;
    }

    !!! With no entry stub, nothing runs main and nothing calls ExitProcess: the
    !!! image starts at the function --entry names. An image with neither is an image
    !!! that starts nowhere, so say so here rather than write one. A `.d` library is not an
    !!! image - the loader calls its exports and nothing starts it - so it is exempt.
    if g_no_crt_stub && pe_len(pw_entry_opt) == 0 && !g_emit_dyn {
        cmp_fail("--no-crt-stub needs --entry=<function>: nothing else starts the image");
        return 1;
    }

    !!! An image with no import table cannot reach a runtime or a linked DLL: every call
    !!! into one is a call through the import table of this image, which is not there.
    if g_no_imports {
        if g_static_runtime {
            cmp_fail("--static-runtime needs the runtime's imports, and --no-imports writes none");
            return 1;
        }
        if !pe_eq(g_link_dlls, "") || !pe_eq(g_user_libs, "") || !pe_eq(g_embed_dlls, "") {
            cmp_fail("a linked DLL is reached through the import table of this image, and --no-imports writes none");
            return 1;
        }
    }
    if g_emit_bin && !g_no_imports {
        cmp_fail("--emit=bin writes no import table, so it needs --no-imports (or --type=native/efi)");
        return 1;
    }
    if g_emit_elf && !g_no_imports {
        cmp_fail("--emit=elf writes no import table, so it needs --no-imports (or --type=native/efi)");
        return 1;
    }

    !!! A console is only in the way of a window program: the flag says the output
    !!! must not get one, and a console program cannot be built without one. The
    !!! check is here and not at the flag, because --type may come after it.
    if g_no_window_con != 0 && g_pe_type != 2 {
        cmp_fail("-NO-WINDOW-CON is only for a window program (--type=win)");
        return 1;
    }

    if g_verbose {
        @void cell;
        cg_balloc(@cell, 1024);
        int n = GetModuleFileNameA(null, (str)cell, 1024);
        if n > 0 && n < 1024 {
            system.out("COLLECT_CMPL=", (str)cell, "\n");
        }
        @void cell2;
        cg_balloc(@cell2, 1024);
        int an = GetFullPathNameA(g_infile, 1024, (str)cell2, null);
        if an > 0 && an < 1024 {
            system.out("TARGET=", (str)cell2, "\n");
        }
    }

    if !cmp_compile() {
        system.err(g_error, "\n");
        return 1;
    }
    return 0;
}
