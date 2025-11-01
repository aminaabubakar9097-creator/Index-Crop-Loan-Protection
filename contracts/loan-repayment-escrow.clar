;; title: loan-repayment-escrow
;; version: 1.0.0
;; summary: Minimal, rules-based loan escrow with reporter-triggered lender payout.
;; description: Borrowers lock STX; authorized reporters set trigger state; funds flow to lender on trigger
;;              or back to borrower at/after maturity if untriggered. No traits. No cross-contract calls.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants and errors
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NOT-ADMIN u200)
(define-constant ERR-NOT-REPORTER u201)
(define-constant ERR-LOAN-EXISTS u202)
(define-constant ERR-LOAN-NOT-FOUND u203)
(define-constant ERR-LOAN-CLOSED u204)
(define-constant ERR-NOT-BORROWER u205)
(define-constant ERR-NOT-LENDER u206)
(define-constant ERR-NOT-MATURE u207)
(define-constant ERR-ALREADY-TRIGGERED u208)
(define-constant ERR-NOT-TRIGGERED u209)
(define-constant ERR-NONZERO-FUNDS u210)
(define-constant ERR-TRANSFER-FAILED u211)

(define-constant ZERO u0)
(define-constant ONE  u1)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Admin and roles
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-data-var admin principal 'SP000000000000000000002Q6VF78)
(define-data-var inited bool false)

(define-public (init)
  (begin (try! (if (is-eq (var-get inited) false) (ok true) (err ERR-NOT-ADMIN)))
         (var-set admin tx-sender)
         (var-set inited true)
         (ok (var-get admin))))

(define-map reporters
  { who: principal }
  { active: bool })

(define-read-only (get-admin)
  (ok (var-get admin)))

(define-private (is-admin (p principal))
  (is-eq p (var-get admin)))

(define-private (assert-admin)
  (if (is-admin tx-sender) (ok true) (err ERR-NOT-ADMIN)))

(define-read-only (is-reporter (p principal))
  (default-to false (get active (map-get? reporters { who: p }))))

(define-private (assert-reporter)
  (if (is-reporter tx-sender) (ok true) (err ERR-NOT-REPORTER)))

(define-public (set-admin (new-admin principal))
  (if (is-admin tx-sender)
      (begin (var-set admin new-admin) (ok new-admin))
      (err ERR-NOT-ADMIN)))

(define-public (add-reporter (p principal))
  (if (is-admin tx-sender)
      (begin (map-set reporters { who: p } { active: true }) (ok true))
      (err ERR-NOT-ADMIN)))

(define-public (remove-reporter (p principal))
  (if (is-admin tx-sender)
      (begin (map-set reporters { who: p } { active: false }) (ok true))
      (err ERR-NOT-ADMIN)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Loan storage
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-map loans
  { id: uint }
  {
    borrower: principal,
    lender: principal,
    principal: uint,
    funded: uint,
    maturity: uint,
    threshold: uint,
    triggered: bool,
    closed: bool,
    observed: (optional uint)
  })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Utilities
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (contract-principal)
  (ok (as-contract tx-sender)))

(define-read-only (get-loan (id uint))
  (ok (map-get? loans { id: id })))

