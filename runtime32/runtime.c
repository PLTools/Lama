/* Runtime library */

# define _GNU_SOURCE 1

# include "runtime.h"
# include <ctype.h>
# include <execinfo.h>
# include <limits.h>
# include <signal.h>
# include <stdbool.h>
# include <stdint.h>
# include <unistd.h>

# define __ENABLE_GC__
# ifndef __ENABLE_GC__
# define alloc malloc
# endif

//# define DEBUG_PRINT 1

#ifdef DEBUG_PRINT
int indent = 0;
void print_indent (void) {
  for (int i = 0; i < indent; i++) printf (" ");
  printf("| ");
}
#endif

extern size_t __gc_stack_top, __gc_stack_bottom;

/* GC pool structure and data; declared here in order to allow debug print */
typedef struct {
  size_t * begin;
  size_t * end;
  size_t * current;
  size_t   size;
} pool;

static pool from_space;
static pool to_space;
size_t      *current;

/* The bounds of the heap, the from-space: [__gc_heap_begin, __gc_heap_end). The native code reads
   them in a call of a value, to check that the value is a closure in the heap before it reads its
   header (see Bcall_failure); __init and gc_swap_spaces set them */
size_t *__gc_heap_begin = NULL, *__gc_heap_end = NULL;

static void publish_heap_bounds (void) {
  __gc_heap_begin = from_space.begin;
  __gc_heap_end   = from_space.end;
}
/* end */

# ifdef __ENABLE_GC__

/* GC extern invariant for built-in functions */
extern void __pre_gc  ();
extern void __post_gc ();

# else

# define __pre_gc __pre_gc_subst
# define __post_gc __post_gc_subst

void __pre_gc_subst () {}
void __post_gc_subst () {}

# endif
/* end */

# define STRING_TAG  0x00000001
# define ARRAY_TAG   0x00000003
# define SEXP_TAG    0x00000005
# define CLOSURE_TAG 0x00000007
# define UNBOXED_TAG 0x00000009 // Not actually a tag; used to return from LkindOf

# define LEN(x) ((x & 0xFFFFFFF8) >> 3)
# define TAG(x)  (x & 0x00000007)

# define TO_DATA(x) ((data*)((char*)(x)-sizeof(int)))
# define TO_SEXP(x) ((sexp*)((char*)(x)-2*sizeof(int)))

// the tag of the S-expression x, the word before its header: the address of the name of its
// constructor, as in the shared runtime (see lama_tag in its runtime.h), at the same address for
// the same name in the whole program
# define SEXP_TAG_OF(x) ((const char *) TO_SEXP(x)->tag)

# define UNBOXED(x)  (((int) (x)) &  0x0001)
# define UNBOX(x)    (((int) (x)) >> 1)
// BOX shifts an unsigned word, as in the shared runtime: the left shift of a negative int, or of one
// whose value needs more than 31 bits, is undefined behaviour. The result is the same: the value
// modulo 2^31, tagged
# define BOX(x)      ((int) ((((unsigned) (x)) << 1) | 0x0001))

/* GC extra roots */
# define MAX_EXTRA_ROOTS_NUMBER 32
typedef struct {
  int current_free;
  void ** roots[MAX_EXTRA_ROOTS_NUMBER];
} extra_roots_pool;

static extra_roots_pool extra_roots;

void clear_extra_roots (void) {
  extra_roots.current_free = 0;
}

void push_extra_root (void ** p) {
# ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("push_extra_root %p %p\n", p, &p); fflush (stdout);
# endif
  if (extra_roots.current_free >= MAX_EXTRA_ROOTS_NUMBER) {
    perror ("LAMA-1.30 32-bit ERROR: push_extra_roots: extra_roots_pool overflow");
    exit   (1);
  }
  extra_roots.roots[extra_roots.current_free] = p;
  extra_roots.current_free++;
# ifdef DEBUG_PRINT
  indent--;
# endif
}

void pop_extra_root (void ** p) {
# ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("pop_extra_root %p %p\n", p, &p); fflush (stdout);
# endif
  if (extra_roots.current_free == 0) {
    perror ("ERROR: pop_extra_root: extra_roots are empty");
    exit   (1);
  }
  extra_roots.current_free--;
  if (extra_roots.roots[extra_roots.current_free] != p) {
# ifdef DEBUG_PRINT
    print_indent ();
    printf ("%i %p %p", extra_roots.current_free,
	    extra_roots.roots[extra_roots.current_free], p);
    fflush (stdout);
# endif
    perror ("ERROR: pop_extra_root: stack invariant violation");
    exit   (1);
  }
# ifdef DEBUG_PRINT
  indent--;
# endif
}

/* end */

static void vfailure (char *s, va_list args) {
  fflush   (stdout);
  fprintf  (stderr, "*** FAILURE: ");
  vfprintf (stderr, s, args); // vprintf (char *, va_list) <-> printf (char *, ...)
  exit     (255);
}

void failure (char *s, ...) {
  va_list args;

  va_start (args, s);
  vfailure (s, args);
}

# define ASSERT_BOXED(memo, x)               \
  do if (UNBOXED(x)) failure ("boxed value expected in %s\n", memo); while (0)
# define ASSERT_UNBOXED(memo, x)             \
  do if (!UNBOXED(x)) failure ("unboxed value expected in %s\n", memo); while (0)
// as in the shared runtime: an integer or a pointer out of the heap is not a string either
# define ASSERT_STRING(memo, x)                                         \
  do {                                                                  \
    if (UNBOXED(x) || !is_valid_heap_pointer ((void*) (x))              \
        || TAG(TO_DATA(x)->tag) != STRING_TAG)                          \
      failure ("string value expected in %s\n", memo);                 \
  } while (0)

int is_valid_heap_pointer (void *p);

typedef struct {
  int tag;
  char contents[0];
} data;

typedef struct {
  int tag;
  data contents;
} sexp;

// assert (n, fmt, ...): called through Lassert in gc_runtime.s, which untags the variadic arguments,
// as for printf; returns 0, as in the shared runtime
extern int Bassert (void *f, char *s, ...) {
  if (!UNBOX(f)) {
    va_list args;

    ASSERT_STRING("assert:2", s);
    va_start (args, s);
    vfailure (s, args);
  }

  return BOX(0);
}

extern void* alloc    (size_t);
extern void* Bsexp    (int n, ...);
extern int   LtagHash (char*);
extern void* LmakeString (int length);
static int   compare_tags (const char *a, const char *b);

// The tag of the lists: a weak and hidden definition of the symbol cons.tag, as each unit of the
// program that makes or matches a list has; lama_cons_tag is the address of the one that the linker
// keeps, which is also that of the lists of the program (as in the shared runtime)
__attribute__((weak, visibility("hidden")))
const char lama_cons_tag[] __asm__ ("cons.tag") = "cons";

void *global_sysargs;

// The length of a string or an array fills the header of the object but the 3 bits of its tag: a
// longer one is a failure, as in the shared runtime
static void check_len (unsigned len, char *kind) {
  if (len > (UINT_MAX >> 3)) failure ("%s of length %u is too large\n", kind, len);
}

// Boxes x - y for compare-like functions, as the shared runtime does: a difference outside the range
// of the integers, [-2^30, 2^30 - 1], saturates to the nearest bound, so the sign is always right
static int box_diff (int x, int y) {
  const int max = INT_MAX >> 1, min = -max - 1;
  int       d;

  if (__builtin_sub_overflow (x, y, &d)) d = x < y ? min : max;
  else if (d > max) d = max;
  else if (d < min) d = min;

  return BOX(d);
}

// Gets a raw tag
extern int LkindOf (void *p) {
  if (UNBOXED(p)) return UNBOXED_TAG;

  return TAG(TO_DATA(p)->tag);
}

// Compare sexprs tags
extern int LcompareTags (void *p, void *q) {
  data *pd, *qd;

  ASSERT_BOXED ("compareTags, 0", p);
  ASSERT_BOXED ("compareTags, 1", q);

  pd = TO_DATA(p);
  qd = TO_DATA(q);

  if (TAG(pd->tag) == SEXP_TAG && TAG(qd->tag) == SEXP_TAG) {
    return BOX(compare_tags (SEXP_TAG_OF(p), SEXP_TAG_OF(q)));
  }
  else failure ("not a sexpr in compareTags: %d, %d\n", TAG(pd->tag), TAG(qd->tag));

  return 0; // never happens
}

// Functional synonym for built-in operator ":". It makes the cell itself, and fills it after the
// allocation, from its arguments, which the collector updates: Bsexp would get copies of them,
// below __gc_stack_top, which the collector does not see (and a call of Bsexp without __pre_gc here
// would make the collector scan this frame)
void* Ls__Infix_58 (void *p, void *q) {
  sexp *r;
  data *d;

  __pre_gc ();

  push_extra_root(&p);
  push_extra_root(&q);
  r = (sexp*) alloc (sizeof(int) * 4);
  pop_extra_root(&q);
  pop_extra_root(&p);

  d = &(r->contents);
  r->tag = (int) lama_cons_tag;
  d->tag = SEXP_TAG | (2 << 3);
  ((int*) d->contents)[0] = (int) p;
  ((int*) d->contents)[1] = (int) q;

  __post_gc ();

  return d->contents;
}

// Functional synonym for built-in operator "!!";
int Ls__Infix_3333 (void *p, void *q) {
  ASSERT_UNBOXED("captured !!:1", p);
  ASSERT_UNBOXED("captured !!:2", q);

  return BOX(UNBOX(p) || UNBOX(q));
}

// Functional synonym for built-in operator "&&";
int Ls__Infix_3838 (void *p, void *q) {
  ASSERT_UNBOXED("captured &&:1", p);
  ASSERT_UNBOXED("captured &&:2", q);

  return BOX(UNBOX(p) && UNBOX(q));
}

