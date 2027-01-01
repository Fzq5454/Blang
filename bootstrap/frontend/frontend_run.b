#once
!~
 ~  bootstrap/frontend/frontend_run.b: the front end on one file.
 ~
 ~  It stands where runtime64.cpp stands in the C++ toolchain: `rt_compile_b` is the
 ~  entry blang.exe and gn.exe both call to turn a `.b` text into `.r` text, and
 ~  `rt_preprocess_b` is the one -I calls, which stops after preprocessing. The C++
 ~  puts both in the library the two drivers link; the port includes this module in
 ~  both of them, after the front-end modules it drives.
 ~
 ~  What the front end has to be told travels as text, exactly as it does between
 ~  blang.exe and gn.exe: `cimp` is the `extern=<name>:<type>` list of every linked
 ~  DLL, and `preproc_spec` is the preprocessor's environment - the -D/-U/-P names,
 ~  the linked DLLs and the built-in conditions - encoded by preproc_env_encode. A
 ~  caller that passes nothing (gn.exe compiling a `.b` file on its own) gets the
 ~  compiler's own defaults, which is what the C++ gn.exe gets too.
 ~
 ~  The answer is the text, or null when a stage reported something: the messages
 ~  have been printed by then.
 ~!

#head "Chinese/chinese_heads"

!!! The `#to` flags the preprocessor collected, in front of the .r text.
!!!
!!! The C++ generator writes the line into the text itself; the port keeps the flags
!!! in a list, so the same line is rebuilt here. The callers read it and take it off
!!! again - gn.exe reads the placement off it, -R writes the text without it - so
!!! what cmp.exe is handed and what -R writes are what the C++ produces.
str fe_to_line -> str rtext {
    if pp_to_flags == null {
        return rtext;
    }
    str line = "#to";
    @NameList f = pp_to_flags;
    while f != null {
        line = line + " " + f.name;
        f = f.next;
    }
    return line + "\n" + rtext;
}

str fe_bto_add -> str out, str tok {
    if pe_len(out) == 0 {
        return tok;
    }
    return out + " " + tok;
}

str fe_sys_dll_name -> str name {
    int n = pe_len(name);
    if n >= 4 {
        int i = n - 4;
        if name[i] == '.' {
            char c1 = name[i + 1];
            char c2 = name[i + 2];
            char c3 = name[i + 3];
            if (c1 == 'd' || c1 == 'D') {
                if (c2 == 'l' || c2 == 'L') {
                    if (c3 == 'l' || c3 == 'L') {
                        return name;
                    }
                }
            }
        }
    }
    return name + ".dll";
}

str fe_dyn_dll_name -> str name {
    str n = name;
    if pe_len(n) < 3 || !pe_matches(n, 0, "lib") {
        n = "lib" + n;
    }
    int l = pe_len(n);
    if l < 4 || !pe_matches(n, l - 4, ".dll") {
        n = n + ".dll";
    }
    return n;
}

str fe_bmeta_type_name -> int b {
    if b == 0 { return "void"; }
    if b == 1 { return "bool"; }
    if b == 2 { return "int"; }
    if b == 3 { return "str"; }
    if b == 4 { return "any"; }
    if b == 5 { return "char"; }
    if b == 6 { return "float"; }
    if b == 7 { return "longlong"; }
    if b == 8 { return "utype int"; }
    if b == 9 { return "utype longlong"; }
    if b == 10 { return "utype char"; }
    if b == 16 { return "@int"; }
    if b == 17 { return "@float"; }
    if b == 18 { return "@char"; }
    if b == 19 { return "@str"; }
    if b == 20 { return "@void"; }
    if b == 21 { return "@bool"; }
    if b == 22 { return "func"; }
    if b == 23 { return "@func"; }
    if b == 24 { return "@longlong"; }
    return "int";
}

str fe_bmeta_open -> str path {
    @void f = getFile(path, "rb");
    if f == null {
        return (str)null;
    }
    return readFileA(@f, -1, -1);
}

