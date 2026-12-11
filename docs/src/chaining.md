# Method chaining

Because one compiled model runs every method, a result from one method can be
the input to the next. `stan` writes whatever the next method needs (CSV
lists, JSON files) into the run's folder.

```julia
opt = stan(m, Optimize(jacobian = true); data)
lap = stan(m, Laplace(mode = opt); data)                  # mode from opt

pf  = stan(m, Pathfinder(); data)
fit = stan(m, Sample(); data, num_chains = 4, init = pf)  # inits from pf

gq  = stan(m, GenerateQuantities(fitted_params = fit); data)  # every chain
lp  = stan(m, LogProb(constrained_params = (theta = 0.3,)); data)
```

## Laplace(mode = …)

| `mode` | Used as |
|---|---|
| `Optimize` result | its output CSV (or, with `save_iterations`, the optimum written to JSON) |
| `NamedTuple` / `Dict` | constrained values, written to JSON |
| path | an `Optimize` CSV or a JSON file |

With an `Optimize` result, `jacobian` defaults to the setting the
optimization used, so the mode and the approximation match.

## GenerateQuantities(fitted_params = …)

| `fitted_params` | Chains |
|---|---|
| a result with draws (`Sample`, `Pathfinder`, `Laplace`, `Variational`) | one per output file |
| `Vector` of CSV paths | one per path |
| CSV path or comma-separated paths | one per path |

`num_chains` is set from the inputs (passing a different one is an error),
and one CmdStan process runs all chains. Reading the result joins each
chain's new quantities with its fitted draws.

## init = result

| `init` | Each chain starts at |
|---|---|
| `Pathfinder`, `Laplace`, `Variational` or `Sample` result | a different random draw (the same draws for the same `seed`) |
| `Optimize` result | the optimum |

Only the model's `parameters` are written, so the earlier result can come from
a run with other generated quantities.

## LogProb on Julia values

| Field | Accepts |
|---|---|
| `constrained_params` | `NamedTuple`/`Dict`; a result with draws (one `lp__` row per draw of `draws(result)`: all chains, chain 1 first, no warmup); a Stan CSV (every row); a JSON path |
| `unconstrained_params` | `Vector` of unconstrained values; a JSON path |

## quap

`quap` is the quadratic approximation from Statistical Rethinking, built on
`Optimize` + `Laplace`. It replaces StanQuap.jl.

```julia
q = quap(m; data, init = (mu = 150.0, sigma = 10.0))
q = quap("heights", stan_source; data)      # compiles the model too

q.coef        # (mu = 154.8, sigma = 7.11): the MAP, shaped as declared
q.names       # ["mu", "sigma"]: order of q.mode and q.vcov
q.vcov        # covariance of the approximation
q.converged   # optimizer reported normal termination
q.laplace     # the Laplace draws: DataFrame(q.laplace), stan_variable(q.laplace, :mu)
```

The default `jacobian = false` gives the MAP on the constrained scale, as in
rethinking. As there, starting values matter. From CmdStan's random start
L-BFGS can stop on the bound of a bounded parameter (e.g. `sigma` at an
upper bound), where the Hessian is `NaN`. The `StanRunError` then shows the
mode it found and suggests `init`.

Differences from StanQuap.jl:

| StanQuap.jl | CmdStan.jl |
|---|---|
| `stan_quap(name, src; data, init)` returned `(qm, sm, optim)` | `quap(name, src; data, init)` returns a `QuapResult` |
| covariance from a full NUTS run | covariance from CmdStan's Laplace draws at the mode |
| `qm.distr` (`Normal`/`MvNormal`, Distributions.jl) | `q.mode`, `q.vcov` (no Distributions dependency) |
| `sample(qm)` → DataFrame | `DataFrame(q.laplace)` or `stan_variables(q.laplace)` |
