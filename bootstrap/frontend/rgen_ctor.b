#once
!~
 ~  bootstrap/frontend/rgen_ctor.b: the port of frontend/rgen_ctor.cpp.
 ~
 ~  The constructor of the generator, the one place an error of the generator is
 ~  laid out (fmt_err) and the reader that turns the spelling of a type in a `-link`
 ~  flag back into the type itself.
 ~
 ~  The C++ constructor binds the parser, the tokenizer and the driver's two buffers
 ~  by reference. There is no object to bind here - the parser and the tokenizer are
 ~  modules whose own globals are the state the generator reads (rgen.b) - so what is
 ~  left of the constructor is the -Cimp flag list it parses.
 ~
 ~  fmt_err keeps the shape of the C++ one: `lex_show_pos` translates the position
 ~  the way every other diagnostic of the front end translates it, the "In function"
 ~  header is written once for the function the error is in, and the message itself
 ~  is laid out by libstr through ux_error_buf. Three calls of the C++ are not in the
 ~  language and what stands in their place is said where they stood: `head_file_banner`
 ~  (libstr does not export it to blang, the same call rgen_diag.b leaves out).
 ~  The message and the two header formats go through zh_msg and zh_pick where the
 ~  C++ calls them, so `-Chinese` prints the same text here as it does there.
 ~!

#head "rgen"
#head "rgen_heads"
#head "attributes"
#head "Chinese/chinese_heads"

!!! ---- the -link type spelling ----

!!! The two answers of extern_type_from_name. The C++ writes them through
!!! `VarType& out` and `bool* is_unsigned`; a non-const reference is not a
!!! parameter of a function here, so they are module globals (PORTING.md section
!!! 3), and the flag is read only when the type resolved.
VarType rg_extern_type_from_name_out;
bool rg_extern_type_from_name_out_unsigned = false;

!!! The blang spelling of a type, the way the -link flags carry it, back to the
!!! type itself. Covers what a .bmeta can express; a name that is not one of these
!!! leaves the type alone, so an unreadable entry stays int rather than becoming
!!! something arbitrary.
bool rg_extern_type_from_name -> str s {
    !!! The C++ clears `*is_unsigned` before anything else, so a name that does not
    !!! resolve never leaves a stale flag behind.
    rg_extern_type_from_name_out_unsigned = false;
    !!! The unsigned readings a .bmeta keeps for the Windows APIs that hand back a
    !!! value meant without a sign (DWORD, SIZE_T, BYTE). The type is the same
    !!! width as its signed spelling, so the argument bytes do not change; the flag
    !!! is what makes the call site print, divide and compare the value the
    !!! unsigned way.
    if p_text_eq(s, "utype int") {
        rg_extern_type_from_name_out = INT;
        rg_extern_type_from_name_out_unsigned = true;
        return true;
    }
    if p_text_eq(s, "utype longlong") {
        rg_extern_type_from_name_out = LONG;
        rg_extern_type_from_name_out_unsigned = true;
        return true;
    }
    if p_text_eq(s, "utype char") {
        rg_extern_type_from_name_out = CHAR;
        rg_extern_type_from_name_out_unsigned = true;
        return true;
    }
    if p_text_eq(s, "void") {
        rg_extern_type_from_name_out = VOID;
        return true;
    }
    if p_text_eq(s, "bool") {
        rg_extern_type_from_name_out = BOOL;
        return true;
    }
    if p_text_eq(s, "int") {
        rg_extern_type_from_name_out = INT;
        return true;
    }
    if p_text_eq(s, "longlong") {
        rg_extern_type_from_name_out = LONG;
        return true;
    }
    if p_text_eq(s, "str") {
        rg_extern_type_from_name_out = STR;
        return true;
    }
    if p_text_eq(s, "any") {
        rg_extern_type_from_name_out = ANY;
        return true;
    }
    if p_text_eq(s, "char") {
        rg_extern_type_from_name_out = CHAR;
        return true;
    }
    if p_text_eq(s, "float") {
        rg_extern_type_from_name_out = FLOAT;
        return true;
    }
    if p_text_eq(s, "func") {
        rg_extern_type_from_name_out = FUNC;
        return true;
    }
    if p_text_eq(s, "@int") {
        rg_extern_type_from_name_out = AT_INT;
        return true;
    }
    if p_text_eq(s, "@longlong") {
        rg_extern_type_from_name_out = AT_LONG;
        return true;
    }
    if p_text_eq(s, "@float") {
        rg_extern_type_from_name_out = AT_FLOAT;
        return true;
    }
    if p_text_eq(s, "@char") {
        rg_extern_type_from_name_out = AT_CHAR;
        return true;
    }
    if p_text_eq(s, "@str") {
        rg_extern_type_from_name_out = AT_STR;
        return true;
    }
    if p_text_eq(s, "@void") {
        rg_extern_type_from_name_out = AT_VOID;
        return true;
    }
    if p_text_eq(s, "@bool") {
        rg_extern_type_from_name_out = AT_BOOL;
        return true;
    }
    if p_text_eq(s, "@func") {
        rg_extern_type_from_name_out = AT_FUNC;
        return true;
    }
    return false;
}

