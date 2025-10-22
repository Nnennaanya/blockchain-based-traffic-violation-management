;; Violation Registry Smart Contract
;; Records and verifies traffic violations on blockchain

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-authority (err u105))
(define-constant err-appeal-closed (err u106))

;; Violation status constants
(define-constant status-pending u1)
(define-constant status-verified u2)
(define-constant status-appealed u3)
(define-constant status-dismissed u4)
(define-constant status-upheld u5)

;; Violation severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-severe u4)

;; Data Variables
(define-data-var violation-id-nonce uint u0)
(define-data-var appeal-id-nonce uint u0)
(define-data-var total-violations uint u0)
(define-data-var total-verified-violations uint u0)
(define-data-var total-dismissed-violations uint u0)

;; Data Maps
(define-map violations
  { violation-id: uint }
  {
    violator: principal,
    violation-type: (string-ascii 50),
    location: (string-ascii 100),
    timestamp: uint,
    evidence-hash: (string-ascii 64),
    reporting-authority: principal,
    severity: uint,
    fine-amount: uint,
    status: uint,
    description: (string-ascii 200),
    vehicle-plate: (string-ascii 20)
  }
)

(define-map authorities
  { authority: principal }
  {
    name: (string-ascii 50),
    jurisdiction: (string-ascii 50),
    is-verified: bool,
    total-reports: uint,
    verified-at: uint
  }
)

(define-map appeals
  { appeal-id: uint }
  {
    violation-id: uint,
    appellant: principal,
    reason: (string-ascii 300),
    supporting-evidence: (string-ascii 64),
    filed-at: uint,
    reviewed-at: uint,
    reviewer: (optional principal),
    decision: uint,
    decision-notes: (string-ascii 200)
  }
)

(define-map violator-records
  { violator: principal }
  {
    total-violations: uint,
    total-fines: uint,
    violations-paid: uint,
    violations-pending: uint,
    first-violation-date: uint
  }
)

(define-map violation-appeals
  { violation-id: uint }
  { appeal-id: uint, has-appeal: bool }
)

(define-map authority-violations
  { authority: principal, violation-id: uint }
  { reported: bool }
)

;; Private Functions
(define-private (is-valid-status (status uint))
  (or 
    (is-eq status status-pending)
    (or 
      (is-eq status status-verified)
      (or 
        (is-eq status status-appealed)
        (or 
          (is-eq status status-dismissed)
          (is-eq status status-upheld)
        )
      )
    )
  )
)

(define-private (is-valid-severity (severity uint))
  (and (>= severity severity-minor) (<= severity severity-severe))
)

;; Read-only Functions
(define-read-only (get-violation (violation-id uint))
  (map-get? violations { violation-id: violation-id })
)

(define-read-only (get-authority (authority principal))
  (map-get? authorities { authority: authority })
)

(define-read-only (is-authority-verified (authority principal))
  (match (map-get? authorities { authority: authority })
    auth-data (ok (get is-verified auth-data))
    err-not-found
  )
)

(define-read-only (get-violator-record (violator principal))
  (map-get? violator-records { violator: violator })
)

(define-read-only (get-appeal (appeal-id uint))
  (map-get? appeals { appeal-id: appeal-id })
)

(define-read-only (get-violation-appeal (violation-id uint))
  (map-get? violation-appeals { violation-id: violation-id })
)

(define-read-only (get-total-violations)
  (ok (var-get total-violations))
)

(define-read-only (get-total-verified-violations)
  (ok (var-get total-verified-violations))
)

(define-read-only (get-violation-status (violation-id uint))
  (match (map-get? violations { violation-id: violation-id })
    violation (ok (get status violation))
    err-not-found
  )
)

