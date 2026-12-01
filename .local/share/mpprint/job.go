package main

import (
	"errors"
	"fmt"
	"strconv"
)

// ErrCancelled is returned when the user pressed "Cancel job" in the sign-in prompt.
var ErrCancelled = errors.New("job cancelled by user")

// MediaSize is a paper size in microns.
type MediaSize struct{ W, H int }

// Job is one document to print.
type Job struct {
	Printer string
	Title   string
	Copies  int
	Duplex  string // NO_DUPLEX | LONG_EDGE | SHORT_EDGE
	Color   string // STANDARD_COLOR | STANDARD_MONOCHROME
	Media   MediaSize
	Doc     []byte
}

// jobSession is one authenticated-at-most-once connection to the print server.
type jobSession interface {
	// Authenticate returns an error for which IsAuthFailure is true on a bad login.
	Authenticate(Credentials) error
	// Send uploads the document; only valid after Authenticate succeeded.
	Send(doc []byte) error
	Close()
}

// jobDeps are the side effects runJob needs, injected so the retry loop is testable.
type jobDeps struct {
	keyring Keyring
	prompt  func(PromptRequest) (PromptResult, error)
	dial    func(Job) (jobSession, error)
	warnf   func(string, ...any)
}

// runJob submits job. Login order: saved keyring login first; if that is missing, the keyring
// fails, or the server rejects the login, the user is prompted again and again until the server
// accepts or the user cancels (ErrCancelled). A login is saved to the keyring only after the
// server accepted it, and only if the user asked for that.
func runJob(d jobDeps, job Job) error {
	if len(job.Doc) == 0 {
		return errors.New("empty document: refusing to contact the server")
	}
	var creds *Credentials
	fromKeyring, message, save, username := false, "", true, ""
	saved, err := d.keyring.Load()
	switch {
	case err == nil:
		creds, fromKeyring, username = saved, true, saved.Username
	case errors.Is(err, ErrNoSavedLogin):
	default:
		message = "Could not read your keyring: " + err.Error()
	}
	for {
		if creds == nil {
			res, err := d.prompt(PromptRequest{Printer: job.Printer, Document: job.Title, Username: username, Message: message, Save: save})
			if err != nil {
				return err
			}
			if res.Cancel {
				return ErrCancelled
			}
			creds, fromKeyring, save, username = &Credentials{Username: res.Username, Password: res.Password}, false, res.Save, res.Username
		}
		sess, err := d.dial(job)
		if err != nil {
			return err
		}
		err = sess.Authenticate(*creds)
		if IsAuthFailure(err) {
			sess.Close()
			if fromKeyring {
				message = "The login saved in your keyring was rejected. Enter it again."
			} else {
				message = "Wrong username or password."
			}
			creds = nil
			continue
		}
		if err != nil {
			sess.Close()
			return err
		}
		if !fromKeyring && save {
			if serr := d.keyring.Store(*creds); serr != nil {
				d.warnf("could not save login to keyring: %v", serr)
			}
		}
		err = sess.Send(job.Doc)
		sess.Close()
		return err
	}
}

// rtcSession adapts rtcClient to jobSession for one job.
type rtcSession struct {
	c          *rtcClient
	printToken string
	params     JobParams
	size       int
}

func dialRTC(job Job) (jobSession, error) {
	cfg, err := loadConfig()
	if err != nil {
		return nil, err
	}
	c, pt, err := openSession(cfg)
	if err != nil {
		return nil, err
	}
	p := JobParams{PrinterName: printerURL(job.Printer), Copies: strconv.Itoa(job.Copies), Duplex: job.Duplex,
		Color: job.Color, MediaWidthMicrons: strconv.Itoa(job.Media.W), MediaHeightMicrons: strconv.Itoa(job.Media.H),
		DocumentName: job.Title}
	return &rtcSession{c: c, printToken: pt, params: p, size: len(job.Doc)}, nil
}

func (s *rtcSession) Authenticate(cr Credentials) error {
	s.params.Credentials = &cr
	_, err := s.c.SendDetails(s.printToken, s.params, s.size)
	return err
}

func (s *rtcSession) Send(doc []byte) error { return s.c.SendDocument(doc) }
func (s *rtcSession) Close()                { s.c.Close() }

func realDeps() jobDeps {
	return jobDeps{keyring: newKeyring(), prompt: askViaShell, dial: dialRTC,
		warnf: func(f string, a ...any) { fmt.Fprintf(stderr, "WARNING: "+f+"\n", a...) }}
}
