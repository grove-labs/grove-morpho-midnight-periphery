// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import {
    IAccessControl
} from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { IMidnight } from "../../../lib/midnight/src/interfaces/IMidnight.sol";

import { Beacon }        from "diamond-pau/Beacon.sol";
import { PAUFactory }    from "diamond-pau/PAUFactory.sol";
import { BeaconConfig }  from "diamond-pau/libraries/BeaconConfig.sol";
import { ERC4626Facet }  from "diamond-pau/facets/erc4626/ERC4626Facet.sol";
import { MidnightFacet } from "diamond-pau/facets/midnight/MidnightFacet.sol";
import { USDSFacet }     from "diamond-pau/facets/usds/USDSFacet.sol";

import { IERC4626Controller } from "diamond-pau/facets/erc4626/IERC4626Controller.sol";

import {
    IUSDSController as IDiamondUSDSController
} from "diamond-pau/facets/usds/IUSDSController.sol";

import {
    IMidnightController as IDiamondMidnightController
} from "diamond-pau/facets/midnight/IMidnightController.sol";

import { IAccessControls } from "diamond-pau/interfaces/IAccessControls.sol";
import { IALMProxy }       from "diamond-pau/interfaces/IALMProxy.sol";
import { IController }     from "diamond-pau/interfaces/IController.sol";
import { IRateLimits }     from "diamond-pau/interfaces/IRateLimits.sol";

import { Market, Offer } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightRatifier } from "../../../src/ratifiers/MidnightRatifier.sol";

import { ProxyUSDSMintFillStrategy } from "../../../src/strategies/ProxyUSDSMintFillStrategy.sol";

import { MockAdministeredAgent } from "../../mocks/MockAdministeredAgent.sol";

import { ControllerCallbackScenarios } from "./ControllerCallbackScenarios.sol";
import { ControllerFeeScenarios }      from "./ControllerFeeScenarios.sol";
import { ControllerIntegrationBase }   from "./ControllerIntegrationBase.sol";
import { ControllerKeyScenarios }    from "./ControllerKeyScenarios.sol";
import { ControllerMakerScenarios }  from "./ControllerMakerScenarios.sol";
import { ControllerSafetyScenarios } from "./ControllerSafetyScenarios.sol";
import { ControllerTakeBufferScenarios } from "./ControllerTakeBufferScenarios.sol";
import { ControllerUSDSStrategyScenarios } from "./ControllerUSDSStrategyScenarios.sol";

interface IDiamondMidnight {

    function midnight_setMarketConfig(
        Market memory market,
        uint16        maxBuyTick,
        uint16        minSellTick,
        uint16        minBuyYield,
        uint16        maxSellYield,
        uint16        maxContinuousFee,
        uint128       maxLossFactor,
        uint256       maxMakeOfferSize
    ) external;

    function midnight_disableMake(bytes32 marketId) external;

    function midnight_setStrategy(address strategy, bool enabled) external;

    function midnight_disableStrategy(address strategy) external;

    function midnight_isStrategyEnabled(address strategy) external view returns (bool);

    function midnight_setRatifierAuthorization(address ratifier, bool authorized) external;

    function midnight_cancelOfferGroup(bytes32 group) external;

    function midnight_buy(
        bytes32      marketId,
        Offer memory offer,
        bytes memory ratifierData,
        uint256      units,
        uint256      maxAssetsIn
    ) external returns (uint256 assetsSpent);

    function midnight_sell(
        bytes32      marketId,
        Offer memory offer,
        bytes memory ratifierData,
        uint256      units,
        uint256      minAssetsOut
    ) external returns (uint256 assetsReceived);

    function midnight_redeem(bytes32 marketId, uint256 units, uint256 minAssetsOut)
        external returns (uint256 assetsWithdrawn);

    function midnight_getBuyRateLimitKey(bytes32 marketId) external view returns (bytes32);

    function midnight_getSellRateLimitKey(bytes32 marketId) external view returns (bytes32);

    function midnight_getRedeemRateLimitKey(bytes32 marketId) external view returns (bytes32);

    function midnight_getStrategyBuyRateLimitKey(address strategy, bytes32 marketId)
        external view returns (bytes32);

