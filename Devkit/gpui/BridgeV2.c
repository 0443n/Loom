#include "Bridge.h"
#include <stdlib.h>

struct LoomMetalLayer;
LoomSurface loom_gpui_v2_attach(const struct LoomMetalLayer *, uint32_t, uint32_t, float);

LoomSurface loom_gpui_v2_create(uintptr_t metalLayer, uint32_t widthPx, uint32_t heightPx, float scale) {
    if (!metalLayer) return 0;
    return loom_gpui_v2_attach((const struct LoomMetalLayer *)metalLayer, widthPx, heightPx, scale);
}

bool loom_gpui_v2_submit(LoomSurface surface, CFArrayRef parts, bool draws) {
    size_t count = (size_t)CFArrayGetCount(parts);
    LoomBytes *bytes = calloc(count, sizeof(LoomBytes));
    if (!bytes) return false;
    for (size_t i = 0; i < count; i++) {
        CFDataRef part = CFArrayGetValueAtIndex(parts, (CFIndex)i);
        bytes[i] = (LoomBytes){CFDataGetBytePtr(part), (size_t)CFDataGetLength(part)};
    }
    LoomFrame frame = {bytes, count};
    bool done = draws ? loom_gpui_v2(surface, frame) : loom_gpui_v2_stage(surface, frame);
    free(bytes);
    return done;
}
