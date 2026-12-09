(* An error in the command line *)
exception Commandline_error of string

(* A failure of an external program that the driver runs: the assembler or the linker *)
exception Toolchain_error of string

type os_t = Linux | Darwin

let init_label = "Init"
(* the name of the initialization procedure of a unit: a quote in the name of the unit is a dollar
   sign there, as in the names of its definitions (see Language.run_parser) *)
let labeled_init s = init_label ^ String.map (function '\'' -> '$' | c -> c) s

(* The directory that an installation (dune install) puts the runtimes and the standard library in:
   <prefix>/share/Lama, with <prefix>/bin/lamac. It is found from the executable of the compiler
   that runs, with the symbolic links to it resolved, so that the installation can be moved and its
   lamac can be run through a symbolic link in another directory; None if there is no such directory
   (the compiler is not installed, as in the build tree) *)
let installation_runtime_path () =
  match Host.executable () with
  | None -> None
  | Some exe ->
      let prefix = Filename.dirname (Filename.dirname exe) in
      let path = Filename.concat (Filename.concat prefix "share") "Lama" in
      if Sys.file_exists path && Sys.is_directory path then Some path else None

class options args =
  let n = Array.length args in
  let dump_ast = 0b1 in
  let dump_sm = 0b010 in
  let dump_sml = 0b100 in
  (* Kakadu: binary masks are cool for C code, but for OCaml I don't see any reason to save memory like this *)
  (* DB: that's not to save memory, but to ease the check :^)                                                *)
  (* the directory of the runtime directories of the targets (x64, x32 and x32-legacy), unless the
     runtime directory is given with -runtime: the value of the environment variable LAMA, or else
     that of the installation. It is looked for only when the runtime directory is needed, which is
     not the case of -h and -v without a source file *)
  let generic_runtime_path =
    lazy
      (match Sys.getenv_opt "LAMA" with
       | Some s -> s
       | None -> (
           match installation_runtime_path () with
           | Some path -> path
           | None ->
               raise (Commandline_error "the runtime is not found: set LAMA or use -runtime")))
  in
  let host_os =
    match Host.sysname () with
    | "Darwin" -> Darwin
    | "Linux" -> Linux
    | _ -> failwith "Unsupported OS"
  in
  let help_string =
    "Lama compiler. (C) JetBrains Research, 2017-2024.\n"
    ^ "Usage: lamac <options> <input file>\n\n"
    ^ "When no options specified, builds the source file into executable.\n"
    ^ "Options:\n"
    ^ "  -c              --- compile into object file\n"
    ^ "  -o <file>       --- write executable into file <file>\n"
    ^ "  -I <path>       --- add <path> into unit search path list\n"
    ^ "  -i              --- interpret on a source-level interpreter\n"
    ^ "  -s              --- compile into stack machine code and interpret on the \
             stack machine interpreter\n"
    ^ "  -g              --- add debug information (DWARF) for a debugger\n"
    ^ "  -dp             --- dump AST (the output will be written into .html file)\n"
    ^ "  -ds             --- dump stack machine code (the output will be written \
             into .sm file; has no\n"
    ^ "                      effect if -i option is specified)\n"
    ^ "  -dsl            --- dump stack machine code with the span of the source of each \
             instruction (the output\n"
    ^ "                      will be written into .sml file; has no effect if -i option \
             is specified)\n"
    ^ "  -b              --- compile to a stack machine bytecode\n"
    ^ "  -64             --- set native compiler target to X86_64 (default)\n"
    ^ "  -32             --- set native compiler target to X86_32\n"
    ^ "  -m32-legacy     --- set native compiler target to X86_32 with the legacy runtime\n"
    ^ "  -runtime <path> --- set a path to runtime explicitly\n"
    ^ "  -v              --- show version\n"
    ^ "  -h              --- show this help\n"
  in
  object (self)
    val version = ref false
    val help = ref false
    val i = ref 1
    val infile = ref (None : string option)
    val outfile = ref (None : string option)
    val march = ref `AMD64
    val explicit_64 = ref false
    val legacy_x32_runtime = ref false
    val runtime_path = generic_runtime_path
    val explicit_runtime_path = ref None
    val paths = ref []
    val mode = ref (`Default : [ `Default | `Eval | `SM | `Compile | `BC ])
    val curdir = Host.getcwd ()
    val debug = ref false
    val target_os = host_os

    (* Workaround until Ostap starts to memoize properly *)
    val const = ref false

    (* end of the workaround *)
    val dump = ref 0

    initializer
      let set_debug () = debug := true in
      let rec loop () =
        match self#peek with
        | Some opt ->
            (match opt with
            (* Workaround until Ostap starts to memoize properly *)
            | "-w" -> self#set_workaround
            (* end of the workaround *)
            | "-c" -> self#set_mode `Compile
            | "-o" -> (
                match self#peek with
                | None ->
                    raise
                      (Commandline_error
                         "File name expected after '-o' specifier")
                | Some fname -> self#set_outfile fname)
            | "-I" -> (
                match self#peek with
                | None ->
                    raise
                      (Commandline_error "Path expected after '-I' specifier")
                | Some path -> self#add_include_path path)
            | "-64"      -> march := `AMD64; explicit_64 := true
            | "-32"      -> march := `X86_32
            | "-m32-legacy" -> march := `X86_32; legacy_x32_runtime := true
            | "-s"       -> self#set_mode `SM
            | "-b"       -> self#set_mode `BC
            | "-i"       -> self#set_mode `Eval
            | "-ds"      -> self#set_dump dump_sm
            | "-dsl"     -> self#set_dump dump_sml
            | "-dp"      -> self#set_dump dump_ast
            | "-h"       -> self#set_help
            | "-v"       -> self#set_version
            | "-runtime" ->
              (match self#peek with
               | None ->
                    raise
                      (Commandline_error "Path expected after '-runtime' specifier")
               | Some path -> self#set_runtime_path path
              )
            | "-g" -> set_debug ()
            | _ ->
                if opt.[0] = '-' then
                  raise
                    (Commandline_error
                       (Printf.sprintf "Invalid command line specifier ('%s')"
                          opt))
                else self#set_infile opt);
            loop ()
        | None -> ()
      in
      loop ();
      if !legacy_x32_runtime && !explicit_64 then
        raise (Commandline_error "Options '-m32-legacy' and '-64' are incompatible");
      (* the files the compiler writes are named after the source file without ".lama" (see
         basename), which is also the name of the unit *)
      match !infile with
      | Some name
        when not (Filename.check_suffix name ".lama")
             || Filename.basename name = ".lama" ->
          raise
            (Commandline_error
               (Printf.sprintf
                  "the name of the source file \"%s\" is not of the form <name>.lama" name))
      | _ -> ()

    (* Workaround until Ostap starts to memoize properly *)
    method is_workaround = !const
    method private set_workaround = const := true

    (* end of the workaround *)
    method private set_help = help := true
    method private set_version = version := true
    method private set_dump mask = dump := !dump lor mask

    method private set_infile name =
      match !infile with
      | None -> infile := Some name
      | Some name' ->
          raise
            (Commandline_error
               (Printf.sprintf "Input file ('%s') already specified" name'))

    method private set_outfile name =
      match !outfile with
      | None -> outfile := Some name
      | Some name' ->
          raise
            (Commandline_error
               (Printf.sprintf "Output file ('%s') already specified" name'))

    (* the paths are searched in the order they are given in, see get_search_path *)
    method private add_include_path path = paths := !paths @ [path]

    method private set_mode s =
      match !mode with
      | `Default -> mode := s
      | _ -> raise (Commandline_error "Extra compilation mode specifier")

    method private peek =
      let j = !i in
      if j < n then (
        incr i;
        Some args.(j))
      else None

    method private set_runtime_path path = explicit_runtime_path := Some path
          
    method march : [ `AMD64 | `X86_32 ] = !march

    (* the maximal integer of the code that the driver generates, that a literal can have: 31-bit
       in the native code of x86-32, 63-bit otherwise (the interpreters and the virtual machine run
       the same code whatever the target) *)
    method max_integer =
      match (!march, !mode) with
      | `X86_32, (`Default | `Compile) -> (1 lsl 30) - 1
      | _ -> max_int

    method is_legacy_x32_runtime = !legacy_x32_runtime
    method get_mode = !mode

    method get_output_file =
      match !outfile with
      | None -> self#basename
      | Some name -> name

    method get_absolute_infile =
      let f = self#get_infile in
      if Filename.is_relative f then Filename.concat curdir f else f

    method get_infile =
      match !infile with
      | None -> raise (Commandline_error "Input file not specified")
      | Some name -> name

    method get_help = !help
    (* the paths to search the unit name in, in this order: the first one that has it is taken (for
       its interface and for its object file alike). They are the paths given with -I, in the order
       of the options, then the runtime path (by default, also the path of the standard library),
       so that a unit of the program can have the name of one of the standard library. Std, the
       interface of the runtime, is taken from the runtime path only: it is the one of the runtime
       the program is linked with *)
    method get_search_path name =
      if name = "Std" then [ self#get_runtime_path ] else !paths @ [ self#get_runtime_path ]
    (* the runtime directory: the one given with -runtime, or else the subdirectory of the target in
       the directory of $LAMA or of the installation (see generic_runtime_path) *)
    method get_runtime_path =
      match !explicit_runtime_path with
      | None ->
        Lazy.force runtime_path
        ^ (match self#march with
          | `X86_32 -> if !legacy_x32_runtime then "/x32-legacy" else "/x32"
          | _ -> "/x64")
      | Some p -> p

    method basename =
      Filename.chop_suffix (Filename.basename self#get_infile) ".lama"

    (* the name of the top-level code in the stack machine code: that of a unit is exported to the
       units that import it, that of a program is the entry point main of the native code (see
       SM.main_name) *)
    method topname =
      match !mode with `Compile -> labeled_init self#basename | _ -> SM.main_name

    (* writes the file through a temporary one renamed into it: another compiler can read it at the
       same time (the interface of a unit, rewritten by -b after -c when the units are compiled in
       parallel) and must find the old contents or the new ones, not a part of them *)
    method dump_file ext contents =
      let name = Printf.sprintf "%s.%s" self#basename ext in
      let tmp = Printf.sprintf "%s.%d.tmp" name (Host.getpid ()) in
      try
        let outf = open_out tmp in
        Printf.fprintf outf "%s" contents;
        close_out outf;
        Sys.rename tmp name
      with Sys_error msg ->
        (* an error about the file, not about the temporary one *)
        (try Sys.remove tmp with Sys_error _ -> ());
        raise (Sys_error (Language.file_error_message ~file:tmp ~name msg))

    method dump_AST ast =
      if !dump land dump_ast > 0 then (
        let buf = Buffer.create 1024 in
        Buffer.add_string buf "<html>";
        Buffer.add_string buf
          (Printf.sprintf "<title> %s </title>" self#get_infile);
        Buffer.add_string buf "<body><li>";
        GT.html Language.Expr.t ast buf;
        Buffer.add_string buf "</li></body>";
        Buffer.add_string buf "</html>";
        self#dump_file "html" (Buffer.contents buf))

    (* sm: the stack machine code with the spans of the instructions (SM.compile_spans) *)
    method dump_SM sm =
      if !dump land dump_sm > 0 then self#dump_file "sm" (SM.show_prg (List.map fst sm));
      if !dump land dump_sml > 0 then self#dump_file "sml" (SM.show_prg_spans sm)

    (* prints the version (-v) and the help (-h) on stdout, and the warnings on stderr *)
    method greet =
      (match !outfile with
      | None -> ()
      | Some _ -> (
          match !mode with
          | `Default -> ()
          | _ -> Printf.eprintf "Output file option ignored in this mode.\n%!"));
      if !version then Printf.printf "%s\n" Version.version;
      if !help then Printf.printf "%s" help_string

    (* -h or -v without an input file: there is nothing to do after greet *)
    method only_greet = (!help || !version) && !infile = None

    method is_debug = !debug
    method target_os = target_os
  end
