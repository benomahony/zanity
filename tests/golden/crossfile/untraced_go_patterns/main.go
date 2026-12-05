package main

import (
	"net/http"

	"go.opentelemetry.io/otel"
)

var tracer = otel.Tracer("orders")

type cache struct{}

func (cache) Get(key string, load func() any) any {
	return load()
}

var prices cache

func getOrder(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
}

func loadPrices() any {
	return nil
}

func main() {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /orders/{id}", getOrder)
	prices.Get("prices", loadPrices)
	http.ListenAndServe(":8080", mux)
}
