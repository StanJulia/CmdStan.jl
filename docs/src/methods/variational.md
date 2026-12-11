# Variational: ADVI

`Variational` runs CmdStan's `method=variational`, automatic differentiation
variational inference (ADVI). It fits a normal approximation on the
unconstrained scale, with a diagonal covariance (`:meanfield`) or a full one
(`:fullrank`).

ADVI is not used much now. [`Pathfinder`](pathfinder.md) is usually faster
and more reliable for the same purpose. It is kept for completeness and
existing code.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
vi = stan(m, Variational(); data, seed = 1)
```

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `algorithm` | `:meanfield` | `:meanfield` or `:fullrank` |
| `iter` | 10000 | Maximum iterations |
| `grad_samples` | 1 | Monte Carlo draws per gradient |
| `elbo_samples` | 100 | Monte Carlo draws per ELBO estimate |
| `eta` | 1 | Step-size scale (tuned when adaptation is on) |
| `adapt_engaged` | true | Tune `eta` first |
| `adapt_iter` | 50 | Iterations used to tune `eta` |
| `tol_rel_obj` | 0.01 | Convergence: relative ELBO change |
| `eval_elbo` | 100 | Iterations between ELBO evaluations |
| `output_samples` | 1000 | Draws written from the fitted approximation |

## Output

`vi.output_files[1]` has columns `lp__`, `log_p__`, `log_g__`, then every
parameter, transformed parameter and generated quantity.

* **The first row is the mean of the approximation**, not a draw. Its
  `lp__`, `log_p__` and `log_g__` are 0.
* The remaining `output_samples` rows are draws. `log_p__ - log_g__` gives
  the importance weights for a Pareto-smoothed importance sampling (PSIS)
  check.

`Variational` does not support `num_chains`.

## Examples

```julia
stan(m, Variational(algorithm = :fullrank, output_samples = 2000); data, seed = 1)

# Stricter convergence, fixed step size
stan(m, Variational(tol_rel_obj = 1e-3, adapt_engaged = false, eta = 0.1); data)
```

## Differences from StanVariational.jl (v10)

| v10 | CmdStan.jl |
|---|---|
| `vm = VariationalModel(name, src)` | `m = StanModel(name, src)`, the same for every method |
| `stan_variational(vm; data)` | `stan(m, Variational(); data)` |
| `engaged = false` | `adapt_engaged = false` (`adapt_iter` keeps its v10 name) |
| `read_variational(vm)` | `draws(vi)`, `variational_params(vi)`, `DataFrame(vi)`, … |
