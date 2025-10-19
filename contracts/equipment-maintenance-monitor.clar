;; title: equipment-maintenance-monitor
;; version: 1.0.0
;; summary: Monitor brushes, polish supplies, and seating condition for shoe shine services
;; description: Smart contract for monitoring and managing maintenance of shoe shine equipment across the network

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_MAINTENANCE_NOT_FOUND (err u201))
(define-constant ERR_INVALID_STATUS (err u202))
(define-constant ERR_INVALID_PRIORITY (err u203))
(define-constant ERR_ALREADY_COMPLETED (err u204))
(define-constant ERR_INVALID_EQUIPMENT_TYPE (err u205))

;; Maintenance status constants
(define-constant MAINTENANCE_PENDING u1)
(define-constant MAINTENANCE_IN_PROGRESS u2)
(define-constant MAINTENANCE_COMPLETED u3)
(define-constant MAINTENANCE_CANCELLED u4)

;; Priority constants
(define-constant PRIORITY_LOW u1)
(define-constant PRIORITY_MEDIUM u2)
(define-constant PRIORITY_HIGH u3)
(define-constant PRIORITY_URGENT u4)

;; Equipment type constants
(define-constant EQUIPMENT_CHAIR u1)
(define-constant EQUIPMENT_BRUSH u2)
(define-constant EQUIPMENT_POLISH u3)
(define-constant EQUIPMENT_CLOTH u4)
(define-constant EQUIPMENT_GENERAL u5)

;; data vars
(define-data-var total-maintenance-tasks uint u0)
(define-data-var next-task-id uint u1)
(define-data-var total-completed-tasks uint u0)

;; data maps
(define-map maintenance-tasks
    { task-id: uint }
    {
        station-id: uint,
        equipment-type: uint,
        description: (string-ascii 256),
        priority: uint,
        status: uint,
        created-by: principal,
        assigned-to: (optional principal),
        created-at: uint,
        scheduled-for: uint,
        completed-at: (optional uint),
        estimated-cost: uint,
        actual-cost: (optional uint)
    }
)

(define-map maintenance-schedules
    { station-id: uint, equipment-type: uint }
    {
        last-maintenance: uint,
        next-scheduled: uint,
        maintenance-frequency: uint, ;; in days
        total-maintenance-count: uint,
        average-cost: uint
    }
)

(define-map equipment-health
    { station-id: uint, equipment-type: uint }
    {
        condition-score: uint, ;; 1-100
        usage-hours: uint,
        last-inspection: uint,
        replacement-needed: bool,
        warranty-expiry: (optional uint)
    }
)

(define-map maintenance-personnel
    { technician: principal }
    {
        active: bool,
        specialization: uint, ;; equipment type they specialize in
        total-tasks: uint,
        completion-rate: uint,
        average-rating: uint
    }
)

(define-map supply-inventory
    { station-id: uint, supply-type: (string-ascii 64) }
    {
        current-stock: uint,
        minimum-threshold: uint,
        maximum-capacity: uint,
        unit-cost: uint,
        supplier: (optional principal),
        last-ordered: (optional uint)
    }
)

(define-map task-ratings
    { task-id: uint }
    {
        quality-rating: uint,
        timeliness-rating: uint,
        cost-effectiveness: uint,
        overall-rating: uint,
        feedback: (optional (string-ascii 256))
    }
)

;; public functions
(define-public (create-maintenance-task 
    (station-id uint) 
    (equipment-type uint) 
    (description (string-ascii 256)) 
    (priority uint)
    (scheduled-for uint)
    (estimated-cost uint))
    (let
        (
            (task-id (var-get next-task-id))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (and (>= priority u1) (<= priority u4)) ERR_INVALID_PRIORITY)
        (asserts! (and (>= equipment-type u1) (<= equipment-type u5)) ERR_INVALID_EQUIPMENT_TYPE)
        (map-set maintenance-tasks
            { task-id: task-id }
            {
                station-id: station-id,
                equipment-type: equipment-type,
                description: description,
                priority: priority,
                status: MAINTENANCE_PENDING,
                created-by: tx-sender,
                assigned-to: none,
                created-at: current-time,
                scheduled-for: scheduled-for,
                completed-at: none,
                estimated-cost: estimated-cost,
                actual-cost: none
            }
        )
        (var-set next-task-id (+ task-id u1))
        (var-set total-maintenance-tasks (+ (var-get total-maintenance-tasks) u1))
        (ok task-id)
    )
)

