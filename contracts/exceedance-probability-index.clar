;; Exceedance Probability Index Contract
;; Return-period scaled wind speed index
;;
;; This contract calculates the statistical significance of modeled wind speeds
;; by comparing them to historical regional wind data and computing return periods.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-invalid-data (err u302))
(define-constant err-already-exists (err u303))
(define-constant err-unauthorized (err u304))

;; Return period constants (years)
(define-constant RETURN-2-YEAR u2)
(define-constant RETURN-5-YEAR u5)
(define-constant RETURN-10-YEAR u10)
(define-constant RETURN-25-YEAR u25)
(define-constant RETURN-50-YEAR u50)
(define-constant RETURN-100-YEAR u100)
(define-constant RETURN-250-YEAR u250)

;; Index severity levels
(define-constant SEVERITY-MINIMAL u1)     ;; Below 2-year return
(define-constant SEVERITY-MODERATE u2)    ;; 2-10 year return
(define-constant SEVERITY-SIGNIFICANT u3) ;; 10-50 year return
(define-constant SEVERITY-MAJOR u4)       ;; 50-100 year return
(define-constant SEVERITY-EXTREME u5)     ;; 100+ year return

;; Data Variables
(define-data-var index-admin principal contract-owner)
(define-data-var total-regions uint u0)
(define-data-var total-indices uint u0)
(define-data-var authorized-analysts (list 10 principal) (list contract-owner))

;; Data Maps

;; Regional historical wind data baselines
(define-map regional-baselines
  { region-id: (string-ascii 32) }
  {
    region-name: (string-ascii 64),
    wind-2yr: uint,    ;; 2-year return wind speed (knots)
    wind-5yr: uint,    ;; 5-year return
    wind-10yr: uint,   ;; 10-year return
    wind-25yr: uint,   ;; 25-year return
    wind-50yr: uint,   ;; 50-year return
    wind-100yr: uint,  ;; 100-year return
    wind-250yr: uint,  ;; 250-year return
    data-source: (string-ascii 64),
    last-updated: uint
  }
)

;; Calculated exceedance indices for specific events
(define-map exceedance-indices
  { index-id: (string-ascii 32) }
  {
    site-id: (string-ascii 32),
    storm-id: (string-ascii 32),
    region-id: (string-ascii 32),
    measured-wind: uint,
    return-period: uint,
    exceedance-probability: uint,  ;; Percentage * 100
    severity-level: uint,
    normalized-index: uint,        ;; 0-1000 scale
    timestamp: uint,
    analyst: principal
  }
)

;; Seasonal adjustment factors
(define-map seasonal-factors
  { region-id: (string-ascii 32), month: uint }
  {
    adjustment-factor: uint,  ;; Multiplier * 100
    historical-frequency: uint
  }
)

;; Cumulative exposure tracking
(define-map site-cumulative-exposure
  { site-id: (string-ascii 32), period-start: uint }
  {
    period-end: uint,
    total-events: uint,
    max-index: uint,
    cumulative-index: uint,
    last-event: (string-ascii 32)
  }
)

;; Read-only functions

(define-read-only (get-regional-baseline (region-id (string-ascii 32)))
  (map-get? regional-baselines { region-id: region-id })
)

(define-read-only (get-exceedance-index (index-id (string-ascii 32)))
  (map-get? exceedance-indices { index-id: index-id })
)

(define-read-only (get-seasonal-factor (region-id (string-ascii 32)) (month uint))
  (map-get? seasonal-factors { region-id: region-id, month: month })
)

(define-read-only (get-site-cumulative-exposure (site-id (string-ascii 32)) (period-start uint))
  (map-get? site-cumulative-exposure { site-id: site-id, period-start: period-start })
)

(define-read-only (get-total-regions)
  (var-get total-regions)
)

(define-read-only (get-total-indices)
  (var-get total-indices)
)

(define-read-only (is-authorized-analyst (analyst principal))
  (is-some (index-of (var-get authorized-analysts) analyst))
)

