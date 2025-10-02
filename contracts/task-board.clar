;; task-board
;; Module for managing tasks, deadlines, and progress tracking

;; Token definition for Team Productivity Tokens (TPT)
(define-fungible-token team-productivity-tokens)

;; Constants for task management
(define-constant MAX-TASK-TITLE u64)
(define-constant MAX-DESCRIPTION u256)
(define-constant MAX-SUBTASKS u20)
(define-constant TASK-REWARD u100)
(define-constant MILESTONE-BONUS u500)

;; Task priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Error constants
(define-constant ERR-NOT-FOUND u404)
(define-constant ERR-UNAUTHORIZED u401)
(define-constant ERR-INVALID-INPUT u400)
(define-constant ERR-TASK-CLOSED u409)
(define-constant ERR-DEADLINE-PASSED u410)
(define-constant ERR-INSUFFICIENT-PERMISSIONS u403)

;; Data variables for system management
(define-data-var contract-owner principal tx-sender)
(define-data-var project-counter uint u0)
(define-data-var task-counter uint u0)
(define-data-var total-tokens-distributed uint u0)

;; Project data structure
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    title: (string-ascii 64),
    description: (string-ascii 256),
    created-at: uint,
    deadline: uint,
    status: (string-ascii 16),
    budget: uint,
    team-members: (list 20 principal),
    completed-tasks: uint,
    total-tasks: uint,
    is-active: bool
  }
)

;; Task data structure
(define-map tasks
  { task-id: uint }
  {
    project-id: uint,
    assignee: (optional principal),
    creator: principal,
    title: (string-ascii 64),
    description: (string-ascii 256),
    status: (string-ascii 16),
    priority: uint,
    created-at: uint,
    deadline: uint,
    estimated-hours: uint,
    actual-hours: uint,
    dependencies: (list 10 uint),
    subtasks: (list 10 uint),
    tags: (list 5 (string-ascii 16)),
    is-milestone: bool,
    completion-proof: (optional (string-ascii 128))
  }
)

;; Team member roles and permissions
(define-map team-permissions
  { project-id: uint, member: principal }
  {
    role: (string-ascii 16),
    can-create-tasks: bool,
    can-assign-tasks: bool,
    can-edit-project: bool,
    can-approve-tasks: bool,
    joined-at: uint
  }
)

;; Task assignments and work tracking
(define-map task-assignments
  { task-id: uint, assignee: principal }
  {
    assigned-at: uint,
    accepted-at: (optional uint),
    started-at: (optional uint),
    completed-at: (optional uint),
    hours-logged: uint,
    status-updates: (list 10 (string-ascii 32))
  }
)

;; Project analytics and metrics
(define-map project-analytics
  { project-id: uint }
  {
    total-hours-logged: uint,
    average-task-completion: uint,
    overdue-tasks: uint,
    team-productivity-score: uint,
    milestone-completion-rate: uint,
    last-updated: uint
  }
)

;; Task comments and collaboration
(define-map task-comments
  { task-id: uint, comment-id: uint }
  {
    author: principal,
    content: (string-ascii 256),
    timestamp: uint,
    comment-type: (string-ascii 16)
  }
)