(define-public (assign-maintenance-task (task-id uint) (technician principal))
    (let
        (
            (task-data (unwrap! (map-get? maintenance-tasks { task-id: task-id }) ERR_MAINTENANCE_NOT_FOUND))
            (personnel-data (default-to
                { active: false, specialization: u5, total-tasks: u0, completion-rate: u0, average-rating: u0 }
                (map-get? maintenance-personnel { technician: technician })
            ))
        )
        (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender (get created-by task-data))) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status task-data) MAINTENANCE_PENDING) ERR_INVALID_STATUS)
        (map-set maintenance-tasks
            { task-id: task-id }
            (merge task-data { 
                assigned-to: (some technician),
                status: MAINTENANCE_IN_PROGRESS
            })
        )
        ;; Update personnel task count
        (map-set maintenance-personnel
            { technician: technician }
            (merge personnel-data { 
                total-tasks: (+ (get total-tasks personnel-data) u1),
                active: true
            })
        )
        (ok true)
    )
)

(define-public (complete-maintenance-task (task-id uint) (actual-cost uint))
    (let
        (
            (task-data (unwrap! (map-get? maintenance-tasks { task-id: task-id }) ERR_MAINTENANCE_NOT_FOUND))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
            (assigned-technician (unwrap! (get assigned-to task-data) ERR_UNAUTHORIZED))
        )
        (asserts! (or (is-eq tx-sender assigned-technician) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status task-data) MAINTENANCE_IN_PROGRESS) ERR_INVALID_STATUS)
        (map-set maintenance-tasks
            { task-id: task-id }
            (merge task-data {
                status: MAINTENANCE_COMPLETED,
                completed-at: (some current-time),
                actual-cost: (some actual-cost)
            })
        )
        ;; Update maintenance schedule
        (let
            (
                (schedule-data (default-to
                    { last-maintenance: u0, next-scheduled: u0, maintenance-frequency: u30, total-maintenance-count: u0, average-cost: u0 }
                    (map-get? maintenance-schedules { station-id: (get station-id task-data), equipment-type: (get equipment-type task-data) })
                ))
                (new-count (+ (get total-maintenance-count schedule-data) u1))
                (new-avg-cost (/ (+ (* (get average-cost schedule-data) (get total-maintenance-count schedule-data)) actual-cost) new-count))
            )
            (map-set maintenance-schedules
                { station-id: (get station-id task-data), equipment-type: (get equipment-type task-data) }
                (merge schedule-data {
                    last-maintenance: current-time,
                    next-scheduled: (+ current-time (* (get maintenance-frequency schedule-data) u86400)), ;; 86400 seconds in a day
                    total-maintenance-count: new-count,
                    average-cost: new-avg-cost
                })
            )
        )
        (var-set total-completed-tasks (+ (var-get total-completed-tasks) u1))
        (ok true)
    )
)

(define-public (update-equipment-health 
    (station-id uint) 
    (equipment-type uint) 
    (condition-score uint) 
    (usage-hours uint)
    (replacement-needed bool))
    (let
        (
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (and (>= condition-score u0) (<= condition-score u100)) ERR_INVALID_STATUS)
        (asserts! (and (>= equipment-type u1) (<= equipment-type u5)) ERR_INVALID_EQUIPMENT_TYPE)
        (map-set equipment-health
            { station-id: station-id, equipment-type: equipment-type }
            {
                condition-score: condition-score,
                usage-hours: usage-hours,
                last-inspection: current-time,
                replacement-needed: replacement-needed,
                warranty-expiry: none
            }
        )
        (ok true)
    )
)

(define-public (update-supply-inventory 
    (station-id uint) 
    (supply-type (string-ascii 64)) 
    (current-stock uint)
    (minimum-threshold uint)
    (unit-cost uint))
    (let
        (
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
            (existing-inventory (default-to
                { current-stock: u0, minimum-threshold: u10, maximum-capacity: u100, unit-cost: u0, supplier: none, last-ordered: none }
                (map-get? supply-inventory { station-id: station-id, supply-type: supply-type })
            ))
        )
        (map-set supply-inventory
            { station-id: station-id, supply-type: supply-type }
            (merge existing-inventory {
                current-stock: current-stock,
                minimum-threshold: minimum-threshold,
                unit-cost: unit-cost
            })
        )
        (ok true)
    )
)

