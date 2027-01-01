#once
!~
 ~  bootstrap/frontend/parser_flow.b: the port of frontend/parser_flow.cpp.
 ~
 ~  The statements that steer the run: if/elif/else, while, do/while, switch with
 ~  its cases and its unmatch arm, and the three that only make sense inside a loop
 ~  or a body (skip, continue, and the raw `rcode` text).
 ~
 ~  The C++ parser appends to `stmts` and moves statements between the lists it
 ~  builds (each case body is a list of its own). Here a body is the chain of its
 ~  statements, and a switch keeps one entry per case: the type is in parser.b with
 ~  the rest of the statement node.
 ~!

#head "parser"

@StmtNode p_if {
    @StmtNode first = p_new_stmt(IF_ELSE);
    p_adv();
    first.expr = parse_expr(0);
    if first.expr == null {
        return first;
    }
    first.true_body = p_block();
    !!! `elif` chains on: the arm hangs off the false body of the arm before it,
    !!! which is how the C++ nests its IF_ELSE statements too.
    @StmtNode chain = first;
    while true {
        if p_name_is("elif") {
            p_adv();
            @StmtNode inner = p_new_stmt(IF_ELSE);
            inner.expr = parse_expr(0);
            if inner.expr == null {
                return first;
            }
            inner.true_body = p_block();
            chain.false_body = p_chain_stmt(chain.false_body, inner);
            chain = inner;
            continue;
        }
        if p_name_is("else") {
            p_adv();
            chain.false_body = p_chain_stmt(chain.false_body, p_block());
            skip;
        }
        skip;
    }
    return first;
}

@StmtNode p_while {
    @StmtNode s = p_new_stmt(WHILE);
    p_adv();
    s.expr = parse_expr(0);
    if s.expr == null {
        return s;
    }
    s.true_body = p_block();
    return s;
}

bool p_at_repeat_step_end {
    return p_repeat_step && p_is(TK_LBRACE);
}

!!! A CONTINUE of this loop must run its step before the next condition.
!!! Move a copy of the step in front of every CONTINUE in the body, without
!!! entering a nested loop or local function: those CONTINUEs belong elsewhere.
@StmtNode p_repeat_continue_step -> @StmtNode body, @StmtNode step {
    @StmtNode head = null;
    @StmtNode tail = null;
    @StmtNode s = body;
    while s != null {
        @StmtNode next_s = s.next;
        s.next = null;
        if s.nk == CONTINUE {
            @StmtNode copy = p_clone_stmt(step, null);
            if head == null {
                head = copy;
            } else {
                tail.next = copy;
            }
            tail = copy;
            tail.next = s;
            tail = s;
        } else {
            if s.nk == IF_ELSE {
                s.true_body = p_repeat_continue_step(s.true_body, step);
                s.false_body = p_repeat_continue_step(s.false_body, step);
            } else if s.nk == TRY_CATCH {
                s.true_body = p_repeat_continue_step(s.true_body, step);
                s.false_body = p_repeat_continue_step(s.false_body, step);
            } else if s.nk == SWITCH {
                s.case_bodies = p_repeat_continue_step(s.case_bodies, step);
                s.unmatch_body = p_repeat_continue_step(s.unmatch_body, step);
            }
            if head == null {
                head = s;
            } else {
                tail.next = s;
            }
            tail = s;
        }
        s = next_s;
    }
    return head;
}

!!! `repeat A, B, C { body }` is a C-style for loop, lowered to the frontend's
!!! existing statements so all later passes keep their current loop handling:
!!! an IF(1) gives a local declaration in A the loop's scope, a WHILE carries
!!! B, and C is put at the end of the body and before every CONTINUE of this
!!! loop. A nested loop's CONTINUE is left alone. This is the same shape as
!!! Parser::parse_repeat in the C++ front end.
@StmtNode p_repeat {
    int repeat_line = p_cur.line;
    int repeat_col = p_cur.col;
    p_adv();

    @StmtNode init = null;
    if !p_is(TK_COMMA) {
        p_repeat_decl = true;
        init = p_declare();
        p_repeat_decl = false;
    }
    if !p_is(TK_COMMA) {
        p_error_cur("missing ',' after repeat initializer");
        return null;
    }
    p_adv();

    @ExprNode condition = null;
    if !p_is(TK_COMMA) {
        condition = parse_expr(0);
    }
    if !p_is(TK_COMMA) {
        p_error_cur("missing ',' after repeat condition");
        return null;
    }
    p_adv();

    @StmtNode step = null;
    if !p_is(TK_LBRACE) {
        p_repeat_step = true;
        step = parse_stmt();
        p_repeat_step = false;
    }

    @StmtNode loop = p_new_stmt(WHILE);
    loop.line = repeat_line;
    loop.col = repeat_col;
    if condition == null {
        condition = p_new_expr(LIT_INT);
        condition.int_val = 1;
        condition.result_type = INT;
        condition.line = repeat_line;
        condition.col = repeat_col;
    }
    loop.expr = condition;
    loop.true_body = p_block();

    if step != null {
        loop.true_body = p_repeat_continue_step(loop.true_body, step);
        if loop.true_body == null {
            loop.true_body = step;
        } else {
            @StmtNode tail = loop.true_body;
            while tail.next != null {
                tail = tail.next;
            }
            tail.next = step;
        }
    }

    if init != null {
        @StmtNode scope = p_new_stmt(IF_ELSE);
        scope.line = repeat_line;
        scope.col = repeat_col;
        scope.repeat_scope = true;
        scope.expr = p_new_expr(LIT_INT);
        scope.expr.int_val = 1;
        scope.expr.result_type = INT;
        scope.expr.line = repeat_line;
        scope.expr.col = repeat_col;
        init.next = loop;
        scope.true_body = init;
        return scope;
    }
    return loop;
}