;; Helper functions
(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

(define-private (max (a uint) (b uint))
  (if (>= a b) a b)
)

;; Public function to create a new project
(define-public (create-project (title (string-ascii 64)) (description (string-ascii 256)) (deadline-days uint))
  (let
    (
      (new-project-id (+ (var-get project-counter) u1))
      (deadline-block (+ stacks-block-height (* deadline-days u144)))
    )
    (begin
      ;; Validate inputs
      (asserts! (> (len title) u0) (err ERR-INVALID-INPUT))
      (asserts! (> (len description) u0) (err ERR-INVALID-INPUT))
      (asserts! (> deadline-days u0) (err ERR-INVALID-INPUT))
      
      ;; Create the project
      (map-set projects
        { project-id: new-project-id }
        {
          owner: tx-sender,
          title: title,
          description: description,
          created-at: stacks-block-height,
          deadline: deadline-block,
          status: "planning",
          budget: u0,
          team-members: (list tx-sender),
          completed-tasks: u0,
          total-tasks: u0,
          is-active: true
        }
      )
      
      ;; Set owner permissions
      (map-set team-permissions
        { project-id: new-project-id, member: tx-sender }
        {
          role: "owner",
          can-create-tasks: true,
          can-assign-tasks: true,
          can-edit-project: true,
          can-approve-tasks: true,
          joined-at: stacks-block-height
        }
      )
      
      ;; Initialize project analytics
      (map-set project-analytics
        { project-id: new-project-id }
        {
          total-hours-logged: u0,
          average-task-completion: u0,
          overdue-tasks: u0,
          team-productivity-score: u100,
          milestone-completion-rate: u0,
          last-updated: stacks-block-height
        }
      )
      
      ;; Update project counter
      (var-set project-counter new-project-id)
      
      (ok new-project-id)
    )
  )
)

;; Public function to create a new task
(define-public (create-task (project-id uint) (title (string-ascii 64)) (description (string-ascii 256)) (deadline-days uint) (priority uint))
  (let
    (
      (new-task-id (+ (var-get task-counter) u1))
      (project-data (unwrap! (map-get? projects { project-id: project-id }) (err ERR-NOT-FOUND)))
      (deadline-block (+ stacks-block-height (* deadline-days u144)))
      (permissions (map-get? team-permissions { project-id: project-id, member: tx-sender }))
    )
    (begin
      ;; Check permissions
      (asserts! (is-some permissions) (err ERR-UNAUTHORIZED))
      (asserts! (get can-create-tasks (unwrap-panic permissions)) (err ERR-INSUFFICIENT-PERMISSIONS))
      (asserts! (get is-active project-data) (err ERR-TASK-CLOSED))
      
      ;; Validate inputs
      (asserts! (> (len title) u0) (err ERR-INVALID-INPUT))
      (asserts! (> (len description) u0) (err ERR-INVALID-INPUT))
      (asserts! (and (>= priority PRIORITY-LOW) (<= priority PRIORITY-CRITICAL)) (err ERR-INVALID-INPUT))
      (asserts! (> deadline-days u0) (err ERR-INVALID-INPUT))
      
      ;; Create the task
      (map-set tasks
        { task-id: new-task-id }
        {
          project-id: project-id,
          assignee: none,
          creator: tx-sender,
          title: title,
          description: description,
          status: "open",
          priority: priority,
          created-at: stacks-block-height,
          deadline: deadline-block,
          estimated-hours: u0,
          actual-hours: u0,
          dependencies: (list),
          subtasks: (list),
          tags: (list),
          is-milestone: false,
          completion-proof: none
        }
      )
      
      ;; Update project task count
      (map-set projects
        { project-id: project-id }
        (merge project-data {
          total-tasks: (+ (get total-tasks project-data) u1)
        })
      )
      
      ;; Update task counter
      (var-set task-counter new-task-id)
      
      (ok new-task-id)
    )
  )
)

;; Public function to assign a task
(define-public (assign-task (task-id uint) (assignee principal))
  (let
    (
      (task-data (unwrap! (map-get? tasks { task-id: task-id }) (err ERR-NOT-FOUND)))
      (project-id (get project-id task-data))
      (permissions (map-get? team-permissions { project-id: project-id, member: tx-sender }))
      (assignee-permissions (map-get? team-permissions { project-id: project-id, member: assignee }))
    )
    (begin
      ;; Check permissions
      (asserts! (is-some permissions) (err ERR-UNAUTHORIZED))
      (asserts! (get can-assign-tasks (unwrap-panic permissions)) (err ERR-INSUFFICIENT-PERMISSIONS))
      (asserts! (is-some assignee-permissions) (err ERR-UNAUTHORIZED))
      (asserts! (is-eq (get status task-data) "open") (err ERR-TASK-CLOSED))
      
      ;; Update task with assignee
      (map-set tasks
        { task-id: task-id }
        (merge task-data {
          assignee: (some assignee),
          status: "assigned"
        })
      )
      
      ;; Create assignment record
      (map-set task-assignments
        { task-id: task-id, assignee: assignee }
        {
          assigned-at: stacks-block-height,
          accepted-at: none,
          started-at: none,
          completed-at: none,
          hours-logged: u0,
          status-updates: (list)
        }
      )
      
      (ok true)
    )
  )
)

;; Public function to update task status
(define-public (update-task-status (task-id uint) (new-status (string-ascii 16)))
  (let
    (
      (task-data (unwrap! (map-get? tasks { task-id: task-id }) (err ERR-NOT-FOUND)))
      (assignee (get assignee task-data))
      (project-id (get project-id task-data))
    )
    (begin
      ;; Check if user is the assignee or has permissions
      (asserts! 
        (or 
          (and (is-some assignee) (is-eq tx-sender (unwrap-panic assignee)))
          (match (map-get? team-permissions { project-id: project-id, member: tx-sender })
            perms (get can-approve-tasks perms)
            false
          )
        ) 
        (err ERR-UNAUTHORIZED)
      )
      
      ;; Update task status
      (map-set tasks
        { task-id: task-id }
        (merge task-data { status: new-status })
      )
      
      ;; Update assignment record if assignee exists
      (match assignee
        assignee-principal
          (match (map-get? task-assignments { task-id: task-id, assignee: assignee-principal })
            assignment-data
              (map-set task-assignments
                { task-id: task-id, assignee: assignee-principal }
                (merge assignment-data
                  (if (is-eq new-status "in-progress")
                    { 
                      started-at: (some stacks-block-height),
                      completed-at: (get completed-at assignment-data)
                    }
                    (if (is-eq new-status "completed")
                      { 
                        started-at: (get started-at assignment-data),
                        completed-at: (some stacks-block-height) 
                      }
                      { 
                        started-at: (get started-at assignment-data),
                        completed-at: (get completed-at assignment-data)
                      }
                    )
                  )
                )
              )
            true
          )
        true
      )
      
      ;; Update project completion metrics if task is completed
      (if (is-eq new-status "completed")
        (update-project-completion-stats project-id)
        true
      )
      
      (ok true)
    )
  )
)

;; Public function to log work hours
(define-public (log-work-hours (task-id uint) (hours uint))
  (let
    (
      (task-data (unwrap! (map-get? tasks { task-id: task-id }) (err ERR-NOT-FOUND)))
      (assignee (get assignee task-data))
    )
    (begin
      ;; Check if user is the assignee
      (asserts! (and (is-some assignee) (is-eq tx-sender (unwrap-panic assignee))) (err ERR-UNAUTHORIZED))
      (asserts! (> hours u0) (err ERR-INVALID-INPUT))
      
      ;; Update task with logged hours
      (map-set tasks
        { task-id: task-id }
        (merge task-data {
          actual-hours: (+ (get actual-hours task-data) hours)
        })
      )
      
      ;; Update assignment record
      (match (map-get? task-assignments { task-id: task-id, assignee: (unwrap-panic assignee) })
        assignment-data
          (map-set task-assignments
            { task-id: task-id, assignee: (unwrap-panic assignee) }
            (merge assignment-data {
              hours-logged: (+ (get hours-logged assignment-data) hours)
            })
          )
        true
      )
      
      ;; Distribute work tokens as reward
      (try! (ft-mint? team-productivity-tokens (* hours u10) tx-sender))
      (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) (* hours u10)))
      
      (ok hours)
    )
  )
)

