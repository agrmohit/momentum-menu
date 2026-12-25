import XCTest
@testable import M4Core

/// The control channel stays closed while the Mac sleeps.
///
/// Regression: with the channel open, the headphones' audio stop notice
/// arrived just after each sleep and woke the Mac over Bluetooth, every few
/// seconds for as long as the lid stayed shut.
@MainActor
final class SystemSleepTests: XCTestCase {

    private enum Event {
        case connect
        case sleep
        case wake
        /// The 60 s poll's connect, which also fires in dark wakes.
        case poll
        /// The headphones' link coming up, as the connect notification says.
        case linkUp
        case powerOff
        case powerOn
        case drop
        case release
        /// Try Again or Reconnect, clicked in the moment before the Mac sleeps.
        case tryAgain
        /// Makes later connects throw this; nil lets them open.
        case connectsFail(TransportError?)
        /// Sleep arriving while a connect is still opening the channel.
        case sleepDuringConnect
    }

    private struct Row {
        let name: String
        let events: [Event]
        let open: Bool
        let connected: Bool
    }

    private static let rows: [Row] = [
        Row(name: "connected, then sleep", events: [.connect, .sleep], open: false, connected: false),
        Row(name: "sleep, then wake", events: [.connect, .sleep, .wake], open: true, connected: true),
        Row(name: "poll in a dark wake", events: [.connect, .sleep, .poll], open: false, connected: false),
        Row(name: "link-up in a dark wake", events: [.connect, .sleep, .linkUp], open: false, connected: false),
        Row(name: "poll and link-up, then wake", events: [.connect, .sleep, .poll, .linkUp, .wake],
            open: true, connected: true),
        Row(name: "Bluetooth off and on while asleep", events: [.connect, .sleep, .powerOff, .powerOn],
            open: false, connected: false),
        Row(name: "Bluetooth off and on while asleep, then wake",
            events: [.connect, .sleep, .powerOff, .powerOn, .wake], open: true, connected: true),
        Row(name: "two sleep notices, then wake", events: [.connect, .sleep, .sleep, .wake],
            open: true, connected: true),
        Row(name: "sleep and wake twice", events: [.connect, .sleep, .wake, .sleep, .wake],
            open: true, connected: true),
        Row(name: "sleep while a connect opens", events: [.sleepDuringConnect], open: false, connected: false),
        Row(name: "sleep while a connect opens, then wake", events: [.sleepDuringConnect, .wake],
            open: true, connected: true),
        Row(name: "never connected, sleep then wake", events: [.sleep, .wake], open: true, connected: true),
        Row(name: "wake with no sleep", events: [.connect, .wake], open: true, connected: true),
        Row(name: "dropped before sleep, then wake", events: [.connect, .drop, .sleep, .wake],
            open: true, connected: true),
        Row(name: "headphones gone at wake", events: [.connect, .sleep, .connectsFail(.notConnected), .wake],
            open: false, connected: false),
        Row(name: "headphones gone at wake, back later",
            events: [.connect, .sleep, .connectsFail(.notConnected), .wake, .connectsFail(nil), .linkUp],
            open: true, connected: true),
        // A release is the user's; waking the Mac must not undo it.
        Row(name: "released, then sleep and wake", events: [.connect, .release, .sleep, .wake],
            open: false, connected: false),
        Row(name: "Try Again while asleep", events: [.connect, .sleep, .tryAgain], open: false, connected: false),
        // Bluetooth off before the sleep notice arms a resume; it must not
        // survive into the connect at wake.
        Row(name: "Bluetooth off, sleep, on, then wake", events: [.connect, .powerOff, .sleep, .powerOn, .wake],
            open: true, connected: true),
    ]

    private struct Result {
        let open: Bool
        let connected: Bool
        /// Connects started while the Mac slept.
        let connectsAsleep: Int
        /// Connects allowed to wake the headphones, after the setup's own.
        let wakes: Int
    }

    private func run(_ row: Row) async -> Result {
        let fake = FakeTransport()
        fake.respond = Reply.device(battery: 50)
        let controller = HeadphoneController(transport: fake)
        var asleep = false
        var connectsAsleep = 0
        for event in row.events {
            let before = fake.connects.count
            switch event {
            case .connect: await controller.connect()
            case .sleep:
                controller.systemWillSleep()
                asleep = true
            case .wake:
                controller.systemDidWake()
                asleep = false
            case .poll: await controller.connect()
            case .linkUp: fake.linkUp()
            case .powerOff: fake.power(on: false)
            case .powerOn: fake.power(on: true)
            case .drop: fake.drop()
            case .release: controller.releaseHeadphones()
            case .tryAgain: await controller.connect(userInitiated: true)
            case .connectsFail(let error): fake.connectError = error
            case .sleepDuringConnect:
                fake.holdConnects = true
                let opening = Task { await controller.connect() }
                while !fake.isHoldingConnect { await Task.yield() }
                controller.systemWillSleep()
                asleep = true
                fake.holdConnects = false
                fake.releaseHeldConnect()
                await opening.value
                continue
            }
            await controller.eventConnect?.value
            if asleep { connectsAsleep += fake.connects.count - before }
        }
        return Result(open: fake.isOpen, connected: controller.state.connected,
                      connectsAsleep: connectsAsleep, wakes: fake.connects.filter { $0 }.count)
    }

    func testChannelOpenAfterEvents() async {
        for row in Self.rows {
            let result = await run(row)
            XCTAssertEqual(result.open, row.open, row.name)
        }
    }

    func testConnectedAfterEvents() async {
        for row in Self.rows {
            let result = await run(row)
            XCTAssertEqual(result.connected, row.connected, row.name)
        }
    }

    func testNoConnectWhileAsleep() async {
        for row in Self.rows {
            let result = await run(row)
            XCTAssertEqual(result.connectsAsleep, 0, row.name)
        }
    }

    /// Reconnecting after a wake must not pull the headphones from the phone.
    func testWakeNeverWakesHeadphones() async {
        for row in Self.rows {
            let result = await run(row)
            XCTAssertEqual(result.wakes, 0, row.name)
        }
    }
}
