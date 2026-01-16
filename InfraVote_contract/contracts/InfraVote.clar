;; title: InfraVote
;; version: 1.0.0
;; summary: On-chain voting system for municipal budget allocation
;; description: Ranked-choice voting for infrastructure investments with escrow-based project fund releases

;; ============================================
;; CONSTANTS
;; ============================================

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u101))
(define-constant ERR-PROPOSAL-ALREADY-EXISTS (err u102))
(define-constant ERR-VOTING-NOT-ACTIVE (err u103))
(define-constant ERR-VOTING-STILL-ACTIVE (err u104))
(define-constant ERR-ALREADY-VOTED (err u105))
(define-constant ERR-INVALID-RANKING (err u106))
(define-constant ERR-INSUFFICIENT-FUNDS (err u107))
(define-constant ERR-MILESTONE-NOT-FOUND (err u108))
(define-constant ERR-MILESTONE-NOT-READY (err u109))
(define-constant ERR-INVALID-MILESTONE-ORDER (err u110))
(define-constant ERR-PROJECT-NOT-APPROVED (err u111))
(define-constant ERR-FUNDS-ALREADY-RELEASED (err u112))
(define-constant ERR-INVALID-VOTE-COUNT (err u113))
(define-constant ERR-CYCLE-NOT-FOUND (err u114))
(define-constant ERR-CYCLE-NOT-FINALIZED (err u115))
(define-constant ERR-INVALID-DESCRIPTION (err u116))

;; Proposal status
(define-constant STATUS-PENDING u0)
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-REJECTED u3)
(define-constant STATUS-COMPLETED u4)

;; Milestone status
(define-constant MILESTONE-PENDING u0)
(define-constant MILESTONE-IN-PROGRESS u1)
(define-constant MILESTONE-COMPLETED u2)
(define-constant MILESTONE-APPROVED u3)

;; Maximum rankings per vote (for ranked-choice)
(define-constant MAX-RANKINGS u5)

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; ============================================
;; DATA VARIABLES
;; ============================================

;; Track proposal IDs
(define-data-var proposal-nonce uint u0)

;; Track voting cycles
(define-data-var current-cycle uint u0)

;; Total budget pool available
(define-data-var total-budget uint u0)

;; Minimum votes required for quorum (percentage * 100, e.g., 1000 = 10%)
(define-data-var quorum-threshold uint u1000)

;; ============================================
;; DATA MAPS
;; ============================================

;; Voting cycle information
(define-map voting-cycles
    uint  ;; cycle-id
    {
        start-block: uint,
        end-block: uint,
        budget-amount: uint,
        total-voters: uint,
        finalized: bool
    }
)

;; Infrastructure project proposals
(define-map proposals
    uint  ;; proposal-id
    {
        title: (string-ascii 100),
        description: (string-ascii 500),
        proposer: principal,
        requested-amount: uint,
        cycle-id: uint,
        status: uint,
        total-votes: uint,
        milestone-count: uint,
        created-at: uint
    }
)

;; Proposal milestones for escrow release
(define-map milestones
    { proposal-id: uint, milestone-id: uint }
    {
        description: (string-ascii 200),
        amount: uint,
        status: uint,
        approvals: uint,
        rejections: uint,
        completed-at: uint
    }
)

;; Track voter rankings per cycle
(define-map voter-rankings
    { voter: principal, cycle-id: uint }
    {
        has-voted: bool,
        rankings: (list 5 uint)  ;; List of proposal IDs in ranked order
    }
)

;; Track individual votes for ranked-choice calculation
(define-map vote-counts
    { proposal-id: uint, rank: uint }
    uint  ;; Number of votes at this rank
)

;; Escrow funds per proposal
(define-map escrow-balances
    uint  ;; proposal-id
    uint  ;; escrowed amount
)

;; Track milestone approval votes
(define-map milestone-votes
    { proposal-id: uint, milestone-id: uint, voter: principal }
    bool  ;; true = approve, false = reject
)

;; Authorized validators for milestone approvals
(define-map validators
    principal
    bool
)

;; ============================================
;; AUTHORIZATION FUNCTIONS
;; ============================================

(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-validator (account principal))
    (default-to false (map-get? validators account))
)

;; ============================================
;; ADMIN FUNCTIONS
;; ============================================

