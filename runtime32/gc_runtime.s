			.data
printf_format:		.string	"Stack root: %lx\n"
printf_format2:		.string	"BOT: %lx\n"
printf_format3:		.string	"TOP: %lx\n"
printf_format4:		.string	"EAX: %lx\n"
printf_format5:		.string	"LOL\n"
__gc_stack_bottom:	.long	0
__gc_stack_top:	        .long	0

			.globl	__pre_gc
			.globl	__post_gc
			.globl	__gc_init
			.globl	__gc_root_scan_stack
			.globl	__gc_stack_top
			.globl	__gc_stack_bottom
			.globl	Lprintf
			.globl	Lfprintf
			.globl	Lsprintf
			.globl	Lfailure
			.globl	Lassert
			.extern	init_pool
			.extern	gc_test_and_copy_root
			.text

__gc_init:
			.cfi_startproc
			movl	%ebp, __gc_stack_bottom
			addl	$4, __gc_stack_bottom
			call	__init
			ret
			.cfi_endproc

	// if __gc_stack_top is equal to 0
	// then set __gc_stack_top to %ebp
	// else return
	// The wrappers of the variadic functions below call __pre_gc and __post_gc from the code of
	// the program, so they have call frame information: a debugger finds the caller in every
	// instruction.
__pre_gc:
			.cfi_startproc
			pushl	%eax
			.cfi_adjust_cfa_offset 4
			movl	__gc_stack_top, %eax
			cmpl	$0, %eax
			jne	__pre_gc_2
			movl	%ebp, %eax
			// addl	$8, %eax
			movl	%eax, __gc_stack_top
__pre_gc_2:
			popl	%eax
			.cfi_adjust_cfa_offset -4
			ret
			.cfi_endproc

	// if __gc_stack_top has been set by the caller
	//   (i.e. it is equal to its %ebp)
	// then set __gc_stack_top to 0
	// else return
__post_gc:
			.cfi_startproc
			pushl	%eax
			.cfi_adjust_cfa_offset 4
			movl	__gc_stack_top, %eax
			cmpl	%eax, %ebp
			jnz	__post_gc2
			movl	$0, __gc_stack_top
__post_gc2:
			popl	%eax
			.cfi_adjust_cfa_offset -4
			ret
			.cfi_endproc
	
	// Scan stack for roots
	// strting from __gc_stack_top
	// till __gc_stack_bottom
	// It has call frame information, as __gc_init has: a debugger, and the backtrace of the handler
	// of SIGSEGV, find the frames of the collector and of the program below it.
__gc_root_scan_stack:
			.cfi_startproc
			pushl	%ebp
			.cfi_def_cfa_offset 8
			.cfi_offset %ebp, -8
			movl	%esp, %ebp
			.cfi_def_cfa_register %ebp
			pushl	%ebx
			.cfi_offset %ebx, -12
			pushl	%edx
			movl	__gc_stack_top, %eax
			jmp 	next

loop:
			movl	(%eax), %ebx

	// check that it is not a pointer to code section
	// i.e. the following is not true:
	// __executable_start <= (%eax) <= __etext
check11:	
			leal	__executable_start, %edx
			cmpl	%ebx, %edx
			jna	check12
			jmp	check21

check12:	
			leal	__etext, %edx
			cmpl	%ebx, %edx
			jnb	next

	// check that it is not a pointer into the program stack
	// i.e. the following is not true:
	// __gc_stack_bottom <= (%eax) <= __gc_stack_top
check21:	
			cmpl	%ebx, __gc_stack_top
			jna	check22
			jmp	loop2

check22:
			cmpl	%ebx, __gc_stack_bottom
			jnb	next

	// check if it a valid pointer
	// i.e. the lastest bit is set to zero
loop2:
			andl	$0x00000001, %ebx
			jnz     next
gc_run_t:
			pushl 	%eax
  			pushl	%eax
      			call	gc_test_and_copy_root
        		addl	$4, %esp
			popl	%eax

next:
			addl	$4, %eax
			cmpl	%eax, __gc_stack_bottom
			jne	loop
returnn:
			movl	$0, %eax
			popl	%edx
			popl	%ebx
			.cfi_restore %ebx
			movl	%ebp, %esp 
			popl	%ebp
			.cfi_def_cfa %esp, 4
			ret
			.cfi_endproc

	// The variadic functions of the runtime, printf (format, ...), fprintf (file, format, ...),
	// sprintf (format, ...), failure (format, ...) and assert (condition, format, ...), as in
	// runtime/printf.S: the code passes every argument on the stack and the number of all of them in
	// %ecx, in a direct call as in a call of a closure. A wrapper calls the C function with a copy of
	// the arguments in its frame, in which the integers among the variadic ones are untagged, so
	// that the C library reads them as C integers. The arguments as the code passed them stay as
	// they are: the collector, which may run in sprintf, scans them from __gc_stack_top, which the
	// wrapper points at its frame (__pre_gc), above the copy, for the time of the call (__post_gc
	// resets it). It does not untag them in place: the collector would take an untagged integer
	// for a pointer if it fell into the heap, and the words after the arguments are the caller's.
	// At least the fixed arguments are copied, as the C function reads them. The call frame
	// information tells a debugger where the frame of the caller is, as in runtime/printf.S.
	.macro	VARARGS fixed, func
	.type	L\func, @function
L\func:
			.cfi_startproc
			pushl	%ebp
			.cfi_def_cfa_offset 8
			.cfi_offset %ebp, -8
			movl	%esp, %ebp
			.cfi_def_cfa_register %ebp
			call	__pre_gc
			cmpl	$\fixed, %ecx
			jge	1f
			movl	$\fixed, %ecx
1:
			leal	0(,%ecx,4), %eax
			subl	%eax, %esp
			xorl	%edx, %edx
2:
			cmpl	%ecx, %edx
			jge	4f
			movl	8(%ebp,%edx,4), %eax
			cmpl	$\fixed, %edx
			jl	3f
			testl	$1, %eax
			jz	3f
			sarl	%eax
3:
			movl	%eax, (%esp,%edx,4)
			incl	%edx
			jmp	2b
4:
			call	B\func
			call	__post_gc
			leave
			.cfi_def_cfa %esp, 4
			ret
			.cfi_endproc
	.size	L\func, .-L\func
	.endm

	VARARGS	1, printf
	VARARGS	2, fprintf
	VARARGS	1, sprintf
	VARARGS	1, failure
	VARARGS	2, assert
