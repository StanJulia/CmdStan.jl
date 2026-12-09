# Reading results

Every `stan(model, method; ...)` call returns a `StanResult`. The same
functions read it for every method. The files are parsed once, on first use.

```julia
fit = stan(m, Sample(); data, num_chains = 4)

draws(fit)                     # Array{Float64,3}: draws × columns × chains
column_names(fit)              # ["lp__", "accept_stat__", …, "theta", "b.1", …]
stan_variable(fit, :b)         # (4000, 2): chains stacked, shaped as declared
stan_variables(fit)            # NamedTuple of every program variable
method_variables(fit)          # lp__, accept_stat__, … each draws × chains
stan_metadata(fit)             # config, stepsize, inv_metric, timing per chain
stan_variables(fit; include_internals = true)   # with the __ columns too
table(fit)                     # column table with chain and draw columns
stan_summary(fit)              # CmdStan's stansummary as a column table
sampler_diagnostics(fit)       # bin/diagnose checks as values (.ok, .divergent, …)
```

`warmup = true` (on `draws`, `stan_variable`, `stan_variables`,
`method_variables` and `table`) includes draws saved with
`Sample(save_warmup = true)`.

## Shapes

| Stan declaration | `stan_variable` result |
|---|---|
| `real x` | `Vector{Float64}` (ndraws) |
| `vector[K] b` / `array[K] real b` | `Matrix` (ndraws, K) |
| `matrix[R, C] M` | `Array` (ndraws, R, C) |
| `int k` / `array[K] int ks` | `Vector{Int}` / `Matrix{Int}` |
| `complex z` | `Vector{ComplexF64}` |
| `tuple(real, array[2] int) t` | `Vector{Tuple{Float64, Vector{Int}}}`, e.g. `(0.4, [1, 2])` |

Values declared `int` (also inside tuples) are `Int` in `stan_variable(s)`,
`table`, `DataFrame` and `inferencedata`; the types come from
the program (`stanc --info`). `draws(fit)` and `Chains(fit)` stay one
`Float64` array, and so does `variational_params` (a mean can be fractional).

## Per method

| Method | What the readers see |
|---|---|
| `Sample` | draws after warmup (or all with `warmup = true`) |
| `Optimize` | `stan_variable` gives the value at the optimum (no draws dimension). With `save_iterations = true`, `draws` has one row per iteration. |
| `Variational` | draws without the mean row; `variational_params(r)` gives the mean |
| `Pathfinder`, `Laplace` | the approximate draws |
| `GenerateQuantities` | the fitted draws joined with the new quantities |
| `LogProb` | `table(r)`: `lp__` and the gradient `g_…` columns |
| `Diagnose` | `table(r)`: `param_idx`, `value`, `model`, `finite_diff`, `error` (also `read_diagnose(file)`) |

## NamedTuples

`stan_variables(fit)` holds every program variable;
`include_internals = true` adds CmdStan's `__` columns (`treedepth__`,
`n_leapfrog__` and similar are `Int`, `divergent__` is `Bool`).

| Call | Each value | v10 format |
|---|---|---|
| `stan_variables(fit)` | `(ndraws, dims...)`, chains stacked | `:namedtuple` |
| `stan_variables(fit; by_chain = true)` | `(draws, chains, dims...)` | `:permuted_namedtuples` |

There is no `namedtuple` function: that name belongs to NamedTupleTools,
which many notebooks load.

Draws come first, as in CmdStanPy, ArviZ and MCMCChains. v10 put them last:
its `nt.b` for `vector[2] b` was `(2, 4000)`, so v10's `mean(nt.b, dims = 2)`
is now `vec(mean(nt.b; dims = 1))`; `permutedims(nt.b)` gives the v10 layout.

## Tables and DataFrames

`StanResult` implements the Tables.jl interface, so any Tables.jl sink can
read it. With DataFrames loaded, the `DataFrames` extension adds options:

```julia
using DataFrames
DataFrame(fit)                  # chain, draw, then every CSV column (v10 :dataframe)
DataFrame(fit; nested = true)   # one column per variable, arrays/tuples per cell
                                # (v10 :nesteddataframe)
DataFrame(fit; warmup = true)
groupby(DataFrame(fit), :chain) # one per chain (v10 :dataframes)
```

## MCMCChains

```julia
using MCMCChains
Chains(fit)                     # :parameters and :internals sections
```

## InferenceObjects (ArviZ)

```julia
using InferenceObjects
idata = inferencedata(fit; log_likelihood_var = :log_lik,
                      posterior_predictive_var = :y_rep)
```

Groups: `posterior`, `sample_stats` (ArviZ names: `lp`, `acceptance_rate`,
`step_size`, `tree_depth`, `n_steps`, `diverging`, `energy`), plus
`log_likelihood`, `posterior_predictive` and `predictions` when named. Saved
warmup draws go to `warmup_*` groups (`include_warmup = false` skips them).
Tuple variables are left out with a warning. A complex variable `z` becomes
`z_real` and `z_imag`, because InferenceObjects 0.4 cannot hold complex arrays.

## Extra files

* `metric(fit)`: the adapted metric per chain, from `Sample(save_metric = true)`.
* `cmdstan_config(r)`: CmdStan's JSON config, from
  `output = OutputSettings(save_cmdstan_config = true)`.
* `read_stan_csv(file)`: read any CmdStan CSV into a `StanCSV`.

## stansummary

`stan_summary(fit; percentiles = [5, 50, 95], sig_figs = 3, print = false)`
returns columns `name`, `Mean`, `MCSE`, `StdDev`, `MAD`, the percentiles,
`ESS_bulk`, `ESS_tail`, `ESS_bulk/s` and `R_hat`. Complex variables are left
out, because `stansummary` in CmdStan 2.40 hangs on them.

It also takes CmdStan CSV files directly, one per chain, for draws that are
not a `StanResult` of this session (an earlier session, CmdStanPy, cmdstanr):

```julia
stan_summary(["fit_1.csv", "fit_2.csv", "fit_3.csv", "fit_4.csv"])
stan_summary("fit_1.csv"; percentiles = [10, 50, 90])
```

## Sampler diagnostics

`sampler_diagnostics(fit; print = false)` makes the checks of CmdStan's
`bin/diagnose` and returns them as values (it replaces v10's `diagnose(sm)`):

```julia
dg = sampler_diagnostics(fit)
dg.ok              # false if any check below flags a problem
dg.divergent       # divergent transitions, per chain
dg.treedepth_hits  # transitions at dg.max_depth, per chain
dg.ebfmi           # E-BFMI per chain (flagged below 0.3)
dg.high_rhat       # variables with R̂ above 1.015 (CmdStan reports "1.01")
dg.low_ess         # variables with fewer than 0.001 effective draws per draw
```

`print = true` also prints `bin/diagnose`'s report. The thresholds are
keywords (`rhat_max`, `ess_min_ratio`, `ebfmi_min`). E-BFMI is per chain;
CmdStan computes one value over all chains joined. Only `Sample` results;
with `algorithm = :fixed_param` only R̂ and ESS are checked.

Like `stan_summary`, it also takes `sample` output CSV files, one per chain:

```julia
sampler_diagnostics(["fit_1.csv", "fit_2.csv", "fit_3.csv", "fit_4.csv"]; print = true)
```
