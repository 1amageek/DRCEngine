public enum NativeSourceAntennaError: Error, Sendable, Equatable {
    case invalid(String)
    case unsupported(String)
    case arithmeticOverflow
    case quota(String)
    case cancelled
}
