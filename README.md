# OreFrontier

A synthetic asset protocol on the Stacks blockchain that provides exposure to the space mining sector. Users lock STX as collateral to mint sORE tokens, a synthetic asset pegged to a space mining index. The protocol enforces overcollateralization, supports delegated transfers, and includes a liquidation engine to maintain solvency.

---

## Features

- Overcollateralized minting: mint sORE tokens by locking STX at a minimum 150% collateral ratio
- Oracle-driven pricing: index price updated by a designated oracle address with a 24-hour staleness guard
- Liquidation engine: undercollateralized positions (below 120%) can be liquidated by third parties who earn a 10% bonus
- SIP-010 compatibility: transfer, transfer-from, approve, and revoke functions for ecosystem interoperability
- Protocol fee: 0.3% fee on STX withdrawals, claimable by the contract owner
- Supply cap: maximum 100 million sORE tokens (with 6 decimal places) in circulation
- Pause/unpause: owner can halt all user-facing operations in an emergency

---

## Token

| Property | Value |
|---|---|
| Name | OreFrontier Synthetic |
| Symbol | sORE |
| Decimals | 6 |
| Max Supply | 100,000,000 sORE |
| Token URI | https://orefrontier.io/token-metadata.json |

---

## Protocol Parameters

| Parameter | Value |
|---|---|
| Minimum collateral ratio | 150% (15000 bps) |
| Liquidation threshold | 120% (12000 bps) |
| Liquidation bonus | 10% (1000 bps) |
| Protocol fee on withdrawals | 0.3% (30 bps) |
| Oracle staleness window | 144 blocks (~24 hours) |

All prices and collateral amounts are denominated in micro-STX. sORE uses 6 decimal places of precision.

---

## Contract Functions

### Initialization

#### `initialize`
```
(initialize (initial-price uint)) -> (response bool uint)
```
Initializes the contract with a starting ORE index price in micro-STX per sORE unit. Can only be called once by the contract owner.

| Parameter | Type | Description |
|---|---|---|
| initial-price | uint | Starting price in micro-STX per sORE unit (must be > 0) |

---

### Oracle

#### `update-price`
```
(update-price (new-price uint)) -> (response uint uint)
```
Updates the ORE index price. Only callable by the designated oracle address. Resets the staleness timer.

| Parameter | Type | Description |
|---|---|---|
| new-price | uint | New price in micro-STX per sORE unit (must be > 0) |

#### `set-oracle`
```
(set-oracle (new-oracle principal)) -> (response bool uint)
```
Reassigns the oracle address. Only callable by the contract owner.

| Parameter | Type | Description |
|---|---|---|
| new-oracle | principal | Address authorized to call `update-price` |

---

### Collateral and Minting

#### `deposit-and-mint`
```
(deposit-and-mint (collateral-amount uint) (ore-amount uint)) -> (response {minted: uint, collateral-ratio: uint} uint)
```
Deposits STX collateral and mints sORE tokens in a single transaction. The resulting collateral ratio must meet or exceed 150%. Enforces the global supply cap.

| Parameter | Type | Description |
|---|---|---|
| collateral-amount | uint | micro-STX to lock as collateral |
| ore-amount | uint | sORE units to mint (6 decimal precision) |

Returns the minted amount and the resulting collateral ratio in basis points.

#### `add-collateral`
```
(add-collateral (collateral-amount uint)) -> (response uint uint)
```
Deposits additional STX collateral into an existing position without minting more sORE. Use this to improve your collateral ratio.

| Parameter | Type | Description |
|---|---|---|
| collateral-amount | uint | micro-STX to add to the existing position |

Returns the new total collateral amount.

#### `burn-and-withdraw`
```
(burn-and-withdraw (ore-amount uint) (withdraw-stx uint)) -> (response {burned: uint, withdrawn-stx: uint, fee: uint} uint)
```
Burns sORE tokens and withdraws STX collateral. If any sORE remains outstanding after the operation, the remaining position must still meet the 150% minimum collateral ratio. A 0.3% protocol fee is deducted from the withdrawn STX amount.

