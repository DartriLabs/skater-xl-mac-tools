#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#include "SkaterXLGameController.h"
#include <atomic>
#include <thread>
#include <cstring>
#include <cmath>
#include <cstdio>
#include <chrono>

static bool valid(const SXLGCFrame &f) {
    if (f.struct_size != 96 || f.abi_version != 1 || f.connection_status > 3) return false;
    if (f.button_mask & ~f.available_button_mask) return false;
    if (f.available_button_mask & ~32767u) return false;
    if (f.reserved0 || f.reserved1 || f.reserved2 || f.reserved3) return false;
    const float axes[] = {f.lx,f.ly,f.rx,f.ry,f.lt,f.rt,f.dx,f.dy};
    for (float a : axes) if (!std::isfinite(a) || a < -1 || a > 1) return false;
    if (f.lt < 0 || f.rt < 0) return false;
    if (f.connection_status == SXLGC_CONNECTED) return f.eligible_controller_count == 1 && f.device_kind == 1;
    if (f.button_mask || f.available_button_mask || f.device_kind) return false;
    for (float a : axes) if (a != 0) return false;
    return true;
}
static NSDictionary *jsonFrame(const SXLGCFrame &f) {
    return @{ @"status":@(f.connection_status), @"eligibleXboxCount":@(f.eligible_controller_count),
      @"generation":@(f.connection_generation), @"sequence":@(f.sequence),
      @"buttonMask":@(f.button_mask), @"availableButtonMask":@(f.available_button_mask),
      @"deviceKind":@(f.device_kind), @"axes":@[@(f.lx),@(f.ly),@(f.rx),@(f.ry),@(f.lt),@(f.rt),@(f.dx),@(f.dy)] };
}
static uint32_t availability(GCExtendedGamepad *p) {
    uint32_t mask = 0;
    GCControllerButtonInput *buttons[] = {p.buttonA,p.buttonB,p.buttonX,p.buttonY,
      p.leftShoulder,p.rightShoulder,p.buttonOptions,p.buttonMenu,p.leftThumbstickButton,
      p.rightThumbstickButton,p.buttonHome,p.dpad.up,p.dpad.right,p.dpad.down,p.dpad.left};
    for (unsigned i=0; i<15; ++i) if (buttons[i] != nil) mask |= (1u << i);
    return mask;
}
int main() {
 @autoreleasepool {
    NSMutableArray *checks = [NSMutableArray array];
    __block int failures = 0;
    void (^check)(NSString *, bool) = ^(NSString *name, bool passed) {
        [checks addObject:@{@"name":name,@"pass":@(passed)}]; if (!passed) ++failures;
    };
    check(@"abiVersionAndSize", SXLGC_GetAbiVersion() == 1 && SXLGC_GetSnapshotSize() == 96);
    unsigned char bytes[112], sentinel[112];
    std::memset(bytes, 0xCD, sizeof(bytes)); std::memcpy(sentinel, bytes, sizeof(bytes));
    check(@"wrongAbiWritesNothing", SXLGC_GetSnapshot(2,bytes,sizeof(bytes)) == -1 && std::memcmp(bytes,sentinel,sizeof(bytes)) == 0);
    check(@"shortBufferWritesNothing", SXLGC_GetSnapshot(1,bytes,95) == -2 && std::memcmp(bytes,sentinel,sizeof(bytes)) == 0);
    check(@"nullBufferRejected", SXLGC_GetSnapshot(1,nullptr,96) == -2);
    check(@"oversizedBufferTailUntouched", SXLGC_GetSnapshot(1,bytes,sizeof(bytes)) == 0 && std::memcmp(bytes+96,sentinel+96,16) == 0);
    SXLGCFrame before{}; SXLGC_GetSnapshot(1,&before,96);
    check(@"initialNeutralUninitialized", before.connection_status == 3 && valid(before));
    check(@"wrongInitAbi", SXLGC_Initialize(2,0) == -1);
    check(@"unsupportedOptionsRejected", SXLGC_Initialize(1,2) == -4);
    std::atomic<int> wrongThreadPass{0};
    std::thread wrong([&] {
        if (SXLGC_Initialize(1,0) == -3) ++wrongThreadPass;
        if (SXLGC_Update() == -3) ++wrongThreadPass;
        if (SXLGC_Shutdown() == -3) ++wrongThreadPass;
    }); wrong.join();
    check(@"mainOnlyFunctionsRejectWorkerThread", wrongThreadPass == 3);
    check(@"updateRequiresInitialization", SXLGC_Update() == -5);
    bool priorBackground = false;
    if (@available(macOS 11.3, *)) priorBackground = GCController.shouldMonitorBackgroundEvents;
    check(@"initialization", SXLGC_Initialize(1,1) == 0);
    check(@"idempotentInitialization", SXLGC_Initialize(1,1) == 0);
    check(@"differentOptionsRejectedWhileActive", SXLGC_Initialize(1,0) == -4);
    std::atomic<bool> reading{true}; std::atomic<uint64_t> reads{0}; std::atomic<uint32_t> badReads{0};
    std::thread reader([&] {
        uint64_t previousSequence = 0;
        while (reading.load()) {
            SXLGCFrame f{};
            if (SXLGC_GetSnapshot(1,&f,96) != 0 || !valid(f) || f.sequence < previousSequence) ++badReads;
            previousSequence = f.sequence; ++reads;
            std::this_thread::sleep_for(std::chrono::microseconds(50));
        }
    });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:3];
    uint32_t updates = 0, badUpdates = 0;
    while (end.timeIntervalSinceNow > 0) {
        if (SXLGC_Update() != 0) ++badUpdates;
        ++updates;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    reading = false; reader.join();
    SXLGCFrame observed{}; SXLGC_GetSnapshot(1,&observed,96);
    check(@"concurrentSnapshotConsistency", badReads == 0 && reads > 0 && badUpdates == 0);
    check(@"currentFrameValid", valid(observed));
    GCController *controller = nil;
    for (GCController *c in GCController.controllers) if (!c.isSnapshot && [c.extendedGamepad isKindOfClass:GCXboxGamepad.class]) { controller = c; break; }
    if (controller != nil && observed.eligible_controller_count == 1) {
        uint32_t directMask = availability(controller.extendedGamepad);
        uint32_t captureMask = availability([controller.extendedGamepad capture]);
        check(@"capturePreservesEveryAvailableNamedButton", directMask == captureMask && captureMask == observed.available_button_mask);
    }
    // Test that we restore an existing same-process handler and preserve queue.
    check(@"shutdown", SXLGC_Shutdown() == 0);
    if (@available(macOS 11.3, *)) check(@"backgroundObservationRestored", GCController.shouldMonitorBackgroundEvents == priorBackground);
    if (controller != nil && observed.eligible_controller_count == 1) {
        GCExtendedGamepad *p = controller.extendedGamepad;
        GCExtendedGamepadValueChangedHandler old = p.valueChangedHandler;
        GCExtendedGamepadValueChangedHandler marker = ^(GCExtendedGamepad *, GCControllerElement *) {};
        dispatch_queue_t queue = controller.handlerQueue;
        p.valueChangedHandler = marker;
        SXLGC_Initialize(1,1);
        check(@"existingHandlerChained", p.valueChangedHandler != marker);
        check(@"existingHandlerQueueUnchanged", controller.handlerQueue == queue);
        SXLGC_Shutdown();
        check(@"existingHandlerRestored", p.valueChangedHandler == marker);
        SXLGC_Initialize(1,1);
        GCExtendedGamepadValueChangedHandler later = ^(GCExtendedGamepad *, GCControllerElement *) {};
        p.valueChangedHandler = later;
        SXLGC_Shutdown();
        check(@"laterConsumerHandlerPreserved", p.valueChangedHandler == later);
        p.valueChangedHandler = old;
    }
    SXLGCFrame after{}; SXLGC_GetSnapshot(1,&after,96);
    check(@"shutdownNeutralAndNewEpoch", after.connection_status == 3 && valid(after) && after.connection_generation > observed.connection_generation);
    check(@"idempotentShutdown", SXLGC_Shutdown() == 0);
    check(@"updateAfterShutdownRejected", SXLGC_Update() == -5);
    NSDictionary *report = @{ @"checks":checks, @"failures":@(failures), @"updates":@(updates),
      @"concurrentReads":@(reads.load()), @"invalidReads":@(badReads.load()),
      @"observed":jsonFrame(observed), @"afterShutdown":jsonFrame(after),
      @"scope":@"read-only framework enumeration/capture; no physical event request or injection; no app activation/system settings; process background observation enabled temporarily and restored" };
    NSData *data = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
    fwrite(data.bytes,1,data.length,stdout); fputc('\n',stdout);
    return failures == 0 ? 0 : 1;
 }
}
