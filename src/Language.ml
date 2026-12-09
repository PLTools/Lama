(* Opening a library for generic programming (https://github.com/dboulytchev/GT).
   The library provides "@type ..." syntax extension and plugins like show, etc.
*)
module OrigList = List

[@@@ocaml.warning "-7-8-13-15-20-26-27-32"]

open GT

(* Opening a library for combinator-based syntax analysis *)
open Ostap
open Combinators

(* The names of the definitions in the source, for the messages to the user. Inside the compiler,
   the name of an infix operator is made of the codes of its characters (infix_name), and a quote in
   an identifier is a dollar sign (see run_parser), which no identifier of the source has *)
module Subst =
  struct

    module H = Hashtbl.Make (struct type t = string let hash = Hashtbl.hash let equal = (=) end)

    let tab = (H.create 1024 : string H.t)

    let attach infix op = H.add tab infix op

    (* the name in the source of the definition with the name id inside the compiler: "infix +" for
       an infix operator, foo' for foo$ *)
    let subst id =
      match H.find_opt tab id with
      | None    -> String.map (function '$' -> '\'' | c -> c) id
      | Some op -> op

  end

let infix_name infix =
  let b = Buffer.create 64 in
  Buffer.add_string b "i__Infix_";
  Seq.iter (fun c -> Buffer.add_string b (string_of_int @@ Char.code c)) @@ String.to_seq infix;
  let s = Buffer.contents b in
  Subst.attach s ("infix " ^ infix);
  s

let sys_infix_name infix =
  let b = Buffer.create 64 in
  Buffer.add_string b "s__Infix_";
  Seq.iter (fun c -> Buffer.add_string b (string_of_int @@ Char.code c)) @@ String.to_seq infix;
  let s = Buffer.contents b in
  Subst.attach s ("infix " ^ infix);
  s

(* A compile-time error: its message, the position (line, column) of the start of the token it is
   about if it is known, and the file it is in if that is not the source file being compiled (an
   interface file). The driver reports it in the form error_message gives it *)
type error = { message : string; position : (int * int) option; file : string option }

exception Semantic_error of error

(* The text of a compile-time error: "<message> at FILE:LINE:COLUMN", as the run-time failures give
   positions ("match failure at FILE:LINE:COLUMN"), or "<message>" if the position is not known.
   FILE is ~source, the base name of the source file being compiled (as in the run-time failures),
   or the other file the error is in, named as the compiler found it *)
let error_message ~source { message; position; file } =
  match position with
  | None -> message
  | Some (line, col) ->
      Printf.sprintf "%s at %s:%d:%d" message (Option.value file ~default:source) line col

(* The functions that "lazy" and "syntax" are expanded into calls of: makeLazy of unit Lazy and the
   combinators of unit Ostap. They are called by their names, so a definition of the program with
   such a name, where the construct is, is called instead, and the compiler warns about it
   (SM.compile). The name in such a call is a string of its own, by which the compiler recognises
   it (physically, as Loc does), with the keyword, the unit and the position of the keyword *)
module Implicit =
  struct
    type t = { keyword : string; unit : string; loc : int * int }

    module H = Hashtbl.Make (struct type t = string let hash = Hashtbl.hash let equal = (==) end)

    let tab = (H.create 64 : t H.t)

    let name ~keyword ~unit loc name =
      let name = Bytes.to_string (Bytes.of_string name) in
      H.add tab name { keyword; unit; loc };
      name

    (* makeLazy, called by "lazy" at loc; a combinator of Ostap, called by "syntax" at loc *)
    let make_lazy loc  = name ~keyword:"lazy" ~unit:"Lazy" loc "makeLazy"
    let combinator loc = name ~keyword:"syntax" ~unit:"Ostap" loc

    let find = H.find_opt tab

  end

module Loc =
  struct
    @type t = int * int with show, html, foldl, fmt

    (* The span of an expression in the source: where its first token starts and where its last
       token ends (the line and the column just after it), without the blanks and comments around *)
    @type span = t * t with show, html, foldl

    module H = Hashtbl.Make (struct type t = string let hash = Hashtbl.hash let equal = (==) end)

    let tab = (H.create 1024 : t H.t)

    let attach s loc = H.add tab s loc

    (* the position of the name s: where it is in the source, or, for a name in a call that "lazy" or
       "syntax" makes (Implicit), that of the keyword *)
    let get s =
      match H.find_opt tab s with
      | Some _ as loc -> loc
      | None          -> Option.map (fun { Implicit.loc; _ } -> loc) (Implicit.find s)

    let get_exn      = H.find tab

  end

(* Raises a compile-time error with the message str at the position loc, in the source file being
   compiled unless another file is given *)
let report_error ?(loc=None) ?file str =
  raise (Semantic_error { message = str; position = loc; file });;

(* A warning is about a program which is compiled all the same, as it is. It has the form of an
   error (error_message gives its text); the driver sets the function which reports it *)
let warning_handler : (error -> unit) Stdlib.ref = Stdlib.ref (fun _ -> ())

let reported_warnings : (error, unit) Hashtbl.t = Hashtbl.create 16

(* the warnings found and not reported yet *)
let pending_warnings : error list Stdlib.ref = Stdlib.ref []

(* Reports a warning with the message str at the position loc, in the source file being compiled
   unless another file is given, and goes on; the same warning is reported once in a compilation.
   The compiler does not find the warnings in the order of the source: they are reported by
   flush_warnings *)
let report_warning ?(loc=None) ?file str =
  let w = { message = str; position = loc; file } in
  if not (Hashtbl.mem reported_warnings w) then (
    Hashtbl.add reported_warnings w ();
    pending_warnings := w :: !pending_warnings)

(* Reports the warnings found so far in the order of the source: by file (first the source file
   being compiled), line and column; those at the same position in the order they were found *)
let flush_warnings () =
  let ws = List.rev !pending_warnings in
  pending_warnings := [];
  List.iter !warning_handler
    (List.stable_sort (fun w w' -> Stdlib.compare (w.file, w.position) (w'.file, w'.position)) ws)

(* The message of the error msg of an operation on the file "file" (Sys_error, whose message is
   "<file>: <reason>" or only "<reason>") as an error about the file "name": "<name>: <reason>" *)
let file_error_message ~file ~name msg =
  let prefix = file ^ ": " in
  let n = String.length prefix in
  let reason =
    if String.length msg >= n && String.sub msg 0 n = prefix
    then String.sub msg n (String.length msg - n)
    else msg
  in
  name ^ ": " ^ reason

(* The contents of the file "name"; Sys_error "<name>: <reason>" if it can not be read *)
let read_file name =
  try
    if Sys.is_directory name then raise (Sys_error "Is a directory");
    Util.read name
  with Sys_error msg -> raise (Sys_error (file_error_message ~file:name ~name msg))

(* Runs the parser p on the stream s, the contents of the file "file" (by default, the source file
   being compiled), as Util.parse does; but a syntax error is a compile-time error at the position
   where the parser found it, not a string with the position in it *)
let parse_file ?file s p =
  Combinators.unwrap (p s (fun res s -> Types.Parsed ((res, s), None)))
    (fun x -> x)
    (function
     | Some err ->
        let [loc, m :: _] = err#retrieve (`First 1) (`Desc) in
        let m = match m with `Msg m -> m | `Comment (s, _) -> Msg.make s [||] loc in
        let position =
          match Msg.loc m with
          | Msg.Locator.No -> None
          | l              -> Some (Msg.Locator.least l)
        in
        report_error ~loc:position ?file (Msg.string m)
     | None -> report_error ?file "syntax error")

(* A closure gets copies of the variables that it captures from the enclosing functions, made when it
   is created, so an assignment to such a variable in the function that captures it would change its
   copy only: it is an error, reported at the variable by the compiler (SM.compile), which checks the
   program for the interpreter (-i) too. Shared state goes through a cell *)
let captured_assignment name =
  report_error ~loc:(Loc.get name)
    (Printf.sprintf "the variable \"%s\" is captured by the function and can not be assigned in it" (Subst.subst name));;

(* A call of a function by its name, the function known (defined with its arguments, not held in a
   variable), with a wrong number of arguments is an error, reported at the name by the compiler
   (SM.compile), which checks the program for the interpreter (-i) too *)
let check_call_arity name ~expected ~actual =
  if expected <> actual then
    report_error ~loc:(Loc.get name)
      (Printf.sprintf "function \"%s\" expects %d argument%s, %d given" (Subst.subst name) expected
         (if expected = 1 then "" else "s") actual)

(* A failure of the program in the interpreters (-i and -s), such as a match failure or a call with
   a wrong number of arguments: the message, in the words of the runtime for the compiled program.
   The driver reports it as the runtime does, after the output of the program up to the failure,
   which the interpreters write as the program runs *)
exception Lama_failure of string

(* The contents of a string literal (its doubled quotes already undoubled): "\n", "\t" and "\r"
   stand for the control characters, and a backslash before any other character is kept. Every
   backend gets the string in this form *)
let unescape_string s =
  let n   = String.length s in
  let buf = Buffer.create n in
  let rec iterate i =
    if i < n then
      match s.[i] with
      | '\\' when i + 1 < n && (s.[i+1] = 'n' || s.[i+1] = 't' || s.[i+1] = 'r') ->
         Buffer.add_char buf (match s.[i+1] with 'n' -> '\n' | 't' -> '\t' | _ -> '\r');
         iterate (i + 2)
      | c -> Buffer.add_char buf c; iterate (i + 1)
  in
  iterate 0;
  Buffer.contents buf;;

(* The character of a character literal, given without its quotes: a byte, a doubled quote, or one of
   the escapes of a string literal, "\n", "\t" and "\r" *)
let unescape_char = function
  | "''" -> '\''
  | s    -> (unescape_string s).[0];;

@type k = Mut | FVal with show, html, foldl

(* Values *)
module Value =
  struct

    (* The type for name designation: global or local variable, argument, reference to closure, etc. *)
    @type designation =
    | Global of string
    | Local  of int
    | Arg    of int
    | Access of int
    | Fun    of string
    with show, html, foldl

    @type ('a, 'b) t =
    | Var     of designation
    (* an element to assign: the aggregate and the index, which are checked when it is assigned *)
    | Elem    of ('a, 'b) t * ('a, 'b) t
    | Int     of int
    | String  of bytes
    | Array   of ('a, 'b) t array
    | Sexp    of string * ('a, 'b) t array
    (* the name of the function (None for a lambda), its arguments, code and environment *)
    | Closure of string option * string list * 'a * 'b
    | FunRef  of string * string list * 'a * int
    | Builtin of string
    with show, html, foldl

    let is_int = function Int _ -> true | _ -> false

    let to_string = function
    | String s -> s
    | _ -> failwith "string value expected"

    let to_array = function
    | Array a -> a
    | _       -> failwith "array value expected"

    let sexp   s vs = Sexp (s, Array.of_list vs)
    let of_int    n = Int    n
    let of_string s = String s
    let of_array  a = Array  a

    let tag_of = function
    | Sexp (t, _) -> t
    | _ -> failwith "symbolic expression expected"

    (* A value as the function "string" of the runtime shows it (a closure with no address). A cons
       cell with two fields, or with none, is a list: the next cells follow up to {} (0) or a cell
       with no fields, and another tail follows "|" ({1, 2 | 3}) *)
    let string_val v =
      let buf      = Buffer.create 128 in
      let append s = Buffer.add_string buf s in
      let rec inner = function
      | Int    n    -> append (string_of_int n)
      | String s    -> append "\""; append @@ Bytes.to_string s; append "\""
      | Closure _ | FunRef _ | Builtin _ -> append "<closure>"
      | Array  a    -> append "["; fields a; append "]"
      | Sexp ("cons", ([||] | [|_; _|] as a)) -> append "{"; list a; append "}"
      | Sexp (t, a) -> append t; if Array.length a > 0 then (append " ("; fields a; append ")")
      | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
      and fields a = Array.iteri (fun i a -> (if i > 0 then append ", "); inner a) a
      and list = function
      | [|x; tail|] ->
         inner x;
         (match tail with
          | Int 0 | Sexp ("cons", [||]) -> ()
          | Sexp ("cons", ([|_; _|] as a)) -> append ", "; list a
          | _ -> append " | "; inner tail)
      | _ -> ()
      in
      inner v;
      Bytes.of_string @@ Buffer.contents buf

    (* The order of the tags of S-expressions, the names of their constructors: 0 for the same name;
       otherwise the shorter name comes first, and of two names of the same length the one with the
       lesser character at the first place where they differ, in the order of tag_chars (the
       characters of the names; another character would come after them, by its code) *)
    let tag_chars = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'"

    let compare_tags s t =
      let rank c =
        match String.index_opt tag_chars c with
        | Some i -> i
        | None   -> String.length tag_chars + Char.code c
      in
      let n = String.length s in
      if n <> String.length t then n - String.length t
      else
        let rec first i =
          if i = n then 0 else if s.[i] = t.[i] then first (i + 1) else rank s.[i] - rank t.[i]
        in
        first 0

  end

(* The failures of a program in the interpreters, worded as the runtime words them for the compiled
   program; a value is shown as the function "string" shows it *)
module Fail =
  struct

    let fail msg = raise (Lama_failure msg)

    let show v = Bytes.to_string (Value.string_val v)

    let match_failure ~file (line, col) v =
      fail (Printf.sprintf "match failure at %s:%d:%d, value '%s'" file line col (show v))

    (* a function (named as inside the compiler, or None for a lambda, which is named lambda, as in
       the compiled program) called with a wrong number of arguments *)
    let arity name ~expected ~actual =
      fail (Printf.sprintf "Function %s called with incorrect arguments count. Expected: %d. Actual: %d"
                (match name with Some f -> Subst.subst f | None -> "lambda") expected actual)

    let not_a_function v = fail ("called value is not a function: " ^ show v)

  end

(* Builtins *)
module Builtin =
  struct

    (* the built-in infix operators that a program can take as values ("infix +"), by the names of
       their functions in Std *)
    let infixes =
      List.map (fun op -> sys_infix_name op, op)
        [":"; "!!"; "&&"; "=="; "!="; "<="; "<"; ">="; ">"; "+"; "-"; "*"; "/"; "%"]

    let list        = ["read"; "write"; ".elem"; "length"; ".array"; "string"; "compare"]
                      @ List.map fst infixes
    let bindings () = List.map (fun name -> name, Value.Builtin name) list

    (* An integer read from the standard input, as the runtime reads it (Lread): the blanks before it,
       line breaks included, are skipped, then an optional sign and the digits after it are taken,
       and the rest of the input, the rest of the line too, is left for the next read. There have to
       be digits, and the number has to be in the range of the integers (that of OCaml, as on
       x86-64). The input is read through a buffer of Scanf, which can look at the next character
       without taking it, as the runtime does with ungetc: that of the standard input, unless another
       one is given (a debugger gives a new one for every run of the program, see Language.eval) *)
    let read_int ?(input = Scanf.Scanning.stdin) () =
      let peek () = try Scanf.bscanf input "%0c" Option.some with End_of_file -> None in
      let take () = Scanf.bscanf input "%c" ignore in
      let number = Buffer.create 16 in
      let rec skip_blanks () =
        match peek () with
        | Some (' ' | '\t' | '\n' | '\011' | '\012' | '\r') -> take (); skip_blanks ()
        | _ -> ()
      in
      let rec digits () =
        match peek () with
        | Some ('0' .. '9' as c) -> Buffer.add_char number c; take (); digits ()
        | _ -> ()
      in
      skip_blanks ();
      (match peek () with
       | Some ('-' | '+' as c) -> Buffer.add_char number c; take ()
       | _ -> ());
      let sign = Buffer.length number in
      digits ();
      let s = Buffer.contents number in
      if String.length s = sign then Fail.fail "read: integer expected"
      else match int_of_string_opt s with
           | Some x -> x
           | None   -> Fail.fail (Printf.sprintf "read: integer %s is out of range" s)

    (* The checks of the runtime of the compiled program, with its messages: a value has to be an
       integer (unboxed) or not (boxed), memo naming the operation as the runtime names it *)
    let unboxed memo = function Value.Int n -> n | _ -> Fail.fail ("unboxed value expected in " ^ memo)
    let boxed   memo = function Value.Int _ -> Fail.fail ("boxed value expected in " ^ memo) | _ -> ()

    let check_index n i =
      if i < 0 || i >= n then Fail.fail (Printf.sprintf "index %d out of bounds [0, %d)" i n)

    (* The words of a compiled closure, its code and the values it captures, which the runtime lets a
       program read as its elements and counts as its length, the interpreters do not have *)
    let closure_elements () = Fail.fail "the elements of a closure are not available in the interpreters"

    (* x[j], as the runtime takes it (Belem) *)
    let elem x j =
      boxed ".elem:1" x;
      let i = unboxed ".elem:2" j in
      match x with
      | Value.String s -> check_index (Bytes.length s) i; Value.of_int (Char.code (Bytes.get s i))
      | Value.Array a | Value.Sexp (_, a) -> check_index (Array.length a) i; a.(i)
      | _ -> closure_elements ()

    (* x[j] := v, as the runtime assigns it (Bsta), with its checks in its order: the index, which is an
       integer, then the aggregate; a string keeps the value modulo 256, and the elements of a closure
       can not be assigned, whatever the index, in any mode *)
    let update_elem x j v =
      let i = unboxed ".sta:2" j in
      boxed ".sta:3" x;
      match x with
      | Value.String s -> check_index (Bytes.length s) i; Bytes.set s i (Char.chr (unboxed ".sta:1" v land 255))
      | Value.Array a | Value.Sexp (_, a) -> check_index (Array.length a) i; a.(i) <- v
      | _ -> Fail.fail "the elements of a closure can not be assigned"

    (* A condition holds for an integer other than 0, and for any other value, which is never the
       integer 0 in the compiled program *)
    let truth = function Value.Int n -> n <> 0 | _ -> true

    (* How an interpreter compares two closures (or builtins taken as values), as the runtime does:
       first by their functions, in an order of the functions which is the same during a run (the
       runtime orders them by the addresses of their code), then by the values that they capture,
       as the compiled closures capture them (the values of the variables of the enclosing functions
       that the function uses), in an order which is the same for the closures of a function *)
    type ('a, 'b) closures = {
      functions : ('a, 'b) Value.t -> ('a, 'b) Value.t -> int;
      captured  : ('a, 'b) Value.t -> ('a, 'b) Value.t list;
    }

    (* compare (x, y), as the runtime compares two values (Lcompare); "x = y" means that it is 0.
       It is 0 if they are equal, structurally, otherwise a number whose sign orders them. Two
       integers are compared by their difference (bounded by the range of the integers), and are
       less than the other values; these are ordered by their kinds (string, array, S-expression,
       closure), then strings by their bytes (as by strcmp), arrays by their lengths and then their
       elements, S-expressions by their tags (Value.compare_tags), their lengths and their elements, and
       closures by their functions and the values they capture (see closures) *)
    let compare closures x y =
      let diff a b =
        let d = a - b in
        if (a >= 0) <> (b >= 0) && (d >= 0) <> (a >= 0)
        then (if a < b then min_int else max_int)
        else d
      in
      let kind = function Value.String _ -> 1 | Value.Array _ -> 3 | Value.Sexp _ -> 5 | _ -> 7 in
      let strings a b =
        let la = Bytes.length a and lb = Bytes.length b in
        let byte s i = Char.code (Bytes.get s i) in
        let rec loop i =
          if i < min la lb then (if byte a i <> byte b i then byte a i - byte b i else loop (i + 1))
          else if la = lb then 0
          (* a string is greater than its proper prefix even if a byte 0 follows it *)
          else if la < lb then (if byte b la <> 0 then - byte b la else -1)
          else if byte a lb <> 0 then byte a lb else 1
        in
        loop 0
      in
      let rec values x y =
        match x, y with
        | Value.Int a, Value.Int b -> diff a b
        | Value.Int _, _ -> -1
        | _, Value.Int _ -> 1
        | _ when x == y -> 0
        | _ when kind x <> kind y -> kind x - kind y
        | Value.String a, Value.String b -> strings a b
        | Value.Array a, Value.Array b -> fields a b
        | Value.Sexp (s, a), Value.Sexp (t, b) ->
           (match Value.compare_tags s t with 0 -> fields a b | d -> d)
        | _ ->
           (match closures.functions x y with
            | 0 -> fields (Array.of_list (closures.captured x)) (Array.of_list (closures.captured y))
            | d -> d)
      and fields a b =
        let n = Array.length a in
        (* the last fields by a tail call, so that a long list does not exhaust the stack *)
        let rec loop i =
          if i = n then 0
          else if i = n - 1 then values a.(i) b.(i)
          else match values a.(i) b.(i) with 0 -> loop (i + 1) | d -> d
        in
        if n <> Array.length b then n - Array.length b else loop 0
      in
      values x y

    (* x op y for a built-in infix operator op, as the function of the runtime for it computes it
       (the function that the program calls when it takes the operator as a value, and that the
       virtual machine calls for the operator): "==" compares any values, integers by value and the
       others by identity; the other operators take integers. "=", which has no function of its
       own, compares them structurally, as the runtime's compare *)
    let binop closures op x y =
      let bool b = Value.of_int (if b then 1 else 0) in
      match op with
      | "="  -> bool (compare closures x y = 0)
      | "==" -> bool (match x, y with
                      | Value.Int x, Value.Int y -> x = y
                      | Value.Int _, _ | _, Value.Int _ -> false
                      | _ -> x == y)
      | _ ->
         let x = unboxed (Printf.sprintf "captured %s:1" op) x in
         let y = unboxed (Printf.sprintf "captured %s:2" op) y in
         match op with
         | "+"  -> Value.of_int (x + y)
         | "-"  -> Value.of_int (x - y)
         | "*"  -> Value.of_int (x * y)
         | "/"  -> if y = 0 then Fail.fail "division by zero" else Value.of_int (x / y)
         | "%"  -> if y = 0 then Fail.fail "division by zero" else Value.of_int (x mod y)
         | "<"  -> bool (x < y)
         | "<=" -> bool (x <= y)
         | ">"  -> bool (x > y)
         | ">=" -> bool (x >= y)
         | "!=" -> bool (x <> y)
         | "&&" -> bool (x <> 0 && y <> 0)
         | "!!" -> bool (x <> 0 || y <> 0)
         | _    -> failwith (Printf.sprintf "Unknown binary operator %s" op)

    (* The result of the builtin name applied to the arguments args, which are checked as the runtime
       checks them. As in the runtime, read prompts when it is called and reads the standard input
       then, and write writes its line at once, so that the prompts and the output come in the order
       of the program *)
    let eval ?input closures args name =
      match name, args with
      | "read"  , []     -> print_string " > ";
                            flush stdout;
                            Value.of_int (read_int ?input ())
      | "write" , [x]    -> Printf.printf "%d\n%!" (unboxed "write" x); Value.of_int 0
      | "length", [x]    -> boxed ".length" x;
                            Value.of_int (match x with
                                          | Value.String s -> Bytes.length s
                                          | Value.Array a | Value.Sexp (_, a) -> Array.length a
                                          | _ -> Fail.fail "the length of a closure is not available in the interpreters")
      | "string", [x]    -> Value.of_string (Value.string_val x)
      (* ".compare" is the comparison of "=", which the compiler calls *)
      | ("compare" | ".compare"), [x; y] -> Value.of_int (compare closures x y)
      | ".elem" , [x; j] -> elem x j
      | ".array", _      -> Value.of_array (Array.of_list args)
      | _ ->
         (* the function of a built-in infix operator *)
         match List.assoc_opt name infixes, args with
         | Some ":", [x; y] -> Value.sexp "cons" [x; y]
         | Some op , [x; y] -> binop closures op x y
         | _                -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

    (* A call of the builtin name (not ".elem" or ".array", which the compiler calls) with the
       arguments args by a program: a call with a number of arguments other than that arity gives,
       that of the interface of the runtime (Std.i, see SM.builtin_arity), fails, as that of a closure
       of the function in the compiled program (the compiler rejects such a direct call) *)
    let call ?input ~arity closures args name =
      (match arity name with
       | Some expected when expected <> List.length args ->
          Fail.arity (Some name) ~expected ~actual:(List.length args)
       | _ -> ());
      eval ?input closures args name
  end

(* States *)
module State =
  struct

    (* State: global state, local state, scope variables *)
    @type 'a t =
    | I
    | G of (string * k) list * (string, 'a) arrow
    | L of (string * k) list * (string, 'a) arrow * 'a t
    with show, html, foldl

    (* Get the depth level of a state *)
    let rec level = function
    | I            -> 0
    | G _          -> 1
    | L (_, _, st) -> 1 + level st

    (* Prune state to a certain level *)
    let prune st n =
      let rec inner n st =
        match st with
        | I              -> st, 0
        | G (xs, s)      -> st, 1
        | L (xs, s, st') ->
           let st'', l = inner n st' in
           (if l >= n then st'' else st), l+1
      in
      fst @@ inner n st

    (* Undefined state *)
    let undefined x =
      report_error ~loc:(Loc.get x) (Printf.sprintf "undefined name \"%s\"" (Subst.subst x))

    (* Create a state from bindings list *)
    let from_list l = fun x -> try List.assoc x l with Not_found -> report_error ~loc:(Loc.get x) (Printf.sprintf "undefined name \"%s\"" (Subst.subst x))

    (* Bind a variable to a value in a state *)
    let bind x v s = fun y -> if x = y then v else s y

    (* empty state *)
    let empty = I

    (* Scope operation: checks if a name is in a scope *)
    let in_scope x s = List.exists (fun (y, _) -> y = x) s

    (* Scope operation: checks if a name designates variable *)
    let is_var x s = try Mut = List.assoc x s with Not_found -> false

    (* Update: non-destructively "modifies" the state s by binding the variable x
       to value v and returns the new state w.r.t. a scope. x is a variable defined in the state:
       SM.compile, which checks the program before the interpreter runs it, rejects an assignment
       to an undefined name or to a name that is not a variable (check_assignable)
    *)
    let update x v s =
      let rec inner = function
      | I -> report_error "uninitialized state"
      | G (scope, s) ->
         assert (is_var x scope);
         G (scope, bind x v s)
      | L (scope, s, enclosing) ->
         if in_scope x scope
         then (assert (is_var x scope); L (scope, bind x v s, enclosing))
         else L (scope, s, inner enclosing)
      in
      inner s

    (* Evals a variable in a state w.r.t. a scope *)
    let rec eval s x =
      match s with
      | I                       -> report_error "uninitialized state"
      | G (_, s)                -> s x
      | L (scope, s, enclosing) -> if in_scope x scope then s x else eval enclosing x

    (* Whether x is a name that the program defines in the state s: a name of a local scope, or of
       the top level if global (not a name of an imported unit, which only the state binds) *)
    let rec defined ?(global=true) s x =
      match s with
      | I                       -> false
      | G (scope, _)            -> global && in_scope x scope
      | L (scope, _, enclosing) -> in_scope x scope || defined ~global enclosing x

    (* The value of x in the state s if x is a name of a local scope (not of the top level) *)
    let rec local s x =
      match s with
      | L (scope, s, enclosing) -> if in_scope x scope then Some (s x) else local enclosing x
      | _                       -> None

    (* Drops a scope *)
    let leave st st' =
      let rec get = function
      | I           -> report_error "uninitialized state"
      | G _ as st   -> st
      | L (_, _, e) -> get e
      in
      let g = get st in
      let rec recurse = function
      | I               -> g
      | L (scope, s, e) -> L (scope, s, recurse e)
      | G _             -> g
      in
      recurse st'

    (* Creates a new scope, based on a given state *)
    let rec enter st xs =
      match st with
      | I           -> report_error "uninitialized state"
      | G _         -> L (xs, undefined, st)
      | L (_, _, e) -> enter e xs

    (* Push a new local scope; the top-level one has the builtins too, but a definition of the program
       shadows the builtin of its name, as any definition shadows a name of Std *)
    let push st s xs =
      match st with
      | I ->
         let builtins = List.filter (fun (name, _) -> not (in_scope name xs)) (Builtin.bindings ()) in
         G (xs @ List.map (fun (name, _) -> name, FVal) builtins,
            List.fold_left (fun s (name, value) -> bind name value s) s builtins)
      | _ -> L (xs, s, st)

    (* Drop a local scope *)
    let drop = function L (_, _, e) -> e | G _ -> I | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

    (* Splits off the scopes of a state above the level n: returns them, the innermost first, and
       the state at the level n *)
    let split n st =
      let rec inner k st =
        if k <= 0 then [], st
        else match st with
             | L (scope, s, enclosing) -> let top, st' = inner (k - 1) enclosing in (scope, s) :: top, st'
             | _                       -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
      in
      inner (level st - n) st

    (* Puts the scopes split off a state back onto a state *)
    let restore top st = List.fold_right (fun (scope, s) st -> L (scope, s, st)) top st

    (* Observe a variable in a state and print it to stderr *)
    let observe st x =
      Printf.eprintf "%s=%s\n%!" x (try show (Value.t) (fun _ -> "<expr>") (fun _ -> "<state>") @@ eval st x with _ -> "undefined")

  end

(* A decimal literal as the lexer reads it (DECIMAL, see run_parser): its value, or, for one whose
   digits are outside the range of the integers of the target, the error, with the digits and their
   position. The parser keeps such a literal in the program (Invalid), and the program is rejected
   after the parsing (see Expr.check_errors), as a parser does not raise an error itself *)
type decimal = In_range of int | Out_of_range of string * (int * int)

let out_of_range digits = Printf.sprintf "integer constant %s is out of range" digits

(* Lists of items with a delimiter between them, as Util.listBy, Util.list, Util.list0By and
   Util.list0 of ostap parse them: the same rules, which try the same parses in the same order, with
   the same failures, but in time and memory linear in the number of items.
   Util.listBy parses the items after the first one with Combinators.many, which gives every prefix of
   the repetition to its continuation as a new list (alist @ [a]), and memoised continuations keep
   what they get: so a list of n items took time and memory quadratic in n, even in a valid program.
   Here the items after the first one are kept in reverse order, so that a prefix is the previous one
   with one more cell, and the list of the items (Lists.items) is made where the construct that ends
   with the list has been parsed, after its closing bracket for example. A right-recursive rule would
   share the tails too, but it gives the longest list first and the shorter ones when that fails,
   which happens in a valid program as well (the parser tries a postfix after an operand first): it
   would make every shorter list again, and in another order *)
module Lists =
  struct

    (* A list: its first item and the other ones in reverse order, or no item *)
    type 'a t = ('a * 'a list) option

    (* The items of a list *)
    let items = function None -> [] | Some (h, t) -> h :: List.rev t

    (* p repeated, as Combinators.many, but with the results in reverse order: a repetition is the
       previous one with one more result *)
    let many_rev p =
      memo (fun s k ->
        let rec loop alist stream result =
          result <@>
          p stream (memo_k (fun a stream' ->
                      let alist' = a :: alist in
                      let curResult = k alist' stream' in
                      loop alist' stream' (curResult <@> result)))
        in
        loop [] s (k [] (Oo.copy s)))

    ostap (
      listBy[delim][item]: h:item t:!(many_rev (ostap (-delim item))) {Some (h, t)}
    )

    ostap (
      list: listBy[ostap (",")]
    )

    ostap (
      list0By[delim][item]: listBy[delim][item] | empty {None}
    )

    ostap (
      list0: list0By[ostap (",")]
    )

  end

(* Patterns *)
module Pattern =
  struct

    (* The type for patterns *)
    @type t =
    (* wildcard "-"     *) | Wildcard
    (* S-expression     *) | Sexp   of string * t list
    (* array            *) | Array  of t list
    (* identifier       *) | Named  of string * t
    (* ground integer   *) | Const  of int
    (* ground string    *) | String of string
    (* boxed value      *) | Boxed
    (* unboxed value    *) | UnBoxed
    (* any string value *) | StringTag
    (* any sexp value   *) | SexpTag
    (* any array value  *) | ArrayTag
    (* any closure      *) | ClosureTag
    (* an error (message and position), reported after the parsing *) | Invalid of string * Loc.t
    with show, foldl, html, fmt

    (* The pattern of a literal *)
    let of_decimal = function
    | In_range n                 -> Const n
    | Out_of_range (digits, loc) -> Invalid (out_of_range digits, loc)

    (* The errors (positions and messages) of a parsed pattern, added to acc *)
    let rec errors acc = function
    | Invalid (message, loc)        -> (loc, message) :: acc
    | Sexp (_, ps) | Array ps       -> List.fold_left errors acc ps
    | Named (_, p)                  -> errors acc p
    | _                             -> acc

    (* Pattern parser *)
    ostap (
      (* a pattern and the position where it starts *)
      located: l:POS p:parse {l, p};
      parse:
        !(Ostap.Util.expr
           (fun x -> x)
	   (Array.map (fun (a, s) ->
              a,
              List.map (fun s -> ostap(- $(s)), (fun x y -> Sexp ("cons", [x; y]))) s)
          [|`Righta, [":"]|]
	 )
	 primary);
      primary:
        %"_"                                         {Wildcard}
      | t:UIDENT ps:(-"(" !(Lists.list)[parse] -")")? {Sexp (t, match ps with None -> [] | Some ps -> Lists.items ps)}
      | "[" ps:(!(Lists.list0)[parse]) "]"            {Array (Lists.items ps)}
      | "{" ps:(!(Lists.list0)[parse]) "}"            {match Lists.items ps with
                                                      | [] -> Const 0
                                                      | ps -> List.fold_right (fun x acc -> Sexp ("cons", [x; acc])) ps (Const 0)
                                                     }
      | x:LIDENT y:(-"@" parse)?                     {match y with None -> Named (x, Wildcard) | Some y -> Named (x, y)}
      | s:("-")? c:DECIMAL                           {of_decimal (match s, c with Some _, In_range c -> In_range (~-c) | _ -> c)}
      | s:STRING                                     {String (unescape_string s)}
      | c:CHAR                                       {Const  (Char.code c)}
      | %"true"                                      {Const 1}
      | %"false"                                     {Const 0}
      | "#" %"box"                                   {Boxed}
      | "#" %"val"                                   {UnBoxed}
      | "#" %"str"                                   {StringTag}
      | "#" %"sexp"                                  {SexpTag}
      | "#" %"array"                                 {ArrayTag}
      | "#" %"fun"                                   {ClosureTag}
      | -"(" parse -")"
    )

    let vars p = transform(t) (fun f -> object inherit [string list, _] @t[foldl] f method c_Named s _ name p = name :: f s p end) [] p

  end

(* Simple expressions: syntax and semantics *)
module Expr =
  struct
    (* The type of configuration: a state and a stack of values (the program reads its input and
       writes its output when it runs, see Builtin.eval)
    *)
    @type 'a value  = ('a, 'a value State.t array) Value.t with show, html, foldl
    @type 'a config = 'a value State.t * 'a value list with show, html, foldl
    (* Reff : parsed expression should return value Reff (look for ":=");
       Val : -//- returns simple value;
       Void : parsed expression should not return any value;  *)

    @type atr = Reff | Void | Val | Weak with show, html, foldl

    @type qualifier = [ `Local | `Public | `Extern | `PublicExtern ]
        with show, html, foldl

    (* The type for expressions. Note, in regular OCaml there is no "@type..."
       notation, it came from GT.
    *)
    @type t =
    (* integer constant           *) | Const     of int
    (* array                      *) | Array     of t list
    (* string                     *) | String    of string
    (* S-expressions              *) | Sexp      of string * t list
    (* variable                   *) | Var       of string
    (* reference (aka "lvalue")   *) | Ref       of string
    (* binary operator            *) | Binop     of string * t * t
    (* element extraction         *) | Elem      of t * t
    (* reference to an element    *) | ElemRef   of t * t
    (* function call              *) | Call      of t * t list
    (* assignment                 *) | Assign    of t * t
    (* not a reference (an error) *) | NotRef    of Loc.t
    (* an error (message, position), reported after the parsing *) | Invalid of string * Loc.t
    (* composition                *) | Seq       of t * t
    (* empty statement            *) | Skip
    (* conditional                *) | If        of t * t * t
    (* loop with a pre-condition  *) | While     of t * t
    (* loop with a post-condition *) | DoWhile   of t * t
    (* pattern-matching           *) | Case      of t * (Pattern.t * t) list * Loc.t * atr
    (* ignore a value             *) | Ignore    of t
    (* unit value                 *) | Unit
    (* entering the scope         *) | Scope     of (string * decl) list * t
    (* lambda expression          *) | Lambda    of string list * t
    (* an expression of the source
       with its span              *) | Located   of Loc.span * t
    (* leave a scope              *) | Leave
    (* intrinsic (for evaluation) *) | Intrinsic of (t config, t config) arrow
    (* control (for control flow) *) | Control   of (t config, t * t config) arrow
    and decl = qualifier * [`Fun of string list * t | `Variable of t option]
    with show, html, foldl

    let notRef = function Reff -> false | _ -> true
    let isVoid = function Void | Weak -> true  | _ -> false

    (* The parser puts each expression that it builds from the source into Located, with its span;
       inside it, the expression may be in Ignore or followed by a dummy value (see ignore and
       materialize), as the context of the expression asks. Every pass that looks at the structure
       of an expression sees through Located: an expression means the same with or without it *)

    (* the expression without the spans around it *)
    let rec strip = function Located (_, e) -> strip e | e -> e

    (* the span of the expression, if it has one *)
    let span = function Located (sp, _) -> Some sp | _ -> None

    (* the expression without any span in it *)
    let rec strip_all e =
      let decl = function
      | m, `Fun (args, b)     -> m, `Fun (args, strip_all b)
      | m, `Variable v        -> m, `Variable (Option.map strip_all v)
      in
      match e with
      | Located (_, e)          -> strip_all e
      | Array es                -> Array (List.map strip_all es)
      | Sexp (t, es)            -> Sexp (t, List.map strip_all es)
      | Binop (op, a, b)        -> Binop (op, strip_all a, strip_all b)
      | Elem (a, b)             -> Elem (strip_all a, strip_all b)
      | ElemRef (a, b)          -> ElemRef (strip_all a, strip_all b)
      | Call (f, args)          -> Call (strip_all f, List.map strip_all args)
      | Assign (a, b)           -> Assign (strip_all a, strip_all b)
      | Seq (a, b)              -> Seq (strip_all a, strip_all b)
      | If (c, a, b)            -> If (strip_all c, strip_all a, strip_all b)
      | While (a, b)            -> While (strip_all a, strip_all b)
      | DoWhile (a, b)          -> DoWhile (strip_all a, strip_all b)
      | Case (e, bs, loc, atr)  -> Case (strip_all e, List.map (fun (p, b) -> p, strip_all b) bs, loc, atr)
      | Ignore e                -> Ignore (strip_all e)
      | Scope (ds, e)           -> Scope (List.map (fun (x, d) -> x, decl d) ds, strip_all e)
      | Lambda (args, e)        -> Lambda (args, strip_all e)
      | Const _ | String _ | Var _ | Ref _ | NotRef _ | Invalid _ | Skip | Unit | Leave | Intrinsic _ | Control _ as e -> e

    (* The expression of a literal *)
    let of_decimal = function
    | In_range n                 -> Const n
    | Out_of_range (digits, loc) -> Invalid (out_of_range digits, loc)

    (* Available binary operators:
        !!                   --- disjunction
        &&                   --- conjunction
        ==, !=, <=, <, >=, > --- comparisons
        +, -                 --- addition, subtraction
        *, /, %              --- multiplication, division, reminder
    *)

    (* Update state *)
    let update st x v =
      match x with
      | Value.Var (Value.Global x) -> State.update x v st
      | Value.Elem (x, i) -> Builtin.update_elem x i v; st
      | _                 -> report_error (Printf.sprintf "invalid value \"%s\" in update" @@ show(Value.t) (fun _ -> "<expr>") (fun _ -> "<state>") x)

    (* The steps of an evaluation, as a debugger watches it (see eval):
       - Before sp: the expression of the source with the span sp is evaluated next;
       - After (sp, v): it has been evaluated, to the value v if it gives one (Some, None if it is
         evaluated for its effect only);
       - Called (f, vs): a function of the program (its name, None for a lambda) is called with the
         values vs of its arguments, and its body is evaluated next;
       - Returned: the call of the function evaluated last has returned *)
    type step =
    | Before   of Loc.span
    | After    of Loc.span * t value option
    | Called   of string option * t value list
    | Returned

    (* Expression evaluator

          val eval : ?step:(step -> t config -> unit) -> ?input:Scanf.Scanning.in_channel -> string -> (string -> int option) -> config -> k -> t -> config


       Takes an environment, a configuration and an expresion, and returns another configuration. The
       environment supplies the following method

           method definition : env -> string -> int list -> config -> config

       which takes an environment (of the same type), a name of the function, a list of actual parameters and a configuration,
       an returns a pair: the return value for the call and the resulting configuration

       The step hook, if there is one, is called at every step of the evaluation (see step), with the
       configuration then (that of the function called for Called); it does not change the
       configuration, and may stop the evaluation by an exception
    *)
    let seq x = function Skip -> x | y -> Seq (x, y)

    let schedule_list = function h::tl -> List.fold_left seq h tl | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

    let rec take = function
    | 0 -> fun rest  -> [], rest
    | n -> function h::tl -> let tl', rest = take (n-1) tl in h :: tl', rest | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)

    (* The names which occur free in the function with the arguments args and the body e (which it
       does not bind), in the order of their first occurrences *)
    let free_names args e =
      let add bound acc x = if List.mem x bound || List.mem x acc then acc else x :: acc in
      let rec free bound acc = function
      | Var x | Ref x                   -> add bound acc x
      | Array es | Sexp (_, es)         -> List.fold_left (free bound) acc es
      | Binop (_, a, b) | Elem (a, b) | ElemRef (a, b) | Assign (a, b) | Seq (a, b) | While (a, b) | DoWhile (a, b) ->
         free bound (free bound acc a) b
      | Call (f, args)                  -> List.fold_left (free bound) acc (f :: args)
      | If (c, a, b)                    -> List.fold_left (free bound) acc [c; a; b]
      | Case (e, bs, _, _)              -> List.fold_left (fun acc (p, b) -> free (Pattern.vars p @ bound) acc b) (free bound acc e) bs
      | Ignore e | Located (_, e)       -> free bound acc e
      | Lambda (args, e)                -> free (args @ bound) acc e
      | Scope (ds, e)                   ->
         let bound = List.map fst ds @ bound in
         free bound
           (List.fold_left
              (fun acc -> function
               | _, (_, `Fun (args, b))      -> free (args @ bound) acc b
               | _, (_, `Variable (Some v)) -> free bound acc v
               | _, (_, `Variable None)     -> acc)
              acc ds)
           e
      | Const _ | String _ | Skip | Unit | Leave | NotRef _ | Invalid _ | Intrinsic _ | Control _ -> acc
      in
      List.rev (free args [] e)

    (* The closures of the interpreter, compared as the runtime compares the compiled ones (see
       Builtin.closures). A closure captures the values of the variables of the local scopes (not of
       the top level) that its function uses, directly or through the functions of the local scopes
       that it uses (of which it makes the closures), as the compiled closure does; the closure of
       the interpreter keeps the whole state, and these are taken from it. The functions are ordered
       by the order in which they are compared first, a builtin by its name *)
    let closures : (t, t value State.t array) Builtin.closures =
      let functions = Stdlib.ref [] in
      (* the number of the function with the body body and its free names *)
      let info args body =
        match List.assq_opt body !functions with
        | Some info -> info
        | None      ->
           let info = List.length !functions, free_names args body in
           functions := (body, info) :: !functions;
           info
      in
      let rec captured visited st args body acc =
        List.fold_left
          (fun (visited, acc) x ->
            match State.local st x with
            | Some (Value.FunRef (_, args, body, level)) ->
               if List.memq body visited then visited, acc
               else captured (body :: visited) (State.prune st level) args body acc
            | Some v -> visited, v :: acc
            | None   -> visited, acc)
          (visited, acc)
          (snd (info args body))
      in
      let code = function
      | Value.Closure (_, args, body, _) -> `Function (fst (info args body))
      | Value.Builtin name               -> `Builtin name
      | _                                -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
      in
      {Builtin.functions = (fun x y -> Stdlib.compare (code x) (code y));
       captured  = (function
                    | Value.Closure (_, args, body, [|st|]) -> List.rev (snd (captured [body] st args body []))
                    | _ -> [])}

    (* file: the name of the source file, for the messages of the failures *)
    (* arity: the numbers of the arguments of the builtins (see Builtin.call); input: the buffer from
       which read reads, if not that of the standard input (see Builtin.read_int) *)
    let rec eval ?step ?input file arity ((st, vs) as conf) k expr =
      let eval = eval ?step ?input file arity in
      (* let print_values vs =
        Printf.eprintf "Values:\n%!";
        List.iter (fun v -> Printf.eprintf "%s\n%!" @@ show(Value.t) (fun _ -> "<expr>") (fun _ -> "<state>") v) vs;
        Printf.eprintf "End Values\n%!"
      in *)
      match expr with
      | Lambda (args, body) ->
         eval (st, Value.Closure (None, args, body, [|st|]) :: vs) Skip k
      | Scope (defs, body) ->
         (* a variable holds 0 until it is assigned, as in the compiled program *)
         let vars, body, bnds =
           List.fold_left
             (fun (vs, bd, bnd) -> function
              | (name, (_, `Variable value)) -> (name, Mut) :: vs, (match value with None -> bd | Some v -> Seq (Ignore (Assign (Ref name, v)), bd)), (name, Value.of_int 0) :: bnd
              | (name, (_, `Fun (args, b)))  -> (name, FVal) :: vs, bd, (name, Value.FunRef (name, args, b, 1 + State.level st)) :: bnd
             )
             ([], body, [])
             (* SM.compile, which checks the program before the interpreter runs it, rejects an
                external definition *)
             (List.rev defs)
         in
         eval (State.push st (State.from_list bnds) vars, vs) k (Seq (body, Leave))
      | Unit ->
         eval (st, Value.of_int 0 :: vs) Skip k
      | Located (sp, e) ->
         (match step with
          | None      -> eval conf k e
          | Some step ->
             step (Before sp) conf;
             (* the expression gives a value if it leaves one more on the stack, above the values
                below it, which it does not change *)
             let after ((_, vs') as conf') =
               step (After (sp, match vs' with v :: vs'' when vs'' == vs -> Some v | _ -> None)) conf';
               conf'
             in
             eval conf (seq (Intrinsic after) k) e)
      | Ignore s ->
         eval conf k (schedule_list [s; Intrinsic (fun (st, vs) -> (st, List.tl vs))])
      | Control f ->
         let s, conf' = f conf in
         eval conf' k s
      | Intrinsic f ->
         eval (f conf) Skip k
      | Const n ->
         eval (st, (Value.of_int n) :: vs) Skip k
      | String s ->
         eval (st, (Value.of_string @@ Bytes.of_string s) :: vs) Skip k
      | Var x ->
         let v =
           match State.eval st x with
           | Value.FunRef (name, args, body, level) ->
              Value.Closure (Some name, args, body, [|State.prune st level|])
           | v -> v
         in
         eval (st, v :: vs) Skip k
      | Ref x ->
         eval (st, (Value.Var (Value.Global x)) :: vs) Skip k (* only Value.Global is supported in interpretation *)
      | Array xs ->
         eval conf k (schedule_list (xs @ [Intrinsic (fun (st, vs) -> let es, vs' = take (List.length xs) vs in (st, Builtin.eval closures (List.rev es) ".array" :: vs'))]))
      | Sexp (t, xs) ->
         eval conf k (schedule_list (xs @ [Intrinsic (fun (st, vs) -> let es, vs' = take (List.length xs) vs in (st, Value.Sexp (t, Array.of_list (List.rev es)) :: vs'))]))
      | Binop (op, x, y) ->
         eval conf k (schedule_list [x; y; Intrinsic (function (st, y::x::vs) -> (st, Builtin.binop closures op x y :: vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))])
      | Elem (b, i) ->
         eval conf k (schedule_list [b; i; Intrinsic (function (st, j::b::vs) -> (st, Builtin.eval closures [b; j] ".elem" :: vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))])
      | ElemRef (b, i) ->
         eval conf k (schedule_list [b; i; Intrinsic (function (st, j::b::vs) -> (st, (Value.Elem (b, j))::vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))])
      | Call (f, args) ->
         eval conf k (schedule_list (f :: args @ [Intrinsic (fun (st, vs) ->
            let es, vs' = take (List.length args + 1) vs in
            match List.rev es with
            | f :: es ->
              (match f with
              | Value.Builtin name ->
                  (st, Builtin.call ?input ~arity closures es name :: vs')
              | Value.Closure (name, args, body, closure) ->
                  if List.length args <> List.length es then
                    Fail.arity name ~expected:(List.length args) ~actual:(List.length es);
                  let st' = State.push (State.leave st closure.(0)) (State.from_list @@ List.combine args es) (List.map (fun x -> x, Mut) args) in
                  (match step with Some step -> step (Called (name, es)) (st', []) | None -> ());
                  let st'', vs'' = eval (st', []) Skip body in
                  (match step with Some step -> step Returned (st'', vs'') | None -> ());
                  closure.(0) <- st'';
                  (State.leave st'' st, match vs'' with [v] -> v::vs' | _ -> Value.of_int 0 :: vs')
              | _ -> Fail.not_a_function f
              )
            | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
            )]))

      | Leave  -> eval (State.drop st, vs) Skip k
      | Assign (x, e)  ->
         (* The left side is evaluated first, up to the reference it designates (the condition of
            "if", the scrutinee and the branch of "case", the expressions before the last one of a
            sequence, the array and the index of an element), then the right side, then the value
            is stored. The assignment is pushed into the branches and onto the last expression of a
            sequence; the right side is evaluated in the scope of the assignment, without the scopes
            the left side enters, which are put back to store the value. The expression of the
            reference itself (with its span, if it has one) is evaluated before the right side *)
         let level = State.level st in
         let rec push = function
         | If (c, a, b)           -> If (c, push a, push b)
         | Seq (a, b)             -> Seq (a, push b)
         | Scope (ds, b)          -> Scope (ds, push b)
         | Case (s, bs, loc, atr) -> Case (s, List.map (fun (p, b) -> p, push b) bs, loc, atr)
         | Located (sp, r) when (match strip r with If _ | Seq _ | Scope _ | Case _ -> true | _ -> false) ->
            Located (sp, push r)
         | r ->
            schedule_list [r; Control (fun (st, vs) ->
              let top, st = State.split level st in
              schedule_list [e; Intrinsic (function (st, v::x::vs) -> (update (State.restore top st) x v, v::vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))],
              (st, vs))]
         in
         eval conf k (push x)
      | Seq (s1, s2) ->
         eval conf (seq s2 k) s1
      | Skip ->
         (match k with Skip -> conf | _ -> eval conf Skip k)
      | If (e, s1, s2) ->
         eval conf k (schedule_list [e; Control (function (st, e::vs) -> (if Builtin.truth e then s1 else s2), (st, vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))])
      | While (e, s) ->
         eval conf k (schedule_list [e; Control (function (st, e::vs) -> (if Builtin.truth e then seq s expr else Skip), (st, vs) | _ -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__))])
      | DoWhile (s, e) ->
         eval conf (seq (While (e, s)) k) s
      | Case (e, bs, loc, _)->
         let rec branch =
          function (_, []) -> failwith (Printf.sprintf "Unexpected pattern: %s: %d" __FILE__ __LINE__)
          | ((st, v::vs) as conf) -> function
            | [] -> Fail.match_failure ~file loc v
            | (patt, body)::tl ->
                let rec match_patt patt v st =
                  let update x v = function
                  | None   -> None
                  | Some s -> Some (State.bind x v s)
                  in
                  match patt, v with
                  | Pattern.Named (x, p), v                                                                   -> update x v (match_patt p v st )
                  | Pattern.Wildcard    , _                                                                   -> st
                  | Pattern.Sexp (t, ps), Value.Sexp (t', vs) when t = t' && List.length ps = Array.length vs -> match_list ps (Array.to_list vs) st
                  | Pattern.Array ps    , Value.Array vs when List.length ps = Array.length vs                -> match_list ps (Array.to_list vs) st
                  | Pattern.Const n     , Value.Int n'    when n = n'                                         -> st
                  | Pattern.String s    , Value.String s' when s = Bytes.to_string s'                         -> st
                  | Pattern.Boxed       , Value.String _
                  | Pattern.Boxed       , Value.Array  _
                  | Pattern.UnBoxed     , Value.Int    _
                  | Pattern.Boxed       , Value.Sexp  (_, _)
                  | Pattern.Boxed       , (Value.Closure _ | Value.Builtin _)
                  | Pattern.StringTag   , Value.String _
                  | Pattern.ArrayTag    , Value.Array  _
                  | Pattern.ClosureTag  , (Value.Closure _ | Value.Builtin _)
                  | Pattern.SexpTag     , Value.Sexp  (_, _)                                                  -> st
                  | _                                                                                         -> None
                and match_list ps vs s =
                  match ps, vs with
                  | [], []       -> s
                  | p::ps, v::vs -> match_list ps vs (match_patt p v s)
                  | _            -> None
                in
                match match_patt patt v (Some State.undefined) with
                | None     -> branch conf tl
                (* the names of the pattern are variables of the branch, which it can assign, as in
                   the compiled program *)
                | Some st' -> eval (State.push st st' (List.map (fun x -> x, Mut) @@ Pattern.vars patt), vs) k (Seq (body, Leave))
         in
         eval conf Skip (schedule_list [e; Intrinsic (fun conf -> branch conf bs)])

  (* Expression parser. You can use the following terminals:
       LIDENT  --- a non-empty identifier a-z[a-zA-Z0-9_']* as a string
       UIDENT  --- a non-empty identifier A-Z[a-zA-Z0-9_']* as a string
       DECIMAL --- a decimal constant [0-9]+ as a string
  *)

  (* places ignore if expression should be void *)
  let ignore atr expr = match atr with Void -> Ignore expr | _ -> expr

  (* places dummy value if required *)
  let materialize atr expr =
    match atr with
    | Weak -> Seq (expr, Const 0)
    | _    -> expr

  (* The expression in the left operand x of an infix operator if x is ignored (in Ignore, as the
     left part of a chain of operators in a Void context is), in the Located around it if any *)
  let rec ignored = function
  | Ignore x        -> Some x
  | Located (sp, x) -> Option.map (fun x -> Located (sp, x)) (ignored x)
  | _               -> None

  (* The semantics of an infix operator that a program defines or imports: a call of its function.
     In a chain of a left-associative operator, "a op b op c", the application to the first operands
     gets the attribute of the whole chain, and the last one gets that of an operand (see expr): as
     sem_init does for the built-in operators, an Ignore of the left operand, which a chain that is a
     statement gets so, is moved to the whole application, whose value is the one to drop *)
  let sem s =
    (fun x atr y ->
      match ignored x with
      | Some x -> Ignore (Call (Var s, [x; y]))
      | None   -> ignore atr (Call (Var s, [x; y]))),
    (fun _ -> Val, Val)

  let sem_init s = fun x atr y ->
    let p x y =
      match s with
      | ":"  -> Sexp   ("cons", [x; y])
      | ":=" -> Assign (x, y)
      | "="  -> Binop ("=", x, y)
      | _    -> Binop  (s, x, y)
    in
    match ignored x with
    | Some x -> Ignore (p x y)
    | None   -> ignore atr (p x y)

  (* x in Located, with the span from the start of the expression a to the end of the expression b
     (parsed, so in Located) *)
  let span_from_to a b x =
    match a, b with
    | Located ((start, _), _), Located ((_, stop), _) -> Located ((start, stop), x)
    | _                                               -> x

  (* x in Located, with the span from the position start to the end of the expression e (parsed, so
     in Located) *)
  let span_to start e x =
    match e with
    | Located ((_, stop), _) -> Located ((start, stop), x)
    | _                      -> x

  (* The semantics sema of an infix operator, with the expression it makes in Located: its span is
     from the start of the left operand to the end of the right one *)
  let located_sem sema x atr y = span_from_to x y (sema x atr y)

    (* ======= *)

    let left  f c x a y = f (c x) a y
    let right f c x a y = c (f x a y)

    (* An expression parsed as a value whose text the parser of references may take: a reference by
       the reference inference (a variable, an element, or a parenthesized, scope, sequence, "if" or
       "case" expression whose results are references; a value of Void has Ignore around them). As
       "-5" is a number too, "-5.f[0]" is both "-(5.f[0])" and "(-5).f[0]", an element: so a minus
       before an element whose first operand is a number may be the sign of that number *)
    let rec is_reference e =
      match strip e with
      | Var _ | Elem _                       -> true
      | Ignore e | Scope (_, e) | Seq (_, e) -> is_reference e
      | If (_, a, b)                         -> is_reference a && is_reference b
      | Case (_, bs, _, _)                   -> List.for_all (fun (_, b) -> is_reference b) bs
      | Binop ("-", c, e) when (match strip c, strip e with Const 0, Elem _ -> true | _ -> false) ->
         let rec number_first e =
           match strip e with
           | Const n        -> n >= 0
           | Elem (b, _)    -> number_first b
           | Call (f, args) -> number_first f || (match args with b :: _ -> number_first b | [] -> false)
           | _              -> false
         in
         number_first e
      | _                                    -> false

    (* Succeeds, consuming nothing, where the next token is ":=" (if b) or is not (if not b); infix is
       the parser of an infix operator token *)
    let assignment_next b infix s k =
      match infix s (fun op s' -> Ostap.Types.Parsed ((op, s'), None)) with
      | Ostap.Types.Parsed ((":=", _), _) -> if b then k () s else Ostap.Types.Failed None
      | _                                 -> if b then Ostap.Types.Failed None else k () s

    (* p, or else q if p does not parse: Combinators.alt without its memo table, for a parser that is
       applied once, at one place *)
    let orelse p q s k =
      match p s k with
      | Ostap.Types.Parsed _ as r -> r
      | r                         -> r <@> q s k

    let expr f ops opnd atr =
      let lefta = Array.map (fun (assoc, _) -> assoc = `Lefta) ops in
      let ops =
        Array.map
          (fun (assoc, (atrs, list)) ->
            let g = match assoc with `Lefta | `Nona -> left | `Righta -> right in
            assoc = `Nona, (atrs, altl (List.map (fun (oper, sema) -> ostap (!(oper) {g (located_sem sema)})) list))
          )
          ops
      in
      let atrr i atr = snd (fst (snd ops.(i)) atr) in
      let atrl i atr = fst (fst (snd ops.(i)) atr) in
      let n      = Array.length ops  in
      let op   i = snd (snd ops.(i)) in
      let nona i = fst ops.(i)      in
      let id   x = x                in
      (* The level of ":=", whose left operand is a reference *)
      let assign i = not (nona i) && atrl i Val = Reff in
      (* The right operand of a left-associative operator of level l: the rest of the chain of operands
         that the operator starts, with c the expression on its left (which waits for its right
         operand), atr the attribute of the rest and inner the rule below.
         The rule parsed it with itself, as inner[l][o c x atr][atrr l atr], with a new function c for
         every operand. So every operand made a new instance of the rule, with new memo tables, which
         the extension of ostap looked for through all the earlier instances, and every expression went
         to the continuation through the instances of all the operands on its left; and c built the
         whole expression on its left again every time it was applied. As every prefix of a chain is
         parsed (a comparison may follow it), a chain took time and memory quadratic in its length.
         Here the chain is a loop, which folds the operands into the expression as it goes: the
         expression on the left of an operator is built once, when the operator is parsed (c x), and
         every expression goes to the continuation of the whole chain directly. ok tells if the guards
         {notRef atr} of the operators on the left hold, but the first one, which is in the rule (the
         rule checked them on the way to the continuation). The parses, their order and the failures
         are those of the rule: the longer chain first, and the operand alone only if the longer chain
         does not parse; every operand with the same attribute; the same expressions; Empty as Failed
         None, which the rule made of it *)
      let rec chain inner l c atr ok =
        f (fun s k ->
             match orelse (ostap (-x:inner[l+1][id][atrl l atr] -o:op[l]
                                  !(chain inner l (o id (c x) atr) (atrr l atr) (ok && notRef atr))))
                          (ostap (x:inner[l+1][id][atr] => {ok} => {c x}))
                          s k
             with
             | Ostap.Types.Empty -> Ostap.Types.Failed None
             | r                 -> r)
      in
      (* An infix expression (an assignment too) is not a reference. The guard notRef atr follows the
         expression, so that the parser goes through the same parses in the same order as before.
         At the level of ":=":
         - an operand alone is never followed by ":=" (that would be a syntax error anyway), so the
           operand of "lazy" and "eta" in "lazy x := e" is "x := e", not "x";
         - the last alternative takes a left operand which is not a reference, ":=" and the right
           operand. The assignment is kept, with NotRef (the place where the left operand starts)
           instead of the left operand, and the program is rejected after the parsing (see
           check_errors). So a program whose only errors are such left operands is parsed, and
           the first of them is reported where it starts; a program with another syntax error still
           fails to parse, with that error.
           This alternative must never succeed where another parse of the same text can: memoised
           parsers give the parses they have found to a later continuation in the reverse order, so
           its parse could come first. Hence is_reference holds for any operand which some parse
           takes as a reference, and an operand alone is never followed by ":=" *)
      let ostap (
        inner[l][c][atr]: f[ostap (
          {n = l                } => x:opnd[atr] {c x}
        | {n > l && not (nona l)} => (-x:inner[l+1][id][atrl l atr] -o:op[l]
                                       y:!(if lefta.(l)
                                           then chain inner l (o c x atr) (atrr l atr) true
                                           else inner l (o c x atr) (atrr l atr)) => {notRef atr} => {y} |
                                       !(if assign l
                                         then ostap (x:inner[l+1][id][atr] !(assignment_next false (ostap (INFIX))) {c x} |
                                                     {notRef atr} => start:POS x:inner[l+1][id][atr] => {not (is_reference x)} =>
                                                                     !(assignment_next true (ostap (INFIX))) o:op[l] y:inner[l][o c (NotRef start) atr][atrr l atr] {y})
                                         else ostap (x:inner[l+1][id][atr] {c x})))
        | {n > l && nona l} => (x:inner[l+1][id][atrl l atr] o:op[l] y:inner[l+1][id][atrr l atr] => {notRef atr} => {c (o id x atr y)} |
                                x:inner[l+1][id][atr] {c x})
          )]
      )
      in
      ostap (inner[0][id][atr])

    let atr' = atr
    let not_a_reference l = new Reason.t (Msg.make "not a reference" [||] (Msg.Locator.Point l))

    (* A negative lookahead: succeeds, consuming nothing, where p does not parse *)
    let not_at p s k =
      match p s (fun _ s' -> Ostap.Types.Parsed (((), s'), None)) with
      | Ostap.Types.Parsed _ -> Ostap.Types.Failed None
      | _                    -> k () s

    (* The errors that the parser keeps in a parsed expression, with their positions, added to acc: the
       places where the left sides of ":=" which are not references start (NotRef) and the other
       errors (Invalid, in the expressions and in the patterns), which only the parser makes *)
    let rec errors acc = function
    | NotRef l                     -> (l, "the left side of \":=\" is not a reference") :: acc
    | Invalid (message, l)         -> (l, message) :: acc
    | Array es | Sexp (_, es)      -> List.fold_left errors acc es
    | Binop (_, a, b) | Elem (a, b) | ElemRef (a, b) | Assign (a, b) | Seq (a, b) | While (a, b) | DoWhile (a, b) ->
       errors (errors acc a) b
    | Call (f, args)               -> List.fold_left errors (errors acc f) args
    | If (c, a, b)                 -> errors (errors (errors acc c) a) b
    | Case (e, bs, _, _)           -> List.fold_left (fun acc (p, b) -> errors (Pattern.errors acc p) b) (errors acc e) bs
    | Ignore e | Lambda (_, e) | Located (_, e) -> errors acc e
    | Scope (ds, e)                ->
       List.fold_left
         (fun acc -> function
          | _, (_, (`Fun (_, e) | `Variable (Some e))) -> errors acc e
          | _, (_, `Variable None)                     -> acc)
         (errors acc e)
         ds
    | Const _ | String _ | Var _ | Ref _ | Skip | Unit | Leave | Intrinsic _ | Control _ -> acc

    (* The first of the errors that the parser keeps in the parsed expression e, in the order of the
       source, is reported where it is *)
    let check_errors e =
      match List.sort Stdlib.compare (errors [] e) with
      | (l, message) :: _ -> report_error ~loc:(Some l) message
      | []                -> ()

    (* The parser of an infix operator s. In a case expression "| pattern ->" starts the next branch:
       a custom infix operator "|" is not applied there, even if "->" is a custom infix operator too *)
    let operator s =
      if s = "|"
      then ostap (- $(s) !(not_at (ostap (!(Pattern.parse) "->"))))
      else ostap (- $(s))

    (* UGLY! *)
    let predefined_op : (Obj.t -> Obj.t -> Obj.t) ref = Stdlib.ref (fun _ _ -> invalid_arg "must not happen")

    let defCell = Stdlib.ref 0

    (* ======= *)
    let makeParsers env =
    let [@ocaml.warning "-26"] makeParser, makeBasicParser, makeScopeParser =
      let [@ocaml.warning "-20"] def s   = let [@ocaml.warning "-8"] Some def = Obj.magic !defCell in def s in
      let ostap (
      (* parse[infix][atr]: h:basic[infix][Void] -";" t:parse[infix][atr] {Seq (h, t)} | basic[infix][atr]; *)
      parse[infix][atr]: 
      l:POS %"let" pat:(!(Pattern.parse) -"=") e:parse[infix][Val] %"in" body:parse[infix][atr] {span_to l body (Case (e, [(pat, body)], l, atr))}
      | h:basic[infix][Void] -";" t:parse[infix][atr] {span_from_to h t (Seq (h, t))}
      | basic[infix][atr];

      scope[infix][atr]: <(d, infix')> : def[infix] expr:parse[infix'][atr] {Scope (d, expr)} | {isVoid atr} => <(d, infix')> : def[infix] => {d <> []} => {Scope (d, materialize atr Skip)};
      basic[infix][atr]: !(expr (fun x -> x) (Array.map (fun (a, (atr, l)) -> a, (atr, List.map (fun (s, _, f) -> operator s, f) l)) infix) (primary infix) atr);
      (* an operand with postfixes: each postfix ends an expression, which starts where the operand
         does; with a minus before them, the whole starts at the minus *)
      primary[infix][atr]:
          l:POS neg:(s:"-"? {s <> None})
          b:base[infix][Val] is:(  "." f:LIDENT e:$ (*args:(-"(" !(Util.list)[parse infix Val] -")")?*) {`Post (f, None (*args*), e#coord)}
                                 | "[" i:parse[infix][Val] "]" e:$                                      {`Elem (i, e#coord)}
                                 | "(" args:!(Lists.list0)[parse infix Val] ")" e:$                     {`Call (Lists.items args, e#coord)}
          )+
        => {match (List.hd (List.rev is)), atr with
            | `Elem _, Reff -> not neg (* "-a[i]" is not a reference *)
            |  _,      Reff -> false
            |  _,      _    -> true} =>
        {
          let is =
            let rec fix_is = function
            | [ ]                                                            -> []
            | [x]                                                            -> [x]
            | `Post (f, None, _) :: `Call (args, stop) :: tl when args != [] -> `Post (f, Some args, stop) :: fix_is tl
            | x :: tl                                                        -> x :: fix_is tl
            in
            fix_is is
          in
          let lastElem = List.hd (List.rev is) in
          let stop = match lastElem with `Elem (_, stop) | `Post (_, _, stop) | `Call (_, stop) -> stop in
          let is = List.rev (List.tl (List.rev is)) in
          (* the expression x of a postfix which ends at stop *)
          let at stop x = match b with Located ((start, _), _) -> Located ((start, stop), x) | _ -> x in
          let b =
            List.fold_left
              (fun b ->
                function
                | `Elem (i, stop)       -> at stop (Elem (b, i))
                | `Post (f, args, stop) -> at stop (Call (Var f, b :: match args with None -> [] | Some args -> args))
                | `Call (args, stop)    -> at stop (match strip b with Sexp _ -> invalid_arg "retry!" | _ -> Call (b, args))
              )
              b
              is
          in
          let res = match lastElem, atr with
                    | `Elem (i, _)      , Reff -> ElemRef (b, i)
                    | `Elem (i, _)      , _    -> Elem (b, i)
                    | `Post (f, args, _), _    -> Call (Var f, b :: match args with None -> [] | Some args -> args)
                    | `Call (args, _)   , _    -> (match strip b with Sexp _ -> invalid_arg "retry!"  | _ -> Call (b, args))
          in
          Located ((l, stop), ignore atr (if neg then Binop ("-", Const 0, at stop res) else res))
        }
      | base[infix][atr]
      (* a unary minus before an operand without postfixes, such as "-x" or "-(x + y)": the
         alternative above takes postfix forms, and "base" a negative literal *)
      | l:POS "-" b:base[infix][Val] => {notRef atr} :: (not_a_reference l) => {span_to l b (ignore atr (Binop ("-", Const 0, b)))};
      (* an operand, which starts at l (the position of its first token) and ends where the stream e
         is (the end of its last token). The alternatives of baseExpr that need the position of
         their first token take it again (POS consumes nothing): a parameter would make an instance
         of the rule, with memo tables of its own, for every operand *)
      base[infix][atr]: l:POS x:baseExpr[infix][atr] e:$ {Located ((l, e#coord), x)};
      baseExpr[infix][atr]:
        l:POS n:DECIMAL                              => {notRef atr} :: (not_a_reference l) => {ignore atr (of_decimal n)}
      | l:POS s:STRING                               => {notRef atr} :: (not_a_reference l) => {ignore atr (String (unescape_string s))}
      | l:POS c:CHAR                                 => {notRef atr} :: (not_a_reference l) => {ignore atr (Const  (Char.code c))}

      | l:POS c:(%"true" {Const 1} | %"false" {Const 0}) => {notRef atr} :: (not_a_reference l) => {ignore atr c}

      | l:POS %"infix" s:INFIX => {notRef atr} :: (not_a_reference l) => {
          if ((* UGLY! *) Obj.magic !predefined_op) infix s
          then (
            if s = ":="
            then report_error ~loc:(Some l) (Printf.sprintf "can not capture predefined operator \":=\"")
            else
              let name = sys_infix_name s in Loc.attach name l; ignore atr (Var name)
          )
          else (
            let name = infix_name s in Loc.attach name l; ignore atr (Var name)
          )
      }
      | l:POS %"fun" "(" args:!(Lists.list0)[Pattern.located] ")"
           "{" body:scope[infix][Weak] "}"=> {notRef atr} :: (not_a_reference l) => {
          let args = Lists.items args in
          let args, body =
            List.fold_right
              (fun (pos, arg) (args, body) ->
                 match arg with
                 | Pattern.Named (name, Pattern.Wildcard) -> name :: args, body
                 | Pattern.Wildcard -> env#get_tmp :: args, body
                 | p ->
                    let arg = env#get_tmp in
                    arg :: args, Case (Var arg, [p, body], pos, Weak)
              )
              args
              ([], body)
          in
          ignore atr (Lambda (args, body))
      }

      | l:POS "[" es:!(Lists.list0)[parse infix Val] "]" => {notRef atr} :: (not_a_reference l) => {ignore atr (Array (Lists.items es))}
      | l:POS "{" es:!(Lists.list0)[parse infix Val] "}" => {notRef atr} :: (not_a_reference l) => {ignore atr (match Lists.items es with
                                                                                      | [] -> Const 0
                                                                                      | es -> List.fold_right (fun x acc -> Sexp ("cons", [x; acc])) es (Const 0))
                                                                         }
      | l:POS t:UIDENT args:(-"(" !(Lists.list)[parse infix Val] -")")? => {notRef atr} :: (not_a_reference l) => {ignore atr (Sexp (t, match args with
                                                                                                              | None -> []
                                                                                                              | Some args -> Lists.items args))
                                                                                        }
      | x:LIDENT {if notRef atr then ignore atr (Var x) else Ref x}

      | {isVoid atr} => %"skip" {materialize atr Skip}

      | %"if" e:parse[infix][Val] %"then" the:scope[infix][atr]
        elif:(%"elif" parse[infix][Val] %"then" scope[infix][atr])*
        els:("else" s:scope[infix][atr] {Some s} | {isVoid atr} => empty {None}) %"fi"
          {If (e, the, List.fold_right (fun (e, t) elif -> If (e, t, elif)) elif (match els with Some e -> e | _ -> materialize atr Skip))}
      | %"while" e:parse[infix][Val] %"do" s:scope[infix][Void]
                                            => {isVoid atr} => %"od" {materialize atr (While (e, s))}

      | %"for" i:scope[infix][Void] ","
               c:parse[infix][Val]             ","
               s:parse[infix][Void] %"do" b:scope[infix][Void] => {isVoid atr} => %"od"
               {materialize atr
                  (match i with
                  | Scope (defs, i) -> Scope (defs, Seq (i, While (c, Seq (b, s))))
                  | _               -> Seq (i, While (c, Seq (b, s))))
               }

      | %"do" s:scope[infix][Void] %"while" e:parse[infix][Val] => {isVoid atr} =>  %"od" {
          materialize atr @@
            match s with
            (* the definitions of the body are visible in the condition: the condition is evaluated
               in the scope of the body, which is entered on every iteration *)
            | Scope (defs, s) -> DoWhile (Skip, Scope (defs, Seq (s, e)))
            | _  -> DoWhile (s, e)
      }
      (* Let-in as expression doesn't work due to lack of greed; In case of expressions we need closing "ni" *)
      (* | %"let" l:$ pat:!(Pattern.parse) %"be" e:parse[infix][Val] %"in" body:scope[infix][atr] %"ni" {Case (e, [(pat, body)], l#coord, atr)} *)
      (* | %"let" l:$ pat:(!(Pattern.parse) -"=") e:parse[infix][Val] %"in" body:scope[infix][atr] {Case (e, [(pat, body)], l#coord, Val )} *)
      (* | %"let" l:$ pat:(!(Pattern.parse) -"=") e:parse[infix][Val] %"in" body:parse[infix][atr] {Case (e, [(pat, body)], l#coord, Val )} *)
      | l:POS %"case" e:parse[infix][Val] %"of" bs:!(Lists.listBy)[ostap ("|")][ostap (!(Pattern.parse) -"->" scope[infix][atr])] %"esac"{Case (e, Lists.items bs, l, atr)}
      | l:POS %"lazy" e:basic[infix][Val] => {notRef atr} :: (not_a_reference l) => {env#add_import "Lazy"; ignore atr (Call (Var (Implicit.make_lazy l), [Lambda ([], e)]))}
      | l:POS %"eta"  e:basic[infix][Val] => {notRef atr} :: (not_a_reference l) => {let name = env#get_tmp in ignore atr (Lambda ([name], Call (e, [Var name])))}
      | l:POS %"syntax" "(" e:syntax[infix][l] ")" => {notRef atr} :: (not_a_reference l) => {env#add_import "Ostap"; ignore atr e}
      | -"(" scope[infix][atr] (*parse[infix][atr]*) -")";
      (* kw is the position of the keyword "syntax", that of the calls of the combinators (Implicit) *)
      syntax[infix][kw]: ss:!(Lists.listBy)[ostap ("|")][syntaxSeq infix kw] {
        List.fold_right (fun s -> function
                                  | Var "" -> s
                                  | acc    -> Call (Var (Implicit.combinator kw "alt"), [s; acc])
                        ) (Lists.items ss) (Var "")
      };
      syntaxSeq[infix][kw]: ss:syntaxBinding[infix][kw]+ sema:(-"{" scope[infix][Val] -"}")? {
        let sema, ss =
          match sema with
          | Some s -> s, ss
          | None   ->
             let arr, ss =
               List.fold_left (fun (arr, ss) ((loc, omit, p, s) as elem) ->
                                 match omit with
                                 | None   -> (match p with
                                              | None                           -> let tmp = env#get_tmp in
                                                                                  ((Var tmp) :: arr, (loc, omit, Some (Pattern.Named (tmp, Pattern.Wildcard)), s) :: ss)
                                              | Some (Pattern.Named (name, _)) -> ((Var name) :: arr, elem :: ss)
                                              | Some p                         -> let tmp = env#get_tmp in
                                                                                  ((Var tmp) :: arr, (loc, omit, Some (Pattern.Named (tmp, p)), s) :: ss)
                                             )
                                 | Some _ -> (arr, elem :: ss)
                 ) ([], []) ss
             in
             (match arr with [a] -> a | _ -> Array (List.rev arr)), List.rev ss
        in
        let escape = String.map (function '"' -> ' ' | x -> x) in
        List.fold_right (fun (loc, _, p, s) ->
                           let make_right =
                             match p with
                             | None                                          -> (fun body -> Lambda ([env#get_tmp], body))
                             | Some (Pattern.Named (name, Pattern.Wildcard)) -> (fun body -> Lambda ([name], body))
                             | Some p                                        -> (fun body ->
                                                                                   let arg = env#get_tmp in
                                                                                   Lambda ([arg], Case (Var arg, [p, body], loc, Val))
                                                                                )
                           in
                           function
                           | Var "" -> Call (Var (Implicit.combinator kw (infix_name "@@")), [Array [String (escape (show(t) (strip_all s))); s]; make_right sema])
                           | acc    -> Call (Var (Implicit.combinator kw "seq"), [s; make_right acc])
                        ) ss (Var "")
      };
      syntaxBinding[infix][kw]: l:POS omit:"-"? p:(!(Pattern.parse) -"=")? s:syntaxPostfix[infix][kw];
      syntaxPostfix[infix][kw]: s:syntaxPrimary[infix][kw] p:("*" {`Rep0} | "+" {`Rep} | "?" {`Opt})? {
        match p with
        | None       -> s
        | Some `Opt  -> Call (Var (Implicit.combinator kw "opt") , [s])
        | Some `Rep  -> Call (Var (Implicit.combinator kw "rep") , [s])
        | Some `Rep0 -> Call (Var (Implicit.combinator kw "rep0"), [s])
      };
      syntaxPrimary[infix][kw]: p:LIDENT args:(-"[" !(Lists.list0)[parse infix Val] -"]")* {
        List.fold_left (fun acc args -> Call (acc, Lists.items args)) (Var p) args
      }
      | -"(" syntax[infix][kw] -")"
      | -"$(" parse[infix][Val] -")"
    ) in (fun def -> defCell := Obj.magic !def; parse),
         (fun def -> defCell := Obj.magic !def; basic),
         (fun def -> defCell := Obj.magic !def; scope)
    in
    makeParser, makeBasicParser, makeScopeParser

    (* Workaround until Ostap starts to memoize properly *)
    ostap (
      constexpr:
        n:DECIMAL                                          {of_decimal n}
      | s:STRING                                           {String (unescape_string s)}
      | c:CHAR                                             {Const (Char.code c)}
      | %"true"                                            {Const 1}
      | %"false"                                           {Const 0}
      | "[" es:!(Lists.list0)[constexpr] "]"                {Array (Lists.items es)}
      | "{" es:!(Lists.list0)[constexpr] "}"                {match Lists.items es with [] -> Const 0 | es -> List.fold_right (fun x acc -> Sexp ("cons", [x; acc])) es (Const 0)}
      | t:UIDENT args:(-"(" !(Lists.list)[constexpr] -")")? {Sexp (t, match args with None -> [] | Some args -> Lists.items args)}
      | x:LIDENT                                           {Var x}
      | -"(" constexpr -")"
    )
    (* end of the workaround *)

  end

(* Infix helpers *)
module Infix =
  struct

    @type kind     = Predefined | Public | Local with show
    @type ass      = [`Lefta | `Righta | `Nona] with show
    @type loc      = [`Before of string | `After of string | `At of string] with show
    @type export   = (ass * string * loc) list with show
    @type showable = (ass * string * kind) list array with show

    type t = ([`Lefta | `Righta | `Nona] * ((Expr.atr -> (Expr.atr * Expr.atr)) * ((string * kind * (Expr.t -> Expr.atr -> Expr.t -> Expr.t)) list))) array

    let show_infix (infix : t) =
      show(showable) @@ Array.map (fun (ass, (_, l)) -> List.map (fun (str, kind, _) -> ass, str, kind) l) infix

    let extract_exports infix =
      (* let ass_string = function `Lefta -> "L" | `Righta -> "R" | _ -> "I" in *)
      let exported =
        Array.map
          (fun (ass, (_, ops)) ->
            (ass, List.rev @@ List.map (fun (s, kind, _) -> s, kind) @@ List.filter (function (_, Public, _) | (_, Predefined, _) -> true | _ -> false) ops)
          )
          infix
      in
      let _, exports =
        Array.fold_left
          (fun (loc, acc) (ass, list) ->
            let rec inner (loc, acc) = function
              | [] -> (loc, acc)
              | (s, kind) :: tl ->
                 let loc' = match tl with [] -> `After s | _ -> `At s in
                 (fun again ->
                    match kind with
                    | Public -> again (loc', (ass, s, loc) :: acc)
                    | _      -> again (loc', acc)
                 )
                 (match tl with [] -> fun acc -> acc | _ -> fun acc -> inner acc tl)
            in
            inner (loc, acc) list
          )
          (`Before ":=", [])
          exported
      in List.rev exports

    let is_predefined op =
      List.exists (fun x -> op = x) [":"; "!!"; "&&"; "="; "=="; "!="; "<="; "<"; ">="; ">"; "+"; "-"; "*" ; "/"; "%"; ":="]

    (*
    List.iter (fun op ->
        Printf.eprintf "F,%s\n" (sys_infix_name op);
        (*
        Printf.eprintf "// Functional synonym for built-in operator \"%s\";\n" op;
        Printf.eprintf "int L%s (void *p, void *q) {\n" (sys_infix_name op);
        Printf.eprintf "  ASSERT_UNBOXED(\"captured %s:1\", p);\n" op;
        Printf.eprintf "  ASSERT_UNBOXED(\"captured %s:2\", q);\n\n" op;
        Printf.eprintf "  return BOX(UNBOX(p) %s UNBOX(q));\n" op;
        Printf.eprintf "}\n\n"        *)
      ) [":"; "!!"; "&&"; "=="; "!="; "<="; "<"; ">="; ">"; "+"; "-"; "*" ; "/"; "%"]
     *)

    let default : t =
      Array.map (fun (a, s) ->
        a,
        ((fun _ -> (if (List.hd s) = ":=" then Expr.Reff else Expr.Val), Expr.Val),
        List.map (fun s -> s, Predefined, Expr.sem_init s) s)
      )
      [|
        `Righta, [":="];
        `Righta, [":"];
        `Lefta , ["!!"];
        `Lefta , ["&&"];
        `Nona  , ["=";"=="; "!="; "<="; "<"; ">="; ">"];
        `Lefta , ["+" ; "-"];
        `Lefta , ["*" ; "/"; "%"];
      |]

    exception Break of [`Ok of t | `Fail of string]

    let find_op infix op cb ce =
      try
        Array.iteri (fun i (_, (_, l)) -> if List.exists (fun (s, _, _) -> s = op) l then raise (Break (cb i))) infix;
        ce ()
      with Break x -> x

    let predefined_op infix op =
      Array.exists
        (fun (_, (_, l)) ->
           List.exists (fun (s, p, _) -> s = op && p = Predefined) l
        )
        infix;;

    (* UGLY!!! *)
    Expr.predefined_op := (Obj.magic) predefined_op;;

    let no_op op coord = `Fail (Printf.sprintf "infix \"%s\" not found in the scope" op)

    let kind_of = function true -> Public | _ -> Local

    let at coord op newp public (sem, _) (infix : t) =
      find_op infix op
        (fun i ->
          `Ok (Array.init (Array.length infix)
                 (fun j ->
                   if j = i
                   then let (a, (atr, l)) = infix.(i) in (a, ( (*atr*) (fun _ -> Expr.Val, Expr.Val), ((newp, kind_of public, sem) :: (List.filter (fun (op', _, _) -> op' <> newp) l))))
                   else infix.(j)
            ))
        )
        (fun _ -> no_op op coord)

    let before coord op newp ass public (sem, atr) (infix : t) =
      find_op infix op
        (fun i ->
          `Ok (Array.init (1 + Array.length infix)
                 (fun j ->
                   if j < i
                   then infix.(j)
                   else if j = i then (ass, (atr, [newp, kind_of public, sem]))
                   else infix.(j-1)
                 ))
        )
        (fun _ -> no_op op coord)

    let after coord op newp ass public (sem, atr) (infix : t) =
      find_op infix op
        (fun i ->
          `Ok (Array.init (1 + Array.length infix)
                 (fun j ->
                   if j <= i
                   then infix.(j)
                   else if j = i+1 then (ass, (atr, [newp, kind_of public, sem]))
                   else infix.(j-1)
                 ))
        )
        (fun _ -> no_op op coord)

  end

(* Function and procedure definitions *)
module Definition =
  struct

    (* The type for a definition: either a function/infix, or a local variable *)
    type t = string * [`Fun of string list * Expr.t | `Variable of Expr.t option]

    let unopt_mod = function None -> `Local | Some m -> m

    ostap (
      (* Workaround until Ostap starts to memoize properly *)
      const_var: name:LIDENT "=" value:!(Expr.constexpr) {
        name, (`Public, `Variable (Some value))
       };
      constdef: %"public" d:!(Lists.list (const_var)) ";" {Lists.items d}
      (* end of the workaround *)
    )

    (* The assignment operator can not be redefined, and an infix operator can not be defined at its
       level (its left operand is a reference, not a value) *)
    let check_assignment coord newp at =
      if newp = ":=" then report_error ~loc:(Some coord) "the assignment operator \":=\" can not be redefined";
      if at = Some ":=" then report_error ~loc:(Some coord) "an infix operator can not be defined at the level of \":=\""

    let [@ocaml.warning "-26"] makeParser env exprBasic exprScope =
    let ostap (
      arg : x:LIDENT {x};
      position[pub][ass][coord][newp]:
        %"at" s:INFIX {check_assignment coord newp (Some s);
                       match ass with
                       | `Nona -> Infix.at coord s newp pub
                       | _     -> report_error ~loc:(Some coord) (Printf.sprintf "associativity for infix \"%s\" can not be specified (it is inherited from that for \"%s\")" newp s)
           }
        | f:(%"before" {Infix.before} | %"after" {Infix.after}) s:INFIX {check_assignment coord newp None; f coord s newp ass pub};
      head[infix]:
        m:(%"external" {`Extern} | %"public" e:(%"external")? {match e with None -> `Public | _ -> `PublicExtern})? %"fun" name:LIDENT {unopt_mod m, name, name, infix, false}
    |   m:(%"public" {`Public})? ass:(%"infix" {`Nona} | %"infixl" {`Lefta} | %"infixr" {`Righta})
        l:POS op:(s:INFIX {s})
        md:position[match m with Some _ -> true | _ -> false][ass][l][op] {
          if m <> None && Infix.is_predefined op then report_error ~loc:(Some l) (Printf.sprintf "redefinition of standard infix operator \"%s\" can not be exported" op);
          let name = infix_name op in
          Loc.attach name l;
          match md (Expr.sem name) infix with
          | `Ok infix' -> unopt_mod m, op, name, infix', true
          | `Fail msg  -> report_error ~loc:(Some l) msg
      };
      (* the initial value of a variable is in Located with the span of the definition "x = v" *)
      local_var[m][infix]: l:POS name:LIDENT value:(-"=" v:exprBasic[infix][Expr.Val] {Expr.span_to l v v})? {
        match m, value with
        | `Extern, Some _ -> report_error ~loc:(Some l) (Printf.sprintf "initial value for an external variable \"%s\" can not be specified" (Subst.subst name))
        | _               -> name, (m,`Variable value)
      };

      parse[infix]:
        m:(%"var" {`Local} | %"public" e:(%"external")? {match e with None -> `Public | Some _ -> `PublicExtern} | %"external" {`Extern})
          locs:!(Lists.list (local_var m infix)) next:";" {Lists.items locs, infix}
    (* the body of a function is in Located with the span of the definition, from its first token
       (start) to the closing brace (where the stream e is) *)
    | -start:POS - <(m, orig_name, name, infix', flag)> : head[infix] -"(" -args:!(Lists.list0)[Pattern.located] -")"
          (l:POS "{" body:exprScope[infix'][Expr.Weak] "}" e:$ {
            let args = Lists.items args in
            if flag && List.length args != 2 then report_error ~loc:(Some l) "infix operator should accept two arguments";
            match m with
            | `Extern -> report_error ~loc:(Some l) (Printf.sprintf "a body for external function \"%s\" can not be specified" (Subst.subst orig_name))
            | _       ->
               let args, body =
                 List.fold_right
                   (fun (pos, arg) (args, body) ->
                     match arg with
                     | Pattern.Named (name, Pattern.Wildcard) -> name :: args, body
                     | Pattern.Wildcard -> env#get_tmp :: args, body
                     | p ->
                        let arg = env#get_tmp in
                        arg :: args, Expr.Case (Expr.Var arg, [p, body], pos, Expr.Weak)
                   )
                   args
                   ([], body)
               in
               [(name, (m, `Fun (args, Expr.Located ((start, e#coord), body))))], infix'
         } |
         l:POS ";" {
            let args = Lists.items args in
            match m with
            | `Extern -> [(name, (m, `Fun ((List.map (fun _ -> env#get_tmp) args), Expr.Skip)))], infix'
            | _       -> report_error ~loc:(Some l) (Printf.sprintf "missing body for the function/infix \"%s\"" (Subst.subst orig_name))
         })
    ) in parse

  end

module Interface =
  struct

    (* Generates an interface file. *)
    let gen ((imps, ifxs), p) =
      let buf = Buffer.create 256 in
      let append str = Buffer.add_string buf str in
      List.iter (fun i -> append "I,"; append i; append ";\n") imps;
      (match p with
       | Expr.Scope (decls, _) ->
          List.iter
            (function
             | (name, (`Public, item)) | (name, (`PublicExtern, item))  ->
                (match item with
                 | `Fun _      -> append "F,"; append name; append ";\n"
                 | `Variable _ -> append "V,"; append name; append ";\n"
                )
             | _ -> ()
            )
            decls;
       | _ -> ());
      List.iter
        (function (ass, op, loc) ->
           let append_op op = append "\""; append op; append "\"" in
           append (match ass with `Lefta -> "L," | `Righta -> "R," | _ -> "N,");
           append_op op;
           append ",";
           (match loc with `At op -> append "T,"; append_op op | `After op -> append "A,"; append_op op | `Before op -> append "B,"; append_op op);
           append ";\n"
        ) ifxs;
      Buffer.contents buf

    (* Read an interface file. A function may have the number of its arguments after its name
       (F,length,1;), as the interface of the runtime, Std.i, gives them for its functions that
       are not variadic; the compiler checks the calls of such a function as those of a function of
       the unit. The interfaces of the units of Lama, which gen writes, do not give them: a call of
       a function of another unit is checked when it runs *)
    let [@ocaml.warning "-26"] read fname =
      let ostap (
              funspec: "F" "," i:IDENT n:(-"," ARITY)? ";" {`Fun (i, n)};
              varspec: "V" "," i:IDENT ";" {`Variable i};
              import : "I" "," i:IDENT ";" {`Import i};
              infix  : a:ass "," op:STRING "," l:loc ";" {`Infix (a, op, l)};
              ass    : "L" {`Lefta} | "R" {`Righta} | "N" {`Nona};
              loc    : m:mode "," op:STRING {m op};
              mode   : "T" {fun x -> `At x} | "A" {fun x -> `After x} | "B" {fun x -> `Before x};
              interface: (funspec | varspec | import | infix)*
            )
      in
      try
        let s = Util.read fname in
        (* a syntax error is an error in the interface file, named as it was found *)
        try
          Some (parse_file ~file:fname
                  (object (self)
                     inherit Matcher.t s
                     (* the names as gen writes them: a quote in an identifier is a dollar
                        sign in the name of its definition, as in the assembly code and in
                        the bytecode (see run_parser); the name of a unit is kept as it is *)
                     inherit Util.Lexers.genericIdent "[a-zA-Z][a-zA-Z_0-9$']*" "identifier" [] s as ident
                     method getIDENT : 'b. (String.t -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result = ident#getIdent
                     method getARITY : 'b. (int -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result =
                       fun k -> self#regexp "number of arguments" "[0-9][0-9]?[0-9]?"
                                  (fun (m, _) s -> k (int_of_string m) s)
                     inherit Util.Lexers.string s
                     inherit Util.Lexers.skip  [Matcher.Skip.whitespaces " \t\n"] s
                   end)
                  (ostap (interface -EOF)))
        with Semantic_error e ->
          raise (Semantic_error { e with message = "malformed interface file: " ^ e.message })
      with Sys_error _ -> None

    let find import paths =
      (*Printf.printf "Paths to search import in: %s" (show(list) (show(string)) paths); *)
      let rec inner = function
      | [] -> None
      | p::paths ->
         (match read (Filename.concat p (import ^ ".i")) with
          | None   -> inner paths
          | Some i -> Some (p, i)
         )
      in
      match inner paths with
      | Some (path, intfs) -> path, intfs
      | None               ->
         report_error
           (Printf.sprintf "could not find an interface file for import \"%s\"%s" import
              (* that of Std is searched in the runtime directory only, see Options.get_search_path *)
              (match import, paths with
               | "Std", [dir] -> Printf.sprintf " in the runtime directory \"%s\"" dir
               | _ -> ""))

  end

(* The top-level definitions *)

(* A definition at the top level shadows a public name of an imported unit (Std included), as a
   definition in a local scope does. But a public definition cannot have such a name: the two units
   would define the same symbol, and the program could not be linked (nor loaded by the VM). The
   imports are the units that the program imports, explicitly (Std first) or implicitly *)
let check_public_definitions cmd imports defs =
  let imported =
    List.concat_map
      (fun import ->
        List.filter_map
          (function `Fun (name, _) | `Variable name -> Some (name, import) | _ -> None)
          (snd (Interface.find import (cmd#get_search_path import))))
      imports
  in
  List.iter
    (function
     | (name, (`Public, _)) ->
        (match List.assoc_opt name imported with
         | Some import ->
            report_error ~loc:(Loc.get name)
              (Printf.sprintf "public name \"%s\" is already defined in unit %s" (Subst.subst name) import)
         | None -> ())
     | _ -> ())
    defs

(* Top-level evaluator

     eval : ?step:(Expr.step -> Expr.t Expr.config -> unit) -> ?input:Scanf.Scanning.in_channel -> file:string -> arity:(string -> int option) -> t -> unit

   Takes the name of the source file (for the messages of the failures) and a program, and runs the
   program, which reads the standard input and writes the standard output. A recursion too deep for
   the stack of the interpreter is a failure, as in the virtual machine. The step hook, if there is
   one, is called at every step of the evaluation (see Expr.eval). The program reads the standard
   input through input, if it is given, a buffer of Scanf that a debugger makes for every run of the
   program, as it runs a program again from the start of its input
*)
let eval ?step ?input ~file ~arity (_, expr) =
  try ignore (Expr.eval ?step ?input file arity (State.empty, []) Skip expr)
  with Stack_overflow -> Fail.fail "stack overflow"

(* Top-level parser *)

ostap (
  imports[cmd]: l:POS is:(%"import" !(Lists.list (ostap (UIDENT))) -";")* {
  let is    = "Std" :: List.flatten (List.map Lists.items is) in
  let infix =
    List.fold_left
      (fun infix import ->
        List.fold_left
          (fun infix item ->
             let insert name infix md =
               let name = infix_name name in
               match md (Expr.sem name) infix with
               | `Ok infix' -> infix'
               | `Fail msg  -> report_error msg
             in
             match item with
             | `Infix (_  , op, `At     op') -> insert op infix (Infix.at l op' op false)
             | `Infix (ass, op, `Before op') -> insert op infix (Infix.before l op' op ass false)
             | `Infix (ass, op, `After  op') -> insert op infix (Infix.after l op' op ass false)
             | _                             -> infix
          )
          infix
          (snd (Interface.find import (cmd#get_search_path import)))
      )
      Infix.default
      is
  in
  is, infix
};

(* Workaround until Ostap starts to memoize properly *)
    constparse[cmd]: <(is, infix)> : imports[cmd] d:!(Definition.constdef) {(is, []), Expr.Scope (d, Expr.materialize Expr.Weak Expr.Skip)}
(* end of the workaround *)
)

let parse cmd =
  let env =
    object
      val imports   = Stdlib.ref ([] : string list)
      val tmp_index = Stdlib.ref 0

      method add_import imp = imports := imp :: !imports
      method get_tmp        = let index = !tmp_index in incr tmp_index; Printf.sprintf "__tmp%d" index
      method get_imports    = !imports
    end
  in

  let makeDefinitions env exprBasic exprScope =
    let def = Definition.makeParser env exprBasic exprScope in
    let ostap (
      definitions[infix]:
         <(def, infix')> : def[infix] <(defs, infix'')> : definitions[infix'] {
           def @ defs, infix''
         }
      | empty {[], infix}
    )
    in
    definitions
  in

  let definitions = Stdlib.ref None in

  let (makeParser, makeBasicParser, makeScopeParser) = Expr.makeParsers env in

  let expr        s = makeParser      definitions s in
  let exprBasic   s = makeBasicParser definitions s in
  let exprScope   s = makeScopeParser definitions s in

  definitions := Some (makeDefinitions env exprBasic exprScope);

  let [@ocaml.warning "-8-20"] Some definitions = !definitions in

  let ostap (
      parse[cmd]:
        <(is, infix)> : imports[cmd]
        <(d, infix')> : definitions[infix]
        expr:expr[infix'][Expr.Weak]? {
            (env#get_imports @ is, Infix.extract_exports infix'), Expr.Scope (d, match expr with None -> Expr.materialize Expr.Weak Expr.Skip | Some e -> e)
          }
        )
  in
  parse cmd


(* Parses the source file cmd#get_infile and returns the program; an error, a syntax error included,
   is raised as Semantic_error *)
let run_parser cmd =
  let s   = read_file cmd#get_infile in
  let max_integer = cmd#max_integer in
  let kws = [
    "skip";
    "if"; "then"; "else"; "elif"; "fi";
    "let"; "in";
    "while"; "do"; "od";
    "for";
    "fun"; "var"; "public"; "external"; "import";
    "case"; "of"; "esac";
    "box"; "val"; "str"; "sexp"; "array";
    "infix"; "infixl"; "infixr"; "at"; "before"; "after";
    "true"; "false"; "lazy"; "eta"; "syntax"]
  in
  let (_, e) as prog = parse_file
    (object (self)
       inherit Matcher.t s
       inherit Util.Lexers.string s
       inherit Util.Lexers.infix  s
       inherit Util.Lexers.lident kws s as lident
       inherit Util.Lexers.uident kws s
       inherit Util.Lexers.skip [
        Matcher.Skip.whitespaces " \t\n\r";
        Matcher.Skip.lineComment "--";
        Matcher.Skip.nestedComment "(*" "*)"
       ] s

       (* Each identifier is located where it starts (the errors about names report this location);
          the stream after it is at its end, on the same line. The coordinate of the stream before it
          would not do: that is the end of the previous token, before the blanks and comments *)
       method getLIDENT : 'b. (String.t -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result =
         fun k -> lident#getIdent (fun s after ->
                    let x = String.map (function '\'' -> '$' | c -> c) s in
                    let line, col = after#coord in
                    Loc.attach x (line, col - String.length s);
                    k x after)

       (* POS: the position where the next token starts, after the blanks and comments (the position of
          the stream itself is the end of the previous token); consumes nothing *)
       method getPOS : 'b. ((int * int) -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result =
         fun k -> self#proceed (fun _ coord -> k coord self)

       (* as Util.Lexers.char, but with the escapes of a string literal: "\r" too *)
       method getCHAR : 'b. (Char.t -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result =
         fun k -> self#regexp "character constant" "'\\([^']\\|''\\|\\\\[ntr]\\)'"
                    (fun (m, _) s -> k (unescape_char (String.sub m 1 (String.length m - 2))) s)

       (* as Util.Lexers.decimal, but a literal whose digits, without the sign, are greater than the
          maximal integer of the target is an error (see decimal), whatever the sign: the minimal
          integer has to be computed, and -N, which is both a literal and the minus of one, is the same
          constant either way *)
       method getDECIMAL : 'b. (decimal -> 'self -> ('self, 'b, Reason.t) Types.result) -> ('self, 'b, Reason.t) Types.result =
         fun k -> self#regexp "decimal constant" "-?[0-9]+"
                    (fun (m, (line, col)) s ->
                       let negative = m.[0] = '-' in
                       let digits   = if negative then String.sub m 1 (String.length m - 1) else m in
                       match int_of_string_opt digits with
                       | Some n when n <= max_integer -> k (In_range (if negative then - n else n)) s
                       | _ -> k (Out_of_range (digits, (line, if negative then col + 1 else col))) s)
     end
    )
    (if cmd#is_workaround then ostap (p:!(constparse cmd) -EOF)  else ostap (p:!(parse cmd) -EOF))
  in
  (* the semantic checks of the parsed program; its imports are the explicit ones and those of "lazy"
     and "syntax" *)
  (match prog with
   | (imports, _), Expr.Scope (defs, _) -> check_public_definitions cmd imports defs
   | _                                   -> ());
  Expr.check_errors e;
  prog
