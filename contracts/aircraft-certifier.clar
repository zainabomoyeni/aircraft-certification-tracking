;; Aircraft Certification Contract
;; Manages aircraft certifications with airworthiness tracking and compliance verification

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_AIRCRAFT (err u102))
(define-constant ERR_CERTIFICATE_EXPIRED (err u103))
(define-constant ERR_ALREADY_REGISTERED (err u104))
(define-constant ERR_NOT_COMPLIANT (err u105))
(define-constant ERR_INVALID_INSPECTION (err u106))
(define-constant ERR_OWNERSHIP_TRANSFER_FAILED (err u107))
(define-constant ERR_CERTIFICATE_REVOKED (err u108))
(define-constant ERR_INVALID_AUTHORITY (err u109))
(define-constant ERR_MAINTENANCE_DUE (err u110))
(define-constant ERR_INVALID_TYPE (err u111))

;; Data Variables
(define-data-var aircraft-counter uint u0)
(define-data-var certificate-counter uint u0)
(define-data-var inspection-counter uint u0)
(define-data-var type-certificate-counter uint u0)

;; Data Maps
(define-map aircraft 
  (string-ascii 20) ;; tail-number
  {
    manufacturer: (string-ascii 50),
    model: (string-ascii 50),
    serial-number: (string-ascii 30),
    year-manufactured: uint,
    owner: principal,
    registration-date: uint,
    status: (string-ascii 20),
    type-certificate-id: uint
  }
)

(define-map airworthiness-certificates 
  uint 
  {
    tail-number: (string-ascii 20),
    certificate-type: (string-ascii 30),
    issue-date: uint,
    expiry-date: uint,
    issuing-authority: principal,
    status: (string-ascii 20),
    category: (string-ascii 30),
    limitations: (string-ascii 200)
  }
)

(define-map inspections 
  uint 
  {
    tail-number: (string-ascii 20),
    inspection-type: (string-ascii 30),
    inspector: principal,
    inspection-date: uint,
    findings: (string-ascii 500),
    result: (string-ascii 20),
    next-inspection-due: uint,
    compliance-status: (string-ascii 20)
  }
)

(define-map type-certificates 
  uint 
  {
    manufacturer: (string-ascii 50),
    model: (string-ascii 50),
    certificate-number: (string-ascii 30),
    approval-date: uint,
    issuing-authority: principal,
    category: (string-ascii 30),
    specifications: (string-ascii 200),
    status: (string-ascii 20)
  }
)

(define-map aviation-authorities 
  principal 
  {
    name: (string-ascii 100),
    country: (string-ascii 50),
    authorized: bool,
    authority-type: (string-ascii 30)
  }
)

(define-map maintenance-records 
  { tail-number: (string-ascii 20), record-id: uint } 
  {
    maintenance-type: (string-ascii 50),
    date-performed: uint,
    performed-by: principal,
    description: (string-ascii 300),
    parts-replaced: (string-ascii 200),
    hours-at-maintenance: uint,
    compliance-item: (optional (string-ascii 50))
  }
)

(define-map airworthiness-directives 
  uint 
  {
    ad-number: (string-ascii 30),
    applicable-models: (string-ascii 100),
    issue-date: uint,
    compliance-deadline: uint,
    description: (string-ascii 500),
    issuing-authority: principal,
    mandatory: bool
  }
)

(define-map compliance-tracking 
  { tail-number: (string-ascii 20), ad-id: uint } 
  {
    compliance-status: (string-ascii 20),
    compliance-date: (optional uint),
    method: (optional (string-ascii 100)),
    next-action-due: (optional uint)
  }
)

(define-map ownership-history 
  uint 
  {
    tail-number: (string-ascii 20),
    previous-owner: principal,
    new-owner: principal,
    transfer-date: uint,
    transfer-type: (string-ascii 30),
    approved-by: principal
  }
)

;; Private Functions
(define-private (is-authorized-authority (authority principal))
  (match (map-get? aviation-authorities authority)
    authority-data (get authorized authority-data)
    false
  )
)

(define-private (is-aircraft-owner (tail-number (string-ascii 20)) (owner principal))
  (match (map-get? aircraft tail-number)
    aircraft-data (is-eq (get owner aircraft-data) owner)
    false
  )
)

