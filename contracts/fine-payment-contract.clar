;; Fine Payment Smart Contract
;; Automates fine payments and updates violation records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-paid (err u202))
(define-constant err-invalid-payment (err u203))
(define-constant err-insufficient-amount (err u204))
(define-constant err-payment-failed (err u205))
(define-constant err-not-payable (err u206))
(define-constant err-invalid-violation (err u207))

;; Payment status constants
(define-constant payment-status-unpaid u1)
(define-constant payment-status-partial u2)
(define-constant payment-status-paid u3)
(define-constant payment-status-refunded u4)

;; Late fee configuration
(define-constant late-fee-rate u10) ;; 10% late fee
(define-constant grace-period-blocks u1000) ;; Grace period in blocks

;; Data Variables
(define-data-var payment-id-nonce uint u0)
(define-data-var total-collected uint u0)
(define-data-var total-refunded uint u0)
(define-data-var total-payments uint u0)
(define-data-var treasury-balance uint u0)

;; Data Maps
(define-map payments
  { payment-id: uint }
  {
    violation-id: uint,
    payer: principal,
    amount-due: uint,
    amount-paid: uint,
    late-fee: uint,
    total-amount: uint,
    payment-status: uint,
    paid-at: uint,
    payment-method: (string-ascii 20),
    receipt-hash: (string-ascii 64)
  }
)

(define-map violation-payments
  { violation-id: uint }
  {
    payment-id: uint,
    base-fine: uint,
    late-fee-applied: uint,
    total-due: uint,
    amount-paid: uint,
    is-settled: bool,
    due-date: uint
  }
)

(define-map payer-history
  { payer: principal }
  {
    total-payments: uint,
    total-paid: uint,
    payments-on-time: uint,
    payments-late: uint,
    first-payment-date: uint
  }
)

(define-map payment-receipts
  { payment-id: uint }
  {
    issued-at: uint,
    receipt-number: (string-ascii 30),
    verified: bool
  }
)

(define-map installment-plans
  { violation-id: uint }
  {
    total-installments: uint,
    paid-installments: uint,
    amount-per-installment: uint,
    next-due-date: uint,
    is-active: bool
  }
)

;; Private Functions
(define-private (calculate-late-fee (base-amount uint) (blocks-overdue uint))
  (if (> blocks-overdue grace-period-blocks)
    (/ (* base-amount late-fee-rate) u100)
    u0
  )
)

(define-private (is-payment-overdue (due-date uint))
  (> stacks-block-height (+ due-date grace-period-blocks))
)

;; Read-only Functions
(define-read-only (get-payment (payment-id uint))
  (map-get? payments { payment-id: payment-id })
)

(define-read-only (get-violation-payment (violation-id uint))
  (map-get? violation-payments { violation-id: violation-id })
)

(define-read-only (get-payer-history (payer principal))
  (map-get? payer-history { payer: payer })
)

(define-read-only (get-payment-receipt (payment-id uint))
  (map-get? payment-receipts { payment-id: payment-id })
)

(define-read-only (get-total-collected)
  (ok (var-get total-collected))
)

(define-read-only (get-treasury-balance)
  (ok (var-get treasury-balance))
)

(define-read-only (is-violation-paid (violation-id uint))
  (match (map-get? violation-payments { violation-id: violation-id })
    payment-data (ok (get is-settled payment-data))
    err-not-found
  )
)

(define-read-only (calculate-payment-due (violation-id uint))
  (match (map-get? violation-payments { violation-id: violation-id })
    payment-data
      (let
        (
          (base-fine (get base-fine payment-data))
          (due-date (get due-date payment-data))
          (blocks-overdue (if (> stacks-block-height due-date)
                            (- stacks-block-height due-date)
                            u0))
          (late-fee (calculate-late-fee base-fine blocks-overdue))
        )
        (ok {
          base-fine: base-fine,
          late-fee: late-fee,
          total-due: (+ base-fine late-fee)
        })
      )
    err-not-found
  )
)

;; Public Functions
(define-public (initialize-payment
  (violation-id uint)
  (fine-amount uint)
  (due-date uint)
)
  (begin
    ;; Check if payment already exists
    (asserts! 
      (is-none (map-get? violation-payments { violation-id: violation-id }))
      err-already-paid
    )
    
    ;; Create payment record
    (map-set violation-payments
      { violation-id: violation-id }
      {
        payment-id: u0,
        base-fine: fine-amount,
        late-fee-applied: u0,
        total-due: fine-amount,
        amount-paid: u0,
        is-settled: false,
        due-date: due-date
      }
    )
    
    (ok true)
  )
)

