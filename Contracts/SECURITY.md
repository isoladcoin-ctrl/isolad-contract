# Security Policy

## Supported Versions
- Solidity ^0.8.20
- Verified on BscScan (mainnet and testnet)

## Reporting a Vulnerability
If you discover a security vulnerability:
1. Do not open a public issue.
2. Contact the maintainers privately.
3. Provide detailed steps to reproduce the vulnerability.

## Security Features
- Fee Lock: once locked, fees cannot be changed.
- Anti-Whale Limits: max transaction and max wallet enforced.
- Exemptions: owner can exempt addresses from fees.
- Liquidity & Wallet Buckets: prevents misallocation of fees.
- Rescue Function: owner can recover non-ISLD BEP20 tokens accidentally sent to contract.

## Known Risks
- Centralization: owner retains control until ownership is renounced.
- Liquidity Dependency: swap & liquify depends on router availability.
- Reflection Exclusions: excluding addresses from rewards may affect distribution fairness.

## Best Practices
- Always verify contract source on BscScan.
- Use audited routers (PancakeSwap/Uniswap V2).
- Avoid interacting with unverified forks.
