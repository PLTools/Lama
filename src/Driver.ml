open Options

(* Every error that stops the compiler (an error in the program, in the command line, in reading or
   writing a file, or of the assembler or the linker) is reported here: "Error: <message>" on
   stderr, after the output so far, and exit code 255. An internal error, an exception that the
   compiler does not expect, which is a bug of the compiler and not an error of the program, is
   reported as "Internal compiler error: <exception>", with exit code 2 (as an uncaught exception of
   OCaml) *)
let error ?(internal = false) msg =
  flush stdout;
  Printf.eprintf "%s: %s\n%!" (if internal then "Internal compiler error" else "Error") msg;
  exit (if internal then 2 else 255)

(* A warning about the program (Language.report_warning), which is compiled all the same:
   "Warning: <message>" on stderr, after the output so far; the exit code is not changed *)
let warning msg =
  flush stdout;
  Printf.eprintf "Warning: %s\n%!" msg

let[@ocaml.warning "-32"] main =
  try
    let cmd = new options Sys.argv in
    cmd#greet;
    if cmd#only_greet then exit 0;
    (* the positions are given as in the errors *)
    Language.warning_handler :=
      (fun w -> warning (Language.error_message ~source:(Filename.basename cmd#get_infile) w));
    try
      let prog = Language.run_parser cmd in
      cmd#dump_AST (snd prog);
      match cmd#get_mode with
      | `Default | `Compile -> (
          match cmd#march with
          | `X86_32 -> X86_32.build cmd prog
          | `AMD64  -> ignore @@ X86_64.build cmd prog)
      | `BC ->
          SM.ByteCode.compile cmd (SM.compile cmd prog);
          (* the same interface as the native modes write: other units are compiled against it *)
          cmd#dump_file "i" (Language.Interface.gen prog)
      | _ -> (
          (* the program reads the standard input and writes the standard output as it runs *)
          let file = Filename.basename cmd#get_infile in
          try
            if cmd#get_mode = `Eval then (
              (* the program is checked as the compiler checks it, and its compile-time errors are
                 reported before it runs, not only when the interpreter evaluates the code at fault
                 (if ever) *)
              ignore (SM.compile cmd prog);
              Language.eval ~file ~arity:(SM.builtin_arity cmd) prog)
            else
              let p = SM.compile cmd prog in
              SM.run ~file ~arity:(SM.builtin_arity cmd) p
          with Language.Lama_failure msg ->
            (* as the runtime reports it, after the output so far *)
            flush stdout;
            Printf.eprintf "*** FAILURE: %s\n" msg;
            exit 255)
    with Language.Semantic_error e ->
      (* the positions in the source file are given with its base name, as in the run-time
         failures *)
      error (Language.error_message ~source:(Filename.basename cmd#get_infile) e)
  with
  | Commandline_error msg | Toolchain_error msg -> error msg
  (* the source file can not be read, or an output file can not be written *)
  | Sys_error msg -> error msg
  | Unix.Unix_error (e, f, arg) ->
      error (Printf.sprintf "%s: %s" (if arg = "" then f else arg) (Unix.error_message e))
  | e ->
      (* followed by where it was raised if OCAMLRUNPARAM=b asks for it, as OCaml does *)
      let backtrace = Printexc.get_backtrace () in
      error ~internal:true
        (Printexc.to_string e
        ^ if Printexc.backtrace_status () then "\n" ^ String.trim backtrace else "")
