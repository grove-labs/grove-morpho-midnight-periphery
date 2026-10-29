// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, CollateralParams, Market } from "../../src/interfaces/MidnightTypes.sol";

import { MidnightMath } from "../../src/libraries/MidnightMath.sol";

import { ReentrantToken } from "../mocks/ReentrantToken.sol";

import { ConformanceController } from "./ConformanceController.sol";

interface IStrategyCallbacks {

    function onBuy(
        bytes32        marketId,
        Market  memory market,
        uint256        buyerAssets,
        uint256        units,
        uint256        pendingFeeIncrease,
        address        buyer,
        bytes   memory data
    ) external returns (bytes32);

    function onSell(
        bytes32        marketId,
        Market  memory market,
        uint256        sellerAssets,
        uint256        units,
        uint256        pendingFeeDecrease,
        address        seller,
        address        receiver,
        bytes   memory data
    ) external returns (bytes32);

}

// The strategy conformance rules every maker callback must pass before it is onboarded.
abstract contract StrategyConformanceBase is Test {

    uint256 internal constant MAX_ASSETS = 1e30;

    address internal midnight = makeAddr("midnight");

    ReentrantToken        internal loanToken;
    ConformanceController internal controller;

    address internal proxy;
    address internal strategy;

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal virtual returns (address);

    function setUp() public virtual {
        loanToken  = new ReentrantToken();
        controller = new ConformanceController(IERC20(address(loanToken)));

        proxy    = address(controller);
        strategy = _deployStrategy(midnight, proxy, address(controller));

        loanToken.mint(address(controller), MAX_ASSETS);
    }

    function _market() internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : midnight,
            loanToken        : address(loanToken),
            collateralParams : new CollateralParams[](0),
            maturity         : block.timestamp + 180 days,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightMath.toId(_market());
    }

    function _onBuy(uint256 assets, uint256 units, uint256 fee, address buyer, bytes memory data)
        internal returns (bytes32)
    {
        return IStrategyCallbacks(strategy).onBuy(
            _marketId(), _market(), assets, units, fee, buyer, data
        );
    }

    function _onSell(
        uint256        assets,
        uint256        units,
        uint256        fee,
        address        seller,
        address        receiver,
        bytes   memory data
    )
        internal returns (bytes32)
    {
        return IStrategyCallbacks(strategy).onSell(
            _marketId(), _market(), assets, units, fee, seller, receiver, data
        );
    }

    function _expectFundFill(bool buy, uint256 assets, uint256 units, uint256 fee) internal {
        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill, (_marketId(), buy, assets, units, fee)
            ),
            1
        );
    }

    function _assertNothingLeft() internal view {
        assertEq(loanToken.balanceOf(strategy),          0, "residual balance");
        assertEq(loanToken.allowance(strategy, midnight), 0, "residual allowance");
    }

    function testFuzz_conf_onlyMidnightCallsOnBuy(address caller) external {
        vm.assume(caller != midnight);

        vm.expectRevert();
        vm.prank(caller);
        _onBuy(1, 1, 0, proxy, "");
    }

    function testFuzz_conf_onlyMidnightCallsOnSell(address caller) external {
        vm.assume(caller != midnight);

        vm.expectRevert();
        vm.prank(caller);
        _onSell(1, 1, 0, proxy, proxy, "");
    }

    function testFuzz_conf_buyerMustBeTheProxy(address buyer) external {
        vm.assume(buyer != proxy);

        vm.expectRevert();
        vm.prank(midnight);
        _onBuy(1, 1, 0, buyer, "");
    }

    function testFuzz_conf_sellerMustBeTheProxy(address seller) external {
        vm.assume(seller != proxy);

        vm.expectRevert();
        vm.prank(midnight);
        _onSell(1, 1, 0, seller, proxy, "");
    }

    function testFuzz_conf_receiverMustBeTheProxy(address receiver) external {
        vm.assume(receiver != proxy);

        vm.expectRevert();
        vm.prank(midnight);
        _onSell(1, 1, 0, proxy, receiver, "");
    }

    function testFuzz_conf_buyFundsExactlyMidnightsFill(
        uint256        assets,
        uint256        units,
        uint256        fee,
        bytes   memory data
    )
        external
    {
        assets = bound(assets, 1, MAX_ASSETS);
        units  = bound(units,  1, type(uint128).max);

        _expectFundFill(true, assets, units, fee);

        vm.prank(midnight);
        assertEq(_onBuy(assets, units, fee, proxy, data), CALLBACK_SUCCESS);

        vm.prank(midnight);
        loanToken.transferFrom(strategy, midnight, assets);

        _assertNothingLeft();
    }

    function testFuzz_conf_sellFundsExactlyMidnightsFill(
        uint256        assets,
        uint256        units,
        uint256        fee,
        bytes   memory data
    )
        external
    {
        assets = bound(assets, 1, MAX_ASSETS);
        units  = bound(units,  1, type(uint128).max);

        _expectFundFill(false, assets, units, fee);

        vm.prank(midnight);
        assertEq(_onSell(assets, units, fee, proxy, proxy, data), CALLBACK_SUCCESS);

        _assertNothingLeft();
    }

}
