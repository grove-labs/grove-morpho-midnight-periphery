// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "forge-std/Test.sol";

import { Base }     from "grove-address-registry/Base.sol";
import { Ethereum } from "grove-address-registry/Ethereum.sol";

import { ForeignController } from "lib/grove-alm-controller/src/ForeignController.sol";

import { Beacon }        from "diamond-pau/Beacon.sol";
import { PAUFactory }    from "diamond-pau/PAUFactory.sol";
import { BeaconConfig }  from "diamond-pau/libraries/BeaconConfig.sol";
import { IFacet }        from "diamond-pau/facets/IFacet.sol";
import { MidnightFacet } from "diamond-pau/facets/midnight/MidnightFacet.sol";

import { IMidnightFacet } from "diamond-pau/facets/midnight/IMidnightFacet.sol";

import {
    IMidnightController as IDiamondMidnightController
} from "diamond-pau/facets/midnight/IMidnightController.sol";

import { IBeacon }                 from "diamond-pau/interfaces/IBeacon.sol";
import { IController }             from "diamond-pau/interfaces/IController.sol";
import { IEnumerableIntegrations } from "diamond-pau/interfaces/IEnumerableIntegrations.sol";

import {
    IUSDSController as IDiamondUSDSController
} from "diamond-pau/facets/usds/IUSDSController.sol";

import { IAccessControl } from "openzeppelin-contracts/contracts/access/IAccessControl.sol";

import { IMidnightController } from "../src/interfaces/IMidnightController.sol";
import { IUSDSController }     from "../src/interfaces/IUSDSController.sol";

import {
    IAccessControlsLike,
    IControllerAccessControlsLike,
    IControllerProxyLike,
    IForeignControllerLike,
    IPauMidnightControllerLike,
    MidnightControllerChecks
} from "../deploy/MidnightControllerChecks.sol";

import { MidnightGetterController } from "./mocks/MidnightGetterController.sol";

contract MidnightControllerChecksHarness {

    function requireBaseMakerController(address controller) external view {
        MidnightControllerChecks.requireBaseMakerController(controller);
    }

    function requireMainnetMakerController(address controller) external view {
        MidnightControllerChecks.requireMainnetMakerController(controller);
    }

    function controllerProxy(address controller) external view returns (address) {
        return MidnightControllerChecks.controllerProxy(controller);
    }

    function requireMainnetUSDSController(address controller) external view {
        MidnightControllerChecks.requireMainnetUSDSController(controller);
    }

    function requireAgentAllocator(address controller, address agent) external view {
        MidnightControllerChecks.requireAgentAllocator(controller, agent);
    }

    function controllerUSDS(address controller) external view returns (address) {
        return MidnightControllerChecks.controllerUSDS(controller);
    }

    function controllerUSDSVault(address controller) external view returns (address) {
        return MidnightControllerChecks.controllerUSDSVault(controller);
    }

    function isAgentAllocator(address controller, address agent) external view returns (bool) {
        return MidnightControllerChecks.isAgentAllocator(controller, agent);
    }

}

contract MidnightControllerChecksSelectorsTest is Test {

    function test_controllerSelectors() public view {
        assertEq(IForeignControllerLike.midnight.selector,              bytes4(0x7372014e));
        assertEq(ForeignController(address(0)).midnight.selector,       bytes4(0x7372014e));
        assertEq(IPauMidnightControllerLike.midnight_midnight.selector, bytes4(0x4ca576a5));
        assertEq(IDiamondMidnightController.midnight_midnight.selector, bytes4(0x4ca576a5));

        assertEq(IMidnightController.midnight_isCallbackAllowed.selector,        bytes4(0x5c0f4590));
        assertEq(ForeignController.midnight_isCallbackAllowed.selector,          bytes4(0x5c0f4590));
        assertEq(IDiamondMidnightController.midnight_isCallbackAllowed.selector, bytes4(0x5c0f4590));

        assertEq(IControllerProxyLike.proxy.selector,          bytes4(0xec556889));
        assertEq(ForeignController(address(0)).proxy.selector, bytes4(0xec556889));
        assertEq(IController.proxy.selector,                   bytes4(0xec556889));

        assertEq(IUSDSController.usds_usds.selector,         IDiamondUSDSController.usds_usds.selector);
        assertEq(IUSDSController.usds_vault.selector,        IDiamondUSDSController.usds_vault.selector);
        assertEq(IUSDSController.usds_mint.selector,         IDiamondUSDSController.usds_mint.selector);
        assertEq(IUSDSController.usds_burn.selector,         IDiamondUSDSController.usds_burn.selector);
        assertEq(IControllerAccessControlsLike.accessControls.selector, IController.accessControls.selector);
        assertEq(IAccessControlsLike.hasRole.selector,                  IAccessControl.hasRole.selector);
    }

}

