## Overview

This PR introduces core smart contracts for a transparent, blockchain-based traffic violation management system that eliminates human bias and ensures accountability in violation recording and fine processing.

## Changes

### Violation Registry Contract (`violation-registry.clar`)
- **Immutable Violation Logging**: Record traffic violations with cryptographic evidence
- **Authority Management**: Verify and register traffic enforcement authorities
- **Appeal System**: Built-in appeal mechanism with review workflow
- **Violator Tracking**: Comprehensive driver history and violation records
- **Multi-status Workflow**: Pending, verified, appealed, dismissed, upheld states

**Key Functions:**
- `register-authority`: Add verified traffic enforcement authorities
- `report-violation`: Log violations with evidence hash and severity level
- `verify-violation`: Confirm reported violations
- `file-appeal`: Submit appeals with supporting evidence
- `review-appeal`: Administrative review of appeal cases

### Fine Payment Contract (`fine-payment-contract.clar`)
- **Automated Fine Calculation**: Dynamic pricing with late fee computation
- **Payment Processing**: Full and partial payment support
- **Receipt Generation**: Cryptographic payment receipts
- **Installment Plans**: Flexible payment options
- **Treasury Management**: Centralized fund tracking and withdrawal

**Key Functions:**
- `initialize-payment`: Set up payment record for violations
- `process-payment`: Complete fine payment with automatic settlement
- `process-partial-payment`: Accept installment payments
- `calculate-payment-due`: Real-time late fee calculation
- `issue-refund`: Administrative refund processing

## Technical Details

- **Lines of Code**: 422+ lines (violation-registry), 415+ lines (fine-payment)
- **Data Maps**: 11 comprehensive data structures
- **Error Handling**: Extensive validation with 19 error codes
- **Late Fee System**: 10% rate with configurable grace period
- **Block-based Timing**: Uses Stacks block height for timestamps

## Testing

Run contract validation:
```bash
clarinet check
```

Both contracts pass syntax validation successfully.

## Security

- Authority verification for violation submissions
- Owner-only administrative functions
- Payment authorization checks
- Appeal review access control
- Immutable violation records

## Benefits

- **Transparency**: All violations publicly verifiable on blockchain
- **Fairness**: Automated processing removes human bias
- **Accountability**: Complete audit trail for all transactions
- **Efficiency**: Instant verification and payment processing
- **Immutability**: Records cannot be altered after submission

## Future Enhancements

- Integration with IoT traffic cameras
- Cross-jurisdiction violation sharing
- Real-time notifications system
- Advanced analytics dashboard
- DMV system integration
