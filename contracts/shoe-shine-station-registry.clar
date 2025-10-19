;; title: shoe-shine-station-registry
;; version: 1.0.0
;; summary: Track shoe shine equipment with condition assessments, supply inventory, and service availability
;; description: Smart contract for managing shoe shine station registry with equipment tracking and service coordination

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_STATION_NOT_FOUND (err u101))
(define-constant ERR_STATION_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_INVALID_CONDITION (err u104))
(define-constant ERR_INSUFFICIENT_SUPPLY (err u105))

;; Station status constants
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_INACTIVE u2)
(define-constant STATUS_MAINTENANCE u3)
(define-constant STATUS_OFFLINE u4)

;; Equipment condition constants
(define-constant CONDITION_EXCELLENT u5)
(define-constant CONDITION_GOOD u4)
(define-constant CONDITION_FAIR u3)
(define-constant CONDITION_POOR u2)
(define-constant CONDITION_BROKEN u1)

;; data vars
(define-data-var total-stations uint u0)
(define-data-var next-station-id uint u1)

;; data maps
(define-map stations
    { station-id: uint }
    {
        owner: principal,
        location: (string-ascii 256),
        status: uint,
        created-at: uint,
        last-updated: uint,
        service-count: uint,
        revenue-total: uint
    }
)

(define-map station-equipment
    { station-id: uint }
    {
        chairs: uint,
        chair-condition: uint,
        brush-sets: uint,
        brush-condition: uint,
        polish-bottles: uint,
        cloth-count: uint,
        equipment-score: uint
    }
)

(define-map station-supplies
    { station-id: uint, supply-type: (string-ascii 64) }
    {
        quantity: uint,
        reorder-level: uint,
        last-restocked: uint,
        cost-per-unit: uint
    }
)

(define-map station-ratings
    { station-id: uint }
    {
        total-ratings: uint,
        average-rating: uint,
        five-star: uint,
        four-star: uint,
        three-star: uint,
        two-star: uint,
        one-star: uint
    }
)

(define-map authorized-operators
    { operator: principal }
    { authorized: bool }
)

