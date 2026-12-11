# Optimize: posterior mode or MLE

`Optimize` runs CmdStan's `method=optimize`. It finds a point estimate with
L-BFGS (the default), BFGS or Newton's method.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
opt = stan(m, Optimize(); data)                  # MLE (no Jacobian)
map = stan(m, Optimize(jacobian = true); data)   # MAP, a mode for Laplace
```

## Settings

Fields left unset (`nothing`) are not passed, so CmdStan's default applies.

| Field | CmdStan default | Meaning |
|---|---|---|
| `algorithm` | `:lbfgs` | `:lbfgs`, `:bfgs` or `:newton` |
| `jacobian` | false | `true` includes the Jacobian of the constraining transforms, which gives the MAP on the unconstrained scale |
| `iter` | 2000 | Maximum iterations |
| `save_iterations` | false | Write every iteration, not just the optimum |
| **(L-)BFGS only** | | |
| `init_alpha` | 0.001 | First line-search step size |
| `tol_obj` | 1e-12 | Absolute change in objective |
| `tol_rel_obj` | 1e4 | Relative change in objective (in units of machine epsilon) |
| `tol_grad` | 1e-8 | Gradient norm |
| `tol_rel_grad` | 1e7 | Relative gradient norm (in units of machine epsilon) |
| `tol_param` | 1e-8 | Change in parameters |
| `history_size` | 5 | L-BFGS only: number of past updates kept |

Setting any tolerance without `algorithm` selects `:lbfgs`. Tolerances
together with `:newton`, or `history_size` together with `:bfgs`, raise an
`ArgumentError` before CmdStan is called.

## Output

`fit.output_files[1]` has one row: `lp__`, then every parameter, transformed
parameter and generated quantity at the optimum. With `save_iterations = true`
it has one row per iteration, the last being the optimum.

`Optimize` does not support `num_chains`. Different `init`/`seed` values give
different starting points, which helps with multimodal targets.

## Examples

```julia
# Tighter convergence, more iterations
stan(m, Optimize(tol_rel_grad = 1e3, iter = 10_000); data)

# Newton's method (small models)
stan(m, Optimize(algorithm = :newton); data)

# Trace the optimizer path
stan(m, Optimize(save_iterations = true); data)

# Start from a given point
stan(m, Optimize(); data, init = (theta = 0.5,))
```

## Differences from StanOptimize.jl (v10)

| v10 | CmdStan.jl |
|---|---|
| `om = OptimizeModel(name, src)` | `m = StanModel(name, src)`, the same for every method |
| `stan_optimize(om; data)` | `stan(m, Optimize(); data)` |
| `read_optimize(om)` | `stan_variables(opt)` (the optimum), `stan_variable(opt, :name)` |
| — | `jacobian = true` (MAP), which feeds [`Laplace`](laplace.md) |
