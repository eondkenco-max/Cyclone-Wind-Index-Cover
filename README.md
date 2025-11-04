# Cyclone-Wind-Index-Cover

## Overview

Cyclone-Wind-Index-Cover is a parametric insurance system for tropical cyclone wind damage, providing automated coverage for coastal assets. This blockchain-based solution eliminates traditional claims processing by using objective, verifiable storm data to trigger instant payouts.

## Description

Parametric tropical cyclone wind cover for coastal assets. This system uses authoritative meteorological data and parametric wind field models to automatically determine when insured properties experience damaging wind speeds, triggering immediate payouts without manual claims adjustment.

## System Architecture

The Cyclone-Wind-Index-Cover system consists of four integrated smart contracts:

### 1. Best Track Oracle
**Purpose**: Authoritative storm track, radius of max winds, central pressure

The best-track-oracle contract maintains verified tropical cyclone data from authoritative meteorological sources. It records:
- Storm position coordinates (latitude/longitude)
- Radius of maximum winds (RMW)
- Central pressure readings
- Storm intensity classifications
- Timestamp of observations

This contract serves as the single source of truth for cyclone characteristics, ensuring all downstream calculations use standardized, verified meteorological data.

### 2. Local Windfield Model
**Purpose**: Parametric wind decay and terrain adjustment near insured site

The local-windfield-model contract applies physics-based algorithms to estimate wind speeds at specific insured locations. It accounts for:
- Distance from storm center
- Terrain roughness and surface friction
- Wind decay patterns based on distance from RMW
- Local topographical features
- Building exposure factors

This enables accurate site-specific wind speed estimates from the broader storm parameters provided by the oracle.

### 3. Exceedance Probability Index
**Purpose**: Return-period scaled wind speed index

The exceedance-probability-index contract calculates the statistical significance of modeled wind speeds by:
- Comparing observed winds to historical regional wind data
- Computing return periods (e.g., 10-year, 50-year, 100-year events)
- Generating normalized wind speed indices
- Tracking cumulative exposure over policy periods
- Adjusting for seasonal and climate patterns

This provides a standardized measure of storm severity relative to historical norms for the insured location.

### 4. Wind Trigger Payouts
**Purpose**: Automatic payouts when modeled gusts exceed thresholds

The wind-trigger-payouts contract manages the insurance policy logic:
- Stores policy terms and coverage parameters
- Monitors wind speed indices against policy triggers
- Calculates payout amounts based on exceedance levels
- Executes automatic fund transfers when conditions are met
- Maintains policy state and claim history
- Handles premium payments and policy renewals

## Key Features

- **Objective Triggers**: Payouts based on independently verified meteorological data
- **Instant Settlement**: Automated execution eliminates claims processing delays
- **Transparent Logic**: All payout calculations are auditable on-chain
- **No Moral Hazard**: Payouts depend on measured conditions, not reported damage
- **Predictable Coverage**: Policy terms are clearly defined and immutable
- **Cost Efficient**: Reduces administrative overhead of traditional insurance

## Use Cases

- **Commercial Properties**: Coastal hotels, resorts, and retail centers
- **Marine Assets**: Marinas, port facilities, and offshore installations  
- **Agriculture**: Crop coverage in cyclone-prone regions
- **Infrastructure**: Utility companies protecting critical coastal infrastructure
- **Residential**: Homeowners in high-risk coastal zones

## Technical Specifications

- **Blockchain**: Stacks blockchain using Clarity smart contracts
- **Data Sources**: Integration with authoritative tropical cyclone databases
- **Spatial Resolution**: Property-level wind field estimation
- **Temporal Resolution**: Sub-hourly storm tracking updates
- **Payout Speed**: Automatic execution within hours of trigger conditions

## Benefits Over Traditional Insurance

1. **Speed**: Immediate payouts vs. weeks/months of claims processing
2. **Transparency**: All logic visible on-chain vs. opaque adjuster decisions
3. **Efficiency**: Lower operational costs passed to policyholders
4. **Objectivity**: Eliminates disputes over damage assessment
5. **Accessibility**: Programmable coverage enables micro-insurance products

## Development

This project uses Clarinet for Clarity smart contract development.

### Prerequisites
- Clarinet CLI
- Node.js and npm
- Git

### Setup
```bash
cd Cyclone-Wind-Index-Cover
npm install
```

### Testing
```bash
clarinet check
clarinet test
```

## License

MIT License

## Contributing

Contributions are welcome. Please open an issue or submit a pull request.

## Contact

For questions or support, please open an issue in the repository.
