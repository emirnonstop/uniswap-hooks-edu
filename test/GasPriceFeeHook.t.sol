// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";


import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {PoolManager} from "v4-core/PoolManager.sol";
import {IPoolManager, SwapParams} from "v4-core/interfaces/IPoolManager.sol";
import {Currency, CurrencyLibrary} from "v4-core/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {LPFeeLibrary} from "v4-core/libraries/LPFeeLibrary.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolSwapTest} from "v4-core/test/PoolSwapTest.sol";
import {GasPriceFeeHook} from "../src/GasPriceFeeHook.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {console} from "forge-std/console.sol";


contract GasPriceFeeHookTest is Test, Deployers {

    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;

    GasPriceFeeHook public hook;


    function setUp() public {
        //deplot uniswap v4 core contacts
        deployFreshManagerAndRouters();

        //deploy 2 erc20 tokens, mint some amounts to the deployer
        //approve all router conctacts to spend the tokens
        deployMintAndApprove2Currencies();

        //deploy gas price fee hook
        address hookAddress = address(
            uint160(
                Hooks.BEFORE_INITIALIZE_FLAG | 
                Hooks.BEFORE_SWAP_FLAG |
                Hooks.AFTER_SWAP_FLAG
            )
        );

        // NOTE: by the default in the testing environment, gas price is set to 0 
        vm.txGasPrice(10 gwei);
        deployCodeTo("GasPriceFeeHook.sol", abi.encode(manager), hookAddress);
        hook = GasPriceFeeHook(hookAddress);

        // initialize a new pool
        // here the Default base fees DYNAMIC_FEE_FLAG are used to support dynamic fees 
        (key, ) = initPool(
            currency0,
            currency1,
            hook,
            LPFeeLibrary.DYNAMIC_FEE_FLAG,
            SQRT_PRICE_1_1
        );

        // add liquidity to the pool
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({
                tickLower: -60,
                tickUpper: 60,
                liquidityDelta: 100e18,
                salt: bytes32(0)
            }),
            ZERO_BYTES
        );
    }

    function test_feeUpdatesWithGasPrice() public {
        
        // we're gonna do 3 swaps
        // 1 swap = expect fees being charged = base fees
        // 1 swap = expect fees being charged > base fees
        // 1 swap = expect fees being charged < base fees

        PoolSwapTest.TestSettings memory testSettings = PoolSwapTest
            .TestSettings({takeClaims: false, settleUsingBurn: false});

        SwapParams memory swapParams = SwapParams({
            zeroForOne: true,
            amountSpecified: -0.00001 ether,
            sqrtPriceLimitX96: TickMath.MIN_SQRT_PRICE + 1 
       });

       // ------------------------------------------------------------
       // STEP 1 = SANITY CHECK 
       // expect movingAverageGasPrice = 10 gwei
       // expect movingAverageGasPriceCount = 1
       // ------------------------------------------------------------

       uint128 movingAverageGasPrice = hook.movingAverageGasPrice();
       uint104 movingAverageGasPriceCount = hook.movingAverageGasPriceCount();

       assertEq(movingAverageGasPrice, 10 gwei);
       assertEq(movingAverageGasPriceCount, 1);

       // ------------------------------------------------------------
       // STEP 2 = FIRST SWAP
       // sell token0 for token1
       // at a gas price of 10 gwei
       //keep the gas price constant for the entire swap
       // ------------------------------------------------------------

        uint256 balanceOfToken1Before = currency1.balanceOfSelf();
        swapRouter.swap(key, swapParams, testSettings, ZERO_BYTES);
        uint256 balanceOfToken1After = currency1.balanceOfSelf();
        uint256 outputFromBaseFeeSwap = balanceOfToken1After -
            balanceOfToken1Before;

        assertGt(balanceOfToken1After, balanceOfToken1Before);

        // Our moving average shouldn't have changed
        // only the count should have incremented
        movingAverageGasPrice = hook.movingAverageGasPrice();
        movingAverageGasPriceCount = hook.movingAverageGasPriceCount();
        assertEq(movingAverageGasPrice, 10 gwei);
        assertEq(movingAverageGasPriceCount, 2);

       // ------------------------------------------------------------
       // STEP 3 = SECOND SWAP
       // sell token0 for token1
       // at a gas price of 4 gwei
       //-------------------------------------------------------------
        vm.txGasPrice(4 gwei);
        balanceOfToken1Before = currency1.balanceOfSelf();
        swapRouter.swap(key, swapParams, testSettings, ZERO_BYTES);
        balanceOfToken1After = currency1.balanceOfSelf();

        uint256 outputFromIncreasedFeeSwap = balanceOfToken1After -
            balanceOfToken1Before;

        assertGt(balanceOfToken1After, balanceOfToken1Before);

        // Our moving average should now be (10 + 10 + 4) / 3 = 8 Gwei
        movingAverageGasPrice = hook.movingAverageGasPrice();
        movingAverageGasPriceCount = hook.movingAverageGasPriceCount();
        assertEq(movingAverageGasPrice, 8 gwei);
        assertEq(movingAverageGasPriceCount, 3);

       // ------------------------------------------------------------
       // STEP 4 = THIRD SWAP
       // sell token0 for token1
       // at a gas price of 12 gwei
       //-------------------------------------------------------------

       vm.txGasPrice(12 gwei);
        balanceOfToken1Before = currency1.balanceOfSelf();
        swapRouter.swap(key, swapParams, testSettings, ZERO_BYTES);
        balanceOfToken1After = currency1.balanceOfSelf();

        uint outputFromDecreasedFeeSwap = balanceOfToken1After -
            balanceOfToken1Before;

        assertGt(balanceOfToken1After, balanceOfToken1Before);

        // Our moving average should now be (10 + 10 + 4 + 12) / 4 = 9 Gwei
        movingAverageGasPrice = hook.movingAverageGasPrice();
        movingAverageGasPriceCount = hook.movingAverageGasPriceCount();

        assertEq(movingAverageGasPrice, 9 gwei);
        assertEq(movingAverageGasPriceCount, 4);

       // ------------------------------------------------------------
       // STEP 5 = FINAL CHECK
       // expect movingAverageGasPrice = 9 gwei
       // expect movingAverageGasPriceCount = 4
       // ------------------------------------------------------------

        console.log("Base Fee Output", outputFromBaseFeeSwap);
        console.log("Increased Fee Output", outputFromIncreasedFeeSwap);
        console.log("Decreased Fee Output", outputFromDecreasedFeeSwap);

        assertGt(outputFromDecreasedFeeSwap, outputFromBaseFeeSwap);
        assertGt(outputFromBaseFeeSwap, outputFromIncreasedFeeSwap);

    }
}