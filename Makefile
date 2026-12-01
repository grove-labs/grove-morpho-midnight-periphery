# Before running, set MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW (both non-zero).
deploy-midnight-ratifier-mainnet:
	forge script script/DeployMidnightRatifier.s.sol:DeployMidnightRatifierMainnet --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

# Before running, set MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW (both non-zero).
deploy-midnight-ratifier-base:
	forge script script/DeployMidnightRatifier.s.sol:DeployMidnightRatifierBase --rpc-url base --account GROVE_BASE_DEPLOYER --broadcast --verify

# Before running, set RATIFIER_ADDRESS to the address logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
# Run before the spell grants freezer and manager roles.
# Either in .env (auto-loaded by forge) or inline: `RATIFIER_ADDRESS=0x... DEPLOYER_ADDRESS=0x... make verify-midnight-ratifier-mainnet`.
verify-midnight-ratifier-mainnet:
	forge script script/VerifyMidnightRatifier.s.sol:VerifyMidnightRatifierMainnet --rpc-url mainnet

# Before running, set RATIFIER_ADDRESS to the address logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
# Run before the spell grants freezer and manager roles.
# Either in .env (auto-loaded by forge) or inline: `RATIFIER_ADDRESS=0x... DEPLOYER_ADDRESS=0x... make verify-midnight-ratifier-base`.
verify-midnight-ratifier-base:
	forge script script/VerifyMidnightRatifier.s.sol:VerifyMidnightRatifierBase --rpc-url base

deploy-proxy-basic-fill-strategy-mainnet:
	forge script script/DeployProxyBasicFillStrategy.s.sol:DeployProxyBasicFillStrategyMainnet --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

deploy-proxy-basic-fill-strategy-base:
	forge script script/DeployProxyBasicFillStrategy.s.sol:DeployProxyBasicFillStrategyBase --rpc-url base --account GROVE_BASE_DEPLOYER --broadcast --verify

# Before running, set STRATEGY_ADDRESS to the address logged by the deploy step.
# Either in .env (auto-loaded by forge) or inline: `STRATEGY_ADDRESS=0x... make verify-proxy-basic-fill-strategy-mainnet`.
verify-proxy-basic-fill-strategy-mainnet:
	forge script script/VerifyProxyBasicFillStrategy.s.sol:VerifyProxyBasicFillStrategyMainnet --rpc-url mainnet

# Before running, set STRATEGY_ADDRESS to the address logged by the deploy step.
# Either in .env (auto-loaded by forge) or inline: `STRATEGY_ADDRESS=0x... make verify-proxy-basic-fill-strategy-base`.
verify-proxy-basic-fill-strategy-base:
	forge script script/VerifyProxyBasicFillStrategy.s.sol:VerifyProxyBasicFillStrategyBase --rpc-url base

# Before running, set BUFFER_MIDNIGHT and BUFFER_PROXY.
deploy-midnight-take-buffer-strategy-mainnet:
	forge script script/DeployMidnightTakeBufferStrategy.s.sol:DeployMidnightTakeBufferStrategy --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

# Before running, set BUFFER_MIDNIGHT and BUFFER_PROXY.
deploy-midnight-take-buffer-strategy-base:
	forge script script/DeployMidnightTakeBufferStrategy.s.sol:DeployMidnightTakeBufferStrategy --rpc-url base --account GROVE_BASE_DEPLOYER --broadcast --verify

# Before running, set BUFFER_ADDRESS to the address logged by the deploy step,
# and BUFFER_MIDNIGHT and BUFFER_PROXY to the values it was deployed with.
# Either in .env (auto-loaded by forge) or inline: `BUFFER_ADDRESS=0x... make verify-midnight-take-buffer-strategy-mainnet`.
verify-midnight-take-buffer-strategy-mainnet:
	forge script script/VerifyMidnightTakeBufferStrategy.s.sol:VerifyMidnightTakeBufferStrategy --rpc-url mainnet

# Before running, set BUFFER_ADDRESS to the address logged by the deploy step,
# and BUFFER_MIDNIGHT and BUFFER_PROXY to the values it was deployed with.
# Either in .env (auto-loaded by forge) or inline: `BUFFER_ADDRESS=0x... make verify-midnight-take-buffer-strategy-base`.
verify-midnight-take-buffer-strategy-base:
	forge script script/VerifyMidnightTakeBufferStrategy.s.sol:VerifyMidnightTakeBufferStrategy --rpc-url base

deploy-proxy-erc4626-fill-strategy-mainnet:
	forge script script/DeployProxyERC4626FillStrategy.s.sol:DeployProxyERC4626FillStrategyMainnet --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

deploy-proxy-erc4626-fill-strategy-base:
	forge script script/DeployProxyERC4626FillStrategy.s.sol:DeployProxyERC4626FillStrategyBase --rpc-url base --account GROVE_BASE_DEPLOYER --broadcast --verify

# Before running, set STRATEGY_ADDRESS to the address logged by the deploy step
# and DEPLOYER_ADDRESS to the account that broadcast it.
# Either in .env (auto-loaded by forge) or inline: `STRATEGY_ADDRESS=0x... DEPLOYER_ADDRESS=0x... make verify-proxy-erc4626-fill-strategy-mainnet`.
verify-proxy-erc4626-fill-strategy-mainnet:
	forge script script/VerifyProxyERC4626FillStrategy.s.sol:VerifyProxyERC4626FillStrategyMainnet --rpc-url mainnet

# Before running, set STRATEGY_ADDRESS to the address logged by the deploy step
# and DEPLOYER_ADDRESS to the account that broadcast it.
# Either in .env (auto-loaded by forge) or inline: `STRATEGY_ADDRESS=0x... DEPLOYER_ADDRESS=0x... make verify-proxy-erc4626-fill-strategy-base`.
verify-proxy-erc4626-fill-strategy-base:
	forge script script/VerifyProxyERC4626FillStrategy.s.sol:VerifyProxyERC4626FillStrategyBase --rpc-url base
