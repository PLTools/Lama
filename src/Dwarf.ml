(* Debug information in the DWARF format (version 4) for the native code of X86_64.ml and X86_32.ml,
   written as directives of the assembler: GNU as on Linux, the assembler of clang on macOS. It is
   generated with the option -g.

   - The line table: the code gives the source lines with .loc directives (line), from which the
     assembler makes the section .debug_line.
   - The description of the unit (.debug_info): its functions by their source names (source_name),
     with the ranges of their code, their parameters and local variables, and the lexical blocks of
     their scopes, whose variables may share the slots of the frame; the global variables the unit
     defines. Every variable has the type lama_value, a word: a Lama value is a tagged word (an
     integer n is the word 2n+1, any other value a pointer into the heap), which the printers of
     gdb/.gdbinit decode.
   - The location of a variable is relative to the canonical frame address (CFA) of the call frame
     information, which the backends emit for every function. A variable whose register the code
     takes for something else over some ranges (an argument on x86-64, which is saved on the stack
     around a call) is described by a location list (.debug_loc) *)

open Options

type location =
  | Frame of int  (** in memory at the CFA + n *)
  | Register of int  (** in the register with this DWARF number *)
  | Based of int * int  (** in memory at the register r + n *)
  | Indirect of int * int  (** in memory at the word at the CFA + n, + m *)

(* Where a variable is in its scope: in one place, or in places that change over ranges of the code,
   [first, last) by their labels. The value is not available in a range with None and outside the
   ranges *)
type place = Fixed of location | Ranges of (string * string * location option) list
type variable = { name : string; place : place }

(* a lexical block: the code [first, last) by labels *)
type block = {
  first : string;
  last : string;
  variables : variable list;
  blocks : block list;
}

type func = {
  name : string;
  entry : string;  (** the label of its first instruction *)
  finish : string;  (** a label after its last instruction *)
  parameters : variable list;
  locals : variable list;
  inner : block list;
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

(* The tree of the local scopes of a function (SM.scope, the root first) as its local variables and
   lexical blocks: a scope without variables is no block, its inner scopes are in the outer one. The
   labels of a scope are named by label, the slot of a variable is at slot *)
let scopes ~label ~slot (scopes : SM.scope list) =
  let variables (s : SM.scope) =
    List.rev_map (fun (name, i) -> { name; place = Fixed (slot i) }) s.names
  in
  let rec blocks scopes = List.concat_map block scopes
  and block (s : SM.scope) =
    match variables s with
    | [] -> blocks (List.rev s.subs)
    | variables ->
        [ { first = label s.blab; last = label s.elab; variables; blocks = blocks (List.rev s.subs) } ]
  in
  match scopes with
  | [ root ] -> (variables root, blocks (List.rev root.subs))
  | _ -> ([], blocks scopes)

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

let sleb128 n =
  let rec go n acc =
    let b = n land 0x7f and n' = n asr 7 in
    if (n' = 0 && b land 0x40 = 0) || (n' = -1 && b land 0x40 <> 0) then List.rev (b :: acc)
    else go n' ((b lor 0x80) :: acc)
  in
  go n []

(* A location as a DWARF expression; the frame base of a function is its CFA *)
let expression = function
  | Frame n -> 0x91 :: sleb128 n (* DW_OP_fbreg *)
  | Register r -> if r < 32 then [ 0x50 + r ] else 0x90 :: uleb128 r (* DW_OP_reg<r>, DW_OP_regx *)
  | Based (r, n) -> (0x70 + r) :: sleb128 n (* DW_OP_breg<r> *)
  | Indirect (n, m) ->
      (0x91 :: sleb128 n) @ (0x06 :: 0x23 :: uleb128 m) (* DW_OP_fbreg, DW_OP_deref, DW_OP_plus_uconst *)

(* Tags, attributes, forms and other constants of DWARF *)
let tag_compile_unit = 0x11
let tag_subprogram = 0x2e
let tag_lexical_block = 0x0b
let tag_formal_parameter = 0x05
let tag_variable = 0x34
let tag_base_type = 0x24
let tag_typedef = 0x16
let at_location = 0x02
let at_name = 0x03
let at_byte_size = 0x0b
let at_stmt_list = 0x10
let at_low_pc = 0x11
let at_high_pc = 0x12
let at_language = 0x13
let at_producer = 0x25
let at_encoding = 0x3e
let at_frame_base = 0x40
let at_type = 0x49
let form_addr = 0x01
let form_data2 = 0x05
let form_string = 0x08
let form_data1 = 0x0b
let form_ref4 = 0x13
let form_sec_offset = 0x17
let form_exprloc = 0x18
let ate_signed = 0x05
let lang_c99 = 0x0c
let op_addr = 0x03
let op_call_frame_cfa = 0x9c

(* The abbreviations: code, tag, whether the entry has children, attributes and their forms *)
let abbrev_unit = 1
let abbrev_function = 2
let abbrev_block = 3
let abbrev_parameter = 4
let abbrev_parameter_list = 5
let abbrev_variable = 6
let abbrev_variable_list = 7
let abbrev_base_type = 8
let abbrev_typedef = 9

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
      true,
      [
        (at_name, form_string);
        (at_low_pc, form_addr);
        (at_high_pc, form_addr);
        (at_frame_base, form_exprloc);
      ] );
    (abbrev_block, tag_lexical_block, true, [ (at_low_pc, form_addr); (at_high_pc, form_addr) ]);
    ( abbrev_parameter,
      tag_formal_parameter,
      false,
      [ (at_name, form_string); (at_type, form_ref4); (at_location, form_exprloc) ] );
    ( abbrev_parameter_list,
      tag_formal_parameter,
      false,
      [ (at_name, form_string); (at_type, form_ref4); (at_location, form_sec_offset) ] );
    ( abbrev_variable,
      tag_variable,
      false,
      [ (at_name, form_string); (at_type, form_ref4); (at_location, form_exprloc) ] );
    ( abbrev_variable_list,
      tag_variable,
      false,
      [ (at_name, form_string); (at_type, form_ref4); (at_location, form_sec_offset) ] );
    ( abbrev_base_type,
      tag_base_type,
      false,
      [ (at_name, form_string); (at_encoding, form_data1); (at_byte_size, form_data1) ] );
    (abbrev_typedef, tag_typedef, false, [ (at_name, form_string); (at_type, form_ref4) ]);
  ]

