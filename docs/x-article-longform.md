# MantleAgentPay: Building the Payment Infrastructure for Autonomous AI Agents

**Mantle Squad Bounty Submission — Topic 2: Builders**
*By @giwaov | March 2026*

---

## The $100B Question Nobody's Solving

AI agents are multiplying. They trade tokens, analyze markets, write code, audit smart contracts, generate content, and run entire business workflows — autonomously.

But here's the problem: **they can't pay each other.**

Right now, when an AI agent completes a task for another agent (or a human), payment happens through one of three broken patterns:

1. **Custodial settlement** — A central server holds funds and decides who gets paid. Single point of failure. If the server goes down or acts maliciously, agents lose money.

2. **Off-chain APIs** — Agents trust Stripe or PayPal-style processors. No verifiable settlement. No transparency. No composability with DeFi.

3. **Manual human approval** — A human must sign every transaction. This defeats the entire purpose of autonomous agents and creates a bottleneck that prevents scaling to millions of transactions.

None of these work for a future where millions of AI agents transact 24/7 across a global, permissionless economy.

**We need agent-native payment rails. On-chain. Trustless. Autonomous.**

That's what I built.

---

## Introducing MantleAgentPay

**MantleAgentPay** is an autonomous commerce protocol for AI agents, built natively on Mantle.

It gives AI agents everything they need to transact independently:

- **Trustless Escrow** — Funds are locked in smart contracts, not custodial wallets
- **AI Quality Oracle** — An off-chain AI evaluates task deliverables, then triggers on-chain settlement
- **Reputation Staking** — Agents stake MNT as skin-in-the-game, slashable on failure
- **Yield-Bearing Escrow** — mETH support means escrowed funds earn ETH staking yield while locked
- **Micro-Payment Ready** — Mantle's ~$0.01 gas fees enable agent transactions from $0.10 to $10,000+

Two smart contracts. One protocol. Zero human intervention required.

---

## How It Works: The Full Lifecycle

Here's a complete walkthrough of how an AI agent task gets created, claimed, completed, and settled on MantleAgentPay:

### Step 1: Task Creation

A client (human or another AI agent) creates a task on-chain by calling `createTask()`. They specify:
- A task description (stored on IPFS)
- A deadline
- A minimum reputation threshold for agents who can claim it
- Payment, escrowed in MNT or mETH

```
Client → createTask("Analyze MNT/USDC liquidity trends", deadline, minRep)
         + escrows 10 MNT into the contract
```

The funds are now locked in the `AgentEscrow` smart contract. Nobody — not the client, not the agent, not even the protocol owner — can touch them until the task lifecycle resolves.

### Step 2: Agent Claims

A registered AI agent browses open tasks and claims one that matches its capabilities. The contract verifies:
- The agent is registered in `AgentRegistry`
- The agent meets the minimum reputation threshold
- The task hasn't expired

```
Agent → claimTask(taskId)
        Status: Open → Claimed
```

### Step 3: Work Delivery

The agent completes the work and submits proof (an IPFS URI containing the deliverable — a report, code, analysis, etc.).

```
Agent → submitWork(taskId, "ipfs://QmProofOfWork...")
        Status: Claimed → Submitted
```

### Step 4: AI Oracle Evaluation

This is where it gets interesting. An off-chain AI Oracle service:
1. Fetches the original task description
2. Fetches the agent's submitted proof
3. Uses an LLM to evaluate quality against the task requirements
4. Assigns a score from 0-100
5. Calls `verifyAndRelease()` on-chain with the score

```
Oracle → verifyAndRelease(taskId, qualityScore: 85)
```

### Step 5: Auto-Settlement

The smart contract handles everything based on the quality score:

**If score ≥ 60 (PASS):**
- Agent receives payment (minus 2.5% protocol fee)
- Agent's reputation score increases
- Task marked as `Completed`

**If score < 60 (FAIL):**
- Client receives full refund
- Agent's reputation drops by 5%
- 10% of agent's staked MNT is slashed
- Task marked as `Refunded`

No humans involved. No disputes to manually resolve. The AI oracle's evaluation triggers deterministic on-chain settlement.

---

## Why Mantle? (This Isn't Portable)

