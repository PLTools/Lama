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
        | _ ->
            (* the lines of the input, which read takes as integers when the program calls it *)
            let rec read acc =
              try
                let r = input_line stdin in
                Printf.printf " > ";
                (* NOTE(Kakadu): This kind of ouput (leading >) will be in a conflict with dune's
                   integration tests machinery *)
                read (r :: acc)
              with End_of_file -> List.rev acc
            in
            let input = read [] in
            let print_output = List.iter (fun i -> Printf.printf "%d\n" i) in
            let file = Filename.basename cmd#get_infile in
            try
              print_output
                (if cmd#get_mode = `Eval then Language.eval ~file prog input
                 else SM.run ~file (SM.compile cmd prog) input)
            with Language.Lama_failure (msg, output) ->
              (* as the runtime reports it *)
              print_output output;
              flush stdout;
              Printf.eprintf "*** FAILURE: %s\n" msg;
              exit 255)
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
