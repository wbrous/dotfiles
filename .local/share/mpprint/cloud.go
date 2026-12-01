package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"time"
)

// cloudBaseURL is the production Mobility Print cloud signalling service.
const cloudBaseURL = "https://mp.cloud.papercut.com"

// iceServer mirrors one entry of the cloud's iceConfig.servers array.
type iceServer struct {
	URLs       []string `json:"urls"`
	Username   string   `json:"username"`
	Credential string   `json:"credential"`
}

// session is the cloud's response to POST /client/v1/session.
type session struct {
	ID        string `json:"id"`
	ICEConfig struct {
		Servers      []iceServer `json:"servers"`
		MaxChunkSize int         `json:"maxChunkSize"`
	} `json:"iceConfig"`
}

// signaller speaks the cloud's HTTP signalling protocol (SDP/ICE exchange) for one client.
// Invariant: bearer is a share token or print token, clientID is a stable 22-char id.
type signaller struct {
	base     string
	bearer   string
	clientID string
	http     *http.Client
}

func newSignaller(bearer, clientID string) *signaller {
	return &signaller{base: cloudBaseURL, bearer: bearer, clientID: clientID, http: &http.Client{Timeout: 30 * time.Second}}
}

// do performs one request and returns status and body. Errors only on transport failure.
func (s *signaller) do(method, path string, body any) (int, []byte, error) {
	var rd io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		rd = bytes.NewReader(b)
	}
	req, err := http.NewRequest(method, s.base+"/client/v1/session"+path, rd)
	if err != nil {
		return 0, nil, err
	}
	req.Header.Set("Authorization", "Bearer "+s.bearer)
	req.Header.Set("X-PaperCut-Client-Id", s.clientID)
	req.Header.Set("User-Agent", "PaperCutMobilityPrintCloudClientES/1.0.0")
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := s.http.Do(req)
	if err != nil {
		return 0, nil, err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	return resp.StatusCode, data, err
}

func (s *signaller) expect(op string, want int, status int, body []byte) error {
	if status != want {
		return fmt.Errorf("%s: HTTP %d: %s", op, status, bytes.TrimSpace(body))
	}
	return nil
}

func (s *signaller) createSession() (*session, error) {
	st, b, err := s.do("POST", "", nil)
	if err != nil {
		return nil, err
	}
	if err := s.expect("create session", 200, st, b); err != nil {
		return nil, err
	}
	var out session
	if err := json.Unmarshal(b, &out); err != nil {
		return nil, fmt.Errorf("create session: %w", err)
	}
	return &out, nil
}

func (s *signaller) putOffer(id, offerB64 string) error {
	st, b, err := s.do("PUT", "/"+id+"/offer", map[string]string{"iceOffer": offerB64})
	if err != nil {
		return err
	}
	return s.expect("send offer", 200, st, b)
}

// getAnswer returns ("", nil) while the server has not answered yet (HTTP 404).
func (s *signaller) getAnswer(id string) (string, error) {
	st, b, err := s.do("GET", "/"+id+"/answer", nil)
	if err != nil {
		return "", err
	}
	if st == 404 {
		return "", nil
	}
	if err := s.expect("get answer", 200, st, b); err != nil {
		return "", err
	}
	var out struct {
		ICEAnswer string `json:"iceAnswer"`
	}
	if err := json.Unmarshal(b, &out); err != nil {
		return "", fmt.Errorf("get answer: %w", err)
	}
	return out.ICEAnswer, nil
}

func (s *signaller) postCandidates(id string, cands []string) error {
	st, b, err := s.do("POST", "/"+id+"/candidate", map[string][]string{"iceCandidates": cands})
	if err != nil {
		return err
	}
	return s.expect("send candidates", 200, st, b)
}

// serverCandidates returns candidates newer than since, plus the new high-water mark.
func (s *signaller) serverCandidates(id string, since int64) ([]string, int64, error) {
	st, b, err := s.do("GET", fmt.Sprintf("/%s/servercandidates?since=%d", id, since), nil)
	if err != nil {
		return nil, since, err
	}
	if err := s.expect("server candidates", 200, st, b); err != nil {
		return nil, since, err
	}
	var out struct {
		ICECandidates []string `json:"iceCandidates"`
		Updated       int64    `json:"updated"`
	}
	if err := json.Unmarshal(b, &out); err != nil {
		return nil, since, fmt.Errorf("server candidates: %w", err)
	}
	return out.ICECandidates, out.Updated, nil
}

func (s *signaller) deleteSession(id string) {
	// Best effort cleanup; the cloud expires sessions on its own.
	_, _, _ = s.do("DELETE", "/"+id, nil)
}
