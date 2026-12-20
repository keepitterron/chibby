// SPDX-License-Identifier: GPL-3.0-or-later

/// A frame or payload that breaks a wire-format rule. Encoding refuses such a frame rather than
/// emitting bytes the cluster would reject or misread.
public struct ProjectionError: Error, Equatable, Sendable, CustomStringConvertible {

    /// What rule was broken.
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String { message }
}

@inline(__always)
func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition {
        throw ProjectionError(message())
    }
}
