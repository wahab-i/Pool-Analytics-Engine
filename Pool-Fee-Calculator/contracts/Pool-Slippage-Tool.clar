;; AMM Price Impact and Liquidity Pool Calculator
;; A decentralized exchange utility for analyzing trade impacts and managing constant product automated market maker pools with configurable fee structures

(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-INVALID-AMOUNT-PROVIDED (err u101))
(define-constant ERR-INVALID-RESERVE-VALUES (err u102))
(define-constant ERR-LIQUIDITY-POOL-NOT-FOUND (err u103))
(define-constant ERR-ZERO-TOTAL-LIQUIDITY (err u104))
(define-constant ERR-SLIPPAGE-TOLERANCE-EXCEEDED (err u105))
(define-constant ERR-FEE-RATE-INVALID (err u106))
(define-constant ERR-CALCULATION-OVERFLOW (err u107))
(define-constant ERR-INSUFFICIENT-LIQUIDITY-OUTPUT (err u108))
(define-constant ERR-INVALID-TOKEN-PAIR-PROVIDED (err u109))
(define-constant ERR-POOL-ALREADY-INITIALIZED (err u110))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u111))
(define-constant ERR-IDENTICAL-TOKEN-ADDRESS (err u112))

(define-constant ZERO-ADDRESS-PRINCIPAL 'SP000000000000000000002Q6VF78)

(define-data-var contract-administrator principal tx-sender)
(define-data-var default-swap-fee-basis-points uint u30)
(define-data-var maximum-allowed-fee-basis-points uint u1000)
(define-data-var protocol-revenue-fee-basis-points uint u5)
(define-data-var maximum-slippage-tolerance-basis-points uint u500)
(define-data-var transaction-counter uint u0)
(define-data-var pool-creation-event 
  (optional { token-a: principal, token-b: principal, initial-reserve-a: uint, initial-reserve-b: uint })
  none)
(define-data-var trade-execution-event
  (optional { user: principal, token-in: principal, token-out: principal, amount-in: uint, amount-out: uint, price-impact: uint })
  none)

(define-map liquidity-pools
  { token-a: principal, token-b: principal }
  {
    reserve-a: uint,
    reserve-b: uint,
    fee-rate: uint,
    total-liquidity: uint,
    last-price: uint,
    is-active: bool
  }
)

(define-private (verify-principal-validity (address principal))
  (not (is-eq address ZERO-ADDRESS-PRINCIPAL)))

(define-private (verify-token-pair-validity (token-a principal) (token-b principal))
  (and 
    (verify-principal-validity token-a)
    (verify-principal-validity token-b)
    (not (is-eq token-a token-b))))

(define-private (verify-ownership-transfer-validity (new-administrator principal))
  (and 
    (verify-principal-validity new-administrator)
    (not (is-eq new-administrator (var-get contract-administrator)))))

(define-private (check-administrator-privileges)
  (is-eq tx-sender (var-get contract-administrator)))

(define-private (construct-pool-identifier (token-a principal) (token-b principal))
  { token-a: token-a, token-b: token-b })

(define-private (multiply-with-overflow-protection (multiplicand uint) (multiplier uint))
  (if (or (is-eq multiplicand u0) (is-eq multiplier u0))
    (ok u0)
    (let ((product (* multiplicand multiplier)))
      (if (is-eq (/ product multiplicand) multiplier)
        (ok product)
        ERR-CALCULATION-OVERFLOW))))

(define-private (divide-with-zero-protection (dividend uint) (divisor uint))
  (if (is-eq divisor u0)
    ERR-CALCULATION-OVERFLOW
    (ok (/ dividend divisor))))

(define-private (compute-basis-points-percentage (base-amount uint) (basis-points-rate uint))
  (/ (* base-amount basis-points-rate) u10000))

(define-private (compute-output-amount-with-fee (input-amount uint) (input-reserve uint) (output-reserve uint) (fee-basis-points uint))
  (if (or (is-eq input-amount u0) (is-eq input-reserve u0) (is-eq output-reserve u0))
    ERR-INVALID-AMOUNT-PROVIDED
    (let (
      (input-after-fee-deduction (- input-amount (compute-basis-points-percentage input-amount fee-basis-points)))
      (calculation-numerator (* input-after-fee-deduction output-reserve))
      (calculation-denominator (+ input-reserve input-after-fee-deduction))
    )
    (if (is-eq calculation-denominator u0)
      ERR-CALCULATION-OVERFLOW
      (ok (/ calculation-numerator calculation-denominator))))))

(define-private (compute-input-amount-for-output (desired-output uint) (input-reserve uint) (output-reserve uint) (fee-basis-points uint))
  (if (or (is-eq desired-output u0) (is-eq input-reserve u0) (>= desired-output output-reserve))
    ERR-INVALID-AMOUNT-PROVIDED
    (let (
      (calculation-numerator (* input-reserve desired-output))
      (calculation-denominator (- output-reserve desired-output))
      (input-before-fee (/ calculation-numerator calculation-denominator))
      (fee-adjustment-multiplier (+ u10000 fee-basis-points))
    )
    (ok (/ (* input-before-fee fee-adjustment-multiplier) u10000)))))

(define-private (compute-trade-price-impact (trade-input-amount uint) (initial-input-reserve uint) (initial-output-reserve uint))
  (if (or (is-eq initial-input-reserve u0) (is-eq initial-output-reserve u0))
    ERR-INVALID-RESERVE-VALUES
    (let (
      (initial-price-ratio (/ (* initial-output-reserve u10000) initial-input-reserve))
      (post-trade-input-reserve (+ initial-input-reserve trade-input-amount))
      (post-trade-output-reserve (- initial-output-reserve trade-input-amount))
    )
    (if (is-eq post-trade-output-reserve u0)
      (ok u10000)
      (let ((final-price-ratio (/ (* post-trade-output-reserve u10000) post-trade-input-reserve)))
        (if (>= final-price-ratio initial-price-ratio)
          (ok u0)
          (ok (/ (* (- initial-price-ratio final-price-ratio) u10000) initial-price-ratio))))))))

(define-public (initialize-liquidity-pool (token-a principal) (token-b principal) 
                           (starting-reserve-a uint) (starting-reserve-b uint) 
                           (pool-fee-rate uint))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (verify-token-pair-validity token-a token-b) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    (asserts! (and (> starting-reserve-a u0) (> starting-reserve-b u0)) ERR-INVALID-RESERVE-VALUES)
    (asserts! (<= pool-fee-rate (var-get maximum-allowed-fee-basis-points)) ERR-FEE-RATE-INVALID)
    
    (let ((pool-identifier (construct-pool-identifier token-a token-b)))
      (asserts! (is-none (map-get? liquidity-pools pool-identifier)) ERR-POOL-ALREADY-INITIALIZED)
      
      (let ((initial-liquidity-value (unwrap! (multiply-with-overflow-protection starting-reserve-a starting-reserve-b) ERR-CALCULATION-OVERFLOW)))
        (map-set liquidity-pools pool-identifier {
          reserve-a: starting-reserve-a,
          reserve-b: starting-reserve-b,
          fee-rate: pool-fee-rate,
          total-liquidity: initial-liquidity-value,
          last-price: (/ (* starting-reserve-b u10000) starting-reserve-a),
          is-active: true
        })
        
        (var-set pool-creation-event (some {
          token-a: (get token-a pool-identifier),
          token-b: (get token-b pool-identifier),
          initial-reserve-a: starting-reserve-a,
          initial-reserve-b: starting-reserve-b
        }))
        
        (ok pool-identifier)))))

