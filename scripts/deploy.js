const hre = require("hardhat");

async function main() {
  const [deployer] = await hre.ethers.getSigners();
  console.log("Deploying with:", deployer.address);
  console.log("Balance:", hre.ethers.formatEther(await hre.ethers.provider.getBalance(deployer.address)), "MNT");

  // 1. Deploy AgentRegistry
  const Registry = await hre.ethers.getContractFactory("AgentRegistry");
  const registry = await Registry.deploy();
  await registry.waitForDeployment();
  const registryAddr = await registry.getAddress();
  console.log("AgentRegistry deployed:", registryAddr);

  // 2. Deploy AgentEscrow (oracle = deployer for now)
  const Escrow = await hre.ethers.getContractFactory("AgentEscrow");
  const escrow = await Escrow.deploy(registryAddr, deployer.address);
  await escrow.waitForDeployment();
  const escrowAddr = await escrow.getAddress();
  console.log("AgentEscrow deployed:", escrowAddr);

  // 3. Link registry to escrow
  const tx = await registry.setEscrowContract(escrowAddr);
  await tx.wait();
  console.log("Registry linked to Escrow");

  console.log("\n=== Deployment Summary ===");
  console.log("Network:        ", hre.network.name);
  console.log("AgentRegistry:  ", registryAddr);
  console.log("AgentEscrow:    ", escrowAddr);
  console.log("Oracle:         ", deployer.address);
  console.log("========================\n");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
