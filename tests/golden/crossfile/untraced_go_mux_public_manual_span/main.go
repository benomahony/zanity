package main

import (
	"net/http"

	"go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp"
	"go.opentelemetry.io/otel"
)

var tracer = otel.Tracer("orders")

func publicOrder(w http.ResponseWriter, r *http.Request) {
	ctx, span := tracer.Start(r.Context(), "publicOrder")
	defer span.End()
	w.WriteHeader(http.StatusOK)
	_ = ctx
}

func main() {
	publicMux := http.NewServeMux()
	publicMux.HandleFunc("GET /orders/{id}", publicOrder)

	// Mux instances are unrelated: only publicMux handles the public server.
	adminMux := http.NewServeMux()
	adminHandler := otelhttp.NewHandler(adminMux, "admin")
	go http.ListenAndServe(":8081", adminHandler)
	http.ListenAndServe(":8080", publicMux)
}
