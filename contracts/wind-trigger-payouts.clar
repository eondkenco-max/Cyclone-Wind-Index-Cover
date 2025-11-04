;; Wind Trigger Payouts Contract
;; Automatic payouts when modeled gusts exceed thresholds
;;
;; This contract manages parametric insurance policies, monitoring wind speed
;; indices against policy triggers and executing automatic payouts when
;; conditions are met.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-invalid-data (err u402))
(define-constant err-already-exists (err u403))
(define-constant err-unauthorized (err u404))
(define-constant err-insufficient-funds (err u405))
(define-constant err-policy-inactive (err u406))
(define-constant err-claim-exists (err u407))
(define-constant err-below-threshold (err u408))

;; Policy status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-EXPIRED u2)
(define-constant STATUS-CLAIMED u3)
(define-constant STATUS-CANCELLED u4)

;; Payout tier constants (percentage of coverage * 100)
(define-constant TIER-1-PAYOUT u2500)  ;; 25% payout
(define-constant TIER-2-PAYOUT u5000)  ;; 50% payout
(define-constant TIER-3-PAYOUT u7500)  ;; 75% payout
(define-constant TIER-4-PAYOUT u10000) ;; 100% payout

;; Data Variables
(define-data-var payout-admin principal contract-owner)
(define-data-var total-policies uint u0)
(define-data-var total-claims uint u0)
(define-data-var total-payouts uint u0)
(define-data-var policy-vault uint u0)
(define-data-var authorized-adjusters (list 10 principal) (list contract-owner))

;; Data Maps

;; Insurance policy records
(define-map insurance-policies
  { policy-id: (string-ascii 32) }
  {
    policy-holder: principal,
    site-id: (string-ascii 32),
    coverage-amount: uint,       ;; STX microunits
    premium-paid: uint,          ;; STX microunits
    deductible: uint,            ;; Wind speed threshold (knots)
    trigger-tier-1: uint,        ;; Wind speed for 25% payout
    trigger-tier-2: uint,        ;; Wind speed for 50% payout
    trigger-tier-3: uint,        ;; Wind speed for 75% payout
    trigger-tier-4: uint,        ;; Wind speed for 100% payout
    policy-start: uint,          ;; Block height or timestamp
    policy-end: uint,            ;; Block height or timestamp
    status: uint,
    region-id: (string-ascii 32)
  }
)

;; Claims tracking
(define-map claims
  { claim-id: (string-ascii 32) }
  {
    policy-id: (string-ascii 32),
    storm-id: (string-ascii 32),
    measured-wind: uint,
    trigger-tier: uint,
    payout-percentage: uint,
    payout-amount: uint,
    claim-date: uint,
    paid: bool,
    adjuster: principal
  }
)

;; Policy premium pool tracking
(define-map policy-funds
  { policy-id: (string-ascii 32) }
  {
    reserved-funds: uint,
    available-funds: uint
  }
)

;; Policyholder account
(define-map policyholder-accounts
  { holder: principal }
  {
    total-policies: uint,
    active-policies: uint,
    total-claims: uint,
    total-payouts-received: uint
  }
)

;; Storm impact tracking
(define-map storm-impacts
  { storm-id: (string-ascii 32) }
  {
    total-affected-policies: uint,
    total-claims: uint,
    total-payouts: uint,
    first-claim-date: uint
  }
)

;; Read-only functions

(define-read-only (get-policy (policy-id (string-ascii 32)))
  (map-get? insurance-policies { policy-id: policy-id })
)

(define-read-only (get-claim (claim-id (string-ascii 32)))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-policy-funds (policy-id (string-ascii 32)))
  (map-get? policy-funds { policy-id: policy-id })
)

(define-read-only (get-policyholder-account (holder principal))
  (map-get? policyholder-accounts { holder: holder })
)

(define-read-only (get-storm-impact (storm-id (string-ascii 32)))
  (map-get? storm-impacts { storm-id: storm-id })
)

(define-read-only (get-total-policies)
  (var-get total-policies)
)

(define-read-only (get-total-claims)
  (var-get total-claims)
)

(define-read-only (get-total-payouts)
  (var-get total-payouts)
)

(define-read-only (get-policy-vault-balance)
  (var-get policy-vault)
)

(define-read-only (is-authorized-adjuster (adjuster principal))
  (is-some (index-of (var-get authorized-adjusters) adjuster))
)

