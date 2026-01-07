;; Renewable Energy Token System
;; A comprehensive smart contract for tokenizing renewable energy production
;; and enabling carbon-free energy unit trading

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-producer-not-found (err u102))
(define-constant err-producer-not-verified (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-listing-not-found (err u105))
(define-constant err-invalid-amount (err u106))
(define-constant err-invalid-price (err u107))
(define-constant err-producer-already-exists (err u108))
(define-constant err-transfer-failed (err u109))
(define-constant err-invalid-energy-source (err u110))
(define-constant err-cannot-buy-own-listing (err u111))
(define-constant err-insufficient-payment (err u112))

;; Energy source types
(define-constant source-solar u1)
(define-constant source-wind u2)
(define-constant source-hydro u3)
(define-constant source-geothermal u4)

;; Conversion rate: 1 kWh = 500 grams CO2 offset
(define-constant co2-offset-per-kwh u500)

;; Platform fee percentage (2% = 200 basis points)
(define-constant platform-fee-bps u200)
(define-constant basis-points u10000)

;; Data Variables
(define-data-var total-energy-produced uint u0)
(define-data-var total-carbon-offset uint u0)
(define-data-var total-producers uint u0)
(define-data-var listing-nonce uint u0)
(define-data-var platform-revenue uint u0)

;; Token management
(define-fungible-token renewable-energy-token)

;; Data Maps

;; Producer profile storage
(define-map producers
  principal
  {
    verified: bool,
    energy-source: uint,
    capacity: uint,
    total-produced: uint,
    total-revenue: uint,
    registration-height: uint,
    location: (string-ascii 50)
  }
)

;; Production records for auditing
(define-map production-records
  { producer: principal, record-id: uint }
  {
    amount: uint,
    timestamp: uint,
    energy-source: uint,
    verified: bool
  }
)

;; Production record counter per producer
(define-map producer-record-count principal uint)

;; Marketplace listings
(define-map listings
  uint
  {
    seller: principal,
    amount: uint,
    price-per-token: uint,
    active: bool,
    energy-source: uint,
    listed-height: uint
  }
)

;; User carbon offset tracking
(define-map user-carbon-offsets principal uint)

;; Energy source statistics
(define-map energy-source-stats
  uint
  {
    total-produced: uint,
    active-producers: uint
  }
)

;; Read-only functions

(define-read-only (get-token-balance (account principal))
  (ok (ft-get-balance renewable-energy-token account))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply renewable-energy-token))
)

(define-read-only (get-producer-info (producer principal))
  (ok (map-get? producers producer))
)

(define-read-only (is-verified-producer (producer principal))
  (match (map-get? producers producer)
    producer-data (ok (get verified producer-data))
    (ok false)
  )
)

(define-read-only (get-production-record (producer principal) (record-id uint))
  (ok (map-get? production-records { producer: producer, record-id: record-id }))
)

(define-read-only (get-producer-record-count (producer principal))
  (ok (default-to u0 (map-get? producer-record-count producer)))
)

(define-read-only (get-listing (listing-id uint))
  (ok (map-get? listings listing-id))
)

(define-read-only (get-user-carbon-offset (user principal))
  (ok (default-to u0 (map-get? user-carbon-offsets user)))
)

(define-read-only (get-energy-source-stats (source uint))
  (ok (map-get? energy-source-stats source))
)

(define-read-only (get-total-energy-produced)
  (ok (var-get total-energy-produced))
)

(define-read-only (get-total-carbon-offset)
  (ok (var-get total-carbon-offset))
)

(define-read-only (get-total-producers)
  (ok (var-get total-producers))
)

(define-read-only (get-platform-revenue)
  (ok (var-get platform-revenue))
)

(define-read-only (calculate-carbon-offset (energy-amount uint))
  (ok (* energy-amount co2-offset-per-kwh))
)

(define-read-only (calculate-platform-fee (amount uint))
  (ok (/ (* amount platform-fee-bps) basis-points))
)