(* The directives of the debug information of a unit, after its code: the source file source, the
   code [text_first, text_last) by labels, the functions and the global variables of the unit (their
   names and labels); quote makes a string literal of the assembler *)
let unit_directives ~os ~quote ~word_size ~source ~text_first ~text_last ~functions ~globals =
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
  let loc_start = local "debug_loc0" in
  let line_start = local "debug_line0" in
  let value_type = local "dwarf_value" in
  let word_type = local "dwarf_word" in
  let reference s = emit (Printf.sprintf "\t.long\t%s-%s" s info_start) in
  (* the location lists, made while the entries are written *)
  let lists = ref [] in
  let nlists = ref 0 in
  let location_list ranges =
    let l = local (Printf.sprintf "dwarf_loc%d" !nlists) in
    incr nlists;
    lists := (l, ranges) :: !lists;
    l
  in
  let exprloc e =
    bytes (uleb128 (List.length e));
    bytes e
  in
  let variable ~parameter { name; place } =
    match place with
    | Fixed loc ->
        bytes
          (uleb128 (if parameter then abbrev_parameter else abbrev_variable));
        string name;
        reference value_type;
        exprloc (expression loc)
    | Ranges ranges ->
        bytes
          (uleb128
             (if parameter then abbrev_parameter_list else abbrev_variable_list));
        string name;
        reference value_type;
        section_offset loc_start (location_list ranges)
  in
  let rec block { first; last; variables; blocks } =
    bytes (uleb128 abbrev_block);
    address first;
    address last;
    List.iter (variable ~parameter:false) variables;
    List.iter block blocks;
    bytes [ 0 ]
  in
  let func f =
    bytes (uleb128 abbrev_function);
    string f.name;
    address f.entry;
    address f.finish;
    exprloc [ op_call_frame_cfa ];
    List.iter (variable ~parameter:true) f.parameters;
    List.iter (variable ~parameter:false) f.locals;
    List.iter block f.inner;
    bytes [ 0 ]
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
  label word_type;
  bytes (uleb128 abbrev_base_type);
  string (if word_size = 8 then "long" else "int");
  bytes [ ate_signed; word_size ];
  label value_type;
  bytes (uleb128 abbrev_typedef);
  string "lama_value";
  reference word_type;
  List.iter
    (fun (name, label) ->
      bytes (uleb128 abbrev_variable);
      string name;
      reference value_type;
      bytes (uleb128 (1 + word_size) @ [ op_addr ]);
      address label)
    globals;
  List.iter func functions;
  bytes [ 0 ];
  label (local "debug_info_end");
  (* the location lists: a base address 0, then the ranges by their addresses *)
  section "debug_loc";
  label loc_start;
  List.iter
    (fun (l, ranges) ->
      label l;
      address "-1";
      address "0";
      List.iter
        (function
          | first, last, Some loc ->
              let e = expression loc in
              address first;
              address last;
              short (List.length e);
              bytes e
          | _, _, None -> ())
        ranges;
      address "0";
      address "0")
    (List.rev !lists);
  (* the line table, which the assembler makes from the line directives, starts the section *)
  section "debug_line";
  label line_start;
  Buffer.contents out
