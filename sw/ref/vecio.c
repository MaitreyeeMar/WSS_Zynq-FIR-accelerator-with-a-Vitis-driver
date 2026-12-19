#include "vecio.h"

#include <stdio.h>
#include <stdlib.h>

long fir_read_hex16(const char *path, int16_t *dst, long max)
{
    FILE *f = fopen(path, "r");
    char line[64];
    long count = 0;

    if (f == NULL) {
        return -1;
    }
    while (fgets(line, (int)sizeof(line), f) != NULL) {
        unsigned long v;
        char *end;

        if (line[0] == '\n' || line[0] == '\r' || line[0] == '\0') {
            continue;
        }
        v = strtoul(line, &end, 16);
        if (end == line) {
            fprintf(stderr, "%s: cannot parse line %ld: %s", path, count + 1, line);
            fclose(f);
            return -2;
        }
        if (count >= max) {
            fprintf(stderr, "%s: more than %ld values\n", path, max);
            fclose(f);
            return -2;
        }
        dst[count++] = (int16_t)(uint16_t)(v & 0xFFFFu);
    }
    fclose(f);
    return count;
}

long fir_read_set_file(const char *root, const char *name, const char *file,
                       int16_t *dst, long max)
{
    char path[512];

    snprintf(path, sizeof(path), "%s/vectors/%s/%s.hex", root, name, file);
    return fir_read_hex16(path, dst, max);
}
