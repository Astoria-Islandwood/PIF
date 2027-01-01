// The data that both sides of an exception library would share. This file is built by both compilers, and only the numbers
// below are read from the finished file. The members are those of the public C++ ABI for exceptions.
#include <stddef.h>
#include <stdint.h>

#ifdef __clang__
#include <unwind.h>                     // the header of the compiler
#define ALIGNED __attribute__((aligned(16)))
#else
#pragma warning(disable: 4324)          // the structure is padded because of its alignment, which is intended
#define ALIGNED __declspec(align(16))
struct ALIGNED _Unwind_Exception {
    uint64_t exception_class;
    void (*exception_cleanup)(int reason, struct _Unwind_Exception *exception);
    uint64_t private_[6];
};
#endif

// What the C++ library puts in front of each thrown object.
struct ALIGNED cxa_exception {
    void *type;
    void *destructor;
    void *unexpected_handler;
    void *terminate_handler;
    void *next;
    int32_t handler_count;
    int32_t handler_switch_value;
    void *action_record;
    void *language_data;
    void *catch_temp;
    void *adjusted_pointer;
    struct _Unwind_Exception unwind_header;
};

// What it keeps for each thread.
struct cxa_globals {
    void *caught;
    uint32_t uncaught;
};

// LAYOUT is the name of this table.
extern const uint32_t LAYOUT[12];
const uint32_t LAYOUT[12] = {
    sizeof(long),
    sizeof(struct _Unwind_Exception), _Alignof(struct _Unwind_Exception),
    offsetof(struct _Unwind_Exception, exception_class), offsetof(struct _Unwind_Exception, exception_cleanup),
    sizeof(struct cxa_exception), _Alignof(struct cxa_exception), offsetof(struct cxa_exception, handler_count),
    offsetof(struct cxa_exception, unwind_header),
    sizeof(struct cxa_globals), _Alignof(struct cxa_globals), offsetof(struct cxa_globals, uncaught),
};
