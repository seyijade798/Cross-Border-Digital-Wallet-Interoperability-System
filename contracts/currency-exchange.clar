;; Currency Exchange Contract
;; Manages exchange rates and currency conversions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-INVALID-CURRENCY (err u201))
(define-constant ERR-INVALID-RATE (err u202))
(define-constant ERR-RATE-NOT-FOUND (err u203))
(define-constant ERR-SLIPPAGE-EXCEEDED (err u204))
(define-constant ERR-AMOUNT-TOO-SMALL (err u205))

;; Data Variables
(define-data-var rate-update-interval uint u3600) ;; 1 hour in seconds
(define-data-var max-slippage uint u500) ;; 5% in basis points
(define-data-var min-conversion-amount uint u100) ;; Minimum $1.00

;; Exchange rate storage (rates are in basis points, 10000 = 1.0000)
(define-map exchange-rates
  { from-currency: (string-ascii 3), to-currency: (string-ascii 3) }
  { rate: uint, last-updated: uint, volatility: uint }
)

;; Rate history for tracking
(define-map rate-history
  { from-currency: (string-ascii 3), to-currency: (string-ascii 3), timestamp: uint }
  { rate: uint, volume: uint }
)

;; Conversion statistics
(define-map conversion-stats
  { from-currency: (string-ascii 3), to-currency: (string-ascii 3) }
  { total-volume: uint, conversion-count: uint, avg-rate: uint }
)

;; Supported currencies
(define-map supported-currencies
  { currency: (string-ascii 3) }
  { active: bool, decimal-places: uint, min-amount: uint }
)

;; Public Functions

;; Initialize supported currencies
(define-public (initialize-currencies)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    ;; Add major currencies
    (map-set supported-currencies { currency: "USD" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "EUR" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "GBP" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "JPY" } { active: true, decimal-places: u0, min-amount: u100 })
    (map-set supported-currencies { currency: "CAD" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "AUD" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "CHF" } { active: true, decimal-places: u2, min-amount: u100 })
    (map-set supported-currencies { currency: "CNY" } { active: true, decimal-places: u2, min-amount: u100 })

    ;; Initialize base exchange rates (example rates)
    (try! (update-exchange-rate "USD" "EUR" u8500 u100)) ;; 1 USD = 0.85 EUR
    (try! (update-exchange-rate "EUR" "USD" u11765 u100)) ;; 1 EUR = 1.1765 USD
    (try! (update-exchange-rate "USD" "GBP" u7500 u100)) ;; 1 USD = 0.75 GBP
    (try! (update-exchange-rate "GBP" "USD" u13333 u100)) ;; 1 GBP = 1.3333 USD
    (try! (update-exchange-rate "USD" "JPY" u15000 u100)) ;; 1 USD = 150 JPY
    (try! (update-exchange-rate "JPY" "USD" u67 u100)) ;; 1 JPY = 0.0067 USD

    (ok true)
  )
)

;; Update exchange rate
(define-public (update-exchange-rate
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
  (rate uint)
  (volatility uint)
)
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-currency-supported from-currency) ERR-INVALID-CURRENCY)
    (asserts! (is-currency-supported to-currency) ERR-INVALID-CURRENCY)
    (asserts! (> rate u0) ERR-INVALID-RATE)
    (asserts! (<= volatility u1000) ERR-INVALID-RATE) ;; Max 10% volatility

    (map-set exchange-rates
      { from-currency: from-currency, to-currency: to-currency }
      { rate: rate, last-updated: current-time, volatility: volatility }
    )

    ;; Store in history
    (map-set rate-history
      { from-currency: from-currency, to-currency: to-currency, timestamp: current-time }
      { rate: rate, volume: u0 }
    )

    (ok true)
  )
)

