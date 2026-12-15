import Foundation

struct HealthResponse: Decodable, Sendable, Equatable {
    let status: String
    let db: String?
}

enum HealthError: Error, Sendable, Equatable {
    case sinConexion
    case httpStatus(Int)
    case respuestaInvalida
}

/// Cliente mínimo de `/health`. En la fase 1 lo sustituye el cliente generado `JadeAPI`.
struct HealthClient: Sendable {
    let config: AppConfig
    var session: URLSession = .shared

    func fetch() async throws -> HealthResponse {
        var request = URLRequest(url: config.apiBaseURL.appending(path: "health"))
        request.timeoutInterval = 10
        request.setValue(config.clientKey, forHTTPHeaderField: "X-JH-Client")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw HealthError.sinConexion
        }
        guard let http = response as? HTTPURLResponse else { throw HealthError.respuestaInvalida }
        guard http.statusCode == 200 else { throw HealthError.httpStatus(http.statusCode) }
        do {
            return try JSONDecoder().decode(HealthResponse.self, from: data)
        } catch {
            throw HealthError.respuestaInvalida
        }
    }
}
