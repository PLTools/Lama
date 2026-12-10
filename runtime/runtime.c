/* Runtime library */

# define _GNU_SOURCE 1

#include "runtime.h"
#include "gc.h"

#ifdef LAMA_ENV
// The x86-64 code keeps the stack 16-byte aligned at calls, as the ABI requires, so the frame of the
// function is aligned (__gc_stack_top need not be: the wrappers in printf.S point it just below the
// first word above the arguments on the stack); the x86-32 code keeps it 4-byte aligned only, and the
// runtime for x86-32 is compiled with -mincoming-stack-boundary=2
#  ifdef __x86_64__
#    define ASSERT_STACK_ALIGNED() assert(((uintptr_t)__builtin_frame_address(0) & 0xF) == 0)
#  else
#    define ASSERT_STACK_ALIGNED() (void)0
#  endif
#define PRE_GC()                                                                                   \
  bool flag = __gc_stack_top == 0;                                                                 \
  if (flag) { __gc_stack_top = (uintptr_t)__builtin_frame_address(0); }                            \
  assert(__gc_stack_top != 0);                                                                     \
  ASSERT_STACK_ALIGNED();                                                                          \
  assert(__builtin_frame_address(0) <= (void *)__gc_stack_top);
#define POST_GC()                                                                                  \
  assert(__builtin_frame_address(0) <= (void *)__gc_stack_top);                                    \
  if (flag) { __gc_stack_top = 0; }
#else
#define PRE_GC() (void)0
#define POST_GC() (void)0
#endif

_Noreturn static void vfailure (char *s, va_list args) {
  fprintf(stderr, "*** FAILURE: ");
  vfprintf(stderr, s, args);   // vprintf (char *, va_list) <-> printf (char *, ...)
  exit(255);
}

_Noreturn void failure (char *s, ...) {
  va_list args;

  va_start(args, s);
  vfailure(s, args);
}

#define ASSERT_BOXED(memo, x)                                                                      \
  do                                                                                               \
    if (UNBOXED(x)) failure("boxed value expected in %s\n", memo);                                 \
  while (0)
#define ASSERT_UNBOXED(memo, x)                                                                    \
  do                                                                                               \
    if (!UNBOXED(x)) failure("unboxed value expected in %s\n", memo);                              \
  while (0)
#define ASSERT_STRING(memo, x)                                                                     \
  do                                                                                               \
    if (UNBOXED(x) || !is_valid_heap_pointer((void *)(x))                                          \
        || TAG(TO_DATA(x)->data_header) != STRING_TAG)                                             \
      failure("string value expected in %s\n", memo);                                              \
  while (0)

// assert (n, fmt, ...): called through Lassert in printf.S, which unboxes the variadic arguments, as
// for printf; returns 0
extern intptr_t Bassert (void *f, char *s, ...) {
  if (!UNBOX(f)) {
    va_list args;

    ASSERT_STRING("assert:2", s);
    va_start(args, s);
    vfailure(s, args);
  }

  return BOX(0);
}

// Boxes x - y for compare-like functions. A difference outside the Lama int range
// [-(2^62), 2^62 - 1] saturates to the nearest bound, so the sign is always right.
static inline intptr_t box_diff (intptr_t x, intptr_t y) {
  const intptr_t max = INTPTR_MAX >> 1, min = -max - 1;
  intptr_t       d;

  if (__builtin_sub_overflow(x, y, &d)) d = x < y ? min : max;
  else if (d > max) d = max;
  else if (d < min) d = min;

  return BOX(d);
}

extern void *Bsexp (intptr_t* args, intptr_t bn);
extern intptr_t LtagHash (char *);
static intptr_t compare_tags (const char *a, const char *b);

#define LAMA_STRINGIFY_(x) #x
#define LAMA_STRINGIFY(x) LAMA_STRINGIFY_(x)

// The tag of the lists (see runtime.h): a weak and hidden definition of the symbol cons.tag, as
// each unit of the program that makes or matches a list has; lama_cons_tag is the address of the
// one that the linker keeps, which is also that of the lists of the program
__attribute__((weak, visibility("hidden"))) const char lama_cons_tag[] __asm__(
    LAMA_STRINGIFY(__USER_LABEL_PREFIX__) "cons.tag") = "cons";

void *global_sysargs;

// Gets a raw data_header
extern intptr_t LkindOf (void *p) {
  if (UNBOXED(p)) return UNBOXED_TAG;

  return TAG(TO_DATA(p)->data_header);
}

// Compare s-exprs tags
extern intptr_t LcompareTags (void *p, void *q) {
  data *pd, *qd;

  ASSERT_BOXED("compareTags, 0", p);
  ASSERT_BOXED("compareTags, 1", q);

  pd = TO_DATA(p);
  qd = TO_DATA(q);

  if (TAG(pd->data_header) == SEXP_TAG && TAG(qd->data_header) == SEXP_TAG) {
    return BOX(compare_tags(TO_SEXP(p)->tag, TO_SEXP(q)->tag));
  } else {
    failure("not a sexpr in compareTags: %" PRIuPTR ", %" PRIuPTR "\n",
            TAG(pd->data_header),
            TAG(qd->data_header));
  }
}

// Functional synonym for built-in operator ":";
void *Ls__Infix_58 (void** args) {
  void *res;

  PRE_GC();

  intptr_t bsexp_args[] = {(intptr_t)args[0], (intptr_t)args[1], (intptr_t)lama_cons_tag};
  res = Bsexp(bsexp_args, BOX(3));

  POST_GC();

  return res;
}

// Functional synonym for built-in operator "!!";
intptr_t Ls__Infix_3333 (void *p, void *q) {
  ASSERT_UNBOXED("captured !!:1", p);
  ASSERT_UNBOXED("captured !!:2", q);

  return BOX(UNBOX(p) || UNBOX(q));
}

// Functional synonym for built-in operator "&&";
intptr_t Ls__Infix_3838 (void *p, void *q) {
  ASSERT_UNBOXED("captured &&:1", p);
  ASSERT_UNBOXED("captured &&:2", q);

  return BOX(UNBOX(p) && UNBOX(q));
}

// Functional synonym for built-in operator "==";
intptr_t Ls__Infix_6161 (void *p, void *q) { return BOX(p == q); }

// Functional synonym for built-in operator "!=";
intptr_t Ls__Infix_3361 (void *p, void *q) {
  ASSERT_UNBOXED("captured !=:1", p);
  ASSERT_UNBOXED("captured !=:2", q);

  return BOX(UNBOX(p) != UNBOX(q));
}

// Functional synonym for built-in operator "<=";
intptr_t Ls__Infix_6061 (void *p, void *q) {
  ASSERT_UNBOXED("captured <=:1", p);
  ASSERT_UNBOXED("captured <=:2", q);

  return BOX(UNBOX(p) <= UNBOX(q));
}

// Functional synonym for built-in operator "<";
intptr_t Ls__Infix_60 (void *p, void *q) {
  ASSERT_UNBOXED("captured <:1", p);
  ASSERT_UNBOXED("captured <:2", q);

  return BOX(UNBOX(p) < UNBOX(q));
}

// Functional synonym for built-in operator ">=";
intptr_t Ls__Infix_6261 (void *p, void *q) {
  ASSERT_UNBOXED("captured >=:1", p);
  ASSERT_UNBOXED("captured >=:2", q);

  return BOX(UNBOX(p) >= UNBOX(q));
}

// Functional synonym for built-in operator ">";
intptr_t Ls__Infix_62 (void *p, void *q) {
  ASSERT_UNBOXED("captured >:1", p);
  ASSERT_UNBOXED("captured >:2", q);

  return BOX(UNBOX(p) > UNBOX(q));
}

