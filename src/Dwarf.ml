(* Debug information in the DWARF format (version 4) for the native code of X86_64.ml and X86_32.ml,
   written as directives of the assembler: GNU as on Linux, the assembler of clang on macOS. It is
   generated with the option -g.

   - The line table: the code gives the source lines with .loc directives (line), from which the
     assembler makes the section .debug_line.
   - The description of the unit (.debug_info): its functions by their source names (source_name),
     with the ranges of their code *)

open Options

type func = {
  name : string;
  entry : string;  (** the label of its first instruction *)
  finish : string;  (** a label after its last instruction *)
}

(* The name of a function in the debug information, from its name in the stack machine code (see
   SM.main_name, SM.scoped, SM.lambda_name): a function defined in a local scope has its own name
   ("_f_3" is "f"), every lambda is "lambda", an infix operator is "infix <op>", as in the messages of
   the compiler. A quote in a name stays a dollar sign, as in the assembly code and in the names of
   the variables (in an expression of GDB a quote starts a quoted name) *)
let source_name f =
  (* Language.Subst gives the source name of an infix operator, but also turns a dollar sign into a
     quote *)
  let subst name = if String.contains name '$' then name else Language.Subst.subst name in
  let n = String.length f in
  let is_digit c = '0' <= c && c <= '9' in
  let scoped =
    (* "_" ^ name ^ "_" ^ k *)
    if n > 2 && f.[0] = '_' && is_digit f.[n - 1] then
      match String.rindex_opt f '_' with
      | Some i when i > 1 && i < n - 1 && String.for_all is_digit (String.sub f (i + 1) (n - i - 1))
        ->
          Some (String.sub f 1 (i - 1))
      | _ -> None
    else None
  in
  match scoped with
  | Some name -> subst name
  | None -> if String.length f > 7 && String.sub f 0 7 = "_lambda" then "lambda" else subst f

(* The line directive for a line of the source, the file 1 (see unit_directives) *)
let line n = Printf.sprintf "\t.loc\t1 %d 0" n

(* The directive which ends the prologue of a function, at the line n *)
let prologue_end n = Printf.sprintf "\t.loc\t1 %d 0 prologue_end" n

(* The directive that names the source file of the line table, before any line; quote makes a
   string literal of the assembler *)
let file_directive ~quote source = Printf.sprintf "\t.file\t1 %s" (quote source)

let uleb128 n =
  let rec go n acc =
    let b = n land 0x7f and n = n lsr 7 in
    if n = 0 then List.rev (b :: acc) else go n ((b lor 0x80) :: acc)
  in
  go n []

(* Tags, attributes, forms and other constants of DWARF *)
let tag_compile_unit = 0x11
let tag_subprogram = 0x2e
let at_name = 0x03
let at_stmt_list = 0x10
let at_low_pc = 0x11
let at_high_pc = 0x12
let at_language = 0x13
let at_producer = 0x25
let form_addr = 0x01
let form_data2 = 0x05
let form_string = 0x08
let form_sec_offset = 0x17
let lang_c99 = 0x0c

(* The abbreviations: code, tag, whether the entry has children, attributes and their forms *)
let abbrev_unit = 1
let abbrev_function = 2

let abbreviations =
  [
    ( abbrev_unit,
      tag_compile_unit,
      true,
      [
        (at_producer, form_string);
        (at_language, form_data2);
        (at_name, form_string);
        (at_low_pc, form_addr);
        (at_high_pc, form_addr);
        (at_stmt_list, form_sec_offset);
      ] );
    ( abbrev_function,
      tag_subprogram,
      false,
      [ (at_name, form_string); (at_low_pc, form_addr); (at_high_pc, form_addr) ] );
  ]

(* The directives of the debug information of a unit, after its code: the source file source, the
   code [text_first, text_last) by labels, the functions of the unit; quote makes a string literal of
   the assembler *)
let unit_directives ~os ~quote ~word_size ~source ~text_first ~text_last ~functions =
  let out = Buffer.create 4096 in
  let emit s =
    Buffer.add_string out s;
    Buffer.add_char out '\n'
  in
  (* the labels of the debug sections are local to the assembler file *)
  let local s = match os with Linux -> ".L" ^ s | Darwin -> "L" ^ s in
  let section name =
    emit
      (match os with
      | Linux -> Printf.sprintf "\t.section\t.%s,\"\",@progbits" name
      | Darwin -> Printf.sprintf "\t.section\t__DWARF,__%s,regular,debug" name)
  in
  let label s = emit (s ^ ":") in
  let bytes = function
    | [] -> ()
    | bs -> emit ("\t.byte\t" ^ String.concat ", " (List.map string_of_int bs))
  in
  let short n = emit (Printf.sprintf "\t.short\t%d" n) in
  let string s = emit (Printf.sprintf "\t.asciz\t%s" (quote s)) in
  let address s = emit (Printf.sprintf "\t%s\t%s" (if word_size = 8 then ".quad" else ".long") s) in
  (* an offset into a debug section, whose start has the label start: a relocation on Linux, where
     the linker joins the sections of the units; the offset in the object on macOS, whose linker
     leaves the debug information in the objects *)
  let section_offset start s =
    match os with
    | Linux -> emit (Printf.sprintf "\t.long\t%s" s)
    | Darwin -> emit (Printf.sprintf "\t.long\t%s-%s" s start)
  in
  let info_start = local "debug_info0" in
  let line_start = local "debug_line0" in
  let func f =
    bytes (uleb128 abbrev_function);
    string f.name;
    address f.entry;
    address f.finish
  in
  (* the abbreviations *)
  section "debug_abbrev";
  let abbrev_start = local "debug_abbrev0" in
  label abbrev_start;
  List.iter
    (fun (code, tag, children, attributes) ->
      bytes (uleb128 code @ uleb128 tag @ [ (if children then 1 else 0) ]);
      List.iter (fun (a, f) -> bytes (uleb128 a @ uleb128 f)) attributes;
      bytes [ 0; 0 ])
    abbreviations;
  bytes [ 0 ];
  (* the unit *)
  section "debug_info";
  label info_start;
  emit
    (Printf.sprintf "\t.long\t%s-%s" (local "debug_info_end") (local "debug_info_begin"));
  label (local "debug_info_begin");
  short 4;
  section_offset abbrev_start abbrev_start;
  bytes [ word_size ];
  bytes (uleb128 abbrev_unit);
  string "lamac";
  short lang_c99;
  string source;
  address text_first;
  address text_last;
  section_offset line_start line_start;
  List.iter func functions;
  bytes [ 0 ];
  label (local "debug_info_end");
  (* the line table, which the assembler makes from the line directives, starts the section *)
  section "debug_line";
  label line_start;
  Buffer.contents out
