#once
!~
 ~  bootstrap/backend/codegen_stmt.b: the statement dispatch.
 ~
 ~  The port of backend/codegen_stmt.cpp: one statement goes to the function that
 ~  emits it. An expression that ran into an error reports it through cg_gen_error,
 ~  which wins over the answer of the statement itself - that is how a call fails
 ~  for a reason found while its arguments were generated.
 ~!

#head "cg_heads"

bool cg_gen_stmt -> @CmpStmt s {
    cg_gen_error = "";
    bool ok = false;
    switch s.nk {
        case DECLARED:
            ok = cg_gen_declared(s);
            skip;
        case CALL:
            ok = cg_gen_call(s);
            skip;
        case CAST_STMT:
            ok = cg_gen_cast(s);
            skip;
        case DREF:
            ok = cg_gen_dref(s);
            skip;
        case ICALL_STMT:
            ok = cg_gen_icall(s);
            skip;
        case RELEASE:
            ok = cg_gen_release(s);
            skip;
        case BSPREAD:
            ok = cg_gen_bspread(s);
            skip;
        case EXIT:
            ok = cg_gen_exit(s);
            skip;
        case IF_ELSE:
            ok = cg_gen_if_else(s);
            skip;
        case REPEAT:
            ok = cg_gen_repeat(s);
            skip;
        case END:
            ok = cg_gen_end(s);
            skip;
        case CONTINUE:
            ok = cg_gen_continue(s);
            skip;
        case FUNC_STMT:
            ok = cg_gen_func(s);
            skip;
        case RET:
            ok = cg_gen_ret(s);
            skip;
        case SWITCH:
            ok = cg_gen_switch(s);
            skip;
        case TRY_CATCH:
            ok = cg_gen_try_catch(s);
            skip;
        case RAISE:
            ok = cg_gen_raise(s);
            skip;
        case ASM:
            ok = cg_gen_asm(s);
            skip;
        unmatch:
            cg_stmt_err = cg_err_at(s.line, s.col, "unknown statement kind");
            return false;
    }
    if !pe_eq(cg_gen_error, "") && ok {
        cg_stmt_err = cg_gen_error;
        cg_gen_error = "";
        return false;
    }
    return ok;
}

!!! `ASM "text"`: assemble the text the statement carries and append the bytes here,
!!! which is the point in the function the statement stands at. The assembler knows
!!! nothing about the registers and the stack the generator is using, so what it is
!!! given is what the function gets: the text is responsible for leaving the frame
!!! the way the code around it expects.
bool cg_gen_asm -> @CmpStmt s {
    if !xa_assemble(s.asm_text, cg_func_start) {
        cg_stmt_err = cg_err_at(s.line, s.col, xa_err);
        return false;
    }
    !!! `call kmain` in an `asm` text: the assembler left the displacement zero and named
    !!! the target. It is patched with every other forward call once all the bodies are
    !!! written, so a boot stub can call the rest of the program. The pending list names
    !!! the opcode, and the assembler reports where the displacement stands - one byte
    !!! after it.
    int i = 0;
    while i < xa_ext_n {
        cg_pending_call_add(xa_ext_at[i] - 1, xa_ext_name(i), s.line, s.col);
        i = i + 1;
    }
    return true;
}