// Functional synonym for built-in operator "==";
int Ls__Infix_6161 (void *p, void *q) {
  return BOX(p == q);
}

// Functional synonym for built-in operator "!=";
int Ls__Infix_3361 (void *p, void *q) {
  ASSERT_UNBOXED("captured !=:1", p);
  ASSERT_UNBOXED("captured !=:2", q);

  return BOX(UNBOX(p) != UNBOX(q));
}

// Functional synonym for built-in operator "<=";
int Ls__Infix_6061 (void *p, void *q) {
  ASSERT_UNBOXED("captured <=:1", p);
  ASSERT_UNBOXED("captured <=:2", q);

  return BOX(UNBOX(p) <= UNBOX(q));
}

// Functional synonym for built-in operator "<";
int Ls__Infix_60 (void *p, void *q) {
  ASSERT_UNBOXED("captured <:1", p);
  ASSERT_UNBOXED("captured <:2", q);

  return BOX(UNBOX(p) < UNBOX(q));
}

// Functional synonym for built-in operator ">=";
int Ls__Infix_6261 (void *p, void *q) {
  ASSERT_UNBOXED("captured >=:1", p);
  ASSERT_UNBOXED("captured >=:2", q);

  return BOX(UNBOX(p) >= UNBOX(q));
}

// Functional synonym for built-in operator ">";
int Ls__Infix_62 (void *p, void *q) {
  ASSERT_UNBOXED("captured >:1", p);
  ASSERT_UNBOXED("captured >:2", q);

  return BOX(UNBOX(p) > UNBOX(q));
}

// Functional synonym for built-in operator "+";
int Ls__Infix_43 (void *p, void *q) {
  ASSERT_UNBOXED("captured +:1", p);
  ASSERT_UNBOXED("captured +:2", q);

  return BOX(UNBOX(p) + UNBOX(q));
}

// Functional synonym for built-in operator "-";
int Ls__Infix_45 (void *p, void *q) {
  if (UNBOXED(p)) {
    ASSERT_UNBOXED("captured -:2", q);
    return BOX(UNBOX(p) - UNBOX(q));
  }

  // the difference of two pointers into different objects is undefined in C, that of two addresses
  // is not, as in the shared runtime
  ASSERT_BOXED("captured -:2", q);
  return BOX((unsigned) p - (unsigned) q);
}

// Functional synonym for built-in operator "*";
int Ls__Infix_42 (void *p, void *q) {
  ASSERT_UNBOXED("captured *:1", p);
  ASSERT_UNBOXED("captured *:2", q);

  // the product wraps around, as that of the code does: computed without a signed overflow
  return BOX((unsigned) UNBOX(p) * (unsigned) UNBOX(q));
}

// Functional synonym for built-in operator "/";
int Ls__Infix_47 (void *p, void *q) {
  ASSERT_UNBOXED("captured /:1", p);
  ASSERT_UNBOXED("captured /:2", q);

  if (UNBOX(q) == 0) failure ("division by zero\n");

  return BOX(UNBOX(p) / UNBOX(q));
}

// Functional synonym for built-in operator "%";
int Ls__Infix_37 (void *p, void *q) {
  ASSERT_UNBOXED("captured %:1", p);
  ASSERT_UNBOXED("captured %:2", q);

  if (UNBOX(q) == 0) failure ("division by zero\n");

  return BOX(UNBOX(p) % UNBOX(q));
}

extern int Llength (void *p) {
  data *a = (data*) BOX (NULL);

  ASSERT_BOXED(".length", p);

  a = TO_DATA(p);
  return BOX(LEN(a->tag));
}

// The characters of the names of the tags, those of the identifiers of Lama, in the order in which
// compare orders the names of the same length (see compare_tags)
static const char tag_chars[] = "_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'";

// the place of the character c in tag_chars; another character comes after them, by its code
static int tag_char_rank (char c) {
  const char *p = c ? strchr (tag_chars, c) : NULL;

  return p ? p - tag_chars : (int) (sizeof (tag_chars) - 1) + (unsigned char) c;
}

// The order of the tags a and b, which compare and compareTags give, as in the shared runtime: 0
// for the same tag; otherwise the shorter name comes first, and of two names of the same length the
// one with the lesser character at the first place where they differ, in the order of tag_chars.
// The result is the difference of the lengths or of the places of the characters. Two tags are
// equal only at the same address: two strings with the same name, which the program does not have,
// would be ordered by their addresses
static int compare_tags (const char *a, const char *b) {
  if (a == b) return 0;

  int la = strlen (a), lb = strlen (b), i;

  if (la != lb) return la - lb;
  for (i = 0; i < la && a[i] == b[i]; i++)
    ;
  if (i == la) return a < b ? -1 : 1;
  return tag_char_rank (a[i]) - tag_char_rank (b[i]);
}

typedef struct {
  char *contents;
  int ptr;
  int len;
} StringBuf;

static StringBuf stringBuf;

# define STRINGBUF_INIT 128

static void createStringBuf () {
  stringBuf.contents = (char*) malloc (STRINGBUF_INIT);
  if (stringBuf.contents == NULL) failure ("string buffer: out of memory\n");
  stringBuf.contents[0] = 0;
  stringBuf.ptr         = 0;
  stringBuf.len         = STRINGBUF_INIT;
}

static void deleteStringBuf () {
  free (stringBuf.contents);
}

// makes room for n more characters and the terminating '\0'
static void reserveStringBuf (size_t n) {
  if ((size_t) (stringBuf.len - stringBuf.ptr) > n) return;

  size_t len = (size_t) stringBuf.len * 2;

  if (len < stringBuf.ptr + n + 1) len = stringBuf.ptr + n + 1;

  char *contents = (char*) realloc (stringBuf.contents, len);

  if (contents == NULL) failure ("string buffer: out of memory\n");
  stringBuf.contents = contents;
  stringBuf.len      = (int) len;
}

// appends n characters of s, which may contain '\0'
static void appendStringBuf (const char *s, size_t n) {
  reserveStringBuf (n);
  memcpy (stringBuf.contents + stringBuf.ptr, s, n);
  stringBuf.ptr += n;
  stringBuf.contents[stringBuf.ptr] = 0;
}

static void vprintStringBuf (char *fmt, va_list args) {
  va_list vsnargs;

  va_copy (vsnargs, args);
  int written = vsnprintf (stringBuf.contents + stringBuf.ptr, stringBuf.len - stringBuf.ptr, fmt, vsnargs);
  va_end (vsnargs);

  if (written < 0) failure ("string buffer: %s\n", strerror (errno));

  if (written >= stringBuf.len - stringBuf.ptr) {
    // the output did not fit: format it once more into a buffer of the exact size
    reserveStringBuf ((size_t) written);
    va_copy (vsnargs, args);
    vsnprintf (stringBuf.contents + stringBuf.ptr, stringBuf.len - stringBuf.ptr, fmt, vsnargs);
    va_end (vsnargs);
  }

  stringBuf.ptr += written;
}

static void printStringBuf (char *fmt, ...) {
  va_list args;

  va_start (args, fmt);
  vprintStringBuf (fmt, args);
  va_end (args);
}

// the contents of the string buffer as a fresh Lama string, with all its characters
static void *stringBufToLama (void) {
  void *s = LmakeString (BOX(stringBuf.ptr));

  memcpy (s, stringBuf.contents, stringBuf.ptr);
  return s;
}

int is_valid_heap_pointer (void *p);

// The lists, as in the shared runtime: S-expressions tagged "cons" (lama_cons_tag) with two fields,
// the head and the tail, which end with the empty list, the integer 0

// the number of fields of p if p is an S-expression tagged "cons", -1 otherwise
static int cons_fields (void *p) {
  if (UNBOXED(p) || !is_valid_heap_pointer (p)) return -1;

  sexp *s = TO_SEXP(p);

  if (TAG(s->contents.tag) != SEXP_TAG || SEXP_TAG_OF(p) != lama_cons_tag) return -1;

  return LEN(s->contents.tag);
}

static void *cons_head (void *p) { return (void*) ((int*) p)[0]; }

static void *cons_tail (void *p) { return (void*) ((int*) p)[1]; }

// cons cells with two fields ending with {} or with a cons without fields
static bool is_proper_list (void *p) {
  for (;;) {
    if (p == (void*) BOX(0)) return true;

    int n = cons_fields (p);

    if (n == 0) return true;
    if (n != 2) return false;
    p = cons_tail (p);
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
    char  *contents = c->contents == c->local ? malloc (cap) : realloc (c->contents, cap);

    if (contents == NULL) failure ("string buffer: out of memory\n");
    if (c->contents == c->local) memcpy (contents, c->local, c->len);
    c->contents = contents;
    c->cap      = cap;
  }
  c->contents[c->len++] = closer;
}

