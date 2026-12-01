package main

import (
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
)

// Config is the persisted state: the share token from the install link. Credentials live in the keyring.
type Config struct {
	ShareToken string `json:"shareToken"`
	ClientID   string `json:"clientId"`
	UserToken  string `json:"userToken,omitempty"`
}

// configPath returns $MPPRINT_CONFIG, else ~/.config/mpprint/config.json.
func configPath() string {
	if p := os.Getenv("MPPRINT_CONFIG"); p != "" {
		return p
	}
	h, err := os.UserConfigDir()
	if err != nil {
		panic(err)
	}
	return filepath.Join(h, "mpprint", "config.json")
}

func loadConfig() (*Config, error) {
	b, err := os.ReadFile(configPath())
	if err != nil {
		return nil, fmt.Errorf("not configured (run: mpprint register <mobilityprint://...>): %w", err)
	}
	var c Config
	if err := json.Unmarshal(b, &c); err != nil {
		return nil, fmt.Errorf("%s: %w", configPath(), err)
	}
	if c.ShareToken == "" || len(c.ClientID) != 22 {
		return nil, fmt.Errorf("%s is incomplete", configPath())
	}
	return &c, nil
}

func (c *Config) save() error {
	p := configPath()
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	b, _ := json.MarshalIndent(c, "", "  ")
	return os.WriteFile(p, b, 0o600)
}

func randomClientID() string {
	const alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	buf := make([]byte, 22)
	if _, err := rand.Read(buf); err != nil {
		panic(err)
	}
	for i := range buf {
		buf[i] = alphabet[int(buf[i])%len(alphabet)]
	}
	return string(buf)
}

// tokenFromLink extracts and sanity-checks the share token from a mobilityprint:// link.
// Errors if the host is not a papercut.com cloud host or the JWT is not a tokenCreation token.
func tokenFromLink(link string) (string, error) {
	u, err := url.Parse(link)
	if err != nil {
		return "", err
	}
	if u.Scheme != "mobilityprint" && u.Scheme != "https" {
		return "", fmt.Errorf("unexpected scheme %q", u.Scheme)
	}
	if u.Host != "mp.cloud.papercut.com" {
		return "", fmt.Errorf("unexpected link host %q", u.Host)
	}
	tok := u.Query().Get("token")
	parts := strings.Split(tok, ".")
	if len(parts) != 3 {
		return "", errors.New("token is not a JWT")
	}
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return "", fmt.Errorf("token payload: %w", err)
	}
	var claims struct {
		Sub string `json:"sub"`
	}
	if err := json.Unmarshal(payload, &claims); err != nil {
		return "", err
	}
	if claims.Sub != "tokenCreation" {
		return "", fmt.Errorf("not a share token (sub=%q)", claims.Sub)
	}
	return tok, nil
}