(define-private (ensure-loan-open (id uint))
  (match (map-get? loans { id: id })
    l (if (get closed l) (err ERR-LOAN-CLOSED) (ok l))
    (err ERR-LOAN-NOT-FOUND)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public entrypoints
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (open-loan (id uint) (lender principal) (principal-amount uint) (maturity-height uint) (trigger-threshold uint))
  (if (is-some (map-get? loans { id: id }))
      (err ERR-LOAN-EXISTS)
      (let ((c (unwrap! (contract-principal) (err ERR-TRANSFER-FAILED))))
        (map-set loans { id: id }
          {
            borrower: tx-sender,
            lender: lender,
            principal: principal-amount,
            funded: ZERO,
            maturity: maturity-height,
            threshold: trigger-threshold,
            triggered: false,
            closed: false,
            observed: none
          })
        (match (stx-transfer? principal-amount tx-sender c)
          okv (begin
                (map-set loans { id: id }
                  {
                    borrower: tx-sender,
                    lender: lender,
                    principal: principal-amount,
                    funded: principal-amount,
                    maturity: maturity-height,
                    threshold: trigger-threshold,
                    triggered: false,
                    closed: false,
                    observed: none
                  })
                (ok id))
          errv (begin
                (map-delete loans { id: id })
                (err ERR-TRANSFER-FAILED))))))

(define-public (top-up (id uint) (amount uint))
  (match (ensure-loan-open id)
    loan (let ((c (as-contract tx-sender)))
           (match (stx-transfer? amount tx-sender c)
             okv (begin
                   (map-set loans { id: id }
                     {
                       borrower: (get borrower loan),
                       lender: (get lender loan),
                       principal: (get principal loan),
                       funded: (+ (get funded loan) amount),
                       maturity: (get maturity loan),
                       threshold: (get threshold loan),
                       triggered: (get triggered loan),
                       closed: false,
                       observed: (get observed loan)
                     })
                   (ok (+ (get funded loan) amount)))
             errv (err ERR-TRANSFER-FAILED)))
    errv (err ERR-LOAN-NOT-FOUND)))

(define-public (close-unfunded (id uint))
  (match (ensure-loan-open id)
    loan (if (and (is-eq tx-sender (get borrower loan)) (is-eq (get funded loan) ZERO))
             (begin
               (map-set loans { id: id }
                 {
                   borrower: (get borrower loan),
                   lender: (get lender loan),
                   principal: (get principal loan),
                   funded: ZERO,
                   maturity: (get maturity loan),
                   threshold: (get threshold loan),
                   triggered: (get triggered loan),
                   closed: true,
                   observed: (get observed loan)
                 })
               (ok true))
             (err (if (not (is-eq tx-sender (get borrower loan))) ERR-NOT-BORROWER ERR-NONZERO-FUNDS)))
    errv (err ERR-LOAN-NOT-FOUND)))

(define-public (mark-triggered (id uint) (observed uint))
  (match (ensure-loan-open id)
    loan (if (and (is-reporter tx-sender) (not (get triggered loan)))
             (begin
               (map-set loans { id: id }
                 {
                   borrower: (get borrower loan),
                   lender: (get lender loan),
                   principal: (get principal loan),
                   funded: (get funded loan),
                   maturity: (get maturity loan),
                   threshold: (get threshold loan),
                   triggered: true,
                   closed: false,
                   observed: (some observed)
                 })
               (ok true))
             (err (if (not (is-reporter tx-sender)) ERR-NOT-REPORTER ERR-ALREADY-TRIGGERED)))
    errv (err ERR-LOAN-NOT-FOUND)))

(define-public (claim-lender (id uint))
  (match (ensure-loan-open id)
    loan (let ((c (as-contract tx-sender)))
           (if (and (get triggered loan) (is-eq tx-sender (get lender loan)))
               (match (stx-transfer? (get funded loan) c (get lender loan))
                 okv (begin
                       (map-set loans { id: id }
                         {
                           borrower: (get borrower loan),
                           lender: (get lender loan),
                           principal: (get principal loan),
                           funded: ZERO,
                           maturity: (get maturity loan),
                           threshold: (get threshold loan),
                           triggered: true,
                           closed: true,
                           observed: (get observed loan)
                         })
                       (ok (get funded loan)))
                 errv (err ERR-TRANSFER-FAILED))
               (err (if (not (get triggered loan)) ERR-NOT-TRIGGERED ERR-NOT-LENDER))))
    errv (err ERR-LOAN-NOT-FOUND)))

(define-public (reclaim-borrower (id uint) (current-height uint))
  (match (ensure-loan-open id)
    loan (let ((c (as-contract tx-sender)))
           (if (and (not (get triggered loan)) (>= current-height (get maturity loan)) (is-eq tx-sender (get borrower loan)))
               (match (stx-transfer? (get funded loan) c (get borrower loan))
                 okv (begin
                       (map-set loans { id: id }
                         {
                           borrower: (get borrower loan),
                           lender: (get lender loan),
                           principal: (get principal loan),
                           funded: ZERO,
                           maturity: (get maturity loan),
                           threshold: (get threshold loan),
                           triggered: false,
                           closed: true,
                           observed: (get observed loan)
                         })
                       (ok (get funded loan)))
                 errv (err ERR-TRANSFER-FAILED))
               (err (if (get triggered loan)
                        ERR-ALREADY-TRIGGERED
                        (if (< current-height (get maturity loan)) ERR-NOT-MATURE ERR-NOT-BORROWER)))))
    errv (err ERR-LOAN-NOT-FOUND)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (is-open (id uint))
  (match (map-get? loans { id: id })
    l (ok (not (get closed l)))
    (ok false)))

(define-read-only (is-triggered (id uint))
  (match (map-get? loans { id: id })
    l (ok (get triggered l))
    (ok false)))

(define-read-only (get-funded (id uint))
  (match (map-get? loans { id: id })
    l (ok (get funded l))
    (ok ZERO)))

(define-read-only (get-threshold (id uint))
  (match (map-get? loans { id: id })
    l (ok (get threshold l))
    (ok ZERO)))

(define-read-only (get-observed (id uint))
  (match (map-get? loans { id: id })
    l (ok (get observed l))
    (ok none)))

;; no traits, no cross-contract calls
