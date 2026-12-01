// Command mpprint is a minimal on-demand Mobility Print (PaperCut cloud) client for Linux.
// It runs only while a command or a CUPS job is executing; there is no resident daemon.
package main

import (
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"

	"golang.org/x/term"
)

var stderr io.Writer = os.Stderr

func logf(f string, a ...any) { fmt.Fprintf(stderr, f+"\n", a...) }

// exitCancelled is CUPS_BACKEND_CANCEL (5; 4 would be CUPS_BACKEND_STOP, which stops the queue).
const exitCancelled = 5

func main() {
	// cupsd sets argv[0] to the device URI, so identify the backend by the executable's own name.
	if exe, err := os.Executable(); err == nil && filepath.Base(exe) == "mobilityprint" {
		os.Exit(runBackend(os.Args))
	}
	if len(os.Args) < 2 {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	cmds := map[string]func([]string) error{
		"register": cmdRegister, "printers": cmdPrinters, "login": cmdLogin,
		"print": cmdPrint, "job": cmdJob, "queues": cmdQueues, "ppd": cmdPPD,
	}
	fn, ok := cmds[os.Args[1]]
	if !ok {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	if err := fn(os.Args[2:]); err != nil {
		fmt.Fprintln(os.Stderr, "mpprint:", err)
		if err == ErrCancelled {
			os.Exit(exitCancelled)
		}
		os.Exit(1)
	}
}

const usage = `usage:
  mpprint register <mobilityprint://...>   save the install link's share token
  mpprint login <username>                 check a login on the terminal and save it to the keyring
  mpprint printers                         list printers on the server
  mpprint print <printer> <file.pdf> [copies]   print with the on-screen sign-in prompt
  mpprint job -printer P -title T [-copies N] [-duplex D] [-color C] [-media WxH]   document on stdin (used by the CUPS backend)
  mpprint queues                           (root) create CUPS queues for every printer
  mpprint ppd                              print the PPD used by those queues
`

func cmdRegister(args []string) error {
	if len(args) != 1 {
		return fmt.Errorf("usage: mpprint register <mobilityprint://...>")
	}
	tok, err := tokenFromLink(args[0])
	if err != nil {
		return err
	}
	cfg := &Config{ShareToken: tok, ClientID: randomClientID()}
	if old, err := loadConfig(); err == nil {
		cfg.ClientID = old.ClientID
	}
	return cfg.save()
}

// openSession connects and exchanges the share token for a print token.
func openSession(cfg *Config) (*rtcClient, string, error) {
	c, err := connect(cfg.ShareToken, cfg.ClientID, logf)
	if err != nil {
		return nil, "", err
	}
	pt, err := c.ExchangePrintToken(cfg.ShareToken)
	if err != nil {
		c.Close()
		return nil, "", err
	}
	return c, pt, nil
}

func cmdPrinters(_ []string) error {
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	c, pt, err := openSession(cfg)
	if err != nil {
		return err
	}
	defer c.Close()
	ps, _, err := c.Printers(pt)
	if err != nil {
		return err
	}
	for _, p := range ps {
		fmt.Printf("%s\t%s\t%s\n", p.Name, p.Description, p.AuthMode)
	}
	return nil
}

// cmdLogin validates a login against the server (job details only, nothing is printed) and,
// when accepted, saves it to the keyring.
func cmdLogin(args []string) error {
	if len(args) != 1 {
		return fmt.Errorf("usage: mpprint login <username>")
	}
	pw := os.Getenv("MPPRINT_PASSWORD")
	if pw == "" {
		fmt.Fprint(os.Stderr, "Password: ")
		b, err := term.ReadPassword(int(syscall.Stdin))
		fmt.Fprintln(os.Stderr)
		if err != nil {
			return err
		}
		pw = string(b)
	}
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	c, pt, err := openSession(cfg)
	if err != nil {
		return err
	}
	defer c.Close()
	ps, _, err := c.Printers(pt)
	if err != nil {
		return err
	}
	if len(ps) == 0 {
		return fmt.Errorf("server advertises no printers")
	}
	p := JobParams{PrinterName: printerURL(ps[0].Name), Copies: "1", Duplex: "NO_DUPLEX", Color: "STANDARD_COLOR",
		MediaWidthMicrons: "215900", MediaHeightMicrons: "279400", DocumentName: "login-check",
		Credentials: &Credentials{Username: args[0], Password: pw}}
	if _, err := c.SendDetails(pt, p, 1); err != nil {
		return fmt.Errorf("login failed: %w", err)
	}
	if err := newKeyring().Store(*p.Credentials); err != nil {
		return fmt.Errorf("login accepted but saving to the keyring failed: %w", err)
	}
	fmt.Println("login accepted and saved to the keyring")
	return nil
}

func cmdPrint(args []string) error {
	if len(args) < 2 || len(args) > 3 {
		return fmt.Errorf("usage: mpprint print <printer> <file.pdf> [copies]")
	}
	doc, err := os.ReadFile(args[1])
	if err != nil {
		return err
	}
	copies := 1
	if len(args) == 3 {
		if copies, err = strconv.Atoi(args[2]); err != nil || copies < 1 {
			return fmt.Errorf("bad copies %q", args[2])
		}
	}
	return runJob(realDeps(), Job{Printer: args[0], Title: filepath.Base(args[1]), Copies: copies,
		Duplex: "NO_DUPLEX", Color: "STANDARD_COLOR", Media: knownMedia["letter"], Doc: doc})
}

// cmdJob prints the document on stdin; the CUPS backend runs it inside the user's session.
func cmdJob(args []string) error {
	fs := flag.NewFlagSet("job", flag.ContinueOnError)
	printer := fs.String("printer", "", "server printer name")
	title := fs.String("title", "document", "document title")
	copies := fs.Int("copies", 1, "copies")
	duplex := fs.String("duplex", "NO_DUPLEX", "NO_DUPLEX|LONG_EDGE|SHORT_EDGE")
	color := fs.String("color", "STANDARD_COLOR", "STANDARD_COLOR|STANDARD_MONOCHROME")
	media := fs.String("media", "215900x279400", "paper size in microns, WxH")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *printer == "" || *copies < 1 {
		return fmt.Errorf("job: -printer and a positive -copies are required")
	}
	size, err := parseMedia(*media)
	if err != nil {
		return err
	}
	doc, err := io.ReadAll(os.Stdin)
	if err != nil {
		return err
	}
	return runJob(realDeps(), Job{Printer: *printer, Title: *title, Copies: *copies, Duplex: *duplex, Color: *color, Media: size, Doc: doc})
}

// parseMedia parses "WxH" (microns). Errors on anything else.
func parseMedia(s string) (MediaSize, error) {
	w, h, ok := strings.Cut(s, "x")
	wi, e1 := strconv.Atoi(w)
	hi, e2 := strconv.Atoi(h)
	if !ok || e1 != nil || e2 != nil || wi <= 0 || hi <= 0 {
		return MediaSize{}, fmt.Errorf("bad media %q (want WxH in microns)", s)
	}
	return MediaSize{wi, hi}, nil
}
