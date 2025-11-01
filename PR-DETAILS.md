# Pull Request Details

Summary

- Introduces two standalone Clarity contracts for Index-Crop-Loan-Protection: a yield index oracle and a loan repayment escrow.
- Keeps implementation simple and deterministic; no traits, no cross-contract calls.

Changes

- New contracts
  - contracts/yield-index-oracle.clar
    - Role-gated yield submissions keyed by (region, season)
    - Aggregations: count, min, max, mean, latest
  - contracts/loan-repayment-escrow.clar
    - Borrower-funded escrow, reporter-triggered lender payout
    - Borrower reclaim at/after maturity when untriggered
- Docs
  - README on main already describes system; this PR adds contract sources on development.

How to validate

- Syntax/type checks: clarinet check
- Basic flows (manual, via Clarinet console):
  - Initialize admin in each contract: (contract-call? .yield-index-oracle init) and (contract-call? .loan-repayment-escrow init)
  - Add reporters, submit an estimate, query mean/latest
  - Open a loan, top up, mark-triggered, claim-lender or reclaim-borrower (pass current-height to reclaim)

Notes

- Warning messages from clarinet about "unchecked data" are expected here and stem from user-provided inputs being written to maps; there’s explicit gating on admin/reporters.
- No traits and no inter-contract calls, per requirements.
