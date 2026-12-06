/* SPDX-License-Identifier: BSD-2-Clause */
#include <stddef.h>
#include <stdint.h>

int memcmp(const void *left, const void *right, size_t count)
{
    const unsigned char *a = left, *b = right;
    for (size_t i = 0; i < count; i++)
        if (a[i] != b[i])
            return (int)a[i] - b[i];
    return 0;
}

void *memchr(const void *data, int byte, size_t count)
{
    const unsigned char *p = data;
    for (size_t i = 0; i < count; i++)
        if (p[i] == (unsigned char)byte)
            return (void *)(p + i);
    return NULL;
}

void *memmove(void *dest, const void *source, size_t count)
{
    unsigned char *d = dest;
    const unsigned char *s = source;
    if ((uintptr_t)d <= (uintptr_t)s) {
        for (size_t i = 0; i < count; i++)
            d[i] = s[i];
    } else {
        while (count) {
            count--;
            d[count] = s[count];
        }
    }
    return dest;
}
