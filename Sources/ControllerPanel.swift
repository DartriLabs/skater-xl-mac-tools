import SwiftUI
import GameController

// No remapping and no recordings. Read the current device while this tab is visible.
struct ControllerPanel: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { _ in
            let pads = GCController.controllers().compactMap { $0.extendedGamepad }
            if let pad = pads.first {
                VStack(alignment: .leading, spacing: 16) {
                    Label(pads.count == 1 ? "Controller connected" : "Showing the first connected controller",
                          systemImage: "gamecontroller.fill").foregroundStyle(.mint).font(.headline)
                    HStack(spacing: 28) {
                        stick(pad.leftThumbstick, pad.leftThumbstickButton, "Left stick")
                        VStack(spacing: 16) {
                            HStack {
                                key("LB", pad.leftShoulder.isPressed)
                                key("LT", pad.leftTrigger.isPressed)
                                key("RT", pad.rightTrigger.isPressed)
                                key("RB", pad.rightShoulder.isPressed)
                            }
                            HStack(spacing: 20) {
                                diamond(("↑", pad.dpad.up), ("←", pad.dpad.left), ("→", pad.dpad.right), ("↓", pad.dpad.down))
                                diamond(("Y", pad.buttonY), ("X", pad.buttonX), ("B", pad.buttonB), ("A", pad.buttonA))
                            }
                        }
                        stick(pad.rightThumbstick, pad.rightThumbstickButton, "Right stick")
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                    Text("Move the sticks and press the buttons. The diagram uses Xbox labels and shows what macOS receives. It won’t change your mappings.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "gamecontroller").font(.system(size: 46)).foregroundStyle(SetupView.orange)
                    Text("Connect a controller").font(.title2.bold())
                    Text("Pair your controller in Bluetooth settings or connect it by USB. This tab will show the sticks and buttons as you use them.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 370)
                }.frame(maxWidth: .infinity, minHeight: 270)
            }
        }
    }

    private func key(_ name: String, _ pressed: Bool) -> some View {
        Text(name).font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(pressed ? Color.black : .white)
            .frame(width: 32, height: 32).background(pressed ? SetupView.orange : .white.opacity(0.11), in: Circle())
            .accessibilityValue(pressed ? "Pressed" : "Released")
    }
    private typealias ButtonState = (String, GCControllerButtonInput)
    private func diamond(_ top: ButtonState, _ left: ButtonState, _ right: ButtonState, _ bottom: ButtonState) -> some View {
        VStack(spacing: 0) {
            key(top.0, top.1.isPressed)
            HStack(spacing: 24) { key(left.0, left.1.isPressed); key(right.0, right.1.isPressed) }
            key(bottom.0, bottom.1.isPressed)
        }
    }
    private func stick(_ axis: GCControllerDirectionPad, _ click: GCControllerButtonInput?, _ label: String) -> some View {
        let x = CGFloat(axis.xAxis.value)
        let y = CGFloat(axis.yAxis.value)
        let radius = max(1, sqrt(x*x + y*y))
        let down = click?.isPressed == true
        return VStack(spacing: 12) {
            ZStack {
                Circle().fill(.white.opacity(0.055))
                Circle().stroke(down ? SetupView.orange : .white.opacity(0.3), lineWidth: down ? 3 : 1)
                Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
                Rectangle().fill(.white.opacity(0.18)).frame(width: 1)
                Circle().fill(down ? SetupView.orange : .mint).frame(width: 22, height: 22)
                    .offset(x: 39*x/radius, y: -39*y/radius)
            }.frame(width: 102, height: 102)
            Text(label).font(.callout)
            Text(String(format: "%+.2f  %+.2f", Double(x), Double(y))).font(.system(.caption, design: .monospaced))
        }
    }
}