// The arithmetic on integers wraps around (see "Implementation-dependent Limitations" in the
// specification). An overflow of a signed C integer is undefined behaviour, so "+", "-" and "*"
// compute on unsigned words, which wrap around modulo 2^WORD_SIZE, and BOX keeps the low bits of the
// result, as the native code does: the result is the same as that of the signed operation, taken
// modulo 2^(WORD_SIZE - 1). "/" and "%" need not: their operands have WORD_SIZE - 1 bits, so the
// quotient fits into a word
#define UNBOX_UNSIGNED(x) ((uintptr_t)UNBOX(x))

// Functional synonym for built-in operator "+";
intptr_t Ls__Infix_43 (void *p, void *q) {
  ASSERT_UNBOXED("captured +:1", p);
  ASSERT_UNBOXED("captured +:2", q);

  return BOX(UNBOX_UNSIGNED(p) + UNBOX_UNSIGNED(q));
}

// Functional synonym for built-in operator "-";
intptr_t Ls__Infix_45 (void *p, void *q) {
  if (UNBOXED(p)) {
    ASSERT_UNBOXED("captured -:2", q);
    return BOX(UNBOX_UNSIGNED(p) - UNBOX_UNSIGNED(q));
  }

  // the difference of two pointers into different objects is undefined in C, that of two addresses
  // is not
  ASSERT_BOXED("captured -:2", q);
  return BOX((uintptr_t)p - (uintptr_t)q);
}

// Functional synonym for built-in operator "*";
intptr_t Ls__Infix_42 (void *p, void *q) {
  ASSERT_UNBOXED("captured *:1", p);
  ASSERT_UNBOXED("captured *:2", q);

  return BOX(UNBOX_UNSIGNED(p) * UNBOX_UNSIGNED(q));
}

// Functional synonym for built-in operator "/";
intptr_t Ls__Infix_47 (void *p, void *q) {
  ASSERT_UNBOXED("captured /:1", p);
  ASSERT_UNBOXED("captured /:2", q);

  if (UNBOX(q) == 0) failure("division by zero\n");

  return BOX(UNBOX(p) / UNBOX(q));
}

// Functional synonym for built-in operator "%";
intptr_t Ls__Infix_37 (void *p, void *q) {
  ASSERT_UNBOXED("captured %:1", p);
  ASSERT_UNBOXED("captured %:2", q);

  if (UNBOX(q) == 0) failure("division by zero\n");

  return BOX(UNBOX(p) % UNBOX(q));
}

extern intptr_t Llength (void *p) {
  ASSERT_BOXED(".length", p);
  return BOX(LEN(TO_DATA(p)->data_header));
}

// The characters of the names of the tags, those of the identifiers of Lama, in the order in which
// compare orders the names of the same length (see compare_tags)
static const char tag_chars[] = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'";

static uintptr_t tag_name_hash (const char *name, size_t n);

// The tags that lama_tag has given, in an open-addressing hash table of a size that is a power of
// 2, at most half full
static const char **tag_table;
static size_t       tag_table_size, tag_table_count;

// the slot of the tag with the name in the table, or the empty slot where it is to go
static size_t tag_table_slot (const char **table, size_t size, const char *name) {
  size_t i = (size_t)tag_name_hash(name, strlen(name)) & (size - 1);

  while (table[i] != NULL && strcmp(table[i], name) != 0) i = (i + 1) & (size - 1);
  return i;
}

static void tag_table_resize (size_t size) {
  const char **table = (const char **)calloc(size, sizeof(const char *));

  if (table == NULL) failure("tags: out of memory\n");
  for (size_t i = 0; i < tag_table_size; i++)
    if (tag_table[i] != NULL) table[tag_table_slot(table, size, tag_table[i])] = tag_table[i];
  free(tag_table);
  tag_table      = table;
  tag_table_size = size;
}

const char *lama_tag (const char *name) {
  if (tag_table == NULL) {
    tag_table_resize(64);
    tag_table[tag_table_slot(tag_table, tag_table_size, lama_cons_tag)] = lama_cons_tag;
    tag_table_count = 1;
  }

  size_t i = tag_table_slot(tag_table, tag_table_size, name);

  if (tag_table[i] == NULL) {
    char *tag = strdup(name);

    if (tag == NULL) failure("tags: out of memory\n");
    tag_table[i] = tag;
    if (2 * ++tag_table_count > tag_table_size) tag_table_resize(2 * tag_table_size);
    return tag;
  }
  return tag_table[i];
}

bool lama_tag_valid (const char *name) {
  for (; *name; name++)
    if (strchr(tag_chars, *name) == NULL) return false;
  return true;
}

// the place of the character c in tag_chars; another character comes after them, by its code
static intptr_t tag_char_rank (char c) {
  const char *p = c ? strchr(tag_chars, c) : NULL;

  return p ? p - tag_chars : (intptr_t)(sizeof(tag_chars) - 1) + (unsigned char)c;
}

// The order of the tags a and b, which compare and compareTags give: 0 for the same tag; otherwise
// the shorter name comes first, and of two names of the same length the one with the lesser
// character at the first place where they differ, in the order of tag_chars. The result is the
// difference of the lengths or of the places of the characters. The interpreters order the tags
// so too (Value.compare_tags in src/Language.ml). Two tags are equal only at the same address: two
// strings with the same name, which the program does not have, would be ordered by their addresses
static intptr_t compare_tags (const char *a, const char *b) {
  if (a == b) return 0;

  size_t la = strlen(a), lb = strlen(b), i;

  if (la != lb) return (intptr_t)la - (intptr_t)lb;
  for (i = 0; i < la && a[i] == b[i]; i++)
    ;
  if (i == la) return a < b ? -1 : 1;
  return tag_char_rank(a[i]) - tag_char_rank(b[i]);
}

// tagHash (s): the hash of the name s of a tag, of all its bytes, which hash takes into that of an
// S-expression with this tag (here in 22 bits, as hash gives its result)
extern intptr_t LtagHash (char *s) {
  ASSERT_STRING("tagHash", s);

  return BOX(0x3fffff & tag_name_hash(s, LEN(TO_DATA(s)->data_header)));
}

typedef struct {
  char *contents;
  intptr_t ptr;
  intptr_t len;
} StringBuf;

static StringBuf stringBuf;

#define STRINGBUF_INIT 128

static void createStringBuf () {
  stringBuf.contents = (char *)malloc(STRINGBUF_INIT);
  if (stringBuf.contents == NULL) failure("string buffer: out of memory\n");
  stringBuf.contents[0] = 0;
  stringBuf.ptr         = 0;
  stringBuf.len         = STRINGBUF_INIT;
}

static void deleteStringBuf () { free(stringBuf.contents); }

// makes room for n more characters and the terminating '\0'
static void reserveStringBuf (size_t n) {
  if ((size_t)(stringBuf.len - stringBuf.ptr) > n) return;

  size_t len      = MAX((size_t)stringBuf.len * 2, (size_t)stringBuf.ptr + n + 1);
  char  *contents = (char *)realloc(stringBuf.contents, len);

  if (contents == NULL) failure("string buffer: out of memory\n");
  stringBuf.contents = contents;
  stringBuf.len      = (intptr_t)len;
}

// appends n characters of s, which may contain '\0'
static void appendStringBuf (const char *s, size_t n) {
  reserveStringBuf(n);
  memcpy(stringBuf.contents + stringBuf.ptr, s, n);
  stringBuf.ptr += n;
  stringBuf.contents[stringBuf.ptr] = 0;
}

