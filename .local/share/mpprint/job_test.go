package main

import (
	"errors"
	"strings"
	"testing"
)

type fakeKeyring struct {
	loadCreds *Credentials
	loadErr   error
	storeErr  error
	stored    []Credentials
}

func (k *fakeKeyring) Load() (*Credentials, error) { return k.loadCreds, k.loadErr }
func (k *fakeKeyring) Store(c Credentials) error   { k.stored = append(k.stored, c); return k.storeErr }

type fakeSession struct {
	accept   map[string]string // username -> password the server accepts
	authErr  error             // returned instead of a credential check when set
	sent     *[]byte
	closed   *int
	attempts *[]Credentials
}

func (s fakeSession) Authenticate(c Credentials) error {
	*s.attempts = append(*s.attempts, c)
	if s.authErr != nil {
		return s.authErr
	}
	if s.accept[c.Username] != c.Password {
		return ServerError("ERROR:user and password authentication failed")
	}
	return nil
}
func (s fakeSession) Send(doc []byte) error { *s.sent = doc; return nil }
func (s fakeSession) Close()                { *s.closed++ }

type harness struct {
	kr       *fakeKeyring
	prompts  []PromptRequest
	answers  []PromptResult
	attempts []Credentials
	sent     []byte
	closed   int
	authErr  error
	warnings []string
}

func (h *harness) deps() jobDeps {
	return jobDeps{
		keyring: h.kr,
		prompt: func(r PromptRequest) (PromptResult, error) {
			h.prompts = append(h.prompts, r)
			if len(h.answers) == 0 {
				return PromptResult{}, errors.New("test: unexpected extra prompt")
			}
			a := h.answers[0]
			h.answers = h.answers[1:]
			return a, nil
		},
		dial: func(Job) (jobSession, error) {
			return fakeSession{accept: map[string]string{"me": "right"}, authErr: h.authErr,
				sent: &h.sent, closed: &h.closed, attempts: &h.attempts}, nil
		},
		warnf: func(f string, a ...any) { h.warnings = append(h.warnings, f) },
	}
}

var testJob = Job{Printer: "Winn 208", Title: "doc.pdf", Copies: 1, Doc: []byte("%PDF")}

func submit(user, pass string, save bool) PromptResult {
	return PromptResult{Username: user, Password: pass, Save: save}
}

// If this fails: a wrong password does not re-open the prompt, or the retry loses the error message.
func TestWrongPasswordPromptsAgainUntilAccepted(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin},
		answers: []PromptResult{submit("me", "wrong", true), submit("me", "right", true)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.prompts) != 2 || h.prompts[0].Message != "" || !strings.Contains(h.prompts[1].Message, "Wrong username or password") {
		t.Fatalf("prompts: %+v", h.prompts)
	}
	if h.prompts[1].Username != "me" {
		t.Errorf("username not prefilled on retry: %q", h.prompts[1].Username)
	}
	if string(h.sent) != "%PDF" {
		t.Errorf("document not sent after success")
	}
	if h.closed != 2 {
		t.Errorf("sessions closed=%d want 2 (one per attempt)", h.closed)
	}
}

// If this fails: a rejected password is saved to the keyring, poisoning every later job.
func TestLoginSavedOnlyAfterServerAccepts(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin},
		answers: []PromptResult{submit("me", "wrong", true), submit("me", "right", true)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.kr.stored) != 1 || h.kr.stored[0].Password != "right" {
		t.Fatalf("stored: %+v", h.kr.stored)
	}
}

// If this fails: the "save to keyring" checkbox is ignored.
func TestUncheckedSaveDoesNotTouchKeyring(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin}, answers: []PromptResult{submit("me", "right", false)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.kr.stored) != 0 {
		t.Fatalf("stored despite unchecked box: %+v", h.kr.stored)
	}
}

// If this fails: Cancel job still prints, or saves the typed login, or does not signal cancellation.
func TestCancelStopsJobWithoutSideEffects(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin}, answers: []PromptResult{{Cancel: true}}}
	err := runJob(h.deps(), testJob)
	if !errors.Is(err, ErrCancelled) {
		t.Fatalf("err=%v", err)
	}
	if h.sent != nil || len(h.kr.stored) != 0 || len(h.attempts) != 0 {
		t.Fatalf("side effects after cancel: sent=%q stored=%v attempts=%v", h.sent, h.kr.stored, h.attempts)
	}
}

