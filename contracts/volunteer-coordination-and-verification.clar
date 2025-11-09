;; Volunteer Coordination and Verification Contract
;; Manages volunteer registration, skill verification, and deployment coordination

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-skill (err u204))
(define-constant err-already-deployed (err u205))
(define-constant err-not-qualified (err u206))
(define-constant err-inactive-volunteer (err u207))

;; Skill type constants
(define-constant skill-medical u1)
(define-constant skill-search-rescue u2)
(define-constant skill-logistics u3)
(define-constant skill-communication u4)
(define-constant skill-construction u5)
(define-constant skill-counseling u6)
(define-constant skill-technical u7)
(define-constant skill-transport u8)

;; Qualification levels
(define-constant qual-basic u1)
(define-constant qual-intermediate u2)
(define-constant qual-advanced u3)
(define-constant qual-expert u4)

;; Deployment status
(define-constant status-available "available")
(define-constant status-deployed "deployed")
(define-constant status-completed "completed")
(define-constant status-standby "standby")

;; Data Variables
(define-data-var volunteer-counter uint u0)
(define-data-var task-counter uint u0)
(define-data-var deployment-counter uint u0)
(define-data-var total-volunteers uint u0)
(define-data-var total-deployments uint u0)

;; Data Maps

;; Volunteer profiles
(define-map volunteers
  principal
  {
    name: (string-ascii 50),
    skills: (list 10 uint),
    qualification-level: uint,
    location: (string-ascii 100),
    availability: bool,
    reputation-score: uint,
    total-missions: uint,
    registration-time: uint,
    verified: bool
  }
)

;; Volunteer skill certifications
(define-map skill-certifications
  { volunteer: principal, skill: uint }
  {
    certified: bool,
    certifier: principal,
    certification-date: uint,
    expiry-date: uint,
    credential-hash: (string-ascii 64)
  }
)

;; Relief tasks needing volunteers
(define-map relief-tasks
  uint
  {
    disaster-location: (string-ascii 100),
    required-skill: uint,
    min-qualification: uint,
    volunteers-needed: uint,
    volunteers-assigned: uint,
    description: (string-ascii 200),
    urgency: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Volunteer deployments
(define-map deployments
  uint
  {
    volunteer: principal,
    task-id: uint,
    deployment-date: uint,
    expected-duration: uint,
    status: (string-ascii 20),
    performance-rating: uint,
    completion-date: (optional uint)
  }
)

;; Volunteer reputation history
(define-map reputation-records
  { volunteer: principal, mission-id: uint }
  {
    rating: uint,
    feedback: (string-ascii 200),
    reviewer: principal,
    timestamp: uint
  }
)

;; Authorized credential verifiers
(define-map credential-verifiers principal bool)

;; Volunteer availability by location
(define-map location-availability
  (string-ascii 100)
  { available-count: uint, deployed-count: uint }
)

;; Community support groups
(define-map support-communities
  uint
  {
    name: (string-ascii 50),
    member-count: uint,
    coordinator: principal,
    active: bool
  }
)

;; Community membership
(define-map community-members
  { community-id: uint, member: principal }
  { joined-at: uint, active: bool }
)

;; Public Functions

;; Register as a volunteer
(define-public (register-volunteer (name (string-ascii 50)) (location (string-ascii 100)) (skills (list 10 uint)))
  (let
    (
      (volunteer tx-sender)
    )
    (asserts! (is-none (map-get? volunteers volunteer)) err-already-exists)
    (map-set volunteers volunteer {
      name: name,
      skills: skills,
      qualification-level: qual-basic,
      location: location,
      availability: true,
      reputation-score: u50,
      total-missions: u0,
      registration-time: stacks-block-height,
      verified: false
    })
    (var-set total-volunteers (+ (var-get total-volunteers) u1))
    (ok true)
  )
)

;; Authorize credential verifier
(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set credential-verifiers verifier true))
  )
)

;; Certify volunteer skill
(define-public (certify-skill (volunteer principal) (skill uint) (credential-hash (string-ascii 64)) (validity-period uint))
  (let
    (
      (is-authorized (default-to false (map-get? credential-verifiers tx-sender)))
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
    )
    (asserts! is-authorized err-unauthorized)
    (asserts! (and (>= skill skill-medical) (<= skill skill-transport)) err-invalid-skill)
    
    (map-set skill-certifications
      { volunteer: volunteer, skill: skill }
      {
        certified: true,
        certifier: tx-sender,
        certification-date: stacks-block-height,
        expiry-date: (+ stacks-block-height validity-period),
        credential-hash: credential-hash
      }
    )
    
    (map-set volunteers volunteer
      (merge volunteer-profile { verified: true })
    )
    (ok true)
  )
)

