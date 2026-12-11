// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test }   from "../../../lib/forge-std/src/Test.sol";
import { VmSafe } from "../../../lib/forge-std/src/Vm.sol";

import {
    ReentrancyGuard
} from "../../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import { IAdministeredAgent }  from "../../../src/interfaces/IAdministeredAgent.sol";
import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";
import { IUSDSController }     from "../../../src/interfaces/IUSDSController.sol";

import { CALLBACK_SUCCESS, CollateralParams, Market } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightBaseStrategy }      from "../../../src/strategies/MidnightBaseStrategy.sol";
import { ProxyUSDSMintFillStrategy } from "../../../src/strategies/ProxyUSDSMintFillStrategy.sol";

import { MockAdministeredAgent }  from "../../mocks/MockAdministeredAgent.sol";
import { MockMidnight }           from "../../mocks/MockMidnight.sol";
import { MockMidnightController } from "../../mocks/MockMidnightController.sol";
import { MockRateLimits }         from "../../mocks/MockRateLimits.sol";
import { MockUSDSController }     from "../../mocks/MockUSDSController.sol";
import { ReentrantToken }         from "../../mocks/ReentrantToken.sol";

import { MidnightPricing } from "../../utils/MidnightPricing.sol";
import { OpcodeScan }      from "../../utils/OpcodeScan.sol";

