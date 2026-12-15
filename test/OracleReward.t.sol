// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "lib/forge-std/src/Test.sol";
import {ERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {Oracle} from "../src/Oracle.sol";

contract RewardToken is ERC20 {
    constructor() ERC20("Weight", "W") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract OracleRewardTest is Test {
    uint256 constant REWARD_BPS = 100;
    uint256 constant DENOMINATOR = 1e5;

    RewardToken token;
    Oracle oracle;
    address honest = makeAddr("honest");
    address tiny = makeAddr("tiny");

    function setUp() public {
        token = new RewardToken();
        // halfLife 60s, q 50000, both locks 60s, rewardBps 100, gamma 0, sampleSize 5
        oracle = new Oracle(address(this), "Feed", "d", address(token), 60, 50_000, 60, 60, REWARD_BPS, 0, 5);
        vm.deal(address(oracle), 1 ether);
        _stake(honest, 1e18);
        _stake(tiny, 1e6);
        vm.warp(vm.getBlockTimestamp() + 61);
        vm.prank(honest);
        oracle.submitValue(3000e18);
    }

    function _stake(address user, uint256 amount) internal {
        token.mint(user, amount);
        vm.startPrank(user);
        token.approve(address(oracle), amount);
        oracle.depositTokens(amount);
        vm.stopPrank();
    }

    function _pool() internal view returns (uint256) {
        return address(oracle).balance * REWARD_BPS / DENOMINATOR;
    }

    // Once the decayed weight is gone a tiny stake must earn only its share of deposits.
    function test_tinyStakeGetsAlmostNothingOnAQuietFeed() public {
        vm.warp(vm.getBlockTimestamp() + 2 hours);
        uint256 pool = _pool();
        vm.prank(tiny);
        oracle.submitValue(3000e18);
        // tiny holds about 1e-12 of the deposits
        assertLe(tiny.balance, pool * 1e6 / (1e18 + 1e6));
    }

    // Resubmitting every 12 seconds must not let a tiny stake farm the pool.
    function test_tinyStakeCannotFarmByResubmitting() public {
        vm.warp(vm.getBlockTimestamp() + 2 hours);
        uint256 pool = _pool(); // the pool only shrinks, so this bounds every submit
        for (uint256 i; i < 100; ++i) {
            vm.warp(vm.getBlockTimestamp() + 12);
            vm.prank(tiny);
            oracle.submitValue(3000e18);
        }
        // each submit pays at most tiny's share of deposits
        assertLe(tiny.balance, 100 * pool * 1e6 / (1e18 + 1e6));
    }

    // A staker that holds almost all deposits still earns almost the whole pool after a quiet period.
    function test_largeStakeStillEarnsOnAQuietFeed() public {
        vm.warp(vm.getBlockTimestamp() + 2 hours);
        uint256 pool = _pool();
        uint256 before = honest.balance;
        vm.prank(honest);
        oracle.submitValue(3000e18);
        assertGt(honest.balance - before, pool * 999 / 1000);
    }

    // The payout is never more than the submitter's share of deposits, so it never exceeds the pool.
    function testFuzz_rewardIsAtMostDepositShare(uint256 stake, uint256 wait) public {
        stake = bound(stake, 1, 1e24);
        wait = bound(wait, 61, 30 days);
        address user = makeAddr("user");
        _stake(user, stake);
        vm.warp(vm.getBlockTimestamp() + wait);
        uint256 pool = _pool();
        uint256 deposits = oracle.totalDepositedTokens();
        vm.prank(user);
        oracle.submitValue(3000e18);
        assertLe(user.balance, pool * stake / deposits);
    }
}
