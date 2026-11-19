import SwiftUI

struct TrendingAndDiscoverView: View {
    @StateObject private var catalog = CatalogManager()
    @State private var queryText: String = ""
    let onSelectTrack: (SongTrack) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("المصدر", selection: $catalog.selectedSource) {
                    ForEach([MusicSource.youtubeMusic, MusicSource.spotify]) { source in
                        Text(source.badgeTitle).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .onChange(of: catalog.selectedSource) { _, _ in
                    Task {
                        await catalog.loadTrending()
                        if !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            await catalog.performSearch(query: queryText)
                        }
                    }
                }

                if let errorMessage = catalog.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }

                List {
                    if queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Section("الأغاني الرائجة") {
                            if catalog.isLoadingTrending {
                                ProgressView("جاري تحميل الأغاني الرائجة...")
                            } else if catalog.trendingTracks.isEmpty {
                                Text("لا توجد أغاني رائجة معروضة حالياً.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(catalog.trendingTracks) { track in
                                    TrackRowView(track: track, onSelect: { onSelectTrack(track) })
                                }
                            }
                        }
                    } else {
                        Section("نتائج البحث") {
                            if catalog.isSearching {
                                ProgressView("جاري البحث...")
                            } else if catalog.searchResults.isEmpty {
                                Text("لا توجد نتائج مطابقة.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(catalog.searchResults) { track in
                                    TrackRowView(track: track, onSelect: { onSelectTrack(track) })
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("الموسيقى والرائج")
            .searchable(text: $queryText, prompt: "ابحث في YouTube Music أو Spotify...")
            .onSubmit(of: .search) {
                Task { await catalog.performSearch(query: queryText) }
            }
            .onChange(of: queryText) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    catalog.searchResults = []
                }
            }
            .task {
                await catalog.loadTrending()
            }
            .refreshable {
                await catalog.loadTrending()
            }
        }
    }
}

private struct TrackRowView: View {
    let track: SongTrack
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                AsyncImage(url: track.artworkURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.secondary.opacity(0.15))
                            .overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(track.artist) • \(track.source.badgeTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if track.playableURL != nil {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                } else if track.externalURL != nil {
                    Image(systemName: "arrow.up.right.square")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
