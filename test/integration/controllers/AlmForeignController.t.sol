// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { IERC4626 } from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { ALMProxy }          from "lib/grove-alm-controller/src/ALMProxy.sol";
import { ForeignController } from "lib/grove-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }  from "lib/grove-alm-controller/src/RateLimitHelpers.sol";
import { RateLimits }        from "lib/grove-alm-controller/src/RateLimits.sol";

import { ERC4626Lib }  from "lib/grove-alm-controller/src/libraries/ERC4626Lib.sol";
import { MidnightLib } from "lib/grove-alm-controller/src/libraries/MidnightLib.sol";

import { Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { ProxyERC4626FillStrategy } from "../../../src/strategies/ProxyERC4626FillStrategy.sol";

import { ControllerCallbackScenarios } from "./ControllerCallbackScenarios.sol";
import { ControllerFeeScenarios }      from "./ControllerFeeScenarios.sol";

import { ControllerERC4626StrategyScenarios } from "./ControllerERC4626StrategyScenarios.sol";
import { ControllerIntegrationBase }   from "./ControllerIntegrationBase.sol";
import { ControllerKeyScenarios }    from "./ControllerKeyScenarios.sol";
import { ControllerMakerScenarios }  from "./ControllerMakerScenarios.sol";
import { ControllerSafetyScenarios } from "./ControllerSafetyScenarios.sol";
import { ControllerTakeBufferScenarios } from "./ControllerTakeBufferScenarios.sol";

interface IAccessControlLike {

    function grantRole(bytes32 role, address account) external;

}

interface IAlmControlledLike is IAccessControlLike {

    function CONTROLLER() external view returns (bytes32);

}

interface IAlmForeignController is IAccessControlLike {

    function FREEZER() external view returns (bytes32);

    function RELAYER() external view returns (bytes32);

    function setMidnightMarketConfig(
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        minBuyYield,
        uint16        maxSellYield,
        uint16        maxContinuousFee,
        uint128       maxLossFactor,
        uint256       maxMakeOfferSize
    ) external;

    function disableMidnightMake(bytes32 marketId) external;

    function setMidnightStrategy(address strategy, bool enabled) external;

    function setMidnightTakeBuffer(address buffer) external;

    function disableMidnightStrategy(address strategy) external;

    function isMidnightStrategyEnabled(address strategy) external view returns (bool);

    function setMidnightRatifierAuthorization(address ratifier, bool authorized) external;

    function cancelMidnightOfferGroup(bytes32 group) external;

    function removeRelayer(address relayer) external;

    function setMaxExchangeRate(address token, uint256 shares, uint256 maxExpectedAssets) external;

    function redeemMidnight(bytes32 marketId, uint256 units, uint256 minAssetsOut)
        external returns (uint256 assetsWithdrawn);

    function buyMidnight(
        bytes32      marketId,
        Offer memory offer,
        bytes memory ratifierData,
        uint256      units,
        uint256      maxAssetsIn
    ) external returns (uint256 assetsSpent);

    function sellMidnight(
        bytes32      marketId,
        Offer memory offer,
        bytes memory ratifierData,
        uint256      units,
        uint256      minAssetsOut
    ) external returns (uint256 assetsReceived);

}

abstract contract AlmForeignControllerHost is ControllerIntegrationBase {

    address internal controllerFreezer = makeAddr("controllerFreezer");

    function _deployController()
        internal override returns (address controller_, address proxy_, address rateLimits_)
    {
        proxy_      = address(new ALMProxy(admin));
        rateLimits_ = address(new RateLimits(admin));

        controller_ = address(new ForeignController(
            admin,
            proxy_,
            rateLimits_,
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            midnight
        ));

        IAlmForeignController foreignController = IAlmForeignController(controller_);

        bytes32 controllerRole = IAlmControlledLike(proxy_).CONTROLLER();
        bytes32 relayerRole    = foreignController.RELAYER();
        bytes32 freezerRole    = foreignController.FREEZER();

        vm.startPrank(admin);
        IAlmControlledLike(proxy_).grantRole(controllerRole, controller_);
        IAlmControlledLike(rateLimits_).grantRole(controllerRole, controller_);
        foreignController.grantRole(relayerRole, relayer);
        foreignController.grantRole(freezerRole, controllerFreezer);
        vm.stopPrank();
    }

    function _fc() internal view returns (IAlmForeignController) {
        return IAlmForeignController(controller);
    }

    function _setTakeBuffer(address takeBuffer_) internal override {
        vm.prank(admin);
        _fc().setMidnightTakeBuffer(takeBuffer_);
    }

    function _setMarketConfigAs(
        address       caller,
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        maxContinuousFee,
        uint256       maxMakeOfferSize
    )
        internal override
    {
        vm.prank(caller);
        _fc().setMidnightMarketConfig(
            market,
            maxBuyTick,
            minSellTick,
            MIN_BUY_YIELD,
            MAX_SELL_YIELD,
            maxContinuousFee,
            0,
            maxMakeOfferSize
        );
    }

    function _disableMakeAs(address caller, bytes32 marketId) internal override {
        vm.prank(caller);
        _fc().disableMidnightMake(marketId);
    }

    function _makeFreezer() internal view override returns (address) {
        return controllerFreezer;
    }

    function _setStrategy(address strategy_, bool enabled) internal override {
        vm.prank(admin);
        _fc().setMidnightStrategy(strategy_, enabled);
    }

    function _disableStrategy(address strategy_) internal override {
        vm.prank(controllerFreezer);
        _fc().disableMidnightStrategy(strategy_);
    }

    function _isStrategyEnabled(address strategy_) internal view override returns (bool) {
        return _fc().isMidnightStrategyEnabled(strategy_);
    }

    function _authorizeRatifier(address ratifier_, bool authorized) internal override {
        vm.prank(admin);
        _fc().setMidnightRatifierAuthorization(ratifier_, authorized);
    }

    function _cancelGroup(bytes32 group) internal override {
        vm.prank(controllerFreezer);
        _fc().cancelMidnightOfferGroup(group);
    }

    function _relayerCancelGroup(bytes32 group) internal override {
        vm.prank(relayer);
        _fc().cancelMidnightOfferGroup(group);
    }

    function _relayerBuy(Offer memory offer, uint256 units, uint256 maxAssetsIn)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _fc().buyMidnight(_marketId(), offer, "", units, maxAssetsIn);
    }

    function _relayerSell(Offer memory offer, uint256 units, uint256 minAssetsOut)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _fc().sellMidnight(
            _marketId(), offer, "", units, minAssetsOut
        );
    }

    function _relayerRedeem(uint256 units, uint256 minAssetsOut)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _fc().redeemMidnight(_marketId(), units, minAssetsOut);
    }

    function _buyKeyFor(bytes32 marketId) internal pure override returns (bytes32) {
        return keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_BUY, marketId));
    }

    function _sellKeyFor(bytes32 marketId) internal pure override returns (bytes32) {
        return keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_SELL, marketId));
    }

    function _redeemKeyFor(bytes32 marketId) internal pure override returns (bytes32) {
        return keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_REDEEM, marketId));
    }

    function _strategyBuyKeyFor(address strategy_, bytes32 marketId)
        internal pure override returns (bytes32)
    {
        return keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_STRATEGY_BUY, strategy_, marketId));
    }

    function _strategySellKeyFor(address strategy_, bytes32 marketId)
        internal pure override returns (bytes32)
    {
        return keccak256(abi.encode(MidnightLib.LIMIT_MIDNIGHT_STRATEGY_SELL, strategy_, marketId));
    }

    function _err(string memory reason) internal pure override returns (bytes memory) {
        return bytes(string.concat("MidnightLib/", reason));
    }

    function _strategyNotEnabledErr() internal pure override returns (bytes memory) {
        return bytes("FC/strategy-not-enabled");
    }

}