(define-read-only (is-valid-energy-source (source uint))
  (ok (or 
    (is-eq source source-solar)
    (or (is-eq source source-wind)
      (or (is-eq source source-hydro)
        (is-eq source source-geothermal)
      )
    )
  ))
)

;; Private functions

(define-private (update-energy-source-stats (source uint) (amount uint) (is-new-producer bool))
  (let
    (
      (current-stats (default-to 
        { total-produced: u0, active-producers: u0 }
        (map-get? energy-source-stats source)
      ))
      (new-producers (if is-new-producer 
        (+ (get active-producers current-stats) u1)
        (get active-producers current-stats)
      ))
    )
    (map-set energy-source-stats source {
      total-produced: (+ (get total-produced current-stats) amount),
      active-producers: new-producers
    })
    (ok true)
  )
)

(define-private (update-user-carbon-offset (user principal) (energy-amount uint))
  (let
    (
      (current-offset (default-to u0 (map-get? user-carbon-offsets user)))
      (additional-offset (* energy-amount co2-offset-per-kwh))
    )
    (map-set user-carbon-offsets user (+ current-offset additional-offset))
    (var-set total-carbon-offset (+ (var-get total-carbon-offset) additional-offset))
    (ok true)
  )
)

;; Public functions

;; Producer registration
(define-public (register-producer (energy-source uint) (capacity uint) (location (string-ascii 50)))
  (let
    (
      (existing-producer (map-get? producers tx-sender))
    )
    (asserts! (is-none existing-producer) err-producer-already-exists)
    (asserts! (unwrap! (is-valid-energy-source energy-source) err-invalid-energy-source) err-invalid-energy-source)
    (asserts! (> capacity u0) err-invalid-amount)
    
    (map-set producers tx-sender {
      verified: false,
      energy-source: energy-source,
      capacity: capacity,
      total-produced: u0,
      total-revenue: u0,
      registration-height: stacks-block-height,
      location: location
    })
    
    (var-set total-producers (+ (var-get total-producers) u1))
    (ok true)
  )
)

;; Verify producer (admin only)
(define-public (verify-producer (producer principal))
  (let
    (
      (producer-data (unwrap! (map-get? producers producer) err-producer-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set producers producer (merge producer-data { verified: true }))
    (ok true)
  )
)

;; Mint energy tokens (verified producers only)
(define-public (mint-energy-tokens (amount uint))
  (let
    (
      (producer-data (unwrap! (map-get? producers tx-sender) err-producer-not-found))
      (record-count (default-to u0 (map-get? producer-record-count tx-sender)))
      (new-record-id (+ record-count u1))
    )
    (asserts! (get verified producer-data) err-producer-not-verified)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount (get capacity producer-data)) err-invalid-amount)
    
    ;; Mint tokens
    (try! (ft-mint? renewable-energy-token amount tx-sender))
    
    ;; Update producer stats
    (map-set producers tx-sender (merge producer-data {
      total-produced: (+ (get total-produced producer-data) amount)
    }))
    
    ;; Record production
    (map-set production-records 
      { producer: tx-sender, record-id: new-record-id }
      {
        amount: amount,
        timestamp: stacks-block-height,
        energy-source: (get energy-source producer-data),
        verified: true
      }
    )
    
    (map-set producer-record-count tx-sender new-record-id)
    
    ;; Update global stats
    (var-set total-energy-produced (+ (var-get total-energy-produced) amount))
    (unwrap! (update-energy-source-stats (get energy-source producer-data) amount false) err-transfer-failed)
    
    (ok new-record-id)
  )
)

;; Create marketplace listing
(define-public (create-listing (amount uint) (price-per-token uint))
  (let
    (
      (producer-data (map-get? producers tx-sender))
      (listing-id (+ (var-get listing-nonce) u1))
      (energy-source (match producer-data
        data (get energy-source data)
        u0
      ))
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-price)
    (asserts! (>= (ft-get-balance renewable-energy-token tx-sender) amount) err-insufficient-balance)
    
    ;; Transfer tokens to contract for escrow
    (try! (ft-transfer? renewable-energy-token amount tx-sender (as-contract tx-sender)))
    
    (map-set listings listing-id {
      seller: tx-sender,
      amount: amount,
      price-per-token: price-per-token,
      active: true,
      energy-source: energy-source,
      listed-height: stacks-block-height
    })
    
    (var-set listing-nonce listing-id)
    (ok listing-id)
  )
)

