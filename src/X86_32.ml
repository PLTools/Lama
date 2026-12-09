open GT
open Language

(* X86 codegeneration interface *)

(* The registers: *)
let regs = [|"%ebx"; "%ecx"; "%esi"; "%edi"; "%eax"; "%edx"; "%ebp"; "%esp"|]

(* We can not freely operate with all register; only 3 by now *)
let num_of_regs = Array.length regs - 5

(* We need to know the word size to calculate offsets correctly *)
let word_size = 4;;

(* We need to distinguish the following operand types: *)
@type opnd =
| R  of int        (* hard register                    *)
| S  of int        (* a position on the hardware stack *)
| C                (* a saved closure                  *)
| M  of string     (* a named memory location          *)
| L  of int        (* an immediate operand             *)
| I  of int * opnd (* an indirect operand with offset  *)
with show

(* For convenience we define the following synonyms for the registers: *)
let ebx = R 0
let ecx = R 1
let esi = R 2
let edi = R 3
let eax = R 4
let edx = R 5
let ebp = R 6
let esp = R 7

(* Now x86 instruction (we do not need all of them): *)
type instr =
(* copies a value from the first to the second operand   *) | Mov   of opnd * opnd
(* loads an address of the first operand into the second *) | Lea   of opnd * opnd
(* makes a binary operation; note, the first operand     *) | Binop of string * opnd * opnd
(* designates x86 operator, not the source language one  *)
(* x86 integer division, see instruction set reference   *) | IDiv  of opnd
(* see instruction set reference                         *) | Cltd
(* sets a value from flags; the first operand is the     *) | Set   of string * string
(* suffix, which determines the value being set, the     *)
(* the second --- (sub)register name                     *)
(* pushes the operand on the hardware stack              *) | Push  of opnd
(* pops from the hardware stack to the operand           *) | Pop   of opnd
(* call a function by a name                             *) | Call  of string
(* call a function by indirect address                   *) | CallI of opnd
(* returns from a function                               *) | Ret
(* a label in the code                                   *) | Label of string
(* a conditional jump                                    *) | CJmp  of string * string
(* a non-conditional jump                                *) | Jmp   of string
(* directive                                             *) | Meta  of string

(* arithmetic correction: decrement                      *) | Dec   of opnd
(* arithmetic correction: or 0x0001                      *) | Or1   of opnd
(* arithmetic correction: shl 1                          *) | Sal1  of opnd
(* arithmetic correction: shr 1                          *) | Sar1  of opnd
                                                            | Repmovsl
(* Instruction printer *)
let stack_offset i =
  if i >= 0
  then (i+1) * word_size
  else 8 + (-i-1) * word_size

let show instr =
  let rec opnd = function
  | R i      -> regs.(i)
  | C        -> "4(%ebp)"
  | S i      -> if i >= 0
                then Printf.sprintf "-%d(%%ebp)" (stack_offset i)
                else Printf.sprintf "%d(%%ebp)"  (stack_offset i)
  | M x      -> x
  | L i      -> Printf.sprintf "$%d" i
  | I (0, x) -> Printf.sprintf "(%s)" (opnd x)
  | I (n, x) -> Printf.sprintf "%d(%s)" n (opnd x)
  in
  let binop = function
  | "+"    -> "addl"
  | "-"    -> "subl"
  | "*"    -> "imull"
  | "&&"   -> "andl"
  | "!!"   -> "orl"
  | "^"    -> "xorl"
  | "cmp"  -> "cmpl"
  | "test" -> "test"
  | _      -> failwith "unknown binary operator"
  in
  match instr with
  | Cltd               -> "\tcltd"
  | Set   (suf, s)     -> Printf.sprintf "\tset%s\t%s"     suf s
  | IDiv   s1          -> Printf.sprintf "\tidivl\t%s"     (opnd s1)
  | Binop (op, s1, s2) -> Printf.sprintf "\t%s\t%s,\t%s"   (binop op) (opnd s1) (opnd s2)
  | Mov   (s1, s2)     -> Printf.sprintf "\tmovl\t%s,\t%s" (opnd s1) (opnd s2)
  | Lea   (x,  y)      -> Printf.sprintf "\tleal\t%s,\t%s" (opnd x) (opnd y)
  | Push   s           -> Printf.sprintf "\tpushl\t%s"     (opnd s)
  | Pop    s           -> Printf.sprintf "\tpopl\t%s"      (opnd s)
  | Ret                -> "\tret"
  | Call   p           -> Printf.sprintf "\tcall\t%s" p
  | CallI  o           -> Printf.sprintf "\tcall\t*(%s)" (opnd o)
  | Label  l           -> Printf.sprintf "%s:\n" l
  | Jmp    l           -> Printf.sprintf "\tjmp\t%s" l
  | CJmp  (s , l)      -> Printf.sprintf "\tj%s\t%s" s l
  | Meta   s           -> Printf.sprintf "%s\n" s
  | Dec    s           -> Printf.sprintf "\tdecl\t%s" (opnd s)
  | Or1    s           -> Printf.sprintf "\torl\t$0x0001,\t%s" (opnd s)
  | Sal1   s           -> Printf.sprintf "\tsall\t%s" (opnd s)
  | Sar1   s           -> Printf.sprintf "\tsarl\t%s" (opnd s)
  | Repmovsl           -> Printf.sprintf "\trep movsl\t"

(* Opening stack machine to use instructions without fully qualified names *)
open SM

let normal_label = "L"
let builtin_label = "B"
let global_label = "global_"
let labeled s = normal_label ^ s
let labeled_builtin s = builtin_label ^ s
let labeled_global s = global_label ^ s

