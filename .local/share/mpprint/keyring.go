package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"strings"
	"time"
)

// ErrNoSavedLogin means the keyring is reachable but holds no Mobility Print login.
var ErrNoSavedLogin = errors.New("no saved login")

// Keyring stores the PaperCut username/password. Any error other than ErrNoSavedLogin
// means the keyring itself failed (locked and not unlockable, no secret service, ...).
type Keyring interface {
	Load() (*Credentials, error)
	Store(Credentials) error
}

// secretToolKeyring talks to the Secret Service (GNOME Keyring) through libsecret's secret-tool.
// Items are found by the attribute service=mpprint-cloud; the secret is {"username","password"} JSON.
type secretToolKeyring struct{ timeout time.Duration }

func newKeyring() Keyring { return secretToolKeyring{timeout: 90 * time.Second} }

func (k secretToolKeyring) run(stdin string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), k.timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "secret-tool", args...)
	cmd.Stdin = strings.NewReader(stdin)
	var out, errb bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errb
	err := cmd.Run()
	if ctx.Err() != nil {
		return "", fmt.Errorf("secret-tool timed out (keyring locked?)")
	}
	if err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) && errb.Len() == 0 && out.Len() == 0 {
			return "", ErrNoSavedLogin // secret-tool lookup: exit 1, silent, when nothing matches
		}
		return "", fmt.Errorf("secret-tool: %v: %s", err, strings.TrimSpace(errb.String()))
	}
	return out.String(), nil
}

func (k secretToolKeyring) Load() (*Credentials, error) {
	out, err := k.run("", "lookup", "service", "mpprint-cloud")
	if err != nil {
		return nil, err
	}
	var c Credentials
	if err := json.Unmarshal([]byte(out), &c); err != nil || c.Username == "" || c.Password == "" {
		return nil, fmt.Errorf("keyring item is corrupt")
	}
	return &c, nil
}

func (k secretToolKeyring) Store(c Credentials) error {
	b, err := json.Marshal(c)
	if err != nil {
		return err
	}
	_, err = k.run(string(b), "store", "--label=Mobility Print (PaperCut cloud)", "service", "mpprint-cloud")
	return err
}
