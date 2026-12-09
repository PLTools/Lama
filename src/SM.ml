open GT
open Language

(* The type for patters *)
type patt = StrCmp | String | Array | Sexp | Boxed | UnBoxed | Closure
[@@deriving gt ~options:{ show; enum }]

(* The type for local scopes tree, for the debug information: a scope spans the code between its
   labels (SLABEL blab and SLABEL elab), names its local variables with their slots in the frame, and
   contains the scopes subs. The scope of a function (the top-level code included) is the root of its
   tree, and names the variables of the enclosing functions it captures, with their indices in its
   closure (captured; [] in the other scopes) *)
type scope = {
  blab : string;
  elab : string;
  names : (string * int) list;
  captured : (string * int) list;
  subs : scope list;
}
[@@deriving gt ~options:{ show }]

(* The names of the functions that the compiler invents start with "_", which no name in a program
   can (an identifier starts with a letter), so that they never clash with the names of the program:
   - main_name, the top-level code of a program; the native code names it main, the entry point;
   - "_<f>_<k>", a function f defined in a local scope, k being the number of the scope, unique in
     the unit: functions of different scopes may have the same name; the messages name it f, as in
     the source (Subst);
   - "_lambda<n>", the lambda number n in the unit; with no "_" before the number, so that it is
     not the name of a function "lambda" of the local scope number n; the messages name it lambda,
     as the debug information does.
   The top-level code of a unit is "Init<unit>" (see Options.topname), exported to the other units:
   a name in a program, which starts with a lowercase letter, can not be that either *)
let main_name = "_main"
let scoped i s =
  let name = "_" ^ s ^ "_" ^ string_of_int i in
  Subst.attach name (Subst.subst s);
  name
let lambda_name n =
  let name = "_lambda" ^ string_of_int n in
  Subst.attach name "lambda";
  name
let show_scope = show scope

