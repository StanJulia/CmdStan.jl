# API reference

```@docs
CmdstanJ
```

## Models

```@docs
StanModel
compile!
model_info
build_info
check_data
clear_cache
StanModelError
```

## CmdStan installation

```@docs
cmdstan_home
set_cmdstan_home!
cmdstan_version
cmdstan_arguments
CmdStanArgument
```

## Methods

```@docs
StanMethod
method_name
Sample
Optimize
Laplace
Pathfinder
Variational
GenerateQuantities
LogProb
Diagnose
```

## Running

```@docs
stan
cmdline
OutputSettings
StanRun
StanResult
StanRunError
```

## Reading results

```@docs
draws
column_names
stan_variable
stan_variables
method_variables
variational_params
table
stan_metadata
metric
cmdstan_config
stan_summary
sampler_diagnostics
read_diagnose
read_stan_csv
StanCSV
StanVariable
parse_variables
```

## Quadratic approximation

```@docs
quap
QuapResult
```

## Package extensions

```@docs
inferencedata
```

`DataFrame(fit; nested = false, warmup = false)` (DataFrames) and
`Chains(fit)` (MCMCChains) are described in [Reading results](results.md).
