package main

import (
	"compress/gzip"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// addressResolver maps an Agones private node address to the Global
// Accelerator DNS name and public port.
type addressResolver struct {
	acceleratorDNS string
	mapping        map[string]string
}

func loadAddressResolver(dir string) (*addressResolver, error) {
	if dir == "" {
		return nil, fmt.Errorf("KECLEON_GA_MAPPING_DIR is not set")
	}

	dnsBytes, err := os.ReadFile(filepath.Join(dir, "accelerator-dns"))
	if err != nil {
		return nil, fmt.Errorf("read accelerator-dns: %w", err)
	}
	dns := strings.TrimSpace(string(dnsBytes))
	if dns == "" {
		return nil, fmt.Errorf("accelerator-dns is empty")
	}

	file, err := os.Open(filepath.Join(dir, "mapping.json.gz"))
	if err != nil {
		return nil, fmt.Errorf("open mapping.json.gz: %w", err)
	}
	defer file.Close()

	reader, err := gzip.NewReader(file)
	if err != nil {
		return nil, fmt.Errorf("read mapping.json.gz: %w", err)
	}
	defer reader.Close()

	var mapping map[string]string
	if err := json.NewDecoder(reader).Decode(&mapping); err != nil {
		return nil, fmt.Errorf("decode mapping.json.gz: %w", err)
	}
	if len(mapping) == 0 {
		return nil, fmt.Errorf("mapping.json.gz is empty")
	}

	return &addressResolver{
		acceleratorDNS: dns,
		mapping:        mapping,
	}, nil
}

func (r *addressResolver) Resolve(privateAddr string, privatePort int32) (string, int32, error) {
	key := net.JoinHostPort(privateAddr, strconv.Itoa(int(privatePort)))
	publicPort, ok := r.mapping[key]
	if !ok {
		return "", 0, fmt.Errorf("no Global Accelerator mapping for %s", key)
	}

	port, err := strconv.Atoi(publicPort)
	if err != nil {
		return "", 0, fmt.Errorf("invalid accelerator port %q: %w", publicPort, err)
	}
	return r.acceleratorDNS, int32(port), nil
}
