package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/pion/webrtc/v4"
)

// Data channel labels, created in this order by the official client.
var channelLabels = []string{"SERVERINFO", "CAPABILITIES", "TOKEN", "PRINTER", "JOB", "JOBDETAILS"}

const finishMarker = "FINISH"

// Printer is one queue advertised by the Mobility Print server. Unknown fields are kept raw.
type Printer struct {
	Name         string          `json:"name"`
	Description  string          `json:"description"`
	AuthMode     string          `json:"authMode"`
	Capabilities json.RawMessage `json:"capabilities"`
}

// Credentials are sent inside the DTLS-protected channel for per-job/per-printer auth.
type Credentials struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

// JobParams mirrors the form fields the official Chrome client sends.
type JobParams struct {
	PrinterName        string       `json:"printerName"`
	Copies             string       `json:"copies"`
	Duplex             string       `json:"duplex"`
	Color              string       `json:"color"`
	MediaWidthMicrons  string       `json:"mediaWidthMicrons"`
	MediaHeightMicrons string       `json:"mediaHeightMicrons"`
	DocumentName       string       `json:"documentName"`
	Credentials        *Credentials `json:"credentials,omitempty"`
}

// rtcClient is a live WebRTC connection to one Mobility Print server through the cloud.
type rtcClient struct {
	pc       *webrtc.PeerConnection
	sig      *signaller
	sessID   string
	chunk    int
	channels map[string]*webrtc.DataChannel
	mu       sync.Mutex
	inbox    map[string]chan webrtc.DataChannelMessage
}

// connect establishes the peer connection. bearer is the share (or print) token.
// Postcondition: all six data channels are open, or an error is returned and nothing leaks.
func connect(bearer, clientID string, logf func(string, ...any)) (*rtcClient, error) {
	sig := newSignaller(bearer, clientID)
	sess, err := sig.createSession()
	if err != nil {
		return nil, err
	}
	var servers []webrtc.ICEServer
	for _, s := range sess.ICEConfig.Servers {
		srv := webrtc.ICEServer{URLs: s.URLs}
		if s.Username != "" {
			srv.Username, srv.Credential = s.Username, s.Credential
		}
		servers = append(servers, srv)
	}
	pc, err := webrtc.NewPeerConnection(webrtc.Configuration{ICEServers: servers})
	if err != nil {
		return nil, err
	}
	c := &rtcClient{pc: pc, sig: sig, sessID: sess.ID, chunk: sess.ICEConfig.MaxChunkSize,
		channels: map[string]*webrtc.DataChannel{}, inbox: map[string]chan webrtc.DataChannelMessage{}}
	if c.chunk < 1 {
		c.chunk = 16384
	}
	fail := func(e error) (*rtcClient, error) { c.Close(); return nil, e }

	opened := make(chan string, len(channelLabels))
	for _, label := range channelLabels {
		dc, err := pc.CreateDataChannel(label, nil)
		if err != nil {
			return fail(err)
		}
		in := make(chan webrtc.DataChannelMessage, 4096)
		c.inbox[label] = in
		c.channels[label] = dc
		l := label
		dc.OnOpen(func() { opened <- l })
		dc.OnMessage(func(m webrtc.DataChannelMessage) { in <- m })
	}

	var (
		candMu   sync.Mutex
		buffered []string
		answered bool
	)
	pc.OnICECandidate(func(cand *webrtc.ICECandidate) {
		if cand == nil {
			return
		}
		js, _ := json.Marshal(cand.ToJSON())
		candMu.Lock()
		defer candMu.Unlock()
		if !answered {
			buffered = append(buffered, string(js))
			return
		}
		if err := sig.postCandidates(c.sessID, []string{string(js)}); err != nil {
			logf("send candidate: %v", err)
		}
	})

	offer, err := pc.CreateOffer(nil)
	if err != nil {
		return fail(err)
	}
	if err := pc.SetLocalDescription(offer); err != nil {
		return fail(err)
	}
	offerJSON, _ := json.Marshal(webrtc.SessionDescription{Type: offer.Type, SDP: offer.SDP})
	if err := sig.putOffer(sess.ID, base64.StdEncoding.EncodeToString(offerJSON)); err != nil {
		return fail(err)
	}

	deadline := time.Now().Add(20 * time.Second)
	var answerB64 string
	for answerB64 == "" {
		if time.Now().After(deadline) {
			return fail(errors.New("no answer from print server (is it online?)"))
		}
		answerB64, err = sig.getAnswer(sess.ID)
		if err != nil {
			return fail(err)
		}
		if answerB64 == "" {
			time.Sleep(500 * time.Millisecond)
		}
	}
	raw, err := base64.StdEncoding.DecodeString(answerB64)
	if err != nil {
		return fail(fmt.Errorf("decode answer: %w", err))
	}
	var answer webrtc.SessionDescription
	if err := json.Unmarshal(raw, &answer); err != nil {
		return fail(fmt.Errorf("parse answer: %w", err))
	}
	if err := pc.SetRemoteDescription(answer); err != nil {
		return fail(err)
	}
	candMu.Lock()
	answered = true
	pending := buffered
	buffered = nil
	candMu.Unlock()
	if len(pending) > 0 {
		if err := sig.postCandidates(sess.ID, pending); err != nil {
			return fail(err)
		}
	}

	stop := make(chan struct{})
	go func() { // poll server candidates for 20s like the official client
		var since int64
		end := time.Now().Add(20 * time.Second)
		for time.Now().Before(end) {
			select {
			case <-stop:
				return
			default:
			}
			cands, upd, err := sig.serverCandidates(sess.ID, since)
			if err != nil {
				logf("server candidates: %v", err)
			} else {
				since = upd
				for _, cs := range cands {
					var ci webrtc.ICECandidateInit
					if json.Unmarshal([]byte(cs), &ci) == nil {
						if err := pc.AddICECandidate(ci); err != nil {
							logf("add candidate: %v", err)
						}
					}
				}
			}
			time.Sleep(500 * time.Millisecond)
		}
	}()
	defer close(stop)

	timeout := time.After(30 * time.Second)
	for n := 0; n < len(channelLabels); n++ {
		select {
		case <-opened:
		case <-timeout:
			return fail(errors.New("timed out opening data channels"))
		}
	}
	return c, nil
}

