// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {HookTest} from "v4-periphery/test/shared/HookTest.sol";
import {SocioSwap} from "../src/SocioSwap.sol";
import {HookMiner} from "../test/utils/HookMiner.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {CurrencyLibrary, Currency} from "v4-core/types/Currency.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

contract SocioSwapTest is HookTest {
    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;

    SocioSwap hook;
    PoolKey poolKey;
    PoolId poolId;

    function setUp() public {
        // Deploy v4 core and periphery (from template)
        deployFreshManagerAndRouters();
        (currency0, currency1) = deployMintAndApprove2Currencies();

        // Deploy the hook
        uint160 flags = uint160(Hooks.AFTER_SWAP_FLAG | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_ADD_LIQUIDITY_FLAG);
        (address hookAddress, bytes32 salt) =
            HookMiner.find(address(this), flags, type(SocioSwap).creationBytecode, abi.encode(address(manager)));
        hook = new SocioSwap{salt: salt}(manager);

        // Create the pool
        key = PoolKey(currency0, currency1, 3000, 60, IHooks(hookAddress));
        poolId = key.toId();
        manager.initialize(key, SQRT_PRICE_1_1, ZERO_BYTES);

        // Provide full-range liquidity to the pool
        modifyLiquidityRouter.modifyLiquidity(key, IPoolManager.ModifyLiquidityParams(-60, 60, 10 ether, 0, 0));
    }

    function test_beforeSwap_copyTrade() public {
        // Set up a top trader
        address topTrader = address(0x123);
        hook.traderProfits[topTrader] = 1000; // Mock profit

        // Follow the top trader
        hook.followTrader(topTrader);

        // Perform swap as copier
        uint256 premium = (1 ether * hook.COPY_FEE_BPS()) / 10000;
    }
}