str fe_bmeta_signatures -> str dll {
    int slash = -1;
    int li = 0;
    while dll[li] != (char)0 {
        if dll[li] == '\\' || dll[li] == '/' {
            slash = li;
        }
        li = li + 1;
    }
    str base = dll;
    if slash >= 0 {
        base = pe_sub_to_end(dll, slash + 1);
    }
    str data = fe_bmeta_open(g_home + "\\meta\\" + base + ".bmeta");
    if data == null {
        data = fe_bmeta_open(g_home + "\\..\\meta\\" + base + ".bmeta");
    }
    if data == null {
        data = fe_bmeta_open("meta\\" + base + ".bmeta");
    }
    if data == null {
        return (str)null;
    }
    if !pe_matches(data, 0, "BLMT") {
        return (str)null;
    }
    int nrec = ((int)data[6] & CHAR_MAX) + (((int)data[7] & CHAR_MAX) * 256);
    @TextBuf b = tx_new();
    int off = 12;
    int i = 0;
    while i < nrec {
        int nl = (int)data[off] & CHAR_MAX;
        off = off + 1;
        if nl <= 0 || nl > 128 {
            skip;
        }
        str nm = pe_sub(data, off, nl);
        off = off + nl;
        int rt = (int)data[off] & CHAR_MAX;
        off = off + 1;
        int pc = (int)data[off] & CHAR_MAX;
        off = off + 1;
        if b.len > 0 {
            tx_add_ch(b, ' ');
        }
        tx_add(b, nm);
        tx_add_ch(b, ':');
        tx_add(b, fe_bmeta_type_name(rt));
        int j = 0;
        while j < pc {
            off = off + 1;
            int pnl = (int)data[off] & CHAR_MAX;
            off = off + 1;
            if pnl > 128 {
                j = pc;
                skip;
            }
            off = off + pnl;
            j = j + 1;
        }
        i = i + 1;
    }
    return tx_text(b);
}

str fe_bto_add_externs -> str out, str dll {
    str sigs = fe_bmeta_signatures(dll);
    if sigs == null {
        return out;
    }
    @TextBuf b = tx_new();
    int i = 0;
    int n = pe_len(sigs);
    while i < n {
        while i < n && sigs[i] == ' ' {
            i = i + 1;
        }
        if i >= n {
            skip;
        }
        int s = i;
        while i < n && sigs[i] != ' ' {
            i = i + 1;
        }
        if b.len > 0 {
            tx_add_ch(b, ' ');
        }
        tx_add(b, "extern=");
        tx_add(b, pe_sub(sigs, s, i - s));
    }
    if b.len == 0 {
        return out;
    }
    return fe_bto_add(out, tx_text(b));
}

