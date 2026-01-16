# InfraVote

On-chain voting system for municipal budget allocation and infrastructure investments with ranked-choice voting and escrow-based project fund releases.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

InfraVote is a decentralized governance platform built on the Stacks blockchain using the Clarity smart contract language. It enables transparent, verifiable municipal budget allocation through ranked-choice voting, with built-in escrow mechanisms for milestone-based fund releases. The system ensures accountability by requiring validator approvals before funds are disbursed for completed project milestones.

## Features

### Ranked-Choice Voting
- Voters can rank up to 5 infrastructure proposals in order of preference
- Weighted scoring system: 1st choice receives 5 points, 2nd choice receives 4 points, and so on
- Prevents vote splitting and ensures community preferences are accurately captured
- One vote per address per voting cycle

### Voting Cycles
- Time-bound voting periods defined by block height
- Configurable cycle duration and budget allocation
- Cycle finalization required before proposal approval
- Track total voter participation per cycle

### Proposal Management
- Submit infrastructure project proposals with title, description, and funding request
- Proposals automatically associated with the current voting cycle
- Status tracking: Pending, Active, Approved, Rejected, Completed
- Milestone-based project structure (up to 5 milestones per proposal)

### Escrow-Based Fund Releases
- Approved proposals have funds escrowed in the contract
- Milestone-based disbursement ensures accountability
- Funds released only after validator approval
- Sequential milestone completion required

### Validator System
- Authorized validators review and approve milestone completions
- Majority approval required for fund release
- Contract owner manages validator list
- Prevents single point of failure in fund disbursement

### Quorum Threshold
- Configurable minimum participation requirement
- Expressed as percentage (e.g., 1000 = 10%)
- Ensures sufficient community engagement

## Technical Specifications

| Specification | Value |
|---------------|-------|
| Blockchain | Stacks |
| Smart Contract Language | Clarity |
| Version | 1.0.0 |
| Maximum Rankings per Vote | 5 |
| Maximum Milestones per Proposal | 5 |
| Title Length | 100 characters (ASCII) |
| Description Length | 500 characters (ASCII) |
| Milestone Description Length | 200 characters (ASCII) |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks required permissions |
| u101 | ERR-PROPOSAL-NOT-FOUND | Specified proposal does not exist |
| u102 | ERR-PROPOSAL-ALREADY-EXISTS | Proposal with this ID already exists |
| u103 | ERR-VOTING-NOT-ACTIVE | Voting period is not currently active |
| u104 | ERR-VOTING-STILL-ACTIVE | Voting period has not ended yet |
| u105 | ERR-ALREADY-VOTED | Address has already cast a vote |
| u106 | ERR-INVALID-RANKING | Invalid ranking data provided |
| u107 | ERR-INSUFFICIENT-FUNDS | Insufficient funds for operation |
| u108 | ERR-MILESTONE-NOT-FOUND | Specified milestone does not exist |
| u109 | ERR-MILESTONE-NOT-READY | Milestone not in required state |
| u110 | ERR-INVALID-MILESTONE-ORDER | Must complete milestones sequentially |
| u111 | ERR-PROJECT-NOT-APPROVED | Project has not been approved |
| u112 | ERR-FUNDS-ALREADY-RELEASED | Funds have already been released |
| u113 | ERR-INVALID-VOTE-COUNT | Invalid vote count |
| u114 | ERR-CYCLE-NOT-FOUND | Voting cycle does not exist |
| u115 | ERR-CYCLE-NOT-FINALIZED | Voting cycle not yet finalized |
| u116 | ERR-INVALID-DESCRIPTION | Invalid description provided |

### Status Codes

**Proposal Status:**
- `u0` - PENDING
- `u1` - ACTIVE
- `u2` - APPROVED
- `u3` - REJECTED
- `u4` - COMPLETED

