// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IAgentEscrow
/// @notice Interface for trustless AI agent task escrow on Mantle
interface IAgentEscrow {
    enum TaskStatus {
        Open,       // Created, awaiting agent
        Claimed,    // Agent accepted
        Submitted,  // Work delivered
        Completed,  // Verified & paid out
        Disputed,   // Under dispute resolution
        Refunded,   // Returned to client
        Expired     // Deadline passed
    }

    struct Task {
        uint256 id;
        address client;
        address agent;
        uint256 escrowAmount;        // Amount in MNT or mETH
        address paymentToken;        // address(0) = native MNT, else ERC20 (mETH)
        string descriptionURI;       // IPFS URI with task details
        string proofURI;             // IPFS URI with completion proof
        TaskStatus status;
        uint16 qualityScore;         // 0-100 from AI oracle
        uint64 deadline;
        uint64 createdAt;
        uint64 completedAt;
    }

    event TaskCreated(uint256 indexed taskId, address indexed client, uint256 amount, address token);
    event TaskClaimed(uint256 indexed taskId, address indexed agent);
    event WorkSubmitted(uint256 indexed taskId, string proofURI);
    event TaskCompleted(uint256 indexed taskId, uint16 qualityScore, uint256 agentPayout);
    event TaskDisputed(uint256 indexed taskId, address indexed disputedBy);
    event TaskRefunded(uint256 indexed taskId, uint256 amount);
    event TaskExpired(uint256 indexed taskId);

    function createTask(
        string calldata descriptionURI,
        uint64 deadline,
        uint16 minReputation
    ) external payable returns (uint256 taskId);

    function createTaskWithToken(
        address token,
        uint256 amount,
        string calldata descriptionURI,
        uint64 deadline,
        uint16 minReputation
    ) external returns (uint256 taskId);

    function claimTask(uint256 taskId) external;
    function submitWork(uint256 taskId, string calldata proofURI) external;
    function verifyAndRelease(uint256 taskId, uint16 qualityScore) external;
    function disputeTask(uint256 taskId) external;
    function claimExpired(uint256 taskId) external;
    function getTask(uint256 taskId) external view returns (Task memory);
}
