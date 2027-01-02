import SwiftUI

// SwiftUI's animations start here: `withMotion` for `withAnimation`, `.motion(_:value:)` for `.animation(_:value:)`. They do
// what SwiftUI's own do, and tell MotionLog, whose hook on Core Animation can't see them (Tests/Motions, docs/testing.md).
// scripts/lint.py (`swiftui-animation-direct`) keeps it so.

func withMotion<Result>(_ animation: Animation? = .default, function: String = #function, file: String = #fileID, line: Int = #line,
                        _ body: () throws -> Result) rethrows -> Result {
    MotionLog.starts(animation, function, file, line)
    return try withAnimation(animation, body)
}

func withMotion<Result>(_ animation: Animation? = .default, function: String = #function, file: String = #fileID, line: Int = #line,
                        _ body: () throws -> Result, completion: @escaping () -> Void) rethrows -> Result {
    MotionLog.starts(animation, function, file, line)
    return try withAnimation(animation, body, completion: completion)
}

extension View {
    func motion<V: Equatable>(_ animation: Animation?, value: V, function: String = #function, file: String = #fileID, line: Int = #line) -> some View {
        MotionLog.starts(animation, function, file, line)
        return self.animation(animation, value: value)
    }
}
