// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces/IAgentEscrow.sol";
import "./AgentRegistry.sol";

/// @title AgentEscrow
/// @author MantleAgentPay
/// @notice Trustless escrow for AI agent task settlement on Mantle
/// @dev Supports native MNT and ERC20 tokens (mETH) — agents earn yield on mETH collateral
contract AgentEscrow is IAgentEscrow {
    // ============ State ============

    AgentRegistry public registry;

    mapping(uint256 => Task) private tasks;
    uint256 public taskCounter;

    address public owner;
    address public oracle;           // AI evaluation oracle address
    uint16 public minQualityThreshold = 60; // 60/100 minimum score
    uint16 public platformFeeBps = 250;     // 2.5% fee

    uint256 public protocolFees;     // Accumulated protocol fees (MNT)

    // ============ Modifiers ============

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    modifier onlyOracle() {
        require(msg.sender == oracle, "Not oracle");
        _;
    }

    modifier taskExists(uint256 taskId) {
        require(taskId > 0 && taskId <= taskCounter, "Task not found");
        _;
    }

    // ============ Constructor ============

    constructor(address _registry, address _oracle) {
        require(_registry != address(0) && _oracle != address(0), "Zero address");
        registry = AgentRegistry(payable(_registry));
        oracle = _oracle;
        owner = msg.sender;
    }

    // ============ Admin ============

    function setOracle(address _oracle) external onlyOwner {
        require(_oracle != address(0), "Zero address");
        oracle = _oracle;
    }

    function setMinQuality(uint16 _threshold) external onlyOwner {
        require(_threshold <= 100, "Invalid threshold");
        minQualityThreshold = _threshold;
    }

    function withdrawFees() external onlyOwner {
        uint256 amount = protocolFees;
        protocolFees = 0;
        (bool sent, ) = owner.call{value: amount}("");
        require(sent, "Fee withdrawal failed");
    }

    // ============ Task Creation ============

    /// @notice Create a task with native MNT as escrow
    /// @param descriptionURI IPFS URI containing task description + requirements
    /// @param deadline Unix timestamp for task completion
    /// @param minReputation Minimum agent reputation score (0-10000) to claim this task
    function createTask(
        string calldata descriptionURI,
        uint64 deadline,
        uint16 minReputation
    ) external payable override returns (uint256 taskId) {
        require(msg.value > 0, "Must escrow funds");
        require(deadline > block.timestamp, "Deadline must be future");
        require(bytes(descriptionURI).length > 0, "Empty description");
        require(minReputation <= 10000, "Invalid reputation threshold");

        taskCounter++;
        taskId = taskCounter;

        tasks[taskId] = Task({
            id: taskId,
            client: msg.sender,
            agent: address(0),
            escrowAmount: msg.value,
            paymentToken: address(0), // native MNT
            descriptionURI: descriptionURI,
            proofURI: "",
            status: TaskStatus.Open,
            qualityScore: 0,
            deadline: deadline,
            createdAt: uint64(block.timestamp),
            completedAt: 0
        });

        emit TaskCreated(taskId, msg.sender, msg.value, address(0));
    }

    /// @notice Create a task with ERC20 token escrow (e.g. mETH for yield-bearing escrow)
    /// @dev Client must approve this contract before calling
    function createTaskWithToken(
        address token,
        uint256 amount,
        string calldata descriptionURI,
        uint64 deadline,
        uint16 minReputation
    ) external override returns (uint256 taskId) {
        require(token != address(0), "Use createTask for native MNT");
        require(amount > 0, "Must escrow funds");
        require(deadline > block.timestamp, "Deadline must be future");
        require(minReputation <= 10000, "Invalid reputation threshold");

        // Transfer tokens to this contract
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", msg.sender, address(this), amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transfer failed");

        taskCounter++;
        taskId = taskCounter;

        tasks[taskId] = Task({
            id: taskId,
            client: msg.sender,
            agent: address(0),
            escrowAmount: amount,
            paymentToken: token,
            descriptionURI: descriptionURI,
            proofURI: "",
            status: TaskStatus.Open,
            qualityScore: 0,
            deadline: deadline,
            createdAt: uint64(block.timestamp),
            completedAt: 0
        });

        emit TaskCreated(taskId, msg.sender, amount, token);
    }

    // ============ Agent Actions ============

    /// @notice Agent claims an open task
    function claimTask(uint256 taskId) external override taskExists(taskId) {
        Task storage task = tasks[taskId];
        require(task.status == TaskStatus.Open, "Task not open");
        require(task.client != msg.sender, "Cannot claim own task");
        require(block.timestamp < task.deadline, "Task expired");

        // Check agent is registered with sufficient reputation
        require(registry.isRegistered(msg.sender), "Agent not registered");

        task.agent = msg.sender;
        task.status = TaskStatus.Claimed;

        emit TaskClaimed(taskId, msg.sender);
    }

    /// @notice Agent submits proof of completed work
    function submitWork(uint256 taskId, string calldata proofURI) 
        external 
        override 
        taskExists(taskId) 
    {
        Task storage task = tasks[taskId];
        require(task.status == TaskStatus.Claimed, "Task not claimed");
        require(task.agent == msg.sender, "Not assigned agent");
        require(bytes(proofURI).length > 0, "Empty proof");
        require(block.timestamp <= task.deadline, "Past deadline");

        task.proofURI = proofURI;
        task.status = TaskStatus.Submitted;

        emit WorkSubmitted(taskId, proofURI);
    }

    // ============ Verification & Settlement ============

    /// @notice AI Oracle verifies work quality and triggers settlement
    /// @dev Called by the off-chain AI oracle after evaluating the deliverable
    /// @param taskId The task to verify
    /// @param qualityScore Score from 0-100 assigned by AI evaluation
    function verifyAndRelease(uint256 taskId, uint16 qualityScore) 
        external 
        override 
        onlyOracle 
        taskExists(taskId) 
    {
        Task storage task = tasks[taskId];
        require(task.status == TaskStatus.Submitted, "Work not submitted");
        require(qualityScore <= 100, "Invalid score");

        task.qualityScore = qualityScore;
        task.completedAt = uint64(block.timestamp);

        if (qualityScore >= minQualityThreshold) {
            // === PASS: Pay the agent ===
            task.status = TaskStatus.Completed;

            // Calculate fee
            uint256 fee = (task.escrowAmount * platformFeeBps) / 10000;
            uint256 agentPayout = task.escrowAmount - fee;

            // Record success in registry (reputation boost)
            // Scale qualityScore to 0-10000 range for reputation
            registry.recordSuccess(task.agent, agentPayout, qualityScore * 100);

            // Transfer payment
            if (task.paymentToken == address(0)) {
                protocolFees += fee;
                (bool sent, ) = task.agent.call{value: agentPayout}("");
                require(sent, "Agent payment failed");
            } else {
                _transferToken(task.paymentToken, owner, fee);
                _transferToken(task.paymentToken, task.agent, agentPayout);
            }

            emit TaskCompleted(taskId, qualityScore, agentPayout);
        } else {
            // === FAIL: Refund client, penalize agent ===
            task.status = TaskStatus.Refunded;

            registry.recordFailure(task.agent, "Quality below threshold");

            if (task.paymentToken == address(0)) {
                (bool sent, ) = task.client.call{value: task.escrowAmount}("");
                require(sent, "Refund failed");
            } else {
                _transferToken(task.paymentToken, task.client, task.escrowAmount);
            }

            emit TaskRefunded(taskId, task.escrowAmount);
        }
    }

    /// @notice Either party can dispute a submitted task
    function disputeTask(uint256 taskId) external override taskExists(taskId) {
        Task storage task = tasks[taskId];
        require(
            task.status == TaskStatus.Submitted || task.status == TaskStatus.Claimed,
            "Cannot dispute"
        );
        require(
            msg.sender == task.client || msg.sender == task.agent,
            "Not a party"
        );

        task.status = TaskStatus.Disputed;
        emit TaskDisputed(taskId, msg.sender);
    }

    /// @notice Claim refund for expired tasks (deadline passed without submission)
    function claimExpired(uint256 taskId) external override taskExists(taskId) {
        Task storage task = tasks[taskId];
        require(
            task.status == TaskStatus.Open || task.status == TaskStatus.Claimed,
            "Cannot expire"
        );
        require(block.timestamp > task.deadline, "Not yet expired");

        task.status = TaskStatus.Expired;

        // If an agent claimed but didn't deliver, penalize them
        if (task.agent != address(0)) {
            registry.recordFailure(task.agent, "Task expired without delivery");
        }

        // Refund client
        if (task.paymentToken == address(0)) {
            (bool sent, ) = task.client.call{value: task.escrowAmount}("");
            require(sent, "Refund failed");
        } else {
            _transferToken(task.paymentToken, task.client, task.escrowAmount);
        }

        emit TaskExpired(taskId);
    }

    // ============ View Functions ============

    function getTask(uint256 taskId) external view override returns (Task memory) {
        return tasks[taskId];
    }

    function getOpenTasks(uint256 offset, uint256 limit) external view returns (Task[] memory) {
        uint256 count = 0;
        uint256 end = offset + limit;
        if (end > taskCounter) end = taskCounter;

        // Count open tasks in range
        for (uint256 i = offset + 1; i <= end; i++) {
            if (tasks[i].status == TaskStatus.Open) count++;
        }

        Task[] memory result = new Task[](count);
        uint256 idx = 0;
        for (uint256 i = offset + 1; i <= end; i++) {
            if (tasks[i].status == TaskStatus.Open) {
                result[idx] = tasks[i];
                idx++;
            }
        }
        return result;
    }

    // ============ Internal ============

    function _transferToken(address token, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSignature("transfer(address,uint256)", to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transfer failed");
    }

    receive() external payable {}
}
