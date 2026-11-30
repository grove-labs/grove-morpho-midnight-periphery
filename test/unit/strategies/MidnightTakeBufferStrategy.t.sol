// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IERC20 }       from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC20Errors } from "../../../lib/openzeppelin-contracts/contracts/interfaces/draft-IERC6093.sol";
import { ERC20 }        from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import { Address }      from "../../../lib/openzeppelin-contracts/contracts/utils/Address.sol";

import { CollateralParams, Market } from "../../../src/midnight/MidnightTypes.sol";

import { MidnightBaseStrategy }       from "../../../src/strategies/MidnightBaseStrategy.sol";
import { MidnightTakeBufferStrategy } from "../../../src/strategies/MidnightTakeBufferStrategy.sol";

interface IBuyCallback {
    function onBuy(
        bytes32        id,
        Market  memory market,
        uint256        buyerAssets,
        uint256        units,
        uint256        pendingFeeIncrease,
        address        buyer,
        bytes   memory data
    ) external returns (bytes32);
}

interface ILiquidateCallback {
    function onLiquidate(
        address        caller,
        bytes32        id,
        Market  memory market,
        uint256        collateralIndex,
        uint256        seizedAssets,
        uint256        repaidUnits,
        address        borrower,
        address        receiver,
        bytes   memory data,
        uint256        badDebt
    ) external returns (bytes32);
}

interface IRepayCallback {
    function onRepay(
        bytes32        id,
        Market  memory market,
        uint256        units,
        address        onBehalf,
        bytes   memory data
    ) external returns (bytes32);
}

interface IFlashLoanCallback {
    function onFlashLoan(
        address          caller,
        address[] memory tokens,
        uint256[] memory assets,
        bytes     memory data
    ) external returns (bytes32);
}

contract TestToken is ERC20 {

    constructor() ERC20("Test", "TEST") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

}

contract NonZeroApproveToken is ERC20 {

    constructor() ERC20("Non Zero Approve", "NZA") {}

    function approve(address spender, uint256 value) public override returns (bool) {
        require(value == 0 || allowance(msg.sender, spender) == 0, "NonZeroApproveToken/non-zero-to-non-zero");
        return super.approve(spender, value);
    }

}

contract MockTakeMidnight {

    bytes32 internal constant CALLBACK_SUCCESS = keccak256("morpho.midnight.callbackSuccess");

    function take(Market memory market, uint256 buyerAssets, address buyer, address callback, address receiver)
        external
    {
        require(
            IBuyCallback(callback).onBuy(bytes32(0), market, buyerAssets, 1, 0, buyer, "") == CALLBACK_SUCCESS,
            "MockTakeMidnight/wrong-buy-callback-return"
        );

        IERC20(market.loanToken).transferFrom(callback, receiver, buyerAssets);
    }

    function repay(Market memory market, uint256 units, address onBehalf, address callback) external {
        require(
            IRepayCallback(callback).onRepay(bytes32(0), market, units, onBehalf, "") == CALLBACK_SUCCESS,
            "MockTakeMidnight/wrong-repay-callback-return"
        );

        IERC20(market.loanToken).transferFrom(callback, address(this), units);
    }

    function liquidate(Market memory market, uint256 repaidUnits, address borrower, address callback) external {
        require(
            ILiquidateCallback(callback)
                .onLiquidate(msg.sender, bytes32(0), market, 0, 0, repaidUnits, borrower, msg.sender, "", 0)
            == CALLBACK_SUCCESS,
            "MockTakeMidnight/wrong-liquidate-callback-return"
        );

        IERC20(market.loanToken).transferFrom(callback, address(this), repaidUnits);
    }

    function flashLoan(address token, uint256 assets, address callback) external {
        address[] memory tokens  = new address[](1);
        uint256[] memory amounts = new uint256[](1);

        tokens[0]  = token;
        amounts[0] = assets;

        require(
            IFlashLoanCallback(callback).onFlashLoan(msg.sender, tokens, amounts, "") == CALLBACK_SUCCESS,
            "MockTakeMidnight/wrong-flash-loan-callback-return"
        );

        IERC20(token).transferFrom(callback, address(this), assets);
    }

}

