# AT Protocol PDS Implementation Plan

## Overview

Build a compliant AT Protocol Personal Data Server (PDS) in Elixir with minimal dependencies. The implementation will be modular to allow extension with custom lexicons and XRPC endpoints.

## Scope: "Viable Single-User PDS"

A reasonable middle ground that can:
- Host a single user's repository and federate with the network
- Support session-based auth (JWT) - OAuth can come later
- Implement core `com.atproto.*` endpoints needed for clients
- Emit firehose events for relay consumption
- Handle blob storage for images/media

**Explicitly deferred:**
- OAuth authorization server (complex, add later)
- Multi-tenant account management
- Invite codes / signup flows
- Admin moderation APIs

## Dependencies

```elixir
defp deps do
  [
    # HTTP (Bandit only, no Cowboy)
    {:bandit, "~> 1.6"},
    {:plug, "~> 1.16"},
    {:req, "~> 0.5"},

    # Encoding (JSON via Elixir 1.19 built-in)
    {:cbor, "~> 1.0"},

    # Cryptography (Rustler-based)
    {:ex_secp256k1, "~> 0.7"},  # secp256k1 via Rustler
    # P-256 uses Erlang :crypto (built-in)

    # Auth
    {:joken, "~> 2.6"},         # JWT encoding/decoding

    # Encoding utilities
    {:b58, "~> 1.0"},           # Base58btc for did:key only
  ]
end
```

**Custom modules instead of deps:**
- `Pds.Data.Cid` - CIDv1 (dag-cbor + sha256 only, ~50 lines)
- `Pds.Data.Base32` - Lowercase base32 without padding
- `Pds.Data.Varint` - Unsigned varint encoding

## Architecture

```
lib/pds/
├── application.ex           # OTP Application supervisor
├── config.ex                # Runtime configuration
│
├── data/                    # Data model & encoding
│   ├── cbor.ex              # DAG-CBOR wrapper (deterministic encoding)
│   ├── cid.ex               # CID v1 generation/validation (custom, no deps)
│   ├── base32.ex            # Lowercase base32 no-padding (custom)
│   ├── varint.ex            # Unsigned varint encoding (custom)
│   ├── tid.ex               # TID (timestamp identifiers) generation
│   └── car.ex               # CAR file import/export
│
├── crypto/                  # Cryptographic operations
│   ├── key.ex               # Key generation, encoding (multibase/did:key)
│   ├── signer.ex            # Commit signing (low-S ECDSA)
│   └── verifier.ex          # Signature verification
│
├── identity/                # Identity management
│   ├── did.ex               # DID resolution (did:plc, did:web)
│   ├── handle.ex            # Handle validation & resolution
│   └── plc.ex               # PLC directory client
│
├── repo/                    # Repository implementation
│   ├── repo.ex              # High-level repo operations
│   ├── mst.ex               # Merkle Search Tree implementation
│   ├── mst/node.ex          # MST node structure
│   ├── commit.ex            # Commit creation & signing
│   ├── record.ex            # Record CRUD operations
│   └── storage.ex           # ETS/DETS storage backend
│
├── blob/                    # Blob management
│   ├── store.ex             # Blob storage (filesystem)
│   └── ref.ex               # Blob reference tracking
│
├── lexicon/                 # Lexicon system
│   ├── schema.ex            # Schema definitions
│   ├── validator.ex         # Record validation against lexicons
│   ├── nsid.ex              # NSID parsing
│   └── defs/                # Built-in lexicon definitions
│       └── com_atproto.ex   # com.atproto.* schemas
│
├── xrpc/                    # XRPC HTTP layer
│   ├── router.ex            # Plug router
│   ├── handler.ex           # Request/response handling
│   ├── error.ex             # Standardized error responses
│   └── endpoints/           # Endpoint implementations
│       ├── server.ex        # com.atproto.server.*
│       ├── repo.ex          # com.atproto.repo.*
│       ├── sync.ex          # com.atproto.sync.*
│       └── identity.ex      # com.atproto.identity.*
│
├── auth/                    # Authentication
│   ├── session.ex           # Session management
│   ├── jwt.ex               # JWT creation/validation
│   └── plug.ex              # Auth plug middleware
│
└── sync/                    # Federation sync
    ├── firehose.ex          # Event stream (WebSocket)
    ├── event.ex             # Event types (#commit, #identity, #account)
    └── sequence.ex          # Sequence number management
```

## Implementation Phases

### Phase 1: Foundation (Data Layer)

- [x] Update `mix.exs` with dependencies
- [x] `lib/pds/data/varint.ex` - Unsigned varint encoding/decoding
- [x] `lib/pds/data/base32.ex` - Lowercase base32 (RFC 4648, no padding)
- [x] `lib/pds/data/cid.ex` - CID v1 (dag-cbor + sha256 only)
- [x] `lib/pds/data/cbor.ex` - DAG-CBOR wrapper (deterministic encoding)
- [x] `lib/pds/data/tid.ex` - TID generation (microsecond timestamps + clock ID)
- [x] `lib/pds/crypto/key.ex` - secp256k1/p256 key generation, did:key encoding
- [x] `lib/pds/crypto/signer.ex` - Low-S ECDSA signing
- [x] Unit tests for Phase 1 (143 tests passing)