static void vprintStringBuf (char *fmt, va_list args) {
  va_list vsnargs;

  va_copy(vsnargs, args);
  int written =
      vsnprintf(stringBuf.contents + stringBuf.ptr, stringBuf.len - stringBuf.ptr, fmt, vsnargs);
  va_end(vsnargs);

  if (written < 0) failure("string buffer: %s\n", strerror(errno));

  if (written >= stringBuf.len - stringBuf.ptr) {
    // the output did not fit: format it once more into a buffer of the exact size
    reserveStringBuf((size_t)written);
    va_copy(vsnargs, args);
    vsnprintf(stringBuf.contents + stringBuf.ptr, stringBuf.len - stringBuf.ptr, fmt, vsnargs);
    va_end(vsnargs);
  }

  stringBuf.ptr += written;
}

// the contents of the string buffer as a Lama string; the caller runs between PRE_GC and POST_GC
static void *stringBufToLama (void) {
  data *r = (data *)alloc_string((uintptr_t)stringBuf.ptr);
  memcpy(r->contents, stringBuf.contents, (size_t)stringBuf.ptr);
  return r->contents;
}

static void printStringBuf (char *fmt, ...) __attribute__((format(printf, 1, 2)));

static void printStringBuf (char *fmt, ...) {
  va_list args;

  va_start(args, fmt);
  vprintStringBuf(fmt, args);
  va_end(args);
}

// the number of fields of p if p is an S-expression tagged "cons", -1 otherwise
static intptr_t cons_fields (void *p) {
  if (UNBOXED(p) || !is_valid_heap_pointer(p)) return -1;

  sexp *s = TO_SEXP(p);

  if (TAG(s->data_header) != SEXP_TAG || s->tag != lama_cons_tag) return -1;

  return (intptr_t)LEN(s->data_header);
}

static void *cons_head (void *p) { return (void *)((intptr_t *)TO_SEXP(p)->contents)[0]; }

static void *cons_tail (void *p) { return (void *)((intptr_t *)TO_SEXP(p)->contents)[1]; }

// cons cells with two fields ending with {} or with a cons without fields
static bool is_proper_list (void *p) {
  for (;;) {
    if (p == (void *)BOX(0)) return true;

    intptr_t n = cons_fields(p);

    if (n == 0) return true;
    if (n != 2) return false;
    p = cons_tail(p);
  }
}

// The closing brackets that printValue owes: a stack, in a local buffer while it is short
typedef struct {
  char  *contents;
  size_t len, cap;
  char   local[32];
} Closers;

static void pushCloser (Closers *c, char closer) {
  if (c->len == c->cap) {
    size_t cap      = 2 * c->cap;
    char  *contents = c->contents == c->local ? malloc(cap) : realloc(c->contents, cap);

    if (contents == NULL) failure("string buffer: out of memory\n");
    if (c->contents == c->local) memcpy(contents, c->local, c->len);
    c->contents = contents;
    c->cap      = cap;
  }
  c->contents[c->len++] = closer;
}

// The last field of an aggregate is printed in the loop, not by a recursive call, so that long
// chains such as Cons (1, Cons (2, ...)) do not overflow the C stack; the brackets that close the
// aggregates entered this way are printed at the end.
static void printValue (void *p) {
  Closers   closers;
  data     *a;
  uintptr_t i, n;

  closers.contents = closers.local;
  closers.len      = 0;
  closers.cap      = sizeof(closers.local);

  for (;;) {
    if (UNBOXED(p)) {
      printStringBuf("%" PRIdPTR, UNBOX(p));
      break;
    }

    if (!is_valid_heap_pointer(p)) {
      printStringBuf("0x%" PRIxPTR, (uintptr_t)p);
      break;
    }

    a = TO_DATA(p);
    n = LEN(a->data_header);

    // the fields of a closure, an array or an S-expression; the last one is printed in the loop
    intptr_t *fields;
    char      closer;

    switch (TAG(a->data_header)) {
      case STRING_TAG:
        appendStringBuf("\"", 1);
        appendStringBuf(a->contents, n);
        appendStringBuf("\"", 1);
        fields = NULL;
        break;

      case CLOSURE_TAG:
        // the first field is the code address
        printStringBuf("<closure 0x%" PRIxPTR, (uintptr_t)((intptr_t *)a->contents)[0]);
        if (n > 1) printStringBuf(", ");
        else printStringBuf(">");
        fields = n > 1 ? (intptr_t *)a->contents : NULL;
        i      = 1;
        closer = '>';
        break;

      case ARRAY_TAG:
        printStringBuf("[");
        if (n == 0) printStringBuf("]");
        fields = n > 0 ? (intptr_t *)a->contents : NULL;
        i      = 0;
        closer = ']';
        break;

      case SEXP_TAG: {
        // a list; a tail that is not a list is printed after '|': {1, 2 | 3}
        intptr_t cn = cons_fields(p);
        fields      = NULL;
        if (cn == 0 || cn == 2) {
          printStringBuf("{");
          for (void *cell = p; cn == 2;) {
            printValue(cons_head(cell));
            void    *tail = cons_tail(cell);
            intptr_t tn   = tail == (void *)BOX(0) ? 0 : cons_fields(tail);
            if (tn == 0) break;
            if (tn == 2) {
              printStringBuf(", ");
              cell = tail;
            } else {
              // the tail, the last field of the cell, is printed in the loop
              printStringBuf(" | ");
              fields = (intptr_t *)TO_SEXP(cell)->contents;
              n      = 2;
              i      = 1;
              closer = '}';
              break;
            }
          }
          if (fields == NULL) printStringBuf("}");
        } else {
          appendStringBuf(TO_SEXP(p)->tag, strlen(TO_SEXP(p)->tag));
          if (n) {
            printStringBuf(" (");
            fields = (intptr_t *)TO_SEXP(p)->contents;
            i      = 0;
            closer = ')';
          }
        }
      } break;

      default:
        printStringBuf("*** invalid data_header: 0x%" PRIxPTR " ***", TAG(a->data_header));
        fields = NULL;
    }

    if (fields == NULL) break;

    for (; i < n - 1; i++) {
      printValue((void *)fields[i]);
      printStringBuf(", ");
    }
    pushCloser(&closers, closer);
    p = (void *)fields[n - 1];
  }

  while (closers.len) appendStringBuf(&closers.contents[--closers.len], 1);
  if (closers.contents != closers.local) free(closers.contents);
}

static void stringcat (void *p) {
  data *a;

  if (UNBOXED(p))
    ;
  else {
    a = TO_DATA(p);

    switch (TAG(a->data_header)) {
      case STRING_TAG: appendStringBuf(a->contents, LEN(a->data_header)); break;

      case SEXP_TAG: {
        if (is_proper_list(p)) {
          for (void *cell = p; cons_fields(cell) == 2; cell = cons_tail(cell)) {
            stringcat(cons_head(cell));
          }
        } else printStringBuf("*** non-list data_header: %s ***", TO_SEXP(p)->tag);
      } break;

      default: printStringBuf("*** invalid data_header: 0x%" PRIxPTR " ***", TAG(a->data_header));
    }
  }
}

extern intptr_t Luppercase (void *v) {
  ASSERT_UNBOXED("Luppercase:1", v);
  return BOX(toupper((int)UNBOX(v)));
}

extern intptr_t Llowercase (void *v) {
  ASSERT_UNBOXED("Llowercase:1", v);
  return BOX(tolower((int)UNBOX(v)));
}

