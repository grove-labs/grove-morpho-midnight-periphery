// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IAccessControl } from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";

import {
    IAccessControlEnumerable
} from "../../../lib/openzeppelin-contracts/contracts/access/extensions/IAccessControlEnumerable.sol";

import { IERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { IERC4626 } from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import {
    ReentrancyGuard
} from "../../../lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";

import {
    ERC4626Mock
} from "../../../lib/openzeppelin-contracts/contracts/mocks/token/ERC4626Mock.sol";

import { IMidnightController } from "../../../src/interfaces/IMidnightController.sol";

import { CALLBACK_SUCCESS, CollateralParams, Market } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightIdLib } from "../../../src/midnight/MidnightIdLib.sol";

import { MidnightBaseStrategy } from "../../../src/strategies/MidnightBaseStrategy.sol";

import { MockERC4626Controller }  from "../../mocks/MockERC4626Controller.sol";
import { MockMidnight }           from "../../mocks/MockMidnight.sol";
import { MockMidnightController } from "../../mocks/MockMidnightController.sol";
import { MockRateLimits }         from "../../mocks/MockRateLimits.sol";
import { ReentrantToken }         from "../../mocks/ReentrantToken.sol";

import { MidnightPricing } from "../../utils/MidnightPricing.sol";
import { OpcodeScan }      from "../../utils/OpcodeScan.sol";

interface IERC4626FillStrategy {

    event VaultSet(bytes32 indexed marketId, address indexed vault);

    error VaultAssetMismatch();
    error VaultNotSet();
    error ZeroAdmin();
    error ZeroController();

    function controller() external view returns (address);

    function midnight() external view returns (address);

    function proxy() external view returns (address);

    function vaultOf(bytes32 marketId) external view returns (address);

    function setVault(bytes32 marketId, address vault) external;

}