(define-public (rate-maintenance-task 
    (task-id uint) 
    (quality-rating uint) 
    (timeliness-rating uint) 
    (cost-effectiveness uint)
    (feedback (optional (string-ascii 256))))
    (let
        (
            (task-data (unwrap! (map-get? maintenance-tasks { task-id: task-id }) ERR_MAINTENANCE_NOT_FOUND))
            (overall-rating (/ (+ quality-rating timeliness-rating cost-effectiveness) u3))
        )
        (asserts! (is-eq (get status task-data) MAINTENANCE_COMPLETED) ERR_INVALID_STATUS)
        (asserts! (and (>= quality-rating u1) (<= quality-rating u5)) ERR_INVALID_STATUS)
        (asserts! (and (>= timeliness-rating u1) (<= timeliness-rating u5)) ERR_INVALID_STATUS)
        (asserts! (and (>= cost-effectiveness u1) (<= cost-effectiveness u5)) ERR_INVALID_STATUS)
        (map-set task-ratings
            { task-id: task-id }
            {
                quality-rating: quality-rating,
                timeliness-rating: timeliness-rating,
                cost-effectiveness: cost-effectiveness,
                overall-rating: overall-rating,
                feedback: feedback
            }
        )
        ;; Update technician's average rating if assigned
        (match (get assigned-to task-data)
            assigned-tech
                (let
                    (
                        (personnel-data (unwrap! (map-get? maintenance-personnel { technician: assigned-tech }) ERR_MAINTENANCE_NOT_FOUND))
                        (total-tasks (get total-tasks personnel-data))
                        (current-avg (get average-rating personnel-data))
                        (new-avg (/ (+ (* current-avg (- total-tasks u1)) overall-rating) total-tasks))
                    )
                    (map-set maintenance-personnel
                        { technician: assigned-tech }
                        (merge personnel-data { average-rating: new-avg })
                    )
                    (ok true)
                )
            (ok true)
        )
    )
)

;; read only functions
(define-read-only (get-maintenance-task (task-id uint))
    (map-get? maintenance-tasks { task-id: task-id })
)

(define-read-only (get-maintenance-schedule (station-id uint) (equipment-type uint))
    (map-get? maintenance-schedules { station-id: station-id, equipment-type: equipment-type })
)

(define-read-only (get-equipment-health (station-id uint) (equipment-type uint))
    (map-get? equipment-health { station-id: station-id, equipment-type: equipment-type })
)

(define-read-only (get-supply-inventory (station-id uint) (supply-type (string-ascii 64)))
    (map-get? supply-inventory { station-id: station-id, supply-type: supply-type })
)

(define-read-only (get-personnel-info (technician principal))
    (map-get? maintenance-personnel { technician: technician })
)

(define-read-only (get-task-rating (task-id uint))
    (map-get? task-ratings { task-id: task-id })
)

(define-read-only (get-total-maintenance-tasks)
    (var-get total-maintenance-tasks)
)

(define-read-only (get-total-completed-tasks)
    (var-get total-completed-tasks)
)

(define-read-only (get-next-task-id)
    (var-get next-task-id)
)

(define-read-only (is-supply-low (station-id uint) (supply-type (string-ascii 64)))
    (match (map-get? supply-inventory { station-id: station-id, supply-type: supply-type })
        inventory-data (<= (get current-stock inventory-data) (get minimum-threshold inventory-data))
        true ;; If no inventory data, assume it's low
    )
)

;; private functions
(define-private (calculate-maintenance-urgency (station-id uint) (equipment-type uint))
    (let
        (
            (health-data (default-to
                { condition-score: u50, usage-hours: u0, last-inspection: u0, replacement-needed: false, warranty-expiry: none }
                (map-get? equipment-health { station-id: station-id, equipment-type: equipment-type })
            ))
            (schedule-data (default-to
                { last-maintenance: u0, next-scheduled: u0, maintenance-frequency: u30, total-maintenance-count: u0, average-cost: u0 }
                (map-get? maintenance-schedules { station-id: station-id, equipment-type: equipment-type })
            ))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (if (get replacement-needed health-data)
            PRIORITY_URGENT
            (if (< (get condition-score health-data) u30)
                PRIORITY_HIGH
                (if (> current-time (get next-scheduled schedule-data))
                    PRIORITY_MEDIUM
                    PRIORITY_LOW
                )
            )
        )
    )
)

