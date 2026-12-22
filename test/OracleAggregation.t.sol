// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {Test} from "lib/forge-std/src/Test.sol";
import {ERC20Mock} from "lib/openzeppelin-contracts/contracts/mocks/token/ERC20Mock.sol";
import {Oracle} from "../src/Oracle.sol";

contract OracleAggregationTest is Test {
    ERC20Mock private token;
    Oracle private feed;

    function _stake(address reporter, uint256 amount) private {
        token.mint(reporter, amount);
        vm.startPrank(reporter);
        token.approve(address(feed), amount);
        feed.depositTokens(amount);
        vm.stopPrank();
    }

    function testWeightedReportsAndReplacement() public {
        token = new ERC20Mock();
        feed = new Oracle({
            owner_: address(this),
            name_: "Demo",
            description_: "DEMO/USD",
            weightToken_: address(token),
            halfLifeSeconds_: 1 minutes,
            q_: 0,
            depositLockingPeriod_: 0,
            withdrawalLockingPeriod_: 0,
            rewardBps_: 0,
            gamma_: 1 minutes,
            defaultSampleSize_: 2
        });
        address alice = makeAddr("alice");
        address bob = makeAddr("bob");
        _stake(alice, 2e18);
        _stake(bob, 1e18);

        vm.prank(alice);
        feed.submitValue(100e18);
        assertEq(feed.readValue(), 100e18);

        skip(1 minutes);
        vm.prank(bob);
        feed.submitValue(130e18);
        assertEq(feed.readLatestValue(), 130e18);
        assertEq(feed.readValue(), 115e18);
        assertEq(feed.getHistoryLength(), 1);

        skip(1 minutes);
        vm.prank(alice);
        feed.submitValue(120e18);
        assertEq(feed.readValue(), 122e18); // (120 * 2 + 130 * 0.5) / 2.5
        assertEq(feed.getPriceHistoryLength(), 3);
        assertEq(feed.getHistoryLength(), 2);
        (uint256 low, uint256 high) = feed.readValueInterval();
        assertEq(low, 100e18);
        assertEq(high, 122e18);
    }
}
