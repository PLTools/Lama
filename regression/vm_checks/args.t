The options of the virtual machine come before the unit: the arguments after it are the program's,
also those that look like options.

  $ cat > args.lama <<EOF
  > printf ("%s\n", string (sysargs))
  > EOF
  $ ../../src/Driver.exe -runtime ../../runtime -I ../../runtime -b args.lama
  $ VM=../../virtual_machine/lama.exe
  $ $VM args.bc foo -d
  ["args.bc", "foo", "-d"]
  $ $VM args.bc -I x --help -- y
  ["args.bc", "-I", "x", "--help", "--", "y"]
  $ $VM -I . args.bc -d
  ["args.bc", "-d"]

"--" ends the options before the unit.

  $ $VM -I . -- args.bc -h
  ["args.bc", "-h"]
