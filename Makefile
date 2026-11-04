# Before running, set MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW (both non-zero).
deploy-midnight-ratifier-mainnet:
	forge script script/DeployMidnightRatifier.s.sol:DeployMidnightRatifierMainnet --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

# Before running, set MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW (both non-zero).
deploy-midnight-ratifier-base:
	forge script script/DeployMidnightRatifier.s.sol:DeployMidnightRatifierBase --rpc-url base --account GROVE_BASE_DEPLOYER --broadcast --verify

# Before running, set RATIFIER_ADDRESS to the address logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
# Either in .env (auto-loaded by forge) or inline: `RATIFIER_ADDRESS=0x... DEPLOYER_ADDRESS=0x... make verify-midnight-ratifier-mainnet`.
verify-midnight-ratifier-mainnet:
	forge script script/VerifyMidnightRatifier.s.sol:VerifyMidnightRatifierMainnet --rpc-url mainnet

# Before running, set RATIFIER_ADDRESS to the address logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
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
