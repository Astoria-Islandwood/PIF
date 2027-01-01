#include "classes.h"

static volatile int counter;

extern "C" void outside(int value) { counter = counter + value; }

Thrown::Thrown(int value) : n(value) { outside(1); }
Thrown::Thrown(const Thrown &other) : n(other.n) { outside(2); }
Thrown::~Thrown() { counter = counter + 3; }

Guard::Guard() : n(4) { outside(4); }
Guard::~Guard() { counter = counter + 5; }
