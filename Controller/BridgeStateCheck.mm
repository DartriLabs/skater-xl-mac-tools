// Includes the implementation only in this isolated test executable. No
// initialization, controller creation, physical input injection or enumeration.
#include "SkaterXLGameController.mm"
#include <cstdio>
int main() {
 @autoreleasepool {
    int failures = 0, checks = 0;
    auto require = [&](bool result) { ++checks; if (!result) ++failures; };
    neutral(SXLGC_CONNECTED,1,true);
    SXLGCFrame f{}; SXLGC_GetSnapshot(1,&f,96);
    const uint32_t old = f.connection_generation;
    require(f.connection_status == SXLGC_CONNECTED && f.device_kind == 1);
    require(!publish(nil,old));
    invalidate(old);
    SXLGC_GetSnapshot(1,&f,96);
    require(f.connection_status == SXLGC_DISCONNECTED && f.connection_generation == old+1);
    require(f.button_mask == 0 && f.device_kind == 0 && f.available_button_mask == 0);
    neutral(SXLGC_CONNECTED,1,true);
    SXLGC_GetSnapshot(1,&f,96);
    const uint32_t current = f.connection_generation;
    invalidate(old);
    SXLGC_GetSnapshot(1,&f,96);
    require(f.connection_status == SXLGC_CONNECTED && f.connection_generation == current);
    neutral(SXLGC_AMBIGUOUS,2,true);
    SXLGC_GetSnapshot(1,&f,96);
    require(f.connection_status == SXLGC_AMBIGUOUS && f.eligible_controller_count == 2 && f.device_kind == 0);
    require(f.button_mask == 0 && f.lx == 0 && f.ly == 0 && f.lt == 0 && f.rt == 0);
    printf("{\"checks\":%d,\"failures\":%d,\"scope\":\"isolated internal epoch/nil-capture/ambiguity state; no hardware API initialization or input injection\"}\n",checks,failures);
    return failures == 0 ? 0 : 1;
 }
}
