;; Local Windfield Model Contract
;; Parametric wind decay and terrain adjustment near insured site
;;
;; This contract applies physics-based algorithms to estimate wind speeds at
;; specific insured locations, accounting for terrain, distance from storm center,
;; and other factors that affect local wind conditions.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-unauthorized (err u204))

;; Terrain type constants (roughness factors)
(define-constant TERRAIN-WATER u100)      ;; Open water - lowest friction
(define-constant TERRAIN-OPEN u150)       ;; Open terrain, grass
(define-constant TERRAIN-SUBURBAN u250)   ;; Suburban areas
(define-constant TERRAIN-URBAN u400)      ;; Dense urban areas
(define-constant TERRAIN-FOREST u350)     ;; Forest/vegetation

;; Exposure category constants
(define-constant EXPOSURE-COASTAL u120)   ;; Direct coastal exposure
(define-constant EXPOSURE-INLAND u100)    ;; Standard inland
(define-constant EXPOSURE-SHELTERED u80)  ;; Sheltered by terrain

;; Wind decay constants (multiplied by 100 for precision)
(define-constant DECAY-RATE-OVERLAND u85)     ;; 15% decay over land
(define-constant DECAY-RATE-WATER u98)        ;; 2% decay over water
(define-constant BASE-MULTIPLIER u100)

;; Data Variables
(define-data-var model-admin principal contract-owner)
(define-data-var total-sites uint u0)
(define-data-var authorized-analysts (list 10 principal) (list contract-owner))

;; Data Maps

;; Insured site locations and characteristics
(define-map site-profiles
  { site-id: (string-ascii 32) }
  {
    site-name: (string-ascii 64),
    latitude: int,      ;; Degrees * 1000
    longitude: int,     ;; Degrees * 1000
    elevation: int,     ;; Meters
    terrain-type: uint,
    exposure-category: uint,
    building-height: uint,  ;; Meters
    owner: principal,
    active: bool
  }
)

;; Calculated windfield data for specific storm-site pairs
(define-map windfield-calculations
  { site-id: (string-ascii 32), storm-id: (string-ascii 32) }
  {
    distance-from-center: uint,   ;; Kilometers * 10
    modeled-wind-speed: uint,     ;; Knots
    peak-gust: uint,              ;; Knots
    adjusted-wind-speed: uint,    ;; After terrain adjustment
    terrain-factor: uint,         ;; Multiplier * 100
    decay-factor: uint,           ;; Multiplier * 100
    timestamp: uint,
    analyst: principal
  }
)

;; Historical maximum winds per site
(define-map site-wind-history
  { site-id: (string-ascii 32) }
  {
    max-recorded-wind: uint,
    max-storm-id: (string-ascii 32),
    last-updated: uint
  }
)

;; Terrain adjustment parameters
(define-map terrain-parameters
  { terrain-type: uint }
  {
    roughness-length: uint,      ;; Meters * 1000
    friction-coefficient: uint,  ;; * 1000
    wind-reduction: uint         ;; Percentage
  }
)

;; Read-only functions

(define-read-only (get-site-profile (site-id (string-ascii 32)))
  (map-get? site-profiles { site-id: site-id })
)

(define-read-only (get-windfield-calculation (site-id (string-ascii 32)) (storm-id (string-ascii 32)))
  (map-get? windfield-calculations { site-id: site-id, storm-id: storm-id })
)

(define-read-only (get-site-wind-history (site-id (string-ascii 32)))
  (map-get? site-wind-history { site-id: site-id })
)

(define-read-only (get-terrain-parameters (terrain-type uint))
  (map-get? terrain-parameters { terrain-type: terrain-type })
)

(define-read-only (get-total-sites)
  (var-get total-sites)
)

(define-read-only (is-authorized-analyst (analyst principal))
  (is-some (index-of (var-get authorized-analysts) analyst))
)

(define-read-only (get-model-admin)
  (var-get model-admin)
)

;; Calculate distance-based wind decay
(define-read-only (calculate-wind-decay (base-wind uint) (distance uint) (rmw uint))
  (let
    (
      (distance-ratio (if (> rmw u0) (/ (* distance u100) rmw) u100))
      (decay-multiplier (if (> distance-ratio u100)
        ;; Beyond RMW - apply decay
        (- u100 (/ (- distance-ratio u100) u10))
        ;; Within RMW - full or enhanced wind
        u100
      ))
    )
    ;; Return wind speed with decay applied
    (/ (* base-wind decay-multiplier) u100)
  )
)

;; Calculate terrain adjustment factor
(define-read-only (calculate-terrain-adjustment (terrain-type uint) (wind-speed uint))
  (let
    (
      (adjustment-factor (if (is-eq terrain-type TERRAIN-WATER)
        u100
        (if (is-eq terrain-type TERRAIN-OPEN)
          u95
          (if (is-eq terrain-type TERRAIN-SUBURBAN)
            u85
            (if (is-eq terrain-type TERRAIN-URBAN)
              u70
              u80  ;; Forest
            )
          )
        )
      ))
    )
    (/ (* wind-speed adjustment-factor) u100)
  )
)

