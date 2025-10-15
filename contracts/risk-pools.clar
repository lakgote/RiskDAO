;; RiskDAO Risk Pools Contract
;; Manages peer-to-peer insurance pools with risk sharing and claims processing

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_POOL (err u101))
(define-constant ERR_POOL_NOT_FOUND (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_ALREADY_MEMBER (err u104))
(define-constant ERR_NOT_MEMBER (err u105))
(define-constant ERR_INVALID_CLAIM (err u106))
(define-constant ERR_CLAIM_NOT_FOUND (err u107))
(define-constant ERR_CLAIM_ALREADY_PROCESSED (err u108))
(define-constant ERR_PREMIUM_OVERDUE (err u109))
(define-constant ERR_COVERAGE_EXCEEDED (err u110))

;; Pool configuration constants
(define-constant MIN_POOL_FUND u50000000) ;; 50 STX minimum pool fund
(define-constant MIN_PREMIUM u1000000) ;; 1 STX minimum premium
(define-constant MAX_COVERAGE_RATIO u80) ;; 80% max coverage of pool funds
(define-constant RESERVE_RATIO u25) ;; 25% reserve requirement
(define-constant MANAGEMENT_FEE u5) ;; 5% management fee
(define-constant RISK_SHARER_REWARD u25) ;; 25% of premiums to risk sharers
(define-constant DAO_TREASURY_FEE u10) ;; 10% to DAO treasury
(define-constant PREMIUM_PERIOD u144) ;; Premium payment period (1 day in blocks)

;; Data Variables
(define-data-var pool-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var total-dao-treasury uint u0)

;; Data Maps

;; Risk Pool information
(define-map risk-pools
    { pool-id: uint }
    {
        name: (string-ascii 64),
        description: (string-ascii 256),
        coverage-type: (string-ascii 32), ;; "health", "auto", "property", "life", "specialty"
        creator: principal,
        total-funds: uint,
        reserve-funds: uint,
        total-coverage: uint,
        member-count: uint,
        risk-sharer-count: uint,
        base-risk-factor: uint, ;; Base risk multiplier (1-100)
        max-individual-coverage: uint,
        is-active: bool,
        created-at: uint
    }
)

;; Pool members (risk seekers)
(define-map pool-members
    { pool-id: uint, member: principal }
    {
        coverage-amount: uint,
        premium-rate: uint, ;; Premium per block
        risk-score: uint, ;; Individual risk assessment (1-100)
        last-premium-payment: uint,
        total-premiums-paid: uint,
        claims-filed: uint,
        is-active: bool,
        joined-at: uint
    }
)

;; Risk sharers (capital providers)
(define-map risk-sharers
    { pool-id: uint, sharer: principal }
    {
        contributed-amount: uint,
        share-percentage: uint,
        total-rewards-earned: uint,
        joined-at: uint,
        is-active: bool
    }
)

;; Insurance claims
(define-map claims
    { claim-id: uint }
    {
        pool-id: uint,
        claimant: principal,
        amount: uint,
        description: (string-ascii 512),
        evidence-hash: (string-ascii 64),
        claim-type: (string-ascii 32),
        status: (string-ascii 20), ;; "submitted", "approved", "rejected", "paid"
        submitted-at: uint,
        processed-at: (optional uint),
        reviewer: (optional principal)
    }
)

;; Premium payment history
(define-map premium-payments
    { pool-id: uint, member: principal, payment-id: uint }
    {
        amount: uint,
        period-start: uint,
        period-end: uint,
        paid-at: uint
    }
)

;; Pool statistics tracking
(define-map pool-stats
    { pool-id: uint }
    {
        total-premiums-collected: uint,
        total-claims-paid: uint,
        total-rewards-distributed: uint,
        claims-ratio: uint, ;; (claims paid / premiums collected) * 100
        last-updated: uint
    }
)

;; Read-only functions

;; Get pool information
(define-read-only (get-pool-info (pool-id uint))
    (map-get? risk-pools { pool-id: pool-id })
)

;; Get member information
(define-read-only (get-member-info (pool-id uint) (member principal))
    (map-get? pool-members { pool-id: pool-id, member: member })
)

;; Get risk sharer information
(define-read-only (get-sharer-info (pool-id uint) (sharer principal))
    (map-get? risk-sharers { pool-id: pool-id, sharer: sharer })
)

;; Get claim information
(define-read-only (get-claim-info (claim-id uint))
    (map-get? claims { claim-id: claim-id })
)

;; Get pool statistics
(define-read-only (get-pool-stats (pool-id uint))
    (map-get? pool-stats { pool-id: pool-id })
)

;; Calculate premium for coverage amount and risk score
(define-read-only (calculate-premium (pool-id uint) (coverage-amount uint) (risk-score uint))
    (match (get-pool-info pool-id)
        pool-info (let (
                      (base-risk (get base-risk-factor pool-info))
                      (individual-risk-multiplier (+ u100 (/ (* risk-score u50) u100)))
                      (base-premium (/ (* coverage-amount base-risk individual-risk-multiplier) u10000))
                      (management-fee-amount (/ (* base-premium MANAGEMENT_FEE) u100))
                      (total-premium (+ base-premium management-fee-amount))
                  )
                      (if (< total-premium MIN_PREMIUM)
                          MIN_PREMIUM
                          total-premium
                      )
                  )
        u0
    )
)

;; Check if member premium is current
(define-read-only (is-premium-current (pool-id uint) (member principal))
    (match (get-member-info pool-id member)
        member-info (let (
                        (last-payment (get last-premium-payment member-info))
                        (premium-due (+ last-payment PREMIUM_PERIOD))
                    )
                        (>= stacks-block-height premium-due)
                    )
        false
    )
)

;; Calculate available pool coverage
(define-read-only (get-available-coverage (pool-id uint))
    (match (get-pool-info pool-id)
        pool-info (let (
                      (total-funds (get total-funds pool-info))
                      (reserve-funds (get reserve-funds pool-info))
                      (current-coverage (get total-coverage pool-info))
                      (available-funds (- total-funds reserve-funds))
                      (max-total-coverage (/ (* available-funds MAX_COVERAGE_RATIO) u100))
                  )
                      (if (> max-total-coverage current-coverage)
                          (- max-total-coverage current-coverage)
                          u0
                      )
                  )
        u0
    )
)

;; Check if member can file claim
(define-read-only (can-file-claim (pool-id uint) (member principal) (claim-amount uint))
    (match (get-member-info pool-id member)
        member-info (and 
                        (get is-active member-info)
                        (<= claim-amount (get coverage-amount member-info))
                        (is-premium-current pool-id member))
        false
    )
)

;; Get DAO treasury balance
(define-read-only (get-dao-treasury-balance)
    (var-get total-dao-treasury)
)

;; Public functions

;; Create a new risk pool
(define-public (create-risk-pool 
                    (name (string-ascii 64))
                    (description (string-ascii 256))
                    (coverage-type (string-ascii 32))
                    (base-risk-factor uint)
                    (max-individual-coverage uint)
                    (initial-fund uint))
    (let (
        (pool-id (+ (var-get pool-counter) u1))
        (creator tx-sender)
    )
        (asserts! (>= initial-fund MIN_POOL_FUND) ERR_INSUFFICIENT_FUNDS)
        (asserts! (and (> base-risk-factor u0) (<= base-risk-factor u100)) ERR_INVALID_POOL)
        (asserts! (> max-individual-coverage u0) ERR_INVALID_POOL)
        
        ;; Transfer initial fund to contract
        (try! (stx-transfer? initial-fund tx-sender (as-contract tx-sender)))
        
        ;; Create pool
        (map-set risk-pools
            { pool-id: pool-id }
            {
                name: name,
                description: description,
                coverage-type: coverage-type,
                creator: creator,
                total-funds: initial-fund,
                reserve-funds: (/ (* initial-fund RESERVE_RATIO) u100),
                total-coverage: u0,
                member-count: u0,
                risk-sharer-count: u1,
                base-risk-factor: base-risk-factor,
                max-individual-coverage: max-individual-coverage,
                is-active: true,
                created-at: stacks-block-height
            }
        )
        
        ;; Add creator as first risk sharer
        (map-set risk-sharers
            { pool-id: pool-id, sharer: creator }
            {
                contributed-amount: initial-fund,
                share-percentage: u100, ;; 100% initially
                total-rewards-earned: u0,
                joined-at: stacks-block-height,
                is-active: true
            }
        )
        
        ;; Initialize pool stats
        (map-set pool-stats
            { pool-id: pool-id }
            {
                total-premiums-collected: u0,
                total-claims-paid: u0,
                total-rewards-distributed: u0,
                claims-ratio: u0,
                last-updated: stacks-block-height
            }
        )
        
        ;; Update counter
        (var-set pool-counter pool-id)
        
        (ok pool-id)
    )
)

;; Join pool as risk seeker (insurance buyer)
(define-public (join-pool (pool-id uint) (coverage-amount uint) (risk-score uint))
    (let (
        (pool-info (unwrap! (get-pool-info pool-id) ERR_POOL_NOT_FOUND))
        (member tx-sender)
        (available-coverage (get-available-coverage pool-id))
        (premium-rate (/ (calculate-premium pool-id coverage-amount risk-score) PREMIUM_PERIOD))
    )
        (asserts! (get is-active pool-info) ERR_INVALID_POOL)
        (asserts! (is-none (get-member-info pool-id member)) ERR_ALREADY_MEMBER)
        (asserts! (<= coverage-amount (get max-individual-coverage pool-info)) ERR_COVERAGE_EXCEEDED)
        (asserts! (<= coverage-amount available-coverage) ERR_INSUFFICIENT_FUNDS)
        (asserts! (and (>= risk-score u1) (<= risk-score u100)) ERR_INVALID_POOL)
        
        ;; Add member
        (map-set pool-members
            { pool-id: pool-id, member: member }
            {
                coverage-amount: coverage-amount,
                premium-rate: premium-rate,
                risk-score: risk-score,
                last-premium-payment: stacks-block-height,
                total-premiums-paid: u0,
                claims-filed: u0,
                is-active: true,
                joined-at: stacks-block-height
            }
        )
        
        ;; Update pool
        (map-set risk-pools
            { pool-id: pool-id }
            (merge pool-info {
                total-coverage: (+ (get total-coverage pool-info) coverage-amount),
                member-count: (+ (get member-count pool-info) u1)
            })
        )
        
        (ok true)
    )
)

;; Contribute to pool as risk sharer (capital provider)
(define-public (contribute-to-pool (pool-id uint) (amount uint))
    (let (
        (pool-info (unwrap! (get-pool-info pool-id) ERR_POOL_NOT_FOUND))
        (sharer tx-sender)
        (existing-sharer (get-sharer-info pool-id sharer))
    )
        (asserts! (get is-active pool-info) ERR_INVALID_POOL)
        (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
        
        ;; Transfer contribution
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Calculate new share percentages
        (let (
            (new-total-funds (+ (get total-funds pool-info) amount))
            (new-reserve-funds (+ (get reserve-funds pool-info) (/ (* amount RESERVE_RATIO) u100)))
        )
            ;; Update pool totals
            (map-set risk-pools
                { pool-id: pool-id }
                (merge pool-info {
                    total-funds: new-total-funds,
                    reserve-funds: new-reserve-funds,
                    risk-sharer-count: (if (is-none existing-sharer)
                                          (+ (get risk-sharer-count pool-info) u1)
                                          (get risk-sharer-count pool-info))
                })
            )
            
            ;; Update or create sharer record
            (match existing-sharer
                sharer-data (
                    map-set risk-sharers
                        { pool-id: pool-id, sharer: sharer }
                        (merge sharer-data {
                            contributed-amount: (+ (get contributed-amount sharer-data) amount),
                            share-percentage: (/ (* (+ (get contributed-amount sharer-data) amount) u100) new-total-funds)
                        })
                )
                (
                    map-set risk-sharers
                        { pool-id: pool-id, sharer: sharer }
                        {
                            contributed-amount: amount,
                            share-percentage: (/ (* amount u100) new-total-funds),
                            total-rewards-earned: u0,
                            joined-at: stacks-block-height,
                            is-active: true
                        }
                )
            )
            
            (ok true)
        )
    )
)

;; Pay premium
(define-public (pay-premium (pool-id uint) (periods uint))
    (let (
        (pool-info (unwrap! (get-pool-info pool-id) ERR_POOL_NOT_FOUND))
        (member-info (unwrap! (get-member-info pool-id tx-sender) ERR_NOT_MEMBER))
        (premium-amount (* (get premium-rate member-info) periods))
    )
        (asserts! (get is-active pool-info) ERR_INVALID_POOL)
        (asserts! (get is-active member-info) ERR_NOT_MEMBER)
        (asserts! (> periods u0) ERR_INVALID_POOL)
        
        ;; Transfer premium
        (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
        
        ;; Calculate fee distributions
        (let (
            (dao-treasury-amount (/ (* premium-amount DAO_TREASURY_FEE) u100))
            (risk-sharer-amount (/ (* premium-amount RISK_SHARER_REWARD) u100))
            (pool-amount (- premium-amount (+ dao-treasury-amount risk-sharer-amount)))
        )
            ;; Update member premium info
            (map-set pool-members
                { pool-id: pool-id, member: tx-sender }
                (merge member-info {
                    last-premium-payment: (+ (get last-premium-payment member-info) (* periods PREMIUM_PERIOD)),
                    total-premiums-paid: (+ (get total-premiums-paid member-info) premium-amount)
                })
            )
            
            ;; Update pool funds
            (map-set risk-pools
                { pool-id: pool-id }
                (merge pool-info {
                    total-funds: (+ (get total-funds pool-info) pool-amount)
                })
            )
            
            ;; Update DAO treasury
            (var-set total-dao-treasury (+ (var-get total-dao-treasury) dao-treasury-amount))
            
            ;; Update pool stats
            (let (
                (current-stats (default-to 
                                  { total-premiums-collected: u0, total-claims-paid: u0, 
                                    total-rewards-distributed: u0, claims-ratio: u0, 
                                    last-updated: stacks-block-height }
                                  (get-pool-stats pool-id)))
            )
                (map-set pool-stats
                    { pool-id: pool-id }
                    (merge current-stats {
                        total-premiums-collected: (+ (get total-premiums-collected current-stats) premium-amount),
                        total-rewards-distributed: (+ (get total-rewards-distributed current-stats) risk-sharer-amount),
                        last-updated: stacks-block-height
                    })
                )
            )
            
            (ok premium-amount)
        )
    )
)

;; Submit insurance claim
(define-public (submit-claim 
                    (pool-id uint)
                    (amount uint)
                    (description (string-ascii 512))
                    (evidence-hash (string-ascii 64))
                    (claim-type (string-ascii 32)))
    (let (
        (pool-info (unwrap! (get-pool-info pool-id) ERR_POOL_NOT_FOUND))
        (member-info (unwrap! (get-member-info pool-id tx-sender) ERR_NOT_MEMBER))
        (claim-id (+ (var-get claim-counter) u1))
    )
        (asserts! (can-file-claim pool-id tx-sender amount) ERR_INVALID_CLAIM)
        (asserts! (> amount u0) ERR_INVALID_CLAIM)
        
        ;; Create claim
        (map-set claims
            { claim-id: claim-id }
            {
                pool-id: pool-id,
                claimant: tx-sender,
                amount: amount,
                description: description,
                evidence-hash: evidence-hash,
                claim-type: claim-type,
                status: "submitted",
                submitted-at: stacks-block-height,
                processed-at: none,
                reviewer: none
            }
        )
        
        ;; Update member claims count
        (map-set pool-members
            { pool-id: pool-id, member: tx-sender }
            (merge member-info {
                claims-filed: (+ (get claims-filed member-info) u1)
            })
        )
        
        ;; Update claim counter
        (var-set claim-counter claim-id)
        
        (ok claim-id)
    )
)

;; Process claim (simplified - would integrate with governance in production)
(define-public (process-claim (claim-id uint) (approved bool))
    (let (
        (claim-info (unwrap! (get-claim-info claim-id) ERR_CLAIM_NOT_FOUND))
        (pool-info (unwrap! (get-pool-info (get pool-id claim-info)) ERR_POOL_NOT_FOUND))
    )
        ;; For now, only contract owner can process (would be DAO-controlled in production)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status claim-info) "submitted") ERR_CLAIM_ALREADY_PROCESSED)
        
        (if approved
            (begin
                ;; Check if pool has sufficient funds
                (asserts! (>= (- (get total-funds pool-info) (get reserve-funds pool-info)) 
                             (get amount claim-info)) ERR_INSUFFICIENT_FUNDS)
                
                ;; Pay claim
                (try! (as-contract (stx-transfer? (get amount claim-info) tx-sender (get claimant claim-info))))
                
                ;; Update claim status
                (map-set claims
                    { claim-id: claim-id }
                    (merge claim-info {
                        status: "paid",
                        processed-at: (some stacks-block-height),
                        reviewer: (some tx-sender)
                    })
                )
                
                ;; Update pool funds
                (map-set risk-pools
                    { pool-id: (get pool-id claim-info) }
                    (merge pool-info {
                        total-funds: (- (get total-funds pool-info) (get amount claim-info))
                    })
                )
                
                ;; Update pool stats
                (let (
                    (current-stats (default-to 
                                      { total-premiums-collected: u0, total-claims-paid: u0, 
                                        total-rewards-distributed: u0, claims-ratio: u0, 
                                        last-updated: stacks-block-height }
                                      (get-pool-stats (get pool-id claim-info))))
                    (new-claims-paid (+ (get total-claims-paid current-stats) (get amount claim-info)))
                    (premiums-collected (get total-premiums-collected current-stats))
                )
                    (map-set pool-stats
                        { pool-id: (get pool-id claim-info) }
                        (merge current-stats {
                            total-claims-paid: new-claims-paid,
                            claims-ratio: (if (> premiums-collected u0)
                                            (/ (* new-claims-paid u100) premiums-collected)
                                            u0),
                            last-updated: stacks-block-height
                        })
                    )
                )
            )
            ;; Claim rejected
            (map-set claims
                { claim-id: claim-id }
                (merge claim-info {
                    status: "rejected",
                    processed-at: (some stacks-block-height),
                    reviewer: (some tx-sender)
                })
            )
        )
        
        (ok approved)
    )
)

;; Withdraw DAO treasury funds (only contract owner)
(define-public (withdraw-dao-treasury (amount uint))
    (let (
        (treasury-balance (var-get total-dao-treasury))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (<= amount treasury-balance) ERR_INSUFFICIENT_FUNDS)
        
        ;; Transfer funds
        (try! (as-contract (stx-transfer? amount tx-sender CONTRACT_OWNER)))
        
        ;; Update treasury balance
        (var-set total-dao-treasury (- treasury-balance amount))
        
        (ok amount)
    )
)

;; title: risk-pools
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

