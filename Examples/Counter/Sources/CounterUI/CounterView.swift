#if canImport(SwiftUI)
import SwiftUI
import UDFArchitecture
import CounterFeature

public struct CounterView: View {
    @State private var store = Store(
        initialState: CounterState(),
        reducer: counterReducer
    )

    public init() {}

    public var body: some View {
        HStack(spacing: 24) {
            Button("−") { store.send(.decrement) }
            Text("\(store.state.count)")
                .monospacedDigit()
                .font(.largeTitle)
            Button("+") { store.send(.increment) }
        }
        .font(.title)
        .padding()
    }
}

#Preview {
    CounterView()
}
#endif
