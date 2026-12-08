# Pathfinder: fast variational approximation

`Pathfinder` runs CmdStan's `method=pathfinder`. Each path follows the L-BFGS
optimization trajectory and fits a normal approximation at every step. The
step with the best ELBO is kept. Several paths are then combined by
Pareto-smoothed importance sampling (PSIS) resampling.

It is much faster than sampling. Common uses are a quick look at the
posterior, and good inits for [`Sample`](sample.md):
`stan(m, Sample(); data, num_chains = 4, init = pf)`.

The examples use the bernoulli model `m` and `data` from the
[Sample page](sample.md).

```julia
pf = stan(m, Pathfinder(); data, seed = 1)
```

## Settings

| Field | CmdStan default | Meaning |
|---|---|---|
| `num_paths` | 4 | Number of single-path runs |
| `num_draws` | 1000 | Draws per path |
| `num_psis_draws` | 1000 | Draws kept after PSIS resampling |
| `psis_resample` | true | `false` returns all `num_paths × num_draws` draws |
| `calculate_lp` | true | Compute `lp__` per draw. `false` also disables resampling |
| `save_single_paths` | false | Also write each path's draws to its own CSV |
| `num_elbo_draws` | 25 | Monte Carlo draws per ELBO estimate |
| `max_lbfgs_iters` | 1000 | L-BFGS iteration limit per path |
| `history_size` | 5 | L-BFGS history |
| `init_alpha`, `tol_obj`, `tol_rel_obj`, `tol_grad`, `tol_rel_grad`, `tol_param` | as [Optimize](optimize.md) | L-BFGS line search and convergence |

## Output

`pf.output_files[1]` has one row per draw:

* `lp_approx__`: log density of the approximation
* `lp__`: the model's log density
* `path__`: which path the draw came from
* then every parameter, transformed parameter and generated quantity

`Pathfinder` does not use `num_chains`. Use `num_paths` instead. Set `num_threads`
to run paths in parallel. The model may need to be compiled with
`STAN_THREADS` for this: `StanModel(…; cpp_options = Dict("STAN_THREADS" => true))`.

## Examples

```julia
# More paths for a multimodal posterior
stan(m, Pathfinder(num_paths = 8); data, seed = 1)

# Single path, no resampling (like v10's quick-look use)
stan(m, Pathfinder(num_paths = 1, psis_resample = false); data)
```

## Differences from StanPathfinder.jl (v10)

| v10 | v11 |
|---|---|
| `pm = PathfinderModel(name, src)` | `m = StanModel(name, src)`, the same for every method |
| `stan_pathfinder(pm; data)` | `stan(m, Pathfinder(); data)` |
| `read_pathfinder(pm)` | `draws(pf)`, `stan_variable(pf, :name)`, `DataFrame(pf)`, … |
