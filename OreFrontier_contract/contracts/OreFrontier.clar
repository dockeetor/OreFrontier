;; OreFrontier
;; A synthetic asset contract for space mining sector exposure
;; Allows users to mint, burn, and trade synthetic ORE tokens
;; pegged to an index of space mining sector assets.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-INSUFFICIENT-BALANCE    (err u101))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u102))
(define-constant ERR-ZERO-AMOUNT             (err u103))
(define-constant ERR-TRANSFER-FAILED         (err u104))
(define-constant ERR-INVALID-PRICE           (err u105))
(define-constant ERR-POSITION-NOT-FOUND      (err u106))
(define-constant ERR-ALREADY-INITIALIZED     (err u107))
(define-constant ERR-NOT-INITIALIZED         (err u108))
(define-constant ERR-LIQUIDATION-NOT-ALLOWED (err u109))
(define-constant ERR-ORACLE-STALE            (err u110))
(define-constant ERR-BELOW-MIN-COLLATERAL    (err u111))
(define-constant ERR-PAUSED                  (err u112))
(define-constant ERR-SUPPLY-CAP              (err u113))

;; Collateral ratio constants (in basis points, 10000 = 100%)
;; Minimum collateral ratio: 150%
(define-constant MIN-COLLATERAL-RATIO u15000)
;; Liquidation threshold: 120%
(define-constant LIQUIDATION-RATIO u12000)
;; Liquidation bonus for liquidators: 10%
(define-constant LIQUIDATION-BONUS u1000)
;; Protocol fee on withdrawals: 0.3%
(define-constant PROTOCOL-FEE-BPS u30)
;; Basis points divisor
(define-constant BPS-DIVISOR u10000)
;; Precision multiplier (6 decimal places)
(define-constant PRECISION u1000000)
;; Oracle staleness window: ~144 blocks (~24 hours at 10 min/block)
(define-constant ORACLE-STALENESS-WINDOW u144)
;; Max supply cap for synthetic ORE tokens (100 million with 6 decimals)
(define-constant MAX-SUPPLY u100000000000000)

;; ============================================================
;; DATA VARS
;; ============================================================

;; Whether the contract has been initialized
(define-data-var initialized bool false)

;; Whether the contract is paused
(define-data-var contract-paused bool false)

;; Total supply of synthetic ORE tokens
(define-data-var total-supply uint u0)

;; Total STX collateral locked in the protocol (micro-STX)
(define-data-var total-collateral uint u0)

;; Current ORE price in micro-STX per ORE unit (set by oracle)
(define-data-var ore-price uint u1000000)

;; Block height at which the price was last updated
(define-data-var price-last-updated uint u0)

;; Accumulated protocol fees (in micro-STX)
(define-data-var protocol-fees-accumulated uint u0)

;; Address authorized to update the oracle price
(define-data-var oracle-address principal CONTRACT-OWNER)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Synthetic ORE token balances
(define-map ore-balances
  principal
  uint)

;; Allowances: owner -> spender -> approved amount
(define-map ore-allowances
  { owner: principal, spender: principal }
  uint)

;; Collateral positions per user
(define-map collateral-positions
  principal
  {
    collateral-stx: uint,  ;; STX deposited as collateral (micro-STX)
    minted-ore: uint,      ;; ORE tokens minted against this collateral
    last-updated: uint     ;; block height of last update
  })

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER))

(define-private (is-oracle)
  (is-eq tx-sender (var-get oracle-address)))

(define-private (assert-not-paused)
  (if (var-get contract-paused)
    ERR-PAUSED
    (ok true)))

(define-private (assert-initialized)
  (if (var-get initialized)
    (ok true)
    ERR-NOT-INITIALIZED))

;; Calculate collateral ratio in basis points
;; ratio = (collateral-stx * BPS-DIVISOR) / (minted-ore * price / PRECISION)
(define-private (calc-collateral-ratio
    (collateral-stx uint)
    (minted-ore uint)
    (price uint))
  (if (is-eq minted-ore u0)
    u0
    (let ((debt-in-stx (/ (* minted-ore price) PRECISION)))
      (if (is-eq debt-in-stx u0)
        u0
        (/ (* collateral-stx BPS-DIVISOR) debt-in-stx)))))

