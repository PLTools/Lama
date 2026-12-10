(* The process of a run of the compiler compiled to JavaScript.

   lamac.js is the driver of the compiler (Driver.ml) as a function of the global object, which runs
   it as Driver.exe runs: the driver reads its command line, its source file and its standard input,
   writes its standard output and standard error, and exits with its exit code. web/lama.js calls
   that function once for every run, with a global object which has the run as "lamaProcess":
   - argv: the command line, an array of strings, the name of the command first;
   - files: the files to create in js_of_ocaml's file system, an object of names and contents;
   - stdin: the standard input, a string;
   - write: a function of a file descriptor (1 or 2) and a string of bytes, called for the standard
     output and the standard error whenever their buffers are flushed, in the order of the program.
   The exit code is given to the function "quit" of the global object (js_of_ocaml's exit).

   This module, linked (-linkall) before the driver, which runs when it is initialised, sets up the
   process, and gives the run "fatal": a function of an exception that escapes the driver, which
   reports it as the OCaml runtime does. Without "lamaProcess" it does nothing *)

open Js_of_ocaml

external set_argv : string array -> unit = "caml_sys_modify_argv"

(* As the OCaml runtime reports an uncaught exception, after the output so far; the exit code is 2 *)
let fatal exn =
  flush_all ();
  prerr_string ("Fatal error: exception " ^ Printexc.to_string exn ^ "\n");
  flush stderr

let () =
  let run : _ Js.Optdef.t = Js.Unsafe.get Js.Unsafe.global "lamaProcess" in
  Js.Optdef.iter run (fun run ->
      set_argv (Array.map Js.to_string (Js.to_array (Js.Unsafe.get run "argv")));
      let files = Js.Unsafe.get run "files" in
      Array.iter
        (fun name ->
          Sys_js.create_file ~name:(Js.to_string name)
            ~content:(Js.to_string (Js.Unsafe.get files name)))
        (Js.to_array (Js.object_keys files));
      (* The filler gives the whole input at once, and then raises End_of_file, as input_line does
         at the end of a file: js_of_ocaml takes an empty string from a filler for the end of the
         file, but then reads from the descriptor itself, which a browser does not have. A last
         line without a newline gets one, which input_line (that of "read", the only reader of the
         input) does not tell from it *)
      let input =
        let s = Js.to_string (Js.Unsafe.get run "stdin") in
        ref (if s = "" || s.[String.length s - 1] = '\n' then s else s ^ "\n")
      in
      Sys_js.set_channel_filler stdin (fun () ->
          let s = !input in
          if s = "" then raise End_of_file;
          input := "";
          s);
      let write fd s =
        ignore (Js.Unsafe.fun_call (Js.Unsafe.get run "write") [| Js.Unsafe.inject fd; Js.Unsafe.inject (Js.bytestring s) |])
      in
      Sys_js.set_channel_flusher stdout (write 1);
      Sys_js.set_channel_flusher stderr (write 2);
      Js.Unsafe.set run "fatal" (Js.wrap_callback fatal))
