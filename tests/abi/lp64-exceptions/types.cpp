// Two DLLs are built from this file, with FILE_NUMBER 1 and 2. They have one class in common. The class Private is a different
// one in each of them, although it is spelled the same.
extern "C" void outside(int value);

struct Shared { int n; };

namespace {
struct Private { long n[FILE_NUMBER]; };
}

static void hidden() {
    struct Local { long n[FILE_NUMBER]; };
    try { outside(1); } catch (Local &local) { outside((int)local.n[0]); }
}

extern "C" void types() {
    hidden();
    try { outside(2); }
    catch (Shared &shared) { outside(shared.n); }
    catch (Private &object) { outside((int)object.n[0]); }
}