;; Get current ORE price, checking for staleness
(define-private (get-current-price)
  (let ((last-updated (var-get price-last-updated))
        (current-block stacks-block-height))
    (if (> (- current-block last-updated) ORACLE-STALENESS-WINDOW)
      ERR-ORACLE-STALE
      (ok (var-get ore-price)))))

;; Calculate protocol fee on an STX amount
(define-private (calc-protocol-fee (amount uint))
  (/ (* amount PROTOCOL-FEE-BPS) BPS-DIVISOR))

;; Credit ORE tokens to a recipient
(define-private (credit-ore (recipient principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? ore-balances recipient))))
    (map-set ore-balances recipient (+ current-balance amount))
    (var-set total-supply (+ (var-get total-supply) amount))
    (if false
      ERR-TRANSFER-FAILED
      (ok true))))

;; Debit ORE tokens from a sender
(define-private (debit-ore (sender principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? ore-balances sender))))
    (if (< current-balance amount)
      ERR-INSUFFICIENT-BALANCE
      (begin
        (map-set ore-balances sender (- current-balance amount))
        (var-set total-supply (- (var-get total-supply) amount))
        (ok true)))))

;; ============================================================
;; INITIALIZATION
;; ============================================================

;; Initialize the contract with a starting ORE price (micro-STX per ORE)
(define-public (initialize (initial-price uint))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (> initial-price u0) ERR-INVALID-PRICE)
    (var-set ore-price initial-price)
    (var-set price-last-updated stacks-block-height)
    (var-set initialized true)
    (ok true)))

;; ============================================================
;; ORACLE
;; ============================================================

;; Update the ORE price index - only callable by the oracle address
(define-public (update-price (new-price uint))
  (begin
    (try! (assert-initialized))
    (asserts! (is-oracle) ERR-NOT-AUTHORIZED)
    (asserts! (> new-price u0) ERR-INVALID-PRICE)
    (var-set ore-price new-price)
    (var-set price-last-updated stacks-block-height)
    (ok new-price)))

;; Set a new oracle address - only callable by the contract owner
(define-public (set-oracle (new-oracle principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set oracle-address new-oracle)
    (ok true)))

;; ============================================================
;; COLLATERAL AND MINTING
;; ============================================================

