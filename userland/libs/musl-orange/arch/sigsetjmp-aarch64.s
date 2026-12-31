// musl 1.2.5's src/signal/aarch64/sigsetjmp.s (MIT), with one change: musl
// goes to setjmp with "cbz x1,setjmp", which reaches 1 MiB. In a browser
// linked into one program setjmp can be tens of megabytes away, so this
// branches with "b", which the linker can extend to any distance.
.global sigsetjmp
.global __sigsetjmp
.type sigsetjmp,%function
.type __sigsetjmp,%function
sigsetjmp:
__sigsetjmp:
	cbnz x1,1f
	b setjmp
1:
	str x30,[x0,#176]
	str x19,[x0,#176+8+8]
	mov x19,x0

	bl setjmp

	mov w1,w0
	mov x0,x19
	ldr x30,[x0,#176]
	ldr x19,[x0,#176+8+8]

.hidden __sigsetjmp_tail
	b __sigsetjmp_tail
