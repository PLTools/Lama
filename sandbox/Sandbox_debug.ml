(* The debugger of the page: a program run step by step, with the interpreters of the compiler.

   A run of lamac.js (see Sandbox_process.ml) whose "lamaProcess" has task "debug" compiles its source
   file as "lamac -i" or "lamac -s" does (the mode is that of its command line), runs the program once
   to its end with the step hooks of the interpreters (Language.eval, SM.run), and gives the run a
   session, "session": the program stays compiled, and the session runs it again from its start, with
   the same input, to show the state at any of its steps (it replays it). This module, linked
   (-linkall) after Sandbox_sm and before the driver, does it when it is initialised, and exits, so
   that the driver does not run; the session is then used by web/lama.js (see lama.debug there).

   The steps:
   - "-s": an instruction that the stack machine runs, the state before it; the pseudo-instructions
     that do nothing (the declarations, the labels, LINE, SLABEL) are not steps;
   - "-i": an expression of the source that the interpreter evaluates next ("before"), or that it has
     evaluated, with its value ("after"); after a failure, one more step ("fail") at the expression
     that fails, the innermost one being evaluated.
   The first run (the run to the end) stops after "limit" steps (lamaProcess.limit) if the program is
   longer.

   The session (steps are numbered from 0 here):
   - mode: "i" or "s"; total: the number of the steps; limited: whether the first run was stopped at
     the limit; failure: the message of the failure or the error that ended the program, as the driver
     writes it ("*** FAILURE: ...", "Error: ..."), or null; exitCode: that of the driver;
   - positions, depths: Int32Arrays of the steps: the number of the instruction (-s), or 4 times the
     number of the span (in spans) plus 0 (before), 1 (after) or 2 (fail) (-i); and the depth of the
     calls (the number of the functions called and not returned, 0 in the top-level code);
   - outputMarks, inputMarks: Int32Arrays of pairs (step, n): from that step on, the program has
     written n bytes of output, and read n bytes of its input, until the next pair;
   - output: all the output of the first run, input: the input as the program reads it (strings of
     bytes);
   - spans (-i): the spans of the steps by their numbers, [line, column, line, column];
     sm (-s): the code, as lama.sm gives it (see Sandbox_sm.ml);
   - replay(lo, hi, stop): runs the program again from its start up to the step stop, and returns the
     snapshots of the state at the steps from lo to hi (and up to stop); the state at stop is kept,
     for expand;
   - expand(step, id): the parts of the value id of the snapshot of the step, which the snapshot did
     not give (deeper than its depth): {id: node}; it replays the program up to the step first if the
     state kept is not that of the step.

   A snapshot (see Sm.snapshot and Src.snapshot): {step, depth, heap} and, for -s, index (the
   instruction), stack (the operand stack, the top first), frames (the innermost first: {name, index,
   args, locals, captured}, each a list of {name, value}), globals; for -i, kind ("before", "after",
   "fail"), span, value (after an expression that gives one), frames ({name, call, args, locals,
   captured}: call is the span of the call), globals.
   A value is an integer (a number), or {r: id}, a node of heap, which has the values that are not
   integers by their ids, so that a value shared, or in a cycle, is one node:
   {kind, preview, size, tag, name, items, captured, text, more}: kind is "string" (text), "array",
   "sexp" (tag, items), "closure" (name, captured), "builtin" (name), "reference" (text) or "element"
   (items: the aggregate and the index); preview is a short text of the value, as "string" shows it;
   items is missing in a node deeper than the depth of a snapshot (more is true), which expand gives *)

open Js_of_ocaml

let inject = Js.Unsafe.inject
let obj = Js.Unsafe.obj
let str s = inject (Js.string s)
let list l = inject (Js.array (Array.of_list l))
let set o (k : string) v = Js.Unsafe.set o (Js.string k) v
let span_js ((l, c), (l', c')) = inject (Js.array [| l; c; l'; c' |])

(* The limits of a snapshot: the depth of the values given, the number of the values with their
   parts, the number of the elements of an aggregate and of the values of a stack, the length of a
   string and of a preview *)
let max_depth = 3
let max_nodes = 400
let max_items = 100
let max_text = 200
let max_preview = 60

(* raised by a step hook to stop a run *)
exception Stop

