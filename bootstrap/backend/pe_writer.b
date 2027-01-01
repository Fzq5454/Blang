#once

#head "limits"

!~
 ~  bootstrap/backend/pe_writer.b: the PE64+ writer.
 ~
 ~  It is the port of write64.cpp and write64.h: the four section buffers, the
 ~  import and export tables, the section layout and the headers of the image.
 ~
 ~  The C++ keeps the state in a PEWriter object reached through an opaque handle;
 ~  here cmp.exe is one program with one writer, so the same state is a set of
 ~  globals and the public functions of the C++ API keep their names as `pw_*`.
 ~
 ~  The bytes are written with WriteFile rather than through the fileio runtime:
 ~  that one writes a text up to its NUL, and an image is full of NULs.
 ~!

#head "stdsrt"
#head "cmp_text"
#head "vector"

!!! A growable block of bytes: the same shape as the emitter's buffer, but the
!!! writer keeps four of them and every function takes the one it works on. The
!!! type owns the bytes - `data`, `len` and `cap` are its state and the operations
!!! on it are its methods, declared here and defined under the type - while the
!!! `pb_*` names the rest of the writer calls stay as one-line forwarders.
!!! `data` and `len` are public because the writer reads them all over: a section
!!! buffer's bytes and its length are what the image is copied from. `cap` is the
!!! one piece of state nothing outside the type touches, so it is private.
type PEBuf {
    @char data;
    int len;
    private int cap;

    !!! A buffer that is declared starts empty and asks the heap for its block on the
    !!! first write. The fields of an `init` body are written with their bare names,
    !!! the way a method body names them (`name = "none";` in the language's own
    !!! regression test).
    init PEBuf {
        data = null;
        len = 0;
        cap = 0;
    }

    !!! A declared buffer gives its block back when it goes out of scope. A block that
    !!! came from `malloc` (`pw_new_buf`) has no lifetime of its own and is released by
    !!! the caller, and a buffer with no block yet has nothing to give back.
    destruct PEBuf {
        @char old = data;
        if cap > 0 {
            unlink(@old);
        }
    }

    !!! An empty buffer for a block that came from `malloc`, on which no initialiser of
    !!! the language runs.
    public stub void setup;

    !!! Room for `need` more bytes: the block is replaced by one that holds them.
    public stub void reserve -> int need;

    !!! One byte `v` appended.
    public stub void push -> int v;

    !!! One byte that is written as a character literal, which is the magic at the head
    !!! of a side file: `push` takes an int and a literal is a char.
    public stub void pushc -> char c;

    !!! Two bytes at `pos`, little-endian.
    public stub void put16 -> int pos, int v;

    !!! Four bytes at `pos`, little-endian.
    public stub void put32 -> int pos, int v;

    !!! Eight bytes at `pos`, little-endian.
    public stub void put64 -> int pos, longlong v;

    !!! Two bytes appended.
    public stub void add16 -> int v;

    !!! Four bytes appended.
    public stub void add32 -> int v;

    !!! Eight bytes appended.
    public stub void add64 -> longlong v;

    !!! Append `n` bytes read from `p`.
    public stub void add_raw -> @char p, int n;

    !!! Append a text and the NUL that ends it, which is what a name in a table is.
    public stub void add_str -> str s;
};

@PEBuf pw_new_buf {
    PEBuf proto;
    @PEBuf b;
    malloc(@b, size proto);
    b.setup();
    return b;
}

!!! The buffer is handed to the caller, which is the one that grows and releases it:
!!! the `malloc`/`unlink` pairing check of `stdsrt` reads the allocation here as an
!!! unpaired one. `NOWARN` keeps that report - and every other warning about this
!!! body - out of the build.
attribute pw_new_buf: NOWARN

!!! ---- the buffer's own methods ----

void PEBuf.setup {
    self.data = null;
    self.len = 0;
    self.cap = 0;
}

void PEBuf.reserve -> int need {
    if self.len + need <= self.cap {
        end;
    }
    int want = self.cap * 2;
    if want < self.len + need {
        want = self.len + need;
    }
    if want < 64 {
        want = 64;
    }
    @void cell;
    malloc(@cell, want);
    @char nb = (@char)cell;
    @char src = self.data;
    int i = 0;
    while i < self.len {
        nb[i] = src[i];
        i = i + 1;
    }
    @char old = self.data;
    if self.cap > 0 {
        unlink(@old);
    }
    self.data = nb;
    self.cap = want;
}

void PEBuf.push -> int v {
    !!! A bare call is a call to another method of this type: `push` reserves the
    !!! byte through `reserve` and never touches `cap` itself.
    reserve(1);
    @char d = self.data;
    d[self.len] = (char)v;
    self.len = self.len + 1;
}

void PEBuf.pushc -> char c {
    push((int)c);
}

void PEBuf.put16 -> int pos, int v {
    @char d = self.data;
    d[pos] = (char)(v & CHAR_MAX);
    d[pos + 1] = (char)((v >> 8) & CHAR_MAX);
}

void PEBuf.put32 -> int pos, int v {
    @char d = self.data;
    d[pos] = (char)(v & CHAR_MAX);
    d[pos + 1] = (char)((v >> 8) & CHAR_MAX);
    d[pos + 2] = (char)((v >> 16) & CHAR_MAX);
    d[pos + 3] = (char)((v >> 24) & CHAR_MAX);
}

void PEBuf.put64 -> int pos, longlong v {
    @char d = self.data;
    int i = 0;
    while i < 8 {
        d[pos + i] = (char)((v >> (i * 8)) & CHAR_MAX);
        i = i + 1;
    }
}

void PEBuf.add16 -> int v {
    reserve(2);
    put16(self.len, v);
    self.len = self.len + 2;
}

void PEBuf.add32 -> int v {
    reserve(4);
    put32(self.len, v);
    self.len = self.len + 4;
}

void PEBuf.add64 -> longlong v {
    reserve(8);
    put64(self.len, v);
    self.len = self.len + 8;
}

void PEBuf.add_raw -> @char p, int n {
    reserve(n);
    @char d = self.data;
    int i = 0;
    while i < n {
        d[self.len + i] = p[i];
        i = i + 1;
    }
    self.len = self.len + n;
}

void PEBuf.add_str -> str s {
    int n = pe_len(s);
    reserve(n + 1);
    @char d = self.data;
    int i = 0;
    while i < n {
        d[self.len + i] = s[i];
        i = i + 1;
    }
    d[self.len + n] = (char)0;
    self.len = self.len + n + 1;
}

!!! ---- the names the writer calls ----
!!! Every operation that used to be a free function taking `@PEBuf` keeps its name
!!! and its signature here, one line forwarding to the method of the type, so no
!!! call site outside this file changes.

void pb_reserve -> @PEBuf b, int need {
    b.reserve(need);
}

void pb_push -> @PEBuf b, int v {
    b.push(v);
}

void pb_pushc -> @PEBuf b, char c {
    b.pushc(c);
}

void pb_put16 -> @PEBuf b, int pos, int v {
    b.put16(pos, v);
}

void pb_put32 -> @PEBuf b, int pos, int v {
    b.put32(pos, v);
}

void pb_put64 -> @PEBuf b, int pos, longlong v {
    b.put64(pos, v);
}

void pb_add16 -> @PEBuf b, int v {
    b.add16(v);
}

void pb_add32 -> @PEBuf b, int v {
    b.add32(v);
}

void pb_add64 -> @PEBuf b, longlong v {
    b.add64(v);
}

void pb_add_raw -> @PEBuf b, @char p, int n {
    b.add_raw(p, n);
}

void pb_add_str -> @PEBuf b, str s {
    b.add_str(s);
}

!!! ---- the writer's state ----

!!! 0 console, 1 dll, 2 win.
int pw_type;

!!! A window program built without a console window: the subsystem field then says
!!! GUI, and the loader allocates no console for the program.
int pw_no_window_con;

@PEBuf pw_text;
@PEBuf pw_rdata;
@PEBuf pw_idata;
@PEBuf pw_edata;
!!! The debug block of a `-d` image. It is a section of its own (`.bdebug`): the
!!! debugger finds it by its signature and nothing else in the image refers to it,
!!! so it is written beside the other sections instead of inside .rdata.
@PEBuf pw_ddata;

type PEImport {
    str dll;
    str fname;
    int iat_rva;
    bool used;
    @PEImport next;
};

type PEExport {
    str name;
    int rva;
    @PEExport next;
};

@PEImport pw_imports;
@PEExport pw_exports;

!!! ---- what the driver asked for ----
!!!
!!! The mirror of write64.h's CmpOptions: one table the driver fills from its own
!!! command line and the writer reads. Everything here defaults to the behaviour the
!!! image has always had, so a build that names none of these options writes the same
!!! bytes as before.
int pw_subsystem = -1;            !!! -1: whatever the PE type says
utype longlong pw_image_base_opt; !!! 0: the default of the type
int pw_sect_align_opt;            !!! 0: 0x1000
int pw_file_align_opt;            !!! 0: 0x200
str pw_entry_opt = "";            !!! --entry=<rva|function name>
str pw_dll_flags = "";            !!! --dll-flags=+aslr,-nx,...
str pw_def_file = "";             !!! --def=<file>
str pw_map_file = "";             !!! --map=<file>
str pw_imports_report = "";       !!! --imports-report=<file>
str pw_implib = "";               !!! --implib=<file>
str pw_c_dll_import = "";         !!! --c-dll-import=<file>: a GNU ld import library
str pw_trap = "";                 !!! --trap=entry,return,access: where an int3 goes
int pw_stack_check;               !!! --stack-check[=<n>]: probe a frame this big or bigger
bool pw_verify;                   !!! --verify: read the image back and check it
bool pw_dump_layout;              !!! --dump-layout: print what it was laid out with
!!! --reproducible: the debug block names each source by its file name alone, so two
!!! builds of the same sources in different directories write the same bytes. Every
!!! other field of the image is already independent of where and when it was built:
!!! the time stamps are all zero and no path is embedded anywhere else.
bool pw_reproducible;
!!! -S / --emit-asm: print the code the generator produced, function by function. It
!!! is not a disassembly - nothing decodes an instruction - so what it shows is where
!!! each function starts, how long it is and the bytes themselves.
bool pw_emit_asm;
int pw_entry_rva;                 !!! the entry point once it is resolved
!!! The three reports only the code generator can fill: it holds the functions,
!!! their frames, the call sites and the counters. cmp.b builds the text and hands
!!! it over; the writer writes the files, because the RVAs of the counters are
!!! settled by the time it runs.
str pw_frame_report = "";         !!! --frame-report=<file>
str pw_calls_report = "";         !!! --calls-report=<file>
str pw_coverage = "";             !!! --coverage=<file>
str pw_rep_frames = "";
str pw_rep_calls = "";
str pw_rep_coverage = "";
str pw_rep_functions = "";
!!! --lib-search=<dir> (may repeat): one space-separated list of directories a
!!! `-l<name>` is looked for in as well as lib/ under BLANG_HOME.
str pw_lib_search = "";
!!! The resources: --manifest / --icon are one apiece and --resource repeats, so
!!! the three end up in one list of specs.
str pw_manifest = "";             !!! --manifest=<file|embed>
str pw_icon = "";                 !!! --icon=<file>
vector(str) pw_resource_opts;     !!! --resource=<type>:<name>=<file>
str pw_rsrc_error = "";           !!! the one that could not be read, if any

!!! The alignments and the base the layout is made with: `--align`, `--image-base`.
int pw_sect_align = 0x1000;
int pw_file_align = 0x200;
utype longlong pw_image_base = 0x140000000;
str pw_export_name = "";

!!! A section the driver reserved with --section=<name>:<size>[:<flags>]. It goes
!!! after every section the image already has, so growing it moves no address.
type PwSec {
    str name;
    int bytes;
    int chars;
    int rva;
    @PwSec next;
};

@PwSec pw_secs;

!!! One resource of the `.rsrc` section: what it is filed under (a type and a name,
!!! each an id or a text), the bytes, and where its data entry and its data stand
!!! inside the section. The data entry carries an RVA, so it is patched once the
!!! section has one.
type PwRes {
    int type_id;
    str type_str;
    int name_id;
    str name_str;
    @PEBuf data;
    int entry_at;
    int data_at;
};

vector(PwRes) pw_res;
@PEBuf pw_rsrc;
int pw_rsrc_rva;

!!! One more `--resource` spec. cmp.b collects them in the order it reads them.
void pw_add_resource_opt -> str spec {
    pw_resource_opts.add(spec);
}

!!! Where the sections land. They used to sit at fixed one-page addresses (.rdata
!!! 0x11000, .idata 0x12000, .edata 0x13000), which only holds while every section
!!! fits in a page. A signature file like kernel32's makes .idata tens of kilobytes,
!!! and then it ran into the sections after it: overlapping sections and a
!!! SizeOfImage too small for the last one, which the loader rejects with
!!! 0xC000007B. The layout is planned from the sizes as they stand, and the two
!!! sections that carry RVAs are built again once it is known.
int pw_text_vsize;
int pw_rdata_rva;
int pw_idata_rva;
int pw_edata_rva;
int pw_ddata_rva;
!!! --type=efi: the relocation directory the firmware insists on. It carries no real
!!! fixup - the code is position independent of where it is loaded - but an image
!!! without one is refused, so one block of ABSOLUTE entries covers the image.
@PEBuf pw_reloc;
int pw_reloc_rva;
!!! --emit=bin: write the code as raw bytes instead of a PE image, starting at
!!! `pw_bin_base` (the entry point when it is 0). A boot sector or a flat image.
int pw_emit_bin;
int pw_bin_base;

!!! ---- the x64 unwind table (-unwind) ----
!!!
!!! One record per function of the image. `.xdata` holds the UNWIND_INFO blobs and
!!! `.pdata` the RUNTIME_FUNCTION array that points at them; the Exception Directory
!!! (data directory entry 3) names `.pdata`. The prologue every function gets is fixed
!!! (push rbp; mov rbp,rsp; push rbx; push rsi; push rdi; sub rsp,N), so its codes are
!!! the same six slots per function and the offsets are the same numbers.
type PwUnwind {
    int start;
    !!! `end` is a keyword of the language, so the address after the function is
    !!! called `finish` here.
    int finish;
    int frame;
    int prolog;
    bool frame_ptr;
    bool naked;
    @PwUnwind next;
};

@PwUnwind pw_unwinds;
@PwUnwind pw_unwinds_tail;
@PEBuf pw_pdata;
@PEBuf pw_xdata;
int pw_pdata_rva;
int pw_xdata_rva;
!!! Where each record's UNWIND_INFO stands in `.xdata`, in the order of the records.
!!! A global array because a body of the compiler itself can hold thousands of
!!! functions and the table is built once per image.
int pw_unwind_offs[8192];
!!! The codes of one UNWIND_INFO while it is built: the offset of the end of the
!!! instruction, the op, its info, and the extra size slot of ALLOC_LARGE (-1 when the
!!! code has none). Globals because a body of the language has no room for four arrays.
int pw_unw_at[16];
int pw_unw_op[16];
int pw_unw_in[16];
int pw_unw_ext[16];

void pw_add_unwind_func -> int start, int finish, int frame, int prolog,
                           bool frame_ptr, bool naked {
    PwUnwind proto;
    @PwUnwind u;
    malloc(@u, size proto);
    u.start = PEW_TEXT_RVA + start;
    u.finish = PEW_TEXT_RVA + finish;
    u.frame = frame;
    u.prolog = prolog;
    u.frame_ptr = frame_ptr;
    u.naked = naked;
    u.next = null;
    if pw_unwinds_tail == null {
        pw_unwinds = u;
    } else {
        pw_unwinds_tail.next = u;
    }
    pw_unwinds_tail = u;
}

int PEW_TEXT_RVA;

!!! Two helpers of the option texts are used before they are defined - the section
!!! list is filled from the command line at the head of the file and the header
!!! builder reads the DLL flags: in b a function has to be declared first, and a
!!! `stub` is that declaration.
stub int pw_opt_num -> str s;
stub utype longlong pw_opt_num64 -> str s;
stub int pw_dll_flags_apply -> int base;
stub bool pw_name_eq -> str s, int from, int to, str lit;

void pw_create {
    pw_text = pw_new_buf();
    pw_rdata = pw_new_buf();
    pw_idata = pw_new_buf();
    pw_edata = pw_new_buf();
    pw_ddata = pw_new_buf();
    pw_rsrc = pw_new_buf();
    pw_reloc = pw_new_buf();
    pw_reloc_rva = 0;
    pw_unwinds = null;
    pw_unwinds_tail = null;
    pw_pdata = pw_new_buf();
    pw_xdata = pw_new_buf();
    pw_pdata_rva = 0;
    pw_xdata_rva = 0;
    pw_imports = null;
    pw_exports = null;
    pw_type = 0;
    pw_no_window_con = 0;
    pw_text_vsize = 0x10000;
    pw_rdata_rva = 0x11000;
    pw_idata_rva = 0x12000;
    pw_edata_rva = 0x13000;
    pw_ddata_rva = 0x14000;
    PEW_TEXT_RVA = 0x1000;
}

void pw_set_type -> int t {
    pw_type = t;
}

void pw_set_no_window_con -> int on {
    pw_no_window_con = on;
}

!!! --entry=<rva>: the address the image starts at. 0 keeps the stub at the top of
!!! .text. A function name is resolved by cmp.b, which has the function table.
void pw_set_entry -> int rva {
    pw_entry_rva = rva;
}

!!! Resolve the options that move the image, before anything is laid out: the base
!!! and the two alignments, which every layout step reads.
void pw_apply_options {
    if pw_image_base_opt != 0 {
        pw_image_base = pw_image_base_opt;
    }
    if pw_sect_align_opt >= 0x200 {
        pw_sect_align = pw_sect_align_opt;
    }
    if pw_file_align_opt >= 0x200 {
        pw_file_align = pw_file_align_opt;
    }
}

!!! A copy of `s[from .. to)`: the parts of an option text (a section name, its
!!! size, its flags) the writer reads as texts of their own.
str pw_slice_c -> str s, int from, int to {
    if to <= from {
        return "";
    }
    @char cell;
    malloc(@cell, to - from + 1);
    int i = from;
    while i < to {
        cell[i - from] = s[i];
        i = i + 1;
    }
    cell[to - from] = (char)0;
    return (str)cell;
}

