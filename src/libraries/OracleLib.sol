//SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;
import {AggregatorV3Interface} from "@chainlink/local/src/data-feeds/interfaces/AggregatorV2V3Interface.sol";

/**
 * @title OracleLib
 * @author Dhruv4ne
 * @notice This Library is used to check the Chainlink
 * Oracle for stale data. If a price feed is stale, the function
 * will revert and render the DSCEngine unusable this is by design
 * We want the DSCEngine to freeze if prices become stale
 * So if the chainlink network explodes your money is freezed 
 */

library OracleLib {
    error OracleLib__StalePrice();
    uint256 private constant TIMEOUT=3 hours;
    

    function stalePriceCheckLatestRoundData(AggregatorV3Interface priceFeed) 
    public view 
    returns(
    uint80,int256,uint256,uint256,uint80
    ){
    (uint80 roundId,int256 answer,uint256 startedAt,uint256 updatedAt,uint80 answeredInRound)
    =
    priceFeed.latestRoundData();
    uint256 secondsSince=block.timestamp-updatedAt;
    if(secondsSince>TIMEOUT){
        revert OracleLib__StalePrice();
    }
    return(roundId,answer,startedAt,updatedAt,answeredInRound);

    }
}