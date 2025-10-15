;; RiskDAO Governance Contract
;; Manages DAO voting, governance, and claim approval processes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_PROPOSAL (err u201))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u202))
(define-constant ERR_VOTING_CLOSED (err u203))
(define-constant ERR_ALREADY_VOTED (err u204))
(define-constant ERR_INSUFFICIENT_STAKE (err u205))
(define-constant ERR_NOT_MEMBER (err u206))
(define-constant ERR_PROPOSAL_EXECUTED (err u207))
(define-constant ERR_QUORUM_NOT_MET (err u208))
(define-constant ERR_APPEAL_PERIOD_EXPIRED (err u209))
(define-constant ERR_ALREADY_APPEALED (err u210))

;; Governance configuration constants
(define-constant MIN_STAKE_AMOUNT u10000000) ;; 10 STX minimum to join DAO
(define-constant SUBMISSION_PERIOD u144) ;; 1 day submission period
(define-constant DISCUSSION_PERIOD u1008) ;; 7 days discussion period
(define-constant VOTING_PERIOD u1440) ;; 10 days voting period
(define-constant EXECUTION_PERIOD u432) ;; 3 days execution period
(define-constant APPEAL_PERIOD u1008) ;; 7 days appeal period
(define-constant QUORUM_THRESHOLD u30) ;; 30% participation required
(define-constant APPROVAL_THRESHOLD u60) ;; 60% approval required

;; Data Variables
(define-data-var proposal-counter uint u0)
(define-data-var member-counter uint u0)
(define-data-var total-staked uint u0)

;; Data Maps

;; DAO Member information
(define-map dao-members
    { member: principal }
    {
        stake-amount: uint,
        voting-weight: uint,
        proposals-created: uint,
        votes-cast: uint,
        successful-votes: uint,
        reputation-score: uint,
        pool-contributions: uint,
        joined-at: uint,
        is-active: bool
    }
)

;; Governance proposals
(define-map proposals
    { proposal-id: uint }
    {
        proposer: principal,
        title: (string-ascii 128),
        description: (string-ascii 1024),
        proposal-type: (string-ascii 32), ;; "claim", "parameter", "coverage", "governance", "emergency"
        target-id: uint, ;; claim-id, pool-id, etc.
        target-value: uint, ;; amount, parameter value, etc.
        votes-for: uint,
        votes-against: uint,
        total-votes: uint,
        status: (string-ascii 20), ;; "submission", "discussion", "voting", "passed", "rejected", "executed", "appealed"
        created-at: uint,
        discussion-deadline: uint,
        voting-deadline: uint,
        execution-deadline: uint,
        appeal-deadline: uint
    }
)

;; Individual member votes
(define-map member-votes
    { proposal-id: uint, voter: principal }
    {
        vote: bool, ;; true = for, false = against
        voting-weight: uint,
        reasoning: (string-ascii 512),
        timestamp: uint
    }
)

;; Proposal appeals
(define-map proposal-appeals
    { proposal-id: uint }
    {
        appealer: principal,
        appeal-reason: (string-ascii 1024),
        new-evidence: (string-ascii 512),
        appeal-votes-for: uint,
        appeal-votes-against: uint,
        appeal-total-votes: uint,
        appeal-status: (string-ascii 20), ;; "submitted", "voting", "approved", "rejected"
        appealed-at: uint,
        appeal-voting-deadline: uint
    }
)

;; Member proposal discussions
(define-map proposal-discussions
    { proposal-id: uint, comment-id: uint }
    {
        commenter: principal,
        comment: (string-ascii 1024),
        comment-type: (string-ascii 20), ;; "support", "opposition", "question", "info"
        timestamp: uint
    }
)

;; Proposal execution results
(define-map proposal-executions
    { proposal-id: uint }
    {
        executed-by: principal,
        executed-at: uint,
        execution-result: bool,
        execution-details: (string-ascii 256)
    }
)

;; Read-only functions

;; Get DAO member information
(define-read-only (get-member-info (member principal))
    (map-get? dao-members { member: member })
)

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
    (map-get? proposals { proposal-id: proposal-id })
)

;; Get member vote information
(define-read-only (get-vote-info (proposal-id uint) (voter principal))
    (map-get? member-votes { proposal-id: proposal-id, voter: voter })
)

;; Get appeal information
(define-read-only (get-appeal-info (proposal-id uint))
    (map-get? proposal-appeals { proposal-id: proposal-id })
)

