;; Qubit - Quantum Computing IP Registry
;; Registry for quantum circuit designs, error-correction methods, and
;; algorithmic breakthroughs with priority proofs on the Stacks blockchain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INVALID-PARAMS        (err u103))
(define-constant ERR-ALREADY-LICENSED      (err u104))
(define-constant ERR-LICENSE-NOT-FOUND     (err u105))
(define-constant ERR-DISPUTE-ACTIVE        (err u106))
(define-constant ERR-NO-ACTIVE-DISPUTE     (err u107))
(define-constant ERR-DISPUTE-RESOLVED      (err u108))
(define-constant ERR-TRANSFER-NOT-FOUND    (err u109))
(define-constant ERR-INSUFFICIENT-PAYMENT  (err u110))
(define-constant ERR-ALREADY-VOTED         (err u111))
(define-constant ERR-VOTING-CLOSED         (err u112))
(define-constant ERR-SELF-ACTION           (err u113))
(define-constant ERR-NOT-EXPIRED           (err u114))

;; IP types
(define-constant IP-TYPE-CIRCUIT      u1) ;; Quantum circuit design
(define-constant IP-TYPE-ERROR-CORR   u2) ;; Error-correction method
(define-constant IP-TYPE-ALGORITHM    u3) ;; Algorithmic breakthrough
(define-constant IP-TYPE-HARDWARE     u4) ;; Hardware / qubit architecture
(define-constant IP-TYPE-PROTOCOL     u5) ;; Communication / cryptographic protocol

;; Status codes
(define-constant STATUS-PENDING    u1)
(define-constant STATUS-ACTIVE     u2)
(define-constant STATUS-DISPUTED   u3)
(define-constant STATUS-REVOKED    u4)
(define-constant STATUS-EXPIRED    u5)
(define-constant STATUS-ABANDONED  u6)

;; Dispute status codes
(define-constant DISPUTE-OPEN       u1)
(define-constant DISPUTE-VOTING     u2)
(define-constant DISPUTE-RESOLVED   u3)
(define-constant DISPUTE-DISMISSED  u4)

;; License types
(define-constant LICENSE-EXCLUSIVE     u1)
(define-constant LICENSE-NON-EXCLUSIVE u2)
(define-constant LICENSE-OPEN-SOURCE   u3)

;; Timing constants (in blocks, ~10 min per block on Stacks)
(define-constant BLOCKS-PER-YEAR      u52560)  ;; ~1 year
(define-constant VOTING-PERIOD        u1008)   ;; ~1 week
(define-constant REVIEW-PERIOD        u2016)   ;; ~2 weeks
(define-constant MIN-TITLE-LEN        u3)
(define-constant DISPUTE-FEE          u10000000)  ;; 0.1 STX in micro-STX
(define-constant REGISTRATION-FEE     u5000000)   ;; 0.05 STX in micro-STX
(define-constant LICENSE-MIN-FEE      u1000000)   ;; 0.01 STX in micro-STX
(define-constant VOTES-TO-RESOLVE     u3)

;; ============================================================
;; DATA MAPS AND VARS
;; ============================================================

(define-data-var next-ip-id            uint u1)
(define-data-var next-dispute-id       uint u1)
(define-data-var next-license-id       uint u1)
(define-data-var next-proof-id         uint u1)
(define-data-var treasury-balance      uint u0)
(define-data-var total-registrations   uint u0)
(define-data-var total-licenses-issued uint u0)

;; Core IP registry entry
(define-map ip-registry
  { ip-id: uint }
  {
    owner:          principal,
    title:          (string-ascii 128),
    abstract:       (string-ascii 1024),
    ip-type:        uint,
    status:         uint,
    priority-hash:  (buff 32),         ;; SHA-256 hash of the full design doc
    ipfs-cid:       (string-ascii 64), ;; IPFS content ID for off-chain data
    filing-block:   uint,
    expiry-block:   uint,
    revision:       uint,
    citation-count: uint,
    license-count:  uint,
    disputed:       bool,
    registered-by:  principal
  }
)

;; Reverse lookup: owner -> list of IP IDs they own
(define-map owner-ip-ids
  { owner: principal }
  { ids: (list 100 uint) }
)

