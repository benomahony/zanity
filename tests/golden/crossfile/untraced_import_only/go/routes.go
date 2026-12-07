package main

import "net/http"

func routes(mux *http.ServeMux) {
    mux.HandleFunc("/orders", func(w http.ResponseWriter, r *http.Request) {
        w.WriteHeader(http.StatusOK)
    })
}
