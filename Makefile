# Before running, set MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW (both non-zero).
deploy-midnight-periphery-mainnet:
	forge script script/DeployMidnightPeriphery.s.sol:DeployMidnightPeripheryMainnet --rpc-url mainnet --account GROVE_MAINNET_DEPLOYER --broadcast --verify

# Before running, set RATIFIER_ADDRESS and STRATEGY_ADDRESS to the addresses logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
# Either in .env (auto-loaded by forge) or inline: `RATIFIER_ADDRESS=0x... STRATEGY_ADDRESS=0x... make verify-midnight-periphery-base`.
verify-midnight-periphery-base:
	forge script script/VerifyMidnightPeriphery.s.sol:VerifyMidnightPeripheryBase --rpc-url base

# Before running, set RATIFIER_ADDRESS and STRATEGY_ADDRESS to the addresses logged by the deploy step,
# DEPLOYER_ADDRESS to the account that broadcast it,
# and MIDNIGHT_QUOTER and MIDNIGHT_MAX_OFFER_WINDOW to the values it was deployed with.
# Either in .env (auto-loaded by forge) or inline: `RATIFIER_ADDRESS=0x... STRATEGY_ADDRESS=0x... make verify-midnight-periphery-mainnet`.
verify-midnight-periphery-mainnet:
	forge script script/VerifyMidnightPeriphery.s.sol:VerifyMidnightPeripheryMainnet --rpc-url mainnet
