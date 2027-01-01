// The classes of this test. Their functions are in helpers.cpp, so the compiler cannot look into them.
#pragma once

extern "C" void outside(int value);

struct Thrown {
    explicit Thrown(int value);
    Thrown(const Thrown &other);
    ~Thrown();
    int n;
};

struct Guard {
    Guard();
    ~Guard();
    int n;
};

struct Base { int n; };
struct Single : Base { int m; };
struct Virtual : virtual Base { int m; };
