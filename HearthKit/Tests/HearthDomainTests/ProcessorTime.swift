import Foundation

/// The processor's time a piece of work took on the thread that did it, for a test that says the work does not
/// grow with the square of its length.
///
/// It is not the time on the clock: the time this thread spent waiting its turn on a busy machine is not counted,
/// so such a test says the same however many other things the machine is doing. Only for work that does not
/// suspend, which stays on one thread.
enum ProcessorTime {
    /// The processor's time `work` took, in seconds.
    static func seconds(for work: () -> Void) -> Double {
        let started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started) / 1_000_000_000
    }
}
