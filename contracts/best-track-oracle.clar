;; Best Track Oracle Contract
;; Authoritative storm track, radius of max winds, central pressure
;;
;; This contract maintains verified tropical cyclone data from authoritative 
;; meteorological sources, serving as the single source of truth for cyclone 
;; characteristics used in parametric insurance calculations.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-unauthorized (err u104))

;; Storm intensity classifications
(define-constant TROPICAL-DEPRESSION u1)
(define-constant TROPICAL-STORM u2)
(define-constant CATEGORY-1 u3)
(define-constant CATEGORY-2 u4)
(define-constant CATEGORY-3 u5)
(define-constant CATEGORY-4 u6)
(define-constant CATEGORY-5 u7)

;; Data Variables
(define-data-var oracle-admin principal contract-owner)
(define-data-var total-storms uint u0)
(define-data-var authorized-reporters (list 10 principal) (list contract-owner))

;; Data Maps
;; Main storm tracking data
(define-map storm-records
  { storm-id: (string-ascii 32) }
  {
    storm-name: (string-ascii 64),
    latitude: int,  ;; Degrees * 1000 for precision
    longitude: int, ;; Degrees * 1000 for precision
    radius-max-winds: uint, ;; Kilometers
    central-pressure: uint, ;; Millibars
    max-sustained-winds: uint, ;; Knots
    intensity-category: uint,
    timestamp: uint,
    reporter: principal,
    verified: bool
  }
)

;; Historical observations for each storm
(define-map storm-observations
  { storm-id: (string-ascii 32), observation-index: uint }
  {
    latitude: int,
    longitude: int,
    radius-max-winds: uint,
    central-pressure: uint,
    max-sustained-winds: uint,
    timestamp: uint
  }
)

;; Track number of observations per storm
(define-map storm-observation-count
  { storm-id: (string-ascii 32) }
  { count: uint }
)

;; Storm metadata
(define-map storm-metadata
  { storm-id: (string-ascii 32) }
  {
    basin: (string-ascii 20),
    season: uint,
    formation-date: uint,
    dissipation-date: uint,
    active: bool
  }
)

;; Read-only functions

(define-read-only (get-storm-record (storm-id (string-ascii 32)))
  (map-get? storm-records { storm-id: storm-id })
)

(define-read-only (get-storm-observation (storm-id (string-ascii 32)) (observation-index uint))
  (map-get? storm-observations { storm-id: storm-id, observation-index: observation-index })
)

(define-read-only (get-storm-metadata (storm-id (string-ascii 32)))
  (map-get? storm-metadata { storm-id: storm-id })
)

(define-read-only (get-observation-count (storm-id (string-ascii 32)))
  (default-to { count: u0 } (map-get? storm-observation-count { storm-id: storm-id }))
)

(define-read-only (get-total-storms)
  (var-get total-storms)
)

(define-read-only (is-authorized-reporter (reporter principal))
  (is-some (index-of (var-get authorized-reporters) reporter))
)

(define-read-only (get-oracle-admin)
  (var-get oracle-admin)
)

(define-read-only (get-intensity-category (wind-speed uint))
  (if (<= wind-speed u33)
    TROPICAL-DEPRESSION
    (if (<= wind-speed u63)
      TROPICAL-STORM
      (if (<= wind-speed u82)
        CATEGORY-1
        (if (<= wind-speed u95)
          CATEGORY-2
          (if (<= wind-speed u112)
            CATEGORY-3
            (if (<= wind-speed u136)
              CATEGORY-4
              CATEGORY-5
            )
          )
        )
      )
    )
  )
)

;; Private functions

(define-private (is-valid-coordinates (latitude int) (longitude int))
  (and 
    (>= latitude (* -90 1000))
    (<= latitude (* 90 1000))
    (>= longitude (* -180 1000))
    (<= longitude (* 180 1000))
  )
)

;; Public functions