contract MidnightTakeBufferStrategyTest is Test {

    bytes32 internal constant CALLBACK_SUCCESS = keccak256("morpho.midnight.callbackSuccess");

    string internal constant MARKET_TUPLE =
        "(uint256,address,address,(address,uint256,uint256,address)[],uint256,uint256,address,address)";

    uint256 internal constant AMOUNT = 1_000e6;

    address internal proxy    = makeAddr("proxy");
    address internal attacker = makeAddr("attacker");
    address internal receiver = makeAddr("receiver");

    MockTakeMidnight           internal midnight;
    TestToken                  internal token;
    MidnightTakeBufferStrategy internal buffer;

    function setUp() public {
        midnight = new MockTakeMidnight();
        token    = new TestToken();
        buffer   = new MidnightTakeBufferStrategy(address(midnight), proxy);

        token.mint(address(buffer), AMOUNT);
    }

    function _market() internal view returns (Market memory) {
        return Market({
            chainId          : block.chainid,
            midnight         : address(midnight),
            loanToken        : address(token),
            collateralParams : new CollateralParams[](0),
            maturity         : block.timestamp + 180 days,
            rcfThreshold     : 0,
            enterGate        : address(0),
            liquidatorGate   : address(0)
        });
    }

    function _onBuy(address buyer) internal returns (bytes32) {
        return buffer.onBuy(bytes32(uint256(1)), _market(), AMOUNT, AMOUNT, 0, buyer, "");
    }

    function _selector(string memory head, string memory tail) internal pure returns (bytes4) {
        return bytes4(keccak256(bytes(string.concat(head, MARKET_TUPLE, tail))));
    }

    /**********************************************************************************************/
    /*** Constructor                                                                            ***/
    /**********************************************************************************************/

    function test_constructor_zeroProxy() public {
        vm.expectRevert(MidnightBaseStrategy.ZeroProxy.selector);
        new MidnightTakeBufferStrategy(address(midnight), address(0));
    }

    function test_constructor_zeroMidnight() public {
        vm.expectRevert(MidnightBaseStrategy.ZeroMidnight.selector);
        new MidnightTakeBufferStrategy(address(0), proxy);
    }

    function test_constructor() public {
        MidnightTakeBufferStrategy buffer_ = new MidnightTakeBufferStrategy(address(midnight), proxy);

        assertEq(buffer_.proxy(),    proxy);
        assertEq(buffer_.midnight(), address(midnight));
    }

    /**********************************************************************************************/
    /*** Approve                                                                                ***/
    /**********************************************************************************************/

    function test_approve_anyoneSetsBothAllowances() public {
        assertEq(token.allowance(address(buffer), proxy),             0);
        assertEq(token.allowance(address(buffer), address(midnight)), 0);

        vm.prank(attacker);
        buffer.approve(address(token));

        assertEq(token.allowance(address(buffer), proxy),             type(uint256).max);
        assertEq(token.allowance(address(buffer), address(midnight)), type(uint256).max);
        assertEq(token.allowance(address(buffer), attacker),          0);
        assertEq(token.balanceOf(address(buffer)),                    AMOUNT);
    }

    function test_approve_recallable() public {
        buffer.approve(address(token));

        vm.prank(proxy);
        token.transferFrom(address(buffer), proxy, AMOUNT / 2);

        buffer.approve(address(token));

        assertEq(token.allowance(address(buffer), proxy),             type(uint256).max);
        assertEq(token.allowance(address(buffer), address(midnight)), type(uint256).max);
    }

    function test_approve_recallableOnNonZeroApproveToken() public {
        NonZeroApproveToken nzaToken = new NonZeroApproveToken();

        buffer.approve(address(nzaToken));
        buffer.approve(address(nzaToken));

        assertEq(nzaToken.allowance(address(buffer), proxy),             type(uint256).max);
        assertEq(nzaToken.allowance(address(buffer), address(midnight)), type(uint256).max);
    }

    function test_approve_zeroToken() public {
        vm.expectRevert(abi.encodeWithSelector(Address.AddressEmptyCode.selector, address(0)));
        buffer.approve(address(0));
    }

    /**********************************************************************************************/
    /*** onBuy                                                                                  ***/
    /**********************************************************************************************/

    function test_onBuy_selector() public pure {
        assertEq(
            MidnightBaseStrategy.onBuy.selector, _selector("onBuy(bytes32,", ",uint256,uint256,uint256,address,bytes)")
        );
        assertEq(MidnightBaseStrategy.onBuy.selector, IBuyCallback.onBuy.selector);
    }

    function test_onBuy_notMidnight() public {
        vm.prank(attacker);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        _onBuy(proxy);
    }

    function testFuzz_onBuy_notMidnight(address caller, address buyer) public {
        vm.assume(caller != address(midnight));

        vm.prank(caller);
        vm.expectRevert(MidnightBaseStrategy.AddressNotMidnight.selector);
        _onBuy(buyer);
    }

    function test_onBuy_buyerNotProxy() public {
        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        _onBuy(attacker);
    }

    function testFuzz_onBuy_buyerNotProxy(address buyer) public {
        vm.assume(buyer != proxy);

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        _onBuy(buyer);
    }

    function test_onBuy_returnsCallbackSuccessAndMovesNothing() public {
        buffer.approve(address(token));

        vm.prank(address(midnight));
        bytes32 result = _onBuy(proxy);

        assertEq(result, CALLBACK_SUCCESS);
        assertEq(result, keccak256("morpho.midnight.callbackSuccess"));

        assertEq(token.balanceOf(address(buffer)),                    AMOUNT);
        assertEq(token.allowance(address(buffer), proxy),             type(uint256).max);
        assertEq(token.allowance(address(buffer), address(midnight)), type(uint256).max);
    }

    function test_onSell_notSupported() public {
        buffer.approve(address(token));

        vm.prank(address(midnight));
        vm.expectRevert(MidnightBaseStrategy.NotSupported.selector);
        buffer.onSell(bytes32(uint256(1)), _market(), AMOUNT, AMOUNT, 0, proxy, address(buffer), "");
    }

    function test_rescue_notSupported() public {
        vm.expectRevert(MidnightBaseStrategy.NotSupported.selector);
        buffer.rescue(address(token));

        assertEq(token.balanceOf(address(buffer)), AMOUNT);
    }

    /**********************************************************************************************/
    /*** Midnight pulls                                                                         ***/
    /**********************************************************************************************/

    function test_take_pullsFromBufferAfterApprove() public {
        buffer.approve(address(token));

        midnight.take(_market(), AMOUNT, proxy, address(buffer), receiver);

        assertEq(token.balanceOf(address(buffer)), 0);
        assertEq(token.balanceOf(receiver),        AMOUNT);
    }

    function test_take_beforeApprove() public {
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(midnight), 0, AMOUNT)
        );
        midnight.take(_market(), AMOUNT, proxy, address(buffer), receiver);
    }

    function test_take_buyerNotProxy() public {
        buffer.approve(address(token));

        vm.expectRevert(MidnightBaseStrategy.AddressNotProxy.selector);
        midnight.take(_market(), AMOUNT, attacker, address(buffer), receiver);
    }

    function test_proxy_pullsFromBufferAfterApprove() public {
        buffer.approve(address(token));

        vm.prank(proxy);
        token.transferFrom(address(buffer), proxy, AMOUNT);

        assertEq(token.balanceOf(address(buffer)), 0);
        assertEq(token.balanceOf(proxy),           AMOUNT);
    }

    function test_callbackSelectors() public pure {
        assertEq(IRepayCallback.onRepay.selector, _selector("onRepay(bytes32,", ",uint256,address,bytes)"));
        assertEq(
            ILiquidateCallback.onLiquidate.selector,
            _selector("onLiquidate(address,bytes32,", ",uint256,uint256,uint256,address,address,bytes,uint256)")
        );
        assertEq(
            IFlashLoanCallback.onFlashLoan.selector, bytes4(keccak256("onFlashLoan(address,address[],uint256[],bytes)"))
        );
    }

    function test_repay_revertsWithoutOnRepay() public {
        buffer.approve(address(token));

        vm.expectRevert(bytes(""));
        midnight.repay(_market(), AMOUNT, proxy, address(buffer));

        assertEq(token.balanceOf(address(buffer)), AMOUNT);
    }

    function test_liquidate_revertsWithoutOnLiquidate() public {
        buffer.approve(address(token));

        vm.expectRevert(bytes(""));
        midnight.liquidate(_market(), AMOUNT, proxy, address(buffer));

        assertEq(token.balanceOf(address(buffer)), AMOUNT);
    }

    function test_flashLoan_revertsWithoutOnFlashLoan() public {
        buffer.approve(address(token));

        vm.expectRevert(bytes(""));
        midnight.flashLoan(address(token), AMOUNT, address(buffer));

        assertEq(token.balanceOf(address(buffer)), AMOUNT);
    }

    function test_otherCallbacks_rawCallsRevert() public {
        bytes4[3] memory selectors = [
            IRepayCallback.onRepay.selector,
            ILiquidateCallback.onLiquidate.selector,
            IFlashLoanCallback.onFlashLoan.selector
        ];

        for (uint256 i; i < selectors.length; ++i) {
            vm.prank(address(midnight));
            ( bool success, bytes memory returnData ) =
                address(buffer).call(abi.encodePacked(selectors[i], new bytes(512)));

            assertFalse(success);
            assertEq(returnData.length, 0);
        }
    }

    function test_noReceive() public {
        vm.deal(address(this), 1 ether);

        ( bool success, ) = address(buffer).call{value: 1 ether}("");

        assertFalse(success);
        assertEq(address(buffer).balance, 0);
    }

}
