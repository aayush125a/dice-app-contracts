import { ethers } from "hardhat";

async function main() {
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with:", deployer.address);

  // 1. Deploy StreakContract
  console.log("\n1. Deploying StreakContract...");
  const Streak = await ethers.getContractFactory("StreakContract");
  const streak = await Streak.deploy();
  await streak.waitForDeployment();
  const streakAddr = await streak.getAddress();
  console.log("StreakContract deployed:", streakAddr);

  // 2. Deploy GameContract
  console.log("\n2. Deploying GameContract...");
  const Game = await ethers.getContractFactory("GameContract");
  const game = await Game.deploy(streakAddr);
  await game.waitForDeployment();
  const gameAddr = await game.getAddress();
  console.log("GameContract deployed:", gameAddr);

  // 3. Transfer StreakContract ownership to GameContract
  console.log("\n3. Wiring contracts...");
  const tx = await streak.transferOwnership(gameAddr);
  await tx.wait();
  console.log("Done! StreakContract owned by GameContract");

  console.log("\n─────────────────────────────────");
  console.log("SAVE THESE ADDRESSES:");
  console.log("STREAK:", streakAddr);
  console.log("GAME:  ", gameAddr);
  console.log("─────────────────────────────────");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});