(* Int32Arrays that grow *)
module Ints = struct
  type t = { mutable a : (int32, Bigarray.int32_elt, Bigarray.c_layout) Bigarray.Array1.t; mutable n : int }

  let create () = { a = Bigarray.Array1.create Bigarray.int32 Bigarray.c_layout 4096; n = 0 }

  let push t x =
    if t.n = Bigarray.Array1.dim t.a then (
      let a = Bigarray.Array1.create Bigarray.int32 Bigarray.c_layout (2 * t.n) in
      Bigarray.Array1.blit t.a (Bigarray.Array1.sub a 0 t.n);
      t.a <- a);
    Bigarray.Array1.unsafe_set t.a t.n (Int32.of_int x);
    t.n <- t.n + 1

  let get t i = Int32.to_int (Bigarray.Array1.get t.a i)
  let length t = t.n

  let to_js t =
    let a = Typed_array.from_genarray Typed_array.Int32_signed (Bigarray.genarray_of_array1 t.a) in
    Js.Unsafe.meth_call a "slice" [| inject 0; inject t.n |]
end

(* The values of the interpreters (Language.Value.t) in snapshots: what tells the closures of an
   interpreter (its function, and the values it captures, with their names), the names of the
   variables of the stack machine (designation), a key of a closure for the hash of the table of the
   values (closure_key) *)
type ('a, 'b) describe = {
  closure : ('a, 'b) Language.Value.t -> string * (string * ('a, 'b) Language.Value.t) list;
  designation : Language.Value.designation -> string;
  closure_key : ('a, 'b) Language.Value.t -> int;
}

(* The text of a string, its bytes cut at max_text, with the control characters, the quote and the
   backslash escaped *)
let string_text s =
  let n = Bytes.length s in
  let b = Buffer.create (min n max_text + 8) in
  Bytes.iteri
    (fun i c ->
      if i < max_text then
        match c with
        | '\n' -> Buffer.add_string b "\\n"
        | '\t' -> Buffer.add_string b "\\t"
        | '"' -> Buffer.add_string b "\\\""
        | '\\' -> Buffer.add_string b "\\\\"
        | c when Char.code c < 32 -> Buffer.add_string b (Printf.sprintf "\\x%02x" (Char.code c))
        | c -> Buffer.add_char b c)
    s;
  Buffer.contents b

(* A short text of a value, as the function "string" shows it (Language.Value.string_val), cut at
   max_preview characters (then "…"), with "↺" for a value inside itself *)
let preview describe v =
  let b = Buffer.create 80 in
  let exception Full in
  let add s =
    Buffer.add_string b s;
    if Buffer.length b > max_preview then raise Full
  in
  let rec go path v =
    match v with
    | Language.Value.Int n -> add (string_of_int n)
    | _ when List.memq v path -> add "↺"
    | Language.Value.String s -> add "\""; add (string_text s); add "\""
    | Language.Value.Array a -> add "["; fields (v :: path) a; add "]"
    | Language.Value.Sexp ("cons", ([||] | [| _; _ |])) -> add "{"; cells path v; add "}"
    | Language.Value.Sexp (t, a) ->
        add t;
        if Array.length a > 0 then (add " ("; fields (v :: path) a; add ")")
    | Language.Value.Closure _ -> add ("<closure " ^ fst (describe.closure v) ^ ">")
    | Language.Value.Builtin f -> add ("<builtin " ^ f ^ ">")
    | Language.Value.FunRef (f, _, _, _) -> add ("<function " ^ Language.Subst.subst f ^ ">")
    | Language.Value.Var d -> add ("<reference to " ^ describe.designation d ^ ">")
    | Language.Value.Elem _ -> add "<element>"
  and fields path a = Array.iteri (fun i x -> if i > 0 then add ", "; go path x) a
  and cells path v =
    match v with
    | Language.Value.Sexp ("cons", [| x; tail |]) when not (List.memq v path) -> (
        go (v :: path) x;
        match tail with
        | Language.Value.Int 0 | Language.Value.Sexp ("cons", [||]) -> ()
        | Language.Value.Sexp ("cons", [| _; _ |]) when not (List.memq tail path) -> add ", "; cells (v :: path) tail
        | _ -> add " | "; go (v :: path) tail)
    | Language.Value.Sexp ("cons", [||]) -> ()
    | _ -> add "↺"
  in
  (try go [] v with Full -> ());
  let s = Buffer.contents b in
  if String.length s > max_preview then String.sub s 0 max_preview ^ "…" else s

(* The values of a snapshot: each value that is not an integer is a node with a number (its id), the
   same for the same value (physically), so that sharing and cycles show; the nodes are made in the
   order of their depths (from the roots: the stack, the variables), with their parts down to
   max_depth, and no more than max_nodes with their parts; the deeper ones have no parts (expand) *)