// As in the shared runtime, the last field of an aggregate is printed in the loop, not by a recursive
// call, so that long chains such as Cons (1, Cons (2, ...)) do not overflow the C stack; the brackets
// that close the aggregates entered this way are printed at the end
static void printValue (void *p) {
  Closers closers;
  data   *a;
  int     i, n;

  closers.contents = closers.local;
  closers.len      = 0;
  closers.cap      = sizeof (closers.local);

  for (;;) {
    if (UNBOXED(p)) {
      printStringBuf ("%d", UNBOX(p));
      break;
    }

    if (!is_valid_heap_pointer (p)) {
      printStringBuf ("0x%x", (unsigned) p);
      break;
    }

    a = TO_DATA(p);
    n = LEN(a->tag);

    // the fields of a closure, an array or an S-expression; the last one is printed in the loop
    int  *fields;
    char  closer;

    switch (TAG(a->tag)) {
    case STRING_TAG:
      appendStringBuf ("\"", 1);
      appendStringBuf (a->contents, n);
      appendStringBuf ("\"", 1);
      fields = NULL;
      break;

    case CLOSURE_TAG:
      // the first field is the code address
      printStringBuf ("<closure 0x%x", (unsigned) ((int*) a->contents)[0]);
      if (n > 1) printStringBuf (", ");
      else printStringBuf (">");
      fields = n > 1 ? (int*) a->contents : NULL;
      i      = 1;
      closer = '>';
      break;

    case ARRAY_TAG:
      printStringBuf ("[");
      if (n == 0) printStringBuf ("]");
      fields = n > 0 ? (int*) a->contents : NULL;
      i      = 0;
      closer = ']';
      break;

    case SEXP_TAG: {
      // a list; a tail that is not a list is printed after '|': {1, 2 | 3}
      int cn = cons_fields (p);
      fields = NULL;
      if (cn == 0 || cn == 2) {
        printStringBuf ("{");
        for (void *cell = p; cn == 2;) {
          printValue (cons_head (cell));
          void *tail = cons_tail (cell);
          int   tn   = tail == (void*) BOX(0) ? 0 : cons_fields (tail);
          if (tn == 0) break;
          if (tn == 2) {
            printStringBuf (", ");
            cell = tail;
          } else {
            // the tail, the last field of the cell, is printed in the loop
            printStringBuf (" | ");
            fields = (int*) cell;
            n      = 2;
            i      = 1;
            closer = '}';
            break;
          }
        }
        if (fields == NULL) printStringBuf ("}");
      } else {
        appendStringBuf (SEXP_TAG_OF(p), strlen (SEXP_TAG_OF(p)));
        if (n) {
          printStringBuf (" (");
          fields = (int*) p;
          i      = 0;
          closer = ')';
        }
      }
    } break;

    default:
      printStringBuf ("*** invalid data_header: 0x%x ***", TAG(a->tag));
      fields = NULL;
    }

    if (fields == NULL) break;

    for (; i < n - 1; i++) {
      printValue ((void*) fields[i]);
      printStringBuf (", ");
    }
    pushCloser (&closers, closer);
    p = (void*) fields[n - 1];
  }

  while (closers.len) appendStringBuf (&closers.contents[--closers.len], 1);
  if (closers.contents != closers.local) free (closers.contents);
}

static void stringcat (void *p) {
  data *a;

  if (UNBOXED(p)) ;
  else {
    a = TO_DATA(p);

    switch (TAG(a->tag)) {
    case STRING_TAG:
      appendStringBuf (a->contents, LEN(a->tag));
      break;

    case SEXP_TAG:
      if (is_proper_list (p)) {
        for (void *cell = p; cons_fields (cell) == 2; cell = cons_tail (cell)) stringcat (cons_head (cell));
      }
      else printStringBuf ("*** non-list data_header: %s ***", SEXP_TAG_OF(p));
      break;

    default:
      printStringBuf ("*** invalid data_header: 0x%x ***", TAG(a->tag));
    }
  }
}

extern int Luppercase (void *v) {
  ASSERT_UNBOXED("Luppercase:1", v);
  return BOX(toupper ((int) UNBOX(v)));
}

extern int Llowercase (void *v) {
  ASSERT_UNBOXED("Llowercase:1", v);
  return BOX(tolower ((int) UNBOX(v)));
}

extern int LmatchSubString (char *subj, char *patt, int pos) {
  data *p = TO_DATA(patt), *s = TO_DATA(subj);
  int   n;

  ASSERT_STRING("matchSubString:1", subj);
  ASSERT_STRING("matchSubString:2", patt);
  ASSERT_UNBOXED("matchSubString:3", pos);

  // as in the shared runtime
  if (UNBOX(pos) < 0 || UNBOX(pos) > (int) LEN(s->tag))
    failure ("matchSubString: position out of bounds (position=%d, subject length=%u)\n", UNBOX(pos), LEN(s->tag));

  n = LEN (p->tag);

  if (n + UNBOX(pos) > (int) LEN(s->tag))
    return BOX(0);

  return BOX(memcmp (subj + UNBOX(pos), patt, n) == 0);
}

extern void* Lsubstring (void *subj, int p, int l) {
  data *d = TO_DATA(subj);
  int pp = UNBOX (p), ll = UNBOX (l);

  ASSERT_STRING("substring:1", subj);
  ASSERT_UNBOXED("substring:2", p);
  ASSERT_UNBOXED("substring:3", l);

  // as in the shared runtime; pp + ll is at most 2^31 - 2
  if (pp >= 0 && ll >= 0 && pp + ll <= (int) LEN(d->tag)) {
    data *r;

    __pre_gc ();

    push_extra_root (&subj);
    r = (data*) alloc (ll + 1 + sizeof (int));
    pop_extra_root (&subj);

    r->tag = STRING_TAG | (ll << 3);

    memcpy (r->contents, (char*) subj + pp, ll);
    r->contents[ll] = 0;

    __post_gc ();

    return r->contents;
  }

  failure ("substring: index out of bounds (position=%d, length=%d, subject length=%u)\n", pp, ll, LEN(d->tag));
}

