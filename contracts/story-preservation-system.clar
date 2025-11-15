;; Story Preservation System
;; A comprehensive contract for managing community story collection, archiving, and preservation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-category (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-story-archived (err u106))

;; Data Variables
(define-data-var story-count uint u0)
(define-data-var curator-count uint u0)
(define-data-var category-count uint u0)

;; Data Maps
(define-map stories
  uint
  {
    author: principal,
    title: (string-ascii 100),
    content-hash: (string-ascii 64),
    category-id: uint,
    timestamp: uint,
    cultural-context: (string-ascii 200),
    is-featured: bool,
    is-archived: bool,
    view-count: uint,
    engagement-score: uint
  }
)

(define-map story-metadata
  uint
  {
    tags: (list 5 (string-ascii 20)),
    multimedia-refs: (list 3 (string-ascii 100)),
    generation-link: (optional uint),
    preservation-priority: uint
  }
)

(define-map curators principal bool)

(define-map categories
  uint
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    story-count: uint
  }
)

(define-map user-stories principal (list 100 uint))
(define-map story-ratings { story-id: uint, user: principal } uint)
(define-map featured-stories uint bool)

;; Private Functions
(define-private (is-curator (user principal))
  (default-to false (map-get? curators user))
)

(define-private (is-story-author (story-id uint) (user principal))
  (match (map-get? stories story-id)
    story (is-eq (get author story) user)
    false
  )
)

;; Public Functions - Curator Management
(define-public (add-curator (curator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-curator curator)) err-already-exists)
    (map-set curators curator true)
    (var-set curator-count (+ (var-get curator-count) u1))
    (ok true)
  )
)

(define-public (remove-curator (curator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-curator curator) err-not-found)
    (map-delete curators curator)
    (var-set curator-count (- (var-get curator-count) u1))
    (ok true)
  )
)

;; Public Functions - Category Management
(define-public (create-category (name (string-ascii 50)) (description (string-ascii 200)))
  (let
    (
      (new-category-id (+ (var-get category-count) u1))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-curator tx-sender)) err-unauthorized)
    (map-set categories new-category-id {
      name: name,
      description: description,
      story-count: u0
    })
    (var-set category-count new-category-id)
    (ok new-category-id)
  )
)

;; Public Functions - Story Management
(define-public (submit-story 
    (title (string-ascii 100))
    (content-hash (string-ascii 64))
    (category-id uint)
    (cultural-context (string-ascii 200))
    (tags (list 5 (string-ascii 20)))
    (multimedia-refs (list 3 (string-ascii 100)))
  )
  (let
    (
      (new-story-id (+ (var-get story-count) u1))
      (current-stories (default-to (list) (map-get? user-stories tx-sender)))
    )
    (asserts! (is-some (map-get? categories category-id)) err-invalid-category)
    
    ;; Create story record
    (map-set stories new-story-id {
      author: tx-sender,
      title: title,
      content-hash: content-hash,
      category-id: category-id,
      timestamp: stacks-block-height,
      cultural-context: cultural-context,
      is-featured: false,
      is-archived: false,
      view-count: u0,
      engagement-score: u0
    })
    
    ;; Create story metadata
    (map-set story-metadata new-story-id {
      tags: tags,
      multimedia-refs: multimedia-refs,
      generation-link: none,
      preservation-priority: u1
    })
    
    ;; Update user stories list
    (map-set user-stories tx-sender (unwrap-panic (as-max-len? (append current-stories new-story-id) u100)))
    
    ;; Update category story count
    (match (map-get? categories category-id)
      category (map-set categories category-id (merge category { story-count: (+ (get story-count category) u1) }))
      false
    )
    
    (var-set story-count new-story-id)
    (ok new-story-id)
  )
)

(define-public (feature-story (story-id uint))
  (begin
    (asserts! (is-curator tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    
    (match (map-get? stories story-id)
      story
      (begin
        (map-set stories story-id (merge story { is-featured: true }))
        (map-set featured-stories story-id true)
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (unfeature-story (story-id uint))
  (begin
    (asserts! (is-curator tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    
    (match (map-get? stories story-id)
      story
      (begin
        (map-set stories story-id (merge story { is-featured: false }))
        (map-delete featured-stories story-id)
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (archive-story (story-id uint))
  (begin
    (asserts! (or (is-curator tx-sender) (is-story-author story-id tx-sender)) err-unauthorized)
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    
    (match (map-get? stories story-id)
      story
      (begin
        (asserts! (not (get is-archived story)) err-story-archived)
        (map-set stories story-id (merge story { is-archived: true }))
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (rate-story (story-id uint) (rating uint))
  (begin
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    (asserts! (and (>= rating u1) (<= rating u5)) (err u107))
    
    (map-set story-ratings { story-id: story-id, user: tx-sender } rating)
    
    ;; Update engagement score
    (match (map-get? stories story-id)
      story
      (begin
        (map-set stories story-id (merge story { 
          engagement-score: (+ (get engagement-score story) rating)
        }))
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (increment-view-count (story-id uint))
  (begin
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    
    (match (map-get? stories story-id)
      story
      (begin
        (map-set stories story-id (merge story { 
          view-count: (+ (get view-count story) u1)
        }))
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (link-generation (story-id uint) (linked-story-id uint))
  (begin
    (asserts! (is-story-author story-id tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    (asserts! (is-some (map-get? stories linked-story-id)) err-not-found)
    
    (match (map-get? story-metadata story-id)
      metadata
      (begin
        (map-set story-metadata story-id (merge metadata { 
          generation-link: (some linked-story-id)
        }))
        (ok true)
      )
      err-not-found
    )
  )
)

(define-public (update-preservation-priority (story-id uint) (priority uint))
  (begin
    (asserts! (is-curator tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? stories story-id)) err-not-found)
    (asserts! (and (>= priority u1) (<= priority u5)) (err u108))
    
    (match (map-get? story-metadata story-id)
      metadata
      (begin
        (map-set story-metadata story-id (merge metadata { 
          preservation-priority: priority
        }))
        (ok true)
      )
      err-not-found
    )
  )
)

;; Read-Only Functions
(define-read-only (get-story (story-id uint))
  (map-get? stories story-id)
)

(define-read-only (get-story-metadata (story-id uint))
  (map-get? story-metadata story-id)
)

(define-read-only (get-category (category-id uint))
  (map-get? categories category-id)
)

(define-read-only (get-user-stories (user principal))
  (default-to (list) (map-get? user-stories user))
)

(define-read-only (get-story-rating (story-id uint) (user principal))
  (map-get? story-ratings { story-id: story-id, user: user })
)

(define-read-only (is-story-featured (story-id uint))
  (default-to false (map-get? featured-stories story-id))
)

(define-read-only (is-user-curator (user principal))
  (is-curator user)
)

(define-read-only (get-total-stories)
  (var-get story-count)
)

(define-read-only (get-total-curators)
  (var-get curator-count)
)

(define-read-only (get-total-categories)
  (var-get category-count)
)

(define-read-only (get-contract-owner)
  contract-owner
)

;; title: story-preservation-system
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