type ('a, 'b) heap = {
  describe : ('a, 'b) describe;
  ids : (int, (('a, 'b) Language.Value.t * int) list) Hashtbl.t; (* by the hash of a value *)
  values : (int, ('a, 'b) Language.Value.t) Hashtbl.t; (* by id *)
  nodes : Js.Unsafe.any; (* the JavaScript object of the nodes by id *)
  queue : (int * ('a, 'b) Language.Value.t * int) Queue.t; (* the nodes to make, with their depths *)
  mutable next : int;
  mutable full : int; (* the nodes made with their parts *)
}

let new_heap describe =
  { describe; ids = Hashtbl.create 64; values = Hashtbl.create 64; nodes = obj [||]; queue = Queue.create ();
    next = 1; full = 0 }

(* a hash of a value, which does not change while the program is stopped *)
let value_hash heap = function
  | Language.Value.String s -> 1 + (8 * Bytes.length s)
  | Language.Value.Array a -> 2 + (8 * Array.length a)
  | Language.Value.Sexp (t, a) -> 3 + (8 * (Hashtbl.hash t + Array.length a))
  | Language.Value.Closure _ as v -> 4 + (8 * heap.describe.closure_key v)
  | Language.Value.Builtin f -> 5 + (8 * Hashtbl.hash f)
  | _ -> 6

