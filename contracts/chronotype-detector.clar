;; title: chronotype-detector
;; version: 1.0.0
;; summary: Learns user's peak and valley cognitive windows
;; description: This contract tracks and analyzes user performance patterns to identify
;;              optimal cognitive windows throughout the day.

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-time (err u103))
(define-constant err-invalid-rating (err u104))
(define-constant err-unauthorized (err u105))

;; Chronotype classifications
(define-constant chronotype-lark u1)  ;; Morning person
(define-constant chronotype-neutral u2)  ;; Balanced
(define-constant chronotype-owl u3)  ;; Night owl

;; Time windows (in minutes from midnight)
(define-constant window-early-morning u360)   ;; 6:00 AM
(define-constant window-morning u540)         ;; 9:00 AM
(define-constant window-midday u720)          ;; 12:00 PM
(define-constant window-afternoon u900)       ;; 3:00 PM
(define-constant window-evening u1080)        ;; 6:00 PM
(define-constant window-night u1260)          ;; 9:00 PM

;; data vars
;;
(define-data-var profile-counter uint u0)
(define-data-var performance-record-counter uint u0)

;; data maps
;;
;; Cognitive profile for each user
(define-map cognitive-profiles
  principal
  {
    profile-id: uint,
    chronotype: uint,
    peak-window-start: uint,
    peak-window-end: uint,
    valley-window-start: uint,
    valley-window-end: uint,
    total-records: uint,
    average-morning-score: uint,
    average-afternoon-score: uint,
    average-evening-score: uint,
    created-at: uint,
    last-updated: uint
  }
)

;; Performance records for analysis
(define-map performance-records
  { user: principal, record-id: uint }
  {
    time-of-day: uint,  ;; Minutes from midnight (0-1439)
    cognitive-score: uint,  ;; Self-reported 1-10
    task-completion-time: uint,  ;; Minutes taken
    task-complexity: uint,  ;; 1=low, 2=medium, 3=high
    timestamp: uint
  }
)

;; Window performance aggregates
(define-map window-performance
  { user: principal, window: uint }
  {
    total-score: uint,
    record-count: uint,
    average-score: uint
  }
)

;; public functions
;;

;; Create a new cognitive profile for the user
(define-public (create-profile)
  (let
    (
      (caller tx-sender)
      (new-profile-id (+ (var-get profile-counter) u1))
    )
    (asserts! (is-none (map-get? cognitive-profiles caller)) err-already-exists)
    (map-set cognitive-profiles caller
      {
        profile-id: new-profile-id,
        chronotype: chronotype-neutral,
        peak-window-start: window-morning,
        peak-window-end: window-afternoon,
        valley-window-start: window-afternoon,
        valley-window-end: window-evening,
        total-records: u0,
        average-morning-score: u5,
        average-afternoon-score: u5,
        average-evening-score: u5,
        created-at: stacks-block-height,
        last-updated: stacks-block-height
      }
    )
    (var-set profile-counter new-profile-id)
    (ok new-profile-id)
  )
)

