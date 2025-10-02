;; virtual-office
;; Module to create interactive virtual spaces for team collaboration

;; Token definition for Office Tokens (OFT)
(define-fungible-token office-tokens)

;; Constants for office management
(define-constant MAX-OFFICE-NAME u64)
(define-constant MAX-ROOM-NAME u32)
(define-constant MAX-OFFICE-CAPACITY u100)
(define-constant MAX-ROOMS-PER-OFFICE u50)
(define-constant OFFICE-CREATION-COST u1000)
(define-constant ROOM-CREATION-COST u100)

;; Room types
(define-constant ROOM-TYPE-MEETING u1)
(define-constant ROOM-TYPE-WORKSPACE u2)
(define-constant ROOM-TYPE-SOCIAL u3)
(define-constant ROOM-TYPE-PRIVATE u4)

;; Error constants
(define-constant ERR-NOT-FOUND u404)
(define-constant ERR-UNAUTHORIZED u401)
(define-constant ERR-INVALID-INPUT u400)
(define-constant ERR-OFFICE-FULL u409)
(define-constant ERR-ROOM-OCCUPIED u410)
(define-constant ERR-INSUFFICIENT-BALANCE u402)
(define-constant ERR-ALREADY-JOINED u411)

;; Data variables for system management
(define-data-var contract-owner principal tx-sender)
(define-data-var office-counter uint u0)
(define-data-var room-counter uint u0)
(define-data-var total-active-users uint u0)
(define-data-var platform-revenue uint u0)

;; Office data structure
(define-map offices
  { office-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    description: (string-ascii 256),
    created-at: uint,
    max-capacity: uint,
    current-users: uint,
    is-public: bool,
    office-type: (string-ascii 16),
    background-theme: (string-ascii 32),
    room-count: uint,
    total-sessions: uint,
    is-active: bool
  }
)

;; Room data structure within offices
(define-map rooms
  { room-id: uint }
  {
    office-id: uint,
    name: (string-ascii 32),
    room-type: uint,
    max-capacity: uint,
    current-occupants: uint,
    is-private: bool,
    password-protected: bool,
    created-at: uint,
    last-used: uint,
    total-sessions: uint,
    room-settings: {
      allow-screen-share: bool,
      allow-audio: bool,
      allow-video: bool,
      recording-enabled: bool
    }
  }
)

;; User presence and activity tracking
(define-map user-presence
  { user: principal }
  {
    current-office: (optional uint),
    current-room: (optional uint),
    status: (string-ascii 16),
    joined-at: (optional uint),
    total-session-time: uint,
    last-activity: uint,
    favorite-offices: (list 10 uint)
  }
)

;; Office membership and permissions
(define-map office-members
  { office-id: uint, member: principal }
  {
    role: (string-ascii 16),
    joined-at: uint,
    permissions: {
      can-create-rooms: bool,
      can-moderate: bool,
      can-invite-users: bool,
      can-edit-office: bool
    },
    session-count: uint,
    total-time-spent: uint
  }
)

;; Room occupancy tracking
(define-map room-occupants
  { room-id: uint, occupant: principal }
  {
    joined-at: uint,
    role-in-room: (string-ascii 16),
    is-speaking: bool,
    is-screen-sharing: bool,
    audio-enabled: bool,
    video-enabled: bool
  }
)

;; Office access controls and invitations
(define-map office-invitations
  { office-id: uint, invitee: principal }
  {
    inviter: principal,
    invited-at: uint,
    expires-at: uint,
    role-offered: (string-ascii 16),
    message: (string-ascii 128),
    status: (string-ascii 16)
  }
)

;; Meeting and collaboration session logs
(define-map collaboration-sessions
  { session-id: uint }
  {
    office-id: uint,
    room-id: uint,
    host: principal,
    participants: (list 20 principal),
    started-at: uint,
    ended-at: (optional uint),
    session-type: (string-ascii 16),
    recording-id: (optional (string-ascii 64)),
    meeting-notes: (optional (string-ascii 512))
  }
)