abstract contract MidnightControllerChecksControllerTestBase is Test {

    bytes internal constant MIDNIGHT_ERROR  = "MidnightControllerChecks/controller-midnight";
    bytes internal constant MAKER_ERROR     = "MidnightControllerChecks/controller-maker-mode";
    bytes internal constant PROXY_ERROR     = "MidnightControllerChecks/controller-proxy";
    bytes internal constant USDS_ERROR      = "MidnightControllerChecks/controller-usds";
    bytes internal constant VAULT_ERROR     = "MidnightControllerChecks/controller-usds-vault";
    bytes internal constant AGENT_ERROR     = "MidnightControllerChecks/agent-not-allocator";

    MidnightControllerChecksHarness internal harness;

    function _expectMakerProbe(address controller, bytes4 midnightGetter) internal {
        vm.expectCall(controller, abi.encodeWithSelector(midnightGetter));
        vm.expectCall(
            controller,
            abi.encodeCall(IMidnightController.midnight_isCallbackAllowed, (bytes32(0), address(1), true))
        );
        vm.expectCall(controller, abi.encodeWithSelector(IControllerProxyLike.proxy.selector));
    }

    function _mockProxyGetterRevert(address controller, address proxy) internal {
        vm.mockCallRevert(
            controller,
            abi.encodeWithSelector(IControllerProxyLike.proxy.selector),
            abi.encode(proxy)
        );
    }

    function _mockProxyGetterTwoWords(address controller, address proxy) internal {
        vm.mockCall(
            controller,
            abi.encodeWithSelector(IControllerProxyLike.proxy.selector),
            abi.encode(proxy, uint256(0))
        );
    }

}

