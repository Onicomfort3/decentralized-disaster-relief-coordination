;; Emergency Resource Allocation Contract
;; Manages disaster tracking, fund allocation, and resource distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-invalid-severity (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-already-distributed (err u106))
(define-constant err-not-verified (err u107))

;; Severity levels for disasters
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-major u3)
(define-constant severity-critical u4)
(define-constant severity-catastrophic u5)

;; Resource types
(define-constant resource-medical u1)
(define-constant resource-food u2)
(define-constant resource-shelter u3)
(define-constant resource-water u4)
(define-constant resource-transport u5)

;; Data Variables
(define-data-var disaster-counter uint u0)
(define-data-var donation-counter uint u0)
(define-data-var allocation-counter uint u0)
(define-data-var total-funds-raised uint u0)
(define-data-var total-funds-distributed uint u0)

;; Data Maps

;; Disaster tracking: disaster-id -> disaster details
(define-map disasters
  uint
  {
    location: (string-ascii 100),
    severity: uint,
    affected-population: uint,
    verified: bool,
    verification-sources: uint,
    timestamp: uint,
    funds-allocated: uint,
    status: (string-ascii 20)
  }
)

;; Donation tracking: donation-id -> donation details
(define-map donations
  uint
  {
    donor: principal,
    amount: uint,
    disaster-id: uint,
    resource-type: uint,
    timestamp: uint,
    distributed: bool
  }
)

;; Resource allocation: allocation-id -> allocation details
(define-map resource-allocations
  uint
  {
    disaster-id: uint,
    resource-type: uint,
    quantity: uint,
    supplier: principal,
    transport-provider: (optional principal),
    status: (string-ascii 20),
    timestamp: uint
  }
)

;; Authorized verifiers who can verify disaster reports
(define-map authorized-verifiers principal bool)

;; Disaster verification tracking
(define-map disaster-verifications
  { disaster-id: uint, verifier: principal }
  { verified: bool, timestamp: uint }
)

;; Distribution network tracking
(define-map distribution-partners
  principal
  {
    name: (string-ascii 50),
    location: (string-ascii 100),
    capacity: uint,
    active: bool
  }
)

;; Public Functions

;; Register a new disaster
(define-public (register-disaster (location (string-ascii 100)) (severity uint) (affected-population uint))
  (let
    (
      (disaster-id (+ (var-get disaster-counter) u1))
    )
    (asserts! (and (>= severity severity-minor) (<= severity severity-catastrophic)) err-invalid-severity)
    (map-set disasters disaster-id {
      location: location,
      severity: severity,
      affected-population: affected-population,
      verified: false,
      verification-sources: u0,
      timestamp: stacks-block-height,
      funds-allocated: u0,
      status: "pending"
    })
    (var-set disaster-counter disaster-id)
    (ok disaster-id)
  )
)

;; Authorize a verifier
(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers verifier true))
  )
)

;; Verify a disaster report
(define-public (verify-disaster (disaster-id uint))
  (let
    (
      (disaster (unwrap! (map-get? disasters disaster-id) err-not-found))
      (verifier tx-sender)
      (is-authorized (default-to false (map-get? authorized-verifiers verifier)))
    )
    (asserts! is-authorized err-unauthorized)
    (asserts! (is-none (map-get? disaster-verifications { disaster-id: disaster-id, verifier: verifier })) err-already-exists)
    
    (map-set disaster-verifications
      { disaster-id: disaster-id, verifier: verifier }
      { verified: true, timestamp: stacks-block-height }
    )
    
    (let
      (
        (new-verification-count (+ (get verification-sources disaster) u1))
        (is-verified (>= new-verification-count u3))
      )
      (map-set disasters disaster-id
        (merge disaster {
          verification-sources: new-verification-count,
          verified: is-verified,
          status: (if is-verified "verified" "pending")
        })
      )
      (ok is-verified)
    )
  )
)