;; Calculate member voting weight
(define-read-only (calculate-voting-weight (member principal))
    (match (get-member-info member)
        member-info (let (
                        (stake (get stake-amount member-info))
                        (reputation (get reputation-score member-info))
                        (participation (get votes-cast member-info))
                        (pool-contrib (get pool-contributions member-info))
                        (total-stake-current (var-get total-staked))
                    )
                        (if (> total-stake-current u0)
                            (let (
                                ;; 50% weight from stake, 30% from reputation, 20% from pool contributions
                                (stake-weight (/ (* stake u50) total-stake-current))
                                (reputation-weight (if (<= (/ reputation u10) u30)
                                                     (/ reputation u10)
                                                     u30))
                                (contribution-weight (if (<= (/ pool-contrib u5) u20)
                                                       (/ pool-contrib u5)
                                                       u20))
                            )
                                (+ stake-weight (+ reputation-weight contribution-weight))
                            )
                            u0
                        )
                    )
        u0
    )
)

;; Check if proposal has reached quorum
(define-read-only (has-reached-quorum (proposal-id uint))
    (match (get-proposal-info proposal-id)
        proposal-info (let (
                          (total-votes (get total-votes proposal-info))
                          (total-members (var-get member-counter))
                          (required-participation (/ (* total-members QUORUM_THRESHOLD) u100))
                      )
                          (>= total-votes required-participation)
                      )
        false
    )
)

;; Check if proposal is approved
(define-read-only (is-proposal-approved (proposal-id uint))
    (match (get-proposal-info proposal-id)
        proposal-info (let (
                          (votes-for (get votes-for proposal-info))
                          (total-votes (get total-votes proposal-info))
                          (required-approval (/ (* total-votes APPROVAL_THRESHOLD) u100))
                      )
                          (and 
                              (has-reached-quorum proposal-id)
                              (>= votes-for required-approval)
                          )
                      )
        false
    )
)

;; Get DAO statistics
(define-read-only (get-dao-statistics)
    {
        total-members: (var-get member-counter),
        total-staked: (var-get total-staked),
        total-proposals: (var-get proposal-counter)
    }
)

;; Check if member can create proposals
(define-read-only (can-create-proposal (member principal))
    (match (get-member-info member)
        member-info (and 
                        (get is-active member-info)
                        (>= (get stake-amount member-info) MIN_STAKE_AMOUNT)
                        (>= (get reputation-score member-info) u50))
        false
    )
)

;; Get current proposal phase
(define-read-only (get-proposal-phase (proposal-id uint))
    (match (get-proposal-info proposal-id)
        proposal-info (let (
                          (current-block stacks-block-height)
                          (discussion-deadline (get discussion-deadline proposal-info))
                          (voting-deadline (get voting-deadline proposal-info))
                          (execution-deadline (get execution-deadline proposal-info))
                          (appeal-deadline (get appeal-deadline proposal-info))
                      )
                          (if (<= current-block discussion-deadline)
                              "discussion"
                              (if (<= current-block voting-deadline)
                                  "voting"
                                  (if (<= current-block execution-deadline)
                                      "execution"
                                      (if (<= current-block appeal-deadline)
                                          "appeal"
                                          "expired"
                                      )
                                  )
                              )
                          )
                      )
        "not-found"
    )
)

;; Public functions

;; Register as DAO member
(define-public (register-member (stake-amount uint))
    (let (
        (member tx-sender)
        (existing-member (get-member-info member))
    )
        (asserts! (>= stake-amount MIN_STAKE_AMOUNT) ERR_INSUFFICIENT_STAKE)
        (asserts! (is-none existing-member) ERR_UNAUTHORIZED)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Create member record
        (map-set dao-members
            { member: member }
            {
                stake-amount: stake-amount,
                voting-weight: (calculate-voting-weight member),
                proposals-created: u0,
                votes-cast: u0,
                successful-votes: u0,
                reputation-score: u100, ;; Starting reputation
                pool-contributions: u0,
                joined-at: stacks-block-height,
                is-active: true
            }
        )
        
        ;; Update DAO counters
        (var-set member-counter (+ (var-get member-counter) u1))
        (var-set total-staked (+ (var-get total-staked) stake-amount))
        
        (ok true)
    )
)

