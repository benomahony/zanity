import io.javalin.Javalin

class Routes {
    fun register(app: Javalin, prices: Map<String, String>) {
        app.get("/refunds") { ctx -> ctx.result("refunded") }
        app.post("/charges", ::charge)
        prices.get("small")
    }
}
