// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { ProxyUSDSMintFillStrategy } from "../../../src/strategies/ProxyUSDSMintFillStrategy.sol";

import { MockAllocatorVault } from "../../mocks/MockAllocatorVault.sol";
import { ReentrantToken }     from "../../mocks/ReentrantToken.sol";

import { IMidnightStructs } from "../../utils/IMidnightStructs.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

abstract contract ControllerUSDSStrategyScenarios is ControllerIntegrationBase {

    uint256 internal constant DEBT = 100 * LIMIT;

    MockAllocatorVault internal allocatorVault;

    address internal usdsStrategy;

    /**********************************************************************************************/
    /*** Controller hooks                                                                       ***/
    /**********************************************************************************************/

    function _wireUSDS(address vault_) internal virtual;

    function _deployUSDSStrategy() internal virtual returns (address);

    function _mintKey() internal view virtual returns (bytes32);

    function _burnKey() internal view virtual returns (bytes32);

    function _relayerMint(uint256 amount) internal virtual;

    function _revokeUSDSOperator() internal virtual returns (bytes memory);

    /**********************************************************************************************/
    /*** Setup and helpers                                                                      ***/
    /**********************************************************************************************/

    function setUp() public virtual override {
        super.setUp();

        allocatorVault = new MockAllocatorVault(loanToken, proxy, type(uint256).max);

        allocatorVault.setArt(DEBT);

        _wireUSDS(address(allocatorVault));

        usdsStrategy = _deployUSDSStrategy();

        _onboard(usdsStrategy, LIMIT);

        _setRateLimit(_mintKey(), LIMIT);
        _setRateLimit(_burnKey(), LIMIT);
    }

    function _usdsBuyOffer() internal view returns (Offer memory offer) {
        offer = _buyOffer(BUY_TICK);

        offer.callback = usdsStrategy;
    }

    function _usdsSellOffer() internal view returns (Offer memory offer) {
        offer = _sellOffer(TICK_99);

        offer.callback                = usdsStrategy;
        offer.receiverIfMakerIsSeller = usdsStrategy;
    }

    function _usdsBuy(uint256 units) internal returns (uint256 buyerAssets) {
        ( buyerAssets, ) = _take(_usdsBuyOffer(), units, borrower);
    }

    function _usdsSell(uint256 units) internal returns (uint256 sellerAssets) {
        ( , sellerAssets ) = _take(_usdsSellOffer(), units, lender);
    }

    function _assertUSDSStrategyEmpty() internal view {
        assertEq(loanToken.balanceOf(usdsStrategy),           0, "strategy balance");
        assertEq(loanToken.allowance(usdsStrategy, midnight), 0, "strategy allowance");
        assertEq(loanToken.allowance(usdsStrategy, proxy),    0, "strategy proxy allowance");
        assertEq(loanToken.balanceOf(address(allocatorVault)), 0, "buffer balance");
    }

    /**********************************************************************************************/
    /*** Fills                                                                                  ***/
    /**********************************************************************************************/

    function test_usds_buyMintsTheFill() external {
        uint256 buyerAssets = _usdsBuy(FILL_UNITS);

        assertGt(buyerAssets, 0);

        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(allocatorVault.art(),       DEBT + buyerAssets);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(_limit(_mintKey()), LIMIT - buyerAssets);
        assertEq(_limit(_burnKey()), LIMIT);

        assertEq(_limit(_strategyBuyKey(usdsStrategy)), LIMIT - buyerAssets);
        assertEq(_limit(_buyKey()),                     LIMIT - buyerAssets);

        _assertUSDSStrategyEmpty();
    }

    function test_usds_sellBurnsTheProceedsAndRefillsTheMintKey() external {
        uint256 buyerAssets  = _usdsBuy(2 * FILL_UNITS);
        uint256 sellerAssets = _usdsSell(FILL_UNITS);

        assertGt(sellerAssets, 0);

        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(allocatorVault.art(),       DEBT + buyerAssets - sellerAssets);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(_limit(_burnKey()), LIMIT - sellerAssets);
        assertEq(_limit(_mintKey()), LIMIT - buyerAssets + sellerAssets);

        assertEq(_limit(_strategySellKey(usdsStrategy)), LIMIT - sellerAssets);
        assertEq(_limit(_sellKey()),                     LIMIT - sellerAssets);

        _assertUSDSStrategyEmpty();
    }

    function test_usds_fullRoundTripLeavesOnlyTheSpread() external {
        uint256 buyerAssets  = _usdsBuy(FILL_UNITS);
        uint256 sellerAssets = _usdsSell(FILL_UNITS);

        assertGt(sellerAssets, buyerAssets);

        assertEq(_credit(proxy),             0);
        assertEq(allocatorVault.art(),       DEBT + buyerAssets - sellerAssets);
        assertEq(loanToken.balanceOf(proxy), LIMIT);

        assertEq(_limit(_mintKey()), LIMIT);
        assertEq(_limit(_burnKey()), LIMIT - sellerAssets);

        _assertUSDSStrategyEmpty();
    }

    function test_usds_zeroUnitBuyRevertsInTheController() external {
        _expectTakeRevert(_usdsBuyOffer(), 0, borrower, _err("zero-assets"));

        assertEq(allocatorVault.art(), DEBT);
        assertEq(_limit(_mintKey()),   LIMIT);
    }

    /**********************************************************************************************/
    /*** Shared USDS limits                                                                     ***/
    /**********************************************************************************************/

    function test_usds_mintKeyIsSharedWithTheRelayer() external {
        uint256 expected = _usdsBuy(FILL_UNITS);

        _relayerMint(LIMIT - 2 * expected);

        assertEq(_limit(_mintKey()), expected);

        _usdsBuy(FILL_UNITS);

        assertEq(_limit(_mintKey()), 0);

        _expectTakeRevert(
            _usdsBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/rate-limit-exceeded")
        );
    }

    /**********************************************************************************************/
    /*** Kill switches                                                                          ***/
    /**********************************************************************************************/

    function test_usds_zeroMintKeyStopsBuys() external {
        _usdsBuy(2 * FILL_UNITS);

        _setRateLimit(_mintKey(), 0);

        _expectTakeRevert(_usdsBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/zero-maxAmount"));

        _usdsSell(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_usds_zeroBurnKeyStopsSells() external {
        _usdsBuy(2 * FILL_UNITS);

        _setRateLimit(_burnKey(), 0);

        _expectTakeRevert(_usdsSellOffer(), FILL_UNITS, lender, bytes("RateLimits/zero-maxAmount"));

        _usdsBuy(FILL_UNITS);

        assertEq(_credit(proxy), 3 * FILL_UNITS);
    }

    function test_usds_vaultLineStopsBuys() external {
        uint256 buyerAssets = _usdsBuy(FILL_UNITS);

        allocatorVault.setLine(DEBT + buyerAssets + 1);

        _expectTakeRevert(_usdsBuyOffer(), FILL_UNITS, borrower, bytes("Vat/ceiling-exceeded"));

        assertEq(allocatorVault.art(), DEBT + buyerAssets);
    }

    function test_usds_burnAboveTheVaultDebtStopsSells() external {
        _usdsBuy(2 * FILL_UNITS);

        allocatorVault.setArt(1);

        _expectTakeRevert(
            _usdsSellOffer(), FILL_UNITS, lender, bytes("MockAllocatorVault/wipe-above-art")
        );

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_usds_revokedOperatorStopsFills() external {
        _usdsBuy(2 * FILL_UNITS);

        bytes memory err = _revokeUSDSOperator();

        _expectTakeRevert(_usdsBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_usdsSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_usds_disabledStrategyStopsFillsBeforeAnyMint() external {
        uint256 buyerAssets = _usdsBuy(2 * FILL_UNITS);

        _disableStrategy(usdsStrategy);

        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), usdsStrategy, true)
        );
        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), usdsStrategy, false)
        );

        bytes memory err = abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector);

        _expectTakeRevert(_usdsBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_usdsSellOffer(), FILL_UNITS, lender,   err);

        assertEq(allocatorVault.art(), DEBT + buyerAssets);
        assertEq(_limit(_mintKey()),   LIMIT - buyerAssets);
    }

    function test_usds_marketWithOtherLoanTokenReverts() external {
        ReentrantToken other = new ReentrantToken();

        Market memory market = _market();

        market.loanToken = address(other);

        bytes32 marketId = MidnightIdLib.toId(market);

        IMidnightStructs(midnight).touchMarket(market);

        _setMarketConfigFor(market, TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT);

        _setRateLimit(_buyKeyFor(marketId),                       LIMIT);
        _setRateLimit(_strategyBuyKeyFor(usdsStrategy, marketId), LIMIT);

        collateralToken.mint(borrower, 10 * LIMIT);

        vm.prank(borrower);
        IMidnightStructs(midnight).supplyCollateral(market, 0, 10 * LIMIT, borrower);

        Offer memory offer = _usdsBuyOffer();

        offer.market = market;

        _expectTakeRevert(
            offer,
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(ProxyUSDSMintFillStrategy.InvalidLoanToken.selector)
        );

        assertEq(allocatorVault.art(), DEBT);
        assertEq(_limit(_mintKey()),   LIMIT);
    }

}
