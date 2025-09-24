;; Corporate Document Vault Contract
;; This contract manages secure document storage and employee access for corporate environments on Stacks

;; Constants
(define-constant ERR-NOT-EXECUTIVE (err u100))
(define-constant ERR-DOCUMENT-NOT-FOUND (err u101))
(define-constant ERR-INVALID-SECURITY-LEVEL (err u102))
(define-constant ERR-FILE-EXISTS (err u103))
(define-constant ERR-CLEARANCE-EXPIRED (err u104))
(define-constant ERR-INVALID-CLEARANCE-TIME (err u105))
(define-constant ERR-INVALID-INPUT (err u106))
(define-constant ERR-INVALID-DOCUMENT-ID (err u107))
(define-constant ERR-INVALID-DOCUMENT-DATA (err u108))
(define-constant ERR-INVALID-DEPARTMENT (err u109))

;; Security clearance level constants
(define-constant SECURITY-BASIC "basic")
(define-constant SECURITY-MANAGER "manager")
(define-constant SECURITY-EXECUTIVE "executive")
(define-constant SECURITY-NONE "none")

;; Corporate action constants
(define-constant ACTION-ACCESS "access")
(define-constant ACTION-UPLOAD "upload")
(define-constant ACTION-REVISE "revise")
(define-constant ACTION-DESTROY "destroy")
(define-constant ACTION-AUTHORIZE "authorize")
(define-constant ACTION-TERMINATE "terminate")
(define-constant ACTION-ARCHIVE-REQ "archive-req")

;; Data structures

;; Corporate document vault
(define-map document-vault
  { company: principal, document-id: (string-ascii 36) }
  { 
    document-content: (string-ascii 1024),
    department: (string-ascii 64),
    is-classified: bool,
    uploaded-at: uint,
    last-revised: uint
  }
)

;; Employee clearance system
(define-map employee-clearance
  { company: principal, document-id: (string-ascii 36), employee: principal }
  {
    security-level: (string-ascii 10),
    clearance-expiry: uint,
    terminable: bool
  }
)

;; Corporate audit logs
(define-map corporate-audit-logs
  { company: principal, document-id: (string-ascii 36), audit-timestamp: uint }
  {
    employee: principal,
    corporate-action: (string-ascii 10)
  }
)

;; Corporate security policies
(define-map security-policies
  { company: principal }
  {
    default-security: (string-ascii 10),
    enable-auditing: bool,
    classify-by-default: bool
  }
)

;; Private functions

;; Validate security level
(define-private (is-valid-security-level (security-level (string-ascii 10)))
  (or 
    (is-eq security-level SECURITY-BASIC)
    (is-eq security-level SECURITY-MANAGER)
    (is-eq security-level SECURITY-EXECUTIVE)
    (is-eq security-level SECURITY-NONE)
  )
)

;; Validate document ID
(define-private (is-valid-document-id (document-id (string-ascii 36)))
  (> (len document-id) u0)
)

;; Check employee clearance
(define-private (has-employee-clearance (company principal) (document-id (string-ascii 36)) (employee principal) (required-security (string-ascii 10)))
  (let (
    (clearance-data (map-get? employee-clearance { company: company, document-id: document-id, employee: employee }))
    (is-company (is-eq company employee))
  )
    (if is-company
      true
      (if (is-none clearance-data)
        false
        (let (
          (security (get security-level (unwrap-panic clearance-data)))
          (expiry (get clearance-expiry (unwrap-panic clearance-data)))
          (current-height block-height)
        )
          (and
            (or (is-eq security SECURITY-EXECUTIVE) (is-eq security required-security))
            (or (is-eq expiry u0) (> expiry current-height))
          )
        )
      )
    )
  )
)

;; Log corporate activity
(define-private (log-corporate-activity (company principal) (document-id (string-ascii 36)) (employee principal) (corporate-action (string-ascii 10)))
  (let (
    (policies (default-to 
                    { default-security: SECURITY-NONE, enable-auditing: true, classify-by-default: false } 
                    (map-get? security-policies { company: company })))
    (should-audit (get enable-auditing policies))
  )
    (if should-audit
      (map-set corporate-audit-logs 
        { company: company, document-id: document-id, audit-timestamp: block-height }
        { employee: employee, corporate-action: corporate-action }
      )
      true
    )
  )
)