;; Create relief task
(define-public (create-relief-task 
    (location (string-ascii 100))
    (required-skill uint)
    (min-qualification uint)
    (volunteers-needed uint)
    (description (string-ascii 200))
    (urgency uint)
  )
  (let
    (
      (task-id (+ (var-get task-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set relief-tasks task-id {
      disaster-location: location,
      required-skill: required-skill,
      min-qualification: min-qualification,
      volunteers-needed: volunteers-needed,
      volunteers-assigned: u0,
      description: description,
      urgency: urgency,
      status: status-available,
      created-at: stacks-block-height
    })
    (var-set task-counter task-id)
    (ok task-id)
  )
)

;; Volunteer for a task
(define-public (volunteer-for-task (task-id uint))
  (let
    (
      (volunteer tx-sender)
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
      (task (unwrap! (map-get? relief-tasks task-id) err-not-found))
      (deployment-id (+ (var-get deployment-counter) u1))
    )
    (asserts! (get availability volunteer-profile) err-inactive-volunteer)
    (asserts! (get verified volunteer-profile) err-not-qualified)
    (asserts! (< (get volunteers-assigned task) (get volunteers-needed task)) err-already-deployed)
    
    (map-set deployments deployment-id {
      volunteer: volunteer,
      task-id: task-id,
      deployment-date: stacks-block-height,
      expected-duration: u1000,
      status: status-deployed,
      performance-rating: u0,
      completion-date: none
    })
    
    (map-set relief-tasks task-id
      (merge task { volunteers-assigned: (+ (get volunteers-assigned task) u1) })
    )
    
    (map-set volunteers volunteer
      (merge volunteer-profile {
        availability: false,
        total-missions: (+ (get total-missions volunteer-profile) u1)
      })
    )
    
    (var-set deployment-counter deployment-id)
    (var-set total-deployments (+ (var-get total-deployments) u1))
    (ok deployment-id)
  )
)

;; Complete deployment
(define-public (complete-deployment (deployment-id uint))
  (let
    (
      (deployment (unwrap! (map-get? deployments deployment-id) err-not-found))
      (volunteer (get volunteer deployment))
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender volunteer)) err-unauthorized)
    
    (map-set deployments deployment-id
      (merge deployment {
        status: status-completed,
        completion-date: (some stacks-block-height)
      })
    )
    
    (map-set volunteers volunteer
      (merge volunteer-profile { availability: true })
    )
    (ok true)
  )
)

;; Rate volunteer performance
(define-public (rate-volunteer (deployment-id uint) (rating uint) (feedback (string-ascii 200)))
  (let
    (
      (deployment (unwrap! (map-get? deployments deployment-id) err-not-found))
      (volunteer (get volunteer deployment))
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
      (mission-id (get total-missions volunteer-profile))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-skill)
    
    (map-set deployments deployment-id
      (merge deployment { performance-rating: rating })
    )
    
    (map-set reputation-records
      { volunteer: volunteer, mission-id: mission-id }
      {
        rating: rating,
        feedback: feedback,
        reviewer: tx-sender,
        timestamp: stacks-block-height
      }
    )
    
    (let
      (
        (current-score (get reputation-score volunteer-profile))
        (new-score (/ (+ (* current-score u9) (* rating u20)) u10))
      )
      (map-set volunteers volunteer
        (merge volunteer-profile { reputation-score: new-score })
      )
    )
    (ok true)
  )
)

;; Update volunteer availability
(define-public (update-availability (available bool))
  (let
    (
      (volunteer tx-sender)
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
    )
    (ok (map-set volunteers volunteer
      (merge volunteer-profile { availability: available })
    ))
  )
)

;; Create support community
(define-public (create-support-community (name (string-ascii 50)) (community-id uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set support-communities community-id {
      name: name,
      member-count: u0,
      coordinator: tx-sender,
      active: true
    }))
  )
)

;; Join support community
(define-public (join-community (community-id uint))
  (let
    (
      (member tx-sender)
      (community (unwrap! (map-get? support-communities community-id) err-not-found))
      (volunteer-profile (unwrap! (map-get? volunteers member) err-not-found))
    )
    (asserts! (is-none (map-get? community-members { community-id: community-id, member: member })) err-already-exists)
    
    (map-set community-members
      { community-id: community-id, member: member }
      { joined-at: stacks-block-height, active: true }
    )
    
    (ok (map-set support-communities community-id
      (merge community { member-count: (+ (get member-count community) u1) })
    ))
  )
)

;; Update volunteer qualification level
(define-public (upgrade-qualification (volunteer principal) (new-level uint))
  (let
    (
      (volunteer-profile (unwrap! (map-get? volunteers volunteer) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (>= new-level qual-basic) (<= new-level qual-expert)) err-invalid-skill)
    (ok (map-set volunteers volunteer
      (merge volunteer-profile { qualification-level: new-level })
    ))
  )
)

;; Read-Only Functions

;; Get volunteer profile
(define-read-only (get-volunteer (volunteer principal))
  (ok (unwrap! (map-get? volunteers volunteer) err-not-found))
)

;; Get task details
(define-read-only (get-task (task-id uint))
  (ok (unwrap! (map-get? relief-tasks task-id) err-not-found))
)

;; Get deployment details
(define-read-only (get-deployment (deployment-id uint))
  (ok (unwrap! (map-get? deployments deployment-id) err-not-found))
)

;; Check skill certification
(define-read-only (is-skill-certified (volunteer principal) (skill uint))
  (ok (map-get? skill-certifications { volunteer: volunteer, skill: skill }))
)

;; Get volunteer reputation
(define-read-only (get-reputation (volunteer principal) (mission-id uint))
  (ok (map-get? reputation-records { volunteer: volunteer, mission-id: mission-id }))
)

;; Check if verifier is authorized
(define-read-only (is-verifier-authorized (verifier principal))
  (ok (default-to false (map-get? credential-verifiers verifier)))
)

;; Get total volunteers
(define-read-only (get-total-volunteers)
  (ok (var-get total-volunteers))
)

;; Get total deployments
(define-read-only (get-total-deployments)
  (ok (var-get total-deployments))
)

;; Get task counter
(define-read-only (get-task-count)
  (ok (var-get task-counter))
)

;; Get community details
(define-read-only (get-community (community-id uint))
  (ok (unwrap! (map-get? support-communities community-id) err-not-found))
)

;; Check community membership
(define-read-only (is-community-member (community-id uint) (member principal))
  (ok (map-get? community-members { community-id: community-id, member: member }))
)

