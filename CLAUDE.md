# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Pds is an AT Protocol Personal Data Server implementation in pure Elixir with minimal dependencies. Requires Elixir ~> 1.19.

**Key constraints:**
- HTTP server: Bandit only (no Cowboy)
- HTTP client: Req only
- JSON: Use Elixir 1.19 built-in `JSON` module (no Jason)
- Minimize external dependencies - prefer custom implementations for simple things

## PLAN.md

**Read `PLAN.md` at the start of each session.** It contains:
- Implementation phases with checkbox TODOs
- Architecture overview
- Technical decisions

**Keep PLAN.md up to date:**
- Mark TODOs as complete (`[x]`) when finishing a task
- Add new TODOs if scope expands
- This ensures continuity across sessions

## Common Commands

```bash
mix deps.get           # Install dependencies
mix compile            # Compile the project
mix test               # Run all tests
mix test path:line     # Run specific test (e.g., mix test test/pds_test.exs:5)
mix format             # Format code
mix format --check-formatted  # Check formatting
iex -S mix             # Interactive shell with project loaded
```

## Code Architecture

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

## Testing

- **Write tests alongside code** - create test files as you implement each module, not at the end
- Each module should have corresponding tests in `test/pds/` mirroring `lib/pds/` structure
- Use doctest for simple function examples in `@doc` blocks
- Test encoding roundtrips thoroughly (CBOR, CID, etc.)
- Run `mix test test/pds/data/` (or similar) to test specific directories