(define-private (is-certificate-valid (certificate-id uint))
  (match (map-get? airworthiness-certificates certificate-id)
    cert-data
    (and 
      (is-eq (get status cert-data) "valid")
      (> (get expiry-date cert-data) burn-block-height)
    )
    false
  )
)

(define-private (calculate-next-inspection (inspection-type (string-ascii 30)))
  (if (is-eq inspection-type "annual")
    (+ burn-block-height u52560) ;; ~1 year in blocks
    (if (is-eq inspection-type "100-hour")
      (+ burn-block-height u14400) ;; ~100 hours
      (+ burn-block-height u26280) ;; default 6 months
    )
  )
)

(define-private (validate-tail-number (tail-number (string-ascii 20)))
  (and (> (len tail-number) u0) (<= (len tail-number) u20))
)

;; Public Functions

;; Register Aviation Authority
(define-public (register-authority (authority principal) (name (string-ascii 100)) (country (string-ascii 50)) (authority-type (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set aviation-authorities authority {
      name: name,
      country: country,
      authorized: true,
      authority-type: authority-type
    }))
  )
)

;; Register Aircraft
(define-public (register-aircraft 
  (tail-number (string-ascii 20))
  (manufacturer (string-ascii 50))
  (model (string-ascii 50))
  (serial-number (string-ascii 30))
  (year-manufactured uint)
  (owner principal)
  (type-cert-id uint))
  (begin
    (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
    (asserts! (validate-tail-number tail-number) ERR_INVALID_AIRCRAFT)
    (asserts! (is-none (map-get? aircraft tail-number)) ERR_ALREADY_REGISTERED)
    
    (map-set aircraft tail-number {
      manufacturer: manufacturer,
      model: model,
      serial-number: serial-number,
      year-manufactured: year-manufactured,
      owner: owner,
      registration-date: burn-block-height,
      status: "registered",
      type-certificate-id: type-cert-id
    })
    
    (var-set aircraft-counter (+ (var-get aircraft-counter) u1))
    (ok (var-get aircraft-counter))
  )
)

;; Issue Airworthiness Certificate
(define-public (issue-certificate 
  (tail-number (string-ascii 20))
  (cert-type (string-ascii 30))
  (validity-duration uint)
  (category (string-ascii 30))
  (limitations (string-ascii 200)))
  (let (
    (cert-id (+ (var-get certificate-counter) u1))
  )
    (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? aircraft tail-number)) ERR_NOT_FOUND)
    
    (map-set airworthiness-certificates cert-id {
      tail-number: tail-number,
      certificate-type: cert-type,
      issue-date: burn-block-height,
      expiry-date: (+ burn-block-height validity-duration),
      issuing-authority: tx-sender,
      status: "valid",
      category: category,
      limitations: limitations
    })
    
    (var-set certificate-counter cert-id)
    (ok cert-id)
  )
)

;; Renew Certificate
(define-public (renew-certificate (certificate-id uint) (validity-duration uint))
  (match (map-get? airworthiness-certificates certificate-id)
    cert-data
    (begin
      (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
      (asserts! (not (is-eq (get status cert-data) "revoked")) ERR_CERTIFICATE_REVOKED)
      
      (map-set airworthiness-certificates certificate-id 
        (merge cert-data {
          issue-date: burn-block-height,
          expiry-date: (+ burn-block-height validity-duration),
          status: "valid"
        })
      )
      
      (ok certificate-id)
    )
    ERR_NOT_FOUND
  )
)

;; Record Inspection
(define-public (record-inspection 
  (tail-number (string-ascii 20))
  (inspection-type (string-ascii 30))
  (findings (string-ascii 500))
  (result (string-ascii 20))
  (compliance-status (string-ascii 20)))
  (let (
    (inspection-id (+ (var-get inspection-counter) u1))
    (next-due (calculate-next-inspection inspection-type))
  )
    (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? aircraft tail-number)) ERR_NOT_FOUND)
    
    (map-set inspections inspection-id {
      tail-number: tail-number,
      inspection-type: inspection-type,
      inspector: tx-sender,
      inspection-date: burn-block-height,
      findings: findings,
      result: result,
      next-inspection-due: next-due,
      compliance-status: compliance-status
    })
    
    (var-set inspection-counter inspection-id)
    (ok inspection-id)
  )
)