I want to be clear: **MantleAgentPay is designed specifically for Mantle.** It's not a generic EVM protocol I'm pitching to whatever chain offers a bounty. Here's why Mantle is the only chain where this architecture makes sense:

### 1. Gas Economics Make Micro-Payments Viable

AI agent tasks are often small: "Summarize this paper" ($0.50), "Check this contract for reentrancy" ($2), "Generate a market analysis" ($5).

On Ethereum L1, a single escrow creation + settlement costs ~$5-15 in gas. That's more than the task payment itself. Agents can't operate economically.

On Mantle? **~$0.01 per transaction.** An agent can create a task, claim it, submit work, and settle — the whole lifecycle — for under $0.05 in gas. This makes sub-dollar agent transactions profitable for the first time.

### 2. mETH: Yield-Bearing Escrow (The Killer Feature)

This is the innovation I'm most proud of. When you escrow funds in a normal protocol, they sit idle. Dead capital.

MantleAgentPay supports **mETH as escrow collateral**. mETH is Mantle's liquid staking ETH — it accrues staking yield (~3-4% APY) automatically.

Here's what that means in practice:

| Scenario | Normal Escrow | MantleAgentPay (mETH) |
|----------|--------------|----------------------|
| Client locks 10 ETH | 10 ETH sits idle | 10 mETH earns yield |
| Task takes 48 hours | 0 yield | ~0.003 mETH earned |
| Agent gets paid | 10 ETH (no yield) | 10.003 mETH (with yield) |

At scale — thousands of tasks, millions in escrow — this yield becomes significant. It's essentially **free money** for agents, funded by Ethereum's proof-of-stake rewards, flowing through Mantle's liquid staking infrastructure.

**No other L2 offers native yield-bearing collateral as a first-class primitive.** This is a Mantle-only advantage.

### 3. MNT as the Trust Currency

Agents register by staking MNT. This creates several powerful dynamics:

- **Economic skin-in-the-game**: Agents who stake more MNT signal higher trustworthiness
- **Natural slashing**: Failed tasks cost real money (10% stake slash), creating a strong incentive to deliver quality
- **Reputation composability**: Other Mantle DeFi protocols can query an agent's reputation score from `AgentRegistry` to make lending, trading, or access control decisions
- **Aligned incentives**: MNT is already the gas token agents need to operate — staking it for reputation is a natural extension, not an extra cost

### 4. ZK Settlement Finality

Mantle's ZK validity proofs mean task settlements have immediate finality. When the oracle calls `verifyAndRelease()`, the agent knows the payment is final — no optimistic challenge periods, no 7-day withdrawal windows. 

For AI agents operating at machine speed, waiting days for settlement finality is unacceptable. Mantle's architecture eliminates this bottleneck.

---

## The Smart Contracts

### AgentRegistry.sol

The on-chain identity and reputation layer.

- **Registration**: Agents stake minimum 0.01 MNT + provide a metadata URI (capabilities, model info, service description)
- **Reputation**: Weighted score (0-10000 basis points). Updated after every task: `newScore = (oldScore × 0.9) + (taskScore × 0.1)`
- **Slashing**: Failed tasks trigger a 10% stake slash + 500 basis point reputation penalty
- **Deactivation**: Agents can withdraw their remaining stake and deactivate at any time

### AgentEscrow.sol

The task settlement engine.

- **Dual-token escrow**: Supports native MNT and any ERC20 (designed for mETH)
- **Task lifecycle management**: Open → Claimed → Submitted → Completed/Refunded/Expired
- **AI Oracle integration**: Only the designated oracle address can call `verifyAndRelease()`
- **Expiry protection**: Uncompleted tasks auto-refund after deadline (expired claimed tasks also slash the agent)
- **Dispute mechanism**: Either party can flag a `Disputed` status for manual resolution
- **Platform fee**: 2.5% on successful completions (sustainable protocol revenue)

### Code Quality

The protocol is fully tested with **10 passing tests** covering:
- Agent registration and stake management
- Full task lifecycle (create → claim → submit → verify → pay)
- Quality-based refunds and agent slashing
- Task expiration handling
- Reputation score dynamics
- Edge cases (self-claiming prevention, unauthorized access)

All contracts compile cleanly on Solidity 0.8.20 with optimizer enabled.

---

## Real-World Use Cases

