/*
 * Unit loader implementation for Lama VM.
 * Recursively loads bytecode files following import declarations.
 */

#define _POSIX_C_SOURCE 200809L

#include "loader.h"
#include "bytecode.h"
#include "da.h"
#include "memory.h"
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  bytecode **data;
  size_t len;
  size_t cap;
} bytecode_array;

typedef struct {
  const char **data;
  size_t len;
  size_t cap;
} name_array;

static bool is_loading(const name_array *stack, const char *name) {
  for (size_t i = stack->len - 1; ~i; --i) {
    if (strcmp(stack->data[i], name) == 0)
      return true;
  }
  return false;
}

static void free_loaded_units(bytecode_array *units) {
  for (size_t i = 0; i < units->len; i++) {
    bytecode_free(units->data[i]);
  }
  da_free(*units);
}

/*
 * Resolve a unit name against the search paths and load the first
 * bytecode file. Sets *found if a file exists (it may still be malformed:
 * then the problem has been reported and NULL is returned).
 */
static bytecode *load_unit_from_paths(const char *unit_name,
                                      const search_paths *paths,
                                      bool *found) {
  static char path[MAX_PATH_LEN];
  *found = false;
  for (size_t i = 0; i < paths->len; i++) {
    // "p.bc" rather than "./p.bc" in messages
    if (strcmp(paths->paths[i], ".") == 0) {
      snprintf(path, MAX_PATH_LEN, "%s%s", unit_name, BYTECODE_SUFFIX);
    } else {
      snprintf(path, MAX_PATH_LEN, "%s/%s%s", paths->paths[i], unit_name,
               BYTECODE_SUFFIX);
    }
    int fd = open(path, O_RDONLY);
    if (fd >= 0) {
      *found = true;
      return bytecode_load_fd(fd, path);
    }
  }

  return NULL;
}

/*
 * Report a unit whose bytecode file is in none of the search paths, with the
 * paths: "Error: <importer>: could not find a bytecode file for import 'U' in
 * "<path>", ...", or "Error: could not find a bytecode file for unit 'U' ..."
 * for the main unit (importer NULL)
 */
static void report_not_found(const char *unit_name, const char *importer,
                             const search_paths *paths) {
  if (importer != NULL) {
    fprintf(stderr, "Error: %s: could not find a bytecode file for import '%s'",
            importer, unit_name);
  } else {
    fprintf(stderr, "Error: could not find a bytecode file for unit '%s'",
            unit_name);
  }
  if (paths->len == 0) {
    fputs(": the search path is empty", stderr);
  }
  for (size_t i = 0; i < paths->len; i++) {
    fprintf(stderr, "%s\"%s\"", i == 0 ? " in " : ", ", paths->paths[i]);
  }
  fputc('\n', stderr);
}

static bool find_loaded(bytecode_array *units, const char *name) {
  for (size_t i = 0; i < units->len; i++) {
    if (strcmp(units->data[i]->name, name) == 0) {
      return true;
    }
  }
  return false;
}

/*
 * Load a single unit and its dependencies recursively.
 */
static bool load_unit_recursive(bytecode_array *units, name_array *loading,
                                const char *unit_name, bytecode *bc,
                                const search_paths *paths) {
  bc->name = ESTRDUP(unit_name);

  da_append(*loading, unit_name);

  // Recursively load dependencies first (topological order)
  const char *import_name;
  bytecode_iterator iter;
  bytecode_imports_init(&iter, bc);
  while (bytecode_imports_next(&iter, &import_name)) {

    // Skip Std since we have it as runtime.a
    if (strcmp(import_name, "Std") == 0) {
      continue;
    }

    if (is_loading(loading, import_name)) {
      bytecode_error(bc->path, "circular import of unit '%s'", import_name);
      goto fail;
    }

    if (find_loaded(units, import_name)) {
      continue;
    }

    bool found;
    bytecode *dep_bc = load_unit_from_paths(import_name, paths, &found);
    if (!dep_bc) {
      if (!found) {
        report_not_found(import_name, bc->path, paths);
      }
      goto fail;
    }

    if (!load_unit_recursive(units, loading, import_name, dep_bc, paths)) {
      goto fail;
    }
  }

  loading->len--;
  da_append(*units, bc);
  return true;

fail:
  loading->len--;
  bytecode_free(bc);
  return false;
}

load_result load(const char *main_unit_name, const char *main_path,
                 const search_paths *paths) {
  bytecode_array m;
  da_init(m);

  name_array loading;
  da_init(loading);

  // a bytecode file given is that file, and no other unit of its name: if it
  // can not be loaded, the problem is reported with its name
  bool found = true;
  bytecode *bc = main_path != NULL
                     ? bytecode_load(main_path)
                     : load_unit_from_paths(main_unit_name, paths, &found);
  if (!bc) {
    if (!found) {
      report_not_found(main_unit_name, NULL, paths);
    }
    goto cleanup;
  }

  if (!load_unit_recursive(&m, &loading, main_unit_name, bc, paths)) {
    goto cleanup;
  }
  da_free(loading);

  return (load_result){
      .units = m.data,
      .units_len = m.len,
  };

cleanup:
  da_free(loading);
  free_loaded_units(&m);
  return (load_result){0};
}