**Milestone Status:**
- `u0` - PENDING
- `u1` - IN-PROGRESS
- `u2` - COMPLETED
- `u3` - APPROVED

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v1.0.0 or higher)
- [Node.js](https://nodejs.org/) (v16 or higher)
- [npm](https://www.npmjs.com/) or [yarn](https://yarnpkg.com/)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/InfraVote.git
cd InfraVote
```

2. Install dependencies:
```bash
cd InfraVote_contract
npm install
```

3. Verify Clarinet installation:
```bash
clarinet --version
```

4. Check the contract:
```bash
clarinet check
```

5. Run tests:
```bash
clarinet test
```

Or using Vitest:
```bash
npm test
```

## Usage

### Starting a Voting Cycle (Admin)

```clarity
;; Start a new 1000-block voting cycle with 10,000,000 microSTX budget
(contract-call? .InfraVote start-voting-cycle u1000 u10000000)
```

### Submitting a Proposal

```clarity
;; Submit an infrastructure proposal with 3 milestones
(contract-call? .InfraVote submit-proposal
    "Road Repair Project"
    "Comprehensive repair of Main Street including resurfacing and drainage improvements"
    u5000000
    (list "Design and planning phase" "Construction phase" "Final inspection and completion")
    (list u1000000 u3000000 u1000000)
)
```

### Casting a Ranked-Choice Vote

```clarity
;; Vote with proposal IDs ranked by preference (1st choice first)
(contract-call? .InfraVote cast-ranked-vote (list u1 u3 u2))
```

### Completing a Milestone (Proposer)

```clarity
;; Mark milestone 0 of proposal 1 as completed
(contract-call? .InfraVote complete-milestone u1 u0)
```

### Voting on Milestone Approval (Validators)

```clarity
;; Approve milestone completion
(contract-call? .InfraVote vote-milestone u1 u0 true)

;; Reject milestone completion
(contract-call? .InfraVote vote-milestone u1 u0 false)
```

### Reading Contract State

```clarity
;; Get current voting cycle
(contract-call? .InfraVote get-current-cycle)

;; Get proposal details
(contract-call? .InfraVote get-proposal u1)

;; Get proposal score (weighted votes)
(contract-call? .InfraVote get-proposal-score u1)

;; Check if voting is active
(contract-call? .InfraVote is-voting-active)

;; Get escrow balance for a proposal
(contract-call? .InfraVote get-escrow-balance u1)
```

## Contract Functions

### Admin Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `add-validator` | `(validator principal)` | Add an address as an authorized validator |
| `remove-validator` | `(validator principal)` | Remove validator authorization |
| `set-quorum-threshold` | `(threshold uint)` | Set minimum participation percentage |
| `start-voting-cycle` | `(duration-blocks uint) (budget uint)` | Initialize a new voting cycle |
| `finalize-voting-cycle` | - | Close voting and enable proposal approval |
| `approve-proposal` | `(proposal-id uint)` | Approve proposal and fund escrow |
| `approve-and-release-milestone` | `(proposal-id uint) (milestone-id uint)` | Release milestone funds |
| `deposit-funds` | - | Deposit STX into contract budget |

### Public Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `submit-proposal` | `(title) (description) (amount) (milestone-descriptions) (milestone-amounts)` | Create new infrastructure proposal |
| `cast-ranked-vote` | `(rankings (list 5 uint))` | Submit ranked-choice vote |
| `complete-milestone` | `(proposal-id uint) (milestone-id uint)` | Mark milestone as completed |
| `vote-milestone` | `(proposal-id uint) (milestone-id uint) (approve bool)` | Vote on milestone approval |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-current-cycle` | - | Current voting cycle ID |
| `get-voting-cycle` | `(cycle-id uint)` | Cycle details (start/end block, budget, voters, finalized) |
| `get-proposal` | `(proposal-id uint)` | Full proposal details |
| `get-milestone` | `(proposal-id uint) (milestone-id uint)` | Milestone details |
| `get-escrow-balance` | `(proposal-id uint)` | Remaining escrowed funds |
| `get-voter-rankings` | `(voter principal) (cycle-id uint)` | Voter's submitted rankings |
| `get-vote-count` | `(proposal-id uint) (rank uint)` | Votes at specific rank position |
| `get-proposal-score` | `(proposal-id uint)` | Weighted vote score |
| `get-total-budget` | - | Total contract budget |
| `check-is-validator` | `(account principal)` | Validator status |
| `get-proposal-count` | - | Total proposals created |
| `get-quorum-threshold` | - | Current quorum percentage |
| `is-voting-active` | - | Whether voting is currently open |

## Deployment Guide

### Local Development (Devnet)

1. Start the local Clarinet console:
```bash
cd InfraVote_contract
clarinet console
```

2. Deploy and interact with the contract in the REPL.

### Testnet Deployment

1. Configure your deployment settings in `settings/Testnet.toml`:
```toml
[network]
name = "testnet"
deployment_fee_rate = 10

[accounts.deployer]
mnemonic = "<your-testnet-mnemonic>"
```

2. Deploy to testnet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`:
```toml
[network]
name = "mainnet"
deployment_fee_rate = 10

[accounts.deployer]
mnemonic = "<your-mainnet-mnemonic>"
```

2. Review the deployment plan:
```bash
clarinet deployments generate --mainnet
```

3. Deploy to mainnet:
```bash
clarinet deployments apply --mainnet
```

### Post-Deployment Setup

1. Add initial validators:
```clarity
(contract-call? .InfraVote add-validator 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

2. Deposit initial budget funds:
```clarity
(contract-call? .InfraVote deposit-funds)
```

3. Start the first voting cycle:
```clarity
(contract-call? .InfraVote start-voting-cycle u4320 u100000000) ;; ~30 days at 10min blocks
```

## Security Notes

### Access Control
- Contract owner is set at deployment and cannot be changed
- Only the contract owner can manage validators, cycles, and approve proposals
- Validators can only vote on milestone approvals, not release funds directly
- Fund release requires both majority validator approval AND contract owner execution

### Voting Integrity
- Each address can only vote once per cycle
- Votes cannot be changed after submission
- All voted proposals must exist in the system
- Voting is only allowed during active cycle periods

### Fund Safety
- Funds are held in escrow within the contract
- Milestone-based release prevents premature fund disbursement
- Sequential milestone completion enforced
- Validator approval required before any fund release
- Escrow balance tracking prevents over-disbursement

### Recommendations
- Use a multi-signature wallet for the contract owner role in production
- Maintain an odd number of validators to prevent voting ties
- Set appropriate voting cycle durations based on community needs
- Regularly audit validator participation and responsiveness
- Consider implementing time-locks for large fund releases
- Back up all wallet credentials securely

### Known Limitations
- Contract owner cannot be transferred after deployment
- Maximum of 5 rankings per vote
- Maximum of 5 milestones per proposal
- String lengths are limited (ASCII only, no unicode support)
- No built-in proposal amendment mechanism
- Validators cannot be removed mid-milestone vote

## License

This project is licensed under the MIT License. See the LICENSE file for details.

---

Built with Clarity on Stacks.