extern intptr_t LmatchSubString (char *subj, char *patt, intptr_t pos) {
  data *p = TO_DATA(patt), *s = TO_DATA(subj);
  intptr_t n;

  ASSERT_STRING("matchSubString:1", subj);
  ASSERT_STRING("matchSubString:2", patt);
  ASSERT_UNBOXED("matchSubString:3", pos);

  if (UNBOX(pos) < 0 || (uintptr_t)UNBOX(pos) > LEN(s->data_header))
    failure("matchSubString: position out of bounds (position=%" PRIdPTR ", subject length=%" PRIuPTR
            ")\n",
            UNBOX(pos),
            LEN(s->data_header));

#ifdef DEBUG_PRINT
  printf("substring: %s, pattern: %s\n", subj + UNBOX(pos), patt);
#endif

  n = LEN(p->data_header);

  if (n + UNBOX(pos) > (intptr_t)LEN(s->data_header)) return BOX(0);

  return BOX(memcmp(subj + UNBOX(pos), patt, n) == 0);
}

extern void *Lsubstring (intptr_t* args /*void *subj, intptr_t p, intptr_t l*/) {
  data *d  = TO_DATA(args[0]);
  intptr_t pp = UNBOX(args[1]), ll = UNBOX(args[2]);

  ASSERT_STRING("substring:1", args[0]);
  ASSERT_UNBOXED("substring:2", args[1]);
  ASSERT_UNBOXED("substring:3", args[2]);

  if (pp >= 0 && ll >= 0 && pp + ll <= (intptr_t)LEN(d->data_header)) {
    data *r;

    PRE_GC();

    push_extra_root((void**)&args[0]);
    r = (data *)alloc_string(ll);
    pop_extra_root((void**)&args[0]);

    char *r_contents = r->contents;
    memcpy(r_contents, (char *)args[0] + pp, ll);
    r_contents[ll] = 0;

    POST_GC();

    return r->contents;
  }

  failure("substring: index out of bounds (position=%" PRIdPTR ", length=%" PRIdPTR
          ", subject length=%" PRIuPTR ")\n",
          pp,
          ll,
          LEN(d->data_header));
}

// Whether the regular expression r means the same when anchored as ^(r): it has no back-reference,
// which the extra group would renumber, and no ')' without a '(', which glibc takes literally
static bool can_anchor (const char *r) {
  intptr_t depth = 0;

  if (*r == 0) return false;

  while (*r) {
    switch (*r++) {
      case '\\':
        if (*r == 0 || isdigit((unsigned char)*r)) return false;
        r++;
        break;

      case '[':
        // a bracket expression: ']' right after '[' or "[^" is a member; "[:", "[." and "[=" open
        // an item that ends with ":]", ".]" and "=]"; a backslash is a member
        if (*r == '^') r++;
        if (*r == ']') r++;
        while (*r != ']') {
          if (*r == 0) return false;
          if (r[0] == '[' && (r[1] == ':' || r[1] == '.' || r[1] == '=')) {
            char end = r[1];

            for (r += 2; !(r[0] == end && r[1] == ']'); r++)
              if (*r == 0) return false;
            r += 2;
          } else r++;
        }
        r++;
        break;

      case '(': depth++; break;

      case ')':
        if (depth == 0) return false;
        depth--;
        break;
    }
  }

  return depth == 0;
}

// regexpMatch accepts a match at the given position only. A pattern that is not anchored would make
// regexec search the whole rest of the subject for the leftmost match, and the lexers that match at
// each position in turn quadratic. So the pattern is compiled as ^(r), which has the same match at
// the position (the longest one), unless that would change its meaning.
extern regex_t *Lregexp (char *regexp) {
  ASSERT_STRING("regexp", regexp);

  regex_t *regexp_compiled = (regex_t *)malloc(sizeof(regex_t));

  if (regexp_compiled == NULL) failure("regexp: out of memory\n");

  if (can_anchor(regexp)) {
    size_t n        = strlen(regexp);
    char  *anchored = (char *)malloc(n + 4);

    if (anchored == NULL) failure("regexp: out of memory\n");

    memcpy(anchored, "^(", 2);
    memcpy(anchored + 2, regexp, n);
    memcpy(anchored + 2 + n, ")", 2);

    memset(regexp_compiled, 0, sizeof(regex_t));
    int res = regcomp(regexp_compiled, anchored, REG_EXTENDED);
    free(anchored);

    if (res == 0) return regexp_compiled;
  }

  // the pattern as it is: its error, if any, is reported
  memset(regexp_compiled, 0, sizeof(regex_t));

  int res = regcomp(regexp_compiled, regexp, REG_EXTENDED);

  if (res != 0) {
      char buf[100];
      regerror(res, regexp_compiled, buf, 100);
      failure("%s", buf);
  }

  return regexp_compiled;
}

extern intptr_t LregexpMatch (regex_t *b, char *s, intptr_t pos) {
  regmatch_t match;

  ASSERT_BOXED("regexpMatch:1", b);
  ASSERT_STRING("regexpMatch:2", s);
  ASSERT_UNBOXED("regexpMatch:3", pos);

  if (UNBOX(pos) < 0 || (uintptr_t)UNBOX(pos) > LEN(TO_DATA(s)->data_header))
    failure("regexpMatch: position out of bounds (position=%" PRIdPTR ", subject length=%" PRIuPTR
            ")\n",
            UNBOX(pos),
            LEN(TO_DATA(s)->data_header));

  int flags = 0;

#ifdef REG_STARTEND
  // the subject ends where the string does: regexec does not need to look for its end, which would
  // take time proportional to the rest of the subject
  uintptr_t rest = LEN(TO_DATA(s)->data_header) - (uintptr_t)UNBOX(pos);

  match.rm_so = 0;
  match.rm_eo = (regoff_t)rest;
  if ((uintptr_t)match.rm_eo == rest) flags = REG_STARTEND;
#endif

  int res = regexec(b, s + UNBOX(pos), (size_t) 1, &match, flags);

  if (res == 0 && match.rm_so == 0) {
      return BOX(match.rm_eo);
  } else {
      return BOX(-1);
  }
}

extern void *Bstring (intptr_t* args);

void *Lclone (intptr_t* args /*void *p*/) {
  data *obj;
  void *res;
  if (UNBOXED(args[0])) return (void*)args[0];

  PRE_GC();

  data *a = TO_DATA(args[0]);
  intptr_t t = TAG(a->data_header), l = LEN(a->data_header);

  push_extra_root((void**)&args[0]);
  switch (t) {
    case STRING_TAG:
      obj = (data *)alloc_string(l);
      memcpy(obj->contents, TO_DATA(args[0])->contents, string_size(l) - DATA_HEADER_SZ);
      res = (void *)obj->contents;
      break;

    case ARRAY_TAG:
      obj = (data *)alloc_array(l);
      memcpy(obj->contents, TO_DATA(args[0])->contents, array_size(l) - DATA_HEADER_SZ);
      res = (void *)obj->contents;
      break;
    case CLOSURE_TAG:
      obj = (data *)alloc_closure(l);
      memcpy(obj->contents, TO_DATA(args[0])->contents, closure_size(l) - DATA_HEADER_SZ);
      res = (void *)(obj->contents);
      break;

    case SEXP_TAG:
      obj = (data *)alloc_sexp(l);
      memcpy(obj->contents, TO_DATA(args[0])->contents, sexp_size(l) - DATA_HEADER_SZ);
      res = (void *)obj->contents;
      break;

    default: failure("invalid data_header %" PRIdPTR " in clone *****\n", t);
  }
  pop_extra_root((void**)&args[0]);

  POST_GC();
  return res;
}

#define HASH_DEPTH 3
// One step of hashing, as in FNV-1a, but a word at a time: the multiplication spreads the bits of x
// upwards, and hash_finish brings the upper bits down into the ones that the result keeps
#if UINTPTR_MAX > 0xFFFFFFFFu
#  define HASH_PRIME ((uintptr_t)0x100000001b3u)
#else
#  define HASH_PRIME ((uintptr_t)0x01000193u)
#endif
#define HASH_APPEND(acc, x) ((((uintptr_t)(acc)) ^ (uintptr_t)(x)) * HASH_PRIME)

