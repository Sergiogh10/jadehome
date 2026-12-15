import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

public enum JadeAPIFactory {
    /// Cliente generado con la cabecera `X-JH-Client`, el token (si hay) y fechas ISO 8601 con milisegundos,
    /// que es lo que emite el servidor.
    public static func makeClient(baseURL: URL, clientKey: String, tokens: (any AccessTokenProvider)?, transport: (any ClientTransport)? = nil) -> Client {
        Client(
            serverURL: baseURL,
            configuration: Configuration(dateTranscoder: .iso8601WithFractionalSeconds),
            transport: transport ?? URLSessionTransport(),
            middlewares: [JHMiddleware(clientKey: clientKey, tokens: tokens)]
        )
    }
}
