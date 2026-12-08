# GenerateQuantities: re-run generated quantities

`GenerateQuantities` runs CmdStan's `method=generate_quantities`. It runs the
model's `generated quantities` block on existing draws, without sampling
again. Use it for posterior predictive checks, or after adding or changing
generated quantities in a model that was already fitted.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md). That model has a `generated quantities` block, as
in the test suite.

```julia
fit = stan(m, Sample(); data, num_chains = 4, seed = 1)

gq = stan(m, GenerateQuantities(fitted_params = join(fit.output_files, ","));
          data, num_chains = 4, seed = 2)
gq.output_files      # one CSV per chain
```

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `fitted_params` | (required) | Stan CSV file(s) with the draws |

For several chains, pass `num_chains` to `stan` and either:

* a comma-separated list of files, one per chain (as above), or
* one path, to which CmdStan appends `_1`, `_2`, …

The model must have the same parameters as the one that produced the draws.
The `generated quantities` block may differ.

## Output

One CSV per chain, with **only the generated quantities**, one row per input
draw in the same order. Join it with the fitted draws by row to get both
together (done automatically in plan phase 3).

Generated quantities are random (`_rng` functions), so set `seed` for
reproducible results.

## Examples

```julia
# One chain
stan(m, GenerateQuantities(fitted_params = fit.output_files[1]); data, seed = 2)

# Posterior predictive for new data, using the same draws
stan(m, GenerateQuantities(fitted_params = join(fit.output_files, ","));
     data = new_data, num_chains = 4)
```

## Differences from StanSample.jl (v10)

| v10 | v11 |
|---|---|
| `stan_generate_quantities(sm, id)`, one chain per call, reusing the model's files | `stan(m, GenerateQuantities(fitted_params = …); data, num_chains)`, all chains in one call |
| `read_generated_quantities(sm)` | not yet: result reading is plan phase 3 |
| — | Plan phase 4: `GenerateQuantities(fitted_params = fit)` |
