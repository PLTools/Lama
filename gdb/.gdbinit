# Support of GDB for Lama programs compiled to native code: x86-64, x86-32 (-32) and x86-32 with the
# legacy runtime (-m32-legacy). It needs GDB with Python. Load it with "source <path>/gdb/.gdbinit",
# or put it where GDB reads it at start-up (see "Initialization Files" in the manual of GDB).
#
# A Lama value is a tagged word: an integer n is the word 2n+1, any other value a pointer into the
# heap. With the option -g of the compiler every variable has the type lama_value, which the printer
# below shows as the function "string" of Lama does: 42, "abc", [1, 2], {1, 2}, Cons (1, 2),
# <closure 0x401234, 5>. "p/r x" shows the raw word.
#
#   pp e  prints the value of the expression e, a word, the same way: a register ("pp $rax"), a
#         global variable of a program compiled without -g ("pp (long) global_x"), a number
#   pc i  prints the captured value number i (from 0) of the closure of the function in the selected
#         frame; on x86-64 in the innermost frame only (elsewhere, the captured variables have names
#         with -g)

python
import gdb

class LamaValues:
    """Reads Lama values from the memory of the program, as the runtime it is linked with lays them
    out: the header of an object (its length << 3 | its kind) is one word (the legacy runtime) or two
    words (the shared one) below the address of its contents; an S-expression keeps its tag before
    its fields (the legacy runtime) or as its first word (the shared one): the hash of the first 5
    characters of the name of its constructor (the legacy runtime) or the address of the name (the
    shared one)."""

    STRING, ARRAY, SEXP, CLOSURE = 1, 3, 5, 7
    CHARS = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'"
    MAX_DEPTH = 16
    MAX_ELEMENTS = 200

    def __init__(self):
        self.word = gdb.lookup_type("long").sizeof
        # gc_copy, the copying collector, is a function of the legacy runtime only
        try:
            gdb.parse_and_eval("&gc_copy")
            legacy = True
        except gdb.error:
            legacy = False
        self.legacy = legacy
        self.header = self.word if legacy else 2 * self.word
        # the tag and the first field of an S-expression, relative to its address
        self.sexp_tag = -2 * self.word if legacy else 0
        self.sexp_fields = 0 if legacy else self.word
        self.inferior = gdb.selected_inferior()

    def read(self, address):
        data = self.inferior.read_memory(address, self.word).tobytes()
        return int.from_bytes(data, "little", signed=True)

    def heap(self):
        try:
            begin = int(gdb.parse_and_eval("*(unsigned long *) &__gc_heap_begin"))
            end = int(gdb.parse_and_eval("*(unsigned long *) &__gc_heap_end"))
            return begin, end
        except gdb.error:
            return 0, 0

    def de_hash(self, n):
        name = ""
        while n > 0:
            name = self.CHARS[n & 63] + name
            n >>= 6
        return name

    def string(self, address, limit=4096):
        """the C string at the address, at most limit bytes of it; it is read in pieces that do not
        cross a boundary of 64 bytes, so that no piece crosses the end of the memory it is in"""
        text = b""
        while len(text) < limit:
            at = address + len(text)
            chunk = self.inferior.read_memory(at, 64 - at % 64).tobytes()
            if b"\0" in chunk:
                return (text + chunk[:chunk.index(b"\0")]).decode("latin-1")
            text += chunk
        return text.decode("latin-1") + "..."

    def tag(self, v):
        """the name of the constructor of the S-expression v"""
        word = self.read(v + self.sexp_tag) & ((1 << (8 * self.word)) - 1)
        return self.de_hash(word) if self.legacy else self.string(word)

    def show(self, v, depth=0):
        mask = (1 << (8 * self.word)) - 1
        v &= mask
        if v & 1:
            if v >> (8 * self.word - 1):
                v -= 1 << (8 * self.word)
            return str(v >> 1)
        begin, end = self.heap()
        if v % self.word != 0 or not begin <= v - self.header < end:
            return hex(v)
        if depth > self.MAX_DEPTH:
            return "..."
        try:
            header = self.read(v - self.header) & mask
            kind, n = header & 7, header >> 3
            if kind == self.STRING:
                text = self.inferior.read_memory(v, n).tobytes()
                return '"' + text.decode("latin-1") + '"'
            if kind == self.ARRAY:
                return "[" + self.fields(v, n, depth) + "]"
            if kind == self.CLOSURE:
                code = self.read(v) & mask
                rest = self.fields(v + self.word, n - 1, depth)
                return "<closure %s%s>" % (hex(code), ", " + rest if n > 1 else "")
            if kind == self.SEXP:
                tag = self.tag(v)
                fields = v + self.sexp_fields
                if tag == "cons" and n in (0, 2):
                    return self.show_list(v, depth)
                return tag + (" (" + self.fields(fields, n, depth) + ")" if n > 0 else "")
            return "<invalid header %s at %s>" % (hex(header), hex(v))
        except gdb.MemoryError:
            return hex(v)

    def fields(self, address, n, depth):
        shown = [self.show(self.read(address + i * self.word), depth + 1)
                 for i in range(min(n, self.MAX_ELEMENTS))]
        if n > self.MAX_ELEMENTS:
            shown.append("...")
        return ", ".join(shown)

    def cons(self, v):
        """the head and the tail of v if it is a cons cell with two fields, () if it is a cons
        without fields, otherwise None"""
        begin, end = self.heap()
        if v & 1 or v % self.word != 0 or not begin <= v - self.header < end:
            return None
        header = self.read(v - self.header)
        if header & 7 != self.SEXP or header >> 3 not in (0, 2):
            return None
        if self.tag(v) != "cons":
            return None
        if header >> 3 == 0:
            return ()
        return (self.read(v + self.sexp_fields), self.read(v + self.sexp_fields + self.word))

    def show_list(self, v, depth):
        """a list as the runtime prints it: {1, 2, 3}, ending with {} (0) or a cons without fields,
        or {1, 2 | tail} with another tail"""
        items, tail = [], None
        while True:
            cell = self.cons(v)
            if cell is None:
                if v != 1:
                    tail = self.show(v, depth + 1)
                break
            if cell == ():
                break
            if len(items) == self.MAX_ELEMENTS:
                items.append("...")
                break
            items.append(self.show(cell[0], depth + 1))
            v = cell[1] & ((1 << (8 * self.word)) - 1)
        return "{" + ", ".join(items) + (" | " + tail if tail is not None else "") + "}"


