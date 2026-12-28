import CoreNetwork
import Foundation
import HTTPTypes
import OpenAPIRuntime

struct FalseDinaEnvelope: ClientTransport {
    let server: PreviewServer
    let operation: String

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(
            request, body: body, baseURL: baseURL, operationID: operationID
        )
        guard operationID == operation, response.status == .ok, let content else { return (response, content) }
        let bytes = try await Data(collecting: content, upTo: 1 << 20)
        guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw APIProblem(.unreachable)
        }
        envelope["ok"] = false
        return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
    }
}