@StmtNode p_do_while {
    @StmtNode s = p_new_stmt(DO_WHILE);
    p_adv();
    !!! The body runs first, so it is read before the condition.
    s.true_body = p_block();
    if !p_name_is("while") {
        p_error_cur("missing 'while' after do block");
        return s;
    }
    p_adv();
    s.expr = parse_expr(0);
    if p_is(TK_SEMI) {
        p_adv();
    }
    return s;
}

@StmtNode p_break {
    @StmtNode s = p_new_stmt(BREAK);
    p_adv();
    if p_is(TK_SEMI) {
        p_adv();
    } else if !p_at_repeat_step_end() {
        p_error_cur("missing ';' after skip");
    }
    return s;
}

@StmtNode p_continue {
    @StmtNode s = p_new_stmt(CONTINUE);
    p_adv();
    if p_is(TK_SEMI) {
        p_adv();
    } else if !p_at_repeat_step_end() {
        p_error_cur("missing ';' after continue");
    }
    return s;
}

!!! The text of an `asm "..."` statement as the .r spells it: the assembly is one
!!! string of the intermediate language, so the characters that would end it or be
!!! read as an escape are written the way a string literal writes them.
str p_asm_quote -> str s {
    str out = "\"";
    int i = 0;
    while i < p_text_len(s) {
        char c = s[i];
        if c == '\\' {
            out = out + "\\\\";
        } else if c == '"' {
            out = out + "\\\"";
        } else if c == (char)10 {
            out = out + "\\n";
        } else if c == (char)13 {
            out = out + "\\r";
        } else if c == (char)9 {
            out = out + "\\t";
        } else {
            out = out + (str)c;
        }
        i = i + 1;
    }
    out = out + "\"";
    return out;
}

!!! `asm "text";` - the assembly an `ASM` statement of the .r carries, assembled where
!!! the statement stands (see backend/asm.b). It reaches the intermediate code as
!!! though the source had written `rcode "ASM \"text\""`, which is the one statement
!!! whose text is inserted verbatim.
@StmtNode p_asm {
    @StmtNode s = p_new_stmt(RCODE);
    p_adv();
    if !p_is(TK_STRING) {
        p_error_cur("missing string literal after 'asm'");
        return null;
    }
    str asm_text = "";
    if p_cur.start > 0 && g_base[p_cur.start - 1] == 'r' {
        asm_text = span_text(p_cur.start + 1, p_cur.stop - 1);
    } else {
        asm_text = p_string_value(p_cur.start + 1, p_cur.stop - 1);
    }
    s.rcode_text = "ASM " + p_asm_quote(asm_text);
    p_adv();
    if p_is(TK_SEMI) {
        p_adv();
    } else if !p_at_repeat_step_end() {
        p_error_prev_sug("missing ';'", ";");
    }
    return s;
}

@StmtNode p_rcode {
    @StmtNode s = p_new_stmt(RCODE);
    p_adv();
    if !p_is(TK_STRING) {
        p_error_cur("missing string literal after 'rcode'");
        return null;
    }
    s.rcode_text = span_text(p_cur.start + 1, p_cur.stop - 1);
    p_adv();
    if p_is(TK_SEMI) {
        p_adv();
    } else if !p_at_repeat_step_end() {
        p_error_prev_sug("missing ';'", ";");
    }
    return s;
}

@StmtNode p_switch {
    @StmtNode s = p_new_stmt(SWITCH);
    p_adv();
    s.expr = parse_expr(0);
    if s.expr == null {
        p_sync();
        return null;
    }
    if !p_is(TK_LBRACE) {
        p_error_cur("missing '{'");
        return null;
    }
    p_adv();

    int brace_depth = 1;
    while !p_is(TK_EOF) && brace_depth > 0 {
        if p_is(TK_LBRACE) {
            brace_depth = brace_depth + 1;
            p_adv();
            continue;
        }
        if p_is(TK_RBRACE) {
            brace_depth = brace_depth - 1;
            if brace_depth == 0 {
                p_adv();
                skip;
            }
            p_adv();
            continue;
        }
        if p_is(TK_KEYWORD) && p_name_is("case") {
            p_adv();
            s.case_exprs = p_chain_expr(s.case_exprs, parse_expr(0));
            if p_is(TK_COLON) {
                p_adv();
            }
            !!! The body of the case runs until the next case, the unmatch arm or
            !!! the closing brace. It starts a new mark in the body chain, so the
            !!! cases stay apart.
            @StmtNode mark = p_new_stmt(CASE_MARK);
            s.case_bodies = p_chain_stmt(s.case_bodies, mark);
            while !p_is(TK_EOF) && !p_is(TK_RBRACE) &&
                  !(p_is(TK_KEYWORD) && (p_name_is("case") || p_name_is("unmatch"))) {
                @StmtNode st = parse_stmt();
                if st == null {
                    continue;
                }
                s.case_bodies = p_chain_stmt(s.case_bodies, st);
            }
            continue;
        }
        if p_is(TK_KEYWORD) && p_name_is("unmatch") {
            p_adv();
            if p_is(TK_COLON) {
                p_adv();
            }
            while !p_is(TK_EOF) && !p_is(TK_RBRACE) &&
                  !(p_is(TK_KEYWORD) && p_name_is("case")) {
                @StmtNode st2 = parse_stmt();
                if st2 == null {
                    continue;
                }
                s.unmatch_body = p_chain_stmt(s.unmatch_body, st2);
            }
            continue;
        }
        p_error_cur("missing 'case' or 'unmatch'");
        p_adv();
    }
    if brace_depth > 0 && p_is(TK_EOF) {
        p_error_cur("missing '}'");
    }
    return s;
}