;; Record a performance data point
(define-public (record-performance (time-of-day uint) (cognitive-score uint))
  (let
    (
      (caller tx-sender)
      (profile (unwrap! (map-get? cognitive-profiles caller) err-not-found))
      (new-record-id (+ (var-get performance-record-counter) u1))
    )
    ;; Validate inputs
    (asserts! (< time-of-day u1440) err-invalid-time)  ;; Must be 0-1439 minutes
    (asserts! (and (>= cognitive-score u1) (<= cognitive-score u10)) err-invalid-rating)
    
    ;; Store performance record
    (map-set performance-records { user: caller, record-id: new-record-id }
      {
        time-of-day: time-of-day,
        cognitive-score: cognitive-score,
        task-completion-time: u0,
        task-complexity: u2,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update profile record count
    (map-set cognitive-profiles caller
      (merge profile { 
        total-records: (+ (get total-records profile) u1),
        last-updated: stacks-block-height
      })
    )
    
    ;; Update window performance
    (update-window-performance caller time-of-day cognitive-score)
    
    (var-set performance-record-counter new-record-id)
    (ok new-record-id)
  )
)

;; Record detailed performance with task info
(define-public (record-detailed-performance 
                (time-of-day uint) 
                (cognitive-score uint)
                (completion-time uint)
                (complexity uint))
  (let
    (
      (caller tx-sender)
      (profile (unwrap! (map-get? cognitive-profiles caller) err-not-found))
      (new-record-id (+ (var-get performance-record-counter) u1))
    )
    ;; Validate inputs
    (asserts! (< time-of-day u1440) err-invalid-time)
    (asserts! (and (>= cognitive-score u1) (<= cognitive-score u10)) err-invalid-rating)
    (asserts! (and (>= complexity u1) (<= complexity u3)) err-invalid-rating)
    
    ;; Store detailed performance record
    (map-set performance-records { user: caller, record-id: new-record-id }
      {
        time-of-day: time-of-day,
        cognitive-score: cognitive-score,
        task-completion-time: completion-time,
        task-complexity: complexity,
        timestamp: stacks-block-height
      }
    )
    
    ;; Update profile
    (map-set cognitive-profiles caller
      (merge profile { 
        total-records: (+ (get total-records profile) u1),
        last-updated: stacks-block-height
      })
    )
    
    ;; Update window performance
    (update-window-performance caller time-of-day cognitive-score)
    
    (var-set performance-record-counter new-record-id)
    (ok new-record-id)
  )
)

;; Update chronotype based on accumulated data
(define-public (update-chronotype (new-chronotype uint))
  (let
    (
      (caller tx-sender)
      (profile (unwrap! (map-get? cognitive-profiles caller) err-not-found))
    )
    (asserts! (and (>= new-chronotype u1) (<= new-chronotype u3)) err-invalid-rating)
    (map-set cognitive-profiles caller
      (merge profile { 
        chronotype: new-chronotype,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Set peak cognitive window
(define-public (set-peak-window (start-time uint) (end-time uint))
  (let
    (
      (caller tx-sender)
      (profile (unwrap! (map-get? cognitive-profiles caller) err-not-found))
    )
    (asserts! (< start-time u1440) err-invalid-time)
    (asserts! (< end-time u1440) err-invalid-time)
    (asserts! (< start-time end-time) err-invalid-time)
    
    (map-set cognitive-profiles caller
      (merge profile { 
        peak-window-start: start-time,
        peak-window-end: end-time,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Set valley cognitive window
(define-public (set-valley-window (start-time uint) (end-time uint))
  (let
    (
      (caller tx-sender)
      (profile (unwrap! (map-get? cognitive-profiles caller) err-not-found))
    )
    (asserts! (< start-time u1440) err-invalid-time)
    (asserts! (< end-time u1440) err-invalid-time)
    (asserts! (< start-time end-time) err-invalid-time)
    
    (map-set cognitive-profiles caller
      (merge profile { 
        valley-window-start: start-time,
        valley-window-end: end-time,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; read only functions
;;

;; Get user's cognitive profile
(define-read-only (get-profile (user principal))
  (ok (map-get? cognitive-profiles user))
)

;; Get specific performance record
(define-read-only (get-performance-record (user principal) (record-id uint))
  (ok (map-get? performance-records { user: user, record-id: record-id }))
)

;; Get window performance data
(define-read-only (get-window-performance (user principal) (window uint))
  (ok (map-get? window-performance { user: user, window: window }))
)

;; Check if user is in peak window
(define-read-only (is-peak-window (user principal) (current-time uint))
  (match (map-get? cognitive-profiles user)
    profile
      (ok (and 
        (>= current-time (get peak-window-start profile))
        (<= current-time (get peak-window-end profile))
      ))
    (err err-not-found)
  )
)

;; Get recommended task complexity for current time
(define-read-only (get-recommended-complexity (user principal) (current-time uint))
  (match (map-get? cognitive-profiles user)
    profile
      (if (and 
            (>= current-time (get peak-window-start profile))
            (<= current-time (get peak-window-end profile)))
        (ok u3)  ;; High complexity during peak
        (if (and 
              (>= current-time (get valley-window-start profile))
              (<= current-time (get valley-window-end profile)))
          (ok u1)  ;; Low complexity during valley
          (ok u2)  ;; Medium complexity otherwise
        )
      )
    (err err-not-found)
  )
)

;; Get total number of profiles
(define-read-only (get-profile-count)
  (ok (var-get profile-counter))
)

;; Get total performance records
(define-read-only (get-record-count)
  (ok (var-get performance-record-counter))
)

;; private functions
;;

;; Update window performance aggregates
(define-private (update-window-performance (user principal) (time uint) (score uint))
  (let
    (
      (window (get-time-window time))
      (current-perf (default-to 
        { total-score: u0, record-count: u0, average-score: u0 }
        (map-get? window-performance { user: user, window: window })
      ))
      (new-total (+ (get total-score current-perf) score))
      (new-count (+ (get record-count current-perf) u1))
    )
    (map-set window-performance { user: user, window: window }
      {
        total-score: new-total,
        record-count: new-count,
        average-score: (/ new-total new-count)
      }
    )
    true
  )
)

;; Determine which time window a given time falls into
(define-private (get-time-window (time uint))
  (if (< time window-morning)
    window-early-morning
    (if (< time window-midday)
      window-morning
      (if (< time window-afternoon)
        window-midday
        (if (< time window-evening)
          window-afternoon
          (if (< time window-night)
            window-evening
            window-night
          )
        )
      )
    )
  )
)