;; Deposit STX collateral and mint synthetic ORE tokens in one call.
;; collateral-amount: micro-STX to lock as collateral
;; ore-amount:        synthetic ORE units to mint (6 decimal precision)
(define-public (deposit-and-mint (collateral-amount uint) (ore-amount uint))
  (begin
    (try! (assert-initialized))
    (try! (assert-not-paused))
    (asserts! (> collateral-amount u0) ERR-ZERO-AMOUNT)
    (asserts! (> ore-amount u0) ERR-ZERO-AMOUNT)
    (let ((price (try! (get-current-price)))
          (existing (default-to
            { collateral-stx: u0, minted-ore: u0, last-updated: u0 }
            (map-get? collateral-positions tx-sender)))
          (new-collateral (+ (get collateral-stx existing) collateral-amount))
          (new-minted    (+ (get minted-ore existing) ore-amount)))
      ;; Enforce global supply cap
      (asserts! (<= (+ (var-get total-supply) ore-amount) MAX-SUPPLY) ERR-SUPPLY-CAP)
      ;; Verify resulting collateral ratio meets the minimum
      (let ((new-ratio (calc-collateral-ratio new-collateral new-minted price)))
        (asserts! (>= new-ratio MIN-COLLATERAL-RATIO) ERR-INSUFFICIENT-COLLATERAL)
        ;; Pull STX collateral from the caller into the contract
        (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
        ;; Persist the updated position
        (map-set collateral-positions tx-sender
          { collateral-stx: new-collateral,
            minted-ore:     new-minted,
            last-updated:   stacks-block-height })
        (var-set total-collateral (+ (var-get total-collateral) collateral-amount))
        ;; Mint ORE to the caller
        (try! (credit-ore tx-sender ore-amount))
        (ok { minted: ore-amount, collateral-ratio: new-ratio })))))

;; Deposit additional STX collateral to an existing position.
;; Use this to improve your collateral ratio without minting more ORE.
(define-public (add-collateral (collateral-amount uint))
  (begin
    (try! (assert-initialized))
    (try! (assert-not-paused))
    (asserts! (> collateral-amount u0) ERR-ZERO-AMOUNT)
    (let ((position (unwrap! (map-get? collateral-positions tx-sender)
                             ERR-POSITION-NOT-FOUND))
          (new-collateral (+ (get collateral-stx position) collateral-amount)))
      (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
      (map-set collateral-positions tx-sender
        { collateral-stx: new-collateral,
          minted-ore:     (get minted-ore position),
          last-updated:   stacks-block-height })
      (var-set total-collateral (+ (var-get total-collateral) collateral-amount))
      (ok new-collateral))))

;; Burn synthetic ORE tokens and withdraw STX collateral.
;; ore-amount:   ORE to burn
;; withdraw-stx: micro-STX to withdraw (must keep ratio >= MIN-COLLATERAL-RATIO
;;               if any ORE remains outstanding)
(define-public (burn-and-withdraw (ore-amount uint) (withdraw-stx uint))
  (begin
    (try! (assert-initialized))
    (try! (assert-not-paused))
    (asserts! (> ore-amount u0) ERR-ZERO-AMOUNT)
    (let ((position (unwrap! (map-get? collateral-positions tx-sender)
                             ERR-POSITION-NOT-FOUND))
          (price            (try! (get-current-price)))
          (current-minted   (get minted-ore position))
          (current-collateral (get collateral-stx position)))
      (asserts! (>= current-minted ore-amount)      ERR-INSUFFICIENT-BALANCE)
      (asserts! (>= current-collateral withdraw-stx) ERR-INSUFFICIENT-COLLATERAL)
      (let ((new-minted     (- current-minted ore-amount))
            (new-collateral (- current-collateral withdraw-stx))
            (fee            (calc-protocol-fee withdraw-stx)))
        ;; If ORE remains, enforce minimum collateral ratio
        (if (> new-minted u0)
          (let ((new-ratio (calc-collateral-ratio new-collateral new-minted price)))
            (asserts! (>= new-ratio MIN-COLLATERAL-RATIO) ERR-BELOW-MIN-COLLATERAL))
          true)
        ;; Burn ORE from the caller
        (try! (debit-ore tx-sender ore-amount))
        ;; Clean up or update the position
        (if (and (is-eq new-minted u0) (is-eq new-collateral u0))
          (map-delete collateral-positions tx-sender)
          (map-set collateral-positions tx-sender
            { collateral-stx: new-collateral,
              minted-ore:     new-minted,
              last-updated:   stacks-block-height }))
        (var-set total-collateral (- (var-get total-collateral) withdraw-stx))
        ;; Accrue protocol fee
        (var-set protocol-fees-accumulated
          (+ (var-get protocol-fees-accumulated) fee))
        ;; Return STX (net of fee) to the caller
        (let ((net-withdraw (- withdraw-stx fee)))
          (try! (as-contract (stx-transfer? net-withdraw tx-sender tx-sender)))
          (ok { burned: ore-amount, withdrawn-stx: net-withdraw, fee: fee }))))))

;; ============================================================
;; SIP-010 FUNGIBLE TOKEN INTERFACE
;; ============================================================

;; Transfer ORE tokens from tx-sender to a recipient
(define-public (transfer
    (amount uint)
    (from   principal)
    (to     principal)
    (memo   (optional (buff 34))))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (is-eq from tx-sender) ERR-NOT-AUTHORIZED)
    (let ((from-balance (default-to u0 (map-get? ore-balances from))))
      (asserts! (>= from-balance amount) ERR-INSUFFICIENT-BALANCE)
      (map-set ore-balances from (- from-balance amount))
      (map-set ore-balances to
        (+ (default-to u0 (map-get? ore-balances to)) amount))
      (match memo memo-val (begin (print memo-val) true) true)
      (ok true))))

