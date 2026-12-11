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

gq = stan(m, GenerateQuantities(fitted_params = fit); data, seed = 2)
gq.output_files            # one CSV per chain (num_chains is set for you)
stan_variable(gq, :y_rep)  # read back joined with the fitted draws
```

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `fitted_params` | (required) | A result with draws (`Sample`, `Pathfinder`, `Laplace`, `Variational`), a `Vector` of CSV paths, or a CSV path / comma-separated paths |

For several chains, `stan` sets `num_chains` from the files given, either:

* a comma-separated list of files, one per chain (as above), or
* one path, to which CmdStan appends `_1`, `_2`, …

The model must have the same parameters as the one that produced the draws.
The `generated quantities` block may differ.

## Output

One CSV per chain, with **only the generated quantities**, one row per input
draw in the same order. Join it with the fitted draws by row to get both
together (the readers do this for you).

Generated quantities are random (`_rng` functions), so set `seed` for
reproducible results.

## Examples

```julia
# One chain
stan(m, GenerateQuantities(fitted_params = fit.output_files[1]); data, seed = 2)

# Posterior predictive for new data, using the same draws
stan(m, GenerateQuantities(fitted_params = fit); data = new_data)

# On Pathfinder draws
pf = stan(m, Pathfinder(); data)
stan(m, GenerateQuantities(fitted_params = pf); data)
```

## Differences from StanSample.jl (v10)

| v10 | CmdStan.jl |
|---|---|
| `stan_generate_quantities(sm, id)`, one chain per call, reusing the model's files | `stan(m, GenerateQuantities(fitted_params = …); data, num_chains)`, all chains in one call |
| `read_generated_quantities(sm)` | `stan_variable(gq, :name)`, `DataFrame(gq)`, … (joined with the fitted draws) |
| — | `GenerateQuantities(fitted_params = fit)` takes the result directly |
