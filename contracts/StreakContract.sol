// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract StreakContract is Ownable, ReentrancyGuard {

    struct UserStreak {
        uint256 currentStreak;
        uint256 lastClaimDay;
        uint256 totalEarned;
    }

    mapping(address => UserStreak) public streaks;
    mapping(address => uint256)    public tokenBalance;
    uint256 public totalTokensDistributed;

    event StreakClaimed(address indexed user, uint256 streak, uint256 tokensEarned, uint256 day);
    event StreakReset(address indexed user, uint256 oldStreak);
    event TokensGranted(address indexed user, uint256 amount);

    uint256 private constant DAY = 1 days;
    uint256 private constant MAX_DAILY_REWARD = 25;

    constructor() Ownable(msg.sender) {}

    function claimStreak() external nonReentrant {
        UserStreak storage user = streaks[msg.sender];
        uint256 today = block.timestamp / DAY;
        require(user.lastClaimDay < today, "Already claimed today");
        if (user.lastClaimDay > 0 && today > user.lastClaimDay + 1) {
            emit StreakReset(msg.sender, user.currentStreak);
            user.currentStreak = 0;
        }
        user.currentStreak += 1;
        user.lastClaimDay = today;
        uint256 reward = _streakReward(user.currentStreak);
        user.totalEarned += reward;
        tokenBalance[msg.sender] += reward;
        totalTokensDistributed += reward;
        emit StreakClaimed(msg.sender, user.currentStreak, reward, today);
    }

    function deductTokens(address user, uint256 amount) external onlyOwner {
        require(tokenBalance[user] >= amount, "Insufficient tokens");
        tokenBalance[user] -= amount;
    }

    function addTokens(address user, uint256 amount) external onlyOwner {
        tokenBalance[user] += amount;
    }

    function grantTokens(address user, uint256 amount) external onlyOwner {
        tokenBalance[user] += amount;
        totalTokensDistributed += amount;
        emit TokensGranted(user, amount);
    }

    function getUserInfo(address user) external view returns (
        uint256 streak,
        uint256 balance,
        uint256 lastClaim,
        bool canClaimToday
    ) {
        UserStreak memory s = streaks[user];
        uint256 today = block.timestamp / DAY;
        return (s.currentStreak, tokenBalance[user], s.lastClaimDay, s.lastClaimDay < today);
    }

    function _streakReward(uint256 streak) internal pure returns (uint256) {
        if (streak >= 7) return MAX_DAILY_REWARD;
        if (streak == 6) return 20;
        if (streak == 5) return 18;
        if (streak == 4) return 16;
        if (streak == 3) return 14;
        if (streak == 2) return 12;
        return 10;
    }
}