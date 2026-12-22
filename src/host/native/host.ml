(* The operating system of the native compiler *)

let sysname () = (Posix_uname.uname ()).sysname
let getcwd = Unix.getcwd
let getpid = Unix.getpid

let executable () =
  match Unix.realpath Sys.executable_name with
  | exception Unix.Unix_error _ -> None
  | exe -> Some exe