contract ProxyUSDSMintFillStrategyTestBase is Test {

    uint16 internal constant TICK_99        = 4384;
    uint16 internal constant TICK_98        = 4152;
    uint16 internal constant CONTINUOUS_FEE = 1_00_00;
    uint16 internal constant MIN_BUY_YIELD  = 1_00;
    uint16 internal constant MAX_SELL_YIELD = 10_00;

    uint256 internal constant MAX_OFFER_SIZE = 1_000_000e6;
    uint256 internal constant FILL_UNITS     = 1_000e6;
    uint256 internal constant STAGED         = 7_000e6;

    address internal admin    = makeAddr("admin");
    address internal proxy    = makeAddr("proxy");
    address internal attacker = makeAddr("attacker");
    address internal vault    = makeAddr("vault");

    MockMidnight          internal midnight;
    ReentrantToken        internal usds;
    MockRateLimits        internal rateLimits;
    MockUSDSController    internal controller;
    MockAdministeredAgent internal agent;

    ProxyUSDSMintFillStrategy internal strategy;

    uint256 internal marketMaturity;

    function setUp() public virtual {
        midnight   = new MockMidnight();
        usds       = new ReentrantToken();
        rateLimits = new MockRateLimits();
        controller = new MockUSDSController(proxy, address(midnight), rateLimits, usds, vault);
        agent      = new MockAdministeredAgent(admin);

        strategy = new ProxyUSDSMintFillStrategy(
            address(midnight), proxy, address(controller), address(agent), address(usds)
        );

        vm.prank(admin);
        agent.setActor(address(strategy), true);

        controller.setOperator(address(agent), true);

        marketMaturity = block.timestamp + 180 days;

        _setMarketConfig(_marketId(), address(usds));

        rateLimits.setRateLimitData(_strategyBuyKey(),  MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_strategySellKey(), MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_buyKey(),          MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_sellKey(),         MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_mintKey(),         MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_burnKey(),         MAX_OFFER_SIZE);

        usds.mint(proxy, STAGED);

        vm.prank(proxy);
        usds.approve(address(controller), type(uint256).max);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _marketFor(address loanToken) internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : address(midnight),
            loanToken        : loanToken,
            collateralParams : new CollateralParams[](0),
            maturity         : marketMaturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _market() internal view returns (Market memory) {
        return _marketFor(address(usds));
    }

    function _marketId() internal view returns (bytes32) {
        return MidnightIdLib.toId(_market());
    }

    function _buyKey() internal view returns (bytes32) {
        return controller.getBuyRateLimitKey(_marketId());
    }

    function _sellKey() internal view returns (bytes32) {
        return controller.getSellRateLimitKey(_marketId());
    }

    function _strategyBuyKey() internal view returns (bytes32) {
        return controller.getStrategyBuyRateLimitKey(address(strategy), _marketId());
    }

    function _strategySellKey() internal view returns (bytes32) {
        return controller.getStrategySellRateLimitKey(address(strategy), _marketId());
    }

    function _mintKey() internal view returns (bytes32) {
        return controller.LIMIT_USDS_MINT();
    }

    function _burnKey() internal view returns (bytes32) {
        return controller.LIMIT_USDS_BURN();
    }

    function _limit(bytes32 key) internal view returns (uint256) {
        return rateLimits.getCurrentRateLimit(key);
    }

    function _setMarketConfig(bytes32 marketId, address loanToken) internal {
        controller.setMarketConfig(
            marketId,
            MockMidnightController.MarketConfig({
                maxBuyTick       : TICK_99,
                minSellTick      : TICK_98,
                minBuyYield      : MIN_BUY_YIELD,
                maxSellYield     : MAX_SELL_YIELD,
                maxContinuousFee : CONTINUOUS_FEE,
                maxLossFactor    : 0,
                maxMakeOfferSize : uint128(MAX_OFFER_SIZE),
                maturity         : uint64(marketMaturity),
                loanToken        : loanToken
            })
        );
    }

    function _honestAssets(uint256 units) internal view returns (uint256) {
        return units * controller.maxFillPrice(_marketId()) / MidnightPricing.WAD;
    }

    function _honestSellAssets(uint256 units, uint256 pendingFee)
        internal view returns (uint256)
    {
        uint256 floor = controller.minSellFillPrice(_marketId(), units, pendingFee);

        return (units * floor + MidnightPricing.WAD - 1) / MidnightPricing.WAD;
    }

    function _onBuy(uint256 assets, uint256 units, uint256 pendingFee) internal returns (bytes32) {
        vm.prank(address(midnight));
        return strategy.onBuy(_marketId(), _market(), assets, units, pendingFee, proxy, new bytes(0));
    }

    function _onBuy(uint256 assets, uint256 units) internal returns (bytes32) {
        return _onBuy(assets, units, 0);
    }

    function _pay(uint256 assets) internal {
        usds.mint(address(strategy), assets);
    }

    function _onSellPaid(uint256 assets, uint256 units, uint256 pendingFee)
        internal returns (bytes32)
    {
        vm.prank(address(midnight));
        return strategy.onSell(
            _marketId(), _market(), assets, units, pendingFee, proxy, address(strategy), new bytes(0)
        );
    }

    function _onSell(uint256 assets, uint256 units, uint256 pendingFee)
        internal returns (bytes32)
    {
        _pay(assets);

        return _onSellPaid(assets, units, pendingFee);
    }

    function _balance(address account) internal view returns (uint256) {
        return usds.balanceOf(account);
    }

    function _allowance(address spender) internal view returns (uint256) {
        return usds.allowance(address(strategy), spender);
    }

    function _relayed(bytes memory controllerCall) internal view returns (bytes memory) {
        return abi.encodeCall(IAdministeredAgent.call, (address(controller), controllerCall));
    }

    function _expectMint(uint256 amount, uint64 count) internal {
        vm.expectCall(
            address(controller), abi.encodeCall(IUSDSController.usds_mint, (amount)), count
        );
        vm.expectCall(
            address(agent), _relayed(abi.encodeCall(IUSDSController.usds_mint, (amount))), count
        );
    }

    function _expectBurn(uint256 amount, uint64 count) internal {
        vm.expectCall(
            address(controller), abi.encodeCall(IUSDSController.usds_burn, (amount)), count
        );
        vm.expectCall(
            address(agent), _relayed(abi.encodeCall(IUSDSController.usds_burn, (amount))), count
        );
    }

    function _expectNoAgentCall() internal {
        vm.expectCall(address(agent), abi.encodeWithSelector(IAdministeredAgent.call.selector), 0);
    }

    function _expectFundFill(bool buy, uint256 assets, uint256 units, uint256 fee, uint64 count)
        internal
    {
        vm.expectCall(
            address(controller),
            abi.encodeCall(
                IMidnightController.midnight_fundFill, (_marketId(), buy, assets, units, fee)
            ),
            count
        );
    }

    function _expectNoFundFill() internal {
        vm.expectCall(
            address(controller),
            abi.encodeWithSelector(IMidnightController.midnight_fundFill.selector),
            0
        );
    }

    function _strategyCalls(VmSafe.AccountAccess[] memory accesses)
        internal view returns (bytes4[] memory selectors)
    {
        selectors = new bytes4[](accesses.length);

        uint256 count;

        for (uint256 i; i < accesses.length; ++i) {
            VmSafe.AccountAccess memory access = accesses[i];

            if (access.kind != VmSafe.AccountAccessKind.Call || access.reverted) continue;

            bool controllerCall = access.account == address(controller)
                && (access.accessor == address(strategy) || access.accessor == address(agent));

            bool tokenCall = access.account == address(usds) && access.accessor == address(strategy);

            if (controllerCall || tokenCall) selectors[count++] = bytes4(access.data);
        }

        assembly { mstore(selectors, count) }
    }

}

contract ProxyUSDSMintFillStrategyTest is ProxyUSDSMintFillStrategyTestBase {

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    function test_constructor() external view {
        assertEq(strategy.midnight(),   address(midnight));
        assertEq(strategy.proxy(),      proxy);
        assertEq(strategy.controller(), address(controller));
        assertEq(strategy.agent(),      address(agent));
        assertEq(strategy.usds(),       address(usds));
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        new ProxyUSDSMintFillStrategy(
            address(0), proxy, address(controller), address(agent), address(usds)
        );
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        new ProxyUSDSMintFillStrategy(
            address(midnight), address(0), address(controller), address(agent), address(usds)
        );
    }

    function test_constructor_zeroController() external {
        vm.expectRevert(ProxyUSDSMintFillStrategy.ZeroController.selector);
        new ProxyUSDSMintFillStrategy(
            address(midnight), proxy, address(0), address(agent), address(usds)
        );
    }

    function test_constructor_zeroAgent() external {
        vm.expectRevert(ProxyUSDSMintFillStrategy.ZeroAgent.selector);
        new ProxyUSDSMintFillStrategy(
            address(midnight), proxy, address(controller), address(0), address(usds)
        );
    }

    function test_constructor_zeroUSDS() external {
        vm.expectRevert(ProxyUSDSMintFillStrategy.ZeroUSDS.selector);
        new ProxyUSDSMintFillStrategy(
            address(midnight), proxy, address(controller), address(agent), address(0)
        );
    }

    function test_containsNoCodeBorrowingOpcode() external view {
        uint256[256] memory counts = OpcodeScan.count(address(strategy));

        assertEq(counts[0xF0], 0, "CREATE present");
        assertEq(counts[0xF2], 0, "CALLCODE present");
        assertEq(counts[0xF4], 0, "DELEGATECALL present");
        assertEq(counts[0xF5], 0, "CREATE2 present");
        assertEq(counts[0xFF], 0, "SELFDESTRUCT present");

        assertGt(counts[0xF1], 0, "no CALL, scan is vacuous");
    }

    function test_strategyIsNotAControllerOperator() external {
        assertFalse(controller.isOperator(address(strategy)));

        _onBuy(_honestAssets(FILL_UNITS), FILL_UNITS);
    }

    /**********************************************************************************************/
    /*** Guards                                                                                 ***/
    /**********************************************************************************************/

    function test_onBuy_notMidnight() external {
        _expectNoAgentCall();

        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onBuy(_marketId(), _market(), 1, FILL_UNITS, 0, proxy, new bytes(0));
    }

    function test_onBuy_buyerNotProxy() external {
        _expectNoAgentCall();

        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        vm.prank(address(midnight));
        strategy.onBuy(_marketId(), _market(), 1, FILL_UNITS, 0, attacker, new bytes(0));
    }

    function test_onSell_notMidnight() external {
        _expectNoAgentCall();

        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        strategy.onSell(
            _marketId(), _market(), 1, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );
    }

    function test_onSell_sellerNotProxy() external {
        _expectNoAgentCall();

        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        vm.prank(address(midnight));
        strategy.onSell(
            _marketId(), _market(), 1, FILL_UNITS, 0, attacker, address(strategy), new bytes(0)
        );
    }

    function test_onSell_receiverNotStrategy() external {
        _expectNoAgentCall();

        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        vm.prank(address(midnight));
        strategy.onSell(_marketId(), _market(), 1, FILL_UNITS, 0, proxy, proxy, new bytes(0));
    }

    function test_onBuy_invalidLoanToken() external {
        ReentrantToken other = new ReentrantToken();

        Market memory market   = _marketFor(address(other));
        bytes32       marketId = MidnightIdLib.toId(market);

        _setMarketConfig(marketId, address(other));

        _expectNoAgentCall();
        _expectNoFundFill();

        vm.expectRevert(ProxyUSDSMintFillStrategy.InvalidLoanToken.selector);
        vm.prank(address(midnight));
        strategy.onBuy(marketId, market, 1e6, FILL_UNITS, 0, proxy, new bytes(0));

        assertEq(controller.minted(), 0);
    }

    function test_onSell_invalidLoanToken() external {
        ReentrantToken other = new ReentrantToken();

        Market memory market   = _marketFor(address(other));
        bytes32       marketId = MidnightIdLib.toId(market);

        other.mint(address(strategy), 1e6);

        _expectNoAgentCall();
        _expectNoFundFill();

        vm.expectRevert(ProxyUSDSMintFillStrategy.InvalidLoanToken.selector);
        vm.prank(address(midnight));
        strategy.onSell(
            marketId, market, 1e6, FILL_UNITS, 0, proxy, address(strategy), new bytes(0)
        );

        assertEq(controller.burned(), 0);
    }

    /**********************************************************************************************/
    /*** Buy                                                                                    ***/
    /**********************************************************************************************/

    function test_onBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _expectMint(assets, 1);
        _expectBurn(assets, 0);
        _expectFundFill(true, assets, FILL_UNITS, 0, 1);

        assertEq(_onBuy(assets, FILL_UNITS), CALLBACK_SUCCESS);

        assertEq(controller.minted(),   assets);
        assertEq(_balance(proxy),       STAGED);
        assertEq(_balance(address(strategy)), assets);

        assertEq(_allowance(address(midnight)), assets);
        assertEq(_allowance(proxy),             0);

        assertEq(_limit(_mintKey()),        MAX_OFFER_SIZE - assets);
        assertEq(_limit(_burnKey()),        MAX_OFFER_SIZE);
        assertEq(_limit(_strategyBuyKey()), MAX_OFFER_SIZE - assets);
        assertEq(_limit(_buyKey()),         MAX_OFFER_SIZE - assets);
    }

    function test_onBuy_callOrder() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.startStateDiffRecording();

        _onBuy(assets, FILL_UNITS);

        bytes4[] memory calls = _strategyCalls(vm.stopAndReturnStateDiff());

        assertEq(calls.length, 3);
        assertEq(calls[0], IUSDSController.usds_mint.selector);
        assertEq(calls[1], IMidnightController.midnight_fundFill.selector);
        assertEq(calls[2], usds.approve.selector);
    }

    function test_onBuy_mintsFreshWithoutStagedBalance() external {
        vm.prank(proxy);
        usds.transfer(attacker, STAGED);

        uint256 assets = _honestAssets(FILL_UNITS);

        _onBuy(assets, FILL_UNITS);

        assertEq(_balance(proxy),             0);
        assertEq(_balance(address(strategy)), assets);
        assertEq(controller.minted(),         assets);
    }

    function test_onBuy_forwardsPendingFee() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _expectFundFill(true, assets, FILL_UNITS, 7, 1);

        _onBuy(assets, FILL_UNITS, 7);
    }

    function test_settleMakerBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        bytes32 result = midnight.settleMakerBuy(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, proxy
        );

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(_balance(proxy),               STAGED);
        assertEq(_balance(address(midnight)),   assets);
        assertEq(_balance(address(strategy)),   0);
        assertEq(_allowance(address(midnight)), 0);
        assertEq(controller.minted(),           assets);
    }

    function test_onBuy_strategyNotActor() external {
        vm.prank(admin);
        agent.setActor(address(strategy), false);

        uint256 assets = _honestAssets(FILL_UNITS);


        _expectNoFundFill();


        vm.expectRevert(MockAdministeredAgent.NotActor.selector);

        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_agentNotAllocator() external {
        controller.setOperator(address(agent), false);

        uint256 assets = _honestAssets(FILL_UNITS);


        _expectNoFundFill();


        vm.expectRevert("MockUSDSController/not-operator");

        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_zeroMintLimit() external {
        rateLimits.setRateLimitData(_mintKey(), 0);

        uint256 assets = _honestAssets(FILL_UNITS);


        _expectNoFundFill();


        vm.expectRevert("RateLimits/zero-maxAmount");

        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_mintAboveLimit() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        rateLimits.setRateLimitData(_mintKey(), assets - 1);

        _expectNoFundFill();

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_fundFillRevertUndoesTheMint() external {
        rateLimits.setRateLimitData(_strategyBuyKey(), 0);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectMint(assets, 1);

        vm.expectRevert("RateLimits/zero-maxAmount");
        _onBuy(assets, FILL_UNITS);

        assertEq(controller.minted(), 0);
        assertEq(_balance(proxy),     STAGED);
        assertEq(_limit(_mintKey()),  MAX_OFFER_SIZE);
    }

    function test_onBuy_priceAboveCeilingRevertsAfterMint() external {
        uint256 assets = _honestAssets(FILL_UNITS) + 1;

        _expectMint(assets, 1);

        vm.expectRevert("MockMidnightController/fill-price-too-high");
        _onBuy(assets, FILL_UNITS);

        assertEq(controller.minted(), 0);
        assertEq(_balance(proxy),     STAGED);
    }

    function test_onBuy_zeroAssetsReachController() external {
        _expectMint(0, 1);
        _expectFundFill(true, 0, FILL_UNITS, 0, 1);

        vm.expectRevert("MockMidnightController/zero-assets");
        _onBuy(0, FILL_UNITS);
    }

    function test_onBuy_allowanceIsSetNotAccumulated() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _onBuy(assets, FILL_UNITS);

        assertEq(_allowance(address(midnight)), assets);

        _onBuy(assets / 2, FILL_UNITS / 2);

        assertEq(_allowance(address(midnight)), assets / 2);
    }

    /**********************************************************************************************/
    /*** Sell                                                                                   ***/
    /**********************************************************************************************/

    function test_onSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _expectFundFill(false, assets, FILL_UNITS, 0, 1);
        _expectBurn(assets, 1);
        _expectMint(assets, 0);

        assertEq(_onSell(assets, FILL_UNITS, 0), CALLBACK_SUCCESS);

        assertEq(controller.burned(),         assets);
        assertEq(_balance(proxy),             STAGED);
        assertEq(_balance(address(strategy)), 0);

        assertEq(_allowance(address(midnight)), 0);
        assertEq(_allowance(proxy),             0);

        assertEq(_limit(_burnKey()),         MAX_OFFER_SIZE - assets);
        assertEq(_limit(_mintKey()),         MAX_OFFER_SIZE);
        assertEq(_limit(_strategySellKey()), MAX_OFFER_SIZE - assets);
        assertEq(_limit(_sellKey()),         MAX_OFFER_SIZE - assets);
    }

    function test_onSell_callOrder() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);

        vm.startStateDiffRecording();

        _onSellPaid(assets, FILL_UNITS, 0);

        bytes4[] memory calls = _strategyCalls(vm.stopAndReturnStateDiff());

        assertEq(calls.length, 3);
        assertEq(calls[0], usds.approve.selector);
        assertEq(calls[1], IMidnightController.midnight_fundFill.selector);
        assertEq(calls[2], IUSDSController.usds_burn.selector);
    }

    function test_settleMakerSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        usds.mint(address(midnight), assets);

        bytes32 result = midnight.settleMakerSell(
            address(strategy), _marketId(), _market(), assets, FILL_UNITS, 0, proxy, address(strategy)
        );

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(_balance(proxy),             STAGED);
        assertEq(_balance(address(midnight)), 0);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(proxy),           0);
        assertEq(controller.burned(),         assets);
    }

    function test_onSell_burnsTheWholeBalance() external {
        uint256 assets   = _honestSellAssets(FILL_UNITS, 0);
        uint256 donation = 123e6;

        _pay(donation);

        _expectFundFill(false, assets, FILL_UNITS, 0, 1);
        _expectBurn(assets + donation, 1);

        assertEq(_onSell(assets, FILL_UNITS, 0), CALLBACK_SUCCESS);

        assertEq(controller.burned(),         assets + donation);
        assertEq(_balance(proxy),             STAGED);
        assertEq(_balance(address(strategy)), 0);

        assertEq(_limit(_burnKey()), MAX_OFFER_SIZE - assets - donation);
        assertEq(_limit(_sellKey()), MAX_OFFER_SIZE - assets - donation);
    }

    function test_onSell_pendingFeeIsForwarded() external {
        uint256 pendingFee = FILL_UNITS / 100;
        uint256 assets     = _honestSellAssets(FILL_UNITS, pendingFee);

        _expectFundFill(false, assets, FILL_UNITS, pendingFee, 1);

        assertEq(_onSell(assets, FILL_UNITS, pendingFee), CALLBACK_SUCCESS);
    }

    function test_onSell_strategyNotActor() external {
        vm.prank(admin);
        agent.setActor(address(strategy), false);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);

        vm.expectRevert(MockAdministeredAgent.NotActor.selector);
        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_agentNotAllocator() external {
        controller.setOperator(address(agent), false);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);

        vm.expectRevert("MockUSDSController/not-operator");
        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_burnRevertRevertsTheSell() external {
        rateLimits.setRateLimitData(_burnKey(), 0);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);

        _expectFundFill(false, assets, FILL_UNITS, 0, 1);

        vm.expectRevert("RateLimits/zero-maxAmount");
        _onSellPaid(assets, FILL_UNITS, 0);

        assertEq(_balance(address(strategy)), assets);
        assertEq(_balance(proxy),             STAGED);
        assertEq(_limit(_sellKey()),          MAX_OFFER_SIZE);
    }

    function test_onSell_burnAboveLimit() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        rateLimits.setRateLimitData(_burnKey(), assets - 1);

        _pay(assets);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_fundFillRevertBubbles() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets - 1);

        _expectBurn(assets - 1, 0);

        vm.expectRevert("MockMidnightController/proceeds-below-reported");
        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_zeroAssetsReachController() external {
        _expectFundFill(false, 0, FILL_UNITS, 0, 1);
        _expectNoAgentCall();

        vm.expectRevert("MockMidnightController/zero-assets");
        _onSellPaid(0, FILL_UNITS, 0);
    }

    function test_buyThenSell_roundTrip() external {
        uint256 buyAssets  = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS, 0);

        midnight.settleMakerBuy(address(strategy), _marketId(), _market(), buyAssets, FILL_UNITS, proxy);

        usds.mint(address(midnight), sellAssets);

        midnight.settleMakerSell(
            address(strategy), _marketId(), _market(), sellAssets, FILL_UNITS, 0, proxy, address(strategy)
        );

        assertEq(_balance(proxy),             STAGED);
        assertEq(_balance(address(strategy)), 0);

        assertEq(controller.minted(), buyAssets);
        assertEq(controller.burned(), sellAssets);

        assertEq(_limit(_mintKey()), MAX_OFFER_SIZE - buyAssets);
        assertEq(_limit(_burnKey()), MAX_OFFER_SIZE - sellAssets);
    }

    /**********************************************************************************************/
    /*** Reentrancy                                                                             ***/
    /**********************************************************************************************/

    function test_onSell_reentrantFromOnBuyApprove() external {
        uint256 assets     = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS, 0);

        bytes memory onSellCallData = abi.encodeCall(
            MidnightBaseStrategy.onSell,
            (_marketId(), _market(), sellAssets, FILL_UNITS, 0, proxy, address(strategy), new bytes(0))
        );

        usds.armApprove(
            address(midnight), abi.encodeCall(MockMidnight.relay, (address(strategy), onSellCallData))
        );

        assertEq(_onBuy(assets, FILL_UNITS), CALLBACK_SUCCESS);

        assertTrue(usds.innerAttempted());
        assertFalse(usds.innerSucceeded());

        assertEq(
            bytes4(usds.innerError()),
            ReentrancyGuard.ReentrancyGuardReentrantCall.selector
        );

        assertEq(controller.burned(), 0);
    }

    /**********************************************************************************************/
    /*** Rescue                                                                                 ***/
    /**********************************************************************************************/

    function test_rescue() external {
        _pay(123e6);

        vm.expectEmit(address(strategy));
        emit MidnightBaseStrategy.Rescued(address(usds), 123e6);

        vm.prank(attacker);
        strategy.rescue(address(usds));

        assertEq(_balance(address(strategy)), 0);
        assertEq(_balance(proxy),             STAGED + 123e6);
    }

    function test_rescue_nothingToRescue() external {
        vm.expectRevert(MidnightBaseStrategy.NothingToRescue.selector);
        strategy.rescue(address(usds));
    }

    /**********************************************************************************************/
    /*** Fuzz                                                                                   ***/
    /**********************************************************************************************/

    function testFuzz_onBuy(uint256 units, uint256 assets, uint256 pendingFee) external {
        units  = bound(units,  1e6, MAX_OFFER_SIZE);
        assets = bound(assets, 1,   _honestAssets(units));

        _expectMint(assets, 1);
        _expectFundFill(true, assets, units, pendingFee, 1);

        assertEq(_onBuy(assets, units, pendingFee), CALLBACK_SUCCESS);

        assertEq(controller.minted(),           assets);
        assertEq(_balance(proxy),               STAGED);
        assertEq(_balance(address(strategy)),   assets);
        assertEq(_allowance(address(midnight)), assets);

        assertEq(_limit(_mintKey()), MAX_OFFER_SIZE - assets);
    }

    function testFuzz_onSell(
        uint256 units,
        uint256 pendingFee,
        uint256 premium,
        uint256 donation
    )
        external
    {
        units      = bound(units,      1e6, MAX_OFFER_SIZE / 2);
        pendingFee = bound(pendingFee, 0,   units / 100);
        donation   = bound(donation,   0,   units / 100);

        uint256 assets = _honestSellAssets(units, pendingFee) + bound(premium, 0, units / 100);

        _pay(donation);

        _expectFundFill(false, assets, units, pendingFee, 1);
        _expectBurn(assets + donation, 1);

        assertEq(_onSell(assets, units, pendingFee), CALLBACK_SUCCESS);

        assertEq(controller.burned(),         assets + donation);
        assertEq(_balance(proxy),             STAGED);
        assertEq(_balance(address(strategy)), 0);
        assertEq(_allowance(proxy),           0);

        assertEq(_limit(_burnKey()), MAX_OFFER_SIZE - assets - donation);
    }

}