// Whether the regular expression r means the same when anchored as ^(r): it has no back-reference,
// which the extra group would renumber, and no ')' without a '(', which glibc takes literally
static bool can_anchor (const char *r) {
  int depth = 0;

  if (*r == 0) return false;

  while (*r) {
    switch (*r++) {
    case '\\':
      if (*r == 0 || isdigit ((unsigned char) *r)) return false;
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

// As in the shared runtime, regexpMatch accepts a match at the given position only. A pattern that
// is not anchored would make regexec search the whole rest of the subject for the leftmost match, and
// the lexers that match at each position in turn quadratic. So the pattern is compiled as ^(r), which
// has the same match at the position (the longest one), unless that would change its meaning
extern regex_t *Lregexp (char *regexp) {
  ASSERT_STRING("regexp", regexp);

  regex_t *regexp_compiled = (regex_t *) malloc (sizeof (regex_t));

  if (regexp_compiled == NULL) failure ("regexp: out of memory\n");

  if (can_anchor (regexp)) {
    size_t n        = strlen (regexp);
    char  *anchored = (char *) malloc (n + 4);

    if (anchored == NULL) failure ("regexp: out of memory\n");

    memcpy (anchored, "^(", 2);
    memcpy (anchored + 2, regexp, n);
    memcpy (anchored + 2 + n, ")", 2);

    memset (regexp_compiled, 0, sizeof (regex_t));
    int res = regcomp (regexp_compiled, anchored, REG_EXTENDED);
    free (anchored);

    if (res == 0) return regexp_compiled;
  }

  // the pattern as it is: its error, if any, is reported
  memset (regexp_compiled, 0, sizeof (regex_t));

  int res = regcomp (regexp_compiled, regexp, REG_EXTENDED);

  if (res != 0) {
      char buf[100];
      regerror (res, regexp_compiled, buf, 100);
      failure ("%s", buf);
  }

  return regexp_compiled;
}

extern void* LregexpMatch (regex_t *b, char *s, int pos) {
  regmatch_t match;

  ASSERT_BOXED("regexpMatch:1", b);
  ASSERT_STRING("regexpMatch:2", s);
  ASSERT_UNBOXED("regexpMatch:3", pos);

  int len = LEN(TO_DATA(s)->tag);

  if (UNBOX(pos) < 0 || UNBOX(pos) > len)
    failure ("regexpMatch: position out of bounds (position=%d, subject length=%d)\n", UNBOX(pos), len);

  int flags = 0;

#ifdef REG_STARTEND
  // the subject ends where the string does: regexec does not need to look for its end, which would
  // take time proportional to the rest of the subject
  match.rm_so = 0;
  match.rm_eo = len - UNBOX(pos);
  flags       = REG_STARTEND;
#endif

  int res = regexec (b, s + UNBOX(pos), (size_t) 1, &match, flags);

  if (res == 0 && match.rm_so == 0) {
      return (void*)BOX(match.rm_eo);
  } else {
      return (void*)BOX(-1);
  }
}

extern void* Bstring (void*);

void *Lclone (void *p) {
  data *obj;
  sexp *sobj;
  void* res;
  int n;
#ifdef DEBUG_PRINT
  register int * ebp asm ("ebp");
  indent++; print_indent ();
  printf ("Lclone arg: %p %p\n", &p, p); fflush (stdout);
#endif
  // before __pre_gc: a return between __pre_gc and __post_gc would leave __gc_stack_top set, and the
  // collector would not scan the stack below it
  if (UNBOXED(p)) return p;

  __pre_gc ();

  {
    data *a = TO_DATA(p);
    int t   = TAG(a->tag), l = LEN(a->tag);

    push_extra_root (&p);
    switch (t) {
    case STRING_TAG:
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("Lclone: string1 &p=%p p=%p\n", &p, p); fflush (stdout);
#endif
      res = LmakeString (BOX(l));
      memcpy (res, p, l);
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("Lclone: string2 %p %p\n", &p, p); fflush (stdout);
#endif
      break;

    case ARRAY_TAG:
    case CLOSURE_TAG:
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("Lclone: closure or array &p=%p p=%p ebp=%p\n", &p, p, ebp); fflush (stdout);
#endif
      obj = (data*) alloc (sizeof(int) * (l+1));
      memcpy (obj, TO_DATA(p), sizeof(int) * (l+1));
      res = (void*) (obj->contents);
      break;

    case SEXP_TAG:
#ifdef DEBUG_PRINT
      print_indent (); printf ("Lclone: sexp\n"); fflush (stdout);
#endif
      sobj = (sexp*) alloc (sizeof(int) * (l+2));
      memcpy (sobj, TO_SEXP(p), sizeof(int) * (l+2));
      res = (void*) sobj->contents.contents;
      break;

    default:
      failure ("invalid tag %d in clone *****\n", t);
    }
    pop_extra_root (&p);
  }
#ifdef DEBUG_PRINT
  print_indent (); printf ("Lclone ends1\n"); fflush (stdout);
#endif

  __post_gc ();
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("Lclone ends2\n"); fflush (stdout);
  indent--;
#endif
  return res;
}

// The hash of the shared runtime on x86-32, so that hash gives the same values with -32 and
// -m32-legacy (and the hash tables of the standard library the same layouts). One step of hashing,
// as in FNV-1a, but a word at a time: the multiplication spreads the bits of x upwards, and
// hash_finish brings the upper bits down into the ones that the result keeps
# define HASH_DEPTH 3
# define HASH_PRIME 0x01000193u
# define HASH_APPEND(acc, x) ((((unsigned) (acc)) ^ (unsigned) (x)) * HASH_PRIME)

// The finalizer of MurmurHash3: every bit of h affects every bit of the result
static unsigned hash_finish (unsigned h) {
  h ^= h >> 16;
  h *= 0x85ebca6bu;
  h ^= h >> 13;
  h *= 0xc2b2ae35u;
  h ^= h >> 16;
  return h;
}

// The hash of the name of a tag, of its n bytes, appended one at a time, and finished, as in the
// shared runtime: it depends on the name only, not on the address of the tag
static unsigned tag_name_hash (const char *name, size_t n) {
  unsigned h = 0;

  for (size_t i = 0; i < n; i++) h = HASH_APPEND(h, (unsigned char) name[i]);
  return hash_finish (h);
}

// tagHash (s): the hash of the name s of a tag, of all its bytes, which hash takes into that of an
// S-expression with this tag (here in 22 bits, as hash gives its result)
extern int LtagHash (char *s) {
  ASSERT_STRING("tagHash", s);

  return BOX(0x3fffff & tag_name_hash (s, LEN(TO_DATA(s)->tag)));
}

static unsigned inner_hash (int depth, unsigned acc, void *p) {
  if (depth > HASH_DEPTH) return acc;

  if (UNBOXED(p)) return HASH_APPEND(acc, UNBOX(p));
  else if (is_valid_heap_pointer (p)) {
    data *a = TO_DATA(p);
    int t = TAG(a->tag), l = LEN(a->tag), i;

    acc = HASH_APPEND(acc, t);
    acc = HASH_APPEND(acc, l);

    switch (t) {
    case STRING_TAG: {
      char *p = a->contents;

      for (i = 0; i < l; i++) {
        int n = (int) *p++;
	acc = HASH_APPEND(acc, n);
      }

      return acc;
    }

    case CLOSURE_TAG:
      acc = HASH_APPEND(acc, ((void**) a->contents)[0]);
      i = 1;
      break;

    case ARRAY_TAG:
      i = 0;
      break;

    case SEXP_TAG:
      // the name of the tag, not its address
      acc = HASH_APPEND(acc, tag_name_hash (SEXP_TAG_OF(p), strlen (SEXP_TAG_OF(p))));
      i = 0;
      break;

    default:
      failure ("invalid data_header %d in hash *****\n", t);
    }

    for (; i<l; i++)
      acc = inner_hash (depth+1, acc, ((void**) a->contents)[i]);

    return acc;
  }
  else return HASH_APPEND(acc, p);
}

// The integers of Lama on this platform: a value is boxed in a word with one bit less
#define LAMA_INT_MAX (INT_MAX >> 1)
#define LAMA_INT_MIN (-LAMA_INT_MAX - 1)

// Parses a decimal integer as scanf's "%d" does: blanks, an optional sign, digits. Returns 0 if there
// are no digits, -1 if the number is outside the range of the integers of Lama, 1 otherwise, with the
// number in *n; *num and *len delimit the sign and the digits
static int parse_lama_int (const char *s, int *n, const char **num, int *len) {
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
  *n = neg ? -(int)(m - 1) - 1 : (int)m;
  return 1;
}

// 0 for a string that does not start with a number; a number outside the range of the integers fails,
// as in the shared runtime
extern void* LstringInt (char *b) {
  int         n = 0, len;
  const char *num;

  ASSERT_STRING("stringInt", b);

  int r = parse_lama_int (b, &n, &num, &len);

  if (r < 0) failure ("stringInt: integer %.*s is out of range\n", len, num);
  return (void*) BOX(r > 0 ? n : 0);
}

extern int Lhash (void *p) {
  return BOX(0x3fffff & hash_finish (inner_hash (0, 0, p)));
}

extern int LflatCompare (void *p, void *q) {
  if (UNBOXED(p)) {
    if (UNBOXED(q)) return box_diff (UNBOX(p), UNBOX(q));
    return BOX(-1);
  }
  else if (!UNBOXED(q)) return box_diff ((int) p, (int) q);
  else return BOX(1);
}

// Compares strings a and b of lengths la and lb, which may contain '\0', as strcmp compares strings
// without it: the result is the difference of the first different bytes, the shorter string being
// followed by a '\0'; but a string is greater than its proper prefix even if a '\0' follows it. As in
// the shared runtime
static int compare_strings (const char *a, int la, const char *b, int lb) {
  int n = la < lb ? la : lb, i;

  for (i = 0; i < n; i++)
    if (a[i] != b[i]) return (int) (unsigned char) a[i] - (int) (unsigned char) b[i];

  if (la == lb) return 0;
  if (la < lb) return b[la] ? -(int) (unsigned char) b[la] : -1;
  return a[lb] ? (int) (unsigned char) a[lb] : 1;
}

// As in the shared runtime, the last fields of two aggregates are compared in the loop, not by a
// recursive call: long chains, such as lists, do not overflow the C stack
extern int Lcompare (void *p, void *q) {
# define COMPARE_AND_RETURN(x,y) do if ((x) != (y)) return box_diff ((int) (x), (int) (y)); while (0)

  for (;;) {
    if (p == q) return BOX(0);

    if (UNBOXED(p)) {
      if (UNBOXED(q)) return box_diff (UNBOX(p), UNBOX(q));
      else return BOX(-1);
    }
    else if (UNBOXED(q)) return BOX(1);

    if (!is_valid_heap_pointer (p)) {
      if (is_valid_heap_pointer (q)) return BOX(1);
      else return box_diff ((int) p, (int) q);
    }
    else if (!is_valid_heap_pointer (q)) return BOX(-1);

    data *a = TO_DATA(p), *b = TO_DATA(q);
    int ta = TAG(a->tag), tb = TAG(b->tag);
    int la = LEN(a->tag), lb = LEN(b->tag);
    int i;

    COMPARE_AND_RETURN (ta, tb);

    switch (ta) {
    case STRING_TAG:
      return BOX(compare_strings (a->contents, la, b->contents, lb));

    case CLOSURE_TAG:
      COMPARE_AND_RETURN (((void**) a->contents)[0], ((void**) b->contents)[0]);
      COMPARE_AND_RETURN (la, lb);
      i = 1;
      break;

    case ARRAY_TAG:
      COMPARE_AND_RETURN (la, lb);
      i = 0;
      break;

    case SEXP_TAG:
      // the names are compared only for different tags: the same tag costs one comparison
      if (SEXP_TAG_OF(p) != SEXP_TAG_OF(q))
        return BOX(compare_tags (SEXP_TAG_OF(p), SEXP_TAG_OF(q)));
      COMPARE_AND_RETURN (la, lb);
      i = 0;
      break;

    default:
      failure ("invalid data_header %d in compare *****\n", ta);
    }

    if (i >= la) return BOX(0);

    // the result of Lcompare is boxed already
    for (; i < la - 1; i++) {
      int c = Lcompare (((void**) a->contents)[i], ((void**) b->contents)[i]);
      if (c != BOX(0)) return c;
    }

    p = ((void**) a->contents)[la - 1];
    q = ((void**) b->contents)[la - 1];
  }
# undef COMPARE_AND_RETURN
}

/* The comparison of the built-in operator "=" (x = y if Bcompare (x, y) is 0), which the compiler
   calls by this name: a function of the program may be named compare and have the label Lcompare */
extern int Bcompare (void *p, void *q) { return Lcompare (p, q); }

extern void* Belem (void *p, int i) {
  data *a = (data *)BOX(NULL);

  ASSERT_BOXED(".elem:1", p);
  ASSERT_UNBOXED(".elem:2", i);

  a = TO_DATA(p);
  i = UNBOX(i);

  // as in the shared runtime; a negative index is a large unsigned one
  if ((unsigned) i >= LEN(a->tag))
    failure ("index %d out of bounds [0, %u)\n", i, LEN(a->tag));

  /* a byte of a string is a number from 0 to 255: char is signed on x86 */
  if (TAG(a->tag) == STRING_TAG) {
    return (void*) BOX((unsigned char) a->contents[i]);
  }

  return (void*) ((int*) a->contents)[i];
}

extern void* LmakeArray (int length) {
  data *r;
  int n, *p;

  ASSERT_UNBOXED("makeArray:1", length);

  __pre_gc ();

  n = UNBOX(length);
  if (n < 0) failure ("makeArray: negative length %d\n", n);
  check_len (n, "array");
  r = (data*) alloc (sizeof(int) * (n+1));

  r->tag = ARRAY_TAG | (n << 3);

  p = (int*) r->contents;
  while (n--) *p++ = BOX(0);

  __post_gc ();

  return r->contents;
}

extern void* LmakeString (int length) {
  int   n = UNBOX(length);
  data *r;

  ASSERT_UNBOXED("makeString", length);

  if (n < 0) failure ("makeString: negative length %d\n", n);
  check_len (n, "string");

  __pre_gc () ;

  // the contents are zero bytes, as in the shared runtime: the collector allocates in memory which
  // no object has used since the space was mapped
  r = (data*) alloc (n + 1 + sizeof (int));

  r->tag = STRING_TAG | (n << 3);

  __post_gc();

  return r->contents;
}

extern void* Bstring (void *p) {
  int   n = strlen (p);
  data *s = NULL;

  __pre_gc ();
#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("Bstring: call LmakeString %s %p %p %p %i\n", p, &p, p, s, n);
  fflush(stdout);
#endif
  push_extra_root (&p);
  s = LmakeString (BOX(n));
  pop_extra_root(&p);
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("\tBstring: call strncpy: %p %p %p %i\n", &p, p, s, n); fflush(stdout);
#endif
  strncpy ((char*)s, p, n + 1);
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("\tBstring: ends\n"); fflush(stdout);
  indent--;
#endif
  __post_gc ();

  return s;
}

extern void* Lstringcat (void *p) {
  void *s;

  /* ASSERT_BOXED("stringcat", p); */

  __pre_gc ();

  createStringBuf ();
  stringcat (p);

  push_extra_root(&p);
  s = stringBufToLama ();
  pop_extra_root(&p);

  deleteStringBuf ();

  __post_gc ();

  return s;
}

extern void* Lstring (void *p) {
  void *s = (void *) BOX (NULL);

  __pre_gc () ;

  createStringBuf ();
  printValue (p);

  push_extra_root(&p);
  s = stringBufToLama ();
  pop_extra_root(&p);

  deleteStringBuf ();

  __post_gc ();

  return s;
}

extern void* Bclosure (int bn, void *entry, ...) {
  va_list args;
  int     i, ai;
  register int * ebp asm ("ebp");
  size_t  *argss;
  data    *r;
  int     n = UNBOX(bn);

  __pre_gc ();
#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("Bclosure: create n = %d\n", n); fflush(stdout);
#endif
  argss = (ebp + 12);
  for (i = 0; i<n; i++, argss++) {
    push_extra_root ((void**)argss);
  }

  r = (data*) alloc (sizeof(int) * (n+2));

  r->tag = CLOSURE_TAG | ((n + 1) << 3);
  ((void**) r->contents)[0] = entry;

  va_start(args, entry);

  for (i = 0; i<n; i++) {
    ai = va_arg(args, int);
    ((int*)r->contents)[i+1] = ai;
  }

  va_end(args);

  __post_gc();

  argss--;
  for (i = 0; i<n; i++, argss--) {
    pop_extra_root ((void**)argss);
  }

#ifdef DEBUG_PRINT
  print_indent ();
  printf ("Bclosure: ends\n", n); fflush(stdout);
  indent--;
#endif

  return r->contents;
}

extern void* Barray (int bn, ...) {
  va_list args;
  int     i, ai;
  data    *r;
  int     n = UNBOX(bn);

  __pre_gc ();

#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("Barray: create n = %d\n", n); fflush(stdout);
#endif
  r = (data*) alloc (sizeof(int) * (n+1));

  r->tag = ARRAY_TAG | (n << 3);

  va_start(args, bn);

  for (i = 0; i<n; i++) {
    ai = va_arg(args, int);
    ((int*)r->contents)[i] = ai;
  }

  va_end(args);

  __post_gc();
#ifdef DEBUG_PRINT
  indent--;
#endif
  return r->contents;
}

extern void* Bsexp (int bn, ...) {
  va_list args;
  int     i;
  int     ai;
  size_t *p;
  sexp   *r;
  data   *d;
  int n = UNBOX(bn);

  __pre_gc () ;

#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf("Bsexp: allocate %zu!\n",sizeof(int) * (n+1)); fflush (stdout);
#endif
  r = (sexp*) alloc (sizeof(int) * (n+1));
  d = &(r->contents);
  r->tag = 0;

  d->tag = SEXP_TAG | ((n-1) << 3);

  va_start(args, bn);

  for (i=0; i<n-1; i++) {
    ai = va_arg(args, int);

    p = (size_t*) ai;
    ((int*)d->contents)[i] = ai;
  }

  // the tag, the address of its name, is not a value of Lama
  r->tag = va_arg(args, int);

#ifdef DEBUG_PRINT
  print_indent ();
  printf("Bsexp: ends\n"); fflush (stdout);
  indent--;
#endif

  va_end(args);

  __post_gc();

  return d->contents;
}

extern int Btag (void *d, int t, int n) {
  data *r;

  if (UNBOXED(d)) return BOX(0);
  else {
    r = TO_DATA(d);
    return BOX(TAG(r->tag) == SEXP_TAG && TO_SEXP(d)->tag == t && LEN(r->tag) == UNBOX(n));
  }
}

extern int Barray_patt (void *d, int n) {
  data *r;

  if (UNBOXED(d)) return BOX(0);
  else {
    r = TO_DATA(d);
    return BOX(TAG(r->tag) == ARRAY_TAG && LEN(r->tag) == UNBOX(n));
  }
}

extern int Bstring_patt (void *x, void *y) {
  data *rx = (data *) BOX (NULL),
       *ry = (data *) BOX (NULL);

  ASSERT_STRING(".string_patt:2", y);

  if (UNBOXED(x)) return BOX(0);
  else {
    rx = TO_DATA(x); ry = TO_DATA(y);

    if (TAG(rx->tag) != STRING_TAG) return BOX(0);

    return BOX(LEN(rx->tag) == LEN(ry->tag) && memcmp (rx->contents, ry->contents, LEN(rx->tag)) == 0);
  }
}

extern int Bclosure_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->tag) == CLOSURE_TAG);
}

