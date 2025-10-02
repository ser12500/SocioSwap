// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "@uniswap/v4-periphery/src/utils/BaseHook.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {Pool} from "@uniswap/v4-core/src/libraries/Pool.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/types/BeforeSwapDelta.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Counters} from "@openzeppelin/contracts/utils/Counters.sol";

contract SocioSwap is BaseHook, ERC721 {
    using PoolIdLibrary for PoolKey;
    using Counters for Counters.Counter;

    Counters.Counter private _tokenIdCounter;

    mapping(address => uint256) public traderProfits; // Leaderboard: trader profits
    mapping(address => address) public copyTraders; // Who is copying whom
    uint256 public constant COPY_FEE_BPS = 10; // 0.1% premium for copying (in basis points)
    uint256 public constant NFT_THRESHOLD = 1 ether; // Min liquidity for NFT mint

    constructor(IPoolManager _poolManager) BaseHook(_poolManager) ERC721("SocioSwapNFT", "SSNFT") {}

    function getHookPermissions() external pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: true,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false,
            noOp: false,
            accessLock: false
        });
    }

    // Hook beforeSwap: Check for copy trading and apply premium
    function beforeSwap(address sender, PoolKey calldata key, IPoolManager.SwapParams calldata params, bytes calldata)
        external
        override
        onlyByPoolManager
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        if (copyTraders[sender] != address(0)) {
            address topTrader = copyTraders[sender];
            require(traderProfits[topTrader] > 0, "Invalid top trader");
            // Simplified: Assume we check if swap matches top trader's last swap (in prod, track last swaps)
            uint256 premium = (uint256(params.amountSpecified) * COPY_FEE_BPS) / 10000;
            // Adjust delta for premium (pay to hook)
            BeforeSwapDelta delta = BeforeSwapDeltaLibrary.ZERO_DELTA;
            return (beforeSwap.selector, delta, uint24(premium << 8)); // Override fee with premium
        }
        return (beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    // Hook afterAddLiquidity: Mint NFT for LP if threshold met
    function afterAddLiquidity(
        address sender,
        PoolKey calldata key,
        IPoolManager.ModifyLiquidityParams calldata params,
        BalanceDelta delta,
        bytes calldata
    ) external override onlyByPoolManager returns (bytes4, BalanceDelta) {
        uint256 liquidityAdded = uint256(int256(params.liquidityDelta));
        if (liquidityAdded >= NFT_THRESHOLD) {
            _tokenIdCounter.increment();
            uint256 tokenId = _tokenIdCounter.current();
            _safeMint(sender, tokenId);
        }
        return (afterAddLiquidity.selector, delta);
    }

    // Hook afterSwap: Update trader profit and distribute premium
    function afterSwap(
        address sender,
        PoolKey calldata key,
        IPoolManager.SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata
    ) external override onlyByPoolManager returns (bytes4, BalanceDelta) {
        // Simplified profit calc: assume positive delta is profit
        uint256 profit = uint128(delta.amount0()) > 0 ? uint128(delta.amount0()) : uint128(delta.amount1());
        traderProfits[sender] += profit;

        if (copyTraders[sender] != address(0)) {
            uint256 premium = (uint256(params.amountSpecified) * COPY_FEE_BPS) / 10000;
            // Distribute 50% to top trader (transfer via poolManager)
            poolManager.donate(key, int128(premium / 2), int128(premium / 2));
        }
        return (afterSwap.selector, delta);
    }

    // Function to follow a top trader
    function followTrader(address topTrader) external {
        require(traderProfits[topTrader] > 0, "Not a top trader");
        copyTraders[msg.sender] = topTrader;
    }
}