;; Priority proof: timestamped commitment before full disclosure
;; Claimant submits sha256(design-data + salt) before publishing
(define-map priority-proofs
  { proof-id: uint }
  {
    claimant:     principal,
    commitment:   (buff 32),
    submitted-at: uint,
    revealed-at:  uint,
    ip-id:        (optional uint),
    revealed:     bool
  }
)

;; Map commitment hash -> proof-id to prevent duplicate commitments
(define-map commitment-index
  { commitment: (buff 32) }
  { proof-id: uint }
)

;; License records
(define-map licenses
  { license-id: uint }
  {
    ip-id:           uint,
    licensor:        principal,
    licensee:        principal,
    license-type:    uint,
    fee-paid:        uint,
    royalty-rate-bp: uint,  ;; basis points 0-10000
    grant-block:     uint,
    expiry-block:    uint,
    active:          bool,
    sub-licensable:  bool
  }
)

;; Index: ip-id -> list of license-ids
(define-map ip-license-ids
  { ip-id: uint }
  { ids: (list 50 uint) }
)

;; Disputes
(define-map disputes
  { dispute-id: uint }
  {
    ip-id:          uint,
    challenger:     principal,
    grounds:        (string-ascii 512),
    evidence-hash:  (buff 32),
    filed-at:       uint,
    voting-ends-at: uint,
    status:         uint,
    votes-for:      uint,   ;; votes supporting challenger
    votes-against:  uint,   ;; votes supporting IP holder
    fee-deposited:  uint,
    resolved-at:    uint,
    ruling:         (optional bool)  ;; true = challenger wins
  }
)

;; Dispute votes - prevents double voting per principal
(define-map dispute-votes
  { dispute-id: uint, voter: principal }
  { vote-for: bool, weight: uint }
)

;; Citations: citing-ip-id -> list of cited ip-ids
(define-map citations
  { citing-ip-id: uint }
  { cited-ids: (list 20 uint) }
)

;; IP tags for discoverability
(define-map ip-tags
  { ip-id: uint }
  { tags: (list 10 (string-ascii 32)) }
)

;; Ownership transfer requests
(define-map transfer-requests
  { ip-id: uint }
  {
    from:         principal,
    to:           principal,
    requested-at: uint,
    price:        uint,
    accepted:     bool
  }
)

;; Accumulated royalty balances per principal
(define-map royalty-balances
  { recipient: principal }
  { balance: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner (ip-id uint) (caller principal))
  (match (map-get? ip-registry { ip-id: ip-id })
    entry (is-eq (get owner entry) caller)
    false
  )
)

(define-private (ip-is-active (ip-id uint))
  (match (map-get? ip-registry { ip-id: ip-id })
    entry (is-eq (get status entry) STATUS-ACTIVE)
    false
  )
)

(define-private (valid-ip-type (t uint))
  (or
    (is-eq t IP-TYPE-CIRCUIT)
    (is-eq t IP-TYPE-ERROR-CORR)
    (is-eq t IP-TYPE-ALGORITHM)
    (is-eq t IP-TYPE-HARDWARE)
    (is-eq t IP-TYPE-PROTOCOL)
  )
)

(define-private (valid-license-type (t uint))
  (or
    (is-eq t LICENSE-EXCLUSIVE)
    (is-eq t LICENSE-NON-EXCLUSIVE)
    (is-eq t LICENSE-OPEN-SOURCE)
  )
)

(define-private (append-owner-id (owner principal) (ip-id uint))
  (let ((current (default-to { ids: (list) } (map-get? owner-ip-ids { owner: owner }))))
    (map-set owner-ip-ids { owner: owner }
      { ids: (unwrap-panic (as-max-len? (append (get ids current) ip-id) u100)) }
    )
  )
)

(define-private (append-ip-license (ip-id uint) (license-id uint))
  (let ((current (default-to { ids: (list) } (map-get? ip-license-ids { ip-id: ip-id }))))
    (map-set ip-license-ids { ip-id: ip-id }
      { ids: (unwrap-panic (as-max-len? (append (get ids current) license-id) u50)) }
    )
  )
)