;; Public functions

;; Initialize security policies
(define-public (initialize-security-policies (default-security (string-ascii 10)) (enable-auditing bool) (classify-by-default bool))
  (let (
    (company tx-sender)
    (existing-policies (map-get? security-policies { company: company }))
  )
    (asserts! (is-valid-security-level default-security) ERR-INVALID-SECURITY-LEVEL)
    
    (map-set security-policies
      { company: company }
      { 
        default-security: default-security,
        enable-auditing: enable-auditing,
        classify-by-default: classify-by-default
      }
    )
    (ok true)
  )
)

;; Upload corporate document
(define-public (upload-corporate-document (document-id (string-ascii 36)) (document-content (string-ascii 1024)) (department (string-ascii 64)) (is-classified bool))
  (let (
    (company tx-sender)
    (valid-document-id (is-valid-document-id document-id))
    (valid-content (> (len document-content) u0))
    (valid-department (> (len department) u0))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    (asserts! valid-content ERR-INVALID-DOCUMENT-DATA)
    (asserts! valid-department ERR-INVALID-DEPARTMENT)
    
    (let (
      (existing-document (map-get? document-vault { company: company, document-id: document-id }))
      (policies (default-to 
                      { default-security: SECURITY-NONE, enable-auditing: true, classify-by-default: false } 
                      (map-get? security-policies { company: company })))
      (should-classify (if is-classified is-classified (get classify-by-default policies)))
    )
      (if (is-some existing-document)
        (begin
          (map-set document-vault
            { company: company, document-id: document-id }
            { 
              document-content: document-content,
              department: department,
              is-classified: should-classify,
              uploaded-at: (get uploaded-at (unwrap-panic existing-document)),
              last-revised: block-height
            }
          )
          (log-corporate-activity company document-id company ACTION-REVISE)
          (ok true)
        )
        (begin
          (map-set document-vault
            { company: company, document-id: document-id }
            { 
              document-content: document-content,
              department: department,
              is-classified: should-classify,
              uploaded-at: block-height,
              last-revised: block-height
            }
          )
          (log-corporate-activity company document-id company ACTION-UPLOAD)
          (ok true)
        )
      )
    )
  )
)

;; Access corporate document
(define-public (access-corporate-document (company principal) (document-id (string-ascii 36)))
  (let (
    (employee tx-sender)
    (valid-document-id (is-valid-document-id document-id))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    
    (let (
      (corporate-document (map-get? document-vault { company: company, document-id: document-id }))
    )
      (asserts! (is-some corporate-document) ERR-DOCUMENT-NOT-FOUND)
      (asserts! (has-employee-clearance company document-id employee SECURITY-BASIC) ERR-NOT-EXECUTIVE)
      
      (log-corporate-activity company document-id employee ACTION-ACCESS)
      (ok (unwrap-panic corporate-document))
    )
  )
)

;; Destroy corporate document
(define-public (destroy-corporate-document (document-id (string-ascii 36)))
  (let (
    (company tx-sender)
    (valid-document-id (is-valid-document-id document-id))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    
    (let (
      (corporate-document (map-get? document-vault { company: company, document-id: document-id }))
    )
      (asserts! (is-some corporate-document) ERR-DOCUMENT-NOT-FOUND)
      
      (map-delete document-vault { company: company, document-id: document-id })
      (log-corporate-activity company document-id company ACTION-DESTROY)
      (ok true)
    )
  )
)

;; Authorize employee access
(define-public (authorize-employee-access (document-id (string-ascii 36)) (employee principal) (security-level (string-ascii 10)) (clearance-expiry uint) (terminable bool))
  (let (
    (company tx-sender)
    (valid-document-id (is-valid-document-id document-id))
    (valid-security (is-valid-security-level security-level))
    (current-height block-height)
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    (asserts! valid-security ERR-INVALID-SECURITY-LEVEL)
    (asserts! (or (is-eq clearance-expiry u0) (> clearance-expiry current-height)) ERR-INVALID-CLEARANCE-TIME)
    
    (let (
      (corporate-document (map-get? document-vault { company: company, document-id: document-id }))
    )
      (asserts! (is-some corporate-document) ERR-DOCUMENT-NOT-FOUND)
      
      (map-set employee-clearance
        { company: company, document-id: document-id, employee: employee }
        {
          security-level: security-level,
          clearance-expiry: clearance-expiry,
          terminable: terminable
        }
      )
      
      (log-corporate-activity company document-id company ACTION-AUTHORIZE)
      (ok true)
    )
  )
)

;; Terminate employee access
(define-public (terminate-employee-access (document-id (string-ascii 36)) (employee principal))
  (let (
    (company tx-sender)
    (valid-document-id (is-valid-document-id document-id))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    
    (let (
      (clearance-data (map-get? employee-clearance { company: company, document-id: document-id, employee: employee }))
    )
      (asserts! (is-some clearance-data) ERR-DOCUMENT-NOT-FOUND)
      (asserts! (get terminable (unwrap-panic clearance-data)) ERR-NOT-EXECUTIVE)
      
      (map-delete employee-clearance { company: company, document-id: document-id, employee: employee })
      (log-corporate-activity company document-id company ACTION-TERMINATE)
      (ok true)
    )
  )
)

;; Check employee clearance status
(define-public (check-employee-clearance-status (company principal) (document-id (string-ascii 36)) (employee principal))
  (let (
    (caller tx-sender)
    (valid-document-id (is-valid-document-id document-id))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    
    (let (
      (clearance-data (map-get? employee-clearance { company: company, document-id: document-id, employee: employee }))
    )
      (asserts! (or (is-eq caller company) (is-eq caller employee)) ERR-NOT-EXECUTIVE)
      
      (ok (if (is-some clearance-data)
           (let (
             (clearance (unwrap-panic clearance-data))
             (current-height block-height)
             (expiry (get clearance-expiry clearance))
             (is-expired (and (> expiry u0) (>= current-height expiry)))
           )
             (if is-expired
               { has-clearance: false, clearance-info: clearance }
               { has-clearance: true, clearance-info: clearance }
             )
           )
           { has-clearance: false, clearance-info: 
             {
               security-level: SECURITY-NONE,
               clearance-expiry: u0,
               terminable: false
             }
           }
         ))
    )
  )
)

;; Get corporate audit logs
(define-public (get-corporate-audit-logs (document-id (string-ascii 36)) (start-block uint) (end-block uint))
  (let (
    (company tx-sender)
    (valid-document-id (is-valid-document-id document-id))
    (valid-range (>= end-block start-block))
  )
    (asserts! valid-document-id ERR-INVALID-DOCUMENT-ID)
    (asserts! valid-range ERR-INVALID-CLEARANCE-TIME)
    
    (let (
      (corporate-document (map-get? document-vault { company: company, document-id: document-id }))
    )
      (asserts! (is-some corporate-document) ERR-NOT-EXECUTIVE)
      (ok { company: company, document-id: document-id, start-block: start-block, end-block: end-block })
    )
  )
)

;; Get security policies
(define-public (get-security-policies)
  (let (
    (company tx-sender)
    (policies (map-get? security-policies { company: company }))
  )
    (if (is-some policies)
      (ok (unwrap-panic policies))
      (ok { default-security: SECURITY-NONE, enable-auditing: true, classify-by-default: false })
    )
  )
)

;; Update security policies
(define-public (update-security-policies (default-security (string-ascii 10)) (enable-auditing bool) (classify-by-default bool))
  (let (
    (company tx-sender)
    (valid-security (is-valid-security-level default-security))
  )
    (asserts! valid-security ERR-INVALID-SECURITY-LEVEL)
    
    (let (
      (existing-policies (map-get? security-policies { company: company }))
    )  
      (asserts! (is-some existing-policies) ERR-DOCUMENT-NOT-FOUND)
      
      (map-set security-policies
        { company: company }
        { 
          default-security: default-security,
          enable-auditing: enable-auditing,
          classify-by-default: classify-by-default
        }
      )
      
      (ok true)
    )
  )
)