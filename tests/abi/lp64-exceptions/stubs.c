// STUBS, NOT A LIBRARY. They only give the linker an address for each name that an exception library would have to supply.
// Nothing that is linked with them may be started: each function here ends the program at once.
#include <intrin.h>
#include <stdint.h>

// Each has its own number, so that the linker cannot join two of them.
#define STUB(name, number) __declspec(noreturn) void name(void) { __fastfail(number); }

STUB(never_started, 1001)               // the entry point
STUB(__main, 1002)
STUB(atexit, 1003)
STUB(__cxa_atexit, 1004)

STUB(_Unwind_Resume, 1010)
STUB(__gxx_personality_seh0, 1011)
STUB(__cxa_allocate_exception, 1012)
STUB(__cxa_free_exception, 1013)
STUB(__cxa_throw, 1014)
STUB(__cxa_rethrow, 1015)
STUB(__cxa_begin_catch, 1016)
STUB(__cxa_end_catch, 1017)
STUB(__cxa_guard_acquire, 1018)
STUB(__cxa_guard_release, 1019)
STUB(__cxa_guard_abort, 1020)
STUB(_ZSt9terminatev, 1021)             // std::terminate()

// Type information of the built-in types, and the tables of functions of the classes that describe types.
const uint64_t _ZTIi[2] = { 1 };
const uint64_t _ZTIl[2] = { 7 };
const uint64_t _ZTIPKc[4] = { 2 };
const uint64_t _ZTVN10__cxxabiv117__class_type_infoE[8] = { 3 };
const uint64_t _ZTVN10__cxxabiv120__si_class_type_infoE[8] = { 4 };
const uint64_t _ZTVN10__cxxabiv121__vmi_class_type_infoE[8] = { 5 };
const uint64_t _ZTVN10__cxxabiv119__pointer_type_infoE[8] = { 6 };