// The finalizer of MurmurHash3: every bit of h affects every bit of the result
static inline uintptr_t hash_finish (uintptr_t h) {
#if UINTPTR_MAX > 0xFFFFFFFFu
  h ^= h >> 33;
  h *= (uintptr_t)0xff51afd7ed558ccdu;
  h ^= h >> 33;
  h *= (uintptr_t)0xc4ceb9fe1a85ec53u;
  h ^= h >> 33;
#else
  h ^= h >> 16;
  h *= (uintptr_t)0x85ebca6bu;
  h ^= h >> 13;
  h *= (uintptr_t)0xc2b2ae35u;
  h ^= h >> 16;
#endif
  return h;
}

// The hash of the name of a tag, of its n bytes, appended one at a time, and finished: it depends
// on the name only, not on the address of the tag, which may differ from one run of the program to
// another
static uintptr_t tag_name_hash (const char *name, size_t n) {
  uintptr_t h = 0;

  for (size_t i = 0; i < n; i++) h = HASH_APPEND(h, (unsigned char)name[i]);
  return hash_finish(h);
}

static intptr_t inner_hash (intptr_t depth, uintptr_t acc, void *p) {
  if (depth > HASH_DEPTH) return acc;

  if (UNBOXED(p)) return HASH_APPEND(acc, UNBOX(p));
  else if (is_valid_heap_pointer(p)) {
    data *a = TO_DATA(p);
    intptr_t t = TAG(a->data_header), l = LEN(a->data_header), i;

    acc = HASH_APPEND(acc, t);
    acc = HASH_APPEND(acc, l);

    switch (t) {
      case STRING_TAG: {
        char *p = a->contents;

        for (i = 0; i < l; i++) {
          intptr_t n = (intptr_t)*p++;
          acc   = HASH_APPEND(acc, n);
        }

        return (intptr_t)acc;
      }

      case CLOSURE_TAG:
        acc = HASH_APPEND(acc, ((void **)a->contents)[0]);
        i   = 1;
        break;

      case ARRAY_TAG: i = 0; break;

      case SEXP_TAG: {
        // the name of the tag, not its address, which may change from one run to another
        const char *ta = TO_SEXP(p)->tag;
        acc            = HASH_APPEND(acc, tag_name_hash(ta, strlen(ta)));
        i              = 1;
        ++l;
        break;
      }

      default: failure("invalid data_header %" PRIdPTR " in hash *****\n", t);
    }

    for (; i < l; i++) acc = inner_hash(depth + 1, acc, ((void **)a->contents)[i]);

    return (intptr_t)acc;
  } else return HASH_APPEND(acc, p);
}

// The integers of Lama on this platform: a value is boxed in a word with one bit less
#define LAMA_INT_MAX (INTPTR_MAX >> 1)
#define LAMA_INT_MIN (-LAMA_INT_MAX - 1)

// Parses a decimal integer as scanf's "%d" does: blanks, an optional sign, digits. Returns 0 if there
// are no digits, -1 if the number is outside the range of the integers of Lama, 1 otherwise, with the
// number in *n; *num and *len delimit the sign and the digits
static int parse_lama_int (const char *s, intptr_t *n, const char **num, int *len) {
  const char *p = s;
  bool        neg, over = false;
  uintmax_t   m = 0, limit;

  while (isspace((unsigned char)*p)) p++;
  *num  = p;
  neg   = *p == '-';
  limit = neg ? (uintmax_t)LAMA_INT_MAX + 1 : (uintmax_t)LAMA_INT_MAX;
  if (*p == '-' || *p == '+') p++;
  if (!isdigit((unsigned char)*p)) return 0;
  for (; isdigit((unsigned char)*p); p++) {
    unsigned d = (unsigned)(*p - '0');
    if (m > (limit - d) / 10) over = true;
    else m = m * 10 + d;
  }
  *len = (int)(p - *num);
  if (over) return -1;
  *n = neg ? -(intptr_t)(m - 1) - 1 : (intptr_t)m;
  return 1;
}

// 0 for a string that does not start with a number
extern void *LstringInt (char *b) {
  intptr_t    n = 0;
  const char *num;
  int         len;

  ASSERT_STRING("stringInt", b);

  switch (parse_lama_int(b, &n, &num, &len)) {
    case 0: return (void *)BOX(0);
    case -1: failure("stringInt: integer %.*s is out of range\n", len, num);
    default: return (void *)BOX(n);
  }
}

extern intptr_t Lhash (void *p) { return BOX(0x3fffff & hash_finish((uintptr_t)inner_hash(0, 0, p))); }

extern intptr_t LflatCompare (void *p, void *q) {
  if (UNBOXED(p)) {
    if (UNBOXED(q)) { return box_diff(UNBOX(p), UNBOX(q)); }
    return -1;
  } else if (!UNBOXED(q)) {
    return box_diff((intptr_t)p, (intptr_t)q);
  } else return BOX(1);
}

// Compares strings a and b of lengths la and lb, which may contain '\0', as strcmp compares strings
// without it: the result is the difference of the first different bytes, the shorter string being
// followed by a '\0'; but a string is greater than its proper prefix even if a '\0' follows it.
static intptr_t compare_strings (const char *a, uintptr_t la, const char *b, uintptr_t lb) {
  uintptr_t n = MIN(la, lb), i;

  for (i = 0; i < n; i++)
    if (a[i] != b[i]) return (intptr_t)(unsigned char)a[i] - (intptr_t)(unsigned char)b[i];

  if (la == lb) return 0;
  if (la < lb) return b[la] ? -(intptr_t)(unsigned char)b[la] : -1;
  return a[lb] ? (intptr_t)(unsigned char)a[lb] : 1;
}

// The last fields of two aggregates are compared in the loop, not by a recursive call: long chains,
// such as lists, do not overflow the C stack.
extern intptr_t Lcompare (void *p, void *q) {
#define COMPARE_AND_RETURN(x, y)                                                                   \
  do                                                                                               \
    if (x != y) return box_diff((intptr_t)(x), (intptr_t)(y));                                     \
  while (0)

  for (;;) {
    if (p == q) return BOX(0);

    if (UNBOXED(p)) {
      if (UNBOXED(q)) return box_diff(UNBOX(p), UNBOX(q));
      else return BOX(-1);
    } else if (UNBOXED(q)) return BOX(1);

    if (!is_valid_heap_pointer(p)) {
      if (is_valid_heap_pointer(q)) return BOX(1);
      else return box_diff((intptr_t)p, (intptr_t)q);
    } else if (!is_valid_heap_pointer(q)) return BOX(-1);

    data *a = TO_DATA(p), *b = TO_DATA(q);
    intptr_t ta = TAG(a->data_header), tb = TAG(b->data_header);
    intptr_t la = LEN(a->data_header), lb = LEN(b->data_header);
    intptr_t i;
    intptr_t shift = 0;

    COMPARE_AND_RETURN(ta, tb);

    switch (ta) {
      case STRING_TAG: return BOX(compare_strings(a->contents, la, b->contents, lb));

      case CLOSURE_TAG:
        COMPARE_AND_RETURN(((void **)a->contents)[0], ((void **)b->contents)[0]);
        COMPARE_AND_RETURN(la, lb);
        i = 1;
        break;

      case ARRAY_TAG:
        COMPARE_AND_RETURN(la, lb);
        i = 0;
        break;

      case SEXP_TAG: {
        const char *tag_a = TO_SEXP(p)->tag, *tag_b = TO_SEXP(q)->tag;
        // the names are compared only for different tags: the same tag costs one comparison
        if (tag_a != tag_b) return BOX(compare_tags(tag_a, tag_b));
        COMPARE_AND_RETURN(la, lb);
        i     = 0;
        shift = 1;
        break;
      }

      default: failure("invalid data_header %" PRIdPTR " in compare *****\n", ta);
    }

    if (i >= la) return BOX(0);

    for (; i < la - 1; i++) {
      intptr_t c = Lcompare(((void **)a->contents)[i + shift], ((void **)b->contents)[i + shift]);
      if (c != BOX(0)) return c;
    }

    p = ((void **)a->contents)[la - 1 + shift];
    q = ((void **)b->contents)[la - 1 + shift];
  }
#undef COMPARE_AND_RETURN
}