| Parameter | Type | Description |
|---|---|---|
| ore-amount | uint | sORE tokens to burn |
| withdraw-stx | uint | micro-STX to withdraw from the position |

Returns the amount burned, net STX withdrawn, and the fee charged.

---

### SIP-010 Token Interface

#### `transfer`
```
(transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34)))) -> (response bool uint)
```
Transfers sORE from `from` to `to`. The `from` address must equal `tx-sender`.

| Parameter | Type | Description |
|---|---|---|
| amount | uint | sORE units to transfer |
| from | principal | Sending address (must be tx-sender) |
| to | principal | Receiving address |
| memo | optional buff 34 | Optional memo printed on-chain |

#### `transfer-from`
```
(transfer-from (amount uint) (from principal) (to principal) (memo (optional (buff 34)))) -> (response bool uint)
```
Transfers sORE on behalf of `from` using a pre-approved allowance. The caller must have sufficient allowance granted by `from`.

| Parameter | Type | Description |
|---|---|---|
| amount | uint | sORE units to transfer |
| from | principal | Owner whose balance is debited |
| to | principal | Receiving address |
| memo | optional buff 34 | Optional memo printed on-chain |

#### `approve`
```
(approve (spender principal) (amount uint)) -> (response bool uint)
```
Grants `spender` the right to transfer up to `amount` sORE on behalf of `tx-sender`.

| Parameter | Type | Description |
|---|---|---|
| spender | principal | Address being approved |
| amount | uint | Maximum sORE units the spender may transfer |

#### `revoke`
```
(revoke (spender principal)) -> (response bool uint)
```
Removes any existing approval for `spender`.

| Parameter | Type | Description |
|---|---|---|
| spender | principal | Address whose approval is revoked |

---

### Liquidation

#### `liquidate`
```
(liquidate (target principal) (ore-to-repay uint)) -> (response {ore-repaid: uint, stx-seized: uint, target-new-ratio: uint} uint)
```
Liquidates an undercollateralized position. The caller burns `ore-to-repay` sORE and receives the equivalent STX value plus a 10% bonus from the target's collateral. Self-liquidation is not permitted. The target's collateral ratio must be below 120% at the time of liquidation.

| Parameter | Type | Description |
|---|---|---|
| target | principal | Address of the undercollateralized position owner |
| ore-to-repay | uint | sORE units the liquidator burns to repay debt |

Returns the amount of sORE repaid, STX seized, and the target's collateral ratio after liquidation.

---

### Admin

#### `pause`
```
(pause) -> (response bool uint)
```
Pauses all user-facing operations (`deposit-and-mint`, `burn-and-withdraw`, `add-collateral`, `transfer`, `transfer-from`, `liquidate`). Only callable by the contract owner.

#### `unpause`
```
(unpause) -> (response bool uint)
```
Resumes normal operations. Only callable by the contract owner.

#### `withdraw-fees`
```
(withdraw-fees (recipient principal)) -> (response uint uint)
```
Transfers all accumulated protocol fees to the specified recipient. Only callable by the contract owner.

| Parameter | Type | Description |
|---|---|---|
| recipient | principal | Address that receives the accumulated fees |

Returns the amount of micro-STX transferred.

---

### Read-Only Functions

| Function | Description |
|---|---|
| `get-name` | Returns `"OreFrontier Synthetic"` |
| `get-symbol` | Returns `"sORE"` |
| `get-decimals` | Returns `6` |
| `get-token-uri` | Returns the token metadata URI |
| `get-balance (account)` | sORE balance of the given address |
| `get-allowance (owner spender)` | Approved allowance from owner to spender |
| `get-total-supply` | Total circulating sORE supply |
| `get-ore-price` | Current ORE index price in micro-STX |
| `get-price-last-updated` | Block height of the last oracle update |
| `is-price-stale` | `true` if the oracle price has not been updated within 144 blocks |
| `get-position (account)` | Full collateral position struct for the address |
| `get-collateral-ratio (account)` | Current collateral ratio in basis points for the address |
| `is-liquidatable (account)` | `true` if the position is eligible for liquidation |
| `get-protocol-stats` | Aggregate protocol statistics (supply, collateral, price, fees, pause state, block height) |
| `get-max-mintable (collateral-stx)` | Maximum sORE mintable for a given STX amount at the current price and minimum collateral ratio |
| `get-min-collateral (ore-amount)` | Minimum STX collateral required to mint a given sORE amount at the current price |

