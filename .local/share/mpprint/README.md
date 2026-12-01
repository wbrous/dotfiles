# mpprint

On-demand Linux client for PaperCut Mobility Print **cloud**. See `~/Docs/linux/mobility-print.md` for the
full design, install, and troubleshooting. No resident daemon.

Layout: `rtc.go`/`cloud.go` protocol, `job.go` login/retry loop, `keyring.go` secret-tool, `prompt.go`
summons the `wils.mpprint-prompt` shell overlay, `backend.go` CUPS backend, `queues.go` PPD + queues.