contract MidnightControllerChecksBaseControllerTest is MidnightControllerChecksControllerTestBase {

    function setUp() public {
        vm.createSelectFork("base");

        harness = new MidnightControllerChecksHarness();
    }

    function _foreignController(address midnight) internal returns (address) {
        return _foreignController(midnight, Base.ALM_PROXY);
    }

    function _foreignController(address midnight, address proxy) internal returns (address) {
        return address(new ForeignController(
            makeAddr("admin"),
            proxy,
            makeAddr("rateLimits"),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            midnight
        ));
    }

    function test_base_liveControllerFailsMidnightCheck() public {
        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireBaseMakerController(Base.ALM_CONTROLLER);
    }

    function test_base_liveControllerReportsRegistryProxy() public view {
        assertEq(harness.controllerProxy(Base.ALM_CONTROLLER), Base.ALM_PROXY);
    }

    function test_base_makerControllerOnOtherProxyFailsProxyCheck() public {
        address controller = _foreignController(MidnightControllerChecks.BASE_MIDNIGHT, makeAddr("otherProxy"));

        vm.expectRevert(PROXY_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_base_revertingProxyGetterFailsProxyCheck() public {
        address controller = _foreignController(MidnightControllerChecks.BASE_MIDNIGHT);

        _mockProxyGetterRevert(controller, Base.ALM_PROXY);

        vm.expectRevert(PROXY_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_base_twoWordProxyGetterFailsProxyCheck() public {
        address controller = _foreignController(MidnightControllerChecks.BASE_MIDNIGHT);

        _mockProxyGetterTwoWords(controller, Base.ALM_PROXY);

        vm.expectRevert(PROXY_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_base_takerOnlyControllerFailsMakerModeCheck() public {
        address controller = address(new MidnightGetterController(MidnightControllerChecks.BASE_MIDNIGHT));

        vm.expectRevert(MAKER_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_base_makerControllerOnOtherMidnightFailsMidnightCheck() public {
        address controller = _foreignController(MidnightControllerChecks.MAINNET_MIDNIGHT);

        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_base_mainnetGetterFailsMidnightCheck() public {
        address controller = _foreignController(MidnightControllerChecks.BASE_MIDNIGHT);

        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_base_makerControllerPasses() public {
        address controller = _foreignController(MidnightControllerChecks.BASE_MIDNIGHT);

        _expectMakerProbe(controller, IForeignControllerLike.midnight.selector);
        harness.requireBaseMakerController(controller);

        assertEq(address(ForeignController(controller).proxy()), Base.ALM_PROXY);
        assertFalse(ForeignController(controller).midnight_isCallbackAllowed(bytes32(0), address(1), true));
    }

}

contract MidnightControllerChecksMainnetControllerTest is MidnightControllerChecksControllerTestBase {

    address internal admin       = makeAddr("admin");
    address internal beaconAdmin = makeAddr("beaconAdmin");

    function setUp() public {
        vm.createSelectFork("mainnet");

        harness = new MidnightControllerChecksHarness();
    }

    function _diamondController(address midnight, bool makerMode) internal returns (address controller) {
        return _diamondController(midnight, makerMode, address(0));
    }

    function _diamondController(address midnight, bool makerMode, address proxy)
        internal returns (address controller)
    {
        Beacon     beacon  = new Beacon(beaconAdmin);
        PAUFactory factory = new PAUFactory(address(beacon));

        controller = factory.deployController(
            factory.deployAccessControls(admin),
            proxy == address(0) ? factory.deployALMProxy(admin) : proxy,
            factory.deployRateLimits(admin)
        );

        address facet = address(new MidnightFacet(midnight));

        vm.startPrank(beaconAdmin);
        if (makerMode) {
            BeaconConfig.setMidnightIntegration(address(beacon), facet);
        } else {
            IBeacon(address(beacon)).setIntegration(BeaconConfig.MIDNIGHT_INTEGRATION, _takerConfig(facet));
        }
        vm.stopPrank();

        bytes32[] memory integrationIds = new bytes32[](1);
        integrationIds[0] = BeaconConfig.MIDNIGHT_INTEGRATION;

        vm.prank(admin);
        IController(payable(controller)).updateIntegrations(integrationIds);
    }

    // The taker surface: the first ten wires of `BeaconConfig.setMidnightIntegration`.
    function _takerConfig(address facet) internal pure returns (IEnumerableIntegrations.Config memory) {
        IEnumerableIntegrations.Wire[] memory wires = new IEnumerableIntegrations.Wire[](10);

        wires[0] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_setMarketConfig.selector, IMidnightFacet.setMarketConfig.selector
        );
        wires[1] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_getMarketConfig.selector, IMidnightFacet.getMarketConfig.selector
        );
        wires[2] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_buy.selector, IMidnightFacet.buy.selector
        );
        wires[3] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_sell.selector, IMidnightFacet.sell.selector
        );
        wires[4] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_redeem.selector, IMidnightFacet.redeem.selector
        );
        wires[5] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_getBuyRateLimitKey.selector,
            IMidnightFacet.getBuyRateLimitKey.selector
        );
        wires[6] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_getSellRateLimitKey.selector,
            IMidnightFacet.getSellRateLimitKey.selector
        );
        wires[7] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_getRedeemRateLimitKey.selector,
            IMidnightFacet.getRedeemRateLimitKey.selector
        );
        wires[8] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_midnight.selector, IMidnightFacet.midnight.selector
        );
        wires[9] = IEnumerableIntegrations.Wire(
            IDiamondMidnightController.midnight_VERSION.selector, IFacet.VERSION.selector
        );

        return IEnumerableIntegrations.Config({ facet : facet, wires : wires });
    }

    function test_mainnet_liveControllerFailsMidnightCheck() public {
        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireMainnetMakerController(Ethereum.PAU_CONTROLLER);
    }

    function test_mainnet_liveControllerReportsRegistryProxy() public view {
        assertEq(harness.controllerProxy(Ethereum.PAU_CONTROLLER), Ethereum.PAU_PROXY);
    }

    function test_mainnet_liveControllerPassesUSDSCheck() public view {
        harness.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);

        assertEq(harness.controllerUSDS(Ethereum.PAU_CONTROLLER),      Ethereum.USDS);
        assertEq(harness.controllerUSDSVault(Ethereum.PAU_CONTROLLER), Ethereum.ALLOCATOR_GROVE_A_VAULT);
    }

    function test_mainnet_liveAgentPassesAllocatorCheck() public view {
        harness.requireAgentAllocator(Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT);

        assertTrue(
            IAccessControl(Ethereum.PAU_ACCESS_CONTROLS).hasRole(
                MidnightControllerChecks.ALLOCATOR_ROLE, Ethereum.PAU_ADMINISTERED_AGENT
            )
        );
    }

    function test_mainnet_otherUSDSFailsUSDSCheck() public {
        vm.mockCall(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IUSDSController.usds_usds.selector),
            abi.encode(makeAddr("otherUSDS"))
        );

        vm.expectRevert(USDS_ERROR);
        harness.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);
    }

    function test_mainnet_otherVaultFailsVaultCheck() public {
        vm.mockCall(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IUSDSController.usds_vault.selector),
            abi.encode(makeAddr("otherVault"))
        );

        vm.expectRevert(VAULT_ERROR);
        harness.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);
    }

    function test_mainnet_revertingUSDSGetterFailsUSDSCheck() public {
        vm.mockCallRevert(
            Ethereum.PAU_CONTROLLER, abi.encodeWithSelector(IUSDSController.usds_usds.selector), ""
        );

        assertEq(harness.controllerUSDS(Ethereum.PAU_CONTROLLER), address(0));

        vm.expectRevert(USDS_ERROR);
        harness.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);
    }

    function test_mainnet_twoWordVaultGetterFailsVaultCheck() public {
        vm.mockCall(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IUSDSController.usds_vault.selector),
            abi.encode(Ethereum.ALLOCATOR_GROVE_A_VAULT, uint256(0))
        );

        assertEq(harness.controllerUSDSVault(Ethereum.PAU_CONTROLLER), address(0));

        vm.expectRevert(VAULT_ERROR);
        harness.requireMainnetUSDSController(Ethereum.PAU_CONTROLLER);
    }

    function test_mainnet_controllerWithoutUSDSFacetFailsUSDSCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, true);

        vm.expectRevert(USDS_ERROR);
        harness.requireMainnetUSDSController(controller);
    }

    function test_mainnet_agentWithoutRoleFailsAllocatorCheck() public {
        vm.expectRevert(AGENT_ERROR);
        harness.requireAgentAllocator(Ethereum.PAU_CONTROLLER, makeAddr("otherAgent"));
    }

    function test_mainnet_revertingAccessControlsFailsAllocatorCheck() public {
        vm.mockCallRevert(
            Ethereum.PAU_CONTROLLER,
            abi.encodeWithSelector(IControllerAccessControlsLike.accessControls.selector),
            ""
        );

        assertFalse(harness.isAgentAllocator(Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT));

        vm.expectRevert(AGENT_ERROR);
        harness.requireAgentAllocator(Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT);
    }

    function test_mainnet_revertingHasRoleFailsAllocatorCheck() public {
        vm.mockCallRevert(
            Ethereum.PAU_ACCESS_CONTROLS, abi.encodeWithSelector(IAccessControlsLike.hasRole.selector), ""
        );

        vm.expectRevert(AGENT_ERROR);
        harness.requireAgentAllocator(Ethereum.PAU_CONTROLLER, Ethereum.PAU_ADMINISTERED_AGENT);
    }

    function test_mainnet_makerControllerOnOtherProxyFailsProxyCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, true);

        assertNotEq(IController(payable(controller)).proxy(), Ethereum.PAU_PROXY);

        vm.expectRevert(PROXY_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_mainnet_revertingProxyGetterFailsProxyCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, true);

        _mockProxyGetterRevert(controller, Ethereum.PAU_PROXY);

        vm.expectRevert(PROXY_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_mainnet_twoWordProxyGetterFailsProxyCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, true);

        _mockProxyGetterTwoWords(controller, Ethereum.PAU_PROXY);

        vm.expectRevert(PROXY_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_mainnet_takerOnlyControllerFailsMakerModeCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, false);

        assertEq(
            IDiamondMidnightController(controller).midnight_midnight(),
            MidnightControllerChecks.MAINNET_MIDNIGHT
        );

        vm.expectRevert(MAKER_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_mainnet_makerControllerOnOtherMidnightFailsMidnightCheck() public {
        address controller = _diamondController(MidnightControllerChecks.BASE_MIDNIGHT, true);

        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireMainnetMakerController(controller);
    }

    function test_mainnet_baseGetterFailsMidnightCheck() public {
        address controller = _diamondController(MidnightControllerChecks.MAINNET_MIDNIGHT, true);

        vm.expectRevert(MIDNIGHT_ERROR);
        harness.requireBaseMakerController(controller);
    }

    function test_mainnet_makerControllerPasses() public {
        address controller = _diamondController(
            MidnightControllerChecks.MAINNET_MIDNIGHT, true, Ethereum.PAU_PROXY
        );

        _expectMakerProbe(controller, IPauMidnightControllerLike.midnight_midnight.selector);
        harness.requireMainnetMakerController(controller);

        assertEq(IController(payable(controller)).proxy(), Ethereum.PAU_PROXY);
        assertFalse(
            IDiamondMidnightController(controller).midnight_isCallbackAllowed(bytes32(0), address(1), true)
        );
    }

}