;; Helper functions
(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

(define-private (max (a uint) (b uint))
  (if (>= a b) a b)
)

;; Public function to create a new virtual office
(define-public (create-office (name (string-ascii 64)) (description (string-ascii 256)) (max-capacity uint) (is-public bool))
  (let
    (
      (new-office-id (+ (var-get office-counter) u1))
      (user-balance (ft-get-balance office-tokens tx-sender))
    )
    (begin
      ;; Validate inputs
      (asserts! (> (len name) u0) (err ERR-INVALID-INPUT))
      (asserts! (> (len description) u0) (err ERR-INVALID-INPUT))
      (asserts! (and (> max-capacity u0) (<= max-capacity MAX-OFFICE-CAPACITY)) (err ERR-INVALID-INPUT))
      (asserts! (>= user-balance OFFICE-CREATION-COST) (err ERR-INSUFFICIENT-BALANCE))
      
      ;; Charge office creation fee
      (try! (ft-burn? office-tokens OFFICE-CREATION-COST tx-sender))
      (var-set platform-revenue (+ (var-get platform-revenue) OFFICE-CREATION-COST))
      
      ;; Create the office
      (map-set offices
        { office-id: new-office-id }
        {
          owner: tx-sender,
          name: name,
          description: description,
          created-at: stacks-block-height,
          max-capacity: max-capacity,
          current-users: u0,
          is-public: is-public,
          office-type: "general",
          background-theme: "default",
          room-count: u0,
          total-sessions: u0,
          is-active: true
        }
      )
      
      ;; Set owner as admin member
      (map-set office-members
        { office-id: new-office-id, member: tx-sender }
        {
          role: "admin",
          joined-at: stacks-block-height,
          permissions: {
            can-create-rooms: true,
            can-moderate: true,
            can-invite-users: true,
            can-edit-office: true
          },
          session-count: u0,
          total-time-spent: u0
        }
      )
      
      ;; Update counter
      (var-set office-counter new-office-id)
      
      (ok new-office-id)
    )
  )
)

;; Public function to create a room within an office
(define-public (create-room (office-id uint) (name (string-ascii 32)) (room-type uint) (max-capacity uint) (is-private bool))
  (let
    (
      (new-room-id (+ (var-get room-counter) u1))
      (office-data (unwrap! (map-get? offices { office-id: office-id }) (err ERR-NOT-FOUND)))
      (member-perms (map-get? office-members { office-id: office-id, member: tx-sender }))
    )
    (begin
      ;; Check permissions
      (asserts! (is-some member-perms) (err ERR-UNAUTHORIZED))
      (asserts! (get can-create-rooms (get permissions (unwrap-panic member-perms))) (err ERR-UNAUTHORIZED))
      (asserts! (get is-active office-data) (err ERR-INVALID-INPUT))
      
      ;; Validate inputs
      (asserts! (> (len name) u0) (err ERR-INVALID-INPUT))
      (asserts! (and (>= room-type ROOM-TYPE-MEETING) (<= room-type ROOM-TYPE-PRIVATE)) (err ERR-INVALID-INPUT))
      (asserts! (and (> max-capacity u0) (<= max-capacity u50)) (err ERR-INVALID-INPUT))
      (asserts! (< (get room-count office-data) MAX-ROOMS-PER-OFFICE) (err ERR-OFFICE-FULL))
      
      ;; Create the room
      (map-set rooms
        { room-id: new-room-id }
        {
          office-id: office-id,
          name: name,
          room-type: room-type,
          max-capacity: max-capacity,
          current-occupants: u0,
          is-private: is-private,
          password-protected: false,
          created-at: stacks-block-height,
          last-used: stacks-block-height,
          total-sessions: u0,
          room-settings: {
            allow-screen-share: true,
            allow-audio: true,
            allow-video: true,
            recording-enabled: false
          }
        }
      )
      
      ;; Update office room count
      (map-set offices
        { office-id: office-id }
        (merge office-data {
          room-count: (+ (get room-count office-data) u1)
        })
      )
      
      ;; Update counter
      (var-set room-counter new-room-id)
      
      (ok new-room-id)
    )
  )
)

;; Public function to join an office
(define-public (join-office (office-id uint))
  (let
    (
      (office-data (unwrap! (map-get? offices { office-id: office-id }) (err ERR-NOT-FOUND)))
      (existing-membership (map-get? office-members { office-id: office-id, member: tx-sender }))
      (user-presence-data (default-to 
        {
          current-office: none,
          current-room: none,
          status: "offline",
          joined-at: none,
          total-session-time: u0,
          last-activity: u0,
          favorite-offices: (list)
        }
        (map-get? user-presence { user: tx-sender })
      ))
    )
    (begin
      ;; Check if office exists and is active
      (asserts! (get is-active office-data) (err ERR-NOT-FOUND))
      
      ;; Check capacity
      (asserts! (< (get current-users office-data) (get max-capacity office-data)) (err ERR-OFFICE-FULL))
      
      ;; Check if user is already a member or if office requires invitation
      (if (get is-public office-data)
        ;; Public office - create membership if doesn't exist
        (if (is-none existing-membership)
          (map-set office-members
            { office-id: office-id, member: tx-sender }
            {
              role: "member",
              joined-at: stacks-block-height,
              permissions: {
                can-create-rooms: false,
                can-moderate: false,
                can-invite-users: false,
                can-edit-office: false
              },
              session-count: u1,
              total-time-spent: u0
            }
          )
          ;; Update existing membership session count
          (map-set office-members
            { office-id: office-id, member: tx-sender }
            (merge (unwrap-panic existing-membership) {
              session-count: (+ (get session-count (unwrap-panic existing-membership)) u1)
            })
          )
        )
        ;; Private office - must be member
        (asserts! (is-some existing-membership) (err ERR-UNAUTHORIZED))
      )
      
      ;; Update user presence
      (map-set user-presence
        { user: tx-sender }
        (merge user-presence-data {
          current-office: (some office-id),
          status: "online",
          joined-at: (some stacks-block-height),
          last-activity: stacks-block-height
        })
      )
      
      ;; Update office current users count
      (map-set offices
        { office-id: office-id }
        (merge office-data {
          current-users: (+ (get current-users office-data) u1),
          total-sessions: (+ (get total-sessions office-data) u1)
        })
      )
      
      ;; Update total active users
      (var-set total-active-users (+ (var-get total-active-users) u1))
      
      (ok true)
    )
  )
)

;; Public function to join a specific room in an office
(define-public (join-room (room-id uint))
  (let
    (
      (room-data (unwrap! (map-get? rooms { room-id: room-id }) (err ERR-NOT-FOUND)))
      (office-id (get office-id room-data))
      (user-presence-data (map-get? user-presence { user: tx-sender }))
    )
    (begin
      ;; Check if user is in the office
      (asserts! (is-some user-presence-data) (err ERR-UNAUTHORIZED))
      (asserts! (is-eq (get current-office (unwrap-panic user-presence-data)) (some office-id)) (err ERR-UNAUTHORIZED))
      
      ;; Check room capacity
      (asserts! (< (get current-occupants room-data) (get max-capacity room-data)) (err ERR-ROOM-OCCUPIED))
      
      ;; Check if room is private and user has access
      (if (get is-private room-data)
        (let
          (
            (member-data (map-get? office-members { office-id: office-id, member: tx-sender }))
          )
          (asserts! (is-some member-data) (err ERR-UNAUTHORIZED))
          (asserts! (or 
                      (get can-moderate (get permissions (unwrap-panic member-data)))
                      (is-eq (get role (unwrap-panic member-data)) "admin")
                    ) 
                    (err ERR-UNAUTHORIZED)
          )
        )
        true
      )
      
      ;; Add user to room
      (map-set room-occupants
        { room-id: room-id, occupant: tx-sender }
        {
          joined-at: stacks-block-height,
          role-in-room: "participant",
          is-speaking: false,
          is-screen-sharing: false,
          audio-enabled: true,
          video-enabled: true
        }
      )
      
      ;; Update room occupancy
      (map-set rooms
        { room-id: room-id }
        (merge room-data {
          current-occupants: (+ (get current-occupants room-data) u1),
          last-used: stacks-block-height,
          total-sessions: (+ (get total-sessions room-data) u1)
        })
      )
      
      ;; Update user presence
      (map-set user-presence
        { user: tx-sender }
        (merge (unwrap-panic user-presence-data) {
          current-room: (some room-id),
          last-activity: stacks-block-height
        })
      )
      
      (ok true)
    )
  )
)

;; Public function to leave current room
(define-public (leave-room)
  (let
    (
      (user-presence-data (unwrap! (map-get? user-presence { user: tx-sender }) (err ERR-NOT-FOUND)))
      (current-room (get current-room user-presence-data))
    )
    (begin
      (asserts! (is-some current-room) (err ERR-NOT-FOUND))
      
      (let
        (
          (room-id (unwrap-panic current-room))
          (room-data (unwrap! (map-get? rooms { room-id: room-id }) (err ERR-NOT-FOUND)))
          (occupant-data (map-get? room-occupants { room-id: room-id, occupant: tx-sender }))
        )
        ;; Remove user from room occupants
        (map-delete room-occupants { room-id: room-id, occupant: tx-sender })
        
        ;; Update room occupancy
        (map-set rooms
          { room-id: room-id }
          (merge room-data {
            current-occupants: (- (get current-occupants room-data) u1)
          })
        )
        
        ;; Update user presence
        (map-set user-presence
          { user: tx-sender }
          (merge user-presence-data {
            current-room: none,
            last-activity: stacks-block-height
          })
        )
        
        (ok true)
      )
    )
  )
)

;; Public function to leave current office
(define-public (leave-office)
  (let
    (
      (user-presence-data (unwrap! (map-get? user-presence { user: tx-sender }) (err ERR-NOT-FOUND)))
      (current-office (get current-office user-presence-data))
    )
    (begin
      (asserts! (is-some current-office) (err ERR-NOT-FOUND))
      
      ;; Leave room first if in one
      (if (is-some (get current-room user-presence-data))
        (try! (leave-room))
        true
      )
      
      (let
        (
          (office-id (unwrap-panic current-office))
          (office-data (unwrap! (map-get? offices { office-id: office-id }) (err ERR-NOT-FOUND)))
        )
        ;; Calculate session time
        (let
          (
            (session-duration (- stacks-block-height (unwrap! (get joined-at user-presence-data) (err ERR-INVALID-INPUT))))
            (member-data (map-get? office-members { office-id: office-id, member: tx-sender }))
          )
          ;; Update member session time if they are a member
          (match member-data
            member-info
              (map-set office-members
                { office-id: office-id, member: tx-sender }
                (merge member-info {
                  total-time-spent: (+ (get total-time-spent member-info) session-duration)
                })
              )
            true
          )
          
          ;; Update user presence
          (map-set user-presence
            { user: tx-sender }
            (merge user-presence-data {
              current-office: none,
              current-room: none,
              status: "offline",
              joined-at: none,
              total-session-time: (+ (get total-session-time user-presence-data) session-duration),
              last-activity: stacks-block-height
            })
          )
          
          ;; Update office current users count
          (map-set offices
            { office-id: office-id }
            (merge office-data {
              current-users: (- (get current-users office-data) u1)
            })
          )
          
          ;; Update total active users
          (var-set total-active-users (- (var-get total-active-users) u1))
          
          (ok session-duration)
        )
      )
    )
  )
)

;; Read-only function to get office details
(define-read-only (get-office-details (office-id uint))
  (match (map-get? offices { office-id: office-id })
    office-data (ok office-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get room details
(define-read-only (get-room-details (room-id uint))
  (match (map-get? rooms { room-id: room-id })
    room-data (ok room-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get user presence
(define-read-only (get-user-presence (user principal))
  (match (map-get? user-presence { user: user })
    presence-data (ok presence-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get office members
(define-read-only (get-office-member-info (office-id uint) (member principal))
  (match (map-get? office-members { office-id: office-id, member: member })
    member-data (ok member-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get room occupant info
(define-read-only (get-room-occupant-info (room-id uint) (occupant principal))
  (match (map-get? room-occupants { room-id: room-id, occupant: occupant })
    occupant-data (ok occupant-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-offices: (var-get office-counter),
    total-rooms: (var-get room-counter),
    active-users: (var-get total-active-users),
    platform-revenue: (var-get platform-revenue)
  })
)