---

## Error Codes

| Code | Constant | Cause |
|---|---|---|
| u100 | ERR-NOT-AUTHORIZED | Caller is not permitted to call this function |
| u101 | ERR-INSUFFICIENT-BALANCE | sORE balance or minted amount is too low |
| u102 | ERR-INSUFFICIENT-COLLATERAL | Collateral amount is too low for the operation |
| u103 | ERR-ZERO-AMOUNT | A required amount parameter is zero |
| u104 | ERR-TRANSFER-FAILED | Internal token transfer failed |
| u105 | ERR-INVALID-PRICE | Price value is zero or invalid |
| u106 | ERR-POSITION-NOT-FOUND | No collateral position exists for the caller |
| u107 | ERR-ALREADY-INITIALIZED | `initialize` has already been called |
| u108 | ERR-NOT-INITIALIZED | Contract has not been initialized yet |
| u109 | ERR-LIQUIDATION-NOT-ALLOWED | Target position is above the liquidation threshold |
| u110 | ERR-ORACLE-STALE | Oracle price has not been updated within 144 blocks |
| u111 | ERR-BELOW-MIN-COLLATERAL | Operation would drop collateral ratio below 150% |
| u112 | ERR-PAUSED | Contract is currently paused |
| u113 | ERR-SUPPLY-CAP | Mint would exceed the 100 million sORE supply cap |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- [Stacks CLI](https://docs.hiro.so/stacks-cli) (for mainnet/testnet deployment)

### Install Clarinet

```bash
# macOS
brew install clarinet

# Linux / Windows (via cargo)
cargo install clarinet
```

### Clone and Set Up

```bash
git clone https://github.com/your-org/ore-frontier.git
cd ore-frontier
clarinet check
```

### Run Tests

```bash
clarinet test
```

---

## Deployment

### Local Devnet

```bash
clarinet devnet start
```

This starts a local Stacks node and deploys all contracts defined in `Clarinet.toml` automatically.

### Testnet

1. Fund a testnet wallet at the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy the contract:
```bash
stx deploy_contract ore-frontier.clar OreFrontier 2000 0 --testnet
```

3. Initialize the contract with a starting price. The value is in micro-STX per sORE unit (e.g., `1000000` = 1 STX per sORE):
```bash
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier initialize 2000 0 --testnet \
  -a 'u1000000'
```

### Mainnet

1. Ensure your deployer wallet holds sufficient STX for transaction fees.

2. Deploy:
```bash
stx deploy_contract ore-frontier.clar OreFrontier 10000 0 --mainnet
```

3. Initialize with the production starting price:
```bash
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier initialize 10000 0 --mainnet \
  -a 'u<initial-price>'
```

4. Assign a dedicated oracle address:
```bash
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier set-oracle 10000 1 --mainnet \
  -a "'<oracle-principal>"
```

5. Have the oracle begin submitting price updates by calling `update-price` on a regular cadence — at minimum once every 144 blocks to avoid triggering the staleness guard.

---

## Usage Example

```bash
# Deposit 500 STX and mint 300 sORE
# (500_000_000 micro-STX collateral, 300_000_000 sORE units at 6 decimals)
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier deposit-and-mint 2000 0 --testnet \
  -a 'u500000000' 'u300000000'

# Check your position
stx call_read_only_contract_func <CONTRACT_ADDRESS> OreFrontier get-position \
  -a "'<your-address>" --testnet

# Add collateral to improve ratio
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier add-collateral 2000 1 --testnet \
  -a 'u100000000'

# Burn 100 sORE and withdraw 150 STX
stx call_contract_func <CONTRACT_ADDRESS> OreFrontier burn-and-withdraw 2000 2 --testnet \
  -a 'u100000000' 'u150000000'
```

---

## License

MIT