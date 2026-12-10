(* The system of the compiler compiled to JavaScript, which runs in a browser (or in Node.js) *)

(* The sandbox only interprets programs, and generates no native code: that of Linux, the target of
   the native compiler by default, is as good as any *)
let sysname () = "Linux"

(* the current directory of js_of_ocaml's file system *)
let getcwd = Sys.getcwd

(* one process at a time *)
let getpid () = 1

(* the compiler is not installed in a file system here: LAMA points at the interfaces that lamac.js
   carries (see ../dune) *)
let executable () = None
