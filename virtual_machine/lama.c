// POSIX 2008 with the X/Open extensions, for realpath; on macOS, with its own
// extensions too, for _NSGetExecutablePath
#define _XOPEN_SOURCE 700
#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#endif

#include "disasm.h"
#include "loader.h"
#include "memory.h"
#include "vm.h"
#include <getopt.h>
#include <libgen.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <stdint.h>
#endif

/*
 * Extract directory and unit name from a path. Returns false if the suffix does
 * not match.
 */
static bool parse_bytecode_path(const char *path, char **unit_name_out,
                                char **dir_out) {
  size_t len = strlen(path);
  size_t suffix_len = sizeof(BYTECODE_SUFFIX) - 1;
  if (len <= suffix_len ||
      strcmp(path + len - suffix_len, BYTECODE_SUFFIX) != 0) {
    return false;
  }

  char *path_copy = ESTRDUP(path);
  char *base = basename(path_copy);
  base[strlen(base) - suffix_len] = '\0';

  char *dir_copy = ESTRDUP(path);
  *unit_name_out = ESTRDUP(base);
  *dir_out = ESTRDUP(dirname(dir_copy));
  free(dir_copy);
  free(path_copy);
  return true;
}

/*
 * The first file of that name in the directories of PATH, as a shell finds a
 * command, or NULL
 */
static char *search_in_path(const char *name) {
  const char *path = getenv("PATH");
  if (path == NULL) {
    return NULL;
  }
  size_t name_len = strlen(name);
  for (;;) {
    const char *end = strchr(path, ':');
    size_t dir_len = end == NULL ? strlen(path) : (size_t)(end - path);
    // an empty directory in PATH is the current one
    const char *dir = dir_len == 0 ? "." : path;
    if (dir_len == 0) {
      dir_len = 1;
    }
    char *file = EMALLOC(dir_len + name_len + 2);
    snprintf(file, dir_len + name_len + 2, "%.*s/%s", (int)dir_len, dir, name);
    struct stat st;
    if (stat(file, &st) == 0 && S_ISREG(st.st_mode) &&
        access(file, X_OK) == 0) {
      return file;
    }
    free(file);
    if (end == NULL) {
      return NULL;
    }
    path = end + 1;
  }
}

/*
 * The path of the executable of the VM, with the symbolic links resolved, or
 * NULL. As lamac finds its own (Sys.executable_name and Unix.realpath): from
 * /proc/self/exe on Linux and from _NSGetExecutablePath on macOS, otherwise
 * from argv[0], looked up in PATH if it has no slash
 */
static char *executable_path(const char *argv0) {
  char *path = NULL;
#if defined(__APPLE__)
  uint32_t size = 0;
  _NSGetExecutablePath(NULL, &size);
  char *exe = EMALLOC(size);
  if (_NSGetExecutablePath(exe, &size) == 0) {
    path = realpath(exe, NULL);
  }
  free(exe);
#elif defined(__linux__)
  path = realpath("/proc/self/exe", NULL);
#endif
  if (path != NULL || argv0 == NULL) {
    return path;
  }
  if (strchr(argv0, '/') != NULL) {
    return realpath(argv0, NULL);
  }
  char *file = search_in_path(argv0);
  if (file != NULL) {
    path = realpath(file, NULL);
    free(file);
  }
  return path;
}

/*
 * The directory of the units of the standard library, which the VM searches
 * after the paths given with -I, or NULL: "$LAMA/x64" if the variable LAMA is
 * set, otherwise "<prefix>/share/Lama/x64" for the VM "<prefix>/bin/lamavm" if
 * "<prefix>/share/Lama" is a directory, as lamac finds its runtime directory
 * (the standard library of x86-64 has the bytecode of its units)
 */
static char *stdlib_path(const char *argv0) {
  const char *lama = getenv("LAMA");
  const char *base = lama;
  char *installation = NULL;
  if (lama == NULL) {
    char *exe = executable_path(argv0);
    if (exe == NULL) {
      return NULL;
    }
    // <prefix>/bin/lamavm: <prefix> is the directory of the directory of the
    // executable ("" for the root)
    for (int i = 0; i < 2; i++) {
      char *slash = strrchr(exe, '/');
      if (slash != NULL) {
        *slash = '\0';
      }
    }
    size_t size = strlen(exe) + sizeof("/share/Lama");
    installation = EMALLOC(size);
    snprintf(installation, size, "%s/share/Lama", exe);
    free(exe);
    struct stat st;
    if (stat(installation, &st) != 0 || !S_ISDIR(st.st_mode)) {
      free(installation);
      return NULL;
    }
    base = installation;
  }
  size_t size = strlen(base) + sizeof("/x64");
  char *path = EMALLOC(size);
  snprintf(path, size, "%s/x64", base);
  free(installation);
  return path;
}

