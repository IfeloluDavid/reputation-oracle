;; Reputation Oracle - Decentralized Reputation & Identity System
;; A comprehensive on-chain reputation protocol with verifiable credentials

;; Constants
(define-constant contract-owner tx-sender)

;; Error codes
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-insufficient-stake (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-input (err u205))
(define-constant err-contract-paused (err u206))
(define-constant err-credential-expired (err u207))
(define-constant err-credential-revoked (err u208))
(define-constant err-cannot-self-endorse (err u209))
(define-constant err-endorsement-exists (err u210))
(define-constant err-no-endorsement (err u211))
(define-constant err-invalid-score (err u212))
(define-constant err-cooldown-active (err u213))
(define-constant err-not-authority (err u214))

;; Constants for scoring
(define-constant max-score u10000)
(define-constant min-endorsement-stake u10000000) ;; 10 STX
(define-constant authority-stake u50000000) ;; 50 STX
(define-constant blocks-per-month u4380)
(define-constant decay-rate u100) ;; 1% per month (in basis points)

;; Reputation weight constants (in basis points)
(define-constant trust-weight u4000) ;; 40%
(define-constant activity-weight u2000) ;; 20%
(define-constant skill-weight u2500) ;; 25%
(define-constant reliability-weight u1500) ;; 15%

;; Data variables
(define-data-var contract-paused bool false)
(define-data-var total-profiles uint u0)
(define-data-var total-endorsements uint u0)
(define-data-var total-credentials uint u0)
(define-data-var endorsement-stake-requirement uint min-endorsement-stake)
(define-data-var decay-rate-bps uint decay-rate)

;; Data structures

;; User profile
(define-map user-profiles
    principal
    {
        name: (string-ascii 50),
        bio: (string-ascii 200),
        created-at: uint,
        last-active: uint,
        total-endorsements-received: uint,
        total-endorsements-given: uint,
        profile-active: bool
    }
)

;; Reputation scores (multi-dimensional)
(define-map reputation-scores
    principal
    {
        trust-score: uint,
        activity-score: uint,
        skill-score: uint,
        reliability-score: uint,
        last-updated: uint
    }
)

;; Endorsements (with stake)
(define-map endorsements
    {endorser: principal, endorsed: principal}
    {
        stake-amount: uint,
        endorsement-strength: uint,
        created-at: uint,
        comment: (string-ascii 200),
        active: bool
    }
)

;; Credentials
(define-map credentials
    {holder: principal, credential-type: (string-ascii 50)}
    {
        issuer: principal,
        issued-at: uint,
        expires-at: uint,
        revoked: bool,
        metadata: (string-ascii 200)
    }
)

;; Credential authorities (trusted issuers)
(define-map credential-authorities
    principal
    {
        authority-name: (string-ascii 50),
        stake-amount: uint,
        credentials-issued: uint,
        registered-at: uint,
        active: bool
    }
)

;; User stakes (total STX staked by user)
(define-map user-stakes principal uint)

;; Endorsement count per user
(define-map endorsement-counts
    principal
    {received: uint, given: uint}
)

;; Read-only functions

(define-read-only (get-profile (user principal))
    (map-get? user-profiles user)
)

(define-read-only (get-reputation-scores (user principal))
    (map-get? reputation-scores user)
)

(define-read-only (get-composite-score (user principal))
    (let
        (
            (scores (get-reputation-scores user))
            (profile (get-profile user))
        )
        (match scores
            score-data
            (let
                (
                    (trust (get trust-score score-data))
                    (activity (get activity-score score-data))
                    (skill (get skill-score score-data))
                    (reliability (get reliability-score score-data))
                    (last-update (get last-updated score-data))
                )
                (match profile
                    prof
                    (let
                        (
                            (blocks-since-update (- stacks-block-height last-update))
                            (decay-factor (calculate-decay-factor blocks-since-update))
                            ;; Apply decay
                            (decayed-trust (/ (* trust decay-factor) u10000))
                            (decayed-activity (/ (* activity decay-factor) u10000))
                            (decayed-skill (/ (* skill decay-factor) u10000))
                            (decayed-reliability (/ (* reliability decay-factor) u10000))
                            ;; Calculate weighted composite
                            (weighted-sum (+ 
                                (/ (* decayed-trust trust-weight) u10000)
                                (+ (/ (* decayed-activity activity-weight) u10000)
                                    (+ (/ (* decayed-skill skill-weight) u10000)
                                        (/ (* decayed-reliability reliability-weight) u10000)
                                    )
                                )
                            ))
                        )
                        (ok weighted-sum)
                    )
                    (ok u0)
                )
            )
            (ok u0)
        )
    )
)