(define-private (credit-royalty (recipient principal) (amount uint))
  (let ((current (default-to { balance: u0 } (map-get? royalty-balances { recipient: recipient }))))
    (map-set royalty-balances { recipient: recipient }
      { balance: (+ (get balance current) amount) }
    )
  )
)

(define-private (get-next-ip-id)
  (let ((id (var-get next-ip-id)))
    (var-set next-ip-id (+ id u1))
    id
  )
)

(define-private (get-next-dispute-id)
  (let ((id (var-get next-dispute-id)))
    (var-set next-dispute-id (+ id u1))
    id
  )
)

(define-private (get-next-license-id)
  (let ((id (var-get next-license-id)))
    (var-set next-license-id (+ id u1))
    id
  )
)

(define-private (get-next-proof-id)
  (let ((id (var-get next-proof-id)))
    (var-set next-proof-id (+ id u1))
    id
  )
)

;; ============================================================
;; PRIORITY PROOFS (COMMIT-REVEAL)
;; ============================================================

;; Step 1 - Submit a commitment before public disclosure.
;; The commitment should be sha256(design-data + salt) computed off-chain.
;; This establishes an on-chain timestamp for priority purposes.
(define-public (submit-priority-proof (commitment (buff 32)))
  (let ((proof-id (get-next-proof-id)))
    (asserts! (is-none (map-get? commitment-index { commitment: commitment })) ERR-ALREADY-EXISTS)
    (map-set priority-proofs
      { proof-id: proof-id }
      {
        claimant:     tx-sender,
        commitment:   commitment,
        submitted-at: stacks-block-height,
        revealed-at:  u0,
        ip-id:        none,
        revealed:     false
      }
    )
    (map-set commitment-index { commitment: commitment } { proof-id: proof-id })
    (ok proof-id)
  )
)

;; Step 2 - Link a revealed proof to a registered IP entry.
;; The proof submission block must predate the IP filing block.
(define-public (reveal-priority-proof (proof-id uint) (ip-id uint))
  (let (
    (proof (unwrap! (map-get? priority-proofs { proof-id: proof-id }) ERR-NOT-FOUND))
    (ip    (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get claimant proof) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get owner ip) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get revealed proof)) ERR-ALREADY-EXISTS)
    (asserts! (<= (get submitted-at proof) (get filing-block ip)) ERR-INVALID-PARAMS)
    (map-set priority-proofs
      { proof-id: proof-id }
      (merge proof {
        revealed:    true,
        revealed-at: stacks-block-height,
        ip-id:       (some ip-id)
      })
    )
    (ok true)
  )
)

;; ============================================================
;; IP REGISTRATION
;; ============================================================

;; Register a new quantum computing IP asset.
;; ip-type must be one of the IP-TYPE-* constants.
;; duration-years must be between 1 and 20.
;; priority-hash is sha256 of the canonical design document.
;; ipfs-cid is the IPFS CID pointing to the full off-chain document.
(define-public (register-ip
    (title          (string-ascii 128))
    (abstract       (string-ascii 1024))
    (ip-type        uint)
    (priority-hash  (buff 32))
    (ipfs-cid       (string-ascii 64))
    (duration-years uint)
    (tags           (list 10 (string-ascii 32)))
  )
  (let (
    (ip-id  (get-next-ip-id))
    (expiry (+ stacks-block-height (* duration-years BLOCKS-PER-YEAR)))
  )
    (asserts! (valid-ip-type ip-type) ERR-INVALID-PARAMS)
    (asserts! (>= (len title) MIN-TITLE-LEN) ERR-INVALID-PARAMS)
    (asserts! (and (>= duration-years u1) (<= duration-years u20)) ERR-INVALID-PARAMS)
    ;; Collect registration fee into contract treasury
    (try! (stx-transfer? REGISTRATION-FEE tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) REGISTRATION-FEE))
    (map-set ip-registry
      { ip-id: ip-id }
      {
        owner:          tx-sender,
        title:          title,
        abstract:       abstract,
        ip-type:        ip-type,
        status:         STATUS-ACTIVE,
        priority-hash:  priority-hash,
        ipfs-cid:       ipfs-cid,
        filing-block:   stacks-block-height,
        expiry-block:   expiry,
        revision:       u1,
        citation-count: u0,
        license-count:  u0,
        disputed:       false,
        registered-by:  tx-sender
      }
    )
    (append-owner-id tx-sender ip-id)
    (map-set ip-tags { ip-id: ip-id } { tags: tags })
    (var-set total-registrations (+ (var-get total-registrations) u1))
    (ok ip-id)
  )
)

