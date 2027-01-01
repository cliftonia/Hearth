public extension Comparable {
    /// The value, or the nearest end of the range when it lies outside it.
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
