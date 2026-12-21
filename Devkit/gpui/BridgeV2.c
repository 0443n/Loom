#include "BridgeV2.h"

struct LoomMetalLayer;
LoomSurface loom_gpui_v2_attach(const struct LoomMetalLayer *, uint32_t, uint32_t, float);

LoomSurface loom_gpui_v2_create(uintptr_t metalLayer, uint32_t widthPx, uint32_t heightPx, float scale) {
    if (!metalLayer) return 0;
    return loom_gpui_v2_attach((const struct LoomMetalLayer *)metalLayer, widthPx, heightPx, scale);
}
