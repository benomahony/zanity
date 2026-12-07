package main

import (
	"net/http"

	"go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp"
	"go.opentelemetry.io/otel"
)

var tracer = otel.Tracer("orders")

func publicOrder(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
}

func main() {
	publicMux := http.NewServeMux()
	publicOrder := func(w http.ResponseWriter, r *http.Request) {
		ctx, span := tracer.Start(r.Context(), "wrappedOrder")
		defer span.End()
		w.WriteHeader(http.StatusOK)
		_ = ctx
	}
	publicMux.HandleFunc("GET /orders/{id}", publicOrder)

	// Mux instances are unrelated: only publicMux handles the public server.
	adminMux := http.NewServeMux()
	adminHandler := otelhttp.NewHandler(adminMux, "admin")
	go http.ListenAndServe(":8081", adminHandler)
	http.ListenAndServe(":8080", publicMux)
}
