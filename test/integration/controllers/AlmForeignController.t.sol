// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { ALMProxy }          from "lib/grove-alm-controller/src/ALMProxy.sol";
import { ForeignController } from "lib/grove-alm-controller/src/ForeignController.sol";
import { RateLimits }        from "lib/grove-alm-controller/src/RateLimits.sol";

import { Offer } from "../../../src/interfaces/MidnightTypes.sol";

import { ControllerMakerScenarios } from "./ControllerMakerScenarios.sol";

interface IAccessControlLike {

    function grantRole(bytes32 role, address account) external;

}

interface IAlmControlledLike is IAccessControlLike {

    function CONTROLLER() external view returns (bytes32);

}

interface IAlmForeignController is IAccessControlLike {

    function FREEZER() external view returns (bytes32);

    function RELAYER() external view returns (bytes32);

    function LIMIT_MIDNIGHT_BUY() external view returns (bytes32);

    function LIMIT_MIDNIGHT_REDEEM() external view returns (bytes32);

    function LIMIT_MIDNIGHT_SELL() external view returns (bytes32);

    function setMidnightMarketConfig(
        bytes32 marketId,
        uint16  maxBuyTick,
        uint16  minSellTick,
        uint16  minBuyYield,
        uint16  maxSellYield,
        uint16  maxContinuousFee,
        uint128 maxLossFactor
    ) external;

    function setMidnightMakeConfig(bytes32 marketId, uint256 maxOfferSize) external;

    function setMidnightGroups(bytes32 marketId, bytes32 buyGroup, bytes32 sellGroup) external;

    function setMidnightRatifierAuthorization(address ratifier, bool authorized) external;

    function setMidnightStrategy(bytes32 marketId, address strategy, bool allowed) external;

    function cancelMidnightOfferGroup(bytes32 group) external;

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

contract AlmForeignControllerIntegrationTest is ControllerMakerScenarios {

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

    function _key(bytes32 limitId) internal view returns (bytes32) {
        return keccak256(abi.encode(limitId, _marketId()));
    }

    function _setMarketConfig(uint16 maxBuyTick, uint16 minSellTick, uint16 maxContinuousFee)
        internal override
    {
        vm.prank(admin);
        _fc().setMidnightMarketConfig(
            _marketId(), maxBuyTick, minSellTick, MIN_BUY_YIELD, MAX_SELL_YIELD, maxContinuousFee, 0
        );
    }

    function _setMakeConfig(uint256 maxOfferSize) internal override {
        vm.prank(admin);
        _fc().setMidnightMakeConfig(_marketId(), maxOfferSize);
    }

    function _setGroups(bytes32 buyGroup, bytes32 sellGroup) internal override {
        vm.prank(admin);
        _fc().setMidnightGroups(_marketId(), buyGroup, sellGroup);
    }

    function _setStrategy(bool allowed) internal override {
        vm.prank(admin);
        _fc().setMidnightStrategy(_marketId(), address(strategy), allowed);
    }

    function _removeStrategy() internal override {
        vm.prank(controllerFreezer);
        _fc().setMidnightStrategy(_marketId(), address(strategy), false);
    }

    function _authorizeRatifier(address ratifier_, bool authorized) internal override {
        vm.prank(admin);
        _fc().setMidnightRatifierAuthorization(ratifier_, authorized);
    }

    function _cancelGroup(bytes32 group) internal override {
        vm.prank(controllerFreezer);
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

    function _buyKey() internal view override returns (bytes32) {
        return _key(_fc().LIMIT_MIDNIGHT_BUY());
    }

    function _sellKey() internal view override returns (bytes32) {
        return _key(_fc().LIMIT_MIDNIGHT_SELL());
    }

    function _redeemKey() internal view override returns (bytes32) {
        return _key(_fc().LIMIT_MIDNIGHT_REDEEM());
    }

    function _err(string memory reason) internal pure override returns (bytes memory) {
        return bytes(string.concat("MidnightLib/", reason));
    }

    function _errStrangerFundFill() internal pure override returns (bytes memory) {
        return bytes("MidnightLib/strategy-not-allowed");
    }

    /**********************************************************************************************/
    /*** ALM only                                                                               ***/
    /**********************************************************************************************/

    function test_makerBuy_aboveMaxOfferSize() external {
        _setMakeConfig(FILL_UNITS / 2);

        _expectTakeRevert(
            _buyOffer(BUY_TICK), FILL_UNITS, borrower, _err("offer-size-too-large")
        );
    }

    function test_makerSell_aboveMaxOfferSize() external {
        _buyIn(FILL_UNITS);

        _setMakeConfig(FILL_UNITS / 2);

        _expectTakeRevert(
            _sellOffer(TICK_99), FILL_UNITS, lender, _err("offer-size-too-large")
        );
    }

}
