// How the Windows side can keep the data that C++ needs for each thread, because the LP64 side has no thread_local.
#include <stdint.h>

static __declspec(thread) struct { void *caught; uint32_t uncaught; } exceptions_of_thread;

__declspec(dllexport) void *pif_test_exceptions_of_thread(void) { return &exceptions_of_thread; }