;; Update the IPFS CID and priority hash (e.g. revised specification).
;; Increments the revision counter; IP must not be under dispute.
(define-public (update-ipfs-cid
    (ip-id            uint)
    (new-ipfs-cid     (string-ascii 64))
    (new-priority-hash (buff 32))
  )
  (let ((entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND)))
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (asserts! (not (get disputed entry)) ERR-DISPUTE-ACTIVE)
    (map-set ip-registry { ip-id: ip-id }
      (merge entry {
        ipfs-cid:      new-ipfs-cid,
        priority-hash: new-priority-hash,
        revision:      (+ (get revision entry) u1)
      })
    )
    (ok true)
  )
)

;; Renew the IP protection for additional years.
;; Fee is REGISTRATION-FEE per year.
(define-public (renew-ip (ip-id uint) (additional-years uint))
  (let ((entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND)))
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (ip-is-active ip-id) (is-eq (get status entry) STATUS-PENDING)) ERR-INVALID-PARAMS)
    (asserts! (and (>= additional-years u1) (<= additional-years u20)) ERR-INVALID-PARAMS)
    (try! (stx-transfer? (* additional-years REGISTRATION-FEE) tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) (* additional-years REGISTRATION-FEE)))
    (map-set ip-registry { ip-id: ip-id }
      (merge entry {
        expiry-block: (+ (get expiry-block entry) (* additional-years BLOCKS-PER-YEAR)),
        status:       STATUS-ACTIVE
      })
    )
    (ok true)
  )
)

;; Owner voluntarily abandons an IP, releasing it into the public domain.
(define-public (abandon-ip (ip-id uint))
  (let ((entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND)))
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get disputed entry)) ERR-DISPUTE-ACTIVE)
    (map-set ip-registry { ip-id: ip-id }
      (merge entry { status: STATUS-ABANDONED })
    )
    (ok true)
  )
)

;; Publicly callable: flip status to EXPIRED once expiry block has passed.
(define-public (expire-ip (ip-id uint))
  (let ((entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND)))
    (asserts! (> stacks-block-height (get expiry-block entry)) ERR-NOT-EXPIRED)
    (asserts! (is-eq (get status entry) STATUS-ACTIVE) ERR-INVALID-PARAMS)
    (map-set ip-registry { ip-id: ip-id }
      (merge entry { status: STATUS-EXPIRED })
    )
    (ok true)
  )
)

;; ============================================================
;; CITATIONS
;; ============================================================

;; Record that ip-id cites cited-ip-id as prior art.
;; Increments the citation counter on the cited IP.
(define-public (add-citation (ip-id uint) (cited-ip-id uint))
  (let (
    (entry       (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND))
    (cited-entry (unwrap! (map-get? ip-registry { ip-id: cited-ip-id }) ERR-NOT-FOUND))
    (current     (default-to { cited-ids: (list) } (map-get? citations { citing-ip-id: ip-id })))
  )
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq ip-id cited-ip-id)) ERR-SELF-ACTION)
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (map-set ip-registry { ip-id: cited-ip-id }
      (merge cited-entry { citation-count: (+ (get citation-count cited-entry) u1) })
    )
    (map-set citations { citing-ip-id: ip-id }
      { cited-ids: (unwrap-panic (as-max-len? (append (get cited-ids current) cited-ip-id) u20)) }
    )
    (ok true)
  )
)

;; ============================================================
;; LICENSING
;; ============================================================

