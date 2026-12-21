import io.opentelemetry.api.GlobalOpenTelemetry
import io.opentelemetry.api.trace.Tracer
import io.opentelemetry.instrumentation.annotations.WithSpan

class OrderController {
    private val tracer: Tracer = GlobalOpenTelemetry.getTracer("orders")

    @GetMapping("/orders/{id}")
    fun order(id: String): String = id

    @PostMapping("/orders")
    fun create(body: String): String {
        val span = tracer.spanBuilder("create").startSpan()
        span.end()
        return body
    }

    @WithSpan
    @DeleteMapping("/orders/{id}")
    fun delete(id: String): String = id

    fun total(id: String): String = id
}
