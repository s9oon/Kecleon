package main

import (
	"log"
	"net/http"
)

func main() {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})

	mux.HandleFunc("POST /join", func(w http.ResponseWriter, r *http.Request) {
		// TODO: auth -> allocate -> mint -> {addr, token}
		http.Error(w, "not implemented", http.StatusNotImplemented)
	})

	log.Println("backend listening on :8080")
	log.Fatal(http.ListenAndServe(":8080", mux))
}