str fe_apply_bto -> str cimp {
    str out = cimp;
    bool want_system = false;
    bool want_link = false;
    @NameList f = pp_bto_flags;
    while f != null {
        str line = f.name;
        int n = pe_len(line);
        int i = 0;
        while i < n {
            while i < n && (line[i] == ' ' || line[i] == '\t') {
                i = i + 1;
            }
            int s = i;
            while i < n && line[i] != ' ' && line[i] != '\t' {
                i = i + 1;
            }
            if i > s {
                str tok = pe_sub(line, s, i - s);
                if want_system {
                    str dll = fe_sys_dll_name(tok);
                    out = fe_bto_add_externs(out, dll);
                    pp_to_flags = pp_nl_append(pp_to_flags, "--system=" + dll);
                    want_system = false;
                } elif want_link {
                    out = fe_bto_add_externs(out, tok);
                    pp_to_flags = pp_nl_append(pp_to_flags, "--link=" + tok);
                    want_link = false;
                } elif pe_eq(tok, "-system") {
                    want_system = true;
                } elif pe_matches(tok, 0, "-system=") {
                    str dll = fe_sys_dll_name(pe_sub_to_end(tok, 8));
                    out = fe_bto_add_externs(out, dll);
                    pp_to_flags = pp_nl_append(pp_to_flags, "--system=" + dll);
                } elif pe_eq(tok, "-link") {
                    want_link = true;
                } elif pe_matches(tok, 0, "-link=") {
                    str dll = pe_sub_to_end(tok, 6);
                    out = fe_bto_add_externs(out, dll);
                    pp_to_flags = pp_nl_append(pp_to_flags, "--link=" + dll);
                } elif pe_eq(tok, "-static-runtime") {
                    pp_to_flags = pp_nl_append(pp_to_flags, "--static-runtime");
                } elif pe_eq(tok, "-unwind") {
                    pp_to_flags = pp_nl_append(pp_to_flags, "--unwind");
                } elif pe_eq(tok, "-d") || pe_eq(tok, "-debug") || pe_eq(tok, "-dsrc") {
                    out = fe_bto_add(out, "-dbg");
                } elif pe_matches(tok, 0, "-d") && pe_len(tok) > 2 {
                    str dll = fe_dyn_dll_name(pe_sub_to_end(tok, 2));
                    out = fe_bto_add_externs(out, dll);
                    pp_to_flags = pp_nl_append(pp_to_flags, "--link=" + dll);
                } elif pe_eq(tok, "-W-all") {
                    out = fe_bto_add(out, "-W-nused");
                    out = fe_bto_add(out, "-W-read-nused");
                    out = fe_bto_add(out, "-W-nused-struct");
                    out = fe_bto_add(out, "-W-read-nused-struct");
                    out = fe_bto_add(out, "-W-nbody-func");
                    out = fe_bto_add(out, "-W-ntype-cmp");
                    out = fe_bto_add(out, "-W-ntype-op");
                    out = fe_bto_add(out, "-W-userdef");
                    out = fe_bto_add(out, "-W-gna-value");
                    out = fe_bto_add(out, "-W-ntfunc-im");
                } elif pe_matches(tok, 0, "-Cimp-") && pe_len(tok) > 6 {
                    out = fe_bto_add(out, pe_sub_to_end(tok, 6));
                } else {
                    out = fe_bto_add(out, tok);
                }
            }
        }
        f = f.next;
    }
    return out;
}