(* The type for the stack machine instructions *)
type insn =
  (* binary operator                           *)
  | BINOP of string
  (* put a constant on the stack               *)
  | CONST of int
  (* put a string on the stack                 *)
  | STRING of string
  (* create an S-expression                    *)
  | SEXP of string * int
  (* load a variable to the stack              *)
  | LD of Value.designation
  (* load a variable address to the stack      *)
  | LDA of Value.designation
  (* store a value into a variable             *)
  | ST of Value.designation
  (* store a value into a reference            *)
  | STI
  (* store a value into array/sexp/string      *)
  | STA
  (* takes an element of array/string/sexp     *)
  | ELEM
  (* a label                                   *)
  | LABEL of string
  (* a forwarded label                         *)
  | FLABEL of string
  (* a scope label                             *)
  | SLABEL of string
  (* unconditional jump                        *)
  | JMP of string
  (* conditional jump                          *)
  | CJMP of string * string
  (* begins procedure definition               *)
  | BEGIN of
      string * int * int * Value.designation list * string list * scope list
  (* end procedure definition                  *)
  | END
  (* create a closure                          *)
  | CLOSURE of string * Value.designation list
  (* proto closure                             *)
  | PROTO of string * string
  (* proto closure to a possible constant      *)
  | PPROTO of string * string
  (* proto call                                *)
  | PCALLC of int * bool
  (* calls a closure                           *)
  | CALLC of int * bool
  (* calls a function/procedure                *)
  | CALL of string * int * bool
  (* returns from a function                   *)
  | RET
  (* drops the top element off                 *)
  | DROP
  (* duplicates the top element                *)
  | DUP
  (* swaps two top elements                    *)
  | SWAP
  (* checks the tag and arity of S-expression  *)
  | TAG of string * int
  (* checks the tag and size of array          *)
  | ARRAY of int
  (* checks various patterns                   *)
  | PATT of patt
  (* match failure (location, leave a value    *)
  | FAIL of Loc.t * bool
  (* external definition (name, is_function)   *)
  | EXTERN of string * bool
  (* public   definition (name, is_function)   *)
  | PUBLIC of string * bool
  (* import clause                             *)
  | IMPORT of string
  (* line info                                 *)
  | LINE of int
[@@deriving gt ~options:{ show }]

(* The type for the stack machine program *)
type prg = insn list [@@deriving gt ~options:{ show }]

(* The variadic functions of the standard library, which the runtime implements (runtime/printf.S,
   virtual_machine/ffi.c), with the number of the arguments they take before the variadic ones *)
let vararg_functions =
  [ ("printf", 1); ("fprintf", 2); ("sprintf", 1); ("failure", 1); ("assert", 2) ]

(* The numbers of the arguments of the functions of the runtime, by their names: exactly the number
   its interface (Std.i) gives, or at least the number of the arguments before the variadic ones of a
   variadic function. A function of the runtime has no prologue that checks the number of the
   arguments of a call, as a function of Lama has: a closure of one is made with an entry that checks
   it (see X86_64.closure_stubs; the VM has its own, op_ffi_closure_call) *)
let runtime_arities cmd =
  List.filter_map
    (function
      | `Fun (name, Some n) -> Some (name, `Exactly n)
      | `Fun (name, None) ->
          Option.map (fun n -> (name, `At_least n)) (List.assoc_opt name vararg_functions)
      | _ -> None)
    (snd (Interface.find "Std" (cmd#get_search_path "Std")))

(* The numbers of the arguments of the builtins of the interpreters (Language.Builtin.call), as the
   interface of the runtime gives them, as for the functions of the runtime in the compiled program.
   The interface has to give the number for each of them (but for those that only the compiler calls,
   whose names start with "."): the interpreters need it to call the builtins *)
let builtin_arity cmd =
  let arities = runtime_arities cmd in
  let arity f =
    match List.assoc_opt f arities with Some (`Exactly n) -> Some n | _ -> None
  in
  List.iter
    (fun f ->
      if f.[0] <> '.' && arity f = None then
        report_error
          (Printf.sprintf
             "the interface of the runtime \"%s\" gives no number of arguments of \"%s\", which the interpreters need"
             (Filename.concat
                (fst (Interface.find "Std" (cmd#get_search_path "Std")))
                "Std.i")
             (Subst.subst f)))
    Builtin.list;
  arity

module ByteCode = struct
  module M = Map.Make (String)
  module S = Set.Make (String)

  module StringTab = struct
    type t = { mutable smap : int M.t; buffer : Buffer.t; mutable index : int }

    let create () = { smap = M.empty; buffer = Buffer.create 255; index = 0 }

    let add st s =
      try
        let i = M.find s st.smap in
        i
      with Not_found ->
        let i = st.index in
        Buffer.add_string st.buffer s;
        Buffer.add_char st.buffer (Char.chr 0);
        st.smap <- M.add s i st.smap;
        st.index <- st.index + String.length s + 1;
        i
  end

  exception Found of int

  let opnum =
    let optab =
      [ "+"; "-"; "*"; "/"; "%"; "<"; "<="; ">"; ">="; "=="; "!="; "&&"; "!!" ]
    in
    fun s ->
      try
        ignore
        @@ List.fold_left
             (fun i op -> if s = op then raise (Found i) else i + 1)
             1 optab;
        failwith (Printf.sprintf "ERROR: undefined binary operator '%s'" s)
      with Found i -> i

  (* Below are the the numbers of occurrencies of SM instructions for the stdlib+lama compiler itself

     7328 SLABEL
     5351 CALL
     5321 DROP
     4437 LABEL
     4331 LD
     4213 DUP
     3979 EXTERN
     3525 CONST
     2503 LINE
     2281 JMP
     1400 ST
     1122 CJMP
      922 END
      922 BEGIN
      790 SEXP
      770 CLOSURE
      519 TAG
      493 STRING
      354 FAIL
      349 CALLC
      339 BINOP
      289 ARRAY
      270 PUBLIC
       87 PATT
       39 STA
       16 FLABEL
  *)

  (* Public symbol flags *)
  let pub_flag_function = 0
  let pub_flag_global = 1
  let magic = "LaMa"
  let format_version = 1

  let compile cmd insns =
    let code = Buffer.create 256 in
    let st = StringTab.create () in
    let lmap = Hashtbl.create 32 in
    let pubs = Stdlib.ref [] in
    let imports = Stdlib.ref [] in
    let globals = Hashtbl.create 16 in
    let extern_globals = Stdlib.ref S.empty in
    let extern_funcs = Stdlib.ref S.empty in
    let fixups = Stdlib.ref [] in
    let func_fixups = Stdlib.ref [] in
    let add_lab l = Hashtbl.replace lmap l (Buffer.length code) in
    let add_global name =
      try Hashtbl.find globals name
      with Not_found ->
        let i = Hashtbl.length globals in
        Hashtbl.add globals name i;
        i
    in
    let add_extern name is_fun =
      if is_fun then
        extern_funcs := S.add name !extern_funcs
      else
        extern_globals := S.add name !extern_globals
    in
    let add_public name is_fun =
      let flag = if is_fun then pub_flag_function else pub_flag_global in
      pubs := (name, flag) :: !pubs
    in
    let add_import l = imports := l :: !imports in
    let add_fixup l = fixups := (Buffer.length code, l) :: !fixups in
    (* a reference to the function l: of the unit, or else external; or external anyway *)
    let add_func_fixup ?(extern = false) l =
      func_fixups := (Buffer.length code, l, extern) :: !func_fixups
    in
    let add_bytes buffer = 
      List.iter (fun x -> Buffer.add_uint8 buffer x) 
    in
    let add_ints buffer =
      List.iter (fun x -> Buffer.add_int32_le buffer @@ Int32.of_int x)
    in
    let add_code_bytes = add_bytes code in
    let add_code_ints = add_ints code in
    (* the strings are already in their final form, see Language.unescape_string *)
    let add_strings =
      List.iter (fun x -> add_code_ints [ StringTab.add st x ])
    in
    let add_designations n =
      let b x = match n with None -> x | Some b -> (b * 16) + x in
      List.iter (function
        | Value.Global s ->
            if S.mem s !extern_globals then begin
              let str_off = StringTab.add st s in
              add_code_bytes [ b 0 ];
              add_code_ints [ -str_off - 1 ]
            end else begin
              let i = add_global s in
              add_code_bytes [ b 0 ];
              add_code_ints [ i ]
            end
        | Value.Local n ->
            add_code_bytes [ b 1 ];
            add_code_ints [ n ]
        | Value.Arg n ->
            add_code_bytes [ b 2 ];
            add_code_ints [ n ]
        | Value.Access n ->
            add_code_bytes [ b 3 ];
            add_code_ints [ n ]
        | _ ->
            failwith
              (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))
    in
    let insn_code = function
      (* 0x0s                 *)
      | BINOP s -> add_code_bytes [ opnum s ]
      (* 0x10 n:32            *)
      | CONST n when Int32.(to_int min_int) <= n && n <= Int32.(to_int max_int) ->
          add_code_bytes [ (1 * 16) + 0 ];
          add_code_ints [ n ]
      (* 0x1C n:64            *)
      | CONST n ->
          add_code_bytes [ (1 * 16) + 12 ];
          Buffer.add_int64_le code (Int64.of_int n)
      (* 0x11 s:32            *)
      | STRING s ->
          add_code_bytes [ (1 * 16) + 1 ];
          add_strings [ s ]
      (* 0x12 s:32 n:32       *)
      | SEXP (s, n) ->
          add_code_bytes [ (1 * 16) + 2 ];
          add_strings [ s ];
          add_code_ints [ n ]
      (* 0x13                 *)
      | STI -> add_code_bytes [ (1 * 16) + 3 ]
      (* 0x14                 *)
      | STA -> add_code_bytes [ (1 * 16) + 4 ]
      | LABEL s | FLABEL s | SLABEL s -> add_lab s
      (* 0x15 l:32            *)
      | JMP s ->
          add_code_bytes [ (1 * 16) + 5 ];
          add_fixup s;
          add_code_ints [ 0 ]
      (* 0x16                 *)
      | END -> add_code_bytes [ (1 * 16) + 6 ]
      (* 0x17                 *)
      | RET -> add_code_bytes [ (1 * 16) + 7 ]
      (* 0x18                 *)
      | DROP -> add_code_bytes [ (1 * 16) + 8 ]
      (* 0x19                 *)
      | DUP -> add_code_bytes [ (1 * 16) + 9 ]
      (* 0x1a                 *)
      | SWAP -> add_code_bytes [ (1 * 16) + 10 ]
      (* 0x1b                 *)
      | ELEM -> add_code_bytes [ (1 * 16) + 11 ]
      (* 0x2d n:32            *)
      | LD d -> add_designations (Some 2) [ d ]
      (* 0x3d n:32            *)
      | LDA d -> add_designations (Some 3) [ d ]
      (* 0x4d n:32            *)
      | ST d -> add_designations (Some 4) [ d ]
      (* 0x50 l:32            *)
      | CJMP ("z", s) ->
          add_code_bytes [ (5 * 16) + 0 ];
          add_fixup s;
          add_code_ints [ 0 ]
      (* 0x51 l:32            *)
      | CJMP ("nz", s) ->
          add_code_bytes [ (5 * 16) + 1 ];
          add_fixup s;
          add_code_ints [ 0 ]
      (* 0x74                 *)
      | CALL (".array", n, _) ->
          add_code_bytes [ (7 * 16) + 4 ];
          add_code_ints [ n ]
      (* 0x56 l:32 n:32       *)
      | CALL (".compare", n, _) ->
          (* the comparison of "=": the function compare of the runtime, by its name, external even
             if the unit has a function of this name *)
          add_code_bytes [ (5 * 16) + 6 ];
          add_func_fixup ~extern:true "compare";
          add_code_ints [ 0; n ]
      (* 0x52 n:32 n:32       *)
      | BEGIN (_, a, l, [], _, _) ->
          add_code_bytes [ (5 * 16) + 2 ];
          add_code_ints [ a; l ] (* with no closure *)
      (* 0x53 n:32 n:32 n:32  *)
      | BEGIN (_, a, l, ds, _, _) ->
          add_code_bytes [ (5 * 16) + 3 ];
          add_code_ints [ a; l; List.length ds ] (* with a closure  *)
      (* 0x54 l:32 n:32 d*:32 *)
      | CLOSURE (s, ds) ->
          add_code_bytes [ (5 * 16) + 4 ];
          (* a closure of a function of the runtime refers to it by its name: the VM gives it an
             entry that checks the number of the arguments *)
          add_func_fixup s;
          add_code_ints [ 0; List.length ds ];
          add_designations None ds
      (* 0x55 n:32            *)
      | CALLC (n, _) ->
          add_code_bytes [ (5 * 16) + 5 ];
          add_code_ints [ n ]
      (* 0x56 l:32 n:32       *)
      | CALL (fn, n, _) ->
          add_code_bytes [ (5 * 16) + 6 ];
          add_func_fixup fn;
          add_code_ints [ 0; n ]
      (* 0x57 s:32 n:32       *)
      | TAG (s, n) ->
          add_code_bytes [ (5 * 16) + 7 ];
          add_strings [ s ];
          add_code_ints [ n ]
      (* 0x58 n:32            *)
      | ARRAY n ->
          add_code_bytes [ (5 * 16) + 8 ];
          add_code_ints [ n ]
      (* 0x59 n:32 n:32       *)
      | FAIL ((l, c), false) ->
          add_code_bytes [ (5 * 16) + 9 ];
          add_code_ints [ l; c ]
      (* 0x5a n:32 n:32       *)
      | FAIL ((l, c), true) ->
          add_code_bytes [ (5 * 16) + 10 ];
          add_code_ints [ l; c ]
      (* 0x5b n:32            *)
      | LINE n ->
          add_code_bytes [ (5 * 16) + 11 ];
          add_code_ints [ n ]
      (* 0x6p                 *)
      | PATT p -> add_code_bytes [ (6 * 16) + enum patt p ]
      | EXTERN (name, is_fun) -> add_extern name is_fun
      | PUBLIC (name, is_fun) -> add_public name is_fun
      | IMPORT s -> add_import s
      | _ ->
          failwith
            (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
    in
    List.iter insn_code insns;
    add_code_bytes [ 255 ];
    let code = Buffer.to_bytes code in
    List.iter
      (fun (addr_ofs, l, extern) ->
        let resolved_addr =
          match if extern then None else Hashtbl.find_opt lmap l with
          | Some addr -> addr
          | None when extern || S.mem l !extern_funcs ->
              (* External function: use negative string offset *)
              let str_off = StringTab.add st l in
              -(str_off + 1)
          | None -> failwith (Printf.sprintf "ERROR: undefined function '%s'" l)
        in
        Bytes.set_int32_le code addr_ofs (Int32.of_int resolved_addr))
      !func_fixups;
    List.iter
      (fun (ofs, l) ->
        Bytes.set_int32_le code ofs
          (Int32.of_int
          @@
          try Hashtbl.find lmap l
          with Not_found ->
            failwith (Printf.sprintf "ERROR: undefined label '%s'" l)))
      !fixups;
    (* A public variable is a global of its unit even if the unit does not use it, as in the native
       code; but a public external one (or one also imported), which another unit or the runtime
       defines, is only referred to by its name, as any external global *)
    let pubs =
      List.filter
        (fun (name, flag) -> flag <> pub_flag_global || not (S.mem name !extern_globals))
        !pubs
    in
    List.iter
      (fun (name, flag) -> if flag = pub_flag_global then ignore (add_global name))
      (List.rev pubs);
    let pubs_resolved =
      List.rev_map (fun (name, flag) ->
          let pos =
            if flag = pub_flag_global then
              try Hashtbl.find globals name
              with Not_found ->
                failwith (Printf.sprintf "ERROR: undefined global variable '%s'" name)
            else 
              try Hashtbl.find lmap name
              with Not_found ->
                failwith (Printf.sprintf "ERROR: undefined label of public '%s'" name)
          in
          (StringTab.add st name, pos, flag))
        pubs
    in
    let imports = List.rev_map (fun l -> StringTab.add st l) !imports in
    let st = Buffer.to_bytes st.StringTab.buffer in
    let file = Buffer.create 1024 in
    let add_file_bytes = add_bytes file in
    let add_file_ints = add_ints file in
    Buffer.add_string file magic;
    add_file_ints
      [ format_version
      ; Bytes.length st
      ; Hashtbl.length globals
      ; List.length imports
      ; List.length pubs_resolved
      ];
    Buffer.add_bytes file st;
    add_file_ints imports;
    List.iter
      (fun (n, o, f) ->
        add_file_ints [ n; o ];
        add_file_bytes [ f ])
      pubs_resolved;
    Buffer.add_bytes file code;
    let f = open_out_bin (Printf.sprintf "%s.bc" cmd#basename) in
    Buffer.output_buffer f file;
    close_out f
end

let show_prg p =
  let b = Buffer.create 512 in
  List.iter
    (fun i ->
      Buffer.add_string b (show insn i);
      Buffer.add_string b "\n")
    p;
  Buffer.contents b

(* The span of an instruction: "L:C-L:C", the line and the column where the expression starts and
   where it ends (just after its last token) *)
let show_span ((line, col), (line', col')) = Printf.sprintf "%d:%d-%d:%d" line col line' col'

(* The program with the spans of the instructions (see compile_spans): each line of show_prg, followed
   by a tab and the span if the instruction has one *)
let show_prg_spans p =
  let b = Buffer.create 512 in
  List.iter
    (fun (i, sp) ->
      Buffer.add_string b (show insn i);
      Option.iter (fun sp -> Buffer.add_string b ("\t" ^ show_span sp)) sp;
      Buffer.add_string b "\n")
    p;
  Buffer.contents b

(* Values *)
type value = (string, value array) Value.t [@@deriving gt ~options:{ show }]

(* Local state of the SM *)
type local = { args : value array; locals : value array; closure : value array }
[@@deriving gt ~options:{ show }]

(* Global state of the SM *)
type global = (string, value) arrow [@@deriving gt]

(* The code that the interpreter runs: the instructions of the program, each with its number in the
   program (from 0), so that a step of the interpreter is known by the number of its instruction *)
type code = (int * insn) list [@@deriving gt ~options:{ show }]

(* Control stack: the code to return to, and the local state of the caller *)
type control = (code * local) list [@@deriving gt ~options:{ show }]

(* Data stack *)
type stack = value list [@@deriving gt ~options:{ show }]

(* The type for the stack machine configuration: control stack, stack, global and local states (the
   program reads its input and writes its output when it runs, see Language.Builtin.eval)
*)
type config = control * stack * global * local

(* Stack machine interpreter

     val eval : ?step:(int -> config -> unit) -> env -> config -> code -> config

   Takes an environment, a configuration and the code of a program, and returns a configuration as a
   result. The environment is used to locate a label to jump to (via method env#labeled <label_name>).
   The step hook, if there is one, is called before every instruction with its number and the
   configuration, as a debugger watches the program
*)
let split n l =
  let rec unzip (taken, rest) = function
    | 0 -> (List.rev taken, rest)
    | n ->
        let[@ocaml.warning "-8"] (h :: tl) = rest in
        unzip (h :: taken, tl) (n - 1)
  in
  unzip ([], l) n

let update glob loc z = function
  | Value.Global x -> State.bind x z glob
  | Value.Local i ->
      loc.locals.(i) <- z;
      glob
  | Value.Arg i ->
      loc.args.(i) <- z;
      glob
  | Value.Access i ->
      loc.closure.(i) <- z;
      glob
  | _ ->
      failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

let print_stack _ s =
  Printf.eprintf "Memo %!";
  List.iter (fun v -> Printf.eprintf "%s " @@ show value v) s;
  Printf.eprintf "\n%!"

let show_insn = show insn

(* A call of the function at the label f with n arguments: the number must be that of the function,
   which is a failure otherwise, named as the compiled function names it *)
let check_arity env f n =
  match env#labeled f with
  | (_, BEGIN (name, nargs, _, _, _, _)) :: _ when nargs <> n ->
      Fail.arity (Some name) ~expected:nargs ~actual:n
  | _ -> ()

(* The closures of the stack machine, compared as the runtime compares the compiled ones (see
   Language.Builtin.closures): they are the same, a function at a label with the values of its
   closure. The functions are ordered by their labels, a builtin by its name (a closure of a builtin
   has its name for the label, see run) *)
let closures : (string, value array) Builtin.closures =
  let code = function
    | Value.Closure (_, _, f, _) -> f
    | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
  in
  {
    Builtin.functions = (fun x y -> String.compare (code x) (code y));
    captured = (function Value.Closure (_, _, _, c) -> Array.to_list c | _ -> []);
  }

let[@ocaml.warning "-8-20"] rec eval ?step env
    ((cstack, stack, glob, loc) as conf : config) = function
  | [] -> conf
  | (index, insn) :: prg' -> (
      (match step with Some step -> step index conf | None -> ());
      (*
   Printf.eprintf "eval\n";
   Printf.eprintf "   insn=%s\n" (show_insn insn);
   Printf.eprintf "   stack=%s\n" (show(list) (show(value)) stack);
   Printf.eprintf "end\n";
    *)
      match insn with
      | IMPORT _ | PUBLIC _ | EXTERN _ | LINE _ -> eval ?step env conf prg'
      | BINOP op ->
          let (y :: x :: stack') = stack in
          eval ?step env (cstack, Builtin.binop closures op x y :: stack', glob, loc) prg'
      | CONST n ->
          eval ?step env (cstack, Value.of_int n :: stack, glob, loc) prg'
      | STRING s ->
          eval ?step env
            ( cstack,
              (Value.of_string @@ Bytes.of_string s) :: stack,
              glob,
              loc )
            prg'
      | SEXP (s, n) ->
          let vs, stack' = split n stack in
          eval ?step env
            (cstack, (Value.sexp s @@ List.rev vs) :: stack', glob, loc)
            prg'
      | ELEM ->
          let (a :: b :: stack') = stack in
          eval ?step env
            (cstack, env#builtin ".elem" [ a; b ] :: stack', glob, loc)
            prg'
      | LD x ->
          eval ?step env
            ( cstack,
              (match x with
              | Value.Global x -> glob x
              | Value.Local i -> loc.locals.(i)
              | Value.Arg i -> loc.args.(i)
              | Value.Access i -> loc.closure.(i))
              :: stack,
              glob,
              loc )
            prg'
      | LDA x -> eval ?step env (cstack, Value.Var x :: stack, glob, loc) prg'
      | ST x ->
          let (z :: stack') = stack in
          eval ?step env (cstack, z :: stack', update glob loc z x, loc) prg'
      | STI ->
          let (z :: Value.Var r :: stack') = stack in
          eval ?step env (cstack, z :: stack', update glob loc z r, loc) prg'
      (* x[j] := z, as the runtime assigns it (Bsta): the compiler stores into a variable itself
         (ST), never through STA *)
      | STA ->
          let (z :: j :: x :: stack') = stack in
          Builtin.update_elem x j z;
          eval ?step env (cstack, z :: stack', glob, loc) prg'
      | SLABEL _ | LABEL _ | FLABEL _ -> eval ?step env conf prg'
      | JMP l -> eval ?step env conf (env#labeled l)
      | CJMP (c, l) ->
          let (x :: stack') = stack in
          eval ?step env
            (cstack, stack', glob, loc)
            (if
               (c = "z" && not (Builtin.truth x))
               || (c = "nz" && Builtin.truth x)
             then env#labeled l
             else prg')
      | CLOSURE (name, dgs) ->
          let closure =
            Array.of_list
            @@ List.map
                 (function
                   | Value.Arg i -> loc.args.(i)
                   | Value.Local i -> loc.locals.(i)
                   | Value.Access i -> loc.closure.(i)
                   | _ -> invalid_arg "wrong value in CLOSURE")
                 dgs
          in
          eval ?step env
            ( cstack,
              Value.Closure (None, [], name, closure) :: stack,
              glob,
              loc )
            prg'
      | CALL (f, n, _) ->
          let args, stack' = split n stack in
          if env#is_label f then (
            check_arity env f n;
            eval ?step env
              ( (prg', loc) :: cstack,
                stack',
                glob,
                {
                  args = Array.of_list (List.rev args);
                  locals = [||];
                  closure = [||];
                } )
              (env#labeled f))
          else eval ?step env (cstack, env#builtin f args :: stack', glob, loc) prg'
      | CALLC (n, _) -> (
          let vs, stack' = split (n + 1) stack in
          let (f :: args) = List.rev vs in
          match f with
          | Value.Closure (_, _, f, closure) when env#is_label f ->
              check_arity env f n;
              eval ?step env
                ( (prg', loc) :: cstack,
                  stack',
                  glob,
                  { args = Array.of_list args; locals = [||]; closure } )
                (env#labeled f)
          (* a closure of a builtin, which has no code in the program: called as by CALL *)
          | Value.Closure (_, _, f, _) ->
              eval ?step env
                (cstack, env#builtin f (List.rev args) :: stack', glob, loc)
                prg'
          | _ -> Fail.not_a_function f)
      | BEGIN (_, _, locals, _, _, _) ->
          (* a variable holds 0 until it is assigned, as in the compiled program *)
          eval ?step env
            ( cstack,
              stack,
              glob,
              { loc with locals = Array.init locals (fun _ -> Value.of_int 0) }
            )
            prg'
      | END -> (
          match cstack with
          | (prg', loc') :: cstack' ->
              eval ?step env
                (cstack', stack, glob, loc')
                prg'
          | [] -> conf)
      | RET -> (
          match cstack with
          | (prg', loc') :: cstack' ->
              eval ?step env (cstack', stack, glob, loc') prg'
          | [] -> conf)
      | DROP -> eval ?step env (cstack, List.tl stack, glob, loc) prg'
      | DUP -> eval ?step env (cstack, List.hd stack :: stack, glob, loc) prg'
      | SWAP ->
          let (x :: y :: stack') = stack in
          eval ?step env (cstack, y :: x :: stack', glob, loc) prg'
      | TAG (t, n) ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int
              @@
              match x with
              | Value.Sexp (t', a) when t' = t && Array.length a = n -> 1
              | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | ARRAY n ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int
              @@
              match x with Value.Array a when Array.length a = n -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT StrCmp ->
          let (x :: y :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int
              @@
              match (x, y) with
              | Value.String xs, Value.String ys when xs = ys -> 1
              | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT Array ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.Array _ -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT String ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.String _ -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT Sexp ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.Sexp _ -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT Boxed ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.Int _ -> 0 | _ -> 1)
              :: stack',
              glob,
              loc )
            prg'
      | PATT UnBoxed ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.Int _ -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | PATT Closure ->
          let (x :: stack') = stack in
          eval ?step env
            ( cstack,
              (Value.of_int @@ match x with Value.Closure _ -> 1 | _ -> 0)
              :: stack',
              glob,
              loc )
            prg'
      | FAIL (l, _) ->
          let (x :: _) = stack in
          Fail.match_failure ~file:env#file l x)

(* Top-level evaluation

     val run : ?step:(int -> config -> unit) -> ?input:Scanf.Scanning.in_channel -> file:string -> arity:(string -> int option) -> prg -> unit

   Takes the name of the source file (for the messages of the failures) and a program, and runs the
   program, which reads the standard input and writes the standard output. The stack of the program is
   in the heap, but compare and string of a value nested too deep exhaust the stack of the
   interpreter: that is a failure, as in Language.eval and in the virtual machine. If there is a step
   hook, it is called before every instruction that the program runs, with the number of the
   instruction in the program (from 0) and the configuration before it; it does not change the
   configuration, and may stop the run by an exception. The program reads the standard input through
   input, if it is given (see Language.eval)
*)

module M = Map.Make (String)

(* The labels of a list of instructions (insn gives the instruction of an element), each with the
   elements after it, from which the code goes on after a jump to it *)
class ['a] labels (insn : 'a -> insn) (prg : 'a list) =
  let rec make_env m = function
    | [] -> m
    | x :: tl -> (
        match insn x with
        | LABEL l | FLABEL l -> make_env (M.add l tl m) tl
        | _ -> make_env m tl)
  in
  let m = make_env M.empty prg in
  object
    method is_label l = M.mem l m
    method labeled l = M.find l m
  end

class indexer prg =
  object
    inherit [insn] labels Fun.id prg
  end

let run ?step ?input ~file ~arity p =
  let module M = Map.Make (String) in
  (* a global variable holds 0 until it is assigned, as in the compiled program (a name that the
     program does not define is a compile-time error) *)
  let glob _ = Value.of_int 0 in
  let code = List.mapi (fun i insn -> (i, insn)) p in
  try
    ignore
    @@ eval ?step
       (object
          inherit [int * insn] labels snd code
          method file = file

          (* the builtin f applied to the arguments args, the last one first (as on the stack) *)
          method builtin f args = Language.Builtin.call ?input ~arity closures (List.rev args) f
       end)
       (* the globals are those of the program: a builtin is called by its name (CALL, or CALLC of
          a closure of it), and a global variable of the program may have the name of one *)
       ( [],
         [],
         glob,
         { locals = [||]; args = [||]; closure = [||] } )
       code
  with Stack_overflow -> Fail.fail "stack overflow"

(* Stack machine compiler

     val compile : Language.t -> prg

   Takes a program in the source language and returns an equivalent program for the
   stack machine
*)

(* A call of a variadic function f with fewer arguments would read arguments that are not there *)
let check_vararg_call ~loc f nargs =
  match List.assoc_opt f vararg_functions with
  | Some n when nargs < n ->
      report_error ~loc
        (Printf.sprintf "function \"%s\" expects at least %d argument%s, %d given" (Subst.subst f) n
           (if n = 1 then "" else "s")
           nargs)
  | _ -> ()

(* Only a variable can be assigned: a function (local, captured from an enclosing one, global,
   imported or a builtin) has no cell to store to, its name designates the code; and a variable
   captured from an enclosing function only has its copy in the closure (see captured_assignment) *)
let check_assignable ~loc name = function
  | Value.Access _ -> captured_assignment name
  | Value.Fun _ ->
      report_error ~loc
        (Printf.sprintf "name \"%s\" does not designate a variable"
           (Subst.subst name))
  | _ -> ()

(* A name defined twice in a scope is reported at the second definition, the one that comes later in
   the source: the names of a scope are not added in the order of the source (those of a scope with
   definitions are added the last one first, see compile_scope) *)
let check_name_and_add names name mut =
  match List.find_opt (fun (n, _) -> n = name) names with
  | Some (defined, _) ->
      let later =
        match (Loc.get defined, Loc.get name) with
        | Some l, Some l' -> Some (max l l')
        | l, None | None, l -> l
      in
      report_error ~loc:later
        (Printf.sprintf "name \"%s\" is already defined in the scope"
           (Subst.subst name))
  | None -> (name, mut) :: names

type funscope = {
  st : Value.designation State.t;
  arg_index : int;
  local_index : int;
  acc_index : int;
  nlocals : int;
  closure : Value.designation list;
  (* the names of the captured variables, with their indices in the closure *)
  captured : (string * int) list;
  scopes : scope list;
  (* The slots of the frame below this number may hold a value from a scope entered before in the
     same call (the prologue fills the frame with 0, and the slots of a scope are reused by the
     scopes which follow it); as compiled so far, the branches of a conditional or a match apart *)
  used : int;
  (* whether the code compiled is in the condition or the body of a loop of the function, entered
     again within one call *)
  in_loop : bool;
}
[@@deriving gt ~options:{ show }]

type fundef = {
  name : string;
  args : string list;
  body : Expr.t;
  scope : funscope;
  (* the state at the definition site; [scope] is replaced when a child function is opened *)
  def_st : Value.designation State.t;
}
[@@deriving gt ~options:{ show }]

type context = Top of fundef list | Item of fundef * fundef list * context
[@@deriving gt ~options:{ show }]

let init_scope st =
  {
    st;
    arg_index = 0;
    acc_index = 0;
    local_index = 0;
    nlocals = 0;
    closure = [];
    captured = [];
    scopes = [];
    used = 0;
    in_loop = false;
  }

let add_captured name index captured =
  if List.mem_assoc name captured then captured else (name, index) :: captured

let to_fundef name args body st =
  { name; args; body; scope = init_scope st; def_st = st }
let from_fundef fd = (fd.name, fd.args, fd.body, fd.scope.st)

let open_scope c fd =
  match c with
  | Top _ -> Item (fd, [], c)
  | Item (p, fds, up) ->
      Item (fd, [], Item ({ p with scope = fd.scope }, fds, up))

let[@ocaml.warning "-8"] close_scope (Item (_, [], c)) = c

let add_fun c fd =
  match c with
  | Top fds -> Top (fd :: fds)
  | Item (parent, fds, up) -> Item (parent, fd :: fds, up)

let[@ocaml.warning "-39"] rec pick = function
  | Item (parent, fd :: fds, up) -> (Item (parent, fds, up), Some fd)
  | Top (fd :: fds) -> (Top fds, Some fd)
  | c -> (c, None)

let top = function Item (p, _, _) -> Some p | _ -> None

(* Makes [name] accessible in the closure of the function of [item], adding it to the closures of
   the enclosing functions as needed; returns the designation of [name] in that function. An item's
   scope holds the definition-site state of the child being compiled, so a name captured after that
   point still reads [Access (-1)] there: the closure is searched for its location first, so that
   the function has one slot per captured variable. *)
let[@ocaml.warning "-8"] rec propagate_acc (Item (p, fds, up) as item) name =
  match State.eval p.scope.st name with
  | Value.Access n when n = ~-1 -> (
      let up', loc =
        match up with
        (* [p] is defined at the top level: its own definition-site state resolves [name] *)
        | Top _ -> (up, State.eval p.def_st name)
        | _ -> propagate_acc up name
      in
      let rec find i = function
        | [] -> None
        | l :: tl -> if l = loc then Some i else find (i + 1) tl
      in
      match find 0 (List.rev p.scope.closure) with
      | Some index ->
          let st = State.update name (Value.Access index) p.scope.st in
          let captured = add_captured name index p.scope.captured in
          (Item ({ p with scope = { p.scope with st; captured } }, fds, up'), Value.Access index)
      | None ->
          let index = p.scope.acc_index in
          ( Item
              ( {
                  p with
                  scope =
                    {
                      p.scope with
                      st = State.update name (Value.Access index) p.scope.st;
                      acc_index = p.scope.acc_index + 1;
                      closure = loc :: p.scope.closure;
                      captured = add_captured name index p.scope.captured;
                    };
                },
                fds,
                up' ),
            Value.Access index ))
  | other -> (item, other)

(* The first item is the function being compiled; its fundef scope is a copy of its parent's
   scope with the definition-site state, so [name] is resolved by the parent's item *)
let[@ocaml.warning "-8"] propagate_acc_current (Item (p, fds, up) as item) name =
  match State.eval p.scope.st name with
  | Value.Access n when n = ~-1 ->
      let up', loc = propagate_acc up name in
      (Item (p, fds, up'), loc)
  | other -> (item, other)

module FC = Map.Make (struct
  type t = string * string

  let compare = Stdlib.compare
end)

class funinfo =
  object (self : 'self)
    val funtree : string M.t ref = Stdlib.ref M.empty
    val closures : Value.designation list M.t ref = Stdlib.ref M.empty
    val functx : Value.designation list FC.t ref = Stdlib.ref FC.empty

    method show_funinfo =
      Printf.sprintf "funtree: %s\nclosures: %s\ncontexts: %s\n"
        (show list (fun (x, y) -> x ^ ": " ^ y) @@ M.bindings !funtree)
        (show list (fun (x, y) ->
             x ^ ": " ^ show list (show Value.designation) y)
        @@ M.bindings !closures)
        (show list (fun ((x, y), v) ->
             "(" ^ x ^ ", " ^ y ^ ")" ^ show list (show Value.designation) v)
        @@ FC.bindings !functx)

    method lookup_closure p = FC.find p !functx

    method register_call f c =
      functx := FC.add (f, c) [] !functx;
      self

    method register_fun f p =
      funtree := M.add f p !funtree;
      self

    method register_closure f c =
      closures := M.add f c !closures;
      self

    method private get_parent f = M.find f !funtree
    method get_closure f = M.find f !closures

    method private propagate_for_call (f, c) =
      try
        let fp = self#get_parent f in
        let rec find_path current =
          if fp = current then []
          else find_path (self#get_parent current) @ [ current ]
        in
        let path = find_path c in
        let changed = Stdlib.ref false in
        let rec propagate_downwards current_closure = function
          | [] -> current_closure
          | f :: tl ->
              let fclosure = self#get_closure f in
              let delta = Stdlib.ref fclosure in
              let index = Stdlib.ref (List.length fclosure) in
              let added = Stdlib.ref false in
              let add_to_closure loc =
                added := true;
                delta := !delta @ [ loc ];
                let loc' = Value.Access !index in
                incr index;
                loc'
              in
              let next_closure =
                List.map
                  (fun loc ->
                    let rec find_index i = function
                      | [] -> raise Not_found
                      | loc' :: tl ->
                          if loc' = loc then Value.Access i
                          else find_index (i + 1) tl
                    in
                    try find_index 0 fclosure
                    with Not_found -> add_to_closure loc)
                  current_closure
              in
              if !added then (
                changed := true;
                closures := M.add f !delta !closures);
              propagate_downwards next_closure tl
        in
        let closure = propagate_downwards (self#get_closure f) path in
        functx := FC.add (f, c) closure !functx;
        !changed
      with Not_found -> false

    method propagate_closures =
      while
        List.fold_left
          (fun flag (call, _) -> flag || self#propagate_for_call call)
          false
        @@ FC.bindings !functx
      do
        ()
      done;
      self
  end

class env cmd imports =
  object (self : 'self)
    val label_index = 0
    val scope_index = 0
    val lam_index = 0
    val scope = init_scope State.I
    val fundefs = Top []
    val decls = []
    val funinfo = new funinfo
    val line = None
    (* the span of the innermost expression of the source being compiled, if any (see compile) *)
    val span = (None : Loc.span option)
    val end_label = ""
    (* the numbers of the arguments of the functions defined in the unit, by their internal names *)
    val arities = M.empty
    (* those of the imported functions that their interfaces give: the functions of the runtime *)
    val import_arities = M.empty
    method show_funinfo = funinfo#show_funinfo
    method get_closure p = try funinfo#lookup_closure p with Not_found -> []
    method get_fun_closure f = funinfo#get_closure f
    method propagate_closures = {<funinfo = funinfo#propagate_closures>}

    method register_call f =
      {<funinfo = funinfo#register_call f self#current_function>}

    method register_fun f =
      {<funinfo = funinfo#register_fun f self#current_function>}

    method register_closure f =
      {<funinfo = funinfo#register_closure f self#closure>}

    method current_function =
      match fundefs with Top _ -> cmd#topname | Item (fd, _, _) -> fd.name

    method private import_imports =
      let env =
        List.fold_left
          (fun env import ->
            let _, intfs = Interface.find import (cmd#get_search_path import) in
            List.fold_left
              (fun env -> function
                | `Variable name -> env#add_name name `Extern Mut
                | `Fun (name, arity) -> (env#add_fun_name name `Extern)#import_arity name arity
                | _ -> env)
              env intfs)
          self imports
      in
      env

    method import_arity name = function
      | None -> {<import_arities = M.remove name import_arities>}
      | Some n -> {<import_arities = M.add name n import_arities>}

    method global_scope = scope_index = 0

    method get_label =
      (string_of_int label_index, {<label_index = label_index + 1>})

    method get_end_label =
      let lab = string_of_int label_index in
      (lab, {<end_label = lab; label_index = label_index + 1>})

    method end_label = end_label
    method span = span
    method set_span span = {<span>}
    method nargs = scope.arg_index
    method nlocals = scope.nlocals

    (* When a scope is entered, a variable of it which may be read before it is assigned needs a
       store of 0 if its slot may hold an older value: in a loop, or in a slot of a scope entered
       before (see funscope) *)
    method in_loop = scope.in_loop
    method set_in_loop in_loop = {<scope = { scope with in_loop }>}
    method used = scope.used
    method set_used used = {<scope = { scope with used }>}
    method local_index = scope.local_index

    method get_decls =
      List.flatten
      @@ List.map (function
           | name, `Extern, f -> [ EXTERN (name, f) ]
           | name, `Public, f -> [ PUBLIC (name, f) ]
           | name, `PublicExtern, f ->
               [ PUBLIC (name, f); EXTERN (name, f) ]
           | _ -> invalid_arg "must not happen")
      @@ List.filter (function _, `Local, _ -> false | _ -> true) decls

    method push_scope (blab : string) (elab : string) =
      (*Printf.printf "push: Scope local index = %d\n" scope.local_index;*)
      let debug_scope = { blab; elab; names = []; captured = []; subs = [] } in
      match scope.st with
      | State.I ->
          (* the global scope of the unit: the root of the tree of the local scopes of its
             top-level code, which names no variables (the global ones are not in the frame) *)
          {<scope_index = scope_index + 1
           ; scope = { scope with st = State.G ([], State.undefined); scopes = [ debug_scope ] }>}
            #import_imports
      | _ ->
          {<scope_index = scope_index + 1
           ; scope = {
                       scope with
                       st = State.L ([], State.undefined, scope.st);
                       scopes = debug_scope :: scope.scopes;
                     }>}

    (* the tree of the local scopes of the function, or of the top-level code, compiled so far *)
    method scopes = scope.scopes

    method pop_scope =
      match scope.st with
      | State.I -> {<scope = { scope with st = State.I }>}
      | State.G _ -> {<scope = { scope with st = State.I }>}
      | State.L (xs, _, x) ->
          {<scope = {
                      scope with
                      st = x;
                      local_index =
                        (*Printf.printf "pop: Scope local index = %d\n" (scope.local_index - List.length xs);*)
                        scope.local_index
                        - List.length (List.filter (fun (_, x) -> x <> FVal) xs)
                        (*xs*);
                      scopes =
                        (match scope.scopes with
                        | [ _ ] -> scope.scopes
                        | hs :: ps :: tl ->
                            { ps with subs = hs :: ps.subs } :: tl
                        | _ ->
                            failwith
                              (Printf.sprintf "Unexpected pattern: %s: %d"
                                 __FILE__ __LINE__));
                    }>}

    (* opens the scope of a function; its first line is given anew (see gen_line), as its code is
       not after that of the function before *)
    method open_fun_scope blab elab (name, args, body, st') =
      {<line = None
       ; fundefs = open_scope fundefs
                    {
                      name;
                      args;
                      body;
                      scope = { scope with st = st' };
                      def_st = st';
                    }
       ; scope = init_scope
                   (let rec readdress_to_closure = function
                      | State.L (xs, st, tl) ->
                          State.L
                            ( xs,
                              (fun name ->
                                match st name with
                                | Value.Fun _ as x -> x
                                | _ -> Value.Access ~-1),
                              readdress_to_closure tl )
                      | st -> st
                    in
                    readdress_to_closure st')>}
        #push_scope
        blab elab

    method close_fun_scope =
      (*Printf.printf "Scopes: %s\n" @@ show(GT.list) show_scope scope.scopes;*)
      let scopes = scope.scopes in
      let fundefs' = close_scope fundefs in
      match top fundefs' with
      | Some fd -> ({<fundefs = fundefs'; scope = fd.scope>}#pop_scope, scopes)
      | None -> ({<fundefs = fundefs'>}#pop_scope, scopes)

    method add_arg (name : string) =
      {<scope = {
                  scope with
                  st =
                    (match scope.st with
                    | State.I | State.G _ ->
                        invalid_arg "wrong scope in add_arg"
                    | State.L (names, s, p) ->
                        State.L
                          ( check_name_and_add names name Mut,
                            State.bind name (Value.Arg scope.arg_index) s,
                            p ));
                  arg_index = scope.arg_index + 1;
                }>}

    method check_scope m name =
      match m with
      | `Local -> ()
      | _ ->
          report_error ~loc:(Loc.get name)
            (Printf.sprintf
               "external/public definitions (\"%s\") not allowed in local \
                scopes"
               (Subst.subst name))

    (* A definition at the top level shadows the name of an imported unit (Std included), as one in a
       local scope does: that name is no longer external, the backends refer to the definition *)
    method private shadow_import (name : string) m =
      match (scope.st, m) with
      | State.G _, `Local ->
          List.filter (fun (n, m', _) -> not (n = name && m' = `Extern)) decls
      | _ -> decls

    method add_name (name : string)
        (m : [ `Local | `Extern | `Public | `PublicExtern ]) (mut : Language.k)
        =
      {<decls = (name, m, false) :: self#shadow_import name m
       ; scope = {
                   scope with
                   st =
                     (match scope.st with
                     | State.I -> invalid_arg "uninitialized scope"
                     | State.G (names, s) ->
                         State.G
                           ( (match m with
                             | `Extern | `PublicExtern -> names
                             | _ -> check_name_and_add names name mut),
                             State.bind name (Value.Global name) s )
                     | State.L (names, s, p) ->
                         self#check_scope m name;
                         State.L
                           ( check_name_and_add names name mut,
                             State.bind name
                               (Value.Local
                                  (*Printf.printf "Var: %s -> %d\n" name scope.local_index;*)
                                  scope.local_index)
                               s,
                             p )
                         (* !! *));
                   local_index =
                     (match scope.st with
                     | State.L _ -> scope.local_index + 1
                     | _ -> scope.local_index);
                   nlocals =
                     (match scope.st with
                     | State.L _ -> max (scope.local_index + 1) scope.nlocals
                     | _ -> scope.nlocals);
                   used =
                     (match scope.st with
                     | State.L _ -> max (scope.local_index + 1) scope.used
                     | _ -> scope.used);
                   scopes =
                     (match (scope.st, scope.scopes) with
                     | State.L _, ts :: tl ->
                         {
                           ts with
                           names = (name, scope.local_index) :: ts.names;
                         }
                         :: tl
                     | _ -> scope.scopes);
                 }>}

    method fun_internal_name (name : string) =
      match scope.st with
      | State.G _ -> name
      | _ -> scoped scope_index name

    method add_fun_name (name : string)
        (m : [ `Local | `Extern | `Public | `PublicExtern ]) =
      let name' = self#fun_internal_name name in
      let st' =
        match scope.st with
        | State.I -> invalid_arg "uninitialized scope"
        | State.G (names, s) ->
            State.G
              ( (match m with
                | `Extern | `PublicExtern -> names
                | _ -> check_name_and_add names name FVal),
                State.bind name (Value.Fun name') s )
        | State.L (names, s, p) ->
            self#check_scope m name;
            State.L
              ( check_name_and_add names name FVal,
                State.bind name (Value.Fun name') s,
                p )
      in
      {<decls = (name, m, true) :: self#shadow_import name m
       ; scope = { scope with st = st' }>}

    (* the body of a lambda is compiled with the span of the expression which makes it (that of
       the lambda, of "eta" or of "lazy") *)
    method add_lambda (args : string list) (body : Expr.t) =
      let name' = lambda_name lam_index in
      let body = match span with Some sp -> Expr.Located (sp, body) | None -> body in
      ( {<fundefs = add_fun fundefs (to_fundef name' args body scope.st)
         ; lam_index = lam_index + 1>}
          #register_fun name',
        name' )

    method add_fun (name : string) (args : string list)
        (m : [ `Local | `Extern | `Public | `PublicExtern ]) (body : Expr.t) =
      let name' = self#fun_internal_name name in
      match m with
      | `Extern -> self
      | _ ->
          {<fundefs = add_fun fundefs (to_fundef name' args body scope.st)
           ; arities = M.add name' (List.length args) arities>}
            #register_fun name'

    (* the number of the arguments of a function defined in the unit, or of an imported one whose
       interface gives it (a function of the runtime, not variadic); not known for a function of
       another unit of Lama, which checks it when it runs *)
    method arity (name : string) =
      match M.find_opt name arities with
      | Some _ as n -> n
      | None -> M.find_opt name import_arities

    (* whether the program is compiled for an interpreter: the stack machine (-s), or only checked
       before the interpreter of the source (-i) runs it *)
    method interpreted = match cmd#get_mode with `Eval | `SM -> true | _ -> false

    (* The interpreters have their builtins (Language.Builtin), not the other functions and variables
       of Std and of the other units, which they do not link: a name of these is undefined there, as
       the interpreter of the source has always reported it *)
    method private check_interpreted name = function
      | Value.Fun f when not (M.mem f arities || List.mem f Builtin.list) ->
          State.undefined name
      | Value.Global x
        when List.exists
               (fun (y, m, f) -> y = x && (not f) && (m = `Extern || m = `PublicExtern))
               decls
             && not
                  (List.exists
                     (fun (y, m, f) -> y = x && (not f) && (m = `Local || m = `Public))
                     decls) ->
          State.undefined name
      | _ -> ()

    method lookup name =
      match State.eval scope.st name with
      | Value.Access n when n = ~-1 ->
          let index = scope.acc_index in
          let fundefs', loc = propagate_acc_current fundefs name in
          ( {<fundefs = fundefs'
             ; scope = {
                         scope with
                         st = State.update name (Value.Access index) scope.st;
                         acc_index = scope.acc_index + 1;
                         closure = loc :: scope.closure;
                         captured = add_captured name index scope.captured;
                       }>},
            Value.Access index )
      | other ->
          if self#interpreted then self#check_interpreted name other;
          (self, other)

    (* A call that "lazy" or "syntax" makes by the name of a function of a unit (Implicit), which
       designates dsg here, calls a definition of the program with this name if there is one: a
       warning, at the keyword. In that unit itself, its top-level definitions are its functions *)
    method check_implicit name dsg =
      match Implicit.find name with
      | Some { keyword; unit; loc }
        when State.defined ~global:(cmd#basename <> unit) scope.st name ->
          report_warning ~loc:(Some loc)
            (Printf.sprintf "\"%s\" calls the %s \"%s\" of the program, not %s of unit %s"
               keyword
               (match dsg with Value.Fun _ -> "function" | _ -> "variable")
               (Subst.subst name)
               (match dsg with Value.Fun _ -> "that" | _ -> "the function")
               unit)
      | _ -> ()

    (* the level of the scope of names *)
    method names_level = State.level scope.st

    (* hides the names of the scopes above the level: returns the scopes hidden, the innermost
       first *)
    method hide_scopes level =
      let rec split k st =
        if k <= 0 then ([], st)
        else
          match st with
          | State.L (xs, s, p) ->
              let hidden, st = split (k - 1) p in
              ((xs, s) :: hidden, st)
          | _ ->
              failwith
                (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
      in
      let hidden, st = split (State.level scope.st - level) scope.st in
      ({<scope = { scope with st }>}, hidden)

    (* puts the scopes hidden by hide_scopes back *)
    method unhide_scopes hidden =
      {<scope = {
                  scope with
                  st =
                    List.fold_right
                      (fun (xs, s) st -> State.L (xs, s, st))
                      hidden scope.st;
                }>}

    method next_definition =
      match pick fundefs with
      | _, None -> None
      | fds, Some fd -> Some ({<fundefs = fds>}, from_fundef fd)

    method closure = List.rev scope.closure
    method captured = scope.captured

    method gen_line name =
      match Loc.get name with
      | None -> (self, [])
      | Some (l, _) -> (
          match line with
          | None -> ({<line = Some l>}, [ LINE l ])
          | Some l' when l' <> l -> ({<line = Some l>}, [ LINE l ])
          | _ -> (self, []))
  end [@@ocaml.warning "-15"]

(* Whether the expression mentions one of the names. The test is conservative: it does not look at
   the definitions which shadow a name *)
let rec mentions names = function
  | Expr.Var x | Expr.Ref x -> List.mem x names
  | Expr.Array es | Expr.Sexp (_, es) -> List.exists (mentions names) es
  | Expr.Binop (_, a, b)
  | Expr.Elem (a, b)
  | Expr.ElemRef (a, b)
  | Expr.Assign (a, b)
  | Expr.Seq (a, b)
  | Expr.While (a, b)
  | Expr.DoWhile (a, b) ->
      mentions names a || mentions names b
  | Expr.Call (f, args) -> List.exists (mentions names) (f :: args)
  | Expr.If (c, a, b) -> List.exists (mentions names) [ c; a; b ]
  | Expr.Case (e, bs, _, _) ->
      mentions names e || List.exists (fun (_, b) -> mentions names b) bs
  | Expr.Ignore e | Expr.Lambda (_, e) | Expr.Located (_, e) -> mentions names e
  | Expr.Scope (ds, e) ->
      mentions names e
      || List.exists
           (function
             | _, (_, (`Fun (_, e) | `Variable (Some e))) -> mentions names e
             | _, (_, `Variable None) -> false)
           ds
  | Expr.Const _ | Expr.String _ | Expr.Skip | Expr.Unit | Expr.Leave
  | Expr.NotRef _ | Expr.Invalid _ | Expr.Intrinsic _ | Expr.Control _ ->
      false

(* The variables of the scope with the definitions ds and the body e which may be read before they
   are assigned when the scope is entered. The initial values, then the expressions of the sequence
   e, are evaluated in turn: a variable x is not read before it is assigned if one of them is an
   assignment "x := v", and neither v nor any of them before it mentions x or a function of the scope
   which may read x (a call, or a closure, which captures the values of the variables when it is
   created). So a variable without an initial value usually needs a store, and one with an initial
   value only if an initial value before its own, or its own, reads it *)
let read_before_assigned ds e =
  let funs =
    List.filter_map
      (function name, (_, `Fun (_, b)) -> Some (name, b) | _ -> None)
      ds
  in
  (* x and the functions of the scope whose call or closure may read x *)
  let rec readers names =
    match
      List.filter
        (fun (f, b) -> (not (List.mem f names)) && mentions names b)
        funs
    with
    | [] -> names
    | fs -> readers (List.map fst fs @ names)
  in
  (* a scope without definitions, such as the first part of a loop "for", does not change this *)
  let rec sequence e =
    match Expr.strip e with
    | Expr.Seq (a, b) -> sequence a @ sequence b
    | Expr.Scope ([], e) -> sequence e
    | _ -> [ e ]
  in
  let evaluated =
    List.filter_map
      (function
        | name, (_, `Variable (Some v)) -> Some (Expr.Assign (Expr.Ref name, v))
        | _ -> None)
      ds
    @ sequence e
  in
  (* the variable that the expression assigns and the value, if it is "y := v" *)
  let assigned e =
    let assign e =
      match Expr.strip e with
      | Expr.Assign (r, v) -> (
          match Expr.strip r with Expr.Ref y -> Some (y, v) | _ -> None)
      | _ -> None
    in
    match Expr.strip e with Expr.Ignore e -> assign e | _ -> assign e
  in
  let rec read x names = function
    | [] -> false
    | e :: _
      when match assigned e with
           | Some (y, v) -> y = x && not (mentions names v)
           | None -> false ->
        false
    | e :: es -> mentions names e || read x names es
  in
  List.filter_map
    (function
      | name, (_, `Variable _) when read name (readers [ name ]) evaluated -> Some name
      | _ -> None)
    ds

(* The stack machine code of the program, each instruction with the span of the innermost expression
   of the source which it is compiled from (Expr.Located), if any: the code that the compiler emits
   when it compiles an expression in Located and not in an inner one. The declarations and the code
   of the top level outside its expressions (its prologue and epilogue) have none; the prologue and
   the epilogue of a function have the span of its definition, or of the expression that makes it.
   The code is the same as without the spans *)
let compile_spans cmd ((imports, _), p) =
  (* the instructions of the list is, with the span that env has: that of the innermost expression
     being compiled *)
  let emit env is = List.map (fun i -> (i, env#span)) is in
  let rec pattern env lfalse = function
    | Pattern.Wildcard -> (env, false, [ DROP ])
    | Pattern.Named (_, p) -> pattern env lfalse p
    | Pattern.Const c -> (env, true, [ CONST c; BINOP "=="; CJMP ("z", lfalse) ])
    | Pattern.String s ->
        (env, true, [ STRING s; PATT StrCmp; CJMP ("z", lfalse) ])
    | Pattern.ArrayTag -> (env, true, [ PATT Array; CJMP ("z", lfalse) ])
    | Pattern.StringTag -> (env, true, [ PATT String; CJMP ("z", lfalse) ])
    | Pattern.SexpTag -> (env, true, [ PATT Sexp; CJMP ("z", lfalse) ])
    | Pattern.UnBoxed -> (env, true, [ PATT UnBoxed; CJMP ("z", lfalse) ])
    | Pattern.Boxed -> (env, true, [ PATT Boxed; CJMP ("z", lfalse) ])
    | Pattern.ClosureTag -> (env, true, [ PATT Closure; CJMP ("z", lfalse) ])
    | Pattern.Invalid _ ->
        failwith "Should not happen: an error in a pattern, which the parser reports"
    | Pattern.Array ps ->
        let lhead, env = env#get_label in
        let ldrop, env = env#get_label in
        let tag =
          [
            DUP;
            ARRAY (List.length ps);
            CJMP ("nz", lhead);
            LABEL ldrop;
            DROP;
            JMP lfalse;
            LABEL lhead;
          ]
        in
        let code, env = pattern_list lhead ldrop env ps in
        (env, true, tag @ code @ [ DROP ])
    | Pattern.Sexp (t, ps) ->
        let lhead, env = env#get_label in
        let ldrop, env = env#get_label in
        let tag =
          [
            DUP;
            TAG (t, List.length ps);
            CJMP ("nz", lhead);
            LABEL ldrop;
            DROP;
            JMP lfalse;
            LABEL lhead;
          ]
        in
        let code, env = pattern_list lhead ldrop env ps in
        (env, true, tag @ code @ [ DROP ])
  and pattern_list _ ldrop env ps =
    let _, env, code =
      List.fold_left
        (fun (i, env, code) p ->
          let env, _, pcode = pattern env ldrop p in
          ( i + 1,
            env,
            ([ DUP; CONST i; ELEM (*CALL (".elem", 2, false)*) ] @ pcode)
            :: code ))
        (0, env, []) ps
    in
    (List.flatten (List.rev code), env)
  and bindings env p =
    let bindings =
      transform Pattern.t
        (fun fself ->
          object
            inherit [int list, _, (string * int list) list] Pattern.t_t
            method c_Wildcard _ _ = []
            method c_Named path _ s p = [ (s, path) ] @ fself path p

            method c_Sexp path _ _ ps =
              List.concat @@ List.mapi (fun i p -> fself (path @ [ i ]) p) ps

            method c_UnBoxed _ _ = []
            method c_StringTag _ _ = []
            method c_String _ _ _ = []
            method c_SexpTag _ _ = []
            method c_Const _ _ _ = []
            method c_Boxed _ _ = []
            method c_ArrayTag _ _ = []
            method c_ClosureTag _ _ = []
            method c_Invalid _ _ _ _ = []

            method c_Array path _ ps =
              List.concat @@ List.mapi (fun i p -> fself (path @ [ i ]) p) ps
          end)
        [] p
    in
    let env, code =
      List.fold_left
        (fun (env, acc) (name, path) ->
          (*Printf.printf "Bindings..\n";*)
          let env = env#add_name name `Local Mut in
          let env, dsg = env#lookup name in
          (*Printf.printf "End Bindings..\n";*)
          ( env,
            ([ DUP ]
            @ List.concat
                (List.map
                   (fun i -> [ CONST i; ELEM (* CALL (".elem", 2, false)*) ])
                   path)
            @ [ ST dsg; DROP ])
            :: acc ))
        (env, []) (List.rev bindings)
    in
    (env, List.flatten code @ [ DROP ])
  and add_code (env, flag, s) l f s' =
    (env, f, s @ (if flag then emit env [ LABEL l ] else []) @ s')
  and compile_list tail l env = function
    | [] -> (env, false, [])
    | [ e ] -> compile_expr tail l env e
    | e :: es ->
        let les, env = env#get_label in
        let env, flag1, s1 = compile_expr false les env e in
        let env, flag2, s2 = compile_list tail l env es in
        add_code (env, flag1, s1) les flag2 s2
  and[@ocaml.warning "-8"] compile_expr tail l env = function
    | Expr.Located (sp, e) ->
        let span = env#span in
        let env, flag, code = compile_expr tail l (env#set_span (Some sp)) e in
        (env#set_span span, flag, code)
    | Expr.Lambda (args, b) ->
        let env, lines =
          List.fold_left
            (fun (env, acc) name ->
              let env, ln = env#gen_line name in
              (env, acc @ ln))
            (env, []) args
        in
        let env, name = env#add_lambda args b in
        ( env#register_call name,
          false,
          emit env (lines @ [ PROTO (name, env#current_function) ]) )
    | Expr.Scope (ds, e) ->
        compile_scope env ds e (fun env e -> compile_expr tail l env e)
    | Expr.Unit -> (env, false, emit env [ CONST 0 ])
    | Expr.Ignore s ->
        let ls, env = env#get_label in
        add_code (compile_expr tail ls env s) ls false (emit env [ DROP ])
    | Expr.ElemRef _ -> failwith "Should not happen: a reference out of the left side of an assignment"
    | Expr.Var x -> (
        let env, line = env#gen_line x in
        let env, acc = env#lookup x in
        (*Printf.printf "Looking up %s -> %s\n" x (show(Value.designation) acc);*)
        match acc with
        | Value.Fun name ->
            ( env#register_call name,
              false,
              emit env (line @ [ PROTO (name, env#current_function) ]) )
        | _ -> (env, false, emit env (line @ [ LD acc ])))
    | Expr.Ref _ -> failwith "Should not happen: a reference out of the left side of an assignment"
    | Expr.Const n -> (env, false, emit env [ CONST n ])
    | Expr.String s -> (env, false, emit env [ STRING s ])
    (* "x = y" is the structural equality of the runtime, which no definition of the program can
       change: its compare is called as a builtin (Bcompare), not by the name compare, which a
       function of the program may have *)
    | Expr.Binop ("=", x, y) ->
        let lop, env = env#get_label in
        add_code
          (compile_list false lop env [ x; y ])
          lop false
          (emit env [ CALL (".compare", 2, false); CONST 0; BINOP "==" ])
    | Expr.Binop (op, x, y) ->
        let lop, env = env#get_label in
        add_code (compile_list false lop env [ x; y ]) lop false (emit env [ BINOP op ])
    | Expr.Call (f, args) -> (
        let lcall, env = env#get_label in
        match Expr.strip f with
        | Expr.Var name -> (
            let env, line = env#gen_line name in
            let env, acc = env#lookup name in
            env#check_implicit name acc;
            match acc with
            | Value.Fun fname ->
                (* a function of the unit, which may have the name of a variadic one of Std *)
                (match env#arity fname with
                | Some expected ->
                    check_call_arity name ~expected ~actual:(List.length args)
                | None -> check_vararg_call ~loc:(Loc.get name) fname (List.length args));
                let env = env#register_call fname in
                let env, f, code =
                  add_code
                    (compile_list false lcall env args)
                    lcall false
                    (emit env [ PCALLC (List.length args, tail) ])
                in
                (env, f, emit env (line @ [ PPROTO (fname, env#current_function) ]) @ code)
            | _ ->
                add_code
                  (compile_list false lcall env (f :: args))
                  lcall false
                  (emit env [ CALLC (List.length args, tail) ]))
        | _ ->
            add_code
              (compile_list false lcall env (f :: args))
              lcall false
              (emit env [ CALLC (List.length args, tail) ]))
    | Expr.Array xs ->
        let lar, env = env#get_label in
        add_code
          (compile_list false lar env xs)
          lar false
          (emit env [ CALL (".array", List.length xs, tail) ])
    | Expr.Sexp (t, xs) ->
        let lsexp, env = env#get_label in
        add_code
          (compile_list false lsexp env xs)
          lsexp false
          (emit env [ SEXP (t, List.length xs) ])
    | Expr.Elem (a, i) ->
        let lelem, env = env#get_label in
        add_code
          (compile_list false lelem env [ a; i ])
          lelem false
          (emit env [ ELEM (* CALL (".elem", 2, tail) *) ])
    | Expr.Assign (x, e) -> compile_assign l env env#names_level x e
    | Expr.Skip -> (env, false, [])
    | Expr.Seq (s1, s2) -> compile_list tail l env [ s1; s2 ]
    | Expr.If (c, s1, s2) ->
        compile_if l env c s1 s2 (fun env s -> compile_expr tail l env s)
    | Expr.While (c, s) ->
        let lexp, env = env#get_label in
        let loop, env = env#get_label in
        let cond, env = env#get_label in
        let in_loop = env#in_loop in
        let env = env#set_in_loop true in
        let env, fe, se = compile_expr false lexp env c in
        let env, _, s = compile_expr false cond env s in
        let env = env#set_in_loop in_loop in
        ( env,
          false,
          emit env [ JMP cond; FLABEL loop ] @ s @ emit env [ LABEL cond ] @ se
          @ emit env ((if fe then [ LABEL lexp ] else []) @ [ CJMP ("nz", loop) ]) )
    | Expr.DoWhile (s, c) ->
        let lexp, env = env#get_label in
        let loop, env = env#get_label in
        let check, env = env#get_label in
        let in_loop = env#in_loop in
        let env = env#set_in_loop true in
        let env, fe, se = compile_expr false lexp env c in
        let env, flag, body = compile_expr false check env s in
        let env = env#set_in_loop in_loop in
        ( env,
          false,
          emit env [ LABEL loop ] @ body
          @ emit env (if flag then [ LABEL check ] else [])
          @ se
          @ emit env ((if fe then [ LABEL lexp ] else []) @ [ CJMP ("nz", loop) ]) )
    | Expr.Leave -> (env, false, [])
    | Expr.Case (e, brs, loc, atr) ->
        compile_case l env e brs loc atr (fun env s -> compile_expr tail l env s)
  (* "if c then s1 else s2 fi", the branches compiled by branch *)
  and compile_if l env c s1 s2 branch =
    let le, env = env#get_label in
    let l2, env = env#get_label in
    let env, fe, se = compile_expr false le env c in
    (* only one branch is evaluated: the slots that one of them uses are not used before the other *)
    let used = env#used in
    let env, flag1, s1 = branch env s1 in
    let used1 = env#used in
    let env, flag2, s2 = branch (env#set_used used) s2 in
    let env = env#set_used (max used1 env#used) in
    ( env,
      true,
      se
      @ emit env ((if fe then [ LABEL le ] else []) @ [ CJMP ("z", l2) ])
      @ s1
      @ emit env ((if flag1 then [] else [ JMP l ]) @ [ LABEL l2 ])
      @ s2
      @ emit env (if flag2 then [] else [ JMP l ]) )
  (* "case e of brs esac", the bodies of the branches compiled by branch *)
  and compile_case l env e brs loc atr branch =
    let n = List.length brs - 1 in
    let lfail, env = env#get_label in
    let lexp, env = env#get_label in
    let env, fe, se = compile_expr false lexp env e in
    (* only one branch is evaluated: the slots that one of them uses are not used before another *)
    let used = env#used in
    let env, _, _, code, fail, used' =
      List.fold_left
        (fun ((env, lab, i, code, continue, used') as acc) (p, s) ->
          if continue then
            let env = env#set_used used in
            let (lfalse, env), jmp =
              if i = n then ((lfail, env), [])
              else (env#get_label, [ JMP l ])
            in
            let env, lfalse', pcode = pattern env lfalse p in
            let blab, env = env#get_label in
            let elab, env = env#get_label in
            let env = env#push_scope blab elab in
            let env, bindcode = bindings env p in
            let env, _, scode = branch env s in
            let env = env#pop_scope in
            ( env,
              Some lfalse,
              i + 1,
              (emit env
                 ((match lab with
                  | None -> [ SLABEL blab ]
                  | Some l -> [ SLABEL blab; LABEL l; DUP ])
                 @ pcode @ bindcode)
              @ scode @ emit env (jmp @ [ SLABEL elab ]))
              :: code,
              lfalse',
              max used' env#used )
          else acc)
        (env, None, 0, [], true, used) brs
    in
    let env = env#set_used used' in
    ( env,
      true,
      se
      @ emit env ((if fe then [ LABEL lexp ] else []) @ [ DUP ])
      @ (List.flatten @@ List.rev code)
      @ emit env
          ([ JMP l ]
          @
          if fail then [ LABEL lfail; FAIL (loc, atr != Expr.Void); JMP l ]
          else []) )
  (* a scope with the definitions ds and the body e, compiled by body *)
  and compile_scope env ds e body =
    let blab, env = env#get_label in
    let elab, env = env#get_label in
    let env = env#push_scope blab elab in
    let first, used = (env#local_index, env#used) in
    let read = lazy (read_before_assigned ds e) in
    let env, e, funs =
      List.fold_left
        (fun (env, e, funs) -> function
          | name, (m, `Fun (args, b)) ->
              (env#add_fun_name name m, e, (name, args, m, b) :: funs)
          | name, (m, `Variable None) -> (env#add_name name m Mut, e, funs)
          | name, (m, `Variable (Some v)) ->
              (* the store of the initial value is that of the definition "name = v", whose span the
                 value has (see Language.Definition) *)
              let init =
                match v with
                | Expr.Located (sp, v) -> Expr.Located (sp, Expr.Ignore (Expr.Assign (Expr.Ref name, v)))
                | v -> Expr.Ignore (Expr.Assign (Expr.Ref name, v))
              in
              (env#add_name name m Mut, Expr.Seq (init, e), funs))
        (env, e, []) (List.rev ds)
    in
    (* the interpreters do not link other units: an external name has no definition there. This is
       checked once the names are added, as in a local scope the error is the one of the compiled
       modes (see check_scope) *)
    if env#interpreted then
      List.iter
        (function
          | name, (`Extern, _) ->
              report_error ~loc:(Loc.get name)
                (Printf.sprintf
                   "external names (\"%s\") not supported in evaluation"
                   (Subst.subst name))
          | _ -> ())
        ds;
    let env =
      List.fold_left
        (fun env (name, args, m, b) -> env#add_fun name args m b)
        env funs
    in
    (* A variable holds 0 at every entry of its scope until it is assigned. The prologue of the
       function fills the frame with 0: a store is needed only for a variable which may be read
       before it is assigned and whose slot may hold an older value *)
    let env, zero =
      if env#in_loop || first < used then
        List.fold_left
          (fun (env, code) name ->
            let env, acc = env#lookup name in
            match acc with
            | Value.Local i when env#in_loop || i < used ->
                (env, code @ [ CONST 0; ST acc; DROP ])
            | _ -> (env, code))
          (env, []) (Lazy.force read)
      else (env, [])
    in
    let env, flag, code = body env e in
    (env#pop_scope, flag, emit env ([ SLABEL blab ] @ zero) @ code @ emit env [ SLABEL elab ])
  (* The assignment of e to the reference x, in the scope of the level level. The left side is
     evaluated first, up to the reference it designates (the condition of "if", the scrutinee and
     the branch of "case", the expressions before the last one of a sequence, the array and the
     index of an element), then e, then the value is stored, as in the interpreter: the assignment
     is pushed into the branches and onto the last expression of a sequence. The names of the
     scopes the left side enters are not visible in e (they are hidden while e is compiled), but
     the reference itself is in their scope *)
  and compile_assign l env level x e =
    let compile_rhs l env =
      let env, hidden = env#hide_scopes level in
      let env, flag, code = compile_expr false l env e in
      (env#unhide_scopes hidden, flag, code)
    in
    match x with
    | Expr.Ref x ->
        let lassn, env = env#get_label in
        let env, line = env#gen_line x in
        let env, acc = env#lookup x in
        check_assignable ~loc:(Loc.get x) x acc;
        (* the line of the assignment is before the code of the value, whose identifiers on the same
           line give no line of their own *)
        let env, flag, rhs = compile_rhs lassn env in
        add_code (env, flag, emit env line @ rhs) lassn false (emit env [ ST acc ])
    | Expr.ElemRef (a, i) ->
        let lassn, env = env#get_label in
        let la, env = env#get_label in
        let env, fa, sa = compile_expr false la env a in
        let li, env = env#get_label in
        let env, fi, si = compile_expr false li env i in
        let env, fe, se = compile_rhs lassn env in
        ( env,
          false,
          sa
          @ emit env (if fa then [ LABEL la ] else [])
          @ si
          @ emit env (if fi then [ LABEL li ] else [])
          @ se
          @ emit env ((if fe then [ LABEL lassn ] else []) @ [ STA ]) )
    | Expr.Seq (s1, s2) ->
        let ls, env = env#get_label in
        let env, flag1, s1 = compile_expr false ls env s1 in
        let env, flag2, s2 = compile_assign l env level s2 e in
        add_code (env, flag1, s1) ls flag2 s2
    | Expr.If (c, s1, s2) ->
        compile_if l env c s1 s2 (fun env s -> compile_assign l env level s e)
    | Expr.Scope (ds, s) ->
        compile_scope env ds s (fun env s -> compile_assign l env level s e)
    | Expr.Case (s, brs, loc, atr) ->
        compile_case l env s brs loc atr (fun env s ->
            compile_assign l env level s e)
    (* the store is the code of the assignment, not of the reference *)
    | Expr.Located (_, x) -> compile_assign l env level x e
    | _ ->
        failwith
          (Printf.sprintf "Should not happen: not a reference on the left side of an assignment: %s"
             (show Expr.t x))
  in
  let rec compile_fundef env ((name, args, stmt, _) as fd) =
    (* Printf.eprintf "Compile fundef: %s, state=%s\n" name (show(State.t) (show(Value.designation)) st);                *)
    (* Printf.eprintf "st (inner) = %s\n" (try show(Value.designation) @@ State.eval st "inner" with _ -> " not found"); *)
    let blab, env = env#get_label in
    let elab, env = env#get_label in
    let env = env#open_fun_scope blab elab fd in
    (*Printf.eprintf "Lookup: %s\n%!" (try show(Value.designation) @@ snd (env#lookup "inner") with _ -> "no inner..."); *)
    let env = List.fold_left (fun env arg -> env#add_arg arg) env args in
    let lend, env = env#get_end_label in
    (* the prologue and the epilogue are the code of the definition *)
    let span = Expr.span stmt in
    let env, _, code = compile_expr true lend (env#set_span span) stmt in
    let env, funcode = compile_fundefs [] env in
    (*Printf.eprintf "Function: %s, closure: %s\n%!" name (show(list) (show(Value.designation)) env#closure);*)
    let env = env#register_closure name in
    let nargs, nlocals, closure = (env#nargs, env#nlocals, env#closure) in
    let captured = env#captured in
    let env, scopes = env#close_fun_scope in
    let scopes = List.map (fun (s : scope) -> { s with captured }) scopes in
    let at is = List.map (fun i -> (i, span)) is in
    let code =
      (at
         [
           LABEL name;
           BEGIN (name, nargs, nlocals, closure, args, scopes);
           SLABEL blab;
         ]
      @ code
      @ at [ LABEL lend; SLABEL elab; END ])
      :: funcode
    in
    (env, code)
  and compile_fundefs acc env =
    match env#next_definition with
    | None -> (env, acc)
    | Some (env, def) ->
        let env, code = compile_fundef env def in
        compile_fundefs (acc @ code) env
  in
  let fix_closures env prg =
    let rec inner state = function
      | [] -> []
      | (BEGIN (f, na, l, c, a, s), sp) :: tl ->
          ( BEGIN
              (f, na, l, (try env#get_fun_closure f with Not_found -> c), a, s),
            sp )
          :: inner state tl
      | (PROTO (f, c), sp) :: tl ->
          (CLOSURE (f, env#get_closure (f, c)), sp) :: inner state tl
      | (PPROTO (f, c), sp) :: tl -> (
          match env#get_closure (f, c) with
          | [] -> inner (Some f :: state) tl
          | closure -> (CLOSURE (f, closure), sp) :: inner (None :: state) tl)
      | (PCALLC (n, tail), sp) :: tl -> (
          match state with
          | None :: state' -> (CALLC (n, tail), sp) :: inner state' tl
          | Some f :: state' -> (CALL (f, n, tail), sp) :: inner state' tl
          | _ ->
              failwith
                (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))
      | insn :: tl -> insn :: inner state tl
    in
    inner [] prg
  in
  (* the declarations and the code of the top level outside its expressions have no span *)
  let none is = List.map (fun i -> (i, None)) is in
  (* the warnings about the program are reported when it is compiled, or when an error stops it,
     in the order of the source (see Language.flush_warnings) *)
  Fun.protect ~finally:flush_warnings @@ fun () ->
  let env = new env cmd imports in
  let lend, env = env#get_label in
  let env, flag, code = compile_expr false lend env p in
  let code = if flag then code @ none [ LABEL lend ] else code in
  let topname = cmd#topname in
  let env, prg =
    compile_fundefs
      [
        none [
          LABEL topname;
          BEGIN
            ( topname,
              (* main of a program takes argc and argv; the VM calls the top of a unit with none *)
              (if topname = main_name && cmd#get_mode <> `BC then 2 else 0),
              env#nlocals,
              [],
              [],
              env#scopes );
        ]
        @ code @ none [ END ];
      ]
      env
  in
  let top_public =
    match cmd#get_mode with `BC -> [] | _ -> [ PUBLIC (topname, true) ]
  in
  let prg =
    none (List.map (fun i -> IMPORT i) imports @ top_public @ env#get_decls)
    @ List.flatten prg
  in
  (*Printf.eprintf "Before propagating closures:\n";
    Printf.eprintf "%s\n%!" env#show_funinfo;
  *)
  let env = env#propagate_closures in
  (*
  Printf.eprintf "After propagating closures:\n";
  Printf.eprintf "%s\n%!" env#show_funinfo;
   *)
  (*Printf.eprintf "Before fix:\n%s\n" (show_prg prg);  *)
  let prg = fix_closures env prg in
  (* the interpreter of the source (-i) only checks the program *)
  if cmd#get_mode <> `Eval then cmd#dump_SM prg;
  prg

(* The stack machine code of the program (see compile_spans) *)
let compile cmd prog = List.map fst (compile_spans cmd prog)
