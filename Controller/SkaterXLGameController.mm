#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#include "SkaterXLGameController.h"
#include <pthread.h>
#include <time.h>
#include <cmath>
#include <cstring>
#include <mutex>

namespace {
std::mutex frameMutex;
std::mutex captureMutex;
SXLGCFrame frame = {sizeof(SXLGCFrame), SXLGC_ABI_VERSION, SXLGC_UNINITIALIZED,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
// These ObjC objects and initialized are accessed on the main thread only.
bool initialized = false;
uint32_t activeOptions = 0;
bool changedBackgroundObservation = false;
bool priorBackgroundObservation = false;
GCController *selectedController;
GCExtendedGamepad *selectedProfile;
GCExtendedGamepadValueChangedHandler previousHandler;
GCExtendedGamepadValueChangedHandler installedHandler;
id connectObserver;
id disconnectObserver;

double nowSeconds() {
    timespec value{};
    clock_gettime(CLOCK_MONOTONIC, &value);
    return (double)value.tv_sec + (double)value.tv_nsec / 1000000000.0;
}
float bounded(float value, float minimum, float maximum) {
    if (!std::isfinite(value)) return 0.0f;
    return fminf(maximum, fmaxf(minimum, value));
}
void button(SXLGCFrame &out, GCControllerButtonInput *input, uint32_t mask) {
    if (input == nil) return;
    out.available_button_mask |= mask;
    if (input.isPressed) out.button_mask |= mask;
}
void neutralLocked(uint32_t status, uint32_t count, bool newEpoch) {
    const uint32_t generation = frame.connection_generation + (newEpoch ? 1u : 0u);
    const uint64_t sequence = frame.sequence + 1u;
    frame = {};
    frame.struct_size = sizeof(SXLGCFrame);
    frame.abi_version = SXLGC_ABI_VERSION;
    frame.connection_status = status;
    frame.device_kind = status == SXLGC_CONNECTED ? 1u : 0u;
    frame.eligible_controller_count = count;
    frame.connection_generation = generation;
    frame.sequence = sequence;
    frame.monotonic_seconds = nowSeconds();
}
void neutral(uint32_t status, uint32_t count, bool newEpoch) {
    std::lock_guard<std::mutex> lock(frameMutex);
    neutralLocked(status, count, newEpoch);
}
void invalidate(uint32_t generation) {
    std::lock_guard<std::mutex> lock(frameMutex);
    if (frame.connection_status == SXLGC_CONNECTED && frame.connection_generation == generation)
        neutralLocked(SXLGC_DISCONNECTED, 0, true);
}
bool publish(GCExtendedGamepad *profile, uint32_t generation) {
    // capture provides an immutable state vector; serialize capture+publication
    // so an older main-thread poll cannot overwrite a newer callback sample.
    std::lock_guard<std::mutex> captureLock(captureMutex);
    GCExtendedGamepad *snapshot = [profile capture];
    if (snapshot == nil) return false;
    SXLGCFrame next{};
    next.struct_size = sizeof(SXLGCFrame);
    next.abi_version = SXLGC_ABI_VERSION;
    next.connection_status = SXLGC_CONNECTED;
    next.eligible_controller_count = 1;
    next.connection_generation = generation;
    next.device_kind = 1; // Xbox; intentionally no vendor/serial identifier.
    next.monotonic_seconds = nowSeconds();
    next.lx = bounded(snapshot.leftThumbstick.xAxis.value, -1, 1);
    next.ly = bounded(snapshot.leftThumbstick.yAxis.value, -1, 1);
    next.rx = bounded(snapshot.rightThumbstick.xAxis.value, -1, 1);
    next.ry = bounded(snapshot.rightThumbstick.yAxis.value, -1, 1);
    next.lt = bounded(snapshot.leftTrigger.value, 0, 1);
    next.rt = bounded(snapshot.rightTrigger.value, 0, 1);
    next.dx = bounded(snapshot.dpad.xAxis.value, -1, 1);
    next.dy = bounded(snapshot.dpad.yAxis.value, -1, 1);
    button(next, snapshot.buttonA, SXLGC_A);
    button(next, snapshot.buttonB, SXLGC_B);
    button(next, snapshot.buttonX, SXLGC_X);
    button(next, snapshot.buttonY, SXLGC_Y);
    button(next, snapshot.leftShoulder, SXLGC_LB);
    button(next, snapshot.rightShoulder, SXLGC_RB);
    button(next, snapshot.buttonOptions, SXLGC_VIEW);
    button(next, snapshot.buttonMenu, SXLGC_MENU);
    button(next, snapshot.leftThumbstickButton, SXLGC_L3);
    button(next, snapshot.rightThumbstickButton, SXLGC_R3);
    button(next, snapshot.buttonHome, SXLGC_HOME);
    button(next, snapshot.dpad.up, SXLGC_DPAD_UP);
    button(next, snapshot.dpad.right, SXLGC_DPAD_RIGHT);
    button(next, snapshot.dpad.down, SXLGC_DPAD_DOWN);
    button(next, snapshot.dpad.left, SXLGC_DPAD_LEFT);
    std::lock_guard<std::mutex> lock(frameMutex);
    if (frame.connection_status != SXLGC_CONNECTED ||
        frame.connection_generation != generation) return true; // stale callback
    next.sequence = frame.sequence + 1u;
    frame = next;
    return true;
}
void detach() {
    // Do not overwrite a handler installed by another consumer after ours.
    if (selectedProfile != nil && selectedProfile.valueChangedHandler == installedHandler)
        selectedProfile.valueChangedHandler = previousHandler;
    installedHandler = nil;
    previousHandler = nil;
    selectedProfile = nil;
    selectedController = nil;
}
int32_t updateImpl() {
    if (!initialized) return SXLGC_NOT_INITIALIZED;
    GCController *candidate = nil;
    uint32_t count = 0;
    for (GCController *controller in [GCController controllers]) {
        if (!controller.isSnapshot &&
            [controller.extendedGamepad isKindOfClass:[GCXboxGamepad class]]) {
            ++count;
            candidate = controller;
        }
    }
    if (count != 1) {
        uint32_t status = count == 0 ? SXLGC_DISCONNECTED : SXLGC_AMBIGUOUS;
        bool changed;
        { std::lock_guard<std::mutex> lock(frameMutex);
          changed = frame.connection_status != status || frame.eligible_controller_count != count; }
        neutral(status, count, changed || selectedController != nil);
        detach();
        return SXLGC_OK;
    }
    bool needsEpoch;
    { std::lock_guard<std::mutex> lock(frameMutex); needsEpoch = frame.connection_status != SXLGC_CONNECTED; }
    if (needsEpoch || selectedController != candidate || selectedProfile != candidate.extendedGamepad) {
        // Invalidate old callbacks before releasing the old profile.
        neutral(SXLGC_CONNECTED, 1, true);
        detach();
        selectedController = candidate;
        selectedProfile = candidate.extendedGamepad;
        uint32_t generation;
        { std::lock_guard<std::mutex> lock(frameMutex); generation = frame.connection_generation; }
        previousHandler = selectedProfile.valueChangedHandler;
        GCExtendedGamepadValueChangedHandler prior = previousHandler;
        installedHandler = ^(GCExtendedGamepad *profile, GCControllerElement *element) {
            @autoreleasepool {
                @try { if (!publish(profile, generation)) invalidate(generation); }
                @catch (NSException *) { invalidate(generation); }
                if (prior != nil) prior(profile, element);
            }
        };
        selectedProfile.valueChangedHandler = installedHandler;
        // Do not change handlerQueue; callbacks may arrive on a consumer's queue.
    }
    uint32_t generation;
    { std::lock_guard<std::mutex> lock(frameMutex); generation = frame.connection_generation; }
    if (!publish(selectedProfile, generation)) {
        invalidate(generation);
        return SXLGC_FRAMEWORK_ERROR;
    }
    return SXLGC_OK;
}
} // namespace

uint32_t SXLGC_GetAbiVersion(void) { return SXLGC_ABI_VERSION; }
uint32_t SXLGC_GetSnapshotSize(void) { return sizeof(SXLGCFrame); }
int32_t SXLGC_GetSnapshot(uint32_t version, void *out, uint32_t outSize) {
    if (version != SXLGC_ABI_VERSION) return SXLGC_BAD_ABI;
    if (out == nullptr || outSize < sizeof(SXLGCFrame)) return SXLGC_BAD_BUFFER;
    std::lock_guard<std::mutex> lock(frameMutex);
    std::memcpy(out, &frame, sizeof(frame));
    return SXLGC_OK;
}
int32_t SXLGC_Initialize(uint32_t version, uint32_t options) {
    if (version != SXLGC_ABI_VERSION) return SXLGC_BAD_ABI;
    if (options & ~SXLGC_OBSERVE_BACKGROUND) return SXLGC_BAD_OPTIONS;
    if (!pthread_main_np()) return SXLGC_WRONG_THREAD;
    @autoreleasepool { @try {
        if (initialized) {
            if (options != activeOptions) return SXLGC_BAD_OPTIONS;
            const int32_t result = updateImpl();
            if (result != SXLGC_OK) SXLGC_Shutdown();
            return result;
        }
        activeOptions = options;
        if (options & SXLGC_OBSERVE_BACKGROUND) {
            if (@available(macOS 11.3, *)) {
                priorBackgroundObservation = GCController.shouldMonitorBackgroundEvents;
                changedBackgroundObservation = !priorBackgroundObservation;
                if (changedBackgroundObservation) GCController.shouldMonitorBackgroundEvents = YES;
            }
        }
        initialized = true;
        neutral(SXLGC_DISCONNECTED, 0, true);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        connectObserver = [center addObserverForName:GCControllerDidConnectNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *) { SXLGC_Update(); }];
        disconnectObserver = [center addObserverForName:GCControllerDidDisconnectNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *) { SXLGC_Update(); }];
        const int32_t result = updateImpl();
        if (result != SXLGC_OK) SXLGC_Shutdown();
        return result;
    } @catch (NSException *) { SXLGC_Shutdown(); return SXLGC_FRAMEWORK_ERROR; } }
}
int32_t SXLGC_Update(void) {
    if (!pthread_main_np()) return SXLGC_WRONG_THREAD;
    @autoreleasepool { @try { return updateImpl(); }
    @catch (NSException *) { neutral(SXLGC_DISCONNECTED, 0, true); return SXLGC_FRAMEWORK_ERROR; } }
}
int32_t SXLGC_Shutdown(void) {
    if (!pthread_main_np()) return SXLGC_WRONG_THREAD;
    @autoreleasepool { @try {
        initialized = false;
        neutral(SXLGC_UNINITIALIZED, 0, true);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        if (connectObserver != nil) [center removeObserver:connectObserver];
        if (disconnectObserver != nil) [center removeObserver:disconnectObserver];
        connectObserver = nil;
        disconnectObserver = nil;
        detach();
        if (changedBackgroundObservation) {
            if (@available(macOS 11.3, *)) {
                if (GCController.shouldMonitorBackgroundEvents)
                    GCController.shouldMonitorBackgroundEvents = priorBackgroundObservation;
            }
        }
        changedBackgroundObservation = false;
        activeOptions = 0;
        return SXLGC_OK;
    } @catch (NSException *) { return SXLGC_FRAMEWORK_ERROR; } }
}
