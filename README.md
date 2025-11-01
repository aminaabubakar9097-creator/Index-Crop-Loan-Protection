# Index-Crop-Loan-Protection

Protects farm input loans with transparent, rules-based triggers using a yield index and simple escrow mechanics on Stacks (Clarity).

This repository contains a Clarinet project with two standalone Clarity smart contracts (no traits, no cross-contract calls):

- yield-index-oracle.clar — A minimal on-chain registry of crop yield estimates keyed by region and season, with role-gated data submission and reproducible aggregation helpers.
- loan-repayment-escrow.clar — A straightforward escrow for agricultural loans that disburses to lenders when authorized reporters record trigger conditions (e.g., low yield) and otherwise allows borrowers to reclaim funds at maturity if no trigger occurred.

Note: This project is designed for clarity (pun intended) and demonstration. It is not audited. Do not use in production without professional review.

---

## Design goals

- Simplicity first: no traits, no cross-contract calls, minimal surface area.
- Deterministic behavior: on-chain data and parameters control outcomes.
- Separation of concerns:
  - Oracle: store/serve structured yield estimates and simple stats.
  - Escrow: manage funds and rule-based disbursement with authorized reporters.

---

## Contract overviews

### 1) yield-index-oracle

- Maintains yield estimates per (region, season) pair.
- Region is a symbol (e.g., 'county-123' or 'parcel-abc'), season is a uint (e.g., year 2025).
- Each estimate record includes: reporter principal, estimate (uint), and optional metadata hash (buff) for off-chain provenance.
- Admin can add/remove authorized reporters.
- Anyone can read point estimates, counts, min/max/mean; only authorized reporters can submit estimates.

Core entrypoints (high-level):
- set-admin, add-reporter, remove-reporter
- submit-estimate
- read-only getters: get-latest, get-mean, get-min, get-max, get-count

### 2) loan-repayment-escrow

- Borrower opens a loan with a lender, specifying principal, maturity-height, and a trigger threshold (e.g., yield <= threshold implies payout to lender).
- The escrow holds borrower-funded STX; no external token usage.
- Authorized reporters can flip a loan’s trigger flag when observed conditions meet the rule.
- If triggered before maturity, lender can claim funds; otherwise, borrower can reclaim at/after maturity if not triggered.

Core entrypoints (high-level):
- set-admin, add-reporter, remove-reporter
- open-loan (borrower → escrow), top-up, close-unfunded
- mark-triggered (authorized reporter)
- claim-lender (if triggered), reclaim-borrower (if not triggered and matured)

---

## Development

### Prerequisites
- Clarinet installed (https://docs.hiro.so/clarinet)
- Node.js (optional; for Clarinet’s default tooling)
- gh (GitHub CLI) for repo/PR automation

### Quick start

- Create project (already done via clarinet new):
  - echo "y" | clarinet new Index-Crop-Loan-Protection
- Check contract syntax locally:
  - clarinet check

### Branching model
- main contains initialization files and documentation.
- development contains contract implementations and ongoing changes.

---

## Repository structure

- contracts/
  - yield-index-oracle.clar
  - loan-repayment-escrow.clar
- settings/
- tests/
- Clarinet.toml
- package.json

---

## Testing and checks

- Syntax/type checks:
  - clarinet check
- Add your own Clarinet tests under tests/.

---

## Security and limitations

- No cross-contract calls, no traits, no upgradeability.
- Assumes a trustworthy set of reporters (governed by admin key control).
- Escrow only moves STX and only according to explicit, deterministic rules.
- This code is unaudited and for educational/demonstration purposes.

---

## License

MIT
