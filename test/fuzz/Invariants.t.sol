// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

//Invariants
//1. The Total Supply of DSC should be less than the total value of collateral
//2. Getter view functions should never revert (trivial case)

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Test, console} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {Handler} from "./Handler.t.sol";

contract Invariants is StdInvariant, Test {
    DeployDSC deployer;
    DSCEngine engine;
    DecentralizedStableCoin dsc;
    HelperConfig config;
    address weth;
    address wbtc;
    Handler handler;

    function setUp() external {
    deployer = new DeployDSC();
    (dsc, engine, config) = deployer.run();
    (, , weth, wbtc, ) = config.activeNetworkConfig();

    handler = new Handler(engine, dsc);

    // // --- 🚨 FUND HANDLER WITH WETH & WBTC ---
    // deal(weth, address(handler), 1e50);
    // deal(wbtc, address(handler), 1e50);

    // // --- 🚨 GIVE ENGINE ALLOWANCE FROM HANDLER ---
    // vm.startPrank(address(handler));
    // IERC20(weth).approve(address(engine), type(uint256).max);
    // IERC20(wbtc).approve(address(engine), type(uint256).max);
    // vm.stopPrank();

    targetContract(address(handler));
}

    function invariant_protocolMustHaveMoreValueThanTotalSupply() public view {
        uint256 totalSupply = dsc.totalSupply();
        uint256 totalWethDeposited = IERC20(weth).balanceOf(address(engine));
        uint256 totalWbtcDeposited = IERC20(wbtc).balanceOf(address(engine));
        uint256 wethValue = engine.getUsdValue(weth, totalWethDeposited);
        uint256 wbtcValue = engine.getUsdValue(wbtc, totalWbtcDeposited);
        assert(wethValue + wbtcValue >= totalSupply);
    }
    function invariant_gettersShouldNotRevert() public {
        engine.getHealthFactor(address(handler));
        engine.getPrecision();
        engine.getAdditionalFeedPrecision();
        engine.getLiquidationThreshold();
        engine.getLiquidationBonus();
        engine.getLiquidationPrecision();
        engine.getMinHealthFactor();
        engine.getCollateralTokens();
        engine.getCollateralTokenPriceFeed(weth);
        engine.getCollateralBalanceOfUser(address(handler), weth);

    }

}