!!! --section=<name>:<size>[:r|rw|rx|rwx]: reserve an empty section at the end of the
!!! image. The name is cut at eight characters, which is all a section header holds,
!!! and the flags default to read-only data. The sections go in the order they were
!!! named, so the first one asked for is the first one in the image.
void pw_add_section -> str spec {
    int n = pe_len(spec);
    int c1 = -1;
    int i = 0;
    while i < n {
        if spec[i] == ':' {
            if c1 < 0 {
                c1 = i;
            }
        }
        i = i + 1;
    }
    if c1 <= 0 {
        end;
    }
    str name = pw_slice_c(spec, 0, c1);
    if pe_len(name) == 0 || pe_len(name) > 8 {
        end;
    }
    int c2 = -1;
    i = c1 + 1;
    while i < n {
        if spec[i] == ':' {
            c2 = i;
            i = n;
        } else {
            i = i + 1;
        }
    }
    str size_s = pw_slice_c(spec, c1 + 1, n);
    str flags = "";
    if c2 > 0 {
        size_s = pw_slice_c(spec, c1 + 1, c2);
        flags = pw_slice_c(spec, c2 + 1, n);
    }
    PwSec proto;
    @PwSec s;
    malloc(@s, size proto);
    s.name = name;
    s.bytes = pw_opt_num(size_s);
    s.chars = 0x40000040;
    if pe_eq(flags, "rw") {
        s.chars = 0xC0000040;
    } else if pe_eq(flags, "rx") {
        s.chars = 0x60000020;
    } else if pe_eq(flags, "rwx") {
        s.chars = 0xE0000020;
    }
    s.rva = 0;
    s.next = null;
    if pw_secs == null {
        pw_secs = s;
        end;
    }
    @PwSec tail = pw_secs;
    while tail.next != null {
        tail = tail.next;
    }
    tail.next = s;
}

!!! The RVA of a section the driver reserved, or 0 when there is no such section.
int pw_section_rva -> str name {
    @PwSec s = pw_secs;
    while s != null {
        if pe_eq(s.name, name) {
            return s.rva;
        }
        s = s.next;
    }
    return 0;
}

!!! Hand one text block of the reports the code generator builds over: the writer
!!! writes it into the file of --map, --frame-report, --calls-report or --coverage.
!!! The first parameter is not called `kind`: that is a word the parser reads as the
!!! start of a declaration.
void pw_add_report -> str what, str body {
    if pe_eq(what, "functions") {
        pw_rep_functions = body;
    } else if pe_eq(what, "frames") {
        pw_rep_frames = body;
    } else if pe_eq(what, "calls") {
        pw_rep_calls = body;
    } else if pe_eq(what, "coverage") {
        pw_rep_coverage = body;
    }
}

!!! The code section, which the compiler has already patched against the planned
!!! layout. A copy of it is kept so the writer can be used on its own as well.
void pw_set_code -> @char d, int n {
    pw_text.len = 0;
    pb_add_raw(pw_text, d, n);
}

int pw_add_rdata_str -> str s {
    int rva = pw_rdata_rva + pw_rdata.len;
    pb_add_str(pw_rdata, s);
    return rva;
}

int pw_add_rdata_raw -> @char p, int n {
    int rva = pw_rdata_rva + pw_rdata.len;
    pb_add_raw(pw_rdata, p, n);
    return rva;
}

int pw_add_bytes_off -> @char p, int n {
    int off = pw_rdata.len;
    pb_add_raw(pw_rdata, p, n);
    return off;
}

!!! The debug block of a `-d` image. It becomes the `.bdebug` section, so it is set
!!! rather than appended to .rdata: one block per image.
void pw_set_debug_bytes -> @char p, int n {
    pw_ddata.len = 0;
    pb_add_raw(pw_ddata, p, n);
}

int pw_rdata_base {
    return pw_rdata_rva;
}

@char pw_rdata_data {
    return pw_rdata.data;
}

int pw_rdata_size {
    return pw_rdata.len;
}

int pw_import_count {
    int n = 0;
    @PEImport e = pw_imports;
    while e != null {
        n = n + 1;
        e = e.next;
    }
    return n;
}

!!! A DLL function imported twice (a signature file and a linked library can both
!!! name it) shares one IAT slot, so the table has one entry per function rather
!!! than one per request.
int pw_add_import -> str dll, str fnc {
    @PEImport e = pw_imports;
    int i = 0;
    while e != null {
        if pe_eq(e.dll, dll) && pe_eq(e.fname, fnc) {
            return i;
        }
        e = e.next;
        i = i + 1;
    }
    PEImport proto;
    @PEImport n;
    malloc(@n, size proto);
    n.dll = dll;
    n.fname = fnc;
    n.iat_rva = 0;
    n.used = false;
    n.next = null;
    int idx = pw_import_count();
    if pw_imports == null {
        pw_imports = n;
    } else {
        @PEImport t = pw_imports;
        while t.next != null {
            t = t.next;
        }
        t.next = n;
    }
    return idx;
}

!!! The code generator says an entry is called through it: --no-unused-imports drops
!!! the ones nobody says this about, before the layout is settled, so no slot the
!!! code was patched with moves.
void pw_mark_import_used -> int idx {
    @PEImport e = pw_imports;
    int i = 0;
    while e != null {
        if i == idx {
            e.used = true;
            end;
        }
        e = e.next;
        i = i + 1;
    }
}

int pw_get_iat -> int idx {
    @PEImport e = pw_imports;
    int i = 0;
    while e != null {
        if i == idx {
            return e.iat_rva;
        }
        e = e.next;
        i = i + 1;
    }
    return 0;
}

@PEImport pw_import_at -> int idx {
    @PEImport e = pw_imports;
    int i = 0;
    while e != null {
        if i == idx {
            return e;
        }
        e = e.next;
        i = i + 1;
    }
    return null;
}

str pw_import_dll -> int idx {
    @PEImport e = pw_import_at(idx);
    if e == null {
        return "";
    }
    return e.dll;
}

str pw_import_func -> int idx {
    @PEImport e = pw_import_at(idx);
    if e == null {
        return "";
    }
    return e.fname;
}

void pw_add_export -> str name, int rva {
    PEExport proto;
    @PEExport n;
    malloc(@n, size proto);
    n.name = name;
    n.rva = rva;
    n.next = null;
    if pw_exports == null {
        pw_exports = n;
    } else {
        @PEExport t = pw_exports;
        while t.next != null {
            t = t.next;
        }
        t.next = n;
    }
}

int pw_export_count {
    int n = 0;
    @PEExport e = pw_exports;
    while e != null {
        n = n + 1;
        e = e.next;
    }
    return n;
}

!!! `a < b` over two texts, the comparison the C++ `std::sort` uses. The bytes are
!!! compared as unsigned ones: a `char` is signed here, and comparing them as they
!!! stand would put a byte past 127 before `A` where the C++ puts it after `z`.
bool pw_str_lt -> str a, str b {
    int i = 0;
    while true {
        int ca = (int)a[i] & CHAR_MAX;
        int cb = (int)b[i] & CHAR_MAX;
        if ca == 0 {
            return cb != 0;
        }
        if cb == 0 {
            return false;
        }
        if ca != cb {
            return ca < cb;
        }
        i = i + 1;
    }
    return false;
}

!!! The exports sorted by name. The name pointer table of the export directory has
!!! to be sorted: the loader looks an exported name up with a binary search over it,
!!! so an unsorted table makes every lookup that does not happen to land on a
!!! searched midpoint fail - the DLL still loads, but the import cannot be resolved
!!! and the process dies before its entry point with 0xC0000139. The C++ sorts its
!!! vector in place, so this sorts the chain in place too and the caller puts the
!!! head back in `pw_exports`: everything written out of the export list afterwards
!!! (the export table, --implib, --c-dll-import) then sees the names in name order,
!!! which is the order both chains have to agree on.
@PEExport pw_exports_sorted {
    @PEExport out = null;
    @PEExport e = pw_exports;
    while e != null {
        @PEExport nx = e.next;
        e.next = null;
        if out == null {
            out = e;
        } else if pw_str_lt(e.name, out.name) {
            e.next = out;
            out = e;
        } else {
            @PEExport t = out;
            while t.next != null && !pw_str_lt(e.name, t.next.name) {
                t = t.next;
            }
            e.next = t.next;
            t.next = e;
        }
        e = nx;
    }
    return out;
}

!!! The export directory, in .edata:
!!!   IMAGE_EXPORT_DIRECTORY (40 bytes)
!!!   Export Address Table  [RVA x N]
!!!   Name Pointer Table    [RVA x N]
!!!   Ordinal Table         [WORD x N]
!!!   Name strings
void pw_finalize_exports {
    if pw_exports == null {
        end;
    }
    pw_edata.len = 0;
    !!! The sort is in place - the head goes back into `pw_exports`, the way the C++
    !!! leaves its vector sorted - because the export list is written out again
    !!! afterwards by --implib and --c-dll-import.
    pw_exports = pw_exports_sorted();
    int n = pw_export_count();
    int dir_sz = 40;
    int eat_off = dir_sz;
    int eat_sz = n * 4;
    int npt_off = eat_off + eat_sz;
    int npt_sz = n * 4;
    int ot_off = npt_off + npt_sz;
    int ot_sz = n * 2;
    int str_off = ot_off + ot_sz;

    @PEBuf strings = pw_new_buf();
    @CmpIntNode str_rvas = null;
    @PEExport e = pw_exports;
    while e != null {
        str_rvas = cn_int(str_rvas, pw_edata_rva + str_off + strings.len);
        pb_add_str(strings, e.name);
        e = e.next;
    }

    !!! The name of the image itself, in the string block of the export names (the
    !!! field points into this section, so it cannot live anywhere else). It is
    !!! appended after them, which is why every export RVA above is already computed.
    int name_rva = 0;
    if pe_len(pw_export_name) > 0 {
        name_rva = pw_edata_rva + str_off + strings.len;
        pb_add_str(strings, pw_export_name);
    }

    pb_add32(pw_edata, 0);
    pb_add32(pw_edata, 0);
    pb_add16(pw_edata, 0);
    pb_add16(pw_edata, 0);
    pb_add32(pw_edata, name_rva);
    pb_add32(pw_edata, 1);
    pb_add32(pw_edata, n);
    pb_add32(pw_edata, n);
    pb_add32(pw_edata, pw_edata_rva + eat_off);
    pb_add32(pw_edata, pw_edata_rva + npt_off);
    pb_add32(pw_edata, pw_edata_rva + ot_off);

    e = pw_exports;
    while e != null {
        pb_add32(pw_edata, e.rva);
        e = e.next;
    }
    @CmpIntNode sr = str_rvas;
    while sr != null {
        pb_add32(pw_edata, (int)sr.v);
        sr = sr.next;
    }
    int i = 0;
    while i < n {
        pb_add16(pw_edata, i);
        i = i + 1;
    }
    pb_add_raw(pw_edata, strings.data, strings.len);
}

!!! The functions of one group, as a chain of references to the import entries
!!! themselves: the IAT address the writer hands back is written through the
!!! reference, so it has to name the entry and not a copy of it.
type PEImportRef {
    @PEImport fn;
    int hn_rva;
    @PEImportRef next;
};

int pw_ref_count -> @PEImportRef head {
    int n = 0;
    @PEImportRef e = head;
    while e != null {
        n = n + 1;
        e = e.next;
    }
    return n;
}

!!! The import table: one descriptor per DLL, then the lookup tables, the address
!!! tables and the strings. The groups are kept in the order the DLLs were first
!!! named, which is what the C++ map iteration by first insertion gives.
type PEImportGroup {
    str dll;
    @PEImportRef fns;
    int dll_rva;
    int ilt_rva;
    int iat_rva;
    @PEImportGroup next;
};

@PEImportGroup pw_groups;

int pw_group_count {
    int n = 0;
    @PEImportGroup g = pw_groups;
    while g != null {
        n = n + 1;
        g = g.next;
    }
    return n;
}

void pw_finalize_imports {
    pw_idata.len = 0;
    !!! --no-unused-imports does not drop anything: the IAT slots are handed out as
    !!! the code is generated and the code is patched against them, so a table that
    !!! is shorter by the end would move every slot after the first one dropped and
    !!! the calls would reach the wrong function. What the flag does is say which
    !!! entries nothing calls (--imports-report), which is the part of it that is a
    !!! fact.
    if pw_imports == null {
        int i = 0;
        while i < 20 {
            pb_push(pw_idata, 0);
            i = i + 1;
        }
        end;
    }
    !!! Group by DLL.
    pw_groups = null;
    @PEImport im = pw_imports;
    while im != null {
        @PEImportGroup g = pw_groups;
        @PEImportGroup found = null;
        while g != null {
            if pe_eq(g.dll, im.dll) {
                found = g;
                skip;
            }
            g = g.next;
        }
        if found == null {
            PEImportGroup proto;
            @PEImportGroup ng;
            malloc(@ng, size proto);
            ng.dll = im.dll;
            ng.fns = null;
            ng.dll_rva = 0;
            ng.ilt_rva = 0;
            ng.iat_rva = 0;
            ng.next = null;
            if pw_groups == null {
                pw_groups = ng;
            } else {
                @PEImportGroup t = pw_groups;
                while t.next != null {
                    t = t.next;
                }
                t.next = ng;
            }
            found = ng;
        }
        !!! The functions of one group keep the order they were first named in. The
        !!! reference is `rf`: `ref` is the keyword of a by-reference parameter.
        PEImportRef proto2;
        @PEImportRef rf;
        malloc(@rf, size proto2);
        rf.fn = im;
        rf.hn_rva = 0;
        rf.next = null;
        if found.fns == null {
            found.fns = rf;
        } else {
            @PEImportRef t2 = found.fns;
            while t2.next != null {
                t2 = t2.next;
            }
            t2.next = rf;
        }
        im = im.next;
    }

    int ngrps = pw_group_count();
    int idt_total = (ngrps + 1) * 20;
    int cur_off = idt_total;
    @PEImportGroup g2 = pw_groups;
    while g2 != null {
        g2.ilt_rva = pw_idata_rva + cur_off;
        cur_off = cur_off + (pw_ref_count(g2.fns) + 1) * 8;
        g2.iat_rva = pw_idata_rva + cur_off;
        cur_off = cur_off + (pw_ref_count(g2.fns) + 1) * 8;
        g2 = g2.next;
    }
    int strings_off = cur_off;

    @PEBuf strings = pw_new_buf();
    !!! Every hint/name entry first, then every DLL name, in two runs: the C++
    !!! writes them in two loops as well, and the offsets the descriptors carry have
    !!! to be the same numbers. Writing a group's names next to its own DLL name
    !!! instead put every DLL name at a different offset.
    @PEImportGroup g3 = pw_groups;
    while g3 != null {
        @PEImportRef r = g3.fns;
        while r != null {
            int rva = pw_idata_rva + strings_off + strings.len;
            pb_push(strings, 0);
            pb_push(strings, 0);
            pb_add_str(strings, r.fn.fname);
            r.hn_rva = rva;
            r = r.next;
        }
        g3 = g3.next;
    }
    g3 = pw_groups;
    while g3 != null {
        g3.dll_rva = pw_idata_rva + strings_off + strings.len;
        pb_add_str(strings, g3.dll);
        g3 = g3.next;
    }

    !!! The descriptors.
    @PEImportGroup g4 = pw_groups;
    while g4 != null {
        pb_add32(pw_idata, g4.ilt_rva);
        pb_add32(pw_idata, 0);
        pb_add32(pw_idata, 0);
        pb_add32(pw_idata, g4.dll_rva);
        pb_add32(pw_idata, g4.iat_rva);
        g4 = g4.next;
    }
    int k = 0;
    while k < 5 {
        pb_add32(pw_idata, 0);
        k = k + 1;
    }
    !!! The lookup table and the address table of every DLL, and the IAT address of
    !!! every function as it is written.
    @PEImportGroup g5 = pw_groups;
    while g5 != null {
        @PEImportRef r2 = g5.fns;
        while r2 != null {
            pb_add64(pw_idata, r2.hn_rva);
            r2 = r2.next;
        }
        pb_add64(pw_idata, 0);
        int fi = 0;
        @PEImportRef r3 = g5.fns;
        while r3 != null {
            pb_add64(pw_idata, r3.hn_rva);
            r3.fn.iat_rva = g5.iat_rva + fi * 8;
            fi = fi + 1;
            r3 = r3.next;
        }
        pb_add64(pw_idata, 0);
        g5 = g5.next;
    }
    pb_add_raw(pw_idata, strings.data, strings.len);
}

!!! The PE constants the headers are built from. The two aligners read the
!!! alignments the driver asked for (--align / --section-align / --file-align) and
!!! fall back on the 0x200/0x1000 the image has always used.
int pw_align_200 -> int v {
    int a = pw_file_align;
    if a < 0x200 {
        a = 0x200;
    }
    return (v + (a - 1)) & (0 - a);
}

int pw_align_1000 -> int v {
    int a = pw_sect_align;
    if a < 0x200 {
        a = 0x1000;
    }
    return (v + (a - 1)) & (0 - a);
}

!!! The DLL characteristics bits a `--dll-flags=+aslr,-nx` list asks for: a `+`
!!! sets the bit a name stands for and a `-` clears it. The names and the bits are
!!! the ones write64.cpp applies, so the two chains write the same header.
int pw_dll_flags_apply -> int base {
    str list = pw_dll_flags;
    int i = 0;
    while list[i] != (char)0 {
        int on = 1;
        if list[i] == '+' {
            i = i + 1;
        } else if list[i] == '-' {
            on = 0;
            i = i + 1;
        }
        int st = i;
        while list[i] != (char)0 && list[i] != ',' && list[i] != ' ' {
            i = i + 1;
        }
        int bit = 0;
        if pw_name_eq(list, st, i, "aslr") || pw_name_eq(list, st, i, "dynamicbase") {
            bit = 0x0040;
        } else if pw_name_eq(list, st, i, "high-entropy") {
            bit = 0x0020;
        } else if pw_name_eq(list, st, i, "nx") || pw_name_eq(list, st, i, "nx-compat") {
            bit = 0x0100;
        } else if pw_name_eq(list, st, i, "no-seh") {
            bit = 0x0400;
        } else if pw_name_eq(list, st, i, "guard-cf") {
            bit = 0x4000;
        } else if pw_name_eq(list, st, i, "force-integrity") {
            bit = 0x0080;
        } else if pw_name_eq(list, st, i, "no-isolation") {
            bit = 0x0200;
        } else if pw_name_eq(list, st, i, "no-bind") {
            bit = 0x0800;
        } else if pw_name_eq(list, st, i, "app-container") {
            bit = 0x1000;
        } else if pw_name_eq(list, st, i, "wdm-driver") {
            bit = 0x2000;
        } else if pw_name_eq(list, st, i, "terminal-server-aware") {
            bit = 0x8000;
        }
        if bit != 0 {
            if on != 0 {
                base = base | bit;
            } else {
                base = base & (0 - 1 - bit);
            }
        }
        while list[i] == ' ' || list[i] == ',' {
            i = i + 1;
        }
    }
    return base;
}

