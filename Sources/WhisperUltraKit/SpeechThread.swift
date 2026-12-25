import Foundation

/// One dedicated thread at the highest everyday priority. The speech models only ever run here, so a busy Mac
/// can't park a decode behind other work, and nothing needs a lock.
public final class SpeechThread {
    private let condition = NSCondition()
    private var jobs: [() -> Void] = []

    public init(name: String = "whisper-ultra.speech") {
        let t = Thread { [self] in
            while true {
                condition.lock()
                while jobs.isEmpty { condition.wait() }
                let job = jobs.removeFirst()
                condition.unlock()
                autoreleasepool { job() }
            }
        }
        t.name = name
        t.qualityOfService = .userInteractive
        t.threadPriority = 1
        t.stackSize = 4 << 20
        t.start()
    }

    public func run(_ job: @escaping () -> Void) {
        condition.lock(); jobs.append(job); condition.signal(); condition.unlock()
    }

    /// Runs `job` there and waits for it.
    public func sync<T>(_ job: @escaping () throws -> T) throws -> T {
        let done = DispatchSemaphore(value: 0)
        var result: Result<T, Error>!
        run { result = Result(catching: job); done.signal() }
        done.wait()
        return try result.get()
    }
}