// The comparison of the built-in operator "=" (x = y if Bcompare (x, y) is 0), which the compiler
// calls by this name: a function of the program may be named compare and have the label Lcompare
extern intptr_t Bcompare (void *p, void *q) { return Lcompare(p, q); }

extern void *Belem (void *p, intptr_t i) {
  data *a;

  if (UNBOXED(p)) { ASSERT_BOXED(".elem:1", p); }
  ASSERT_UNBOXED(".elem:2", i);

  a = TO_DATA(p);
  i = UNBOX(i);

  if ((uintptr_t)i >= LEN(a->data_header))
    failure("index %" PRIdPTR " out of bounds [0, %" PRIuPTR ")\n", i, LEN(a->data_header));

  switch (TAG(a->data_header)) {
    case STRING_TAG: return (void *)BOX((unsigned char)a->contents[i]);
    case SEXP_TAG: return (void *)((intptr_t *)((sexp *)a)->contents)[i];
    default: return (void *)((intptr_t *)a->contents)[i];
  }
}

extern void *LmakeArray (intptr_t length) {
  data *r;
  intptr_t n, *p;

  ASSERT_UNBOXED("makeArray:1", length);

  PRE_GC();

  n = UNBOX(length);
  if (n < 0) failure("makeArray: negative length %" PRIdPTR "\n", n);
  r = (data *)alloc_array(n);

  p = (intptr_t *)r->contents;
  while (n--) *p++ = BOX(0);

  POST_GC();

  return r->contents;
}

extern void *LmakeString (intptr_t length) {
  intptr_t n = UNBOX(length);
  data *r;

  ASSERT_UNBOXED("makeString", length);

  if (n < 0) failure("makeString: negative length %" PRIdPTR "\n", n);

  PRE_GC();

  r = (data *)alloc_string(n);
  memset(r->contents, 0, n);

  POST_GC();

  return r->contents;
}

extern void *Bstring (intptr_t* args/*void *p*/) {
  size_t n = strlen((char*)args[0]);
  void  *s;

  PRE_GC();

  push_extra_root((void**)&args[0]);
  s = ((data *)alloc_string(n))->contents;
  pop_extra_root((void**)&args[0]);
  memcpy(s, (char *)args[0], n);

  POST_GC();

  return s;
}

extern void *Lstringcat (intptr_t *args /* void* p */) {
  void *s;

  PRE_GC();

  createStringBuf();
  stringcat((void*)args[0]);

  s = stringBufToLama();

  deleteStringBuf();

  POST_GC();

  return s;
}

extern void *Lstring (intptr_t* args /* void *p */) {
  void *s;

  PRE_GC();

  createStringBuf();
  printValue((void*)args[0]);

  s = stringBufToLama();

  deleteStringBuf();

  POST_GC();

  return s;
}

// Registers args[0 .. n) as extra roots unless they lie on the stack that the collector scans
// (arguments passed by Lama code and by the VM do); returns whether they were registered.
static bool push_roots (intptr_t *args, intptr_t n) {
  if (n <= 0 || gc_stack_contains(args, args + n)) return false;
  for (intptr_t i = 0; i < n; i++) push_extra_root((void **)&args[i]);
  return true;
}

static void pop_roots (bool pushed, intptr_t *args, intptr_t n) {
  if (!pushed) return;
  for (intptr_t i = n - 1; i >= 0; --i) pop_extra_root((void **)&args[i]);
}

extern void *Bclosure (intptr_t* args, intptr_t bn) {
  data         *r;
  intptr_t       n = UNBOX(bn);

  PRE_GC();

  bool rooted = push_roots(args + 1, n);

  r = (data *)alloc_closure(n + 1);
  ((void **)r->contents)[0] = (void*) args[0];

  for (intptr_t i = 0; i < n; i++) {
    ((intptr_t *)r->contents)[i + 1] = args[i + 1];
  }

  pop_roots(rooted, args + 1, n);

  POST_GC();

  return r->contents;
}

extern void *Barray (intptr_t* args, intptr_t bn) {
  data   *r;
  intptr_t n = UNBOX(bn);
  
  PRE_GC();

  bool rooted = push_roots(args, n);

  r = (data *)alloc_array(n);

  for (intptr_t i = 0; i < n; i++) {
    ((intptr_t *)r->contents)[i] = args[i];
  }

  pop_roots(rooted, args, n);

  POST_GC();
  return r->contents;
}

extern void *Bsexp (intptr_t* args, intptr_t bn) {
  sexp   *r;
  intptr_t n = UNBOX(bn);

  PRE_GC();

  intptr_t fields_cnt = n - 1;

  bool rooted = push_roots(args, fields_cnt);

  r = alloc_sexp(fields_cnt);

  for (intptr_t i = 0; i < fields_cnt; i++) {
    ((uintptr_t *)r->contents)[i] = args[i];
  }

  // the tag, the address of its name, is not a value of Lama
  r->tag = (const char *)args[fields_cnt];

  pop_roots(rooted, args, fields_cnt);

  POST_GC();
  return (void *)((data *)r)->contents;
}

extern intptr_t Btag (void *d, intptr_t t, intptr_t n) {
  data *r;

  if (UNBOXED(d)) return BOX(0);
  else {
    r = TO_DATA(d);
    return (intptr_t)BOX(TAG(r->data_header) == SEXP_TAG && TO_SEXP(d)->tag == (const char *)t
                         && (intptr_t)LEN(r->data_header) == UNBOX(n));
  }
}

extern intptr_t Barray_patt (void *d, intptr_t n) {
  data *r;

  if (UNBOXED(d)) return BOX(0);
  else {
    r = TO_DATA(d);
    return BOX(TAG(r->data_header) == ARRAY_TAG && (intptr_t)LEN(r->data_header) == UNBOX(n));
  }
}

extern intptr_t Bstring_patt (void *x, void *y) {
  data *rx, *ry;

  ASSERT_STRING(".string_patt:2", y);

  if (UNBOXED(x)) return BOX(0);
  else {
    rx = TO_DATA(x);
    ry = TO_DATA(y);

    if (TAG(rx->data_header) != STRING_TAG) return BOX(0);

    return BOX(LEN(rx->data_header) == LEN(ry->data_header)
               && memcmp(rx->contents, ry->contents, LEN(rx->data_header)) == 0);
  }
}

extern intptr_t Bclosure_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->data_header) == CLOSURE_TAG);
}

extern intptr_t Bboxed_patt (void *x) { return BOX(UNBOXED(x) ? 0 : 1); }

extern intptr_t Bunboxed_patt (void *x) { return BOX(UNBOXED(x) ? 1 : 0); }

extern intptr_t Barray_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->data_header) == ARRAY_TAG);
}

extern intptr_t Bstring_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->data_header) == STRING_TAG);
}

extern intptr_t Bsexp_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->data_header) == SEXP_TAG);
}