extern int Bboxed_patt (void *x) {
  return BOX(UNBOXED(x) ? 0 : 1);
}

extern int Bunboxed_patt (void *x) {
  return BOX(UNBOXED(x) ? 1 : 0);
}

extern int Barray_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->tag) == ARRAY_TAG);
}

extern int Bstring_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->tag) == STRING_TAG);
}

extern int Bsexp_tag_patt (void *x) {
  if (UNBOXED(x)) return BOX(0);

  return BOX(TAG(TO_DATA(x)->tag) == SEXP_TAG);
}

// x[i] := v, as in the shared runtime: the index is an integer, and the element 0 of a closure, its
// code, can not be assigned
extern void* Bsta (void *v, int i, void *x) {
  ASSERT_UNBOXED(".sta:2", i);
  ASSERT_BOXED(".sta:3", x);

  // as in Belem
  if ((unsigned) UNBOX(i) >= LEN(TO_DATA(x)->tag))
    failure ("index %d out of bounds [0, %u)\n", UNBOX(i), LEN(TO_DATA(x)->tag));

  if (TAG(TO_DATA(x)->tag) == CLOSURE_TAG && UNBOX(i) == 0)
    failure ("the element 0 of a closure, its code, can not be assigned\n");

  if (TAG(TO_DATA(x)->tag) == STRING_TAG)((char*) x)[UNBOX(i)] = (char) UNBOX(v);
  else ((int*) x)[UNBOX(i)] = (int) v;

  return v;
}

// The variadic functions printf, fprintf, sprintf, failure and assert are called through the wrappers
// Lprintf, ... in gc_runtime.s, which pass them a copy of their arguments with the integers among the
// variadic ones untagged

extern void Bfailure (char *s, ...) {
  va_list args;

  ASSERT_STRING("failure:1", s);
  va_start (args, s);
  vfailure (s, args);
}

extern void Bmatch_failure (void *v, char *fname, int line, int col) {
  createStringBuf ();
  printValue (v);
  failure ("match failure at %s:%d:%d, value '%s'\n",
	   fname, UNBOX(line), UNBOX(col), stringBuf.contents);
}

/* The native code (src/X86_32.ml, check_closure) calls a value v only if it is a closure: v is a
   multiple of the word size (a boxed integer is odd), its header, header_offset = 1 word below v,
   is in [__gc_heap_begin, __gc_heap_end), and the 3 low bits of the header are closure_tag = 7;
   otherwise it calls Bcall_failure (v). Objects are allocated in whole words from the start of the
   from-space */
_Static_assert (sizeof (void*) == sizeof (int) && sizeof (size_t) == sizeof (int),
                "the legacy runtime is for x86-32");
_Static_assert (offsetof (data, tag) == 0 && offsetof (data, contents) == sizeof (int),
                "the native code reads the header of a closure 1 word below its contents");
_Static_assert (CLOSURE_TAG == 7, "the native code checks that the 3 low bits of the header of a closure are 7");

/* A call of a value that is not a closure, as in the shared runtime */
extern void Bcall_failure (void *v) {
  createStringBuf ();
  printValue (v);
  failure ("called value is not a function: %s\n", stringBuf.contents);
}

extern void* /*Lstrcat*/ Li__Infix_4343 (void *a, void *b) {
  data *da = (data*) BOX (NULL);
  data *db = (data*) BOX (NULL);
  data *d  = (data*) BOX (NULL);

  ASSERT_STRING("++:1", a);
  ASSERT_STRING("++:2", b);

  da = TO_DATA(a);
  db = TO_DATA(b);

  check_len (LEN(da->tag) + LEN(db->tag), "string");

  __pre_gc () ;

  push_extra_root (&a);
  push_extra_root (&b);
  d  = (data *) alloc (sizeof(int) + LEN(da->tag) + LEN(db->tag) + 1);
  pop_extra_root (&b);
  pop_extra_root (&a);

  da = TO_DATA(a);
  db = TO_DATA(b);

  d->tag = STRING_TAG | ((LEN(da->tag) + LEN(db->tag)) << 3);

  memcpy (d->contents               , da->contents, LEN(da->tag));
  memcpy (d->contents + LEN(da->tag), db->contents, LEN(db->tag));

  d->contents[LEN(da->tag) + LEN(db->tag)] = 0;

  __post_gc();

  return d->contents;
}

// the arguments are used before the result is allocated
extern void* Bsprintf (char * fmt, ...) {
  va_list args;
  void *s;

  ASSERT_STRING("sprintf:1", fmt);

  va_start (args, fmt);

  createStringBuf ();

  vprintStringBuf (fmt, args);

  va_end (args);

  __pre_gc ();

  s = stringBufToLama ();

  __post_gc ();

  deleteStringBuf ();

  return s;
}

