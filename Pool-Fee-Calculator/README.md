# AMM Price Impact and Liquidity Pool Calculator

A Clarity smart contract implementing a decentralized exchange utility for analyzing trade impacts and managing constant product automated market maker (AMM) pools with configurable fee structures on the Stacks blockchain.

## Overview

This contract provides a complete AMM implementation based on the constant product formula (x * y = k) with advanced features including price impact calculation, slippage protection, configurable fees, and batch operations. It enables permissionless liquidity provision and token swapping while maintaining protocol-level controls for security and fee management.

## Core Features

### Liquidity Pool Management
- Initialize new token pairs with custom fee rates
- Modify existing pool reserves
- Toggle pool activation status
- Support for multiple simultaneous pools

### Swap Calculations
- Calculate output amounts for given input (swap simulation)
- Calculate required input for desired output (reverse swap)
- Real-time price impact assessment
- Fee calculation and application
- Slippage tolerance enforcement

### Advanced Functionality
- Batch price impact calculations for multiple trade sizes
- Optimal trade size computation based on impact tolerance
- Spot price retrieval
- Pool configuration queries
- Transaction tracking

### Safety Features
- Principal address validation
- Zero-address protection
- Overflow protection in mathematical operations
- Slippage tolerance limits
- Pool existence verification

## Contract Architecture

### Data Structures

#### State Variables
- `contract-administrator`: Contract owner with privileged access
- `default-swap-fee-basis-points`: Default fee rate (30 basis points = 0.3%)
- `maximum-allowed-fee-basis-points`: Maximum permissible fee (1000 basis points = 10%)
- `protocol-revenue-fee-basis-points`: Protocol fee (5 basis points = 0.05%)
- `maximum-slippage-tolerance-basis-points`: Max allowed slippage (500 basis points = 5%)
- `transaction-counter`: Total transaction count
- `pool-creation-event`: Latest pool creation event data
- `trade-execution-event`: Latest trade execution event data

#### Liquidity Pool Map
Each pool is keyed by token pair and stores:
- `reserve-a`: Reserve amount of token A
- `reserve-b`: Reserve amount of token B
- `fee-rate`: Pool-specific fee rate in basis points
- `total-liquidity`: Total liquidity value (reserve-a * reserve-b)
- `last-price`: Last recorded price ratio
- `is-active`: Pool operational status

## Key Functions

### Administrative Functions

#### initialize-liquidity-pool
```clarity
(initialize-liquidity-pool 
  (token-a principal) 
  (token-b principal) 
  (starting-reserve-a uint) 
  (starting-reserve-b uint) 
  (pool-fee-rate uint))
```
Creates a new liquidity pool with initial reserves and fee configuration.

**Requirements:**
- Caller must be contract administrator
- Token addresses must be valid and different
- Starting reserves must be greater than zero
- Fee rate must not exceed maximum allowed

**Returns:** Pool identifier on success

#### modify-pool-reserves
```clarity
(modify-pool-reserves 
  (token-a principal) 
  (token-b principal) 
  (updated-reserve-a uint) 
  (updated-reserve-b uint))
```
Updates the reserve amounts for an existing pool and recalculates the price.

**Requirements:**
- Administrator only
- Pool must exist
- New reserves must be greater than zero

#### toggle-pool-activation-status
```clarity
(toggle-pool-activation-status 
  (token-a principal) 
  (token-b principal))
```
Enables or disables trading for a specific pool.

**Returns:** New activation status

### Swap Calculation Functions

#### calculate-swap-output-amount
```clarity
(calculate-swap-output-amount 
  (input-token principal) 
  (output-token principal) 
  (input-amount uint))
```
Calculates the output amount for a given input amount, including fees and price impact.

**Returns:**
- `amount-out`: Output tokens to be received
- `price-impact`: Price impact in basis points
- `fee-amount`: Fee charged on the transaction
- `new-price`: Post-trade price ratio

**Validations:**
- Pool must exist and be active
- Input amount must be greater than zero
- Price impact must not exceed maximum slippage tolerance

#### calculate-swap-input-amount
```clarity
(calculate-swap-input-amount 
  (input-token principal) 
  (output-token principal) 
  (desired-output-amount uint))
```
Calculates the required input amount to receive a specific output amount.

