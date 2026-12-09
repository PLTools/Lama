Run-time failures of the native code (Linux; the tools of binutils). Every function has call frame
information (CFI), with which a debugger and the runtime find the frames of the callers. The tests
with GDB are in debug_gdb_linux.t.

A segmentation fault: the handler of SIGSEGV of the runtime prints a backtrace, which goes through
the frames of the Lama functions to main (here the signal comes from another process, while the
program waits for it in a function of the runtime; the frames in the program have no names, as the
backtrace shows only exported ones, "./segv(+0x1234) [...]" or "./segv[0x8049123]"):

  $ cat > segv.lama <<'EOF'
  > fun g (x) { system ("kill -SEGV $PPID"); x }
  > fun f (x) { g (x) + 1 }
  > f (0)
  > EOF
  $ ulimit -c 0
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime segv.lama -o segv
  $ sh -c './segv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ test $(grep -c '^\./segv[[(]' err) -ge 5 && echo "5 frames in the program or more"
  5 frames in the program or more
  $ ../../src/Driver.exe -32 -runtime ../../runtime/x32 -I ../../runtime/x32 segv.lama -o segv
  $ sh -c './segv 2> err' 2> /dev/null; echo $?
  139
  $ head -1 err
  Segmentation fault in a Lama program, backtrace:
  $ test $(grep -c '^\./segv[[(]' err) -ge 5 && echo "5 frames in the program or more"
  5 frames in the program or more
