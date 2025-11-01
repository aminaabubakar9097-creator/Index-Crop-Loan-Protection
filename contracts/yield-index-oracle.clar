;; title: yield-index-oracle
;; version: 1.0.0
;; summary: Registry of crop yield estimates by (region, season) with role-gated submissions.
;; description: A simple on-chain oracle storing yield estimates keyed by region (ascii string) and season (uint).
;;              Provides aggregation helpers (count/mean/min/max/latest). No traits. No cross-contract calls.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants and data definitions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NOT-ADMIN u100)
(define-constant ERR-NOT-REPORTER u101)
(define-constant ERR-INVALID-INDEX u102)
(define-constant ERR-NO-DATA u103)

(define-constant MAX-REGION-LEN u64)
(define-constant ZERO u0)
(define-constant ONE u1)

;; Admin is set via one-time initializer to the transaction sender
(define-data-var admin principal 'SP000000000000000000002Q6VF78)
(define-data-var inited bool false)

;; Authorized reporters gate submissions
(define-map reporters
  { who: principal }
  { active: bool })

;; Per (region, season) stats and next index
(define-map est-index
  { region: (string-ascii 64), season: uint }
  { count: uint, total: uint, min: (optional uint), max: (optional uint) })

;; Individual estimates by monotonic index starting from 1
(define-map estimates
  { region: (string-ascii 64), season: uint, idx: uint }
  { reporter: principal, value: uint, meta: (optional (buff 32)) })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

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

(define-read-only (get-key (region (string-ascii 64)) (season uint))
  (ok { region: region, season: season }))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Admin controls
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (init)
  (begin
    (try! (if (is-eq (var-get inited) false) (ok true) (err ERR-NOT-ADMIN)))
    (var-set admin tx-sender)
    (var-set inited true)
    (ok (var-get admin))))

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
;; Submissions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (submit-estimate
    (region (string-ascii 64))
    (season uint)
    (value uint)
    (meta (optional (buff 32))))
  (if (is-reporter tx-sender)
      (let
      (
        (key { region: region, season: season })
        (current (map-get? est-index { region: region, season: season }))
        (count (default-to ZERO (get count current)))
        (next-idx (+ count ONE))
        (total (default-to ZERO (get total current)))
        (old-min (get min (default-to { count: ZERO, total: ZERO, min: none, max: none } current)))
        (old-max (get max (default-to { count: ZERO, total: ZERO, min: none, max: none } current)))
        (new-total (+ total value))
        (new-min (match old-min
                    val (some (if (< value val) value val))
                    (some value)))
        (new-max (match old-max
                    val (some (if (> value val) value val))
                    (some value)))
      )
      (begin
        (map-set estimates { region: region, season: season, idx: next-idx }
                 { reporter: tx-sender, value: value, meta: meta })
        (map-set est-index key
                 { count: next-idx, total: new-total, min: new-min, max: new-max })
        (ok next-idx)))
      (err ERR-NOT-REPORTER)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only queries
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-count (region (string-ascii 64)) (season uint))
  (ok (default-to ZERO (get count (map-get? est-index { region: region, season: season })))))

(define-read-only (get-total (region (string-ascii 64)) (season uint))
  (ok (default-to ZERO (get total (map-get? est-index { region: region, season: season })))))

(define-read-only (get-min (region (string-ascii 64)) (season uint))
  (ok (get min (default-to { count: ZERO, total: ZERO, min: none, max: none }
                           (map-get? est-index { region: region, season: season })))))

(define-read-only (get-max (region (string-ascii 64)) (season uint))
  (ok (get max (default-to { count: ZERO, total: ZERO, min: none, max: none }
                           (map-get? est-index { region: region, season: season })))))

(define-read-only (get-mean (region (string-ascii 64)) (season uint))
  (let
    (
      (entry (map-get? est-index { region: region, season: season }))
    )
    (match entry
      some-entry
        (let ((c (get count some-entry)) (t (get total some-entry)))
          (if (> c ZERO)
              (ok (some (/ t c)))
              (ok none)))
      (ok none))))

(define-read-only (get-latest (region (string-ascii 64)) (season uint))
  (let
    (
      (c (default-to ZERO (get count (map-get? est-index { region: region, season: season }))))
    )
    (if (> c ZERO)
        (let ((rec (map-get? estimates { region: region, season: season, idx: c })))
          (match rec r (ok (some (get value r))) (ok none)))
        (ok none))))

(define-read-only (get-estimate-at (region (string-ascii 64)) (season uint) (idx uint))
  (ok (match (map-get? estimates { region: region, season: season, idx: idx })
        r (some (get value r))
        none)))

(define-read-only (get-estimate-record (region (string-ascii 64)) (season uint) (idx uint))
  (ok (map-get? estimates { region: region, season: season, idx: idx })))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Misc utilities
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (is-region-known (region (string-ascii 64)) (season uint))
  (ok (> (default-to ZERO (get count (map-get? est-index { region: region, season: season }))) ZERO)))

(define-public (reset-stats (region (string-ascii 64)) (season uint))
  (if (is-admin tx-sender)
      (begin
        (map-set est-index { region: region, season: season }
                 { count: ZERO, total: ZERO, min: none, max: none })
        (ok true))
      (err ERR-NOT-ADMIN)))

;; no traits, no cross-contract calls