;; Make a donation
(define-public (donate (disaster-id uint) (resource-type uint) (amount uint))
  (let
    (
      (donation-id (+ (var-get donation-counter) u1))
      (disaster (unwrap! (map-get? disasters disaster-id) err-not-found))
    )
    (asserts! (and (>= resource-type resource-medical) (<= resource-type resource-transport)) err-invalid-severity)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set donations donation-id {
      donor: tx-sender,
      amount: amount,
      disaster-id: disaster-id,
      resource-type: resource-type,
      timestamp: stacks-block-height,
      distributed: false
    })
    
    (var-set donation-counter donation-id)
    (var-set total-funds-raised (+ (var-get total-funds-raised) amount))
    
    ;; Update disaster funds allocated
    (map-set disasters disaster-id
      (merge disaster { funds-allocated: (+ (get funds-allocated disaster) amount) })
    )
    
    (ok donation-id)
  )
)

;; Allocate resources to a disaster
(define-public (allocate-resources (disaster-id uint) (resource-type uint) (quantity uint) (supplier principal))
  (let
    (
      (allocation-id (+ (var-get allocation-counter) u1))
      (disaster (unwrap! (map-get? disasters disaster-id) err-not-found))
    )
    (asserts! (get verified disaster) err-not-verified)
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set resource-allocations allocation-id {
      disaster-id: disaster-id,
      resource-type: resource-type,
      quantity: quantity,
      supplier: supplier,
      transport-provider: none,
      status: "allocated",
      timestamp: stacks-block-height
    })
    
    (var-set allocation-counter allocation-id)
    (ok allocation-id)
  )
)

;; Assign transport provider to allocation
(define-public (assign-transport (allocation-id uint) (transport-provider principal))
  (let
    (
      (allocation (unwrap! (map-get? resource-allocations allocation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set resource-allocations allocation-id
      (merge allocation {
        transport-provider: (some transport-provider),
        status: "in-transit"
      })
    ))
  )
)

;; Mark resources as distributed
(define-public (mark-distributed (allocation-id uint))
  (let
    (
      (allocation (unwrap! (map-get? resource-allocations allocation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-eq (get status allocation) "distributed")) err-already-distributed)
    
    (ok (map-set resource-allocations allocation-id
      (merge allocation { status: "distributed" })
    ))
  )
)

;; Register distribution partner
(define-public (register-distribution-partner (partner principal) (name (string-ascii 50)) (location (string-ascii 100)) (capacity uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set distribution-partners partner {
      name: name,
      location: location,
      capacity: capacity,
      active: true
    }))
  )
)

;; Release funds for emergency
(define-public (release-emergency-funds (disaster-id uint) (recipient principal) (amount uint))
  (let
    (
      (disaster (unwrap! (map-get? disasters disaster-id) err-not-found))
    )
    (asserts! (get verified disaster) err-not-verified)
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (get funds-allocated disaster)) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set total-funds-distributed (+ (var-get total-funds-distributed) amount))
    (ok true)
  )
)

;; Read-Only Functions

;; Get disaster details
(define-read-only (get-disaster (disaster-id uint))
  (ok (unwrap! (map-get? disasters disaster-id) err-not-found))
)

;; Get donation details
(define-read-only (get-donation (donation-id uint))
  (ok (unwrap! (map-get? donations donation-id) err-not-found))
)

;; Get allocation details
(define-read-only (get-allocation (allocation-id uint))
  (ok (unwrap! (map-get? resource-allocations allocation-id) err-not-found))
)

;; Check if verifier is authorized
(define-read-only (is-verifier-authorized (verifier principal))
  (ok (default-to false (map-get? authorized-verifiers verifier)))
)

;; Get total funds raised
(define-read-only (get-total-funds-raised)
  (ok (var-get total-funds-raised))
)

;; Get total funds distributed
(define-read-only (get-total-funds-distributed)
  (ok (var-get total-funds-distributed))
)

;; Get disaster counter
(define-read-only (get-disaster-count)
  (ok (var-get disaster-counter))
)

;; Get donation counter
(define-read-only (get-donation-count)
  (ok (var-get donation-counter))
)

;; Get allocation counter
(define-read-only (get-allocation-count)
  (ok (var-get allocation-counter))
)

;; Get distribution partner info
(define-read-only (get-distribution-partner (partner principal))
  (ok (unwrap! (map-get? distribution-partners partner) err-not-found))
)