    function midnight_getStrategySellRateLimitKey(address strategy, bytes32 marketId)
        external view returns (bytes32);

}

abstract contract DiamondPauMidnightFacetHost is ControllerIntegrationBase {

    bytes32 internal constant ALLOCATOR_ROLE        = keccak256("ALLOCATOR_ROLE");
    bytes32 internal constant MIDNIGHT_FREEZER_ROLE = keccak256("MIDNIGHT_FREEZER_ROLE");

    address internal beaconAdmin     = makeAddr("beaconAdmin");
    address internal midnightFreezer = makeAddr("midnightFreezer");

    address internal accessControls;

    function _deployController()
        internal override returns (address controller_, address proxy_, address rateLimits_)
    {
        Beacon     beacon  = new Beacon(beaconAdmin);
        PAUFactory factory = new PAUFactory(address(beacon));

        rateLimits_ = factory.deployRateLimits(admin);
        proxy_      = factory.deployALMProxy(admin);

        accessControls = factory.deployAccessControls(admin);

        controller_ = factory.deployController(accessControls, proxy_, rateLimits_);

        bytes32 proxyControllerRole      = IALMProxy(proxy_).CONTROLLER();
        bytes32 rateLimitsControllerRole = IRateLimits(rateLimits_).CONTROLLER();

        vm.startPrank(admin);
        IAccessControls(accessControls).grantRole(ALLOCATOR_ROLE, relayer);
        IAccessControls(accessControls).grantRole(MIDNIGHT_FREEZER_ROLE, midnightFreezer);
        IALMProxy(proxy_).grantRole(proxyControllerRole, controller_);
        IRateLimits(rateLimits_).grantRole(rateLimitsControllerRole, controller_);
        vm.stopPrank();

        address facet = address(new MidnightFacet(midnight));

        vm.startPrank(beaconAdmin);
        BeaconConfig.setMidnightIntegration(address(beacon), facet);
        BeaconConfig.setERC4626Integration(address(beacon), address(new ERC4626Facet()));
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](2);
        integrationIds[0] = "MIDNIGHT_FACET";
        integrationIds[1] = "ERC4626_FACET";

        vm.prank(admin);
        IController(payable(controller_)).updateIntegrations(integrationIds);
    }

    function _diamond() internal view returns (IDiamondMidnight) {
        return IDiamondMidnight(controller);
    }

    function _setTakeBuffer(address takeBuffer_) internal override {
        vm.prank(admin);
        IDiamondMidnightController(controller).midnight_setTakeBuffer(takeBuffer_);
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
        _diamond().midnight_setMarketConfig(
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
        _diamond().midnight_disableMake(marketId);
    }

    function _makeFreezer() internal view override returns (address) {
        return midnightFreezer;
    }

    function _setStrategy(address strategy_, bool enabled) internal override {
        vm.prank(admin);
        _diamond().midnight_setStrategy(strategy_, enabled);
    }

    function _disableStrategy(address strategy_) internal override {
        vm.prank(midnightFreezer);
        _diamond().midnight_disableStrategy(strategy_);
    }

    function _isStrategyEnabled(address strategy_) internal view override returns (bool) {
        return _diamond().midnight_isStrategyEnabled(strategy_);
    }

    function _authorizeRatifier(address ratifier_, bool authorized) internal override {
        vm.prank(admin);
        _diamond().midnight_setRatifierAuthorization(ratifier_, authorized);
    }

    function _cancelGroup(bytes32 group) internal override {
        vm.prank(midnightFreezer);
        _diamond().midnight_cancelOfferGroup(group);
    }

    function _relayerCancelGroup(bytes32 group) internal override {
        vm.prank(relayer);
        _diamond().midnight_cancelOfferGroup(group);
    }

    function _relayerBuy(Offer memory offer, uint256 units, uint256 maxAssetsIn)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _diamond().midnight_buy(_marketId(), offer, "", units, maxAssetsIn);
    }

    function _relayerSell(Offer memory offer, uint256 units, uint256 minAssetsOut)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _diamond().midnight_sell(_marketId(), offer, "", units, minAssetsOut);
    }

    function _relayerRedeem(uint256 units, uint256 minAssetsOut)
        internal override returns (uint256)
    {
        vm.prank(relayer);
        return _diamond().midnight_redeem(_marketId(), units, minAssetsOut);
    }

    function _buyKeyFor(bytes32 marketId) internal view override returns (bytes32) {
        return _diamond().midnight_getBuyRateLimitKey(marketId);
    }

    function _sellKeyFor(bytes32 marketId) internal view override returns (bytes32) {
        return _diamond().midnight_getSellRateLimitKey(marketId);
    }

    function _redeemKeyFor(bytes32 marketId) internal view override returns (bytes32) {
        return _diamond().midnight_getRedeemRateLimitKey(marketId);
    }

    function _strategyBuyKeyFor(address strategy_, bytes32 marketId)
        internal view override returns (bytes32)
    {
        return _diamond().midnight_getStrategyBuyRateLimitKey(strategy_, marketId);
    }

    function _strategySellKeyFor(address strategy_, bytes32 marketId)
        internal view override returns (bytes32)
    {
        return _diamond().midnight_getStrategySellRateLimitKey(strategy_, marketId);
    }

    function _err(string memory reason) internal pure override returns (bytes memory) {
        return bytes(string.concat("MidnightFacet/", reason));
    }

    function _strategyNotEnabledErr() internal pure override returns (bytes memory) {
        return bytes("MidnightFacet/strategy-not-enabled");
    }

}

