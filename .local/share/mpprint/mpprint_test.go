package main

import (
	"encoding/base64"
	"strings"
	"testing"
)

func jwt(payload string) string {
	return "h." + base64.RawURLEncoding.EncodeToString([]byte(payload)) + ".s"
}

// If this fails: links with the wrong host/subject (phishing, or a print token) are accepted as share tokens.
func TestTokenFromLink(t *testing.T) {
	good := jwt(`{"sub":"tokenCreation"}`)
	cases := []struct {
		name, link string
		ok         bool
	}{
		{"valid", "mobilityprint://mp.cloud.papercut.com?token=" + good, true},
		{"https accepted", "https://mp.cloud.papercut.com/?token=" + good, true},
		{"wrong host", "mobilityprint://evil.example?token=" + good, false},
		{"wrong subject", "mobilityprint://mp.cloud.papercut.com?token=" + jwt(`{"sub":"print"}`), false},
		{"missing token", "mobilityprint://mp.cloud.papercut.com", false},
		{"not a jwt", "mobilityprint://mp.cloud.papercut.com?token=abc", false},
		{"wrong scheme", "http://mp.cloud.papercut.com?token=" + good, false},
	}
	for _, c := range cases {
		got, err := tokenFromLink(c.link)
		if (err == nil) != c.ok {
			t.Errorf("%s: err=%v, want ok=%v", c.name, err, c.ok)
		}
		if c.ok && got != good {
			t.Errorf("%s: token mismatch", c.name)
		}
	}
}

// If this fails: duplex/colour choices in the print dialog are silently ignored (e.g. duplex jobs print single-sided).
func TestOptionMapping(t *testing.T) {
	cases := []struct{ opts, duplex, color string }{
		{"", "NO_DUPLEX", "STANDARD_COLOR"},
		{"sides=two-sided-long-edge", "LONG_EDGE", "STANDARD_COLOR"},
		{"sides=two-sided-short-edge print-color-mode=monochrome", "SHORT_EDGE", "STANDARD_MONOCHROME"},
		{"Duplex=DuplexNoTumble ColorModel=Gray", "LONG_EDGE", "STANDARD_MONOCHROME"},
		{"Duplex=DuplexTumble", "SHORT_EDGE", "STANDARD_COLOR"},
		{"sides=one-sided", "NO_DUPLEX", "STANDARD_COLOR"},
	}
	for _, c := range cases {
		if d := duplexFromOptions(c.opts); d != c.duplex {
			t.Errorf("duplex(%q)=%s want %s", c.opts, d, c.duplex)
		}
		if col := colorFromOptions(c.opts); col != c.color {
			t.Errorf("color(%q)=%s want %s", c.opts, col, c.color)
		}
	}
}

// If this fails: A4 jobs are sent as Letter (or an unknown size crashes instead of defaulting).
func TestMediaMapping(t *testing.T) {
	for opts, want := range map[string]MediaSize{
		"":                          {215900, 279400},
		"PageSize=A4":               {210000, 297000},
		"media=iso_a4_210x297mm":    {210000, 297000},
		"media=na_letter_8.5x11in":  {215900, 279400},
		"PageSize=Legal":            {215900, 355600},
		"PageSize=SomethingUnknown": {215900, 279400},
	} {
		if got := mediaFromOptions(opts); got != want {
			t.Errorf("media(%q)=%v want %v", opts, got, want)
		}
	}
}

// If this fails: printer names with spaces/slashes route jobs to the wrong queue or none.
func TestDeviceURIRoundtrip(t *testing.T) {
	for _, name := range []string{"Winn 208", "Cen-120", "Odd/Name 1"} {
		uri := "mobilityprint:///" + strings.ReplaceAll(strings.ReplaceAll(name, "%", "%25"), " ", "%20")
		uri = strings.ReplaceAll(uri, "/Name", "%2FName")
		got, err := printerFromDeviceURI(uri)
		if err != nil || got != name {
			t.Errorf("%q: got %q err=%v", name, got, err)
		}
	}
	if _, err := printerFromDeviceURI("mobilityprint:///"); err == nil {
		t.Error("empty printer name accepted")
	}
	if _, err := printerFromDeviceURI("ipp://x/y"); err == nil {
		t.Error("wrong scheme accepted")
	}
}

// If this fails: queue names contain characters lpadmin rejects.
func TestQueueName(t *testing.T) {
	if got := queueName("Winn 208"); got != "MP_Winn_208" {
		t.Errorf("got %q", got)
	}
	if got := queueName(" Odd/Name! "); got != "MP_Odd_Name" {
		t.Errorf("got %q", got)
	}
}
