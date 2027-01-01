package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"time"

	pb "agones.dev/agones/pkg/allocation/go"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	addr := os.Getenv("AGONES_ALLOCATOR_ADDR")
	if addr == "" {
		return fmt.Errorf("AGONES_ALLOCATOR_ADDR is not set")
	}

	namespace := os.Getenv("NAMESPACE")
	if namespace == "" {
		namespace = "default"
	}

	cert, err := os.ReadFile(os.Getenv("CERT_FILE"))
	if err != nil {
		return fmt.Errorf("read CERT_FILE: %w", err)
	}
	key, err := os.ReadFile(os.Getenv("KEY_FILE"))
	if err != nil {
		return fmt.Errorf("read KEY_FILE: %w", err)
	}
	ca, err := os.ReadFile(os.Getenv("TLS_CA_FILE"))
	if err != nil {
		return fmt.Errorf("read TLS_CA_FILE: %w", err)
	}

	creds, err := allocatorCredentials(cert, key, ca)
	if err != nil {
		return err
	}

	conn, err := grpc.NewClient(addr, grpc.WithTransportCredentials(creds))
	if err != nil {
		return fmt.Errorf("create allocator client: %w", err)
	}
	defer conn.Close()

	client := pb.NewAllocationServiceClient(conn)

	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintln(w, "hello from Kecleon controlplane")
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		fmt.Fprintln(w, "ok")
	})

	log.Printf("listening on :%s", port)
	if err := http.ListenAndServe(":"+port, mux); err != nil {
		log.Fatal(err)
	}
}