import Foundation

extension Book {
    // Keep the C handle alive while consuming its borrowed integer buffer.
    final class Records {
        private let handle: OpaquePointer
        private let data: UnsafeBufferPointer<Int64>
        private var position = 0

        init(_ url: URL) throws {
            var status: Int32 = 0
            guard let book = inf_open(url.path, &status) else {
                throw status == INF_LIMIT ? Failure.tooLarge : Failure.malformed
            }
            handle = book
            var count = 0
            let values = inf_records(book, &count)
            data = UnsafeBufferPointer(start: values, count: count)
        }

        deinit { inf_close(handle) }

        var topicCount: Int { inf_topic_count(handle) }

        func next(_ range: ClosedRange<Int> = 0...Int(UInt32.max)) throws -> Int {
            guard position < data.count, let value = Int(exactly: data[position]),
                  range.contains(value) else { throw Failure.malformed }
            position += 1
            return value
        }

        func finish() throws {
            guard position == data.count else { throw Failure.malformed }
        }
    }

    enum Event {
        case word(Int), paragraph, newline, toggle, space, close, link(Int), auto(Int)
        case fixed(Bool), image(Int)
    }

    static func readCell(_ records: Records, words: Int, topics: Int) throws -> [Event] {
        var events = [Event]()
        while true {
            switch try records.next(-11...words) {
            case 0: return events
            case -1: events.append(.paragraph)
            case -2: continue
            case -3: events.append(.toggle)
            case -4: events.append(.newline)
            case -5: events.append(.space)
            case -6: events.append(.close)
            case -7: events.append(.link(try records.next(0...(topics-1))))
            case -8: events.append(.auto(try records.next(0...(topics-1))))
            case -9: events.append(.fixed(true))
            case -10: events.append(.fixed(false))
            case -11: events.append(.image(try records.next()))
            case let id: events.append(.word(id-1))
            }
        }
    }
}
