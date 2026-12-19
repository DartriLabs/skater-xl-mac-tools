#ifndef SKATER_XL_GAME_CONTROLLER_H
#define SKATER_XL_GAME_CONTROLLER_H
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif
#define SXLGC_EXPORT __attribute__((visibility("default")))
#define SXLGC_ABI_VERSION 1u
#define SXLGC_OBSERVE_BACKGROUND 1u

enum SXLGCResult {
    SXLGC_OK = 0, SXLGC_BAD_ABI = -1, SXLGC_BAD_BUFFER = -2,
    SXLGC_WRONG_THREAD = -3, SXLGC_BAD_OPTIONS = -4,
    SXLGC_NOT_INITIALIZED = -5, SXLGC_FRAMEWORK_ERROR = -6
};
enum SXLGCConnectionStatus {
    SXLGC_DISCONNECTED = 0, SXLGC_CONNECTED = 1,
    SXLGC_AMBIGUOUS = 2, SXLGC_UNINITIALIZED = 3
};
enum SXLGCButton {
    SXLGC_A = 1u << 0, SXLGC_B = 1u << 1, SXLGC_X = 1u << 2,
    SXLGC_Y = 1u << 3, SXLGC_LB = 1u << 4, SXLGC_RB = 1u << 5,
    SXLGC_VIEW = 1u << 6, SXLGC_MENU = 1u << 7, SXLGC_L3 = 1u << 8,
    SXLGC_R3 = 1u << 9, SXLGC_HOME = 1u << 10, SXLGC_DPAD_UP = 1u << 11,
    SXLGC_DPAD_RIGHT = 1u << 12, SXLGC_DPAD_DOWN = 1u << 13,
    SXLGC_DPAD_LEFT = 1u << 14
};

/* ABI v1: 96 bytes, natural/managed Pack=8. No pointers, bools or strings.
 * Y positive = up; triggers [0,1]; sticks/D-pad [-1,1]. No deadzone added.
 * Only physical GCXboxGamepad profiles qualify. Exactly one is selected.
 * Non-connected frames always have zero axes/button masks/device_kind.
 * sequence advances on publication, not only changes. generation identifies
 * a process-local connection epoch; it is NOT a persistent hardware ID.
 */
typedef struct SXLGCFrame {
    uint32_t struct_size, abi_version, connection_status, eligible_controller_count;
    uint32_t connection_generation, button_mask, available_button_mask, device_kind;
    uint64_t sequence;
    double monotonic_seconds;
    float lx, ly, rx, ry, lt, rt, dx, dy;
    uint32_t reserved0, reserved1, reserved2, reserved3;
} SXLGCFrame;

SXLGC_EXPORT uint32_t SXLGC_GetAbiVersion(void);
SXLGC_EXPORT uint32_t SXLGC_GetSnapshotSize(void);
/* Initialize/Update/Shutdown require the process's main thread. options may be
 * 0 or SXLGC_OBSERVE_BACKGROUND. The latter enables only this process's GC
 * background observation (macOS11.3+), restoring the prior setting at Shutdown
 * if still owned. It prevents missed releases while the host is unfocused.
 * Initialize is idempotent. Update polls/refreshes controller enumeration.
 * The host must neutralize input while unfocused. No system setting/focus changed.
 */
SXLGC_EXPORT int32_t SXLGC_Initialize(uint32_t abi_version, uint32_t options);
SXLGC_EXPORT int32_t SXLGC_Update(void);
/* Any thread. Copies exactly96bytes on success. Invalid args write nothing.
 * out_frame must point to at least out_size bytes of caller-owned storage.
 */
SXLGC_EXPORT int32_t SXLGC_GetSnapshot(uint32_t abi_version, void *out_frame, uint32_t out_size);
SXLGC_EXPORT int32_t SXLGC_Shutdown(void);
#ifdef __cplusplus
}
static_assert(sizeof(SXLGCFrame) == 96, "ABI size");
static_assert(offsetof(SXLGCFrame, sequence) == 32, "ABI sequence offset");
static_assert(offsetof(SXLGCFrame, monotonic_seconds) == 40, "ABI time offset");
static_assert(offsetof(SXLGCFrame, lx) == 48, "ABI axis offset");
static_assert(offsetof(SXLGCFrame, reserved0) == 80, "ABI reserved offset");
#endif
#endif
