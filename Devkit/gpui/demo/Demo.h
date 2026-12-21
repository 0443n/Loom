#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

typedef struct { double *data; size_t length; } LoomDoubles;
struct LoomMetalLayer;
uint64_t loom_gpui_v2_attach(const struct LoomMetalLayer *layer, uint32_t widthPx, uint32_t heightPx, float scale);
void loom_gpui_v2_destroy(uint64_t surface);
// Draws the 64-animation grid at `seconds` and returns the milliseconds the
// call took, or a negative value on failure.
double loom_gpui_v2_demo(uint64_t surface, double seconds, float width, float height, int32_t scene);
// Moves recorded frame events into `out` as [kind, a, b] triples and returns
// how many doubles were written. Kinds: 0 encoded (drawable wait, encode
// seconds), 1 GPU (seconds, 0), 2 presented (host time, 0).
uint32_t loom_gpui_v2_demo_events(LoomDoubles out);
