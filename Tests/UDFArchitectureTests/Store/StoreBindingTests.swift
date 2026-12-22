#if canImport(SwiftUI) && !os(Android)
import Observation
import SwiftUI
import Testing
@testable import UDFArchitecture

@Observable
private final class Settings {
    var notifications = false
    var volume = 0
}

private enum SettingsAction {
    case notificationsToggled(Bool)
    case volumeChanged(Int)
}

private let settingsReducer = Reducer<Settings, SettingsAction> { settings, action in
    switch action {
    case let .notificationsToggled(isOn):
        settings.notifications = isOn
    case let .volumeChanged(volume):
        settings.volume = min(max(volume, 0), 10)
    }
    return .none
}

@MainActor
@Suite struct StoreBindingTests {
    @Test func settingTheBindingSendsTheAction() {
        let store = Store(initialState: Settings(), reducer: settingsReducer)
        let notifications = store.binding(\.notifications, send: SettingsAction.notificationsToggled)

        notifications.wrappedValue = true

        #expect(store.notifications)
        #expect(notifications.wrappedValue)
    }

    @Test func theBindingReadsBackWhatTheReducerStored() {
        let store = Store(initialState: Settings(), reducer: settingsReducer)
        let volume = store.binding(\.volume, send: SettingsAction.volumeChanged)

        volume.wrappedValue = 42

        #expect(volume.wrappedValue == 10)
    }
}
#endif
