import UDFArchitecture
@preconcurrency import OpenTelemetryApi

extension Reducer where Action: TraceableAction, Action: Sendable {
    public func traced(instrumentationName: String) -> Self {
        Reducer { state, action in
            let tracer = OpenTelemetry.instance.tracerProvider.get(
                instrumentationName: "app.\(instrumentationName)"
            )

            let spanBuilder = tracer
                .spanBuilder(spanName: "action: \(action.spanName)")
                .setSpanKind(spanKind: .internal)

            if let parent = ActionContext.span {
                spanBuilder.setParent(parent)
            }

            let span = spanBuilder.startSpan()
            return ActionContext.$span.withValue(span) {
                guard let effect = reduce(&state, action) else {
                    span.end()
                    return .none
                }

                return .async(id: effect.id, owner: effect.owner) { send in
                    return await ActionContext.$span.withValue(span) {
                        await childSpan(
                            "effect: \(action.spanName)",
                            instrumentationName: instrumentationName
                        ) {
                            await effect.run(send)
                            ActionContext.span?.setAttribute(
                                key: "cancelled",
                                value: .bool(Task.isCancelled)
                            )
                        }
                    }
                }
            }
        }
    }
}