**Returns:** Similar structure to calculate-swap-output-amount

**Validations:**
- Desired output must be less than available reserve
- All standard swap validations apply

### Query Functions

#### retrieve-pool-spot-price
```clarity
(retrieve-pool-spot-price 
  (token-a principal) 
  (token-b principal))
```
Returns the current spot price for a token pair.

#### retrieve-pool-configuration
```clarity
(retrieve-pool-configuration 
  (token-a principal) 
  (token-b principal))
```
Retrieves complete pool configuration including reserves, fees, and status.

#### check-pool-existence
```clarity
(check-pool-existence 
  (token-a principal) 
  (token-b principal))
```
Verifies if a pool exists for a given token pair.

#### retrieve-contract-configuration
```clarity
(retrieve-contract-configuration)
```
Returns global contract settings including fee rates and limits.

### Batch Operations

#### batch-calculate-price-impacts
```clarity
(batch-calculate-price-impacts 
  (input-token principal) 
  (output-token principal) 
  (trade-amounts (list 10 uint)))
```
Calculates price impacts for up to 10 different trade sizes simultaneously.

**Returns:** List of price impacts corresponding to each input amount

#### calculate-optimal-trade-size
```clarity
(calculate-optimal-trade-size 
  (input-token principal) 
  (output-token principal) 
  (maximum-impact-tolerance uint))
```
Determines the maximum trade size that stays within a specified price impact tolerance.

### Configuration Updates

#### update-default-swap-fee
```clarity
(update-default-swap-fee (updated-fee-rate uint))
```
Updates the default fee rate for new pools.

#### update-maximum-slippage-tolerance
```clarity
(update-maximum-slippage-tolerance (updated-slippage-limit uint))
```
Adjusts the maximum allowable price impact for trades.

#### update-protocol-revenue-fee
```clarity
(update-protocol-revenue-fee (updated-fee-rate uint))
```
Modifies the protocol's revenue share.

#### transfer-contract-administration
```clarity
(transfer-contract-administration (new-administrator principal))
```
Transfers administrative control to a new principal.

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-UNAUTHORIZED-ACCESS | Caller lacks required privileges |
| u101 | ERR-INVALID-AMOUNT-PROVIDED | Amount is zero or invalid |
| u102 | ERR-INVALID-RESERVE-VALUES | Reserve values are invalid or zero |
| u103 | ERR-LIQUIDITY-POOL-NOT-FOUND | Pool does not exist or is inactive |
| u104 | ERR-ZERO-TOTAL-LIQUIDITY | Pool has no liquidity |
| u105 | ERR-SLIPPAGE-TOLERANCE-EXCEEDED | Price impact exceeds maximum |
| u106 | ERR-FEE-RATE-INVALID | Fee rate exceeds allowed maximum |
| u107 | ERR-CALCULATION-OVERFLOW | Mathematical overflow detected |
| u108 | ERR-INSUFFICIENT-LIQUIDITY-OUTPUT | Insufficient liquidity for desired output |
| u109 | ERR-INVALID-TOKEN-PAIR-PROVIDED | Invalid or identical token addresses |
| u110 | ERR-POOL-ALREADY-INITIALIZED | Pool already exists |
| u111 | ERR-INVALID-PRINCIPAL-ADDRESS | Principal address is invalid |
| u112 | ERR-IDENTICAL-TOKEN-ADDRESS | Token A and Token B are identical |

## Mathematical Formulas

### Constant Product Formula
```
reserve-a * reserve-b = k (constant)
```

### Output Amount Calculation
```
output = (input-after-fee * reserve-out) / (reserve-in + input-after-fee)
where input-after-fee = input * (10000 - fee-basis-points) / 10000
```

### Input Amount Calculation
```
input = ((reserve-in * output) / (reserve-out - output)) * (10000 + fee-basis-points) / 10000
```

### Price Impact Calculation
```
initial-price = (reserve-out * 10000) / reserve-in
final-price = ((reserve-out - output) * 10000) / (reserve-in + input)
price-impact = ((initial-price - final-price) * 10000) / initial-price
```