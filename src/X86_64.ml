open GT
open Language
open SM
open Options

(* X86 codegeneration interface *)

type compilation_mode_t = { is_debug : bool; target_os : os_t }

(* A string literal of the assembler (GNU as or clang) holding exactly the bytes of s: a quote and a
   backslash are escaped, and any byte outside printable ASCII is written in octal *)
let asm_string s =
  let buf = Buffer.create (String.length s + 2) in
  Buffer.add_char buf '"';
  String.iter
    (function
      | ('"' | '\\') as c ->
          Buffer.add_char buf '\\';
          Buffer.add_char buf c
      | ' ' .. '~' as c -> Buffer.add_char buf c
      | c -> Buffer.add_string buf (Printf.sprintf "\\%03o" (Char.code c)))
    s;
  Buffer.add_char buf '"';
  Buffer.contents buf

(* Runs a program with arguments, each quoted for the shell, so that file names may contain any
   characters; its failure (it has reported the problem itself) is an error of the driver *)
let run_assembler prog args =
  let result = Sys.command (Filename.quote_command prog args) in
  if result <> 0 then
    raise
      (Toolchain_error
         (Printf.sprintf "the assembler or the linker (%s) failed with exit code %d" prog result))

module Register : sig
  type t

  val from_names : l8:string -> l64:string -> t
  val from_number : int -> t
  val of_8bit : t -> t
  val of_64bit : t -> t
  val show : t -> string
end = struct
  (* Other sizes skipped as they are not used *)
  type register_desc = { name8 : string; name64 : string }
  type t = string * register_desc

  let from_names ~l8 ~l64 = (l64, { name8 = l8; name64 = l64 })

  let from_number n =
    let name64 = Printf.sprintf "%%r%s" (string_of_int n) in
    let name8 = Printf.sprintf "%%r%sb" (string_of_int n) in
    (name64, { name8; name64 })

  let of_8bit (_, { name8; name64 }) = (name8, { name8; name64 })
  let of_64bit (_, { name8; name64 }) = (name64, { name8; name64 })
  let show (name, _) = name
end

module Registers : sig
  val rax : Register.t
  val rdi : Register.t
  val rsi : Register.t
  val rdx : Register.t
  val rcx : Register.t
  val rbp : Register.t
  val rsp : Register.t
  val r8 : Register.t
  val r9 : Register.t
  val r10 : Register.t
  val r11 : Register.t
  val r12 : Register.t
  val r13 : Register.t
  val r14 : Register.t
  val r15 : Register.t

  val argument_registers : Register.t array
  (** All of argument registers are caller-saved *)

  val extra_caller_saved_registers : Register.t array
  (** Caller saved registers that are not used for arguments *)
end = struct
  (* Caller-saved special registers *)
  let rax = Register.from_names ~l8:"%al" ~l64:"%rax"

  (* Caller-saved special and argument registers *)
  let rdx = Register.from_names ~l8:"%dl" ~l64:"%rdx"

  (* Caller-saved argument registers *)
  let rdi = Register.from_names ~l8:"%dil" ~l64:"%rdi"
  let rsi = Register.from_names ~l8:"%sil" ~l64:"%rsi"
  let rcx = Register.from_names ~l8:"%cl" ~l64:"%rcx"
  let r8 = Register.from_number 8
  let r9 = Register.from_number 9

  (* Extra caller-saved registers *)
  let r10 = Register.from_number 10
  let r11 = Register.from_number 11

  (* Callee-saved special registers *)
  let rbp = Register.from_names ~l8:"%bpl" ~l64:"%rbp"
  let rsp = Register.from_names ~l8:"%spl" ~l64:"%rsp"

  (* r12-15 registes are calee-saved in X86_64
     But we are using them as caller-save for simplicity
     This disallows calling Lama code from C
     While does not affects C calls from Lama *)
  let r12 = Register.from_number 12
  let r13 = Register.from_number 13
  let r14 = Register.from_number 14
  let r15 = Register.from_number 15
  let argument_registers = [| rdi; rsi; rdx; rcx; r8; r9 |]
  let extra_caller_saved_registers = [| r10; r11; r12; r13; r14 |]
end

(* Attributes of the named memory location addressing *)

(* External symbols have to be acessed through plt or GOTPCREL.
   While internal just using rip-based addressing. *)
type externality = I  (** Internal *) | E  (** External *)

(* External functions have to pe acessed through plt.
   While data through GOTPCREL. *)
type data_kind = F  (** Function *) | D  (** Data *)

(* For functions and string their value is their address.
   While for numbers is the value on this address. *)
type addressed = A  (** Address *) | V  (** Value *)

(* We need to distinguish the following operand types: *)
type opnd =
  | R of Register.t (* Hard register *)
  | S of int (* Position on the hardware stack *)
  | M of data_kind * externality * addressed * string
    (* Named memory location *)
  | C of string (* Named constant *)
  | L of int (* Immediate operand *)
  | B of int (* Boxed integer immediate: 2n + 1, computed in 64 bits *)
  | I of int * opnd (* Indirect operand with offset *)

type argument_location = Register of opnd | Stack

(* We need to know the word size to calculate offsets correctly *)
let word_size = 8

(* Boxing for numeric values: the boxed form of an integer near the bounds of its range does not fit
   into an OCaml int *)
let box n = Int64.(add (shift_left (of_int n) 1) 1L)

let as_register opnd =
  match opnd with R r -> r | _ -> failwith "as_register: not a register"

let rec show_opnd = function
  | R r -> Printf.sprintf "R %s" (Register.show r)
  | S i -> Printf.sprintf "S %d" i
  | L i -> Printf.sprintf "L %d" i
  | B n -> Printf.sprintf "B %d" n
  | I (i, o) -> Printf.sprintf "I %d %s" i (show_opnd o)
  | C s -> Printf.sprintf "C %s" s
  | M (e, d, a, s) ->
      Printf.sprintf "M %s %s %s %s"
        (match e with F -> "Function" | D -> "Data")
        (match d with I -> "Internal" | E -> "External")
        (match a with A -> "Address" | V -> "Value")
        s

(* For convenience we define the following synonyms for the registers: *)
let rax = R Registers.rax
let rdx = R Registers.rdx
let rbp = R Registers.rbp
let rsp = R Registers.rsp
let rdi = R Registers.rdi
let rsi = R Registers.rsi
let rcx = R Registers.rcx
let r8 = R Registers.r8
let r9 = R Registers.r9
let r10 = R Registers.r10
let r11 = R Registers.r11
let r12 = R Registers.r12
let r13 = R Registers.r13
let r14 = R Registers.r14
let r15 = R Registers.r15

(* Value that could be used to fill unused stack locations.
   Garbage is not allowed as it will affect GC. *)
let filler = M (D, I, V, "filler")

(* Now x86 instruction (we do not need all of them): *)
type instr =
  (* copies a value from the first to the second operand   *)
  | Mov of opnd * opnd
  (* loads an address of the first operand into the second *)
  | Lea of opnd * opnd
  (* makes a binary operation; note, the first operand
     designates x86 operator, not the source language one *)
  | Binop of string * opnd * opnd
  (* x86 integer division, see instruction set reference   *)
  | IDiv of opnd
  (* see instruction set reference                         *)
  | Cltd
  (* sets a value from flags; the first operand is the
     suffix, which determines the value being set, the
     the second --- (sub)register name *)
  | Set of string * Register.t
  (* pushes the operand on the hardware stack              *)
  | Push of opnd
  (* pops from the hardware stack to the operand           *)
  | Pop of opnd
  (* call a function by a name                             *)
  | Call of string
  (* call a function by indirect address                   *)
  | CallI of opnd
  (* returns from a function                               *)
  | Ret
  (* a label in the code                                   *)
  | Label of string
  (* a conditional jump                                    *)
  | CJmp of string * string
  (* a non-conditional jump by a name                      *)
  | Jmp of string
  (* a non-conditional jump by indirect address            *)
  | JmpI of opnd
  (* directive                                             *)
  | Meta of string
  (* arithmetic correction: decrement                      *)
  | Dec of opnd
  (* arithmetic correction: or 0x0001                      *)
  | Or1 of opnd
  (* arithmetic correction: shl 1                          *)
  | Sal1 of opnd
  (* arithmetic correction: shr 1                          *)
  | Sar1 of opnd
  | Repmovsl

let stack_offset i =
  if i >= 0 then (i + 1) * word_size else (-i + 1) * word_size