!!! Whether `s[from .. to)` is the literal `lit`, character for character. The
!!! writer reads the names of an option text without copying them out.
bool pw_name_eq -> str s, int from, int to, str lit {
    int i = 0;
    while from + i < to {
        if lit[i] == (char)0 {
            return false;
        }
        if s[from + i] != lit[i] {
            return false;
        }
        i = i + 1;
    }
    return lit[i] == (char)0;
}

!!! One decimal or `0x...` number of an option, 0 when the text names none.
!!! One decimal or `0x...` number of an option, 0 when the text names none. The
!!! address an image loads at does not fit an `int` (0x140000000 is wider, and
!!! 0x80000000 would come back negative), so the image base is read by the 64-bit
!!! one below.
utype longlong pw_opt_num64 -> str s {
    utype longlong v = 0;
    int i = 0;
    if s[0] == '0' {
        if s[1] == 'x' || s[1] == 'X' {
            i = 2;
            while true {
                char c = s[i];
                utype longlong d = 0;
                if c >= '0' && c <= '9' {
                    d = (utype longlong)((int)c - 48);
                } else if c >= 'a' && c <= 'f' {
                    d = (utype longlong)((int)c - 87);
                } else if c >= 'A' && c <= 'F' {
                    d = (utype longlong)((int)c - 55);
                } else {
                    skip;
                }
                v = v * 16 + d;
                i = i + 1;
            }
            return v;
        }
    }
    while s[i] >= '0' && s[i] <= '9' {
        v = v * 10 + (utype longlong)((int)s[i] - 48);
        i = i + 1;
    }
    return v;
}

int pw_opt_num -> str s {    int v = 0;
    int i = 0;
    if s[0] == '0' {
        if s[1] == 'x' || s[1] == 'X' {
            i = 2;
            while true {
                char c = s[i];
                int d = 0;
                if c >= '0' && c <= '9' {
                    d = (int)c - 48;
                } else if c >= 'a' && c <= 'f' {
                    d = (int)c - 87;
                } else if c >= 'A' && c <= 'F' {
                    d = (int)c - 55;
                } else {
                    skip;
                }
                v = v * 16 + d;
                i = i + 1;
            }
            return v;
        }
    }
    while s[i] >= '0' && s[i] <= '9' {
        v = v * 10 + ((int)s[i] - 48);
        i = i + 1;
    }
    return v;
}

!!! ---- the resource section (--resource, --manifest, --icon) ----
!!!
!!! All three options say the same thing: a `.rsrc` section holding the tree Windows
!!! looks a resource up in. It is three levels - type, name, language - of
!!! IMAGE_RESOURCE_DIRECTORY, an IMAGE_RESOURCE_DATA_ENTRY per leaf, and the bytes of
!!! every resource behind that. A type or a name written as a number is an id,
!!! anything else is a text stored in UTF-16 at the end of the directory block.
!!!
!!! The tree is built again every time the layout is planned, so a writer called on
!!! its own lays out the same image, and the RVAs the data entries carry are patched
!!! once the section has an address.

!!! The copy below is defined after this block, and the bytes of a resource are
!!! copied in with it.
stub void pw_copy_into -> @PEBuf dst, int off, @char src, int n;

!!! The manifest `--manifest=embed` writes: word for word what write64.cpp carries,
!!! down to the newline it does not end with.
str pw_embedded_manifest {
    return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" +
           "<assembly xmlns=\"urn:schemas-microsoft-com:asm.v1\" manifestVersion=\"1.0\">\n" +
           "  <trustInfo xmlns=\"urn:schemas-microsoft-com:asm.v3\">\n" +
           "    <security>\n" +
           "      <requestedPrivileges>\n" +
           "        <requestedExecutionLevel level=\"asInvoker\" uiAccess=\"false\"/>\n" +
           "      </requestedPrivileges>\n" +
           "    </security>\n" +
           "  </trustInfo>\n" +
           "  <compatibility xmlns=\"urn:schemas-microsoft-com:compatibility.v1\">\n" +
           "    <application>\n" +
           "      <supportedOS Id=\"{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}\"/>\n" +
           "    </application>\n" +
           "  </compatibility>\n" +
           "  <application xmlns=\"urn:schemas-microsoft-com:asm.v3\">\n" +
           "    <windowsSettings>\n" +
           "      <dpiAware xmlns=\"http://schemas.microsoft.com/SMI/2005/WindowsSettings\">true/pm</dpiAware>\n" +
           "      <dpiAwareness xmlns=\"http://schemas.microsoft.com/SMI/2016/WindowsSettings\">permonitorv2,permonitor</dpiAwareness>\n" +
           "      <longPathAware xmlns=\"http://schemas.microsoft.com/SMI/2016/WindowsSettings\">true</longPathAware>\n" +
           "    </windowsSettings>\n" +
           "  </application>\n" +
           "</assembly>\n";
}

!!! Whether every character of `s` is a decimal digit: a type or a name written that
!!! way is an id rather than a text.
bool pw_all_digits -> str s {
    int n = pe_len(s);
    if n == 0 {
        return false;
    }
    int i = 0;
    while i < n {
        if s[i] < '0' || s[i] > '9' {
            return false;
        }
        i = i + 1;
    }
    return true;
}

!!! The whole file at `path` as a buffer of bytes, or null when it is not there.
@PEBuf pw_read_file -> str path {
    str data = cm_open_binary(path);
    if data == null {
        return null;
    }
    @PEBuf b = pw_new_buf();
    int n = cm_len;
    pb_reserve(b, n + 1);
    int i = 0;
    while i < n {
        pb_push(b, (int)data[i] & CHAR_MAX);
        i = i + 1;
    }
    return b;
}

!!! One byte of a buffer as an unsigned number: `char` is signed, so everything
!!! past 127 has to have its sign taken back off.
int pw_rb -> @PEBuf b, int off {
    @char d = b.data;
    int v = (int)d[off];
    if v < 0 {
        v = v + 256;
    }
    return v;
}

!!! One more resource of the section, in the order it was named.
void pw_add_res -> int type_id, str type_str, int name_id, str name_str, @PEBuf data {
    PwRes r;
    r.type_id = type_id;
    r.type_str = type_str;
    r.name_id = name_id;
    r.name_str = name_str;
    r.data = data;
    r.entry_at = 0;
    r.data_at = 0;
    pw_res.add(r);
}

void pw_build_resources {
    pw_res.clear();
    pw_rsrc.len = 0;
    pw_rsrc_error = "";

    !!! ---- what the driver asked for ----

    int i = 0;
    while i < pw_resource_opts.len {
        str spec = pw_resource_opts.get(i);
        int n = pe_len(spec);
        int colon = -1;
        int eq = -1;
        int k = 0;
        while k < n {
            if spec[k] == ':' && colon < 0 {
                colon = k;
            }
            if spec[k] == '=' && eq < 0 {
                eq = k;
            }
            k = k + 1;
        }
        if colon < 0 || eq < 0 || colon > eq {
            pw_rsrc_error = "--resource=" + spec + ": expected <type>:<name>=<file>";
            end;
        }
        str ts = pe_sub(spec, 0, colon);
        str ns = pe_sub(spec, colon + 1, eq - colon - 1);
        str file = pe_sub(spec, eq + 1, n - eq - 1);
        int tid = 0;
        str tstr = "";
        if pw_all_digits(ts) {
            tid = pw_opt_num(ts);
        } else {
            tstr = ts;
        }
        int nid = 0;
        str nstr = "";
        if pw_all_digits(ns) {
            nid = pw_opt_num(ns);
        } else {
            nstr = ns;
        }
        @PEBuf data = pw_read_file(file);
        if data == null {
            pw_rsrc_error = "--resource=" + spec + ": cannot read '" + file + "'";
            end;
        }
        pw_add_res(tid, tstr, nid, nstr, data);
        i = i + 1;
    }

    if !pe_eq(pw_manifest, "") {
        @PEBuf mdata = null;
        if pe_eq(pw_manifest, "embed") {
            mdata = pw_new_buf();
            str m = pw_embedded_manifest();
            pb_add_raw(mdata, (@char)m, pe_len(m));
        } else {
            mdata = pw_read_file(pw_manifest);
            if mdata == null {
                pw_rsrc_error = "--manifest=" + pw_manifest + ": cannot read '" +
                                pw_manifest + "'";
                end;
            }
        }
        !!! RT_MANIFEST (24) under CREATEPROCESS_MANIFEST_RESOURCE_ID (1).
        pw_add_res(24, "", 1, "", mdata);
    }

    if !pe_eq(pw_icon, "") {
        !!! An .ico is a directory of images: ICONDIR { 0, 1, count } and one 16-byte
        !!! ICONDIRENTRY per image { w, h, colors, 0, planes, bits, bytes, offset }.
        !!! Every image becomes an RT_ICON named by its index, and a GRPICONDIR
        !!! (RT_GROUP_ICON, name 1) says which of them the shell should use.
        @PEBuf ico = pw_read_file(pw_icon);
        if ico == null {
            pw_rsrc_error = "--icon=" + pw_icon + ": cannot read '" + pw_icon + "'";
            end;
        }
        if ico.len < 6 || pw_rb(ico, 0) != 0 || pw_rb(ico, 1) != 0 ||
           pw_rb(ico, 2) != 1 || pw_rb(ico, 3) != 0 {
            pw_rsrc_error = "--icon=" + pw_icon + ": not an .ico file";
            end;
        }
        int nicon = pw_rb(ico, 4) | (pw_rb(ico, 5) << 8);
        if nicon == 0 || 6 + nicon * 16 > ico.len {
            pw_rsrc_error = "--icon=" + pw_icon + ": the image directory is cut off";
            end;
        }
        @PEBuf grp = pw_new_buf();
        pb_add16(grp, 0);
        pb_add16(grp, 1);
        pb_add16(grp, nicon);
        int k = 0;
        while k < nicon {
            int e = 6 + k * 16;
            int bytes = pw_rb(ico, e + 8) | (pw_rb(ico, e + 9) << 8) |
                        (pw_rb(ico, e + 10) << 16) | (pw_rb(ico, e + 11) << 24);
            int off = pw_rb(ico, e + 12) | (pw_rb(ico, e + 13) << 8) |
                      (pw_rb(ico, e + 14) << 16) | (pw_rb(ico, e + 15) << 24);
            if off + bytes > ico.len {
                pw_rsrc_error = "--icon=" + pw_icon +
                                ": an image of it runs past the file";
                end;
            }
            @PEBuf img = pw_new_buf();
            pb_reserve(img, bytes + 1);
            int j = 0;
            while j < bytes {
                pb_push(img, pw_rb(ico, off + j));
                j = j + 1;
            }
            pw_add_res(3, "", k + 1, "", img);
            !!! The group entry is the icon directory entry with a name instead of an
            !!! offset: the same twelve bytes, then the RT_ICON id.
            j = 0;
            while j < 12 {
                pb_push(grp, pw_rb(ico, e + j));
                j = j + 1;
            }
            pb_add16(grp, k + 1);
            k = k + 1;
        }
        pw_add_res(14, "", 1, "", grp);
    }

    if pw_res.len == 0 {
        end;
    }

    !!! ---- the tree ----
    !!!
    !!! One directory per distinct type, one under it per distinct name, and a
    !!! language directory under that holding a single entry: the data entry of the
    !!! resource. The directories come first, then the names, then the data.

    vector(int) type_first;
    vector(int) type_count;
    vector(int) type_of;
    i = 0;
    while i < pw_res.len {
        @PwRes r = pw_res.at(i);
        int g = -1;
        int k = 0;
        while k < type_first.len {
            @PwRes f = pw_res.at(type_first.get(k));
            if f.type_id == r.type_id {
                if pe_eq(f.type_str, r.type_str) {
                    g = k;
                    k = type_first.len;
                } else {
                    k = k + 1;
                }
            } else {
                k = k + 1;
            }
        }
        if g < 0 {
            g = type_first.len;
            type_first.add(i);
            type_count.add(0);
        }
        type_count.put(g, type_count.get(g) + 1);
        type_of.add(g);
        i = i + 1;
    }

    vector(int) name_first;
    vector(int) name_count;
    vector(int) group_of;
    i = 0;
    while i < pw_res.len {
        @PwRes r = pw_res.at(i);
        int g = -1;
        int k = 0;
        while k < name_first.len {
            @PwRes f = pw_res.at(name_first.get(k));
            if f.type_id == r.type_id && pe_eq(f.type_str, r.type_str) &&
               f.name_id == r.name_id && pe_eq(f.name_str, r.name_str) {
                g = k;
                k = name_first.len;
            } else {
                k = k + 1;
            }
        }
        if g < 0 {
            g = name_first.len;
            name_first.add(i);
            name_count.add(0);
        }
        name_count.put(g, name_count.get(g) + 1);
        group_of.add(g);
        i = i + 1;
    }

    !!! Offsets, all relative to the start of the section.
    int off = 16 + type_first.len * 8;
    vector(int) type_at;
    k = 0;
    while k < type_first.len {
        type_at.add(off);
        off = off + 16 + type_count.get(k) * 8;
        k = k + 1;
    }
    vector(int) name_at;
    k = 0;
    while k < name_first.len {
        name_at.add(off);
        off = off + 16 + 8;
        k = k + 1;
    }
    int entry_at = off;
    off = off + pw_res.len * 16;
    !!! The names, in the order the directories refer to them. A name that is an id
    !!! has no text and takes no room; -1 marks those.
    vector(int) type_str_at;
    k = 0;
    while k < type_first.len {
        @PwRes f = pw_res.at(type_first.get(k));
        if !pe_eq(f.type_str, "") {
            type_str_at.add(off);
            off = off + 2 + pe_len(f.type_str) * 2;
            off = (off + 3) & (0 - 4);
        } else {
            type_str_at.add(-1);
        }
        k = k + 1;
    }
    vector(int) name_str_at;
    k = 0;
    while k < name_first.len {
        @PwRes f = pw_res.at(name_first.get(k));
        if !pe_eq(f.name_str, "") {
            name_str_at.add(off);
            off = off + 2 + pe_len(f.name_str) * 2;
            off = (off + 3) & (0 - 4);
        } else {
            name_str_at.add(-1);
        }
        k = k + 1;
    }
    int data_at = off;
    i = 0;
    while i < pw_res.len {
        @PwRes r = pw_res.at(i);
        r.data_at = data_at;
        data_at = data_at + r.data.len;
        data_at = (data_at + 7) & (0 - 8);
        i = i + 1;
    }

    pb_reserve(pw_rsrc, data_at + 1);
    i = 0;
    while i < data_at {
        pb_push(pw_rsrc, 0);
        i = i + 1;
    }

    !!! The root directory and one entry per type. The section is already its final
    !!! size, so every field is written where it belongs rather than appended.
    pb_put32(pw_rsrc, 0, 0);
    pb_put32(pw_rsrc, 4, 0);
    pb_put32(pw_rsrc, 8, 0);
    pb_put32(pw_rsrc, 12, type_first.len << 16);
    k = 0;
    while k < type_first.len {
        @PwRes f = pw_res.at(type_first.get(k));
        int e = 16 + k * 8;
        if type_str_at.get(k) >= 0 {
            pb_put32(pw_rsrc, e, 0x80000000 | type_str_at.get(k));
        } else {
            pb_put32(pw_rsrc, e, f.type_id);
        }
        pb_put32(pw_rsrc, e + 4, 0x80000000 | type_at.get(k));
        k = k + 1;
    }
    !!! One directory per type, holding its names.
    k = 0;
    while k < type_first.len {
        int at = type_at.get(k);
        pb_put32(pw_rsrc, at, 0);
        pb_put32(pw_rsrc, at + 4, 0);
        pb_put32(pw_rsrc, at + 8, 0);
        !!! NumberOfNamedEntries then NumberOfIdEntries: every name of a resource is
        !!! an id here, whether or not it was written as one.
        pb_put32(pw_rsrc, at + 12, type_count.get(k) << 16);
        int e = at + 16;
        i = 0;
        while i < pw_res.len {
            if type_of.get(i) == k {
                @PwRes r = pw_res.at(i);
                int g = group_of.get(i);
                if name_str_at.get(g) >= 0 {
                    pb_put32(pw_rsrc, e, 0x80000000 | name_str_at.get(g));
                } else {
                    pb_put32(pw_rsrc, e, r.name_id);
                }
                pb_put32(pw_rsrc, e + 4, 0x80000000 | name_at.get(g));
                e = e + 8;
            }
            i = i + 1;
        }
        k = k + 1;
    }
    !!! One directory per name, holding a single language entry (0 is language
    !!! neutral, which is what an image without localisation uses).
    k = 0;
    while k < name_first.len {
        int at = name_at.get(k);
        pb_put32(pw_rsrc, at, 0);
        pb_put32(pw_rsrc, at + 4, 0);
        pb_put32(pw_rsrc, at + 8, 0);
        pb_put32(pw_rsrc, at + 12, 1 << 16);
        pb_put32(pw_rsrc, at + 16, 0);
        pb_put32(pw_rsrc, at + 20, entry_at + name_first.get(k) * 16);
        k = k + 1;
    }
    !!! The data entries: the RVA is patched once the section has an address.
    i = 0;
    while i < pw_res.len {
        @PwRes r = pw_res.at(i);
        int at = entry_at + i * 16;
        r.entry_at = at;
        pb_put32(pw_rsrc, at, 0);
        pb_put32(pw_rsrc, at + 4, r.data.len);
        pb_put32(pw_rsrc, at + 8, 0);
        pb_put32(pw_rsrc, at + 12, 0);
        i = i + 1;
    }
    !!! The names (a length, then UTF-16) and then the bytes themselves. The text of
    !!! a name is taken into a local first: indexing a field of a struct is not a
    !!! form the language reaches (`f.type_str[c]` is not an array).
    k = 0;
    while k < type_first.len {
        if type_str_at.get(k) >= 0 {
            @PwRes f = pw_res.at(type_first.get(k));
            str ts = f.type_str;
            int at = type_str_at.get(k);
            pb_put16(pw_rsrc, at, pe_len(ts));
            int c = 0;
            while c < pe_len(ts) {
                pb_put16(pw_rsrc, at + 2 + c * 2, (int)ts[c] & CHAR_MAX);
                c = c + 1;
            }
        }
        k = k + 1;
    }
    k = 0;
    while k < name_first.len {
        if name_str_at.get(k) >= 0 {
            @PwRes f = pw_res.at(name_first.get(k));
            str ns = f.name_str;
            int at = name_str_at.get(k);
            pb_put16(pw_rsrc, at, pe_len(ns));
            int c = 0;
            while c < pe_len(ns) {
                pb_put16(pw_rsrc, at + 2 + c * 2, (int)ns[c] & CHAR_MAX);
                c = c + 1;
            }
        }
        k = k + 1;
    }
    i = 0;
    while i < pw_res.len {
        @PwRes r = pw_res.at(i);
        @PEBuf rb = r.data;
        pw_copy_into(pw_rsrc, r.data_at, rb.data, rb.len);
        i = i + 1;
    }
}

