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
	})
	mux.HandleFunc("POST /join", func(w http.ResponseWriter, r *http.Request) {
		join(w, r, client, namespace)
	})

	log.Printf("backend listening on :%s", port)
	return http.ListenAndServe(":"+port, mux)
}

type joinResponse struct {
	Address        string `json:"address"`
	Port           int32  `json:"port"`
	GameServerName string `json:"gameServerName"`
}

func join(w http.ResponseWriter, r *http.Request, client pb.AllocationServiceClient, namespace string) {
	ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
	defer cancel()

	resp, err := client.Allocate(ctx, &pb.AllocationRequest{
		Namespace: namespace,
	})
	if err != nil {
		log.Printf("allocate: %v", err)
		http.Error(w, err.Error(), http.StatusServiceUnavailable)
		return
	}

	port := int32(0)
	for _, p := range resp.GetPorts() {
		if p.GetName() == "game" {
			port = p.GetPort()
			break
		}
		if port == 0 {
			port = p.GetPort()
		}
	}
	if port == 0 {
		http.Error(w, "allocator returned no ports", http.StatusBadGateway)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(joinResponse{
		Address:        resp.GetAddress(),
		Port:           port,
		GameServerName: resp.GetGameServerName(),
	}); err != nil {
		log.Printf("write /join response: %v", err)
	}
}

func allocatorCredentials(certPEM, keyPEM, caPEM []byte) (credentials.TransportCredentials, error) {
	cert, err := tls.X509KeyPair(certPEM, keyPEM)
	if err != nil {
		return nil, fmt.Errorf("client certificate: %w", err)
	}

	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(caPEM) {
		return nil, fmt.Errorf("TLS_CA_FILE: no PEM certificate found")
	}

	return credentials.NewTLS(&tls.Config{
		Certificates: []tls.Certificate{cert},
		RootCAs:      pool,
	}), nil
}
