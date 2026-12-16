#include "LoomBenchDarwin.h"
#include <dlfcn.h>
#include <libproc.h>
#include <sys/resource.h>
#include <unistd.h>

typedef int (*LoomSelfCounts)(int, void *, size_t);

LoomThreadSample loom_thread_sample(void) {
    LoomSelfCounts selfCounts = (LoomSelfCounts)dlsym(RTLD_DEFAULT, "thread_selfcounts");
    uint64_t words[2] = {0};
    if (!selfCounts || selfCounts(1, words, sizeof(words)) != 0) {
        return (LoomThreadSample){0};
    }
    return (LoomThreadSample){words[0], words[1], true};
}

uint64_t loom_process_instructions(void) {
    struct rusage_info_v4 usage = {0};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (void *)&usage) != 0) {
        return 0;
    }
    return usage.ri_instructions;
}