(* Instruction printer *)
let show env instr =
  let rec opnd = function
    | R r -> Register.show r
    | S i ->
        if i >= 0 then Printf.sprintf "-%d(%%rbp)" (stack_offset i)
        else Printf.sprintf "%d(%%rbp)" (stack_offset i)
    | M (_, I, _, s) -> Printf.sprintf "%s(%%rip)" (env#prefixed s)
    | M (F, E, _, s) -> Printf.sprintf "%s(%%rip)" (env#prefixed s)
    | M (D, E, _, s) -> Printf.sprintf "%s@GOTPCREL(%%rip)" (env#prefixed s)
    | C s -> Printf.sprintf "$%s" (env#prefixed s)
    | L i -> Printf.sprintf "$%d" i
    | B n -> Printf.sprintf "$%Ld" (box n)
    | I (0, x) -> Printf.sprintf "(%s)" (opnd x)
    | I (n, x) -> Printf.sprintf "%d(%s)" n (opnd x)
  in
  let binop = function
    | "+" -> "addq"
    | "-" -> "subq"
    | "*" -> "imulq"
    | "&&" -> "andq"
    | "!!" -> "orq"
    | "^" -> "xorq"
    | "cmp" -> "cmpq"
    | "test" -> "test"
    | _ -> failwith "unknown binary operator"
  in
  match instr with
  | Cltd -> "\tcqo"
  | Set (suf, r) ->
      Printf.sprintf "\tset%s\t%s" suf (Register.show (Register.of_8bit r))
  | IDiv s1 -> Printf.sprintf "\tidivq\t%s" (opnd s1)
  | Binop (op, s1, s2) ->
      Printf.sprintf "\t%s\t%s,\t%s" (binop op) (opnd s1) (opnd s2)
  | Mov ((M (_, _, A, _) as x), y) | Lea (x, y) ->
      Printf.sprintf "\tleaq\t%s,\t%s" (opnd x) (opnd y)
  | Mov (s1, s2) -> Printf.sprintf "\tmovq\t%s,\t%s" (opnd s1) (opnd s2)
  | Push s -> Printf.sprintf "\tpushq\t%s" (opnd s)
  | Pop s -> Printf.sprintf "\tpopq\t%s" (opnd s)
  | Ret -> "\tret"
  | Call p -> Printf.sprintf "\tcall\t%s" (env#prefixed p)
  | CallI o -> Printf.sprintf "\tcall\t*(%s)" (opnd o)
  | Label l -> Printf.sprintf "%s:\n" (env#prefixed l)
  | Jmp l -> Printf.sprintf "\tjmp\t%s" (env#prefixed l)
  | JmpI o -> Printf.sprintf "\tjmp\t*(%s)" (opnd o)
  | CJmp (s, l) -> Printf.sprintf "\tj%s\t%s" s (env#prefixed l)
  | Meta s -> Printf.sprintf "%s\n" s
  | Dec s -> Printf.sprintf "\tdecq\t%s" (opnd s)
  | Or1 s -> Printf.sprintf "\torq\t$0x0001,\t%s" (opnd s)
  | Sal1 s -> Printf.sprintf "\tsalq\t%s" (opnd s)
  | Sar1 s -> Printf.sprintf "\tsarq\t%s" (opnd s)
  | Repmovsl -> Printf.sprintf "\trep movsq\t"

(* Most of instructions have constraints on memory operands *)
let in_memory = function M _ | S _ | I _ -> true | C _ | R _ | L _ | B _ -> false

let mov x s =
  (* Immediates are sign-extended 32-bit values, except in a move to a register *)
  let big_numeric_literal =
    let fits n =
      Int64.(compare n (of_int32 Int32.min_int) >= 0 && compare n (of_int32 Int32.max_int) <= 0)
    in
    function L num -> not (fits (Int64.of_int num)) | B n -> not (fits (box n)) | _ -> false
  in
  if x = s then []
  else if
    (in_memory x && in_memory s)
    || (big_numeric_literal x && (in_memory x || in_memory s))
  then [ Mov (x, rax); Mov (rax, s) ]
  else [ Mov (x, s) ]

(* The DWARF numbers of the registers *)
let dwarf_register r =
  match Register.show r with
  | "%rax" -> 0
  | "%rdx" -> 1
  | "%rcx" -> 2
  | "%rbx" -> 3
  | "%rsi" -> 4
  | "%rdi" -> 5
  | "%rbp" -> 6
  | "%rsp" -> 7
  | r -> Scanf.sscanf r "%%r%d" Fun.id

(* For the debug information (-g): a range of the code of a function, between two labels, where the
   code takes registers that hold variables (the arguments of the function in the argument registers
   and its closure in r15) for something else, and where the values of the variables are then: in the
   word number k pushed below the frame, in another register or slot, or nowhere *)
type dbg_place = Pushed of int | Moved of opnd | Lost
type dbg_region = { first : string; last : string; moved : (opnd * dbg_place) list }

(*
  Compile binary operation

  compile_binop : env -> string -> env * instr list
 *)
let compile_binop env op =
  let suffix = function
    | "<" -> "l"
    | "<=" -> "le"
    | "==" -> "e"
    | "!=" -> "ne"
    | ">=" -> "ge"
    | ">" -> "g"
    | _ -> failwith "unknown operator"
  in
  let x, y = env#peek2 in
  (* An operand is never untagged in its slot in the frame: the slot keeps its word after the
     operation, the GC scans the whole frame, and an untagged integer there may look like a pointer
     into the heap. The operands are untagged in scratch registers instead *)
  (* For binary operations requiring no extra register *)
  let without_extra op =
    let _x, env = env#pop in
    (env, op ())
  in
  (* For the division: idiv takes rax and rdx, rdx is saved in a free slot above the operands if it
     holds an argument. The divisor is untagged in place if it is in a register, which is dead after
     the division and is not saved anywhere. A divisor is spilled to the frame only if all the
     registers of the symbolic stack are in use; then it is untagged in r10, whose value is saved in
     another free slot for the time of the division *)
  let with_divisor env op =
    let saved =
      (if env#rdx_in_use then [ rdx ] else [])
      @ if in_memory x then [ r10 ] else []
    in
    let divisor = if in_memory x then r10 else x in
    let env, slots =
      List.fold_left
        (fun (env, slots) _ ->
          let slot, env = env#allocate in
          (env, slots @ [ slot ]))
        (env, []) saved
    in
    let env = List.fold_left (fun env _ -> snd env#pop) env saved in
    let _x, env = env#pop in
    (* rdx, which may hold an argument, is in its slot for the time of the division *)
    let env, division =
      env#dbg_region (List.map2 (fun r slot -> (r, Moved slot)) saved slots) (op divisor)
    in
    ( env,
      List.map2 (fun r slot -> Mov (r, slot)) saved slots
      @ division
      @ List.map2 (fun r slot -> Mov (slot, r)) saved slots )
  in
  (* For binary operations requiring any extra register: rdx if all the registers of the symbolic
     stack are in use. It is saved in the free slot if it holds an argument; otherwise it may hold
     any word, such as the untagged remainder of a division, which must not get into the frame *)
  let with_extra op =
    let extra, env = env#allocate in
    let _extra, env = env#pop in
    let _x, env = env#pop in
    if in_memory extra then
      if env#rdx_in_use then
        let env, code = env#dbg_region [ (rdx, Moved extra) ] (op rdx) in
        (env, [ Mov (rdx, extra) ] @ code @ [ Mov (extra, rdx) ])
      else (env, op rdx)
    else (env, op extra)
  in
  (* Copies the divisor x to the register divisor, untags it there and fails if it is zero: sar
     sets the zero flag. The stack is aligned for the call, as everywhere in the body of a
     function *)
  let unbox_divisor env =
    let message, env = env#string "division by zero\n" in
    let nonzero, env = env#check_label in
    (* the failure takes rdi, which may hold an argument *)
    let env, failure =
      env#dbg_region [ (rdi, Lost) ]
        [ Mov (message, rdi); Binop ("^", rax, rax); Call "failure" ]
    in
    ( env,
      fun divisor ->
        mov x divisor
        @ [ Sar1 divisor; CJmp ("nz", nonzero) ]
        @ failure
        @ [ Label nonzero ] )
  in
  match op with
  | "/" ->
      let env, unbox_divisor = unbox_divisor env in
      with_divisor env (fun divisor ->
          [ Mov (y, rax); Sar1 rax; Binop ("^", rdx, rdx); Cltd ]
          @ unbox_divisor divisor
          @ [ IDiv divisor; Sal1 rax; Or1 rax; Mov (rax, y) ])
  | "%" ->
      let env, unbox_divisor = unbox_divisor env in
      with_divisor env (fun divisor ->
          [ Mov (y, rax); Sar1 rax; Cltd ]
          @ unbox_divisor divisor
          @ [ IDiv divisor; Sal1 rdx; Or1 rdx; Mov (rdx, y) ])
  | "<" | "<=" | "==" | "!=" | ">=" | ">" ->
      if in_memory x then
        with_extra (fun extra ->
            [
              Binop ("^", rax, rax);
              Mov (x, extra);
              Binop ("cmp", extra, y);
              Set (suffix op, Registers.rax);
              Sal1 rax;
              Or1 rax;
              Mov (rax, y);
            ])
      else
        without_extra (fun () ->
            [
              Binop ("^", rax, rax);
              Binop ("cmp", x, y);
              Set (suffix op, Registers.rax);
              Sal1 rax;
              Or1 rax;
              Mov (rax, y);
            ])
  | "*" ->
      without_extra (fun () ->
          if in_memory y then
            [
              Dec y;
              Mov (x, rax);
              Sar1 rax;
              Binop (op, y, rax);
              Or1 rax;
              Mov (rax, y);
            ]
          else [ Dec y; Mov (x, rax); Sar1 rax; Binop (op, rax, y); Or1 y ])
  | "&&" ->
      (* dec sets the zero flag for an operand equal to boxed 0 *)
      with_extra (fun extra ->
          [
            Mov (x, rax);
            Dec rax;
            Mov (L 0, rax);
            Set ("ne", Registers.rax);
            Mov (y, extra);
            Dec extra;
            Mov (L 0, extra);
            Set ("ne", as_register extra);
            Binop (op, extra, rax);
            Set ("ne", Registers.rax);
            Sal1 rax;
            Or1 rax;
            Mov (rax, y);
          ])
  | "!!" ->
      (* untags x | y, that is, (x >> 1) | (y >> 1): sar sets the zero flag *)
      without_extra (fun () ->
          [
            Mov (y, rax);
            Binop (op, x, rax);
            Sar1 rax;
            Mov (L 0, rax);
            Set ("ne", Registers.rax);
            Sal1 rax;
            Or1 rax;
            Mov (rax, y);
          ])
  | "+" ->
      without_extra (fun () ->
          if in_memory x && in_memory y then
            [ Mov (x, rax); Dec rax; Binop ("+", rax, y) ]
          else [ Binop (op, x, y); Dec y ])
  | "-" ->
      without_extra (fun () ->
          if in_memory x && in_memory y then
            [ Mov (x, rax); Binop (op, rax, y); Or1 y ]
          else [ Binop (op, x, y); Or1 y ])
  | _ ->
      failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

let normal_label = "L"
let builtin_label = "B"
let global_label = "global_"
let labeled s = normal_label ^ s
let labeled_builtin s = builtin_label ^ s
let labeled_global s = global_label ^ s

(* The label of the top-level code of a program, SM.main_name: the entry point *)
let main_label = "main"

(* The labels inside the code of a function, whose label is f, and the symbols for the size of its
   frame (here and in X86_32.ml). They are local to the assembler file, ".L", so that no label that
   a name in the program makes is one of them: a function or a global variable has a label that
   starts with a letter ("L", "global_", main or Init<unit>) *)
let argc_correct_label f = ".L" ^ f ^ "_argc_correct"
let epilogue_label f = ".L" ^ f ^ "_epilogue"
let size_label f = ".L" ^ f ^ "_SIZE"
let allocated_size_label f = ".LS" ^ f ^ "_SIZE"

(* a label after the last instruction of the function, for the debug information *)
let end_label f = ".L" ^ f ^ "_end"

(* For pointers to be marked by GC as alive they have to be located on the stack.
   As we do not have control where does the C compiler locate them in the moment of GC,
   we have to explicitly locate them on the stack.
   And to the runtime function we are passing a reference to their location. *)
let safepoint_functions =
  [
    labeled "s__Infix_58";
    labeled "substring";
    labeled "clone";
    labeled_builtin "string";
    labeled "stringcat";
    labeled "string";
    labeled_builtin "closure";
    labeled_builtin "array";
    labeled_builtin "sexp";
    labeled "i__Infix_4343";
    (* "makeArray"; not required as do not have ptr arguments *)
    (* "makeString"; not required as do not have ptr arguments *)
    (* "getEnv", not required as do not have ptr arguments *)
    (* "set_args", not required as do not have ptr arguments *)
    (* Lsprintf, or Bsprintf is an extra dirty hack that probably works *)
  ]

(* Whether the function asm_name is one of the runtime, to which the special treatment of the lists
   here applies: a builtin, or an external function. A function of the program may have the name of
   a function of Std, which it shadows (it is not external then): it is an ordinary Lama function *)
let is_runtime_function ~is_extern asm_name =
  asm_name.[0] = builtin_label.[0] || is_extern

(* The entry of a closure of the function asm_name. A runtime function that takes its arguments as an
   array (safepoint_functions) gets them so in a direct call; a closure is called as any Lama
   function, with the arguments one by one, so the closure of such a function has an entry in the
   runtime that takes them so and calls it *)
let closure_entry ~is_extern asm_name =
  if is_extern && List.mem asm_name safepoint_functions && asm_name.[0] <> builtin_label.[0]
  then labeled_builtin ("closure_" ^ asm_name)
  else asm_name

(* The entry of the closures of the function asm_name of the runtime: see closure_stubs. Every unit
   that makes such a closure defines this symbol, and the program has one of them
   (shared_symbol_directives), so that the closures of a function of the runtime have the same code
   in every unit, as those of a function of Lama. No other symbol has this name: the label of a
   function or a variable of Lama and a name of the runtime (C) have no dot, the top-level code of a
   unit is Init<unit>, a label inside a function starts with ".L" *)
let closure_stub_label asm_name = asm_name ^ ".closure"

(* The symbol of the tag of the S-expressions with the constructor name (see runtime/runtime.h): it
   holds the name, and the tag of these S-expressions is its address. Every unit that makes or
   matches such an S-expression defines this symbol, and the program has one of them
   (shared_symbol_directives): the tags of the S-expressions made in different units, and in the
   runtime (cons, the tag of the lists), are equal, and different names have different symbols. A
   quote in the name is a dollar sign, as in the labels made of the names of functions and variables
   (a constructor name has no dollar sign). No other symbol has this name: a name of the runtime (C)
   and a label made of a name of Lama have no dot, the entries of the closures of the functions of
   the runtime end with ".closure" (closure_stub_label), a label inside a function starts with
   ".L" *)
let tag_symbol name = String.map (function '\'' -> '$' | c -> c) name ^ ".tag"

(* The directives that make a symbol, which the code of several units of a program defines, one
   symbol of the program: a weak definition, of which the linker keeps one and to which every
   reference resolves, hidden outside the program (not exported by an executable or a shared
   library) *)
let shared_symbol_directives (target_os : os_t) symbol =
  List.map
    (fun d -> Printf.sprintf "\t%s\t%s" d symbol)
    (match target_os with
    | Linux -> [ ".weak"; ".hidden" ]
    | Darwin -> [ ".globl"; ".weak_definition"; ".private_extern" ])

(* The format of the failure of a call with a wrong number of arguments, as the runtime prints it *)
let arity_failure_format =
  "Function %s called with incorrect arguments count. Expected: %d. Actual: %d\n"

(* The check of the number of the arguments n in the entry of the closures of a function of the runtime
   with the arity given by SM.runtime_arities: the format of its failure, the number it compares n
   with, and the condition of the jump to the function. A variadic function needs at least the
   arguments before the variadic ones *)
let closure_arity_check = function
  | `Exactly n -> (arity_failure_format, n, "e")
  | `At_least n ->
      ( "Function %s called with incorrect arguments count. Expected: at least %d. Actual: %d\n",
        n,
        "ge" )

(* The layout of an object of the runtime, which the code checks before it calls a value: the header
   is the word header_offset bytes below the contents, its 3 low bits are the tag. The runtime asserts
   it at compile time, see __gc_heap_begin in runtime/gc.c *)
let header_offset = 2 * word_size
let closure_tag = 7

(* Checks that the value in r15, about to be called, is a closure, as the VM does: a word-aligned
   pointer (a boxed integer is odd) whose header is in the committed heap, [__gc_heap_begin,
   __gc_heap_end), which the runtime exports, and has the tag of a closure; otherwise calls
   Bcall_failure, which reports the value and exits. The header is read only if it is in the heap:
   the value may be any pointer, such as a FILE* from fopen. Clobbers rax, writes nothing to the
   stack; the stack is aligned for the call there, as for the call of the value *)
let check_closure env =
  let fail, env = env#check_label in
  let ok, env = env#check_label in
  ( env,
    [
      Binop ("test", L (word_size - 1), r15);
      CJmp ("nz", fail);
      Lea (I (-header_offset, r15), rax);
      Binop ("cmp", M (D, I, V, "__gc_heap_begin"), rax);
      CJmp ("b", fail);
      Binop ("cmp", M (D, I, V, "__gc_heap_end"), rax);
      CJmp ("ae", fail);
      Mov (I (0, rax), rax);
      Binop ("&&", L closure_tag, rax);
      Binop ("cmp", L closure_tag, rax);
      CJmp ("e", ok);
      Label fail;
      Mov (r15, rdi);
      Call "Bcall_failure";
      Label ok;
    ] )

(* DWARF call frame information (CFI), from which a debugger and the unwinder of the runtime (the
   backtrace of the handler of SIGSEGV) find the frame of the caller. After the prologue of a function
   (push %rbp; mov %rsp, %rbp) the canonical frame address (CFA), the value of %rsp before the call,
   is %rbp + 16 until the epilogue. It is not emitted for macOS: there the internal labels of a
   function are symbols, and the assembler cannot compute the CFI advances across them *)
let opt_cfi env cfi =
  match env#mode.target_os with
  | Darwin -> []
  | Linux -> List.map (fun d -> Meta ("\t" ^ d)) cfi

let compile_call env ?fname nargs tail =
  let fname =
    Option.map
      (fun fname ->
        match fname.[0] with
        | '.' -> labeled_builtin (String.sub fname 1 (String.length fname - 1))
        | _ -> fname)
      fname
  in
  let is_runtime fname =
    is_runtime_function ~is_extern:(env#is_external fname) fname
  in
  let safepoint_call =
    match fname with
    | Some fname -> List.mem fname safepoint_functions && is_runtime fname
    | None -> false
  in
  (* A call of a variadic function of the runtime by its name is a tail call too: the C function
     takes the variadic arguments unboxed, so it is called through a wrapper in printf.S, which
     unboxes them; the wrapper takes the number of all the arguments in r11, as any function does,
     and a tail call sets it as a call does *)
  let tail_call_optimization_applicable =
    let allowed_function =
      match fname with Some fname -> fname.[0] <> 'B' | None -> true
    in
    let same_arguments_count = env#nargs = nargs in
    tail && allowed_function && same_arguments_count
  in
  let compile_tail_call env fname nargs =
    let rec push_args env acc = function
      | 0 -> (env, acc)
      | n ->
          let x, env = env#pop in
          push_args env (mov x (env#loc (Value.Arg (n - 1))) @ acc) (n - 1)
    in
    let env, pushs = push_args env [] nargs in
    (* the closure is loaded and checked in the frame: its slot may be in the frame, and the stack
       is aligned there for the call in the check *)
    let env, setup_closure =
      match fname with
      | Some _ -> (env, [])
      | None ->
          let closure, env = env#pop in
          let env, check = check_closure env in
          (env, Mov (closure, r15) :: check)
    in
    let add_argc_counter = [ Mov (L nargs, r11) ] in
    let jump =
      match fname with Some fname -> [ Jmp fname ] | None -> [ JmpI r15 ]
    in
    let _, env = env#allocate in
    (* the frame is left before the jump: the CFA is %rsp + 8 there, and %rbp + 16 again in the code
       after the jump. The arguments of the call replace those of the function *)
    let env, code =
      env#dbg_region
        (List.map (fun r -> (r, Lost)) env#variable_registers)
        (pushs @ setup_closure
        @ [ Mov (rbp, rsp) ]
        @ opt_cfi env [ ".cfi_remember_state" ]
        @ [ Pop rbp ]
        @ opt_cfi env [ ".cfi_def_cfa %rsp, 8" ]
        @ add_argc_counter @ jump)
    in
    (env, code @ opt_cfi env [ ".cfi_restore_state" ])
  in
  let compile_common_call env fname nargs =
    let setup_arguments env nargs =
      let rec pop_arguments env acc = function
        | 0 -> (env, acc)
        | n ->
            let x, env = env#pop in
            pop_arguments env (x :: acc) (n - 1)
      in
      let move_arguments args arg_locs =
        List.fold_left2
          (fun acc arg arg_loc ->
            match arg_loc with
            | Register r -> Mov (arg, r) :: acc
            | Stack -> Push arg :: acc)
          [] args arg_locs
      in
      let env, args = pop_arguments env [] nargs in
      let arg_locs, stack_slots = env#arguments_locations (List.length args) in
      let setup_args_code = move_arguments args arg_locs in
      (stack_slots, env, setup_args_code)
    in
    let protect_registers env =
      let pushr, popr =
        List.split @@ List.map (fun r -> (Push r, Pop r)) env#live_registers
      in
      if env#has_closure then (Push r15 :: pushr, Pop r15 :: popr)
      else (pushr, popr)
    in
    let align_stack saved_registers stack_arguments =
      let aligned = (saved_registers + stack_arguments) mod 2 == 0 in
      if aligned && stack_arguments = 0 then ([], [])
      else if aligned then
        ([], [ Binop ("+", L (word_size * stack_arguments), rsp) ])
      else
        ( [ Push filler ],
          [ Binop ("+", L (word_size * (1 + stack_arguments)), rsp) ] )
    in
    let setup_closure env =
      match fname with
      | Some _ -> (env, [])
      | None ->
          let closure, env = env#pop in
          let env, check = check_closure env in
          (env, Mov (closure, r15) :: check)
    in
    let call env fname =
      match fname with
      | Some fname -> (env, [ Call fname ])
      | None -> (env, [ CallI r15 ])
    in
    let move_result env =
      let y, env = env#allocate in
      (env, [ Mov (rax, y) ])
    in
    (* The number of the arguments: checked in the prologue of a Lama function, and used by the
       wrappers of the variadic functions in printf.S, which may also be called as closures *)
    let add_argc_counter = [ Mov (L nargs, r11) ] in
    let stack_slots, env, setup_args_code = setup_arguments env nargs in
    let push_registers, pop_registers = protect_registers env in
    let align_prologue, align_epilogue =
      align_stack (List.length push_registers) stack_slots
    in
    let env, setup_closure = setup_closure env in
    let env, call = call env fname in
    let env, move_result = move_result env in
    let env, saved =
      env#dbg_saved push_registers
        (align_prologue @ setup_args_code @ setup_closure @ add_argc_counter @ call
       @ align_epilogue @ List.rev pop_registers)
    in
    (env, push_registers @ saved @ move_result)
  in
  let compile_safe_point_call env fname nargs =
    let setup_arguments env nargs =
      let rec pop_arguments env acc = function
        | 0 -> (env, acc)
        | n ->
            let x, env = env#pop in
            pop_arguments env (x :: acc) (n - 1)
      in
      let env, args = pop_arguments env [] nargs in
      let setup_args_code = List.map (fun arg -> Push arg) @@ List.rev args in
      let setup_args_code = setup_args_code @ [ Mov (rsp, rdi) ] in
      let setup_args_code =
        if fname = labeled_builtin "closure" then
          setup_args_code @ [ Mov (B (nargs - 1), rsi) ]
        else if
          fname = labeled_builtin "sexp" || fname = labeled_builtin "array"
        then setup_args_code @ [ Mov (B nargs, rsi) ]
        else setup_args_code
      in
      (nargs, env, setup_args_code)
    in
    let protect_registers env =
      let pushr, popr =
        List.split @@ List.map (fun r -> (Push r, Pop r)) env#live_registers
      in
      if env#has_closure then (Push r15 :: pushr, Pop r15 :: popr)
      else (pushr, popr)
    in
    let align_stack saved_registers stack_arguments =
      let aligned = (saved_registers + stack_arguments) mod 2 == 0 in
      if aligned && stack_arguments = 0 then ([], [])
      else if aligned then
        ([], [ Binop ("+", L (word_size * stack_arguments), rsp) ])
      else
        ( [ Push filler ],
          [ Binop ("+", L (word_size * (1 + stack_arguments)), rsp) ] )
    in
    let call env fname = (env, [ Call fname ]) in
    let move_result env =
      let y, env = env#allocate in
      (env, [ Mov (rax, y) ])
    in
    let stack_slots, env, setup_args_code = setup_arguments env nargs in
    let push_registers, pop_registers = protect_registers env in
    let align_prologue, align_epilogue =
      align_stack (List.length push_registers) stack_slots
    in
    let env, call = call env fname in
    let env, move_result = move_result env in
    let env, saved =
      env#dbg_saved push_registers
        (align_prologue @ setup_args_code @ call @ align_epilogue @ List.rev pop_registers)
    in
    (env, push_registers @ saved @ move_result)
  in
  if safepoint_call then compile_safe_point_call env (Option.get fname) nargs
  else if tail_call_optimization_applicable then
    compile_tail_call env fname nargs
  else compile_common_call env fname nargs

(* The directives of ELF (the type and the size of a symbol), for Linux only *)
let opt_elf env directives =
  match env#mode.target_os with Darwin -> [] | Linux -> directives

(* Symbolic stack machine evaluator

     compile : env -> prg -> env * instr list

   Take an environment, a stack machine program, and returns a pair ---
   the updated environment and the list of x86 instructions
*)
let compile cmd env imports code =
  let runtime_arities = SM.runtime_arities cmd in
  let rec compile' env scode =
    match scode with
    | [] -> (env, [])
    | instr :: scode' ->
        let stack_state = if env#mode.is_debug then env#show_stack else "" in
        let env', code' =
          if env#is_barrier then
            match instr with
            | LABEL s ->
                if env#has_stack s then
                  (env#drop_barrier#retrieve_stack s, [ Label (env#asm_name s) ])
                else (env#drop_stack, [])
            | FLABEL s -> (env#drop_barrier, [ Label (env#asm_name s) ])
            | SLABEL s -> (env, [ Label (env#asm_name s) ])
            | _ -> (env, [])
          else
            match instr with
            | PUBLIC (name, is_fun) ->
                let asm_name = if is_fun then env#asm_name name else labeled_global name in
                (* a public variable is defined by its unit even if the unit does not use it (unless
                   it is external: see the globals) *)
                let env = if is_fun then env else env#variable (Value.Global name) in
                (env#register_public asm_name, [])
            | EXTERN (name, is_fun) ->
                let asm_name = if is_fun then env#asm_name name else labeled_global name in
                (env#register_extern asm_name, [])
            | IMPORT _ -> (env, [])
            | CLOSURE (name, closure) ->
                let asm_name = env#asm_name name in
                let ext = if env#is_external asm_name then E else I in
                (* a function of the runtime checks the number of the arguments in the entry of its
                   closures (not one of the unit with the same name, which is not external) *)
                let address, env =
                  match List.assoc_opt name runtime_arities with
                  | Some arity when ext = E && closure = [] ->
                      (M (F, I, A, closure_stub_label asm_name), env#closure_stub asm_name name arity)
                  | _ -> (M (F, ext, A, closure_entry ~is_extern:(ext = E) asm_name), env)
                in
                let l, env = env#allocate in
                let env, push_closure_code =
                  List.fold_left
                    (fun (env, code) c ->
                      let cr, env = env#allocate in
                      (env, mov (env#loc c) cr @ code))
                    (env, []) closure
                in
                let env, call_code =
                  compile_call env ~fname:".closure"
                    (1 + List.length closure)
                    false
                in
                (env, push_closure_code @ mov address l @ call_code)
            | CONST n ->
                let s, env' = env#allocate in
                (env', mov (B n) s)
            | STRING s ->
                let addr, env = env#string s in
                let l, env = env#allocate in
                let env, call = compile_call env ~fname:".string" 1 false in
                (env, mov addr l @ call)
            | LDA _ ->
                failwith
                  "Should not happen. Indirect assignemts are temporarily \
                   prohibited."
            (*
                let s, env' = (env#variable x)#allocate in
                let s', env'' = env'#allocate in
                let loc_x = env'#loc x in
                match loc_x with
                | R _ ->
                    failwith
                      "We are not able to take an address of a register. This \
                       is the known limitation of 64-bit compiler. If you \
                       encountered this issue, just do not use indirect \
                       assignment :("
                | _ ->
                    ();
                    (env'', [ Lea (loc_x, rax); Mov (rax, s); Mov (rax, s') ])*)
            | LD x -> (
                let s, env' = (env#variable x)#allocate in
                ( env',
                  match s with
                  | S _ | M _ -> [ Mov (env'#loc x, rax); Mov (rax, s) ]
                  | _ -> [ Mov (env'#loc x, s) ] ))
            | ST x -> (
                let env' = env#variable x in
                let s = env'#peek in
                ( env',
                  match s with
                  | S _ | M _ -> [ Mov (s, rax); Mov (rax, env'#loc x) ]
                  | _ -> [ Mov (s, env'#loc x) ] ))
            | STA -> compile_call env ~fname:".sta" 3 false
            | STI ->
                failwith
                  "Should not happen. Indirect assignemts are temporarily \
                   prohibited."
                (*
                let v, env = env#pop in
                let x = env#peek in
                ( env,
                  match x with
                  | S _ | M _ ->
                      [
                        Mov (v, rdx);
                        Mov (x, rax);
                        Mov (rdx, I (0, rax));
                        Mov (rdx, x);
                      ]
                  | _ -> [ Mov (v, rax); Mov (rax, I (0, x)); Mov (rax, x) ] )*)
            | BINOP op -> compile_binop env op
            | LABEL s | FLABEL s | SLABEL s -> (env, [ Label (env#asm_name s) ])
            | JMP l -> ((env#set_stack l)#set_barrier, [ Jmp (env#asm_name l) ])
            | CJMP (s, l) ->
                (* the condition is untagged in rax, not in its slot: see compile_binop *)
                let x, env = env#pop in
                ( env#set_stack l,
                  [
                    Mov (x, rax);
                    Sar1 rax;
                    Binop ("cmp", L 0, rax);
                    CJmp (s, env#asm_name l);
                  ] )
            | BEGIN (f, nargs, nlocals, closure, args, scopes) ->
                let asm_f = env#asm_name f in
                env#assert_empty_stack;
                let has_closure = closure <> [] in
                let env = env#enter asm_f nargs nlocals has_closure in
                let env = env#dbg_enter f args scopes in
                (* the source line of the function: its first one *)
                let line =
                  let rec first = function
                    | LINE n :: _ -> Some n
                    | (END | BEGIN _) :: _ | [] -> None
                    | _ :: code -> first code
                  in
                  first scode'
                in
                (* the failure does not return: it saves no register, the arguments are lost there;
                   the stack is aligned for the call, as everywhere in the body of a function *)
                let env, check_argc =
                  if f = cmd#topname then (env, [])
                  else
                    let argc_correct_label = argc_correct_label asm_f in
                    let pat_addr, env = env#string arity_failure_format in
                    let name_addr, env = env#string (Subst.subst f) in
                    let env, fail_call =
                      env#dbg_region
                        (List.map (fun r -> (r, Lost)) env#variable_registers)
                        [
                          Mov (r11, rcx);
                          Mov (L nargs, rdx);
                          Mov (name_addr, rsi);
                          Mov (pat_addr, rdi);
                          Binop ("^", rax, rax);
                          Call "failure";
                        ]
                    in
                    ( env,
                      [
                        Meta "# Check arguments count";
                        Binop ("cmp", L nargs, r11);
                        CJmp ("e", argc_correct_label);
                      ]
                      @ fail_call
                      @ [ Label argc_correct_label ] )
                in
                (* the frame is filled with rep movs, which takes rdi, rsi and rcx: the arguments
                   there are kept in r12, r13 and r14 *)
                let env, fill =
                  env#dbg_region
                    [ (rdi, Moved r12); (rsi, Moved r13); (rcx, Moved r14) ]
                    [
                      Mov (rsp, rdi);
                      Lea (filler, rsi);
                      Mov (C env#allocated_size, rcx);
                      Repmovsl;
                      Mov (r12, rdi);
                      Mov (r13, rsi);
                      Mov (r14, rcx);
                    ]
                in
                ( env,
                  opt_elf env [ Meta (Printf.sprintf "\t.type %s, @function" asm_f) ]
                  @ env#dbg_line (Option.value line ~default:0)
                  @ opt_cfi env [ ".cfi_startproc" ]
                  @ (if f = cmd#topname then
                       [
                         Mov (M (D, I, V, "init"), rax);
                         Binop ("test", rax, rax);
                         CJmp ("z", "continue");
                         Ret;
                         Label "_ERROR";
                         Call (labeled "binoperror");
                         Ret;
                         Label "_ERROR2";
                         Call (labeled "binoperror2");
                         Ret;
                         Label "continue";
                         Mov (L 1, M (D, I, V, "init"));
                       ]
                     else [])
                  @ [ Push rbp ]
                  @ opt_cfi env [ ".cfi_def_cfa_offset 16"; ".cfi_offset %rbp, -16" ]
                  @ [ Mov (rsp, rbp) ]
                  @ opt_cfi env [ ".cfi_def_cfa_register %rbp" ]
                  @ [
                      Binop ("-", C env#lsize, rsp);
                      Mov (rdi, r12);
                      Mov (rsi, r13);
                      Mov (rcx, r14);
                    ]
                  @ fill
                  @ (if f = SM.main_name then
                       [
                         (* Align stack as `main` function could be called misaligned *)
                         Mov (L 0xF, rax);
                         Binop ("test", rsp, rax);
                         CJmp ("z", "ALIGNED");
                         Push filler;
                         Label "ALIGNED";
                         (* Initialize gc and arguments *)
                         Push rdi;
                         Push rsi;
                         Call "__gc_init";
                         Pop rsi;
                         Pop rdi;
                         Call "set_args";
                       ]
                     else [])
                  @ (if f = cmd#topname then
                       List.map
                         (fun i -> Call (labeled_init i))
                         (List.filter (fun i -> i <> "Std") imports)
                     else check_argc)
                  @ env#dbg_prologue_end line )
            | END ->
                let x, env = env#pop in
                env#assert_empty_stack;
                let name = env#fname in
                ( env#leave,
                  [
                    Mov (x, rax);
                    (*!!*)
                    Label env#epilogue;
                    Mov (rbp, rsp);
                    Pop rbp;
                  ]
                  @ opt_cfi env [ ".cfi_def_cfa %rsp, 8" ]
                  @ (if name = main_label then [ Binop ("^", rax, rax) ] else [])
                  @ [ Ret ]
                  @ (if env#mode.is_debug then [ Label (end_label name) ] else [])
                  @ opt_cfi env [ ".cfi_endproc" ]
                  @ [
                      Meta
                        (* Allocate space for the symbolic stack *)
                        (Printf.sprintf "\t.set\t%s,\t%d"
                           (env#prefixed env#lsize)
                           (env#frame_words * word_size));
                      Meta
                        (* The prologue fills the whole frame, the padding word included: the GC
                           scans it, and a word left over from an earlier frame may look like a
                           pointer into the heap *)
                        (Printf.sprintf "\t.set\t%s,\t%d"
                           (env#prefixed env#allocated_size)
                           env#frame_words);
                    ]
                  @ opt_elf env [ Meta (Printf.sprintf "\t.size %s, .-%s" name name) ] )
            | RET ->
                let x = env#peek in
                (env, [ Mov (x, rax); Jmp env#epilogue ])
            | ELEM -> compile_call env ~fname:".elem" 2 false
            | CALL (fname, n, tail) ->
                let asm_fname = match fname.[0] with '.' -> fname | _ -> env#asm_name fname in
                compile_call env ~fname:asm_fname n tail
            | CALLC (n, tail) -> compile_call env n tail
            | SEXP (t, n) ->
                let tag, env = env#tag t in
                let s, env = env#allocate in
                let env, code = compile_call env ~fname:".sexp" (n + 1) false in
                (env, mov tag s @ code)
            | DROP -> (snd env#pop, [])
            | DUP ->
                let x = env#peek in
                let s, env = env#allocate in
                (env, mov x s)
            | SWAP ->
                let x, y = env#peek2 in
                (env, [ Push x; Push y; Pop x; Pop y ])
            | TAG (t, n) ->
                let tag, env = env#tag t in
                let s1, env = env#allocate in
                let s2, env = env#allocate in
                let env, code = compile_call env ~fname:".tag" 3 false in
                (env, mov tag s1 @ mov (B n) s2 @ code)
            | ARRAY n ->
                let s, env = env#allocate in
                let env, code = compile_call env ~fname:".array_patt" 2 false in
                (env, mov (B n) s @ code)
            | PATT StrCmp -> compile_call env ~fname:".string_patt" 2 false
            | PATT patt ->
                compile_call env
                  ~fname:
                    (match patt with
                    | Boxed -> ".boxed_patt"
                    | UnBoxed -> ".unboxed_patt"
                    | Array -> ".array_tag_patt"
                    | String -> ".string_tag_patt"
                    | Sexp -> ".sexp_tag_patt"
                    | Closure -> ".closure_tag_patt"
                    | StrCmp ->
                        failwith
                          (Printf.sprintf "Unexpected pattern: StrCmp %s: %d"
                             __FILE__ __LINE__))
                  1 false
            | LINE line -> env#gen_line line
            | FAIL ((line, col), value) ->
                let value, env = if value then (env#peek, env) else env#pop in
                (* the source of the unit, as in the other targets *)
                let msg_addr, env =
                  env#string (Filename.basename cmd#get_infile)
                in
                let value_arg_addr, env = env#allocate in
                let msg_arg_addr, env = env#allocate in
                let line_arg_addr, env = env#allocate in
                let col_arg_addr, env = env#allocate in
                let env, code =
                  compile_call env ~fname:".match_failure" 4 false
                in
                let _, env = env#pop in
                ( env,
                  mov (B col) col_arg_addr @ mov (B line) line_arg_addr
                  @ mov msg_addr msg_arg_addr @ mov value value_arg_addr @ code
                )
            | i ->
                invalid_arg
                  (Printf.sprintf "invalid SM insn: %s\n" (GT.show insn i))
        in
        let env'', code'' = compile' env' scode' in
        let debug_info =
          let insn = GT.show SM.insn instr in
          if env#mode.is_debug then
            [ Meta ("# " ^ insn); Meta ("# " ^ stack_state) ]
          else [ Meta ("# " ^ insn) ]
        in
        (env'', debug_info @ code' @ code'')
  in
  compile' env code

module AbstractSymbolicStack : sig
  type 'a t
  type 'a symbolic_location = Stack of int | Register of 'a

  val empty : 'a array -> 'a t
  val is_empty : _ t -> bool
  val live_registers : 'a t -> 'a list
  val stack_size : _ t -> int
  val allocate : 'a t -> 'a t * 'a symbolic_location
  val pop : 'a t -> 'a t * 'a symbolic_location
  val peek : 'a t -> 'a symbolic_location
  val peek2 : 'a t -> 'a symbolic_location * 'a symbolic_location
end = struct
  type 'a symbolic_location = Stack of int | Register of 'a

  (* Last allocated position on symbolic stack *)
  type stack_state = S of int | R of int | E
  type 'a t = stack_state * 'a array

  let empty registers = (E, registers)

  let next (state, registers) =
    let state =
      match state with
      | S n -> S (n + 1)
      | R n when n + 1 = Array.length registers -> S 0
      | R n -> R (n + 1)
      | E -> R 0
    in
    (state, registers)

  let previos (state, registers) =
    let state =
      match state with
      | S 0 -> R (Array.length registers - 1)
      | S n -> S (n - 1)
      | R 0 -> E
      | R n -> R (n - 1)
      | E -> failwith (Printf.sprintf "Empty stack %s: %d" __FILE__ __LINE__)
    in
    (state, registers)

  let location (state, registers) =
    match state with
    | S n -> Stack n
    | R n -> Register registers.(n)
    | E -> failwith (Printf.sprintf "Empty stack %s: %d" __FILE__ __LINE__)

  let is_empty (state, _) = match state with E -> true | _ -> false

  let live_registers (stack, registers) =
    match stack with
    | S _ -> Array.to_list registers
    | R n -> Array.to_list (Array.sub registers 0 (n + 1))
    | E -> []

  let stack_size (state, _) = match state with S n -> n + 1 | R _ | E -> 0

  let allocate state =
    let state = next state in
    (state, location state)

  let pop stack = (previos stack, location stack)
  let peek stack = location stack
  let peek2 stack = (location stack, location (previos stack))
end

module SymbolicStack : sig
  type t

  val empty : int -> t
  val is_empty : t -> bool
  val live_registers : t -> opnd list
  val stack_size : t -> int
  val allocate : t -> t * opnd
  val pop : t -> t * opnd
  val peek : t -> opnd
  val peek2 : t -> opnd * opnd
end = struct
  type t = { state : Register.t AbstractSymbolicStack.t; nlocals : int }

  (* To use free argument registers we have to rewrite function call compilation.
     Otherwise we will result with the following code in arguments setup:
     movq    %rcx,   %rdx
     movq    %rdx,   %rsi *)
  let empty nlocals =
    {
      state = AbstractSymbolicStack.empty Registers.extra_caller_saved_registers;
      nlocals;
    }

  let opnd_from_loc v = function
    | AbstractSymbolicStack.Register r -> R r
    | AbstractSymbolicStack.Stack n -> S (n + v.nlocals)

  let is_empty v = AbstractSymbolicStack.is_empty v.state

  let live_registers v =
    List.map (fun r -> R r) (AbstractSymbolicStack.live_registers v.state)

  let stack_size v = AbstractSymbolicStack.stack_size v.state

  let allocate v =
    let state, loc = AbstractSymbolicStack.allocate v.state in
    ({ v with state }, opnd_from_loc v loc)

  let pop v =
    let state, loc = AbstractSymbolicStack.pop v.state in
    ({ v with state }, opnd_from_loc v loc)

  let peek v = opnd_from_loc v (AbstractSymbolicStack.peek v.state)

  let peek2 v =
    let loc1, loc2 = AbstractSymbolicStack.peek2 v.state in
    (opnd_from_loc v loc1, opnd_from_loc v loc2)
end

(* A set of strings *)
module S = Set.Make (String)

(* A map indexed by strings *)
module M = Map.Make (String)

(* Environment implementation *)
class env prg mode topname =
  let argument_registers =
    Array.map (fun r -> R r) Registers.argument_registers
  in
  let argument_registers_size = Array.length argument_registers in
  object (self)
    inherit SM.indexer prg
    val globals = S.empty (* a set of global variables *)
    val stringm : string M.t = M.empty (* a string map *)
    val scount = 0 (* string count *)
    val stack_slots = 0 (* maximal number of stack positions *)
    val static_size = 0 (* static data size *)
    val stack = SymbolicStack.empty 0 (* symbolic stack *)
    val nargs = 0 (* number of function arguments *)
    val locals = [] (* function local variables *)
    val fname = "" (* function name *)
    val stackmap = M.empty (* labels to stack map *)
    val barrier = false (* barrier condition *)
    val mode = mode (* compilation mode *)

    val max_locals_size =
      0 (* maximal number of words in a frame of all functions: the size of the filler *)

    val has_closure = false
    val publics = S.empty
    val externs = S.empty
    (* the functions of the runtime whose closures the unit makes: their labels, names and numbers of
       arguments (see SM.runtime_arities) *)
    val closure_stubs : (string * string * [ `Exactly of int | `At_least of int ]) list = []
    (* the names of the tags of the S-expressions that the unit makes or matches *)
    val tags = S.empty
    val nchecks = 0 (* the number of labels after run-time checks *)

    (* the debug information (-g): the functions compiled so far; the name, the arguments, the tree of
       the scopes and the regions (see dbg_region) of the current function; the number of the labels
       of the regions *)
    val dbg_functions : ((string -> int) -> Dwarf.func) list = []
    val dbg_name = ""
    val dbg_args : string list = []
    val dbg_scopes : SM.scope list = []
    val dbg_regions : dbg_region list = []
    val ndbg = 0
    method mode = mode
    method publics = S.elements publics
    method register_public name = {<publics = S.add name publics>}
    method register_extern name = {<externs = S.add name externs>}

    method closure_stub asm_name name n =
      if List.exists (fun (f, _, _) -> f = asm_name) closure_stubs then self
      else {<closure_stubs = (asm_name, name, n) :: closure_stubs>}

    method closure_stubs = List.rev closure_stubs
    method max_locals_size = max_locals_size
    method has_closure = has_closure
    method fname = fname

    method leave =
      let env =
        if self#frame_words > max_locals_size then
          {<max_locals_size = self#frame_words>}
        else self
      in
      if mode.is_debug then env#dbg_leave else env

    method dbg_functions = List.rev dbg_functions

    (* starts the debug information of the function f, with the arguments args and the scopes *)
    method dbg_enter f args scopes =
      let name =
        if f = SM.main_name || f = topname then self#asm_name f else Dwarf.source_name f
      in
      {<dbg_name = name; dbg_args = args; dbg_scopes = scopes; dbg_regions = []>}

    method private dbg_captured =
      match dbg_scopes with [ s ] -> s.captured | _ -> []

    (* the registers which hold variables of the function: its first arguments, and its closure if it
       captures variables *)
    method variable_registers =
      (if self#dbg_captured <> [] then [ r15 ] else [])
      @ Array.to_list
          (Array.sub argument_registers 0 (min (List.length dbg_args) argument_registers_size))

    method holds_variable r = mode.is_debug && List.mem r self#variable_registers

    (* Marks code as a region of the function where the variables in the registers of moved are
       elsewhere, for the debug information; the other registers are ignored *)
    method dbg_region moved code =
      match List.filter (fun (r, _) -> self#holds_variable r) moved with
      | [] -> (self, code)
      | moved ->
          let first = Printf.sprintf ".Ldbg%d" ndbg and last = Printf.sprintf ".Ldbg%d" (ndbg + 1) in
          ( {<ndbg = ndbg + 2; dbg_regions = { first; last; moved } :: dbg_regions>},
            (Label first :: code) @ [ Label last ] )

    (* Marks code as a region where the registers are in the words that pushes push below the frame *)
    method dbg_saved pushes code =
      self#dbg_region
        (List.concat (List.mapi (fun k -> function Push r -> [ (r, Pushed k) ] | _ -> []) pushes))
        code

    (* the line of the next instruction, and the end of the prologue of a function with the line *)
    method dbg_line n = if mode.is_debug then [ Meta (Dwarf.line n) ] else []

    method dbg_prologue_end =
      function Some n when mode.is_debug -> [ Meta (Dwarf.prologue_end n) ] | _ -> []

    (* Records the debug information of the function at its end, as a function of the positions of the
       labels in the code (the regions are in the order of the code). The CFA is rbp + 16 in its body,
       the words pushed below the frame for a call are below rbp - frame size. A variable in a
       register is there out of the regions where the code takes the register; a captured variable
       is at the address in r15 plus its offset in the closure *)
    method dbg_leave =
      let entry = self#prefixed fname and finish = self#prefixed (end_label fname) in
      let frame_words = self#frame_words in
      let slot i = Dwarf.Frame (-(16 + (word_size * (i + 1)))) in
      let place = function
        | Pushed k -> Some (Dwarf.Frame (-(16 + (word_size * (frame_words + k + 1)))))
        | Moved (R r) -> Some (Dwarf.Register (dwarf_register r))
        | Moved (S i) when i >= 0 -> Some (slot i)
        | Moved _ | Lost -> None
      in
      let in_register position ?offset r =
        let at loc =
          match (offset, loc) with
          | Some n, Dwarf.Register r -> Dwarf.Based (r, n)
          | Some n, Dwarf.Frame m -> Dwarf.Indirect (m, n)
          | _ -> loc
        in
        let home = at (Dwarf.Register (dwarf_register (as_register r))) in
        let regions =
          List.filter_map
            (fun { first; last; moved } ->
              Option.map
                (fun p -> (self#prefixed first, self#prefixed last, Option.map at (place p)))
                (List.assoc_opt r moved))
            (List.sort
               (fun a b -> Int.compare (position a.first) (position b.first))
               dbg_regions)
        in
        if regions = [] then Dwarf.Fixed home
        else
          let rec ranges previous = function
            | [] -> [ (previous, finish, Some home) ]
            | ((first, last, _) as region) :: regions ->
                (previous, first, Some home) :: region :: ranges last regions
          in
          Dwarf.Ranges (ranges entry regions)
      in
      let parameters position =
        List.mapi
          (fun i name ->
            {
              Dwarf.name;
              place =
                (if i < argument_registers_size then in_register position argument_registers.(i)
                 else Dwarf.Fixed (Dwarf.Frame (word_size * (i - argument_registers_size))));
            })
          dbg_args
      in
      let captured position =
        List.map
          (fun (name, j) ->
            { Dwarf.name; place = in_register position ~offset:(word_size * (j + 1)) r15 })
          (List.sort (fun (_, i) (_, j) -> Int.compare i j) self#dbg_captured)
      in
      let locals, inner =
        Dwarf.scopes ~label:(fun l -> self#prefixed (self#asm_name l)) ~slot dbg_scopes
      in
      let name = dbg_name in
      let func position =
        {
          Dwarf.name;
          entry;
          finish;
          parameters = parameters position;
          locals = captured position @ locals;
          inner;
        }
      in
      {<dbg_functions = func :: dbg_functions>}

    method show_stack =
      let rec show stack acc =
        if SymbolicStack.is_empty stack then acc
        else
          let stack, loc = SymbolicStack.pop stack in
          show stack (show_opnd loc ^ " " ^ acc)
      in
      show stack ""

    method print_locals =
      Printf.printf "LOCALS: size = %d\n" static_size;
      List.iter
        (fun l ->
          Printf.printf "(";
          List.iter (fun (a, i) -> Printf.printf "%s=%d " a i) l;
          Printf.printf ")\n")
        locals;
      Printf.printf "END LOCALS\n"

    (* Assert empty stack *)
    method assert_empty_stack = assert (SymbolicStack.is_empty stack)

    (* check barrier condition *)
    method is_barrier = barrier

    (* set barrier *)
    method set_barrier = {<barrier = true>}

    (* drop barrier *)
    method drop_barrier = {<barrier = false>}

    (* drop stack *)
    method drop_stack = {<stack = SymbolicStack.empty static_size>}

    (* associates a stack to a label *)
    method set_stack l = {<stackmap = M.add l stack stackmap>}

    (* retrieves a stack for a label *)
    method retrieve_stack l =
      try {<stack = M.find l stackmap>} with Not_found -> self

    (* checks if there is a stack for a label *)
    method has_stack l = M.mem l stackmap
    method is_external name = S.mem name externs

    (* prefixes a function name or a label; the top-level code is main in a program, Init<unit> in
       a unit *)
    method asm_name name =
      if name = SM.main_name then main_label
      else if name = topname then name
      else labeled name

    (* gets a location for a variable *)
    method loc x =
      match x with
      | Value.Global name ->
          let loc_name = labeled_global name in
          let ext = if self#is_external name then E else I in
          M (D, ext, V, loc_name)
      | Value.Fun name ->
          let asm_name = self#asm_name name in
          let ext = if self#is_external asm_name then E else I in
          M (F, ext, A, asm_name)
      | Value.Local i -> S i
      | Value.Arg i when i < argument_registers_size -> argument_registers.(i)
      | Value.Arg i -> S (-(i - argument_registers_size) - 1)
      | Value.Access i -> I (word_size * (i + 1), r15)

    (* allocates a fresh position on a symbolic stack *)
    method allocate =
      let stack, opnd = SymbolicStack.allocate stack in
      let stack_slots =
        max stack_slots (static_size + SymbolicStack.stack_size stack)
      in
      (opnd, {<stack_slots; stack>})

    (* pops one operand from the symbolic stack *)
    method pop =
      let stack, opnd = SymbolicStack.pop stack in
      (opnd, {<stack>})

    (* is rdx register in use *)
    method rdx_in_use = nargs > 2

    method arguments_locations n =
      if n < argument_registers_size then
        ( Array.to_list (Array.sub argument_registers 0 n)
          |> List.map (fun r -> Register r),
          0 )
      else
        ( (Array.to_list argument_registers |> List.map (fun r -> Register r))
          @ List.init (n - argument_registers_size) (fun _ -> Stack),
          n - argument_registers_size )

    (* peeks the top of the stack (the stack does not change) *)
    method peek = SymbolicStack.peek stack

    (* peeks two topmost values from the stack (the stack itself does not change) *)
    method peek2 = SymbolicStack.peek2 stack

    (* registers the tag of an S-expression with the constructor name: the operand is its address
       (tag_symbol) *)
    method tag name = (M (D, I, A, tag_symbol name), {<tags = S.add name tags>})

    (* gets the names of all the tags *)
    method tags = S.elements tags

    (* registers a variable in the environment *)
    method variable x =
      match x with
      | Value.Global name -> {<globals = S.add (labeled_global name) globals>}
      | _ -> self

    (* registers a string constant *)
    method string x =
      let name = M.find_opt x stringm in
      match name with
      | Some name -> (M (D, I, A, name), self)
      | None ->
          let name = Printf.sprintf "string_%d" scount in
          let m = M.add x name stringm in
          (M (D, I, A, name), {<scount = scount + 1; stringm = m>})

    (* gets number of arguments in the current function *)
    method nargs = nargs

    (* gets all global variables *)
    method globals = S.elements (S.diff globals externs)

    (* gets all string definitions *)
    method strings = M.bindings stringm

    (* gets the number of words in the frame: the stack positions, padded to an even number to
       keep the stack aligned *)
    method frame_words = stack_slots + (stack_slots mod 2)
    method allocated_size = allocated_size_label fname

    (* enters a function *)
    method enter f nargs nlocals has_closure =
      {<nargs
       ; static_size = nlocals
       ; stack_slots = nlocals
       ; stack = SymbolicStack.empty nlocals
       ; fname = f
       ; has_closure>}

    (* returns a label for the epilogue *)
    method epilogue = epilogue_label fname

    (* returns a name for local size meta-symbol *)
    method lsize = size_label fname

    (* returns a list of live registers *)
    method live_registers =
      Array.to_list
        (Array.sub argument_registers 0
           (min nargs (Array.length argument_registers)))
      @ SymbolicStack.live_registers stack

    (* the line information *)
    method gen_line line = (self, self#dbg_line line)

    method prefixed label =
      match mode.target_os with Darwin -> "_" ^ label | Linux -> label

    (* a fresh label for the code after a run-time check *)
    method check_label =
      (Printf.sprintf ".Lcheck%d" nchecks, {<nchecks = nchecks + 1>})
  end

(* The entries of the closures of the functions of the runtime that the unit makes. A function of
   the runtime does not check the number of the arguments of a call, as the prologue of a function of
   Lama does (a direct call is checked at compile time, see SM.runtime_arities): the entry checks it
   in r11 (at least the arguments before the variadic ones of a variadic function) and jumps to the
   function (to its entry for a closure, closure_entry), or fails as that prologue does. It is called
   as the function, its return address on the stack: the failure, which does not return, makes a
   frame, so that a debugger finds the caller from it, and aligns the stack for the call of the C
   function. The entries of all the units behave the same, and the program uses one of them
   (closure_stub_label). An entry has no label inside, so that a linker that drops the entries it
   does not use (ld64) drops each one whole *)
let closure_stubs env =
  List.fold_left
    (fun (env, code) (asm_name, name, arity) ->
      let format, n, cond = closure_arity_check arity in
      let pattern, env = env#string format in
      let fname, env = env#string (Subst.subst name) in
      let stub = closure_stub_label asm_name in
      ( env,
        code
        @ List.map
            (fun d -> Meta d)
            (shared_symbol_directives env#mode.target_os (env#prefixed stub))
        @ [ Label stub ]
        @ opt_cfi env [ ".cfi_startproc" ]
        @ [
            Binop ("cmp", L n, r11);
            CJmp (cond, closure_entry ~is_extern:true asm_name);
            Push rbp;
          ]
        @ opt_cfi env [ ".cfi_def_cfa_offset 16"; ".cfi_offset %rbp, -16" ]
        @ [ Mov (rsp, rbp) ]
        @ opt_cfi env [ ".cfi_def_cfa_register %rbp" ]
        @ [
            Mov (r11, rcx);
            Mov (L n, rdx);
            Mov (fname, rsi);
            Mov (pattern, rdi);
            Binop ("&&", L (-16), rsp);
            Binop ("^", rax, rax);
            Call "failure";
          ]
        @ opt_cfi env [ ".cfi_endproc" ] ))
    (env, []) env#closure_stubs

(* The definitions of the tags of the S-expressions with the constructor names that a unit makes or
   matches (see tag_symbol), read-only, as lines of the assembly code: each symbol holds its name.
   prefixed gives the name of a symbol in the assembly code. On macOS they follow the code, in its
   section (see genasm): the linker of macOS does not merge the weak definitions of a symbol which
   starts its section in an object without .subsections_via_symbols, as the first tag of a unit did
   in a section of its own, and reports them as duplicate symbols; after the code they are merged,
   as the entries of the closures of the functions of the runtime (closure_stubs) are *)
let tag_definitions (target_os : os_t) ~prefixed names =
  if names = [] then []
  else
    (match target_os with
    | Darwin -> "\t.text"
    | Linux -> "\t.section\t.rodata")
    :: List.concat_map
         (fun name ->
           let symbol = prefixed (tag_symbol name) in
           shared_symbol_directives target_os symbol
           @ [ Printf.sprintf "%s:\t.string\t%s" symbol (asm_string name) ])
         names

(* Generates an assembler text for a program:
   first compiles the program into the stack code,
   then generates assember code,
   then prints the assembler file *)
let genasm cmd prog =
  let mode = { is_debug = cmd#is_debug; target_os = cmd#target_os } in
  let sm = SM.compile cmd prog in
  let env, code = compile cmd (new env sm mode cmd#topname) (fst (fst prog)) sm in
  let env, stubs = closure_stubs env in
  let tags =
    List.map (fun d -> Meta d) (tag_definitions env#mode.target_os ~prefixed:env#prefixed env#tags)
  in
  let globals =
    List.map
      (fun s -> Meta (Printf.sprintf "\t.globl\t%s" (env#prefixed s)))
      env#publics
  in
  let data =
    [ Meta "\t.data" ]
    @ List.map
        (fun (s, v) ->
          Meta (Printf.sprintf "%s:\t.string\t%s" (env#prefixed v) (asm_string s)))
        env#strings
    (* The words are aligned: they follow the string constants here, and the section of the global
       area follows other data in the executable. The prologue of every function copies the filler
       with rep movs, which is much slower from an unaligned address *)
    @ [
        Meta (Printf.sprintf "\t.balign\t%d" word_size);
        Meta (env#prefixed "init" ^ ":\t.quad 0");
        Meta
          (match env#mode.target_os with
          | Darwin -> "\t.section __DATA, custom_data, regular, no_dead_strip"
          | Linux -> "\t.section custom_data,\"aw\",@progbits");
        Meta (Printf.sprintf "\t.balign\t%d" word_size);
        Meta
          (Printf.sprintf "%s:\t.fill\t%d, 8, 1" (env#prefixed "filler")
             env#max_locals_size);
      ]
    @ List.map
        (fun s -> Meta (Printf.sprintf "%s:\t.quad\t1" (env#prefixed s)))
        env#globals
    @ (match env#mode.target_os with Linux -> tags | Darwin -> [])
  in
  let source = cmd#get_absolute_infile in
  (* the positions of the labels in the code *)
  let positions = Hashtbl.create 1024 in
  List.iteri (fun i -> function Label l -> Hashtbl.replace positions l i | _ -> ()) code;
  (* the debug information: the line table names the source, the code of the unit is [.Ltext,
     .Letext); the code of the entries of the closures has no line *)
  let debug_info =
    if cmd#is_debug then
      Dwarf.unit_directives ~os:cmd#target_os ~quote:asm_string ~word_size ~source
        ~text_first:(env#prefixed ".Ltext") ~text_last:(env#prefixed ".Letext")
        ~functions:(List.map (fun f -> f (Hashtbl.find positions)) env#dbg_functions)
        ~globals:
          (List.map
             (fun s ->
               ( String.sub s (String.length global_label)
                   (String.length s - String.length global_label),
                 env#prefixed s ))
             env#globals)
    else ""
  in
  let asm = Buffer.create 1024 in
  List.iter
    (fun i -> Buffer.add_string asm (Printf.sprintf "%s\n" @@ show env i))
    ([ Meta (Printf.sprintf "\t.file %s" (asm_string source)) ]
    @ (if cmd#is_debug then [ Meta (Dwarf.file_directive ~quote:asm_string source) ] else [])
    @ globals @ data
    @ [ Meta "\t.text"; Label ".Ltext" ]
    @ code
    @ env#dbg_line 0
    @ stubs
    @ (if cmd#is_debug then [ Label ".Letext" ] else [])
    @ match env#mode.target_os with Darwin -> tags | Linux -> []);
  Buffer.add_string asm debug_info;
  Buffer.contents asm

(* Builds a program: generates the assembler file and compiles it with the clang toolchain *)
let build cmd prog =
  let find_objects imports search_path =
    let module S = Set.Make (String) in
    let rec iterate acc s = function
      | [] -> acc
      | import :: imports ->
          if S.mem import s then iterate acc s imports
          else
            let path, intfs = Interface.find import (search_path import) in
            iterate
              (Filename.concat path (import ^ ".o") :: acc)
              (S.add import s)
              ((List.map (function
                  | `Import name -> name
                  | _ -> invalid_arg "must not happen")
               @@ List.filter (function `Import _ -> true | _ -> false) intfs)
              @ imports)
    in
    iterate [] (S.add "Std" S.empty) imports
  in
  cmd#dump_file "s" (genasm cmd prog);
  cmd#dump_file "i" (Interface.gen prog);
  (* the code for x86-32 is built by X86_32.build *)
  let compiler, compiler_flags =
    match cmd#target_os with
    | Darwin -> ("clang", [ "-arch"; "x86_64"; "-Wa,--noexecstack" ])
    | Linux -> ("gcc", [ "-Wa,--noexecstack" ])
  in
  match cmd#get_mode with
  | `Default ->
      let objs = find_objects (fst @@ fst prog) cmd#get_search_path in
      let runtime = Filename.concat cmd#get_runtime_path "runtime.a" in
      run_assembler compiler
        (compiler_flags
        @ [ "-o"; cmd#get_output_file; cmd#basename ^ ".s" ]
        @ objs @ [ runtime ])
  | `Compile ->
      run_assembler compiler (compiler_flags @ [ "-c"; cmd#basename ^ ".s" ])
  | _ -> invalid_arg "must not happen"