// x[i] := v. The index is an integer, as in Belem (the compiler stores into a variable itself, never
// through Bsta). The element 0 of a closure is its code, which the program can not assign; the
// captured values, the elements that follow, it can
extern void *Bsta (void *x, intptr_t i, void *v) {
  ASSERT_UNBOXED(".sta:2", i);
  ASSERT_BOXED(".sta:3", x);
  data *d = TO_DATA(x);

  if ((uintptr_t)UNBOX(i) >= LEN(d->data_header))
    failure("index %" PRIdPTR " out of bounds [0, %" PRIuPTR ")\n", UNBOX(i), LEN(d->data_header));

  switch (TAG(d->data_header)) {
    case STRING_TAG: {
      ((char *)x)[UNBOX(i)] = (char)UNBOX(v);
      break;
    }
    case SEXP_TAG: {
      ((intptr_t *)((sexp *)d)->contents)[UNBOX(i)] = (intptr_t)v;
      break;
    }
    case CLOSURE_TAG: {
      if (UNBOX(i) == 0) failure("the element 0 of a closure, its code, can not be assigned\n");
      ((intptr_t *)x)[UNBOX(i)] = (intptr_t)v;
      break;
    }
    default: {
      ((intptr_t *)x)[UNBOX(i)] = (intptr_t)v;
    }
  }

  return v;
}

_Noreturn void Bmatch_failure (void *v, char *fname, intptr_t line, intptr_t col) {
  createStringBuf();
  printValue(v);
  failure("match failure at %s:%" PRIdPTR ":%" PRIdPTR ", value '%s'\n",
          fname,
          UNBOX(line),
          UNBOX(col),
          stringBuf.contents);
}

// A call of a value that is not a closure
_Noreturn void Bcall_failure (void *v) {
  createStringBuf();
  printValue(v);
  failure("called value is not a function: %s\n", stringBuf.contents);
}

extern void * /*Lstrcat*/ Li__Infix_4343 (intptr_t* args /* void *a, void *b */) {
  data *da;
  data *db;
  data *d;

  ASSERT_STRING("++:1", args[0]);
  ASSERT_STRING("++:2", args[1]);

  da = TO_DATA(args[0]);
  db = TO_DATA(args[1]);

  PRE_GC();

  push_extra_root((void**)&args[0]);
  push_extra_root((void**)&args[1]);
  d = alloc_string(LEN(da->data_header) + LEN(db->data_header));
  pop_extra_root((void**)&args[1]);
  pop_extra_root((void**)&args[0]);

  da = TO_DATA(args[0]);
  db = TO_DATA(args[1]);

  char *d_contents = d->contents;
  const char *da_contents = da->contents;
  const char *db_contents = db->contents;
  memcpy(d_contents, da_contents, LEN(da->data_header));
  memcpy(d_contents + LEN(da->data_header), db_contents, LEN(db->data_header));
  d->contents[LEN(da->data_header) + LEN(db->data_header)] = 0;

  POST_GC();

  return d->contents;
}

extern void *LgetEnv (char *var) {
  ASSERT_STRING("getEnv", var);

  char *e = getenv(var);
  void *s;

  if (e == NULL) return (void *)BOX(0);

  PRE_GC();

  s = Bstring((intptr_t*)&e);

  POST_GC();

  return s;
}

extern intptr_t Lsystem (char *cmd) {
  ASSERT_STRING("system", cmd);

  return BOX(system(cmd));
}

// whether fmt refers to its arguments by position (%1$d)
static bool has_positional_args (const char *fmt) {
  for (const char *p = strchr(fmt, '%'); p != NULL; p = strchr(p + 1, '%')) {
    if (p[1] == '%') {
      p++;
      continue;
    }

    const char *q = p + 1;

    while (isdigit((unsigned char)*q)) q++;
    if (q > p + 1 && *q == '$') return true;
  }
  return false;
}

// printf.S passes every Lama printf argument as a 64-bit word. Returns a malloc'd copy of fmt
// where the integer conversions d i u x X o without a length modifier get an "l" modifier.
// Formats with positional arguments are copied unchanged: one argument may be used by several
// conversions (%1$d:%1$c), and they must all read it with the same type.
static char *lama_format (const char *fmt) {
  char *res = (char *)malloc(2 * strlen(fmt) + 1);   // at most one extra char per '%'
  char *d   = res;

  if (res == NULL) failure("printf: out of memory\n");

  if (has_positional_args(fmt)) return strcpy(res, fmt);

  while (*fmt) {
    if (*fmt != '%') {
      *d++ = *fmt++;
      continue;
    }

    *d++ = *fmt++;

    if (*fmt == '%') {
      *d++ = *fmt++;
      continue;
    }

    // flags, argument position, width and precision
    while (*fmt && strchr("-+ #0'I123456789.*$", *fmt)) *d++ = *fmt++;

    // a length modifier or any other conversion is copied unchanged by the main loop
    if (*fmt && strchr("diuxXo", *fmt)) *d++ = 'l';
  }

  *d = 0;

  return res;
}

_Noreturn void Bfailure (char *s, ...) {
  va_list args;

  ASSERT_STRING("failure:1", s);

  va_start(args, s);
  vfailure(lama_format(s), args);
}

extern void *Bsprintf (char *fmt, ...) {
    va_list args;
    void   *s;

    ASSERT_STRING("sprintf:1", fmt);

    char *lfmt = lama_format(fmt);

    va_start(args, fmt);

    createStringBuf();

    vprintStringBuf(lfmt, args);

    va_end(args);
    free(lfmt);

    PRE_GC();

    s = stringBufToLama();

    POST_GC();

    deleteStringBuf();

    return s;
}

// printf, fprintf, fclose and fwrite return 0, as write does: every call in Lama has a value
extern intptr_t Bprintf (char *s, ...) {
    va_list args;

    ASSERT_STRING("printf:1", s);

    char *fmt = lama_format(s);

    va_start(args, s);

    if (vprintf(fmt, args) < 0) { failure("printf (...): %s\n", strerror(errno)); }

    va_end(args);
    free(fmt);

    fflush(stdout);

    return BOX(0);
}

extern intptr_t Bfprintf (FILE *f, char *s, ...) {
    va_list args;

    ASSERT_BOXED("fprintf:1", f);
    ASSERT_STRING("fprintf:2", s);

    char *fmt = lama_format(s);

    va_start(args, s);

    if (vfprintf(f, fmt, args) < 0) { failure("fprintf (...): %s\n", strerror(errno)); }

    va_end(args);
    free(fmt);

    return BOX(0);
}

// A failure of a function of files on the file fname: closes the file f, unless it is NULL, and
// reports the error of the C library, whose errno fclose may change
_Noreturn static void file_failure (const char *fun, const char *fname, FILE *f) {
  int err = errno;

  if (f) fclose(f);
  failure("%s (\"%s\"): %s\n", fun, fname, strerror(err));
}

extern FILE *Lfopen (char *f, char *m) {
  FILE *h;

  ASSERT_STRING("fopen:1", f);
  ASSERT_STRING("fopen:2", m);

  h = fopen(f, m);

  if (h) return h;

  failure("fopen (\"%s\", \"%s\"): %s\n", f, m, strerror(errno));
}

extern intptr_t Lfclose (FILE *f) {
  ASSERT_BOXED("fclose", f);

  // the output of fprintf, which the stream buffers, is written here, and that can fail (ENOSPC)
  if (fclose(f) != 0) failure("fclose (...): %s\n", strerror(errno));

  return BOX(0);
}