;; Add a validator
(define-public (add-validator (validator principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (ok (map-set validators validator true))
    )
)

;; Remove a validator
(define-public (remove-validator (validator principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (ok (map-delete validators validator))
    )
)

;; Set quorum threshold
(define-public (set-quorum-threshold (threshold uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (ok (var-set quorum-threshold threshold))
    )
)

;; ============================================
;; VOTING CYCLE FUNCTIONS
;; ============================================

;; Start a new voting cycle
(define-public (start-voting-cycle (duration-blocks uint) (budget uint))
    (let
        (
            (new-cycle-id (+ (var-get current-cycle) u1))
            (start stacks-block-height)
            (end (+ stacks-block-height duration-blocks))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

        ;; Set the new cycle
        (map-set voting-cycles new-cycle-id
            {
                start-block: start,
                end-block: end,
                budget-amount: budget,
                total-voters: u0,
                finalized: false
            }
        )

        (var-set current-cycle new-cycle-id)
        (var-set total-budget (+ (var-get total-budget) budget))

        (ok new-cycle-id)
    )
)

;; Check if voting is active for current cycle
(define-read-only (is-voting-active)
    (match (map-get? voting-cycles (var-get current-cycle))
        cycle (and
            (>= stacks-block-height (get start-block cycle))
            (<= stacks-block-height (get end-block cycle))
            (not (get finalized cycle))
        )
        false
    )
)

;; ============================================
;; PROPOSAL FUNCTIONS
;; ============================================

;; Submit a new infrastructure proposal
(define-public (submit-proposal
    (title (string-ascii 100))
    (description (string-ascii 500))
    (requested-amount uint)
    (milestone-descriptions (list 5 (string-ascii 200)))
    (milestone-amounts (list 5 uint))
)
    (let
        (
            (proposal-id (+ (var-get proposal-nonce) u1))
            (cycle-id (var-get current-cycle))
            (milestone-count (len milestone-descriptions))
        )
        ;; Verify voting is active
        (asserts! (is-voting-active) ERR-VOTING-NOT-ACTIVE)

        ;; Verify milestone data is valid
        (asserts! (is-eq (len milestone-descriptions) (len milestone-amounts)) ERR-INVALID-RANKING)
        (asserts! (> milestone-count u0) ERR-INVALID-DESCRIPTION)

        ;; Create the proposal
        (map-set proposals proposal-id
            {
                title: title,
                description: description,
                proposer: tx-sender,
                requested-amount: requested-amount,
                cycle-id: cycle-id,
                status: STATUS-PENDING,
                total-votes: u0,
                milestone-count: milestone-count,
                created-at: stacks-block-height
            }
        )

        ;; Create milestones
        (fold create-milestone-fold
            (list u0 u1 u2 u3 u4)
            {
                proposal-id: proposal-id,
                descriptions: milestone-descriptions,
                amounts: milestone-amounts,
                count: milestone-count
            }
        )

        (var-set proposal-nonce proposal-id)

        (ok proposal-id)
    )
)

;; Helper to create milestones (fold function)
(define-private (create-milestone-fold
    (index uint)
    (state { proposal-id: uint, descriptions: (list 5 (string-ascii 200)), amounts: (list 5 uint), count: uint })
)
    (begin
        (if (< index (get count state))
            (map-set milestones
                { proposal-id: (get proposal-id state), milestone-id: index }
                {
                    description: (default-to "" (element-at (get descriptions state) index)),
                    amount: (default-to u0 (element-at (get amounts state) index)),
                    status: MILESTONE-PENDING,
                    approvals: u0,
                    rejections: u0,
                    completed-at: u0
                }
            )
            false
        )
        state
    )
)

;; ============================================
;; RANKED-CHOICE VOTING FUNCTIONS
;; ============================================

;; Cast ranked-choice vote
(define-public (cast-ranked-vote (rankings (list 5 uint)))
    (let
        (
            (cycle-id (var-get current-cycle))
            (voter tx-sender)
        )
        ;; Verify voting is active
        (asserts! (is-voting-active) ERR-VOTING-NOT-ACTIVE)

        ;; Check if already voted
        (asserts!
            (is-none (map-get? voter-rankings { voter: voter, cycle-id: cycle-id }))
            ERR-ALREADY-VOTED
        )

        ;; Validate rankings (all proposals must exist)
        (asserts! (> (len rankings) u0) ERR-INVALID-RANKING)
        (asserts! (fold validate-proposal-exists rankings true) ERR-PROPOSAL-NOT-FOUND)

        ;; Record the vote
        (map-set voter-rankings
            { voter: voter, cycle-id: cycle-id }
            { has-voted: true, rankings: rankings }
        )

        ;; Update vote counts for each ranking position
        (fold record-vote-count
            (list u0 u1 u2 u3 u4)
            { rankings: rankings, len: (len rankings) }
        )

        ;; Update cycle voter count
        (match (map-get? voting-cycles cycle-id)
            cycle (map-set voting-cycles cycle-id
                (merge cycle { total-voters: (+ (get total-voters cycle) u1) })
            )
            false
        )

        (ok true)
    )
)

;; Validate that a proposal exists
(define-private (validate-proposal-exists (proposal-id uint) (valid bool))
    (and valid (is-some (map-get? proposals proposal-id)))
)

;; Record vote count for each ranking position
(define-private (record-vote-count
    (index uint)
    (state { rankings: (list 5 uint), len: uint })
)
    (begin
        (if (< index (get len state))
            (match (element-at (get rankings state) index)
                proposal-id (begin
                    (map-set vote-counts
                        { proposal-id: proposal-id, rank: index }
                        (+ (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: index })) u1)
                    )
                    true
                )
                false
            )
            false
        )
        state
    )
)

;; ============================================
;; VOTE TALLYING FUNCTIONS
;; ============================================

;; Finalize voting cycle and determine winners
(define-public (finalize-voting-cycle)
    (let
        (
            (cycle-id (var-get current-cycle))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

        ;; Verify voting period has ended
        (match (map-get? voting-cycles cycle-id)
            cycle (begin
                (asserts! (> stacks-block-height (get end-block cycle)) ERR-VOTING-STILL-ACTIVE)
                (asserts! (not (get finalized cycle)) ERR-CYCLE-NOT-FOUND)

                ;; Mark cycle as finalized
                (map-set voting-cycles cycle-id
                    (merge cycle { finalized: true })
                )

                (ok true)
            )
            ERR-CYCLE-NOT-FOUND
        )
    )
)

;; Calculate weighted score for a proposal (simplified ranked-choice)
;; Score = (5 * rank1_votes) + (4 * rank2_votes) + (3 * rank3_votes) + (2 * rank4_votes) + (1 * rank5_votes)
(define-read-only (get-proposal-score (proposal-id uint))
    (let
        (
            (rank0-votes (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: u0 })))
            (rank1-votes (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: u1 })))
            (rank2-votes (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: u2 })))
            (rank3-votes (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: u3 })))
            (rank4-votes (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: u4 })))
        )
        (+
            (* rank0-votes u5)
            (+
                (* rank1-votes u4)
                (+
                    (* rank2-votes u3)
                    (+
                        (* rank3-votes u2)
                        (* rank4-votes u1)
                    )
                )
            )
        )
    )
)

