import Vapor

func routes(_ app: Application) throws {
    app.get("orders") { req in
        return "orders"
    }
}
