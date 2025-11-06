;; title: task-router
;; version: 1.0.0
;; summary: Assigns tasks to windows based on complexity class
;; description: This contract intelligently routes tasks to optimal time windows
;;              based on their cognitive complexity requirements.

;; constants
;;
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-complexity (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-unauthorized (err u205))
(define-constant err-invalid-window (err u206))

;; Task complexity levels
(define-constant complexity-low u1)
(define-constant complexity-medium u2)
(define-constant complexity-high u3)

;; Task status
(define-constant status-pending u1)
(define-constant status-assigned u2)
(define-constant status-in-progress u3)
(define-constant status-completed u4)
(define-constant status-cancelled u5)

;; Time windows (in minutes from midnight)
(define-constant window-early-morning u360)   ;; 6:00 AM
(define-constant window-morning u540)         ;; 9:00 AM
(define-constant window-midday u720)          ;; 12:00 PM
(define-constant window-afternoon u900)       ;; 3:00 PM
(define-constant window-evening u1080)        ;; 6:00 PM
(define-constant window-night u1260)          ;; 9:00 PM

;; data vars
;;
(define-data-var task-counter uint u0)
(define-data-var window-counter uint u0)

;; data maps
;;
;; Task definitions
(define-map tasks
  { user: principal, task-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    complexity: uint,
    status: uint,
    assigned-window: (optional uint),
    estimated-duration: uint,  ;; in minutes
    actual-duration: (optional uint),
    created-at: uint,
    assigned-at: (optional uint),
    completed-at: (optional uint)
  }
)

;; Cognitive windows defined by users
(define-map cognitive-windows
  { user: principal, window-id: uint }
  {
    window-type: uint,  ;; 1=peak, 2=valley, 3=normal
    start-time: uint,
    end-time: uint,
    max-complexity: uint,
    task-capacity: uint,
    tasks-assigned: uint,
    active: bool
  }
)

;; Window assignments - which tasks are in which windows
(define-map window-assignments
  { user: principal, window-id: uint, task-id: uint }
  bool
)

;; Task completion metrics
(define-map task-metrics
  { user: principal, task-id: uint }
  {
    started-at: uint,
    completed-at: uint,
    cognitive-score: uint,
    difficulty-rating: uint,
    notes: (string-ascii 200)
  }
)

;; User statistics
(define-map user-stats
  principal
  {
    total-tasks: uint,
    completed-tasks: uint,
    cancelled-tasks: uint,
    total-windows: uint,
    average-completion-rate: uint
  }
)

;; public functions
;;

;; Create a new task
(define-public (create-task (title (string-ascii 100)) (complexity uint))
  (let
    (
      (caller tx-sender)
      (new-task-id (+ (var-get task-counter) u1))
      (user-statistics (get-or-create-user-stats caller))
    )
    ;; Validate complexity
    (asserts! (and (>= complexity u1) (<= complexity u3)) err-invalid-complexity)
    
    ;; Create task
    (map-set tasks { user: caller, task-id: new-task-id }
      {
        title: title,
        description: "",
        complexity: complexity,
        status: status-pending,
        assigned-window: none,
        estimated-duration: u0,
        actual-duration: none,
        created-at: stacks-block-height,
        assigned-at: none,
        completed-at: none
      }
    )
    
    ;; Update user stats
    (map-set user-stats caller
      (merge user-statistics { total-tasks: (+ (get total-tasks user-statistics) u1) })
    )
    
    (var-set task-counter new-task-id)
    (ok new-task-id)
  )
)

;; Create a detailed task with description and estimate
(define-public (create-detailed-task 
                (title (string-ascii 100)) 
                (description (string-ascii 500))
                (complexity uint)
                (estimated-duration uint))
  (let
    (
      (caller tx-sender)
      (new-task-id (+ (var-get task-counter) u1))
      (user-statistics (get-or-create-user-stats caller))
    )
    ;; Validate complexity
    (asserts! (and (>= complexity u1) (<= complexity u3)) err-invalid-complexity)
    
    ;; Create detailed task
    (map-set tasks { user: caller, task-id: new-task-id }
      {
        title: title,
        description: description,
        complexity: complexity,
        status: status-pending,
        assigned-window: none,
        estimated-duration: estimated-duration,
        actual-duration: none,
        created-at: stacks-block-height,
        assigned-at: none,
        completed-at: none
      }
    )
    
    ;; Update user stats
    (map-set user-stats caller
      (merge user-statistics { total-tasks: (+ (get total-tasks user-statistics) u1) })
    )
    
    (var-set task-counter new-task-id)
    (ok new-task-id)
  )
)

;; Define a cognitive window
(define-public (define-window 
                (window-type uint)
                (start-time uint) 
                (end-time uint) 
                (max-complexity uint)
                (task-capacity uint))
  (let
    (
      (caller tx-sender)
      (new-window-id (+ (var-get window-counter) u1))
      (user-statistics (get-or-create-user-stats caller))
    )
    ;; Validate inputs
    (asserts! (< start-time u1440) err-invalid-window)
    (asserts! (< end-time u1440) err-invalid-window)
    (asserts! (< start-time end-time) err-invalid-window)
    (asserts! (and (>= max-complexity u1) (<= max-complexity u3)) err-invalid-complexity)
    
    ;; Create window
    (map-set cognitive-windows { user: caller, window-id: new-window-id }
      {
        window-type: window-type,
        start-time: start-time,
        end-time: end-time,
        max-complexity: max-complexity,
        task-capacity: task-capacity,
        tasks-assigned: u0,
        active: true
      }
    )
    
    ;; Update user stats
    (map-set user-stats caller
      (merge user-statistics { total-windows: (+ (get total-windows user-statistics) u1) })
    )
    
    (var-set window-counter new-window-id)
    (ok new-window-id)
  )
)