(define-read-only (get-trust-score (user principal))
    (match (get-reputation-scores user)
        scores (ok (get trust-score scores))
        (ok u0)
    )
)

(define-read-only (get-activity-score (user principal))
    (match (get-reputation-scores user)
        scores (ok (get activity-score scores))
        (ok u0)
    )
)

(define-read-only (get-skill-score (user principal))
    (match (get-reputation-scores user)
        scores (ok (get skill-score scores))
        (ok u0)
    )
)

(define-read-only (get-reliability-score (user principal))
    (match (get-reputation-scores user)
        scores (ok (get reliability-score scores))
        (ok u0)
    )
)

(define-read-only (verify-credential (holder principal) (credential-type (string-ascii 50)))
    (match (map-get? credentials {holder: holder, credential-type: credential-type})
        cred
        (let
            (
                (expired (> stacks-block-height (get expires-at cred)))
                (revoked (get revoked cred))
            )
            (ok (and (not expired) (not revoked)))
        )
        (ok false)
    )
)

(define-read-only (get-credential (holder principal) (credential-type (string-ascii 50)))
    (map-get? credentials {holder: holder, credential-type: credential-type})
)

(define-read-only (get-endorsement (endorser principal) (endorsed principal))
    (map-get? endorsements {endorser: endorser, endorsed: endorsed})
)

(define-read-only (get-user-stake (user principal))
    (default-to u0 (map-get? user-stakes user))
)

(define-read-only (is-credential-authority (user principal))
    (match (map-get? credential-authorities user)
        authority (ok (get active authority))
        (ok false)
    )
)

(define-read-only (get-authority-info (authority principal))
    (map-get? credential-authorities authority)
)

(define-read-only (is-paused)
    (var-get contract-paused)
)

(define-read-only (get-total-profiles)
    (var-get total-profiles)
)

(define-read-only (get-total-endorsements)
    (var-get total-endorsements)
)

(define-read-only (get-endorsement-counts (user principal))
    (default-to {received: u0, given: u0} (map-get? endorsement-counts user))
)

(define-read-only (get-reputation-details (user principal))
    (let
        (
            (profile (get-profile user))
            (scores (get-reputation-scores user))
            (composite (get-composite-score user))
            (counts (get-endorsement-counts user))
        )
        (ok {
            profile: profile,
            scores: scores,
            composite-score: composite,
            endorsement-counts: counts
        })
    )
)

;; Private helper functions

(define-private (calculate-decay-factor (blocks-elapsed uint))
    (let
        (
            (months-elapsed (/ blocks-elapsed blocks-per-month))
            (decay-bps (var-get decay-rate-bps))
            ;; Each month reduces by decay-rate %
            ;; decay-factor = (1 - decay-rate) ^ months
            ;; Simplified: max(5000, 10000 - (months * decay-rate))
            (factor (if (<= months-elapsed u0)
                u10000
                (let
                    (
                        (total-decay (* months-elapsed decay-bps))
                        (remaining (if (> u10000 total-decay) (- u10000 total-decay) u5000))
                    )
                    (if (< remaining u5000) u5000 remaining)
                )
            ))
        )
        factor
    )
)

(define-private (update-activity-score (user principal))
    (let
        (
            (current-scores (unwrap! (get-reputation-scores user) err-not-found))
            (current-activity (get activity-score current-scores))
            (new-activity (if (< current-activity max-score)
                (+ current-activity u10)
                max-score
            ))
        )
        (map-set reputation-scores user
            (merge current-scores {
                activity-score: new-activity,
                last-updated: stacks-block-height
            })
        )
        (ok true)
    )
)

;; Public functions

(define-public (create-profile (name (string-ascii 50)) (bio (string-ascii 200)))
    (let
        (
            (sender tx-sender)
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-none (get-profile sender)) err-already-exists)
        (asserts! (> (len name) u0) err-invalid-input)
        
        ;; Create profile
        (map-set user-profiles sender {
            name: name,
            bio: bio,
            created-at: stacks-block-height,
            last-active: stacks-block-height,
            total-endorsements-received: u0,
            total-endorsements-given: u0,
            profile-active: true
        })
        
        ;; Initialize reputation scores
        (map-set reputation-scores sender {
            trust-score: u1000,
            activity-score: u1000,
            skill-score: u0,
            reliability-score: u1000,
            last-updated: stacks-block-height
        })
        
        ;; Initialize endorsement counts
        (map-set endorsement-counts sender {received: u0, given: u0})
        
        ;; Update counters
        (var-set total-profiles (+ (var-get total-profiles) u1))
        
        (ok true)
    )
)

