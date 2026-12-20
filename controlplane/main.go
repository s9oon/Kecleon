package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"strconv"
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
	namespace := os.Getenv("NAMESPACE")
	if namespace == "" {
		namespace = "default"
	}

	certFile := os.Getenv("CERT_FILE")
	keyFile := os.Getenv("KEY_FILE")
	caFile := os.Getenv("TLS_CA_FILE")

	cert, err := os.ReadFile(certFile)
	if err != nil {
		return fmt.Errorf("read CERT_FILE: %w", err)
	}
	key, err := os.ReadFile(keyFile)
	if err != nil {
		return fmt.Errorf("read KEY_FILE: %w", err)
	}
	ca, err := os.ReadFile(caFile)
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
	minter := newMinter()

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	mux.HandleFunc("POST /join", func(w http.ResponseWriter, r *http.Request) {
		join(w, r, client, namespace, minter)
	})

	log.Println("backend listening on :8080")
	return http.ListenAndServe(":8080", mux)
}

type joinResponse struct {
	Address        string `json:"address"`
	Port           int32  `json:"port"`
	GameServerName string `json:"gameServerName"`
	Token          string `json:"token"`
}

func join(w http.ResponseWriter, r *http.Request, client pb.AllocationServiceClient, namespace string, m *minter) {
	ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
	defer cancel()

	resp, err := client.Allocate(ctx, &pb.AllocationRequest{
		Namespace: namespace,
		MultiClusterSetting: &pb.MultiClusterSetting{
			Enabled: false,
		},
	})
	if err != nil {
		http.Error(w, err.Error(), http.StatusServiceUnavailable)
		return
	}

	// Prefer the "game" port; otherwise use the first one.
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

	serverAddr := net.JoinHostPort(resp.GetAddress(), strconv.Itoa(int(port)))
	token, err := m.mint(ctx, serverAddr)
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadGateway)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(joinResponse{
		Address:        resp.GetAddress(),
		Port:           port,
		GameServerName: resp.GetGameServerName(),
		Token:          token,
	}); err != nil {
		log.Printf("write /join response: %v", err)
	}
}

type mintRequest struct {
	ServerAddr string `json:"server_addr"`
	ClientID   uint64 `json:"client_id,omitempty"`
}

type mintResponse struct {
	Token string `json:"token"`
}

// minter calls the Rust token-mint service over the cluster network.
type minter struct {
	url    string
	secret string
	client *http.Client
}

func newMinter() *minter {
	return &minter{
		url:    os.Getenv("KECLEON_MINT_URL"),
		secret: os.Getenv("KECLEON_MINT_SECRET"),
		client: &http.Client{Timeout: 5 * time.Second},
	}
}

func newClientID() (uint64, error) {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return 0, fmt.Errorf("generate client id: %w", err)
	}
	id := binary.LittleEndian.Uint64(b[:])
	if id == 0 {
		id = 1
	}
	return id, nil
}

func (m *minter) mint(ctx context.Context, serverAddr string) (string, error) {
	if m.url == "" {
		return "", errors.New("KECLEON_MINT_URL is not set")
	}

	clientID, err := newClientID()
	if err != nil {
		return "", err
	}

	body, err := json.Marshal(mintRequest{ServerAddr: serverAddr, ClientID: clientID})
	if err != nil {
		return "", err
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, m.url, bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+m.secret)

	resp, err := m.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("mint %s: %s", resp.Status, bytes.TrimSpace(msg))
	}

	var out mintResponse
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return "", err
	}
	return out.Token, nil
}

func allocatorCredentials(certPEM, keyPEM, caPEM []byte) (credentials.TransportCredentials, error) {
	cert, err := tls.X509KeyPair(certPEM, keyPEM)
	if err != nil {
		return nil, fmt.Errorf("client certificate: %w", err)
	}

	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(caPEM) {
		return nil, errors.New("TLS_CA_FILE: no PEM certificate found")
	}

	return credentials.NewTLS(&tls.Config{
		Certificates: []tls.Certificate{cert},
		RootCAs:      pool,
	}), nil
}
