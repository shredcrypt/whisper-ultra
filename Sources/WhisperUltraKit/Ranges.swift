// The clean-up looks at the words before and after the one it is at, in several hundred places, and a preview can end at any word. One look past the end
// would end the app in the middle of what somebody says. So here, looking past the end finds nothing, and what was said gets typed.

/// `a..<b` with `b` before `a` is an empty range here, instead of the end of the app.
@inline(__always) func ..< (a: Int, b: Int) -> Range<Int> { Range(uncheckedBounds: (a, b < a ? a : b)) }
/// And `a...b` the same: it would end the app too, and an empty one cannot be written as a closed range.
@inline(__always) func ... (a: Int, b: Int) -> Range<Int> { a..<(b + 1) }

extension Range where Bound == Int {
    /// The part of it that there is, of so many words.
    @inline(__always) func within(_ n: Int) -> Range<Int> { let a = Swift.min(Swift.max(0, lowerBound), n); return a..<Swift.min(upperBound, n) }
}
extension Array where Element == String {
    @inline(__always) subscript(_ i: Int) -> String {
        get { i >= 0 && i < count ? withUnsafeBufferPointer { $0[i] } : "" }
        set { if i >= 0 && i < count { withUnsafeMutableBufferPointer { $0[i] = newValue } } }
    }
    @inline(__always) subscript(_ r: Range<Int>) -> ArraySlice<String> { dropFirst(r.within(count).lowerBound).prefix(r.within(count).count) }
    @inline(__always) subscript(_ r: ClosedRange<Int>) -> ArraySlice<String> { self[r.lowerBound..<(r.upperBound + 1)] }
    @inline(__always) subscript(_ r: PartialRangeFrom<Int>) -> ArraySlice<String> { self[r.lowerBound..<count] }
    @inline(__always) subscript(_ r: PartialRangeUpTo<Int>) -> ArraySlice<String> { self[0..<r.upperBound] }
}
extension Array where Element == LiveTranscript.Word {
    @inline(__always) subscript(_ i: Int) -> LiveTranscript.Word {
        get { i >= 0 && i < count ? withUnsafeBufferPointer { $0[i] } : .init(text: "", start: 0, end: 0, confidence: 0) }
        set { if i >= 0 && i < count { withUnsafeMutableBufferPointer { $0[i] = newValue } } }
    }
    @inline(__always) subscript(_ r: Range<Int>) -> ArraySlice<LiveTranscript.Word> { dropFirst(r.within(count).lowerBound).prefix(r.within(count).count) }
    @inline(__always) subscript(_ r: ClosedRange<Int>) -> ArraySlice<LiveTranscript.Word> { self[r.lowerBound..<(r.upperBound + 1)] }
    @inline(__always) subscript(_ r: PartialRangeFrom<Int>) -> ArraySlice<LiveTranscript.Word> { self[r.lowerBound..<count] }
    @inline(__always) subscript(_ r: PartialRangeUpTo<Int>) -> ArraySlice<LiveTranscript.Word> { self[0..<r.upperBound] }
}