contract AlmForeignControllerIntegrationTest is
    AlmForeignControllerHost,
    ControllerCallbackScenarios,
    ControllerMakerScenarios,
    ControllerFeeScenarios,
    ControllerKeyScenarios,
    ControllerSafetyScenarios,
    ControllerTakeBufferScenarios
{

    function _hostSelectors()
        internal pure override returns (bytes4 fundFill, bytes4 isCallbackAllowed)
    {
        return (
            ForeignController.midnight_fundFill.selector,
            ForeignController.midnight_isCallbackAllowed.selector
        );
    }

    function _grantOperatorRole(address account) internal override {
        bytes32 relayerRole = _fc().RELAYER();

        vm.prank(admin);
        _fc().grantRole(relayerRole, account);
    }

    function _setVaultMaxExchangeRate(address vault) internal override {
        vm.prank(admin);
        _fc().setMaxExchangeRate(vault, 1, 1);
    }

    function _vaultDepositKey(address vault) internal view override returns (bytes32) {
        return RateLimitHelpers.makeAddressAddressKey(
            ERC4626Lib.LIMIT_4626_DEPOSIT, IERC4626(vault).asset(), vault
        );
    }

    function _vaultDepositSelector() internal pure override returns (bytes4) {
        return ForeignController.depositERC4626.selector;
    }

    function test_sel_strategyAllowlistMatchesTheHost() external view {
        assertEq(
            ForeignController(address(0)).setMidnightStrategy.selector,
            bytes4(keccak256("setMidnightStrategy(address,bool)"))
        );
        assertEq(
            ForeignController(address(0)).disableMidnightStrategy.selector,
            bytes4(keccak256("disableMidnightStrategy(address)"))
        );
        assertEq(
            ForeignController(address(0)).isMidnightStrategyEnabled.selector,
            bytes4(keccak256("isMidnightStrategyEnabled(address)"))
        );
        assertEq(ForeignController.MidnightStrategySet.selector, keccak256("MidnightStrategySet(address,bool)"));
    }

    /**********************************************************************************************/
    /*** ALM kill switches                                                                      ***/
    /**********************************************************************************************/

    function test_alm_proxyControllerRevokeStopsMakerFills() external {
        _buyIn(2 * FILL_UNITS);

        bytes32 controllerRole = IAlmControlledLike(proxy).CONTROLLER();

        vm.prank(admin);
        IAccessControl(proxy).revokeRole(controllerRole, controller);

        bytes memory frozen = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, controller, controllerRole
        );

        _expectTakeRevert(_buyOffer(BUY_TICK), FILL_UNITS, borrower, frozen);

        _expectTakeRevert(_sellOffer(TICK_99), FILL_UNITS, lender, frozen);

        assertEq(_credit(proxy), 2 * FILL_UNITS);

        vm.expectRevert(frozen);
        vm.prank(controllerFreezer);
        _fc().cancelMidnightOfferGroup(SELL_GROUP);

        vm.expectRevert(frozen);
        vm.prank(admin);
        _fc().setMidnightRatifierAuthorization(address(ratifier), false);

        assertTrue(IMidnight(midnight).isAuthorized(proxy, address(ratifier)));

        vm.prank(freezer);
        ratifier.freeze();

        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.RatifierFrozen.selector)
        );
    }

    // Removing a relayer stops its takes but no maker fill.
    function test_alm_removeRelayerLeavesMakerFillsLive() external {
        bytes32 relayerRole = _fc().RELAYER();

        vm.prank(controllerFreezer);
        _fc().removeRelayer(relayer);

        Offer memory offer = _externalOffer(borrower, false, TICK_98);

        vm.expectRevert(abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, relayer, relayerRole
        ));
        _relayerBuy(offer, FILL_UNITS, FILL_UNITS);

        _buyIn(2 * FILL_UNITS);
        _take(_sellOffer(TICK_99), FILL_UNITS, lender);

        assertEq(_credit(proxy), FILL_UNITS);

        _cancelGroup(BUY_GROUP);

        _expectTakeRevert(
            _buyOffer(BUY_TICK),
            FILL_UNITS,
            borrower,
            abi.encodeWithSelector(IMidnight.ConsumedUnits.selector)
        );

        vm.prank(freezer);
        ratifier.freeze();

        _expectTakeRevert(
            _sellOffer(TICK_99),
            FILL_UNITS,
            lender,
            abi.encodeWithSelector(MidnightRatifier.RatifierFrozen.selector)
        );
    }

}

