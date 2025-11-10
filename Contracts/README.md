# ISOLAD (ISLD) Smart Contract

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Solidity](https://img.shields.io/badge/Solidity-0.8.20-blue.svg)
[![BscScan Verified](https://img.shields.io/badge/BscScan-Verified-green.svg)](https://bscscan.com/address/0xeefc8e2538f9e63d6679343c06a783db5a7b1b42#code)
![Status](https://img.shields.io/badge/Deployment-Mainnet%20%26%20Testnet-success.svg)

ISOLAD (ISLD) is a reflection-based BEP-20 token deployed on Binance Smart Chain (BSC).
deployed on Binance Smart Chain (BSC).
It integrates cleanly with PancakeSwap/Uniswap V2 routers and includes anti-whale limits, swap & liquify mechanics, and fee-locking for transparency.

---

## 🚀 Features
- Reflection (RFI-style): redistributes a portion of fees to holders automatically.
- Dual Fee System: separate BUY and SELL fees for liquidity, wallet, burn, and reflection.
- Wallet-to-Wallet Transfers: default 0% fee.
- Anti-Whale Protections: max transaction and max wallet limits.
- Swap & Liquify: automatic liquidity addition and fee wallet funding in BNB.
- Router Flexibility: router can be updated; pair auto-created if absent.
- Fee Lock: owner can permanently lock fee settings (irreversible).

---

## ⚙️ Default Parameters
- **Total Supply:** 1,000,000,000 ISLD (18 decimals)
- **BUY Fees:** 1% reflection, 0% liquidity, 0% burn, 3% wallet (total 4%)
- **SELL Fees:** 0% reflection, 1% liquidity, 1% burn, 3% wallet (total 5%)
- **Max Transaction:** 0.5% of supply
- **Max Wallet:** 2% of supply

---

## 🔗 Deployments

- **Mainnet (BSC):**
  - Address: `0xeefc8e2538f9e63d6679343c06a783db5a7b1b42`
  - Verified: [View on BscScan](https://bscscan.com/address/0xeefc8e2538f9e63d6679343c06a783db5a7b1b42#code)
  - Date: 2025-09-16

- **Testnet (BSC Testnet):**
  - Address: `0x501884A45Ae5253292e47001e37940d94B7c2284`
  - Verified: [View on BscScan Testnet](https://testnet.bscscan.com/address/0x501884A45Ae5253292e47001e37940d94B7c2284#code)
  - Date: 2025-09-11

---

## 📂 Repository Structure