!!! ---- the constructor ----

!!! The C++ constructor binds the parser, the tokenizer, the error buffer and the
!!! note buffer; the buffers are rg_err/rg_notes, the parser and the tokenizer are
!!! modules, so the body left here is the -Cimp list: space separated pairs like
!!! "str-int str-float", the two switches the code generator reads, and
!!! "extern=func:type" entries the driver added for a linked DLL.
!!! A decimal number written in text, the way the C++ `atoi` reads one: the digits
!!! up to the first character that is not one, which is what the driver has already
!!! checked for --max-errors=.
int rg_atoi -> str s {
    int v = 0;
    int i = 0;
    while s[i] >= '0' && s[i] <= '9' {
        v = v * 10 + ((int)s[i] - 48);
        i = i + 1;
    }
    return v;
}

!!! One warning class, by the name its switch is spelled with: `-W-nused` and the
!!! rest. `-Wno-<name>` turns one off, so the same table answers both.
void rg_set_warn -> str name, bool on {
    if p_text_eq(name, "-W-nused") {
        rg_warn_unused = on;
        end;
    }
    if p_text_eq(name, "-W-read-nused") {
        rg_warn_read_unused = on;
        end;
    }
    if p_text_eq(name, "-W-nused-struct") {
        rg_warn_unused_struct = on;
        end;
    }
    if p_text_eq(name, "-W-read-nused-struct") {
        rg_warn_read_unused_struct = on;
        end;
    }
    if p_text_eq(name, "-W-nbody-func") {
        rg_warn_nbody_func = on;
        end;
    }
    if p_text_eq(name, "-W-ntype-cmp") {
        rg_warn_ntype_cmp = on;
        end;
    }
    if p_text_eq(name, "-W-ntype-op") {
        rg_warn_ntype_op = on;
        end;
    }
    if p_text_eq(name, "-W-userdef") {
        rg_warn_userdef = on;
        end;
    }
    if p_text_eq(name, "-W-gna-value") {
        rg_warn_gna_value = on;
        end;
    }
    if p_text_eq(name, "-W-ntfunc-im") {
        rg_warn_ntfunc_im = on;
    }
}

