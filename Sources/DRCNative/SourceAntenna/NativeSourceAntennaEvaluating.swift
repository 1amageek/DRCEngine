public protocol NativeSourceAntennaEvaluating: Sendable {
    func evaluate(_ input: borrowing NativeSourceAntennaInput, budget: inout NativeSourceAntennaBudget,
                  isCancelled: @Sendable () -> Bool) throws(NativeSourceAntennaError) -> NativeSourceAntennaResult
}
