// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces/IAgentRegistry.sol";

/// @title AgentRegistry
/// @author MantleAgentPay
/// @notice On-chain identity and reputation system for AI agents on Mantle
/// @dev Agents stake MNT as collateral — slashable on failed tasks, earns trust over time
contract AgentRegistry is IAgentRegistry {
    // ============ State ============

    mapping(address => AgentProfile) private agents;
    address[] public agentList;
    
    address public owner;
    address public escrowContract;

    uint256 public constant MIN_STAKE = 0.01 ether; // Minimum MNT stake
    uint16 public constant INITIAL_REPUTATION = 5000; // 50% starting reputation
    uint16 public constant MAX_REPUTATION = 10000;
    uint16 public constant SLASH_PENALTY = 500;       // -5% per failure

    // ============ Modifiers ============

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    modifier onlyEscrow() {
        require(msg.sender == escrowContract, "Not escrow contract");
        _;
    }

    modifier onlyRegistered(address agent) {
        require(agents[agent].isActive, "Agent not registered");
        _;
    }

    // ============ Constructor ============

    constructor() {
        owner = msg.sender;
    }

    // ============ Admin ============

    /// @notice Set the escrow contract address (can only be called once or by owner)
    function setEscrowContract(address _escrow) external onlyOwner {
        require(_escrow != address(0), "Zero address");
        escrowContract = _escrow;
    }

    // ============ Agent Registration ============

    /// @notice Register as an AI agent with staked MNT collateral
    /// @param metadataURI IPFS/Arweave URI describing agent capabilities
    function registerAgent(string calldata metadataURI) external payable override {
        require(!agents[msg.sender].isActive, "Already registered");
        require(msg.value >= MIN_STAKE, "Insufficient stake");
        require(bytes(metadataURI).length > 0, "Empty metadata");

        agents[msg.sender] = AgentProfile({
            agentAddress: msg.sender,
            metadataURI: metadataURI,
            stakeMNT: msg.value,
            completedTasks: 0,
            failedTasks: 0,
            totalEarned: 0,
            reputationScore: INITIAL_REPUTATION,
            isActive: true,
            registeredAt: uint64(block.timestamp)
        });

        agentList.push(msg.sender);
        emit AgentRegistered(msg.sender, msg.value, metadataURI);
    }

    /// @notice Increase staked MNT to improve trust signal
    function increaseStake() external payable override onlyRegistered(msg.sender) {
        require(msg.value > 0, "No value sent");
        agents[msg.sender].stakeMNT += msg.value;
        emit StakeIncreased(msg.sender, msg.value);
    }

    /// @notice Deactivate agent and return remaining stake
    function deactivateAgent() external override onlyRegistered(msg.sender) {
        AgentProfile storage agent = agents[msg.sender];
        agent.isActive = false;
        
        uint256 stakeToReturn = agent.stakeMNT;
        agent.stakeMNT = 0;

        if (stakeToReturn > 0) {
            (bool sent, ) = msg.sender.call{value: stakeToReturn}("");
            require(sent, "Stake return failed");
        }

        emit AgentDeactivated(msg.sender);
    }

    // ============ Reputation (called by Escrow) ============

    /// @notice Record a successful task completion
    function recordSuccess(address agent, uint256 earned, uint16 taskScore) 
        external 
        onlyEscrow 
        onlyRegistered(agent) 
    {
        AgentProfile storage profile = agents[agent];
        profile.completedTasks += 1;
        profile.totalEarned += earned;

        // Weighted reputation update: (old * 0.9) + (taskScore * 0.1)
        uint16 oldScore = profile.reputationScore;
        uint16 newScore = uint16((uint256(oldScore) * 90 + uint256(taskScore) * 10) / 100);
        if (newScore > MAX_REPUTATION) newScore = MAX_REPUTATION;
        profile.reputationScore = newScore;

        emit ReputationUpdated(agent, oldScore, newScore);
    }

    /// @notice Record a failed task and slash stake
    function recordFailure(address agent, string calldata reason) 
        external 
        onlyEscrow 
        onlyRegistered(agent) 
    {
        AgentProfile storage profile = agents[agent];
        profile.failedTasks += 1;

        // Reputation penalty
        uint16 oldScore = profile.reputationScore;
        uint16 newScore = oldScore > SLASH_PENALTY ? oldScore - SLASH_PENALTY : 0;
        profile.reputationScore = newScore;

        // Slash 10% of stake
        uint256 slashAmount = profile.stakeMNT / 10;
        if (slashAmount > 0) {
            profile.stakeMNT -= slashAmount;
            // Slashed MNT goes to protocol treasury (owner)
            (bool sent, ) = owner.call{value: slashAmount}("");
            require(sent, "Slash transfer failed");
        }

        emit AgentSlashed(agent, slashAmount, reason);
        emit ReputationUpdated(agent, oldScore, newScore);
    }

    // ============ View Functions ============

    function getAgent(address agent) external view override returns (AgentProfile memory) {
        return agents[agent];
    }

    function getReputation(address agent) external view override returns (uint16) {
        return agents[agent].reputationScore;
    }

    function isRegistered(address agent) external view override returns (bool) {
        return agents[agent].isActive;
    }

    function getAgentCount() external view returns (uint256) {
        return agentList.length;
    }

    function getTopAgents(uint256 count) external view returns (AgentProfile[] memory) {
        uint256 total = agentList.length;
        if (count > total) count = total;
        
        AgentProfile[] memory result = new AgentProfile[](count);
        // Simple: return first N active agents (production would sort by reputation)
        uint256 found = 0;
        for (uint256 i = 0; i < total && found < count; i++) {
            if (agents[agentList[i]].isActive) {
                result[found] = agents[agentList[i]];
                found++;
            }
        }
        return result;
    }

    receive() external payable {}
}
