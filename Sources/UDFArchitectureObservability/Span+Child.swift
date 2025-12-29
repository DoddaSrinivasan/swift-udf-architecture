@preconcurrency import OpenTelemetryApi

public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    attributes: [String: String] = [:],
    operation: () async -> T,
    isolation: isolated (any Actor)? = #isolation
) async -> T {
    let span = makeSpan(
        name,
        instrumentationName: instrumentationName,
        attributes: attributes
    )
    
    return await ActionContext.$span.withValue(
        span,
        operation: {
            defer { span.end() }
            return await operation()
        }
    )
}

public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    attributes: [String: String] = [:],
    operation: () -> T,
    isolation: isolated (any Actor)? = #isolation
) -> T {
    let span = makeSpan(
        name,
        instrumentationName: instrumentationName,
        attributes: attributes
    )
    
    return ActionContext.$span.withValue(span) {
        defer { span.end() }
        return operation()
    }
}

private func makeSpan(
    _ name: String,
    instrumentationName: String,
    attributes: [String: String] = [:],
    isolation: isolated (any Actor)? = #isolation
) -> any Span {
    let spanBuilder = OpenTelemetry.instance
        .tracerProvider
        .get(instrumentationName: instrumentationName)
        .spanBuilder(spanName: name)
    
    if let parent = ActionContext.span {
        spanBuilder.setParent(parent)
    }
    
    attributes.forEach {
        spanBuilder.setAttribute(key: $0.key, value: $0.value)
    }
    
    return spanBuilder.startSpan()
}