!!! Where the sections land, from the sizes as they stand. It is called once the
!!! code and every .rdata byte are in place, and again (identically) from pw_write.
!!! That is the whole point: the machine code reaches .rdata and .idata through
!!! displacements worked out from these numbers, so the numbers have to be final
!!! before the code is patched. Planning them only inside pw_write left the code
!!! patched for the assumed .rdata base (0x11000); as soon as .text passed 64 KiB
!!! this moved .rdata and .idata and every one of those references pointed into the
!!! middle of the code - an image that linked and then faulted at its entry.
!!! `code_size` is the length of the code about to be set (the code is patched
!!! against the layout before it is handed over), 0 to use the code already held.
!!! Build `.xdata` and `.pdata` from the records. The records arrive in the order the
!!! functions were emitted, which is the order of their addresses: every function is
!!! generated once, in the order the .r lists them, and the entry stub is written after
!!! them at the highest address - so the array is already sorted by BeginAddress.
void pw_build_unwind {
    !!! The layout is planned more than once (before the code is patched and again in
    !!! pw_write), and the table is the same every time: the two buffers are emptied
    !!! first so a second call writes the same bytes instead of appending a copy.
    pw_pdata.len = 0;
    pw_xdata.len = 0;
    if pw_unwinds == null {
        end;
    }
    int n = 0;
    @PwUnwind u = pw_unwinds;
    while u != null && n < 8192 {
        if u.naked {
            pw_unwind_offs[n] = 1;              !!! "no unwind info"
        } else {
            pw_unwind_offs[n] = pw_xdata.len;
            int pend = u.prolog;
            if pend > 255 {
                pend = 255;
            }
            !!! The codes, from the end of the prologue backwards. Each is two bytes:
            !!! the offset of the end of the instruction it undoes, and the op with its
            !!! info. The prologue is fixed, so the offsets are the same numbers every
            !!! time: push rbp ends at 1, mov rbp,rsp at 4, push rbx at 5, push rsi at
            !!! 6, push rdi at 7, and the frame adjustment at the end of the prologue.
            int ncode = 0;
            if u.frame > 0 {
                if u.frame <= 256 {
                    pw_unw_at[ncode] = pend; pw_unw_op[ncode] = 2; pw_unw_in[ncode] = u.frame / 8 - 1;
                    pw_unw_ext[ncode] = 0 - 1;
                } else if u.frame / 8 <= 0xFFFF {
                    pw_unw_at[ncode] = pend; pw_unw_op[ncode] = 1; pw_unw_in[ncode] = 0;
                    pw_unw_ext[ncode] = u.frame / 8;
                } else {
                    pw_unw_at[ncode] = pend; pw_unw_op[ncode] = 1; pw_unw_in[ncode] = 1;
                    pw_unw_ext[ncode] = 0 - 2;
                }
                ncode = ncode + 1;
            }
            if u.frame_ptr {
                pw_unw_at[ncode] = 7; pw_unw_op[ncode] = 0; pw_unw_in[ncode] = 7;
                pw_unw_ext[ncode] = 0 - 1; ncode = ncode + 1;
                pw_unw_at[ncode] = 6; pw_unw_op[ncode] = 0; pw_unw_in[ncode] = 6;
                pw_unw_ext[ncode] = 0 - 1; ncode = ncode + 1;
                pw_unw_at[ncode] = 5; pw_unw_op[ncode] = 0; pw_unw_in[ncode] = 3;
                pw_unw_ext[ncode] = 0 - 1; ncode = ncode + 1;
                pw_unw_at[ncode] = 4; pw_unw_op[ncode] = 3; pw_unw_in[ncode] = 0;
                pw_unw_ext[ncode] = 0 - 1; ncode = ncode + 1;
                pw_unw_at[ncode] = 1; pw_unw_op[ncode] = 0; pw_unw_in[ncode] = 5;
                pw_unw_ext[ncode] = 0 - 1; ncode = ncode + 1;
            }
            int slots = 0;
            int k = 0;
            while k < ncode {
                if pw_unw_ext[k] >= 0 {
                    slots = slots + 2;
                } else {
                    slots = slots + 1;
                }
                k = k + 1;
            }
            !!! Version 1, no flags; SizeOfProlog; CountOfCodes (two-byte slots); the
            !!! frame register (rbp = 5) at offset 0 when the prologue sets one.
            pb_pushc(pw_xdata, (char)0x01);
            pb_pushc(pw_xdata, (char)pend);
            pb_pushc(pw_xdata, (char)slots);
            int fr = 0;
            if u.frame_ptr {
                fr = 0x05;
            }
            pb_pushc(pw_xdata, (char)fr);
            k = 0;
            while k < ncode {
                pb_pushc(pw_xdata, (char)pw_unw_at[k]);
                pb_pushc(pw_xdata, (char)((pw_unw_in[k] << 4) | pw_unw_op[k]));
                if pw_unw_ext[k] >= 0 {
                    pb_pushc(pw_xdata, (char)(pw_unw_ext[k] & 0xFF));
                    pb_pushc(pw_xdata, (char)((pw_unw_ext[k] >> 8) & 0xFF));
                }
                k = k + 1;
            }
            while pw_xdata.len % 4 != 0 {
                pb_pushc(pw_xdata, (char)0);
            }
        }
        n = n + 1;
        u = u.next;
    }
    !!! A naked function's record needs no blob at all (`UnwindData = 1` means "no
    !!! unwind info"), so an image made only of naked functions has a `.pdata` and no
    !!! `.xdata`: the array is what the unwinder looks a function up in, and it has to be
    !!! written either way.
    !!! The `.pdata` array: BeginAddress, EndAddress, UnwindInfoAddress - three 32-bit
    !!! words each, in the order the records arrived (sorted by BeginAddress).
    n = 0;
    u = pw_unwinds;
    while u != null && n < 8192 {
        pb_pushc(pw_pdata, (char)(u.start & 0xFF));
        pb_pushc(pw_pdata, (char)((u.start >> 8) & 0xFF));
        pb_pushc(pw_pdata, (char)((u.start >> 16) & 0xFF));
        pb_pushc(pw_pdata, (char)((u.start >> 24) & 0xFF));
        pb_pushc(pw_pdata, (char)(u.finish & 0xFF));
        pb_pushc(pw_pdata, (char)((u.finish >> 8) & 0xFF));
        pb_pushc(pw_pdata, (char)((u.finish >> 16) & 0xFF));
        pb_pushc(pw_pdata, (char)((u.finish >> 24) & 0xFF));
        pb_pushc(pw_pdata, (char)(pw_unwind_offs[n] & 0xFF));
        pb_pushc(pw_pdata, (char)((pw_unwind_offs[n] >> 8) & 0xFF));
        pb_pushc(pw_pdata, (char)((pw_unwind_offs[n] >> 16) & 0xFF));
        pb_pushc(pw_pdata, (char)((pw_unwind_offs[n] >> 24) & 0xFF));
        n = n + 1;
        u = u.next;
    }
}

void pw_plan_layout -> int code_size {
    !!! A zero-size .rdata section (VirtualSize=0, SizeOfRawData=0) makes the
    !!! Windows loader reject the image (0xC000007B). Keep it non-empty.
    if pw_rdata.len == 0 {
        pb_push(pw_rdata, 0);
    }
    !!! The resources the driver asked for are rebuilt here: the section they make has
    !!! to have its final size before the sections are laid out, and this runs both
    !!! before the code is patched and again (with the same result) from pw_write.
    pw_build_resources();
    int code_bytes = code_size;
    if code_bytes == 0 {
        code_bytes = pw_text.len;
    }
    pw_text_vsize = 0x10000;
    if code_bytes + PEW_TEXT_RVA > pw_text_vsize {
        pw_text_vsize = pw_align_1000(code_bytes + PEW_TEXT_RVA);
    }
    pw_rdata_rva = pw_align_1000(PEW_TEXT_RVA + pw_text_vsize);
    pw_idata_rva = pw_align_1000(pw_rdata_rva + pw_rdata.len);
    pw_idata.len = 0;
    pw_finalize_imports();
    !!! .edata follows the rounded size of the .idata that was just built, not of
    !!! the table as it stood before.
    pw_edata_rva = pw_align_1000(pw_idata_rva + pw_idata.len);
    if pw_type == 1 {
        pw_edata.len = 0;
        pw_finalize_exports();
    }
    !!! .bdebug is the last section, after whatever came before it: the block is an
    !!! image of its own and no address in the code points into it, so leaving it at
    !!! the end keeps every RVA the code was patched with where it was. `pw_edata_rva`
    !!! names that address whether or not a .edata was written (`pw_edata` is empty
    !!! then), so one expression serves both cases.
    pw_ddata_rva = pw_align_1000(pw_edata_rva + pw_edata.len);
    !!! The sections the driver reserved with --section come after that one, in the
    !!! order they were named: nothing in the image reaches them by an address of
    !!! its own, so they can grow at the end without moving anything the code was
    !!! patched with.
    int next = pw_ddata_rva + pw_ddata.len;
    !!! -unwind: the table of the functions, built before the sections get their
    !!! addresses so `.pdata` and `.xdata` are laid out with everything else. They come
    !!! before the sections --section reserved, the order write64.cpp lays them in.
    pw_build_unwind();
    if pw_pdata.len != 0 {
        pw_pdata_rva = pw_align_1000(next);
        next = pw_pdata_rva + pw_pdata.len;
    }
    if pw_xdata.len != 0 {
        pw_xdata_rva = pw_align_1000(next);
        next = pw_xdata_rva + pw_xdata.len;
    }
    @PwSec sc = pw_secs;
    while sc != null {
        sc.rva = pw_align_1000(next);
        next = sc.rva + sc.bytes;
        sc = sc.next;
    }
    !!! --type=efi: the relocation directory. One block covers the image and holds
    !!! two ABSOLUTE entries (type 0, offset 0), which is a table of no-ops: the
    !!! firmware relocates the image it loads, and an image with no directory at all
    !!! is refused with EFI_LOAD_ERROR. It follows the reserved sections and comes
    !!! before .rsrc, the order write64.cpp lays it in.
    if pw_subsystem == 10 && pw_reloc.len == 0 {
        !!! PageRVA: where the block starts. The block covers the image from .text.
        pb_pushc(pw_reloc, (char)(PEW_TEXT_RVA & 255));
        pb_pushc(pw_reloc, (char)((PEW_TEXT_RVA >> 8) & 255));
        pb_pushc(pw_reloc, (char)((PEW_TEXT_RVA >> 16) & 255));
        pb_pushc(pw_reloc, (char)((PEW_TEXT_RVA >> 24) & 255));
        !!! BlockSize: the header and the two entries.
        pb_pushc(pw_reloc, (char)12);
        pb_pushc(pw_reloc, (char)0);
        pb_pushc(pw_reloc, (char)0);
        pb_pushc(pw_reloc, (char)0);
        !!! The two entries stay zero: ABSOLUTE, offset 0, nothing to fix up.
        pb_pushc(pw_reloc, (char)0);
        pb_pushc(pw_reloc, (char)0);
        pb_pushc(pw_reloc, (char)0);
        pb_pushc(pw_reloc, (char)0);
    }
    pw_reloc_rva = 0;
    if pw_reloc.len != 0 {
        pw_reloc_rva = pw_align_1000(next);
        next = pw_reloc_rva + pw_reloc.len;
    }
    !!! The `.rsrc` the resources built is the last section, for the same reason: no
    !!! address the code was patched with points into it.
    pw_rsrc_rva = 0;
    if pw_rsrc.len != 0 {
        pw_rsrc_rva = pw_align_1000(next);
        !!! The data entries carry the RVA of their bytes, which is only known now.
        int i = 0;
        while i < pw_res.len {
            @PwRes r = pw_res.at(i);
            pb_put32(pw_rsrc, r.entry_at, pw_rsrc_rva + r.data_at);
            i = i + 1;
        }
    }
}

!!! Copy `n` bytes of `src` into `dst` at `off`.
void pw_copy_into -> @PEBuf dst, int off, @char src, int n {
    @char d = dst.data;
    int i = 0;
    while i < n {
        d[off + i] = src[i];
        i = i + 1;
    }
}