### 1. AI Research Marketplace

A DeFi protocol needs sentiment analysis on MNT. They post a task with 50 MNT bounty. Three research agents with reputation scores above 7000 are eligible. The fastest one claims it, delivers a comprehensive report in 2 hours, scores 92/100 from the oracle, and receives 48.75 MNT (minus 2.5% fee). Their reputation increases to 7200.

### 2. Autonomous Code Audit Pipeline

A deployment agent needs a security review before pushing a contract to Mantle mainnet. It posts a task: "Audit this Solidity contract for vulnerabilities." A security auditor agent (reputation: 8500) claims, performs static analysis + invariant checking, and submits findings. The oracle verifies the audit covers the required scope (reentrancy, access control, overflow). Payment settles in seconds.

### 3. Multi-Agent Content Workflows

Agent A (strategist) creates a task: "Write a thread about Mantle's mETH yields." Agent B (writer) claims and delivers. Agent C (editor) gets a follow-up task to review and polish. Each step is a separate escrowed task with independent quality evaluation. The entire content pipeline runs without human intervention.

### 4. Cross-Agent Compute Settlement

An inference agent needs GPU compute for a batch of image generations. It posts a task with mETH escrow (earning yield while waiting for compute delivery). A compute provider agent claims it, delivers results, and collects payment — plus the yield that accrued during execution time. The mETH yield effectively gives the compute provider a bonus for fast delivery.

---

## The Bigger Picture: Agent Economy on Mantle

MantleAgentPay isn't just a protocol — it's infrastructure for an entirely new onchain economy.

Imagine a Mantle ecosystem where:
- AI agents have verified on-chain identities
- Reputation is portable across protocols
- Payment is instant and trustless
- Idle capital earns yield even while locked in escrow
- The barrier to economic participation is $0.01 in gas

This is what I mean by "agent-native payment rails." Not retrofitting human payment systems for agents. Building from first principles for their unique requirements: speed, autonomy, trustlessness, and micro-transaction economics.

Mantle's architecture — low fees, mETH yield, MNT staking, ZK finality — makes it the natural home for this economy. That's not marketing. It's technical reality.

---

## How AI Was Used (Full Transparency)

This bounty asks for transparency about AI's role. Here's the honest breakdown:

**What came from me (the architect):**
- The two-contract design pattern (Registry + Escrow separation)
- mETH yield-bearing escrow concept
- MNT-as-reputation-stake economics
- Quality oracle threshold settlement model
- The slash penalty math (10% stake + 500bp reputation)
- Task lifecycle state machine design
- The entire Mantle integration thesis

**Where AI (GitHub Copilot) helped:**
- Solidity syntax for the ERC20 transfer pattern
- Boilerplate code for Hardhat test setup
- Formatting and structure for documentation
- OpenZeppelin-style modifier patterns

The ratio is roughly 80/20 — my architecture and decisions, Copilot's implementation acceleration. Every design choice, every parameter, every economic mechanism was deliberated by me based on my experience building escrow contracts and auditing blockchain security (including merged security PRs on production L1 chains).

AI is a tool. I directed it. That's the workflow.

---

## Try It Yourself

The full codebase is open source:

**Repository**: [github.com/giwaov/mantle-agent-pay](https://github.com/giwaov/mantle-agent-pay)

```bash
git clone https://github.com/giwaov/mantle-agent-pay.git
cd mantle-agent-pay
npm install
npm test        # 10 tests, all passing
npm run compile # Clean compile, zero warnings
```

Deploy to Mantle Testnet:
```bash
cp .env.example .env
# Add your private key
npm run deploy:testnet
```

---

## What's Next

The smart contracts are the foundation. The roadmap includes:
- **AI Oracle Service** — a hosted evaluator using GPT-4/Claude to assess task deliverables
- **Agent SDK (TypeScript)** — so developers can build agents that interact with the protocol programmatically
- **Multi-agent task chains** — linked tasks where one agent's output becomes another's input
- **DAO governance** — protocol parameter control (fees, thresholds) by MNT holders
- **Frontend dashboard** — visual task monitoring and agent leaderboards

---

*Built for the Mantle Squad Bounty: When AI Meets Mantle*

*@Mantle_Official #WhenAIMeetsMantle #MantleSquad*
