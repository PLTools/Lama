open Options

let[@ocaml.warning "-32"] main =
  try
    let cmd = new options Sys.argv in
    cmd#greet;
    match
      try Language.run_parser cmd
      with Language.Semantic_error msg -> `Fail msg
    with
    | `Ok prog -> (
        cmd#dump_AST (snd prog);
        cmd#dump_source (snd prog);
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
                (* the program is checked as the compiler checks it, and its compile-time errors
                   are reported before it runs, not only when the interpreter evaluates the code at
                   fault (if ever) *)
                ignore (SM.compile cmd prog);
                Language.eval ~file prog)
              else SM.run ~file (SM.compile cmd prog)
            with Language.Lama_failure msg ->
              (* as the runtime reports it, after the output so far *)
              flush stdout;
              Printf.eprintf "*** FAILURE: %s\n" msg;
              exit 255))
    | `Fail er ->
        Printf.eprintf "Error: %s\n" er;
        exit 255
  with
  | Language.Semantic_error msg ->
      Printf.printf "Error: %s\n" msg;
      exit 255
  | Commandline_error msg ->
      Printf.printf "%s\n" msg;
      exit 255
