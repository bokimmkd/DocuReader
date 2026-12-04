import SwiftUI

struct ReaderRelease: Decodable, Equatable {
    let version: String
    let build: Int?

    func isNewer(than installed: ReaderRelease) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        let local = installed.version.split(separator: ".").compactMap { Int($0) }
        for index in 0..<max(parts.count, local.count) {
            let a = index < parts.count ? parts[index] : 0
            let b = index < local.count ? local[index] : 0
            if a != b { return a > b }
        }
        guard let build, let current = installed.build else { return false }
        return build > current
    }
}

@MainActor
final class ReaderUpdates: ObservableObject {
    @Published private(set) var available: ReaderRelease?
    private var deferred: ReaderRelease?
    private var requestNumber = 0

    #if WREADER_INTERNAL
    let channel = "TestFlight"
    let destination = URL(string:"https://testflight.apple.com/v1/app/6842603360")!
    #else
    let channel = "App Store"
    let destination = URL(string:"https://apps.apple.com/app/id6842603360")!
    #endif

    func later() { deferred = available; available = nil }
    func endVisit() { requestNumber += 1; deferred = nil; available = nil }

    func check(manual: Bool = false) async -> String? {
        requestNumber += 1
        let ticket = requestNumber
        if manual { deferred = nil }
        do {
            let remote = try await fetch()
            guard !Task.isCancelled, ticket == requestNumber else { return nil }
            let info = Bundle.main.infoDictionary
            let local = ReaderRelease(version: info?["CFBundleShortVersionString"] as? String ?? "0",
                                      build: Int(info?["CFBundleVersion"] as? String ?? "0"))
            let newer = remote.isNewer(than:local)
            available = newer && deferred != remote ? remote : nil
            return manual && !newer ? "You're up to date with the version available on " + channel + "." : nil
        } catch {
            guard manual, !Task.isCancelled, ticket == requestNumber else { return nil }
            return "Could not check for updates. Try again when connected."
        }
    }

    private func fetch() async throws -> ReaderRelease {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-simulate-newer-release") {
            return ReaderRelease(version:"99.0",build:99)
        }
        #endif
        #if WREADER_INTERNAL
        let url = URL(string:"https://raw.githubusercontent.com/bokimmkd/DocuReader/wreader-beta-availability/available.json")!
        #else
        var query = URLComponents(string:"https://itunes.apple.com/lookup")!
        query.queryItems = [URLQueryItem(name:"id",value:"6842603360"),
                            URLQueryItem(name:"country",value:Locale.current.region?.identifier ?? "US")]
        guard let url = query.url else { throw URLError(.badURL) }
        #endif
        let request = URLRequest(url:url, cachePolicy:.useProtocolCachePolicy, timeoutInterval:12)
        let (data,response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        #if WREADER_INTERNAL
        return try JSONDecoder().decode(ReaderRelease.self,from:data)
        #else
        struct Listing: Decodable { let bundleId: String; let version: String }
        struct Lookup: Decodable { let results: [Listing] }
        let listings = try JSONDecoder().decode(Lookup.self,from:data)
        guard let item = listings.results.first(where:{ $0.bundleId == Bundle.main.bundleIdentifier }) else { throw URLError(.resourceUnavailable) }
        return ReaderRelease(version:item.version,build:nil)
        #endif
    }
}
