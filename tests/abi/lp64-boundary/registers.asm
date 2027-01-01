; Registers in the x64 calling convention of Windows: which ones a callee keeps, and which ones it may destroy.
.const
ALIGN 16
marks LABEL XMMWORD
mark = 1
REPEAT 20
    QWORD 0A5C3960F00000000h + mark
    mark = mark + 1
ENDM

mark_register MACRO register, number
    mov     register, QWORD PTR [marks + number * 8]
ENDM
check_register MACRO register, number
    LOCAL   kept
    cmp     register, QWORD PTR [marks + number * 8]
    je      kept
    or      eax, 1 SHL number
kept:
ENDM
check_vector MACRO register, number
    LOCAL   kept
    pcmpeqb register, XMMWORD PTR [marks + number * 16]
    pmovmskb ecx, register
    cmp     ecx, 0FFFFh
    je      kept
    or      eax, 1 SHL (number + 8)
kept:
ENDM

.data
PUBLIC destroyed
destroyed DWORD 0                       ; how often destroy was called

.code
; void call_widen(widen, wide, filled): calls widen(wide, filled[0], ... filled[5]) with all 64 bits of each value, although
; widen has narrow parameters.
call_widen PROC FRAME
    sub     rsp, 72
    .allocstack 72
    .endprolog
    mov     rax, rcx
    mov     rcx, rdx
    mov     r10, r8
    FOR place, <24, 32, 40>
        mov     r11, [r10 + place]
        mov     [rsp + place + 8], r11
    ENDM
    mov     rdx, [r10]
    mov     r8, [r10 + 8]
    mov     r9, [r10 + 16]
    call    rax
    add     rsp, 72
    ret
call_widen ENDP

; The functions of struct narrow_results: they return all 64 bits, although C knows them with narrow results.
number = 0
FOR name_, <result_i8, result_u8, result_i16, result_u16, result_i32, result_u32>
name_ PROC
    mov     rax, [rcx + number]
    ret
name_ ENDP
    number = number + 8
ENDM

; uint32_t check_registers(hold, numbers, floats, callback, sum, result): calls hold(numbers, floats, callback, sum), stores
; its result, and returns one bit for each register that hold had to keep and did not.
check_registers PROC FRAME
    FOR register, <rbp, rbx, rsi, rdi, r12, r13, r14, r15>
        push    register
        .pushreg register
    ENDM
    sub     rsp, 200
    .allocstack 200
    offset_ = 32
    FOR register, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
        movaps  [rsp + offset_], register
        .savexmm128 register, offset_
        offset_ = offset_ + 16
    ENDM
    .endprolog

    mov     rax, rcx
    mov     rcx, rdx
    mov     rdx, r8
    mov     r8, r9
    mov     r9, [rsp + 304]
    number = 0
    FOR register, <rbp, rbx, rsi, rdi, r12, r13, r14, r15>
        mark_register register, number
        number = number + 1
    ENDM
    number = 0
    FOR register, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
        movaps  register, XMMWORD PTR [marks + number * 16]
        number = number + 1
    ENDM
    call    rax
    mov     rcx, [rsp + 312]
    mov     [rcx], rax

    xor     eax, eax
    number = 0
    FOR register, <rbp, rbx, rsi, rdi, r12, r13, r14, r15>
        check_register register, number
        number = number + 1
    ENDM
    number = 0
    FOR register, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
        check_vector register, number
        number = number + 1
    ENDM

    offset_ = 32
    FOR register, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
        movaps  register, [rsp + offset_]
        offset_ = offset_ + 16
    ENDM
    add     rsp, 200
    FOR register, <r15, r14, r13, r12, rdi, rsi, rbx, rbp>
        pop     register
    ENDM
    ret
check_registers ENDP

; void destroy(void): changes every register that a callee may change, and the 32 bytes of stack that belong to it.
destroy PROC
    inc     destroyed
    mov     rax, 0DEADDEADDEADDEADh
    FOR register, <rcx, rdx, r8, r9, r10, r11>
        mov     register, rax
    ENDM
    FOR register, <xmm0, xmm1, xmm2, xmm3, xmm4, xmm5>
        movq    register, rax
        punpcklqdq register, register
    ENDM
    FOR place, <8, 16, 24, 32>
        mov     [rsp + place], rax
    ENDM
    ret
destroy ENDP
END
