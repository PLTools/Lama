#ifndef LOADER_H
#define LOADER_H

#include "bytecode.h"
#include <stdbool.h>
#include <stddef.h>

#define BYTECODE_SUFFIX ".bc"
#define MAX_PATH_LEN 1024

typedef struct {
  const char **paths;
  size_t len;
} search_paths;

typedef struct {
  bytecode **units; // Array of unique loaded bytecode units
  size_t units_len; // Number of unique units
} load_result;

/*
 * Load the main unit main_unit_name, from the file main_path if it is not NULL
 * (the bytecode file given to the VM), otherwise from the search paths, and,
 * recursively, the units it imports, from the search paths
 */
load_result load(const char *main_unit_name, const char *main_path,
                 const search_paths *paths);

#endif // LOADER_H