;; Grant a license to a licensee for a specific IP.
;; royalty-rate-bp is in basis points (100 bp = 1%).
(define-public (grant-license
    (ip-id           uint)
    (licensee        principal)
    (license-type    uint)
    (royalty-rate-bp uint)
    (duration-years  uint)
    (sub-licensable  bool)
  )
  (let (
    (entry      (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND))
    (license-id (get-next-license-id))
    (expiry     (+ stacks-block-height (* duration-years BLOCKS-PER-YEAR)))
  )
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (asserts! (not (is-eq tx-sender licensee)) ERR-SELF-ACTION)
    (asserts! (valid-license-type license-type) ERR-INVALID-PARAMS)
    (asserts! (<= royalty-rate-bp u10000) ERR-INVALID-PARAMS)
    (asserts! (and (>= duration-years u1) (<= duration-years u20)) ERR-INVALID-PARAMS)
    (map-set licenses
      { license-id: license-id }
      {
        ip-id:           ip-id,
        licensor:        tx-sender,
        licensee:        licensee,
        license-type:    license-type,
        fee-paid:        u0,
        royalty-rate-bp: royalty-rate-bp,
        grant-block:     stacks-block-height,
        expiry-block:    expiry,
        active:          true,
        sub-licensable:  sub-licensable
      }
    )
    (append-ip-license ip-id license-id)
    (map-set ip-registry { ip-id: ip-id }
      (merge entry { license-count: (+ (get license-count entry) u1) })
    )
    (var-set total-licenses-issued (+ (var-get total-licenses-issued) u1))
    (ok license-id)
  )
)

;; Licensee pays a royalty or upfront license fee directly to the licensor.
(define-public (pay-license-fee (license-id uint) (amount uint))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-LICENSE-NOT-FOUND)))
    (asserts! (is-eq (get licensee lic) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get active lic) ERR-INVALID-PARAMS)
    (asserts! (>= amount LICENSE-MIN-FEE) ERR-INSUFFICIENT-PAYMENT)
    (try! (stx-transfer? amount tx-sender (get licensor lic)))
    (map-set licenses { license-id: license-id }
      (merge lic { fee-paid: (+ (get fee-paid lic) amount) })
    )
    (ok true)
  )
)

;; Licensor revokes an active license.
(define-public (revoke-license (license-id uint))
  (let ((lic (unwrap! (map-get? licenses { license-id: license-id }) ERR-LICENSE-NOT-FOUND)))
    (asserts! (is-eq (get licensor lic) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get active lic) ERR-INVALID-PARAMS)
    (map-set licenses { license-id: license-id }
      (merge lic { active: false })
    )
    (ok true)
  )
)

;; ============================================================
;; OWNERSHIP TRANSFER
;; ============================================================

;; Current owner initiates a transfer offer to a new owner at a given price.
;; Price of u0 means a free transfer (gift or corporate restructuring).
(define-public (initiate-transfer (ip-id uint) (to principal) (price uint))
  (let ((entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND)))
    (asserts! (is-owner ip-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (asserts! (not (get disputed entry)) ERR-DISPUTE-ACTIVE)
    (asserts! (not (is-eq tx-sender to)) ERR-SELF-ACTION)
    (map-set transfer-requests { ip-id: ip-id }
      {
        from:         tx-sender,
        to:           to,
        requested-at: stacks-block-height,
        price:        price,
        accepted:     false
      }
    )
    (ok true)
  )
)

;; Intended recipient accepts the transfer and pays the price (if any).
(define-public (accept-transfer (ip-id uint))
  (let (
    (req   (unwrap! (map-get? transfer-requests { ip-id: ip-id }) ERR-TRANSFER-NOT-FOUND))
    (entry (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get to req) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get accepted req)) ERR-ALREADY-EXISTS)
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (if (> (get price req) u0)
      (try! (stx-transfer? (get price req) tx-sender (get from req)))
      true
    )
    (map-set ip-registry { ip-id: ip-id }
      (merge entry { owner: tx-sender })
    )
    (append-owner-id tx-sender ip-id)
    (map-set transfer-requests { ip-id: ip-id }
      (merge req { accepted: true })
    )
    (ok true)
  )
)

;; Original owner cancels a pending transfer before it is accepted.
(define-public (cancel-transfer (ip-id uint))
  (let ((req (unwrap! (map-get? transfer-requests { ip-id: ip-id }) ERR-TRANSFER-NOT-FOUND)))
    (asserts! (is-eq (get from req) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get accepted req)) ERR-ALREADY-EXISTS)
    (map-delete transfer-requests { ip-id: ip-id })
    (ok true)
  )
)

;; ============================================================
;; DISPUTE RESOLUTION
;; ============================================================