;; Public Functions
(define-public (register-authority 
  (authority principal)
  (name (string-ascii 50))
  (jurisdiction (string-ascii 50))
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorities
      { authority: authority }
      {
        name: name,
        jurisdiction: jurisdiction,
        is-verified: true,
        total-reports: u0,
        verified-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

(define-public (report-violation
  (violator principal)
  (violation-type (string-ascii 50))
  (location (string-ascii 100))
  (evidence-hash (string-ascii 64))
  (severity uint)
  (fine-amount uint)
  (description (string-ascii 200))
  (vehicle-plate (string-ascii 20))
)
  (let
    (
      (new-violation-id (+ (var-get violation-id-nonce) u1))
      (caller tx-sender)
      (authority-data (unwrap! (map-get? authorities { authority: caller }) err-invalid-authority))
    )
    ;; Verify authority is verified
    (asserts! (get is-verified authority-data) err-unauthorized)
    ;; Validate severity
    (asserts! (is-valid-severity severity) err-invalid-status)
    
    ;; Create violation record
    (map-set violations
      { violation-id: new-violation-id }
      {
        violator: violator,
        violation-type: violation-type,
        location: location,
        timestamp: stacks-block-height,
        evidence-hash: evidence-hash,
        reporting-authority: caller,
        severity: severity,
        fine-amount: fine-amount,
        status: status-pending,
        description: description,
        vehicle-plate: vehicle-plate
      }
    )
    
    ;; Update authority stats
    (map-set authorities
      { authority: caller }
      (merge authority-data { 
        total-reports: (+ (get total-reports authority-data) u1)
      })
    )
    
    ;; Track authority-violation relationship
    (map-set authority-violations
      { authority: caller, violation-id: new-violation-id }
      { reported: true }
    )
    
    ;; Update violator record
    (match (map-get? violator-records { violator: violator })
      existing-record
        (map-set violator-records
          { violator: violator }
          (merge existing-record {
            total-violations: (+ (get total-violations existing-record) u1),
            total-fines: (+ (get total-fines existing-record) fine-amount),
            violations-pending: (+ (get violations-pending existing-record) u1)
          })
        )
      (map-set violator-records
        { violator: violator }
        {
          total-violations: u1,
          total-fines: fine-amount,
          violations-paid: u0,
          violations-pending: u1,
          first-violation-date: stacks-block-height
        }
      )
    )
    
    ;; Update global counters
    (var-set violation-id-nonce new-violation-id)
    (var-set total-violations (+ (var-get total-violations) u1))
    
    (ok new-violation-id)
  )
)

(define-public (verify-violation (violation-id uint))
  (let
    (
      (violation-data (unwrap! (map-get? violations { violation-id: violation-id }) err-not-found))
      (caller tx-sender)
    )
    ;; Only contract owner or reporting authority can verify
    (asserts! 
      (or 
        (is-eq caller contract-owner)
        (is-eq caller (get reporting-authority violation-data))
      )
      err-unauthorized
    )
    ;; Must be in pending status
    (asserts! (is-eq (get status violation-data) status-pending) err-invalid-status)
    
    ;; Update violation status
    (map-set violations
      { violation-id: violation-id }
      (merge violation-data { status: status-verified })
    )
    
    ;; Update counter
    (var-set total-verified-violations (+ (var-get total-verified-violations) u1))
    
    (ok true)
  )
)

(define-public (file-appeal
  (violation-id uint)
  (reason (string-ascii 300))
  (supporting-evidence (string-ascii 64))
)
  (let
    (
      (violation-data (unwrap! (map-get? violations { violation-id: violation-id }) err-not-found))
      (new-appeal-id (+ (var-get appeal-id-nonce) u1))
      (caller tx-sender)
    )
    ;; Verify caller is the violator
    (asserts! (is-eq caller (get violator violation-data)) err-unauthorized)
    ;; Violation must be verified
    (asserts! (is-eq (get status violation-data) status-verified) err-invalid-status)
    ;; Check no existing appeal
    (asserts! 
      (is-none (map-get? violation-appeals { violation-id: violation-id }))
      err-already-exists
    )
    
    ;; Create appeal
    (map-set appeals
      { appeal-id: new-appeal-id }
      {
        violation-id: violation-id,
        appellant: caller,
        reason: reason,
        supporting-evidence: supporting-evidence,
        filed-at: stacks-block-height,
        reviewed-at: u0,
        reviewer: none,
        decision: u0,
        decision-notes: ""
      }
    )
    
    ;; Link appeal to violation
    (map-set violation-appeals
      { violation-id: violation-id }
      { appeal-id: new-appeal-id, has-appeal: true }
    )
    
    ;; Update violation status
    (map-set violations
      { violation-id: violation-id }
      (merge violation-data { status: status-appealed })
    )
    
    ;; Update nonce
    (var-set appeal-id-nonce new-appeal-id)
    
    (ok new-appeal-id)
  )
)

(define-public (review-appeal
  (appeal-id uint)
  (decision uint)
  (decision-notes (string-ascii 200))
)
  (let
    (
      (appeal-data (unwrap! (map-get? appeals { appeal-id: appeal-id }) err-not-found))
      (violation-id (get violation-id appeal-data))
      (violation-data (unwrap! (map-get? violations { violation-id: violation-id }) err-not-found))
      (caller tx-sender)
    )
    ;; Only contract owner can review
    (asserts! (is-eq caller contract-owner) err-owner-only)
    ;; Verify appeal hasn't been reviewed
    (asserts! (is-eq (get reviewed-at appeal-data) u0) err-appeal-closed)
    
    ;; Update appeal
    (map-set appeals
      { appeal-id: appeal-id }
      (merge appeal-data {
        reviewed-at: stacks-block-height,
        reviewer: (some caller),
        decision: decision,
        decision-notes: decision-notes
      })
    )
    
    ;; Update violation status based on decision
    (if (is-eq decision status-dismissed)
      (begin
        (map-set violations
          { violation-id: violation-id }
          (merge violation-data { status: status-dismissed })
        )
        (var-set total-dismissed-violations (+ (var-get total-dismissed-violations) u1))
      )
      (map-set violations
        { violation-id: violation-id }
        (merge violation-data { status: status-upheld })
      )
    )
    
    (ok true)
  )
)

(define-public (update-violation-status (violation-id uint) (new-status uint))
  (let
    (
      (violation-data (unwrap! (map-get? violations { violation-id: violation-id }) err-not-found))
    )
    ;; Only owner can update
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    ;; Validate status
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (map-set violations
      { violation-id: violation-id }
      (merge violation-data { status: new-status })
    )
    
    (ok true)
  )
)

;; title: violation-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