;; Calculate gust factor (typically 1.2-1.5x sustained winds)
(define-read-only (calculate-gust-factor (sustained-wind uint) (exposure uint))
  (let
    (
      (gust-multiplier (if (is-eq exposure EXPOSURE-COASTAL)
        u150  ;; 1.5x for coastal
        (if (is-eq exposure EXPOSURE-SHELTERED)
          u120  ;; 1.2x for sheltered
          u135  ;; 1.35x for standard
        )
      ))
    )
    (/ (* sustained-wind gust-multiplier) u100)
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

(define-public (register-site
  (site-id (string-ascii 32))
  (site-name (string-ascii 64))
  (latitude int)
  (longitude int)
  (elevation int)
  (terrain-type uint)
  (exposure-category uint)
  (building-height uint)
)
  (begin
    (asserts! (is-none (map-get? site-profiles { site-id: site-id })) err-already-exists)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-data)
    (asserts! (> building-height u0) err-invalid-data)
    
    (map-set site-profiles
      { site-id: site-id }
      {
        site-name: site-name,
        latitude: latitude,
        longitude: longitude,
        elevation: elevation,
        terrain-type: terrain-type,
        exposure-category: exposure-category,
        building-height: building-height,
        owner: tx-sender,
        active: true
      }
    )
    (var-set total-sites (+ (var-get total-sites) u1))
    (ok true)
  )
)

(define-public (calculate-windfield
  (site-id (string-ascii 32))
  (storm-id (string-ascii 32))
  (distance-from-center uint)
  (base-wind-speed uint)
  (rmw uint)
  (timestamp uint)
)
  (let
    (
      (site (unwrap! (map-get? site-profiles { site-id: site-id }) err-not-found))
      (terrain (get terrain-type site))
      (exposure (get exposure-category site))
      ;; Apply distance-based decay
      (decayed-wind (calculate-wind-decay base-wind-speed distance-from-center rmw))
      ;; Apply terrain adjustment
      (adjusted-wind (calculate-terrain-adjustment terrain decayed-wind))
      ;; Calculate peak gust
      (peak-gust (calculate-gust-factor adjusted-wind exposure))
      ;; Calculate factors used
      (terrain-factor (if (> decayed-wind u0)
        (/ (* adjusted-wind u100) decayed-wind)
        u100
      ))
      (decay-factor (if (> base-wind-speed u0)
        (/ (* decayed-wind u100) base-wind-speed)
        u100
      ))
    )
    (asserts! (is-authorized-analyst tx-sender) err-unauthorized)
    (asserts! (get active site) err-invalid-data)
    
    ;; Store calculation
    (map-set windfield-calculations
      { site-id: site-id, storm-id: storm-id }
      {
        distance-from-center: distance-from-center,
        modeled-wind-speed: base-wind-speed,
        peak-gust: peak-gust,
        adjusted-wind-speed: adjusted-wind,
        terrain-factor: terrain-factor,
        decay-factor: decay-factor,
        timestamp: timestamp,
        analyst: tx-sender
      }
    )
    
    ;; Update site history if this is a new maximum
    (match (map-get? site-wind-history { site-id: site-id })
      history
      (if (> adjusted-wind (get max-recorded-wind history))
        (map-set site-wind-history
          { site-id: site-id }
          {
            max-recorded-wind: adjusted-wind,
            max-storm-id: storm-id,
            last-updated: timestamp
          }
        )
        true
      )
      ;; First record for this site
      (map-set site-wind-history
        { site-id: site-id }
        {
          max-recorded-wind: adjusted-wind,
          max-storm-id: storm-id,
          last-updated: timestamp
        }
      )
    )
    
    (ok adjusted-wind)
  )
)

(define-public (update-site-status (site-id (string-ascii 32)) (active bool))
  (let
    (
      (site (unwrap! (map-get? site-profiles { site-id: site-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner site)) err-unauthorized)
    
    (ok (map-set site-profiles
      { site-id: site-id }
      (merge site { active: active })
    ))
  )
)

(define-public (set-terrain-parameters
  (terrain-type uint)
  (roughness-length uint)
  (friction-coefficient uint)
  (wind-reduction uint)
)
  (begin
    (asserts! (is-eq tx-sender (var-get model-admin)) err-owner-only)
    
    (ok (map-set terrain-parameters
      { terrain-type: terrain-type }
      {
        roughness-length: roughness-length,
        friction-coefficient: friction-coefficient,
        wind-reduction: wind-reduction
      }
    ))
  )
)

(define-public (add-authorized-analyst (analyst principal))
  (let
    (
      (current-analysts (var-get authorized-analysts))
    )
    (asserts! (is-eq tx-sender (var-get model-admin)) err-owner-only)
    (asserts! (is-none (index-of current-analysts analyst)) err-already-exists)
    
    (ok (var-set authorized-analysts (unwrap! (as-max-len? (append current-analysts analyst) u10) err-invalid-data)))
  )
)

(define-public (remove-authorized-analyst (analyst principal))
  (let
    (
      (current-analysts (var-get authorized-analysts))
    )
    (asserts! (is-eq tx-sender (var-get model-admin)) err-owner-only)
    (asserts! (is-some (index-of current-analysts analyst)) err-not-found)
    
    (ok (var-set authorized-analysts (filter filter-analyst current-analysts)))
  )
)

(define-private (filter-analyst (analyst principal))
  (not (is-eq analyst tx-sender))
)

(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get model-admin)) err-owner-only)
    (ok (var-set model-admin new-admin))
  )
)

;; title: local-windfield-model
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

