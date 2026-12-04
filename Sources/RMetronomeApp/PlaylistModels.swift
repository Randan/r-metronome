import Foundation
import RMetronomeCore

struct Song: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var session: MetronomeSession

    init(id: UUID = UUID(), name: String, session: MetronomeSession) {
        self.id = id
        self.name = name
        self.session = session
    }
}

struct Playlist: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var songs: [Song]

    init(id: UUID = UUID(), name: String, songs: [Song] = []) {
        self.id = id
        self.name = name
        self.songs = songs
    }
}
