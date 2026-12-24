import Testing
@_spi(Testing) import UDFArchitecture

// A request the feature never makes would hang the run, so a time limit fails the test instead.
// Not on WASI: its single thread can't run anything else while the limit's timer sleeps.
#if !os(WASI)
@Suite(.timeLimit(.minutes(1)))
#endif
@MainActor
struct SearchFeatureTests {
    @Test func showsResultsAndStopsLoading() async throws {
        let api = MockSearchAPI()
        let store = makeStore(api: api)

        store.send(.queryChanged("swift"))
        #expect(store.isLoading)

        let request = try #require(await api.nextRequest())
        #expect(request.query == "swift")
        request.answer.resume(returning: ["Swift.org"])
        try await store.settled()

        #expect(store.results == ["Swift.org"])
        #expect(!store.isLoading)
    }

    @Test func failureStopsLoading() async throws {
        let api = MockSearchAPI()
        let store = makeStore(api: api)

        store.send(.queryChanged("swift"))
        let request = try #require(await api.nextRequest())
        request.answer.resume(throwing: Offline())
        try await store.settled()

        #expect(store.didFail)
        #expect(!store.isLoading)
    }

    @available(anyAppleOS 26.0, *)
    @Test func newerQueryReplacesTheOneInFlight() async throws {
        let api = MockSearchAPI()
        let store = makeStore(api: api)

        store.send(.queryChanged("sw"))
        let older = try #require(await api.nextRequest())
        store.send(.queryChanged("swift"))
        let newer = try #require(await api.nextRequest())

        // The older answer has to come last, or the newer one would hide it by overwriting it.
        newer.answer.resume(returning: ["Swift.org"])
        #expect(await store.waitUntil(timeout: .seconds(1)) { $0.results == ["Swift.org"] })
        older.answer.resume(returning: ["Swimming"])
        try await store.settled()

        #expect(store.results == ["Swift.org"])
        #expect(!store.isLoading)
    }

    @available(anyAppleOS 26.0, *)
    @Test func followsTrendingTermsUntilItDisappears() async throws {
        let api = MockSearchAPI()
        let store = makeStore(api: api)

        store.send(.appeared)
        api.trending.continuation.yield(["concurrency"])
        #expect(await store.waitUntil(timeout: .seconds(1)) { $0.trendingTerms == ["concurrency"] })

        // The stream never finishes, so the store can only settle if the effect was cancelled.
        store.send(.disappeared)
        try await store.settled()
    }

    private func makeStore(api: MockSearchAPI) -> Store<SearchState, SearchAction> {
        Store(initialState: SearchState(), reducer: makeSearchReducer(api: api, debounce: {}))
    }
}

// Hands each search to the test, which answers it when it wants to.
private struct MockSearchAPI: SearchAPI {
    struct Request: Sendable {
        let query: String
        // Ignores cancellation, so a test can answer a search that was already replaced.
        let answer: CheckedContinuation<[String], any Error>
    }

    let trending = AsyncStream.makeStream(of: [String].self)
    private let requests = AsyncStream.makeStream(of: Request.self)

    func search(_ query: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { answer in
            requests.continuation.yield(Request(query: query, answer: answer))
        }
    }

    func trendingTerms() -> AsyncStream<[String]> {
        trending.stream
    }

    // Returns once the feature has called `search`, so that search is known to be in flight.
    func nextRequest() async -> Request? {
        await requests.stream.first { _ in true }
    }
}

private struct Offline: Error {}
