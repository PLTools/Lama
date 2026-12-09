(* The stack machine code of a program, for the tab "Stack machine code" of the page.

   A run of lamac.js (see Sandbox_process.ml) whose "lamaProcess" has task "sm" compiles its source
   file into the stack machine code, as "lamac -s" does before it runs the program, and does not run
   it: this module, linked (-linkall) after Sandbox_process and before the driver, does it when it is
   initialised, and exits, so that the driver does not run. The code is SM.compile_spans, each
   instruction with the span of the innermost expression which it is compiled from (as "lamac -dsl"
   dumps it). The run gets it as "sm":
   - declarations: the declarations of the names (IMPORT, PUBLIC, EXTERN);
   - functions: the functions in their order, each {name, source, instructions}: the name in the
     code ("_main", "_lambda0", "_f_3"), and as the source names it ("f", "infix +++");
   where an instruction is {index, text, span}: its number in the whole code (from 0), its text (that
   of "lamac -ds") and its span [line, column, line, column] (the end just after the last token), or
   null. The warnings and an error are written to the standard error, and the exit code is that of
   the driver: 0, 255 after an error in the program, 2 after an internal error *)

open Js_of_ocaml

(* the messages as the driver (src/Driver.ml) writes them *)
let warning msg = Printf.eprintf "Warning: %s\n%!" msg

let error ?(internal = false) msg =
  Printf.eprintf "%s: %s\n%!" (if internal then "Internal compiler error" else "Error") msg;
  if internal then 2 else 255

let instruction index (i, span) =
  Js.Unsafe.obj
    [|
      ("index", Js.Unsafe.inject index);
      ("text", Js.Unsafe.inject (Js.string (SM.show_insn i)));
      ( "span",
        match span with
        | None -> Js.Unsafe.inject Js.null
        | Some ((l, c), (l', c')) -> Js.Unsafe.inject (Js.array [| l; c; l'; c' |]) );
    |]

(* The code in groups: the declarations, then the functions, each from its label and BEGIN *)
let groups code =
  let code = Array.of_list code in
  let n = Array.length code in
  let declarations = ref [] and functions = ref [] and current = ref None in
  let close () =
    Option.iter (fun (name, is) -> functions := (name, List.rev is) :: !functions) !current
  in
  for k = 0 to n - 1 do
    let i = instruction k code.(k) in
    match fst code.(k) with
    | SM.IMPORT _ | SM.PUBLIC _ | SM.EXTERN _ -> declarations := i :: !declarations
    | SM.LABEL f when k + 1 < n && (match fst code.(k + 1) with SM.BEGIN (g, _, _, _, _, _) -> f = g | _ -> false) ->
        close ();
        current := Some (f, [ i ])
    | _ -> (
        match !current with
        | Some (f, is) -> current := Some (f, i :: is)
        | None -> current := Some ("", [ i ]))
  done;
  close ();
  let functions =
    List.rev_map
      (fun (name, is) ->
        Js.Unsafe.obj
          [|
            ("name", Js.Unsafe.inject (Js.string name));
            ("source", Js.Unsafe.inject (Js.string (Language.Subst.subst name)));
            ("instructions", Js.Unsafe.inject (Js.array (Array.of_list is)));
          |])
      !functions
  in
  Js.Unsafe.obj
    [|
      ("declarations", Js.Unsafe.inject (Js.array (Array.of_list (List.rev !declarations))));
      ("functions", Js.Unsafe.inject (Js.array (Array.of_list functions)));
    |]

(* compiles the program as the driver does, and gives the code to the run; the exit code *)
let compile run =
  try
    let cmd = new Options.options Sys.argv in
    let source = Filename.basename cmd#get_infile in
    Language.warning_handler := (fun w -> warning (Language.error_message ~source w));
    try
      let prog = Language.run_parser cmd in
      Js.Unsafe.set run "sm" (groups (SM.compile_spans cmd prog));
      0
    with Language.Semantic_error e -> error (Language.error_message ~source e)
  with
  | Options.Commandline_error msg | Sys_error msg -> error msg
  | e -> error ~internal:true (Printexc.to_string e)

let () =
  let run : _ Js.Optdef.t = Js.Unsafe.get Js.Unsafe.global "lamaProcess" in
  Js.Optdef.iter run (fun run ->
      let task : Js.js_string Js.t Js.Optdef.t = Js.Unsafe.get run "task" in
      Js.Optdef.iter task (fun task -> if Js.to_string task = "sm" then exit (compile run)))