contract AlmForeignControllerERC4626StrategyTest is
    AlmForeignControllerHost,
    ControllerERC4626StrategyScenarios
{

    function setUp()
        public override(ControllerIntegrationBase, ControllerERC4626StrategyScenarios)
    {
        super.setUp();
    }

    function _deployVaultStrategy() internal override returns (address strategy_) {
        strategy_ = address(new ProxyERC4626FillStrategy(
            admin, midnight, proxy, controller, ProxyERC4626FillStrategy.ControllerType.ALM, address(0)
        ));

        bytes32 relayerRole = _fc().RELAYER();

        vm.prank(admin);
        _fc().grantRole(relayerRole, strategy_);
    }

    function _setVaultMaxExchangeRate(address vault_, uint256 shares, uint256 assets)
        internal override
    {
        vm.prank(admin);
        _fc().setMaxExchangeRate(vault_, shares, assets);
    }

    function _vaultDepositKey(address vault_) internal view override returns (bytes32) {
        return RateLimitHelpers.makeAddressAddressKey(
            ERC4626Lib.LIMIT_4626_DEPOSIT, IERC4626(vault_).asset(), vault_
        );
    }

    function _vaultWithdrawKey(address vault_) internal pure override returns (bytes32) {
        return RateLimitHelpers.makeAssetKey(ERC4626Lib.LIMIT_4626_WITHDRAW, vault_);
    }

    function _relayerVaultDeposit(address vault_, uint256 amount) internal override {
        vm.prank(relayer);
        ForeignController(controller).depositERC4626(vault_, amount, 0);
    }

    function _relayerVaultWithdraw(address vault_, uint256 amount) internal override {
        vm.prank(relayer);
        ForeignController(controller).withdrawERC4626(vault_, amount, type(uint256).max);
    }

    function _revokeVaultOperator() internal override returns (bytes memory) {
        bytes32 relayerRole = _fc().RELAYER();

        vm.prank(admin);
        IAccessControl(controller).revokeRole(relayerRole, vaultStrategy);

        return abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, vaultStrategy, relayerRole
        );
    }

    function _vaultErr(string memory reason) internal pure override returns (bytes memory) {
        return bytes(string.concat("ERC4626Lib/", reason));
    }

    function _withdrawRestoresDepositLimit() internal pure override returns (bool) {
        return false;
    }

}