(define-public (update-profile (name (string-ascii 50)) (bio (string-ascii 200)))
    (let
        (
            (sender tx-sender)
            (current-profile (unwrap! (get-profile sender) err-not-found))
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (> (len name) u0) err-invalid-input)
        
        ;; Update profile
        (map-set user-profiles sender
            (merge current-profile {
                name: name,
                bio: bio,
                last-active: stacks-block-height
            })
        )
        
        ;; Update activity score
        (unwrap! (update-activity-score sender) err-not-found)
        
        (ok true)
    )
)

(define-public (endorse-user (endorsed principal) (strength uint) (comment (string-ascii 200)))
    (let
        (
            (endorser tx-sender)
            (stake-req (var-get endorsement-stake-requirement))
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (not (is-eq endorser endorsed)) err-cannot-self-endorse)
        (asserts! (is-some (get-profile endorsed)) err-not-found)
        (asserts! (is-some (get-profile endorser)) err-not-found)
        (asserts! (<= strength max-score) err-invalid-score)
        (asserts! (> strength u0) err-invalid-score)
        (asserts! (is-none (get-endorsement endorser endorsed)) err-endorsement-exists)
        
        ;; Transfer stake
        (try! (stx-transfer? stake-req endorser (as-contract tx-sender)))
        
        ;; Record endorsement
        (map-set endorsements
            {endorser: endorser, endorsed: endorsed}
            {
                stake-amount: stake-req,
                endorsement-strength: strength,
                created-at: stacks-block-height,
                comment: comment,
                active: true
            }
        )
        
        ;; Update stakes
        (map-set user-stakes endorser
            (+ (get-user-stake endorser) stake-req)
        )
        
        ;; Update endorsement counts
        (let
            (
                (endorser-counts (get-endorsement-counts endorser))
                (endorsed-counts (get-endorsement-counts endorsed))
            )
            (map-set endorsement-counts endorser
                (merge endorser-counts {given: (+ (get given endorser-counts) u1)})
            )
            (map-set endorsement-counts endorsed
                (merge endorsed-counts {received: (+ (get received endorsed-counts) u1)})
            )
        )
        
        ;; Update trust score of endorsed user
        (let
            (
                (current-scores (default-to 
                    {trust-score: u0, activity-score: u0, skill-score: u0, reliability-score: u0, last-updated: stacks-block-height}
                    (get-reputation-scores endorsed)
                ))
                (current-trust (get trust-score current-scores))
                (endorser-composite (unwrap-panic (get-composite-score endorser)))
                ;; Weight endorsement by endorser's reputation
                (weighted-strength (/ (* strength endorser-composite) max-score))
                ;; Add weighted strength (capped at max-score)
                (new-trust (if (< (+ current-trust (/ weighted-strength u10)) max-score)
                    (+ current-trust (/ weighted-strength u10))
                    max-score
                ))
            )
            (map-set reputation-scores endorsed
                (merge current-scores {
                    trust-score: new-trust,
                    last-updated: stacks-block-height
                })
            )
        )
        
        ;; Update profiles
        (let
            (
                (endorser-profile (unwrap! (get-profile endorser) err-not-found))
                (endorsed-profile (unwrap! (get-profile endorsed) err-not-found))
            )
            (map-set user-profiles endorser
                (merge endorser-profile {
                    total-endorsements-given: (+ (get total-endorsements-given endorser-profile) u1),
                    last-active: stacks-block-height
                })
            )
            (map-set user-profiles endorsed
                (merge endorsed-profile {
                    total-endorsements-received: (+ (get total-endorsements-received endorsed-profile) u1)
                })
            )
        )
        
        ;; Update counters
        (var-set total-endorsements (+ (var-get total-endorsements) u1))
        
        (ok true)
    )
)

(define-public (withdraw-endorsement (endorsed principal))
    (let
        (
            (endorser tx-sender)
            (endorsement (unwrap! (get-endorsement endorser endorsed) err-no-endorsement))
            (stake-amount (get stake-amount endorsement))
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get active endorsement) err-no-endorsement)
        
        ;; Mark endorsement as inactive
        (map-set endorsements
            {endorser: endorser, endorsed: endorsed}
            (merge endorsement {active: false})
        )
        
        ;; Return stake
        (try! (as-contract (stx-transfer? stake-amount tx-sender endorser)))
        
        ;; Update stakes
        (map-set user-stakes endorser
            (- (get-user-stake endorser) stake-amount)
        )
        
        ;; Update endorsement counts
        (let
            (
                (endorser-counts (get-endorsement-counts endorser))
                (endorsed-counts (get-endorsement-counts endorsed))
            )
            (map-set endorsement-counts endorser
                (merge endorser-counts {given: (- (get given endorser-counts) u1)})
            )
            (map-set endorsement-counts endorsed
                (merge endorsed-counts {received: (- (get received endorsed-counts) u1)})
            )
        )
        
        ;; Reduce trust score slightly
        (let
            (
                (current-scores (unwrap! (get-reputation-scores endorsed) err-not-found))
                (current-trust (get trust-score current-scores))
                (reduction (/ (get endorsement-strength endorsement) u100))
                (new-trust (if (> current-trust reduction) (- current-trust reduction) u0))
            )
            (map-set reputation-scores endorsed
                (merge current-scores {
                    trust-score: new-trust,
                    last-updated: stacks-block-height
                })
            )
        )
        
        (ok true)
    )
)