;; Calculate return period from wind speed and regional baseline
(define-read-only (calculate-return-period (region-id (string-ascii 32)) (wind-speed uint))
  (match (map-get? regional-baselines { region-id: region-id })
    baseline
    (if (<= wind-speed (get wind-2yr baseline))
      RETURN-2-YEAR
      (if (<= wind-speed (get wind-5yr baseline))
        (+ RETURN-2-YEAR (/ (* (- wind-speed (get wind-2yr baseline)) u3) 
                            (- (get wind-5yr baseline) (get wind-2yr baseline))))
        (if (<= wind-speed (get wind-10yr baseline))
          (+ RETURN-5-YEAR (/ (* (- wind-speed (get wind-5yr baseline)) u5) 
                              (- (get wind-10yr baseline) (get wind-5yr baseline))))
          (if (<= wind-speed (get wind-25yr baseline))
            (+ RETURN-10-YEAR (/ (* (- wind-speed (get wind-10yr baseline)) u15) 
                                (- (get wind-25yr baseline) (get wind-10yr baseline))))
            (if (<= wind-speed (get wind-50yr baseline))
              (+ RETURN-25-YEAR (/ (* (- wind-speed (get wind-25yr baseline)) u25) 
                                  (- (get wind-50yr baseline) (get wind-25yr baseline))))
              (if (<= wind-speed (get wind-100yr baseline))
                (+ RETURN-50-YEAR (/ (* (- wind-speed (get wind-50yr baseline)) u50) 
                                    (- (get wind-100yr baseline) (get wind-50yr baseline))))
                ;; Beyond 100-year - extrapolate
                (+ RETURN-100-YEAR (/ (* (- wind-speed (get wind-100yr baseline)) u150) 
                                     (- (get wind-250yr baseline) (get wind-100yr baseline))))
              )
            )
          )
        )
      )
    )
    u0  ;; Return 0 if baseline not found
  )
)

;; Calculate exceedance probability (annual)
(define-read-only (calculate-exceedance-probability (return-period uint))
  (if (> return-period u0)
    (/ u10000 return-period)  ;; Returns percentage * 100
    u0
  )
)

;; Determine severity level from return period
(define-read-only (get-severity-level (return-period uint))
  (if (< return-period RETURN-2-YEAR)
    SEVERITY-MINIMAL
    (if (< return-period RETURN-10-YEAR)
      SEVERITY-MODERATE
      (if (< return-period RETURN-50-YEAR)
        SEVERITY-SIGNIFICANT
        (if (< return-period RETURN-100-YEAR)
          SEVERITY-MAJOR
          SEVERITY-EXTREME
        )
      )
    )
  )
)

;; Calculate normalized index (0-1000 scale)
(define-read-only (calculate-normalized-index (return-period uint))
  (if (<= return-period RETURN-2-YEAR)
    (/ (* return-period u100) RETURN-2-YEAR)
    (if (<= return-period RETURN-10-YEAR)
      (+ u100 (/ (* (- return-period RETURN-2-YEAR) u200) (- RETURN-10-YEAR RETURN-2-YEAR)))
      (if (<= return-period RETURN-50-YEAR)
        (+ u300 (/ (* (- return-period RETURN-10-YEAR) u300) (- RETURN-50-YEAR RETURN-10-YEAR)))
        (if (<= return-period RETURN-100-YEAR)
          (+ u600 (/ (* (- return-period RETURN-50-YEAR) u200) (- RETURN-100-YEAR RETURN-50-YEAR)))
          ;; Beyond 100-year scales to 1000
          (let
            (
              (excess-value (/ (* (- return-period RETURN-100-YEAR) u200) RETURN-100-YEAR))
            )
            (+ u800 (if (< excess-value u200) excess-value u200))
          )
        )
      )
    )
  )
)

;; Public functions

(define-public (set-regional-baseline
  (region-id (string-ascii 32))
  (region-name (string-ascii 64))
  (wind-2yr uint)
  (wind-5yr uint)
  (wind-10yr uint)
  (wind-25yr uint)
  (wind-50yr uint)
  (wind-100yr uint)
  (wind-250yr uint)
  (data-source (string-ascii 64))
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized-analyst tx-sender) err-unauthorized)
    ;; Validate wind speeds are in ascending order
    (asserts! (and (< wind-2yr wind-5yr) (< wind-5yr wind-10yr) 
                   (< wind-10yr wind-25yr) (< wind-25yr wind-50yr)
                   (< wind-50yr wind-100yr) (< wind-100yr wind-250yr)) 
              err-invalid-data)
    
    (let
      (
        (is-new (is-none (map-get? regional-baselines { region-id: region-id })))
      )
      (map-set regional-baselines
        { region-id: region-id }
        {
          region-name: region-name,
          wind-2yr: wind-2yr,
          wind-5yr: wind-5yr,
          wind-10yr: wind-10yr,
          wind-25yr: wind-25yr,
          wind-50yr: wind-50yr,
          wind-100yr: wind-100yr,
          wind-250yr: wind-250yr,
          data-source: data-source,
          last-updated: timestamp
        }
      )
      (if is-new
        (var-set total-regions (+ (var-get total-regions) u1))
        true
      )
      (ok true)
    )
  )
)

