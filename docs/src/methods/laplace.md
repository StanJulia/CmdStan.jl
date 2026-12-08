# Laplace: normal approximation at the mode

`Laplace` runs CmdStan's `method=laplace`. It draws from a multivariate normal
centered on a mode, using the Hessian at that mode, on the unconstrained
scale. The draws are then transformed back to the constrained scale. It is a
fast approximate posterior, and the basis of `quap` (plan phase 4).

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
opt = stan(m, Optimize(jacobian = true); data)
lap = stan(m, Laplace(mode = opt.output_files[1], draws = 2000); data, seed = 1)
```

`mode` is required. It is a CSV file written by `Optimize`, or a JSON file
with a value for every parameter on the constrained scale.

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `mode` | (required) | Path to the mode (CSV from `Optimize`, or JSON) |
| `jacobian` | true | Include the Jacobian adjustment. Must match how the mode was found |
| `draws` | 1000 | Number of draws |
| `calculate_lp` | true | Compute the model's log density at each draw (`log_p__`) |

Use `Optimize(jacobian = true)` with the default `jacobian = true` here.
Mixing them (an MLE mode with a Jacobian-adjusted Laplace) centers the
approximation on the wrong point.

## Output

`lap.output_files[1]` has one row per draw:

* `log_p__`: the model's log density at the draw (if `calculate_lp`)
* `log_q__`: the log density of the normal approximation
* then every parameter, transformed parameter and generated quantity

`log_p__ - log_q__` gives the importance weights for Pareto-smoothed
importance sampling (PSIS) diagnostics or resampling.

## Examples

```julia
# Mode supplied by hand
write("mode.json", """{"theta": 0.25}""")
stan(m, Laplace(mode = "mode.json"); data)

# Draws only, skip the extra density evaluation
stan(m, Laplace(mode = opt.output_files[1], calculate_lp = false); data)
```

## Differences from v10

v10 has no Laplace support. StanQuap.jl builds a similar approximation from
`stan_optimize` plus a Julia-side Hessian. Plan phase 4 rebuilds `quap` on
`Optimize` + `Laplace`, and lets you pass the `Optimize` result directly as
`Laplace(mode = opt)`.
