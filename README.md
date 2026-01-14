# Pds

An AT Protocol Personal Data Server implementation in pure Elixir with minimal dependencies.

## Requirements

- Elixir ~> 1.19
- Erlang/OTP (for `:crypto` module)

## Installation

```bash
mix deps.get
mix compile
```

## Usage

```bash
# Run all tests
mix test

# Run a specific test
mix test test/pds/data/cid_test.exs:10

# Format code
mix format

# Start interactive shell
iex -S mix
```

## Architecture

```
lib/pds/
├── data/       # Encoding: DAG-CBOR, CID, Base32, Varint, TID, CAR
├── crypto/     # Key generation, signing, verification (secp256k1/P-256)
├── identity/   # DID resolution, handle validation, PLC client
├── repo/       # Repository: MST, commits, records, storage
├── blob/       # Blob storage and reference tracking
├── lexicon/    # Schema validation, NSID parsing
├── xrpc/       # HTTP endpoints (Plug router)
├── auth/       # Session management, JWT
└── sync/       # Firehose WebSocket, events
```

## Dependencies

| Package      | Purpose                       |
| ------------ | ----------------------------- |
| bandit       | HTTP server                   |
| plug         | HTTP routing                  |
| req          | HTTP client                   |
| cbor         | CBOR encoding                 |
| ex_secp256k1 | secp256k1 cryptography        |
| joken        | JWT handling                  |
| b58          | Base58 encoding (for did:key) |

Custom implementations (no external deps):

- `Pds.Data.Cid` - CIDv1 generation
- `Pds.Data.Base32` - Lowercase base32 without padding
- `Pds.Data.Varint` - Unsigned varint encoding

## Design Constraints

- **HTTP server**: Bandit only (no Cowboy)
- **HTTP client**: Req only
- **JSON**: Elixir 1.19 built-in `JSON` module (no Jason)
- Minimal external dependencies - prefer custom implementations for simple things

## Examples

```elixir
# Start an interactive shell
iex -S mix
```

### Generate keys and create DID identifiers

```elixir
# Generate a secp256k1 key pair
key = Pds.Crypto.Key.generate(:secp256k1)

# Convert to did:key format
did_key = Pds.Crypto.Key.to_did_key(key)
# => "did:key:zQ3sh..."

# Parse a did:key back to a key struct
{:ok, parsed} = Pds.Crypto.Key.from_did_key(did_key)
```

### Sign and verify data

```elixir
key = Pds.Crypto.Key.generate(:secp256k1)

# Sign some data
{:ok, signature} = Pds.Crypto.Signer.sign_data(key, "hello world")

# Verify the signature
Pds.Crypto.Signer.verify_data(key, "hello world", signature)
# => true
```

### Work with TIDs (Timestamp Identifiers)

```elixir
# Generate a new TID
tid = Pds.Data.Tid.new()
# => "3l2npnkfelt2i"

# Parse timestamp from a TID
{:ok, microseconds, clock_id} = Pds.Data.Tid.parse(tid)

# Convert to DateTime
{:ok, datetime} = Pds.Data.Tid.to_datetime(tid)
```

### Create and manipulate CIDs

```elixir
# Create a CID from data
cid = Pds.Data.Cid.from_dag_cbor(<<161, 97, 97, 1>>)

# Convert to string (base32 with 'b' prefix)
cid_string = Pds.Data.Cid.to_string(cid)
# => "bafyrei..."

# Parse a CID string
{:ok, parsed} = Pds.Data.Cid.from_string(cid_string)
```

### Validate handles

```elixir
Pds.Identity.Handle.valid?("alice.bsky.social")
# => true

Pds.Identity.Handle.valid?("invalid")
# => false

# Get resolution URLs
Pds.Identity.Handle.well_known_url("alice.bsky.social")
# => "https://alice.bsky.social/.well-known/atproto-did"

Pds.Identity.Handle.dns_txt_record("alice.bsky.social")
# => "_atproto.alice.bsky.social"
```

### Build a Merkle Search Tree (MST)

```elixir
alias Pds.Data.Cid
alias Pds.Repo.Mst

# Create record CIDs
v1 = Cid.from_dag_cbor("record1")
v2 = Cid.from_dag_cbor("record2")

# Build tree from sorted entries
{root, blocks} = Mst.from_sorted([
  {"app.bsky.feed.post/abc", v1},
  {"app.bsky.feed.post/xyz", v2}
])

# Look up a value
{:ok, cid} = Mst.lookup(root, "app.bsky.feed.post/abc", blocks)

# Insert a new entry
v3 = Cid.from_dag_cbor("record3")
{new_root, blocks} = Mst.insert(root, "app.bsky.feed.post/def", v3, blocks)

# Get all entries
entries = Mst.entries(new_root, blocks)
# => [{"app.bsky.feed.post/abc", ...}, {"app.bsky.feed.post/def", ...}, ...]
```

### Run the XRPC server

```elixir
# Start the server (runs on port 4000 by default)
mix run --no-halt

# Or with a custom port
PORT=3000 mix run --no-halt
```

#### Configuration

Configure via environment variables or `config/config.exs`:

```bash
export PDS_SERVER_DID="did:web:example.com"
export PDS_SERVER_URL="https://example.com"
export PDS_USER_DID="did:plc:abc123"
export PDS_USER_HANDLE="alice.example.com"
export PDS_USER_PASSWORD="secret"
export PDS_JWT_SECRET="your-secret-key"
```

Or in config:

```elixir
config :pds,
  server_did: "did:web:example.com",
  server_url: "https://example.com",
  user_did: "did:plc:abc123",
  user_handle: "alice.example.com",
  user_password: "secret",
  jwt_secret: "your-secret-key"
```

#### Available endpoints

```bash
# Health check
curl http://localhost:4000/health

# Describe server
curl http://localhost:4000/xrpc/com.atproto.server.describeServer

# Resolve handle
curl "http://localhost:4000/xrpc/com.atproto.identity.resolveHandle?handle=alice.bsky.social"

# Create session (login)
curl -X POST http://localhost:4000/xrpc/com.atproto.server.createSession \
  -H "Content-Type: application/json" \
  -d '{"identifier": "alice.example.com", "password": "secret"}'

# Get record
curl "http://localhost:4000/xrpc/com.atproto.repo.getRecord?repo=did:plc:abc&collection=app.bsky.feed.post&rkey=123"

# List records
curl "http://localhost:4000/xrpc/com.atproto.repo.listRecords?repo=did:plc:abc&collection=app.bsky.feed.post"

# Subscribe to firehose (WebSocket)
websocat ws://localhost:4000/xrpc/com.atproto.sync.subscribeRepos
```

#### Using the router in your own Plug app

```elixir
defmodule MyApp.Router do
  use Plug.Router

  plug :match
  plug :dispatch

  # Forward all /xrpc requests to the PDS router
  forward "/xrpc", to: Pds.Xrpc.Router

  match _ do
    send_resp(conn, 404, "Not found")
  end
end
```

## Status

Work in progress. See [PLAN.md](PLAN.md) for implementation roadmap and current progress.

## References

- [AT Protocol Specs](https://atproto.com/specs/atp)
- [Repository Spec](https://atproto.com/specs/repository)
- [XRPC Spec](https://atproto.com/specs/xrpc)
- [Lexicon Spec](https://atproto.com/specs/lexicon)

## License

MIT