;; Assign task to a specific window
(define-public (assign-task-to-window (task-id uint) (window-id uint))
  (let
    (
      (caller tx-sender)
      (task (unwrap! (map-get? tasks { user: caller, task-id: task-id }) err-not-found))
      (window (unwrap! (map-get? cognitive-windows { user: caller, window-id: window-id }) err-not-found))
    )
    ;; Validate window is active and has capacity
    (asserts! (get active window) err-invalid-window)
    (asserts! (< (get tasks-assigned window) (get task-capacity window)) err-invalid-window)
    
    ;; Validate task complexity fits window
    (asserts! (<= (get complexity task) (get max-complexity window)) err-invalid-complexity)
    
    ;; Update task
    (map-set tasks { user: caller, task-id: task-id }
      (merge task {
        status: status-assigned,
        assigned-window: (some window-id),
        assigned-at: (some stacks-block-height)
      })
    )
    
    ;; Update window
    (map-set cognitive-windows { user: caller, window-id: window-id }
      (merge window {
        tasks-assigned: (+ (get tasks-assigned window) u1)
      })
    )
    
    ;; Create assignment record
    (map-set window-assignments { user: caller, window-id: window-id, task-id: task-id } true)
    
    (ok true)
  )
)

;; Start working on a task
(define-public (start-task (task-id uint))
  (let
    (
      (caller tx-sender)
      (task (unwrap! (map-get? tasks { user: caller, task-id: task-id }) err-not-found))
    )
    ;; Update task status
    (map-set tasks { user: caller, task-id: task-id }
      (merge task { status: status-in-progress })
    )
    
    ;; Initialize metrics
    (map-set task-metrics { user: caller, task-id: task-id }
      {
        started-at: stacks-block-height,
        completed-at: u0,
        cognitive-score: u0,
        difficulty-rating: u0,
        notes: ""
      }
    )
    
    (ok true)
  )
)

;; Complete a task
(define-public (complete-task (task-id uint) (actual-duration uint) (cognitive-score uint))
  (let
    (
      (caller tx-sender)
      (task (unwrap! (map-get? tasks { user: caller, task-id: task-id }) err-not-found))
      (user-statistics (get-or-create-user-stats caller))
      (metrics (unwrap! (map-get? task-metrics { user: caller, task-id: task-id }) err-not-found))
    )
    ;; Update task
    (map-set tasks { user: caller, task-id: task-id }
      (merge task {
        status: status-completed,
        actual-duration: (some actual-duration),
        completed-at: (some stacks-block-height)
      })
    )
    
    ;; Update metrics
    (map-set task-metrics { user: caller, task-id: task-id }
      (merge metrics {
        completed-at: stacks-block-height,
        cognitive-score: cognitive-score
      })
    )
    
    ;; Update user stats
    (map-set user-stats caller
      (merge user-statistics { 
        completed-tasks: (+ (get completed-tasks user-statistics) u1)
      })
    )
    
    (ok true)
  )
)

;; Cancel a task
(define-public (cancel-task (task-id uint))
  (let
    (
      (caller tx-sender)
      (task (unwrap! (map-get? tasks { user: caller, task-id: task-id }) err-not-found))
      (user-statistics (get-or-create-user-stats caller))
    )
    ;; Update task
    (map-set tasks { user: caller, task-id: task-id }
      (merge task { status: status-cancelled })
    )
    
    ;; Update user stats
    (map-set user-stats caller
      (merge user-statistics { 
        cancelled-tasks: (+ (get cancelled-tasks user-statistics) u1)
      })
    )
    
    (ok true)
  )
)

;; Deactivate a window
(define-public (deactivate-window (window-id uint))
  (let
    (
      (caller tx-sender)
      (window (unwrap! (map-get? cognitive-windows { user: caller, window-id: window-id }) err-not-found))
    )
    (map-set cognitive-windows { user: caller, window-id: window-id }
      (merge window { active: false })
    )
    (ok true)
  )
)

;; read only functions
;;

;; Get task details
(define-read-only (get-task (user principal) (task-id uint))
  (ok (map-get? tasks { user: user, task-id: task-id }))
)

;; Get window details
(define-read-only (get-window (user principal) (window-id uint))
  (ok (map-get? cognitive-windows { user: user, window-id: window-id }))
)

;; Get task metrics
(define-read-only (get-task-metrics (user principal) (task-id uint))
  (ok (map-get? task-metrics { user: user, task-id: task-id }))
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats user))
)

;; Check if task is assigned to window
(define-read-only (is-task-in-window (user principal) (window-id uint) (task-id uint))
  (ok (default-to false (map-get? window-assignments { user: user, window-id: window-id, task-id: task-id })))
)

;; Get total task count
(define-read-only (get-task-count)
  (ok (var-get task-counter))
)

;; Get total window count
(define-read-only (get-window-count)
  (ok (var-get window-counter))
)

;; Get tasks by status for user
(define-read-only (get-task-status (user principal) (task-id uint))
  (match (map-get? tasks { user: user, task-id: task-id })
    task (ok (get status task))
    (err err-not-found)
  )
)

;; Check if window has capacity
(define-read-only (window-has-capacity (user principal) (window-id uint))
  (match (map-get? cognitive-windows { user: user, window-id: window-id })
    window (ok (< (get tasks-assigned window) (get task-capacity window)))
    (err err-not-found)
  )
)

;; private functions
;;

;; Get or create user statistics
(define-private (get-or-create-user-stats (user principal))
  (default-to
    {
      total-tasks: u0,
      completed-tasks: u0,
      cancelled-tasks: u0,
      total-windows: u0,
      average-completion-rate: u0
    }
    (map-get? user-stats user)
  )
)