(define-public (register-credential-authority (authority-name (string-ascii 50)))
    (let
        (
            (sender tx-sender)
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-some (get-profile sender)) err-not-found)
        (asserts! (is-none (map-get? credential-authorities sender)) err-already-exists)
        (asserts! (> (len authority-name) u0) err-invalid-input)
        
        ;; Transfer authority stake
        (try! (stx-transfer? authority-stake sender (as-contract tx-sender)))
        
        ;; Register authority
        (map-set credential-authorities sender {
            authority-name: authority-name,
            stake-amount: authority-stake,
            credentials-issued: u0,
            registered-at: stacks-block-height,
            active: true
        })
        
        ;; Update user stake
        (map-set user-stakes sender
            (+ (get-user-stake sender) authority-stake)
        )
        
        (ok true)
    )
)

(define-public (issue-credential 
    (holder principal) 
    (credential-type (string-ascii 50))
    (validity-blocks uint)
    (metadata (string-ascii 200))
)
    (let
        (
            (issuer tx-sender)
            (authority (unwrap! (map-get? credential-authorities issuer) err-not-authority))
            (expires-at (+ stacks-block-height validity-blocks))
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (get active authority) err-not-authority)
        (asserts! (is-some (get-profile holder)) err-not-found)
        (asserts! (> validity-blocks u0) err-invalid-input)
        
        ;; Issue credential
        (map-set credentials
            {holder: holder, credential-type: credential-type}
            {
                issuer: issuer,
                issued-at: stacks-block-height,
                expires-at: expires-at,
                revoked: false,
                metadata: metadata
            }
        )
        
        ;; Update authority stats
        (map-set credential-authorities issuer
            (merge authority {
                credentials-issued: (+ (get credentials-issued authority) u1)
            })
        )
        
        ;; Boost skill score
        (let
            (
                (current-scores (default-to 
                    {trust-score: u0, activity-score: u0, skill-score: u0, reliability-score: u0, last-updated: stacks-block-height}
                    (get-reputation-scores holder)
                ))
                (current-skill (get skill-score current-scores))
                (new-skill (if (< (+ current-skill u500) max-score)
                    (+ current-skill u500)
                    max-score
                ))
            )
            (map-set reputation-scores holder
                (merge current-scores {
                    skill-score: new-skill,
                    last-updated: stacks-block-height
                })
            )
        )
        
        ;; Update counters
        (var-set total-credentials (+ (var-get total-credentials) u1))
        
        (ok true)
    )
)

(define-public (revoke-credential (holder principal) (credential-type (string-ascii 50)))
    (let
        (
            (issuer tx-sender)
            (credential (unwrap! (get-credential holder credential-type) err-not-found))
        )
        ;; Guards
        (asserts! (not (var-get contract-paused)) err-contract-paused)
        (asserts! (is-eq issuer (get issuer credential)) err-unauthorized)
        (asserts! (not (get revoked credential)) err-credential-revoked)
        
        ;; Revoke credential
        (map-set credentials
            {holder: holder, credential-type: credential-type}
            (merge credential {revoked: true})
        )
        
        ;; Reduce skill score
        (let
            (
                (current-scores (unwrap! (get-reputation-scores holder) err-not-found))
                (current-skill (get skill-score current-scores))
                (new-skill (if (> current-skill u300) (- current-skill u300) u0))
            )
            (map-set reputation-scores holder
                (merge current-scores {
                    skill-score: new-skill,
                    last-updated: stacks-block-height
                })
            )
        )
        
        (ok true)
    )
)

;; Admin functions

(define-public (pause-contract (paused bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set contract-paused paused)
        (ok true)
    )
)

(define-public (update-stake-requirement (new-requirement uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (>= new-requirement u1000000) err-invalid-input)
        (var-set endorsement-stake-requirement new-requirement)
        (ok true)
    )
)

(define-public (update-decay-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-rate u1000) err-invalid-input)
        (var-set decay-rate-bps new-rate)
        (ok true)
    )
)