### Phase 2: Repository Core

- [x] `lib/pds/repo/mst.ex` - MST implementation (insert, delete, lookup, diff)
- [x] `lib/pds/repo/mst/node.ex` - Node structure with prefix compression
- [x] `lib/pds/repo/commit.ex` - Commit structure & signing
- [x] `lib/pds/repo/storage.ex` - ETS for blocks, DETS for persistence
- [x] `lib/pds/data/car.ex` - CAR v1 export/import
- [x] Unit tests for Phase 2 (216 tests passing)

### Phase 3: Identity

- [x] `lib/pds/identity/did.ex` - DID document parsing, did:web resolution
- [x] `lib/pds/identity/handle.ex` - Handle validation, DNS/HTTPS resolution
- [x] `lib/pds/identity/plc.ex` - PLC directory API client (using Req)
- [x] `lib/pds/lexicon/nsid.ex` - NSID parsing & validation
- [x] Unit tests for Phase 3 (306 tests passing)

### Phase 4: XRPC Server

- [ ] `lib/pds/xrpc/router.ex` - Plug router for /xrpc/* endpoints
- [ ] `lib/pds/xrpc/handler.ex` - Request parsing, response formatting
- [ ] `lib/pds/xrpc/error.ex` - Standard error responses
- [ ] `lib/pds/auth/session.ex` - Session storage (ETS)
- [ ] `lib/pds/auth/jwt.ex` - at+jwt token handling
- [ ] `lib/pds/auth/plug.ex` - Authentication middleware
- [ ] Endpoint: `com.atproto.server.describeServer`
- [ ] Endpoint: `com.atproto.server.createSession`
- [ ] Endpoint: `com.atproto.server.refreshSession`
- [ ] Endpoint: `com.atproto.server.deleteSession`
- [ ] Endpoint: `com.atproto.server.getSession`
- [ ] Endpoint: `com.atproto.repo.describeRepo`
- [ ] Endpoint: `com.atproto.repo.getRecord`
- [ ] Endpoint: `com.atproto.repo.listRecords`
- [ ] Endpoint: `com.atproto.repo.createRecord`
- [ ] Endpoint: `com.atproto.repo.putRecord`
- [ ] Endpoint: `com.atproto.repo.deleteRecord`
- [ ] Endpoint: `com.atproto.repo.uploadBlob`
- [ ] Endpoint: `com.atproto.sync.getRepo`
- [ ] Endpoint: `com.atproto.sync.getBlob`
- [ ] Endpoint: `com.atproto.identity.resolveHandle`
- [ ] Unit tests for Phase 4

### Phase 5: Firehose (Event Stream)

- [ ] `lib/pds/sync/firehose.ex` - WebSocket handler for subscribeRepos
- [ ] `lib/pds/sync/event.ex` - Event encoding (commit, identity, account)
- [ ] `lib/pds/sync/sequence.ex` - Sequence number tracking
- [ ] Endpoint: `com.atproto.sync.subscribeRepos` (WebSocket)
- [ ] Unit tests for Phase 5

### Phase 6: Blob Storage

- [ ] `lib/pds/blob/store.ex` - Filesystem blob storage
- [ ] `lib/pds/blob/ref.ex` - Reference tracking per-repo
- [ ] Unit tests for Phase 6

## Key Technical Decisions

### DAG-CBOR Determinism
The `cbor` library needs a wrapper to enforce:
- Map keys sorted lexicographically
- No floating point values
- Integers in minimal form
- No indefinite-length encodings

### MST Implementation
- SHA-256 hash, count leading zero pairs (fanout 4)
- Key depth = (leading_zero_pairs in hash of key)
- Nodes store entries with prefix compression
- Must handle both full tree and streaming block loading

### Storage Strategy (ETS/DETS + Files)
```elixir
# ETS tables (in-memory, fast access)
:pds_blocks      # CID -> block bytes
:pds_commits     # DID -> latest commit CID
:pds_sessions    # session_id -> session data

# DETS (persistence)
:pds_blocks_dets # Persisted blocks

# Filesystem
priv/blobs/      # Raw blob files by CID
priv/repos/      # Optional CAR file backups
```

### Cryptography
- Use `ex_secp256k1` for k256 (Rustler, good performance)
- Use Erlang `:crypto` for P-256 (built-in, WebCrypto compatible)
- Implement low-S normalization for both curves

## Reference Links

- [AT Protocol Specs](https://atproto.com/specs/atp)
- [Repository Spec](https://atproto.com/specs/repository)
- [XRPC Spec](https://atproto.com/specs/xrpc)
- [Lexicon Spec](https://atproto.com/specs/lexicon)
- [Cryptography Spec](https://atproto.com/specs/cryptography)
- [Lexicon JSON files](https://github.com/bluesky-social/atproto/tree/main/lexicons)
- [MST Test Suite](https://github.com/DavidBuchanan314/mst-test-suite)