;; Delegated transfer - spend an approved allowance on behalf of 'from'
(define-public (transfer-from
    (amount uint)
    (from   principal)
    (to     principal)
    (memo   (optional (buff 34))))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let ((allowance
            (default-to u0
              (map-get? ore-allowances { owner: from, spender: tx-sender })))
          (from-balance (default-to u0 (map-get? ore-balances from))))
      (asserts! (>= allowance amount)      ERR-NOT-AUTHORIZED)
      (asserts! (>= from-balance amount)   ERR-INSUFFICIENT-BALANCE)
      (map-set ore-allowances
        { owner: from, spender: tx-sender }
        (- allowance amount))
      (map-set ore-balances from (- from-balance amount))
      (map-set ore-balances to
        (+ (default-to u0 (map-get? ore-balances to)) amount))
      (match memo memo-val (begin (print memo-val) true) true)
      (ok true))))

;; Approve a spender to transfer up to 'amount' ORE on behalf of tx-sender
(define-public (approve (spender principal) (amount uint))
  (begin
    (map-set ore-allowances { owner: tx-sender, spender: spender } amount)
    (ok true)))

;; Revoke any approval for a spender
(define-public (revoke (spender principal))
  (begin
    (map-delete ore-allowances { owner: tx-sender, spender: spender })
    (ok true)))

;; ============================================================
;; LIQUIDATION
;; ============================================================

;; Liquidate an undercollateralized position.
;; The caller (liquidator) burns ore-to-repay ORE tokens and
;; receives an equivalent amount of STX collateral plus a bonus.
;;
;; target:       the address whose position is being liquidated
;; ore-to-repay: ORE tokens the liquidator is willing to burn
(define-public (liquidate (target principal) (ore-to-repay uint))
  (begin
    (try! (assert-initialized))
    (try! (assert-not-paused))
    (asserts! (> ore-to-repay u0) ERR-ZERO-AMOUNT)
    ;; Cannot self-liquidate
    (asserts! (not (is-eq target tx-sender)) ERR-NOT-AUTHORIZED)
    (let ((position (unwrap! (map-get? collateral-positions target)
                             ERR-POSITION-NOT-FOUND))
          (price        (try! (get-current-price)))
          (current-ratio (calc-collateral-ratio
                           (get collateral-stx position)
                           (get minted-ore position)
                           price)))
      ;; Position must be below the liquidation threshold
      (asserts! (< current-ratio LIQUIDATION-RATIO) ERR-LIQUIDATION-NOT-ALLOWED)
      (asserts! (<= ore-to-repay (get minted-ore position)) ERR-INSUFFICIENT-BALANCE)
      ;; STX value of repaid debt + liquidation bonus
      (let ((debt-value-stx (/ (* ore-to-repay price) PRECISION))
            (bonus-stx      (/ (* debt-value-stx LIQUIDATION-BONUS) BPS-DIVISOR)))
        (let ((stx-to-seize  (+ debt-value-stx bonus-stx))
              (new-minted    (- (get minted-ore position) ore-to-repay)))
          ;; Cap at available collateral
          (let ((actual-seize  (if (> stx-to-seize (get collateral-stx position))
                                 (get collateral-stx position)
                                 stx-to-seize))
                (new-collateral (- (get collateral-stx position)
                                   (if (> stx-to-seize (get collateral-stx position))
                                     (get collateral-stx position)
                                     stx-to-seize))))
            ;; Burn the liquidator's ORE
            (try! (debit-ore tx-sender ore-to-repay))
            ;; Update or delete the target's position
            (if (and (is-eq new-minted u0) (is-eq new-collateral u0))
              (map-delete collateral-positions target)
              (map-set collateral-positions target
                { collateral-stx: new-collateral,
                  minted-ore:     new-minted,
                  last-updated:   stacks-block-height }))
            (var-set total-collateral
              (- (var-get total-collateral) actual-seize))
            ;; Send seized STX to the liquidator
            (try! (as-contract (stx-transfer? actual-seize tx-sender tx-sender)))
            (ok { ore-repaid:       ore-to-repay,
                  stx-seized:       actual-seize,
                  target-new-ratio: (if (> new-minted u0)
                                      (calc-collateral-ratio
                                        new-collateral new-minted price)
                                      u0) })))))))

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Pause all user-facing operations
(define-public (pause)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set contract-paused true)
    (ok true)))

