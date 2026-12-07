import GalleryKit
import GPCore
import LibraryKit
import SwiftUI

/// Community gallery: browse the index, install with sha256 verification,
/// spot updates. Fully optional — the app works offline without it.
struct GalleryView: View {
    @Environment(GalleryClient.self) private var gallery
    @Environment(LibraryStore.self) private var library
    @Environment(WallpaperCoordinator.self) private var coordinator
    @Environment(ImportPipelineBox.self) private var pipeline

    @State private var search = ""
    @State private var installing: Set<String> = []
    @State private var installError: String?

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 320), spacing: 16)]

    private var entries: [GalleryEntry] {
        let all = gallery.index?.entries ?? []
        guard !search.isEmpty else { return all }
        let needle = search.lowercased()
        return all.filter {
            $0.title.lowercased().contains(needle)
                || ($0.tags ?? []).contains { $0.lowercased().contains(needle) }
                || ($0.author ?? "").lowercased().contains(needle)
        }
    }

    var body: some View {
        Group {
            if let index = gallery.index, !index.entries.isEmpty {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(entries) { entry in
                            GalleryCard(
                                entry: entry,
                                state: cardState(entry),
                                install: { install(entry) },
                                apply: { applyInstalled(entry) }
                            )
                        }
                    }
                    .padding(16)
                }
            } else if gallery.isRefreshing {
                ProgressView("Loading gallery…")
            } else {
                ContentUnavailableView {
                    Label("Gallery unavailable", systemImage: "wifi.slash")
                } description: {
                    Text(gallery.lastError ?? "No cached gallery yet — try refreshing.")
                } actions: {
                    Button("Refresh") { Task { await gallery.refresh() } }
                }
            }
        }
        .searchable(text: $search, prompt: "Search wallpapers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    Task { await gallery.refresh() }
                }
                .disabled(gallery.isRefreshing)
            }
        }
        .task {
            // Always revalidate on open — the ETag turns no-change into a 304.
            await gallery.refresh()
        }
        .alert("Install failed", isPresented: .init(
            get: { installError != nil },
            set: { if !$0 { installError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(installError ?? "")
        }
        .navigationTitle("Gallery")
    }

    private func cardState(_ entry: GalleryEntry) -> GalleryCard.State {
        if installing.contains(entry.slug) { return .installing }
        if let installed = library.items.first(where: { $0.gallerySlug == entry.slug }) {
            return installed.galleryVersion == entry.version ? .installed : .updateAvailable
        }
        return .available
    }

    private func install(_ entry: GalleryEntry) {
        installing.insert(entry.slug)
        Task {
            defer { installing.remove(entry.slug) }
            do {
                let previous = library.items.first { $0.gallerySlug == entry.slug }
                let item = try await gallery.install(entry, pipeline: pipeline.pipeline, library: library)
                if let previous, previous.id != item.id {
                    await coordinator.replace(previous, with: item)
                }
            } catch let GalleryError.checksumMismatch(expected, actual) {
                installError = "Checksum mismatch for \(entry.title) — download rejected.\nExpected \(expected.prefix(12))…, got \(actual.prefix(12))…"
            } catch {
                installError = "\(entry.title): \(error.localizedDescription)"
            }
        }
    }

    private func applyInstalled(_ entry: GalleryEntry) {
        guard let item = library.items.first(where: { $0.gallerySlug == entry.slug }) else { return }
        Task { await coordinator.apply(item, to: .allDisplays) }
    }
}

struct GalleryCard: View {
    enum State {
        case available, installing, installed, updateAvailable
    }

    let entry: GalleryEntry
    let state: State
    let install: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AsyncImage(url: URL(string: entry.preview)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fill)
                case .failure:
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                default:
                    ProgressView()
                }
            }
            .frame(height: 140)
            .frame(maxWidth: .infinity)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.callout).lineLimit(1)
                    Text("\(entry.author ?? "unknown") · \(entry.license)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                actionButton
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch state {
        case .available:
            Button("Get") { install() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        case .installing:
            ProgressView().controlSize(.small)
        case .installed:
            Button("Apply") { apply() }
                .controlSize(.small)
        case .updateAvailable:
            Button("Update") { install() }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
        }
    }
}