void rg_rgenerator -> str cimp_flags {
    if cimp_flags == null || cimp_flags[0] == (char)0 {
    end;
    }
    int n = pe_len(cimp_flags);
    int pos = 0;
    while pos < n {
        while pos < n && cimp_flags[pos] == ' ' {
            pos = pos + 1;
        }
        !!! `size_t stop = flags.find(' ', pos); if (stop == npos) stop = flags.size();`
        int stop = pos;
        while stop < n && cimp_flags[stop] != ' ' {
            stop = stop + 1;
        }
        if stop > pos {
            str p = pe_sub(cimp_flags, pos, stop - pos);
            if pe_matches(p, 0, "extern=") {
                !!! "name:type"; the type is absent when the .bmeta did not say
                !!! one, and int is what an extern is then.
                str ent = pe_sub_to_end(p, 7);
                int colon = pe_find(ent, ':');
                str fname = ent;
                if colon >= 0 {
                    fname = pe_sub(ent, 0, colon);
                }
                rg_extern_funcs = rg_set_add(rg_extern_funcs, fname);
                if colon >= 0 {
                    !!! The entry is recorded only when the reader knows the
                    !!! spelling, so an unreadable type leaves the function int.
                    if rg_extern_type_from_name(pe_sub_to_end(ent, colon + 1)) {
                        rg_extern_ret_types = rg_vartypemap_set(rg_extern_ret_types, fname,
                                                                rg_extern_type_from_name_out);
                        if rg_extern_type_from_name_out_unsigned {
                            rg_extern_ret_unsigned = rg_set_add(rg_extern_ret_unsigned, fname);
                        }
                    }
                }
            } else if p_text_eq(p, "-Econversion") {
                rg_wconversion = true;
            } else if p_text_eq(p, "-Ewarn") {
                !!! A warning fails the build (see rg_fmt_warn).
                rg_warn_as_error = true;
            } else if pe_matches(p, 0, "-Emax-errors=") {
                !!! How many errors are worth printing before the rest are left out;
                !!! the driver has already checked that it is a number.
                rg_max_errors = rg_atoi(pe_sub_to_end(p, 13));
            } else if pe_matches(p, 0, "-Wno-") {
                !!! `-Wno-nused` is `-W-nused` turned off: the name after `-Wno-` is
                !!! the one the switch is spelled with behind `-W-`.
                rg_set_warn("-W-" + pe_sub_to_end(p, 5), false);
            } else if p_text_eq(p, "-W-nused") || p_text_eq(p, "-W-read-nused") ||
                      p_text_eq(p, "-W-nused-struct") || p_text_eq(p, "-W-read-nused-struct") ||
                      p_text_eq(p, "-W-nbody-func") || p_text_eq(p, "-W-ntype-cmp") ||
                      p_text_eq(p, "-W-ntype-op") || p_text_eq(p, "-W-userdef") ||
                      p_text_eq(p, "-W-gna-value") || p_text_eq(p, "-W-ntfunc-im") {
                rg_set_warn(p, true);
            } else if p_text_eq(p, "-dbg") {
                rg_dbg_lines = true;
            } else {
                !!! Also accept the reversed order: the pair is recorded both ways
                !!! round, so a conversion allowed one way is allowed the other.
                int dash = pe_find(p, '-');
                if dash >= 0 {
                    str rev = pe_sub_to_end(p, dash + 1) + "-" + pe_sub(p, 0, dash);
                    rg_cimp_allowed = rg_set_add(rg_cimp_allowed, p);
                    rg_cimp_allowed = rg_set_add(rg_cimp_allowed, rev);
                }
            }
        }
        pos = stop + 1;
    }
    !!! `attribute f: INT` (and the other type names) on an external function: the
    !!! type the .bmeta did not say, or the one it got wrong. A declaration that
    !!! already has a different type is a conflict and is reported, the way the C++
    !!! `RGenerator::apply_attributes` reports it. That pass also answers the
    !!! declarations of this file, which it walks (see `rg_apply_attr_decl`).
    @AttrUse tu = attr_uses;
    while tu != null {
        if rg_set_has(rg_extern_funcs, tu.object) && attr_kind(tu.name) == ATTR_KIND_TYPE {
            VarType ety = attr_type_of(tu.name);
            @RgVarTypeMap have = rg_vartypemap_find(rg_extern_ret_types, tu.object);
            if have != null && have.ty != ety {
                rg_fmt_err(tu.line, tu.col, "type attribute '" + tu.name +
                           "' does not match the declared type of '" + tu.object + "'",
                           tu.len, (str)null, 0, true);
                rg_has_errors = true;
            } else {
                rg_extern_ret_types = rg_vartypemap_set(rg_extern_ret_types, tu.object, ety);
                if attr_is_unsigned(tu.name) {
                    rg_extern_ret_unsigned = rg_set_add(rg_extern_ret_unsigned, tu.object);
                }
            }
        }
        tu = tu.next;
    }
}