(define-public (calculate-exceedance-index
  (index-id (string-ascii 32))
  (site-id (string-ascii 32))
  (storm-id (string-ascii 32))
  (region-id (string-ascii 32))
  (measured-wind uint)
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized-analyst tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? regional-baselines { region-id: region-id })) err-not-found)
    (asserts! (is-none (map-get? exceedance-indices { index-id: index-id })) err-already-exists)
    
    (let
      (
        (return-period (calculate-return-period region-id measured-wind))
        (exceedance-prob (calculate-exceedance-probability return-period))
        (severity (get-severity-level return-period))
        (normalized (calculate-normalized-index return-period))
      )
      (map-set exceedance-indices
        { index-id: index-id }
        {
          site-id: site-id,
          storm-id: storm-id,
          region-id: region-id,
          measured-wind: measured-wind,
          return-period: return-period,
          exceedance-probability: exceedance-prob,
          severity-level: severity,
          normalized-index: normalized,
          timestamp: timestamp,
          analyst: tx-sender
        }
      )
      (var-set total-indices (+ (var-get total-indices) u1))
      (ok normalized)
    )
  )
)

(define-public (update-cumulative-exposure
  (site-id (string-ascii 32))
  (period-start uint)
  (period-end uint)
  (event-id (string-ascii 32))
  (event-index uint)
)
  (begin
    (asserts! (is-authorized-analyst tx-sender) err-unauthorized)
    
    (match (map-get? site-cumulative-exposure { site-id: site-id, period-start: period-start })
      existing
      ;; Update existing exposure record
      (ok (map-set site-cumulative-exposure
        { site-id: site-id, period-start: period-start }
        {
          period-end: period-end,
          total-events: (+ (get total-events existing) u1),
          max-index: (if (> event-index (get max-index existing)) event-index (get max-index existing)),
          cumulative-index: (+ (get cumulative-index existing) event-index),
          last-event: event-id
        }
      ))
      ;; Create new exposure record
      (ok (map-set site-cumulative-exposure
        { site-id: site-id, period-start: period-start }
        {
          period-end: period-end,
          total-events: u1,
          max-index: event-index,
          cumulative-index: event-index,
          last-event: event-id
        }
      ))
    )
  )
)

(define-public (set-seasonal-factor
  (region-id (string-ascii 32))
  (month uint)
  (adjustment-factor uint)
  (historical-frequency uint)
)
  (begin
    (asserts! (is-authorized-analyst tx-sender) err-unauthorized)
    (asserts! (and (>= month u1) (<= month u12)) err-invalid-data)
    (asserts! (is-some (map-get? regional-baselines { region-id: region-id })) err-not-found)
    
    (ok (map-set seasonal-factors
      { region-id: region-id, month: month }
      {
        adjustment-factor: adjustment-factor,
        historical-frequency: historical-frequency
      }
    ))
  )
)

(define-public (add-authorized-analyst (analyst principal))
  (let
    (
      (current-analysts (var-get authorized-analysts))
    )
    (asserts! (is-eq tx-sender (var-get index-admin)) err-owner-only)
    (asserts! (is-none (index-of current-analysts analyst)) err-already-exists)
    
    (ok (var-set authorized-analysts (unwrap! (as-max-len? (append current-analysts analyst) u10) err-invalid-data)))
  )
)

(define-public (remove-authorized-analyst (analyst principal))
  (let
    (
      (current-analysts (var-get authorized-analysts))
    )
    (asserts! (is-eq tx-sender (var-get index-admin)) err-owner-only)
    (asserts! (is-some (index-of current-analysts analyst)) err-not-found)
    
    (ok (var-set authorized-analysts (filter filter-analyst current-analysts)))
  )
)

(define-private (filter-analyst (analyst principal))
  (not (is-eq analyst tx-sender))
)

(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get index-admin)) err-owner-only)
    (ok (var-set index-admin new-admin))
  )
)

;; title: exceedance-probability-index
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