!!! The headers of the image, written into `buf` at the offsets the PE format
!!! fixes. The DOS header, the DOS stub, the NT signature, the optional header and
!!! the section table.
void pw_build_headers -> @PEBuf buf, int hdr_sz, int t_raw, int r_raw, int i_raw,
                        int e_raw, int d_raw, int t_ofs, int r_ofs, int i_ofs,
                        int e_ofs, int d_ofs, bool has_edata, bool has_ddata,
                        int s_raw, int s_ofs, bool has_rsrc {
    !!! Whether -unwind wrote a table: read from the sections themselves, because the
    !!! parameter list is already as long as the parser takes.
    bool has_unwind = pw_pdata.len != 0;
    bool has_xdata = pw_xdata.len != 0;
    bool has_reloc = pw_reloc.len != 0;
    !!! Where `.pdata`, `.xdata` and the `.reloc` of an EFI image stand in the file.
    !!! They are worked out here rather than passed: the order is fixed - `.pdata` and
    !!! `.xdata` right after `.bdebug`, then the sections --section reserved, then
    !!! `.reloc`, then `.rsrc` - and the parameter list has no room left.
    int p_raw = 0;
    int x_raw = 0;
    if has_unwind {
        p_raw = pw_align_200(pw_pdata.len);
    }
    if has_xdata {
        x_raw = pw_align_200(pw_xdata.len);
    }
    int p_ofs = d_ofs + d_raw;
    int x_ofs = p_ofs + p_raw;
    int c_total = 0;
    @PwSec cw = pw_secs;
    while cw != null {
        int c_raw = pw_align_200(cw.bytes);
        if c_raw == 0 {
            c_raw = pw_align_200(1);
        }
        c_total = c_total + c_raw;
        cw = cw.next;
    }
    int c_start = x_ofs + x_raw;
    int l_raw = 0;
    if has_reloc {
        l_raw = pw_align_200(pw_reloc.len);
    }
    int l_ofs = c_start + c_total;
    int last_rva = pw_idata_rva;
    int last_sz = pw_idata.len;
    if has_edata {
        last_rva = pw_edata_rva;
        last_sz = pw_edata.len;
    }
    if has_ddata {
        last_rva = pw_ddata_rva;
        last_sz = pw_ddata.len;
    }
    !!! The `.pdata` / `.xdata` of -unwind come next, before the sections the driver
    !!! reserved.
    if has_unwind {
        last_rva = pw_pdata_rva;
        last_sz = pw_pdata.len;
    }
    if has_xdata {
        last_rva = pw_xdata_rva;
        last_sz = pw_xdata.len;
    }
    !!! A section the driver reserved with --section is part of the image too, and
    !!! the last of them decides where the image ends.
    @PwSec sc = pw_secs;
    while sc != null {
        last_rva = sc.rva;
        last_sz = sc.bytes;
        sc = sc.next;
    }
    !!! The relocation directory of an EFI image follows them.
    if has_reloc {
        last_rva = pw_reloc_rva;
        last_sz = pw_reloc.len;
    }
    !!! The `.rsrc` the resources built is the very last section.
    if has_rsrc {
        last_rva = pw_rsrc_rva;
        last_sz = pw_rsrc.len;
    }
    int img_end = pw_align_1000(last_rva + last_sz);

    pb_put16(buf, 0x00, 0x5A4D);
    pb_put16(buf, 0x02, 0x90);
    pb_put16(buf, 0x04, 3);
    pb_put16(buf, 0x08, 4);
    pb_put16(buf, 0x0A, 0);
    pb_put16(buf, 0x0C, 0xFFFF);
    pb_put16(buf, 0x10, 0xB8);
    pb_put16(buf, 0x18, 0x40);
    pb_put32(buf, 0x3C, 0x80);
    !!! The "This program cannot be run in DOS mode" stub, byte for byte from
    !!! 0x40: it cannot be a string literal, because the language's escapes have no
    !!! hexadecimal form and the stub carries bytes a text cannot hold. It is built
    !!! in a buffer of its own and copied in, because the header buffer is already
    !!! sized and appending to it would write past the headers.
    @PEBuf dosstub = pw_new_buf();
    pb_push(dosstub, 0x0E);
    pb_push(dosstub, 0x1F);
    pb_push(dosstub, 0xBA);
    pb_push(dosstub, 0x0E);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0xB4);
    pb_push(dosstub, 0x09);
    pb_push(dosstub, 0xCD);
    pb_push(dosstub, 0x21);
    pb_push(dosstub, 0xB8);
    pb_push(dosstub, 0x01);
    pb_push(dosstub, 0x4C);
    pb_push(dosstub, 0xCD);
    pb_push(dosstub, 0x21);
    pb_push(dosstub, 0x54);
    pb_push(dosstub, 0x68);
    pb_push(dosstub, 0x69);
    pb_push(dosstub, 0x73);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x70);
    pb_push(dosstub, 0x72);
    pb_push(dosstub, 0x6F);
    pb_push(dosstub, 0x67);
    pb_push(dosstub, 0x72);
    pb_push(dosstub, 0x61);
    pb_push(dosstub, 0x6D);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x63);
    pb_push(dosstub, 0x61);
    pb_push(dosstub, 0x6E);
    pb_push(dosstub, 0x6E);
    pb_push(dosstub, 0x6F);
    pb_push(dosstub, 0x74);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x62);
    pb_push(dosstub, 0x65);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x72);
    pb_push(dosstub, 0x75);
    pb_push(dosstub, 0x6E);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x69);
    pb_push(dosstub, 0x6E);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x44);
    pb_push(dosstub, 0x4F);
    pb_push(dosstub, 0x53);
    pb_push(dosstub, 0x20);
    pb_push(dosstub, 0x6D);
    pb_push(dosstub, 0x6F);
    pb_push(dosstub, 0x64);
    pb_push(dosstub, 0x65);
    pb_push(dosstub, 0x2E);
    pb_push(dosstub, 0x0D);
    pb_push(dosstub, 0x0D);
    pb_push(dosstub, 0x0A);
    pb_push(dosstub, 0x24);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pb_push(dosstub, 0x00);
    pw_copy_into(buf, 0x40, dosstub.data, dosstub.len);

    pb_put32(buf, 0x80, 0x00004550);
    pb_put16(buf, 0x84, 0x8664);
    !!! The number of sections: .text, .rdata, .idata, then whichever of .edata and
    !!! .bdebug the image has, then every section the driver reserved.
    int nsec = 3;
    if has_edata {
        nsec = nsec + 1;
    }
    if has_ddata {
        nsec = nsec + 1;
    }
    !!! The `.pdata` and `.xdata` of -unwind are sections of the table too. An image of
    !!! naked functions only has no `.xdata`, and its `.pdata` is written all the same.
    if has_unwind {
        nsec = nsec + 1;
    }
    if has_xdata {
        nsec = nsec + 1;
    }
    @PwSec scn = pw_secs;
    while scn != null {
        nsec = nsec + 1;
        scn = scn.next;
    }
    if has_reloc {
        nsec = nsec + 1;
    }
    if has_rsrc {
        nsec = nsec + 1;
    }
    pb_put16(buf, 0x86, nsec);
    pb_put16(buf, 0x94, 0xF0);
    int file_chars = 0x0002 | 0x0020 | 0x0004 | 0x0008;
    if pw_type == 1 {
        file_chars = file_chars | 0x2000;
    }
    pb_put16(buf, 0x96, file_chars);

    int o = 0x98;
    pb_put16(buf, o, 0x020B);
    !!! The entry point: the stub at the top of .text, unless the driver named one
    !!! with --entry (an RVA, or a function of the program, which cmp.b resolves).
    int start = PEW_TEXT_RVA;
    if pw_entry_rva != 0 {
        start = pw_entry_rva;
    }
    pb_put32(buf, o + 16, start);
    pb_put32(buf, o + 20, PEW_TEXT_RVA);
    int x = o + 24;
    pb_put64(buf, x + 0, pw_image_base);
    pb_put32(buf, x + 8, pw_sect_align);
    pb_put32(buf, x + 12, pw_file_align);
    pb_put16(buf, x + 16, 6);
    pb_put16(buf, x + 18, 0);
    pb_put16(buf, x + 20, 0);
    pb_put16(buf, x + 22, 0);
    pb_put16(buf, x + 24, 6);
    pb_put16(buf, x + 26, 0);
    pb_put32(buf, x + 32, img_end);
    pb_put32(buf, x + 36, hdr_sz);
    !!! A window program that asked for no console is marked as a GUI one: that is
    !!! the field Windows reads to decide whether to allocate a console. Anything
    !!! else stays a console image, unless --subsystem named one.
    int subsys = 3;
    if pw_no_window_con != 0 && pw_type == 2 {
        subsys = 2;
    }
    if pw_subsystem == 0 {
        subsys = 3;
    } else if pw_subsystem == 2 {
        subsys = 2;
    } else if pw_subsystem == 1 {
        subsys = 1;
    } else if pw_subsystem == 10 {
        subsys = 10;
    }
    pb_put16(buf, x + 44, subsys);
    int dll_flags = 0x0040 | 0x0020;
    if pw_type == 1 {
        dll_flags = dll_flags | 0x2000;
    } else {
        dll_flags = dll_flags | 0x0100;
    }
    dll_flags = pw_dll_flags_apply(dll_flags);
    pb_put16(buf, x + 46, dll_flags);
    !!! SizeOfStackReserve / SizeOfStackCommit (x + 48 and x + 56), then
    !!! SizeOfHeapReserve / SizeOfHeapCommit (x + 64 and x + 72). The 64-bit
    !!! optional header keeps 8 bytes for each, and the stack pair comes first:
    !!! writing the heap sizes at the stack offsets left SizeOfStackReserve and its
    !!! commit zero, and an image whose stack cannot grow dies as soon as a frame is
    !!! deeper than the first page. One page is committed and the rest is reserved:
    !!! the loader commits more on demand, and a reserve costs address space, not
    !!! memory. The reserve is what a program that walks a tree recursively may use,
    !!! so it is generous: this compiler compiles itself, and its own statement
    !!! walkers go one frame deeper for every nested `if` of the file they read. A
    !!! megabyte ran out on a function with ninety `elif` arms (runtime/bwin.b
    !!! writes one), which is why the reserve is 32 of them.
    pb_put64(buf, x + 48, 0x2000000);
    pb_put64(buf, x + 56, 0x1000);
    pb_put64(buf, x + 64, 0x100000);
    pb_put64(buf, x + 72, 0x1000);
    pb_put32(buf, x + 84, 16);

    if has_edata {
        pb_put32(buf, 0x108, pw_edata_rva);
        pb_put32(buf, 0x10C, pw_edata.len);
    }
    !!! Import Directory (data directory entry 1). An image that imports nothing
    !!! writes no directory at all: a driver or a firmware application must not even
    !!! carry the terminator of a table nothing fills.
    if pw_imports == null {
        pb_put32(buf, 0x110, 0);
        pb_put32(buf, 0x114, 0);
    } else {
        pb_put32(buf, 0x110, pw_idata_rva);
        pb_put32(buf, 0x114, pw_idata.len);
    }
    !!! Base Relocation Directory (data directory entry 5): what an EFI application
    !!! carries and what tells the firmware the image may be moved at all.
    if has_reloc {
        pb_put32(buf, 0x130, pw_reloc_rva);
        pb_put32(buf, 0x134, pw_reloc.len);
    }
    !!! Exception Directory (data directory entry 3): the RUNTIME_FUNCTION array of
    !!! -unwind, which is what the x64 unwinder and a kernel's stack walk read.
    if has_unwind {
        pb_put32(buf, 0x120, pw_pdata_rva);
        pb_put32(buf, 0x124, pw_pdata.len);
    }
    !!! Resource Directory (data directory entry 2): what Explorer, LoadIcon and
    !!! every other reader of a `.rsrc` section looks at.
    if has_rsrc {
        pb_put32(buf, 0x118, pw_rsrc_rva);
        pb_put32(buf, 0x11C, pw_rsrc.len);
    }

    int s = 0x188;
    pb_put32(buf, s, 0x7865742E);
    pb_put32(buf, s + 4, 0x00000074);
    pb_put32(buf, s + 8, pw_rdata_rva - PEW_TEXT_RVA);
    pb_put32(buf, s + 12, PEW_TEXT_RVA);
    pb_put32(buf, s + 16, t_raw);
    pb_put32(buf, s + 20, t_ofs);
    pb_put32(buf, s + 36, 0xE0000020);
    s = s + 40;
    pb_put32(buf, s, 0x6164722E);
    pb_put32(buf, s + 4, 0x00006174);
    pb_put32(buf, s + 8, pw_rdata.len);
    pb_put32(buf, s + 12, pw_rdata_rva);
    pb_put32(buf, s + 16, r_raw);
    pb_put32(buf, s + 20, r_ofs);
    pb_put32(buf, s + 36, 0x40000040);
    s = s + 40;
    pb_put32(buf, s, 0x6164692E);
    pb_put32(buf, s + 4, 0x00006174);
    pb_put32(buf, s + 8, pw_idata.len);
    pb_put32(buf, s + 12, pw_idata_rva);
    pb_put32(buf, s + 16, i_raw);
    pb_put32(buf, s + 20, i_ofs);
    pb_put32(buf, s + 36, 0xC0000040);
    s = s + 40;
    if has_edata {
        pb_put32(buf, s, 0x6164652E);
        pb_put32(buf, s + 4, 0x00006174);
        pb_put32(buf, s + 8, pw_edata.len);
        pb_put32(buf, s + 12, pw_edata_rva);
        pb_put32(buf, s + 16, e_raw);
        pb_put32(buf, s + 20, e_ofs);
        pb_put32(buf, s + 36, 0x40000040);
        s = s + 40;
    }
    !!! The debug block of a `-d` image: read-only data, and the only section a
    !!! debugger looks at by its signature rather than by an address. The two words
    !!! are `.bdebug` and the NUL that pads the eight-byte name.
    if has_ddata {
        pb_put32(buf, s, 0x6564622E);
        pb_put32(buf, s + 4, 0x00677562);
        pb_put32(buf, s + 8, pw_ddata.len);
        pb_put32(buf, s + 12, pw_ddata_rva);
        pb_put32(buf, s + 16, d_raw);
        pb_put32(buf, s + 20, d_ofs);
        pb_put32(buf, s + 36, 0x40000040);
        s = s + 40;
    }
    !!! The `.pdata` and `.xdata` of -unwind: read-only data, and the two sections the
    !!! x64 unwinder reads. An image of naked functions only has no `.xdata`.
    if has_unwind {
        pb_put32(buf, s, 0x6164702E);          !!! `.pda`
        pb_put32(buf, s + 4, 0x00006174);      !!! `ta` and the NUL padding
        pb_put32(buf, s + 8, pw_pdata.len);
        pb_put32(buf, s + 12, pw_pdata_rva);
        pb_put32(buf, s + 16, p_raw);
        pb_put32(buf, s + 20, p_ofs);
        pb_put32(buf, s + 36, 0x40000040);
        s = s + 40;
    }
    if has_xdata {
        pb_put32(buf, s, 0x6164782E);          !!! `.xda`
        pb_put32(buf, s + 4, 0x00006174);      !!! `ta` and the NUL padding
        pb_put32(buf, s + 8, pw_xdata.len);
        pb_put32(buf, s + 12, pw_xdata_rva);
        pb_put32(buf, s + 16, x_raw);
        pb_put32(buf, s + 20, x_ofs);
        pb_put32(buf, s + 36, 0x40000040);
        s = s + 40;
    }
    !!! The sections the driver reserved with --section: empty, zero filled, and
    !!! named the way it asked. Their file offsets follow the section before them,
    !!! which is the same walk pw_write does when it sizes the file.
    int c_ofs = c_start;
    @PwSec sc2 = pw_secs;
    while sc2 != null {
        !!! The eight bytes of a section name, as the two 32-bit words a header
        !!! holds: the name is shorter than eight, so what follows it is NUL.
        @char nm = (@char)sc2.name;
        int n0 = 0;
        int n1 = 0;
        int k = 0;
        bool done = false;
        while k < 8 {
            char ch = (char)0;
            if !done {
                if nm[k] == (char)0 {
                    done = true;
                } else {
                    ch = nm[k];
                }
            }
            if k < 4 {
                n0 = n0 | (((int)ch) << (k * 8));
            } else {
                n1 = n1 | (((int)ch) << ((k - 4) * 8));
            }
            k = k + 1;
        }
        pb_put32(buf, s, n0);
        pb_put32(buf, s + 4, n1);
        pb_put32(buf, s + 8, sc2.bytes);
        pb_put32(buf, s + 12, sc2.rva);
        int c_raw = pw_align_200(sc2.bytes);
        if c_raw == 0 {
            c_raw = pw_align_200(1);
        }
        pb_put32(buf, s + 16, c_raw);
        pb_put32(buf, s + 20, c_ofs);
        pb_put32(buf, s + 36, sc2.chars);
        c_ofs = c_ofs + c_raw;
        s = s + 40;
        sc2 = sc2.next;
    }
    !!! The `.reloc` of an EFI image, between the reserved sections and .rsrc.
    if has_reloc {
        pb_put32(buf, s, 0x6C65722E);          !!! `.rel`
        pb_put32(buf, s + 4, 0x0000636F);      !!! `oc` and the NUL padding
        pb_put32(buf, s + 8, pw_reloc.len);
        pb_put32(buf, s + 12, pw_reloc_rva);
        pb_put32(buf, s + 16, l_raw);
        pb_put32(buf, s + 20, l_ofs);
        pb_put32(buf, s + 36, 0x42000040);
        s = s + 40;
    }
    !!! The `.rsrc` the resources built: read-only data, and the last section.
    if has_rsrc {
        pb_put32(buf, s, 0x7273722E);          !!! `.rsr`
        pb_put32(buf, s + 4, 0x00000063);      !!! `c` and the NUL padding
        pb_put32(buf, s + 8, pw_rsrc.len);
        pb_put32(buf, s + 12, pw_rsrc_rva);
        pb_put32(buf, s + 16, s_raw);
        pb_put32(buf, s + 20, s_ofs);
        pb_put32(buf, s + 36, 0x40000040);
        s = s + 40;
    }
}

!!! ---- reading the image back (--verify) ----
!!!
!!! The check reads the bytes that were just written, so what it says is about the
!!! image and not about the writer's idea of it. It is the one write64.cpp makes,
!!! message for message, so a build that asks for it gets the same answer from
!!! either chain.

!!! A byte of the image, as a number: `char` is signed, so the eight bits are taken
!!! back from the sign for everything past 127.
int pw_by -> @PEBuf b, int off {
    int v = (int)b.data[off];
    if v < 0 {
        v = v + 256;
    }
    return v;
}

int pw_u16 -> @PEBuf b, int off {
    return pw_by(b, off) + pw_by(b, off + 1) * 256;
}

utype int pw_u32 -> @PEBuf b, int off {
    utype int a = (utype int)pw_by(b, off);
    utype int c = (utype int)pw_by(b, off + 1);
    utype int e = (utype int)pw_by(b, off + 2);
    utype int f = (utype int)pw_by(b, off + 3);
    return a + c * 256 + e * 65536 + f * 16777216;
}

!!! A number as eight hex digits with `0x` in front: the layout lines print
!!! addresses and sizes the way the C++ chain does, character for character.
str pw_hex8 -> int v {
    str digits = "0123456789ABCDEF";
    str out = "0x";
    int i = 28;
    while i >= 0 {
        int nib = (v >> i) & 15;
        out = out + (str)digits[nib];
        i = i - 4;
    }
    return out;
}

