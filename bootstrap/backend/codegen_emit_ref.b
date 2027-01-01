#once
!~
 ~  bootstrap/backend/codegen_emit_ref.b: the call and .rdata reference emitters.
 ~
 ~  The port of backend/codegen_emit_ref.cpp: a direct call into .text (library
 ~  code), a call through an import slot (its displacement is patched once the
 ~  import table has its RVAs), and the two instructions that name an address in
 ~  .rdata.
 ~!

#head "cg_heads"

!!! A `call rel32` into .text, with the symbol it is for where the emitter knows it
!!! (a library or a DLL one). A call the emitter only knows the target of passes an
!!! empty name and --calls-report reads it back out of the function table.
void cg_call_text_emit -> int text_off, str name {
    int pos = em_tell();
    em_db(0xE8);
    em_dd(0);
    int next_rva = PEW_TEXT_RVA + em_tell();
    int tgt_rva = PEW_TEXT_RVA + text_off;
    em_put32(pos + 1, tgt_rva - next_rva);
    cg_note_call_site(pos, text_off, name);
}

void cg_emit_call_text -> int text_off {
    cg_call_text_emit(text_off, "");
}

void cg_emit_call_text_named -> int text_off, str name {
    cg_call_text_emit(text_off, name);
}

!!! Whether --trap named one of the places an `int3` can be inserted at (`entry`,
!!! `return`). The list lives with the writer's options, which is the one table both
!!! the code generator and the writer read, so the two chains insert the same bytes.
bool cg_trap_on -> str what {
    str list = pw_trap;
    int n = pe_len(what);
    int i = 0;
    bool done = false;
    while list[i] != (char)0 && !done {
        while list[i] == ' ' || list[i] == ',' {
            i = i + 1;
        }
        if list[i] == (char)0 {
            done = true;
        } else {
            int st = i;
            while list[i] != (char)0 && list[i] != ',' && list[i] != ' ' {
                i = i + 1;
            }
            if i - st == n {
                if pw_name_eq(list, st, i, what) {
                    return true;
                }
            }
        }
    }
    return false;
}

void cg_emit_call_import -> int import_idx {
    !!! The record of a call site, kept at function scope: a struct local inside a block
    !!! is a construct the port's own generator does not lay out the way the C++ one does.
    CgCallPatch proto;
    !!! An index of 0 means nothing registered that entry: `--no-imports` writes no
    !!! import table at all, so a feature that needs one has nowhere to jump. A call
    !!! through slot zero would link and fault on its first instruction, so the site is
    !!! reported and a trap written in its place.
    if import_idx == 0 {
        !!! Only a freestanding image is refused: --freestanding and --type=native/efi promise
        !!! that nothing in the image reaches outside it. A plain --no-imports build keeps
        !!! the older behaviour, which is what the front end itself is built with.
        if cg_freestanding {
            if !cg_noimport_reported {
                cg_noimport_reported = true;
                cg_link_errors = cn_str(cg_link_errors,
                                        "cmp.exe: (.text+" + cg_hex_upper(em_tell()) +
                                        "): a kernel32 import is called here, and this "
                                        + "image is built with --no-imports");
            }
            em_db(0x0F);
            em_db(0x0B);
            end;
        }
    }
    int pos = em_tell();    em_db(0xFF);
    em_db(0x15);
    em_dd(0);
    @CgCallPatch cp;
    cg_balloc(@cp, size proto);
    cp.pos = pos + 2;
    cp.import_idx = import_idx;
    cp.next = cg_call_patches;
    cg_call_patches = cp;
    !!! The entry is called through, which is what --no-unused-imports keeps: an import
    !!! nothing emits a call to is one the image does not need. A site with no entry
    !!! behind it (index 0, an image with no import table) has nothing to mark.
    if import_idx != 0 {
        pw_mark_import_used(import_idx);
    }
    !!! --calls-report: a call through an IAT slot. The emitter was handed the index, so
    !!! the name it reaches is read back out of the import table.
    if !pe_eq(pw_calls_report, "") {
        str nm = cg_dll_name_of_index(import_idx);
        if !pe_eq(nm, "") {
            cg_note_call_site(pos, 0, nm);
        }
    }
}

!!! The name an IAT slot belongs to, or an empty text when no registered import
!!! holds it. Unlike cg_import_index this registers nothing: a report must not
!!! change the import table it is describing.
str cg_dll_name_of_index -> int idx {
    int id = cg_dll_first();
    while id != 0 {
        str nm = cg_dll_name(id);
        @CgStrDllImport it = cg_strdll_find(cg_dll_imports, nm);
        if it != null {
            @CgDllImport imp = it.v;
            if imp.registered && imp.idx == idx {
                return nm;
            }
        }
        id = cg_dll_next(id);
    }
    return "";
}

!!! --coverage: the counters of the `.data` section the driver added have an RVA
!!! once the layout is planned, and that is what the displacement of the `inc qword
!!! [rip+d]` at a function entry needs. Counter `i` counts `cg_cov_sites[i]`, which
!!! is the order the report prints them in.
void cg_patch_coverage -> int counter_base {
    int i = 0;
    while i < cg_cov_sites.len {
        CgCovSite s = cg_cov_sites.get(i);
        int instr_end = PEW_TEXT_RVA + s.disp_pos + 4;
        int counter = counter_base + i * 8;
        em_put32(s.disp_pos, counter - instr_end);
        i = i + 1;
    }
}

void cg_emit_lea_rax_rdata -> int rdata_rva {
    int pos = em_tell();
    em_db(0x48);
    em_db(0x8D);
    em_db(0x05);
    em_dd(0);
    int instr_end_rva = PEW_TEXT_RVA + em_tell();
    em_put32(pos + 3, rdata_rva - instr_end_rva);
    cg_note_rdata_ref(pos + 3, rdata_rva);
}

void cg_emit_movsd_xmm0_rdata -> int rdata_rva {
    int pos = em_tell();
    em_db(0xF2);
    em_db(0x0F);
    em_db(0x10);
    em_db(0x05);
    em_dd(0);
    int instr_end_rva = PEW_TEXT_RVA + em_tell();
    em_put32(pos + 4, rdata_rva - instr_end_rva);
    cg_note_rdata_ref(pos + 4, rdata_rva);
}
