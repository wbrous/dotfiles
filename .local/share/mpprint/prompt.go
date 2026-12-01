package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

// promptPluginID is the Omarchy shell overlay plugin that draws the sign-in card.
const promptPluginID = "wils.mpprint-prompt"

// PromptRequest asks the user for a login. Message is non-empty when a previous attempt failed.
type PromptRequest struct {
	Printer  string `json:"printer"`
	Document string `json:"document"`
	Username string `json:"username"`
	Message  string `json:"message"`
	Save     bool   `json:"save"`
}

// PromptResult is the user's answer. Cancel means "cancel the print job".
type PromptResult struct {
	Cancel   bool
	Username string
	Password string
	Save     bool
}

// askViaShell shows the overlay in the running omarchy-shell and waits for the answer.
// Contract: the overlay writes one JSON object to a 0600 file in $XDG_RUNTIME_DIR; this returns
// once that file holds a complete object, or errors after 15 minutes / if the shell is unreachable.
func askViaShell(req PromptRequest) (PromptResult, error) {
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if dir == "" {
		return PromptResult{}, errors.New("XDG_RUNTIME_DIR unset: not in a graphical user session")
	}
	f, err := os.CreateTemp(dir, "mpprint-prompt-*.json")
	if err != nil {
		return PromptResult{}, err
	}
	resultFile := f.Name()
	f.Close()
	defer os.Remove(resultFile)

	payload := struct {
		PromptRequest
		ResultFile string `json:"resultFile"`
	}{req, resultFile}
	pj, err := json.Marshal(payload)
	if err != nil {
		return PromptResult{}, err
	}
	out, err := exec.Command("omarchy-shell", "shell", "summon", promptPluginID, string(pj)).CombinedOutput()
	if err != nil || string(trimNL(out)) != "ok" {
		return PromptResult{}, fmt.Errorf("could not open the sign-in prompt (is plugin %s enabled?): %v %s", promptPluginID, err, out)
	}

	deadline := time.Now().Add(15 * time.Minute)
	for time.Now().Before(deadline) {
		time.Sleep(150 * time.Millisecond)
		b, err := os.ReadFile(filepath.Clean(resultFile))
		if err != nil || len(b) == 0 {
			continue
		}
		var ans struct {
			Action   string `json:"action"`
			Username string `json:"username"`
			Password string `json:"password"`
			Save     bool   `json:"save"`
		}
		if json.Unmarshal(b, &ans) != nil {
			continue // still being written
		}
		switch ans.Action {
		case "cancel":
			return PromptResult{Cancel: true}, nil
		case "submit":
			return PromptResult{Username: ans.Username, Password: ans.Password, Save: ans.Save}, nil
		default:
			return PromptResult{}, fmt.Errorf("prompt returned unknown action %q", ans.Action)
		}
	}
	return PromptResult{}, errors.New("sign-in prompt timed out")
}

func trimNL(b []byte) []byte {
	for len(b) > 0 && (b[len(b)-1] == '\n' || b[len(b)-1] == '\r') {
		b = b[:len(b)-1]
	}
	return b
}