!!! A number as hex digits and no leading zero, without `0x`: `%X` of the layout
!!! line, which is how the C++ chain prints the two alignments.
str pw_hex_short -> int v {
    str digits = "0123456789ABCDEF";
    str out = "";
    int i = 28;
    int started = 0;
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

!!! The same for a 64-bit value: the preferred load address is past 32 bits, and
!!! `%llX` is what the C++ chain prints there.
str pw_hex64 -> utype longlong v {
    str digits = "0123456789ABCDEF";
    str out = "";
    int i = 60;
    int started = 0;
    while i >= 0 {
        utype longlong nib = (v >> i) & 15;
        if nib != 0 || started != 0 || i == 0 {
            out = out + (str)digits[(int)nib];
            started = 1;
        }
        i = i - 4;
    }
    return out;
}

!!! Whether a value is an alignment the format allows: a power of two of at least
!!! 0x200.
bool pw_align_ok -> int a {
    if a < 0x200 {
        return false;
    }
    return (a & (a - 1)) == 0;
}

!!! A section name padded with spaces to eight characters, the width the layout lines
!!! give it.
str pw_pad8 -> str name {
    str out = name;
    while pe_len(out) < 8 {
        out = out + " ";
    }
    return out;
}

!!! The name of one section header as a text of its own (at most eight characters).
str pw_sec_name -> @PEBuf buf, int s {    @char cell;
    malloc(@cell, 9);
    int i = 0;
    while i < 8 {
        char c = (char)buf.data[s + i];
        if c == (char)0 {
            i = 8;
        } else {
            cell[i] = c;
            i = i + 1;
        }
    }
    cell[i] = (char)0;
    return (str)cell;
}

!!! Whether the eight bytes of the section header at `s` begin with `lit`.
bool pw_sec_named -> @PEBuf buf, int s, str lit {
    int i = 0;
    while lit[i] != (char)0 {
        if i >= 8 {
            return false;
        }
        if (char)buf.data[s + i] != lit[i] {
            return false;
        }
        i = i + 1;
    }
    return true;
}

!!! The image, checked. The empty answer is `it holds together`; anything else is
!!! the reason it does not.
str pw_verify_image -> @PEBuf buf {
    @char d = buf.data;
    if buf.len < 0x200 {
        return "the file is smaller than its headers";
    }
    if d[0] != 'M' || d[1] != 'Z' {
        return "no DOS signature";
    }
    int pe = pw_u32(buf, 0x3C);
    if pe + 0x108 > buf.len {
        return "the PE header stands past the file";
    }
    if d[pe] != 'P' || d[pe + 1] != 'E' {
        return "no PE signature";
    }
    int nsec = (int)pw_u16(buf, pe + 6);
    int optsz = (int)pw_u16(buf, pe + 20);
    int secoff = pe + 24 + optsz;
    if secoff + nsec * 40 > buf.len {
        return "the section table runs past the file";
    }
    int o = pe + 24;
    int entry = (int)pw_u32(buf, o + 16);
    int imgsz = (int)pw_u32(buf, o + 56);
    int sect_align = (int)pw_u32(buf, o + 32);
    int file_align = (int)pw_u32(buf, o + 36);
    if !pw_align_ok(sect_align) {
        return "the section alignment is not a power of two";
    }
    if !pw_align_ok(file_align) {
        return "the file alignment is not a power of two";
    }
    if imgsz == 0 {
        return "SizeOfImage is zero";
    }
    int i = 0;
    int entry_ok = 0;
    while i < nsec {
        int s = secoff + i * 40;
        str name = pw_sec_name(buf, s);
        int vsize = (int)pw_u32(buf, s + 8);
        int rva = (int)pw_u32(buf, s + 12);
        int raw = (int)pw_u32(buf, s + 16);
        int ofs = (int)pw_u32(buf, s + 20);
        int chars = (int)pw_u32(buf, s + 36);
        if raw > 0 {
            if ofs + raw > buf.len {
                return "section " + name + " runs past the file";
            }
            if ofs - (ofs / file_align) * file_align != 0 {
                return "section " + name + " does not start on a file alignment";
            }
        }
        if rva - (rva / sect_align) * sect_align != 0 {
            return "section " + name + " does not start on a section alignment";
        }
        if vsize == 0 {
            return "section " + name + " has no virtual size";
        }
        if rva + vsize > imgsz {
            return "section " + name + " ends past SizeOfImage";
        }
        !!! A section alignment below the page size makes the loader map each section
        !!! at its file offset, so the two have to be the same.
        if sect_align < 0x1000 {
            if rva != ofs {
                return "section " + name + " is not at its file offset (a section alignment below 0x1000 asks for that)";
            }
        }
        if entry >= rva {
            if entry < rva + vsize {
                if (chars & 0x20000000) != 0 {
                    entry_ok = 1;
                }
            }
        }
        int j = 0;
        while j < i {
            int s2 = secoff + j * 40;
            int rva2 = (int)pw_u32(buf, s2 + 12);
            int vsize2 = (int)pw_u32(buf, s2 + 8);
            if rva2 < rva + vsize {
                if rva < rva2 + vsize2 {
                    return "sections " + pw_sec_name(buf, s2) + " and " + name + " overlap";
                }
            }
            j = j + 1;
        }
        i = i + 1;
    }
    if entry_ok == 0 {
        return "the entry point is not in an executable section";
    }
    !!! The data directories that carry a table of their own: each one has to point
    !!! into a section. The first three are the export, import and resource ones.
    int dir = 0;
    while dir < 3 {
        int drva = (int)pw_u32(buf, o + 112 + dir * 8);
        if drva != 0 {
            int found = 0;
            int k = 0;
            while k < nsec {
                int s = secoff + k * 40;
                int a = (int)pw_u32(buf, s + 12);
                int z = (int)pw_u32(buf, s + 8);
                if drva >= a {
                    if drva < a + z {
                        found = 1;
                    }
                }
                k = k + 1;
            }
            if found == 0 {
                return "a data directory points outside every section";
            }
        }
        dir = dir + 1;
    }
    !!! The debug block, when there is one: its own header has to agree with the
    !!! section it sits in, and every table of its table of contents has to fit.
    int b = 0;
    while b < nsec {
        int s = secoff + b * 40;
        if pw_sec_named(buf, s, ".bdebug") {
            int ofs = (int)pw_u32(buf, s + 20);
            int vsize = (int)pw_u32(buf, s + 8);
            if ofs + 24 > buf.len {
                return "the debug block is cut off";
            }
            if d[ofs] != 'B' || d[ofs + 1] != 'D' || d[ofs + 2] != 'B' || d[ofs + 3] != 'G' {
                return "the debug block has no signature";
            }
            int toc_count = (int)pw_u32(buf, ofs + 16);
            int total = (int)pw_u32(buf, ofs + 20);
            if toc_count == 0 || toc_count > 8 {
                return "the debug block names no tables";
            }
            if total != vsize {
                return "the debug block's size does not match its section";
            }
            if 24 + toc_count * 16 > total {
                return "the debug block's table of contents runs past it";
            }
            int t = 0;
            while t < toc_count {
                int e = ofs + 24 + t * 16;
                int off = (int)pw_u32(buf, e + 4);
                int sz = (int)pw_u32(buf, e + 8);
                if off + sz > vsize {
                    return "a table of the debug block runs past it";
                }
                t = t + 1;
            }
            b = nsec;
        } else {
            b = b + 1;
        }
    }
    return "";
}

!!! ---- the reports that only read the writer's own tables ----
!!!
!!! write64.cpp writes these from the same three lists, in the same order, so the
!!! two chains produce the same files. They stand here rather than reading the image
!!! back: the sections, the imports and the exports are what the writer still has in
!!! its hands at this point.

!!! Write one text to a file. A file that cannot be opened is left alone: the report
!!! is not worth failing a build over.
void pw_write_text -> str path, str text {
    @void f = getFile(path, "w");
    if f == null {
        end;
    }
    int written;
    WriteFile(f, text, pe_len(text), @written, null);
    CloseHandle(f);
}

!!! The sections of the image as `--map` lists them: the same lines the layout dump
!!! prints, which is what the file is for.
str pw_map_sections -> @PEBuf buf, int nsec {
    str out = "sections\n";
    int ls = 0x188;
    int li = 0;
    while li < nsec {
        out = out + "  " + pw_pad8(pw_sec_name(buf, ls)) +
              " rva " + pw_hex8((int)pw_u32(buf, ls + 12)) +
              " size " + pw_hex8((int)pw_u32(buf, ls + 8)) +
              " raw " + pw_hex8((int)pw_u32(buf, ls + 20)) + "\n";
        ls = ls + 40;
        li = li + 1;
    }
    return out;
}

!!! --map: what the image holds, in one text file.
void pw_write_map -> @PEBuf buf, int nsec {
    str out = "image " + pw_export_name + "\n";
    out = out + pw_map_sections(buf, nsec);
    if pw_entry_rva != 0 {
        out = out + "entry " + pw_hex8(pw_entry_rva) + "\n";
    }
    if !pe_eq(pw_rep_functions, "") {
        out = out + "functions\n" + pw_rep_functions;
    }
    if !pe_eq(pw_rep_frames, "") {
        out = out + "frames\n" + pw_rep_frames;
    }
    if !pe_eq(pw_rep_calls, "") {
        out = out + "calls\n" + pw_rep_calls;
    }
    if !pe_eq(pw_rep_coverage, "") {
        out = out + "coverage\n" + pw_rep_coverage;
    }
    if pw_imports != null {
        out = out + "imports\n";
        @PEImport im = pw_imports;
        while im != null {
            out = out + "  " + pw_hex8(im.iat_rva) + "  " + im.dll + "  " + im.fname + "\n";
            im = im.next;
        }
    }
    if pw_exports != null {
        out = out + "exports\n";
        @PEExport ex = pw_exports;
        while ex != null {
            out = out + "  " + pw_hex8(ex.rva) + "  " + ex.name + "\n";
            ex = ex.next;
        }
    }
    pw_write_text(pw_map_file, out);
}

!!! --imports-report: every import, and whether the code calls it.
void pw_write_imports_report {
    str out = "# dll\tfunction\tiat_rva\tcode_calls_it\n";
    @PEImport im = pw_imports;
    while im != null {
        out = out + im.dll + "\t" + im.fname + "\t" + pw_hex8(im.iat_rva) + "\t";
        if im.used {
            out = out + "yes\n";
        } else {
            out = out + "no\n";
        }
        im = im.next;
    }
    pw_write_text(pw_imports_report, out);
}

!!! --implib: the import library of the exports, in the format `-l<name>` reads
!!! (BLIB: code, exports, imports). One entry per export, named after the image, so a
!!! program can link this DLL through `-l<name>` the way it links the runtime.
void pw_write_implib {
    if pw_exports == null {
        end;
    }
    @PEBuf b = pw_new_buf();
    pb_add32(b, 0x42494C42);           !!! BLIB, the magic `-l<name>` reads
    pb_add32(b, 0);                    !!! no code: every symbol is an import
    pb_add32(b, 0);                    !!! no exports of its own
    pb_add32(b, pw_export_count());
    @PEExport ex = pw_exports;
    while ex != null {
        pb_add32(b, 0);                !!! the offset the code section would use
        !!! A string of the library is a length and then the text with its NUL, which
        !!! is what `-l<name>` reads back (see pw_write_implib's writer in write64.cpp).
        pb_add32(b, pe_len(pw_export_name) + 1);
        pb_add_str(b, pw_export_name); !!! the DLL the symbol comes from
        pb_add32(b, pe_len(ex.name) + 1);
        pb_add_str(b, ex.name);
        ex = ex.next;
    }
    @void f = getFile(pw_implib, "w");
    if f != null {
        int written;
        WriteFile(f, (str)b.data, b.len, @written, null);
        CloseHandle(f);
    }
}

!!! The image, written to `path`. 0 on success.
!!! The file name of a path: what follows the last `\` or `/`. The image gives
!!! itself this name in its export directory, the way a linker's /OUT names it.
str pw_file_name -> str path {
    @char p = (@char)path;
    int i = 0;
    int at = -1;
    while p[i] != (char)0 {
        if p[i] == '\\' || p[i] == '/' {
            at = i;
        }
        i = i + 1;
    }
    if at < 0 {
        return path;
    }
    return (str)(p + (at + 1));
}

!!! ---- the C import library (--c-dll-import) ----
!!!
!!! `--implib` writes the library blang's own `-l<name>` reads. A C or C++ program
!!! links with `ld`, which wants an import library in the GNU format instead: the
!!! archive `dlltool -k -d <name>.def -l lib<name>.a` would write for the same
!!! exports. This writes that archive out of the export table of the DLL being built.
!!!
!!! The members are COFF objects, and the archive carries the symbol index (the `/`
!!! member) that makes ld pull a member in when it sees a name in it. The member
!!! *names* matter as much as the contents: ld's linker script collects the
!!! `.idata$4` and `.idata$5` pieces with `SORT_BY_NAME(*)(...)`, and a `*` wildcard
!!! sorts them by the file name of the member they came from. `<lib>_h.o` therefore
!!! comes first, `<lib>_s00000.o`, `<lib>_s00001.o`, ... in the middle, and
!!! `<lib>_t.o` last - which is the order the two chains need, with the eight zero
!!! bytes that end them behind every entry. (Named `head.o`, `iname.o`, `s0.o`,
!!! `s1.o` the terminator came first, the loader read an empty import list and every
!!! call through the IAT jumped to address 0.)

int kCdiAddr32nb = 0x0003;    !!! IMAGE_REL_AMD64_ADDR32NB
int kCdiRel32 = 0x0004;       !!! IMAGE_REL_AMD64_REL32

int kCdiText = 0x60500020;    !!! code, read, align 16
int kCdiData = 0xC0300040;    !!! data, read/write, align 4
int kCdiData8 = 0xC0400040;   !!! ... align 8
int kCdiBss = 0xC0300080;     !!! uninitialised, align 4
int kCdiIdata2 = 0xC0300040;
int kCdiIdata4 = 0xC0300000;
int kCdiIdata5 = 0xC0400000;
int kCdiIdata6 = 0xC0200000;
int kCdiIdata7 = 0xC0300000;

!!! One relocation of a section: where it stands, the symbol it names and its type.
!!! The field is `rtype` and not `type`: the latter is a word the parser starts a
!!! declaration with.
type CdiReloc {
    int off;
    int sym;
    int rtype;
    @CdiReloc next;
};

!!! One section of a member. `data_at` and `rel_at` are filled in when the object is
!!! laid out, because everything after the section table moves with the sizes.
type CdiSec {
    str name;
    int chars;
    int align;
    @PEBuf data;
    @CdiReloc relocs;
    @CdiReloc relocs_tail;
    int data_at;
    int rel_at;
    @CdiSec next;
};

!!! One symbol of the symbol table.
type CdiSym {
    str name;
    int sec;          !!! 1-based, 0 undefined
    int scl;          !!! 2 = external, 3 = a section
    int value;
    @CdiSym next;
};

!!! One symbol of the archive index, with the member it lives in.
type CdiIdx {
    str name;
    int member;
    @CdiIdx next;
};

type CdiMember {
    str name;        !!! the file name of the member, which is what ld sorts by
    str ar_name;     !!! what the sixteen bytes of the header carry
    @PEBuf obj;
    int at;          !!! where its header stands in the archive
    @CdiMember next;
};

!!! A byte, two bytes and four bytes written into a block at an absolute offset: the
!!! objects are laid out field by field, which is not something `push` can do.
void pw_w8at -> @char d, int off, int v {
    d[off] = (char)(v & CHAR_MAX);
}

void pw_w16at -> @char d, int off, int v {
    d[off] = (char)(v & CHAR_MAX);
    d[off + 1] = (char)((v >> 8) & CHAR_MAX);
}

void pw_w32at -> @char d, int off, int v {
    d[off] = (char)(v & CHAR_MAX);
    d[off + 1] = (char)((v >> 8) & CHAR_MAX);
    d[off + 2] = (char)((v >> 16) & CHAR_MAX);
    d[off + 3] = (char)((v >> 24) & CHAR_MAX);
}

!!! The same four bytes the other way round: an archive index is big-endian.
void pw_w32be -> @char d, int off, int v {
    d[off] = (char)((v >> 24) & CHAR_MAX);
    d[off + 1] = (char)((v >> 16) & CHAR_MAX);
    d[off + 2] = (char)((v >> 8) & CHAR_MAX);
    d[off + 3] = (char)(v & CHAR_MAX);
}

int pw_cdi_align -> int v, int a {
    if a <= 1 {
        return v;
    }
    return (v + a - 1) & (0 - a);
}

int pw_cdi_sec_count -> @CdiSec s {
    int n = 0;
    while s != null {
        n = n + 1;
        s = s.next;
    }
    return n;
}

int pw_cdi_reloc_count -> @CdiReloc r {
    int n = 0;
    while r != null {
        n = n + 1;
        r = r.next;
    }
    return n;
}

int pw_cdi_sym_count -> @CdiSym y {
    int n = 0;
    while y != null {
        n = n + 1;
        y = y.next;
    }
    return n;
}

@CdiSec pw_cdi_sec -> @CdiSec head, str name, int chars, int align {
    CdiSec proto;
    @CdiSec s;
    malloc(@s, size proto);
    s.name = name;
    s.chars = chars;
    s.align = align;
    s.data = pw_new_buf();
    s.relocs = null;
    s.relocs_tail = null;
    s.data_at = 0;
    s.rel_at = 0;
    s.next = null;
    if head == null {
        return s;
    }
    @CdiSec t = head;
    while t.next != null {
        t = t.next;
    }
    t.next = s;
    return head;
}

void pw_cdi_sec_zeros -> @CdiSec s, int n {
    int i = 0;
    while i < n {
        pb_push(s.data, 0);
        i = i + 1;
    }
}

void pw_cdi_reloc -> @CdiSec s, int off, int sym, int rtype {
    CdiReloc proto;
    @CdiReloc r;
    malloc(@r, size proto);
    r.off = off;
    r.sym = sym;
    r.rtype = rtype;
    r.next = null;
    if s.relocs == null {
        s.relocs = r;
    } else {
        s.relocs_tail.next = r;
    }
    s.relocs_tail = r;
}

@CdiSym pw_cdi_sym -> @CdiSym head, str name, int sec, int scl, int value {
    CdiSym proto;
    @CdiSym y;
    malloc(@y, size proto);
    y.name = name;
    y.sec = sec;
    y.scl = scl;
    y.value = value;
    y.next = null;
    if head == null {
        return y;
    }
    @CdiSym t = head;
    while t.next != null {
        t = t.next;
    }
    t.next = y;
    return head;
}

!!! One COFF object file: the file header, the section table, the bytes of every
!!! section, the relocations, the symbol table and the string table, in that order.
void pw_cdi_object -> @PEBuf out, @CdiSec secs, @CdiSym syms {
    int nsec = pw_cdi_sec_count(secs);
    int at = 20 + nsec * 40;
    @CdiSec s = secs;
    while s != null {
        if s.data.len > 0 {
            at = pw_cdi_align(at, s.align);
            s.data_at = at;
            at = at + s.data.len;
        }
        s = s.next;
    }
    s = secs;
    while s != null {
        int nrel = pw_cdi_reloc_count(s.relocs);
        if nrel > 0 {
            at = pw_cdi_align(at, 4);
            s.rel_at = at;
            at = at + nrel * 10;
        }
        s = s.next;
    }
    int sym_at = at;

    !!! The symbol table, and the string table its long names go into. The table
    !!! starts with its own size, which is why the offsets start at four.
    @PEBuf strtab = pw_new_buf();
    pb_add32(strtab, 0);
    @PEBuf symtab = pw_new_buf();
    @CdiSym y = syms;
    while y != null {
        @PEBuf e = pw_new_buf();
        str yn = y.name;
        if pe_len(yn) <= 8 {
            int k = 0;
            while k < pe_len(yn) {
                pb_push(e, (int)yn[k] & CHAR_MAX);
                k = k + 1;
            }
            while e.len < 8 {
                pb_push(e, 0);
            }
        } else {
            !!! A long name: the first four bytes stay zero and the offset into the
            !!! string table goes in the second four.
            pb_add32(e, 0);
            pb_add32(e, 0);
            pb_put32(e, 4, strtab.len);
            pb_add_str(strtab, y.name);
        }
        pb_add32(e, y.value);
        pb_add16(e, y.sec);
        pb_add16(e, 0);
        pb_push(e, y.scl);
        pb_push(e, 0);
        pb_add_raw(symtab, e.data, e.len);
        y = y.next;
    }
    pb_put32(strtab, 0, strtab.len);

    int base = out.len;
    int total = sym_at + symtab.len + strtab.len;
    int i = 0;
    while i < total {
        pb_push(out, 0);
        i = i + 1;
    }
    @char d = out.data;

    !!! File header: AMD64, no optional header, no timestamp (the same input has to
    !!! give the same file), and the debug records stripped.
    pw_w16at(d, base + 0, 0x8664);
    pw_w16at(d, base + 2, nsec);
    pw_w32at(d, base + 8, sym_at);
    pw_w32at(d, base + 12, pw_cdi_sym_count(syms));
    pw_w16at(d, base + 16, 0);
    pw_w16at(d, base + 18, 0x0004);

    s = secs;
    int si = 0;
    while s != null {
        int so = base + 20 + si * 40;
        str sn = s.name;
        int k = 0;
        while k < 8 {
            pw_w8at(d, so + k, 0);
            k = k + 1;
        }
        k = 0;
        while k < pe_len(sn) && k < 8 {
            pw_w8at(d, so + k, (int)sn[k] & CHAR_MAX);
            k = k + 1;
        }
        @PEBuf sdata = s.data;
        pw_w32at(d, so + 16, sdata.len);
        pw_w32at(d, so + 20, s.data_at);
        pw_w32at(d, so + 24, s.rel_at);
        pw_w16at(d, so + 32, pw_cdi_reloc_count(s.relocs));
        pw_w32at(d, so + 36, s.chars);
        if sdata.len > 0 {
            pw_copy_into(out, base + s.data_at, sdata.data, sdata.len);
        }
        @CdiReloc r = s.relocs;
        int ri = 0;
        while r != null {
            int ro = base + s.rel_at + ri * 10;
            pw_w32at(d, ro, r.off);
            pw_w32at(d, ro + 4, r.sym);
            pw_w16at(d, ro + 8, r.rtype);
            r = r.next;
            ri = ri + 1;
        }
        s = s.next;
        si = si + 1;
    }
    pw_copy_into(out, base + sym_at, symtab.data, symtab.len);
    pw_copy_into(out, base + sym_at + symtab.len, strtab.data, strtab.len);
}

!!! The name dlltool gives the library itself: the file name with everything that is
!!! not a letter or a digit turned into an underscore.
str pw_cdi_iname -> str path {
    str p = pw_file_name(path);
    @void cell;
    malloc(@cell, pe_len(p) + 1);
    @char d = (@char)cell;
    int i = 0;
    while i < pe_len(p) {
        char c = p[i];
        if (c >= 'a' && c <= 'z') {
            d[i] = c;
        } else if (c >= 'A' && c <= 'Z') {
            d[i] = c;
        } else if (c >= '0' && c <= '9') {
            d[i] = c;
        } else {
            d[i] = '_';
        }
        i = i + 1;
    }
    d[pe_len(p)] = (char)0;
    return (str)cell;
}

!!! A number as five decimal digits: the members of one import library are numbered
!!! with it, and the sort by file name has to put `s00010.o` after `s00002.o` the
!!! way the numbers say.
str pw_cdi_num5 -> int v {
    str tail = (str)v;
    if pe_len(tail) >= 5 {
        return tail;
    }
    return pe_sub("00000", 0, 5 - pe_len(tail)) + tail;
}

!!! One member of the archive: the 60-byte header, the bytes, and the newline that
!!! keeps the next header on an even offset. `ar_name` is what goes in the sixteen
!!! bytes of the name field (a short name with its `/`, or `/<offset>`).
void pw_cdi_member -> @PEBuf ar, str ar_name, @PEBuf obj {
    str name16 = ar_name;
    while pe_len(name16) < 16 {
        name16 = name16 + " ";
    }
    str size10 = (str)obj.len;
    while pe_len(size10) < 10 {
        size10 = size10 + " ";
    }
    str line = name16 + "0           " + "0     " + "0     " + "644     " + size10 + "`\n";
    pb_add_raw(ar, (@char)line, 60);
    pb_add_raw(ar, obj.data, obj.len);
    if obj.len % 2 != 0 {
        pb_push(ar, 10);
    }
}

!!! +-- the archive: members, index, long names ----

@CdiMember pw_cdi_mem_tail;
@CdiIdx pw_cdi_idx_tail;

@CdiMember pw_cdi_mem_add -> @CdiMember head, str name, @PEBuf obj {
    CdiMember proto;
    @CdiMember m;
    malloc(@m, size proto);
    m.name = name;
    m.ar_name = "";
    m.obj = obj;
    m.at = 0;
    m.next = null;
    if head == null {
        pw_cdi_mem_tail = m;
        return m;
    }
    pw_cdi_mem_tail.next = m;
    pw_cdi_mem_tail = m;
    return head;
}

@CdiIdx pw_cdi_idx_add -> @CdiIdx head, str name, int member {
    CdiIdx proto;
    @CdiIdx x;
    malloc(@x, size proto);
    x.name = name;
    x.member = member;
    x.next = null;
    if head == null {
        pw_cdi_idx_tail = x;
        return x;
    }
    pw_cdi_idx_tail.next = x;
    pw_cdi_idx_tail = x;
    return head;
}

int pw_cdi_idx_count -> @CdiIdx x {
    int n = 0;
    while x != null {
        n = n + 1;
        x = x.next;
    }
    return n;
}

int pw_cdi_mem_count -> @CdiMember m {
    int n = 0;
    while m != null {
        n = n + 1;
        m = m.next;
    }
    return n;
}

@CdiMember pw_cdi_mem_at -> @CdiMember head, int i {
    @CdiMember m = head;
    int k = 0;
    while m != null {
        if k == i {
            return m;
        }
        k = k + 1;
        m = m.next;
    }
    return null;
}

@CdiSec pw_cdi_sec_find -> @CdiSec head, str name {
    @CdiSec s = head;
    while s != null {
        if pe_eq(s.name, name) {
            return s;
        }
        s = s.next;
    }
    return null;
}

!!! Every section of a member, with a section symbol for each: a relocation names
!!! one of them, so they have to be in the symbol table in section order.
@CdiSym pw_cdi_sec_syms -> @CdiSym syms, @CdiSec secs {
    @CdiSec s = secs;
    int i = 0;
    while s != null {
        syms = pw_cdi_sym(syms, s.name, i + 1, 3, 0);
        i = i + 1;
        s = s.next;
    }
    return syms;
}

!!! The head member: the import descriptor ld fills in, and the two symbols ld looks
!!! for by name (`_head_<lib>` and `__IMPORT_DESCRIPTOR_<lib>`).
@PEBuf pw_cdi_obj_head -> str lib {
    @CdiSec secs = null;
    secs = pw_cdi_sec(secs, ".text", kCdiText, 16);
    secs = pw_cdi_sec(secs, ".data", kCdiData, 16);
    secs = pw_cdi_sec(secs, ".bss", kCdiBss, 16);
    secs = pw_cdi_sec(secs, ".idata$2", kCdiIdata2, 4);
    secs = pw_cdi_sec(secs, ".idata$5", kCdiData8, 8);
    secs = pw_cdi_sec(secs, ".idata$4", kCdiIdata4, 4);
    @CdiSec d2 = pw_cdi_sec_find(secs, ".idata$2");
    pw_cdi_sec_zeros(d2, 20);
    !!! The three 32-bit RVAs of the descriptor: OriginalFirstThunk -> .idata$4, Name
    !!! -> the DLL name string in another member, FirstThunk -> .idata$5. They name
    !!! the section symbols of the sections the linker concatenates, whose indices
    !!! are the indices of the symbol table entries added below.
    pw_cdi_reloc(d2, 0, 5, kCdiAddr32nb);
    pw_cdi_reloc(d2, 12, 8, kCdiAddr32nb);
    pw_cdi_reloc(d2, 16, 4, kCdiAddr32nb);
    @CdiSym syms = null;
    syms = pw_cdi_sec_syms(syms, secs);
    syms = pw_cdi_sym(syms, "_head_" + lib, 4, 2, 0);
    syms = pw_cdi_sym(syms, "__IMPORT_DESCRIPTOR_" + lib, 4, 2, 0);
    syms = pw_cdi_sym(syms, "__" + lib + "_iname", 0, 2, 0);
    @PEBuf obj = pw_new_buf();
    pw_cdi_object(obj, secs, syms);
    return obj;
}

!!! One member per export: the thunk `jmp *__imp_x(%rip)`, the IAT slot, the ILT
!!! entry and the hint/name entry the other two point at.
@PEBuf pw_cdi_obj_export -> str lib, str nm {
    @CdiSec secs = null;
    secs = pw_cdi_sec(secs, ".text", kCdiText, 4);
    secs = pw_cdi_sec(secs, ".data", kCdiData, 4);
    secs = pw_cdi_sec(secs, ".bss", kCdiBss, 4);
    secs = pw_cdi_sec(secs, ".idata$7", kCdiIdata7, 4);
    secs = pw_cdi_sec(secs, ".idata$5", kCdiIdata5, 8);
    secs = pw_cdi_sec(secs, ".idata$4", kCdiIdata4, 4);
    secs = pw_cdi_sec(secs, ".idata$6", kCdiIdata6, 2);
    @CdiSec t = pw_cdi_sec_find(secs, ".text");
    !!! jmp *__imp_x(%rip), then the two NOPs dlltool leaves behind the thunk.
    pb_push(t.data, 0xFF);
    pb_push(t.data, 0x25);
    pb_push(t.data, 0);
    pb_push(t.data, 0);
    pb_push(t.data, 0);
    pb_push(t.data, 0);
    pb_push(t.data, 0x90);
    pb_push(t.data, 0x90);
    pw_cdi_sec_zeros(pw_cdi_sec_find(secs, ".idata$7"), 4);
    pw_cdi_sec_zeros(pw_cdi_sec_find(secs, ".idata$5"), 8);
    pw_cdi_sec_zeros(pw_cdi_sec_find(secs, ".idata$4"), 8);
    @CdiSec i6 = pw_cdi_sec_find(secs, ".idata$6");
    pw_cdi_sec_zeros(i6, 2);
    pb_add_raw(i6.data, (@char)nm, pe_len(nm));
    pb_push(i6.data, 0);

    @CdiSym syms = null;
    syms = pw_cdi_sec_syms(syms, secs);
    syms = pw_cdi_sym(syms, nm, 1, 2, 0);
    syms = pw_cdi_sym(syms, "__imp_" + nm, 5, 2, 0);
    syms = pw_cdi_sym(syms, "_head_" + lib, 0, 2, 0);
    !!! The displacement of the thunk is the IAT slot, the two thunk entries point at
    !!! the hint/name (the seventh section, whose symbol index is six), and the
    !!! .idata$7 slot names the descriptor the entry belongs to.
    pw_cdi_reloc(t, 2, 8, kCdiRel32);
    pw_cdi_reloc(pw_cdi_sec_find(secs, ".idata$7"), 0, 9, kCdiAddr32nb);
    pw_cdi_reloc(pw_cdi_sec_find(secs, ".idata$5"), 0, 6, kCdiAddr32nb);
    pw_cdi_reloc(pw_cdi_sec_find(secs, ".idata$4"), 0, 6, kCdiAddr32nb);

    @PEBuf obj = pw_new_buf();
    pw_cdi_object(obj, secs, syms);
    return obj;
}

!!! The member the DLL name lives in. It also carries the eight zero bytes that
!!! terminate the ILT and the IAT: ld appends no terminator of its own, so whatever
!!! stands last in those two chains is their end. Its name is what puts it there
!!! (see the note at the head of this block).
@PEBuf pw_cdi_obj_terminator -> str lib, str dllname {
    @CdiSec secs = null;
    secs = pw_cdi_sec(secs, ".text", kCdiText, 16);
    secs = pw_cdi_sec(secs, ".data", kCdiData, 16);
    secs = pw_cdi_sec(secs, ".bss", kCdiBss, 16);
    secs = pw_cdi_sec(secs, ".idata$4", kCdiIdata2, 4);
    secs = pw_cdi_sec(secs, ".idata$5", kCdiIdata2, 4);
    secs = pw_cdi_sec(secs, ".idata$7", kCdiIdata2, 4);
    pw_cdi_sec_zeros(pw_cdi_sec_find(secs, ".idata$4"), 8);
    pw_cdi_sec_zeros(pw_cdi_sec_find(secs, ".idata$5"), 8);
    @CdiSec s7 = pw_cdi_sec_find(secs, ".idata$7");
    pb_add_raw(s7.data, (@char)dllname, pe_len(dllname));
    pb_push(s7.data, 0);
    while s7.data.len % 4 != 0 {
        pb_push(s7.data, 0);
    }
    @CdiSym syms = null;
    syms = pw_cdi_sec_syms(syms, secs);
    syms = pw_cdi_sym(syms, "__" + lib + "_iname", 6, 2, 0);
    @PEBuf obj = pw_new_buf();
    pw_cdi_object(obj, secs, syms);
    return obj;
}

!!! --c-dll-import=<file>: the import library ld links a C or C++ program against to
!!! reach this DLL. It is written from the export table the image was built with.
void pw_write_c_dll_import {
    str lib = pw_cdi_iname(pw_c_dll_import);
    @CdiMember members = null;
    @CdiIdx index = null;

    !!! ---- <lib>_h.o: the import descriptor and the two head symbols ----
    int self = pw_cdi_mem_count(members);
    members = pw_cdi_mem_add(members, lib + "_h.o", pw_cdi_obj_head(lib));
    index = pw_cdi_idx_add(index, "_head_" + lib, self);
    index = pw_cdi_idx_add(index, "__IMPORT_DESCRIPTOR_" + lib, self);

    !!! ---- one member per export ----
    int e = 0;
    @PEExport ex = pw_exports;
    while ex != null {
        str nm = ex.name;
        str mname = lib + "_s" + pw_cdi_num5(e) + ".o";
        self = pw_cdi_mem_count(members);
        members = pw_cdi_mem_add(members, mname, pw_cdi_obj_export(lib, nm));
        index = pw_cdi_idx_add(index, nm, self);
        index = pw_cdi_idx_add(index, "__imp_" + nm, self);
        e = e + 1;
        ex = ex.next;
    }

    !!! ---- <lib>_t.o: the DLL name, and the end of the two chains ----
    self = pw_cdi_mem_count(members);
    members = pw_cdi_mem_add(members, lib + "_t.o",
                             pw_cdi_obj_terminator(lib, pw_export_name));
    index = pw_cdi_idx_add(index, "__" + lib + "_iname", self);

    !!! ---- the archive ----
    !!!
    !!! The index member comes first, and its size is known before anything is
    !!! written, so the offsets it carries can be worked out in one pass. A member
    !!! name that does not fit the sixteen bytes of a header goes into the `//`
    !!! long-name table and the header carries its offset there instead.
    @PEBuf longnames = pw_new_buf();
    bool any_long = false;
    @CdiMember m = members;
    while m != null {
        m.ar_name = m.name + "/";
        if pe_len(m.name) > 15 {
            any_long = true;
        }
        m = m.next;
    }
    if any_long {
        m = members;
        while m != null {
            if pe_len(m.name) > 15 {
                m.ar_name = "/" + (str)longnames.len;
                pb_add_raw(longnames, (@char)m.name, pe_len(m.name));
                pb_push(longnames, 47);        !!! `/` ends a name in the table
            }
            m = m.next;
        }
        pb_push(longnames, 10);
    }

    int n_idx = pw_cdi_idx_count(index);
    int idx_size = 4 + n_idx * 4;
    @CdiIdx x = index;
    while x != null {
        idx_size = idx_size + pe_len(x.name) + 1;
        x = x.next;
    }
    int at = 8 + 60 + idx_size + (idx_size % 2);
    if any_long {
        at = at + 60 + longnames.len + (longnames.len % 2);
    }
    m = members;
    while m != null {
        m.at = at;
        at = at + 60 + m.obj.len + (m.obj.len % 2);
        m = m.next;
    }

    @PEBuf idx = pw_new_buf();
    !!! The member is padded to an even size here rather than after it: the two
    !!! chains have to write the same bytes, and write64.cpp resizes the index to
    !!! `idx_size + idx_size % 2`. The offsets above already count that byte.
    int i = 0;
    while i < idx_size + (idx_size % 2) {
        pb_push(idx, 0);
        i = i + 1;
    }
    @char d = idx.data;
    pw_w32be(d, 0, n_idx);
    int name_at = 4 + n_idx * 4;
    x = index;
    int k = 0;
    while x != null {
        @CdiMember mm = pw_cdi_mem_at(members, x.member);
        pw_w32be(d, 4 + k * 4, mm.at);
        str xn = x.name;
        int c = 0;
        while c < pe_len(xn) {
            pw_w8at(d, name_at + c, (int)xn[c] & CHAR_MAX);
            c = c + 1;
        }
        name_at = name_at + pe_len(xn) + 1;
        x = x.next;
        k = k + 1;
    }

    @PEBuf ar = pw_new_buf();
    str magic = "!<arch>\n";
    pb_add_raw(ar, (@char)magic, 8);
    pw_cdi_member(ar, "/", idx);
    if any_long {
        pw_cdi_member(ar, "//", longnames);
    }
    m = members;
    while m != null {
        pw_cdi_member(ar, m.ar_name, m.obj);
        m = m.next;
    }
    @void f = getFile(pw_c_dll_import, "w");
    if f != null {
        int written;
        WriteFile(f, (str)ar.data, ar.len, @written, null);
        CloseHandle(f);
    }
}

!!! --emit=elf and --multiboot2: an ELF64 image with program headers instead of a PE
!!! image - what a multiboot2 bootloader (GRUB) loads - and the header it scans for.
int pw_emit_elf;
int pw_multiboot2;
!!! The v1 header: QEMU's own `-kernel` loader reads Multiboot 1, GRUB reads both.
int pw_multiboot;
int pw_elf_base;
!!! --freestanding: the image has to be self-contained, and the writer refuses to
!!! produce one that still carries an import table.
int pw_freestanding;

!!! Write the ELF64 image of --emit=elf. The code is the `.text` the generator built,
!!! placed at `pw_elf_base` with one PT_LOAD of its own; the multiboot2 header (when it
!!! is asked for) goes in a segment just below it, at the start of the file, so a
!!! bootloader finds it inside the first 32768 bytes and nothing moves the code.
!!! The Multiboot 1 image: the same code in an ELF32 container with EM_386. The loader
!!! checks the machine before it does anything else, and QEMU's own -kernel loader refuses
!!! an x86-64 file outright: what a multiboot kernel is handed over in is 32-bit protected
!!! mode, so the container says i386 and the entry stub turns long mode on.
int pw_write_elf32 -> str path {
    int base = pw_elf_base;
    if base == 0 {
        base = 0x100000;
    }
    int mb_off = 0x100;
    int phoff = 0x40;
    int text_off = 0x1000;
    int text_sz = pw_text.len;
    if text_sz == 0 {
        system.err("cmp.exe: error: --emit=elf: there is no code to write\n");
        return 1;
    }
    if base < 0x2000 {
        system.err("cmp.exe: error: --multiboot needs --elf-base of at least 0x2000, ",
                   "so its header can stand below the code\n");
        return 1;
    }
    int mb_va = base - 0x1000;
    int rd_sz = pw_rdata.len;
    int rd_rva = pw_rdata_rva;
    if rd_rva == 0 {
        rd_rva = PEW_TEXT_RVA + pw_text_vsize;
    }
    int rd_in_seg = rd_rva - PEW_TEXT_RVA;
    int seg_sz = text_sz;
    if rd_sz != 0 {
        seg_sz = rd_in_seg + rd_sz;
    }
    int total = text_off + seg_sz;
    @PEBuf f = pw_new_buf();
    int i = 0;
    while i < total {
        pb_pushc(f, (char)0);
        i = i + 1;
    }
    @char fd = f.data;
    fd[0] = (char)0x7F;
    fd[1] = (char)0x45;
    fd[2] = (char)0x4C;
    fd[3] = (char)0x46;
    fd[4] = (char)1;
    fd[5] = (char)1;
    fd[6] = (char)1;
    pb_put16(f, 16, 2);
    pb_put16(f, 18, 3);
    pb_put32(f, 20, 1);
    int entry = PEW_TEXT_RVA;
    if pw_entry_rva != 0 {
        entry = pw_entry_rva;
    }
    pb_put32(f, 24, base + (entry - PEW_TEXT_RVA));
    pb_put32(f, 28, phoff);
    pb_put32(f, 32, 0);
    pb_put32(f, 36, 0);
    pb_put16(f, 40, 52);
    pb_put16(f, 42, 32);
    pb_put16(f, 44, 2);
    pb_put16(f, 46, 0);
    pb_put16(f, 48, 0);
    pb_put16(f, 50, 0);
    !!! The header both GRUB and QEMU scan for: magic, no flags, and the checksum that
    !!! makes the three dwords sum to zero.
    pb_put32(f, mb_off + 0, 0x1BADB002);
    pb_put32(f, mb_off + 4, 0);
    pb_put32(f, mb_off + 8, 0 - 0x1BADB002);
    int ph = phoff;
    pb_put32(f, ph + 0, 1);
    pb_put32(f, ph + 4, mb_off);
    pb_put32(f, ph + 8, mb_va);
    pb_put32(f, ph + 12, mb_va);
    pb_put32(f, ph + 16, 12);
    pb_put32(f, ph + 20, 12);
    pb_put32(f, ph + 24, 4);
    pb_put32(f, ph + 28, 8);
    ph = ph + 32;
    pb_put32(f, ph + 0, 1);
    pb_put32(f, ph + 4, text_off);
    pb_put32(f, ph + 8, base);
    pb_put32(f, ph + 12, base);
    pb_put32(f, ph + 16, seg_sz);
    pb_put32(f, ph + 20, seg_sz);
    pb_put32(f, ph + 24, 5);
    pb_put32(f, ph + 28, 0x1000);
    @char td = pw_text.data;
    i = 0;
    while i < text_sz {
        fd[text_off + i] = td[i];
        i = i + 1;
    }
    if rd_sz != 0 {
        @char rd = pw_rdata.data;
        i = 0;
        while i < rd_sz {
            fd[text_off + rd_in_seg + i] = rd[i];
            i = i + 1;
        }
    }
    @void fe = getFile(path, "w");
    if fe == null {
        return 1;
    }
    int w2;
    WriteFile(fe, (str)f.data, f.len, @w2, null);
    CloseHandle(fe);
    return 0;
}

int pw_write_elf -> str path {
    int base = pw_elf_base;
    if base == 0 {
        base = 0x100000;
    }
    bool mb = false;
    if pw_multiboot2 != 0 {
        mb = true;
    }
    int mb_off = 0x100;
    int text_off = 0x1000;
    int text_sz = pw_text.len;
    if text_sz == 0 {
        system.err("cmp.exe: error: --emit=elf: there is no code to write\n");
        return 1;
    }
    if mb && base < 0x2000 {
        system.err("cmp.exe: error: --multiboot2 needs --elf-base of at least 0x2000, ",
                   "so its header can stand below the code\n");
        return 1;
    }
    int mb_va = base - 0x1000;
    !!! The literals of the program live in `.rdata`, which the layout puts just past the
    !!! code's page-aligned region: one PT_LOAD covers both, so a kernel that prints a
    !!! text has the bytes it points at.
    int rd_sz = pw_rdata.len;
    int rd_rva = pw_rdata_rva;
    if rd_rva == 0 {
        rd_rva = PEW_TEXT_RVA + pw_text_vsize;
    }
    int rd_in_seg = rd_rva - PEW_TEXT_RVA;
    int seg_sz = text_sz;
    if rd_sz != 0 {
        seg_sz = rd_in_seg + rd_sz;
    }
    int nph = 1;
    if mb {
        nph = 2;
    }
    int phoff = 64;
    int total = text_off + seg_sz;
    if mb_off + 24 > total {
        total = mb_off + 24;
    }
    @PEBuf f = pw_new_buf();
    int i = 0;
    while i < total {
        pb_pushc(f, (char)0);
        i = i + 1;
    }
    !!! The ELF header: 64-bit, little endian, an executable of EM_X86_64.
    @char fd = f.data;
    fd[0] = (char)0x7F;
    fd[1] = (char)0x45;
    fd[2] = (char)0x4C;
    fd[3] = (char)0x46;
    fd[4] = (char)2;              !!! ELFCLASS64
    fd[5] = (char)1;              !!! ELFDATA2LSB
    fd[6] = (char)1;              !!! EV_CURRENT
    pb_put16(f, 16, 2);           !!! e_type: ET_EXEC
    pb_put16(f, 18, 62);          !!! e_machine: EM_X86_64
    pb_put32(f, 20, 1);           !!! e_version
    int entry = PEW_TEXT_RVA;
    if pw_entry_rva != 0 {
        entry = pw_entry_rva;
    }
    pb_put64(f, 24, base + (entry - PEW_TEXT_RVA));
    pb_put64(f, 32, phoff);
    pb_put64(f, 40, 0);           !!! e_shoff: none; a bootloader reads the phdrs
    pb_put32(f, 48, 0);           !!! e_flags
    pb_put16(f, 52, 64);          !!! e_ehsize
    pb_put16(f, 54, 56);          !!! e_phentsize
    pb_put16(f, 56, nph);         !!! e_phnum
    pb_put16(f, 58, 0);           !!! e_shentsize
    pb_put16(f, 60, 0);           !!! e_shnum
    pb_put16(f, 62, 0);           !!! e_shstrndx
    int ph = phoff;
    if mb {
        !!! The multiboot2 header: magic, architecture (i386 protected mode), the length
        !!! of the whole header and the checksum that makes the four dwords sum to zero.
        !!! The end tag closes it.
        int len = 24;
        int chk = 0 - (0xE85250D6 + 0 + len);
        pb_put32(f, mb_off + 0, 0xE85250D6);
        pb_put32(f, mb_off + 4, 0);
        pb_put32(f, mb_off + 8, len);
        pb_put32(f, mb_off + 12, chk);
        pb_put16(f, mb_off + 16, 0);
        pb_put16(f, mb_off + 18, 0);
        pb_put32(f, mb_off + 20, 8);
        pb_put32(f, ph + 0, 1);                  !!! PT_LOAD
        pb_put32(f, ph + 4, 4);                  !!! PF_R
        pb_put64(f, ph + 8, mb_off);
        pb_put64(f, ph + 16, mb_va);
        pb_put64(f, ph + 24, mb_va);
        pb_put64(f, ph + 32, 24);
        pb_put64(f, ph + 40, 24);
        pb_put64(f, ph + 48, 8);
        ph = ph + 56;
    }
    !!! The code: read and execute, at `base`, at an offset congruent to its address
    !!! modulo the page size.
    pb_put32(f, ph + 0, 1);
    pb_put32(f, ph + 4, 5);
    pb_put64(f, ph + 8, text_off);
    pb_put64(f, ph + 16, base);
    pb_put64(f, ph + 24, base);
    pb_put64(f, ph + 32, seg_sz);
    pb_put64(f, ph + 40, seg_sz);
    pb_put64(f, ph + 48, 0x1000);
    i = 0;
    @char td = pw_text.data;
    while i < text_sz {
        fd[text_off + i] = td[i];
        i = i + 1;
    }
    if rd_sz != 0 {
        @char rd = pw_rdata.data;
        i = 0;
        while i < rd_sz {
            fd[text_off + rd_in_seg + i] = rd[i];
            i = i + 1;
        }
    }
    @void fe = getFile(path, "w");
    if fe == null {
        return 1;
    }
    int w2;
    WriteFile(fe, (str)f.data, f.len, @w2, null);
    CloseHandle(fe);
    return 0;
}

int pw_write -> str path {
    !!! --emit=elf: an ELF64 image with program headers, which is what a multiboot2
    !!! bootloader loads. Nothing of the PE layout is used, so it is written first.
    if pw_emit_elf != 0 {
        if pw_multiboot != 0 {
            return pw_write_elf32(path);
        }
        return pw_write_elf(path);
    }
    !!! --freestanding: the image has to be self-contained. The flags the option sets see
    !!! to most of it, but a DLL linked on the command line still registers imports, and an
    !!! image that calls through one of those is not freestanding whatever the flags said.
    if pw_freestanding != 0 {
        int used = 0;
        @PEImport fe2 = pw_imports;
        while fe2 != null {
            if fe2.used {
                used = used + 1;
            }
            fe2 = fe2.next;
        }
        if used != 0 {
            system.err("cmp.exe: error: --freestanding: the image still imports ",
                       (str)used, " function(s), so something in it reaches outside\n");
            return 1;
        }
    }
    !!! --emit=bin: the bytes of the code and nothing else. A boot sector or a flat
    !!! image has no headers, no directory and no loader: it is placed where the
    !!! hardware or a bootloader puts it, and the code reaches everything relative to
    !!! the instruction, so nothing here needs a relocation.
    if pw_emit_bin != 0 {
        int base = pw_bin_base;
        if base == 0 {
            base = PEW_TEXT_RVA;
            if pw_entry_rva != 0 {
                base = pw_entry_rva;
            }
        }
        int code_end = PEW_TEXT_RVA + pw_text.len;
        if code_end <= base {
            system.err("cmp.exe: error: --emit=bin: the entry does not reach 0x",
                       pw_hex8(base), "\n");
            return 1;
        }
        @PEBuf out = pw_new_buf();
        int rva = base;
        while rva < code_end {
            pb_pushc(out, pw_text.data[rva - PEW_TEXT_RVA]);
            rva = rva + 1;
        }
        @void f2 = getFile(path, "w");
        if f2 == null {
            return 1;
        }
        int written2;
        WriteFile(f2, (str)out.data, out.len, @written2, null);
        CloseHandle(f2);
        return 0;
    }

    !!! The name of the image, before the export table is built for the last time:
    !!! the section layout is planned again below, so the longer .edata this makes
    !!! is the one the headers are written with.
    pw_export_name = pw_file_name(path);
    if pw_idata.len == 0 {
        pw_finalize_imports();
    }
    if pw_type == 1 {
        pw_finalize_exports();
    }
    !!! The layout the code was patched against: recomputed here so a writer called
    !!! on its own still lays the sections out the same way.
    pw_plan_layout(0);
    !!! A resource file that could not be read fails the write: an image that quietly
    !!! came out without the icon it was asked for is worse than one that was not
    !!! written at all.
    if !pe_eq(pw_rsrc_error, "") {
        system.err("cmp.exe: error: ", pw_rsrc_error, "\n");
        return 1;
    }
    !!! A C import library says what a C program may call, so it only means
    !!! something for a DLL that exports something.
    if !pe_eq(pw_c_dll_import, "") {
        if pw_type != 1 {
            system.err("cmp.exe: error: --c-dll-import needs a DLL ",
                       "(build it with --type=dll)\n");
            return 1;
        }
        if pw_exports == null {
            system.err("cmp.exe: error: --c-dll-import: the DLL exports nothing, ",
                       "so there is no symbol to import\n");
            return 1;
        }
    }

    bool has_edata = pw_edata.len != 0;
    bool has_ddata = pw_ddata.len != 0;
    bool has_rsrc = pw_rsrc.len != 0;
    bool has_reloc = pw_reloc.len != 0;
    !!! -unwind: the table the code generator filled in as it went. Built here so the
    !!! two sections have their bytes before the file is sized.
    pw_build_unwind();
    bool has_unwind = pw_pdata.len != 0;
    bool has_xdata = pw_xdata.len != 0;
    int nsec = 3;
    if has_edata {
        nsec = nsec + 1;
    }
    if has_ddata {
        nsec = nsec + 1;
    }
    if has_unwind {
        nsec = nsec + 1;
    }
    if has_xdata {
        nsec = nsec + 1;
    }
    if has_reloc {
        nsec = nsec + 1;
    }
    if has_rsrc {
        nsec = nsec + 1;
    }
    !!! The sections the driver reserved with --section are sections of the image too,
    !!! so the count the layout dump and --map print is the one the section table
    !!! carries, and the header block has to have room for them all.
    @PwSec nsc = pw_secs;
    while nsc != null {
        nsec = nsec + 1;
        nsc = nsc.next;
    }
    int hdr_sz = pw_align_200(0x200 + nsec * 40);
    int t_raw = pw_align_200(pw_text.len);
    int r_raw = pw_align_200(pw_rdata.len);
    int i_raw = pw_align_200(pw_idata.len);
    int e_raw = 0;
    if has_edata {
        e_raw = pw_align_200(pw_edata.len);
    }
    int d_raw = 0;
    if has_ddata {
        d_raw = pw_align_200(pw_ddata.len);
    }
    int t_ofs = hdr_sz;
    int r_ofs = t_ofs + t_raw;
    int i_ofs = r_ofs + r_raw;
    int e_ofs = i_ofs + i_raw;
    int d_ofs = e_ofs + e_raw;
    int p_raw = 0;
    if has_unwind {
        p_raw = pw_align_200(pw_pdata.len);
    }
    int x_raw = 0;
    if has_xdata {
        x_raw = pw_align_200(pw_xdata.len);
    }
    int p_ofs = d_ofs + d_raw;
    int x_ofs = p_ofs + p_raw;
    int c_start = x_ofs + x_raw;

    !!! The sections the driver reserved with --section are part of the file too:
    !!! each one is written as a raw block of its (aligned) size, all zeros.
    int c_total = 0;
    @PwSec sc = pw_secs;
    while sc != null {
        int c_raw = pw_align_200(sc.bytes);
        if c_raw == 0 {
            c_raw = pw_align_200(1);
        }
        c_total = c_total + c_raw;
        sc = sc.next;
    }

    @PEBuf buf = pw_new_buf();
    !!! The `.rsrc` the resources built follows the sections --section reserved, and
    !!! the relocation directory of an EFI image stands between the two.
    int l_raw = 0;
    if has_reloc {
        l_raw = pw_align_200(pw_reloc.len);
    }
    int s_raw = 0;
    if has_rsrc {
        s_raw = pw_align_200(pw_rsrc.len);
    }
    int l_ofs = c_start + c_total;
    int s_ofs = l_ofs + l_raw;
    int total = hdr_sz + t_raw + r_raw + i_raw + e_raw + d_raw
                + p_raw + x_raw + c_total + l_raw + s_raw;
    pb_reserve(buf, total);
    @char bd = buf.data;
    int i = 0;
    while i < total {
        bd[i] = (char)0;
        i = i + 1;
    }
    buf.len = total;
    pw_build_headers(buf, hdr_sz, t_raw, r_raw, i_raw, e_raw, d_raw, t_ofs, r_ofs,
                     i_ofs, e_ofs, d_ofs, has_edata, has_ddata, s_raw, s_ofs, has_rsrc);
    pw_copy_into(buf, t_ofs, pw_text.data, pw_text.len);
    pw_copy_into(buf, r_ofs, pw_rdata.data, pw_rdata.len);
    pw_copy_into(buf, i_ofs, pw_idata.data, pw_idata.len);
    if has_edata {
        pw_copy_into(buf, e_ofs, pw_edata.data, pw_edata.len);
    }
    if has_ddata {
        pw_copy_into(buf, d_ofs, pw_ddata.data, pw_ddata.len);
    }
    if has_unwind {
        pw_copy_into(buf, p_ofs, pw_pdata.data, pw_pdata.len);
    }
    if has_xdata {
        pw_copy_into(buf, x_ofs, pw_xdata.data, pw_xdata.len);
    }
    if has_reloc {
        pw_copy_into(buf, l_ofs, pw_reloc.data, pw_reloc.len);
    }
    if has_rsrc {
        pw_copy_into(buf, s_ofs, pw_rsrc.data, pw_rsrc.len);
    }

    @void f = getFile(path, "w");
    if f == null {
        return 1;
    }
    int written;
    WriteFile(f, (str)buf.data, buf.len, @written, null);
    CloseHandle(f);

    !!! --dump-layout: the sections the image was written with, one line each, the
    !!! same text write64.cpp prints.
    int ent = PEW_TEXT_RVA;
    if pw_entry_rva != 0 {
        ent = pw_entry_rva;
    }
    if pw_dump_layout {
        system.out("image  base=0x", pw_hex64(pw_image_base), "  entry=", pw_hex8(ent),
                   "  align=0x", pw_hex_short(pw_sect_align), "/0x",
                   pw_hex_short(pw_file_align), "\n");
        int li = 0;
        int ls = 0x188;
        while li < nsec {
            system.out("  ", pw_pad8(pw_sec_name(buf, ls)),
                       " rva=", pw_hex8((int)pw_u32(buf, ls + 12)),
                       " vsize=", pw_hex8((int)pw_u32(buf, ls + 8)),
                       " raw=", pw_hex8((int)pw_u32(buf, ls + 16)),
                       " ofs=", pw_hex8((int)pw_u32(buf, ls + 20)),
                       " chars=", pw_hex8((int)pw_u32(buf, ls + 36)), "\n");
            ls = ls + 40;
            li = li + 1;
        }
        system.out("sections ", (str)nsec, "  file ", (str)buf.len, " bytes\n");
    }
    if pw_map_file != "" {
        pw_write_map(buf, nsec);
    }
    !!! The three reports the code generator built (see pw_add_report): each one goes
    !!! into its own file, and --map carries all three as sections.
    if pw_frame_report != "" {
        pw_write_text(pw_frame_report, pw_rep_frames);
    }
    if pw_calls_report != "" {
        pw_write_text(pw_calls_report, pw_rep_calls);
    }
    if pw_coverage != "" {
        pw_write_text(pw_coverage, pw_rep_coverage);
    }
    if pw_imports_report != "" {
        pw_write_imports_report();
    }
    if pw_implib != "" {
        pw_write_implib();
    }
    if pw_c_dll_import != "" {
        pw_write_c_dll_import();
    }
    !!! --verify: read the bytes back and say whether they hold together. A check that
    !!! fails makes the write fail too, so a build that asked for it cannot pass by
    !!! having written the file anyway.
    if pw_verify {
        str why = pw_verify_image(buf);
        if why == "" {
            system.out("verify: ok (", (str)nsec, " sections, ", (str)buf.len, " bytes, entry ",
                       pw_hex8(ent), ")\n");
        } else {
            system.err("cmp.exe: verify: ", why, "\n");
            return 1;
        }
    }
    return 0;
}
