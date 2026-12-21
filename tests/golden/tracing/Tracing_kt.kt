package demo

import io.opentelemetry.api.trace.Tracer

class Orders {
    fun interpolated(tracer: Tracer, id: String) {
        val span = tracer.spanBuilder("order $id").startSpan()
        span.end()
    }

    fun concatenated(tracer: Tracer, id: String) {
        val span = tracer.spanBuilder("order " + id).startSpan()
        span.end()
    }

    fun fixed(tracer: Tracer, id: String) {
        val span = tracer.spanBuilder("order").startSpan()
        span.setAttribute("order.id", id)
        span.end()
    }

    fun other(tracer: Tracer, id: String) {
        val label = "order $id"
        println(label)
        val span = tracer.spanBuilder("order").startSpan()
        span.end()
    }
}