;; Increase member stake
(define-public (increase-stake (additional-stake uint))
    (let (
        (member tx-sender)
        (member-info (unwrap! (get-member-info member) ERR_NOT_MEMBER))
    )
        (asserts! (> additional-stake u0) ERR_INVALID_PROPOSAL)
        (asserts! (get is-active member-info) ERR_NOT_MEMBER)
        
        ;; Transfer additional stake
        (try! (stx-transfer? additional-stake tx-sender (as-contract tx-sender)))
        
        ;; Update member stake
        (map-set dao-members
            { member: member }
            (merge member-info {
                stake-amount: (+ (get stake-amount member-info) additional-stake),
                voting-weight: (calculate-voting-weight member)
            })
        )
        
        ;; Update total staked
        (var-set total-staked (+ (var-get total-staked) additional-stake))
        
        (ok true)
    )
)

;; Create governance proposal
(define-public (create-proposal
                    (title (string-ascii 128))
                    (description (string-ascii 1024))
                    (proposal-type (string-ascii 32))
                    (target-id uint)
                    (target-value uint))
    (let (
        (proposer tx-sender)
        (proposal-id (+ (var-get proposal-counter) u1))
        (member-info (unwrap! (get-member-info proposer) ERR_NOT_MEMBER))
        (current-block stacks-block-height)
    )
        (asserts! (can-create-proposal proposer) ERR_INSUFFICIENT_STAKE)
        (asserts! (get is-active member-info) ERR_NOT_MEMBER)
        
        ;; Create proposal record
        (map-set proposals
            { proposal-id: proposal-id }
            {
                proposer: proposer,
                title: title,
                description: description,
                proposal-type: proposal-type,
                target-id: target-id,
                target-value: target-value,
                votes-for: u0,
                votes-against: u0,
                total-votes: u0,
                status: "discussion",
                created-at: current-block,
                discussion-deadline: (+ current-block DISCUSSION_PERIOD),
                voting-deadline: (+ current-block (+ DISCUSSION_PERIOD VOTING_PERIOD)),
                execution-deadline: (+ current-block (+ DISCUSSION_PERIOD (+ VOTING_PERIOD EXECUTION_PERIOD))),
                appeal-deadline: (+ current-block (+ DISCUSSION_PERIOD (+ VOTING_PERIOD (+ EXECUTION_PERIOD APPEAL_PERIOD))))
            }
        )
        
        ;; Update member proposal count
        (map-set dao-members
            { member: proposer }
            (merge member-info {
                proposals-created: (+ (get proposals-created member-info) u1)
            })
        )
        
        ;; Update proposal counter
        (var-set proposal-counter proposal-id)
        
        (ok proposal-id)
    )
)

;; Add discussion comment to proposal
(define-public (add-discussion-comment
                    (proposal-id uint)
                    (comment (string-ascii 1024))
                    (comment-type (string-ascii 20))
                    (comment-id uint))
    (let (
        (commenter tx-sender)
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (member-info (get-member-info commenter))
    )
        (asserts! (is-eq (get-proposal-phase proposal-id) "discussion") ERR_VOTING_CLOSED)
        
        ;; Add comment
        (map-set proposal-discussions
            { proposal-id: proposal-id, comment-id: comment-id }
            {
                commenter: commenter,
                comment: comment,
                comment-type: comment-type,
                timestamp: stacks-block-height
            }
        )
        
        ;; Small reputation boost for participation
        (match member-info
            member-data (
                map-set dao-members
                    { member: commenter }
                    (merge member-data {
                        reputation-score: (+ (get reputation-score member-data) u1)
                    })
            )
            true ;; Non-member commented - no reputation update
        )
        
        (ok true)
    )
)

