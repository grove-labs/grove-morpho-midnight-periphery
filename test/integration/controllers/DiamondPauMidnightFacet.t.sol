// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Beacon }        from "diamond-pau/Beacon.sol";
import { PAUFactory }    from "diamond-pau/PAUFactory.sol";
import { BeaconConfig }  from "diamond-pau/libraries/BeaconConfig.sol";
import { MidnightFacet } from "diamond-pau/facets/midnight/MidnightFacet.sol";

import { IAccessControls } from "diamond-pau/interfaces/IAccessControls.sol";
import { IALMProxy }       from "diamond-pau/interfaces/IALMProxy.sol";
import { IController }     from "diamond-pau/interfaces/IController.sol";
import { IRateLimits }     from "diamond-pau/interfaces/IRateLimits.sol";

import { Market, Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { ControllerMakerScenarios } from "./ControllerMakerScenarios.sol";

interface IDiamondMidnight {

    function midnight_setMarketConfig(
        bytes32 marketId,
        uint16  maxBuyTick,
        uint16  minSellTick,
        uint16  minBuyYield,
        uint16  maxSellYield,
        uint16  maxContinuousFee,
        uint128 maxLossFactor
    ) external;

    function midnight_setMakeConfig(Market memory market, uint256 maxOfferSize) external;

    function midnight_setDesignatedGroups(bytes32 marketId, bytes32 buyGroup, bytes32 sellGroup)
        external;

    function midnight_setCallbackAllowed(bytes32 marketId, address callback, bool allowed)
        external;

    function midnight_removeCallback(bytes32 marketId, address callback) external;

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

}

contract DiamondPauMidnightFacetIntegrationTest is ControllerMakerScenarios {

    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    address internal beaconAdmin = makeAddr("beaconAdmin");

    function _deployController()
        internal override returns (address controller_, address proxy_, address rateLimits_)
    {
        Beacon     beacon  = new Beacon(beaconAdmin);
        PAUFactory factory = new PAUFactory(address(beacon));

        rateLimits_ = factory.deployRateLimits(admin);
        proxy_      = factory.deployALMProxy(admin);

        address accessControls = factory.deployAccessControls(admin);

        controller_ = factory.deployController(accessControls, proxy_, rateLimits_);

        bytes32 proxyControllerRole      = IALMProxy(proxy_).CONTROLLER();
        bytes32 rateLimitsControllerRole = IRateLimits(rateLimits_).CONTROLLER();

        vm.startPrank(admin);
        IAccessControls(accessControls).grantRole(ALLOCATOR_ROLE, relayer);
        IALMProxy(proxy_).grantRole(proxyControllerRole, controller_);
        IRateLimits(rateLimits_).grantRole(rateLimitsControllerRole, controller_);
        vm.stopPrank();

        address facet = address(new MidnightFacet(midnight));

        vm.startPrank(beaconAdmin);
        BeaconConfig.setMidnightIntegration(address(beacon), facet);
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = "MIDNIGHT_FACET";

        vm.prank(admin);
        IController(payable(controller_)).updateIntegrations(integrationIds);
    }

    function _diamond() internal view returns (IDiamondMidnight) {
        return IDiamondMidnight(controller);
    }

    function _setMarketConfig(uint16 maxBuyTick, uint16 minSellTick, uint16 maxContinuousFee)
        internal override
    {
        vm.prank(admin);
        _diamond().midnight_setMarketConfig(
            _marketId(), maxBuyTick, minSellTick, MIN_BUY_YIELD, MAX_SELL_YIELD, maxContinuousFee, 0
        );
    }

    function _setMakeConfig(uint256 maxOfferSize) internal override {
        vm.prank(admin);
        _diamond().midnight_setMakeConfig(_market(), maxOfferSize);
    }

    function _setGroups(bytes32 buyGroup, bytes32 sellGroup) internal override {
        vm.prank(admin);
        _diamond().midnight_setDesignatedGroups(_marketId(), buyGroup, sellGroup);
    }

    function _setStrategy(bool allowed) internal override {
        vm.prank(admin);
        _diamond().midnight_setCallbackAllowed(_marketId(), address(strategy), allowed);
    }

    function _removeStrategy() internal override {
        vm.prank(relayer);
        _diamond().midnight_removeCallback(_marketId(), address(strategy));
    }

    function _authorizeRatifier(address ratifier_, bool authorized) internal override {
        vm.prank(admin);
        _diamond().midnight_setRatifierAuthorization(ratifier_, authorized);
    }

    function _cancelGroup(bytes32 group) internal override {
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

    function _buyKey() internal view override returns (bytes32) {
        return _diamond().midnight_getBuyRateLimitKey(_marketId());
    }

    function _sellKey() internal view override returns (bytes32) {
        return _diamond().midnight_getSellRateLimitKey(_marketId());
    }

    function _redeemKey() internal view override returns (bytes32) {
        return _diamond().midnight_getRedeemRateLimitKey(_marketId());
    }

    function _err(string memory reason) internal pure override returns (bytes memory) {
        return bytes(string.concat("MidnightFacet/", reason));
    }

    function _errStrangerFundFill() internal pure override returns (bytes memory) {
        return bytes("MidnightFacet/callback-not-allowed");
    }

}