#define MAX_INCLUDE_PATHS 64

static void print_usage(FILE *dest, const char *prog_name) {
  fprintf(dest, "Usage: %s [options] <unit name | bytecode.bc> [args]\n",
          prog_name);
  fprintf(dest,
          "\nRuns the bytecode file, or the unit of that name. Units are "
          "looked up in the\ndirectory of the bytecode file, then in the -I "
          "paths in the order given, then\nin the standard library: "
          "$LAMA/x64 if LAMA is set, otherwise\n"
          "<prefix>/share/Lama/x64 for <prefix>/bin/lamavm.\n");
  fprintf(dest,
          "Options come before the unit: the arguments after it, options or "
          "not, are passed to the program.\n");
  fprintf(dest, "Options:\n");
  fprintf(dest, "  -h, --help              Show this help message\n");
  fprintf(dest, "  -d, --disassemble       Disassemble the bytecode unit\n");
  fprintf(dest,
          "  -I, --include PATH      Add PATH to unit search paths (can be "
          "used multiple times)\n");
}

int main(int argc, char *argv[]) {
  // the directory of the bytecode file, the -I paths, the standard library
  char *include_paths[MAX_INCLUDE_PATHS + 1];
  int include_path_count = 1;
  int exit_code = 0;
  char *bytecode_dir = NULL;
  char *stdlib_dir = NULL;
  char *main_unit_name = NULL;
  virtual_machine *vm = NULL;
  bool disassemble = false;
  bool is_path = false;

  static struct option long_options[] = {{"help", no_argument, 0, 'h'},
                                         {"disassemble", no_argument, 0, 'd'},
                                         {"include", required_argument, 0, 'I'},
                                         {0, 0, 0, 0}};

  int opt;
  int option_index = 0;

  // "+": stop at the first non-option, the unit, as POSIX requires (GNU getopt
  // would take options from the arguments of the program too); "--" ends the
  // options as well
  while ((opt = getopt_long(argc, argv, "+hdI:", long_options,
                            &option_index)) != -1) {
    switch (opt) {
    case 'h':
      print_usage(stdout, argv[0]);
      return 0;
    case 'd':
      disassemble = true;
      break;
    case 'I':
      if (include_path_count < MAX_INCLUDE_PATHS) {
        include_paths[include_path_count++] = optarg;
      } else {
        fprintf(stderr, "Maximum number of include paths (%d) exceeded\n",
                MAX_INCLUDE_PATHS);
        return EXIT_FAILURE;
      }
      break;
    default:
      print_usage(stderr, argv[0]);
      return EXIT_FAILURE;
    }
  }

  if (optind >= argc) {
    fprintf(stderr, "No bytecode file specified\n\n");
    print_usage(stderr, argv[0]);
    return EXIT_FAILURE;
  }

  char *entry_arg = argv[optind];
  is_path = parse_bytecode_path(entry_arg, &main_unit_name, &bytecode_dir);
  if (is_path) {
    include_paths[0] = bytecode_dir;
  } else {
    main_unit_name = entry_arg;
  }

  if (disassemble) {
    bytecode *bc = NULL;

    if (!is_path) {
      fprintf(stderr, "Disassembly requires a .bc file path\n");
      exit_code = EXIT_FAILURE;
      goto cleanup;
    }

    bc = bytecode_load(entry_arg);
    if (!bc) {
      exit_code = EXIT_FAILURE;
      goto cleanup;
    }

    dump_bytecode(stdout, bc);
    bytecode_free(bc);
    goto cleanup;
  }

  stdlib_dir = stdlib_path(argv[0]);
  if (stdlib_dir != NULL) {
    include_paths[include_path_count++] = stdlib_dir;
  }

  vm = vm_create(main_unit_name, is_path ? entry_arg : NULL,
                 (const char **)(is_path ? include_paths : include_paths + 1),
                 is_path ? include_path_count : include_path_count - 1);
  if (!vm) {
    exit_code = EXIT_FAILURE;
    goto cleanup;
  }

  // Skip options, pass only program args
  vm_set_args(vm, argc - optind, argv + optind);

  vm_run(vm);

cleanup:
  vm_destroy(vm);
  if (is_path) {
    free(main_unit_name);
  }
  free(bytecode_dir);
  free(stdlib_dir);
  return exit_code;
}
