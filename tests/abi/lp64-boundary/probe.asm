; ___chkstk_ms: Clang calls it for the LP64 target before it takes a stack frame above 4 KiB. rax is the size of the frame.
; It touches each page in order, so that Windows can extend the stack, and changes no register.
.code
___chkstk_ms PROC FRAME
    push    rax
    .pushreg rax
    push    rdx
    .pushreg rdx
    .endprolog
    lea     rdx, [rsp + 24]             ; the stack pointer of the caller
    neg     rax
    add     rax, rdx                    ; the lower end of the new frame
next_page:
    sub     rdx, 4096
    cmp     rdx, rax
    jbe     last_page
    test    [rdx], dl
    jmp     next_page
last_page:
    test    [rax], dl
    pop     rdx
    pop     rax
    ret
___chkstk_ms ENDP
END