;; File a dispute against an active IP.
;; Requires a DISPUTE-FEE deposit (refunded if challenger wins).
;; grounds is a plain-text description; evidence-hash is sha256 of evidence.
(define-public (file-dispute
    (ip-id         uint)
    (grounds       (string-ascii 512))
    (evidence-hash (buff 32))
  )
  (let (
    (entry      (unwrap! (map-get? ip-registry { ip-id: ip-id }) ERR-NOT-FOUND))
    (dispute-id (get-next-dispute-id))
  )
    (asserts! (ip-is-active ip-id) ERR-INVALID-PARAMS)
    (asserts! (not (get disputed entry)) ERR-DISPUTE-ACTIVE)
    (asserts! (not (is-owner ip-id tx-sender)) ERR-SELF-ACTION)
    (try! (stx-transfer? DISPUTE-FEE tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) DISPUTE-FEE))
    (map-set disputes
      { dispute-id: dispute-id }
      {
        ip-id:          ip-id,
        challenger:     tx-sender,
        grounds:        grounds,
        evidence-hash:  evidence-hash,
        filed-at:       stacks-block-height,
        voting-ends-at: (+ stacks-block-height VOTING-PERIOD),
        status:         DISPUTE-OPEN,
        votes-for:      u0,
        votes-against:  u0,
        fee-deposited:  DISPUTE-FEE,
        resolved-at:    u0,
        ruling:         none
      }
    )
    (map-set ip-registry { ip-id: ip-id }
      (merge entry { disputed: true, status: STATUS-DISPUTED })
    )
    (ok dispute-id)
  )
)