!!! ---- the error layout ----

!!! fmt_err: one error of the code generator. The position is translated by the
!!! tokenizer's source map and replacement positions (`lex_show_pos`), the header
!!! naming the function is written once, and libstr lays the message out.
int rg_diag_line_first_col = 1;
str rg_diag_tokens_line -> int dl, str fname {
    str out = "";
    int col = 1;
    rg_diag_line_first_col = 1;
    bool found = false;
    int ti = 0;
    while ti < g_tokens.len {
        Token t = g_tokens.get(ti);
        lex_get_source(t.line);
        if g_src_line == dl && pe_eq(g_src_file, fname) && t.tk != TK_EOF {
            while col < t.col {
                out = out + " ";
                col = col + 1;
            }
            if !found {
                rg_diag_line_first_col = t.col;
                found = true;
            }
            str tt = span_text(t.start, t.stop);
            out = out + tt;
            col = col + pe_len(tt);
        }
        ti = ti + 1;
    }
    return out;
}

int rg_diag_end_line = 0;
int rg_diag_end_col = 0;

void rg_diag_include_expr -> @ExprNode n {
    if n == null {
        end;
    }
    if n.line > rg_diag_end_line || (n.line == rg_diag_end_line && n.col + n.tok_len - 1 > rg_diag_end_col) {
        rg_diag_end_line = n.line;
        rg_diag_end_col = n.col + n.tok_len - 1;
    }
    rg_diag_include_expr(n.left);
    rg_diag_include_expr(n.right);
    @ExprNode a = n.args;
    while a != null {
        rg_diag_include_expr(a);
        a = a.next;
    }
    @ExprNode idx = n.indices;
    while idx != null {
        rg_diag_include_expr(idx);
        idx = idx.next;
    }
    @ExprNode ta = n.targ_exprs;
    while ta != null {
        rg_diag_include_expr(ta);
        ta = ta.next;
    }
}

