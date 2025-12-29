import UDFArchitecture
@preconcurrency import OpenTelemetryApi

public enum ActionContext {}

extension ActionContext {
    @TaskLocal
    public static var span: Span?
}
