import SwiftUI

struct PlaylistsPanel: View {
    var viewModel: MetronomeViewModel

    @State private var selectedPlaylistID: UUID?
    @State private var isCreatingPlaylist = false
    @State private var newPlaylistName = ""
    @State private var isAddingSong = false
    @State private var newSongName = ""
    @State private var renamingPlaylist: Playlist?
    @State private var renamingSong: (song: Song, playlistID: UUID)?
    @State private var renameText = ""

    private var selectedPlaylist: Playlist? {
        guard let selectedPlaylistID else { return nil }
        return viewModel.playlists.first { $0.id == selectedPlaylistID }
    }

    var body: some View {
        Group {
            if let selectedPlaylist {
                songListView(for: selectedPlaylist)
            } else {
                playlistListView
            }
        }
        .alert(L.newPlaylist, isPresented: $isCreatingPlaylist) {
            TextField(L.playlistNamePlaceholder, text: $newPlaylistName)
            Button(L.cancel, role: .cancel) { newPlaylistName = "" }
            Button(L.save) {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let playlist = viewModel.createPlaylist(name: name)
                newPlaylistName = ""
                selectedPlaylistID = playlist.id
            }
        }
        .alert(L.addSong, isPresented: $isAddingSong) {
            TextField(L.songNamePlaceholder, text: $newSongName)
            Button(L.cancel, role: .cancel) { newSongName = "" }
            Button(L.save) {
                guard let playlistID = selectedPlaylistID else { return }
                let name = newSongName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                try? viewModel.addCurrentSettingsAsSong(to: playlistID, name: name)
                newSongName = ""
            }
        }
        .alert(
            L.rename,
            isPresented: Binding(
                get: { renamingPlaylist != nil },
                set: { if !$0 { renamingPlaylist = nil } }
            )
        ) {
            TextField(L.playlistNamePlaceholder, text: $renameText)
            Button(L.cancel, role: .cancel) { renamingPlaylist = nil }
            Button(L.save) {
                guard let playlist = renamingPlaylist else { return }
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    viewModel.renamePlaylist(playlist, to: name)
                }
                renamingPlaylist = nil
            }
        }
        .alert(
            L.rename,
            isPresented: Binding(
                get: { renamingSong != nil },
                set: { if !$0 { renamingSong = nil } }
            )
        ) {
            TextField(L.songNamePlaceholder, text: $renameText)
            Button(L.cancel, role: .cancel) { renamingSong = nil }
            Button(L.save) {
                guard let target = renamingSong else { return }
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    viewModel.renameSong(target.song, in: target.playlistID, to: name)
                }
                renamingSong = nil
            }
        }
    }

    private var playlistListView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L.playlists)
                    .font(.headline)
                Spacer()
                Button {
                    newPlaylistName = ""
                    isCreatingPlaylist = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .buttonStyle(.plain)
            }

            if viewModel.playlists.isEmpty {
                emptyState(L.noPlaylists)
            } else {
                List {
                    ForEach(viewModel.playlists) { playlist in
                        playlistRow(playlist)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(height: 220)
            }
        }
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                Text(L.songsCount(playlist.songs.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                Button(L.run) { viewModel.runPlaylist(playlist) }
                    .disabled(playlist.songs.isEmpty)
                Button(L.duplicate) { viewModel.duplicatePlaylist(playlist) }
                Button(L.rename) {
                    renameText = playlist.name
                    renamingPlaylist = playlist
                }
                Button(L.delete, role: .destructive) { viewModel.deletePlaylist(playlist) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selectedPlaylistID = playlist.id
        }
    }

    private func songListView(for playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    selectedPlaylistID = nil
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)

                Text(playlist.name)
                    .font(.headline)
                    .lineLimit(1)

                Spacer()

                Button {
                    newSongName = ""
                    isAddingSong = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .buttonStyle(.plain)
            }

            if playlist.songs.isEmpty {
                emptyState(L.noSongs)
            } else {
                List {
                    ForEach(playlist.songs) { song in
                        songRow(song, in: playlist)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            viewModel.deleteSong(playlist.songs[index], in: playlist.id)
                        }
                    }
                    .onMove { offsets, destination in
                        viewModel.moveSongs(in: playlist.id, fromOffsets: offsets, toOffset: destination)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(height: 190)
            }
        }
    }

    private func songRow(_ song: Song, in playlist: Playlist) -> some View {
        HStack {
            Button {
                viewModel.playSong(song, in: playlist)
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.plain)

            Text(song.name)
                .lineLimit(1)

            Spacer()

            Menu {
                Button(L.rename) {
                    renameText = song.name
                    renamingSong = (song, playlist.id)
                }
                Button(L.updateFromCurrentSettings) {
                    try? viewModel.updateSongFromCurrentSettings(song, in: playlist.id)
                }
                Button(L.duplicate) { viewModel.duplicateSong(song, in: playlist.id) }
                Button(L.delete, role: .destructive) { viewModel.deleteSong(song, in: playlist.id) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
        }
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
    }
}
