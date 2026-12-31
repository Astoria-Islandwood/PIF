; The parts of the program that need control over the registers. The layout of REGISTERS is in interrupt.h.

extern NtWaitForSingleObject:proc
extern NtContinue:proc
extern direct_handler:proc

.code

; Destroys every register in REGISTERS. Whoever goes on after this depends on what Windows restores.
destroy macro
    mov     rbx, 0DEADDEADDEADDEADh
    mov     rbp, rbx
    mov     rsi, rbx
    mov     rdi, rbx
    mov     r12, rbx
    mov     r13, rbx
    mov     r14, rbx
    mov     r15, rbx
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movq    reg, rbx
    punpcklqdq reg, reg
    endm
endm

; NTSTATUS wait_with_registers(HANDLE event, ULONG alertable, const REGISTERS *put, REGISTERS *found)
; Fills the registers, waits without a time limit, and stores what they hold afterwards.
wait_with_registers proc
    push    rbx
    push    rbp
    push    rsi
    push    rdi
    push    r12
    push    r13
    push    r14
    push    r15
    sub     rsp, 0D8h
offset_now = 30h
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movaps  [rsp + offset_now], reg
offset_now = offset_now + 10h
    endm
    mov     [rsp + 20h], r9
offset_now = 0
    for reg, <rbx, rbp, rsi, rdi, r12, r13, r14, r15>
    mov     reg, [r8 + offset_now]
offset_now = offset_now + 8
    endm
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movups  reg, [r8 + offset_now]
offset_now = offset_now + 10h
    endm
    xor     r8d, r8d
    call    NtWaitForSingleObject
    mov     r9, [rsp + 20h]
offset_now = 0
    for reg, <rbx, rbp, rsi, rdi, r12, r13, r14, r15>
    mov     [r9 + offset_now], reg
offset_now = offset_now + 8
    endm
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movups  [r9 + offset_now], reg
offset_now = offset_now + 10h
    endm
offset_now = 30h
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movaps  reg, [rsp + offset_now]
offset_now = offset_now + 10h
    endm
    add     rsp, 0D8h
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     rdi
    pop     rsi
    pop     rbp
    pop     rbx
    ret
wait_with_registers endp

; void go_back(CONTEXT *context), for the way of SUA. Does not return.
go_back proc
    sub     rsp, 28h
    destroy
    xor     edx, edx
    call    NtContinue
    int     3
go_back endp

; What the test queues directly to the waiting thread. Windows calls it with the number, and goes back to the wait after it.
direct_routine proc
    sub     rsp, 28h
    call    direct_handler
    destroy
    add     rsp, 28h
    ret
direct_routine endp

end
