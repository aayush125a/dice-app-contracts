// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "./StreakContract.sol";

contract GameContract is Ownable, ReentrancyGuard, Pausable {

    enum GameMode { CLASSIC, RISK, JACKPOT_2, JACKPOT_3 }

    struct Bet {
        address player;
        uint256 amount;
        GameMode mode;
        uint8[]  picks;
        uint256  timestamp;
        bool     settled;
    }

    struct PoolState {
        uint256 mainPool;
        uint256 jackpotPool;
        uint256 treasury;
    }

    uint256 public constant MAX_BET     = 100;
    uint256 public constant MAX_WIN_CAP = 1000;

    uint256 private constant MULT_1   = 576;
    uint256 private constant MULT_2   = 288;
    uint256 private constant MULT_3   = 192;
    uint256 private constant MULT_4   = 144;
    uint256 private constant MULT_JP2 = 3500;
    uint256 private constant MULT_JP3 = 20000;

    uint256 private constant TREASURY_CUT  = 70;
    uint256 private constant MAIN_POOL_CUT = 20;
    uint256 private constant JACKPOT_CUT   = 10;

    StreakContract public streakContract;
    PoolState      public pools;

    mapping(uint256 => Bet) public bets;
    uint256 public betCounter;

    mapping(address => uint256) public totalWinnings;
    mapping(address => uint256) public totalLosses;
    mapping(address => uint256) public totalBets;

    event BetPlaced(uint256 indexed betId, address indexed player, GameMode mode, uint256 amount);
    event BetSettled(uint256 indexed betId, address indexed player, bool won, uint256 payout, uint8 roll);
    event JackpotWon(address indexed player, uint256 payout, GameMode mode);
    event JackpotUnavailable(address player, uint256 poolBalance, uint256 required);

    constructor(address _streakContract) Ownable(msg.sender) {
        streakContract = StreakContract(_streakContract);
    }

    function placeBet(
        GameMode mode,
        uint8[] calldata picks,
        uint256 amount
    ) external nonReentrant whenNotPaused {
        require(amount > 0 && amount <= MAX_BET, "Bet out of range");
        _validatePicks(mode, picks);

        if (mode == GameMode.JACKPOT_2 || mode == GameMode.JACKPOT_3) {
            uint256 maxPayout = _maxPayout(mode, amount);
            if (pools.jackpotPool < maxPayout) {
                emit JackpotUnavailable(msg.sender, pools.jackpotPool, maxPayout);
                revert("Jackpot pool charging, try later");
            }
        } else {
            require(pools.mainPool >= _maxPayout(mode, amount), "Main pool too low");
        }

        streakContract.deductTokens(msg.sender, amount);

        uint256 betId = betCounter++;
        Bet storage bet = bets[betId];
        bet.player    = msg.sender;
        bet.amount    = amount;
        bet.mode      = mode;
        bet.picks     = picks;
        bet.timestamp = block.timestamp;
        totalBets[msg.sender]++;

        emit BetPlaced(betId, msg.sender, mode, amount);
        _settleBet(betId);
    }

    function _settleBet(uint256 betId) internal {
        Bet storage bet = bets[betId];
        require(!bet.settled, "Already settled");
        bet.settled = true;

        GameMode mode   = bet.mode;
        uint256  amount = bet.amount;
        address  player = bet.player;
        bool     won;
        uint256  payout;
        uint8    roll;

        if (mode == GameMode.JACKPOT_2) {
            uint8 r1 = _roll(betId, 0);
            uint8 r2 = _roll(betId, 1);
            roll = r1;
            won  = (r1 == bet.picks[0] && r2 == bet.picks[0]);
            if (won) {
                payout = _calcPayout(amount, MULT_JP2);
                pools.jackpotPool -= payout;
                emit JackpotWon(player, payout, mode);
            }
        } else if (mode == GameMode.JACKPOT_3) {
            uint8 r1 = _roll(betId, 0);
            uint8 r2 = _roll(betId, 1);
            uint8 r3 = _roll(betId, 2);
            roll = r1;
            won  = (r1 == bet.picks[0] && r2 == bet.picks[0] && r3 == bet.picks[0]);
            if (won) {
                payout = _calcPayout(amount, MULT_JP3);
                pools.jackpotPool -= payout;
                emit JackpotWon(player, payout, mode);
            }
        } else {
            roll = _roll(betId, 0);
            won  = _pickContains(bet.picks, roll);
            if (won) {
                uint256 mult = _multiplierForPicks(uint8(bet.picks.length));
                payout = _calcPayout(amount, mult);
                payout = payout > MAX_WIN_CAP ? MAX_WIN_CAP : payout;
                require(pools.mainPool >= payout, "Main pool insufficient");
                pools.mainPool -= payout;
            }
        }

        if (won) {
            streakContract.addTokens(player, payout);
            totalWinnings[player] += payout;
        } else {
            pools.treasury    += (amount * TREASURY_CUT)  / 100;
            pools.mainPool    += (amount * MAIN_POOL_CUT) / 100;
            pools.jackpotPool += (amount * JACKPOT_CUT)   / 100;
            totalLosses[player] += amount;
        }

        emit BetSettled(betId, player, won, payout, roll);
    }

    function _roll(uint256 betId, uint8 rollIndex) internal view returns (uint8) {
        uint256 seed = uint256(keccak256(abi.encodePacked(
            block.prevrandao, block.timestamp, msg.sender, betId, rollIndex
        )));
        return uint8((seed % 6) + 1);
    }

    function _validatePicks(GameMode mode, uint8[] calldata picks) internal pure {
        if (mode == GameMode.CLASSIC) {
            require(picks.length == 1, "Classic: pick exactly 1");
        } else if (mode == GameMode.RISK) {
            require(picks.length >= 1 && picks.length <= 4, "Risk: 1-4 picks");
        } else {
            require(picks.length == 1, "Jackpot: pick exactly 1");
        }
        for (uint8 i = 0; i < picks.length; i++) {
            require(picks[i] >= 1 && picks[i] <= 6, "Pick must be 1-6");
            for (uint8 j = i + 1; j < picks.length; j++) {
                require(picks[i] != picks[j], "Duplicate picks");
            }
        }
    }

    function _multiplierForPicks(uint8 count) internal pure returns (uint256) {
        if (count == 1) return MULT_1;
        if (count == 2) return MULT_2;
        if (count == 3) return MULT_3;
        return MULT_4;
    }

    function _calcPayout(uint256 amount, uint256 multBP) internal pure returns (uint256) {
        return (amount * multBP) / 100;
    }

    function _maxPayout(GameMode mode, uint256 amount) internal pure returns (uint256) {
        if (mode == GameMode.JACKPOT_3) return _calcPayout(amount, MULT_JP3);
        if (mode == GameMode.JACKPOT_2) return _calcPayout(amount, MULT_JP2);
        return _calcPayout(amount, MULT_1);
    }

    function _pickContains(uint8[] storage picks, uint8 roll) internal view returns (bool) {
        for (uint8 i = 0; i < picks.length; i++) {
            if (picks[i] == roll) return true;
        }
        return false;
    }

    function seedMainPool(uint256 amount) external onlyOwner {
        pools.mainPool += amount;
    }

    function seedJackpotPool(uint256 amount) external onlyOwner {
        pools.jackpotPool += amount;
    }

    function withdrawTreasury() external onlyOwner nonReentrant {
        uint256 amount = pools.treasury;
        require(amount > 0, "Nothing to withdraw");
        pools.treasury = 0;
    }

    function pause()   external onlyOwner { _pause(); }
    function unpause() external onlyOwner { _unpause(); }

    function getPoolState() external view returns (PoolState memory) { return pools; }

    function getPlayerStats(address player) external view returns (
        uint256 wins, uint256 losses, uint256 betsPlaced
    ) {
        return (totalWinnings[player], totalLosses[player], totalBets[player]);
    }

    function jackpotAvailable(GameMode mode, uint256 betAmount) external view returns (bool) {
        if (mode != GameMode.JACKPOT_2 && mode != GameMode.JACKPOT_3) return false;
        return pools.jackpotPool >= _maxPayout(mode, betAmount);
    }
}