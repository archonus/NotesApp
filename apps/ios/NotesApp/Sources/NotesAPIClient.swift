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

    init(baseURL: URL = URL(string: "http://127.0.0.1:8080")!, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func fetchNotes() async throws -> [Note] {
        let (data, response) = try await session.data(for: request(path: ["api", "notes"]))
        try validate(response: response, data: data)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([Note].self, from: data)
    }

    func createNote(title: String, body: String) async throws -> Note {
        var request = request(path: ["api", "notes"], method: "POST")
        request.httpBody = try JSONEncoder().encode(CreateNoteRequest(id: nil, title: title, body: body))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Note.self, from: data)
    }

    func createNote(id: UUID, title: String, body: String) async throws -> Note {
        var request = request(path: ["api", "notes"], method: "POST")
        request.httpBody = try JSONEncoder().encode(CreateNoteRequest(id: id, title: title, body: body))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Note.self, from: data)
    }

    func updateNote(id: UUID, title: String, body: String) async throws -> Note {
        var request = request(path: ["api", "notes", id.uuidString], method: "PUT")
        request.httpBody = try JSONEncoder().encode(UpdateNoteRequest(title: title, body: body))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Note.self, from: data)
    }

    func deleteNote(id: UUID) async throws {
        let (data, response) = try await session.data(for: request(path: ["api", "notes", id.uuidString], method: "DELETE"))
        try validate(response: response, data: data)
    }

    private func request(path: [String], method: String = "GET") -> URLRequest {
        var url = baseURL
        for component in path {
            url.appendPathComponent(component)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ClientError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let payload = try? JSONDecoder().decode(ServerError.self, from: data) {
                throw ClientError.serverError(statusCode: httpResponse.statusCode, message: payload.error)
            }
            throw ClientError.serverError(statusCode: httpResponse.statusCode, message: "The backend returned an unexpected response.")
        }
    }

    private struct ServerError: Decodable {
        let error: String
    }
}
