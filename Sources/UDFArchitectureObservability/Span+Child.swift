import OpenTelemetryApi
import OpenTelemetrySdk
import OpenTelemetryConcurrency

public extension SpanBuilderBase {
    @discardableResult func setParent(_ parent: Span?) -> Self {
        if let parent = parent {
            setParent(parent)
        } else {
            setNoParent()
        }
    }
    
    @discardableResult func setAttributes( _ attributes: [String: String] = [:]) -> Self {
        attributes.forEach { key, value in
            setAttribute(key: key, value: value)
        }
        return self
    }
}

// Async
public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    parent: Span? = OpenTelemetryConcurrency.OpenTelemetry.instance.contextProvider.activeSpan,
    attributes: [String: String] = [:],
    operation: (SpanBase) async -> T
) async -> T {
    await makeSpanBuilder(
        name,
        instrumentationName: instrumentationName,
        parent: parent,
        attributes: attributes
    ).withActiveSpan(operation)
}

public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    parent: Span? = OpenTelemetryConcurrency.OpenTelemetry.instance.contextProvider.activeSpan,
    attributes: [String: String] = [:],
    operation: (SpanBase) async throws -> T
) async rethrows -> T {
    return try await makeSpanBuilder(
        name,
        instrumentationName: instrumentationName,
        parent: parent,
        attributes: attributes
    ).withActiveSpan(operation)
}

public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    parent: Span? = OpenTelemetryConcurrency.OpenTelemetry.instance.contextProvider.activeSpan,
    attributes: [String: String] = [:],
    operation: (SpanBase) -> T
) -> T {
    return makeSpanBuilder(
        name,
        instrumentationName: instrumentationName,
        parent: parent,
        attributes: attributes
    ).withActiveSpan(operation)
}

public func childSpan<T>(
    _ name: String,
    instrumentationName: String,
    parent: Span? = OpenTelemetryConcurrency.OpenTelemetry.instance.contextProvider.activeSpan,
    attributes: [String: String] = [:],
    operation: (SpanBase) -> T?
) -> T? {
    return makeSpanBuilder(
        name,
        instrumentationName: instrumentationName,
        parent: parent,
        attributes: attributes
    ).withActiveSpan(operation)
}

private func makeSpanBuilder(
    _ name: String,
    instrumentationName: String,
    parent: Span? = OpenTelemetryConcurrency.OpenTelemetry.instance.contextProvider.activeSpan,
    attributes: [String: String] = [:],
) -> SpanBuilderBase {
    OpenTelemetry.instance
        .tracerProvider
        .get(instrumentationName: instrumentationName)
        .spanBuilder(spanName: name)
        .setParent(parent)
        .setAttributes(attributes)
}
