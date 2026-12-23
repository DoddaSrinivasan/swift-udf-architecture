import Testing
@testable import UDFArchitecture

@MainActor
private final class Recorder<Value> {
    var values: [Value] = []

    nonisolated init() {}
}

@Suite struct SendTests {
    @Test func eachSendIsAppliedBeforeItReturns() async {
        let recorder = Recorder<Int>()
        let send = Send<Int> { recorder.values.append($0) }

        let lastSeenAfterEachSend = await Task.detached {
            var seen: [Int?] = []
            for value in 1...20 {
                await send(value)
                seen.append(await recorder.values.last)
            }
            return seen
        }.value

        #expect(lastSeenAfterEachSend == Array(1...20))
        #expect(await recorder.values == Array(1...20))
    }

    @Test func contramapTransformsBeforeDelivering() async {
        let recorder = Recorder<String>()
        let send = Send<String> { recorder.values.append($0) }

        await send.contramap { (number: Int) in "#\(number)" }(7)

        #expect(await recorder.values == ["#7"])
    }

    @Test func sendFromACancelledTaskDeliversNothing() async {
        let recorder = Recorder<Int>()
        let send = Send<Int> { recorder.values.append($0) }

        let gate = Signal<Void>()
        let task = Task.detached {
            _ = await gate.wait()
            await send(1)
        }
        task.cancel()
        await task.value

        #expect(await recorder.values.isEmpty)
    }
}