;; Public function to add team member to project
(define-public (add-team-member (project-id uint) (member principal) (role (string-ascii 16)))
  (let
    (
      (project-data (unwrap! (map-get? projects { project-id: project-id }) (err ERR-NOT-FOUND)))
      (permissions (map-get? team-permissions { project-id: project-id, member: tx-sender }))
    )
    (begin
      ;; Check if sender has project edit permissions
      (asserts! (is-some permissions) (err ERR-UNAUTHORIZED))
      (asserts! (get can-edit-project (unwrap-panic permissions)) (err ERR-INSUFFICIENT-PERMISSIONS))
      
      ;; Add member to project
      (map-set projects
        { project-id: project-id }
        (merge project-data {
          team-members: (unwrap! (as-max-len? (append (get team-members project-data) member) u20) (err ERR-INVALID-INPUT))
        })
      )
      
      ;; Set member permissions based on role
      (map-set team-permissions
        { project-id: project-id, member: member }
        {
          role: role,
          can-create-tasks: (not (is-eq role "viewer")),
          can-assign-tasks: (or (is-eq role "manager") (is-eq role "owner")),
          can-edit-project: (is-eq role "owner"),
          can-approve-tasks: (or (is-eq role "manager") (is-eq role "owner")),
          joined-at: stacks-block-height
        }
      )
      
      (ok true)
    )
  )
)

;; Read-only function to get project details
(define-read-only (get-project-details (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project-data (ok project-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get task details
(define-read-only (get-task-details (task-id uint))
  (match (map-get? tasks { task-id: task-id })
    task-data (ok task-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get project analytics
(define-read-only (get-project-analytics (project-id uint))
  (match (map-get? project-analytics { project-id: project-id })
    analytics-data (ok analytics-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to get user's token balance
(define-read-only (get-token-balance (user principal))
  (ok (ft-get-balance team-productivity-tokens user))
)

;; Read-only function to get team member permissions
(define-read-only (get-team-permissions (project-id uint) (member principal))
  (match (map-get? team-permissions { project-id: project-id, member: member })
    permissions-data (ok permissions-data)
    (err ERR-NOT-FOUND)
  )
)

;; Read-only function to check if task is overdue
(define-read-only (is-task-overdue (task-id uint))
  (match (map-get? tasks { task-id: task-id })
    task-data
      (ok {
        task-id: task-id,
        is-overdue: (and 
                      (not (is-eq (get status task-data) "completed"))
                      (> stacks-block-height (get deadline task-data))
                    ),
        days-overdue: (if (> stacks-block-height (get deadline task-data))
                        (/ (- stacks-block-height (get deadline task-data)) u144)
                        u0
                      )
      })
    (err ERR-NOT-FOUND)
  )
)

;; Private function to update project completion statistics
(define-private (update-project-completion-stats (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project-data
      (let
        (
          (new-completed-count (+ (get completed-tasks project-data) u1))
        )
        (map-set projects
          { project-id: project-id }
          (merge project-data {
            completed-tasks: new-completed-count,
            status: (if (is-eq new-completed-count (get total-tasks project-data))
                      "completed"
                      "in-progress"
                    )
          })
        )
      )
    false
  )
)