;; Cast a vote on an open dispute.
;; vote-for = true  means you support the challenger (IP should be revoked).
;; vote-for = false means you support the IP holder (IP should stand).
;; IP owner and challenger cannot vote on their own dispute.
(define-public (vote-on-dispute (dispute-id uint) (vote-for bool))
  (let ((dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-NOT-FOUND)))
    (asserts! (is-eq (get status dispute) DISPUTE-OPEN) ERR-DISPUTE-RESOLVED)
    (asserts! (<= stacks-block-height (get voting-ends-at dispute)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? dispute-votes { dispute-id: dispute-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    (asserts! (not (is-owner (get ip-id dispute) tx-sender)) ERR-SELF-ACTION)
    (asserts! (not (is-eq (get challenger dispute) tx-sender)) ERR-SELF-ACTION)
    (map-set dispute-votes
      { dispute-id: dispute-id, voter: tx-sender }
      { vote-for: vote-for, weight: u1 }
    )
    (if vote-for
      (map-set disputes { dispute-id: dispute-id }
        (merge dispute { votes-for: (+ (get votes-for dispute) u1) })
      )
      (map-set disputes { dispute-id: dispute-id }
        (merge dispute { votes-against: (+ (get votes-against dispute) u1) })
      )
    )
    (ok true)
  )
)

;; Resolve a dispute after the voting period has ended.
;; Challenger wins if total votes >= VOTES-TO-RESOLVE and votes-for > votes-against.
;; On challenger win: IP is revoked and dispute fee is refunded.
;; On IP-holder win: IP is restored to active, dispute fee kept by treasury.
(define-public (resolve-dispute (dispute-id uint))
  (let (
    (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-NOT-FOUND))
    (entry   (unwrap! (map-get? ip-registry { ip-id: (get ip-id dispute) }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get status dispute) DISPUTE-OPEN) ERR-DISPUTE-RESOLVED)
    (asserts! (> stacks-block-height (get voting-ends-at dispute)) ERR-VOTING-CLOSED)
    (let (
      (total-votes     (+ (get votes-for dispute) (get votes-against dispute)))
      (challenger-wins (and
        (>= total-votes VOTES-TO-RESOLVE)
        (> (get votes-for dispute) (get votes-against dispute))
      ))
    )
      (if challenger-wins
        (begin
          (map-set ip-registry { ip-id: (get ip-id dispute) }
            (merge entry { status: STATUS-REVOKED, disputed: false })
          )
          (try! (as-contract (stx-transfer? (get fee-deposited dispute) tx-sender (get challenger dispute))))
          (var-set treasury-balance (- (var-get treasury-balance) (get fee-deposited dispute)))
          (map-set disputes { dispute-id: dispute-id }
            (merge dispute {
              status:      DISPUTE-RESOLVED,
              resolved-at: stacks-block-height,
              ruling:      (some true)
            })
          )
        )
        (begin
          (map-set ip-registry { ip-id: (get ip-id dispute) }
            (merge entry { status: STATUS-ACTIVE, disputed: false })
          )
          (map-set disputes { dispute-id: dispute-id }
            (merge dispute {
              status:      DISPUTE-DISMISSED,
              resolved-at: stacks-block-height,
              ruling:      (some false)
            })
          )
        )
      )
      (ok challenger-wins)
    )
  )
)

;; ============================================================
;; TREASURY MANAGEMENT (CONTRACT OWNER ONLY)
;; ============================================================

(define-public (withdraw-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-PAYMENT)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-ip (ip-id uint))
  (map-get? ip-registry { ip-id: ip-id })
)

(define-read-only (get-ip-tags (ip-id uint))
  (map-get? ip-tags { ip-id: ip-id })
)

(define-read-only (get-ip-citations (ip-id uint))
  (map-get? citations { citing-ip-id: ip-id })
)

(define-read-only (get-owner-ips (owner principal))
  (default-to { ids: (list) } (map-get? owner-ip-ids { owner: owner }))
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

(define-read-only (get-ip-licenses (ip-id uint))
  (default-to { ids: (list) } (map-get? ip-license-ids { ip-id: ip-id }))
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-priority-proof (proof-id uint))
  (map-get? priority-proofs { proof-id: proof-id })
)

(define-read-only (get-proof-by-commitment (commitment (buff 32)))
  (match (map-get? commitment-index { commitment: commitment })
    idx (map-get? priority-proofs { proof-id: (get proof-id idx) })
    none
  )
)

(define-read-only (get-transfer-request (ip-id uint))
  (map-get? transfer-requests { ip-id: ip-id })
)

(define-read-only (get-royalty-balance (recipient principal))
  (default-to { balance: u0 } (map-get? royalty-balances { recipient: recipient }))
)

(define-read-only (get-contract-stats)
  {
    total-registrations:   (var-get total-registrations),
    total-licenses-issued: (var-get total-licenses-issued),
    treasury-balance:      (var-get treasury-balance),
    next-ip-id:            (- (var-get next-ip-id) u1),
    next-dispute-id:       (- (var-get next-dispute-id) u1),
    next-license-id:       (- (var-get next-license-id) u1)
  }
)

(define-read-only (is-ip-active (ip-id uint))
  (ip-is-active ip-id)
)

(define-read-only (is-ip-expired (ip-id uint))
  (match (map-get? ip-registry { ip-id: ip-id })
    entry (and
      (> stacks-block-height (get expiry-block entry))
      (is-eq (get status entry) STATUS-ACTIVE)
    )
    false
  )
)

(define-read-only (get-vote (dispute-id uint) (voter principal))
  (map-get? dispute-votes { dispute-id: dispute-id, voter: voter })
)

;; Human-readable IP type label
(define-read-only (get-ip-type-name (ip-type uint))
  (if (is-eq ip-type IP-TYPE-CIRCUIT)    "quantum-circuit"
  (if (is-eq ip-type IP-TYPE-ERROR-CORR) "error-correction"
  (if (is-eq ip-type IP-TYPE-ALGORITHM)  "algorithm"
  (if (is-eq ip-type IP-TYPE-HARDWARE)   "hardware-architecture"
  (if (is-eq ip-type IP-TYPE-PROTOCOL)   "protocol"
    "unknown"
  )))))
)

;; Human-readable status label
(define-read-only (get-status-name (status uint))
  (if (is-eq status STATUS-PENDING)   "pending"
  (if (is-eq status STATUS-ACTIVE)    "active"
  (if (is-eq status STATUS-DISPUTED)  "disputed"
  (if (is-eq status STATUS-REVOKED)   "revoked"
  (if (is-eq status STATUS-EXPIRED)   "expired"
  (if (is-eq status STATUS-ABANDONED) "abandoned"
    "unknown"
  ))))))
)
