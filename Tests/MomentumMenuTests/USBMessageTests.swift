import XCTest
@testable import M4Core

/// What the popover says while disconnected, with and without the headphones
/// on USB-C.
///
/// Regression: on USB-C with Bluetooth off, the popover showed only "Bluetooth
/// is off", as if the headphones playing over the cable were not there.
@MainActor
final class USBMessageTests: XCTestCase {

    private enum Step {
        case plugIn, unplug
        /// A connect that throws this error, or nil to succeed.
        case connect(TransportError?)
        case bluetoothOff, bluetoothOn, drop
        /// Disconnect, from the menu.
        case release
    }

    private struct Row {
        let name: String
        let steps: [Step]
        let message: String
        let hint: String
    }

    private static let usbBluetoothOffMessage = DeviceState.usbBluetoothOffMessage
    private static let usbNotLinkedMessage = DeviceState.usbNotLinkedMessage
    private static let usbHint = DeviceState.usbHint
    private static let turnOnHint = DeviceState.bluetoothOffHint
    private static let pairHint = DeviceState.headphonesAwayHint

    private static func text(_ error: TransportError) -> String { error.errorDescription ?? "" }

    private static let rows: [Row] = [
        // On USB-C
        Row(name: "cable in, Bluetooth off", steps: [.plugIn, .connect(.bluetoothOff)],
            message: usbBluetoothOffMessage, hint: turnOnHint),
        Row(name: "cable in, tried twice", steps: [.plugIn, .connect(.bluetoothOff), .connect(.bluetoothOff)],
            message: usbBluetoothOffMessage, hint: turnOnHint),
        Row(name: "cable in after a failed connect", steps: [.connect(.bluetoothOff), .plugIn, .connect(.bluetoothOff)],
            message: usbBluetoothOffMessage, hint: turnOnHint),
        Row(name: "Bluetooth turned off while connected and on the cable",
            steps: [.connect(nil), .plugIn, .drop, .bluetoothOff],
            message: usbBluetoothOffMessage, hint: turnOnHint),
        Row(name: "cable in, headphones not linked", steps: [.plugIn, .connect(.notConnected)],
            message: usbNotLinkedMessage, hint: usbHint),
        Row(name: "cable in, never paired", steps: [.plugIn, .connect(.headphonesNotFound)],
            message: text(.headphonesNotFound), hint: usbHint),
        Row(name: "cable in, Bluetooth back on", steps: [.plugIn, .connect(.bluetoothOff), .bluetoothOn],
            message: usbNotLinkedMessage, hint: usbHint),
        Row(name: "cable in while connected, then the link dropped", steps: [.connect(nil), .plugIn, .drop],
            message: usbNotLinkedMessage, hint: usbHint),
        Row(name: "cable in with Bluetooth already off, no retry", steps: [.connect(.bluetoothOff), .plugIn],
            message: usbBluetoothOffMessage, hint: turnOnHint),
        Row(name: "cable in after Disconnect, no retry", steps: [.connect(nil), .release, .plugIn],
            message: usbNotLinkedMessage, hint: usbHint),
        // Not on USB-C
        Row(name: "cable out with Bluetooth already off, no retry",
            steps: [.plugIn, .connect(.bluetoothOff), .unplug],
            message: text(.bluetoothOff), hint: turnOnHint),
        Row(name: "cable out after Disconnect, no retry", steps: [.plugIn, .connect(nil), .release, .unplug],
            message: "Not connected.", hint: pairHint),
        Row(name: "cable out while connected, then the link dropped",
            steps: [.plugIn, .connect(.notConnected), .connect(nil), .unplug, .drop],
            message: "Not connected.", hint: pairHint),
        Row(name: "never connected", steps: [], message: "Not connected.", hint: pairHint),
        Row(name: "no cable, Bluetooth off", steps: [.connect(.bluetoothOff)],
            message: text(.bluetoothOff), hint: turnOnHint),
        Row(name: "no cable, Bluetooth turned off", steps: [.bluetoothOff],
            message: text(.bluetoothOff), hint: turnOnHint),
        Row(name: "no cable, headphones away", steps: [.connect(.notConnected)],
            message: text(.notConnected), hint: pairHint),
        Row(name: "cable out, then retried",
            steps: [.plugIn, .connect(.bluetoothOff), .unplug, .connect(.bluetoothOff)],
            message: text(.bluetoothOff), hint: turnOnHint),
        Row(name: "cable out, then Bluetooth turned off",
            steps: [.plugIn, .connect(.notConnected), .unplug, .bluetoothOff],
            message: text(.bluetoothOff), hint: turnOnHint),
    ]

    func testMessageAndHint() async {
        for row in Self.rows {
            let fake = FakeTransport()
            fake.respond = Reply.device(battery: 50)
            let controller = HeadphoneController(transport: fake)
            for step in row.steps {
                switch step {
                case .plugIn: controller.usbChanged(connected: true)
                case .unplug: controller.usbChanged(connected: false)
                case .connect(let error):
                    fake.connectError = error
                    await controller.connect()
                case .bluetoothOff: fake.power(on: false)
                case .bluetoothOn: fake.power(on: true)
                case .drop: fake.drop()
                case .release: controller.releaseHeadphones()
                }
            }
            XCTAssertFalse(controller.state.connected, row.name)
            XCTAssertEqual(controller.state.disconnectedMessage, row.message, row.name)
            XCTAssertEqual(controller.state.disconnectedHint, row.hint, row.name)
        }
    }
}
