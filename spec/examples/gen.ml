(* Run as `ocaml gen.ml` in spec/examples: writes the tests of the examples of the specification.

   An example is a complete program <name>.lama, which the specification shows, whole or in part,
   with \lamaexample (see ../lama-spec.tex).  It has its input in <name>.input if it reads, and its
   expected output in <name>.expected: what it writes on the standard output and the standard
   error, as a cram test shows it, followed by a line "[N]" if its exit code N is not 0.  An error
   of the compiler is an expected output as well, with the exit code 255.

   Every example runs in every mode of the compiler with the same expected output, in the tests
   <mode>/<name>.t: the source-level interpreter (-i, directory i), the stack machine (-s, sm),
   the virtual machine (-b, vm), x86-64 (x64), and x86-32 with the shared runtime (-32, x32) and
   with the legacy one (-m32-legacy, x32-legacy).  The virtual machine and x86-32 are tested on
   Linux only.  A mode which can not run an example is excluded below, with the reason.

   gen.ml checks the uses of \lamaexample in ../*.tex: each names an example, the lines it shows
   exist and the first and the last of each range are not blank, and every example is shown.

   `ocaml gen.ml -check` writes nothing, and fails if a file it would write differs from that in
   the directory: the test check.t runs it.  So after a change of an example or of its expected
   output, run `ocaml gen.ml` (`dune promote` would change the tests of the modes, not the
   expected output).

   To add an example: write <name>.lama (and <name>.input), show it with \lamaexample in the
   specification, write <name>.expected, run `ocaml gen.ml` and `dune test spec/examples`. *)

let interpreters = [ "i"; "sm" ]

(* The examples which a mode can not run, and why *)
let excluded =
  [ (* the interpreters do not support external declarations: such a declaration is a
       compile-time error there (Section 2.3) *)
    ([ "scope-external" ], interpreters);
    (* the interpreters have neither imports nor the functions of Std but read, write, length,
       string and compare: a syntax expression imports Ostap, and these examples call printf *)
    ( [ "syntax-omitted-value"; "syntax-patterns"; "syntax-postfix"; "syntax-sequence";
        "syntax-sum" ],
      interpreters );
    (* the examples of units of the standard library import them *)
    ([ "stdlib-fun-fix"; "stdlib-ostap-expr"; "stdlib-random-structure" ], interpreters) ]

let stdlib =
  [ "Array"; "Buffer"; "Collection"; "Data"; "Fun"; "Lazy"; "List"; "Matcher"; "Ostap"; "Queue";
    "Random"; "Ref"; "STM"; "Timer" ]

let sprintf = Printf.sprintf
let root = "../../.."
let driver = root ^ "/src/Driver.exe"

(* A mode: its directory, its description, and the command which runs an example in it, given
   the name of the example and the redirection of its input *)
type mode = {
  dir : string;
  title : string;
  linux_only : bool;
  deps : string list;
  run : string -> string -> string;
}

let units dir exts =
  List.concat_map (fun u -> List.map (fun e -> sprintf "%s/%s/%s.%s" root dir u e) exts) stdlib

let interpreter dir option title =
  { dir; title; linux_only = false;
    deps = [ driver; root ^ "/runtime/Std.i" ];
    run = (fun name input ->
      sprintf "%s -runtime %s/runtime -I %s/stdlib/x64 %s ../%s.lama%s"
        driver root root option name input) }

let native dir option runtime title ~linux_only =
  let stdlib = "stdlib/" ^ dir in
  { dir; title; linux_only;
    deps = [ driver; sprintf "%s/%s/runtime.a" root runtime; sprintf "%s/%s/Std.i" root runtime ]
           @ units stdlib [ "i"; "o" ];
    run = (fun name input ->
      sprintf "%s%s -runtime %s/%s -I %s/%s ../%s.lama -o %s && ./%s%s"
        driver (if option = "" then "" else " " ^ option) root runtime root stdlib name name name
        input) }

let modes =
  [ interpreter "i" "-i" "the source-level interpreter (-i)";
    interpreter "sm" "-s" "the stack machine (-s)";
    { dir = "vm"; title = "the virtual machine (-b)"; linux_only = true;
      deps = [ driver; root ^ "/runtime/Std.i"; root ^ "/virtual_machine/lama.exe" ]
             @ units "stdlib/x64" [ "i"; "bc" ];
      run = (fun name input ->
        sprintf "%s -runtime %s/runtime -I %s/stdlib/x64 -b ../%s.lama && \
                 %s/virtual_machine/lama.exe -I %s/stdlib/x64 %s.bc%s"
          driver root root name root root name input) };
    native "x64" "" "runtime" "x86-64" ~linux_only:false;
    native "x32" "-32" "runtime/x32" "x86-32 (-32)" ~linux_only:true;
    native "x32-legacy" "-m32-legacy" "runtime32" "x86-32 with the legacy runtime (-m32-legacy)"
      ~linux_only:true ]

let check = Array.length Sys.argv > 1 && Sys.argv.(1) = "-check"
let errors = ref 0
let error fmt = Printf.ksprintf (fun s -> incr errors; prerr_endline s) fmt
let read file = In_channel.with_open_bin file In_channel.input_all

let lines file =
  match List.rev (String.split_on_char '\n' (read file)) with
  | "" :: rest -> List.rev rest
  | all -> List.rev all

let files dir suffix =
  Sys.readdir dir |> Array.to_list |> List.sort compare
  |> List.filter_map (fun f ->
         if Filename.check_suffix f suffix then Some (Filename.chop_suffix f suffix) else None)

let examples = files "." ".lama"

(* The position of [s] in [l] from [i] *)
let rec find s l i =
  if i + String.length s > String.length l then None
  else if String.sub l i (String.length s) = s then Some i
  else find s l (i + 1)

(* The text up to [c] from [i] in [l], and the position after it *)
let upto c l i =
  match String.index_from_opt l i c with
  | Some e -> Some (String.sub l i (e - i), e + 1)
  | None -> None

(* The uses \lamaexample[options]{name} in ../*.tex, each on one line, as (file, line, options,
   name), but not the definition "\newcommand{\lamaexample}" *)
let uses =
  let uncomment l =
    let rec go i =
      if i >= String.length l then l
      else if l.[i] = '%' && (i = 0 || l.[i - 1] <> '\\') then String.sub l 0 i
      else go (i + 1)
    in
    go 0
  in
  let cs = "\\lamaexample" in
  let rec scan file n l from acc =
    match find cs l from with
    | None -> acc
    | Some i ->
        let j = i + String.length cs in
        let at k c = k < String.length l && l.[k] = c in
        let options, j =
          if at j '[' then Option.value (upto ']' l (j + 1)) ~default:("", String.length l)
          else ("", j)
        in
        if at j '{' then
          match upto '}' l (j + 1) with
          | Some (name, e) -> scan file n l e ((file, n, options, name) :: acc)
          | None -> error "%s:%d: \\lamaexample without its argument on the line" file n; acc
        else if options <> "" then (
          error "%s:%d: \\lamaexample without its argument on the line" file n;
          acc)
        else scan file n l j acc
  in
  files ".." ".tex"
  |> List.concat_map (fun f ->
         let file = "../" ^ f ^ ".tex" in
         List.mapi (fun i l -> (i + 1, uncomment l)) (lines file)
         |> List.fold_left (fun acc (n, l) -> scan file n l 0 acc) []
         |> List.rev)

(* The line ranges of the option "linerange=a-b" or "linerange={a-b,c-d}"; None if there is no
   such option, for the whole program *)
let ranges file n options =
  match find "linerange=" options 0 with
  | None -> None
  | Some i ->
      let i = i + String.length "linerange=" in
      let value =
        if i < String.length options && options.[i] = '{' then
          Option.fold ~none:"" ~some:fst (upto '}' options (i + 1))
        else
          Option.fold ~none:(String.sub options i (String.length options - i)) ~some:fst
            (upto ',' options i)
      in
      Some
        (String.split_on_char ',' value
        |> List.filter_map (fun r ->
               match List.map int_of_string_opt (String.split_on_char '-' (String.trim r)) with
               | [ Some a; Some b ] -> Some (a, b)
               | _ -> error "%s:%d: a line range \"%s\", not \"a-b\"" file n r; None))

let () =
  List.iter
    (fun (file, n, options, name) ->
      if not (List.mem name examples) then error "%s:%d: no example %s.lama" file n name
      else
        let text = Array.of_list (lines (name ^ ".lama")) in
        let count = Array.length text in
        let blank i = String.trim text.(i - 1) = "" in
        Option.iter
          (List.iter (fun (a, b) ->
               if a < 1 || b < a || b > count then
                 error "%s:%d: the lines %d-%d of %s.lama, which has %d lines" file n a b name count
               else if blank a || blank b then
                 error "%s:%d: the lines %d-%d of %s.lama start or end with a blank line"
                   file n a b name))
          (ranges file n options))
    uses;
  List.iter
    (fun name ->
      if not (List.exists (fun (_, _, _, n) -> n = name) uses) then
        error "%s.lama is not shown by \\lamaexample in ../*.tex" name)
    examples;
  List.iter
    (fun (names, _) ->
      List.iter
        (fun n -> if not (List.mem n examples) then error "gen.ml excludes %s, no example" n)
        names)
    excluded;
  List.iter
    (fun suffix ->
      List.iter
        (fun n -> if not (List.mem n examples) then error "%s%s belongs to no example" n suffix)
        (files "." suffix))
    [ ".input"; ".expected" ]

(* Writes a file, or checks that it is up to date *)
let output file contents =
  if check then (
    if not (Sys.file_exists file) then error "%s is missing: run `ocaml gen.ml`" file
    else if read file <> contents then error "%s is not up to date: run `ocaml gen.ml`" file)
  else Out_channel.with_open_bin file (fun ch -> output_string ch contents)

let () =
  List.iter
    (fun mode ->
      if not (check || Sys.file_exists mode.dir) then Sys.mkdir mode.dir 0o755;
      let names =
        List.filter
          (fun name ->
            not (List.exists (fun (ns, ms) -> List.mem name ns && List.mem mode.dir ms) excluded))
          examples
      in
      let dune = Buffer.create 1000 in
      let bprintf fmt = Printf.bprintf dune fmt in
      bprintf "; This file was generated by ../gen.ml: the examples of the specification in %s\n\n"
        mode.title;
      bprintf "(cram\n%s (deps\n%s))\n\n"
        (if mode.linux_only then " (enabled_if (= %{system} linux))\n" else "")
        (String.concat "\n" (List.map (fun d -> "  " ^ d) mode.deps));
      List.iter
        (fun name ->
          let input = Sys.file_exists (name ^ ".input") in
          bprintf "(cram (applies_to %s) (deps ../%s.lama%s))\n" name name
            (if input then sprintf " ../%s.input" name else "");
          let expected =
            if Sys.file_exists (name ^ ".expected") then lines (name ^ ".expected")
            else (error "%s.expected is missing" name; [])
          in
          output
            (sprintf "%s/%s.t" mode.dir name)
            (sprintf "The example %s.lama of the specification, in %s.\n\
                      Generated by ../gen.ml from ../%s.expected.\n\n  $ %s\n%s"
               name mode.title name
               (mode.run name (if input then sprintf " < ../%s.input" name else ""))
               (String.concat "" (List.map (fun l -> "  " ^ l ^ "\n") expected))))
        names;
      output (mode.dir ^ "/dune") (Buffer.contents dune);
      (* the tests of examples which are no more *)
      if Sys.file_exists mode.dir then
        List.iter
          (fun t ->
            if not (List.mem t names) then
              if check then error "%s/%s.t is the test of no example: run `ocaml gen.ml`" mode.dir t
              else Sys.remove (sprintf "%s/%s.t" mode.dir t))
          (files mode.dir ".t"))
    modes;
  if !errors > 0 then exit 1