;; Convert currency amount
(define-public (convert-currency
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
  (amount uint)
  (max-slippage-bps uint)
)
  (let
    (
      (rate-info (unwrap! (get-exchange-rate from-currency to-currency) ERR-RATE-NOT-FOUND))
      (rate (get rate rate-info))
      (volatility (get volatility rate-info))
      (converted-amount (/ (* amount rate) u10000))
      (slippage-amount (/ (* converted-amount volatility) u10000))
      (final-amount (- converted-amount slippage-amount))
    )
    (asserts! (is-currency-supported from-currency) ERR-INVALID-CURRENCY)
    (asserts! (is-currency-supported to-currency) ERR-INVALID-CURRENCY)
    (asserts! (>= amount (var-get min-conversion-amount)) ERR-AMOUNT-TOO-SMALL)
    (asserts! (<= volatility max-slippage-bps) ERR-SLIPPAGE-EXCEEDED)

    ;; Update conversion statistics
    (update-conversion-stats from-currency to-currency amount rate)

    (ok {
      converted-amount: final-amount,
      rate-used: rate,
      slippage: slippage-amount,
      fee: u0
    })
  )
)

;; Get conversion quote
(define-public (get-conversion-quote
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
  (amount uint)
)
  (let
    (
      (rate-info (unwrap! (get-exchange-rate from-currency to-currency) ERR-RATE-NOT-FOUND))
      (rate (get rate rate-info))
      (volatility (get volatility rate-info))
      (converted-amount (/ (* amount rate) u10000))
      (slippage-amount (/ (* converted-amount volatility) u10000))
      (final-amount (- converted-amount slippage-amount))
    )
    (asserts! (is-currency-supported from-currency) ERR-INVALID-CURRENCY)
    (asserts! (is-currency-supported to-currency) ERR-INVALID-CURRENCY)
    (asserts! (>= amount (var-get min-conversion-amount)) ERR-AMOUNT-TOO-SMALL)

    (ok {
      estimated-amount: final-amount,
      rate: rate,
      estimated-slippage: slippage-amount,
      volatility: volatility
    })
  )
)

;; Read-only Functions

;; Get exchange rate
(define-read-only (get-exchange-rate
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
)
  (map-get? exchange-rates { from-currency: from-currency, to-currency: to-currency })
)

;; Check if currency is supported
(define-read-only (is-currency-supported (currency (string-ascii 3)))
  (match (map-get? supported-currencies { currency: currency })
    currency-info (get active currency-info)
    false
  )
)

;; Get supported currencies list
(define-read-only (get-currency-info (currency (string-ascii 3)))
  (map-get? supported-currencies { currency: currency })
)

;; Get conversion statistics
(define-read-only (get-conversion-stats
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
)
  (map-get? conversion-stats { from-currency: from-currency, to-currency: to-currency })
)

;; Get rate history
(define-read-only (get-rate-history
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
  (timestamp uint)
)
  (map-get? rate-history { from-currency: from-currency, to-currency: to-currency, timestamp: timestamp })
)

;; Private Functions

;; Update conversion statistics
(define-private (update-conversion-stats
  (from-currency (string-ascii 3))
  (to-currency (string-ascii 3))
  (amount uint)
  (rate uint)
)
  (let
    (
      (current-stats (default-to
        { total-volume: u0, conversion-count: u0, avg-rate: u0 }
        (map-get? conversion-stats { from-currency: from-currency, to-currency: to-currency })
      ))
      (new-volume (+ (get total-volume current-stats) amount))
      (new-count (+ (get conversion-count current-stats) u1))
      (new-avg-rate (/ (+ (* (get avg-rate current-stats) (get conversion-count current-stats)) rate) new-count))
    )
    (map-set conversion-stats
      { from-currency: from-currency, to-currency: to-currency }
      {
        total-volume: new-volume,
        conversion-count: new-count,
        avg-rate: new-avg-rate
      }
    )
    true
  )
)

;; Calculate slippage
(define-private (calculate-slippage (amount uint) (volatility uint))
  (/ (* amount volatility) u10000)
)

;; Validate rate freshness
(define-private (is-rate-fresh (last-updated uint))
  (let
    (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (time-diff (- current-time last-updated))
    )
    (<= time-diff (var-get rate-update-interval))
  )
)