extern void* LgetEnv (char *var) {
  ASSERT_STRING("getEnv", var);

  char *e = getenv (var);
  void *s;

  if (e == NULL)
    return (void*) BOX(0);

  __pre_gc ();

  s = Bstring (e);

  __post_gc ();

  return s;
}

extern int Lsystem (char *cmd) {
  ASSERT_STRING("system", cmd);

  return BOX (system (cmd));
}

// printf, fprintf, fclose and fwrite return 0, as write does, and as in the shared runtime: every
// call in Lama has a value
extern int Bfprintf (FILE *f, char *s, ...) {
  va_list args;

  ASSERT_BOXED("fprintf:1", f);
  ASSERT_STRING("fprintf:2", s);

  va_start (args, s);

  if (vfprintf (f, s, args) < 0) {
    failure ("fprintf (...): %s\n", strerror (errno));
  }

  va_end (args);

  return BOX(0);
}

extern int Bprintf (char *s, ...) {
  va_list args;

  ASSERT_STRING("printf:1", s);

  va_start (args, s);

  if (vprintf (s, args) < 0) {
    failure ("printf (...): %s\n", strerror (errno));
  }

  va_end (args);

  fflush (stdout);

  return BOX(0);
}

// A failure of a function of files on the file fname, as in the shared runtime: closes the file f,
// unless it is NULL, and reports the error of the C library, whose errno fclose may change
static void file_failure (const char *fun, const char *fname, FILE *f) {
  int err = errno;

  if (f) fclose (f);
  failure ("%s (\"%s\"): %s\n", fun, fname, strerror (err));
}

extern FILE* Lfopen (char *f, char *m) {
  FILE* h;

  ASSERT_STRING("fopen:1", f);
  ASSERT_STRING("fopen:2", m);

  h = fopen (f, m);

  if (h)
    return h;

  failure ("fopen (\"%s\", \"%s\"): %s\n", f, m, strerror (errno));
}

extern int Lfclose (FILE *f) {
  ASSERT_BOXED("fclose", f);

  // the output of fprintf, which the stream buffers, is written here, and that can fail (ENOSPC)
  if (fclose (f) != 0) failure ("fclose (...): %s\n", strerror (errno));

  return BOX(0);
}

// As in the shared runtime: a line, also an empty one, without its newline, with all its bytes, or 0
// at the end of the input
extern void* LreadLine () {
  char   *buf = NULL;
  size_t  cap = 0;
  ssize_t n   = getline (&buf, &cap, stdin);
  void   *s;

  if (ferror (stdin) || (n < 0 && !feof (stdin))) failure ("readLine (): %s\n", strerror (errno));

  if (n < 0) {
    free (buf);
    return (void*) BOX (0);
  }

  if (n > 0 && buf[n - 1] == '\n') n--;

  // __pre_gc here keeps the words of this frame out of the scan of the stack (buf is malloc'd: no
  // value in the heap is live across the allocation)
  __pre_gc ();

  s = LmakeString (BOX(n));

  __post_gc ();

  memcpy (s, buf, n);

  free (buf);
  return s;
}

extern void* Lfread (char *fname) {
  FILE   *f;
  char   *buf = NULL;
  void   *s;
  size_t  n = 0, cap = 0;

  ASSERT_STRING("fread", fname);

  if (!(f = fopen (fname, "r"))) file_failure ("fread", fname, NULL);

  // As in the shared runtime, the file is read up to its end, into a buffer: the size that fseek
  // and ftell give is not that of the contents for a file of /proc or /sys, there is none for a
  // pipe, and for a directory, which fopen opens but which cannot be read (EISDIR), it is anything
  // (LONG_MAX on ext4). The capacity stops doubling before it wraps around: realloc fails then.
  do {
    if (n == cap) {
      char *b = realloc (buf, cap = cap == 0 ? BUFSIZ : cap > SIZE_MAX / 2 ? SIZE_MAX : 2 * cap);

      if (!b) {
        free (buf);
        fclose (f);
        failure ("fread (\"%s\"): out of memory\n", fname);
      }
      buf = b;
    }
    n += fread (buf + n, 1, cap - n, f);
  } while (!feof (f) && !ferror (f));

  if (ferror (f)) {
    int err = errno;

    free (buf);
    errno = err;
    file_failure ("fread", fname, f);
  }

  fclose (f);
  check_len (n, "string");

  // __pre_gc keeps the words of this frame out of the scan of the stack: the buffer is not in the
  // heap, and no value in the heap is live across the allocation
  __pre_gc ();

  s = LmakeString (BOX(n));

  __post_gc ();

  memcpy (s, buf, n);
  free (buf);

  return s;
}

extern int Lfwrite (char *fname, char *contents) {
  FILE     *f;
  unsigned  n;

  ASSERT_STRING("fwrite:1", fname);
  ASSERT_STRING("fwrite:2", contents);

  n = LEN(TO_DATA(contents)->tag);

  // as in the shared runtime, every failure closes the file and reports the error of the call
  if (!(f = fopen (fname, "w"))) file_failure ("fwrite", fname, NULL);
  if (fwrite (contents, 1, n, f) != n) file_failure ("fwrite", fname, f);
  // the stream buffers the contents, and fclose writes them: that can fail too (ENOSPC)
  if (fclose (f) != 0) file_failure ("fwrite", fname, NULL);

  return BOX(0);
}

extern void* Lfexists (char *fname) {
  FILE *f;

  ASSERT_STRING("fexists", fname);

  f = fopen (fname, "r");

  if (f) {
    fclose (f);
    return (void*) BOX(1);
  }

  return (void*) BOX(0);
}

extern void* Lfst (void *v) {
  return Belem (v, BOX(0));
}

extern void* Lsnd (void *v) {
  return Belem (v, BOX(1));
}

extern void* Lhd (void *v) {
  return Belem (v, BOX(0));
}

extern void* Ltl (void *v) {
  return Belem (v, BOX(1));
}

/* Lread is an implementation of the "read" construct: as in the shared runtime, it reads blanks, an
   optional sign and digits, as many as there are, from the standard input, as scanf's "%d" does; a
   missing or an out-of-range integer fails */
extern int Lread () {
  int         result = 0, len, c;
  const char *num;
  size_t      size = 32, used = 0;
  char       *buf  = malloc (size);

  printf (" > ");
  fflush (stdout);
  if (!buf) failure ("read: out of memory\n");
  while ((c = getchar ()) != EOF && isspace (c));
  while (c != EOF && (isdigit (c) || (used == 0 && (c == '-' || c == '+')))) {
    if (used + 1 >= size && !(buf = realloc (buf, size *= 2))) failure ("read: out of memory\n");
    buf[used++] = (char) c;
    c = getchar ();
  }
  if (c != EOF) ungetc (c, stdin);
  buf[used] = 0;

  int r = parse_lama_int (buf, &result, &num, &len);

  if (r == 0) failure ("read: integer expected\n");
  if (r < 0)  failure ("read: integer %.*s is out of range\n", len, num);
  free (buf);
  return BOX(result);
}

/* Lwrite is an implementation of the "write" construct */
extern int Lwrite (int n) {
  printf ("%d\n", UNBOX(n));
  fflush (stdout);

  return BOX(0);
}

extern int Lrandom (int n) {
  ASSERT_UNBOXED("Lrandom, 0", n);

  if (UNBOX(n) <= 0) {
    failure ("invalid range in random: %d\n", UNBOX(n));
  }

  return BOX (random () % UNBOX(n));
}

extern int Ltime () {
  struct timespec t;

  clock_gettime (CLOCK_MONOTONIC_RAW, &t);

  // the reading in microseconds wraps around within the integers, as in the shared runtime on x86-32
  // (see the specification of time): computed without a signed overflow
  return BOX((unsigned) t.tv_sec * 1000000u + (unsigned) (t.tv_nsec / 1000));
}

extern void set_args (int argc, char *argv[]) {
  data *a;
  int n = argc, *p = NULL;
  int i;

  __pre_gc ();

#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("set_args: call: n=%i &p=%p p=%p: ", n, &p, p); fflush(stdout);
  for (i = 0; i < n; i++)
    printf("%s ", argv[i]);
  printf("EE\n");
#endif

  p = LmakeArray (BOX(n));
  push_extra_root ((void**)&p);

  for (i=0; i<n; i++) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("set_args: iteration %i %p %p ->\n", i, &p, p); fflush(stdout);
#endif
    // p is read after Bstring: the allocation may move the array
    int s = (int) Bstring (argv[i]);
    ((int*)p) [i] = s;
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("set_args: iteration %i <- %p %p\n", i, &p, p); fflush(stdout);
#endif
  }

  pop_extra_root ((void**)&p);
  __post_gc ();

  global_sysargs = p;
  push_extra_root ((void**)&global_sysargs);
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("set_args: end\n", n, &p, p); fflush(stdout);
  indent--;
#endif
}

/* GC starts here */

static int enable_GC = 1;

extern int LenableGC () {
  enable_GC = 1;
  return BOX(0);
}

extern int LdisableGC () {
  enable_GC = 0;
  return BOX(0);
}

extern const size_t __start_custom_data, __stop_custom_data;

# ifdef __ENABLE_GC__

extern void __gc_init ();

# else

# define __gc_init __gc_init_subst
void __gc_init_subst () {}

# endif

extern void __gc_root_scan_stack ();

/* ======================================== */
/*           Mark-and-copy                  */
/* ======================================== */

//static size_t SPACE_SIZE = 16;
static size_t SPACE_SIZE = 256 * 1024 * 1024;
// static size_t SPACE_SIZE = 128;
// static size_t SPACE_SIZE = 1024 * 1024;