;; public functions
(define-public (register-station (location (string-ascii 256)))
    (let
        (
            (station-id (var-get next-station-id))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (map-set stations
            { station-id: station-id }
            {
                owner: tx-sender,
                location: location,
                status: STATUS_ACTIVE,
                created-at: current-time,
                last-updated: current-time,
                service-count: u0,
                revenue-total: u0
            }
        )
        ;; Initialize equipment with default values
        (map-set station-equipment
            { station-id: station-id }
            {
                chairs: u1,
                chair-condition: CONDITION_GOOD,
                brush-sets: u3,
                brush-condition: CONDITION_GOOD,
                polish-bottles: u5,
                cloth-count: u10,
                equipment-score: u80
            }
        )
        ;; Initialize ratings
        (map-set station-ratings
            { station-id: station-id }
            {
                total-ratings: u0,
                average-rating: u0,
                five-star: u0,
                four-star: u0,
                three-star: u0,
                two-star: u0,
                one-star: u0
            }
        )
        (var-set next-station-id (+ station-id u1))
        (var-set total-stations (+ (var-get total-stations) u1))
        (ok station-id)
    )
)

(define-public (update-station-status (station-id uint) (new-status uint))
    (let
        (
            (station-data (unwrap! (map-get? stations { station-id: station-id }) ERR_STATION_NOT_FOUND))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (or (is-eq tx-sender (get owner station-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (and (>= new-status u1) (<= new-status u4)) ERR_INVALID_STATUS)
        (map-set stations
            { station-id: station-id }
            (merge station-data { status: new-status, last-updated: current-time })
        )
        (ok true)
    )
)

(define-public (update-equipment-condition (station-id uint) (equipment-type (string-ascii 32)) (condition uint))
    (let
        (
            (station-data (unwrap! (map-get? stations { station-id: station-id }) ERR_STATION_NOT_FOUND))
            (equipment-data (unwrap! (map-get? station-equipment { station-id: station-id }) ERR_STATION_NOT_FOUND))
        )
        (asserts! (or (is-eq tx-sender (get owner station-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (and (>= condition u1) (<= condition u5)) ERR_INVALID_CONDITION)
        (if (is-eq equipment-type "chairs")
            (map-set station-equipment
                { station-id: station-id }
                (merge equipment-data { chair-condition: condition })
            )
            (if (is-eq equipment-type "brushes")
                (map-set station-equipment
                    { station-id: station-id }
                    (merge equipment-data { brush-condition: condition })
                )
                false
            )
        )
        (ok true)
    )
)

(define-public (restock-supplies (station-id uint) (supply-type (string-ascii 64)) (quantity uint))
    (let
        (
            (station-data (unwrap! (map-get? stations { station-id: station-id }) ERR_STATION_NOT_FOUND))
            (current-supply (default-to 
                { quantity: u0, reorder-level: u10, last-restocked: u0, cost-per-unit: u100 }
                (map-get? station-supplies { station-id: station-id, supply-type: supply-type })
            ))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (or (is-eq tx-sender (get owner station-data)) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (map-set station-supplies
            { station-id: station-id, supply-type: supply-type }
            {
                quantity: (+ (get quantity current-supply) quantity),
                reorder-level: (get reorder-level current-supply),
                last-restocked: current-time,
                cost-per-unit: (get cost-per-unit current-supply)
            }
        )
        (ok true)
    )
)

(define-public (record-service (station-id uint) (service-fee uint) (rating uint))
    (let
        (
            (station-data (unwrap! (map-get? stations { station-id: station-id }) ERR_STATION_NOT_FOUND))
            (rating-data (unwrap! (map-get? station-ratings { station-id: station-id }) ERR_STATION_NOT_FOUND))
            (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        )
        (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_CONDITION)
        ;; Update station service count and revenue
        (map-set stations
            { station-id: station-id }
            (merge station-data {
                service-count: (+ (get service-count station-data) u1),
                revenue-total: (+ (get revenue-total station-data) service-fee),
                last-updated: current-time
            })
        )
        ;; Update ratings
        (let
            (
                (new-total (+ (get total-ratings rating-data) u1))
                (new-rating-counts (if (is-eq rating u5)
                    (merge rating-data { five-star: (+ (get five-star rating-data) u1) })
                    (if (is-eq rating u4)
                        (merge rating-data { four-star: (+ (get four-star rating-data) u1) })
                        (if (is-eq rating u3)
                            (merge rating-data { three-star: (+ (get three-star rating-data) u1) })
                            (if (is-eq rating u2)
                                (merge rating-data { two-star: (+ (get two-star rating-data) u1) })
                                (merge rating-data { one-star: (+ (get one-star rating-data) u1) })
                            )
                        )
                    )
                ))
            )
            (map-set station-ratings
                { station-id: station-id }
                (merge new-rating-counts {
                    total-ratings: new-total,
                    average-rating: (/ (* (+ (* (get five-star new-rating-counts) u5)
                                            (* (get four-star new-rating-counts) u4)
                                            (* (get three-star new-rating-counts) u3)
                                            (* (get two-star new-rating-counts) u2)
                                            (* (get one-star new-rating-counts) u1)) u100) new-total)
                })
            )
        )
        (ok true)
    )
)

;; read only functions
(define-read-only (get-station-info (station-id uint))
    (map-get? stations { station-id: station-id })
)

(define-read-only (get-station-equipment (station-id uint))
    (map-get? station-equipment { station-id: station-id })
)

(define-read-only (get-station-supplies (station-id uint) (supply-type (string-ascii 64)))
    (map-get? station-supplies { station-id: station-id, supply-type: supply-type })
)

(define-read-only (get-station-ratings (station-id uint))
    (map-get? station-ratings { station-id: station-id })
)

(define-read-only (get-total-stations)
    (var-get total-stations)
)

(define-read-only (get-next-station-id)
    (var-get next-station-id)
)

(define-read-only (is-station-active (station-id uint))
    (match (map-get? stations { station-id: station-id })
        station-data (is-eq (get status station-data) STATUS_ACTIVE)
        false
    )
)

;; private functions
(define-private (calculate-equipment-score (station-id uint))
    (match (map-get? station-equipment { station-id: station-id })
        equipment-data
            (let
                (
                    (chair-score (* (get chair-condition equipment-data) u20))
                    (brush-score (* (get brush-condition equipment-data) u30))
                    (supply-score u50) ;; Base supply score
                )
                (+ chair-score brush-score supply-score)
            )
        u0
    )
)