(* Symbolic stack machine evaluator

     compile : env -> prg -> env * instr list

   Take an environment, a stack machine program, and returns a pair --- the updated environment and the list
   of x86 instructions
*)
let compile cmd env imports code =
  (* SM.print_prg code; *)
  flush stdout;
  (* -m32-legacy: the legacy runtime (runtime32) with its calling conventions; otherwise the shared
     runtime (runtime/), called as from X86_64.ml (see safepoint_functions there; the variadic
     functions through their wrappers in printf.S), with every argument on the stack *)
  let legacy = cmd#is_legacy_x32_runtime in
  (* The shared runtime scans the stack for roots from __gc_stack_top. Before a runtime call, the
     code points it just below the stack in use, so that the GC scans the Lama frames and the
     arguments passed by pointer, but not the parameters of the C function: unlike on x86-64,
     they are on the stack, and the compiled runtime may reuse their slots for other values *)
  let gc_stack_top = M "__gc_stack_top" in
  let set_gc_stack_top = [Lea (I (- word_size, esp), eax); Mov (eax, gc_stack_top)] in
  let reset_gc_stack_top = [Mov (L 0, gc_stack_top)] in
  (* Every call that call and callc make, of a function by its name (of the program or of the
     runtime) or of a closure, tail or not, passes the number of its arguments in %ecx, as the x86-64
     code does in %r11: the prologue of a Lama function checks it (see BEGIN), the wrappers of the
     variadic functions of the shared runtime in printf.S take it, a function written in C ignores
     it. %ecx is a register of the symbolic stack: it is set after the arguments are pushed, right
     before the call or the jump *)
  let argc n = [Mov (L n, ecx)] in
  (* Before a call of a closure. In the shared runtime, a tail call of a closure also points
     __gc_stack_top above the arguments, which are the parameters of the C function if the closure is
     one of the runtime (a non-tail call sets it before pushing them) *)
  let closure_call_setup n ~tail =
    (if tail && not legacy then [Lea (I (word_size * n, esp), ecx); Mov (ecx, gc_stack_top)] else []) @
    argc n
  in
  (* The layout of an object of the runtime, which the code checks before it calls a value: the header
     is the word header_offset bytes below the contents (a data_header and a forward_address in the
     shared runtime, a tag in the legacy one), its 3 low bits are the tag. Both runtimes assert it at
     compile time, see __gc_heap_begin in runtime/gc.c and in runtime32/runtime.c *)
  let header_offset = if legacy then word_size else 2 * word_size in
  (* Checks that the value in %edx, about to be called, is a closure, as on x86-64 (see check_closure
     in X86_64.ml): a word-aligned pointer whose header is in the heap, [__gc_heap_begin,
     __gc_heap_end), which both runtimes export, and has the tag of a closure; otherwise calls
     Bcall_failure, which reports the value and exits. Clobbers %eax, writes nothing to the stack on
     the way to the call *)
  let check_closure env =
    let fail, env = env#check_label in
    let ok, env = env#check_label in
    env,
    [Binop ("test", L (word_size - 1), edx);
     CJmp  ("nz", fail);
     Lea   (I (- header_offset, edx), eax);
     Binop ("cmp", M "__gc_heap_begin", eax);
     CJmp  ("b", fail);
     Binop ("cmp", M "__gc_heap_end", eax);
     CJmp  ("ae", fail);
     Mov   (I (0, eax), eax);
     Binop ("&&", L X86_64.closure_tag, eax);
     Binop ("cmp", L X86_64.closure_tag, eax);
     CJmp  ("e", ok);
     Label fail;
     Push  edx;
     Call  "Bcall_failure";
     Label ok]
  in
  (* Leaves the frame of the function (see BEGIN): restores %ebp, and pops the closure, which the
     prologue pushes, into the register reg. The canonical frame address (CFA) of the call frame
     information, %ebp + 8 or + 12 in the body, is %esp + 4 then, as at the entry *)
  let leave_frame env reg =
    [Mov (ebp, esp);
     Pop ebp;
     Meta (Printf.sprintf "\t.cfi_def_cfa %%esp, %d" (if env#has_closure then 8 else 4))] @
    (if env#has_closure then [Pop reg; Meta "\t.cfi_def_cfa_offset 4"] else [])
  in
  (* A tail call leaves the frame before the jump; the code after the jump is in the frame again *)
  let tail_jump env jump =
    [Meta "\t.cfi_remember_state"] @ leave_frame env ebx @ jump @ [Meta "\t.cfi_restore_state"]
  in
  let runtime_functions =
    if legacy then []
    else
      List.filter_map
        (function `Fun (name, _) -> Some (labeled name) | _ -> None)
        (snd (Interface.find "Std" (cmd#get_search_path "Std")))
  in
  let runtime_arities = SM.runtime_arities cmd in
  let suffix = function
  | "<"  -> "l"
  | "<=" -> "le"
  | "==" -> "e"
  | "!=" -> "ne"
  | ">=" -> "ge"
  | ">"  -> "g"
  | _    -> failwith "unknown operator"
  in
  let box n = (n lsl 1) lor 1 in
  (* the tag of the S-expressions with the constructor name t: the address of its symbol (see
     X86_64.tag_symbol); the legacy runtime still takes the hash of its first 5 characters *)
  let tag env t = if legacy then L (box (env#hash t)), env else env#tag t in
  let rec compile' env scode =
    let on_stack = function S _ -> true | _ -> false in
    let mov x s = if on_stack x && on_stack s then [Mov (x, eax); Mov (eax, s)] else [Mov (x, s)]  in
    let callc env n tail =
      let tail = tail && env#nargs = n in
      if tail
      then (
        let rec push_args env acc = function
        | 0 -> env, acc
        | n -> let x, env = env#pop in
               if x = env#loc (Value.Arg (n-1))
               then push_args env acc (n-1)
               else push_args env ((mov x (env#loc (Value.Arg (n-1)))) @ acc) (n-1)
        in
        let env    , pushs = push_args env [] n in
        let closure, env   = env#pop in
        let env    , check = check_closure env in
        let _      , env   = env#allocate in
        env, pushs @ [Mov (closure, edx)] @ check @
                     [Mov (I(0, edx), eax)] @
                     tail_jump env (closure_call_setup n ~tail:true @ [Jmp "*%eax"] (* UGLY!!! *))
      )
      else (
        let pushr, popr =
          List.split @@ List.map (fun r -> (Push r, Pop r)) (env#live_registers n)
        in
        let pushr, popr = env#save_closure @ pushr, env#rest_closure @ popr in
        let env, code =
          let rec push_args env acc = function
          | 0 -> env, acc
          | n -> let x, env = env#pop in
                 push_args env ((Push x)::acc) (n-1)
          in
          let env, pushs   = push_args env [] n in
          let pushs        = List.rev pushs     in
          let closure, env = env#pop            in
          let env, check   = check_closure env  in
          (* in the shared runtime, the closure may be one of a function of the runtime: as for a
             direct call of one, __gc_stack_top is set before the arguments are pushed *)
          let set_top, reset_top =
            if legacy then [], [] else set_gc_stack_top, reset_gc_stack_top
          in
          env,
          pushr @ set_top @ pushs @
          [Mov (closure, edx)] @ check @ closure_call_setup n ~tail:false @
          [CallI edx; Binop ("+", L (word_size * List.length pushs), esp)] @
          reset_top @ (List.rev popr)
        in
        let y, env = env#allocate in env, code @ [Mov (eax, y)]
      )
    in
    let call env f n tail =
      let f =
        match f.[0] with '.' -> labeled_builtin (String.sub f 1 (String.length f - 1)) | _ -> env#asm_name f
      in
      (* a function of the program may have the name of one of Std, which it shadows: it is not
         external then *)
      let runtime_call =
        (not legacy) && (f.[0] = 'B' || (List.mem f runtime_functions && env#is_external f))
      in
      let tail = tail && env#nargs = n && f.[0] <> 'B' && not runtime_call in
      if tail
      then (
        let rec push_args env acc = function
        | 0 -> env, acc
        | n -> let x, env = env#pop in
               if x = env#loc (Value.Arg (n-1))
               then push_args env acc (n-1)
               else push_args env ((mov x (env#loc (Value.Arg (n-1)))) @ acc) (n-1)
        in
        let env, pushs = push_args env [] n in
        let _, env = env#allocate in
        env, pushs @ tail_jump env (argc n @ [Jmp f])
      )
      else (
        let pushr, popr =
          List.split @@ List.map (fun r -> (Push r, Pop r)) (env#live_registers n)
        in
        let pushr, popr = env#save_closure @ pushr, env#rest_closure @ popr in
        let env, code =
          let rec push_args env acc = function
            | 0 -> env, acc
            | n -> let x, env = env#pop in
                   push_args env ((Push x)::acc) (n-1)
          in
          let env, pushs = push_args env [] n in
          let call =
            if legacy
            then
              let pushs =
                match f with
                | "Barray" -> List.rev @@ (Push (L (box n))) :: pushs
                | "Bsexp"  -> List.rev @@ (Push (L (box n))) :: pushs
                | "Bsta"   -> pushs
                | _        -> List.rev pushs
              in
              pushs @ argc n @ [Call f; Binop ("+", L (word_size * List.length pushs), esp)]
            else if not runtime_call
            then List.rev pushs @ argc n @ [Call f; Binop ("+", L (word_size * n), esp)]
            else if List.mem f X86_64.safepoint_functions
            then
              (* the arguments stay above __gc_stack_top, where the GC sees them; the function gets
                 a pointer to them (the first one at the lowest address) and, for some, their
                 boxed number *)
              let count =
                if f = labeled_builtin "closure" then [Push (L (box (n - 1)))]
                else if f = labeled_builtin "array" || f = labeled_builtin "sexp" then [Push (L (box n))]
                else []
              in
              List.rev pushs @ set_gc_stack_top @ [Mov (esp, eax)] @ count @ [Push eax] @ argc n @
              [Call f; Binop ("+", L (word_size * (n + List.length count + 1)), esp)] @
              reset_gc_stack_top
            else
              set_gc_stack_top @ List.rev pushs @ argc n @
              [Call f; Binop ("+", L (word_size * n), esp)] @ reset_gc_stack_top
          in
          env, pushr @ call @ (List.rev popr)
        in
        let y, env = env#allocate in env, code @ [Mov (eax, y)]
      )
    in
    match scode with
    | [] -> env, []
    | instr :: scode' ->
        let stack = "" (* env#show_stack*) in
        (* Printf.printf "insn=%s, stack=%s\n%!" (GT.show(insn) instr) (env#show_stack);   *)
        let env', code' =
          if env#is_barrier
          then match instr with
               | LABEL  s -> if env#has_stack s then (env#drop_barrier)#retrieve_stack s, [Label (env#asm_name s)] else env#drop_stack, []
               | FLABEL s -> env#drop_barrier, [Label (env#asm_name s)]
               | SLABEL s -> env, [Label (env#asm_name s)]
               | _        -> env, []
          else
          match instr with
          | PUBLIC (name, is_fun) ->
              let asm_name = if is_fun then env#asm_name name else labeled_global name in
              (* a public variable is defined by its unit even if the unit does not use it (unless
                 it is external: see the globals) *)
              let env = if is_fun then env else env#variable (Value.Global name) in
              env#register_public asm_name, []
          | EXTERN (name, is_fun) ->
              let asm_name = if is_fun then env#asm_name name else labeled_global name in
              env#register_extern asm_name, []
          | IMPORT _name -> env, []

          | CLOSURE (name, closure) ->
             (* the legacy runtime takes the arguments of its functions one by one in every call;
                a function of the runtime checks the number of the arguments in the entry of its
                closures (not one of the unit with the same name, which is not external) *)
             let asm_name, env =
               let asm_name = env#asm_name name in
               match List.assoc_opt name runtime_arities with
               | Some arity when env#is_external asm_name && closure = [] ->
                   X86_64.closure_stub_label asm_name, env#closure_stub asm_name name arity
               | _ ->
                   if legacy then asm_name, env
                   else X86_64.closure_entry ~is_extern:(env#is_external asm_name) asm_name, env
             in
             let pushr, popr =
               List.split @@ List.map (fun r -> (Push r, Pop r)) (env#live_registers 0)
             in
             let closure_len  = List.length closure in
             let push_closure =
               List.map (fun d -> Push (env#loc d)) @@ List.rev closure
             in
             let s, env = env#allocate in
             let call =
               if legacy
               then
                 [Push (M ("$" ^ asm_name));
                  Push (L (box closure_len));
                  Call "Bclosure";
                  Binop ("+", L (word_size * (closure_len + 2)), esp)]
               else
                 (* Bclosure (args, n): args[0] is the entry, args[1..n] are the captured values *)
                 [Push (M ("$" ^ asm_name))] @
                 set_gc_stack_top @
                 [Mov (esp, eax);
                  Push (L (box closure_len));
                  Push eax;
                  Call "Bclosure";
                  Binop ("+", L (word_size * (closure_len + 3)), esp)] @
                 reset_gc_stack_top
             in
             (env, pushr @ push_closure @ call @ [Mov (eax, s)] @ List.rev popr @ env#reload_closure)

  	  | CONST n ->
             (* a boxed integer takes 31 bits on x86-32: the parser rejects a literal out of this
                range (see Language.run_parser), and the other constants are small *)
             assert (n >= - (1 lsl 30) && n < 1 lsl 30);
             let s, env' = env#allocate in
	     (env', [Mov (L (box n), s)])

          | STRING s ->
             let s, env = env#string s in
             let l, env = env#allocate in
             let env, call = call env ".string" 1 false in
             (env, Mov (s, l) :: call)

          | LDA x ->
             let s,  env' = (env #variable x)#allocate in
             let s', env''= env'#allocate in
             env'',
             [Lea (env'#loc x, eax); Mov (eax, s); Mov (eax, s')]

	  | LD x ->
             let s, env' = (env#variable x)#allocate in
             env',
	     (match s with
	      | S _ | M _ -> [Mov (env'#loc x, eax); Mov (eax, s)]
	      | _         -> [Mov (env'#loc x, s)]
	     )

          | ST x ->
	     let env' = env#variable x in
             let s    = env'#peek      in
             env',
             (match s with
              | S _ | M _ -> [Mov (s, eax); Mov (eax, env'#loc x)]
              | _         -> [Mov (s, env'#loc x)]
	     )

          | STA ->
             call env ".sta" 3 false

	  | STI ->
             let v, x, env' = env#pop2 in
             env'#push x,
             (match x with
              | S _ | M _ -> [Mov (v, edx); Mov (x, eax); Mov (edx, I (0, eax)); Mov (edx, x)] @ env#reload_closure
              | _         -> [Mov (v, eax); Mov (eax, I (0, x)); Mov (eax, x)]
             )

          | BINOP op ->
	     let x, y, env' = env#pop2 in
             (* An operand is never untagged in its slot in the frame: the slot keeps its word after
                the operation, the GC scans the whole frame, and an untagged integer there may look
                like a pointer into the heap. The operands are untagged in scratch registers instead.
                The divisor is untagged in place if it is in a register, which is dead after the
                division; a divisor spilled to the frame is untagged in %ebx, saved on the stack for
                the time of the division *)
             let divisor, save_divisor, restore_divisor =
               if on_stack x then ebx, [Push ebx], [Pop ebx] else x, [], []
             in
             (* copies the divisor x to the register divisor, untags it there and fails if it is
                zero: sar sets the zero flag; failure, in both runtimes, does not return and does not
                allocate *)
             let env', unbox_divisor =
               if op = "/" || op = "%"
               then
                 let message, env' = env'#string "division by zero\n" in
                 let nonzero, env' = env'#check_label in
                 env',
                 save_divisor @ (if divisor = x then [] else [Mov (x, divisor)]) @
                 [Sar1 divisor; CJmp ("nz", nonzero); Push message; Call "failure"; Label nonzero]
               else env', []
             in
             env'#push y,
             (match op with
	      | "/" ->
                 [Mov (y, eax);
                  Sar1 eax;
                  Cltd] @
                 unbox_divisor @
                 [IDiv divisor] @
                 restore_divisor @
                 [Sal1 eax;
                  Or1 eax;
                  Mov (eax, y)
                 ] @ env#reload_closure
              | "%" ->
                 [Mov (y, eax);
                  Sar1 eax;
                  Cltd] @
                 unbox_divisor @
                 [IDiv divisor] @
                 restore_divisor @
                 [Sal1 edx;
                  Or1  edx;
                  Mov (edx, y)
                 ] @ env#reload_closure
              | "<" | "<=" | "==" | "!=" | ">=" | ">" ->
                 (match x with
                  | M _ | S _ ->
                     [Binop ("^", eax, eax);
                      Mov   (x, edx);
                      Binop ("cmp", edx, y);
                      Set   (suffix op, "%al");
                      Sal1   eax;
                      Or1    eax;
                      Mov   (eax, y)
                     ] @ env#reload_closure
                  | _ ->
                     [Binop ("^"  , eax, eax);
                      Binop ("cmp", x, y);
                      Set   (suffix op, "%al");
                      Sal1   eax;
                      Or1    eax;
                      Mov   (eax, y)
                     ]
                 )
              | "*" ->
                 if on_stack y
                 then [Dec y; Mov (x, eax); Sar1 eax; Binop (op, y, eax); Or1 eax; Mov (eax, y)]
                 else [Dec y; Mov (x, eax); Sar1 eax; Binop (op, eax, y); Or1 y]
	      | "&&" ->
                 (* dec sets the zero flag for an operand equal to boxed 0 *)
		 [Mov   (x, eax);
                  Dec    eax;
		  Mov   (L 0, eax);
		  Set   ("ne", "%al");

		  Mov   (y, edx);
                  Dec    edx;
		  Mov   (L 0, edx);
		  Set   ("ne", "%dl");

                  Binop (op, edx, eax);
		  Set   ("ne", "%al");
                  Sal1  eax;
                  Or1   eax;
		  Mov   (eax, y)
                 ] @ env#reload_closure
	      | "!!" ->
                 (* untags x | y, that is, (x >> 1) | (y >> 1): sar sets the zero flag *)
		 [Mov   (y, eax);
		  Binop (op, x, eax);
                  Sar1  eax;
                  Mov   (L 0, eax);
		  Set   ("ne", "%al");
                  Sal1  eax;
                  Or1   eax;
		  Mov   (eax, y)
                 ]
	      | "+" ->
                 if on_stack x && on_stack y
                 then [Mov   (x, eax); Dec eax; Binop ("+", eax, y)]
                 else [Binop (op, x, y); Dec y]
              | "-" ->
                 if on_stack x && on_stack y
                 then [Mov   (x, eax); Binop (op, eax, y); Or1 y]
                 else [Binop (op, x, y); Or1 y]
             )

          | LABEL  s
          | FLABEL s
          | SLABEL s    -> env, [Label (env#asm_name s)]

	  | JMP   l     -> (env#set_stack l)#set_barrier, [Jmp (env#asm_name l)]

          | CJMP (s, l) ->
              (* the condition is untagged in %eax, not in its slot: see BINOP *)
              let x, env = env#pop in
              env#set_stack l, [Mov (x, eax); Sar1 eax; Binop ("cmp", L 0, eax); CJmp  (s, env#asm_name l)]

          | BEGIN (f, nargs, nlocals, closure, args, scopes) ->
             let asm_f = env#asm_name f in
             env#assert_empty_stack;
             (* the source line of the function: its first one *)
             let line =
               let rec first = function
               | LINE n :: _ -> Some n
               | (END | BEGIN _) :: _ | [] -> None
               | _ :: code -> first code
               in
               first scode'
             in
             (* a function checks the number of the arguments it is called with, in %ecx (see argc),
                as on x86-64, except the top-level code of the unit, called from C or by another unit
                with none. The check is made before the frame is filled, which takes %ecx: failure
                does not allocate, so the collector, which would scan the frame, does not run *)
             let env, check_argc =
               if f = cmd#topname then env, []
               else
                 let pattern, env = env#string X86_64.arity_failure_format in
                 let name, env = env#string (Subst.subst f) in
                 let correct = X86_64.argc_correct_label asm_f in
                 env,
                 [Binop ("cmp", L nargs, ecx);
                  CJmp  ("e", correct);
                  Push   ecx;
                  Push  (L nargs);
                  Push   name;
                  Push   pattern;
                  Call   "failure";
                  Label  correct]
             in
             let has_closure = closure <> [] in
             let env         = env#enter asm_f nargs nlocals has_closure in
             let env         = env#dbg_enter f args scopes in
             env, [Meta (Printf.sprintf "\t.type %s, @function" asm_f)] @
                  env#dbg_line (Option.value line ~default:0) @
                  [Meta "\t.cfi_startproc"] @
                  (if has_closure then [Push edx; Meta "\t.cfi_def_cfa_offset 8"] else []) @
                  (if f = cmd#topname
                   then
                     [Mov   (M "_init", eax);
                      Binop ("test", eax, eax);
                      CJmp  ("z", "_continue");
                      Ret;
                      Label "_continue";
                      Mov (L 1, M "_init");
                     ]
                   else []
                  ) @
                  [Push ebp;
                   Meta ("\t.cfi_def_cfa_offset " ^ if has_closure then "12" else "8");
                   Meta ("\t.cfi_offset %ebp, -" ^ if has_closure then "12" else "8");
                   Mov (esp, ebp);
                   Meta "\t.cfi_def_cfa_register %ebp"] @
                  check_argc @
                  [Binop ("-", M ("$" ^ env#lsize), esp);
                   Mov (esp, edi);
	           Mov (M "$filler", esi);
	           Mov (M ("$" ^ (env#allocated_size)), ecx);
	           Repmovsl
                  ] @
                  (if f = SM.main_name
                   then
                     [Call "__gc_init"] @
                     (if legacy then [] else set_gc_stack_top) @
                     [Push (I (12, ebp)); Push (I (8, ebp)); Call "set_args"; Binop ("+", L 8, esp)] @
                     (if legacy then [] else reset_gc_stack_top)
                   else []
                  ) @
                  (if f = cmd#topname
                   then 
                    let open Options in
                    List.map (fun i -> Call (labeled_init i)) (List.filter (fun i -> i <> "Std") imports)
                   else []
                  ) @
                  env#dbg_prologue_end line

          | END ->
             let x, env = env#pop in
             env#assert_empty_stack;
             let name = env#fname in
             env#leave, [
                 Mov (x, eax); (*!!*)
                 Label env#epilogue;
               ] @
               leave_frame env edx @
               (if name = X86_64.main_label then [Binop ("^", eax, eax)] else []) @
               [Ret] @
               (if env#is_debug then [Label (X86_64.end_label name)] else []) @
               [Meta "\t.cfi_endproc";
                Meta (Printf.sprintf "\t.set\t%s,\t%d" env#lsize (env#allocated * word_size));
                Meta (Printf.sprintf "\t.set\t%s,\t%d" env#allocated_size env#allocated);
                Meta (Printf.sprintf "\t.size %s, .-%s" name name);
               ]

          | RET ->
             let x = env#peek in
             env, [Mov (x, eax); Jmp env#epilogue]

          | ELEM              -> call env ".elem" 2 false

          | CALL (f, n, tail) -> call env f n tail

          | CALLC (n, tail) -> callc env n tail

          | SEXP (t, n) ->
             let tag, env = tag env t in
             let s, env = env#allocate in
             let env, code = call env ".sexp" (n+1) false in
             env, [Mov (tag, s)] @ code

          | DROP ->
             snd env#pop, []

          | DUP  ->
             let x      = env#peek in
             let s, env = env#allocate in
             env, mov x s

          | SWAP ->
             let x, y = env#peek2 in
             env, [Push x; Push y; Pop x; Pop y]

          | TAG (t, n) ->
             let tag, env = tag env t in
             let s1, env = env#allocate in
             let s2, env = env#allocate in
             let env, code = call env ".tag" 3 false in
             env, [Mov (tag, s1); Mov (L (box n), s2)] @ code

          | ARRAY n ->
             let s, env    = env#allocate in
             let env, code = call env ".array_patt" 2 false in
             env, [Mov (L (box n), s)] @ code

          | PATT StrCmp -> call env ".string_patt" 2 false

          | PATT patt ->
             call env
               (match patt with
                | Boxed   -> ".boxed_patt"
                | UnBoxed -> ".unboxed_patt"
                | Array   -> ".array_tag_patt"
                | String  -> ".string_tag_patt"
                | Sexp    -> ".sexp_tag_patt"
                | Closure -> ".closure_tag_patt"
               ) 1 false
          | LINE (line) ->
             env#gen_line line

          | FAIL ((line, col), value) ->
             let v, env = if value then env#peek, env else env#pop in
             (* the source of the unit, as in the other targets *)
             let s, env = env#string (Filename.basename cmd#get_infile) in
             env, [Push (L (box col)); Push (L (box line)); Push s; Push v; Call "Bmatch_failure"; Binop  ("+", L (4 * word_size), esp)]

          | i ->
             invalid_arg (Printf.sprintf "invalid SM insn: %s\n" (GT.show(insn) i))
        in
        let env'', code'' = compile' env' scode' in
	env'', [Meta (Printf.sprintf "# %s / %s" (GT.show(SM.insn) instr) stack)] @ code' @ code''
  in
  compile' env code

(* A set of strings *)
module S = Set.Make (String)

(* A map indexed by strings *)
module M = Map.Make (String)

(* Environment implementation *)
class env prg topname debug =
  let chars          = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'" in
  (* let make_assoc l i = List.combine l (List.init (List.length l) (fun x -> x + i)) in *)
  (* let rec assoc  x   = function [] -> raise Not_found | l :: ls -> try List.assoc x l with Not_found -> assoc x ls in *)
  object (self)
    inherit SM.indexer prg
    val globals         = S.empty (* a set of global variables         *)
    val stringm         = M.empty (* a string map                      *)
    val scount          = 0       (* string count                      *)
    val stack_slots     = 0       (* maximal number of stack positions *)

    val static_size     = 0       (* static data size                  *)
    val stack           = []      (* symbolic stack                    *)
    val nargs           = 0       (* number of function arguments      *)
    val locals          = []      (* function local variables          *)
    val fname           = ""      (* function name                     *)
    val stackmap        = M.empty (* labels to stack map               *)
    val barrier         = false   (* barrier condition                 *)
    val max_locals_size = 0
    val has_closure     = false
    val publics         = S.empty
    val externs         = S.empty
    val nchecks         = 0       (* the number of labels after run-time checks *)

    (* the debug information (-g): the functions compiled so far; the name, the arguments and the
       tree of the scopes of the current function *)
    val dbg_functions : Dwarf.func list = []
    val dbg_name        = ""
    val dbg_args        = ([] : string list)
    val dbg_scopes      = ([] : SM.scope list)

    method is_debug = debug
    method dbg_functions = List.rev dbg_functions

    (* starts the debug information of the function f, with the arguments args and the scopes *)
    method dbg_enter f args scopes =
      let name = if f = SM.main_name || f = topname then self#asm_name f else Dwarf.source_name f in
      {< dbg_name = name; dbg_args = args; dbg_scopes = scopes >}

    (* the line of the next instruction, and the end of the prologue of a function with the line *)
    method dbg_line n = if debug then [Meta (Dwarf.line n)] else []

    method dbg_prologue_end = function
    | Some n when debug -> [Meta (Dwarf.prologue_end n)]
    | _ -> []

    (* Records the debug information of the function at its end. The CFA is %ebp + 8 in its body, or
       + 12 if the prologue has pushed the closure, at %ebp + 4; the arguments are above the CFA. A
       captured variable is at the address of the closure plus its offset there *)
    method dbg_leave =
      let cfa = if has_closure then 12 else 8 in
      let parameters = List.mapi (fun i name -> {Dwarf.name; place = Dwarf.Fixed (Dwarf.Frame (word_size * i))}) dbg_args in
      let captured =
        match dbg_scopes with
        | [s] ->
           List.map
             (fun (name, j) -> {Dwarf.name; place = Dwarf.Fixed (Dwarf.Indirect (4 - cfa, word_size * (j + 1)))})
             (List.sort (fun (_, i) (_, j) -> Int.compare i j) s.captured)
        | _ -> []
      in
      let locals, inner =
        Dwarf.scopes ~label:self#asm_name ~slot:(fun i -> Dwarf.Frame (- (cfa + word_size * (i + 1)))) dbg_scopes
      in
      {< dbg_functions =
           {Dwarf.name = dbg_name; entry = fname; finish = X86_64.end_label fname; parameters;
            locals = captured @ locals; inner} :: dbg_functions >}

    method publics = S.elements publics

    method register_public name = {< publics = S.add name publics >}
    method register_extern name = {< externs = S.add name externs >}
    method is_external name = S.mem name externs

    (* the functions of the runtime whose closures the unit makes, see X86_64.closure_stubs *)
    val closure_stubs : (string * string * [ `Exactly of int | `At_least of int ]) list = []

    method closure_stub asm_name name n =
      if List.exists (fun (f, _, _) -> f = asm_name) closure_stubs then self
      else {< closure_stubs = (asm_name, name, n) :: closure_stubs >}

    method closure_stubs = List.rev closure_stubs

    (* the names of the tags of the S-expressions that the unit makes or matches (see
       X86_64.tag_symbol) *)
    val tags = S.empty

    (* registers the tag of an S-expression with the constructor name: the operand is its address *)
    method tag name = M ("$" ^ X86_64.tag_symbol name), {< tags = S.add name tags >}

    (* gets the names of all the tags *)
    method tags = S.elements tags

    method max_locals_size = max_locals_size

    method has_closure = has_closure

    method save_closure =
      if has_closure then [Push edx] else []

    method rest_closure =
      if has_closure then [Pop edx] else []

    method reload_closure =
      if has_closure then [Mov (C (*S 0*), edx)] else []

    method fname = fname

    method leave =
      let env =
        if stack_slots > max_locals_size
        then {< max_locals_size = stack_slots >}
        else self
      in
      if debug then env#dbg_leave else env

    method show_stack =
      GT.show(list) (GT.show(opnd)) stack

    method print_locals =
      Printf.printf "LOCALS: size = %d\n" static_size;
      List.iter
        (fun l ->
          Printf.printf "(";
          List.iter (fun (a, i) -> Printf.printf "%s=%d " a i) l;
          Printf.printf ")\n"
        ) locals;
      Printf.printf "END LOCALS\n"

    (* Assert empty stack *)
    method assert_empty_stack = assert (stack = [])

    (* check barrier condition *)
    method is_barrier = barrier

    (* set barrier *)
    method set_barrier = {< barrier = true >}

    (* drop barrier *)
    method drop_barrier = {< barrier = false >}

    (* drop stack *)
    method drop_stack = {< stack = [] >}

    (* associates a stack to a label *)
    method set_stack l = (*Printf.printf "Setting stack for %s\n" l;*)
      {< stackmap = M.add l stack stackmap >}

    (* retrieves a stack for a label *)
    method retrieve_stack l = (*Printf.printf "Retrieving stack for %s\n" l;*)
      try {< stack = M.find l stackmap >} with Not_found -> self

    (* checks if there is a stack for a label *)
    method has_stack l = (*Printf.printf "Retrieving stack for %s\n" l;*)
      M.mem l stackmap

    (* prefixes a function name or a label; the top-level code is main in a program, Init<unit> in
       a unit *)
    method asm_name name =
      if name = SM.main_name then X86_64.main_label
      else if name = topname then name
      else labeled name

    (* gets a name for a global variable *)
    method loc x =
      match x with
      | Value.Global name -> M (labeled_global name)
      | Value.Fun    name -> M ("$" ^ self#asm_name name)
      | Value.Local  i    -> S i
      | Value.Arg    i    -> S (- (i + if has_closure then 2 else 1))
      | Value.Access i    -> I (word_size * (i+1), edx)

    (* allocates a fresh position on a symbolic stack *)
    method allocate =
      let x, n =
        let allocate' = function
        | []                            -> ebx          , 0
        | (S n)::_                      -> S (n+1)      , n+2
        | (R n)::_ when n < num_of_regs -> R (n+1)      , stack_slots
        | _                             -> S static_size, static_size+1
        in
        allocate' stack
      in
      x, {< stack_slots = max n stack_slots; stack = x::stack >}

    (* pushes an operand to the symbolic stack *)
    method push y = {< stack = y::stack >}

    (* pops one operand from the symbolic stack *)
    method pop = let x::stack' = stack in x, {< stack = stack' >}

    (* pops two operands from the symbolic stack *)
    method pop2 = let x::y::stack' = stack in x, y, {< stack = stack' >}

    (* peeks the top of the stack (the stack does not change) *)
    method peek = List.hd stack

    (* peeks two topmost values from the stack (the stack itself does not change) *)
    method peek2 = let x::y::_ = stack in x, y

    (* tag hash: gets a hash for a string tag *)
    method hash tag =
      let h = Stdlib.ref 0 in
      for i = 0 to min (String.length tag - 1) 4 do
        h := (!h lsl 6) lor (String.index chars tag.[i])
      done;
      !h

    (* registers a variable in the environment *)
    method variable x =
      match x with
      | Value.Global name -> {< globals = S.add (labeled_global name) globals >}
      | _                 -> self

    (* registers a string constant *)
    method string x =
      try M ("$" ^ M.find x stringm), self
      with Not_found ->
        let y = Printf.sprintf "string_%d" scount in
        let m = M.add x y stringm in
        M ("$" ^ y), {< scount = scount + 1; stringm = m>}

    (* gets number of arguments in the current function *)
    method nargs = nargs

    (* gets all global variables *)
    method globals = S.elements (S.diff globals externs)

    (* gets all string definitions *)
    method strings = M.bindings stringm

    (* gets a number of stack positions allocated *)
    method allocated = stack_slots

    method allocated_size = X86_64.allocated_size_label fname

    (* enters a function *)
    method enter f nargs nlocals has_closure =
      {< nargs = nargs; static_size = nlocals; stack_slots = nlocals; stack = []; fname = f; has_closure = has_closure >}

    (* returns a label for the epilogue *)
    method epilogue = X86_64.epilogue_label fname

    (* returns a name for local size meta-symbol *)
    method lsize = X86_64.size_label fname

    (* returns a list of live registers *)
    method live_registers depth =
      let rec inner d acc = function
      | []             -> acc
      | (R _ as r)::tl -> inner (d+1) (if d >= depth then (r::acc) else acc) tl
      | _::tl          -> inner (d+1) acc tl
      in
      inner 0 [] stack

    (* a fresh label for the code after a run-time check *)
    method check_label = Printf.sprintf ".Lcheck%d" nchecks, {< nchecks = nchecks + 1 >}

    (* the line information *)
    method gen_line line = self, self#dbg_line line

  end

(* The entries of the closures of the functions of the runtime that the unit makes, as on x86-64 (see
   X86_64.closure_stubs), one of the program: the number of the arguments is in %ecx. The legacy
   runtime takes the arguments of its functions one by one in every call. The call frame information
   follows the pushes of the arguments of failure, so that a debugger finds the caller from it *)
let closure_stubs cmd env =
  List.fold_left
    (fun (env, code) (asm_name, name, arity) ->
      let format, n, cond = X86_64.closure_arity_check arity in
      let pattern, env = env#string format in
      let fname, env = env#string (Subst.subst name) in
      let stub = X86_64.closure_stub_label asm_name in
      let entry =
        if cmd#is_legacy_x32_runtime then asm_name else X86_64.closure_entry ~is_extern:true asm_name
      in
      env,
      code @
      List.map (fun d -> Meta d) (X86_64.shared_symbol_directives Options.Linux stub) @
      [Label stub;
       Meta  "\t.cfi_startproc";
       Binop ("cmp", L n, ecx);
       CJmp  (cond, entry)] @
      List.concat_map (fun x -> [Push x; Meta "\t.cfi_adjust_cfa_offset 4"]) [ecx; L n; fname; pattern] @
      [Call  "failure";
       Meta  "\t.cfi_endproc"])
    (env, []) env#closure_stubs

(* Generates an assembler text for a program: first compiles the program into
   the stack code, then generates x86 assember code, then prints the assembler file
*)
let genasm cmd prog =
  let sm        = SM.compile cmd prog in
  let env, code = compile cmd (new env sm cmd#topname cmd#is_debug) (fst (fst prog)) sm in
  let env, stubs = closure_stubs cmd env in
  let globals =
    List.map (fun s -> Meta (Printf.sprintf "\t.globl\t%s" s)) env#publics
  in
  let data = [Meta "\t.data"] @
             (List.map (fun (s, v) -> Meta (Printf.sprintf "%s:\t.string\t%s" v (X86_64.asm_string s))) env#strings) @
             (* the words are aligned, as on x86-64: see X86_64.genasm *)
             [Meta (Printf.sprintf "\t.balign\t%d" word_size);
              Meta "_init:\t.int 0";
              Meta "\t.section custom_data,\"aw\",@progbits";
              Meta (Printf.sprintf "\t.balign\t%d" word_size);
              Meta (Printf.sprintf "filler:\t.fill\t%d, 4, 1" env#max_locals_size)] @
              List.map (fun s -> Meta (Printf.sprintf "%s:\t.int\t1" s)) env#globals @
              List.map (fun d -> Meta d)
                (X86_64.tag_definitions Options.Linux ~prefixed:Fun.id env#tags)
  in
  let source = cmd#get_absolute_infile in
  let quote = X86_64.asm_string in
  (* the debug information, as on x86-64 (see X86_64.genasm) *)
  let debug_info =
    if cmd#is_debug then
      Dwarf.unit_directives ~os:Options.Linux ~quote ~word_size ~source ~text_first:".Ltext"
        ~text_last:".Letext" ~functions:env#dbg_functions
        ~globals:
          (List.map
             (fun s -> (String.sub s (String.length global_label) (String.length s - String.length global_label), s))
             env#globals)
    else ""
  in
  let asm = Buffer.create 1024 in
  List.iter
    (fun i -> Buffer.add_string asm (Printf.sprintf "%s\n" @@ show i))
    ([Meta (Printf.sprintf "\t.file %s" (quote source))] @
     (if cmd#is_debug then [Meta (Dwarf.file_directive ~quote source)] else []) @
      globals @
      data @
      [Meta "\t.text"; Label ".Ltext"] @
      code @ env#dbg_line 0 @ stubs @
      (if cmd#is_debug then [Label ".Letext"] else []));
  Buffer.add_string asm debug_info;
  Buffer.contents asm

(* Builds a program: generates the assembler file and compiles it with the gcc toolchain *)
let build cmd prog =
  let find_objects imports search_path =
    let module S = Set.Make (String) in
    let rec iterate acc s = function
    | []              -> acc
    | import::imports ->
       if S.mem import s
       then iterate acc s imports
       else
         let path, intfs = Interface.find import (search_path import) in
         iterate
           ((Filename.concat path (import ^ ".o")) :: acc)
           (S.add import s)
           ((List.map (function `Import name -> name | _ -> invalid_arg "must not happen") @@
             List.filter (function `Import _ -> true | _ -> false) intfs) @
             imports)
    in
    iterate [] (S.add "Std" S.empty) imports
  in
  let asm = genasm cmd prog in
  (* the x86-32 code is for GNU/Linux only; the errors in the program, which genasm finds, come first *)
  if cmd#target_os = Options.Darwin then
    raise (Options.Toolchain_error "the x86-32 targets ('-32', '-m32-legacy') are supported on GNU/Linux only");
  cmd#dump_file "s" asm;
  cmd#dump_file "i" (Interface.gen prog);
  let inc  = cmd#get_runtime_path in
  match cmd#get_mode with
  | `Default ->
     let objs = find_objects (fst @@ fst prog) cmd#get_search_path in
     (* the code addresses data absolutely, so it is not position-independent; the stack is not
        executable (as on x86-64), which the object of the assembler file must say *)
     X86_64.run_assembler "gcc"
       (["-m32"; "-no-pie"; "-Wa,--noexecstack"; "-o"; cmd#get_output_file; cmd#basename ^ ".s"] @ objs @
        [Filename.concat inc "runtime.a"])
  | `Compile ->
     X86_64.run_assembler "gcc" ["-m32"; "-Wa,--noexecstack"; "-c"; cmd#basename ^ ".s"]
  | _ -> invalid_arg "must not happen"
