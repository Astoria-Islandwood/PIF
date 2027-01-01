// Inline functions with exceptions. Two files are built from this one, and both of them have in_both, so the linker has to
// remove one copy of it, together with its tables.
#include "classes.h"

inline int in_both(int value) {
    try { outside(value); } catch (int caught) { return caught; }
    return 0;
}

#if FILE_NUMBER == 1
inline int in_one(int value) {
    Guard guard;
    outside(value);
    return value;
}
extern "C" int (*const inline_one[])(int) = { in_one, in_both };
#else
inline int in_two(int value) {
    try { outside(value); } catch (long caught) { return (int)caught; }
    return 1;
}
extern "C" int (*const inline_two[])(int) = { in_both, in_two };
#endif
