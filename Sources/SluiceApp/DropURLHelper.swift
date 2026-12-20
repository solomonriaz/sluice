import Foundation
import UniformTypeIdentifiers

enum DropURLHelper {
    private final class URLCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []

        func append(_ url: URL) {
            lock.lock()
            urls.append(url)
            lock.unlock()
        }

        func snapshot() -> [URL] {
            lock.lock()
            let copy = urls
            lock.unlock()
            return copy
        }
    }

    static func handleDrop(
        providers: [NSItemProvider],
        onURLs: @escaping @MainActor ([URL]) -> Void
    ) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }

        let group = DispatchGroup()
        let collector = URLCollector()

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    collector.append(url.standardizedFileURL)
                } else if let url = item as? URL {
                    collector.append(url.standardizedFileURL)
                } else if let nsurl = item as? NSURL, let url = nsurl as URL? {
                    collector.append(url.standardizedFileURL)
                }
            }
        }

        group.notify(queue: .main) {
            let collected = collector.snapshot()
            if !collected.isEmpty {
                Task { @MainActor in
                    onURLs(collected)
                }
            }
        }
        return true
    }
}
