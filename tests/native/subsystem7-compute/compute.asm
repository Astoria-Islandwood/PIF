; The parts of the program that need control over the registers. The layout of REGISTERS is in compute.h.

extern NtContinue:proc
extern direct_handler:proc
extern put:byte, found:byte             ; REGISTERS
extern stop:dword, progress:qword

FIXED   equ 20h
MOVED   equ 78h
CONTROL equ 80h
VECTOR  equ 88h

.data?
own_stack   dq ?
own_control dd ?

.code

; Destroys what a function may destroy: the volatile registers, the upper halves of all vector registers, the flags, and the status part of mxcsr.
destroy macro
    mov     rax, 0DEADDEADDEADDEADh
    vmovq   xmm0, rax
    vpunpcklqdq xmm0, xmm0, xmm0
    vinsertf128 ymm0, ymm0, xmm0, 1
    for reg, <ymm1, ymm2, ymm3, ymm4, ymm5>
    vmovaps reg, ymm0
    endm
    for reg, <ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>
    vinsertf128 reg, reg, xmm0, 1
    endm
    stmxcsr dword ptr [rsp + 20h]
    or      dword ptr [rsp + 20h], 3Fh
    ldmxcsr dword ptr [rsp + 20h]
    for reg, <rcx, rdx, r8, r9, r10, r11>
    mov     reg, rax
    endm
    add     rax, rax                    ; sets the carry flag
endm

; void compute(void)
; Fills the registers from "put", computes until the test sets "stop", and stores the registers in "found". No system call, no wait.
compute proc
    push    rbx
    push    rbp
    push    rsi
    push    rdi
    push    r12
    push    r13
    push    r14
    push    r15
    sub     rsp, 0A8h
offset_now = 0
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    vmovaps [rsp + offset_now], reg
offset_now = offset_now + 10h
    endm
    stmxcsr own_control
    mov     own_stack, rsp
    ldmxcsr dword ptr [put + CONTROL]
offset_now = VECTOR
    for reg, <ymm0, ymm1, ymm2, ymm3, ymm4, ymm5, ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>
    vmovups reg, ymmword ptr [put + offset_now]
offset_now = offset_now + 20h
    endm
offset_now = FIXED
    for reg, <rbx, rbp, rsi, rdi, r9, r10, r11, r12, r13, r14, r15>
    mov     reg, qword ptr [put + offset_now]
offset_now = offset_now + 8
    endm
    mov     rax, qword ptr [put]
    mov     rdx, qword ptr [put + 8]
    xor     r8d, r8d                    ; also clears the carry flag

; From here on, the carry flag goes from one addition to the next. inc, mov and jrcxz do not touch it.
again:
    adc     rax, rbx
    adc     rdx, rax
    inc     r8
    mov     progress, r8
    mov     ecx, stop
    jrcxz   again

    mov     qword ptr [found], rax
    mov     qword ptr [found + 8], rdx
    mov     qword ptr [found + 10h], r8
    mov     ecx, 0
    adc     rcx, 0
    mov     qword ptr [found + 18h], rcx
offset_now = FIXED
    for reg, <rbx, rbp, rsi, rdi, r9, r10, r11, r12, r13, r14, r15>
    mov     qword ptr [found + offset_now], reg
offset_now = offset_now + 8
    endm
    mov     rcx, rsp
    sub     rcx, own_stack
    mov     qword ptr [found + MOVED], rcx
    stmxcsr dword ptr [found + CONTROL]
offset_now = VECTOR
    for reg, <ymm0, ymm1, ymm2, ymm3, ymm4, ymm5, ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>
    vmovups ymmword ptr [found + offset_now], reg
offset_now = offset_now + 20h
    endm
    vzeroupper
    ldmxcsr own_control
offset_now = 0
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    vmovaps reg, [rsp + offset_now]
offset_now = offset_now + 10h
    endm
    add     rsp, 0A8h
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     rdi
    pop     rsi
    pop     rbp
    pop     rbx
    ret
compute endp

; void go_back(CONTEXT *context), for the way of SUA. Does not return. So it can also destroy the registers that a function has to preserve.
go_back proc
    sub     rsp, 38h
    mov     [rsp + 28h], rcx
    destroy
    for reg, <rbx, rbp, rsi, rdi, r12, r13, r14, r15>
    mov     reg, rcx
    endm
    for reg, <ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>
    vmovaps reg, ymm0
    endm
    mov     rcx, [rsp + 28h]
    mov     edx, 0
    call    NtContinue
    int     3
go_back endp

; What the test queues directly to the first thread. Windows calls it with the number, and then goes back to the interrupted place.
direct_routine proc
    sub     rsp, 28h
    call    direct_handler
    destroy
    lea     rsp, [rsp + 28h]            ; leaves the carry flag
    ret
direct_routine endp

end
