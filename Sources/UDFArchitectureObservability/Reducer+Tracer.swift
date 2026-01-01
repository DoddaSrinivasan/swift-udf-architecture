import UDFArchitecture
@preconcurrency import OpenTelemetryApi

extension Reducer where Action: TraceableAction, Action: Sendable {
    public func traced(instrumentationName: String) -> Self {
        Reducer { state, action in
            let span = makeSpan(
                action: action,
                instrumentationName: instrumentationName
            )
            
            guard let effect = childSpan(
                "state.updates",
                instrumentationName: instrumentationName,
                parent: span,
                operation: { _ in
                    return reduce(&state, action)
                }
            ) else {
                span.status = .ok
                span.end()
                return .none
            }
            
            return .async(id: effect.id, owner: effect.owner) { send in
                await childSpan(
                    "effect.run",
                    instrumentationName: instrumentationName,
                    parent: span,
                ) { childSpan in
                    await effect.run(send)
                    childSpan?.setAttribute(
                        key: "cancelled",
                        value: .bool(Task.isCancelled)
                    )
                }
                span.status = .ok
                span.end()
            }
        }
    }
    
    private func makeSpan(action: Action, instrumentationName: String) -> Span {
        return OpenTelemetry.instance
            .tracerProvider.get(instrumentationName: "\(instrumentationName)")
            .spanBuilder(spanName: "action.\(action.spanName)")
            .setSpanKind(spanKind: .internal)
            .setParent(OpenTelemetry.instance.contextProvider.activeSpan)
            .startSpan()
    }
}