// unmaps the whole space: its size is in words
static int free_pool (pool * p) {
  size_t *a = p->begin, b = p->size;
  p->begin   = NULL;
  p->size    = 0;
  p->end     = NULL;
  p->current = NULL;
  return munmap((void *)a, b * sizeof (size_t));
}

static void init_to_space (int flag) {
  size_t space_size = 0;
  if (flag) SPACE_SIZE = SPACE_SIZE << 1;
  space_size     = SPACE_SIZE * sizeof(size_t);
  to_space.begin = mmap (NULL, space_size, PROT_READ | PROT_WRITE,
			 MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
  if (to_space.begin == MAP_FAILED) {
    perror ("EROOR: init_to_space: mmap failed\n");
    exit   (1);
  }
  to_space.current = to_space.begin;
  to_space.end     = to_space.begin + SPACE_SIZE;
  to_space.size    = SPACE_SIZE;
}

static void gc_swap_spaces (void) {
#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("gc_swap_spaces\n"); fflush (stdout);
#endif
  free_pool (&from_space);
  from_space.begin   = to_space.begin;
  from_space.current = current;
  from_space.end     = to_space.end;
  from_space.size    = to_space.size;
  to_space.begin   = NULL;
  to_space.current = NULL;
  to_space.end     = NULL;
  to_space.size    = 0;
  publish_heap_bounds ();
#ifdef DEBUG_PRINT
  indent--;
#endif
}

# define IS_VALID_HEAP_POINTER(p)\
  (!UNBOXED(p) &&		 \
   (size_t)from_space.begin <= (size_t)p &&	 \
   (size_t)from_space.end   >  (size_t)p)

# define IN_PASSIVE_SPACE(p)	\
  ((size_t)to_space.begin <= (size_t)p	&&	\
   (size_t)to_space.end   >  (size_t)p)

# define IS_FORWARD_PTR(p)			\
  (!UNBOXED(p) && IN_PASSIVE_SPACE(p))

int is_valid_heap_pointer (void *p)  {
  return IS_VALID_HEAP_POINTER(p);
}

extern size_t * gc_copy (size_t *obj);

// The fields of the objects copied which are still to be copied themselves: gc_copy does not copy
// them at once, by a recursive call, which overflowed the C stack on a long list, but leaves them
// here, and gc_test_and_copy_root copies them in a loop (each copy may leave more)
typedef struct {
  size_t *where, *from;
  int     len;
} pending_fields;

static pending_fields *pending;
static size_t          npending, cpending;

static void push_pending (size_t *where, size_t *from, int len) {
  if (len == 0) return;
  if (npending == cpending) {
    cpending = cpending ? 2 * cpending : 1024;
    pending  = (pending_fields*) realloc (pending, cpending * sizeof (pending_fields));
    if (pending == NULL) {
      perror ("ERROR: gc: out of memory\n");
      exit (1);
    }
  }
  pending[npending].where = where;
  pending[npending].from  = from;
  pending[npending].len   = len;
  npending++;
}

static void copy_elements (size_t *where, size_t *from, int len);

static void copy_pending (void) {
  while (npending) {
    pending_fields f = pending[--npending];

    copy_elements (f.where, f.from, f.len);
  }
}

static void copy_elements (size_t *where, size_t *from, int len) {
  int    i = 0;
  void * p = NULL;
#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("copy_elements: start; len = %d\n", len); fflush (stdout);
#endif
  for (i = 0; i < len; i++) {
    size_t elem = from[i];
    if (!IS_VALID_HEAP_POINTER(elem)) {
      *where = elem;
      where++;
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("copy_elements: copy NON ptr: %zu %p \n", elem, elem); fflush (stdout);
#endif
    }
    else {
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("copy_elements: fix element: %p -> %p\n", elem, *where);
      fflush (stdout);
#endif
      p = gc_copy ((size_t*) elem);
      *where = (size_t) p;
      where ++;
    }
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("copy_elements: iteration end: where = %p, *where = %p, i = %d, \
             len = %d\n", where, *where, i, len); fflush (stdout);
#endif

  }
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("\tcopy_elements: end\n"); fflush (stdout);
  indent--;
#endif

}

static int extend_spaces (void) {
  void *p = (void *) BOX (NULL);
  size_t old_space_size = SPACE_SIZE        * sizeof(size_t),
         new_space_size = (SPACE_SIZE << 1) * sizeof(size_t);
  p = mremap(to_space.begin, old_space_size, new_space_size, 0);
#ifdef DEBUG_PRINT
  indent++; print_indent ();
#endif
  if (p == MAP_FAILED) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("extend: extend_spaces: mremap failed\n"); fflush (stdout);
#endif
    return 1;
  }
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("extend: %p %p %p %p\n", p, to_space.begin, to_space.end, current);
  fflush (stdout);
  indent--;
#endif
  to_space.end    += SPACE_SIZE;
  SPACE_SIZE      =  SPACE_SIZE << 1;
  to_space.size   =  SPACE_SIZE;
  return 0;
}

extern size_t * gc_copy (size_t *obj) {
  data   *d    = TO_DATA(obj);
  sexp   *s    = NULL;
  size_t *copy = NULL;
  int     i    = 0;
#ifdef DEBUG_PRINT
  int len1, len2, len3;
  void * objj;
  void * newobjj = (void*)current;
  indent++; print_indent ();
  printf ("gc_copy: %p cur = %p starts\n", obj, current);
  fflush (stdout);
#endif

  if (!IS_VALID_HEAP_POINTER(obj)) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc_copy: invalid ptr: %p\n", obj); fflush (stdout);
    indent--;
#endif
    return obj;
  }

  if (!IN_PASSIVE_SPACE(current) && current != to_space.end) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf("ERROR: gc_copy: out-of-space %p %p %p\n",
	   current, to_space.begin, to_space.end);
    fflush(stdout);
#endif
    perror("ERROR: gc_copy: out-of-space\n");
    exit (1);
  }

  if (IS_FORWARD_PTR(d->tag)) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc_copy: IS_FORWARD_PTR: return! %p -> %p\n", obj, (size_t *) d->tag);
    fflush(stdout);
    indent--;
#endif
    return (size_t *) d->tag;
  }

  copy = current;
#ifdef DEBUG_PRINT
  objj = d;
#endif
  switch (TAG(d->tag)) {
    case CLOSURE_TAG:
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("gc_copy:closure_tag; len =  %zu\n", LEN(d->tag)); fflush (stdout);
#endif
      i = LEN(d->tag);
      // current += LEN(d->tag) + 1;
      // current += ((LEN(d->tag) + 1) * sizeof(int) -1) / sizeof(size_t) + 1;
      current += i+1;
      *copy = d->tag;
      copy++;
      d->tag = (int) copy;
      push_pending (copy, obj, i);
      break;

    case ARRAY_TAG:
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("gc_copy:array_tag; len =  %zu\n", LEN(d->tag)); fflush (stdout);
#endif
      current += ((LEN(d->tag) + 1) * sizeof (int) - 1) / sizeof (size_t) + 1;
      *copy = d->tag;
      copy++;
      i = LEN(d->tag);
      d->tag = (int) copy;
      push_pending (copy, obj, i);
      break;

    case STRING_TAG:
#ifdef DEBUG_PRINT
      print_indent ();
      printf ("gc_copy:string_tag; len = %d\n", LEN(d->tag) + 1); fflush (stdout);
#endif
      current += (LEN(d->tag) + sizeof(int)) / sizeof(size_t) + 1;
      *copy = d->tag;
      copy++;
      d->tag = (int) copy;
      // all the bytes and the terminating '\0': the contents may contain '\0' too
      memcpy ((char*)&copy[0], (char*) obj, LEN(*(copy - 1)) + 1);
      break;

  case SEXP_TAG  :
      s = TO_SEXP(obj);
#ifdef DEBUG_PRINT
      objj = s;
      len1 = LEN(s->contents.tag);
      len2 = LEN(s->tag);
      len3 = LEN(d->tag);
      print_indent ();
      printf ("gc_copy:sexp_tag; len1 = %li, len2=%li, len3 = %li\n",
	      len1, len2, len3);
      fflush (stdout);
#endif
      i = LEN(s->contents.tag);
      current += i + 2;
      // the tag, the address of the name of the constructor, out of the heap, as it is
      *copy = s->tag;
      copy++;
      *copy = d->tag;
      copy++;
      d->tag = (int) copy;
      push_pending (copy, obj, i);
      break;

  default:
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("ERROR: gc_copy: weird tag: %p", TAG(d->tag)); fflush (stdout);
    indent--;
#endif
    perror ("ERROR: gc_copy: weird tag");
    exit (1);
    return (obj);
  }
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("gc_copy: %p(%p) -> %p (%p); new-current = %p\n",
	  obj, objj, copy, newobjj, current);
  fflush (stdout);
  indent--;
#endif
  return copy;
}

extern void gc_test_and_copy_root (size_t ** root) {
#ifdef DEBUG_PRINT
    indent++;
#endif
  if (IS_VALID_HEAP_POINTER(*root)) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc_test_and_copy_root: root %p top=%p bot=%p  *root %p \n", root, __gc_stack_top, __gc_stack_bottom, *root);
    fflush (stdout);
#endif
    *root = gc_copy (*root);
    copy_pending ();
  }
#ifdef DEBUG_PRINT
  else {
    print_indent ();
    printf ("gc_test_and_copy_root: INVALID HEAP POINTER root %p  *root %p\n", root, *root);
    fflush (stdout);
  }
  indent--;
#endif
}

extern void gc_root_scan_data (void) {
  size_t * p = (size_t*)&__start_custom_data;
  while  (p < (size_t*)&__stop_custom_data) {
    gc_test_and_copy_root ((size_t**)p);
    p++;
  }
}

static inline void init_extra_roots (void) {
  extra_roots.current_free = 0;
}