abstract contract ProxyERC4626FillStrategyTestBase is Test {

    uint16 internal constant TICK_99        = 4384;
    uint16 internal constant TICK_98        = 4152;
    uint16 internal constant CONTINUOUS_FEE = 1_00_00;
    uint16 internal constant MIN_BUY_YIELD  = 1_00;
    uint16 internal constant MAX_SELL_YIELD = 10_00;

    uint256 internal constant MAX_OFFER_SIZE = 1_000_000e6;
    uint256 internal constant FILL_UNITS     = 1_000e6;

    address internal admin    = makeAddr("admin");
    address internal proxy    = makeAddr("proxy");
    address internal attacker = makeAddr("attacker");

    MockMidnight          internal midnight;
    ReentrantToken        internal loanToken;
    MockRateLimits        internal rateLimits;
    MockERC4626Controller internal controller;
    ERC4626Mock           internal vault;

    address internal strategy;

    uint256 internal marketMaturity;

    /**********************************************************************************************/
    /*** Controller hooks                                                                       ***/
    /**********************************************************************************************/

    function _beforeDeploy() internal virtual {}

    function _deployStrategy(
        address admin_,
        address midnight_,
        address proxy_,
        address controller_
    ) internal virtual returns (address);

    function _afterDeploy() internal virtual {}

    function _controllerOperator() internal view virtual returns (address);

    function _withdrawCall(address vault_, uint256 amount, uint256 maxSharesIn)
        internal pure virtual returns (bytes memory);

    function _depositCall(address vault_, uint256 amount, uint256 minSharesOut)
        internal pure virtual returns (bytes memory);

    function _expectControllerCall(bytes memory controllerCall, uint64 count) internal virtual {
        vm.expectCall(address(controller), controllerCall, count);
    }

    /**********************************************************************************************/
    /*** Setup                                                                                  ***/
    /**********************************************************************************************/

    function setUp() public virtual {
        midnight   = new MockMidnight();
        loanToken  = new ReentrantToken();
        rateLimits = new MockRateLimits();
        controller = new MockERC4626Controller(proxy, address(midnight), rateLimits);
        vault      = new ERC4626Mock(address(loanToken));

        marketMaturity = block.timestamp + 180 days;

        midnight.setLoanToken(_marketId(), address(loanToken));

        _beforeDeploy();

        strategy = _deployStrategy(admin, address(midnight), proxy, address(controller));

        _afterDeploy();

        controller.setOperator(_controllerOperator(), true);

        _setMarketConfig(_marketId());

        rateLimits.setRateLimitData(_strategyBuyKey(),  MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_strategySellKey(), MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_buyKey(),          MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_sellKey(),         MAX_OFFER_SIZE);

        rateLimits.setRateLimitData(_depositKey(),  MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(_withdrawKey(), MAX_OFFER_SIZE);

        loanToken.mint(proxy, MAX_OFFER_SIZE);

        vm.startPrank(proxy);
        loanToken.approve(address(controller), type(uint256).max);
        loanToken.approve(address(vault), MAX_OFFER_SIZE);
        vault.deposit(MAX_OFFER_SIZE, proxy);
        vm.stopPrank();

        vm.prank(admin);
        _strategy().setVault(_marketId(), address(vault));
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _strategy() internal view returns (IERC4626FillStrategy) {
        return IERC4626FillStrategy(strategy);
    }

    function _marketAt(uint256 maturity) internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : address(midnight),
            loanToken        : address(loanToken),
            collateralParams : new CollateralParams[](0),
            maturity         : maturity,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _market() internal view returns (Market memory) {
        return _marketAt(marketMaturity);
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
        return controller.getStrategyBuyRateLimitKey(strategy, _marketId());
    }

    function _strategySellKey() internal view returns (bytes32) {
        return controller.getStrategySellRateLimitKey(strategy, _marketId());
    }

    function _depositKey() internal view returns (bytes32) {
        return controller.getDepositRateLimitKey(address(vault));
    }

    function _withdrawKey() internal view returns (bytes32) {
        return controller.getWithdrawRateLimitKey(address(vault));
    }

    function _setMarketConfig(bytes32 marketId) internal {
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
                loanToken        : address(loanToken)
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

    function _onBuy(uint256 assets, uint256 units) internal returns (bytes32) {
        vm.prank(address(midnight));
        return MidnightBaseStrategy(strategy).onBuy(
            _marketId(), _market(), assets, units, 0, proxy, new bytes(0)
        );
    }

    function _pay(uint256 assets) internal {
        loanToken.mint(strategy, assets);
    }

    function _onSellPaid(uint256 assets, uint256 units, uint256 pendingFee)
        internal returns (bytes32)
    {
        vm.prank(address(midnight));
        return MidnightBaseStrategy(strategy).onSell(
            _marketId(), _market(), assets, units, pendingFee, proxy, strategy, new bytes(0)
        );
    }

    function _onSell(uint256 assets, uint256 units, uint256 pendingFee)
        internal returns (bytes32)
    {
        _pay(assets);

        return _onSellPaid(assets, units, pendingFee);
    }

    function _balance(address account) internal view returns (uint256) {
        return loanToken.balanceOf(account);
    }

    function _shares(address account) internal view returns (uint256) {
        return vault.balanceOf(account);
    }

    function _vaultAssets(address account) internal view returns (uint256) {
        return vault.previewRedeem(vault.balanceOf(account));
    }

    function _allowance(address spender) internal view returns (uint256) {
        return loanToken.allowance(strategy, spender);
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

}

abstract contract ProxyERC4626FillStrategyTests is ProxyERC4626FillStrategyTestBase {

    /**********************************************************************************************/
    /*** Constructor and roles                                                                  ***/
    /**********************************************************************************************/

    function test_constructor() external view {
        assertEq(_strategy().midnight(),   address(midnight));
        assertEq(_strategy().proxy(),      proxy);
        assertEq(_strategy().controller(), address(controller));

        IAccessControlEnumerable roles = IAccessControlEnumerable(strategy);

        assertEq(roles.getRoleMemberCount(bytes32(0)), 1);
        assertEq(roles.getRoleMember(bytes32(0), 0),   admin);
    }

    function test_constructor_zeroAdmin() external {
        vm.expectRevert(IERC4626FillStrategy.ZeroAdmin.selector);
        _deployStrategy(address(0), address(midnight), proxy, address(controller));
    }

    function test_constructor_zeroMidnight() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        _deployStrategy(admin, address(0), proxy, address(controller));
    }

    function test_constructor_zeroProxy() external {
        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        _deployStrategy(admin, address(midnight), address(0), address(controller));
    }

    function test_constructor_zeroController() external {
        vm.expectRevert(IERC4626FillStrategy.ZeroController.selector);
        _deployStrategy(admin, address(midnight), proxy, address(0));
    }

    function test_containsNoCodeBorrowingOpcode() external view {
        uint256[256] memory counts = OpcodeScan.count(strategy);

        assertEq(counts[0xF0], 0, "CREATE present");
        assertEq(counts[0xF2], 0, "CALLCODE present");
        assertEq(counts[0xF4], 0, "DELEGATECALL present");
        assertEq(counts[0xF5], 0, "CREATE2 present");
        assertEq(counts[0xFF], 0, "SELFDESTRUCT present");

        assertGt(counts[0xF1], 0, "no CALL, scan is vacuous");
    }

    /**********************************************************************************************/
    /*** setVault                                                                               ***/
    /**********************************************************************************************/

    function test_setVault() external {
        ERC4626Mock other = new ERC4626Mock(address(loanToken));

        vm.expectEmit(strategy);
        emit IERC4626FillStrategy.VaultSet(_marketId(), address(other));

        vm.prank(admin);
        _strategy().setVault(_marketId(), address(other));

        assertEq(_strategy().vaultOf(_marketId()), address(other));
    }

    function test_setVault_unset() external {
        vm.expectEmit(strategy);
        emit IERC4626FillStrategy.VaultSet(_marketId(), address(0));

        vm.prank(admin);
        _strategy().setVault(_marketId(), address(0));

        assertEq(_strategy().vaultOf(_marketId()), address(0));
    }

    function test_setVault_unsetSkipsTheAssetCheck() external {
        bytes32 unknown = keccak256("unknown-market");

        vm.prank(admin);
        _strategy().setVault(unknown, address(0));

        assertEq(_strategy().vaultOf(unknown), address(0));
    }

    function test_setVault_notAdmin() external {
        vm.expectRevert(abi.encodeWithSelector(
            IAccessControl.AccessControlUnauthorizedAccount.selector, attacker, bytes32(0)
        ));
        vm.prank(attacker);
        _strategy().setVault(_marketId(), address(0));

        assertEq(_strategy().vaultOf(_marketId()), address(vault));
    }

    function test_setVault_assetMismatch() external {
        ERC4626Mock other = new ERC4626Mock(address(new ReentrantToken()));

        vm.expectRevert(IERC4626FillStrategy.VaultAssetMismatch.selector);
        vm.prank(admin);
        _strategy().setVault(_marketId(), address(other));

        assertEq(_strategy().vaultOf(_marketId()), address(vault));
    }

    function test_setVault_unknownMarket() external {
        vm.expectRevert(IERC4626FillStrategy.VaultAssetMismatch.selector);
        vm.prank(admin);
        _strategy().setVault(keccak256("unknown-market"), address(vault));
    }

    function test_setVault_notAVault() external {
        vm.expectRevert();
        vm.prank(admin);
        _strategy().setVault(_marketId(), address(loanToken));
    }

    function test_setVault_remapWithOpenPosition() external {
        ERC4626Mock other = new ERC4626Mock(address(loanToken));

        bytes32 otherWithdrawKey = controller.getWithdrawRateLimitKey(address(other));

        rateLimits.setRateLimitData(otherWithdrawKey, MAX_OFFER_SIZE);

        loanToken.mint(proxy, MAX_OFFER_SIZE);

        vm.startPrank(proxy);
        loanToken.approve(address(other), MAX_OFFER_SIZE);
        other.deposit(MAX_OFFER_SIZE, proxy);
        vm.stopPrank();

        vm.prank(admin);
        _strategy().setVault(_marketId(), address(other));

        assertEq(_shares(proxy), MAX_OFFER_SIZE);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectControllerCall(
            _withdrawCall(address(other), assets, other.previewWithdraw(assets)), 1
        );
        _expectControllerCall(
            _withdrawCall(address(vault), assets, vault.previewWithdraw(assets)), 0
        );

        assertEq(_onBuy(assets, FILL_UNITS), CALLBACK_SUCCESS);

        assertEq(_shares(proxy),         MAX_OFFER_SIZE);
        assertEq(_vaultAssets(proxy),    MAX_OFFER_SIZE);
        assertEq(other.balanceOf(proxy), MAX_OFFER_SIZE - assets);
        assertEq(_balance(proxy),        0);
        assertEq(_balance(strategy),     assets);

        assertEq(rateLimits.getCurrentRateLimit(_withdrawKey()),   MAX_OFFER_SIZE);
        assertEq(rateLimits.getCurrentRateLimit(otherWithdrawKey), MAX_OFFER_SIZE - assets);
    }

    /**********************************************************************************************/
    /*** Guards                                                                                 ***/
    /**********************************************************************************************/

    function test_onBuy_notMidnight() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        MidnightBaseStrategy(strategy).onBuy(
            _marketId(), _market(), 1, FILL_UNITS, 0, proxy, new bytes(0)
        );
    }

    function test_onBuy_buyerNotProxy() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        vm.prank(address(midnight));
        MidnightBaseStrategy(strategy).onBuy(
            _marketId(), _market(), 1, FILL_UNITS, 0, attacker, new bytes(0)
        );
    }

    function test_onSell_notMidnight() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        MidnightBaseStrategy(strategy).onSell(
            _marketId(), _market(), 1, FILL_UNITS, 0, proxy, strategy, new bytes(0)
        );
    }

    function test_onSell_sellerNotProxy() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        vm.prank(address(midnight));
        MidnightBaseStrategy(strategy).onSell(
            _marketId(), _market(), 1, FILL_UNITS, 0, attacker, strategy, new bytes(0)
        );
    }

    function test_onSell_receiverNotStrategy() external {
        vm.expectRevert(MidnightBaseStrategy.AddressNotStrategy.selector);
        vm.prank(address(midnight));
        MidnightBaseStrategy(strategy).onSell(
            _marketId(), _market(), 1, FILL_UNITS, 0, proxy, proxy, new bytes(0)
        );
    }

    /**********************************************************************************************/
    /*** Buy                                                                                    ***/
    /**********************************************************************************************/

    function test_onBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _expectControllerCall(
            _withdrawCall(address(vault), assets, vault.previewWithdraw(assets)), 1
        );
        _expectFundFill(true, assets, FILL_UNITS, 0, 1);

        assertEq(_onBuy(assets, FILL_UNITS), CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy),  MAX_OFFER_SIZE - assets);
        assertEq(_shares(proxy),       MAX_OFFER_SIZE - assets);
        assertEq(_balance(proxy),      0);
        assertEq(_balance(strategy),   assets);
        assertEq(_shares(strategy),    0);

        assertEq(_allowance(address(midnight)), assets);
        assertEq(_allowance(proxy),             0);

        assertEq(rateLimits.getCurrentRateLimit(_withdrawKey()),    MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_depositKey()),     MAX_OFFER_SIZE);
        assertEq(rateLimits.getCurrentRateLimit(_strategyBuyKey()), MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_buyKey()),         MAX_OFFER_SIZE - assets);
    }

    function test_onBuy_forwardsPendingFee() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        _expectFundFill(true, assets, FILL_UNITS, 7, 1);

        vm.prank(address(midnight));
        MidnightBaseStrategy(strategy).onBuy(
            _marketId(), _market(), assets, FILL_UNITS, 7, proxy, new bytes(0)
        );
    }

    function test_settleMakerBuy() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        bytes32 result = midnight.settleMakerBuy(
            strategy, _marketId(), _market(), assets, FILL_UNITS, proxy
        );

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy),          MAX_OFFER_SIZE - assets);
        assertEq(_balance(proxy),              0);
        assertEq(_balance(address(midnight)),  assets);
        assertEq(_balance(strategy),           0);
        assertEq(_allowance(address(midnight)), 0);
    }

    function test_onBuy_burnsThePreviewedShares() external {
        loanToken.mint(address(vault), MAX_OFFER_SIZE / 7);

        uint256 assets = _honestAssets(FILL_UNITS);
        uint256 shares = vault.previewWithdraw(assets);

        assertLt(shares, assets);

        _expectControllerCall(_withdrawCall(address(vault), assets, shares), 1);

        uint256 sharesBefore = _shares(proxy);

        _onBuy(assets, FILL_UNITS);

        assertEq(sharesBefore - _shares(proxy), shares);
        assertEq(_balance(strategy),            assets);
        assertEq(_balance(proxy),               0);
    }

    function test_onBuy_maxSharesInIsThePreview() external {
        uint256 assets = _honestAssets(FILL_UNITS);
        uint256 shares = vault.previewWithdraw(assets);

        vm.mockCall(
            address(vault), abi.encodeCall(IERC4626.previewWithdraw, (assets)), abi.encode(shares - 1)
        );

        _expectNoFundFill();

        vm.expectRevert("MockERC4626Controller/shares-burned-too-high");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_vaultNotSet() external {
        vm.prank(admin);
        _strategy().setVault(_marketId(), address(0));

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectNoFundFill();

        vm.expectRevert(IERC4626FillStrategy.VaultNotSet.selector);
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_withdrawLimitRevertBubbles() external {
        rateLimits.setRateLimitData(_withdrawKey(), 0);

        uint256 assets = _honestAssets(FILL_UNITS);

        _expectNoFundFill();

        vm.expectRevert("RateLimits/zero-maxAmount");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_withdrawAboveLimit() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        rateLimits.setRateLimitData(_withdrawKey(), assets - 1);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_withdrawAboveVaultPosition() external {
        uint256 assets = _honestAssets(FILL_UNITS);

        vm.prank(proxy);
        vault.transfer(attacker, MAX_OFFER_SIZE - assets + 1);

        vm.expectRevert();
        _onBuy(assets, FILL_UNITS);

        assertEq(_balance(proxy),    0);
        assertEq(_balance(strategy), 0);
    }

    function test_onBuy_fundFillRevertBubbles() external {
        rateLimits.setRateLimitData(_strategyBuyKey(), 0);

        uint256 assets = _honestAssets(FILL_UNITS);

        vm.expectRevert("RateLimits/zero-maxAmount");
        _onBuy(assets, FILL_UNITS);
    }

    function test_onBuy_priceAboveCeilingRevertsAfterWithdraw() external {
        uint256 assets = _honestAssets(FILL_UNITS) + 1;

        vm.expectRevert("MockMidnightController/fill-price-too-high");
        _onBuy(assets, FILL_UNITS);

        assertEq(_vaultAssets(proxy), MAX_OFFER_SIZE);
    }

    function test_onBuy_zeroAssetsReachController() external {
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

    function test_onBuy_usesTheMarketsVault() external {
        Market memory marketB   = _marketAt(marketMaturity + 90 days);
        bytes32       marketBId = MidnightIdLib.toId(marketB);

        ERC4626Mock vaultB = new ERC4626Mock(address(loanToken));

        midnight.setLoanToken(marketBId, address(loanToken));
        _setMarketConfig(marketBId);

        rateLimits.setRateLimitData(
            controller.getStrategyBuyRateLimitKey(strategy, marketBId), MAX_OFFER_SIZE
        );
        rateLimits.setRateLimitData(controller.getBuyRateLimitKey(marketBId), MAX_OFFER_SIZE);
        rateLimits.setRateLimitData(controller.getWithdrawRateLimitKey(address(vaultB)), MAX_OFFER_SIZE);

        loanToken.mint(proxy, FILL_UNITS);

        vm.startPrank(proxy);
        loanToken.approve(address(vaultB), FILL_UNITS);
        vaultB.deposit(FILL_UNITS, proxy);
        vm.stopPrank();

        vm.prank(admin);
        _strategy().setVault(marketBId, address(vaultB));

        uint256 assets = FILL_UNITS / 2;

        _expectControllerCall(_withdrawCall(address(vaultB), assets, assets), 1);
        _expectControllerCall(_withdrawCall(address(vault),  assets, assets), 0);

        vm.prank(address(midnight));
        MidnightBaseStrategy(strategy).onBuy(
            marketBId, marketB, assets, FILL_UNITS, 0, proxy, new bytes(0)
        );

        assertEq(_vaultAssets(proxy),           MAX_OFFER_SIZE);
        assertEq(vaultB.balanceOf(proxy),       FILL_UNITS - assets);
        assertEq(_balance(strategy),            assets);
    }

    /**********************************************************************************************/
    /*** Sell                                                                                   ***/
    /**********************************************************************************************/

    function test_onSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _expectFundFill(false, assets, FILL_UNITS, 0, 1);
        _expectControllerCall(_depositCall(address(vault), assets, vault.previewDeposit(assets)), 1);

        assertEq(_onSell(assets, FILL_UNITS, 0), CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy), MAX_OFFER_SIZE + assets);
        assertEq(_balance(proxy),     0);
        assertEq(_balance(strategy),  0);
        assertEq(_shares(strategy),   0);

        assertEq(_allowance(address(midnight)), 0);
        assertEq(_allowance(proxy),             0);
        assertEq(loanToken.allowance(proxy, address(vault)), 0);

        assertEq(rateLimits.getCurrentRateLimit(_depositKey()),      MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_withdrawKey()),     MAX_OFFER_SIZE);
        assertEq(rateLimits.getCurrentRateLimit(_strategySellKey()), MAX_OFFER_SIZE - assets);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()),         MAX_OFFER_SIZE - assets);
    }

    function test_settleMakerSell() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        loanToken.mint(address(midnight), assets);

        bytes32 result = midnight.settleMakerSell(
            strategy, _marketId(), _market(), assets, FILL_UNITS, 0, proxy, strategy
        );

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy),         MAX_OFFER_SIZE + assets);
        assertEq(_balance(proxy),             0);
        assertEq(_balance(address(midnight)), 0);
        assertEq(_balance(strategy),          0);
        assertEq(_allowance(proxy),           0);
    }

    function test_onSell_depositsTheWholeBalance() external {
        uint256 assets   = _honestSellAssets(FILL_UNITS, 0);
        uint256 donation = 123e6;

        _pay(donation);

        _expectFundFill(false, assets, FILL_UNITS, 0, 1);
        _expectControllerCall(_depositCall(address(vault), assets + donation, assets + donation), 1);

        assertEq(_onSell(assets, FILL_UNITS, 0), CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy), MAX_OFFER_SIZE + assets + donation);
        assertEq(_balance(proxy),     0);
        assertEq(_balance(strategy),  0);

        assertEq(rateLimits.getCurrentRateLimit(_depositKey()), MAX_OFFER_SIZE - assets - donation);
        assertEq(rateLimits.getCurrentRateLimit(_sellKey()),    MAX_OFFER_SIZE - assets - donation);
    }

    function test_onSell_mintsThePreviewedShares() external {
        loanToken.mint(address(vault), MAX_OFFER_SIZE / 7);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);
        uint256 shares = vault.previewDeposit(assets);

        assertLt(shares, assets);

        _expectControllerCall(_depositCall(address(vault), assets, shares), 1);

        uint256 sharesBefore = _shares(proxy);

        _onSell(assets, FILL_UNITS, 0);

        assertEq(_shares(proxy) - sharesBefore, shares);
        assertEq(_balance(strategy),            0);
        assertEq(_balance(proxy),               0);
    }

    function test_onSell_minSharesOutIsThePreview() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);
        uint256 shares = vault.previewDeposit(assets);

        vm.mockCall(
            address(vault), abi.encodeCall(IERC4626.previewDeposit, (assets)), abi.encode(shares + 1)
        );

        _pay(assets);


        vm.expectRevert("MockERC4626Controller/min-shares-out-not-met");

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_vaultNotSet() external {
        vm.prank(admin);
        _strategy().setVault(_marketId(), address(0));

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _expectNoFundFill();

        _pay(assets);


        vm.expectRevert(IERC4626FillStrategy.VaultNotSet.selector);

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_depositLimitRevertBubbles() external {
        rateLimits.setRateLimitData(_depositKey(), 0);

        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets);


        vm.expectRevert("RateLimits/zero-maxAmount");

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_depositAboveLimit() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        rateLimits.setRateLimitData(_depositKey(), assets - 1);

        _pay(assets);


        vm.expectRevert("RateLimits/rate-limit-exceeded");

        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_fundFillRevertBubbles() external {
        uint256 assets = _honestSellAssets(FILL_UNITS, 0);

        _pay(assets - 1);

        _expectControllerCall(_depositCall(address(vault), assets - 1, assets - 1), 0);

        vm.expectRevert("MockMidnightController/proceeds-below-reported");
        _onSellPaid(assets, FILL_UNITS, 0);
    }

    function test_onSell_zeroAssetsReachController() external {
        _expectFundFill(false, 0, FILL_UNITS, 0, 1);

        vm.expectRevert("MockMidnightController/zero-assets");
        _onSellPaid(0, FILL_UNITS, 0);
    }

    function test_onSell_pendingFeeIsForwarded() external {
        uint256 pendingFee = FILL_UNITS / 100;
        uint256 assets     = _honestSellAssets(FILL_UNITS, pendingFee);

        _expectFundFill(false, assets, FILL_UNITS, pendingFee, 1);

        assertEq(_onSell(assets, FILL_UNITS, pendingFee), CALLBACK_SUCCESS);
    }

    function test_buyThenSell_roundTrip() external {
        uint256 buyAssets  = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS, 0);

        midnight.settleMakerBuy(strategy, _marketId(), _market(), buyAssets, FILL_UNITS, proxy);

        loanToken.mint(address(midnight), sellAssets);

        midnight.settleMakerSell(
            strategy, _marketId(), _market(), sellAssets, FILL_UNITS, 0, proxy, strategy
        );

        assertEq(_vaultAssets(proxy), MAX_OFFER_SIZE - buyAssets + sellAssets);
        assertEq(_balance(proxy),     0);
        assertEq(_balance(strategy),  0);

        assertEq(rateLimits.getCurrentRateLimit(_withdrawKey()), MAX_OFFER_SIZE - buyAssets);
        assertEq(rateLimits.getCurrentRateLimit(_depositKey()),  MAX_OFFER_SIZE - sellAssets);
    }

    /**********************************************************************************************/
    /*** Reentrancy                                                                             ***/
    /**********************************************************************************************/

    function test_onSell_reentrantFromOnBuyApprove() external {
        uint256 assets     = _honestAssets(FILL_UNITS);
        uint256 sellAssets = _honestSellAssets(FILL_UNITS, 0);

        bytes memory onSellCallData = abi.encodeCall(
            MidnightBaseStrategy.onSell,
            (_marketId(), _market(), sellAssets, FILL_UNITS, 0, proxy, strategy, new bytes(0))
        );

        loanToken.armApprove(
            address(midnight), abi.encodeCall(MockMidnight.relay, (strategy, onSellCallData))
        );

        assertEq(_onBuy(assets, FILL_UNITS), CALLBACK_SUCCESS);

        assertTrue(loanToken.innerAttempted());
        assertFalse(loanToken.innerSucceeded());

        assertEq(
            bytes4(loanToken.innerError()),
            ReentrancyGuard.ReentrancyGuardReentrantCall.selector
        );

        assertEq(rateLimits.getCurrentRateLimit(_depositKey()), MAX_OFFER_SIZE);
    }

    /**********************************************************************************************/
    /*** Rescue                                                                                 ***/
    /**********************************************************************************************/

    function test_rescue() external {
        _pay(123e6);

        vm.expectEmit(strategy);
        emit MidnightBaseStrategy.Rescued(address(loanToken), 123e6);

        vm.prank(attacker);
        MidnightBaseStrategy(strategy).rescue(address(loanToken));

        assertEq(_balance(strategy), 0);
        assertEq(_balance(proxy),    123e6);
    }

    function test_rescue_vaultShares() external {
        vm.prank(proxy);
        vault.transfer(strategy, 5e6);

        MidnightBaseStrategy(strategy).rescue(address(vault));

        assertEq(_shares(strategy), 0);
        assertEq(_shares(proxy),    MAX_OFFER_SIZE);
    }

    function test_rescue_nothingToRescue() external {
        vm.expectRevert(MidnightBaseStrategy.NothingToRescue.selector);
        MidnightBaseStrategy(strategy).rescue(address(loanToken));
    }

    /**********************************************************************************************/
    /*** Fuzz                                                                                   ***/
    /**********************************************************************************************/

    function testFuzz_onBuy(uint256 units, uint256 assets, uint256 pendingFee) external {
        units  = bound(units,  1e6, MAX_OFFER_SIZE);
        assets = bound(assets, 1,   _honestAssets(units));

        _expectControllerCall(_withdrawCall(address(vault), assets, assets), 1);
        _expectFundFill(true, assets, units, pendingFee, 1);

        vm.prank(address(midnight));
        bytes32 result = MidnightBaseStrategy(strategy).onBuy(
            _marketId(), _market(), assets, units, pendingFee, proxy, new bytes(0)
        );

        assertEq(result, CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy),           MAX_OFFER_SIZE - assets);
        assertEq(_balance(proxy),               0);
        assertEq(_balance(strategy),            assets);
        assertEq(_allowance(address(midnight)), assets);

        assertEq(rateLimits.getCurrentRateLimit(_withdrawKey()), MAX_OFFER_SIZE - assets);
    }

    function testFuzz_onSell(uint256 units, uint256 pendingFee, uint256 premium) external {
        units      = bound(units,      1e6, MAX_OFFER_SIZE / 2);
        pendingFee = bound(pendingFee, 0,   units / 100);

        uint256 assets = _honestSellAssets(units, pendingFee) + bound(premium, 0, units / 100);

        _expectFundFill(false, assets, units, pendingFee, 1);
        _expectControllerCall(_depositCall(address(vault), assets, assets), 1);

        assertEq(_onSell(assets, units, pendingFee), CALLBACK_SUCCESS);

        assertEq(_vaultAssets(proxy),  MAX_OFFER_SIZE + assets);
        assertEq(_balance(proxy),      0);
        assertEq(_balance(strategy),   0);
        assertEq(_allowance(proxy),    0);

        assertEq(rateLimits.getCurrentRateLimit(_depositKey()), MAX_OFFER_SIZE - assets);
    }

    function testFuzz_onBuy_pricedVault(uint256 donation, uint256 units) external {
        donation = bound(donation, 1, MAX_OFFER_SIZE);
        units    = bound(units,    1e6, MAX_OFFER_SIZE / 2);

        loanToken.mint(address(vault), donation);

        uint256 assets = _honestAssets(units);
        uint256 shares = vault.previewWithdraw(assets);

        uint256 sharesBefore = _shares(proxy);

        _onBuy(assets, units);

        assertEq(sharesBefore - _shares(proxy), shares);
        assertEq(_balance(strategy),            assets);
        assertEq(_balance(proxy),               0);
    }

    function testFuzz_onSell_pricedVault(uint256 donation, uint256 units) external {
        donation = bound(donation, 1, MAX_OFFER_SIZE);
        units    = bound(units,    1e6, MAX_OFFER_SIZE / 2);

        loanToken.mint(address(vault), donation);

        uint256 assets = _honestSellAssets(units, 0);
        uint256 shares = vault.previewDeposit(assets);

        uint256 sharesBefore = _shares(proxy);

        _onSell(assets, units, 0);

        assertEq(_shares(proxy) - sharesBefore, shares);
        assertEq(_balance(strategy),            0);
        assertEq(_balance(proxy),               0);
    }

}