(define-public (process-payment
  (violation-id uint)
  (payment-amount uint)
  (payment-method (string-ascii 20))
)
  (let
    (
      (payment-data (unwrap! (map-get? violation-payments { violation-id: violation-id }) err-not-found))
      (new-payment-id (+ (var-get payment-id-nonce) u1))
      (caller tx-sender)
      (base-fine (get base-fine payment-data))
      (due-date (get due-date payment-data))
      (blocks-overdue (if (> stacks-block-height due-date)
                        (- stacks-block-height due-date)
                        u0))
      (late-fee (calculate-late-fee base-fine blocks-overdue))
      (total-due (+ base-fine late-fee))
    )
    ;; Verify payment not already settled
    (asserts! (not (get is-settled payment-data)) err-already-paid)
    ;; Verify payment amount is sufficient
    (asserts! (>= payment-amount total-due) err-insufficient-amount)
    
    ;; Create payment record
    (map-set payments
      { payment-id: new-payment-id }
      {
        violation-id: violation-id,
        payer: caller,
        amount-due: base-fine,
        amount-paid: payment-amount,
        late-fee: late-fee,
        total-amount: total-due,
        payment-status: payment-status-paid,
        paid-at: stacks-block-height,
        payment-method: payment-method,
        receipt-hash: "payment-receipt-hash"
      }
    )
    
    ;; Update violation payment record
    (map-set violation-payments
      { violation-id: violation-id }
      (merge payment-data {
        payment-id: new-payment-id,
        late-fee-applied: late-fee,
        total-due: total-due,
        amount-paid: payment-amount,
        is-settled: true
      })
    )
    
    ;; Create receipt
    (map-set payment-receipts
      { payment-id: new-payment-id }
      {
        issued-at: stacks-block-height,
        receipt-number: "RCP-PAYMENT",
        verified: true
      }
    )
    
    ;; Update payer history
    (match (map-get? payer-history { payer: caller })
      existing-history
        (map-set payer-history
          { payer: caller }
          (merge existing-history {
            total-payments: (+ (get total-payments existing-history) u1),
            total-paid: (+ (get total-paid existing-history) payment-amount),
            payments-on-time: (if (is-eq late-fee u0)
                                (+ (get payments-on-time existing-history) u1)
                                (get payments-on-time existing-history)),
            payments-late: (if (> late-fee u0)
                             (+ (get payments-late existing-history) u1)
                             (get payments-late existing-history))
          })
        )
      (map-set payer-history
        { payer: caller }
        {
          total-payments: u1,
          total-paid: payment-amount,
          payments-on-time: (if (is-eq late-fee u0) u1 u0),
          payments-late: (if (> late-fee u0) u1 u0),
          first-payment-date: stacks-block-height
        }
      )
    )
    
    ;; Update global stats
    (var-set payment-id-nonce new-payment-id)
    (var-set total-collected (+ (var-get total-collected) payment-amount))
    (var-set total-payments (+ (var-get total-payments) u1))
    (var-set treasury-balance (+ (var-get treasury-balance) payment-amount))
    
    (ok {
      payment-id: new-payment-id,
      amount-paid: payment-amount,
      late-fee: late-fee,
      total: total-due
    })
  )
)

(define-public (process-partial-payment
  (violation-id uint)
  (payment-amount uint)
  (payment-method (string-ascii 20))
)
  (let
    (
      (payment-data (unwrap! (map-get? violation-payments { violation-id: violation-id }) err-not-found))
      (new-payment-id (+ (var-get payment-id-nonce) u1))
      (caller tx-sender)
      (current-paid (get amount-paid payment-data))
      (total-due (get total-due payment-data))
      (new-total-paid (+ current-paid payment-amount))
      (receipt-hash "partial-payment-hash")
    )
    ;; Verify payment not already settled
    (asserts! (not (get is-settled payment-data)) err-already-paid)
    ;; Verify partial payment is less than total due
    (asserts! (< payment-amount total-due) err-invalid-payment)
    
    ;; Create partial payment record
    (map-set payments
      { payment-id: new-payment-id }
      {
        violation-id: violation-id,
        payer: caller,
        amount-due: total-due,
        amount-paid: payment-amount,
        late-fee: (get late-fee-applied payment-data),
        total-amount: total-due,
        payment-status: payment-status-partial,
        paid-at: stacks-block-height,
        payment-method: payment-method,
        receipt-hash: receipt-hash
      }
    )
    
    ;; Update violation payment
    (map-set violation-payments
      { violation-id: violation-id }
      (merge payment-data {
        amount-paid: new-total-paid,
        is-settled: (>= new-total-paid total-due)
      })
    )
    
    ;; Update global stats
    (var-set payment-id-nonce new-payment-id)
    (var-set total-collected (+ (var-get total-collected) payment-amount))
    (var-set treasury-balance (+ (var-get treasury-balance) payment-amount))
    
    (ok new-payment-id)
  )
)

(define-public (issue-refund (payment-id uint) (refund-amount uint))
  (let
    (
      (payment-data (unwrap! (map-get? payments { payment-id: payment-id }) err-not-found))
    )
    ;; Only owner can issue refunds
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    ;; Verify payment is paid
    (asserts! (is-eq (get payment-status payment-data) payment-status-paid) err-invalid-payment)
    ;; Verify refund amount doesn't exceed payment
    (asserts! (<= refund-amount (get amount-paid payment-data)) err-invalid-payment)
    
    ;; Update payment status
    (map-set payments
      { payment-id: payment-id }
      (merge payment-data { payment-status: payment-status-refunded })
    )
    
    ;; Update global stats
    (var-set total-refunded (+ (var-get total-refunded) refund-amount))
    (var-set treasury-balance (- (var-get treasury-balance) refund-amount))
    
    (ok true)
  )
)

(define-public (withdraw-to-treasury (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get treasury-balance)) err-insufficient-amount)
    
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    
    (ok true)
  )
)

(define-public (create-installment-plan
  (violation-id uint)
  (num-installments uint)
)
  (let
    (
      (payment-data (unwrap! (map-get? violation-payments { violation-id: violation-id }) err-not-found))
      (total-due (get total-due payment-data))
      (installment-amount (/ total-due num-installments))
    )
    ;; Verify not already settled
    (asserts! (not (get is-settled payment-data)) err-already-paid)
    
    (map-set installment-plans
      { violation-id: violation-id }
      {
        total-installments: num-installments,
        paid-installments: u0,
        amount-per-installment: installment-amount,
        next-due-date: (+ stacks-block-height u100),
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; title: fine-payment-contract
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