(define-public (add-storm-record 
  (storm-id (string-ascii 32))
  (storm-name (string-ascii 64))
  (latitude int)
  (longitude int)
  (radius-max-winds uint)
  (central-pressure uint)
  (max-sustained-winds uint)
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized-reporter tx-sender) err-unauthorized)
    (asserts! (is-none (map-get? storm-records { storm-id: storm-id })) err-already-exists)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-data)
    (asserts! (> radius-max-winds u0) err-invalid-data)
    (asserts! (> central-pressure u0) err-invalid-data)
    
    (let
      (
        (intensity (get-intensity-category max-sustained-winds))
      )
      (map-set storm-records
        { storm-id: storm-id }
        {
          storm-name: storm-name,
          latitude: latitude,
          longitude: longitude,
          radius-max-winds: radius-max-winds,
          central-pressure: central-pressure,
          max-sustained-winds: max-sustained-winds,
          intensity-category: intensity,
          timestamp: timestamp,
          reporter: tx-sender,
          verified: false
        }
      )
      (map-set storm-observation-count
        { storm-id: storm-id }
        { count: u0 }
      )
      (var-set total-storms (+ (var-get total-storms) u1))
      (ok true)
    )
  )
)

(define-public (add-storm-observation
  (storm-id (string-ascii 32))
  (latitude int)
  (longitude int)
  (radius-max-winds uint)
  (central-pressure uint)
  (max-sustained-winds uint)
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized-reporter tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? storm-records { storm-id: storm-id })) err-not-found)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-data)
    
    (let
      (
        (current-count (get count (get-observation-count storm-id)))
        (new-index current-count)
      )
      (map-set storm-observations
        { storm-id: storm-id, observation-index: new-index }
        {
          latitude: latitude,
          longitude: longitude,
          radius-max-winds: radius-max-winds,
          central-pressure: central-pressure,
          max-sustained-winds: max-sustained-winds,
          timestamp: timestamp
        }
      )
      (map-set storm-observation-count
        { storm-id: storm-id }
        { count: (+ current-count u1) }
      )
      (ok new-index)
    )
  )
)

(define-public (update-storm-metadata
  (storm-id (string-ascii 32))
  (basin (string-ascii 20))
  (season uint)
  (formation-date uint)
  (dissipation-date uint)
  (active bool)
)
  (begin
    (asserts! (is-authorized-reporter tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? storm-records { storm-id: storm-id })) err-not-found)
    
    (ok (map-set storm-metadata
      { storm-id: storm-id }
      {
        basin: basin,
        season: season,
        formation-date: formation-date,
        dissipation-date: dissipation-date,
        active: active
      }
    ))
  )
)

(define-public (verify-storm-record (storm-id (string-ascii 32)))
  (let
    (
      (storm (unwrap! (map-get? storm-records { storm-id: storm-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (var-get oracle-admin)) err-owner-only)
    
    (ok (map-set storm-records
      { storm-id: storm-id }
      (merge storm { verified: true })
    ))
  )
)

(define-public (add-authorized-reporter (reporter principal))
  (let
    (
      (current-reporters (var-get authorized-reporters))
    )
    (asserts! (is-eq tx-sender (var-get oracle-admin)) err-owner-only)
    (asserts! (is-none (index-of current-reporters reporter)) err-already-exists)
    
    (ok (var-set authorized-reporters (unwrap! (as-max-len? (append current-reporters reporter) u10) err-invalid-data)))
  )
)

(define-public (remove-authorized-reporter (reporter principal))
  (let
    (
      (current-reporters (var-get authorized-reporters))
    )
    (asserts! (is-eq tx-sender (var-get oracle-admin)) err-owner-only)
    (asserts! (is-some (index-of current-reporters reporter)) err-not-found)
    
    (ok (var-set authorized-reporters (filter filter-reporter current-reporters)))
  )
)

(define-private (filter-reporter (reporter principal))
  (not (is-eq reporter tx-sender))
)

(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-admin)) err-owner-only)
    (ok (var-set oracle-admin new-admin))
  )
)

;; title: best-track-oracle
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