(define-public (modify-pool-reserves (token-a principal) (token-b principal) 
                                   (updated-reserve-a uint) (updated-reserve-b uint))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (verify-token-pair-validity token-a token-b) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    (asserts! (and (> updated-reserve-a u0) (> updated-reserve-b u0)) ERR-INVALID-RESERVE-VALUES)
    
    (let ((pool-identifier (construct-pool-identifier token-a token-b)))
      (asserts! (is-some (map-get? liquidity-pools pool-identifier)) ERR-LIQUIDITY-POOL-NOT-FOUND)
      
      (match (map-get? liquidity-pools pool-identifier)
        existing-pool-data (let ((modified-pool-data (merge existing-pool-data {
          reserve-a: updated-reserve-a,
          reserve-b: updated-reserve-b,
          last-price: (/ (* updated-reserve-b u10000) updated-reserve-a)
        })))
        (map-set liquidity-pools pool-identifier modified-pool-data)
        (ok true))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-public (toggle-pool-activation-status (token-a principal) (token-b principal))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (verify-token-pair-validity token-a token-b) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    
    (let ((pool-identifier (construct-pool-identifier token-a token-b)))
      (match (map-get? liquidity-pools pool-identifier)
        existing-pool-data (let ((modified-pool-data (merge existing-pool-data {
          is-active: (not (get is-active existing-pool-data))
        })))
        (map-set liquidity-pools pool-identifier modified-pool-data)
        (ok (get is-active modified-pool-data)))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-public (calculate-swap-output-amount (input-token principal) (output-token principal) (input-amount uint))
  (begin
    (asserts! (verify-token-pair-validity input-token output-token) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    (asserts! (> input-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
    
    (let ((pool-identifier (construct-pool-identifier input-token output-token)))
      (match (map-get? liquidity-pools pool-identifier)
        pool-configuration (begin
          (asserts! (get is-active pool-configuration) ERR-LIQUIDITY-POOL-NOT-FOUND)
          
          (let (
            (is-token-a-input (is-eq input-token (get token-a pool-identifier)))
            (relevant-input-reserve (if is-token-a-input (get reserve-a pool-configuration) (get reserve-b pool-configuration)))
            (relevant-output-reserve (if is-token-a-input (get reserve-b pool-configuration) (get reserve-a pool-configuration)))
            (applicable-fee-rate (get fee-rate pool-configuration))
            (calculated-output-amount (try! (compute-output-amount-with-fee input-amount relevant-input-reserve relevant-output-reserve applicable-fee-rate)))
            (calculated-price-impact (try! (compute-trade-price-impact input-amount relevant-input-reserve relevant-output-reserve)))
          )
          
          (asserts! (<= calculated-price-impact (var-get maximum-slippage-tolerance-basis-points)) ERR-SLIPPAGE-TOLERANCE-EXCEEDED)
          (ok {
            amount-out: calculated-output-amount,
            price-impact: calculated-price-impact,
            fee-amount: (compute-basis-points-percentage input-amount applicable-fee-rate),
            new-price: (/ (* (- relevant-output-reserve calculated-output-amount) u10000) (+ relevant-input-reserve input-amount))
          })))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-public (calculate-swap-input-amount (input-token principal) (output-token principal) (desired-output-amount uint))
  (begin
    (asserts! (verify-token-pair-validity input-token output-token) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    (asserts! (> desired-output-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
    
    (let ((pool-identifier (construct-pool-identifier input-token output-token)))
      (match (map-get? liquidity-pools pool-identifier)
        pool-configuration (begin
          (asserts! (get is-active pool-configuration) ERR-LIQUIDITY-POOL-NOT-FOUND)
          
          (let (
            (is-token-a-input (is-eq input-token (get token-a pool-identifier)))
            (relevant-input-reserve (if is-token-a-input (get reserve-a pool-configuration) (get reserve-b pool-configuration)))
            (relevant-output-reserve (if is-token-a-input (get reserve-b pool-configuration) (get reserve-a pool-configuration)))
            (applicable-fee-rate (get fee-rate pool-configuration))
          )
          
          (asserts! (< desired-output-amount relevant-output-reserve) ERR-INSUFFICIENT-LIQUIDITY-OUTPUT)
          
          (let ((calculated-input-result (compute-input-amount-for-output desired-output-amount relevant-input-reserve relevant-output-reserve applicable-fee-rate)))
            (match calculated-input-result
              required-input-amount (let ((impact-calculation-result (compute-trade-price-impact required-input-amount relevant-input-reserve relevant-output-reserve)))
                (match impact-calculation-result
                  calculated-impact (ok {
                    amount-in: required-input-amount,
                    price-impact: calculated-impact,
                    fee-amount: (compute-basis-points-percentage required-input-amount applicable-fee-rate),
                    new-price: (/ (* (- relevant-output-reserve desired-output-amount) u10000) (+ relevant-input-reserve required-input-amount))
                  })
                  error-value ERR-INVALID-RESERVE-VALUES))
              error-value ERR-INVALID-AMOUNT-PROVIDED))))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-read-only (retrieve-pool-spot-price (token-a principal) (token-b principal))
  (begin
    (asserts! (verify-token-pair-validity token-a token-b) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    
    (let ((pool-identifier (construct-pool-identifier token-a token-b)))
      (match (map-get? liquidity-pools pool-identifier)
        pool-configuration (ok (get last-price pool-configuration))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-private (process-batch-impact-calculation (trade-amount uint) (accumulator { reserve-in: uint, reserve-out: uint, results: (list 10 uint) }))
  (let (
    (current-input-reserve (get reserve-in accumulator))
    (current-output-reserve (get reserve-out accumulator))
    (existing-results (get results accumulator))
    (impact-value (match (compute-trade-price-impact trade-amount current-input-reserve current-output-reserve)
              calculated-impact calculated-impact
              error-occurred u0))
  )
  {
    reserve-in: current-input-reserve,
    reserve-out: current-output-reserve,
    results: (unwrap-panic (as-max-len? (append existing-results impact-value) u10))
  }))

(define-public (batch-calculate-price-impacts (input-token principal) (output-token principal) (trade-amounts (list 10 uint)))
  (begin
    (asserts! (verify-token-pair-validity input-token output-token) ERR-INVALID-TOKEN-PAIR-PROVIDED)
    
    (let ((pool-identifier (construct-pool-identifier input-token output-token)))
      (match (map-get? liquidity-pools pool-identifier)
        pool-configuration (let (
          (is-token-a-input (is-eq input-token (get token-a pool-identifier)))
          (relevant-input-reserve (if is-token-a-input (get reserve-a pool-configuration) (get reserve-b pool-configuration)))
          (relevant-output-reserve (if is-token-a-input (get reserve-b pool-configuration) (get reserve-a pool-configuration)))
          (initial-accumulator { 
            reserve-in: relevant-input-reserve, 
            reserve-out: relevant-output-reserve, 
            results: (list) 
          })
          (computation-result (fold process-batch-impact-calculation trade-amounts initial-accumulator))
        )
        (ok (get results computation-result)))
        ERR-LIQUIDITY-POOL-NOT-FOUND))))

(define-public (update-default-swap-fee (updated-fee-rate uint))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= updated-fee-rate (var-get maximum-allowed-fee-basis-points)) ERR-FEE-RATE-INVALID)
    (var-set default-swap-fee-basis-points updated-fee-rate)
    (ok true)))

(define-public (update-maximum-slippage-tolerance (updated-slippage-limit uint))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= updated-slippage-limit u10000) ERR-INVALID-AMOUNT-PROVIDED)
    (var-set maximum-slippage-tolerance-basis-points updated-slippage-limit)
    (ok true)))

(define-public (update-protocol-revenue-fee (updated-fee-rate uint))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= updated-fee-rate u1000) ERR-FEE-RATE-INVALID)
    (var-set protocol-revenue-fee-basis-points updated-fee-rate)
    (ok true)))

(define-public (transfer-contract-administration (new-administrator principal))
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (verify-ownership-transfer-validity new-administrator) ERR-INVALID-PRINCIPAL-ADDRESS)
    (var-set contract-administrator new-administrator)
    (ok true)))

(define-read-only (retrieve-pool-configuration (token-a principal) (token-b principal))
  (if (verify-token-pair-validity token-a token-b)
    (let ((pool-identifier (construct-pool-identifier token-a token-b)))
      (map-get? liquidity-pools pool-identifier))
    none))

(define-read-only (retrieve-contract-configuration)
  {
    contract-owner: (var-get contract-administrator),
    default-fee-rate: (var-get default-swap-fee-basis-points),
    max-fee-rate: (var-get maximum-allowed-fee-basis-points),
    protocol-fee-rate: (var-get protocol-revenue-fee-basis-points),
    max-slippage: (var-get maximum-slippage-tolerance-basis-points)
  })

(define-read-only (check-pool-existence (token-a principal) (token-b principal))
  (if (verify-token-pair-validity token-a token-b)
    (is-some (map-get? liquidity-pools (construct-pool-identifier token-a token-b)))
    false))

(define-read-only (retrieve-transaction-count)
  (var-get transaction-counter))

(define-read-only (calculate-optimal-trade-size (input-token principal) (output-token principal) (maximum-impact-tolerance uint))
  (if (verify-token-pair-validity input-token output-token)
    (let ((pool-identifier (construct-pool-identifier input-token output-token)))
      (match (map-get? liquidity-pools pool-identifier)
        pool-configuration (let (
          (is-token-a-input (is-eq input-token (get token-a pool-identifier)))
          (relevant-input-reserve (if is-token-a-input (get reserve-a pool-configuration) (get reserve-b pool-configuration)))
          (relevant-output-reserve (if is-token-a-input (get reserve-b pool-configuration) (get reserve-a pool-configuration)))
        )
        (ok (/ (* relevant-input-reserve maximum-impact-tolerance) u10000)))
        ERR-LIQUIDITY-POOL-NOT-FOUND))
    ERR-INVALID-TOKEN-PAIR-PROVIDED))

(define-public (initialize-contract-deployment)
  (begin
    (asserts! (check-administrator-privileges) ERR-UNAUTHORIZED-ACCESS)
    (ok true)))