contract DiamondPauMidnightFacetIntegrationTest is
    DiamondPauMidnightFacetHost,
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
            IDiamondMidnightController.midnight_fundFill.selector,
            IDiamondMidnightController.midnight_isCallbackAllowed.selector
        );
    }

    function _grantOperatorRole(address account) internal override {
        vm.prank(admin);
        IAccessControls(accessControls).grantRole(ALLOCATOR_ROLE, account);
    }

    function _setVaultMaxExchangeRate(address vault) internal override {
        vm.prank(admin);
        IERC4626Controller(controller).erc4626_setMaxExchangeRate(vault, 1, 1);
    }

    function _vaultDepositKey(address vault) internal view override returns (bytes32) {
        return IERC4626Controller(controller).erc4626_getDepositRateLimitKey(
            vault, address(loanToken)
        );
    }

    function _vaultDepositSelector() internal pure override returns (bytes4) {
        return IERC4626Controller.erc4626_deposit.selector;
    }

    function test_sel_strategyAllowlistMatchesTheHost() external pure {
        assertEq(
            IDiamondMidnightController.midnight_setStrategy.selector,
            bytes4(keccak256("midnight_setStrategy(address,bool)"))
        );
        assertEq(
            IDiamondMidnightController.midnight_disableStrategy.selector,
            bytes4(keccak256("midnight_disableStrategy(address)"))
        );
        assertEq(
            IDiamondMidnightController.midnight_isStrategyEnabled.selector,
            bytes4(keccak256("midnight_isStrategyEnabled(address)"))
        );
    }

    /**********************************************************************************************/
    /*** Diamond Midnight freezer                                                               ***/
    /**********************************************************************************************/

    function test_diamond_midnightFreezerCannotReenableMake() external {
        _disableMake();

        bytes memory notAdmin = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, midnightFreezer, bytes32(0)
        );

        vm.expectRevert(notAdmin);
        _setMarketConfigAs(
            midnightFreezer, _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, 1
        );

        vm.expectRevert(notAdmin);
        _setMarketConfigAs(
            midnightFreezer, _market(), TICK_99, TICK_98, MAX_CONTINUOUS_FEE_CBPS, LIMIT
        );

        assertFalse(IDiamondMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), address(strategy), true
        ));
        assertFalse(IDiamondMidnightController(controller).midnight_isCallbackAllowed(
            _marketId(), address(strategy), false
        ));

        _setMaxMakeOfferSize(LIMIT);

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    function test_diamond_callerWithoutRoleCannotCancelGroup() external {
        vm.expectRevert(abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, attacker, ALLOCATOR_ROLE
        ));
        vm.prank(attacker);
        _diamond().midnight_cancelOfferGroup(BUY_GROUP);

        _buyIn(FILL_UNITS);

        assertEq(_credit(proxy), FILL_UNITS);
    }

    /**********************************************************************************************/
    /*** Diamond proxy freeze                                                                   ***/
    /**********************************************************************************************/

    function test_diamond_proxyFreezeStopsMakerFills() external {
        _buyIn(2 * FILL_UNITS);

        bytes32 controllerRole = IALMProxy(proxy).CONTROLLER();

        vm.prank(admin);
        IAccessControl(proxy).revokeRole(controllerRole, controller);

        bytes memory frozen = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, controller, controllerRole
        );

        _expectTakeRevert(_buyOffer(BUY_TICK), FILL_UNITS, borrower, frozen);

        _expectTakeRevert(_sellOffer(TICK_99), FILL_UNITS, lender, frozen);

        assertEq(_credit(proxy), 2 * FILL_UNITS);

        vm.expectRevert(frozen);
        vm.prank(relayer);
        _diamond().midnight_cancelOfferGroup(SELL_GROUP);

        vm.expectRevert(frozen);
        vm.prank(midnightFreezer);
        _diamond().midnight_cancelOfferGroup(SELL_GROUP);

        vm.expectRevert(frozen);
        vm.prank(admin);
        _diamond().midnight_setRatifierAuthorization(address(ratifier), false);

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

}

