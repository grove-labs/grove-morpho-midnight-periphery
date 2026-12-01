// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IMidnightController } from "../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, CollateralParams, Market } from "../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../src/midnight/MidnightIdLib.sol";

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

/// @notice The strategy conformance rules every maker callback must pass before it is onboarded.
///         The stand-in controller and the proxy are separate addresses, buys are funded from
///         the proxy, and sells pay the strategy, which the controller sweeps to the proxy. Each
///         strategy names the exact errors its guards revert with, and lists any extra tokens and
///         spenders it touches so the residual checks cover them. The caller and party guards must
///         also hold on dust callbacks.
/// @dev    Strategies that source liquidity through host venues supply a stand-in controller that
///         also serves those venues, and count the proxy's position there as proxy assets.
abstract contract StrategyConformanceBase is Test {

    uint256 internal constant MAX_ASSETS = 1e30;

    address internal midnight = makeAddr("midnight");
    address internal proxy    = makeAddr("proxy");

    ReentrantToken        internal loanToken;
    ConformanceController internal controller;

    address internal strategy;

    function _deployStrategy(address midnight_, address proxy_, address controller_)
        internal virtual returns (address);

    function _notMidnightError() internal view virtual returns (bytes memory);

    function _buyerNotProxyError() internal view virtual returns (bytes memory);

    function _sellerNotProxyError() internal view virtual returns (bytes memory);

    function _receiverNotStrategyError() internal view virtual returns (bytes memory);

    function _deployController() internal virtual returns (ConformanceController) {
        return new ConformanceController(IERC20(address(loanToken)), proxy);
    }

    function _proxyAssets() internal view virtual returns (uint256) {
        return loanToken.balanceOf(proxy);
    }

    function _tokens() internal view virtual returns (address[] memory tokens) {
        tokens = new address[](1);
        tokens[0] = address(loanToken);
    }

    function _spenders() internal view virtual returns (address[] memory spenders) {
        spenders = new address[](3);
        spenders[0] = midnight;
        spenders[1] = address(controller);
        spenders[2] = proxy;
    }

    function setUp() public virtual {
        loanToken  = new ReentrantToken();
        controller = _deployController();

        strategy = _deployStrategy(midnight, proxy, address(controller));

        loanToken.mint(proxy, MAX_ASSETS);

        vm.prank(proxy);
        loanToken.approve(address(controller), type(uint256).max);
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
        return MidnightIdLib.toId(_market());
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

    function _expectFundFills(uint64 count) internal {
        vm.expectCall(
            address(controller),
            abi.encodeWithSelector(IMidnightController.midnight_fundFill.selector),
            count
        );
    }

    function _expectExactlyOneFundFill(bool buy, uint256 assets, uint256 units, uint256 fee)
        internal
    {
        _expectFundFills(1);

        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill, (_marketId(), buy, assets, units, fee)
            ),
            1
        );
    }

    function _assertNothingLeft() internal view {
        address[] memory tokens   = _tokens();
        address[] memory spenders = _spenders();

        for (uint256 i; i < tokens.length; ++i) {
            assertEq(IERC20(tokens[i]).balanceOf(strategy), 0, "residual balance");

            for (uint256 j; j < spenders.length; ++j) {
                assertEq(IERC20(tokens[i]).allowance(strategy, spenders[j]), 0, "residual allowance");
            }
        }
    }

    // Midnight settles a buy by pulling `assets` from the payer, which is the strategy.
    function _settleBuy(uint256 assets) internal {
        vm.prank(midnight);
        loanToken.transferFrom(strategy, midnight, assets);
    }

    // Midnight pays a sell's proceeds to the receiver, the strategy, before calling back.
    function _paySell(uint256 assets) internal {
        loanToken.mint(strategy, assets);
    }

    /**********************************************************************************************/
    /*** Caller and parties                                                                     ***/
    /**********************************************************************************************/

    function _buyAssets(bool dust) internal pure returns (uint256) {
        return dust ? 0 : 1;
    }

    function _sellUnits(bool dust) internal pure returns (uint256) {
        return dust ? 0 : 1;
    }

    function testFuzz_conf_onlyMidnightCallsOnBuy(address caller, bool dust) external {
        vm.assume(caller != midnight);

        _expectFundFills(0);
        vm.expectRevert(_notMidnightError());
        vm.prank(caller);
        _onBuy(_buyAssets(dust), 1, 0, proxy, "");
    }

    function testFuzz_conf_onlyMidnightCallsOnSell(address caller, bool dust) external {
        vm.assume(caller != midnight);

        _expectFundFills(0);
        vm.expectRevert(_notMidnightError());
        vm.prank(caller);
        _onSell(_sellUnits(dust), _sellUnits(dust), 0, proxy, strategy, "");
    }

    function testFuzz_conf_buyerMustBeTheProxy(address buyer, bool dust) external {
        vm.assume(buyer != proxy);

        _expectFundFills(0);
        vm.expectRevert(_buyerNotProxyError());
        vm.prank(midnight);
        _onBuy(_buyAssets(dust), 1, 0, buyer, "");
    }

    function testFuzz_conf_sellerMustBeTheProxy(address seller, bool dust) external {
        vm.assume(seller != proxy);

        _expectFundFills(0);
        vm.expectRevert(_sellerNotProxyError());
        vm.prank(midnight);
        _onSell(_sellUnits(dust), _sellUnits(dust), 0, seller, strategy, "");
    }

    function testFuzz_conf_receiverMustBeTheStrategy(address receiver, bool dust) external {
        vm.assume(receiver != strategy);

        _expectFundFills(0);
        vm.expectRevert(_receiverNotStrategyError());
        vm.prank(midnight);
        _onSell(_sellUnits(dust), _sellUnits(dust), 0, proxy, receiver, "");
    }

    function _assertBuyerCannotBeTheController(bool dust) internal {
        _expectFundFills(0);
        vm.expectRevert(_buyerNotProxyError());
        vm.prank(midnight);
        _onBuy(_buyAssets(dust), 1, 0, address(controller), "");
    }

    function _assertSellerCannotBeTheController(bool dust) internal {
        _expectFundFills(0);
        vm.expectRevert(_sellerNotProxyError());
        vm.prank(midnight);
        _onSell(_sellUnits(dust), _sellUnits(dust), 0, address(controller), strategy, "");
    }

    function _assertReceiverCannotBeTheController(bool dust) internal {
        _expectFundFills(0);
        vm.expectRevert(_receiverNotStrategyError());
        vm.prank(midnight);
        _onSell(_sellUnits(dust), _sellUnits(dust), 0, proxy, address(controller), "");
    }

    function test_conf_buyerCannotBeTheController() external {
        _assertBuyerCannotBeTheController(false);
    }

    function test_conf_buyerCannotBeTheControllerOnDust() external {
        _assertBuyerCannotBeTheController(true);
    }

    function test_conf_sellerCannotBeTheController() external {
        _assertSellerCannotBeTheController(false);
    }

    function test_conf_sellerCannotBeTheControllerOnDust() external {
        _assertSellerCannotBeTheController(true);
    }

    function test_conf_receiverCannotBeTheController() external {
        _assertReceiverCannotBeTheController(false);
    }

    function test_conf_receiverCannotBeTheControllerOnDust() external {
        _assertReceiverCannotBeTheController(true);
    }

    /**********************************************************************************************/
    /*** Fills                                                                                  ***/
    /**********************************************************************************************/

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

        _expectExactlyOneFundFill(true, assets, units, fee);

        vm.prank(midnight);
        assertEq(_onBuy(assets, units, fee, proxy, data), CALLBACK_SUCCESS);

        _settleBuy(assets);

        assertEq(_proxyAssets(),                MAX_ASSETS - assets);
        assertEq(loanToken.balanceOf(midnight), assets);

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

        _paySell(assets);

        _expectExactlyOneFundFill(false, assets, units, fee);

        vm.prank(midnight);
        assertEq(_onSell(assets, units, fee, proxy, strategy, data), CALLBACK_SUCCESS);

        assertEq(_proxyAssets(), MAX_ASSETS + assets);

        _assertNothingLeft();
    }

    function test_conf_minimalBuyIsFunded() external {
        _expectExactlyOneFundFill(true, 1, 1, 0);

        vm.prank(midnight);
        assertEq(_onBuy(1, 1, 0, proxy, ""), CALLBACK_SUCCESS);

        _settleBuy(1);

        assertEq(_proxyAssets(), MAX_ASSETS - 1);

        _assertNothingLeft();
    }

    function test_conf_minimalSellIsReported() external {
        _paySell(1);

        _expectExactlyOneFundFill(false, 1, 1, 0);

        vm.prank(midnight);
        assertEq(_onSell(1, 1, 0, proxy, strategy, ""), CALLBACK_SUCCESS);

        assertEq(_proxyAssets(), MAX_ASSETS + 1);

        _assertNothingLeft();
    }

    // Midnight has already taken the proxy's units when `onSell` runs, so a sell whose assets round
    // to zero must reach the host and revert there rather than succeed unmetered.
    function testFuzz_conf_zeroAssetSellRevertsInTheHost(
        uint256        units,
        uint256        fee,
        bytes   memory data
    )
        external
    {
        units = bound(units, 1, type(uint128).max);

        _expectExactlyOneFundFill(false, 0, units, fee);

        vm.expectRevert(bytes("ConformanceController/zero-assets"));
        vm.prank(midnight);
        _onSell(0, units, fee, proxy, strategy, data);
    }

    /**********************************************************************************************/
    /*** Dust                                                                                   ***/
    /**********************************************************************************************/

    // A buy that rounds to zero assets, including a zero-unit take, still calls back.
    function testFuzz_conf_dustBuyRevertsInTheHost(
        uint256        units,
        uint256        fee,
        bytes   memory data
    )
        external
    {
        units = bound(units, 0, type(uint128).max);

        _expectExactlyOneFundFill(true, 0, units, fee);

        vm.expectRevert(bytes("ConformanceController/zero-assets"));
        vm.prank(midnight);
        _onBuy(0, units, fee, proxy, data);
    }

    function testFuzz_conf_zeroUnitSellRevertsInTheHost(uint256 fee, bytes memory data)
        external
    {
        _expectExactlyOneFundFill(false, 0, 0, fee);

        vm.expectRevert(bytes("ConformanceController/zero-assets"));
        vm.prank(midnight);
        _onSell(0, 0, fee, proxy, strategy, data);
    }

}
