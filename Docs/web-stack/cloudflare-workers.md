# Cloudflare Workers

## Query works locally and fails in production
- **Cause:** plain SQLite test doubles do not enforce platform limits. SQLite-backed Durable Objects
  (documented, checked 2026-12-22): `LIKE`/`GLOB` pattern 50 bytes, 100 bound parameters per query,
  32 arguments per function, 100 KB statement, 100 columns, 8 MB string/blob/row. D1 also documents at
  most 5 terms in a compound `SELECT`; `[INFERENCE]` keep Durable Object queries under it too.
- **Fix:** make the test double reject what the platform rejects; test search with long terms.
- Check current limits with Context7 (`/cloudflare/cloudflare-docs`).

## Running several `wrangler dev` servers at once
Each needs its own `--ip 127.0.0.N`, `--port`, `--inspector-port` and `--persist-to <dir>`. Copying a
persist directory clones all local data, sessions included. Override vars with `--var NAME:value`.
A killed service can leave `workerd` holding the port: `pkill -f 'ip 127.0.0.N'`.
