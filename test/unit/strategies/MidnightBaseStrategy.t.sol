// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { ERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

import { CollateralParams, Market } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightBaseStrategy } from "../../../src/strategies/MidnightBaseStrategy.sol";

import {
    MidnightBaseStrategyDefaultHarness,
    MidnightBaseStrategyHarness
} from "../../mocks/MidnightBaseStrategyHarness.sol";

contract BaseStrategyTestToken is ERC20 {

    constructor() ERC20("Test", "TEST") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

}

contract MidnightBaseStrategyTest is Test {

    event Rescued(address indexed token, uint256 amount);

    bytes32 internal constant CALLBACK_SUCCESS = keccak256("morpho.midnight.callbackSuccess");

    uint256 internal constant AMOUNT = 1_000e6;

    address internal midnight = makeAddr("midnight");
    address internal proxy    = makeAddr("proxy");
    address internal attacker = makeAddr("attacker");

    BaseStrategyTestToken              internal token;
    MidnightBaseStrategyHarness        internal strategy;
    MidnightBaseStrategyDefaultHarness internal defaultStrategy;

    function setUp() public {
        token           = new BaseStrategyTestToken();
        strategy        = new MidnightBaseStrategyHarness(midnight, proxy);
        defaultStrategy = new MidnightBaseStrategyDefaultHarness(midnight, proxy);
    }

    function _market() internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : midnight,
            loanToken        : address(token),
            collateralParams : new CollateralParams[](0),
            maturity         : block.timestamp + 180 days,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _onBuy(MidnightBaseStrategy target, address buyer) internal returns (bytes32) {
        return target.onBuy(bytes32(uint256(1)), _market(), AMOUNT, AMOUNT, 0, buyer, "");
    }

    function _onSell(MidnightBaseStrategy target, address seller, address receiver) internal returns (bytes32) {
        return target.onSell(bytes32(uint256(1)), _market(), AMOUNT, AMOUNT, 0, seller, receiver, "");
    }

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    function test_constructor_zeroMidnight() public {
        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        new MidnightBaseStrategyHarness(address(0), proxy);
    }

    function test_constructor_zeroProxy() public {
        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        new MidnightBaseStrategyHarness(midnight, address(0));
    }

    function test_constructor() public {
        MidnightBaseStrategyHarness strategy_ = new MidnightBaseStrategyHarness(midnight, proxy);

        assertEq(strategy_.midnight(),         midnight);
        assertEq(strategy_.proxy(),            proxy);
        assertEq(strategy_.CALLBACK_SUCCESS(), CALLBACK_SUCCESS);
    }

    /**********************************************************************************************/
    /*** onBuy                                                                                  ***/
    /**********************************************************************************************/

    function testFuzz_onBuy_notMidnight(address caller) public {
        vm.assume(caller != midnight);

        vm.prank(caller);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        _onBuy(strategy, proxy);
    }

    function testFuzz_onBuy_buyerNotProxy(address buyer) public {
        vm.assume(buyer != proxy);

        vm.prank(midnight);
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        _onBuy(strategy, buyer);
    }

    function test_onBuy_defaultNotSupported() public {
        vm.prank(midnight);
        vm.expectRevert(MidnightBaseStrategy.NotSupported.selector);
        _onBuy(strategy, proxy);
    }

    /**********************************************************************************************/
    /*** onSell                                                                                 ***/
    /**********************************************************************************************/

    function testFuzz_onSell_notMidnight(address caller) public {
        vm.assume(caller != midnight);

        vm.prank(caller);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        _onSell(strategy, proxy, address(strategy));
    }

    function testFuzz_onSell_sellerNotProxy(address seller) public {
        vm.assume(seller != proxy);

        vm.prank(midnight);
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        _onSell(strategy, seller, address(strategy));
    }

    function testFuzz_onSell_receiverNotStrategy(address receiver) public {
        vm.assume(receiver != address(strategy));

        vm.prank(midnight);
        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        _onSell(strategy, proxy, receiver);
    }

    function test_onSell_approvesProxyForFullBalance() public {
        token.mint(address(strategy), AMOUNT);

        vm.prank(address(strategy));
        token.approve(proxy, 1);

        vm.prank(midnight);
        bytes32 result = _onSell(strategy, proxy, address(strategy));

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(token.allowance(address(strategy), proxy), AMOUNT);
        assertEq(token.balanceOf(address(strategy)),        AMOUNT);
    }

    function test_onSell_zeroBalanceApprovesZero() public {
        vm.prank(address(strategy));
        token.approve(proxy, AMOUNT);

        vm.prank(midnight);
        _onSell(strategy, proxy, address(strategy));

        assertEq(token.allowance(address(strategy), proxy), 0);
    }

    function test_onSell_defaultNotSupported() public {
        token.mint(address(defaultStrategy), AMOUNT);

        vm.prank(midnight);
        vm.expectRevert(MidnightBaseStrategy.NotSupported.selector);
        _onSell(defaultStrategy, proxy, address(defaultStrategy));
    }

    /**********************************************************************************************/
    /*** rescue                                                                                 ***/
    /**********************************************************************************************/

    function test_rescue_nothingToRescue() public {
        vm.expectRevert(MidnightBaseStrategy.NothingToRescue.selector);
        strategy.rescue(address(token));
    }

    function test_rescue_sendsBalanceToProxy() public {
        token.mint(address(strategy), AMOUNT);

        vm.expectEmit(address(strategy));
        emit Rescued(address(token), AMOUNT);

        vm.prank(attacker);
        strategy.rescue(address(token));

        assertEq(token.balanceOf(address(strategy)), 0);
        assertEq(token.balanceOf(proxy),             AMOUNT);
        assertEq(token.balanceOf(attacker),          0);
    }

}