;; Calculate payout tier based on wind speed
(define-read-only (calculate-payout-tier
  (measured-wind uint)
  (tier-1 uint)
  (tier-2 uint)
  (tier-3 uint)
  (tier-4 uint)
)
  (if (>= measured-wind tier-4)
    { tier: u4, percentage: TIER-4-PAYOUT }
    (if (>= measured-wind tier-3)
      { tier: u3, percentage: TIER-3-PAYOUT }
      (if (>= measured-wind tier-2)
        { tier: u2, percentage: TIER-2-PAYOUT }
        (if (>= measured-wind tier-1)
          { tier: u1, percentage: TIER-1-PAYOUT }
          { tier: u0, percentage: u0 }
        )
      )
    )
  )
)

;; Calculate payout amount
(define-read-only (calculate-payout-amount (coverage-amount uint) (payout-percentage uint))
  (/ (* coverage-amount payout-percentage) u10000)
)

;; Check if policy is active at given time
(define-read-only (is-policy-active (policy-id (string-ascii 32)) (current-time uint))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy
    (and
      (is-eq (get status policy) STATUS-ACTIVE)
      (>= current-time (get policy-start policy))
      (<= current-time (get policy-end policy))
    )
    false
  )
)

;; Public functions

(define-public (create-policy
  (policy-id (string-ascii 32))
  (site-id (string-ascii 32))
  (coverage-amount uint)
  (premium uint)
  (trigger-tier-1 uint)
  (trigger-tier-2 uint)
  (trigger-tier-3 uint)
  (trigger-tier-4 uint)
  (policy-start uint)
  (policy-end uint)
  (region-id (string-ascii 32))
)
  (begin
    (asserts! (is-none (map-get? insurance-policies { policy-id: policy-id })) err-already-exists)
    (asserts! (> coverage-amount u0) err-invalid-data)
    (asserts! (> premium u0) err-invalid-data)
    (asserts! (< policy-start policy-end) err-invalid-data)
    ;; Validate trigger tiers are in ascending order
    (asserts! (and (< trigger-tier-1 trigger-tier-2) 
                   (< trigger-tier-2 trigger-tier-3)
                   (< trigger-tier-3 trigger-tier-4)) 
              err-invalid-data)
    
    ;; Transfer premium from policyholder
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    ;; Create policy
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policy-holder: tx-sender,
        site-id: site-id,
        coverage-amount: coverage-amount,
        premium-paid: premium,
        deductible: trigger-tier-1,
        trigger-tier-1: trigger-tier-1,
        trigger-tier-2: trigger-tier-2,
        trigger-tier-3: trigger-tier-3,
        trigger-tier-4: trigger-tier-4,
        policy-start: policy-start,
        policy-end: policy-end,
        status: STATUS-ACTIVE,
        region-id: region-id
      }
    )
    
    ;; Set policy funds
    (map-set policy-funds
      { policy-id: policy-id }
      {
        reserved-funds: coverage-amount,
        available-funds: premium
      }
    )
    
    ;; Update vault balance
    (var-set policy-vault (+ (var-get policy-vault) premium))
    
    ;; Update policyholder account
    (match (map-get? policyholder-accounts { holder: tx-sender })
      account
      (map-set policyholder-accounts
        { holder: tx-sender }
        {
          total-policies: (+ (get total-policies account) u1),
          active-policies: (+ (get active-policies account) u1),
          total-claims: (get total-claims account),
          total-payouts-received: (get total-payouts-received account)
        }
      )
      (map-set policyholder-accounts
        { holder: tx-sender }
        {
          total-policies: u1,
          active-policies: u1,
          total-claims: u0,
          total-payouts-received: u0
        }
      )
    )
    
    (var-set total-policies (+ (var-get total-policies) u1))
    (ok true)
  )
)