;; Unpause the contract and resume normal operations
(define-public (unpause)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (var-set contract-paused false)
    (ok true)))

;; Withdraw accumulated protocol fees to a specified recipient
(define-public (withdraw-fees (recipient principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (let ((fees (var-get protocol-fees-accumulated)))
      (asserts! (> fees u0) ERR-ZERO-AMOUNT)
      (var-set protocol-fees-accumulated u0)
      (try! (as-contract (stx-transfer? fees tx-sender recipient)))
      (ok fees))))

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; SIP-010 token metadata
(define-read-only (get-name)
  (ok "OreFrontier Synthetic"))

(define-read-only (get-symbol)
  (ok "sORE"))

(define-read-only (get-decimals)
  (ok u6))

(define-read-only (get-token-uri)
  (ok (some u"https://orefrontier.io/token-metadata.json")))

;; ORE balance of an account
(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? ore-balances account))))

;; Approved allowance from owner to spender
(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0
    (map-get? ore-allowances { owner: owner, spender: spender }))))

;; Total circulating supply of sORE
(define-read-only (get-total-supply)
  (ok (var-get total-supply)))

;; Current ORE index price (micro-STX per ORE unit)
(define-read-only (get-ore-price)
  (ok (var-get ore-price)))

;; Block height of the last oracle price update
(define-read-only (get-price-last-updated)
  (ok (var-get price-last-updated)))

;; Returns true if the oracle price has not been updated within the staleness window
(define-read-only (is-price-stale)
  (ok (> (- stacks-block-height (var-get price-last-updated))
         ORACLE-STALENESS-WINDOW)))

;; Full collateral position for a given user
(define-read-only (get-position (account principal))
  (ok (map-get? collateral-positions account)))

;; Current collateral ratio (basis points) for a user's position
(define-read-only (get-collateral-ratio (account principal))
  (let ((position (map-get? collateral-positions account))
        (price    (var-get ore-price)))
    (match position
      pos (ok (calc-collateral-ratio
                (get collateral-stx pos)
                (get minted-ore pos)
                price))
      (ok u0))))

;; Returns true if the given position is eligible for liquidation
(define-read-only (is-liquidatable (account principal))
  (let ((position (map-get? collateral-positions account))
        (price    (var-get ore-price)))
    (match position
      pos (ok (< (calc-collateral-ratio
                   (get collateral-stx pos)
                   (get minted-ore pos)
                   price)
                 LIQUIDATION-RATIO))
      (ok false))))

;; High-level protocol statistics
(define-read-only (get-protocol-stats)
  (ok {
    total-supply:       (var-get total-supply),
    total-collateral:   (var-get total-collateral),
    ore-price:          (var-get ore-price),
    protocol-fees:      (var-get protocol-fees-accumulated),
    is-paused:          (var-get contract-paused),
    current-block:      stacks-block-height
  }))

;; Maximum ORE mintable for a given STX collateral amount at current price
;; max-ore = (collateral-stx * PRECISION * BPS-DIVISOR) / (price * MIN-COLLATERAL-RATIO)
(define-read-only (get-max-mintable (collateral-stx uint))
  (let ((price (var-get ore-price)))
    (if (is-eq price u0)
      (ok u0)
      (ok (/ (* collateral-stx (* PRECISION BPS-DIVISOR))
             (* price MIN-COLLATERAL-RATIO))))))

;; Minimum STX collateral required to mint a given ORE amount at current price
;; min-collateral = ore-amount * price * MIN-COLLATERAL-RATIO / (PRECISION * BPS-DIVISOR)
(define-read-only (get-min-collateral (ore-amount uint))
  (let ((price (var-get ore-price)))
    (ok (/ (* ore-amount (* price MIN-COLLATERAL-RATIO))
           (* PRECISION BPS-DIVISOR)))))
