import Foundation

struct NotesAPIClient {
    enum ClientError: LocalizedError {
        case invalidResponse
        case serverError(statusCode: Int, message: String)
        case decodingFailed

        var errorDescription: String? {
            switch self {
            case .invalidResponse:
                return "The backend returned an unexpected response."
            case .serverError(_, let message):
                return message
            case .decodingFailed:
                return "The server response could not be decoded."
            }
        }

        var statusCode: Int? {
            switch self {
            case .serverError(let statusCode, _):
                return statusCode
            case .invalidResponse, .decodingFailed:
                return nil
            }
        }
    }

    private let baseURL: URL
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(baseURL: URL = URL(string: "http://127.0.0.1:8080")!, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
        decoder.keyDecodingStrategy = .convertFromSnakeCase
    }

    func getNotesMetadata() async throws -> [NoteMetadata] {
        let (data, response) = try await session.data(for: request(path: ["api", "notes", "metadata"]))
        try validate(response: response, data: data)
        return try decoder.decode([NoteMetadata].self, from: data)
    }

    func getNote(id: String) async throws -> Note {
        let (data, response) = try await session.data(for: request(path: ["api", "notes", id]))
        try validate(response: response, data: data)
        return try decodeServerNote(from: data)
    }

    func fetchNotes() async throws -> [Note] {
        let (data, response) = try await session.data(for: request(path: ["api", "notes"]))
        try validate(response: response, data: data)
        return try decoder.decode([ServerNote].self, from: data).map { serverNote in
            Note(
                id: serverNote.id,
                title: serverNote.title,
                body: serverNote.body,
                createdAt: serverNote.createdAt,
                updatedAt: serverNote.updatedAt,
                lastSyncedAt: serverNote.updatedAt
            )
        }
    }

    func createNote(request payload: CreateNoteRequest) async throws -> Note {
        var urlRequest = request(path: ["api", "notes"], method: "POST")
        urlRequest.httpBody = try encoder.encode(payload)
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: urlRequest)
        try validate(response: response, data: data)
        return try decodeServerNote(from: data)
    }

    func createNote(id: String, title: String, body: String) async throws -> Note {
        try await createNote(request: CreateNoteRequest(id: id, title: title, body: body))
    }

    func updateNote(id: String, request payload: UpdateNoteRequest) async throws -> Note {
        var urlRequest = request(path: ["api", "notes", id], method: "PUT")
        urlRequest.httpBody = try encoder.encode(payload)
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: urlRequest)
        try validate(response: response, data: data)
        return try decodeServerNote(from: data)
    }

    func updateNote(id: String, title: String, body: String, lastSyncAt: Int64?) async throws -> Note {
        try await updateNote(id: id, request: UpdateNoteRequest(title: title, body: body, lastSyncAt: lastSyncAt))
    }

    func deleteNote(id: String) async throws {
        let (data, response) = try await session.data(for: request(path: ["api", "notes", id], method: "DELETE"))
        try validate(response: response, data: data)
    }

    private func request(path: [String], method: String = "GET") -> URLRequest {
        var url = baseURL
        for component in path {
            url.appendPathComponent(component)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        return urlRequest
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ClientError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let payload = try? decoder.decode(ServerError.self, from: data) {
                throw ClientError.serverError(statusCode: httpResponse.statusCode, message: payload.error)
            }

            throw ClientError.serverError(
                statusCode: httpResponse.statusCode,
                message: "The backend returned an unexpected response."
            )
        }
    }

    private func decodeServerNote(from data: Data) throws -> Note {
        let serverNote = try decoder.decode(ServerNote.self, from: data)
        return Note(
            id: serverNote.id,
            title: serverNote.title,
            body: serverNote.body,
            createdAt: serverNote.createdAt,
            updatedAt: serverNote.updatedAt,
            lastSyncedAt: serverNote.updatedAt
        )
    }

    private struct ServerNote: Decodable {
        let id: String
        let title: String
        let body: String
        let createdAt: Int64
        let updatedAt: Int64
    }

    private struct ServerError: Decodable {
        let error: String
    }
}