// If this fails: a good saved login still bothers the user with a prompt.
func TestSavedLoginUsedWithoutPrompt(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadCreds: &Credentials{Username: "me", Password: "right"}}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.prompts) != 0 || len(h.kr.stored) != 0 || string(h.sent) != "%PDF" {
		t.Fatalf("prompts=%d stored=%d sent=%q", len(h.prompts), len(h.kr.stored), h.sent)
	}
}

// If this fails: a stale saved password loops silently or the user is not told why they are being asked.
func TestRejectedSavedLoginPromptsWithExplanation(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadCreds: &Credentials{Username: "me", Password: "stale"}},
		answers: []PromptResult{submit("me", "right", true)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.prompts) != 1 || !strings.Contains(h.prompts[0].Message, "saved in your keyring was rejected") || h.prompts[0].Username != "me" {
		t.Fatalf("prompts: %+v", h.prompts)
	}
	if len(h.kr.stored) != 1 || h.kr.stored[0].Password != "right" {
		t.Errorf("fixed login not saved over the stale one: %+v", h.kr.stored)
	}
}

// If this fails: a keyring that cannot be opened silently skips the explanation, or blocks printing.
func TestKeyringFailureIsReportedInPrompt(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: errors.New("locked")}, answers: []PromptResult{submit("me", "right", false)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if len(h.prompts) != 1 || !strings.Contains(h.prompts[0].Message, "keyring") || !strings.Contains(h.prompts[0].Message, "locked") {
		t.Fatalf("prompts: %+v", h.prompts)
	}
}

// If this fails: a failing keyring write turns an accepted print job into a failure.
func TestKeyringStoreFailureDoesNotFailJob(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin, storeErr: errors.New("boom")},
		answers: []PromptResult{submit("me", "right", true)}}
	if err := runJob(h.deps(), testJob); err != nil {
		t.Fatal(err)
	}
	if string(h.sent) != "%PDF" || len(h.warnings) != 1 {
		t.Fatalf("sent=%q warnings=%v", h.sent, h.warnings)
	}
}

// If this fails: a server/network error is treated as a bad password and loops forever on the prompt.
func TestNonAuthServerErrorFailsJobWithoutReprompt(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadCreds: &Credentials{Username: "me", Password: "right"}},
		authErr: ServerError("ERROR:printer not found")}
	err := runJob(h.deps(), testJob)
	if err == nil || IsAuthFailure(err) || len(h.prompts) != 0 {
		t.Fatalf("err=%v prompts=%d", err, len(h.prompts))
	}
}

// If this fails: the auth-failure classifier misses the real server text (or matches unrelated errors).
func TestIsAuthFailure(t *testing.T) {
	if !IsAuthFailure(ServerError("ERROR:user and password authentication failed")) {
		t.Error("real server text not recognised")
	}
	if IsAuthFailure(ServerError("ERROR:printer not found")) || IsAuthFailure(errors.New("authentication failed")) || IsAuthFailure(nil) {
		t.Error("false positive")
	}
}

// If this fails: malformed -media values reach the server instead of failing at parse time.
func TestParseMedia(t *testing.T) {
	if m, err := parseMedia("210000x297000"); err != nil || m != (MediaSize{210000, 297000}) {
		t.Fatalf("%v %v", m, err)
	}
	for _, bad := range []string{"", "x", "0x10", "10x-1", "axb", "10"} {
		if _, err := parseMedia(bad); err == nil {
			t.Errorf("%q accepted", bad)
		}
	}
}

// If this fails: an empty spool file registers a zero-byte job on the school server (and prompts for a password first).
func TestEmptyDocumentFailsBeforeAnyPromptOrNetwork(t *testing.T) {
	h := &harness{kr: &fakeKeyring{loadErr: ErrNoSavedLogin}}
	j := testJob
	j.Doc = nil
	if err := runJob(h.deps(), j); err == nil || len(h.prompts) != 0 || len(h.attempts) != 0 {
		t.Fatalf("err=%v prompts=%d attempts=%d", err, len(h.prompts), len(h.attempts))
	}
}