class LamaValuePrinter:
    def __init__(self, value):
        self.value = value

    def to_string(self):
        return LamaValues().show(int(self.value))


def lama_lookup(value):
    if value.type.code == gdb.TYPE_CODE_TYPEDEF and value.type.name == "lama_value":
        return LamaValuePrinter(value)
    return None


gdb.pretty_printers.append(lama_lookup)


class PrintLamaValue(gdb.Command):
    """pp e: prints the value of the expression e, a word, as a Lama value."""

    def __init__(self):
        super().__init__("pp", gdb.COMMAND_DATA, gdb.COMPLETE_EXPRESSION)

    def invoke(self, argument, from_tty):
        value = gdb.parse_and_eval(argument)
        print(LamaValues().show(int(value.cast(gdb.lookup_type("long")))))


class PrintCaptured(gdb.Command):
    """pc i: prints the captured value number i of the closure of the function in the selected frame.
The closure is in %r15 on x86-64 (in the innermost frame only), at 4(%ebp) on x86-32."""

    def __init__(self):
        super().__init__("pc", gdb.COMMAND_DATA, gdb.COMPLETE_EXPRESSION)

    def invoke(self, argument, from_tty):
        values = LamaValues()
        frame = gdb.selected_frame()
        i = int(gdb.parse_and_eval(argument))
        if values.word == 8:
            if frame != gdb.newest_frame():
                raise gdb.GdbError("pc: on x86-64 the closure is known in the innermost frame only")
            closure = int(frame.read_register("r15"))
        else:
            closure = values.read(int(frame.read_register("ebp")) + 4)
        closure &= (1 << (8 * values.word)) - 1
        begin, end = values.heap()
        if closure & 1 or not begin <= closure - values.header < end \
           or values.read(closure - values.header) & 7 != values.CLOSURE:
            raise gdb.GdbError("pc: the function has no closure")
        n = (values.read(closure - values.header) & ((1 << (8 * values.word)) - 1)) >> 3
        if not 0 <= i < n - 1:
            raise gdb.GdbError("pc: the closure has %d captured values" % (n - 1))
        print(values.show(values.read(closure + (i + 1) * values.word)))


PrintLamaValue()
PrintCaptured()
end