(define-public (file-claim
  (claim-id (string-ascii 32))
  (policy-id (string-ascii 32))
  (storm-id (string-ascii 32))
  (measured-wind uint)
  (claim-date uint)
)
  (let
    (
      (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-not-found))
      (payout-calc (calculate-payout-tier 
                     measured-wind
                     (get trigger-tier-1 policy)
                     (get trigger-tier-2 policy)
                     (get trigger-tier-3 policy)
                     (get trigger-tier-4 policy)))
      (tier (get tier payout-calc))
      (percentage (get percentage payout-calc))
      (payout-amt (calculate-payout-amount (get coverage-amount policy) percentage))
    )
    (asserts! (is-authorized-adjuster tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? claims { claim-id: claim-id })) err-claim-exists)
    (asserts! (is-eq (get status policy) STATUS-ACTIVE) err-policy-inactive)
    (asserts! (>= measured-wind (get deductible policy)) err-below-threshold)
    (asserts! (> tier u0) err-below-threshold)
    
    ;; Create claim record
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        storm-id: storm-id,
        measured-wind: measured-wind,
        trigger-tier: tier,
        payout-percentage: percentage,
        payout-amount: payout-amt,
        claim-date: claim-date,
        paid: false,
        adjuster: tx-sender
      }
    )
    
    ;; Update storm impacts
    (match (map-get? storm-impacts { storm-id: storm-id })
      impact
      (map-set storm-impacts
        { storm-id: storm-id }
        {
          total-affected-policies: (+ (get total-affected-policies impact) u1),
          total-claims: (+ (get total-claims impact) u1),
          total-payouts: (+ (get total-payouts impact) payout-amt),
          first-claim-date: (get first-claim-date impact)
        }
      )
      (map-set storm-impacts
        { storm-id: storm-id }
        {
          total-affected-policies: u1,
          total-claims: u1,
          total-payouts: payout-amt,
          first-claim-date: claim-date
        }
      )
    )
    
    (var-set total-claims (+ (var-get total-claims) u1))
    (ok claim-id)
  )
)

(define-public (process-payout (claim-id (string-ascii 32)))
  (let
    (
      (claim (unwrap! (map-get? claims { claim-id: claim-id }) err-not-found))
      (policy-id (get policy-id claim))
      (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-not-found))
      (payout-amt (get payout-amount claim))
      (holder (get policy-holder policy))
    )
    (asserts! (is-authorized-adjuster tx-sender) err-unauthorized)
    (asserts! (not (get paid claim)) err-already-exists)
    (asserts! (<= payout-amt (var-get policy-vault)) err-insufficient-funds)
    
    ;; Execute payout
    (try! (as-contract (stx-transfer? payout-amt tx-sender holder)))
    
    ;; Mark claim as paid
    (map-set claims
      { claim-id: claim-id }
      (merge claim { paid: true })
    )
    
    ;; Update policy status
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { status: STATUS-CLAIMED })
    )
    
    ;; Update vault balance
    (var-set policy-vault (- (var-get policy-vault) payout-amt))
    (var-set total-payouts (+ (var-get total-payouts) payout-amt))
    
    ;; Update policyholder account
    (match (map-get? policyholder-accounts { holder: holder })
      account
      (map-set policyholder-accounts
        { holder: holder }
        {
          total-policies: (get total-policies account),
          active-policies: (if (> (get active-policies account) u0) 
                             (- (get active-policies account) u1) 
                             u0),
          total-claims: (+ (get total-claims account) u1),
          total-payouts-received: (+ (get total-payouts-received account) payout-amt)
        }
      )
      true
    )
    
    (ok payout-amt)
  )
)

(define-public (cancel-policy (policy-id (string-ascii 32)))
  (let
    (
      (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get policy-holder policy)) err-unauthorized)
    (asserts! (is-eq (get status policy) STATUS-ACTIVE) err-policy-inactive)
    
    (ok (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { status: STATUS-CANCELLED })
    ))
  )
)

(define-public (add-authorized-adjuster (adjuster principal))
  (let
    (
      (current-adjusters (var-get authorized-adjusters))
    )
    (asserts! (is-eq tx-sender (var-get payout-admin)) err-owner-only)
    (asserts! (is-none (index-of current-adjusters adjuster)) err-already-exists)
    
    (ok (var-set authorized-adjusters (unwrap! (as-max-len? (append current-adjusters adjuster) u10) err-invalid-data)))
  )
)

(define-public (remove-authorized-adjuster (adjuster principal))
  (let
    (
      (current-adjusters (var-get authorized-adjusters))
    )
    (asserts! (is-eq tx-sender (var-get payout-admin)) err-owner-only)
    (asserts! (is-some (index-of current-adjusters adjuster)) err-not-found)
    
    (ok (var-set authorized-adjusters (filter filter-adjuster current-adjusters)))
  )
)

(define-private (filter-adjuster (adjuster principal))
  (not (is-eq adjuster tx-sender))
)

(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get payout-admin)) err-owner-only)
    (ok (var-set payout-admin new-admin))
  )
)

;; title: wind-trigger-payouts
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

