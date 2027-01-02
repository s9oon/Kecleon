package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"time"
)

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
	if m.secret == "" {
		return "", errors.New("KECLEON_MINT_SECRET is not set")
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
	if out.Token == "" {
		return "", errors.New("mint response did not include a token")
	}
	return out.Token, nil
}