// Close tears down the peer connection and deletes the cloud session.
func (c *rtcClient) Close() {
	if c.pc != nil {
		_ = c.pc.Close()
	}
	c.sig.deleteSession(c.sessID)
}

// request sends one string on a channel and collects chunks until the FINISH marker.
func (c *rtcClient) request(label, payload string, timeout time.Duration) ([]byte, error) {
	if err := c.channels[label].SendText(payload); err != nil {
		return nil, err
	}
	var out []byte
	for {
		select {
		case m := <-c.inbox[label]:
			if string(m.Data) == finishMarker {
				return out, nil
			}
			out = append(out, m.Data...)
		case <-time.After(timeout):
			return nil, fmt.Errorf("%s: timed out waiting for response", label)
		}
	}
}

// ServerError is an "ERROR:..." reply from the print server.
type ServerError string

func (e ServerError) Error() string { return string(e) }

// IsAuthFailure reports whether err is the server rejecting the username/password.
func IsAuthFailure(err error) bool {
	var se ServerError
	return errors.As(err, &se) && strings.Contains(strings.ToLower(string(se)), "authentication failed")
}

func checkServerError(b []byte) error {
	if s := string(b); strings.HasPrefix(s, "ERROR:") {
		return ServerError(s)
	}
	return nil
}

// ServerInfo returns the raw JSON describing the server (name, auth options).
func (c *rtcClient) ServerInfo() (json.RawMessage, error) {
	b, err := c.request("SERVERINFO", " ", 10*time.Second)
	if err != nil {
		return nil, err
	}
	return b, checkServerError(b)
}

// ExchangePrintToken trades the long-lived share token for a print token.
func (c *rtcClient) ExchangePrintToken(shareToken string) (string, error) {
	b, err := c.request("TOKEN", shareToken, 20*time.Second)
	if err != nil {
		return "", err
	}
	if err := checkServerError(b); err != nil {
		return "", fmt.Errorf("token exchange: %w", err)
	}
	return string(b), nil
}

func (c *rtcClient) Printers(printToken string) ([]Printer, json.RawMessage, error) {
	b, err := c.request("PRINTER", printToken, 20*time.Second)
	if err != nil {
		return nil, nil, err
	}
	if err := checkServerError(b); err != nil {
		return nil, nil, err
	}
	var ps []Printer
	if err := json.Unmarshal(b, &ps); err != nil {
		return nil, b, fmt.Errorf("parse printers: %w", err)
	}
	return ps, b, nil
}

// printerURL is the identifier the server expects for a printer name.
func printerURL(name string) string {
	return "http://localhost:9163/printers/" + url.PathEscape(name)
}

// SendDetails submits the job-details message (which carries the credentials) and returns the
// server's reply. A bad login yields an error for which IsAuthFailure is true.
func (c *rtcClient) SendDetails(printToken string, params JobParams, size int) (string, error) {
	msg, err := json.Marshal(map[string]any{
		"clientVersion": "ChromeAppExt-linux-mpprint",
		"printToken":    printToken,
		"printerUrl":    params.PrinterName,
		"params":        params,
		"fileSize":      size,
	})
	if err != nil {
		return "", err
	}
	b, err := c.request("JOBDETAILS", string(msg), 60*time.Second)
	if err != nil {
		return "", err
	}
	if err := checkServerError(b); err != nil {
		return "", err
	}
	return string(b), nil
}

// SendDocument streams the document after a successful SendDetails with the same size.
func (c *rtcClient) SendDocument(doc []byte) error {
	if len(doc) == 0 {
		return errors.New("empty document")
	}
	dc := c.channels["JOB"]
	for off := 0; off < len(doc); off += c.chunk {
		end := off + c.chunk
		if end > len(doc) {
			end = len(doc)
		}
		for dc.BufferedAmount() > 1<<20 { // simple backpressure
			time.Sleep(10 * time.Millisecond)
		}
		if err := dc.Send(doc[off:end]); err != nil {
			return err
		}
	}
	for dc.BufferedAmount() > 0 {
		time.Sleep(20 * time.Millisecond)
	}
	time.Sleep(2 * time.Second) // let SCTP deliver the tail before teardown
	return nil
}
