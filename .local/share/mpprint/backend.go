package main

import (
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"os/user"
	"strconv"
	"strings"
)

// CUPS backend exit codes (cups/backend.h).
const (
	backendOK     = 0
	backendFailed = 1
)

// optionValue returns the value of key in a CUPS option string ("a=b c d=e"); "" if absent.
func optionValue(options, key string) string {
	for _, f := range strings.Fields(options) {
		if k, v, ok := strings.Cut(f, "="); ok && k == key {
			return v
		}
	}
	return ""
}

// duplexFromOptions maps CUPS "sides"/"Duplex" to the server's duplex enum. Unknown -> NO_DUPLEX.
func duplexFromOptions(options string) string {
	v := optionValue(options, "sides")
	if v == "" {
		v = optionValue(options, "Duplex")
	}
	switch v {
	case "two-sided-long-edge", "DuplexNoTumble":
		return "LONG_EDGE"
	case "two-sided-short-edge", "DuplexTumble":
		return "SHORT_EDGE"
	}
	return "NO_DUPLEX"
}

// colorFromOptions maps CUPS color options to the server's color enum. Unknown -> STANDARD_COLOR.
func colorFromOptions(options string) string {
	if optionValue(options, "print-color-mode") == "monochrome" || optionValue(options, "ColorModel") == "Gray" ||
		optionValue(options, "output-mode") == "monochrome" {
		return "STANDARD_MONOCHROME"
	}
	return "STANDARD_COLOR"
}

var knownMedia = map[string]MediaSize{
	"letter": {215900, 279400}, "legal": {215900, 355600}, "tabloid": {279400, 431800},
	"a4": {210000, 297000}, "a3": {297000, 420000}, "a5": {148000, 210000},
}

// mediaFromOptions maps "PageSize"/"media" (e.g. "Letter", "na_letter_8.5x11in", "iso_a4_210x297mm")
// to microns. Unknown -> US Letter.
func mediaFromOptions(options string) MediaSize {
	v := optionValue(options, "PageSize")
	if v == "" {
		v = optionValue(options, "media")
	}
	v = strings.ToLower(v)
	for name, size := range knownMedia {
		if v == name || strings.Contains(v, "_"+name+"_") {
			return size
		}
	}
	return knownMedia["letter"]
}

// printerFromDeviceURI extracts the queue name from mobilityprint:///<escaped name>.
func printerFromDeviceURI(uri string) (string, error) {
	u, err := url.Parse(uri)
	if err != nil || u.Scheme != "mobilityprint" {
		return "", fmt.Errorf("bad device URI %q", uri)
	}
	name := strings.TrimPrefix(u.Path, "/")
	if name == "" {
		return "", fmt.Errorf("device URI %q names no printer", uri)
	}
	return name, nil
}

// userBinary is the mpprint copy the backend runs inside the job owner's session.
const userBinary = "/usr/local/bin/mpprint"

// runBackend implements the CUPS backend contract: no args = discovery line; otherwise
// job-id user title copies options [file], document on stdin when file is absent.
// It runs as root (mode 0700) and hands the document to `mpprint job` inside the job owner's
// systemd user session, where the Wayland shell prompt and the keyring are reachable.
func runBackend(argv []string) int {
	if len(argv) == 1 {
		fmt.Println(`direct mobilityprint "Unknown" "PaperCut Mobility Print (cloud)"`)
		return backendOK
	}
	if len(argv) != 6 && len(argv) != 7 {
		fmt.Fprintln(os.Stderr, "Usage: mobilityprint job-id user title copies options [file]")
		return backendFailed
	}
	printer, err := printerFromDeviceURI(os.Getenv("DEVICE_URI"))
	if err != nil {
		fmt.Fprintln(os.Stderr, "ERROR:", err)
		return backendFailed
	}
	u, err := user.Lookup(argv[2])
	if err != nil {
		fmt.Fprintf(os.Stderr, "ERROR: job owner %q: %v\n", argv[2], err)
		return backendFailed
	}
	copies, err := strconv.Atoi(argv[4])
	if err != nil || copies < 1 {
		copies = 1
	}
	opts := argv[5]
	m := mediaFromOptions(opts)
	var doc io.Reader = os.Stdin
	if len(argv) == 7 {
		f, err := os.Open(argv[6])
		if err != nil {
			fmt.Fprintln(os.Stderr, "ERROR: reading document:", err)
			return backendFailed
		}
		defer f.Close()
		doc = f
	}
	cmd := exec.Command("systemd-run", "--user", "--machine="+u.Uid+"@.host", "--pipe", "--wait", "--collect", "--quiet",
		userBinary, "job", "-printer", printer, "-title", argv[3], "-copies", strconv.Itoa(copies),
		"-duplex", duplexFromOptions(opts), "-color", colorFromOptions(opts), "-media", fmt.Sprintf("%dx%d", m.W, m.H))
	cmd.Stdin, cmd.Stdout, cmd.Stderr = doc, os.Stderr, os.Stderr
	fmt.Fprintf(os.Stderr, "INFO: Sending to Mobility Print as %s\n", u.Username)
	if err := cmd.Run(); err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) {
			if ee.ExitCode() == exitCancelled {
				fmt.Fprintln(os.Stderr, "INFO: Cancelled at the sign-in prompt")
				return exitCancelled
			}
			fmt.Fprintf(os.Stderr, "ERROR: print helper exited with status %d\n", ee.ExitCode())
		} else {
			fmt.Fprintln(os.Stderr, "ERROR: could not start print helper in the user session:", err)
		}
		return backendFailed
	}
	fmt.Fprintln(os.Stderr, "INFO: Job sent")
	return backendOK
}