(* A value in a snapshot: an integer, or the id of its node, which is made if it is new, at the depth *)
let value heap depth v =
  match v with
  | Language.Value.Int n -> inject n
  | _ ->
      let h = value_hash heap v in
      let bucket = Option.value (Hashtbl.find_opt heap.ids h) ~default:[] in
      let id =
        match List.find_opt (fun (v', _) -> v' == v) bucket with
        | Some (_, id) -> id
        | None ->
            let id = heap.next in
            heap.next <- id + 1;
            Hashtbl.replace heap.ids h ((v, id) :: bucket);
            Hashtbl.replace heap.values id v;
            Queue.add (id, v, depth) heap.queue;
            id
      in
      obj [| ("r", inject id) |]

let named heap depth l =
  list (List.map (fun (name, v) -> obj [| ("name", str name); ("value", value heap depth v) |]) l)

(* The node of the value v at the depth, with its parts if full *)
let node heap ~full depth v =
  let n = obj [| ("preview", str (preview heap.describe v)) |] in
  let kind k = set n "kind" (str k) in
  let items a =
    set n "size" (inject (Array.length a));
    if full then
      set n "items"
        (list (List.init (min max_items (Array.length a)) (fun i -> value heap (depth + 1) a.(i))))
    else set n "more" (inject Js._true)
  in
  (match v with
  | Language.Value.String s ->
      kind "string";
      set n "size" (inject (Bytes.length s));
      set n "text" (str (string_text s))
  | Language.Value.Array a -> kind "array"; items a
  | Language.Value.Sexp (t, a) -> kind "sexp"; set n "tag" (str t); items a
  | Language.Value.Closure _ ->
      kind "closure";
      let name, captured = heap.describe.closure v in
      set n "name" (str name);
      set n "size" (inject (List.length captured));
      if full then set n "captured" (named heap (depth + 1) captured)
      else if captured <> [] then set n "more" (inject Js._true)
  | Language.Value.Builtin f -> kind "builtin"; set n "name" (str f)
  | Language.Value.FunRef (f, _, _, _) -> kind "builtin"; set n "name" (str (Language.Subst.subst f))
  | Language.Value.Var d -> kind "reference"; set n "text" (str (heap.describe.designation d))
  | Language.Value.Elem (x, j) -> kind "element"; items [| x; j |]
  | Language.Value.Int _ -> ());
  n

(* Makes the nodes waiting in the queue; returns the ids of those made *)
let fill heap =
  let made = ref [] in
  while not (Queue.is_empty heap.queue) do
    let id, v, depth = Queue.pop heap.queue in
    let full = depth < max_depth && heap.full < max_nodes in
    if full then heap.full <- heap.full + 1;
    Js.Unsafe.set heap.nodes id (node heap ~full depth v);
    made := id :: !made
  done;
  !made

(* The parts of the node id, and of the values in them down to max_depth from it *)
let expand_node heap id =
  match Hashtbl.find_opt heap.values id with
  | None -> obj [||]
  | Some v ->
      heap.full <- 0;
      Js.Unsafe.set heap.nodes id (node heap ~full:true 0 v);
      let made = fill heap in
      let nodes = obj [||] in
      List.iter (fun id -> Js.Unsafe.set nodes id (Js.Unsafe.get heap.nodes id)) (id :: made);
      nodes

(* ------------------------------------------------------------------------------------------------ *)
(* The input and the output of the runs *)

(* The input of a run, as Sandbox_process.ml gives it (a newline after a last line without one) *)
let input_of run =
  let s = Js.to_string (Js.Unsafe.get run "stdin") in
  if s = "" || s.[String.length s - 1] = '\n' then s else s ^ "\n"

(* Gives the standard input from its start again: what the run before has not read is dropped. The
   program reads it through the buffer of Scanf returned (Language.eval, SM.run), a new one: that of
   the standard input would keep what it has read ahead, and that it has reached the end *)
let reset_input input =
  Sys_js.set_channel_filler stdin (fun () -> raise End_of_file);
  (try
     while true do
       ignore (input_line stdin)
     done
   with End_of_file -> ());
  let rest = ref input in
  Sys_js.set_channel_filler stdin (fun () ->
      let s = !rest in
      if s = "" then raise End_of_file;
      rest := "";
      s);
  Scanf.Scanning.from_channel stdin

(* The number of the bytes of the input that the program has read through the buffer *)
let input_read buffer = Scanf.bscanf buffer "%n" Fun.id

(* The output of the first run; the replays write theirs nowhere *)
let output = Buffer.create 1024
let keep_output = ref true

(* ------------------------------------------------------------------------------------------------ *)
(* A session *)

type session = {
  limit : int;
  positions : Ints.t;
  depths : Ints.t;
  output_marks : Ints.t;
  input_marks : Ints.t;
  mutable total : int;
  mutable limited : bool;
  mutable failure : string option;
  mutable exit_code : int;
  (* during a run *)
  mutable count : int; (* the steps so far *)
  mutable first : bool; (* the first run *)
  mutable lo : int;
  mutable hi : int;
  mutable stop : int;
  mutable snapshots : Js.Unsafe.any list;
  mutable input : Scanf.Scanning.in_channel; (* the buffer of the input of the run *)
  mutable output_length : int;
}

let new_session limit =
  {
    limit;
    positions = Ints.create ();
    depths = Ints.create ();
    output_marks = Ints.create ();
    input_marks = Ints.create ();
    total = 0;
    limited = false;
    failure = None;
    exit_code = 0;
    count = 0;
    first = true;
    lo = 0;
    hi = -1;
    stop = max_int;
    snapshots = [];
    input = Scanf.Scanning.stdin;
    output_length = 0;
  }

(* A step of a run, at the position and the depth: its number. The first run records it, and stops
   at the limit; a replay checks that it is the step of the first run *)
let step session position depth =
  let k = session.count in
  if session.first then (
    if k >= session.limit then (
      session.limited <- true;
      raise Stop);
    Ints.push session.positions position;
    Ints.push session.depths depth;
    let n = Buffer.length output in
    if n <> session.output_length then (
      session.output_length <- n;
      Ints.push session.output_marks k;
      Ints.push session.output_marks n;
      Ints.push session.input_marks k;
      Ints.push session.input_marks (input_read session.input)))
  else if k >= session.total || Ints.get session.positions k <> position then
    failwith (Printf.sprintf "the program does not run again as it ran first, at step %d" k);
  session.count <- k + 1;
  k

(* Whether a run makes the snapshot of the step k *)
let shown session k = session.lo <= k && k <= session.hi

(* After the step k (and its snapshot): whether the run stops there *)
let after session k = if k >= session.stop then raise Stop

(* Runs the program (run) with the step hook, from its start; the first run records the steps. The
   failure or the error that ends the program, as the driver reports it (source: the name of the
   source file), or None *)
let run_program session ~source ~first ~lo ~hi ~stop run =
  session.first <- first;
  session.count <- 0;
  session.lo <- lo;
  session.hi <- hi;
  session.stop <- stop;
  session.snapshots <- [];
  keep_output := first;
  let outcome =
    try
      run ();
      None
    with
    | Stop -> None
    | Language.Lama_failure msg -> Some ("*** FAILURE: " ^ msg)
    | Language.Semantic_error e -> Some ("Error: " ^ Language.error_message ~source e)
  in
  if first then (
    session.failure <- outcome;
    session.exit_code <- (if outcome = None then 0 else 255);
    let n = Buffer.length output in
    if n <> session.output_length then (
      (* the output of the last step *)
      Ints.push session.output_marks session.count;
      Ints.push session.output_marks n;
      Ints.push session.input_marks session.count;
      Ints.push session.input_marks (input_read session.input)));
  outcome

(* ------------------------------------------------------------------------------------------------ *)
(* The stack machine (-s) *)

module Sm = struct
  type fn = {
    fname : string; (* its label *)
    args : string list;
    scopes : SM.scope list;
  }

  let instruction_is_step = function
    | SM.IMPORT _ | SM.PUBLIC _ | SM.EXTERN _ | SM.LINE _ | SM.SLABEL _ | SM.LABEL _ | SM.FLABEL _ -> false
    | _ -> true

  let source_name f = if String.length f > 7 && String.sub f 0 7 = "_lambda" then "a lambda" else Language.Subst.subst f

  type program = {
    code : (SM.insn * Language.Loc.span option) array;
    fn_of : int array; (* the number of the BEGIN of the function of an instruction, or -1 *)
    fns : (int, fn) Hashtbl.t; (* by the number of their BEGIN *)
    labels : (string, int) Hashtbl.t; (* the numbers of the scope labels *)
    begins : (string, int) Hashtbl.t; (* the numbers of the BEGINs of the functions by their labels *)
    globals : string list;
  }

  let program code =
    let code = Array.of_list code in
    let n = Array.length code in
    let fn_of = Array.make n (-1) in
    let fns = Hashtbl.create 16 and labels = Hashtbl.create 64 and begins = Hashtbl.create 16 in
    let globals = ref [] in
    let global = function
      | Language.Value.Global x -> if not (List.mem x !globals) then globals := x :: !globals
      | _ -> ()
    in
    let current = ref (-1) in
    Array.iteri
      (fun i (insn, _) ->
        (match insn with
        | SM.BEGIN (f, _, _, _, args, scopes) ->
            current := i;
            Hashtbl.replace fns i { fname = f; args; scopes };
            Hashtbl.replace begins f i
        | SM.SLABEL l -> Hashtbl.replace labels l i
        | SM.LD x | SM.LDA x | SM.ST x -> global x
        | _ -> ());
        fn_of.(i) <- !current)
      code;
    { code; fn_of; fns; labels; begins; globals = List.rev !globals }

  (* The names of the locals of the function in scope at the instruction i, with their slots: those
     of the innermost scope first, a name once; and the names of the values the function captures,
     with their indices in its closure, in their order there *)
  let locals p fn i =
    let within (s : SM.scope) =
      match (Hashtbl.find_opt p.labels s.blab, Hashtbl.find_opt p.labels s.elab) with
      | Some b, Some e -> b <= i && i <= e
      | _ -> false
    in
    (* the scopes around i, the innermost first *)
    let rec around acc = function
      | [] -> acc
      | (s : SM.scope) :: rest -> around (if within s then around (s :: acc) s.subs else acc) rest
    in
    List.fold_left
      (fun acc (x, slot) -> if List.mem_assoc x acc then acc else acc @ [ (x, slot) ])
      []
      (List.concat_map (fun (s : SM.scope) -> s.names) (around [] fn.scopes))

  let captured fn =
    List.sort (fun (_, i) (_, j) -> compare i j) (List.concat_map (fun (s : SM.scope) -> s.captured) fn.scopes)

  (* The name of the function at the label f as the source names it: a lambda by where it is *)
  let function_name p f =
    if f = "_main" then "the top level"
    else if source_name f <> "a lambda" then source_name f
    else
      match Hashtbl.find_opt p.begins f with
      | Some b -> (
          match snd p.code.(b) with
          | Some ((l, c), _) -> Printf.sprintf "a lambda at %d:%d" l c
          | None -> "a lambda")
      | None -> "a lambda"

  let describe p : (string, SM.value array) describe =
    {
      closure =
        (function
        | Language.Value.Closure (_, _, f, values) ->
            let names =
              match Hashtbl.find_opt p.begins f with
              | Some b -> (
                  match Hashtbl.find_opt p.fns b with Some fn -> captured fn | None -> [])
              | None -> []
            in
            ( function_name p f,
              List.mapi
                (fun i v ->
                  ( (match List.find_opt (fun (_, j) -> j = i) names with Some (x, _) -> x | None -> Printf.sprintf "captured %d" i),
                    v ))
                (Array.to_list values) )
        | _ -> ("", []));
      designation =
        (function
        | Language.Value.Global x -> x
        | Language.Value.Local i -> Printf.sprintf "local %d" i
        | Language.Value.Arg i -> Printf.sprintf "argument %d" i
        | Language.Value.Access i -> Printf.sprintf "captured %d" i
        | Language.Value.Fun f -> f);
      closure_key = (function Language.Value.Closure (_, _, f, _) -> Hashtbl.hash f | _ -> 0);
    }

  (* The frame of the function of the instruction i, with the local state loc *)
  let frame p heap i (loc : SM.local) =
    let fn = if p.fn_of.(i) >= 0 then Hashtbl.find_opt p.fns p.fn_of.(i) else None in
    let at a j = if j < Array.length a then Some a.(j) else None in
    let fname, args, locals, captured =
      match fn with
      | None -> ("", [], [], [])
      | Some fn ->
          ( fn.fname,
            List.filter_map (fun x -> x) (List.mapi (fun j x -> Option.map (fun v -> (x, v)) (at loc.args j)) fn.args),
            List.filter_map (fun (x, slot) -> Option.map (fun v -> (x, v)) (at loc.locals slot)) (locals p fn i),
            List.filter_map (fun (x, j) -> Option.map (fun v -> (x, v)) (at loc.closure j)) (captured fn) )
    in
    obj
      [|
        ("name", str (if fname = "" then "" else function_name p fname));
        ("index", inject i);
        ("args", named heap 0 args);
        ("locals", named heap 0 locals);
        ("captured", named heap 0 captured);
      |]

  let snapshot p k depth i ((cstack, stack, glob, loc) : SM.config) =
    let heap = new_heap (describe p) in
    let stack_values = List.filteri (fun j _ -> j < max_items) stack in
    let stack_js = list (List.map (value heap 0) stack_values) in
    let frames =
      frame p heap i loc
      :: List.filter_map
           (fun (code, loc') ->
             match code with (ret, _) :: _ -> Some (frame p heap (ret - 1) loc') | [] -> None)
           (List.filteri (fun j _ -> j < max_items) cstack)
    in
    let globals = named heap 0 (List.map (fun x -> (x, glob x)) p.globals) in
    ignore (fill heap);
    ( heap,
      obj
        [|
          ("step", inject k);
          ("depth", inject depth);
          ("index", inject i);
          ("stack", stack_js);
          ("stackSize", inject (List.length stack));
          ("frames", list frames);
          ("framesSize", inject (List.length cstack + 1));
          ("globals", globals);
          ("heap", heap.nodes);
        |] )
end

(* ------------------------------------------------------------------------------------------------ *)
(* The interpreter of the source (-i) *)

module Src = struct
  open Language

  type value = Expr.t Expr.value
  type state = value State.t

  type frame = {
    fname : string;
    call : Loc.span option; (* the span of the call *)
    entry : int; (* the level of its state when it is called: that of its arguments *)
    mutable state : state;
  }

  let describe : (Expr.t, value State.t array) describe =
    {
      closure =
        (function
        | Value.Closure (name, args, body, [| st |]) ->
            ( (match name with Some f -> Subst.subst f | None -> "a lambda"),
              List.filter_map
                (fun x ->
                  match State.local st x with
                  | Some (Value.FunRef _) | None -> None
                  | Some v -> Some (x, v))
                (Expr.free_names args body) )
        | Value.Closure (name, _, _, _) -> ((match name with Some f -> Subst.subst f | None -> "a lambda"), [])
        | _ -> ("", []));
      designation = (function Value.Global x -> x | _ -> "?");
      closure_key = (function Value.Closure (Some f, _, _, _) -> Hashtbl.hash f | _ -> 0);
    }

  (* The variables of the scopes of a state above the top level: the arguments, the locals and the
     captured ones of the frame which entered at the level entry, the innermost first *)
  let variables entry (st : state) =
    let rec levels acc = function
      | State.L (scope, s, enclosing) as st ->
          levels ((State.level st, scope, s) :: acc) enclosing
      | _ -> List.rev acc
    in
    let seen = ref [] in
    let args = ref [] and locals = ref [] and captured = ref [] in
    List.iter
      (fun (level, scope, s) ->
        List.iter
          (fun (x, k) ->
            if k = Mut && not (List.mem x !seen) then (
              seen := x :: !seen;
              match (try Some (s x) with _ -> None) with
              | Some v ->
                  let l = if level > entry then locals else if level = entry then args else captured in
                  l := !l @ [ (x, v) ]
              | None -> ()))
          scope)
      (levels [] st);
    (!args, !locals, !captured)

  let rec globals (st : state) =
    match st with
    | State.L (_, _, enclosing) -> globals enclosing
    | State.G (scope, s) ->
        List.filter_map
          (fun (x, k) -> if k = Mut then (try Some (x, s x) with _ -> None) else None)
          scope
    | State.I -> []

  let snapshot k depth kind span result frames (st : state) =
    let heap = new_heap describe in
    let value_js = Option.map (value heap 0) result in
    let frames_js =
      List.mapi
        (fun j f ->
          let args, locals, captured = variables f.entry (if j = 0 then st else f.state) in
          obj
            [|
              ("name", str f.fname);
              ("call", match f.call with Some sp -> span_js sp | None -> inject Js.null);
              ("args", named heap 0 args);
              ("locals", named heap 0 locals);
              ("captured", named heap 0 captured);
            |])
        (List.filteri (fun j _ -> j < max_items) frames)
    in
    let globals_js = named heap 0 (globals st) in
    ignore (fill heap);
    let s =
      obj
        [|
          ("step", inject k);
          ("depth", inject depth);
          ("kind", str kind);
          ("span", match span with Some sp -> span_js sp | None -> inject Js.null);
          ("frames", list frames_js);
          ("framesSize", inject (List.length frames));
          ("globals", globals_js);
          ("heap", heap.nodes);
        |]
    in
    Option.iter (fun v -> set s "value" v) value_js;
    (heap, s)
end

(* ------------------------------------------------------------------------------------------------ *)

(* The session of the program compiled from the command line of the run, after its first run *)
let start run =
  let cmd = new Options.options Sys.argv in
  let source = Filename.basename cmd#get_infile in
  Language.warning_handler := (fun w -> Sandbox_sm.warning (Language.error_message ~source w));
  let prog = Language.run_parser cmd in
  let limit = match Js.Optdef.to_option (Js.Unsafe.get run "limit") with Some n -> n | None -> 1_000_000 in
  let session = new_session limit in
  let input = input_of run in
  Sys_js.set_channel_flusher stdout (fun s -> if !keep_output then Buffer.add_string output s);
  (* the state where the last run stopped: its step, and the expansion of the values of its snapshot *)
  let live = ref None in
  let replay_with run_once lo hi stop =
    session.input <- reset_input input;
    live := None;
    ignore (run_once ~first:false ~lo ~hi ~stop)
  in
  let js = obj [||] in
  let finish ~run_once =
    session.input <- reset_input input;
    ignore (run_once ~first:true ~lo:0 ~hi:(-1) ~stop:max_int);
    session.total <- Ints.length session.positions;
    set js "total" (inject session.total);
    set js "limited" (inject (Js.bool session.limited));
    set js "failure" (match session.failure with Some f -> str f | None -> inject Js.null);
    set js "exitCode" (inject session.exit_code);
    set js "positions" (Ints.to_js session.positions);
    set js "depths" (Ints.to_js session.depths);
    set js "outputMarks" (Ints.to_js session.output_marks);
    set js "inputMarks" (Ints.to_js session.input_marks);
    set js "output" (inject (Js.bytestring (Buffer.contents output)));
    set js "input" (inject (Js.bytestring input));
    set js "replay"
      (inject
         (Js.wrap_callback (fun lo hi stop ->
              replay_with run_once lo hi stop;
              list (List.rev session.snapshots))));
    set js "expand"
      (inject
         (Js.wrap_callback (fun k id ->
              (match !live with
              | Some (k', _) when k' = k -> ()
              | _ -> replay_with run_once k k k);
              match !live with Some (_, expand) -> expand id | None -> obj [||])))
  in
  (match cmd#get_mode with
  | `SM ->
      let code = SM.compile_spans cmd prog in
      let p = Sm.program code in
      let is_step = Array.map (fun (insn, _) -> Sm.instruction_is_step insn) p.code in
      let prg = List.map fst code in
      (* the numbers of the arguments of the builtins, as the driver gives them (Driver.ml) *)
      let arity = SM.builtin_arity cmd in
      let run_once ~first ~lo ~hi ~stop =
        (* the depth of the calls, from the control stack before *)
        let last_cstack = ref [] and last_depth = ref 0 in
        let depth_of cstack =
          (if cstack != !last_cstack then
             last_depth :=
               match cstack with
               | _ :: t when t == !last_cstack -> !last_depth + 1
               | _ -> (
                   match !last_cstack with
                   | _ :: t when t == cstack -> !last_depth - 1
                   | _ -> List.length cstack));
          last_cstack := cstack;
          !last_depth
        in
        let hook i ((cstack, _, _, _) as conf) =
          let depth = depth_of cstack in
          if is_step.(i) then (
            let k = step session i depth in
            if shown session k then (
              let heap, s = Sm.snapshot p k depth i conf in
              if k = stop then live := Some (k, expand_node heap);
              session.snapshots <- s :: session.snapshots);
            after session k)
        in
        run_program session ~source ~first ~lo ~hi ~stop (fun () -> SM.run ~step:hook ~input:session.input ~file:source ~arity prg)
      in
      set js "mode" (str "s");
      set js "sm" (Sandbox_sm.groups code);
      finish ~run_once
  | _ ->
      (* checked as the compiler checks it, as the driver does before it runs it (Driver.ml) *)
      ignore (SM.compile cmd prog);
      let arity = SM.builtin_arity cmd in
      (* the numbers of the spans, by a key of their numbers (a hash of the span, which is cheaper
         than that of Hashtbl, at every step) *)
      let spans = Hashtbl.create 256 and span_list = ref [] and nspans = ref 0 in
      let span_id (((l, c), (l', c')) as sp) =
        let key = (((((l * 263) + c) * 263) + l') * 263) + c' in
        let bucket = Option.value (Hashtbl.find_opt spans key) ~default:[] in
        match List.assoc_opt sp bucket with
        | Some id -> id
        | None ->
            let id = !nspans in
            incr nspans;
            Hashtbl.replace spans key ((sp, id) :: bucket);
            span_list := sp :: !span_list;
            id
      in
      let run_once ~first ~lo ~hi ~stop =
        let top = { Src.fname = "the top level"; call = None; entry = 1; state = Language.State.I } in
        let frames = ref [ top ] and depth = ref 0 and opened = ref [] in
        let last = ref Language.State.I in
        let snap kind sp value k =
          let heap, s = Src.snapshot k !depth kind sp value !frames !last in
          if k = stop then live := Some (k, expand_node heap);
          session.snapshots <- s :: session.snapshots
        in
        let hook (event : Language.Expr.step) ((st, _) : Language.Expr.t Language.Expr.config) =
          match event with
          | Language.Expr.Before sp ->
              last := st;
              opened := sp :: !opened;
              let k = step session (4 * span_id sp) !depth in
              if shown session k then snap "before" (Some sp) None k;
              after session k
          | Language.Expr.After (sp, v) ->
              last := st;
              opened := (match !opened with _ :: o -> o | [] -> []);
              let k = step session ((4 * span_id sp) + 1) !depth in
              if shown session k then snap "after" (Some sp) v k;
              after session k
          | Language.Expr.Called (name, _) ->
              (List.hd !frames).Src.state <- !last;
              let fname = match name with Some f -> Language.Subst.subst f | None -> "a lambda" in
              frames :=
                { Src.fname; call = (match !opened with sp :: _ -> Some sp | [] -> None); entry = Language.State.level st; state = st }
                :: !frames;
              last := st;
              incr depth
          | Language.Expr.Returned ->
              frames := (match !frames with _ :: (_ :: _ as f) -> f | f -> f);
              decr depth
        in
        let outcome =
          run_program session ~source ~first ~lo ~hi ~stop (fun () -> Language.eval ~step:hook ~input:session.input ~file:source ~arity prog)
        in
        (* after a failure, its step: the expression that fails *)
        match outcome with
        | Some _ when session.count < session.limit ->
            let sp = match !opened with sp :: _ -> Some sp | [] -> None in
            (* without an expression being evaluated, at that of the step before *)
            let position =
              match sp with
              | Some sp -> (4 * span_id sp) + 2
              | None ->
                  let n = Ints.length session.positions in
                  if n > 0 then (4 * (Ints.get session.positions (n - 1) / 4)) + 2 else -1
            in
            if first then (
              Ints.push session.positions position;
              Ints.push session.depths !depth);
            let k = session.count in
            if lo <= k && k <= hi then snap "fail" sp None k
        | _ -> ()
      in
      set js "mode" (str "i");
      finish ~run_once;
      set js "spans" (list (List.rev_map span_js !span_list)));
  js

(* Starts the session of the run; the exit code, as that of the driver *)
let debug run =
  try
    try
      Js.Unsafe.set run "session" (start run);
      0
    with Language.Semantic_error e -> Sandbox_sm.error (Language.error_message ~source:"program.lama" e)
  with
  | Options.Commandline_error msg | Sys_error msg -> Sandbox_sm.error msg
  | e -> Sandbox_sm.error ~internal:true (Printexc.to_string e)

let () =
  let run : _ Js.Optdef.t = Js.Unsafe.get Js.Unsafe.global "lamaProcess" in
  Js.Optdef.iter run (fun run ->
      let task : Js.js_string Js.t Js.Optdef.t = Js.Unsafe.get run "task" in
      Js.Optdef.iter task (fun task -> if Js.to_string task = "debug" then exit (debug run)))