// The handler of SIGSEGV, as in the shared runtime (runtime/gc.c). It runs on a stack of its own, so
// that it runs when the stack has overflowed. A stack overflow is a fault at an address near the
// stack pointer: a push or a call, or a write into a new frame, where the stack cannot grow any more
// (the stack above the stack pointer is in use, so it does not fault). It is reported as the virtual
// machine reports it, and the program exits with 255, flushing its output, as failure does. Any
// other fault prints a best-effort backtrace, then lets the default action terminate the process
// with SIGSEGV. backtrace is not async-signal-safe on its first call (it may load the unwinder), so
// __init calls it once in advance.
# define STACK_OVERFLOW_DISTANCE (64 * 1024)

static char segv_stack[64 * 1024];

static void segv_handler (int sig, siginfo_t *info, void *context) {
  static const char overflow[] = "*** FAILURE: stack overflow\n";
  static const char msg[]      = "Segmentation fault in a Lama program, backtrace:\n";
  void             *frames[32];
  uintptr_t         addr = (uintptr_t) info->si_addr,
                    sp   = (uintptr_t) ((ucontext_t*) context)->uc_mcontext.gregs[REG_ESP];

  // the distance from the stack pointer, computed so that it does not wrap around: the stack of an
  // x86-32 process may end at the top of the address space
  if (addr >= sp ? addr - sp < STACK_OVERFLOW_DISTANCE : sp - addr <= STACK_OVERFLOW_DISTANCE) {
    if (write (STDERR_FILENO, overflow, sizeof (overflow) - 1) < 0) _exit (255);
    exit (255);
  }
  if (write (STDERR_FILENO, msg, sizeof (msg) - 1) > 0) {
    backtrace_symbols_fd (frames, backtrace (frames, 32), STDERR_FILENO);
  }
  signal (sig, SIG_DFL);
  raise (sig);
}

// installs segv_handler, on its own stack
static void set_segv_handler (void) {
  stack_t          stack = {.ss_sp = segv_stack, .ss_size = sizeof (segv_stack), .ss_flags = 0};
  struct sigaction action;

  memset (&action, 0, sizeof (action));
  action.sa_sigaction = segv_handler;
  action.sa_flags     = SA_SIGINFO | SA_ONSTACK;
  sigemptyset (&action.sa_mask);
  if (sigaltstack (&stack, NULL) != 0) perror ("ERROR: __init: sigaltstack failed");
  sigaction (SIGSEGV, &action, NULL);
}

extern void __init (void) {
  size_t space_size = SPACE_SIZE * sizeof(size_t);
  void  *frames[1];

  backtrace (frames, 1);
  set_segv_handler ();

  srandom (time (NULL));

  from_space.begin = mmap (NULL, space_size, PROT_READ | PROT_WRITE,
    			   MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
  to_space.begin   = NULL;
  if (from_space.begin == MAP_FAILED) {
    perror ("EROOR: init_pool: mmap failed\n");
    exit   (1);
  }
  from_space.current = from_space.begin;
  from_space.end     = from_space.begin + SPACE_SIZE;
  from_space.size    = SPACE_SIZE;
  to_space.current   = NULL;
  to_space.end       = NULL;
  to_space.size      = 0;
  publish_heap_bounds ();
  init_extra_roots ();
}

static void* gc (size_t size) {
  if (! enable_GC) {
    failure ("GC disabled\n");
  }

  current = to_space.begin;
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("gc: current:%p; to_space.b =%p; to_space.e =%p; \
           f_space.b = %p; f_space.e = %p; __gc_stack_top=%p; __gc_stack_bottom=%p\n",
	  current, to_space.begin, to_space.end, from_space.begin, from_space.end,
	  __gc_stack_top, __gc_stack_bottom);
  fflush (stdout);
#endif
  gc_root_scan_data ();
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("gc: data is scanned\n"); fflush (stdout);
#endif
  __gc_root_scan_stack ();
  for (int i = 0; i < extra_roots.current_free; i++) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc: extra_root № %i: %p %p\n", i, extra_roots.roots[i],
	    (size_t*) extra_roots.roots[i]);
    fflush (stdout);
#endif
    gc_test_and_copy_root ((size_t**)extra_roots.roots[i]);
  }
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("gc: no more extra roots\n"); fflush (stdout);
#endif

  if (!IN_PASSIVE_SPACE(current)) {
    printf ("gc: ASSERT: !IN_PASSIVE_SPACE(current) to_begin = %p to_end = %p \
             current = %p\n", to_space.begin, to_space.end, current);
    fflush (stdout);
    perror ("ASSERT: !IN_PASSIVE_SPACE(current)\n");
    exit   (1);
  }

  // the room left is compared, not the addresses: the end of the object may be past the end of the
  // address space, where the address wraps around (see alloc)
  while (size >= (size_t) (to_space.end - current)) {
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc: pre-extend_spaces : %p %zu %p \n", current, size, to_space.end);
    fflush (stdout);
#endif
    if (extend_spaces ()) {
      gc_swap_spaces ();
      init_to_space (1);
      return gc (size);
    }
#ifdef DEBUG_PRINT
    print_indent ();
    printf ("gc: post-extend_spaces: %p %zu %p \n", current, size, to_space.end);
    fflush (stdout);
#endif
  }
  assert (IN_PASSIVE_SPACE(current));
  assert (size < (size_t) (to_space.end - current));

  gc_swap_spaces ();
  from_space.current = current + size;
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("gc: end: (allocate!) return %p; from_space.current %p; \
           from_space.end %p \n\n",
	  current, from_space.current, from_space.end);
  fflush (stdout);
  indent--;
#endif
  return (void *) current;
}

#ifdef DEBUG_PRINT
static void printFromSpace (void) {
  size_t * cur = from_space.begin, *tmp = NULL;
  data   * d   = NULL;
  sexp   * s   = NULL;
  size_t   len = 0;
  size_t   elem_number = 0;

  printf ("\nHEAP SNAPSHOT\n===================\n");
  printf ("f_begin = %p, f_end = %p,\n", from_space.begin, from_space.end);
  while (cur < from_space.current) {
    printf ("data at %p", cur);
    d  = (data *) cur;

    switch (TAG(d->tag)) {

    case STRING_TAG:
      printf ("(=>%p): STRING\n\t%s; len = %i %zu\n",
	      d->contents, d->contents,
	      LEN(d->tag), LEN(d->tag) + 1 + sizeof(int));
      fflush (stdout);
      len = (LEN(d->tag) + sizeof(int)) / sizeof(size_t) + 1;
      break;

    case CLOSURE_TAG:
      printf ("(=>%p): CLOSURE\n\t", d->contents);
      len = LEN(d->tag);
      for (int i = 0; i < len; i++) {
	int elem = ((int*)d->contents)[i];
	if (UNBOXED(elem)) printf ("%d ", elem);
	else printf ("%p ", elem);
      }
      len += 1;
      printf ("\n");
      fflush (stdout);
      break;

    case ARRAY_TAG:
      printf ("(=>%p): ARRAY\n\t", d->contents);
      len = LEN(d->tag);
      for (int i = 0; i < len; i++) {
	int elem = ((int*)d->contents)[i];
	if (UNBOXED(elem)) printf ("%d ", elem);
	else printf ("%p ", elem);
      }
      len += 1;
      printf ("\n");
      fflush (stdout);
      break;

    case SEXP_TAG:
      s = (sexp *) d;
      d = (data *) &(s->contents);
      const char * tag = (const char *) s->tag;
      printf ("(=>%p): SEXP\n\ttag(%s) ", s->contents.contents, tag);
      len = LEN(d->tag);
      tmp = (s->contents.contents);
      for (int i = 0; i < len; i++) {
	int elem = ((int*)tmp)[i];
	if (UNBOXED(elem)) printf ("%d ", UNBOX(elem));
	else printf ("%p ", elem);
      }
      len += 2;
      printf ("\n");
      fflush (stdout);
      break;

    case 0:
      printf ("\nprintFromSpace: end: %zu elements\n===================\n\n",
	      elem_number);
      return;

    default:
      printf ("\nprintFromSpace: ERROR: bad tag %d", TAG(d->tag));
      perror ("\nprintFromSpace: ERROR: bad tag");
      fflush (stdout);
      exit   (1);
    }
    cur += len;
    printf ("len = %zu, new cur = %p\n", len, cur);
    elem_number++;
  }
  printf ("\nprintFromSpace: end: the whole space is printed:\
            %zu elements\n===================\n\n", elem_number);
  fflush (stdout);
}
#endif

#ifdef __ENABLE_GC__
// alloc: allocates `size` bytes in heap
extern void * alloc (size_t size) {
  void * p = (void*)BOX(NULL);
  size = (size - 1) / sizeof(size_t) + 1; // convert bytes to words
#ifdef DEBUG_PRINT
  indent++; print_indent ();
  printf ("alloc: current: %p %zu words!", from_space.current, size);
  fflush (stdout);
#endif
  // the room left is compared, not the addresses: the space may end near the end of the address
  // space, and then the address of the end of a large object wraps around
  if (size < (size_t) (from_space.end - from_space.current)) {
    p = (void*) from_space.current;
    from_space.current += size;
#ifdef DEBUG_PRINT
    print_indent ();
    printf (";new current: %p \n", from_space.current); fflush (stdout);
    indent--;
#endif
    return p;
  }

  init_to_space (0);
#ifdef DEBUG_PRINT
  print_indent ();
  printf ("alloc: call gc: %zu\n", size); fflush (stdout);
  printFromSpace(); fflush (stdout);
  p = gc (size);
  print_indent ();
  printf("alloc: gc END %p %p %p %p\n\n", from_space.begin,
	 from_space.end, from_space.current, p); fflush (stdout);
  printFromSpace(); fflush (stdout);
  indent--;
  return p;
#else
  return gc (size);
#endif
}
# endif
