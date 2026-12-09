#ifdef __linux__
#define PREFIXED(name) name
#elif defined(__APPLE__)
#define PREFIXED(name) _##name
#endif

        .global PREFIXED(Lprintf)
        .extern PREFIXED(Bprintf)

        .global PREFIXED(Lfprintf)
        .extern PREFIXED(Bfprintf)

        .global PREFIXED(Lsprintf)
        .extern PREFIXED(Bsprintf)

        .global PREFIXED(Lfailure)
        .extern PREFIXED(Bfailure)

        .global PREFIXED(Lassert)
        .extern PREFIXED(Bassert)

        .text

#if defined(__x86_64__)

        .extern PREFIXED(__gc_stack_top)

# A wrapper pops the return address into %r14, unboxes the variadic arguments in place and calls the
# C function, which finds the same stack as if it were called directly by the Lama code: a return
# address, then the arguments after the 6th, in the frame of the caller. As every call from Lama code,
# the call keeps the stack 16-byte aligned. The C function preserves %r14 (callee-saved); the caller
# saves every register it needs.
#
# The collector scans the stack from __gc_stack_top + 8 up: a collection in the C function must not
# see the arguments on the stack, unboxed, as roots. So the wrapper points __gc_stack_top just below
# the first word above them for the time of the call; the C functions consume their arguments before
# they allocate.

# Points __gc_stack_top just below the first word above the arguments on the stack. Expects %rsp to
# point to the first of them (the return address popped) and the number of all the arguments in %r11;
# clobbers %rax and %r10.
.macro SET_GC_STACK_TOP
        leaq    -7*8(%rsp,%r11,8), %r10
        leaq    -8(%rsp), %rax
# at most 6 arguments: none on the stack
        cmpq    %rax, %r10
        cmovbq  %rax, %r10
        movq    PREFIXED(__gc_stack_top)@GOTPCREL(%rip), %rax
        movq    %r10, (%rax)
.endm

# Calls the C function func with the stack as the wrapper found it, its return address in %r14;
# resets __gc_stack_top and returns to the caller.
.macro CALL_AND_RETURN func
# no vector registers among the arguments of a variadic function
        xorl    %eax, %eax
        call    \func
        movq    PREFIXED(__gc_stack_top)@GOTPCREL(%rip), %r10
        movq    $0, (%r10)
        pushq   %r14
        ret
.endm

# Unboxes in place the \count words starting at address \words: every word with the lowest
# bit set (a boxed integer) is shifted right arithmetically. Clobbers \words, \count and r10.
# The macro has named parameters: otherwise the Darwin assembler treats $1 and $8 in its body as
# positional macro arguments.
.macro UNBOX_ARGS words, count
1:
        testq   \count, \count
        jle     3f

        decq    \count
        movq    (\words), %r10
        testq   $1, %r10
        jz      2f
# unbox value
        sarq    %r10
        movq    %r10, (\words)
2:
        addq    $8, \words
        jmp     1b
3:
.endm

PREFIXED(Lprintf):
# save return address
        popq    %r14
        SET_GC_STACK_TOP

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of all the arguments, as for any call; the variadic ones follow the format string
        subq    $1, %r11
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
        CALL_AND_RETURN PREFIXED(Bprintf)

PREFIXED(Lfprintf):
# save return address
        popq    %r14
        SET_GC_STACK_TOP

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        movq    %rsp, %rax
# rdi --- FILE*
# rsi --- format string
# r11 --- number of all the arguments, as for any call; the variadic ones follow the format string
        subq    $2, %r11
        UNBOX_ARGS %rax, %r11

        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
        CALL_AND_RETURN PREFIXED(Bfprintf)

PREFIXED(Lsprintf):
# save return address
        popq    %r14
        SET_GC_STACK_TOP

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of all the arguments, as for any call; the variadic ones follow the format string
        subq    $1, %r11
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
        CALL_AND_RETURN PREFIXED(Bsprintf)

PREFIXED(Lfailure):
# save return address
        popq    %r14
        SET_GC_STACK_TOP

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of all the arguments, as for any call; the variadic ones follow the format string
        subq    $1, %r11
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
        CALL_AND_RETURN PREFIXED(Bfailure)

PREFIXED(Lassert):
# save return address
        popq    %r14
        SET_GC_STACK_TOP

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        movq    %rsp, %rax
# rdi --- the condition
# rsi --- format string
# r11 --- number of all the arguments, as for any call; the variadic ones follow the format string
        subq    $2, %r11
        UNBOX_ARGS %rax, %r11

        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
        CALL_AND_RETURN PREFIXED(Bassert)

#elif defined(__i386__)

# The x86-32 code passes every argument on the stack (cdecl) and the number of all the arguments in
# %ecx, in a direct call as in a call of a closure. The variadic ones, after the fixed ones, are
# unboxed in place; then control passes to the C function, which finds the same stack: the return
# address, the fixed and the variadic arguments. Clobbers %eax, %ecx and %edx, which are
# caller-saved.
.macro UNBOX_STACK_ARGS fixed
        subl    $\fixed, %ecx
        leal    4+4*\fixed(%esp), %eax
1:
        testl   %ecx, %ecx
        jle     3f
        decl    %ecx
        movl    (%eax), %edx
        testl   $1, %edx
        jz      2f
# unbox value
        sarl    %edx
        movl    %edx, (%eax)
2:
        addl    $4, %eax
        jmp     1b
3:
.endm

# 4(%esp) --- format string
PREFIXED(Lprintf):
        UNBOX_STACK_ARGS 1
        jmp     PREFIXED(Bprintf)

# 4(%esp) --- FILE*, 8(%esp) --- format string
PREFIXED(Lfprintf):
        UNBOX_STACK_ARGS 2
        jmp     PREFIXED(Bfprintf)

# 4(%esp) --- format string
PREFIXED(Lsprintf):
        UNBOX_STACK_ARGS 1
        jmp     PREFIXED(Bsprintf)

# 4(%esp) --- format string
PREFIXED(Lfailure):
        UNBOX_STACK_ARGS 1
        jmp     PREFIXED(Bfailure)

# 4(%esp) --- the condition, 8(%esp) --- format string
PREFIXED(Lassert):
        UNBOX_STACK_ARGS 2
        jmp     PREFIXED(Bassert)

#else
#error "printf.S supports x86-64 and x86-32 only"
#endif
