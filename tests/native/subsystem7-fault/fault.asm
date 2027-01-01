; The parts of the program that need control over the registers. The layout of REGISTERS is in fault.h.

extern NtContinue:proc
extern put:byte, found:byte             ; REGISTERS
extern own_stack:qword, bad_address:qword

XMM_PART equ 70h
MOVED    equ 170h

.code

; Each of these functions fills the registers from "put", fails at ..._at, and stores the registers in "found" when the program goes on at ..._after.
start_of macro which
which proc frame
    for reg, <rbx, rbp, rsi, rdi, r12, r13, r14, r15>
    push    reg
    .pushreg reg
    endm
    sub     rsp, 0A8h
    .allocstack 0A8h
offset_now = 0
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movaps  [rsp + offset_now], reg
    .savexmm128 reg, offset_now
offset_now = offset_now + 10h
    endm
    .endprolog
    mov     own_stack, rsp
offset_now = XMM_PART
    for reg, <xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movups  reg, xmmword ptr [put + offset_now]
offset_now = offset_now + 10h
    endm
offset_now = 0
    for reg, <rax, rdx, rbx, rbp, rsi, rdi, r8, r9, r10, r11, r12, r13, r14, r15>
    mov     reg, qword ptr [put + offset_now]
offset_now = offset_now + 8
    endm
endm

end_of macro which
offset_now = 0
    for reg, <rax, rdx, rbx, rbp, rsi, rdi, r8, r9, r10, r11, r12, r13, r14, r15>
    mov     qword ptr [found + offset_now], reg
offset_now = offset_now + 8
    endm
offset_now = XMM_PART
    for reg, <xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movups  xmmword ptr [found + offset_now], reg
offset_now = offset_now + 10h
    endm
    mov     rcx, rsp
    sub     rcx, own_stack
    mov     qword ptr [found + MOVED], rcx
offset_now = 0
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movaps  reg, [rsp + offset_now]
offset_now = offset_now + 10h
    endm
    add     rsp, 0A8h
    for reg, <r15, r14, r13, r12, rdi, rsi, rbp, rbx>
    pop     reg
    endm
    ret
which endp
endm

public access_at, access_after, divide_at, divide_after, instruction_at, instruction_after, stack_at, stack_after

start_of fail_access
    mov     rcx, bad_address
access_at::
    mov     [rcx], rax
access_after::
end_of fail_access

start_of fail_divide
    xor     ecx, ecx
divide_at::
    div     ecx
divide_after::
end_of fail_divide

start_of fail_instruction
    xor     ecx, ecx
instruction_at::
    ud2
instruction_after::
end_of fail_instruction

start_of fail_stack
    xor     ecx, ecx
    mov     rsp, 1000h                  ; nothing is there
stack_at::
    div     ecx
stack_after::
end_of fail_stack

; Destroys what a function may destroy, as a handler can do.
destroy_volatile proc
    mov     rax, 0DEADDEADDEADDEADh
    for reg, <rcx, rdx, r8, r9, r10, r11>
    mov     reg, rax
    endm
    for reg, <xmm0, xmm1, xmm2, xmm3, xmm4, xmm5>
    movq    reg, rax
    punpcklqdq reg, reg
    endm
    ret
destroy_volatile endp

; void go_back(CONTEXT *context). Does not return. Destroys all registers first, so the program depends on "context".
go_back proc
    sub     rsp, 28h
    mov     rbx, rcx
    call    destroy_volatile
    for reg, <xmm6, xmm7, xmm8, xmm9, xmm10, xmm11, xmm12, xmm13, xmm14, xmm15>
    movaps  reg, xmm0
    endm
    for reg, <rbp, rsi, rdi, r12, r13, r14, r15>
    mov     reg, rax
    endm
    mov     rcx, rbx
    xor     edx, edx
    call    NtContinue
    int     3
go_back endp

end
