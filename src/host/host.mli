(* What the compiler asks of the system it runs on *)

(* The name of the operating system, as uname gives it ("Linux", "Darwin"): that of the native code
   which the compiler generates *)
val sysname : unit -> string

(* The current directory; Unix.Unix_error if it can not be determined *)
val getcwd : unit -> string

(* The identifier of the process, which makes the names of temporary files unique *)
val getpid : unit -> int

(* The file of the executable that runs, with the symbolic links to it resolved; None if it can not
   be determined *)
val executable : unit -> string option