!!! The one implementation behind the two entry points below, which is the shape
!!! runtime64.cpp's `compile_b` has.
!!! `#here`: the position the expression sits at, written where it is used.
!!!
!!! The line map the preprocessor built says which file and line each line of the text came
!!! from, so a call inside a `#head`-included file reports that file and its own line. The
!!! text written in has no newline in it, so every line number after it is unmoved.
!!!
!!!     kLog.from(#here, "OsCheck.run", "manifest, blob");
!!!     kLog.from("kernel/sys/oscheck.b:150:9", "OsCheck.run", "manifest, blob");
!!!
!!! The same rule the C++ chain has, over the same map - one behaviour, two implementations,
!!! which is what the byte-for-byte check exists to keep true.
!!! Append a whole text to the block at `w`, answering the new `w`. One call per piece keeps
!!! the walk linear: the pieces are small and the block is written by index, never copied.
int pp_put -> @char buf, int w, str s {
    int k = 0;
    while s[k] != 0 {
        buf[w] = s[k];
        w = w + 1;
        k = k + 1;
    }
    return w;
}
str pp_expand_here -> str pre, str fname {
    !!! The marker is spelled in two pieces here on purpose: a compiler that already has this
    !!! rule reads this file too, and a literal marker in the text would be replaced inside its
    !!! own string before the rule could be built into it.
    str marker = "#" + "here";
    if pp_find_from(pre, marker, 0) < 0 {
        return pre;
    }
    !!! The text is written into one block, by index: a `str` grown with `+` per character
    !!! copies the whole text on every append, which is what made the first version collapse on
    !!! a kernel-sized file. Four bytes per byte of input is room for the longest expansion the
    !!! marker can produce plus the NUL.
    int n = 0;
    while pre[n] != 0 {
        n = n + 1;
    }
    @char buf;
    malloc(@buf, n * 4 + 64);
    int w = 0;
    int line = 1;
    int line_start = 0;
    int i = 0;
    while pre[i] != 0 {
        char c = pre[i];
        if c == '\n' {
            buf[w] = (char)10; w = w + 1;
            line = line + 1;
            i = i + 1;
            line_start = i;
            continue;
        }
        if c == '"' {
            !!! A `#here` inside a string literal is text about the feature, not the feature:
            !!! `pp_find_from(pre, "#here", 0)` has to keep saying `#here`. The literal is copied
            !!! whole, escapes and all.
            buf[w] = c; w = w + 1;
            i = i + 1;
            while pre[i] != 0 && pre[i] != '"' && pre[i] != '\n' {
                if pre[i] == '\\' && pre[i + 1] != 0 {
                    buf[w] = pre[i]; w = w + 1;
                    i = i + 1;
                }
                buf[w] = pre[i]; w = w + 1;
                i = i + 1;
            }
            if pre[i] == '"' {
                buf[w] = pre[i]; w = w + 1;
                i = i + 1;
            }
            continue;
        }
        if c == '#' && pre[i + 1] == 'h' && pre[i + 2] == 'e' && pre[i + 3] == 'r' &&
           pre[i + 4] == 'e' && (pre[i + 5] == 0 || !pp_word_char(pre, i + 5)) {
            str file = fname;
            int real = line;
            int at = pp_src_find(pp_map, line);
            if at >= 0 {
                @str files = pp_map.files;
                @int srcs = pp_map.srcs;
                file = files[at];
                real = srcs[at];
            }
            !!! one spelling of a path, whatever the host: the log prints this as it is
            str shown = "";
            int k = 0;
            while file[k] != 0 {
                char f = file[k];
                if f == '\\' {
                    f = '/';
                }
                shown = shown + (str)f;
                k = k + 1;
            }
            w = pp_put(buf, w, "\"" + shown + ":" + (str)real + ":" + (str)(i - line_start + 1) + "\"");
            i = i + 5;
            continue;
        }
        buf[w] = c; w = w + 1;
        i = i + 1;
    }
    buf[w] = (char)0;
    return (str)buf;
}

!!! `#args(a=1, b="hello")`: the named arguments as one string expression.
!!!
!!!     #args(a=1, b="hello")   ->   ("a=" + (str)(1) + ", " + "b=" + (str)("hello"))
!!!
!!! No variadic call, no tagged value, no reflection: the caller writes the names and the
!!! values, the compiler turns them into text, and the log prints what it was given.
str pp_expand_args -> str pre, str fname {
    !!! spelled in two pieces for the same reason the marker above is
    str args_marker = "#" + "args";
    if pp_find_from(pre, args_marker, 0) < 0 {
        return pre;
    }
    !!! the same block-by-index build as the pass above, for the same reason
    int n = 0;
    while pre[n] != 0 {
        n = n + 1;
    }
    @char buf;
    malloc(@buf, n * 4 + 64);
    int w = 0;
    int i = 0;
    while pre[i] != 0 {
        char c = pre[i];
        if c == '"' {
            buf[w] = c; w = w + 1;
            i = i + 1;
            while pre[i] != 0 && pre[i] != '"' && pre[i] != '\n' {
                if pre[i] == '\\' && pre[i + 1] != 0 {
                    buf[w] = pre[i]; w = w + 1;
                    i = i + 1;
                }
                buf[w] = pre[i]; w = w + 1;
                i = i + 1;
            }
            if pre[i] == '"' {
                buf[w] = pre[i]; w = w + 1;
                i = i + 1;
            }
            continue;
        }
        if c == '#' && pre[i + 1] == 'a' && pre[i + 2] == 'r' && pre[i + 3] == 'g' &&
           pre[i + 4] == 's' && pre[i + 5] == '(' {
            !!! the ')' that closes the list, counting nested parens and skipping strings
            int j = i + 6;
            int depth = 1;
            while pre[j] != 0 && depth > 0 {
                if pre[j] == '"' {
                    j = j + 1;
                    while pre[j] != 0 && pre[j] != '"' {
                        if pre[j] == '\\' {
                            j = j + 1;
                        }
                        j = j + 1;
                    }
                } else if pre[j] == '(' {
                    depth = depth + 1;
                } else if pre[j] == ')' {
                    depth = depth - 1;
                }
                j = j + 1;
            }
            !!! the inside is [i + 6, j - 1): `name=value` items, one comma between
            w = pp_put(buf, w, "kLogArgs(");
            int used = 0;
            int at = i + 6;
            while at < j - 1 {
                !!! one item: the name up to '=', then the value up to the comma that ends it
                int name_from = at;
                while at < j - 1 && pre[at] != '=' && pre[at] != ',' {
                    at = at + 1;
                }
                if at >= j - 1 || pre[at] != '=' {
                    !!! not `name=value`: the list is not one this pass understands, so it is
                    !!! copied through and the compiler reports whatever is wrong with it
                    w = pp_put(buf, w, "#" + "args(");
                    int k = i + 6;
                    while k < j - 1 {
                        w = pp_put(buf, w, (str)pre[k]);
                        k = k + 1;
                    }
                    w = pp_put(buf, w, ")");
                    used = 0 - 1;
                    at = j - 1;
                    continue;
                }
                !!! the name is [name_from, at), and the value starts after the '='
                if used > 0 {
                    w = pp_put(buf, w, ", ");
                }
                w = pp_put(buf, w, "(@char)\"");
                int k = name_from;
                while k < at {
                    if pre[k] != ' ' && pre[k] != '\t' && pre[k] != '\n' {
                        w = pp_put(buf, w, (str)pre[k]);
                    }
                    k = k + 1;
                }
                w = pp_put(buf, w, "\", (longlong)(");
                at = at + 1;
                int depth2 = 0;
                !!! no `break` in this language: a value ends when the flag says so, and the
                !!! loop condition is what stops it
                bool done_value = false;
                while at < j - 1 && !done_value {
                    char v = pre[at];
                    if v == '"' {
                        w = pp_put(buf, w, (str)v);
                        at = at + 1;
                        while at < j - 1 && pre[at] != '"' {
                            if pre[at] == '\\' && at + 1 < j - 1 {
                                w = pp_put(buf, w, (str)pre[at]);
                                at = at + 1;
                            }
                            w = pp_put(buf, w, (str)pre[at]);
                            at = at + 1;
                        }
                        if at < j - 1 {
                            w = pp_put(buf, w, (str)pre[at]);
                            at = at + 1;
                        }
                        continue;
                    }
                    if v == '(' {
                        depth2 = depth2 + 1;
                    }
                    if v == ')' {
                        depth2 = depth2 - 1;
                    }
                    if v == ',' && depth2 == 0 {
                        done_value = true;
                    } else {
                        w = pp_put(buf, w, (str)v);
                        at = at + 1;
                    }
                }
                w = pp_put(buf, w, ")");
                used = used + 1;
                if at < j - 1 && pre[at] == ',' {
                    at = at + 1;
                }
            }
            !!! exactly three pairs, padded with zeroes: a fixed shape needs no variadic call
            while used < 3 {
                if used > 0 {
                    w = pp_put(buf, w, ", ");
                }
                w = pp_put(buf, w, "(@char)0, (longlong)0");
                used = used + 1;
            }
            w = pp_put(buf, w, ")");
            i = j;
            continue;
        }
        buf[w] = c; w = w + 1;
        i = i + 1;
    }
    buf[w] = (char)0;
    return (str)buf;
}

str fe_run -> str src, str fname, str cimp, str preproc_spec, bool verbose,
              bool preprocess_only, bool stub_sigs {
    !!! The color codes of every diagnostic belong to libstr, so the terminal has to
    !!! be asked for them once. The C++ entry point does it in the same place.
    ux_color_init();
    time_check();
    @PreprocEnv env = preproc_env_decode(preproc_spec);

    int t_pp = time_now();

    !!! The preprocessor runs over the file as it was written: it resolves the
    !!! `#head`s, the `#if` family, the replacements and the newline markers, and the
    !!! tokenizer below is handed its text with the line map it built. `-I` asks for
    !!! that text on its own and leaves the `#to` lines in it, which is the walk the
    !!! C++ compiler has a second entry point for.
    str pre = "";
    if preprocess_only {
        pre = preprocess_only_source(src, fname, env);
    } else {
        pre = preprocess_source(src, fname, env);
    }
    if pp_run_error {
        print_pp_error(src, fname);
        return (str)null;
    }
    print_pp_warnings();
    time_print("preprocess", time_now() - t_pp);
    if preprocess_only {
        return pre;
    }
    !!! The scanner names the file in every diagnostic it prints, so it is told
    !!! which file this text came from before the first token is read, and it is
    !!! given the two maps the preprocessor built: the line map and the replacement
    !!! positions are what turn a position of this text back into the place in the
    !!! source a diagnostic names.
    g_file = fname;
    lex_set_maps(pp_map, pp_new_rep);
    !!! `#here` becomes the position it was written at, now that every line knows which file
    !!! and line of the original it came from. The C++ chain does the same, in the same place.
    int t_here = time_now();
    pre = pp_expand_here(pre, fname);
    pre = pp_expand_args(pre, fname);
    time_print("here", time_now() - t_here);
    int t_lex = time_now();
    lex_err_text = "";
    lex_start(pre);
    !!! The tokens of the whole file are read once into a vector: the parser walks
    !!! that list by index, so it can look at the token after the one it stands on
    !!! (a declaration and a function head differ only there) and the scanner never
    !!! has to run twice over the same text. The dump is what -p asks for.
    int tokens = lex_all();
    time_print("lex", time_now() - t_lex);
    if verbose {
        dump_tokens(tokens);
    }
    p_start();
    p_errors = 0;
    p_nodes = 0;
    p_stmts = 0;
    !!! The parse runs even when the scan reported something, which is what the C++
    !!! driver does: a bad character in one statement does not stop the rest of the
    !!! file from being read, and the two sets of messages belong together.
    int t_parse = time_now();
    @StmtNode program = parse_program();
    time_print("parse", time_now() - t_parse);
    if verbose {
        !!! The token and statement counts are what the C++ driver prints with -p.
        system.std_out("tokens: ", tokens, "  problems: ", g_diags, "\n");
        system.std_out("statements: ", count_stmts(program), "  nodes: ", p_nodes,
                       "  problems: ", p_errors, "\n");
    }
    !!! The code generator runs over the statement chain the parser built even when
    !!! the scan or the parse reported something: the C++ driver reads the whole
    !!! file, generates, and only then prints the messages of the tokenizer, the
    !!! parser and the generator as one block. Stopping here instead hid every
    !!! error the generator would have found after a parse error, and those
    !!! follow-on errors are the point of recovering from the first one. A tree the
    !!! parser left broken is what the `broken` flag is for, and the generator's
    !!! passes skip those statements the way the C++ ones do.
    !!!
    !!! `cimp` is what it was built with: one `extern=` entry per function of every
    !!! linked DLL, plus the -Cimp- pairs and -Econversion, without which a call
    !!! into a linked DLL would be an undeclared function. The notes collected by
    !!! the parser come before the generator's own (the C++ driver seeds `notes`
    !!! with `parser.get_block_notes()` before the RGenerator is built).
    rg_err = "";
    rg_notes = p_block_notes;
    int t_gen = time_now();
    rg_rgenerator(fe_apply_bto(cimp));
    rg_stmts = program;
    rgx_out_reset();
    !!! -m asks for the signature of every `stub` to be written into the `.r` text,
    !!! which is what the reader of the .bmeta harvests its entries from; an
    !!! ordinary build writes no stub signature, because a stub is a declaration
    !!! that no code implements there.
    rg_emit_stub_sigs(stub_sigs);
    str rtext = rg_generate();
    time_print("generate", time_now() - t_gen);
    !!! The C++ driver decides on the *text* of the diagnostics, not on a flag the
    !!! generator set: a file that only declares stubs (pkg.b) generates no error and
    !!! no .r text at all, and the empty .r is written and the run succeeds.
    !!!
    !!! Warnings and the deferred notes are printed the way the C++ entry point
    !!! prints them: they follow the errors in the same block when there are
    !!! errors, and stand on their own - without failing the run - when there are
    !!! none. A warning that was never printed is a diagnostic the compiler owes its
    !!! caller, so the block is built here rather than dropped.
    if !pe_eq(rg_err, "") {
        if !pe_eq(rg_notes, "") {
            !!! pe_find does not match a newline here, so walk the bytes to find the line end.
            int nh = -1;
            int ni = 0;
            while ni < pe_len(rg_notes) && nh < 0 {
                if rg_notes[ni] == '\n' {
                    nh = ni;
                }
                ni = ni + 1;
            }
            if nh >= 0 && rgx_is_func_header(pe_sub(rg_notes, 0, nh)) {
                rg_notes = pe_sub_to_end(rg_notes, nh + 1);
            }
        }
        str all = rg_err;
        if !pe_eq(rg_notes, "") {
            if all[pe_len(all) - 1] != '\n' {
                all = all + "\n";
            }
            all = all + rg_notes;
        }
        !!! The category word of every `file:line:col: error:` header in the block
        !!! is translated here, which is where the C++ driver does it
        !!! (`fputs(zh_prefixes(all_err).c_str(), stderr)`); the message bodies were
        !!! translated where they were built.
        if !pe_eq(lex_err_text, "") {
            int hnl = -1;
            int hi = 0;
            while hi < pe_len(all) && hnl < 0 {
                if all[hi] == '\n' {
                    hnl = hi;
                }
                hi = hi + 1;
            }
            if hnl >= 0 && rgx_is_func_header(pe_sub(all, 0, hnl)) {
                str fh = pe_sub(all, 0, hnl + 1);
                str fr = pe_sub_to_end(all, hnl + 1);
                all = fh + lex_err_text + fr;
            } else {
                all = lex_err_text + all;
            }
        }
        system.err(zh_prefixes(all));
    } else if !pe_eq(lex_err_text, "") {
        str lone = lex_err_text;
        if !pe_eq(rg_notes, "") {
            int lnh = -1;
            int li = 0;
            while li < pe_len(rg_notes) && lnh < 0 {
                if rg_notes[li] == '\n' {
                    lnh = li;
                }
                li = li + 1;
            }
            if lnh >= 0 && rgx_is_func_header(pe_sub(rg_notes, 0, lnh)) {
                str lhead = pe_sub(rg_notes, 0, lnh + 1);
                str lrest = pe_sub_to_end(rg_notes, lnh + 1);
                lone = lhead + lex_err_text + lrest;
            } else {
                lone = lex_err_text + rg_notes;
            }
        }
        system.err(zh_prefixes(lone));
    } else if !pe_eq(rg_notes, "") {
        system.err(zh_prefixes(rg_notes));
    }
    !!! The tokenizer's and the parser's messages were printed where they were
    !!! found, and the generator's are printed above: any of the three reported
    !!! something, so the run stops where the C++ driver stops (it answers nullptr
    !!! as soon as all_err is not empty).
    if g_diags > 0 || p_errors > 0 || !pe_eq(rg_err, "") {
        return (str)null;
    }
    return fe_to_line(rtext);
}

!!! rt_compile_b: the `.r` text of one source file.
str rt_compile_b -> str src, str fname, str cimp, str preproc_spec, bool verbose {
    return fe_run(src, fname, cimp, preproc_spec, verbose, false, false);
}