contract DiamondPauUSDSMintStrategyTest is
    DiamondPauMidnightFacetHost,
    ControllerUSDSStrategyScenarios
{

    MockAdministeredAgent internal agent;

    function setUp()
        public override(ControllerIntegrationBase, ControllerUSDSStrategyScenarios)
    {
        super.setUp();
    }

    function _wireUSDS(address vault_) internal override {
        address beacon = IController(payable(controller)).beacon();

        address usdsFacet = address(new USDSFacet(address(loanToken)));

        vm.startPrank(beaconAdmin);
        BeaconConfig.setUSDSIntegration(beacon, usdsFacet);
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = BeaconConfig.USDS_INTEGRATION;

        vm.startPrank(admin);
        IController(payable(controller)).updateIntegrations(integrationIds);
        IDiamondUSDSController(controller).usds_setVault(vault_);
        vm.stopPrank();
    }

    function _deployUSDSStrategy() internal override returns (address strategy_) {
        agent = new MockAdministeredAgent(admin);

        strategy_ = address(new ProxyUSDSMintFillStrategy(
            midnight, proxy, controller, address(agent), address(loanToken)
        ));

        vm.startPrank(admin);
        IAccessControls(accessControls).grantRole(ALLOCATOR_ROLE, address(agent));
        agent.setActor(strategy_, true);
        vm.stopPrank();
    }

    function _mintKey() internal view override returns (bytes32) {
        return IDiamondUSDSController(controller).usds_mintRateLimitKey();
    }

    function _burnKey() internal view override returns (bytes32) {
        return IDiamondUSDSController(controller).usds_burnRateLimitKey();
    }

    function _relayerMint(uint256 amount) internal override {
        vm.prank(relayer);
        IDiamondUSDSController(controller).usds_mint(amount);
    }

    function _revokeUSDSOperator() internal override returns (bytes memory) {
        vm.prank(admin);
        agent.setActor(usdsStrategy, false);

        return abi.encodeWithSelector(MockAdministeredAgent.NotActor.selector);
    }

    function test_usds_controllerReportsTheVaultAndToken() external view {
        assertEq(IDiamondUSDSController(controller).usds_vault(), address(allocatorVault));
        assertEq(IDiamondUSDSController(controller).usds_usds(),  address(loanToken));
    }

    function test_usds_agentWithoutAllocatorRoleStopsFills() external {
        uint256 buyerAssets = _usdsBuy(2 * FILL_UNITS);

        vm.prank(admin);
        IAccessControl(accessControls).revokeRole(ALLOCATOR_ROLE, address(agent));

        bytes memory err = abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, address(agent), ALLOCATOR_ROLE
        );

        _expectTakeRevert(_usdsBuyOffer(),  FILL_UNITS, borrower, err);
        _expectTakeRevert(_usdsSellOffer(), FILL_UNITS, lender,   err);

        assertEq(_credit(proxy),       2 * FILL_UNITS);
        assertEq(allocatorVault.art(), DEBT + buyerAssets);
    }

}
