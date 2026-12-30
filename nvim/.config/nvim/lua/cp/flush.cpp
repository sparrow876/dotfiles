// Compiled into every program CP mode runs (judge.lua), never into what you
// submit. A program prints into a buffer first; killing it would lose what is
// still in there. So CP mode asks it to stop with SIGTERM, and this prints the
// buffers (cout and printf) before it ends.
// cout and its flush() are declared by their linker names instead of
// including <iostream>, which would add 0.2 s to every compile.
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

extern "C" char cp_cout __asm__("_ZSt4cout");                  // std::cout
extern "C" void *cp_flush(void *) __asm__("_ZNSo5flushEv");    // std::ostream::flush()

static void cp_stop(int) {
    cp_flush(&cp_cout);
    fflush(stdout);
    _exit(1);
}

__attribute__((constructor)) static void cp_setup() { signal(SIGTERM, cp_stop); }
