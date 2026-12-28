import CoreNetwork
import Foundation
import Testing

/// Answers that the test writes one event at a time.
@MainActor
final class DinaTestScript {
    private(set) var asks: [DinaAsk] = []
    private var answer: AsyncStream<DinaStreamEvent>.Continuation?

    func ask(_ request: DinaAsk) -> AsyncStream<DinaStreamEvent> {
        asks.append(request)
        let (stream, continuation) = AsyncStream<DinaStreamEvent>.makeStream()
        answer = continuation
        return stream
    }

    func send(_ events: DinaStreamEvent...) {
        events.forEach { answer?.yield($0) }
    }

    func close() {
        answer?.finish()
    }
}

@MainActor
func dinaTestEventually(_ condition: () -> Bool) async {
    for _ in 0 ..< 1000 where !condition() {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(2))
    }
    #expect(condition())
}
