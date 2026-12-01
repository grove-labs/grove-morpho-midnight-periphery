// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    ERC4626Mock
} from "../../../lib/openzeppelin-contracts/contracts/mocks/token/ERC4626Mock.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { ProxyERC4626FillStrategyALM } from "../../../src/strategies/ProxyERC4626FillStrategyALM.sol";

import { ControllerIntegrationBase } from "./ControllerIntegrationBase.sol";

interface IVaultStrategyLike {

    function setVault(bytes32 marketId, address vault) external;

}

// The proxy keeps its whole loan token balance in the vault, so every buy has to withdraw it
// through the host and every sell deposits through the host, under the relayer's ERC4626 limits.
abstract contract ControllerERC4626StrategyScenarios is ControllerIntegrationBase {

    ERC4626Mock internal vault;

    address internal vaultStrategy;

    /**********************************************************************************************/
    /*** Host hooks                                                                             ***/
    /**********************************************************************************************/

    // Deploys the host's ERC4626 strategy and gives it, or its agent, the host's operator role.
    function _deployVaultStrategy() internal virtual returns (address);

    function _setVaultMaxExchangeRate(address vault_, uint256 shares, uint256 assets)
        internal virtual;

    function _vaultDepositKey(address vault_) internal view virtual returns (bytes32);

    function _vaultWithdrawKey(address vault_) internal view virtual returns (bytes32);

    function _relayerVaultDeposit(address vault_, uint256 amount) internal virtual;

    function _relayerVaultWithdraw(address vault_, uint256 amount) internal virtual;

    // Removes the strategy's path to the host's ERC4626 functions and returns the revert it causes.
    function _revokeVaultOperator() internal virtual returns (bytes memory);

    function _vaultErr(string memory reason) internal pure virtual returns (bytes memory);

    function _withdrawRestoresDepositLimit() internal pure virtual returns (bool);

    /**********************************************************************************************/
    /*** Setup and helpers                                                                      ***/
    /**********************************************************************************************/

    function setUp() public virtual override {
        super.setUp();

        vault = new ERC4626Mock(address(loanToken));

        vaultStrategy = _deployVaultStrategy();

        _onboard(vaultStrategy, LIMIT);

        _setRateLimit(_vaultDepositKey(address(vault)),  LIMIT);
        _setRateLimit(_vaultWithdrawKey(address(vault)), LIMIT);

        _setVaultMaxExchangeRate(address(vault), 1, 1);

        vm.prank(admin);
        IVaultStrategyLike(vaultStrategy).setVault(_marketId(), address(vault));

        vm.startPrank(proxy);
        loanToken.approve(address(vault), LIMIT);
        vault.deposit(LIMIT, proxy);
        vm.stopPrank();
    }

    function _vaultBuyOffer() internal view returns (Offer memory offer) {
        offer = _buyOffer(BUY_TICK);

        offer.callback = vaultStrategy;
    }

    function _vaultSellOffer() internal view returns (Offer memory offer) {
        offer = _sellOffer(TICK_99);

        offer.callback                = vaultStrategy;
        offer.receiverIfMakerIsSeller = vaultStrategy;
    }

    function _vaultBuy(uint256 units) internal returns (uint256 buyerAssets) {
        ( buyerAssets, ) = _take(_vaultBuyOffer(), units, borrower);
    }

    function _vaultSell(uint256 units) internal returns (uint256 sellerAssets) {
        ( , sellerAssets ) = _take(_vaultSellOffer(), units, lender);
    }

    function _proxyVaultAssets() internal view returns (uint256) {
        return vault.previewRedeem(vault.balanceOf(proxy));
    }

    function _depositLimit() internal view returns (uint256) {
        return _limit(_vaultDepositKey(address(vault)));
    }

    function _withdrawLimit() internal view returns (uint256) {
        return _limit(_vaultWithdrawKey(address(vault)));
    }

    function _assertVaultStrategyEmpty() internal view {
        assertEq(loanToken.balanceOf(vaultStrategy),           0, "strategy balance");
        assertEq(loanToken.allowance(vaultStrategy, midnight), 0, "strategy allowance");
        assertEq(loanToken.allowance(vaultStrategy, proxy),    0, "strategy proxy allowance");
        assertEq(vault.balanceOf(vaultStrategy),               0, "strategy shares");
        assertEq(loanToken.allowance(proxy, address(vault)),   0, "proxy vault allowance");
    }

    /**********************************************************************************************/
    /*** Fills                                                                                  ***/
    /**********************************************************************************************/

    function test_vault_buyWithdrawsTheFillFromTheVault() external {
        uint256 buyerAssets = _vaultBuy(FILL_UNITS);

        assertGt(buyerAssets, 0);

        assertEq(_credit(proxy),              FILL_UNITS);
        assertEq(_proxyVaultAssets(),         LIMIT - buyerAssets);
        assertEq(loanToken.balanceOf(proxy),  0);

        assertEq(_withdrawLimit(), LIMIT - buyerAssets);
        assertEq(_depositLimit(),  LIMIT);

        assertEq(_limit(_strategyBuyKey(vaultStrategy)), LIMIT - buyerAssets);
        assertEq(_limit(_buyKey()),                      LIMIT - buyerAssets);

        _assertVaultStrategyEmpty();
    }

    function test_vault_sellDepositsTheProceedsIntoTheVault() external {
        uint256 buyerAssets  = _vaultBuy(2 * FILL_UNITS);
        uint256 sellerAssets = _vaultSell(FILL_UNITS);

        assertGt(sellerAssets, 0);

        assertEq(_credit(proxy),             FILL_UNITS);
        assertEq(_proxyVaultAssets(),        LIMIT - buyerAssets + sellerAssets);
        assertEq(loanToken.balanceOf(proxy), 0);

        assertEq(_depositLimit(),  LIMIT - sellerAssets);
        assertEq(_withdrawLimit(), LIMIT - buyerAssets);

        assertEq(_limit(_strategySellKey(vaultStrategy)), LIMIT - sellerAssets);
        assertEq(_limit(_sellKey()),                      LIMIT - sellerAssets);

        _assertVaultStrategyEmpty();
    }

    function test_vault_withdrawRestoresTheDepositLimitOnlyWhereTheHostDoes() external {
        _vaultBuy(2 * FILL_UNITS);

        uint256 sellerAssets = _vaultSell(FILL_UNITS);
        uint256 buyerAssets  = _vaultBuy(FILL_UNITS / 2);

        uint256 restored = LIMIT - sellerAssets + buyerAssets;

        assertEq(
            _depositLimit(),
            _withdrawRestoresDepositLimit() ? restored : LIMIT - sellerAssets
        );
    }

    /**********************************************************************************************/
    /*** Shared ERC4626 limits                                                                  ***/
    /**********************************************************************************************/

    function test_vault_withdrawLimitIsSharedWithTheRelayer() external {
        uint256 expected = _vaultBuy(FILL_UNITS);

        _relayerVaultWithdraw(address(vault), LIMIT - 2 * expected);

        assertEq(_withdrawLimit(), expected);

        _vaultBuy(FILL_UNITS);

        assertEq(_withdrawLimit(), 0);

        vm.startPrank(proxy);
        loanToken.approve(address(vault), LIMIT / 2);
        vault.deposit(LIMIT / 2, proxy);
        vm.stopPrank();

        _expectTakeRevert(
            _vaultBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/rate-limit-exceeded")
        );
    }

    function test_vault_depositLimitIsSharedWithTheRelayer() external {
        _vaultBuy(2 * FILL_UNITS);

        loanToken.mint(proxy, LIMIT - 1);

        _relayerVaultDeposit(address(vault), LIMIT - 1);

        assertEq(_depositLimit(), 1);

        _expectTakeRevert(
            _vaultSellOffer(), FILL_UNITS, lender, bytes("RateLimits/rate-limit-exceeded")
        );
    }

    /**********************************************************************************************/
    /*** Kill switches                                                                          ***/
    /**********************************************************************************************/

    function test_vault_zeroWithdrawLimitStopsBuys() external {
        _vaultBuy(2 * FILL_UNITS);

        _setRateLimit(_vaultWithdrawKey(address(vault)), 0);

        _expectTakeRevert(
            _vaultBuyOffer(), FILL_UNITS, borrower, bytes("RateLimits/zero-maxAmount")
        );

        _vaultSell(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_vault_zeroDepositLimitStopsSells() external {
        _vaultBuy(2 * FILL_UNITS);

        _setRateLimit(_vaultDepositKey(address(vault)), 0);

        _expectTakeRevert(
            _vaultSellOffer(), FILL_UNITS, lender, bytes("RateLimits/zero-maxAmount")
        );

        _vaultBuy(FILL_UNITS);

        assertEq(_credit(proxy), 3 * FILL_UNITS);
    }

    function test_vault_maxExchangeRateGuardsSells() external {
        _vaultBuy(2 * FILL_UNITS);

        loanToken.mint(address(vault), LIMIT / 10);

        _expectTakeRevert(
            _vaultSellOffer(), FILL_UNITS, lender, _vaultErr("exchange-rate-too-high")
        );

        _setVaultMaxExchangeRate(address(vault), 1, 2);

        _vaultSell(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);

        _assertVaultStrategyEmpty();
    }

    function test_vault_unsetVaultStopsFills() external {
        _vaultBuy(2 * FILL_UNITS);

        vm.prank(admin);
        IVaultStrategyLike(vaultStrategy).setVault(_marketId(), address(0));

        bytes memory err = abi.encodeWithSelector(ProxyERC4626FillStrategyALM.VaultNotSet.selector);

        _expectTakeRevert(_vaultBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_vaultSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_vault_revokedOperatorStopsFills() external {
        _vaultBuy(2 * FILL_UNITS);

        bytes memory err = _revokeVaultOperator();

        _expectTakeRevert(_vaultBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_vaultSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy), 2 * FILL_UNITS);
    }

    function test_vault_disabledStrategyStopsFills() external {
        _vaultBuy(2 * FILL_UNITS);

        _disableStrategy(vaultStrategy);

        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), vaultStrategy, true)
        );
        assertFalse(
            IMidnightController(controller).midnight_isCallbackAllowed(_marketId(), vaultStrategy, false)
        );

        bytes memory err = abi.encodeWithSelector(MidnightRatifier.CallbackNotAllowed.selector);

        _expectTakeRevert(_vaultBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_vaultSellOffer(), FILL_UNITS, lender,   err);
    }

}