;; Purchase tokens from listing
(define-public (purchase-listing (listing-id uint) (amount uint))
  (let
    (
      (listing-data (unwrap! (map-get? listings listing-id) err-listing-not-found))
      (total-price (* amount (get price-per-token listing-data)))
      (platform-fee (/ (* total-price platform-fee-bps) basis-points))
      (seller-payment (- total-price platform-fee))
      (seller (get seller listing-data))
      (buyer tx-sender)
    )
    (asserts! (get active listing-data) err-listing-not-found)
    (asserts! (not (is-eq tx-sender seller)) err-cannot-buy-own-listing)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount (get amount listing-data)) err-invalid-amount)
    
    ;; Transfer payment to seller
    (try! (stx-transfer? seller-payment tx-sender seller))
    
    ;; Transfer platform fee
    (try! (stx-transfer? platform-fee tx-sender contract-owner))
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    ;; Transfer tokens from escrow to buyer
    (try! (as-contract (ft-transfer? renewable-energy-token amount tx-sender buyer)))
    
    ;; Update listing
    (if (is-eq amount (get amount listing-data))
      (map-set listings listing-id (merge listing-data { active: false, amount: u0 }))
      (map-set listings listing-id (merge listing-data { 
        amount: (- (get amount listing-data) amount)
      }))
    )
    
    ;; Update seller revenue
    (match (map-get? producers seller)
      producer-data (map-set producers seller (merge producer-data {
        total-revenue: (+ (get total-revenue producer-data) seller-payment)
      }))
      true
    )
    
    ;; Update buyer carbon offset
    (unwrap! (update-user-carbon-offset tx-sender amount) err-transfer-failed)
    
    (ok true)
  )
)

;; Cancel listing
(define-public (cancel-listing (listing-id uint))
  (let
    (
      (listing-data (unwrap! (map-get? listings listing-id) err-listing-not-found))
    )
    (asserts! (is-eq tx-sender (get seller listing-data)) err-not-authorized)
    (asserts! (get active listing-data) err-listing-not-found)
    
    ;; Return tokens from escrow
    (try! (as-contract (ft-transfer? renewable-energy-token 
      (get amount listing-data) 
      tx-sender 
      (get seller listing-data)
    )))
    
    (map-set listings listing-id (merge listing-data { active: false }))
    (ok true)
  )
)

;; Transfer tokens between users
(define-public (transfer-tokens (amount uint) (recipient principal))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (try! (ft-transfer? renewable-energy-token amount tx-sender recipient))
    (unwrap! (update-user-carbon-offset recipient amount) err-transfer-failed)
    (ok true)
  )
)

;; Burn tokens (retire carbon credits)
(define-public (burn-tokens (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (try! (ft-burn? renewable-energy-token amount tx-sender))
    (ok true)
  )
)

;; Update producer capacity (producer only)
(define-public (update-capacity (new-capacity uint))
  (let
    (
      (producer-data (unwrap! (map-get? producers tx-sender) err-producer-not-found))
    )
    (asserts! (> new-capacity u0) err-invalid-amount)
    (map-set producers tx-sender (merge producer-data { capacity: new-capacity }))
    (ok true)
  )
)

;; Get token name
(define-read-only (get-name)
  (ok "Renewable Energy Token")
)

;; Get token symbol
(define-read-only (get-symbol)
  (ok "RET")
)

;; Get token decimals
(define-read-only (get-decimals)
  (ok u6)
)

;; Get token URI
(define-read-only (get-token-uri)
  (ok (some "https://renewable-energy-token.io/metadata"))
)

;; title: energy-token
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