;; Approve a proposal and fund its escrow
(define-public (approve-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
            (requested (get requested-amount proposal))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status proposal) STATUS-PENDING) ERR-PROJECT-NOT-APPROVED)

        ;; Check cycle is finalized
        (let
            (
                (cycle (unwrap! (map-get? voting-cycles (get cycle-id proposal)) ERR-CYCLE-NOT-FOUND))
            )
            (asserts! (get finalized cycle) ERR-CYCLE-NOT-FINALIZED)
        )

        ;; Update proposal status
        (map-set proposals proposal-id
            (merge proposal { status: STATUS-APPROVED })
        )

        ;; Set escrow balance
        (map-set escrow-balances proposal-id requested)

        (ok true)
    )
)

;; ============================================
;; ESCROW AND MILESTONE FUNCTIONS
;; ============================================

;; Deposit funds to contract (for budget allocation)
(define-public (deposit-funds)
    (let
        (
            (amount (stx-get-balance tx-sender))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (> amount u0) ERR-INSUFFICIENT-FUNDS)

        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        (var-set total-budget (+ (var-get total-budget) amount))

        (ok amount)
    )
)

;; Mark milestone as completed (by proposer)
(define-public (complete-milestone (proposal-id uint) (milestone-id uint))
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
            (milestone (unwrap! (map-get? milestones { proposal-id: proposal-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
        )
        ;; Only proposer can mark complete
        (asserts! (is-eq tx-sender (get proposer proposal)) ERR-NOT-AUTHORIZED)

        ;; Proposal must be approved
        (asserts! (is-eq (get status proposal) STATUS-APPROVED) ERR-PROJECT-NOT-APPROVED)

        ;; Milestone must be pending or in-progress
        (asserts! (<= (get status milestone) MILESTONE-IN-PROGRESS) ERR-MILESTONE-NOT-READY)

        ;; If not first milestone, previous must be approved
        (if (> milestone-id u0)
            (let
                (
                    (prev-milestone (unwrap! (map-get? milestones { proposal-id: proposal-id, milestone-id: (- milestone-id u1) }) ERR-MILESTONE-NOT-FOUND))
                )
                (asserts! (is-eq (get status prev-milestone) MILESTONE-APPROVED) ERR-INVALID-MILESTONE-ORDER)
                true
            )
            true
        )

        ;; Update milestone status
        (map-set milestones
            { proposal-id: proposal-id, milestone-id: milestone-id }
            (merge milestone {
                status: MILESTONE-COMPLETED,
                completed-at: stacks-block-height
            })
        )

        (ok true)
    )
)

;; Vote on milestone completion (validators only)
(define-public (vote-milestone (proposal-id uint) (milestone-id uint) (approve bool))
    (let
        (
            (milestone (unwrap! (map-get? milestones { proposal-id: proposal-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
        )
        ;; Must be validator
        (asserts! (is-validator tx-sender) ERR-NOT-AUTHORIZED)

        ;; Milestone must be completed (awaiting approval)
        (asserts! (is-eq (get status milestone) MILESTONE-COMPLETED) ERR-MILESTONE-NOT-READY)

        ;; Check if already voted
        (asserts!
            (is-none (map-get? milestone-votes { proposal-id: proposal-id, milestone-id: milestone-id, voter: tx-sender }))
            ERR-ALREADY-VOTED
        )

        ;; Record vote
        (map-set milestone-votes
            { proposal-id: proposal-id, milestone-id: milestone-id, voter: tx-sender }
            approve
        )

        ;; Update approval/rejection counts
        (map-set milestones
            { proposal-id: proposal-id, milestone-id: milestone-id }
            (if approve
                (merge milestone { approvals: (+ (get approvals milestone) u1) })
                (merge milestone { rejections: (+ (get rejections milestone) u1) })
            )
        )

        (ok true)
    )
)

;; Approve milestone and release funds (requires majority validator approval)
(define-public (approve-and-release-milestone (proposal-id uint) (milestone-id uint))
    (let
        (
            (milestone (unwrap! (map-get? milestones { proposal-id: proposal-id, milestone-id: milestone-id }) ERR-MILESTONE-NOT-FOUND))
            (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
            (escrow-amount (default-to u0 (map-get? escrow-balances proposal-id)))
            (release-amount (get amount milestone))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)

        ;; Milestone must be completed
        (asserts! (is-eq (get status milestone) MILESTONE-COMPLETED) ERR-MILESTONE-NOT-READY)

        ;; Must have more approvals than rejections
        (asserts! (> (get approvals milestone) (get rejections milestone)) ERR-MILESTONE-NOT-READY)

        ;; Check escrow has sufficient funds
        (asserts! (>= escrow-amount release-amount) ERR-INSUFFICIENT-FUNDS)

        ;; Update milestone status
        (map-set milestones
            { proposal-id: proposal-id, milestone-id: milestone-id }
            (merge milestone { status: MILESTONE-APPROVED })
        )

        ;; Update escrow balance
        (map-set escrow-balances proposal-id (- escrow-amount release-amount))

        ;; Transfer funds to proposer
        (try! (as-contract (stx-transfer? release-amount tx-sender (get proposer proposal))))

        (ok release-amount)
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

;; Get current voting cycle
(define-read-only (get-current-cycle)
    (var-get current-cycle)
)

;; Get voting cycle details
(define-read-only (get-voting-cycle (cycle-id uint))
    (map-get? voting-cycles cycle-id)
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

;; Get milestone details
(define-read-only (get-milestone (proposal-id uint) (milestone-id uint))
    (map-get? milestones { proposal-id: proposal-id, milestone-id: milestone-id })
)

;; Get escrow balance for a proposal
(define-read-only (get-escrow-balance (proposal-id uint))
    (default-to u0 (map-get? escrow-balances proposal-id))
)

;; Get voter's rankings for a cycle
(define-read-only (get-voter-rankings (voter principal) (cycle-id uint))
    (map-get? voter-rankings { voter: voter, cycle-id: cycle-id })
)

;; Get vote count at specific rank for proposal
(define-read-only (get-vote-count (proposal-id uint) (rank uint))
    (default-to u0 (map-get? vote-counts { proposal-id: proposal-id, rank: rank }))
)

;; Get total budget
(define-read-only (get-total-budget)
    (var-get total-budget)
)

;; Check if address is validator
(define-read-only (check-is-validator (account principal))
    (is-validator account)
)

;; Get proposal nonce (total proposals created)
(define-read-only (get-proposal-count)
    (var-get proposal-nonce)
)

;; Get quorum threshold
(define-read-only (get-quorum-threshold)
    (var-get quorum-threshold)
)
