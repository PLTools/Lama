#ifndef READER_H
#define READER_H

#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/*
 * A cursor over bytes. The readers below do not check the input: callers check
 * reader_remaining before reading (the assertions only guard against a missing
 * check).
 */
typedef struct {
  const uint8_t *data;
  size_t size;
  size_t pos;
} byte_reader;

static inline void reader_init(byte_reader *r, const uint8_t *data,
                               size_t size) {
  r->data = data;
  r->size = size;
  r->pos = 0;
}

static inline size_t reader_remaining(const byte_reader *r) {
  return r->size - r->pos;
}

/*
 * The 32-bit little-endian integer at p
 */
static inline int32_t read_i32_le(const uint8_t *p) {
  return (int32_t)((uint32_t)p[0] | ((uint32_t)p[1] << 8) |
                   ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24));
}

/*
 * Read 32-bit little-endian integer and advance position
 */
static inline int32_t reader_i32(byte_reader *r) {
  assert(reader_remaining(r) >= 4);
  const uint8_t *p = r->data + r->pos;
  r->pos += 4;
  return read_i32_le(p);
}

/*
 * Read 64-bit little-endian integer and advance position
 */
static inline int64_t reader_i64(byte_reader *r) {
  assert(reader_remaining(r) >= 8);
  const uint8_t *p = r->data + r->pos;
  uint64_t       v = 0;
  for (int i = 7; i >= 0; i--) v = (v << 8) | p[i];
  r->pos += 8;
  return (int64_t)v;
}

static inline uint8_t reader_u8(byte_reader *r) {
  assert(r->pos < r->size);
  return r->data[r->pos++];
}

static inline void reader_skip(byte_reader *r, size_t n) {
  r->pos += n;
  if (r->pos > r->size) {
    r->pos = r->size;
  }
}

static inline void reader_seek(byte_reader *r, size_t pos) {
  r->pos = pos;
  if (r->pos > r->size) {
    r->pos = r->size;
  }
}

static inline size_t reader_pos(const byte_reader *r) { return r->pos; }

static inline bool reader_eof(const byte_reader *r) {
  return r->pos >= r->size;
}

#endif // READER_H