void rg_fmt_err -> int line, int col, str msg, int highlight_len, str suggestion,
                   int sug_col, bool show_tilde {
    !!! --max-errors=<n>: report n errors and leave the rest out. The build fails
    !!! either way - what is bounded is how much a file full of errors prints. The
    !!! line saying so stands where the first dropped error would have been, so a
    !!! reader is not left counting.
    if rg_max_errors > 0 && rg_errors_seen >= rg_max_errors {
        if !rg_max_errors_reported {
            rg_max_errors_reported = true;
            rg_err = rg_err + zh_pick(char_text((char)27) + "[1mtoo many errors, the rest are not reported" + char_text((char)27) + "[0m\n",
                                      char_text((char)27) + "[1m错误过多，其余不再报告" + char_text((char)27) + "[0m\n");
        }
        end;
    }
    rg_errors_seen = rg_errors_seen + 1;
    !!! Tokenizer::ShowPos sp = tok.show_pos(line, col);
    int mapped_end_line = 0;
    int mapped_end_col = 0;
    if rg_diag_end_line > 0 {
        lex_show_pos(rg_diag_end_line, rg_diag_end_col);
        mapped_end_line = g_show_line;
        mapped_end_col = g_show_col;
    }
    lex_show_pos(line, col);
    int use_line = g_show_line;
    int use_col = g_show_col;
    str use_fname = g_show_file;
    !!! std::string sl = sp.src_line.empty() ? tok.get_line(line) : sp.src_line;
    str sl = g_show_src;
    if sl == "" {
        sl = line_text(line);
    }
    int use_hl = highlight_len;
    if g_show_hl > 0 {
        use_hl = g_show_hl;
    }
    !!! If inside a function, emit the "In function" header once. The C++ builds it
    !!! with zh_pick, so the Chinese text is what -Chinese asks for and the English
    !!! format is what it writes otherwise.
    if rg_cur_func_name != "" && rg_func_header == "" {
        !!! auto [hfname, hline] = tok.get_source(_func_line);
        lex_get_source(rg_func_line);
        str hfname = g_src_file;
        !!! A function returning a struct object is shown with that struct's name,
        !!! and the return type otherwise.
        str tn = rg_cur_func_ret_struct;
        if tn == "" {
            tn = type_name(rg_cur_func_ret);
        }
        if rg_cur_func_kind == 1 {
            rg_func_header = char_text((char)27) + "[1m" + hfname + char_text((char)27) +
                             "[0m" + zh_pick(": In constructor '", ": 在构造函数 '") +
                             char_text((char)27) + "[1;38;2;85;0;136m" + rg_cur_func_name +
                             char_text((char)27) + "[0m" + zh_pick("':\n", "' 中:\n");
        } elif rg_cur_func_kind == 2 {
            rg_func_header = char_text((char)27) + "[1m" + hfname + char_text((char)27) +
                             "[0m" + zh_pick(": In destructor '", ": 在析构函数 '") +
                             char_text((char)27) + "[1;38;2;102;205;170m" + rg_cur_func_name +
                             char_text((char)27) + "[0m" + zh_pick("':\n", "' 中:\n");
        } else {
            rg_func_header = char_text((char)27) + "[1m" + hfname + char_text((char)27) +
                             "[0m" + zh_pick(": In function '", ": 在函数 '") +
                             char_text((char)27) + "[1m" + tn +
                             char_text((char)27) + "[1m" + char_text((char)27) +
                             "[38;2;244;164;96m " + rg_cur_func_name + char_text((char)27) +
                             "[0m" + zh_pick("':\n", "' 中:\n");
        }
    }
    if rg_func_header != "" {
        rg_err = rg_err + rg_func_header;
    }
    str m = msg;
    if m == null {
        m = "";
    }
    @void cell;
    malloc(@cell, 4096);
    str buf = (str)cell;
    !!! The C++ writes `zh_msg(msg ? msg : "")`.
    ux_error_buf(buf, 4096, use_fname, use_line, use_col, zh_msg(m), sl, use_hl,
                 suggestion, sug_col, show_tilde);
    !!! The banner naming the `#head` file the text came from, in front of the error
    !!! (the C++ `if (tok.is_head_source(use_fname)) err += head_file_banner(...)`).
    if lex_is_head_source(use_fname) {
        rg_err = rg_err + lex_head_banner(use_fname);
    }
    rg_err = rg_err + buf;
    unlink(@cell);
    if mapped_end_line > use_line {
        @ReplaceInfo saved_diag_macro = g_show_macro;
        int dl = use_line + 1;
        while dl <= mapped_end_line {
            str dl_text = rg_diag_tokens_line(dl, use_fname);
            int dlen = pe_len(dl_text);
            int endcol = dlen;
            if dl == mapped_end_line && mapped_end_col < endcol {
                endcol = mapped_end_col;
            }
            @void lcell;
            @void ccell;
            malloc(@lcell, 160);
            malloc(@ccell, 160);
            ux_line_tag((@char)lcell, 160, 0, dl, use_fname);
            ux_cmt_tag((@char)ccell, 160, 0, dl, use_fname);
            rg_err = rg_err + (str)lcell + " ";
            int shown_col = rg_diag_line_first_col;
            if shown_col < 1 {
                shown_col = 1;
            }
            if shown_col > endcol {
                shown_col = endcol;
            }
            if endcol >= shown_col && dlen > 0 {
                rg_err = rg_err + pe_sub(dl_text, 0, shown_col - 1);
                rg_err = rg_err + char_text((char)27) + "[1;31m" +
                         pe_sub(dl_text, shown_col - 1, endcol - shown_col + 1) +
                         char_text((char)27) + "[0m" +
                         pe_sub(dl_text, endcol, dlen - endcol);
            } else {
                rg_err = rg_err + dl_text;
            }
            rg_err = rg_err + "\n";
            rg_err = rg_err + (str)ccell + " ";
            int mk = 0;
            while mk < shown_col - 1 {
                rg_err = rg_err + " ";
                mk = mk + 1;
            }
            rg_err = rg_err + char_text((char)27) + "[1;31m";
            while mk < endcol {
                if mk < dlen {
                    rg_err = rg_err + "~";
                } else {
                    rg_err = rg_err + " ";
                }
                mk = mk + 1;
            }
            rg_err = rg_err + char_text((char)27) + "[0m\n";
            unlink(@lcell);
            unlink(@ccell);
            dl = dl + 1;
        }
        g_show_macro = saved_diag_macro;
    }
    rg_diag_end_line = 0;
    rg_diag_end_col = 0;
    !!! `macro 'str' expands to 'int1'`, pointing at the directive that wrote the
    !!! text the error was found in.
    @ReplaceInfo mi = g_show_macro;
    if mi != null {
        str mm = "macro '" + mi.from + "' expands to '" + mi.to + "'";
        @void ncell;
        malloc(@ncell, 1024);
        str nb = (str)ncell;
        ux_note_buf(nb, 1024, mi.filename, mi.line_to, mi.col_to, zh_msg(mm), mi.src_line,
                    pe_len(mi.to));
        if lex_is_head_source(mi.filename) {
            rg_err = rg_err + lex_head_banner(mi.filename);
        }
        rg_err = rg_err + nb;
        unlink(@ncell);
    }
}