;; Open proposal for voting (after discussion period)
(define-public (open-for-voting (proposal-id uint))
    (let (
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
        (asserts! (is-eq (get status proposal-info) "discussion") ERR_INVALID_PROPOSAL)
        (asserts! (is-eq (get-proposal-phase proposal-id) "voting") ERR_VOTING_CLOSED)
        
        ;; Update proposal status
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-info { status: "voting" })
        )
        
        (ok true)
    )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (vote bool) (reasoning (string-ascii 512)))
    (let (
        (voter tx-sender)
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (member-info (unwrap! (get-member-info voter) ERR_NOT_MEMBER))
        (voting-weight (calculate-voting-weight voter))
        (existing-vote (get-vote-info proposal-id voter))
    )
        (asserts! (is-eq (get status proposal-info) "voting") ERR_VOTING_CLOSED)
        (asserts! (is-eq (get-proposal-phase proposal-id) "voting") ERR_VOTING_CLOSED)
        (asserts! (get is-active member-info) ERR_NOT_MEMBER)
        (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
        (asserts! (> voting-weight u0) ERR_INSUFFICIENT_STAKE)
        
        ;; Record vote
        (map-set member-votes
            { proposal-id: proposal-id, voter: voter }
            {
                vote: vote,
                voting-weight: voting-weight,
                reasoning: reasoning,
                timestamp: stacks-block-height
            }
        )
        
        ;; Update proposal vote counts
        (let (
            (updated-proposal (if vote
                                (merge proposal-info {
                                    votes-for: (+ (get votes-for proposal-info) voting-weight),
                                    total-votes: (+ (get total-votes proposal-info) voting-weight)
                                })
                                (merge proposal-info {
                                    votes-against: (+ (get votes-against proposal-info) voting-weight),
                                    total-votes: (+ (get total-votes proposal-info) voting-weight)
                                })))
        )
            (map-set proposals
                { proposal-id: proposal-id }
                updated-proposal
            )
        )
        
        ;; Update member voting history
        (map-set dao-members
            { member: voter }
            (merge member-info {
                votes-cast: (+ (get votes-cast member-info) u1),
                reputation-score: (+ (get reputation-score member-info) u2)
            })
        )
        
        (ok true)
    )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
    (let (
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (is-approved (is-proposal-approved proposal-id))
        (has-quorum (has-reached-quorum proposal-id))
    )
        (asserts! (is-eq (get status proposal-info) "voting") ERR_PROPOSAL_EXECUTED)
        (asserts! (is-eq (get-proposal-phase proposal-id) "execution") ERR_VOTING_CLOSED)
        
        ;; Determine final status
        (let (
            (final-status (if (and is-approved has-quorum) "passed" "rejected"))
        )
            ;; Update proposal status
            (map-set proposals
                { proposal-id: proposal-id }
                (merge proposal-info { status: final-status })
            )
            
            (ok is-approved)
        )
    )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (executor tx-sender)
        (member-info (get-member-info executor))
    )
        (asserts! (is-eq (get status proposal-info) "passed") ERR_INVALID_PROPOSAL)
        (asserts! (is-eq (get-proposal-phase proposal-id) "execution") ERR_VOTING_CLOSED)
        
        ;; Record execution
        (map-set proposal-executions
            { proposal-id: proposal-id }
            {
                executed-by: executor,
                executed-at: stacks-block-height,
                execution-result: true,
                execution-details: "Proposal executed successfully"
            }
        )
        
        ;; Update proposal status
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-info { status: "executed" })
        )
        
        ;; Update executor reputation
        (match member-info
            member-data (
                map-set dao-members
                    { member: executor }
                    (merge member-data {
                        reputation-score: (+ (get reputation-score member-data) u10)
                    })
            )
            true ;; Non-member executed - no reputation update
        )
        
        (ok true)
    )
)

;; Submit appeal for rejected proposal
(define-public (submit-appeal
                    (proposal-id uint)
                    (appeal-reason (string-ascii 1024))
                    (new-evidence (string-ascii 512)))
    (let (
        (proposal-info (unwrap! (get-proposal-info proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (appealer tx-sender)
        (member-info (unwrap! (get-member-info appealer) ERR_NOT_MEMBER))
        (existing-appeal (get-appeal-info proposal-id))
    )
        (asserts! (is-eq (get status proposal-info) "rejected") ERR_INVALID_PROPOSAL)
        (asserts! (is-eq (get-proposal-phase proposal-id) "appeal") ERR_APPEAL_PERIOD_EXPIRED)
        (asserts! (get is-active member-info) ERR_NOT_MEMBER)
        (asserts! (is-none existing-appeal) ERR_ALREADY_APPEALED)
        
        ;; Create appeal record
        (map-set proposal-appeals
            { proposal-id: proposal-id }
            {
                appealer: appealer,
                appeal-reason: appeal-reason,
                new-evidence: new-evidence,
                appeal-votes-for: u0,
                appeal-votes-against: u0,
                appeal-total-votes: u0,
                appeal-status: "voting",
                appealed-at: stacks-block-height,
                appeal-voting-deadline: (+ stacks-block-height VOTING_PERIOD)
            }
        )
        
        ;; Update proposal status
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-info { status: "appealed" })
        )
        
        (ok true)
    )
)

;; Emergency pause function
(define-public (emergency-pause-member (member principal))
    (let (
        (member-info (unwrap! (get-member-info member) ERR_NOT_MEMBER))
    )
        ;; Only contract owner can pause members initially
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        
        ;; Deactivate member
        (map-set dao-members
            { member: member }
            (merge member-info { is-active: false })
        )
        
        (ok true)
    )
)

;; title: dao-governance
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

