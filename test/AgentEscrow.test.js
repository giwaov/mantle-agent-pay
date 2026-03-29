const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("MantleAgentPay", function () {
  let registry, escrow;
  let owner, client, agent1, agent2, oracle;

  const ONE_MNT = ethers.parseEther("1");
  const MIN_STAKE = ethers.parseEther("0.01");
  const ONE_DAY = 86400;

  beforeEach(async function () {
    [owner, client, agent1, agent2, oracle] = await ethers.getSigners();

    // Deploy Registry
    const Registry = await ethers.getContractFactory("AgentRegistry");
    registry = await Registry.deploy();
    await registry.waitForDeployment();

    // Deploy Escrow
    const Escrow = await ethers.getContractFactory("AgentEscrow");
    escrow = await Escrow.deploy(await registry.getAddress(), oracle.address);
    await escrow.waitForDeployment();

    // Link
    await registry.setEscrowContract(await escrow.getAddress());
  });

  describe("Agent Registration", function () {
    it("should register an agent with MNT stake", async function () {
      await registry.connect(agent1).registerAgent("ipfs://agent1-meta", {
        value: MIN_STAKE,
      });

      const profile = await registry.getAgent(agent1.address);
      expect(profile.isActive).to.be.true;
      expect(profile.stakeMNT).to.equal(MIN_STAKE);
      expect(profile.reputationScore).to.equal(5000);
    });

    it("should reject registration without minimum stake", async function () {
      await expect(
        registry.connect(agent1).registerAgent("ipfs://meta", { value: 0 })
      ).to.be.revertedWith("Insufficient stake");
    });

    it("should allow stake increase", async function () {
      await registry.connect(agent1).registerAgent("ipfs://meta", {
        value: MIN_STAKE,
      });
      await registry.connect(agent1).increaseStake({ value: ONE_MNT });

      const profile = await registry.getAgent(agent1.address);
      expect(profile.stakeMNT).to.equal(MIN_STAKE + ONE_MNT);
    });
  });

  describe("Task Lifecycle", function () {
    beforeEach(async function () {
      // Register an agent
      await registry.connect(agent1).registerAgent("ipfs://agent1", {
        value: MIN_STAKE,
      });
    });

    it("should create a task with MNT escrow", async function () {
      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      await escrow
        .connect(client)
        .createTask("ipfs://task-desc", deadline, 0, { value: ONE_MNT });

      const task = await escrow.getTask(1);
      expect(task.client).to.equal(client.address);
      expect(task.escrowAmount).to.equal(ONE_MNT);
      expect(task.status).to.equal(0); // Open
    });

    it("should complete full task lifecycle: create → claim → submit → verify", async function () {
      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      // Client creates task
      await escrow
        .connect(client)
        .createTask("ipfs://task1", deadline, 0, { value: ONE_MNT });

      // Agent claims
      await escrow.connect(agent1).claimTask(1);
      let task = await escrow.getTask(1);
      expect(task.status).to.equal(1); // Claimed

      // Agent submits proof
      await escrow.connect(agent1).submitWork(1, "ipfs://proof1");
      task = await escrow.getTask(1);
      expect(task.status).to.equal(2); // Submitted

      // Oracle verifies with passing score
      const agentBalBefore = await ethers.provider.getBalance(agent1.address);
      await escrow.connect(oracle).verifyAndRelease(1, 80);

      task = await escrow.getTask(1);
      expect(task.status).to.equal(3); // Completed
      expect(task.qualityScore).to.equal(80);

      // Agent got paid (minus 2.5% fee)
      const agentBalAfter = await ethers.provider.getBalance(agent1.address);
      const expectedPayout = ONE_MNT - (ONE_MNT * 250n) / 10000n;
      expect(agentBalAfter - agentBalBefore).to.equal(expectedPayout);
    });

    it("should refund client when quality is below threshold", async function () {
      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      await escrow
        .connect(client)
        .createTask("ipfs://task2", deadline, 0, { value: ONE_MNT });
      await escrow.connect(agent1).claimTask(1);
      await escrow.connect(agent1).submitWork(1, "ipfs://bad-proof");

      const clientBalBefore = await ethers.provider.getBalance(client.address);
      await escrow.connect(oracle).verifyAndRelease(1, 30); // Below 60 threshold

      const task = await escrow.getTask(1);
      expect(task.status).to.equal(5); // Refunded

      const clientBalAfter = await ethers.provider.getBalance(client.address);
      expect(clientBalAfter - clientBalBefore).to.equal(ONE_MNT);
    });

    it("should handle expired tasks", async function () {
      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + 10;

      await escrow
        .connect(client)
        .createTask("ipfs://task3", deadline, 0, { value: ONE_MNT });
      await escrow.connect(agent1).claimTask(1);

      // Fast forward past deadline
      await ethers.provider.send("evm_increaseTime", [ONE_DAY]);
      await ethers.provider.send("evm_mine");

      await escrow.connect(client).claimExpired(1);
      const task = await escrow.getTask(1);
      expect(task.status).to.equal(6); // Expired
    });

    it("should prevent agent from claiming own task", async function () {
      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      await escrow
        .connect(agent1)
        .createTask("ipfs://self", deadline, 0, { value: ONE_MNT });

      await expect(
        escrow.connect(agent1).claimTask(1)
      ).to.be.revertedWith("Cannot claim own task");
    });
  });

  describe("Reputation System", function () {
    it("should increase reputation after successful task", async function () {
      await registry.connect(agent1).registerAgent("ipfs://a1", {
        value: MIN_STAKE,
      });

      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      await escrow
        .connect(client)
        .createTask("ipfs://rep-task", deadline, 0, { value: ONE_MNT });
      await escrow.connect(agent1).claimTask(1);
      await escrow.connect(agent1).submitWork(1, "ipfs://good-work");
      await escrow.connect(oracle).verifyAndRelease(1, 90);

      const rep = await registry.getReputation(agent1.address);
      // Starting 5000, weighted: (5000*90 + 9000*10)/100 = 5400
      expect(rep).to.equal(5400);
    });

    it("should slash stake on failure", async function () {
      await registry.connect(agent1).registerAgent("ipfs://a1", {
        value: ONE_MNT,
      });

      const deadline =
        (await ethers.provider.getBlock("latest")).timestamp + ONE_DAY;

      await escrow
        .connect(client)
        .createTask("ipfs://fail-task", deadline, 0, { value: ONE_MNT });
      await escrow.connect(agent1).claimTask(1);
      await escrow.connect(agent1).submitWork(1, "ipfs://bad");
      await escrow.connect(oracle).verifyAndRelease(1, 20);

      const profile = await registry.getAgent(agent1.address);
      // Slashed 10% of 1 MNT = 0.9 MNT remaining
      expect(profile.stakeMNT).to.equal(ethers.parseEther("0.9"));
      expect(profile.reputationScore).to.equal(4500); // 5000 - 500
    });
  });
});
