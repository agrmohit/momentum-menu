import XCTest
@testable import M4Core

/// Which paired device gets the playing icon.
///
/// The headphones report the codec but not whose sound it is, so the app
/// works it out from whether this Mac is the one playing.
@MainActor
final class PlayingDeviceTests: XCTestCase {

    private nonisolated static let mac = PairedDevice(index: 0, name: "MacBook", isConnected: true, isThisMac: true)
    private nonisolated static let phone = PairedDevice(index: 1, name: "Phone", isConnected: true, isThisMac: false)
    private nonisolated static let tablet = PairedDevice(index: 2, name: "Tablet", isConnected: false, isThisMac: false)
    private nonisolated static let tv = PairedDevice(index: 3, name: "TV", isConnected: true, isThisMac: false)
    /// This Mac when the headphones did not say which entry it is.
    private nonisolated static let unmarkedMac = PairedDevice(index: 0, name: "MacBook", isConnected: true, isThisMac: false)

    private struct Row {
        let name: String
        let codec: UInt8?
        var onUSB = false
        var macPlaysBluetooth = false
        var devices: [PairedDevice]? = [mac, phone, tablet]
        let playing: PairedDevice?
    }

    private static let rows: [Row] = [
        // This Mac
        Row(name: "Mac over USB-C", codec: AudioCodec.usb, onUSB: true, playing: mac),
        Row(name: "Mac over USB-C, alone", codec: AudioCodec.usb, onUSB: true, devices: [mac], playing: mac),
        Row(name: "Mac over Bluetooth", codec: 1, macPlaysBluetooth: true, playing: mac),
        Row(name: "Mac over Bluetooth, SBC is 0", codec: 0, macPlaysBluetooth: true, playing: mac),
        Row(name: "Mac on a call", codec: AudioCodec.mSBC, macPlaysBluetooth: true, playing: mac),
        Row(name: "only the Mac connected", codec: 1, devices: [mac, tablet], playing: mac),
        // The other device
        Row(name: "phone over Bluetooth", codec: 2, playing: phone),
        Row(name: "phone plays while the cable is in this Mac", codec: 2, onUSB: true, playing: phone),
        Row(name: "phone listed before the Mac", codec: 2, devices: [phone, mac], playing: phone),
        // Nobody, or not known
        Row(name: "nothing playing", codec: AudioCodec.none, onUSB: true, macPlaysBluetooth: true, playing: nil),
        Row(name: "codec unread", codec: nil, playing: nil),
        Row(name: "another computer's cable", codec: AudioCodec.usb, playing: nil),
        Row(name: "list unread", codec: 2, devices: nil, playing: nil),
        Row(name: "list empty", codec: 2, devices: [], playing: nil),
        Row(name: "this Mac not marked", codec: 2, devices: [unmarkedMac, phone], playing: nil),
        Row(name: "two others connected", codec: 2, devices: [mac, phone, tv], playing: nil),
    ]

    func testPlayingDevice() {
        for row in Self.rows {
            var state = DeviceState()
            state.codec = row.codec
            state.onUSB = row.onUSB
            state.macPlaysBluetooth = row.macPlaysBluetooth
            state.pairedDevices = row.devices
            XCTAssertEqual(state.playingDevice, row.playing, row.name)
        }
    }

    private enum Step { case codecPush, refresh, openList }

    private struct ReadRow {
        let name: String
        /// Set on this Mac before the step, which must pick it up.
        let macPlaysBluetooth: Bool
        let step: Step
        let playing: String
    }

    private static let readRows: [ReadRow] = [
        ReadRow(name: "push: Mac starts", macPlaysBluetooth: true, step: .codecPush, playing: "MacBook"),
        ReadRow(name: "push: phone starts", macPlaysBluetooth: false, step: .codecPush, playing: "iPhone"),
        ReadRow(name: "poll: Mac plays", macPlaysBluetooth: true, step: .refresh, playing: "MacBook"),
        ReadRow(name: "poll: phone plays", macPlaysBluetooth: false, step: .refresh, playing: "iPhone"),
        ReadRow(name: "list opened: Mac plays", macPlaysBluetooth: true, step: .openList, playing: "MacBook"),
        ReadRow(name: "list opened: phone plays", macPlaysBluetooth: false, step: .openList, playing: "iPhone"),
    ]

    /// Each row connects with this Mac in the opposite state, so a step that
    /// forgets to read it again fails.
    func testWhenMacPlaybackIsRead() async {
        for row in Self.readRows {
            let device = FakeHeadset()
            device.paired = [("MacBook", true), ("iPhone", true)]
            let fake = FakeTransport()
            fake.respond = { [weak fake] in device.respond($0, push: { fake?.push($0) }) }
            var plays = !row.macPlaysBluetooth
            var askedFor: String?
            let controller = HeadphoneController(transport: fake,
                                                 isPlayingBluetooth: { askedFor = $0; return plays })
            await controller.connect()
            plays = row.macPlaysBluetooth
            switch row.step {
            case .codecPush: fake.push(Reply.notification(Cmd.getCodec, [2]))
            case .refresh: await controller.refresh()
            case .openList: await controller.refreshPairedDevices()
            }
            XCTAssertEqual(controller.state.playingDevice?.name, row.playing, row.name)
            XCTAssertEqual(askedFor, "MOMENTUM 4", row.name)
        }
    }
}
