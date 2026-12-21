/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef CHORDREADER_LIBRARY_MATCH_H
#define CHORDREADER_LIBRARY_MATCH_H
#include <stdio.h>
#include <string.h>

/* Compare the exact snapshot, including EOF. Never treat an I/O error
 * or a matching prefix as evidence that a write is safe. */
static int library_matches_stream(FILE *file, const char *expected, size_t size) {
    char block[8192];
    while (size) {
        size_t count = size < sizeof block ? size : sizeof block;
        if (fread(block, 1, count, file) != count || memcmp(block, expected, count))
            return 0;
        expected += count;
        size -= count;
    }
    return fgetc(file) == EOF && feof(file) && !ferror(file);
}
#endif