;; Transfer Aircraft Ownership
(define-public (transfer-ownership (tail-number (string-ascii 20)) (new-owner principal))
  (let (
    (transfer-id (+ (var-get aircraft-counter) u1))
  )
    (match (map-get? aircraft tail-number)
      aircraft-data
      (begin
        (asserts! (or (is-eq tx-sender (get owner aircraft-data)) (is-authorized-authority tx-sender)) ERR_UNAUTHORIZED)
        
        ;; Record ownership history
        (map-set ownership-history transfer-id {
          tail-number: tail-number,
          previous-owner: (get owner aircraft-data),
          new-owner: new-owner,
          transfer-date: burn-block-height,
          transfer-type: "sale",
          approved-by: tx-sender
        })
        
        ;; Update aircraft owner
        (map-set aircraft tail-number 
          (merge aircraft-data { owner: new-owner })
        )
        
        (ok transfer-id)
      )
      ERR_NOT_FOUND
    )
  )
)

;; Revoke Certificate
(define-public (revoke-certificate (certificate-id uint) (reason (string-ascii 200)))
  (match (map-get? airworthiness-certificates certificate-id)
    cert-data
    (begin
      (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
      
      (map-set airworthiness-certificates certificate-id 
        (merge cert-data { status: "revoked" })
      )
      
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Issue Type Certificate
(define-public (issue-type-certificate 
  (manufacturer (string-ascii 50))
  (model (string-ascii 50))
  (cert-number (string-ascii 30))
  (category (string-ascii 30))
  (specifications (string-ascii 200)))
  (let (
    (type-cert-id (+ (var-get type-certificate-counter) u1))
  )
    (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
    
    (map-set type-certificates type-cert-id {
      manufacturer: manufacturer,
      model: model,
      certificate-number: cert-number,
      approval-date: burn-block-height,
      issuing-authority: tx-sender,
      category: category,
      specifications: specifications,
      status: "active"
    })
    
    (var-set type-certificate-counter type-cert-id)
    (ok type-cert-id)
  )
)

;; Update Compliance Status
(define-public (update-compliance (tail-number (string-ascii 20)) (ad-id uint) (status (string-ascii 20)) (method (string-ascii 100)))
  (begin
    (asserts! (is-authorized-authority tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? aircraft tail-number)) ERR_NOT_FOUND)
    
    (map-set compliance-tracking { tail-number: tail-number, ad-id: ad-id } {
      compliance-status: status,
      compliance-date: (some burn-block-height),
      method: (some method),
      next-action-due: none
    })
    
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-aircraft-info (tail-number (string-ascii 20)))
  (map-get? aircraft tail-number)
)

(define-read-only (get-certificate-info (certificate-id uint))
  (map-get? airworthiness-certificates certificate-id)
)

(define-read-only (get-inspection-info (inspection-id uint))
  (map-get? inspections inspection-id)
)

(define-read-only (get-type-certificate (type-cert-id uint))
  (map-get? type-certificates type-cert-id)
)

(define-read-only (get-authority-info (authority principal))
  (map-get? aviation-authorities authority)
)

(define-read-only (verify-airworthiness (tail-number (string-ascii 20)) (certificate-id uint))
  (and 
    (is-some (map-get? aircraft tail-number))
    (is-certificate-valid certificate-id)
  )
)

(define-read-only (get-compliance-status (tail-number (string-ascii 20)) (ad-id uint))
  (map-get? compliance-tracking { tail-number: tail-number, ad-id: ad-id })
)

(define-read-only (get-ownership-history (transfer-id uint))
  (map-get? ownership-history transfer-id)
)

(define-read-only (is-aircraft-registered (tail-number (string-ascii 20)))
  (is-some (map-get? aircraft tail-number))
)

(define-read-only (get-aircraft-count)
  (var-get aircraft-counter)
)

(define-read-only (get-certificate-count)
  (var-get certificate-counter)
)