extern void *LreadLine () {
  char   *buf = NULL;
  size_t  cap = 0;
  ssize_t n   = getline(&buf, &cap, stdin);
  void   *s;

  if (ferror(stdin) || (n < 0 && !feof(stdin))) failure("readLine (): %s\n", strerror(errno));

  if (n < 0) {
    free(buf);
    return (void *)BOX(0);
  }

  if (n > 0 && buf[n - 1] == '\n') n--;

  // PRE_GC here keeps this frame's locals out of the GC stack scan; buf is malloc'd, so no heap
  // pointer is live across the allocation
  PRE_GC();

  s = ((data *)alloc_string((uintptr_t)n))->contents;

  POST_GC();

  memcpy(s, buf, n);

  free(buf);
  return s;
}

extern void *Lfread (char *fname) {
  FILE  *f;
  char  *buf = NULL, *s;
  size_t n = 0, cap = 0;

  ASSERT_STRING("fread", fname);

  if (!(f = fopen(fname, "r"))) file_failure("fread", fname, NULL);

  // The file is read up to its end, into a buffer: the size that fseek and ftell give is not that
  // of the contents for a file of /proc or /sys, there is none for a pipe, and for a directory,
  // which fopen opens but which cannot be read (EISDIR), it is anything (LONG_MAX on ext4). The
  // capacity stops doubling before it wraps around, which a 32-bit size_t could: realloc fails then
  do {
    if (n == cap) {
      char *b = realloc(buf, cap = cap == 0 ? BUFSIZ : cap > SIZE_MAX / 2 ? SIZE_MAX : 2 * cap);

      if (!b) {
        free(buf);
        fclose(f);
        failure("fread (\"%s\"): out of memory\n", fname);
      }
      buf = b;
    }
    n += fread(buf + n, 1, cap - n, f);
  } while (!feof(f) && !ferror(f));

  if (ferror(f)) {
    int err = errno;

    free(buf);
    errno = err;
    file_failure("fread", fname, f);
  }

  fclose(f);

  // the buffer is not in the heap: no pointer to the heap is live across the allocation
  PRE_GC();

  s = ((data *)alloc_string((uintptr_t)n))->contents;

  POST_GC();

  memcpy(s, buf, n);
  free(buf);

  return s;
}

extern intptr_t Lfwrite (char *fname, char *contents) {
  FILE     *f;
  uintptr_t n;

  ASSERT_STRING("fwrite:1", fname);
  ASSERT_STRING("fwrite:2", contents);

  n = LEN(TO_DATA(contents)->data_header);

  if (!(f = fopen(fname, "w"))) file_failure("fwrite", fname, NULL);
  if (fwrite(contents, 1, n, f) != n) file_failure("fwrite", fname, f);
  // the stream buffers the contents, and fclose writes them: that can fail too (ENOSPC)
  if (fclose(f) != 0) file_failure("fwrite", fname, NULL);

  return BOX(0);
}

extern void *Lfexists (char *fname) {
  FILE *f;

  ASSERT_STRING("fexists", fname);

  f = fopen(fname, "r");

  if (f) {
    fclose(f);
    return (void *)BOX(1);
  }

  return (void *)BOX(0);
}

extern void *Lfst (void *v) { return Belem(v, BOX(0)); }

extern void *Lsnd (void *v) { return Belem(v, BOX(1)); }

extern void *Lhd (void *v) { return Belem(v, BOX(0)); }

extern void *Ltl (void *v) { return Belem(v, BOX(1)); }

/* Lread is an implementation of the "read" construct */
// Reads blanks, an optional sign and digits from the standard input, as scanf's "%d" does
extern intptr_t Lread () {
  intptr_t    result = 0;
  const char *num;
  int         len, c;
  size_t      size = 32, used = 0;
  char       *buf  = malloc(size);

  printf(" > ");
  fflush(stdout);
  if (!buf) failure("read: out of memory\n");
  while ((c = getchar()) != EOF && isspace(c));
  while (c != EOF && (isdigit(c) || (used == 0 && (c == '-' || c == '+')))) {
    if (used + 1 >= size && !(buf = realloc(buf, size *= 2))) failure("read: out of memory\n");
    buf[used++] = (char)c;
    c           = getchar();
  }
  if (c != EOF) ungetc(c, stdin);
  buf[used] = 0;

  switch (parse_lama_int(buf, &result, &num, &len)) {
    case 0: failure("read: integer expected\n");
    case -1: failure("read: integer %.*s is out of range\n", len, num);
    default: free(buf); return BOX(result);
  }
}

_Noreturn void Lbinoperror (void) {
  fprintf(stderr, "ERROR: POINTER ARITHMETICS is forbidden; EXIT\n");
  exit(1);
}

_Noreturn void Lbinoperror2 (void) {
  fprintf(stderr, "ERROR: Comparing BOXED and UNBOXED value ; EXIT\n");
  exit(1);
}

/* Lwrite is an implementation of the "write" construct */
extern intptr_t Lwrite (intptr_t n) {
  printf("%" PRIdPTR "\n", UNBOX(n));
  fflush(stdout);

  return BOX(0);
}

extern intptr_t Lrandom (intptr_t n) {
  ASSERT_UNBOXED("Lrandom, 0", n);

  if (UNBOX(n) <= 0) { failure("invalid range in random: %" PRIdPTR "\n", UNBOX(n)); }

  // random () gives 31 bits; two calls give 62 bits for ranges it cannot cover
  if (UNBOX(n) > 2147483648) {
    intptr_t r = random();

    r = (r << 31) | random();
    return BOX(r % UNBOX(n));
  }

  return BOX(random() % UNBOX(n));
}

extern intptr_t Ltime () {
  struct timespec t;

  clock_gettime(CLOCK_MONOTONIC_RAW, &t);

  // on x86-32 the microseconds overflow a word after about 36 minutes: they are computed on unsigned
  // words, which wrap around, as integers do (see UNBOX_UNSIGNED)
  return BOX((uintptr_t)t.tv_sec * 1000000u + (uintptr_t)t.tv_nsec / 1000u);
}

// The entries of the closures of the runtime functions that take their arguments as an array (as
// the native code passes them in a direct call, on its stack, for the collector to find): a closure
// of such a function is called as any Lama function, with the arguments one by one. The array is
// in the frame of the entry: the functions keep in extra roots the arguments they need after an
// allocation
extern void *Bclosure_Lstring (void *p) {
  intptr_t args[] = {(intptr_t)p};
  return Lstring(args);
}

extern void *Bclosure_Lstringcat (void *p) {
  intptr_t args[] = {(intptr_t)p};
  return Lstringcat(args);
}

extern void *Bclosure_Lclone (void *p) {
  intptr_t args[] = {(intptr_t)p};
  return Lclone(args);
}

extern void *Bclosure_Lsubstring (void *subj, intptr_t p, intptr_t l) {
  intptr_t args[] = {(intptr_t)subj, p, l};
  return Lsubstring(args);
}

extern void *Bclosure_Ls__Infix_58 (void *a, void *b) {
  void *args[] = {a, b};
  return Ls__Infix_58(args);
}

extern void *Bclosure_Li__Infix_4343 (void *a, void *b) {
  intptr_t args[] = {(intptr_t)a, (intptr_t)b};
  return Li__Infix_4343(args);
}

extern void set_args (int argc, char *argv[]) {
  intptr_t  n = argc;
  intptr_t *p;
  intptr_t  i;

  PRE_GC();

  p = LmakeArray(BOX(n));
  push_extra_root((void **)&p);

  for (i = 0; i < n; i++) {
    // p is re-read after Bstring: the allocation may move the array
    intptr_t s = (intptr_t)Bstring((intptr_t*)&argv[i]);
    ((intptr_t *)p)[i] = s;
  }

  pop_extra_root((void **)&p);
  POST_GC();

  global_sysargs = p;

  push_extra_root((void **)&global_sysargs);
}