!!! ---- where a statement was written (`-dbg`) ----

!!! A path as it stands in a FILE line: the backslash and the quote are the two
!!! characters a quoted .r string cannot carry as they are.
str rgx_dbg_escape -> str s {
    str out = "";
    int i = 0;
    int n = pe_len(s);
    while i < n {
        !!! `pe_sub` takes a length, not an end index: one character is `1`.
        str c = pe_sub(s, i, 1);
        if pe_eq(c, "\\") || pe_eq(c, "\"") {
            out = out + "\\";
        }
        out = out + c;
        i = i + 1;
    }
    return out;
}

!!! The id a path has in the file table of the .r. The table is walked linearly: a
!!! compilation has a handful of files, and the id is what the LINE lines name.
int rg_dbg_file_id -> str path {
    @StrNode e = rg_dbg_files;
    int i = 0;
    while e != null {
        if pe_eq(e.s, path) {
            return i;
        }
        e = e.next;
        i = i + 1;
    }
    StrNode proto;
    @StrNode n;
    malloc(@n, size proto);
    n.s = path;
    n.next = null;
    if rg_dbg_files == null {
        rg_dbg_files = n;
    } else {
        @StrNode t = rg_dbg_files;
        while t.next != null {
            t = t.next;
        }
        t.next = n;
    }
    rg_rcode = rg_rcode + "FILE " + (str)i + " \"" + rgx_dbg_escape(path) + "\"\n";
    return i;
}

!!! `LINE <file id> <line> <col>`, written in front of every statement. The line is
!!! the one of the file the text was written in - a statement inside a `#head`
!!! reports the line of the header, not of the concatenated source - and the column
!!! is the one the front end counted.
void rg_dbg_emit_pos -> int line, int col {
    lex_get_source(line);
    int id = rg_dbg_file_id(g_src_file);
    rg_rcode = rg_rcode + "LINE " + (str)id + " " + (str)g_src_line + " " + (str)col + "\n";
}
