# Qubit

A decentralized intellectual property registry for quantum computing innovations built on the Stacks blockchain. Qubit enables inventors, researchers, and organizations to establish on-chain priority proofs, register quantum computing IP assets, manage licensing agreements, and resolve ownership disputes through community governance — all without relying on a centralized authority.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [IP Types](#ip-types)
- [Contract Architecture](#contract-architecture)
- [Contract Functions](#contract-functions)
  - [Priority Proofs](#priority-proofs)
  - [IP Registration](#ip-registration)
  - [Citations](#citations)
  - [Licensing](#licensing)
  - [Ownership Transfer](#ownership-transfer)
  - [Dispute Resolution](#dispute-resolution)
  - [Treasury Management](#treasury-management)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Fee Schedule](#fee-schedule)
- [Status Reference](#status-reference)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

Qubit provides a trustless, transparent, and permanent record of quantum computing intellectual property on the Stacks blockchain. The protocol implements a commit-reveal scheme for priority proofs, allowing inventors to establish a timestamped on-chain commitment before public disclosure. This proof can later be linked to a registered IP asset to demonstrate earlier conception.

The contract supports five categories of quantum IP, a full licensing framework with royalty tracking, peer-driven dispute resolution through on-chain voting, and ownership transfers with optional payment settlement.

---

## Features

- **Priority Proofs** — Commit-reveal mechanism that timestamps a hash of design data before public disclosure, establishing prior art on-chain.
- **IP Registration** — Register quantum computing inventions with a title, abstract, IPFS-hosted document reference, type classification, and configurable protection duration.
- **Renewal and Abandonment** — Extend protection periods or voluntarily abandon IP to release it into the public domain.
- **Automatic Expiry** — Any caller can trigger expiry on an IP asset once its protection period has elapsed.
- **Citation Tracking** — Record prior art relationships between registered IP assets; cited assets accumulate an on-chain citation count.
- **Licensing** — Grant exclusive, non-exclusive, or open-source licenses with configurable royalty rates (in basis points), durations, and sub-licensing permissions.
- **License Fee Payments** — Licensees pay fees directly to licensors on-chain; cumulative fee totals are tracked per license.
- **Ownership Transfer** — Two-step transfer flow (initiate and accept) with optional on-chain payment settlement.
- **Dispute Resolution** — Any non-owner can challenge an active IP by depositing a dispute fee. Community members vote during a one-week window; the contract resolves the outcome automatically after voting closes.
- **Tags** — Attach up to ten searchable tags to each IP asset at registration time for off-chain discoverability.
- **Treasury** — Registration and dispute fees accumulate in a contract treasury withdrawable by the contract owner.

---

## IP Types

| Constant | Value | Description |
|---|---|---|
| `IP-TYPE-CIRCUIT` | `1` | Quantum circuit design |
| `IP-TYPE-ERROR-CORR` | `2` | Error-correction method |
| `IP-TYPE-ALGORITHM` | `3` | Algorithmic breakthrough |
| `IP-TYPE-HARDWARE` | `4` | Hardware or qubit architecture |
| `IP-TYPE-PROTOCOL` | `5` | Communication or cryptographic protocol |

---

## Contract Architecture

```
priority-proofs       — commit-reveal records (commitment -> proof-id index)
ip-registry           — canonical IP asset records
owner-ip-ids          — reverse lookup: owner principal -> list of IP IDs
ip-tags               — searchable tags per IP asset
citations             — directed citation graph between IP assets
licenses              — license grant records
ip-license-ids        — index: IP ID -> list of license IDs
disputes              — dispute records
dispute-votes         — per-voter vote records (prevents double voting)
transfer-requests     — pending ownership transfer offers
royalty-balances      — accumulated royalty credit per principal
```

All off-chain content (full design documents, evidence packages) is referenced by IPFS CID. Only hashes and metadata are stored on-chain.

---

## Contract Functions

### Priority Proofs

#### `submit-priority-proof`

```
(submit-priority-proof (commitment (buff 32)))
```

Submits a commitment hash before public disclosure of the invention. The commitment should be computed off-chain as `sha256(design-data + salt)`. Records the current block height as the timestamp. Each commitment must be unique. Returns the new `proof-id`.

| Parameter | Type | Description |
|---|---|---|
| `commitment` | `(buff 32)` | SHA-256 hash of the design data concatenated with a secret salt |

---

#### `reveal-priority-proof`

```
(reveal-priority-proof (proof-id uint) (ip-id uint))
```

Links a previously submitted proof to a registered IP asset. The proof submission block must be less than or equal to the IP filing block. Both the proof claimant and the IP owner must be the caller. Can only be called once per proof.

| Parameter | Type | Description |
|---|---|---|
| `proof-id` | `uint` | ID of the submitted priority proof |
| `ip-id` | `uint` | ID of the registered IP asset to link |

---

### IP Registration

#### `register-ip`

```
(register-ip
  (title          (string-ascii 128))
  (abstract       (string-ascii 1024))
  (ip-type        uint)
  (priority-hash  (buff 32))
  (ipfs-cid       (string-ascii 64))
  (duration-years uint)
  (tags           (list 10 (string-ascii 32)))
)
```

Registers a new quantum computing IP asset. Collects a registration fee of 0.05 STX. Sets status to `active` immediately. Returns the new `ip-id`.

| Parameter | Type | Description |
|---|---|---|
| `title` | `(string-ascii 128)` | Human-readable title; minimum 3 characters |
| `abstract` | `(string-ascii 1024)` | Plain-text summary of the invention |
| `ip-type` | `uint` | One of the `IP-TYPE-*` constants (1–5) |
| `priority-hash` | `(buff 32)` | SHA-256 hash of the canonical full design document |
| `ipfs-cid` | `(string-ascii 64)` | IPFS CID pointing to the full off-chain document |
| `duration-years` | `uint` | Protection duration in years (1–20) |
| `tags` | `(list 10 (string-ascii 32))` | Up to ten searchable keyword tags |

---

#### `update-ipfs-cid`

```
(update-ipfs-cid
  (ip-id             uint)
  (new-ipfs-cid      (string-ascii 64))
  (new-priority-hash (buff 32))
)
```

Updates the IPFS document reference and priority hash for a revised specification. Increments the on-chain revision counter. Only the IP owner may call this. The IP must be active and must not have an open dispute.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to update |
| `new-ipfs-cid` | `(string-ascii 64)` | Updated IPFS CID for the revised document |
| `new-priority-hash` | `(buff 32)` | SHA-256 hash of the revised document |

---

#### `renew-ip`

```
(renew-ip (ip-id uint) (additional-years uint))
```

Extends the protection period of an active or pending IP asset. Charges `REGISTRATION-FEE` (0.05 STX) per additional year. Only the owner may renew.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to renew |
| `additional-years` | `uint` | Number of years to add (1–20) |

---

#### `abandon-ip`

```
(abandon-ip (ip-id uint))
```

Owner voluntarily sets the IP status to `abandoned`, releasing it into the public domain. Cannot be called while a dispute is active.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to abandon |

---

#### `expire-ip`

```
(expire-ip (ip-id uint))
```

Publicly callable by any principal. Transitions an active IP to `expired` status once the current block height has passed the `expiry-block`. This enforces protection duration on-chain without requiring the owner to act.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to expire |

---

### Citations

#### `add-citation`

```
(add-citation (ip-id uint) (cited-ip-id uint))
```

Records that the calling owner's IP asset cites another registered IP as prior art. Increments the `citation-count` on the cited asset. An IP cannot cite itself.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the citing IP asset (must be owned by caller) |
| `cited-ip-id` | `uint` | ID of the IP asset being cited |

---

### Licensing

#### `grant-license`

```
(grant-license
  (ip-id           uint)
  (licensee        principal)
  (license-type    uint)
  (royalty-rate-bp uint)
  (duration-years  uint)
  (sub-licensable  bool)
)
```

Grants a license to a licensee principal. Only the IP owner may grant licenses. The IP must be active. The owner cannot license to themselves. Returns the new `license-id`.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to license |
| `licensee` | `principal` | Principal receiving the license |
| `license-type` | `uint` | `1` = exclusive, `2` = non-exclusive, `3` = open-source |
| `royalty-rate-bp` | `uint` | Royalty rate in basis points (0–10000; 100 bp = 1%) |
| `duration-years` | `uint` | License duration in years (1–20) |
| `sub-licensable` | `bool` | Whether the licensee may grant sub-licenses |

---

#### `pay-license-fee`

```
(pay-license-fee (license-id uint) (amount uint))
```

Licensee transfers an upfront fee or royalty payment directly to the licensor. Minimum payment is 0.01 STX. Cumulative payments are tracked against the license record.

| Parameter | Type | Description |
|---|---|---|
| `license-id` | `uint` | ID of the license to pay against |
| `amount` | `uint` | Amount in micro-STX (minimum 1,000,000) |

---

#### `revoke-license`

```
(revoke-license (license-id uint))
```

Licensor deactivates an active license. Only the original licensor may revoke.

| Parameter | Type | Description |
|---|---|---|
| `license-id` | `uint` | ID of the license to revoke |

---

### Ownership Transfer

#### `initiate-transfer`

```
(initiate-transfer (ip-id uint) (to principal) (price uint))
```

Current owner creates a pending transfer offer to a recipient at the specified price. Use `price = 0` for a free transfer. The IP must be active and free of disputes.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset to transfer |
| `to` | `principal` | Intended new owner |
| `price` | `uint` | Price in micro-STX; `0` for free transfer |

---

#### `accept-transfer`

```
(accept-transfer (ip-id uint))
```

Recipient accepts a pending transfer offer. If a price was set, the payment is automatically transferred to the previous owner. Updates the IP owner field and appends the IP to the new owner's index.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset being accepted |

---

#### `cancel-transfer`

```
(cancel-transfer (ip-id uint))
```

Original owner cancels a pending transfer offer before it has been accepted. Deletes the pending transfer record.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset whose transfer is being cancelled |

---

### Dispute Resolution

#### `file-dispute`

```
(file-dispute
  (ip-id         uint)
  (grounds       (string-ascii 512))
  (evidence-hash (buff 32))
)
```

Any principal (except the IP owner) may challenge an active IP. Requires a dispute deposit of 0.1 STX. Sets IP status to `disputed` and opens a one-week voting window. Returns the new `dispute-id`.

| Parameter | Type | Description |
|---|---|---|
| `ip-id` | `uint` | ID of the IP asset being challenged |
| `grounds` | `(string-ascii 512)` | Plain-text description of the challenge grounds |
| `evidence-hash` | `(buff 32)` | SHA-256 hash of the off-chain evidence package |

---

#### `vote-on-dispute`

```
(vote-on-dispute (dispute-id uint) (vote-for bool))
```

Community members cast a vote during the active voting window. Each principal may vote once per dispute. The IP owner and the challenger cannot vote on their own dispute. `vote-for = true` supports the challenger; `vote-for = false` supports the IP holder.

| Parameter | Type | Description |
|---|---|---|
| `dispute-id` | `uint` | ID of the dispute to vote on |
| `vote-for` | `bool` | `true` = support challenger, `false` = support IP holder |

---

#### `resolve-dispute`

```
(resolve-dispute (dispute-id uint))
```

Publicly callable after the voting period has ended. Tallies votes and applies the ruling. A challenger win requires at least 3 total votes and more `votes-for` than `votes-against`. On a challenger win the IP is revoked and the dispute fee is refunded. On a dismissal the IP is restored to active and the fee is retained by the treasury.

| Parameter | Type | Description |
|---|---|---|
| `dispute-id` | `uint` | ID of the dispute to resolve |

---

### Treasury Management

#### `withdraw-treasury`

```
(withdraw-treasury (amount uint) (recipient principal))
```

Contract owner only. Withdraws accumulated fees from the contract treasury to a specified recipient address.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount in micro-STX to withdraw |
| `recipient` | `principal` | Destination address for the withdrawal |

---

### Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-ip` | `(ip-id uint)` | Full IP registry entry or `none` |
| `get-ip-tags` | `(ip-id uint)` | Tag list for the IP or `none` |
| `get-ip-citations` | `(ip-id uint)` | List of cited IP IDs or `none` |
| `get-owner-ips` | `(owner principal)` | List of IP IDs owned by the principal |
| `get-license` | `(license-id uint)` | Full license record or `none` |
| `get-ip-licenses` | `(ip-id uint)` | List of license IDs for the IP |
| `get-dispute` | `(dispute-id uint)` | Full dispute record or `none` |
| `get-priority-proof` | `(proof-id uint)` | Priority proof record or `none` |
| `get-proof-by-commitment` | `(commitment (buff 32))` | Priority proof record by commitment hash or `none` |
| `get-transfer-request` | `(ip-id uint)` | Pending transfer request or `none` |
| `get-royalty-balance` | `(recipient principal)` | Accumulated royalty balance for a principal |
| `get-contract-stats` | none | Aggregate stats: registrations, licenses issued, treasury balance, current IDs |
| `is-ip-active` | `(ip-id uint)` | `true` if IP status is active |
| `is-ip-expired` | `(ip-id uint)` | `true` if IP is past expiry block but not yet marked expired |
| `get-vote` | `(dispute-id uint) (voter principal)` | Vote record for a specific voter on a dispute or `none` |
| `get-ip-type-name` | `(ip-type uint)` | Human-readable string label for the IP type |
| `get-status-name` | `(status uint)` | Human-readable string label for the status code |

---

## Error Codes

| Constant | Code | Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller is not the required owner, licensor, or contract owner |
| `ERR-NOT-FOUND` | `u101` | Requested record does not exist |
| `ERR-ALREADY-EXISTS` | `u102` | Duplicate commitment, already revealed, or already accepted |
| `ERR-INVALID-PARAMS` | `u103` | Parameter fails validation (type, length, range, status check) |
| `ERR-ALREADY-LICENSED` | `u104` | License already exists (reserved for future use) |
| `ERR-LICENSE-NOT-FOUND` | `u105` | License record does not exist |
| `ERR-DISPUTE-ACTIVE` | `u106` | IP has an open dispute; operation is blocked |
| `ERR-NO-ACTIVE-DISPUTE` | `u107` | No active dispute on the IP (reserved for future use) |
| `ERR-DISPUTE-RESOLVED` | `u108` | Dispute has already been resolved or dismissed |
| `ERR-TRANSFER-NOT-FOUND` | `u109` | No pending transfer request exists for the IP |
| `ERR-INSUFFICIENT-PAYMENT` | `u110` | Payment amount is below the required minimum |
| `ERR-ALREADY-VOTED` | `u111` | Caller has already cast a vote on this dispute |
| `ERR-VOTING-CLOSED` | `u112` | Voting window has ended (or has not ended yet for resolution) |
| `ERR-SELF-ACTION` | `u113` | Caller attempted an action on their own IP or dispute |
| `ERR-NOT-EXPIRED` | `u114` | IP expiry block has not been reached yet |

---

## Fee Schedule

| Action | Fee | Amount (micro-STX) | Amount (STX) |
|---|---|---|---|
| IP Registration | `REGISTRATION-FEE` | 5,000,000 | 0.05 STX |
| IP Renewal (per year) | `REGISTRATION-FEE` | 5,000,000 | 0.05 STX per year |
| Dispute Filing | `DISPUTE-FEE` | 10,000,000 | 0.10 STX |
| Minimum License Fee | `LICENSE-MIN-FEE` | 1,000,000 | 0.01 STX |

Registration and dispute fees are held in the contract treasury. License fees are transferred peer-to-peer directly to the licensor. The dispute fee is refunded to the challenger upon a successful challenge; otherwise it is retained by the treasury.

---

## Status Reference

### IP Status

| Constant | Value | Meaning |
|---|---|---|
| `STATUS-PENDING` | `1` | Registered but not yet active |
| `STATUS-ACTIVE` | `2` | Active and enforceable |
| `STATUS-DISPUTED` | `3` | Currently under challenge |
| `STATUS-REVOKED` | `4` | Revoked following a successful dispute |
| `STATUS-EXPIRED` | `5` | Protection period has elapsed |
| `STATUS-ABANDONED` | `6` | Voluntarily released by the owner |

### Dispute Status

| Constant | Value | Meaning |
|---|---|---|
| `DISPUTE-OPEN` | `1` | Dispute filed; voting in progress |
| `DISPUTE-VOTING` | `2` | Reserved for extended voting state |
| `DISPUTE-RESOLVED` | `3` | Challenger won; IP revoked |
| `DISPUTE-DISMISSED` | `4` | IP holder won; IP restored to active |

### License Types

| Constant | Value | Meaning |
|---|---|---|
| `LICENSE-EXCLUSIVE` | `1` | Sole-use license granted to one licensee |
| `LICENSE-NON-EXCLUSIVE` | `2` | License granted without exclusivity |
| `LICENSE-OPEN-SOURCE` | `3` | Open-source or permissive license |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- A Stacks wallet with STX for testnet or mainnet deployment

### Clone and Initialize

```bash
git clone https://github.com/your-org/qubit.git
cd qubit
clarinet check
```

`clarinet check` will parse and type-check all Clarity contracts without deploying them. Resolve any reported errors before proceeding.

### Project Structure

```
qubit/
  contracts/
    qubit.clar          # Main registry contract
  tests/
    qubit.test.ts       # Integration test suite
  Clarinet.toml         # Project and deployment configuration
  settings/
    Devnet.toml         # Local devnet accounts and settings
    Testnet.toml        # Testnet deployment settings
    Mainnet.toml        # Mainnet deployment settings
```

---

## Testing

### Run the Full Test Suite

```bash
clarinet test
```

### Run a Specific Test File

```bash
clarinet test tests/qubit.test.ts
```

### Open the Interactive REPL

The Clarinet console allows you to call contract functions interactively against a local simulated chain.

```bash
clarinet console
```

Example REPL session:

```clarity
;; Submit a priority proof
(contract-call? .qubit submit-priority-proof 0x<32-byte-commitment-hex>)

;; Register an IP asset
(contract-call? .qubit register-ip
  "Topological Qubit Lattice Design"
  "A novel lattice arrangement minimizing decoherence..."
  u1
  0x<priority-hash-hex>
  "bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi"
  u5
  (list "topological" "qubit" "lattice" "decoherence")
)

;; Read back the registered IP
(contract-call? .qubit get-ip u1)
```

---

## Deployment

### Deploy to Devnet (Local)

Start the local devnet environment:

```bash
clarinet devnet start
```

Clarinet will automatically deploy all contracts listed in `Clarinet.toml` to the local devnet and fund the preconfigured accounts.

### Deploy to Testnet

1. Configure your deployer account in `settings/Testnet.toml` with a funded testnet address.
2. Obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
3. Deploy using the Stacks CLI or Clarinet:

```bash
clarinet deployments apply --testnet
```

### Deploy to Mainnet

1. Ensure your deployer wallet holds sufficient STX to cover transaction fees.
2. Review all constants — particularly `CONTRACT-OWNER`, fee amounts, and timing constants — before deploying to mainnet.
3. Deploy:

```bash
clarinet deployments apply --mainnet
```

### Post-Deployment Verification

After deployment, verify the contract is live and readable:

```bash
# Using the Stacks CLI
stx call_read_only_contract_func \
  <deployer-address> \
  qubit \
  get-contract-stats \
  '[]' \
  -t mainnet
```

Confirm that `total-registrations`, `total-licenses-issued`, and `treasury-balance` return `0` as expected on a fresh deployment.

---

## Security Considerations

- **Contract owner key** — The `CONTRACT-OWNER` is set at deployment time to `tx-sender`. This address controls treasury withdrawals. Use a multisig or hardware-wallet-controlled principal for mainnet deployments.
- **Priority proof salt** — The security of the commit-reveal scheme depends on keeping the salt secret until the IP is registered. A weak or reused salt allows brute-force reconstruction of the commitment.
- **IPFS content availability** — The contract stores IPFS CIDs as references but does not guarantee off-chain content availability. Pin all referenced content to a reliable IPFS node or pinning service.
- **Dispute quorum** — The minimum threshold of 3 votes (`VOTES-TO-RESOLVE`) is intentionally low for early adoption. Consider increasing this constant or implementing vote weighting before deploying to a high-value production environment.
- **List capacity limits** — An owner may register up to 100 IP assets (`owner-ip-ids` list cap) and each IP may carry up to 50 licenses (`ip-license-ids` list cap). Plan for these limits in high-volume deployments.
- **No upgrade path** — Clarity contracts are immutable once deployed. All logic, fee amounts, and timing constants are final. Audit the contract thoroughly before mainnet deployment.