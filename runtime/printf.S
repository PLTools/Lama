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

        .text

#if defined(__x86_64__)

# Unboxes in place the \count words starting at address \words: every word with the lowest
# bit set (a boxed integer) is shifted right arithmetically. Clobbers \words, \count and r10.
# The macro has named parameters: otherwise the Darwin assembler treats $1 and $8 in its body as
# positional macro arguments.
.macro UNBOX_ARGS words, count
1:
        testq   \count, \count
        jz      3f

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

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of arguments except format string
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
# restore return address
        pushq   %r14
        jmp     PREFIXED(Bprintf)

PREFIXED(Lfprintf):
# save return address
        popq    %r14

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        movq    %rsp, %rax
# rdi --- FILE*
# rsi --- format string
# r11 --- number of arguments except format string
        UNBOX_ARGS %rax, %r11

        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
# restore return address
        pushq   %r14
        jmp     PREFIXED(Bfprintf)

PREFIXED(Lsprintf):
# save return address
        popq    %r14

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of arguments except format string
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
# restore return address
        pushq   %r14
        jmp     PREFIXED(Bsprintf)

PREFIXED(Lfailure):
# save return address
        popq    %r14

        pushq   %r9
        pushq   %r8
        pushq   %rcx
        pushq   %rdx
        pushq   %rsi
        movq    %rsp, %rax
# rdi --- format string
# r11 --- number of arguments except format string
        UNBOX_ARGS %rax, %r11

        popq    %rsi
        popq    %rdx
        popq    %rcx
        popq    %r8
        popq    %r9
# restore return address
        pushq   %r14
        jmp     PREFIXED(Bfailure)

#elif defined(__i386__)

# The x86-32 code passes every argument on the stack (cdecl) and the number of the variadic ones
# (those after the format string) in %ecx. They are unboxed in place; then control passes to the C
# function, which finds the same stack: the return address, the fixed and the variadic arguments.
# Clobbers %eax, %ecx and %edx, which are caller-saved.
.macro UNBOX_STACK_ARGS first
        leal    \first(%esp), %eax
1:
        testl   %ecx, %ecx
        jz      3f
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
        UNBOX_STACK_ARGS 8
        jmp     PREFIXED(Bprintf)

# 4(%esp) --- FILE*, 8(%esp) --- format string
PREFIXED(Lfprintf):
        UNBOX_STACK_ARGS 12
        jmp     PREFIXED(Bfprintf)

# 4(%esp) --- format string
PREFIXED(Lsprintf):
        UNBOX_STACK_ARGS 8
        jmp     PREFIXED(Bsprintf)

# 4(%esp) --- format string
PREFIXED(Lfailure):
        UNBOX_STACK_ARGS 8
        jmp     PREFIXED(Bfailure)

#else
#error "printf.S supports x86-64 and x86-32 only"
#endif
