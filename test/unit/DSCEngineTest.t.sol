// SPDX-License-Identifier: MIT
pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "../mocks/ERC20Mock.sol";

contract DSCEngineTest is Test {
    DeployDSC deployer;
    DecentralizedStableCoin dsc;
    DSCEngine engine;
    HelperConfig config;
    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;
    address public user = makeAddr("user");
    address public liquidator = makeAddr("liquidator");
    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_ERC20_BALANCE = 10 ether;

    function setUp() public {
        deployer = new DeployDSC();
        (dsc, engine, config) = deployer.run();
        (ethUsdPriceFeed, btcUsdPriceFeed, weth, , ) = config
            .activeNetworkConfig();
        // give user some mock weth
        ERC20Mock(weth).mint(user, STARTING_ERC20_BALANCE);
        // give liquidator some mock weth as well (for making liquidator healthy in tests)
        ERC20Mock(weth).mint(liquidator, STARTING_ERC20_BALANCE);
    }

    ////Constructor Tests////
    address[] public tokenAddresses;
    address[] public priceFeedAddress;

    function testRevertsIfTokenLengthDoesntMatchPriceFeedLength() public {
        tokenAddresses.push(weth);
        priceFeedAddress.push(ethUsdPriceFeed);
        priceFeedAddress.push(btcUsdPriceFeed);
        vm.expectRevert(
            DSCEngine.DSCEngine__TokenAndPriceFeedLengthMismatch.selector
        );
        new DSCEngine(tokenAddresses, priceFeedAddress, address(dsc));
    }

    function testGetTokenAmountFromUsd() public {
        uint256 usdAmount = 100 ether;
        uint256 expectedWeth = 0.05 ether;
        uint256 actualWeth = engine.getTokenAmountFromUsd(weth, usdAmount);
        assertEq(expectedWeth, actualWeth);
    }

    ///Price Test///

    function testGetUsdValue() public {
        uint256 ethAmount = 15e18;
        // 15 * $2000 = $30,000  -> expressed with 18 decimals
        uint256 expectedUsd = 30000e18;
        uint256 actualUsd = engine.getUsdValue(weth, ethAmount);
        assertEq(expectedUsd, actualUsd);
    }

    ///Deposit Collateral Tests
    function testRevertsIfCollateralZero() public {
        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.depositCollateral(weth, 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock randomToken = new ERC20Mock(
            "RandomToken",
            "RT",
            user,
            AMOUNT_COLLATERAL
        );
        vm.startPrank(user);
        vm.expectRevert(DSCEngine.DSCEngine__NotAllowedToken.selector);
        engine.depositCollateral(address(randomToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    function testCanDepositCollateralAndGetAccountInfo()
        public
        depositedCollateral
    {
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = engine
            .getAccountInformation(user);

        uint256 expectedTotalDscMinted = 0;
        // reverse: getTokenAmountFromUsd(weth, collateralValueInUsd) should equal deposited tokens
        uint256 expectedDepositAmount = engine.getTokenAmountFromUsd(
            weth,
            collateralValueInUsd
        );
        assertEq(expectedTotalDscMinted, totalDscMinted);
        assertEq(AMOUNT_COLLATERAL, expectedDepositAmount);
    }

    /// Additional tests to increase coverage ///

    function testDecentralizedStableCoin_Mint_RevertsZeroAddress() public {
        // only owner (engine) can mint; impersonate engine and try to mint to zero address
        vm.prank(address(engine));
        vm.expectRevert(
            DecentralizedStableCoin.DecentralizedStableCoin__NotZeroAddress
                .selector
        );
        dsc.mint(address(0), 1e18);
    }

    function testDecentralizedStableCoin_Mint_RevertsIfAmountZero() public {
        vm.prank(address(engine));
        vm.expectRevert(
            DecentralizedStableCoin.DecentralizedStableCoin__MustBeMoreThanZero
                .selector
        );
        dsc.mint(user, 0);
    }

    function testDecentralizedStableCoin_MintAndBurn_AsOwner() public {
        // mint tokens to user using engine-as-owner
        uint256 amount = 5e18;
        vm.prank(address(engine));
        bool ok = dsc.mint(user, amount);
        assertTrue(ok);
        assertEq(dsc.balanceOf(user), amount);

        // owner (engine) mint to itself and then burn
        vm.prank(address(engine));
        dsc.mint(address(engine), amount);
        assertEq(dsc.balanceOf(address(engine)), amount);

        vm.prank(address(engine));
        dsc.burn(amount); // should succeed
        assertEq(dsc.balanceOf(address(engine)), 0);
    }


    function testDepositCollateralAndMintDsc_HappyPath() public {
        uint256 mintAmount = 1000e18; // well below maximum allowed for 10 ETH collateral
        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, mintAmount);

        // after the call, user should have minted DSC tokens
        (uint256 minted, uint256 collateralUsd) = engine.getAccountInformation(user);
        assertEq(minted, mintAmount);
        assertEq(dsc.balanceOf(user), mintAmount);
        vm.stopPrank();
    }

    function testRevertsIfMintDscZero() public {
        vm.startPrank(user);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.mintDsc(0);
        vm.stopPrank();
    }

    function testRedeemCollateralAndRedeemCollateralForDsc() public {
        // user deposits collateral, mints dsc, approves engine and redeems
        uint256 mintAmount = 1000e18;
        uint256 redeemTokenAmount = 1 ether;

        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(mintAmount);

        // approve engine to burn user's dsc when calling redeemCollateralForDsc
        dsc.approve(address(engine), mintAmount);

        uint256 beforeUserWeth = ERC20Mock(weth).balanceOf(user);
        engine.redeemCollateralForDsc(weth, redeemTokenAmount, 100e18); // burn 100 dsc and redeem 1 weth
        uint256 afterUserWeth = ERC20Mock(weth).balanceOf(user);

        assertEq(afterUserWeth - beforeUserWeth, redeemTokenAmount);

        // also test redeemCollateral (no burn) - small redeem that keeps HF OK
        engine.redeemCollateral(weth, 1 ether);
        vm.stopPrank();
    }

    function testBurnDsc_RevertsIfZero() public {
        vm.startPrank(user);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.burnDsc(0);
        vm.stopPrank();
    }

    function testLiquidationHappyPath() public {
        // Setup user (depositor + minter)
        uint256 userMint = 1000e18;
        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(userMint); // user now has s_DscMinted and dsc balance
        vm.stopPrank();

        // Setup liquidator: deposit small collateral and mint small DSC (so liquidator has s_DscMinted > 0)
        vm.startPrank(liquidator);
        ERC20Mock(weth).approve(address(engine), 1 ether);
        engine.depositCollateral(weth, 1 ether);
        engine.mintDsc(1e18); // liquidator now has s_DscMinted and a dsc token balance
        // approve engine to take DSC tokens from liquidator when liquidating
        dsc.approve(address(engine), 1e18);
        vm.stopPrank();

        // compute debt to cover (1 DSC)
        uint256 debtToCover = 1e18;

        // call liquidate as liquidator
        vm.startPrank(liquidator);
        engine.liquidate(weth, user, debtToCover);
        vm.stopPrank();

        // after liquidation, user's minted DSC should have decreased by debtToCover
        (uint256 userDscMinted, ) = engine.getAccountInformation(user);
        assertEq(userDscMinted, userMint - debtToCover);

        // user collateral reduced by some token amount (token amount from USD and liquidation bonus)
        (, uint256 collateralValueInUsd) = engine.getAccountInformation(user);
        uint256 remainingTokenAmount = engine.getTokenAmountFromUsd(weth, collateralValueInUsd);
        assertTrue(remainingTokenAmount < AMOUNT_COLLATERAL); // some was redeemed
    }

    function testCalculateHealthFactorZeroDebtReturnsMax() public {
        // when totalDscMinted == 0, should return uint256 max
        uint256 hf = engine.calculateHealthFactor(0, 100 ether);
        assertEq(hf, type(uint256).max);
    }

    function testEngineGetterFunctions() public {
        assertEq(engine.getPrecision(), 1e18);
        assertEq(engine.getAdditionalFeedPrecision(), 1e10);
        assertEq(engine.getLiquidationThreshold(), 50);
        assertEq(engine.getLiquidationBonus(), 10);
        assertEq(engine.getLiquidationPrecision(), 100);
        assertEq(engine.getMinHealthFactor(), 1e18);

        address[] memory tokens = engine.getCollateralTokens();
        // DeployDSC sets [weth, wbtc]
        assertEq(tokens.length, 2);
        assertEq(tokens[0], weth);

        assertEq(engine.getCollateralTokenPriceFeed(weth), ethUsdPriceFeed);
        assertEq(engine.getDsc(), address(dsc));
    }

    function testGetAccountCollateralValueAfterDeposit() public depositedCollateral {
        // With 10 WETH, price 2000 USD, threshold logic already tested;
        // here we just directly check the USD value from getAccountCollateralValue.
        uint256 valueUsd = engine.getAccountCollateralValue(user);
        // 10 * 2000 = 20000, with 18 decimals
        uint256 expectedUsd = 20000e18;
        assertEq(valueUsd, expectedUsd);
    }

    function testBurnDscHappyPath() public {
        uint256 mintAmount = 1000e18;

        vm.startPrank(user);
        // deposit collateral & mint
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(mintAmount);

        // approve engine to burn from user
        dsc.approve(address(engine), mintAmount);

        // burn half
        uint256 burnAmount = mintAmount / 2;
        engine.burnDsc(burnAmount);
        vm.stopPrank();

        // check engine accounting and token balance
        (uint256 totalDscMinted, ) = engine.getAccountInformation(user);
        assertEq(totalDscMinted, mintAmount - burnAmount);
        assertEq(dsc.balanceOf(user), mintAmount - burnAmount);
    }

    function testGetHealthFactorMatchesCalculateHealthFactor() public {
        uint256 mintAmount = 1000e18;

        // setup: deposit & mint
        vm.startPrank(user);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(mintAmount);
        vm.stopPrank();

        // read back account info
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = engine
            .getAccountInformation(user);

        // external view health factor
        uint256 hfFromView = engine.getHealthFactor(user);
        // pure calc health factor using same numbers
        uint256 hfFromCalc = engine.calculateHealthFactor(
            totalDscMinted,
            collateralValueInUsd
        );

        assertEq(hfFromView, hfFromCalc);
    }

}
