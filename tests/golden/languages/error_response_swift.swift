import Vapor

func bad(_ request: Request) throws -> Response {
    throw Vapor.Abort(.ok)
}

func unavailable(_ request: Request) throws -> Response {
    throw Vapor.Abort(.serviceUnavailable)
}
