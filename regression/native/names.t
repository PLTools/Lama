The names of the functions that the compiler makes up start with "_", which no name in a program
can, and the labels in the code of a function are local to the assembler file: they are not the
names or the labels of the functions of the program (see ../test126.lama). The top-level code of a
program is main in the native code, its entry point, and _main in the stack machine code; the
function main of a unit, called from another unit, is a function as any other (here x86-64; see
names_linux.t for the VM and the x86-32 code):

  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -c NamesLib.lama
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -I . names_import.lama -o names_import
  $ ./names_import
  1005
  11
  42
  6
