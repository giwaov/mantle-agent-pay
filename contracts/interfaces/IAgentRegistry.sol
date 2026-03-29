// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IAgentRegistry
/// @notice Interface for AI Agent identity and reputation tracking on Mantle
interface IAgentRegistry {
    struct AgentProfile {
        address agentAddress;
        string metadataURI;          // IPFS/Arweave URI for agent capabilities
        uint256 stakeMNT;            // MNT staked as skin-in-the-game
        uint256 completedTasks;
        uint256 failedTasks;
        uint256 totalEarned;
        uint16 reputationScore;      // 0-10000 (basis points, 10000 = 100%)
        bool isActive;
        uint64 registeredAt;
    }

    event AgentRegistered(address indexed agent, uint256 stake, string metadataURI);
    event AgentSlashed(address indexed agent, uint256 amount, string reason);
    event ReputationUpdated(address indexed agent, uint16 oldScore, uint16 newScore);
    event StakeIncreased(address indexed agent, uint256 additionalStake);
    event AgentDeactivated(address indexed agent);

    function registerAgent(string calldata metadataURI) external payable;
    function increaseStake() external payable;
    function deactivateAgent() external;
    function getAgent(address agent) external view returns (AgentProfile memory);
    function getReputation(address agent) external view returns (uint16);
    function isRegistered(address agent) external view returns (bool);
}
