// One kind of C++ code for each macro. Each is compiled alone, so the names that it needs can be listed alone.
// Nothing here is ever run in stage 1.
#include "classes.h"

#if defined FEATURE_throw_int
extern "C" void throw_int() { throw 1; }

#elif defined FEATURE_throw_class
extern "C" void throw_class() { throw Thrown(2); }

#elif defined FEATURE_catch_int
extern "C" int catch_int() {
    try { outside(3); } catch (int value) { return value; }
    return 0;
}

#elif defined FEATURE_catch_class
extern "C" int catch_class() {
    try { outside(4); } catch (const Thrown &thrown) { return thrown.n; }
    return 0;
}

#elif defined FEATURE_catch_all
extern "C" int catch_all() {
    try { outside(5); } catch (...) { return 1; }
    return 0;
}

#elif defined FEATURE_catch_order
extern "C" int catch_order() {
    try { outside(6); }
    catch (Single &single) { return single.m; }
    catch (Base &base) { return base.n; }
    catch (int value) { return value; }
    catch (...) { return 1; }
    return 0;
}

#elif defined FEATURE_catch_virtual
extern "C" int catch_virtual() {
    try { outside(7); } catch (Virtual &object) { return object.m; }
    return 0;
}

#elif defined FEATURE_catch_pointer
extern "C" int catch_pointer() {
    try { outside(8); }
    catch (const Base *base) { return base->n; }
    catch (const char *text) { return *text; }
    return 0;
}

#elif defined FEATURE_cleanup
extern "C" void cleanup() {
    Guard guard;
    outside(9);
}

#elif defined FEATURE_rethrow
extern "C" void rethrow() {
    try { outside(10); } catch (...) { throw; }
}

#elif defined FEATURE_no_throw
extern "C" void no_throw() noexcept { outside(11); }

#elif defined FEATURE_local_static
extern "C" Guard *local_static() {
    static Guard guard;
    return &guard;
}

#elif defined FEATURE_plain
extern "C" int plain(int value) {
    outside(12);
    return value + 1;
}

#else
#error one macro is needed
#endif
